import CoreMedia
import CoreVideo
import DashProfitCore
import Foundation
import ImageIO
import ReplayKit

/// Live Scan: a ReplayKit Broadcast Upload Extension that runs only while the driver has
/// started a screen broadcast to DashProfit. Frames are examined in memory on this iPhone;
/// nothing is uploaded or saved.
///
/// Work per frame is kept tiny: at most two frames per second are looked at, a 16×32
/// brightness grid decides whether the screen changed and settled, a fast OCR pass
/// checks for offer words, and only then does the accurate OCR pass run.
final class SampleHandler: RPBroadcastSampleHandler {
    private let store = SharedStore.shared
    private let workQueue = DispatchQueue(label: "com.dashprofit.livescan.ocr", qos: .userInitiated)
    private let lock = NSLock()

    // Guarded by `lock`.
    private var isProcessing = false
    private var detector = ScreenChangeDetector()
    private var lastExamined: CFAbsoluteTime = 0
    private var status = LiveScanStatus(isRunning: false, updatedAt: Date(), framesExamined: 0, screensRead: 0, offersFound: 0, lastMessage: "")
    private var lastStatusWrite: CFAbsoluteTime = 0

    // Configuration (reloaded periodically so Settings changes apply without restarting).
    private var settings = DecisionSettings()
    private var knowledge = RestaurantKnowledge.empty
    private var options = AppOptions()
    private var configurationLoadedAt: CFAbsoluteTime = 0

    private let examineInterval: CFAbsoluteTime = 0.5
    private let configurationInterval: CFAbsoluteTime = 30

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard AppGroup.isAvailable else {
            let error = NSError(domain: "DashProfit", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Live Scan needs DashProfit's App Group, which is not set up in this build. Use the Back Tap shortcut instead.",
            ])
            finishBroadcastWithError(error)
            return
        }
        reloadConfiguration()
        lock.lock()
        detector.reset()
        status = LiveScanStatus(isRunning: true, updatedAt: Date(), framesExamined: 0, screensRead: 0, offersFound: 0, lastMessage: "Watching for offers…")
        lock.unlock()
        writeStatus(force: true)
    }

    override func broadcastPaused() {
        updateStatus(message: "Paused")
    }

    override func broadcastResumed() {
        lock.lock()
        detector.reset()
        lock.unlock()
        updateStatus(message: "Watching for offers…")
    }

    override func broadcastFinished() {
        lock.lock()
        status.isRunning = false
        status.lastMessage = "Stopped"
        lock.unlock()
        writeStatus(force: true)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        let now = CFAbsoluteTimeGetCurrent()

        lock.lock()
        guard !isProcessing, now - lastExamined >= examineInterval else {
            lock.unlock()
            return
        }
        lastExamined = now
        lock.unlock()

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let signature = FrameSignature.make(from: pixelBuffer) else { return }
        let orientation = Self.orientation(of: sampleBuffer)

        lock.lock()
        status.framesExamined += 1
        let decision = detector.evaluate(signature)
        guard decision == .readyToRead else {
            lock.unlock()
            writeStatus(force: false)
            return
        }
        detector.markRead(signature)
        isProcessing = true
        lock.unlock()

        workQueue.async { [weak self] in
            guard let self else { return }
            autoreleasepool {
                self.read(pixelBuffer, orientation: orientation)
            }
        }
    }

    // MARK: - Reading a settled screen

    private func read(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        lock.lock()
        let isStale = CFAbsoluteTimeGetCurrent() - configurationLoadedAt > configurationInterval
        lock.unlock()
        if isStale {
            reloadConfiguration()
        }
        let now = Date()

        // 1. Fast pass: is this an offer screen at all?
        let quickLines = (try? TextRecognizer(level: .fast).recognize(pixelBuffer: pixelBuffer, orientation: orientation)) ?? []
        let quick = OfferTextParser(referenceDate: now).parse(quickLines, source: .liveScan)
        let mightBeOffer = quick.looksLikeOffer || (!quick.evidence.isEmpty && quickLines.contains { $0.text.contains("$") })
        lock.lock()
        status.screensRead += 1
        lock.unlock()
        guard mightBeOffer else {
            finishProcessing(message: "Watching for offers…")
            return
        }

        // 2. Accurate pass and decision.
        lock.lock()
        let settings = self.settings
        let knowledge = self.knowledge
        let options = self.options
        lock.unlock()
        let pipeline = OfferAnalysisPipeline(settings: settings, restaurants: knowledge, recognitionLevel: options.recognitionMode == .fast ? .fast : .accurate)
        guard let result = try? pipeline.analyzeSync(pixelBuffer: pixelBuffer, orientation: orientation, source: .liveScan, now: now),
              let parse = result.parse,
              parse.looksLikeOffer,
              !options.liveScanRequireStrongEvidence || parse.hasStrongEvidence
        else {
            finishProcessing(message: "Screen checked — no offer found")
            return
        }

        Task {
            let outcome = await OfferProcessor.finish(result, sendNotification: true, store: self.store, notifications: .shared)
            if !outcome.isDuplicate {
                self.store.enqueueInbox(outcome.analysis)
                LiveScanSignal.post()
            }
            self.lock.lock()
            if !outcome.isDuplicate { self.status.offersFound += 1 }
            self.lock.unlock()
            let message = outcome.isDuplicate
                ? "Same offer as before — no new alert"
                : "\(outcome.analysis.headline) (\(Int(outcome.timings.totalMs)) ms)"
            self.finishProcessing(message: message)
        }
    }

    private func finishProcessing(message: String) {
        lock.lock()
        isProcessing = false
        status.lastMessage = message
        lock.unlock()
        writeStatus(force: true)
    }

    // MARK: - Helpers

    private func reloadConfiguration() {
        let settings = store.loadSettings()
        let knowledge = store.loadRestaurantKnowledge()
        let options = store.loadOptions()
        lock.lock()
        self.settings = settings
        self.knowledge = knowledge
        self.options = options
        configurationLoadedAt = CFAbsoluteTimeGetCurrent()
        lock.unlock()
    }

    private func updateStatus(message: String) {
        lock.lock()
        status.lastMessage = message
        lock.unlock()
        writeStatus(force: true)
    }

    private func writeStatus(force: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        guard force || now - lastStatusWrite > 3 else {
            lock.unlock()
            return
        }
        lastStatusWrite = now
        status.updatedAt = Date()
        let snapshot = status
        lock.unlock()
        store.saveLiveScanStatus(snapshot)
    }

    private static func orientation(of sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        guard let value = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
              let orientation = CGImagePropertyOrientation(rawValue: value.uint32Value) else { return .up }
        return orientation
    }
}

/// A 16 × 32 grid of average brightness values sampled from the frame's luma plane
/// (or the green channel of BGRA frames). Reads ~2,500 pixels; no copies are made.
enum FrameSignature {
    static let columns = 16
    static let rows = 32

    static func make(from pixelBuffer: CVPixelBuffer) -> [UInt8]? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let base: UnsafeMutableRawPointer?
        let bytesPerRow: Int
        let width: Int
        let height: Int
        let bytesPerPixel: Int
        let channelOffset: Int

        switch format {
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
            base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
            bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
            height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
            bytesPerPixel = 1
            channelOffset = 0
        case kCVPixelFormatType_32BGRA:
            base = CVPixelBufferGetBaseAddress(pixelBuffer)
            bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            width = CVPixelBufferGetWidth(pixelBuffer)
            height = CVPixelBufferGetHeight(pixelBuffer)
            bytesPerPixel = 4
            channelOffset = 1 // green
        default:
            return nil
        }
        guard let base, width >= columns, height >= rows else { return nil }
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        var signature = [UInt8](repeating: 0, count: columns * rows)
        let cellWidth = width / columns
        let cellHeight = height / rows
        // Five samples per cell: centre and four inner points.
        let offsets: [(Double, Double)] = [(0.5, 0.5), (0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]
        for row in 0..<rows {
            for column in 0..<columns {
                var total = 0
                for (fx, fy) in offsets {
                    let x = column * cellWidth + Int(Double(cellWidth) * fx)
                    let y = row * cellHeight + Int(Double(cellHeight) * fy)
                    total += Int(pixels[y * bytesPerRow + x * bytesPerPixel + channelOffset])
                }
                signature[row * columns + column] = UInt8(total / offsets.count)
            }
        }
        return signature
    }
}
