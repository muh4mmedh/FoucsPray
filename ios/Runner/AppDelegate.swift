import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private lazy var monitor = QuietMonitor()
  private var channel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Both must happen before launch ends, also when iOS starts the app in the
    // background: region events and notification taps are delivered right after.
    UNUserNotificationCenter.current().delegate = self
    _ = monitor
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "silent_pray/quiet",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      self?.monitor.handle(call, result: result)
    }
    self.channel = channel
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let identifier = notification.request.identifier
    if identifier == QuietMonitor.arrivalNotification || identifier == QuietMonitor.leftNotification {
      completionHandler([.banner, .list, .sound])
    } else {
      super.userNotificationCenter(
        center, willPresent: notification, withCompletionHandler: completionHandler)
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let identifier = response.notification.request.identifier
    if identifier == QuietMonitor.arrivalNotification
      || identifier == QuietMonitor.leftNotification
    {
      if identifier == QuietMonitor.arrivalNotification
        && response.actionIdentifier == UNNotificationDefaultActionIdentifier
      {
        DispatchQueue.main.async { self.monitor.runShortcutWhenActive() }
      }
      completionHandler()
    } else {
      super.userNotificationCenter(
        center, didReceive: response, withCompletionHandler: completionHandler)
    }
  }
}
