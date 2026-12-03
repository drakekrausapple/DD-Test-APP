import Foundation

/// Decides when a Live Scan frame is worth reading, from coarse luminance signatures
/// (a small grid of 0–255 brightness values per frame).
///
/// * A frame is read only when the screen is **stable** (barely different from the previous
///   frame), so OCR never runs on a half-animated card.
/// * A stable screen is read only once: small local changes such as a countdown ring or a
///   clock do not count as a new screen.
/// This keeps text recognition, and therefore battery use, to a minimum.
public struct ScreenChangeDetector: Sendable {
    public enum Decision: Equatable, Sendable {
        /// Same screen as the last one read.
        case unchanged
        /// The screen is moving (scrolling, animating); wait.
        case changing
        /// A new, stable screen: read it.
        case readyToRead
    }

    /// Minimum brightness difference for a cell to count as changed.
    public var cellThreshold: Int
    /// Share of changed cells above which two frames are "different".
    public var changedFraction: Double

    private var previous: [UInt8]?
    private var reference: [UInt8]?

    public init(cellThreshold: Int = 18, changedFraction: Double = 0.04) {
        self.cellThreshold = cellThreshold
        self.changedFraction = changedFraction
    }

    public static func changedShare(_ a: [UInt8], _ b: [UInt8], cellThreshold: Int) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        var changed = 0
        for index in a.indices where abs(Int(a[index]) - Int(b[index])) >= cellThreshold {
            changed += 1
        }
        return Double(changed) / Double(a.count)
    }

    public mutating func evaluate(_ signature: [UInt8]) -> Decision {
        defer { previous = signature }
        guard let previous, previous.count == signature.count else { return .changing }
        if Self.changedShare(previous, signature, cellThreshold: cellThreshold) > changedFraction {
            return .changing
        }
        if let reference, reference.count == signature.count,
           Self.changedShare(reference, signature, cellThreshold: cellThreshold) <= changedFraction {
            return .unchanged
        }
        return .readyToRead
    }

    /// Call after reading a frame (whether or not it contained an offer).
    public mutating func markRead(_ signature: [UInt8]) {
        reference = signature
    }

    public mutating func reset() {
        previous = nil
        reference = nil
    }
}
