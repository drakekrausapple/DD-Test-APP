import XCTest
@testable import DashProfitCore

final class ScreenChangeDetectorTests: XCTestCase {
    private func screen(_ value: UInt8, count: Int = 512) -> [UInt8] { Array(repeating: value, count: count) }

    func testFirstFrameWaitsForStability() {
        var detector = ScreenChangeDetector()
        XCTAssertEqual(detector.evaluate(screen(40)), .changing)
        XCTAssertEqual(detector.evaluate(screen(40)), .readyToRead)
    }

    func testStableScreenIsReadOnlyOnce() {
        var detector = ScreenChangeDetector()
        let offer = screen(40)
        _ = detector.evaluate(offer)
        XCTAssertEqual(detector.evaluate(offer), .readyToRead)
        detector.markRead(offer)
        XCTAssertEqual(detector.evaluate(offer), .unchanged)
        XCTAssertEqual(detector.evaluate(offer), .unchanged)
    }

    func testSmallLocalChangeLikeACountdownIsIgnored() {
        var detector = ScreenChangeDetector()
        let offer = screen(40)
        _ = detector.evaluate(offer)
        _ = detector.evaluate(offer)
        detector.markRead(offer)
        var ticking = offer
        for index in 0..<10 { ticking[index] = 200 } // ~2% of cells
        XCTAssertEqual(detector.evaluate(ticking), .unchanged)
    }

    func testAnimationIsNotReadUntilItSettles() {
        var detector = ScreenChangeDetector()
        let map = screen(40)
        _ = detector.evaluate(map)
        _ = detector.evaluate(map)
        detector.markRead(map)
        // Offer card sliding in: consecutive frames differ a lot.
        XCTAssertEqual(detector.evaluate(screen(90)), .changing)
        XCTAssertEqual(detector.evaluate(screen(140)), .changing)
        // Settled on a new screen.
        XCTAssertEqual(detector.evaluate(screen(140)), .readyToRead)
    }

    func testSignatureSizeChangeRestarts() {
        var detector = ScreenChangeDetector()
        _ = detector.evaluate(screen(40))
        XCTAssertEqual(detector.evaluate(screen(40, count: 100)), .changing)
    }

    func testChangedShare() {
        XCTAssertEqual(ScreenChangeDetector.changedShare([0, 0, 0, 0], [0, 50, 0, 50], cellThreshold: 18), 0.5)
        XCTAssertEqual(ScreenChangeDetector.changedShare([0], [10], cellThreshold: 18), 0)
        XCTAssertEqual(ScreenChangeDetector.changedShare([], [], cellThreshold: 18), 1)
    }
}
