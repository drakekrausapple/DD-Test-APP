# Gigvanta

Gigvanta is a native iPhone app for delivery drivers. It reads a DoorDash offer and quickly tells you **ACCEPT**, **CONSIDER** or **DECLINE**, with the reasons, in a short notification you can read at a glance.

The code, Xcode project, targets and bundle identifiers keep the original working name, DashProfit, so existing installs keep their data and shortcuts. Everything a user sees says Gigvanta.

It is **advisory only**. It never taps Accept or Decline, never controls or reads the Dasher app directly, never logs in to DoorDash, never calls DoorDash's servers and never sends your screenshots anywhere. All text recognition and every calculation run on the iPhone, and the decision engine works offline.

```
ACCEPT — Excellent Offer
$9.50 | 4.0 mi | $2.38/mi
$28.50/hr estimated gross
$8.10 estimated net profit
```

## How an offer gets into Gigvanta

iOS does not let one app read another app's screen or notifications in the background (see [docs/FEASIBILITY.md](docs/FEASIBILITY.md)). Gigvanta uses only documented iOS features, from fastest to slowest:

| Method | What you do | Notes |
|---|---|---|
| **Back Tap / Action Button shortcut** (recommended) | Double-tap the back of the phone while an offer is on screen | Shortcuts takes a screenshot and passes it to Gigvanta's App Intent in the background; the result arrives as a notification. [Setup](docs/SHORTCUTS.md) |
| **Siri** | "Hey Siri, Scan Offer" (runs the same shortcut) or "Check an offer in Gigvanta" (Siri asks for the payout and miles) | Hands-free |
| **Share sheet** | Share a screenshot to the "Scan Offer" shortcut | [Setup](docs/SHORTCUTS.md#share-sheet) |
| **Import / paste a screenshot** | In Gigvanta: Import Screenshot or Paste | |
| **Manual entry** | Type the payout and miles (more fields are optional) | Always available |
| **Live Scan (beta, opt-in)** | Start an iOS screen broadcast to Gigvanta's own on-device extension | Notifies without any tap, but has limits that must be tested on your iPhone. [Details](docs/FEASIBILITY.md#live-scan-replaykit-broadcast-extension) |

## Features

- **On-device OCR** with Apple Vision. A layout-aware parser reads the payout, miles, restaurant(s), pickups and drop-offs, time or deliver-by, shopping/items, add-on and destination. Units decide what a number is, so minutes are never read as miles and miles never as dollars. If payout or mileage is uncertain, Gigvanta asks you to **verify** instead of guessing.
- **Deterministic decision engine** using `Decimal` money: effective $/mile including the drive back, vehicle cost, net profit, gross and net hourly, and a weighted 0–100 score. Hard requirements (default $1.50/mi minimum and $5.00 minimum payout) always override the score. See [docs/DECISION_ENGINE.md](docs/DECISION_ENGINE.md).
- **Return-trip intelligence** from your preferred and outlying areas and hotspots (keywords, ZIP codes or map locations).
- **Restaurant learning** from waits you record: recency-weighted median waits, your Fast/Average/Slow/Avoid ratings, and actual hourly pay per restaurant.
- **Special orders**: stacked, multi-pickup, shopping (item count), long distance and add-ons.
- **Notifications** with quick actions ("I Accepted It" / "I Declined It"), duplicate suppression, optional Time Sensitive delivery, and a fallback when notifications are off.
- **Four screens**: Dashboard, Offer History, Statistics and Settings. Dark mode by default with green, amber and red verdict colors. Statistics keep analyzed offers separate from the earnings you actually log.
- **Privacy**: screenshots are not kept unless you turn that on, history is pruned after 90 days by default, and location is used only when you tap "Use My Current Location".

## Repository layout

```
DashProfit.xcodeproj           Xcode 16 project (app, Live Scan extension, unit tests)
DashProfit/                    SwiftUI app: App, Intents, Persistence (SwiftData), Services, Views
Shared/                        Code shared by the app and the extension: Vision OCR, pipeline,
                               App Group storage, notifications, duplicate handling
DashProfitBroadcast/           ReplayKit broadcast upload extension (Live Scan)
DashProfitTests/               App tests run on the iOS Simulator (real OCR on rendered screens)
Packages/DashProfitCore/       Swift package with the engine, OCR text parser, restaurant learning,
                               statistics and notification text. Foundation only, so it also builds
                               and tests on macOS and Linux. Includes `dashprofit-cli`.
Config/                        Signing settings, Info.plists and entitlements
docs/                          Installation, Shortcuts, permissions, troubleshooting, testing
.github/workflows/ci.yml       CI: core tests on Linux; app build and tests on an iOS Simulator
```

## Quick start

1. You need a Mac with **Xcode 16 or later** and an iPhone with **iOS 17 or later**.
2. Open `DashProfit.xcodeproj`.
3. In `Config/Signing.xcconfig`, set `DEVELOPMENT_TEAM` and a unique `DASHPROFIT_BUNDLE_ID_PREFIX`. You can put them in `Config/Signing.local.xcconfig` instead, which git ignores.
4. Select your iPhone and press Run.
5. Allow notifications, then follow **Settings › Back Tap and Action Button Setup** in the app.

Full steps, including free Apple ID accounts, are in [docs/INSTALLATION.md](docs/INSTALLATION.md).

**No Mac?** GitHub Actions builds an installable `Gigvanta.ipa` on every push. Install it from a Windows PC with Sideloadly ([steps](docs/INSTALLATION.md#without-a-mac-sideload-from-a-windows-pc-or-an-older-mac)). For something you can use right away with no install at all, build the [Quick Offer Check shortcut](docs/QUICK_SHORTCUT.md).

## Tests

```sh
swift test --package-path Packages/DashProfitCore           # engine + parser (macOS or Linux)
swift run --package-path Packages/DashProfitCore dashprofit-cli samples
xcodebuild test -project DashProfit.xcodeproj -scheme DashProfit \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

See [docs/TESTING.md](docs/TESTING.md) for what each suite covers, the current verification status, and the **checklist of things that must be tested on a physical iPhone**.

## Documentation

- [Feasibility study: what iOS allows](docs/FEASIBILITY.md)
- [Installation](docs/INSTALLATION.md)
- [Shortcut, Back Tap, Action Button and share sheet setup](docs/SHORTCUTS.md)
- [Quick Offer Check: a no-install shortcut](docs/QUICK_SHORTCUT.md)
- [Permissions and privacy](docs/PERMISSIONS.md)
- [Decision engine](docs/DECISION_ENGINE.md)
- [Sample offers and their results](docs/SAMPLE_OFFERS.md)
- [Testing and physical-device checklist](docs/TESTING.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)

Gigvanta is an independent tool. It is not affiliated with or endorsed by DoorDash. Set it up so you never need to handle the phone while driving.
