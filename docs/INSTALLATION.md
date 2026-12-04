# Installing Gigvanta on your iPhone

Gigvanta is installed from source with Xcode, the same way as any personal iOS app.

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

Xcode resolves the packages automatically: the local `Packages/DashProfitCore` (no third-party dependencies) and Google's Mobile Ads and User Messaging Platform SDKs, which serve the free plan's ads (see [MONETIZATION.md](MONETIZATION.md)).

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

  Everything except **Live Scan** keeps working: shortcuts, Siri, notifications, history and statistics. Gigvanta detects that the App Group is missing and shows that in the Live Scan screen.
- Free accounts are limited in how many App IDs they can create per week. If Xcode complains, wait or reuse a prefix you already registered.

## 3. Run on your iPhone

1. Connect the iPhone by cable (or over the same Wi-Fi after the first pairing), unlock it, and tap **Trust**.
2. On iOS 16 and later, turn on **Settings › Privacy & Security › Developer Mode** and restart when asked.
3. In Xcode, choose the **Gigvanta** scheme and your iPhone, then press **Run** (⌘R).
4. With a free account, the first launch is blocked until you trust the developer: **Settings › General › VPN & Device Management › your Apple ID › Trust**.

## 4. First launch

1. When Gigvanta asks to send notifications, tap **Allow**. If you missed it, tap **Allow notifications** on the Dashboard.
2. Open **Settings › Back Tap and Action Button Setup** and create the "Scan Offer" shortcut ([details](SHORTCUTS.md)).
3. Optional: add your **areas** (Settings › Return Trips and Areas) so Gigvanta can estimate the drive back after a drop-off.
4. Optional: review **Requirements** and **Targets and Costs**. The defaults are a $1.50/mi minimum, $5.00 minimum payout, $2.00/mi preferred, $22/hr target, $18/hr minimum and $0.35/mi vehicle cost.
5. Try **Dashboard › Try a Sample** to see the full on-device pipeline on a built-in sample screen.

## Optional: Time Sensitive notifications

To let ACCEPT notifications break through a Focus, add the **Time Sensitive Notifications** capability to the Gigvanta target (Signing & Capabilities › + Capability). This adds `com.apple.developer.usernotifications.time-sensitive` to `Config/DashProfit.entitlements`. Then turn on **Settings › Notifications › Time Sensitive for ACCEPT** in Gigvanta and allow it in iOS Settings. Without the capability, iOS delivers these as normal notifications.

## Optional: Live Scan

Live Scan needs the App Group (paid account, or a free account that accepts it). In Gigvanta, open **Dashboard › Live Scan (Beta)**, tap the record button, choose **Gigvanta Live Scan** and **Start Broadcast**. Read the limitations on that screen and in [FEASIBILITY.md](FEASIBILITY.md#live-scan-replaykit-broadcast-extension) first.

## Without a Mac: sideload from a Windows PC or an older Mac

GitHub Actions builds Gigvanta on Apple's tools for you, and you install it with **Sideloadly**, signed with your own free Apple ID.

1. **Get the app file.** On GitHub, open the repository's **Actions** tab, open the latest successful **CI** run for your branch, and download **Gigvanta-ipa** under *Artifacts* (you must be signed in to GitHub). Unzip it to get `Gigvanta.ipa`.
2. **Install Sideloadly** from its official site, sideloadly.io, and follow its setup notes. On Windows, it needs iTunes from Apple's website, not the Microsoft Store version.
3. **Connect the iPhone** by USB, unlock it and tap **Trust**.
4. In Sideloadly, choose `Gigvanta.ipa`, enter your Apple ID and press **Start**. Sideloadly signs the app with a free developer certificate for your Apple ID and installs it. It asks for your Apple ID password and code; you may prefer a secondary Apple ID for this.
5. On the iPhone, trust the developer: **Settings › General › VPN & Device Management ›** your Apple ID **› Trust**.
6. Turn on **Settings › Privacy & Security › Developer Mode**, restart, and confirm.
7. Open Gigvanta and continue with [First launch](#4-first-launch).

Limits of a free Apple ID:

- The app **stops opening after 7 days**. Install it again with Sideloadly (your settings and history are kept), or use Sideloadly's automatic refresh.
- At most 3 sideloaded apps at a time, and 10 new app IDs per week.
- The build has no App Group, so **Live Scan is unavailable**. The shortcut, Back Tap, Siri, notifications, history and statistics all work.
- App Store purchases can't work in a sideloaded app, so this build has **Pro unlocked**. To see the free plan, turn on **Settings › Gigvanta Pro › Preview as Free**. Its ads are Google's test ads.

The build uses the bundle ID `io.github.<GitHub owner>.dashprofit` so it doesn't clash with other people's apps. Until Gigvanta is installed, you can use the [Quick Offer Check shortcut](QUICK_SHORTCUT.md), which needs no install.

## Building without a device

```sh
xcodebuild build -project DashProfit.xcodeproj -scheme DashProfit \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

Shortcuts, Back Tap, the Action Button, Live Scan and real notifications need a physical iPhone. See [TESTING.md](TESTING.md).
