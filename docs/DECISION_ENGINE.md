# Decision engine

The engine lives in `Packages/DashProfitCore` (`OfferEvaluator`, `ScoringEngine`, `TimeEstimator`, `RepositionEstimator`, `RestaurantStatsCalculator`). It is deterministic: the same offer, settings and restaurant history always give the same result. It uses no network. Money and distances are `Decimal`, so $9.00 ÷ 6.0 mi is exactly $1.50/mi and never $1.4999….

Every number in this document is a default and can be changed in **Settings**.

## Steps

1. **Check the essential data.** Payout and mileage must be present and plausible, and OCR must be sure enough about them. Otherwise the result is **VERIFY**: no recommendation, just a request to check the values.
2. **Compute metrics**: known numbers from the offer, plus estimates for the return trip, time and costs.
3. **Hard requirements.** If any fails, the result is **DECLINE**. The score cannot override this.
4. **Score** the offer from 0 to 100 with five weighted components.
5. **Map the score to a verdict**, then apply **caps** that can stop an ACCEPT.
6. **Explain**: reasons sorted by importance, a confidence level, and the notification text.

## 1. Essential data (VERIFY)

The result is `VERIFY — Check Offer Details` when any of these is true:

| Check | Limit |
|---|---|
| Payout missing, ≤ $0 or > $1,000 | — |
| Miles missing, ≤ 0 or > 200 | — |
| OCR certainty of payout or miles | below 0.60 |
| Payout ÷ miles | above $40/mi (probably a misread) |

OCR certainty comes from the parser. A payout must be a dollar amount, and mileage must carry a mile unit, so `25 min` can never become miles. When two candidates compete closely, for example two different dollar amounts with no "Guaranteed" or "Total" label, certainty drops to about 0.5 and the result is VERIFY instead of a guess. Manual and Siri entries are trusted (certainty 1.0).

## 2. Metrics

| Metric | Formula |
|---|---|
| Advertised $/mi | payout ÷ advertised miles |
| Return miles | see [Return trip](#return-trip) (0 when the drop-off is in a preferred area) |
| Effective miles | advertised miles + return miles |
| **Effective $/mi** | payout ÷ effective miles |
| Vehicle cost | effective miles × vehicle cost per mile ($0.35) |
| **Net profit** | payout − vehicle cost |
| Total minutes | see [Time](#time) |
| Gross hourly | payout × 60 ÷ total minutes |
| **Net hourly** | net profit × 60 ÷ total minutes |

The notification and history show the **advertised** $/mi, because that is what the offer shows. The score uses the **effective** $/mi.

### Return trip

The engine never just doubles the mileage. It uses the best evidence available:

| Evidence | Return miles | Reliability |
|---|---|---|
| Area chosen in manual entry or verification | 0 for a preferred area, the area's return miles for an outlying area | High |
| Destination text matches an area keyword (city, neighborhood, ZIP; longest match wins, so "west sacramento" beats "sacramento") | same | Medium |
| Destination coordinate (only with *Look up destinations*) inside an area's radius | same | Medium |
| Destination coordinate within 1.5 mi of a hotspot | 0 | Medium |
| Destination coordinate farther from the nearest hotspot | straight-line distance × 1.25 road factor | Medium |
| Unknown destination, default policy | 25 % of the advertised miles, at most 8 mi | Low |
| Unknown destination, *fixed miles* policy | 2 mi | Low |
| Unknown destination, *mark unknown* policy, or any add-on | not estimated | None |

Low and None reliability lower the confidence. With None, the destination component is left out of the score and its weight is redistributed.

### Time

If the offer shows a plausible time (minutes or "Deliver by"; at least half the pure driving time at 24 mph and at most 5 hours), that time is used. It already includes the platform's expected wait and the drop-off, so DashProfit only adds:

- **extra restaurant wait**: how much longer than the 5-minute default a restaurant usually takes, according to your history;
- **repositioning**: return miles at the average speed.

Otherwise the time is built from parts, without double counting:

```
driving        = advertised miles × 60 ÷ 24 mph
pickup         = 4 min per pickup
restaurant     = expected wait per pickup (5 min default, or learned)
shopping       = 6 min + 1.5 min × items (15 items assumed when unknown) + 5 min checkout
drop-off       = 3 min per drop-off
repositioning  = return miles × 60 ÷ 24 mph
```

Restaurant wait is not added for shopping orders; shopping and checkout time replace it.

### Restaurant learning

Waits you record (Statistics › Restaurant Insights, or Log Delivery) build per-restaurant knowledge:

- Names are normalized, so "Chipotle Mexican Grill #1234", "CHIPOTLE" and "Chipotle (Main St)" match.
- Samples are weighted by age, with a **45-day half-life**. At most the 30 most recent are used.
- The **recency-weighted median** wait becomes the expected wait once there are **3 samples**. Until then the prior is used: the default wait, 2 min less for *Fast*, 7 min more for *Slow* or *Avoid*. Even after that, the estimate is blended toward the prior (`(n × median + 3 × prior) ÷ (n + 3)`), so a single bad day doesn't dominate.
- **Avoid** makes the offer DECLINE (a hard requirement you can turn off).
- Logged deliveries give each restaurant your **actual** hourly pay and average net profit. These are shown in Statistics and are never mixed with offer estimates.

## 3. Hard requirements

Any failure gives **DECLINE**, whatever the score. The score is still computed and shown as "not used".

| Requirement | Default | Headline |
|---|---|---|
| Advertised $/mi ≥ minimum | $1.50/mi, on | DECLINE — Low Profitability |
| Payout ≥ minimum | $5.00, on | DECLINE — Low Profitability |
| Net profit > $0 | on | DECLINE — Not Profitable |
| No restaurant rated *Avoid* | on | DECLINE — Avoided Restaurant |
| Advertised miles ≤ preferred maximum | 10 mi, **off** (a score penalty by default) | DECLINE — Too Far |
| Gross hourly ≥ minimum | $18/hr, **off** (an ACCEPT cap by default) | DECLINE — Low Hourly |

Values exactly at a minimum pass: $9.00 for 6.0 mi ($1.50/mi) passes; $8.99 for 6.0 mi ($1.4983/mi) fails. Displayed rates never round up across a threshold, so that offer is shown as $1.49/mi, not $1.50/mi.

## 4. Score (0–100)

Each component maps its value onto the same scale. A value **at your minimum scores 40** (the CONSIDER boundary), a value **at your target scores 70** (inside ACCEPT — Good). The scale is linear and clamped to 0–100:

```
points = 40 + 30 × (value − minimum) ÷ (target − minimum)
```

So an offer that just meets every target scores about 70, and one that just meets every minimum scores about 40.

| Component | Weight | Minimum (40 pts) | Target (70 pts) |
|---|---|---|---|
| Effective $/mi | 35 | $1.50/mi | $2.00/mi |
| Net hourly | 30 | $18/hr gross × net share at $1.50/mi ≈ $13.80 | $22/hr gross × net share at $2.00/mi ≈ $18.15 |
| Net profit | 15 | $5.00 × net share at $1.50/mi ≈ $3.83 | 30 min at the net hourly target ≈ $9.08 |
| Destination and return | 10 | return = 33 % of effective miles | return = 15 % of effective miles. No return: 95, or 100 in a preferred area |
| Wait and complexity | 10 | 15 min wait per pickup | 5 min wait |

*Net share* = 1 − vehicle cost ÷ $/mi (0.77 at $1.50, 0.825 at $2.00). It turns your gross hourly goals into net goals, so vehicle cost isn't counted twice.

Wait and complexity also subtract 8 points per extra pickup and 5 per extra drop-off. Shopping orders are scored on item count (−10, then −0.5 per item, counting at most 40 items) instead of restaurant wait.

**Weight redistribution:** when a component can't be computed (today only *Destination and return*, when the return is unknown or merely assumed), its weight is shared among the others in proportion to their weights. For example, 35 / 30 / 15 / 10 becomes 39 % / 33 % / 17 % / 11 %. The weights are relative and don't need to add up to 100.

**Long-distance penalty:** above the 10 mi preferred maximum, the score loses 3 points per mile, at most 20 points.

## 5. Verdict and caps

| Score | Verdict |
|---|---|
| ≥ 75 | ACCEPT — Excellent Offer |
| ≥ 60 | ACCEPT — Good Offer |
| ≥ 40 | CONSIDER — Marginal Offer |
| < 40 | DECLINE — Poor Offer |

An ACCEPT is lowered to **CONSIDER — Marginal Offer** when:

- the **effective** $/mi is below your minimum and the return estimate is reliable (an area, keyword or map match, not an assumption);
- the estimated gross hourly is below your $18/hr minimum and the time estimate isn't low-reliability (setting: *Don't ACCEPT below minimum hourly*);
- overall confidence is **Low**.

## 6. Confidence

Confidence starts at 100 % and drops for each uncertain input:

| Factor | Penalty |
|---|---|
| OCR certainty of payout/miles below 95 % | the difference (for example 85 % → −10 %) |
| Time estimated from distance (the offer showed none) | −10 % |
| Return trip unknown / assumed | −15 % / −10 % |
| Default restaurant wait used | −5 % |
| Shopping item count unknown | −10 % |
| Add-on (combined route unknown) | −5 % |

High is 75 % or more, Medium 50–74 %, Low below 50 %. The score's uncertainty is shown as `± (1 − confidence) × 20` points.

## Special orders

- **Stacked / multi-pickup:** pay and miles are the offer's totals. If OCR sees per-leg miles and a total, it picks the total (it checks that the legs add up). Every pickup gets its own wait (learned per restaurant), and extra stops lower the complexity score.
- **Shopping:** item-based time instead of restaurant wait. If the item count isn't shown, 15 items are assumed and confidence drops.
- **Long distance:** score penalty above 10 mi (or a hard limit if you turn it on), and a larger assumed return when the destination is unknown.
- **Add-on:** evaluated on the added pay and the added miles, with no assumed return, because the return depends on the combined route.

## Notification text

```
ACCEPT — Excellent Offer          ← title: verdict and tier
$9.50 | 4.0 mi | $2.38/mi         ← known: payout, advertised miles, advertised $/mi
$28.50/hr estimated gross         ← estimate
$8.10 estimated net profit        ← estimate
```

CONSIDER shows its main reason plus the estimated gross and net. DECLINE shows the main reason, for example `Below your $1.50/mi minimum requirement.` Medium or Low confidence is added for ACCEPT and CONSIDER. The full breakdown, with every component, weight, assumption and confidence factor, is in the app's result screen.

## Worked example

"Short, well-paid single order" from [SAMPLE_OFFERS.md](SAMPLE_OFFERS.md): $9.50, 4.0 mi, 20 min shown, drop-off in Midtown (a preferred area).

| Step | Value |
|---|---|
| Return | 0 mi (keyword "Midtown", medium reliability) |
| Effective $/mi | 9.50 ÷ 4.0 = $2.375 |
| Vehicle cost, net | 4.0 × 0.35 = $1.40, so net = $8.10 |
| Time | 20 min (shown; the default wait adds no extra) |
| Gross / net hourly | $28.50 / $24.30 |
| Hard requirements | $2.38/mi ≥ $1.50 ✓, $9.50 ≥ $5.00 ✓, net > 0 ✓ |
| $/mi points | 40 + 30 × 0.875 ÷ 0.50 = 92.5 |
| Net hourly points | 40 + 30 × (24.30 − 13.80) ÷ 4.35 → clamped to 100 |
| Net profit points | 40 + 30 × (8.10 − 3.83) ÷ 5.24 ≈ 64.4 |
| Destination points | 100 (preferred area) |
| Wait points | 70 (5 min) |
| Weighted score | 0.35 × 92.5 + 0.30 × 100 + 0.15 × 64.4 + 0.10 × 100 + 0.10 × 70 ≈ **89** |
| Confidence | 95 % (default wait used), High |
| Result | **ACCEPT — Excellent Offer**, 89 ± 1 |

Run `swift run --package-path Packages/DashProfitCore dashprofit-cli samples` to print this breakdown for every sample, or `swift run --package-path Packages/DashProfitCore dashprofit-cli evaluate 9.50 4 20` (payout, miles, optional minutes) for your own numbers.

Without the destination, the same offer gets the assumed return of 1.0 mi (25 % of 4.0 mi). Its effective rate drops to $1.90/mi, net profit to $7.75 and the score to 72: still **ACCEPT**, but **Good** rather than Excellent, with confidence 85 % (`dashprofit-cli evaluate 9.50 4 20`).
