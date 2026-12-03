# Feasibility study: getting an offer into DashProfit on iOS

This study was done before choosing an architecture. It records what iOS allows a third-party app to do, which mechanisms DashProfit uses, and which it deliberately does not use.

Ground rules from the project brief: no private APIs, no jailbreak, no unofficial DoorDash endpoints, no credential interception, nothing that breaks platform rules, and no placeholder features that pretend to work.

## What iOS does not allow

| Idea | Why it is not possible (or not acceptable) |
|---|---|
| Read the Dasher app's screen in the background | iOS sandboxing: an app cannot see another app's UI. There is no public API for it. |
| Read the Dasher app's notifications | No public API reads other apps' notifications on iOS. Notification Service Extensions only see the app's **own** pushes. |
| Accessibility APIs to read or tap another app's UI | Third-party apps cannot use accessibility to inspect or control other apps on iOS (unlike Android). |
| Accept or decline automatically | Would need control of another app. Not possible, and it is outside the advisory scope. |
| DoorDash's private or undocumented APIs, or intercepting the Dasher app's traffic | Unauthorized, against DoorDash's terms, and would mean handling the driver's credentials. Rejected. |
| Picture-in-Picture or floating overlays drawn over other apps | PiP only plays video content. It cannot draw an interactive overlay that reads other apps. |
| Run continuously in the background to watch the screen | Background execution is limited to specific modes (audio, location, VoIP, and so on); none gives screen access. |

## What iOS does allow, and how DashProfit uses it

### 1. Shortcuts "Take Screenshot" + App Intent (primary)

- The Shortcuts app's **Take Screenshot** action captures the current screen, including the Dasher app, and can pass the image to an app's **App Intent**.
- DashProfit's `AnalyzeOfferScreenshotIntent` has `openAppWhenRun = false`. The analysis runs in DashProfit's process **without leaving the Dasher app**, and the result arrives as a local notification.
- The shortcut can be triggered by **Back Tap** (Settings › Accessibility › Touch › Back Tap; iPhone 8 and later), the **Action Button** (iPhone 15 Pro and later), Siri, or a Home Screen icon.
- The first time it runs, iOS asks whether the shortcut may share the screenshot with DashProfit. Choose *Always Allow*.
- Measured cost: one screenshot plus one OCR pass, so there is no ongoing battery use.

### 2. Share sheet

A copy of the shortcut with *Show in Share Sheet* receives images, so any screenshot can be shared to it. A separate share extension target is not needed, which keeps the app smaller.

### 3. In-app import, paste and manual entry

`PhotosPicker` (no Photos permission needed: the picker runs out of process), `PasteButton`, and a quick manual form. Always available as fallbacks.

### 4. Siri

`CheckOfferIntent` ("Check an offer in DashProfit") asks for the payout and miles and speaks the recommendation. `LastOfferIntent` speaks the latest result. Both are App Shortcuts, so they work without any setup.

### Live Scan (ReplayKit broadcast extension)

ReplayKit **Broadcast Upload Extensions** are documented, App Store-legal extensions that receive screen frames while the user runs a screen broadcast that *they* start from Control Center or an in-app picker. DashProfit includes one ("DashProfit Live Scan") as an **opt-in beta**:

- Frames stay on the device. Nothing is uploaded or saved.
- About 2 frames per second are examined. A 16×32 brightness grid detects when the screen changed **and settled**, so a countdown ring does not trigger OCR. A fast OCR pass looks for offer words, and only then does the accurate pass run.
- It reuses the same parser, engine, duplicate detection and notifications as the shortcut.

Limitations, stated plainly in the app as well:

- iOS shows a **red recording indicator** for as long as the broadcast runs.
- **Battery**: video frames keep arriving for as long as the broadcast runs. Expect noticeably more drain than with the Back Tap shortcut.
- Broadcast extensions have a **memory limit of about 50 MB**. Accurate OCR must stay under it. This has **not been measured on a device**.
- iOS can end the broadcast at any time, for example when the screen locks or under memory pressure.
- If an app marks its content as protected from capture, the broadcast receives blank frames. Whether the Dasher app does this **must be tested on a real iPhone**.
- It needs an **App Group** to pass results to the app, which may not be available with a free Apple ID (see [INSTALLATION.md](INSTALLATION.md)).

Because of these limits, Live Scan is not the default. The Back Tap shortcut is the recommended method.

## Decision

1. Back Tap / Action Button shortcut → App Intent → notification (recommended)
2. Siri (screenshot shortcut, or spoken payout and miles)
3. Share sheet shortcut
4. In-app import, paste and manual entry
5. Live Scan (opt-in beta, must be validated on device)

All of these use public, documented APIs. None needs DoorDash credentials or network access.
