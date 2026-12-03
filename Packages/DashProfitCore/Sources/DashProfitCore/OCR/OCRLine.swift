import Foundation

/// A normalized rectangle with a **top-left** origin (0...1 on both axes).
/// The iOS layer converts Vision's bottom-left boxes into this form.
public struct TextBox: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midY: Double { y + height / 2 }
    public var midX: Double { x + width / 2 }

    /// Fraction of the smaller box's height shared vertically with `other`.
    public func verticalOverlap(with other: TextBox) -> Double {
        let overlap = min(maxY, other.maxY) - max(minY, other.minY)
        let smaller = max(min(height, other.height), 1e-6)
        return max(0, overlap) / smaller
    }
}

/// One line of recognized text, as produced by Apple Vision (or a test fixture).
public struct OCRLine: Codable, Equatable, Sendable {
    public var text: String
    /// Recognition confidence 0...1.
    public var confidence: Double
    public var box: TextBox

    public init(text: String, confidence: Double = 1, box: TextBox) {
        self.text = text
        self.confidence = confidence
        self.box = box
    }

    /// Convenience for fixtures: a full-width line at vertical position `y` with height `h`.
    public init(_ text: String, y: Double, h: Double = 0.022, x: Double = 0.06, w: Double = 0.6, confidence: Double = 0.98) {
        self.init(text: text, confidence: confidence, box: TextBox(x: x, y: y, width: w, height: h))
    }
}
