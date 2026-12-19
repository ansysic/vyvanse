import CoreGraphics
import SwiftUI

struct CapsuleIcon: View {
    let active: Bool
    let showsUpdate: Bool

    // Template images get the same menu bar tint and vibrancy as the system
    // icons, so only the relative alpha of each half is encoded here.
    private static let activeIcon = draw(opacity: 1, showsUpdate: false)
    private static let idleIcon = draw(opacity: 0.5, showsUpdate: false)
    private static let activeUpdateIcon = draw(opacity: 1, showsUpdate: true)
    private static let idleUpdateIcon = draw(opacity: 0.5, showsUpdate: true)

    // Measured in the menu bar: the battery's empty part matches a template
    // at exactly 0.5 alpha, the same secondary opacity SF Symbols use.
    private static let secondaryOpacity: CGFloat = 0.5

    private var icon: NSImage {
        if showsUpdate {
            return active ? Self.activeUpdateIcon : Self.idleUpdateIcon
        }
        return active ? Self.activeIcon : Self.idleIcon
    }

    private var label: String {
        let status = active ? "Vyvanse, keeping awake" : "Vyvanse, off"
        return showsUpdate ? status + ", update available" : status
    }

    var body: some View {
        Image(nsImage: icon)
            .accessibilityLabel(label)
    }

    private static func draw(opacity: CGFloat, showsUpdate: Bool) -> NSImage {
        let radius: CGFloat = 4.2
        let halfStraight: CGFloat = 5.7
        let gap: CGFloat = 1.75

        // Update badge geometry, measured in the 18×18 menu bar image.
        let updateScale: CGFloat = 0.92
        let capsuleCenter = CGPoint(x: 8.2, y: 9.8)
        let orbCenter = CGPoint(x: 13, y: 5)
        let orbRadius: CGFloat = 4.8
        let clearance: CGFloat = 0.9

        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }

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

            func drawCapsule() {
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
            }

            func drawOrb() {
                context.saveGState()
                defer { context.restoreGState() }

                let orb = CGMutablePath()
                orb.addEllipse(in: CGRect(
                    x: orbCenter.x - orbRadius, y: orbCenter.y - orbRadius,
                    width: orbRadius * 2, height: orbRadius * 2))

                // Down arrow, cut out of the orb with the even-odd fill rule.
                let cx = orbCenter.x
                let cy = orbCenter.y
                let arrow = CGMutablePath()
                arrow.move(to: CGPoint(x: cx - 0.9, y: cy + 2.55))
                arrow.addLine(to: CGPoint(x: cx + 0.9, y: cy + 2.55))
                arrow.addLine(to: CGPoint(x: cx + 0.9, y: cy + 0.45))
                arrow.addLine(to: CGPoint(x: cx + 2.475, y: cy + 0.45))
                arrow.addLine(to: CGPoint(x: cx, y: cy - 2.55))
                arrow.addLine(to: CGPoint(x: cx - 2.475, y: cy + 0.45))
                arrow.addLine(to: CGPoint(x: cx - 0.9, y: cy + 0.45))
                arrow.closeSubpath()
                orb.addPath(arrow)

                context.addPath(orb)
                context.setFillColor(gray: 0, alpha: 1)
                context.fillPath(using: .evenOdd)
            }

            if showsUpdate {
                // A transparent ring around the orb keeps the two shapes from
                // merging, regardless of the menu bar's background.
                context.saveGState()
                let clearanceRadius = orbRadius + clearance
                context.addRect(rect)
                context.addEllipse(in: CGRect(
                    x: orbCenter.x - clearanceRadius, y: orbCenter.y - clearanceRadius,
                    width: clearanceRadius * 2, height: clearanceRadius * 2))
                context.clip(using: .evenOdd)

                context.translateBy(x: capsuleCenter.x, y: capsuleCenter.y)
                context.scaleBy(x: updateScale, y: updateScale)
                context.rotate(by: .pi / 4)
                drawCapsule()
                context.restoreGState()

                drawOrb()
            } else {
                context.translateBy(x: rect.midX, y: rect.midY)
                context.rotate(by: .pi / 4)
                drawCapsule()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
