import Foundation

/// The result of reading an offer from recognized text.
public struct OfferParseResult: Equatable, Sendable {
    public var offer: Offer
    /// Offer-screen keywords found (accept, decline, guaranteed, deliver by, pickup, …).
    public var evidence: [String]
    /// Both a payout and a mileage were found.
    public var looksLikeOffer: Bool
    /// `looksLikeOffer` plus at least two offer-screen keywords. Used by Live Scan to
    /// avoid reacting to earnings or map screens.
    public var hasStrongEvidence: Bool
    /// Parser diagnostics, shown in the verification screen.
    public var notes: [String]
}

/// Converts Vision text lines into an `Offer` using units, keywords and layout.
///
/// Design rules:
/// * A payout **must** be a dollar amount (or a 2-decimal number next to "Guaranteed").
/// * A mileage **must** carry a mile unit (`mi`, `mile`, `miles`). "min" can never be miles.
/// * A duration **must** carry a time unit or be a "Deliver by" clock time.
/// * When several candidates exist, keywords ("Guaranteed", "Total"), relative text size
///   and arithmetic (a total equal to the sum of legs) decide; ambiguity lowers confidence,
///   which turns into a verification request instead of a guess.
public struct OfferTextParser {
    public var referenceDate: Date
    public var calendar: Calendar

    public init(referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.referenceDate = referenceDate
        self.calendar = calendar
    }

    // MARK: - Internal line model

    struct Line {
        let index: Int
        let raw: String
        let text: String
        let lower: String
        let confidence: Double
        let box: TextBox
    }

    struct MoneyCandidate {
        let value: Decimal
        let line: Line
        let isPlus: Bool
        let hasCents: Bool
        let isRateOrBonus: Bool
        var score: Double = 0
        var fromFallback = false
    }

    struct MilesCandidate {
        let value: Decimal
        let line: Line
        let isIncremental: Bool
        let weakUnit: Bool
        var score: Double = 0
    }

    // MARK: - Patterns

    static let sDollar = Rx(#"(?<![A-Za-z0-9])S(?=\d[0-9Oo]{0,2}\.[0-9Oo]{2}(?![0-9A-Za-z]))"#, caseInsensitive: false)
    static let moneyLoose = Rx(#"\$\s?[0-9OoIl|]{1,4}(?:[.,][0-9OoIl]{2}(?![0-9]))?"#, caseInsensitive: false)
    static let milesLoose = Rx(#"(?<![A-Za-z0-9.,$])[0-9OoIl]{1,3}(?:[.,][0-9OoIl]{1,2})?\s?(?=(?:miles|mile|mi|ml)\b)"#)
    static let money = Rx(#"(\+\s?)?\$\s?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?(?!\d)"#)
    static let bareDecimalMoney = Rx(#"(?<![\d.$,])(\d{1,3}\.\d{2})(?![\d]|\s*(?:mi|ml|min|%|x))"#)
    static let miles = Rx(#"(\+\s?)?(?<![\d.,$])(\d{1,3}(?:[.,]\d{1,2})?)\s?(miles|mile|mi|ml)\b"#)
    static let hoursMinutes = Rx(#"(?<![\d.])(\d{1,2})\s*(?:hr|hrs|hour|hours|h)\b\s*(?:(\d{1,2})\s*(?:min|mins|minute|minutes|m)\b)?"#)
    static let minutesOnly = Rx(#"(?<![\d.:])(\d{1,3})\s*(?:min|mins|minute|minutes)\b"#)
    static let clock = Rx(#"(?<![\d:])(\d{1,2}):(\d{2})\s*([ap])?\.?\s*(?:m\b\.?)?"#)
    static let pickupLabel = Rx(#"^(?:pick\s*-?\s*ups?|restaurants?|stores?)\b\s*[:·•\-–—]?\s*(.*)$"#)
    static let dropoffLabel = Rx(#"^(?:customer\s+)?(?:drop\s*-?\s*offs?|deliver(?:y)?\s+to)\b\s*[:·•\-–—]?\s*(.*)$"#)
    static let timeLabel = Rx(#"\btotal\b|\best\b|\bestimated\b"#)
    static let pickupCount = Rx(#"(\d)\s*(?:pickups|pick-ups|pick ups|restaurants|stores)\b|pick\s*-?\s*ups?\s*\((\d)\)"#)
    static let dropoffCount = Rx(#"(\d)\s*(?:orders|deliveries|dropoffs|drop-offs|drop offs|customers)\b|drop\s*-?\s*offs?\s*\((\d)\)"#)
    static let addressLike = Rx(#"^\d{1,6}\s+[a-z]|\d.*\b(?:st|ave|blvd|rd|dr|ln|way|hwy|suite|ste|apt|pkwy|ct)\b\.?"#)
    static let orderOf = Rx(#"order\s*\d\s*(?:of|/)\s*(\d)"#)
    static let items = Rx(#"(\d{1,3})\s*items?\b"#)
    static let shopping = Rx(#"\bshop(?:ping)?\b|\bshop\s*(?:&|and)\s*deliver"#)
    static let addOn = Rx(#"\badd\s*-?\s*on\b|\baddon\b|added to (?:your|current)|add to (?:your )?route|additional order"#)
    static let zip = Rx(#"(?<!\d)(\d{5})(?!\d)"#)

    static let payoutPositiveStrong = ["guaranteed", "guarantee", "incl. tips", "incl tips", "including tips", "includes tips", "total pay", "est. total", "estimated total"]
    static let payoutPositiveWeak = ["total", "pay", "earn", "offer"]
    static let payoutNegative = ["peak", "bonus", "challenge", "promo", "boost", "cash", "collect", "customer paid", "order total",
                                 "subtotal", "red card", "budget", "/hr", "per hour", "an hour", "this week", "today", "balance",
                                 "fee", "tip:", "earnings", "spend", "pay with", "pay up to"]
    static let evidenceKeywords = ["accept", "decline", "guaranteed", "incl. tips", "incl tips", "deliver by", "pickup", "pick up",
                                   "dropoff", "drop off", "customer", "add-on", "shop", "order", "reject"]
    static let stopPhrases: [String] = [
        "accept", "decline", "reject", "guaranteed", "guarantee", "incl", "including", "total", "deliver", "delivery", "dropoff",
        "drop off", "drop-off", "customer", "pickup", "pick up", "pick-up", "order", "orders", "items", "item", "add-on", "add on",
        "shop", "shopping", "estimated", "est.", "pay", "peak", "challenge", "map", "details", "dash", "dasher", "now", "time",
        "expires", "red card", "cash", "collect", "large order", "alcohol", "id check", "tip", "tips", "more", "see", "view",
        "hide", "cancel", "close", "ok", "schedule", "earnings", "ratings", "promos", "account", "home", "help", "navigate",
        "directions", "new order", "new offer", "offer", "accept by", "you", "your", "the", "a", "back", "next", "done", "stacked",
        "double", "route", "miles", "mi", "min", "today", "pm", "am", "restaurant", "store", "deliveries", "additional",
    ]

    // MARK: - Parse

    public func parse(_ input: [OCRLine], source: CaptureSource = .shortcut) -> OfferParseResult {
        let lines = Self.prepare(input)
        var notes: [String] = []
        let allLower = lines.map(\.lower).joined(separator: "\n")

        // Evidence
        var evidence: [String] = []
        for keyword in Self.evidenceKeywords where allLower.contains(keyword) {
            evidence.append(keyword)
        }

        // Payout
        let payoutPick = pickPayout(lines, notes: &notes)
        // Miles
        let milesPick = pickMiles(lines, notes: &notes)
        // Time
        let timePick = pickMinutes(lines, milesLine: milesPick?.line, notes: &notes)
        // Merchants and destination
        let merchantPick = pickMerchants(lines)
        let destination = pickDestination(lines)

        // Counts
        var pickups = max(1, merchantPick.names.count, merchantPick.labelCount)
        for match in lines.flatMap({ Self.pickupCount.matches(in: $0.lower) }) {
            if let n = (match.group(1) ?? match.group(2)).flatMap(Int.init) { pickups = max(pickups, n) }
        }
        var dropoffs = max(1, destination.labelCount)
        for line in lines {
            for match in Self.dropoffCount.matches(in: line.lower) {
                if let n = (match.group(1) ?? match.group(2)).flatMap(Int.init) { dropoffs = max(dropoffs, n) }
            }
            if let match = Self.orderOf.firstMatch(in: line.lower), let n = match.group(1).flatMap(Int.init) {
                dropoffs = max(dropoffs, n)
            }
            if line.lower.contains("double") || line.lower.contains("stacked") { dropoffs = max(dropoffs, 2) }
            if line.lower.contains("triple") { dropoffs = max(dropoffs, 3) }
        }
        pickups = min(pickups, 6)
        dropoffs = min(dropoffs, 8)

        // Shopping and add-on
        let isShopping = lines.contains { Self.shopping.contains($0.lower) }
        var itemCount: Int?
        if isShopping {
            for line in lines {
                if let match = Self.items.firstMatch(in: line.lower), let n = match.group(1).flatMap(Int.init), n > 0, n < 300 {
                    itemCount = max(itemCount ?? 0, n)
                }
            }
        }
        let isAddOn = lines.contains { Self.addOn.contains($0.lower) }

        var confidence = FieldConfidence()
        confidence[.payout] = payoutPick?.confidence ?? 0
        confidence[.miles] = milesPick?.confidence ?? 0
        if evidence.isEmpty && (payoutPick != nil || milesPick != nil) {
            // Dollar amounts and miles with no offer-screen words at all (e.g. an earnings
            // summary): ask the driver to verify instead of guessing.
            confidence[.payout] = confidence[.payout] * 0.6
            confidence[.miles] = confidence[.miles] * 0.6
            notes.append("No offer-screen words (Accept, Guaranteed, Pickup…) were found.")
        }
        confidence[.time] = timePick?.confidence ?? 0
        confidence[.merchants] = merchantPick.confidence
        confidence[.pickups] = merchantPick.labelCount > 0 ? 0.8 : 0.6
        confidence[.dropoffs] = destination.labelCount > 0 ? 0.8 : 0.6
        confidence[.shopping] = isShopping ? 0.8 : 0.7
        confidence[.destination] = destination.text == nil ? 0 : 0.6

        let offer = Offer(
            payout: payoutPick?.value,
            miles: milesPick?.value,
            merchants: merchantPick.names,
            pickupCount: pickups,
            dropoffCount: dropoffs,
            displayedMinutes: timePick?.minutes,
            isShopping: isShopping,
            shoppingItemCount: itemCount,
            isAddOn: isAddOn || (milesPick?.isIncremental ?? false),
            destinationText: destination.text,
            fieldConfidence: confidence,
            source: source
        )
        let looksLikeOffer = payoutPick != nil && milesPick != nil
        return OfferParseResult(
            offer: offer,
            evidence: evidence,
            looksLikeOffer: looksLikeOffer,
            hasStrongEvidence: looksLikeOffer && evidence.count >= 2,
            notes: notes
        )
    }

    // MARK: - Preparation

    static func prepare(_ input: [OCRLine]) -> [Line] {
        // Reading order: group lines into rows (vertical overlap), rows top to bottom,
        // lines within a row left to right. Deterministic for any input order.
        let byY = input
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.box.midY != $1.box.midY ? $0.box.midY < $1.box.midY : $0.box.x < $1.box.x }
        var rows: [[OCRLine]] = []
        for line in byY {
            if let anchor = rows.last?.first, anchor.box.verticalOverlap(with: line.box) > 0.5 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        let sorted = rows.flatMap { row in row.sorted { $0.box.x < $1.box.x } }
        return sorted.enumerated().map { index, line in
            let cleaned = clean(line.text)
            return Line(index: index, raw: line.text, text: cleaned, lower: cleaned.lowercased(),
                        confidence: max(0, min(1, line.confidence)), box: line.box)
        }
    }

    /// Normalizes punctuation and repairs common OCR digit confusions in numeric contexts.
    static func clean(_ text: String) -> String {
        var s = text
        let replacements: [(String, String)] = [
            ("\u{00A0}", " "), ("•", " · "), ("∙", " · "), ("●", " · "), ("–", "-"), ("—", "-"),
            ("＄", "$"), ("’", "'"), ("\u{2009}", " "),
        ]
        for (from, to) in replacements { s = s.replacingOccurrences(of: from, with: to) }
        s = sDollar.replace(in: s) { _ in "$" }
        let withMoney = s
        s = moneyLoose.replace(in: withMoney) { match in repairDigits(String(withMoney[match.range])) }
        let withMiles = s
        s = milesLoose.replace(in: withMiles) { match in repairDigits(String(withMiles[match.range])) }
        // Collapse whitespace.
        s = s.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).joined(separator: " ")
        return s
    }

    static func repairDigits(_ token: String) -> String {
        // Only repair tokens that already contain a real digit.
        guard token.contains(where: { $0.isASCII && $0.isNumber }) else { return token }
        var out = ""
        for ch in token {
            switch ch {
            case "O", "o": out.append("0")
            case "I", "l", "|": out.append("1")
            default: out.append(ch)
            }
        }
        // "4,2" (comma decimal) → "4.2" only for a single comma followed by 1–2 digits at the end.
        if let commaIndex = out.lastIndex(of: ","), out.filter({ $0 == "," }).count == 1 {
            let after = out[out.index(after: commaIndex)...]
            if (1...2).contains(after.count), after.allSatisfy({ $0.isNumber }) {
                out.replaceSubrange(commaIndex...commaIndex, with: ".")
            }
        }
        return out
    }

    func neighbors(of line: Line, in lines: [Line]) -> [Line] {
        lines.filter { other in
            guard other.index != line.index else { return false }
            let window = max(line.box.height, other.box.height) * 2.5 + 0.005
            return abs(other.box.midY - line.box.midY) <= window
        }
    }

    static func containsAny(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    // MARK: - Payout

    struct PayoutPick {
        let value: Decimal
        let confidence: Double
    }

    func pickPayout(_ lines: [Line], notes: inout [String]) -> PayoutPick? {
        var candidates: [MoneyCandidate] = []
        for line in lines {
            let matches = Self.money.matches(in: line.text)
            let isRangeLine = matches.count == 2 && (line.text.contains("-") || line.lower.contains(" to "))
            for (matchIndex, match) in matches.enumerated() {
                if isRangeLine && matchIndex == 1 { continue } // use the lower bound of a range
                guard let intPart = match.group(2) else { continue }
                let cents = match.group(3)
                let numberText = intPart.replacingOccurrences(of: ",", with: "") + (cents.map { "." + ($0.count == 1 ? $0 + "0" : $0) } ?? "")
                guard let value = DecimalMath.parse(numberText) else { continue }
                let after = line.lower[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
                let isRate = after.hasPrefix("/") || after.hasPrefix("per ") || after.hasPrefix("an hour") || after.hasPrefix("hr")
                candidates.append(MoneyCandidate(value: value, line: line, isPlus: match.group(1) != nil,
                                                 hasCents: cents != nil, isRateOrBonus: isRate))
            }
        }

        // Fallback: a 2-decimal number next to "Guaranteed" when OCR dropped the "$".
        if candidates.isEmpty {
            for line in lines {
                let near = [line] + neighbors(of: line, in: lines)
                guard near.contains(where: { Self.containsAny($0.lower, Self.payoutPositiveStrong) }) else { continue }
                for match in Self.bareDecimalMoney.matches(in: line.text) {
                    guard let text = match.group(1), let value = DecimalMath.parse(text) else { continue }
                    var candidate = MoneyCandidate(value: value, line: line, isPlus: false, hasCents: true, isRateOrBonus: false)
                    candidate.fromFallback = true
                    candidates.append(candidate)
                }
            }
            if !candidates.isEmpty { notes.append("Payout read without a $ sign next to “Guaranteed”.") }
        }

        candidates.removeAll { $0.isRateOrBonus || $0.value <= 0 || $0.value > OfferEvaluator.maximumPlausiblePayout }
        guard !candidates.isEmpty else {
            notes.append("No payout found.")
            return nil
        }

        let maxHeight = candidates.map(\.line.box.height).max() ?? 1
        for i in candidates.indices {
            let c = candidates[i]
            var score = 0.0
            let same = c.line.lower
            let near = neighbors(of: c.line, in: lines).map(\.lower)
            if Self.containsAny(same, Self.payoutPositiveStrong) { score += 3 }
            else if near.contains(where: { Self.containsAny($0, Self.payoutPositiveStrong) }) { score += 2.5 }
            if Self.containsAny(same, Self.payoutPositiveWeak) || near.contains(where: { Self.containsAny($0, Self.payoutPositiveWeak) }) { score += 0.5 }
            if Self.containsAny(same, Self.payoutNegative) { score -= 4 }
            if c.isPlus { score -= 3 }
            if !c.hasCents { score -= 1 }
            score += 2 * (c.line.box.height / max(maxHeight, 1e-6))
            candidates[i].score = score
        }
        candidates.sort { $0.score != $1.score ? $0.score > $1.score : $0.line.index < $1.line.index }
        let best = candidates[0]

        var certainty: Double
        let distinctValues = Set(candidates.map(\.value))
        if distinctValues.count == 1 {
            certainty = 0.95
        } else if candidates.count > 1, candidates[1].value != best.value, best.score - candidates[1].score < 0.75 {
            certainty = 0.5
            notes.append("Several dollar amounts with similar weight: \(candidates.prefix(3).map { Fmt.money($0.value) }.joined(separator: ", ")).")
        } else {
            certainty = Self.containsAny(best.line.lower, Self.payoutPositiveStrong) ||
                neighbors(of: best.line, in: lines).contains(where: { Self.containsAny($0.lower, Self.payoutPositiveStrong) }) ? 0.95 : 0.8
        }
        if best.fromFallback { certainty = min(certainty, 0.65) }
        if best.isPlus { certainty = min(certainty, 0.4) }
        if !best.hasCents && best.value >= 100 {
            certainty = min(certainty, 0.45)
            notes.append("Payout \(Fmt.money(best.value)) has no cents; the decimal point may have been missed.")
        }
        return PayoutPick(value: best.value, confidence: certainty * best.line.confidence)
    }

    // MARK: - Miles

    struct MilesPick {
        let value: Decimal
        let confidence: Double
        let line: Line
        let isIncremental: Bool
    }

    func pickMiles(_ lines: [Line], notes: inout [String]) -> MilesPick? {
        var candidates: [MilesCandidate] = []
        for line in lines {
            for match in Self.miles.matches(in: line.text) {
                guard let number = match.group(2)?.replacingOccurrences(of: ",", with: "."),
                      let value = DecimalMath.parse(number), value >= dec("0.1"), value <= OfferEvaluator.maximumPlausibleMiles else { continue }
                let unit = (match.group(3) ?? "").lowercased()
                let incremental = match.group(1) != nil || Self.containsAny(line.lower, ["added", "additional", "extra"])
                candidates.append(MilesCandidate(value: value, line: line, isIncremental: incremental, weakUnit: unit == "ml"))
            }
        }
        // Prefer real "mi" units over the "ml" OCR confusion.
        if candidates.contains(where: { !$0.weakUnit }) { candidates.removeAll { $0.weakUnit } }
        guard !candidates.isEmpty else {
            notes.append("No mileage found.")
            return nil
        }

        let maxHeight = candidates.map(\.line.box.height).max() ?? 1
        for i in candidates.indices {
            let c = candidates[i]
            var score = 1.5 * (c.line.box.height / max(maxHeight, 1e-6))
            if Self.containsAny(c.line.lower, ["total", "distance", "trip", "route"]) { score += 2.5 }
            if c.line.lower.contains("away") { score -= 1.5 }
            if Self.containsAny(c.line.lower, ["deliver by", "guaranteed", "·"]) { score += 0.5 }
            candidates[i].score = score
        }

        let distinct = Array(Set(candidates.map(\.value))).sorted()
        let chosen: MilesCandidate
        var certainty: Double
        if distinct.count == 1 {
            chosen = candidates.max { $0.score < $1.score }!
            certainty = 0.95
        } else if let total = distinct.last,
                  distinct.count >= 3,
                  abs(DecimalMath.double(distinct.dropLast().reduce(0, +) - total)) <= 0.15 {
            // A total equal to the sum of the per-stop distances.
            chosen = candidates.first { $0.value == total }!
            certainty = 0.9
        } else {
            candidates.sort { $0.score != $1.score ? $0.score > $1.score : $0.value > $1.value }
            chosen = candidates[0]
            let runnerUp = candidates.first { $0.value != chosen.value }
            if let runnerUp, chosen.score - runnerUp.score < 0.75 {
                certainty = 0.5
                notes.append("Several distances found: \(distinct.map(Fmt.miles).joined(separator: ", ")).")
            } else {
                certainty = 0.8
            }
        }
        if chosen.weakUnit { certainty *= 0.85 }
        return MilesPick(value: chosen.value, confidence: certainty * chosen.line.confidence, line: chosen.line, isIncremental: chosen.isIncremental)
    }

    // MARK: - Time

    struct TimePick {
        let minutes: Decimal
        let confidence: Double
    }

    func pickMinutes(_ lines: [Line], milesLine: Line?, notes: inout [String]) -> TimePick? {
        let excluded = ["sec", "ago", "late", "expire", "away", "wait", "accept within", "respond"]
        var durations: [(minutes: Int, line: Line, labelled: Bool)] = []
        for line in lines where !Self.containsAny(line.lower, excluded) {
            var consumed: [Range<String.Index>] = []
            for match in Self.hoursMinutes.matches(in: line.lower) {
                guard let h = match.group(1).flatMap(Int.init) else { continue }
                let m = match.group(2).flatMap(Int.init) ?? 0
                // Avoid reading "7:45 pm" style text; hours must be followed by an hour unit.
                durations.append((h * 60 + m, line, Self.timeLabel.contains(line.lower)))
                consumed.append(match.range)
            }
            for match in Self.minutesOnly.matches(in: line.lower) {
                if consumed.contains(where: { $0.overlaps(match.range) }) { continue }
                guard let m = match.group(1).flatMap(Int.init) else { continue }
                durations.append((m, line, Self.timeLabel.contains(line.lower)))
            }
        }
        durations.removeAll { $0.minutes <= 0 || $0.minutes > 300 }

        if let labelled = durations.first(where: { $0.labelled }) {
            return TimePick(minutes: Decimal(labelled.minutes), confidence: 0.85 * labelled.line.confidence)
        }

        // "Deliver by 7:45 PM"
        for line in lines where Self.containsAny(line.lower, ["deliver by", "dropoff by", "drop off by", "drop-off by", "arrive by", "deliver before"]) {
            if let match = Self.clock.firstMatch(in: line.lower),
               let hour = match.group(1).flatMap(Int.init), let minute = match.group(2).flatMap(Int.init),
               let minutes = minutesUntil(hour: hour, minute: minute, meridiem: match.group(3)) {
                return TimePick(minutes: Decimal(minutes), confidence: 0.8 * line.confidence)
            }
        }

        // A duration on the same row as (or next to) the mileage.
        if let milesLine {
            if let sameRow = durations.first(where: { $0.line.index == milesLine.index || $0.line.box.verticalOverlap(with: milesLine.box) > 0.5 }) {
                return TimePick(minutes: Decimal(sameRow.minutes), confidence: 0.75 * sameRow.line.confidence)
            }
            let near = durations.filter { abs($0.line.box.midY - milesLine.box.midY) <= max(milesLine.box.height, $0.line.box.height) * 2.5 }
            if near.count == 1 {
                return TimePick(minutes: Decimal(near[0].minutes), confidence: 0.6 * near[0].line.confidence)
            }
        }
        if durations.count > 1 { notes.append("Several durations found; delivery time estimated instead.") }
        return nil
    }

    /// Minutes from `referenceDate` until the given clock time (today, or tomorrow after midnight).
    func minutesUntil(hour: Int, minute: Int, meridiem: String?) -> Int? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        var hourOptions: [Int]
        switch meridiem?.lowercased() {
        case "a"?: hourOptions = [hour % 12]
        case "p"?: hourOptions = [hour % 12 + 12]
        default: hourOptions = hour >= 13 ? [hour] : [hour % 12, hour % 12 + 12]
        }
        var best: Int?
        for h in hourOptions {
            var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
            components.hour = h
            components.minute = minute
            components.second = 0
            guard var date = calendar.date(from: components) else { continue }
            if date.timeIntervalSince(referenceDate) < -120 {
                date = date.addingTimeInterval(86_400)
            }
            let minutes = Int((date.timeIntervalSince(referenceDate) / 60).rounded(.up))
            guard minutes >= 1, minutes <= 300 else { continue }
            if best == nil || minutes < best! { best = minutes }
        }
        return best
    }

    // MARK: - Merchants and destination

    struct MerchantPick {
        var names: [String]
        var labelCount: Int
        var confidence: Double
    }

    func isNameLike(_ line: Line) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        guard (2...48).contains(text.count) else { return false }
        if text.contains("$") { return false }
        if Self.miles.contains(text) || Self.minutesOnly.contains(line.lower) || Self.clock.contains(line.lower) { return false }
        let letters = text.filter { $0.isLetter }.count
        guard letters >= 2, Double(letters) / Double(text.count) >= 0.5 else { return false }
        if Self.addressLike.contains(line.lower) { return false }
        let lower = line.lower.trimmingCharacters(in: CharacterSet(charactersIn: " .:·-"))
        for phrase in Self.stopPhrases {
            if lower == phrase || lower.hasPrefix(phrase + " ") || lower.hasPrefix(phrase + ":") || lower.hasPrefix(phrase + "(") {
                return false
            }
        }
        if Self.evidenceKeywords.contains(where: { lower == $0 }) { return false }
        return true
    }

    func pickMerchants(_ lines: [Line]) -> MerchantPick {
        var names: [String] = []
        var labelCount = 0
        for (position, line) in lines.enumerated() {
            guard let match = Self.pickupLabel.firstMatch(in: line.text), line.text.count <= 60 else { continue }
            // Ignore lines like "2 pickups" or sentences that only mention pickup later.
            guard line.lower.hasPrefix("pick") || line.lower.hasPrefix("restaurant") || line.lower.hasPrefix("store") else { continue }
            labelCount += 1
            let remainder = (match.group(1) ?? "").trimmingCharacters(in: .whitespaces)
            if !remainder.isEmpty {
                let pseudo = Line(index: line.index, raw: remainder, text: remainder, lower: remainder.lowercased(), confidence: line.confidence, box: line.box)
                if isNameLike(pseudo) {
                    names.append(cleanName(remainder))
                    continue
                }
            }
            // Name-like lines directly below the label (several for "Pickups (2)").
            let plural = Self.containsAny(line.lower, ["pickups", "pick-ups", "pick ups", "restaurants", "stores", "("])
            let maxNames = plural ? 4 : 1
            var previous = line
            var found = 0
            for next in lines[(position + 1)...].prefix(6) where found < maxNames {
                let verticalGap = next.box.minY - previous.box.maxY
                guard verticalGap <= max(previous.box.height, next.box.height) * 3 + 0.01 else { break }
                if Self.pickupLabel.contains(next.text) || Self.dropoffLabel.contains(next.text) { break }
                if isNameLike(next) {
                    names.append(cleanName(next.text))
                    found += 1
                    previous = next
                    continue
                }
                // Skip address/detail lines under a found name; stop at anything else.
                if found > 0 && Self.addressLike.contains(next.lower) {
                    previous = next
                    continue
                }
                if found > 0 { break }
            }
        }
        var unique: [String] = []
        for name in names where !unique.contains(where: { MerchantName.key($0) == MerchantName.key(name) }) {
            unique.append(name)
        }
        if !unique.isEmpty {
            return MerchantPick(names: unique, labelCount: labelCount, confidence: 0.8)
        }

        // Fallback: name-like lines between the payout/mileage block and the buttons,
        // excluding anything adjacent to a drop-off label.
        let keyIndex = lines.lastIndex { Self.money.contains($0.text) || Self.miles.contains($0.text) } ?? -1
        let buttonIndex = lines.firstIndex { ["accept", "decline", "reject"].contains($0.lower.trimmingCharacters(in: .whitespaces)) } ?? lines.count
        guard keyIndex >= 0, keyIndex + 1 < buttonIndex else {
            return MerchantPick(names: [], labelCount: labelCount, confidence: 0)
        }
        var fallback: [String] = []
        var skipNext = false
        for line in lines[(keyIndex + 1)..<buttonIndex] {
            if Self.dropoffLabel.contains(line.text) { skipNext = true; continue }
            if skipNext { skipNext = false; continue }
            if isNameLike(line) { fallback.append(cleanName(line.text)) }
        }
        if (1...3).contains(fallback.count) {
            return MerchantPick(names: fallback, labelCount: labelCount, confidence: 0.5)
        }
        return MerchantPick(names: [], labelCount: labelCount, confidence: 0)
    }

    func cleanName(_ text: String) -> String {
        var name = text.trimmingCharacters(in: CharacterSet(charactersIn: " ·-:"))
        for prefix in ["at ", "from ", "At ", "From "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        // Drop trailing distances such as "Chipotle · 1.2 mi".
        if let range = name.range(of: " · ") { name = String(name[..<range.lowerBound]) }
        return name
    }

    struct DestinationPick {
        var text: String?
        var labelCount: Int
    }

    func pickDestination(_ lines: [Line]) -> DestinationPick {
        var text: String?
        var labelCount = 0
        var consumed = Set<Int>()
        for (position, line) in lines.enumerated() {
            guard !consumed.contains(line.index) else { continue }
            guard line.text.count <= 60, let match = Self.dropoffLabel.firstMatch(in: line.text) else { continue }
            guard Self.containsAny(line.lower, ["drop", "deliver", "customer"]) else { continue }
            labelCount += 1
            guard text == nil else { continue }
            let remainder = (match.group(1) ?? "").trimmingCharacters(in: .whitespaces)
            if remainder.filter({ $0.isLetter }).count >= 3, remainder.lowercased() != "customer", remainder.lowercased() != "dropoff" {
                text = remainder
                continue
            }
            for next in lines[(position + 1)...].prefix(2) {
                let verticalGap = next.box.minY - line.box.maxY
                guard verticalGap <= max(line.box.height, next.box.height) * 3 + 0.01 else { break }
                let lower = next.lower
                if ["accept", "decline", "reject"].contains(lower) { break }
                if next.text.contains("$") || Self.pickupLabel.contains(next.text) { break }
                if Self.miles.contains(next.text) || Self.minutesOnly.contains(lower) || Self.clock.contains(lower) { continue }
                let letters = next.text.filter { $0.isLetter }.count
                if letters >= 3 || Self.zip.contains(next.text) {
                    text = next.text
                    consumed.insert(next.index)
                    break
                }
            }
        }
        if text == nil {
            // A ZIP code anywhere is still useful for area keyword matching.
            for line in lines where !line.text.contains("$") {
                if let match = Self.zip.firstMatch(in: line.text), let zip = match.group(1) {
                    text = zip
                    break
                }
            }
        }
        return DestinationPick(text: text, labelCount: labelCount)
    }
}
