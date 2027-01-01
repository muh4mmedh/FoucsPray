# Silent Pray: app design

Status: approved. Android and iPhone are built together (user's decision, 2026-12-31).
Project folder: `C:\MINE\SlientPray`

## What it is for

Phones ring during prayers. The user picks a religion, sees its places of worship on a map, and the phone goes quiet when they are inside one.

## What the user sees

1. **Religion:** Islam, Christianity, Buddhism or Hinduism (Tamil temples). One at a time, changeable later.
2. **Permissions:** a plain explanation, then the location request. "Always" access is needed to work while the app is closed. Android also needs Do Not Disturb access for the silent and Do Not Disturb modes.
3. **Map:** the user's position and nearby places for the chosen religion only. Tap a place to turn it off. Hold the map to add a missing place.
4. **Settings:** vibrate, silent or Do Not Disturb.
5. **Arriving:** switches after a stay of a minute or two, so driving past does not trigger it.
6. **Leaving:** the earlier sound setting returns. If the user changed the sound by hand while inside, the app leaves it alone.

## Android and iPhone differ

| | Android | iPhone |
|---|---|---|
| Switching | Automatic | iOS 27 or newer: automatic after a one-time setup. Older: one tap on the arrival notification |
| Modes | Vibrate, silent, Do Not Disturb | Do Not Disturb only |
| Leaving | Automatic | The Shortcut turns Do Not Disturb off when the person leaves, and the app sends a reminder to check |
| Places watched at once | All of them, by a small service that checks the location | Up to 20 |

No public Apple way for an app to change silent mode or Do Not Disturb was found, and no configuration profile setting for it. On iOS 27 or newer, a Shortcuts automation can start from the app's own "Arrived at" notification and turn Do Not Disturb on, so the user sets it up once for all places. This comes from published guides and is not yet tested with this app on an iPhone. On older versions, a location schedule under Settings, Focus makes a place visited often automatic. The app watches the nearest places and refreshes the list as the user moves.

## Approaches

- **One shared Flutter app (builder's pick):** one set of screens for both phones, with small native parts for location and sound.
- **React Native:** also shared, but the native parts are the hard part of this app and it does not make them easier.
- **Two separate native apps:** the most control, and twice the work.

## Builder's calls

- **Places:** OpenStreetMap data packed inside the app, so finding places works offline and sends no location to a server. Credit OpenStreetMap in the app (its licence requires it).
- **Map background:** from a provider that allows app use. OpenStreetMap's own public map server is not meant for this. The provider can see which area is being viewed.
- **Privacy:** no account. Religion, added places and location history stay on the phone.
- **Versions:** Android 7 or newer, and iOS 15.5 or newer because the map needs it.
- **Google Play services:** needed on Android for arrival detection, so recent Huawei phones are not covered at first.

## Not in the first version

Prayer times, accounts, sharing added places with other users, more than one religion at a time.

## Added in 0.2

A circle shows where each place goes quiet, and its size can be changed per place. The nearest place is always shown, with directions. Other religions' places can go quiet too, or send a reminder on arrival (on by default). Android asks for the position at least once a minute, because Google's location service can answer longer requests much later.

## Known limits

- Counts for Sri Lanka on 2026-12-31: Buddhist 5,088, Hindu 2,117, Christian 909, Muslim 546, and 676 with no religion recorded, which are left out. The mosque count looks low.
- Building for iPhone needs macOS, so GitHub Actions builds it on a cloud Mac. Installing on an iPhone and publishing need an Apple developer account.
- Google reviews apps that use location in the background before they can go on the Play Store.

## Open

- Launch country. Sri Lanka is a guess.
