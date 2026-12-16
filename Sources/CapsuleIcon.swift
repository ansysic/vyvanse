import SwiftUI

struct CapsuleIcon: View {
    let active: Bool

    // Template images get the same menu bar tint and vibrancy as the system
    // icons, so only the relative alpha of each half is encoded here.
    private static let activeIcon = draw(opacity: 1)
    private static let idleIcon = draw(opacity: 0.5)

    // Measured in the menu bar: the battery's empty part matches a template
    // at exactly 0.5 alpha, the same secondary opacity SF Symbols use.
    private static let secondaryOpacity: CGFloat = 0.5

    var body: some View {
        Image(nsImage: active ? Self.activeIcon : Self.idleIcon)
            .accessibilityLabel(active ? "Vyvanse, keeping awake" : "Vyvanse, off")
    }

    private static func draw(opacity: CGFloat) -> NSImage {
        let radius: CGFloat = 4.2
        let halfStraight: CGFloat = 5.7
        let gap: CGFloat = 1.75

        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }

            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: .pi / 4)

            // Offset the same S-curve for both edges of the transparent seam.
            func finishHalf(offset: CGFloat) {
                context.addLine(to: CGPoint(x: -2.55 + offset, y: -radius))
                context.addCurve(
                    to: CGPoint(x: 0.9 + offset, y: radius),
                    control1: CGPoint(x: 2.1 + offset, y: -1),
                    control2: CGPoint(x: -3.75 + offset, y: 1))
                context.closePath()
                context.fillPath()
            }

            context.setFillColor(gray: 0, alpha: opacity)
            context.addArc(
                center: CGPoint(x: -halfStraight, y: 0), radius: radius,
                startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
            finishHalf(offset: 0)

            context.setFillColor(gray: 0, alpha: opacity * secondaryOpacity)
            context.addArc(
                center: CGPoint(x: halfStraight, y: 0), radius: radius,
                startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
            finishHalf(offset: gap)

            return true
        }
        image.isTemplate = true
        return image
    }
}
