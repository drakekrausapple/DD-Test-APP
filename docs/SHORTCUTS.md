# Shortcut, Back Tap, Action Button and share sheet setup

The fastest way to use Gigvanta is a two-action shortcut that you trigger while the offer is on screen. The Dasher app stays in front; the result arrives as a notification about a second later.

## Create the "Scan Offer" shortcut

1. Open **Shortcuts** and tap **+**.
2. Search for **Take Screenshot** and add it.
3. Search for **Gigvanta** and add **Analyze Offer Screenshot**. Its *Screenshot* field should already show the magic variable **Screenshot** from step 2. If it does not, tap the field and choose it.
4. Tap the name at the top, rename it **Scan Offer**, then tap **Done**.
5. Run it once from the Shortcuts app. iOS asks whether *Scan Offer* may share the screenshot with Gigvanta. Choose **Always Allow**, otherwise iOS asks every time.

Optional: in the shortcut's details (ⓘ), add it to the Home Screen or the Lock Screen.

### What the action returns

*Analyze Offer Screenshot* also outputs one line of text, for example
`ACCEPT — Excellent Offer: $9.50 | 4.0 mi | $2.38/mi | ~$28.50/hr`.
You can pass it to other actions, such as *Speak Text* for audio feedback while driving.

### Showing the result without Gigvanta notifications

If you don't want Gigvanta notifications, or they are off, use **Analyze Offer Screenshot and Show Result** instead. Shortcuts then shows the recommendation in its own banner at the top of the screen, and Siri reads it aloud when run by voice.

## Trigger it without looking

### Back Tap (iPhone 8 and later)

Settings › Accessibility › Touch › **Back Tap** › **Double Tap** (or Triple Tap) › choose **Scan Offer** under Shortcuts.

Choose the shortcut you made, **Scan Offer**. Gigvanta also adds a built-in **Offer by Voice** shortcut, called *Check Offer* in builds before this change. It asks you to type the payout and miles, so it is the wrong one for Back Tap.

Tips:
- Double Tap is faster; Triple Tap is less likely to fire by accident in a phone mount.
- Some thick cases make Back Tap less reliable.

### Action Button (iPhone 15 Pro and later)

Settings › **Action Button** › swipe to **Shortcut** › choose **Scan Offer**.

### Siri

- "Hey Siri, **Scan Offer**" runs your shortcut, which takes the screenshot.
- "Hey Siri, **check an offer in Gigvanta**" needs no screenshot: Siri asks for the payout and the miles, then speaks the recommendation.
- "Hey Siri, **what was my last offer in Gigvanta**" repeats the latest result.

## Share sheet

1. Duplicate the Scan Offer shortcut (long-press › Duplicate) and name it **Scan Offer (Share)**.
2. Open its details (ⓘ) and turn on **Show in Share Sheet**. Under *Receive*, choose **Images** only.
3. Delete the *Take Screenshot* action. In *Analyze Offer Screenshot*, set *Screenshot* to **Shortcut Input**.
4. Now, after taking a screenshot, tap the thumbnail › Share › **Scan Offer (Share)**. You can also share any image from Photos.

## Tips

- Keep the offer fully visible when triggering, with no Control Center or notification covering it.
- Triggering twice on the same offer is harmless. Gigvanta recognizes the duplicate within 3 minutes (configurable in Settings › Scoring) and does not notify again.
- Screenshots taken by the shortcut are not saved to Photos. Gigvanta does not keep them unless you turn on *Keep screenshots*.
- In a Driving Focus, allow Gigvanta notifications (Settings › Focus › Driving › Apps), or use Time Sensitive (see [PERMISSIONS.md](PERMISSIONS.md)).
