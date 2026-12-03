import DashProfitCore
import XCTest
@testable import DashProfit

/// End-to-end: rendered sample screens → Apple Vision OCR → parser → decision engine.
/// Runs on the iOS Simulator; real Dasher screenshots still need testing on a device.
final class OCRPipelineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func recognize(_ screen: SampleScreen) throws -> (OfferParseResult, [OCRLine]) {
        let data = try XCTUnwrap(SampleScreenshotRenderer.pngData(for: screen))
        let image = try XCTUnwrap(ImageLoader.cgImage(from: data))
        let lines = try TextRecognizer(level: .accurate).recognize(cgImage: image)
        let parser = OfferTextParser(referenceDate: screen.referenceDate(calendar: calendar), calendar: calendar)
        return (parser.parse(lines, source: .importedScreenshot), lines)
    }

    func testRenderedSampleScreensAreReadCorrectly() throws {
        for screen in SampleScreens.all {
            let (parse, lines) = try recognize(screen)
            let text = lines.map(\.text).joined(separator: " | ")
            XCTAssertFalse(lines.isEmpty, "\(screen.id): no text recognized")
            XCTAssertEqual(parse.looksLikeOffer, screen.expected.looksLikeOffer, "\(screen.id): \(text)")
            guard screen.expected.looksLikeOffer else { continue }
            XCTAssertEqual(parse.offer.payout, screen.expected.payout, "\(screen.id) payout: \(text)")
            XCTAssertEqual(parse.offer.miles, screen.expected.miles, "\(screen.id) miles: \(text)")
            XCTAssertEqual(parse.offer.effectivePickupCount, screen.expected.pickups, "\(screen.id) pickups: \(text)")
            XCTAssertEqual(parse.offer.isShopping, screen.expected.isShopping, "\(screen.id) shopping: \(text)")
            XCTAssertEqual(parse.offer.isAddOn, screen.expected.isAddOn, "\(screen.id) add-on: \(text)")
            for merchant in screen.expected.merchants {
                XCTAssertTrue(
                    parse.offer.merchants.contains { MerchantName.key($0) == MerchantName.key(merchant) },
                    "\(screen.id): expected merchant \(merchant) in \(parse.offer.merchants) from \(text)"
                )
            }
        }
    }

    func testPipelineProducesARecommendationAndTimings() async throws {
        let screen = SampleScreens.single
        let data = try XCTUnwrap(SampleScreenshotRenderer.pngData(for: screen))
        var pipeline = OfferAnalysisPipeline(settings: DecisionSettings(), restaurants: .empty)
        pipeline.calendar = calendar
        let result = try await pipeline.analyze(imageData: data, source: .shortcut, now: screen.referenceDate(calendar: calendar))
        XCTAssertEqual(result.analysis.offer.payout, dec("9.50"))
        XCTAssertEqual(result.analysis.offer.miles, dec("4.0"))
        XCTAssertNotNil(result.analysis.verdict, "Expected a recommendation, got verification: \(result.analysis.primaryReason)")
        XCTAssertGreaterThan(result.timings.recognitionMs, 0)
        // Simulator timing is not representative of a device; this only guards against
        // pathological slowness. Device latency is measured in docs/TESTING.md.
        XCTAssertLessThan(result.timings.totalMs, 15_000)
    }

    func testBlankImageAsksForVerification() async throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 600))
        let data = renderer.pngData { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 600))
        }
        let pipeline = OfferAnalysisPipeline(settings: DecisionSettings(), restaurants: .empty)
        let result = try await pipeline.analyze(imageData: data, source: .shortcut)
        XCTAssertTrue(result.recognizedLines.isEmpty)
        XCTAssertTrue(result.analysis.needsVerification)
        XCTAssertNil(result.analysis.verdict)
    }

    func testUnreadableDataThrows() async {
        let pipeline = OfferAnalysisPipeline(settings: DecisionSettings(), restaurants: .empty)
        do {
            _ = try await pipeline.analyze(imageData: Data("not an image".utf8), source: .shortcut)
            XCTFail("Expected an error")
        } catch PipelineError.unreadableImage {
            // expected
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testImageLoaderDownsamples() throws {
        let data = try XCTUnwrap(SampleScreenshotRenderer.pngData(for: SampleScreens.single))
        let image = try XCTUnwrap(ImageLoader.cgImage(from: data, maxPixelSize: 1000))
        XCTAssertLessThanOrEqual(max(image.width, image.height), 1000)
    }
}
