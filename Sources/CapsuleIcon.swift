import SwiftUI

struct CapsuleIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    let active: Bool

    private static let lightActive = draw(gray: 0, opacity: 1)
    private static let lightIdle = draw(gray: 0, opacity: 0.5)
    private static let darkActive = draw(gray: 1, opacity: 1)
    private static let darkIdle = draw(gray: 1, opacity: 0.5)

    private var icon: NSImage {
        if colorScheme == .dark {
            return active ? Self.darkActive : Self.darkIdle
        }
        return active ? Self.lightActive : Self.lightIdle
    }

    var body: some View {
        Image(nsImage: icon)
            .renderingMode(.original)
            .accessibilityLabel(active ? "Vyvanse, keeping awake" : "Vyvanse, off")
    }

    private static func draw(gray: CGFloat, opacity: CGFloat) -> NSImage {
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

            context.setFillColor(gray: gray, alpha: opacity)
            context.addArc(
                center: CGPoint(x: -halfStraight, y: 0), radius: radius,
                startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
            finishHalf(offset: 0)

            context.setFillColor(gray: gray, alpha: opacity * 0.65)
            context.addArc(
                center: CGPoint(x: halfStraight, y: 0), radius: radius,
                startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
            finishHalf(offset: gap)

            return true
        }
        image.isTemplate = false
        return image
    }
}
