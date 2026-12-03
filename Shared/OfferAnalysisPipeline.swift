import CoreGraphics
import CoreVideo
import DashProfitCore
import Foundation
import ImageIO

/// Timings of one analysis, in milliseconds.
struct PipelineTimings: Codable, Equatable {
    var decodeMs: Double = 0
    var recognitionMs: Double = 0
    var parseAndEvaluateMs: Double = 0

    var totalMs: Double { decodeMs + recognitionMs + parseAndEvaluateMs }

    var summary: String {
        String(format: "%.0f ms (decode %.0f, OCR %.0f, analysis %.0f)", totalMs, decodeMs, recognitionMs, parseAndEvaluateMs)
    }
}

struct PipelineResult {
    var analysis: OfferAnalysis
    var parse: OfferParseResult?
    var recognizedLines: [OCRLine]
    var timings: PipelineTimings

    /// True when no text at all was recognized (blank or non-screenshot image).
    var noTextFound: Bool { parse != nil && recognizedLines.isEmpty }
}

enum PipelineError: LocalizedError {
    case unreadableImage
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "The image could not be read."
        case .recognitionFailed(let message): return "Text recognition failed: \(message)"
        }
    }
}

/// Image → Vision OCR → parser → decision engine. Stateless and free of side effects:
/// callers decide about duplicates, storage and notifications.
struct OfferAnalysisPipeline {
    var settings: DecisionSettings
    var restaurants: RestaurantKnowledge
    var recognitionLevel: TextRecognizer.Level = .accurate
    var calendar: Calendar = .current

    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func ms(since start: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000 }

    /// Decodes, recognizes and analyzes image data. OCR runs off the calling thread.
    func analyze(imageData: Data, source: CaptureSource, now: Date = Date()) async throws -> PipelineResult {
        let start = Self.now()
        guard let image = ImageLoader.cgImage(from: imageData) else { throw PipelineError.unreadableImage }
        var result = try await analyze(cgImage: image, source: source, now: now)
        result.timings.decodeMs = Self.ms(since: start) - result.timings.recognitionMs - result.timings.parseAndEvaluateMs
        return result
    }

    func analyze(cgImage: CGImage, source: CaptureSource, now: Date = Date()) async throws -> PipelineResult {
        let recognizer = TextRecognizer(level: recognitionLevel)
        let ocrStart = Self.now()
        let lines: [OCRLine]
        do {
            lines = try await Task.detached(priority: .userInitiated) {
                try recognizer.recognize(cgImage: cgImage)
            }.value
        } catch {
            throw PipelineError.recognitionFailed(error.localizedDescription)
        }
        var timings = PipelineTimings()
        timings.recognitionMs = Self.ms(since: ocrStart)
        var result = analyze(lines: lines, source: source, now: now)
        result.timings.recognitionMs = timings.recognitionMs
        return result
    }

    /// Synchronous variant for the Live Scan extension (already on a background queue).
    func analyzeSync(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, source: CaptureSource, now: Date = Date()) throws -> PipelineResult {
        let ocrStart = Self.now()
        let lines = try TextRecognizer(level: recognitionLevel).recognize(pixelBuffer: pixelBuffer, orientation: orientation)
        let recognitionMs = Self.ms(since: ocrStart)
        var result = analyze(lines: lines, source: source, now: now)
        result.timings.recognitionMs = recognitionMs
        return result
    }

    func analyze(lines: [OCRLine], source: CaptureSource, now: Date = Date()) -> PipelineResult {
        let start = Self.now()
        let parser = OfferTextParser(referenceDate: now, calendar: calendar)
        let parse = parser.parse(lines, source: source)
        let analysis = OfferEvaluator.evaluate(parse.offer, settings: settings, restaurants: restaurants, now: now)
        var timings = PipelineTimings()
        timings.parseAndEvaluateMs = Self.ms(since: start)
        return PipelineResult(analysis: analysis, parse: parse, recognizedLines: lines, timings: timings)
    }

    /// Manual entry, Siri and verified values.
    func analyze(offer: Offer, now: Date = Date()) -> PipelineResult {
        let start = Self.now()
        let analysis = OfferEvaluator.evaluate(offer, settings: settings, restaurants: restaurants, now: now)
        var timings = PipelineTimings()
        timings.parseAndEvaluateMs = Self.ms(since: start)
        return PipelineResult(analysis: analysis, parse: nil, recognizedLines: [], timings: timings)
    }
}
