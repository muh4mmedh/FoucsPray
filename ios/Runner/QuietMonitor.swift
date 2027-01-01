import CoreLocation
import Flutter
import UIKit
import UserNotifications

/// Watches places of worship with region monitoring and posts the reminders.
///
/// Created at every launch, with or without a Flutter engine, so that iOS can
/// wake the app for a region event.
@MainActor
final class QuietMonitor: NSObject, CLLocationManagerDelegate {
  static let arrivalNotification = "silentpray.arrival"
  static let leftNotification = "silentpray.left"

  private struct Place: Codable {
    let id: String
    let name: String
    let lat: Double
    let lng: Double
    let radius: Double
    /// Another religion's place, which only sends a reminder. Missing in lists saved before 0.2.
    var remind: Bool?
    var reminds: Bool { remind == true }
  }

  // iOS allows 20 regions per app: 19 places and the perimeter.
  private static let maxPlaces = 19
  private static let regionPrefix = "silentpray."
  private static let placePrefix = "silentpray.place."
  private static let perimeterID = "silentpray.perimeter"
  private static let arrivalDelay: TimeInterval = 60

  private let manager = CLLocationManager()
  private let notifications = UNUserNotificationCenter.current()
  private let defaults = UserDefaults.standard
  private var places: [Place] = []
  private var locationWaiters: [(CLLocationCoordinate2D?) -> Void] = []
  private var locationTimeout: DispatchWorkItem?
  private var openShortcutWhenActive = false

  override init() {
    super.init()
    if let url = try? placesFile(), let data = try? Data(contentsOf: url) {
      places = (try? JSONDecoder().decode([Place].self, from: data)) ?? []
    }
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    manager.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(didBecomeActive),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  // MARK: - Method channel

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "configure":
      configure(call.arguments, result: result)
    case "status", "restore":
      // There is nothing to restore: iPhone apps cannot change the sound.
      result(status())
    case "openShortcuts":
      open("shortcuts://", result: result)
    case "runShortcut":
      open("shortcuts://run-shortcut?name=Silent%20Pray", result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // "mode" is ignored: the only mode on iPhone is Do Not Disturb.
  private func configure(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let arguments = arguments as? [String: Any],
      let list = arguments["places"] as? [[String: Any]]
    else {
      result(failure("watch_failed", "The list of places is missing."))
      return
    }
    places = list.compactMap { item in
      guard let id = item["id"] as? String,
        let lat = item["lat"] as? NSNumber,
        let lng = item["lng"] as? NSNumber,
        let radius = item["radius"] as? NSNumber
      else { return nil }
      return Place(
        id: id, name: item["name"] as? String ?? "",
        lat: lat.doubleValue, lng: lng.doubleValue, radius: radius.doubleValue,
        remind: item["remind"] as? Bool)
    }
    do {
      try savePlaces()
    } catch {
      result(failure("watch_failed", "The list of places could not be saved."))
      return
    }
    // Before any error below: removed places must stop reminding.
    forgetPlaces(keeping: Set(places.map { $0.id }))

    // ponytail: Apple advises against this call on the main thread; move it to a
    // background queue if it ever stalls the screen.
    if !CLLocationManager.locationServicesEnabled() {
      result(failure("location_off", "Location is turned off."))
    } else if !hasPermission {
      result(failure("location_permission", "Always and precise location access is needed."))
    } else if !CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) {
      result(failure("watch_failed", "This device cannot watch places."))
    } else {
      locate(maxAge: 300) { [weak self] found in
        guard let self = self else { return }
        guard let centre = found ?? self.savedCentre else {
          result(self.failure("watch_failed", "Your location could not be found."))
          return
        }
        let watching = self.register(around: centre)
        var reply = self.status()
        // monitoredRegions can lag behind the calls just made.
        reply["watching"] = watching
        result(reply)
      }
    }
  }

  private func status() -> [String: Any] {
    let watching =
      hasPermission
      ? manager.monitoredRegions.filter { $0.identifier.hasPrefix(Self.placePrefix) }.count : 0
    let insideName = current.map { title($0) }
    let centre = savedCentre
    return [
      "watching": watching,
      "insideName": insideName as Any? ?? NSNull(),
      "quieted": false,
      "remind": current?.reminds ?? false,
      "lat": centre?.latitude as Any? ?? NSNull(),
      "lng": centre?.longitude as Any? ?? NSNull(),
    ]
  }

  private func failure(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  private func open(_ address: String, result: FlutterResult? = nil) {
    guard let url = URL(string: address) else {
      result?(false)
      return
    }
    UIApplication.shared.open(url, options: [:]) { opened in result?(opened) }
  }

  // MARK: - Watching

  private var hasPermission: Bool {
    manager.authorizationStatus == .authorizedAlways
      && manager.accuracyAuthorization == .fullAccuracy
  }

  /// Watches the nearest places around `centre` and returns how many.
  @discardableResult
  private func register(around centre: CLLocationCoordinate2D) -> Int {
    guard hasPermission else { return 0 }
    let here = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
    let sorted =
      places
      .map { (place: $0, distance: here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng))) }
      .sorted { $0.distance < $1.distance }
    let watched = sorted.prefix(Self.maxPlaces).map { $0.place }

    var regions = watched.map { place -> CLCircularRegion in
      region(
        Self.placePrefix + place.id,
        CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng),
        radius: place.radius)
    }
    if !watched.isEmpty {
      var perimeter: CLLocationDistance = 50_000
      if sorted.count > Self.maxPlaces {
        perimeter = min(max(sorted[Self.maxPlaces].distance - 200, 500), 50_000)
      }
      let edge = region(Self.perimeterID, centre, radius: perimeter)
      edge.notifyOnEntry = false
      regions.append(edge)
    }

    var existing: [String: CLCircularRegion] = [:]
    let wanted = Set(regions.map { $0.identifier })
    for old in manager.monitoredRegions where old.identifier.hasPrefix(Self.regionPrefix) {
      if !wanted.contains(old.identifier) {
        manager.stopMonitoring(for: old)
      } else if let circle = old as? CLCircularRegion {
        existing[circle.identifier] = circle
      }
    }

    defaults.set([centre.latitude, centre.longitude], forKey: "centre")
    forgetPlaces(keeping: Set(watched.map { $0.id }))

    for new in regions {
      if let old = existing[new.identifier],
        abs(old.center.latitude - new.center.latitude) < 0.000001,
        abs(old.center.longitude - new.center.longitude) < 0.000001,
        abs(old.radius - new.radius) < 1
      {
        manager.requestState(for: old)
      } else {
        // Replaces a region with the same identifier. Its state is requested
        // once monitoring has started.
        manager.startMonitoring(for: new)
      }
    }
    return watched.count
  }

  private func region(
    _ identifier: String, _ centre: CLLocationCoordinate2D, radius: CLLocationDistance
  ) -> CLCircularRegion {
    CLCircularRegion(
      center: centre, radius: min(radius, manager.maximumRegionMonitoringDistance),
      identifier: identifier)
  }

  /// Stops watching places not in `ids` and drops their visit and reminder.
  private func forgetPlaces(keeping ids: Set<String>) {
    for old in manager.monitoredRegions where old.identifier.hasPrefix(Self.placePrefix) {
      if !ids.contains(String(old.identifier.dropFirst(Self.placePrefix.count))) {
        manager.stopMonitoring(for: old)
      }
    }
    inside = inside.filter { ids.contains($0) }
    guard let arrival = arrival, !ids.contains(arrival.id) else { return }
    notifications.removePendingNotificationRequests(withIdentifiers: [Self.arrivalNotification])
    notifications.removeDeliveredNotifications(withIdentifiers: [Self.arrivalNotification])
    self.arrival = nil
    if Date() < arrival.due, let other = current {
      scheduleArrival(other)
    }
  }

  // MARK: - Location

  /// Calls `completion` with a location younger than `maxAge` seconds, or a new
  /// one, or nil after 10 seconds or a failure.
  private func locate(maxAge: TimeInterval, completion: @escaping (CLLocationCoordinate2D?) -> Void) {
    if let last = manager.location, -last.timestamp.timeIntervalSinceNow < maxAge {
      completion(last.coordinate)
      return
    }
    locationWaiters.append(completion)
    guard locationWaiters.count == 1 else { return }
    let timeout = DispatchWorkItem { [weak self] in
      self?.manager.stopUpdatingLocation()
      self?.finishLocating(nil)
    }
    locationTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
    manager.requestLocation()
  }

  private func finishLocating(_ coordinate: CLLocationCoordinate2D?) {
    locationTimeout?.cancel()
    locationTimeout = nil
    let waiters = locationWaiters
    locationWaiters = []
    waiters.forEach { $0(coordinate) }
  }

  /// The person left the perimeter: watch the places around where they are now.
  private func moveWatch() {
    var task = UIBackgroundTaskIdentifier.invalid
    let end: () -> Void = {
      if task != .invalid {
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
      }
    }
    task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
    locate(maxAge: 60) { [weak self] found in
      if let self = self, let centre = found ?? self.manager.location?.coordinate {
        self.register(around: centre)
      }
      end()
    }
  }

  // MARK: - Visits

  /// Ids of the places the person is in, the latest last.
  private var inside: [String] {
    get { defaults.stringArray(forKey: "inside") ?? [] }
    set { defaults.set(newValue, forKey: "inside") }
  }

  /// The place the person is in. One that goes quiet counts before a reminder place.
  private var current: Place? {
    let here = inside.compactMap { savedPlace($0) }
    return here.last { !$0.reminds } ?? here.last
  }

  /// The arrival reminder of the current visit and when it is delivered.
  private var arrival: (id: String, due: Date)? {
    get {
      guard let saved = defaults.dictionary(forKey: "arrival"),
        let id = saved["id"] as? String, let due = saved["due"] as? Date
      else { return nil }
      return (id, due)
    }
    set {
      if let value = newValue {
        defaults.set(["id": value.id, "due": value.due] as [String: Any], forKey: "arrival")
      } else {
        defaults.removeObject(forKey: "arrival")
      }
    }
  }

  private func enter(_ id: String) {
    guard !inside.contains(id), let place = savedPlace(id) else { return }
    let before = current
    inside.append(id)
    if before == nil || (before?.reminds == true && !place.reminds) {
      notifications.removeDeliveredNotifications(withIdentifiers: [Self.leftNotification])
      scheduleArrival(place)
    }
  }

  private func leave(_ id: String) {
    guard inside.contains(id) else { return }
    inside = inside.filter { $0 != id }
    guard let arrival = arrival else { return }
    let pending = Date() < arrival.due
    let left = savedPlace(id)
    if let other = current, !other.reminds || left?.reminds != false {
      // Still in an overlapping place. Do not name the one just left.
      if pending && arrival.id == id { scheduleArrival(other) }
      return
    }
    notifications.removePendingNotificationRequests(withIdentifiers: [Self.arrivalNotification])
    notifications.removeDeliveredNotifications(withIdentifiers: [Self.arrivalNotification])
    self.arrival = nil
    if !pending, let place = left, !place.reminds {
      notify(
        Self.leftNotification, title: "Left \(title(place))",
        body: "Check that Do Not Disturb is off.", trigger: nil)
    }
  }

  private func scheduleArrival(_ place: Place) {
    arrival = (place.id, Date().addingTimeInterval(Self.arrivalDelay))
    notify(
      // The iOS 27 automation in iphone_setup_screen.dart looks for "Arrived at".
      // A reminder place must not start it.
      Self.arrivalNotification,
      title: place.reminds ? "You are at \(title(place))" : "Arrived at \(title(place))",
      body: place.reminds ? "Remember to switch to silent." : "Tap to turn on Do Not Disturb.",
      trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.arrivalDelay, repeats: false))
  }

  private func notify(
    _ identifier: String, title: String, body: String, trigger: UNNotificationTrigger?
  ) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    notifications.add(
      UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
  }

  private func savedPlace(_ id: String) -> Place? {
    places.first { $0.id == id }
  }

  // Dart sends a title for unnamed places; this only covers an empty one.
  private func title(_ place: Place) -> String {
    place.name.isEmpty ? "a place of worship" : place.name
  }

  // MARK: - Notification tap

  /// A tap can start the app, and a URL can only be opened once it is active.
  func runShortcutWhenActive() {
    openShortcutWhenActive = true
    if UIApplication.shared.applicationState == .active { didBecomeActive() }
  }

  @objc private func didBecomeActive() {
    guard openShortcutWhenActive else { return }
    openShortcutWhenActive = false
    open("shortcuts://run-shortcut?name=Silent%20Pray")
  }

  // MARK: - Storage

  private var savedCentre: CLLocationCoordinate2D? {
    guard let pair = defaults.array(forKey: "centre") as? [Double], pair.count == 2 else {
      return nil
    }
    return CLLocationCoordinate2D(latitude: pair[0], longitude: pair[1])
  }

  private func placesFile() throws -> URL {
    try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent("places.json")
  }

  private func savePlaces() throws {
    var url = try placesFile()
    try JSONEncoder().encode(places).write(to: url, options: .atomic)
    // Set after every write: an atomic write makes a new file.
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }

  // MARK: - CLLocationManagerDelegate

  func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
    manager.requestState(for: region)
  }

  func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
    if region.identifier.hasPrefix(Self.placePrefix) {
      enter(String(region.identifier.dropFirst(Self.placePrefix.count)))
    }
  }

  func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
    if region.identifier == Self.perimeterID {
      moveWatch()
    } else if region.identifier.hasPrefix(Self.placePrefix) {
      leave(String(region.identifier.dropFirst(Self.placePrefix.count)))
    }
  }

  func locationManager(
    _ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion
  ) {
    if region.identifier == Self.perimeterID {
      // Only with a fresh location outside the circle, so this cannot loop.
      if state == .outside, let circle = region as? CLCircularRegion,
        let last = manager.location, -last.timestamp.timeIntervalSinceNow < 300,
        !circle.contains(last.coordinate)
      {
        register(around: last.coordinate)
      }
    } else if region.identifier.hasPrefix(Self.placePrefix) {
      let id = String(region.identifier.dropFirst(Self.placePrefix.count))
      if state == .inside {
        enter(id)
      } else if state == .outside {
        leave(id)
      }
    }
  }

  // ponytail: a region that fails after "configure" replied is only visible as a
  // lower "watching" count; hold the reply for every region if that matters.
  func locationManager(
    _ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error
  ) {
    NSLog("Silent Pray could not watch a region: %@", error.localizedDescription)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    finishLocating(locations.last?.coordinate)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finishLocating(nil)
  }
}
