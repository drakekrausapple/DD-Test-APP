# Permissions and privacy

DashProfit asks for as little as possible, and only when a feature needs it.

| Permission | When it is requested | Why | If you say no |
|---|---|---|---|
| **Notifications** | On first launch (later: Dashboard › Allow notifications, or Settings › Notifications) | Shows results over the Dasher app | Results still appear in DashProfit and as the Shortcut's output. Use *Analyze Offer Screenshot and Show Result* to see them in a Shortcuts banner. |
| **Time Sensitive** (optional) | Only if you enable it and the app has the capability | Lets ACCEPT alerts break through Focus | Normal notifications |
| **Location – While Using** | Only when you tap *Use My Current Location* while placing an area or hotspot | Centers the map pin | Place the pin by tapping the map |
| **Shortcut sharing prompt** | First time the shortcut runs | iOS asks whether the shortcut may send the screenshot to DashProfit | The shortcut can't hand over the screenshot |
| **Screen broadcast** | Each time you start Live Scan | iOS shows its own broadcast prompt and recording indicator | Live Scan isn't used |

DashProfit does **not** request access to Photos (the system photo picker doesn't need it), the camera, the microphone (Live Scan disables the microphone button), contacts, tracking or background location.

## Notifications in detail

- **Categories:** offer results have *I Accepted It* / *I Declined It* actions. These only label DashProfit's own history for statistics; nothing is sent to DoorDash. Verification requests have *Verify Details*, which opens the app.
- **Duplicates:** an identical offer within the duplicate window (180 s by default) produces no second notification.
- **Only keep the latest:** older DashProfit offer notifications are removed when a new one arrives (can be turned off).
- **Focus modes:** iOS may silence DashProfit. Allow it in *Settings › Focus › (your focus) › Apps*, or use Time Sensitive.
- **Permission failures:** if iOS refuses a notification (permission off, not yet asked, or an error), DashProfit falls back to text. *Analyze Offer Screenshot* shows the result and the reason as an alert instead, and the Dashboard shows the latest result with the same reason.

### Enabling Time Sensitive

1. In Xcode › DashProfit target › Signing & Capabilities › **+ Capability** › **Time Sensitive Notifications**.
2. Rebuild and install.
3. In DashProfit › Settings › Notifications, turn on **Time Sensitive for ACCEPT**.
4. In iOS Settings › Notifications › DashProfit, keep **Time Sensitive Notifications** on.

## Data stored on the iPhone

| Data | Where | Kept for |
|---|---|---|
| Analyzed offers, with the recognized text for verification | SwiftData store in the app container | 90 days by default (7 days to forever) |
| Logged deliveries, restaurant waits and ratings | SwiftData | Until you delete them |
| Settings, latest result, duplicate fingerprints | App Group `UserDefaults` | Until reset |
| Screenshots | Not stored by default. With *Keep screenshots* on, a reduced JPEG in Application Support, excluded from backups, deleted with its history entry | Same as history |
| Live Scan frames | Never stored. Processed in memory only | — |
| Geocoding cache (only if *Look up destinations* is on) | App Group `UserDefaults` | Until reset |

**Network:** the only optional network use is *Look up destinations*, off by default. It sends the destination text from the offer to Apple's geocoder. Everything else works offline. DashProfit has no analytics, no tracking and no server of its own.

**Delete everything:** Settings › Data › Reset Everything, or delete the app.
