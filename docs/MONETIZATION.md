# Gigvanta Pro, ads and App Store setup

Gigvanta has a free plan with ads and a Pro subscription. This guide covers what each plan includes, how the build is set up, and the steps that need your own accounts (App Store Connect, AdMob). None of those steps can be done from the code.

## Free and Pro

Everything the app did before Pro existed stays free. Nothing that is free today will be locked later.

| Feature | Free | Pro |
| --- | --- | --- |
| Offer screenshot analysis, notifications, Back Tap / Action Button, Live Scan | ✓ | ✓ |
| Offer history, offer statistics, restaurant insights (waits used in analysis) | ✓ | ✓ |
| Dashboard, goals and goal notifications, personal records | ✓ | ✓ |
| Logging earnings (any platform) and expenses | ✓ | ✓ |
| Mileage: start and end trips yourself, add trips by hand, classify one trip at a time | ✓ | ✓ |
| Insights summary, platforms and weekly trend for the last 7 or 30 days | ✓ | ✓ |
| Reports for a day, week or month, and Share Summary | ✓ | ✓ |
| Export All Data (Settings › Data) | ✓ | ✓ |
| Recommendations, best hours and best days | Watch an ad: 1 hour | ✓ |
| Insights over 90 days or all time | Watch an ad: 1 hour | ✓ |
| Restaurant and store details in Insights | Watch an ad: 1 hour | ✓ |
| Historical hotspot map | Watch an ad: 1 hour | ✓ |
| Yearly and custom-range reports | | ✓ |
| CSV export of a report period | | ✓ |
| Weekly summary and Monday reminder | | ✓ |
| Automatic trip detection, classify many trips at once | | ✓ |
| No ads | | ✓ |

Rewarded unlocks last one hour, stack up to three hours, and are limited to three a day. They are in-app benefits only, never cash.

## Ads: where and when

- **Banners** appear only at the end of Insights, Reports, and the Earnings and Expenses lists. These are screens about past results.
- **Rewarded ads** play only when the driver taps "Watch an Ad to Unlock for 1 Hour". There are no interstitials and no ads that play on their own.
- **Never shown:** to Pro users, while a mileage trip is recording, while an offer is being analyzed or its result, verification or entry screen is open, and for three minutes after an offer check (`AdPolicy` in DashProfitCore, covered by tests).
- **Notifications are never touched.** Ads live only inside the app, so the screenshot shortcut and offer notifications work exactly as before.
- **Consent comes first.** Nothing from Google loads until a screen with an ad first opens. Then Google's consent form appears (only where the law requires it), then the iOS tracking prompt, then the SDK starts.

## Sideload builds (your own iPhone)

The `Gigvanta-ipa` built by GitHub Actions is compiled with `DASHPROFIT_OWNER_BUILD`:

- **Pro is unlocked.** App Store purchases can't work in a sideloaded app, so there would otherwise be no way to use Pro on your phone.
- **You can still preview the free plan.** Settings › Gigvanta Pro › **Preview as Free** shows the locks, the rewarded-ad button and the banners.
- **Ads are test ads**, because the build uses Google's sample IDs. They're labeled "Test Ad" and earn nothing.

App Store builds never set this flag. `Config/Signing.xcconfig` leaves `DASHPROFIT_EXTRA_CONDITIONS` empty.

## App Store Connect: subscriptions

You need a paid Apple Developer Program membership ($99/year).

1. **Sign the Paid Apps agreement.** In App Store Connect › Business, sign it and fill in banking and tax details. Subscriptions can't be tested in TestFlight or sold until this is done.
2. **Create the app.** In Apps › +, use your bundle ID (`<your prefix>.dashprofit`) and the name **Gigvanta**, or another name if it's taken.
3. **Create the subscription group.** In your app › Monetization › Subscriptions, create a group named **Gigvanta Pro**.
4. **Add the two subscriptions.** Use exactly these product IDs, because the code looks for them:

   | Reference name | Product ID | Duration | Price |
   | --- | --- | --- | --- |
   | Pro Monthly | `dashprofit.pro.monthly` | 1 month | $4.99 (tier) |
   | Pro Yearly | `dashprofit.pro.yearly` | 1 year | $39.99 (tier) |

   Put both at the same level in the group. Switching between them then takes effect at the next renewal.
5. **Fill in each subscription.** Add a display name and description (e.g. "Gigvanta Pro Monthly", "All Pro features, billed monthly"), plus a review screenshot of the paywall (Settings › Gigvanta Pro). Free trials or introductory offers are optional. The paywall shows them automatically when the App Store reports one, and shows nothing otherwise.
6. **Set the privacy policy URL** in App Information. Apple requires a public web page. The in-app policy (Settings › Gigvanta Pro › Privacy Policy) is a good starting text.
7. **Submit the subscriptions with the app.** For the first version, attach them in the version page's "In-App Purchases and Subscriptions" section.

Prices are never hardcoded in the app. The paywall shows the App Store's localized prices, and computes the yearly saving from them.

### Testing purchases

- **In Xcode (Mac):** the shared scheme uses `DashProfitTests/DashProfit.storekit`, so purchases work in the Simulator without an account. Use Debug › StoreKit › Manage Transactions to refund, expire or approve Ask to Buy.
- **Unit tests:** `StoreKitTests` runs against the same file with `SKTestSession`. It covers loading products, purchase, the offline cache, expiry, refund and Ask to Buy.
- **Sandbox (device):** create a Sandbox tester in App Store Connect › Users and Access, and sign in on the iPhone under Settings › App Store › Sandbox Account. Then install a build signed with your team. A free-Apple-ID sideload can't buy.
- **TestFlight:** purchases are free and renew on Apple's accelerated test schedule.

## AdMob

1. **Create the account.** Sign up at admob.google.com and add an iOS app. Leave it unlinked from the App Store until the app is live.
2. **Create two ad units:** a **Banner** (used as an anchored adaptive banner) and a **Rewarded** unit. Set the rewarded unit's reward to 1 item "unlock". The app ignores the amount; it grants a fixed one-hour unlock.
3. **Add your IDs.** Put them in `Config/Signing.xcconfig` (or `Config/Signing.local.xcconfig`, which git ignores):
   ```
   DASHPROFIT_ADMOB_APP_ID = ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY
   DASHPROFIT_ADMOB_BANNER_ID = ca-app-pub-XXXXXXXXXXXXXXXX/ZZZZZZZZZZ
   DASHPROFIT_ADMOB_REWARDED_ID = ca-app-pub-XXXXXXXXXXXXXXXX/WWWWWWWWWW
   ```
   Leave a unit ID empty to turn that kind of ad off.
4. **Set up consent messages.** In Privacy & messaging, create:
   - A **European regulations (GDPR)** message.
   - A **US state regulations** message, if you serve those states.
   - An **IDFA explainer** message, shown before the iOS tracking prompt.
   Gigvanta shows them through Google's UMP SDK. It also offers Settings › Ad Privacy Choices whenever Google says the choice must stay reachable.
5. **Publish `app-ads.txt`.** It goes on the developer website listed in App Store Connect; AdMob shows the exact line to use.
6. **Expand the SKAdNetwork list.** `SKAdNetworkItems` in `Config/DashProfit-Info.plist` contains Google's ID (`cstr6suwn9.skadnetwork`). Google's iOS quick-start page has the full list of third-party buyer IDs, which can improve fill.
7. **Don't click your own live ads.** Keep the sample IDs during development, or add your iPhone as a test device in AdMob.

## App Store privacy label

Gigvanta's own code collects nothing: all data stays on the iPhone. The free plan's Google Mobile Ads SDK does collect data. Declare what Google lists in its "data disclosure" guide for the Google Mobile Ads SDK. Typically that is:
- Device ID (the advertising identifier, when tracking is allowed)
- Coarse location from the IP address
- Product interaction, advertising data, crash and performance data

These are used for third-party advertising and analytics, and the Device ID for tracking. The privacy manifests (`DashProfit/PrivacyInfo.xcprivacy`, `DashProfitBroadcast/PrivacyInfo.xcprivacy`) declare the app's own API use; Google's SDKs include their own.

## App Store submission checklist

- [ ] Paid Apps agreement, banking and tax complete
- [ ] App name available; bundle ID registered; Signing.xcconfig has your team and prefix
- [ ] Both subscriptions created, filled in and attached to the version
- [ ] Real AdMob app and unit IDs in the xcconfig, and the UMP messages published
- [ ] `DASHPROFIT_EXTRA_CONDITIONS` empty (no owner build)
- [ ] Privacy policy URL and support URL set; privacy label filled in as above
- [ ] App Review notes explain:
  - The app is advisory: it reads screenshots the driver takes, never automates or connects to delivery apps, and never collects platform logins.
  - How to try it: Settings › Help › Sample Offers, or Enter an Offer / import a screenshot on the Dashboard.
  - Location is used for mileage. Background location is used only while a trip records, or for automatic trips (Pro), which the driver turns on.
- [ ] Screenshots for 6.9" and 6.5" iPhones, showing the analysis, dashboard, mileage and insights
- [ ] Every item in docs/TESTING.md's physical-iPhone checklist passed on a device
- [ ] No trademarked names or logos of delivery platforms in the app name, icon or screenshots (names in descriptive text, like "works with DoorDash screenshots", should be kept factual)
