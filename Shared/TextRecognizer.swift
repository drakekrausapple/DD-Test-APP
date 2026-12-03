import CoreGraphics
import CoreVideo
import DashProfitCore
import Foundation
import ImageIO
import Vision

/// On-device text recognition with Apple Vision. Never uses the network.
struct TextRecognizer {
    enum Level {
        case fast, accurate
    }

    var level: Level = .accurate

    func recognize(cgImage: CGImage, orientation: CGImagePropertyOrientation = .up) throws -> [OCRLine] {
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        return try perform(handler)
    }

    func recognize(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation = .up) throws -> [OCRLine] {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        return try perform(handler)
    }

    private func perform(_ handler: VNImageRequestHandler) throws -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level == .fast ? .fast : .accurate
        // Language correction can "fix" numbers into words; offers are mostly numbers.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        if level == .fast {
            request.minimumTextHeight = 0.012
        }
        try handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { observation -> OCRLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            // Vision uses a bottom-left origin; the parser expects top-left.
            return OCRLine(
                text: candidate.string,
                confidence: Double(candidate.confidence),
                box: TextBox(x: Double(box.minX), y: Double(1 - box.maxY), width: Double(box.width), height: Double(box.height))
            )
        }
    }
}

/// Efficient image decoding: ImageIO downsamples while decoding, so a full-resolution
/// screenshot is never fully decompressed into memory.
enum ImageLoader {
    static let defaultMaxPixelSize = 2200

    static func cgImage(from data: Data, maxPixelSize: Int = defaultMaxPixelSize) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    static func cgImage(from url: URL, maxPixelSize: Int = defaultMaxPixelSize) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as [CFString: Any] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
