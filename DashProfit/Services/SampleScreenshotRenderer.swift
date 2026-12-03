import DashProfitCore
import UIKit

/// Draws the built-in sample offer screens as real images so the complete pipeline
/// (Vision OCR → parser → engine) can be tried in the app and tested in the simulator.
/// The layout is generic and does not reproduce any company's design.
enum SampleScreenshotRenderer {
    static let size = CGSize(width: 1179, height: 2556) // 393 × 852 pt at 3×

    static func image(for screen: SampleScreen) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            UIColor(white: 0.07, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))

            // A neutral "map" block and a card behind the text, to look like a phone screen.
            UIColor(red: 0.16, green: 0.2, blue: 0.24, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.3))
            UIColor(white: 0.12, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 24, y: size.height * 0.3, width: size.width - 48, height: size.height * 0.68), cornerRadius: 36).fill()

            for line in screen.lines {
                let box = line.box
                let fontSize = max(22, box.height * size.height * 0.9)
                let isAmount = line.text.contains("$") && fontSize > 60
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: fontSize, weight: isAmount ? .bold : .medium),
                    .foregroundColor: UIColor.white,
                ]
                // One line per text item, never wrapped, so OCR sees the same rows as the fixture.
                (line.text as NSString).draw(at: CGPoint(x: box.x * size.width, y: box.y * size.height), withAttributes: attributes)
            }
        }
    }

    static func pngData(for screen: SampleScreen) -> Data? {
        image(for: screen).pngData()
    }
}
