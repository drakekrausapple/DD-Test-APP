# Testing

## Test suites

| Suite | Runs on | What it covers |
|---|---|---|
| `Packages/DashProfitCore/Tests` (191 tests) | macOS or Linux: `swift test --package-path Packages/DashProfitCore` | Decision engine (hard requirements, exact thresholds such as $1.50/mi vs $1.4983/mi, score anchors, weight redistribution, caps, confidence, special orders, return trips, time model), OCR text parser (payout vs miles vs minutes, stacked totals, shopping, add-ons, distracting numbers, non-offer screens, low confidence → VERIFY), restaurant learning (name normalization, weighted median, half-life, shrinkage, Avoid), Decimal parsing and display rounding, notification text and filtering, duplicate fingerprints and window, Live Scan screen-change detector; profit and net calculations, mileage (GPS filtering, trip detection, recovery), goals, milestones and records, analytics and confidence, hotspots, reports and CSV, entitlement resolution, rewarded unlocks and the ad policy |
| `DashProfitTests` (58 tests) | iOS Simulator: `xcodebuild test` | **Real Vision OCR** on sample offer screens rendered at iPhone resolution, the full pipeline with timings, blank and invalid images, image downsampling, App Group storage (defaults, corrupt data, atomic duplicate check, inbox), duplicate handling per source, the notification fallback, SwiftData repository (upsert, decisions, deliveries teaching restaurant waits, Avoid → DECLINE, retention, inbox import), screenshot storage; schema migration from version 1 with data kept, earnings/trips/expenses repository, interrupted-trip recovery, goal notifications (once per period, quiet after an offer check), Export All Data, StoreKit purchases with `SKTestSession` (products, purchase, offline cache, expiry, refund, Ask to Buy), rewarded unlocks, and ad placement rules with the built Info.plist IDs |
| `dashprofit-cli samples` | macOS or Linux | Evaluates the 16 [sample offers](SAMPLE_OFFERS.md) and checks each against its expected verdict |

CI (`.github/workflows/ci.yml`) runs the core tests on Linux, then on macOS 15: the core tests again, the app build and tests on an iPhone simulator, and an unsigned device build. Compiler errors are turned into annotations on the commit.

## Verification status of this version

| Check | Status |
|---|---|
| Core package: build and 191 tests on Linux (Swift 6.3) | ✅ All passed, 0 failures |
| Sample offers: 16 | ✅ All give the expected verdict |
| App and Live Scan extension compiled with Xcode 16.4 (iOS Simulator and device), with the Google Mobile Ads and UMP SDKs | ✅ Build succeeded |
| `DashProfitTests`: 58 tests on the iOS Simulator, including real Vision OCR, StoreKit and migration tests | ✅ All passed, 0 failures |
| Unsigned device build packaged as `Gigvanta.ipa` (app and extension) | ✅ Built by CI |
| Anything on a physical iPhone | ⏳ **Not run.** See the checklist below |

Everything above runs in CI on every push. What the simulator can't show (Back Tap, real Dasher screenshots, notifications over another app, Live Scan, battery) is in the checklist below.

## Physical iPhone checklist

These can't be tested in a simulator or in CI. Each item says what to check and what "pass" means.

### Capture

- [ ] **Shortcut from the Dasher app.** With a real offer on screen, run *Scan Offer* from Back Tap. Pass: a notification within about 1–2 s, and the Dasher app stays in front.
- [ ] **Share prompt.** On the first run, iOS asks to share the screenshot. After *Always Allow*, later runs don't ask.
- [ ] **Back Tap** (Double and Triple) with your case and phone mount, including false triggers while driving.
- [ ] **Action Button** (iPhone 15 Pro and later).
- [ ] **Siri**: "Scan Offer" (runs the shortcut), "Check an offer in Gigvanta" (asks for payout and miles), "What was my last offer in Gigvanta".
- [ ] **Share sheet** shortcut from a screenshot thumbnail and from Photos.
- [ ] **Import Screenshot** (photo picker) and **Paste** in the app.

### Recognition on real offers

- [ ] **Real Dasher screens.** Collect 20 or more screenshots of real offers: single, stacked, shopping, add-on, long distance, plus screens with distracting numbers (ratings, earnings, timers). Pass: payout and miles correct on every screen. VERIFY is acceptable when the screen is unclear; a confident wrong value is a failure.
- [ ] **Recognized text.** For each failure, save the *Recognized text* from History. The parser can be improved from it.
- [ ] **Latency.** The Dashboard shows *Analyzed on this iPhone in … ms* (decode, OCR, analysis) for the latest screenshot. Target: under 1 s on a recent iPhone with *Accurate* recognition; also try *Fast*. That figure excludes the time Shortcuts needs to take the screenshot and launch the action, so also time the whole trip from Back Tap to banner.
- [ ] **Dark and light mode** screenshots of the Dasher app, and different text sizes.

### Notifications

- [ ] A banner appears over the Dasher app, the *I Accepted It* / *I Declined It* actions update History, and *Verify Details* opens the verification screen.
- [ ] **Focus.** In Driving Focus, check that Gigvanta is silenced unless allowed. With the Time Sensitive capability added, check that ACCEPT results break through.
- [ ] **Only keep the latest** removes the previous Gigvanta banner.
- [ ] **Permission off.** Results still appear in the app and in the shortcut's output, with an explanation.
- [ ] **Duplicates.** Trigger twice on the same offer. Pass: one notification; the second run says "Already analyzed".

### Live Scan (beta)

- [ ] The broadcast starts from the Live Scan screen and *Gigvanta Live Scan* is listed.
- [ ] **Capture protection.** Does the Dasher app's offer screen arrive as real pixels or as black frames? This decides whether Live Scan can work at all.
- [ ] **Memory.** Broadcast extensions are limited to about 50 MB. Run Live Scan for 30 minutes or more with offers arriving; check in Xcode › Debug Navigator that the extension stays under the limit and isn't killed.
- [ ] **Battery and heat** over an hour, compared with the Back Tap shortcut.
- [ ] **False positives** from map, earnings and chat screens; one notification per offer, not per frame.

### Mileage tracking

- [ ] **Accuracy.** Record 5 or more trips while also noting the odometer. Pass: within about 3% of the odometer.
- [ ] **Background.** Start a trip, lock the phone and drive 15 minutes with other apps in front. Pass: the blue location indicator shows, and the trip keeps counting.
- [ ] **App closed by iOS.** Force-quit or reboot during a trip. Pass: on relaunch the trip resumes (recent) or asks to continue or end at the last reading (older).
- [ ] **Automatic trips (Pro).** With Always location, drive and park. Pass: a trip starts within the first few hundred meters and ends about 5 minutes after parking. Short hops under 0.2 mi are dropped.
- [ ] **Precise Location off.** Gigvanta asks for temporary precise location and explains why.
- [ ] **Battery** over a 4-hour shift with Precise vs Battery Saver tracking.
- [ ] **Delivery locations.** Log earnings while a trip records. Pass: after a few days the hotspot map shows areas.

### Earnings, goals and reports

- [ ] Goal notifications arrive once (quiet, no sound) and never within 3 minutes of an offer check.
- [ ] The Monday 9 AM weekly reminder opens the weekly summary.
- [ ] CSV exports open correctly in Numbers or Excel (dates, decimals, commas in restaurant names).
- [ ] A new day or week resets the Dashboard without reopening the app.

### Subscriptions (needs a paid developer account; see [MONETIZATION.md](MONETIZATION.md))

- [ ] With a Sandbox tester: buy monthly, then yearly. Pass: Pro unlocks at once, and the plan status shows the renewal date.
- [ ] Restore Purchases on a second device or after reinstalling.
- [ ] Cancel in Settings › Apple ID › Subscriptions. Pass: Pro stays until the period ends, then locks.
- [ ] Airplane mode: Pro keeps working until the cached expiration.
- [ ] Ask to Buy (child account): shows "waiting for approval", and unlocks when approved.

### Ads (free plan)

- [ ] **Owner build:** Settings › Gigvanta Pro › Preview as Free shows the locks, the rewarded-ad button and test banners. Turning it off removes them.
- [ ] **Consent.** In an EU region (or with UMP debug geography), Google's consent form appears the first time Insights opens, then the tracking prompt. In the US only the tracking prompt appears.
- [ ] **Placement.** Banners appear only at the end of Insights, Reports, Earnings and Expenses. They never appear on the Dashboard, offer results, Mileage or Settings.
- [ ] **Quiet times.** No banners while a trip records, and none for 3 minutes after an offer check.
- [ ] **Rewarded unlock.** Watching a full rewarded test ad unlocks insights for 1 hour. Closing it early unlocks nothing. After three unlocks in a day, the button explains the limit.
- [ ] **Notifications unaffected.** Offer notifications arrive exactly as before while browsing screens with ads.

### Installation and data

- [ ] **Free Apple ID.** Can the App Group be signed? If not, `NoAppGroup.entitlements` builds and everything except Live Scan works.
- [ ] **Location.** The prompt appears only when you start a trip, turn on automatic trips, or tap *Use My Current Location*.
- [ ] **Look up destinations** works with a network connection and is skipped offline without errors.
- [ ] **Upgrade.** Install a new build over an old one: settings, history, earnings, trips and expenses are kept (the store is backed up before a schema change).

## Running the app tests yourself

```sh
xcodebuild test -project DashProfit.xcodeproj -scheme DashProfit \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

The OCR tests render the built-in sample screens (`SampleScreens` in the core package) at 1179×2556 and run real Vision text recognition on them. In the app, **Dashboard › Try a Sample** runs the same path.
