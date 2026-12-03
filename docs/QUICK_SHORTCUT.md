# Quick Offer Check: a shortcut you can build without installing anything

This is a stopgap until DashProfit is installed. You build it once in the **Shortcuts** app on the iPhone and trigger it with Back Tap, like DashProfit's own shortcut.

**What it does:** takes a screenshot, reads it with the iPhone's built-in text recognition, finds the payout and the miles, and shows a notification:

```
ACCEPT
$9.5 | 4.0 mi | $2.38/mi
```

**Rules** (DashProfit's defaults): DECLINE under $1.50/mi or under a $5 payout, ACCEPT at $2.00/mi or more, otherwise CONSIDER.

**What it can't do:** no score, no hourly or net-profit estimate, no return trip, no history or restaurant learning. Its reading is much simpler than DashProfit's: it takes the largest dollar amount and the largest mileage on the screen. **Always check the numbers it shows.** If they're wrong, decide yourself.

## Build it (about 10 minutes)

Open **Shortcuts**, tap **+**, and add these actions in order. Use the search field at the bottom to find each one. A name in `code` is a variable: tap the field, choose **Select Variable**, then tap that variable's name in an earlier action.

Tip: to type `\` and `$` on the iPhone keyboard, tap **123**, then **#+=**.

### Read the screen

1. **Take Screenshot**
2. **Extract Text from Image**. It uses the screenshot automatically.
3. **Set Variable**. Name it `OfferText`.

### Find the payout

4. **Match Text**. Pattern:
   ```
   (?<=\$)\d{1,3}(?:\.\d{2})?
   ```
   Text: `OfferText`.
5. **If**. Input: *Matches* (from step 4). Condition: **does not have any value**.
6. Inside the *If* (above *Otherwise*): **Show Notification** with the text `Couldn't read the payout. Check the offer yourself.`
7. Still inside: **Stop This Shortcut**.
8. Below *End If*: **Calculate Statistics**. Choose **Maximum**; input: *Matches* from step 4.
9. **Set Variable**. Name it `Payout`.

### Find the miles

10. **Match Text**. Pattern:
    ```
    \d{1,3}(?:\.\d{1,2})?(?=\s?mi(?:les?)?\b)
    ```
    Text: `OfferText`. Tap **Show More** and turn **Case Sensitive** off.
11. **If** *Matches* (from step 10) **does not have any value** → **Show Notification** `Couldn't read the miles. Check the offer yourself.` → **Stop This Shortcut**.
12. Below that *End If*: **Calculate Statistics** → **Maximum** of *Matches* from step 10.
13. **Set Variable**. Name it `Miles`.

### Decide

14. **Calculate**: `Payout` **÷** `Miles`.
15. **Set Variable**. Name it `PerMile`.
16. **If** `PerMile` **is less than** `1.5`:
    - **Text** `DECLINE: under $1.50/mi`, then **Set Variable** `Verdict`.
17. In its **Otherwise**: **If** `Payout` **is less than** `5`:
    - **Text** `DECLINE: payout under $5`, then **Set Variable** `Verdict`.
18. In that inner **Otherwise**: **If** `PerMile` **is less than** `2`:
    - **Text** `CONSIDER`, then **Set Variable** `Verdict`.
    - In its **Otherwise**: **Text** `ACCEPT`, then **Set Variable** `Verdict`.

    If *is less than* isn't offered, tap the variable in the *If*, choose **Number** as its type, and try again.

### Show the result

19. After the last *End If*: **Format Number** with input `PerMile` and **2** decimal places.
20. **Show Notification**. Text: `$` `Payout` ` | ` `Miles` ` mi | $` *Formatted Number* `/mi`. Tap **Show More** and set **Title** to `Verdict`.
21. Rename the shortcut **Quick Offer Check** and tap **Done**.

### Test and assign it

1. Open a screenshot of an offer (or any image showing something like "$9.50" and "4.0 mi"), then run the shortcut from the Shortcuts app.
2. Settings › Accessibility › Touch › **Back Tap** › **Double Tap** › **Quick Offer Check**.
3. If no notification appears, allow notifications for **Shortcuts** in iOS Settings › Notifications.

If it keeps picking the wrong dollar amount on your offers, change **Maximum** in step 8 to **Minimum**, or replace that action with **Get Item from List** › **First Item**. The notification always shows what it read.

When DashProfit is installed, switch Back Tap to the full **Check Offer** shortcut ([SHORTCUTS.md](SHORTCUTS.md)).
