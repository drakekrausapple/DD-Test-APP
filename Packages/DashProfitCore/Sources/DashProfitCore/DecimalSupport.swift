import Foundation

/// Helpers for exact decimal arithmetic.
///
/// All money, mileage and rate thresholds in DashProfit use `Decimal` so that an
/// offer paying exactly $1.50 per mile is never rejected because of binary
/// floating-point error (for example `4.65 / 3.1` in `Double` is not exactly 1.5).
public enum DecimalMath {
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// Creates a decimal from a literal string such as `"0.35"`.
    /// Never use floating-point literals for money: `Decimal(0.35)` is inexact.
    public static func parse(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Reject anything that is not a plain decimal number.
        var sawDigit = false
        var sawDot = false
        for (index, ch) in trimmed.enumerated() {
            if ch.isASCII && ch.isNumber {
                sawDigit = true
            } else if ch == "." && !sawDot {
                sawDot = true
            } else if ch == "-" && index == 0 {
                continue
            } else {
                return nil
            }
        }
        guard sawDigit else { return nil }
        return Decimal(string: trimmed, locale: posix)
    }

    /// Rounds `value` to `scale` fractional digits.
    public static func round(_ value: Decimal, scale: Int, mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, mode)
        return result
    }

    /// Rounds toward negative infinity at `scale` digits, independent of platform quirks.
    public static func floor(_ value: Decimal, scale: Int) -> Decimal {
        let rounded = round(value, scale: scale, mode: .plain)
        if rounded <= value { return rounded }
        let step = pow10(-scale)
        return rounded - step
    }

    /// 10^exponent as a Decimal (exponent may be negative).
    public static func pow10(_ exponent: Int) -> Decimal {
        Decimal(sign: .plus, exponent: exponent, significand: 1)
    }

    public static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    /// Converts a `Double` (for example from an App Intent parameter) to a decimal
    /// rounded to `scale` digits, going through the shortest round-trip string so
    /// `9.5` becomes exactly `9.5`.
    public static func fromDouble(_ value: Double, scale: Int = 4) -> Decimal? {
        guard value.isFinite else { return nil }
        guard let parsed = Decimal(string: "\(value)", locale: posix) else { return nil }
        return round(parsed, scale: scale)
    }

    /// Integer cents for storage. Rounds half-up.
    public static func cents(_ value: Decimal) -> Int {
        let rounded = round(value * 100, scale: 0)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    public static func fromCents(_ cents: Int) -> Decimal {
        Decimal(cents) / 100
    }

    /// Hundredths (used for mileage storage).
    public static func hundredths(_ value: Decimal) -> Int {
        cents(value)
    }

    public static func fromHundredths(_ value: Int) -> Decimal {
        fromCents(value)
    }

    public static func clamp(_ value: Decimal, _ lower: Decimal, _ upper: Decimal) -> Decimal {
        Swift.max(lower, Swift.min(upper, value))
    }
}

/// Shorthand used throughout the engine for exact decimal constants.
/// `dec("1.50")` traps on an invalid literal, which only happens for programmer error.
@inline(__always)
public func dec(_ literal: String) -> Decimal {
    guard let value = DecimalMath.parse(literal) else {
        preconditionFailure("Invalid decimal literal: \(literal)")
    }
    return value
}

extension KeyedDecodingContainer {
    /// Decodes a decimal stored either as a string (preferred, exact) or a JSON number.
    func decimal(_ key: Key, default fallback: Decimal) -> Decimal {
        if let text = try? decodeIfPresent(String.self, forKey: key), let value = DecimalMath.parse(text) {
            return value
        }
        if let number = try? decodeIfPresent(Double.self, forKey: key), let value = DecimalMath.fromDouble(number) {
            return value
        }
        return fallback
    }

    func optionalDecimal(_ key: Key) -> Decimal? {
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            return DecimalMath.parse(text)
        }
        if let number = try? decodeIfPresent(Double.self, forKey: key) {
            return DecimalMath.fromDouble(number)
        }
        return nil
    }

    func value<T: Decodable>(_ type: T.Type, _ key: Key, default fallback: T) -> T {
        ((try? decodeIfPresent(type, forKey: key)) ?? nil) ?? fallback
    }
}

extension KeyedEncodingContainer {
    mutating func encodeDecimal(_ value: Decimal, forKey key: Key) throws {
        try encode(value.description, forKey: key)
    }

    mutating func encodeDecimalIfPresent(_ value: Decimal?, forKey key: Key) throws {
        if let value { try encodeDecimal(value, forKey: key) }
    }
}
