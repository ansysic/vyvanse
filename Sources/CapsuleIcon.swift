import SwiftUI

struct CapsuleIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    let active: Bool

    private static let lightActive = draw(gray: 0, upperAlpha: 0.58, lowerAlpha: 1.0)
    private static let lightIdle = draw(gray: 0, upperAlpha: 0.28, lowerAlpha: 0.48)
    private static let darkActive = draw(gray: 1, upperAlpha: 1.0, lowerAlpha: 0.58)
    private static let darkIdle = draw(gray: 1, upperAlpha: 0.52, lowerAlpha: 0.30)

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

    private static func draw(gray: CGFloat, upperAlpha: CGFloat, lowerAlpha: CGFloat) -> NSImage {
        let upperFill = NSColor(srgbRed: gray, green: gray, blue: gray, alpha: upperAlpha).cgColor
        let lowerFill = NSColor(srgbRed: gray, green: gray, blue: gray, alpha: lowerAlpha).cgColor

        let radius: CGFloat = 4.4
        let halfStraight: CGFloat = 3.6
        let arcCenter = CGPoint(x: -9.08, y: 0)
        let upperArcRadius: CGFloat = 10.375
        let lowerArcRadius: CGFloat = 9.225
        let upperEdgeX: CGFloat = 0.316
        let lowerEdgeX: CGFloat = -0.972
        let upperAngle = atan2(radius, upperEdgeX - arcCenter.x)
        let lowerAngle = atan2(radius, lowerEdgeX - arcCenter.x)

        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }

            context.translateBy(x: rect.midX, y: rect.midY)
            context.rotate(by: .pi / 4)
            context.scaleBy(x: 1.2, y: 1.2)

            context.setFillColor(upperFill)
            context.move(to: CGPoint(x: upperEdgeX, y: radius))
            context.addLine(to: CGPoint(x: halfStraight, y: radius))
            context.addArc(
                center: CGPoint(x: halfStraight, y: 0), radius: radius,
                startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
            context.addLine(to: CGPoint(x: upperEdgeX, y: -radius))
            context.addArc(
                center: arcCenter, radius: upperArcRadius,
                startAngle: -upperAngle, endAngle: upperAngle, clockwise: false)
            context.closePath()
            context.fillPath()

            context.setFillColor(lowerFill)
            context.move(to: CGPoint(x: lowerEdgeX, y: -radius))
            context.addLine(to: CGPoint(x: -halfStraight, y: -radius))
            context.addArc(
                center: CGPoint(x: -halfStraight, y: 0), radius: radius,
                startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true)
            context.addLine(to: CGPoint(x: lowerEdgeX, y: radius))
            context.addArc(
                center: arcCenter, radius: lowerArcRadius,
                startAngle: lowerAngle, endAngle: -lowerAngle, clockwise: true)
            context.closePath()
            context.fillPath()

            return true
        }
        image.isTemplate = false
        return image
    }
}
