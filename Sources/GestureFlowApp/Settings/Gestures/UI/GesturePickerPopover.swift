import SwiftUI

struct GesturePickerPopover<Accessory: View, Content: View>: View {
    let title: String
    let contentWidth: CGFloat
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                accessory()
            }

            Divider()

            content()
        }
        .frame(width: contentWidth, alignment: .leading)
        .padding(12)
    }
}

struct GesturePickerOptionHighlight: ViewModifier {
    var isSelected = false
    var idleFill: Color = .clear
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fill)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if isSelected {
            return Color.accentColor.opacity(isHovered ? 0.22 : 0.14)
        }
        if isHovered {
            return Color(nsColor: .tertiarySystemFill)
        }
        return idleFill
    }
}
