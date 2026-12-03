# Testing

## Test suites

| Suite | Runs on | What it covers |
|---|---|---|
| `Packages/DashProfitCore/Tests` (122 tests) | macOS or Linux: `swift test --package-path Packages/DashProfitCore` | Decision engine (hard requirements, exact thresholds such as $1.50/mi vs $1.4983/mi, score anchors, weight redistribution, caps, confidence, special orders, return trips, time model), OCR text parser (payout vs miles vs minutes, stacked totals, shopping, add-ons, distracting numbers, non-offer screens, low confidence → VERIFY), restaurant learning (name normalization, weighted median, half-life, shrinkage, Avoid), Decimal parsing and display rounding, notification text and filtering, duplicate fingerprints and window, Live Scan screen-change detector |
| `DashProfitTests` (22 tests) | iOS Simulator: `xcodebuild test` | **Real Vision OCR** on sample offer screens rendered at iPhone resolution, the full pipeline with timings, blank and invalid images, image downsampling, App Group storage (defaults, corrupt data, atomic duplicate check, inbox), duplicate handling per source, the notification fallback, SwiftData repository (upsert, decisions, deliveries teaching restaurant waits, Avoid → DECLINE, retention, inbox import), screenshot storage |
| `dashprofit-cli samples` | macOS or Linux | Evaluates the 16 [sample offers](SAMPLE_OFFERS.md) and checks each against its expected verdict |

CI (`.github/workflows/ci.yml`) runs the core tests on Linux, then on macOS 15: the core tests again, the app build and tests on an iPhone simulator, and an unsigned device build. Compiler errors are turned into annotations on the commit.

## Verification status of this version

| Check | Status |
|---|---|
| Core package builds (Swift 6.3, Linux) | ✅ Passed |
| Core tests: 122 | ✅ All passed, 0 failures |
| Sample offers: 16 | ✅ All give the expected verdict |
| App, extension and test sources: Swift syntax check (`swiftc -parse`) | ✅ No errors |
| App and extension compiled against the iOS SDK | ⏳ **Not run yet.** Needs macOS and Xcode. It runs in CI once the branch is pushed |
| `DashProfitTests` on the iOS Simulator | ⏳ **Not run yet.** Same reason |
| Anything on a physical iPhone | ⏳ **Not run.** See the checklist below |

The development environment was Linux, which has no iOS SDK. The iOS-specific code (SwiftUI, Vision, App Intents, SwiftData, UserNotifications, ReplayKit) was written against the documented iOS 17 APIs and syntax-checked, but it has **not been compiled**. Expect possible compile fixes on the first Xcode build.

## Physical iPhone checklist

These can't be tested in a simulator or in CI. Each item says what to check and what "pass" means.

### Capture

- [ ] **Shortcut from the Dasher app.** With a real offer on screen, run *Check Offer* from Back Tap. Pass: a notification within about 1–2 s, and the Dasher app stays in front.
- [ ] **Share prompt.** On the first run, iOS asks to share the screenshot. After *Always Allow*, later runs don't ask.
- [ ] **Back Tap** (Double and Triple) with your case and phone mount, including false triggers while driving.
- [ ] **Action Button** (iPhone 15 Pro and later).
- [ ] **Siri**: "Check Offer" (runs the shortcut), "Check an offer in DashProfit" (asks for payout and miles), "What was my last offer in DashProfit".
- [ ] **Share sheet** shortcut from a screenshot thumbnail and from Photos.
- [ ] **Import Screenshot** (photo picker) and **Paste** in the app.

### Recognition on real offers

- [ ] **Real Dasher screens.** Collect 20 or more screenshots of real offers: single, stacked, shopping, add-on, long distance, plus screens with distracting numbers (ratings, earnings, timers). Pass: payout and miles correct on every screen. VERIFY is acceptable when the screen is unclear; a confident wrong value is a failure.
- [ ] **Recognized text.** For each failure, save the *Recognized text* from History. The parser can be improved from it.
- [ ] **Latency.** The Dashboard shows *Analyzed on this iPhone in … ms* (decode, OCR, analysis) for the latest screenshot. Target: under 1 s on a recent iPhone with *Accurate* recognition; also try *Fast*. That figure excludes the time Shortcuts needs to take the screenshot and launch the action, so also time the whole trip from Back Tap to banner.
- [ ] **Dark and light mode** screenshots of the Dasher app, and different text sizes.

### Notifications

- [ ] A banner appears over the Dasher app, the *I Accepted It* / *I Declined It* actions update History, and *Verify Details* opens the verification screen.
- [ ] **Focus.** In Driving Focus, check that DashProfit is silenced unless allowed. With the Time Sensitive capability added, check that ACCEPT results break through.
- [ ] **Only keep the latest** removes the previous DashProfit banner.
- [ ] **Permission off.** Results still appear in the app and in the shortcut's output, with an explanation.
- [ ] **Duplicates.** Trigger twice on the same offer. Pass: one notification; the second run says "Already analyzed".

### Live Scan (beta)

- [ ] The broadcast starts from the Live Scan screen and *DashProfit Live Scan* is listed.
- [ ] **Capture protection.** Does the Dasher app's offer screen arrive as real pixels or as black frames? This decides whether Live Scan can work at all.
- [ ] **Memory.** Broadcast extensions are limited to about 50 MB. Run Live Scan for 30 minutes or more with offers arriving; check in Xcode › Debug Navigator that the extension stays under the limit and isn't killed.
- [ ] **Battery and heat** over an hour, compared with the Back Tap shortcut.
- [ ] **False positives** from map, earnings and chat screens; one notification per offer, not per frame.

### Installation and data

- [ ] **Free Apple ID.** Can the App Group be signed? If not, `NoAppGroup.entitlements` builds and everything except Live Scan works.
- [ ] **Location.** The prompt appears only after tapping *Use My Current Location* in the area or hotspot editor.
- [ ] **Look up destinations** works with a network connection and is skipped offline without errors.
- [ ] **Upgrade.** Install a new build over an old one: settings and history are kept.

## Running the app tests yourself

```sh
xcodebuild test -project DashProfit.xcodeproj -scheme DashProfit \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

The OCR tests render the built-in sample screens (`SampleScreens` in the core package) at 1179×2556 and run real Vision text recognition on them. In the app, **Dashboard › Try a Sample** runs the same path.
