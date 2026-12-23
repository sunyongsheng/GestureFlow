import SwiftUI
import GestureFlowCore

struct GestureTriggerButton: View {
    @EnvironmentObject private var l10n: LocalizationManager
    let trigger: GestureTrigger
    let onToggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onToggle) {
            MouseTriggerGlyph(trigger: trigger)
                .frame(width: 30, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Color(nsColor: .quaternarySystemFill) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isHovered ? Color.primary.opacity(0.10) : Color.clear,
                            lineWidth: 0.5
                        )
                )
        }
        .focusEffectDisabled()
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(accessibilityLabel)
    }

    private var helpText: String {
        switch trigger {
        case .rightMouse:
            return l10n.string(.gesturesTriggerToggleToMiddleHelp)
        case .middleMouse:
            return l10n.string(.gesturesTriggerToggleToRightHelp)
        }
    }

    private var accessibilityLabel: String {
        switch trigger {
        case .rightMouse:
            return l10n.string(.gesturesTriggerRightMouse)
        case .middleMouse:
            return l10n.string(.gesturesTriggerMiddleMouse)
        }
    }
}

private struct MouseTriggerGlyph: View {
    let trigger: GestureTrigger

    var body: some View {
        Canvas { context, size in
            let bodyRect = CGRect(x: 3.5, y: 1.5, width: 9, height: 13)
            let outline = Path(roundedRect: bodyRect, cornerRadius: 4.5)
            let splitY: CGFloat = 7.0
            let centerX = bodyRect.midX

            var horizontalDivider = Path()
            horizontalDivider.move(to: CGPoint(x: bodyRect.minX + 0.3, y: splitY))
            horizontalDivider.addLine(to: CGPoint(x: bodyRect.maxX - 0.3, y: splitY))

            var verticalDivider = Path()
            verticalDivider.move(to: CGPoint(x: centerX, y: bodyRect.minY + 0.1))
            verticalDivider.addLine(to: CGPoint(x: centerX, y: splitY))

            let primary = Color.primary

            context.stroke(outline, with: .color(primary.opacity(0.52)), lineWidth: 1.2)
            context.stroke(horizontalDivider, with: .color(primary.opacity(0.38)), lineWidth: 1.0)
            context.stroke(verticalDivider, with: .color(primary.opacity(0.38)), lineWidth: 1.0)

            switch trigger {
            case .rightMouse:
                var rightClip = context
                rightClip.clip(to: outline)
                let rightHalf = Path(
                    CGRect(
                        x: centerX,
                        y: bodyRect.minY,
                        width: bodyRect.width / 2,
                        height: splitY - bodyRect.minY
                    )
                )
                rightClip.fill(rightHalf, with: .color(primary.opacity(0.90)))
            case .middleMouse:
                let wheel = Path(
                    roundedRect: CGRect(x: 6.7, y: 2.8, width: 2.6, height: 4.2),
                    cornerRadius: 1.3
                )
                context.fill(wheel, with: .color(primary.opacity(0.92)))
            }
        }
        .frame(width: 16, height: 16)
    }
}
