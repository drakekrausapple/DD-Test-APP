# Troubleshooting

Start with the **Dashboard**. It shows the latest result, and, when a notification couldn't be shown, the reason. Its setup checklist shows whether notifications are allowed, whether you've opened the shortcut setup, and whether you've added areas.

## The shortcut

**"No screenshot was passed to DashProfit. Put “Take Screenshot” before this action."**
The *Screenshot* field of *Analyze Offer Screenshot* is empty. Open the shortcut, tap the field and choose the **Screenshot** variable from *Take Screenshot* (or **Shortcut Input** for the share-sheet version).

**A box asks for the payout (Cancel / Done) and nothing happens after Done.**
Back Tap is running DashProfit's built-in **Offer by Voice** shortcut (named *Check Offer* in builds before this change), which asks you to type the payout and miles. Build your own two-action **Scan Offer** shortcut ([SHORTCUTS.md](SHORTCUTS.md)) and pick that in Settings › Accessibility › Touch › Back Tap.

**The shortcut asks you to pick a file or a screenshot.**
The *Screenshot* field of *Analyze Offer Screenshot* isn't connected to *Take Screenshot*. Open the shortcut, tap the field and choose the **Screenshot** variable.

**iOS asks every time whether the shortcut may share the screenshot.**
Run the shortcut once from the Shortcuts app and choose **Always Allow**. If you chose *Allow Once* before, go to the shortcut's details (ⓘ) › Privacy and reset it.

**"DashProfit could not read that image."**
The image couldn't be decoded. This happens with unusual formats or a damaged file. Take a fresh screenshot.

**The DashProfit actions are missing in Shortcuts.**
Open DashProfit once after installing or updating it. iOS registers an app's actions on first launch. If they still don't appear, restart the iPhone.

**Back Tap does nothing.**
- Check Settings › Accessibility › Touch › Back Tap, and that the shortcut's name is selected (not just *Screenshot*).
- Thick or metal cases and some phone mounts make it unreliable. Try Triple Tap, or the Action Button on iPhone 15 Pro and later.
- Back Tap doesn't work while the screen is off.

**The shortcut runs, but I get nothing.**
DashProfit shows an alert with the result whenever iOS won't show its notification, so seeing nothing at all usually means the shortcut never reached DashProfit. Check that the Action Button or Back Tap is set to **Scan Offer** and that its *Screenshot* field is connected (see above). Then open DashProfit: the Dashboard shows the latest result, if there is one.

**The result appears as an alert instead of a notification.**
iOS isn't allowing DashProfit's notifications. The alert says why. Allow them in iOS Settings › Notifications › DashProfit, or tap **Allow notifications** on the Dashboard.

## Notifications

| What you see | Fix |
|---|---|
| Dashboard: "Notifications are not allowed…" | iOS Settings › Notifications › DashProfit › Allow Notifications |
| Dashboard: "Allow notifications in DashProfit…" | Tap **Allow notifications** on the Dashboard |
| Dashboard: "DashProfit notifications are turned off in Settings." | DashProfit › Settings › Notifications › *Send notifications* |
| Dashboard: "iOS could not show the notification: …" | An iOS error. Restart the iPhone; if it repeats, reinstall |
| The shortcut's result starts with "Already analyzed:" and no notification appears | Working as intended: the same offer was analyzed within the duplicate window (180 s by default, Settings › Scoring) |
| Only some verdicts notify | DashProfit › Settings › Notifications: the ACCEPT / CONSIDER / DECLINE / Verification switches |

The same explanations are added to the text that *Analyze Offer Screenshot* returns, so a *Show Result* or *Speak Text* step shows them too.

**The result shows on the Dashboard, but no banner appears while driving.**
A Focus mode (Driving, Do Not Disturb) is silencing DashProfit. Add DashProfit under *Settings › Focus › (Focus) › Apps*, or enable Time Sensitive ([PERMISSIONS.md](PERMISSIONS.md#enabling-time-sensitive)). Also check that *Banners* is on under iOS Settings › Notifications › DashProfit.

**I want results without notifications.** Use *Analyze Offer Screenshot and Show Result*, or add *Speak Text* after *Analyze Offer Screenshot* ([SHORTCUTS.md](SHORTCUTS.md)).

## Recognition (OCR)

**I often get "VERIFY — Check Offer Details".**
DashProfit asks you to verify instead of guessing when it isn't sure about the payout or the miles.
- Trigger the shortcut only when the whole offer card is visible: no Control Center, notification banner or keyboard over it.
- In Settings › Screenshots and Privacy, keep **Text recognition** on *Accurate*.
- iOS *Display Zoom* and very large text sizes can push parts of the offer off screen.
- The parser is built for **US English** offer screens with $ amounts and miles.
- In History, open the entry and look at **Recognized text**. It shows exactly what Vision read. If the payout or mileage is missing there, the screenshot didn't contain it legibly.

**A value was read wrong.**
Open the offer in History and tap **Correct Values and Re-analyze** (or **Verify Offer Details** for a VERIFY result). Correct the value; the result is recalculated right away. The parser only accepts a payout with a `$` (or a 2-decimal amount next to "Guaranteed"), and miles only with a mile unit, so minutes can't be mistaken for miles. If your offer screen looks different from the samples, the recognized text in History shows what was read.

**The time looks wrong.**
"Deliver by" times are read against the iPhone's clock. If the shown time is implausible (shorter than half the driving time, or more than 5 hours), DashProfit estimates the time from the distance and lowers its confidence. The result screen labels the time *from the offer + extras* or *estimated*.

## Results

**An offer I would take is marked DECLINE.**
Open the result: the first reason names the requirement that failed. Hard requirements (minimum $/mi, minimum payout, positive net profit, Avoid restaurants) always win over the score. Adjust them in Settings › Requirements. See [DECISION_ENGINE.md](DECISION_ENGINE.md).

**A great-looking offer is only CONSIDER.**
Usually a cap applies: the return trip brings the effective $/mi under your minimum, the estimated hourly is under your minimum hourly, or confidence is low. The reasons say which one.

**The return trip is always "assumed".**
Add your areas in Settings › Return Trips and Areas, with keywords as they appear on offers (city, neighborhood or ZIP code). Optionally turn on *Look up destinations* (needs a network connection) and add hotspots.

**Restaurant waits aren't used.**
A restaurant needs 3 recorded waits before its history replaces the default. Until then, a Fast / Slow / Avoid rating is used if you set one.

## Live Scan (beta)

| Problem | Cause and fix |
|---|---|
| "Live Scan is unavailable in this build because the App Group is not set up" | The app was signed without the App Group, which is common with free Apple IDs. See [INSTALLATION.md](INSTALLATION.md#free-apple-id-personal-team). Use the Back Tap shortcut instead |
| *DashProfit Live Scan* is missing from the broadcast list | The extension wasn't installed. Build the **DashProfit** scheme (it embeds the extension) and reinstall |
| The broadcast stops right away with an App Group error | Same as the first row |
| The broadcast stops after a while | iOS ended it: screen lock, memory pressure, or a phone call. Start it again |
| It runs but never notifies | Live Scan only reads screens with strong offer evidence (payout, miles and offer words). If the Dasher app protects its screen from capture, Live Scan sees black frames; only a test on your iPhone can tell. Status on the Live Scan screen shows the last thing it saw |
| Battery drains fast | Expected with screen broadcasting. Keep the phone charging, or use the Back Tap shortcut |

## Building and installing

| Error | Fix |
|---|---|
| The project won't open, or "unsupported project format" | Use **Xcode 16 or later** |
| "No such module 'DashProfitCore'" | File › Packages › Resolve Package Versions, then build again |
| "Personal development teams do not support the App Groups capability" | Use `Config/NoAppGroup.entitlements` ([INSTALLATION.md](INSTALLATION.md#free-apple-id-personal-team)) |
| "Failed to register bundle identifier" | The ID is taken. Change `DASHPROFIT_BUNDLE_ID_PREFIX` |
| "Untrusted Developer" on launch | Settings › General › VPN & Device Management › Trust |
| The app stops opening after 7 days | Free-account apps expire. Run it from Xcode again |
| Developer Mode is missing | Connect the iPhone to Xcode once; the option then appears under Privacy & Security |

## Data

**Settings › Data shows "Storage problem".**
History couldn't be opened, so DashProfit keeps it in memory for this session. Settings remain. If it persists after a restart, use **Reset Everything**, which deletes history.

**I want to start over.** Settings › Data › Reset Everything, or delete the app.
