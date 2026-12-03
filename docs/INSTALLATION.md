# Installing DashProfit on your iPhone

DashProfit is installed from source with Xcode, the same way as any personal iOS app.

## Requirements

- A Mac with **Xcode 16 or later**. The project uses Xcode 16's folder-synchronized project format.
- An iPhone with **iOS 17 or later**: SwiftData, the iOS 17 App Intents features and MapKit for SwiftUI need it.
- An Apple ID. A free account works with the limits listed below. A paid Apple Developer Program membership ($99/year) removes them.

## 1. Get the code

```sh
git clone https://github.com/drakekrausapple/DD-Test-APP.git
cd DD-Test-APP
open DashProfit.xcodeproj
```

Xcode resolves the local Swift package `Packages/DashProfitCore` automatically. It has no third-party dependencies.

## 2. Set your team and bundle ID

Edit `Config/Signing.xcconfig`, or create `Config/Signing.local.xcconfig` (git ignores it) with:

```
DEVELOPMENT_TEAM = ABCDE12345            // Xcode › Settings › Accounts › your team › Team ID
DASHPROFIT_BUNDLE_ID_PREFIX = com.yourname
```

The bundle IDs become `com.yourname.dashprofit` (app), `com.yourname.dashprofit.broadcast` (Live Scan) and `com.yourname.dashprofit.tests`. The App Group is `group.com.yourname.dashprofit`.

With automatic signing, Xcode creates the App IDs and App Group the first time you build for a device.

### Free Apple ID ("Personal Team")

- Apps signed with a free account expire after **7 days**. Re-run from Xcode to renew.
- If signing fails with an error about **App Groups** (or "Personal development teams do not support the App Groups capability"), use the entitlements file without App Groups:

  ```
  DASHPROFIT_APP_ENTITLEMENTS = Config/NoAppGroup.entitlements
  DASHPROFIT_EXTENSION_ENTITLEMENTS = Config/NoAppGroup.entitlements
  ```

  Everything except **Live Scan** keeps working: shortcuts, Siri, notifications, history and statistics. DashProfit detects that the App Group is missing and shows that in the Live Scan screen.
- Free accounts are limited in how many App IDs they can create per week. If Xcode complains, wait or reuse a prefix you already registered.

## 3. Run on your iPhone

1. Connect the iPhone by cable (or over the same Wi-Fi after the first pairing), unlock it, and tap **Trust**.
2. On iOS 16 and later, turn on **Settings › Privacy & Security › Developer Mode** and restart when asked.
3. In Xcode, choose the **DashProfit** scheme and your iPhone, then press **Run** (⌘R).
4. With a free account, the first launch is blocked until you trust the developer: **Settings › General › VPN & Device Management › your Apple ID › Trust**.

## 4. First launch

1. Tap **Allow notifications** on the Dashboard (or later in Settings › Notifications).
2. Open **Settings › Back Tap and Action Button Setup** and create the "Check Offer" shortcut ([details](SHORTCUTS.md)).
3. Optional: add your **areas** (Settings › Return Trips and Areas) so DashProfit can estimate the drive back after a drop-off.
4. Optional: review **Requirements** and **Targets and Costs**. The defaults are a $1.50/mi minimum, $5.00 minimum payout, $2.00/mi preferred, $22/hr target, $18/hr minimum and $0.35/mi vehicle cost.
5. Try **Dashboard › Try a Sample** to see the full on-device pipeline on a built-in sample screen.

## Optional: Time Sensitive notifications

To let ACCEPT notifications break through a Focus, add the **Time Sensitive Notifications** capability to the DashProfit target (Signing & Capabilities › + Capability). This adds `com.apple.developer.usernotifications.time-sensitive` to `Config/DashProfit.entitlements`. Then turn on **Settings › Notifications › Time Sensitive for ACCEPT** in DashProfit and allow it in iOS Settings. Without the capability, iOS delivers these as normal notifications.

## Optional: Live Scan

Live Scan needs the App Group (paid account, or a free account that accepts it). In DashProfit, open **Dashboard › Live Scan (Beta)**, tap the record button, choose **DashProfit Live Scan** and **Start Broadcast**. Read the limitations on that screen and in [FEASIBILITY.md](FEASIBILITY.md#live-scan-replaykit-broadcast-extension) first.

## Building without a device

```sh
xcodebuild build -project DashProfit.xcodeproj -scheme DashProfit \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

Shortcuts, Back Tap, the Action Button, Live Scan and real notifications need a physical iPhone. See [TESTING.md](TESTING.md).
