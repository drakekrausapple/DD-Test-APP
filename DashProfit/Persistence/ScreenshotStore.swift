import Foundation
import UIKit

/// Optional, downscaled copies of analyzed screenshots. Nothing is written unless the
/// driver turns on "Keep Screenshots". Files live in the app's private container.
struct ScreenshotStore {
    let directory: URL

    init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("Screenshots", isDirectory: true)
    }

    func save(imageData: Data, id: UUID) -> String? {
        guard let image = ImageLoader.cgImage(from: imageData, maxPixelSize: 1400),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.6) else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = id.uuidString + ".jpg"
            var url = directory.appendingPathComponent(name)
            try jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return name
        } catch {
            return nil
        }
    }

    func url(for fileName: String) -> URL { directory.appendingPathComponent(fileName) }

    func delete(fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Removes leftovers in the app's temporary directory (for example files handed over
    /// by the share sheet or Shortcuts) older than `age` seconds.
    static func cleanTemporaryFiles(olderThan age: TimeInterval = 3600, now: Date = Date()) {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        guard let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for url in items {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modified) > age {
                try? fm.removeItem(at: url)
            }
        }
    }
}
