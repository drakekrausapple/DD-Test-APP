import Foundation

/// Deterministic, locale-independent formatting used in notifications, the UI and tests.
///
/// DashProfit is a US-market tool (DoorDash pays in USD and advertises miles), so the
/// output is always `$1,234.56` style regardless of the device locale. This keeps
/// notification text identical between the app, the Live Scan extension and tests.
public enum Fmt {
    /// `$9.50`, `-$1.20`, `$1,250.00`.
    public static func money(_ value: Decimal) -> String {
        let rounded = DecimalMath.round(value, scale: 2)
        let negative = rounded < 0
        let magnitude = negative ? -rounded : rounded
        let cents = DecimalMath.cents(magnitude)
        let dollars = cents / 100
        let remainder = cents % 100
        let body = "$" + grouped(dollars) + "." + (remainder < 10 ? "0" : "") + String(remainder)
        return negative ? "-" + body : body
    }

    /// Whole-dollar money such as `$28/hr` used where cents are noise (Siri speech).
    public static func wholeMoney(_ value: Decimal) -> String {
        let rounded = DecimalMath.round(value, scale: 0)
        let negative = rounded < 0
        let magnitude = negative ? -rounded : rounded
        let body = "$" + grouped(NSDecimalNumber(decimal: magnitude).intValue)
        return negative ? "-" + body : body
    }

    /// `4.0 mi`, `12.35 mi`. Always at least one decimal, at most two.
    public static func miles(_ value: Decimal) -> String {
        decimalNumber(value, minFraction: 1, maxFraction: 2) + " mi"
    }

    /// Formats a rate like `$2.38/mi` or `$28.50/hr`.
    ///
    /// Normal half-up rounding is used, except when rounding would move a value that is
    /// *below* a decision threshold up to (or past) that threshold. In that case the
    /// value is rounded down so the display never contradicts the decision
    /// (e.g. $1.4968/mi is shown as `$1.49/mi`, not `$1.50/mi`, when the minimum is $1.50).
    public static func rate(_ value: Decimal, unit: String, thresholds: [Decimal] = []) -> String {
        money(displayRate(value, thresholds: thresholds)) + "/" + unit
    }

    public static func displayRate(_ value: Decimal, thresholds: [Decimal]) -> Decimal {
        let rounded = DecimalMath.round(value, scale: 2)
        for threshold in thresholds where value < threshold && rounded >= threshold {
            return DecimalMath.floor(value, scale: 2)
        }
        return rounded
    }

    /// `18 min`, `1 hr 5 min`.
    public static func minutes(_ value: Decimal) -> String {
        let total = max(0, NSDecimalNumber(decimal: DecimalMath.round(value, scale: 0)).intValue)
        if total < 60 { return "\(total) min" }
        let hours = total / 60
        let mins = total % 60
        return mins == 0 ? "\(hours) hr" : "\(hours) hr \(mins) min"
    }

    public static func percent(_ fraction: Double) -> String {
        let clamped = max(0, min(1, fraction))
        return "\(Int((clamped * 100).rounded()))%"
    }

    /// Plain decimal number with a bounded number of fraction digits.
    public static func decimalNumber(_ value: Decimal, minFraction: Int, maxFraction: Int) -> String {
        let rounded = DecimalMath.round(value, scale: maxFraction)
        let negative = rounded < 0
        let magnitude = negative ? -rounded : rounded
        let scaled = DecimalMath.round(magnitude * DecimalMath.pow10(maxFraction), scale: 0)
        let scaledInt = NSDecimalNumber(decimal: scaled).int64Value
        let divisor = Int64(pow(10.0, Double(maxFraction)))
        let whole = scaledInt / divisor
        var fraction = String(scaledInt % divisor)
        while fraction.count < maxFraction { fraction = "0" + fraction }
        while fraction.count > minFraction && fraction.hasSuffix("0") { fraction.removeLast() }
        let body = fraction.isEmpty ? grouped(Int(whole)) : grouped(Int(whole)) + "." + fraction
        return negative ? "-" + body : body
    }

    private static func grouped(_ value: Int) -> String {
        let digits = String(value)
        guard digits.count > 3 else { return digits }
        var result = ""
        for (index, ch) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 { result.append(",") }
            result.append(ch)
        }
        return result
    }
}
