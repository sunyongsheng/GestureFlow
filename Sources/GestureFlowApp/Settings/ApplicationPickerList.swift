import SwiftUI

struct ApplicationPickerList: View {
    let applications: [(bundleIdentifier: String, name: String)]
    var selectedBundleIdentifier: String? = nil
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(applications, id: \.bundleIdentifier) { app in
                    let isSelected = app.bundleIdentifier == selectedBundleIdentifier
                    Button {
                        onSelect(app.bundleIdentifier)
                    } label: {
                        HStack(spacing: 8) {
                            ApplicationBundleIconView(bundleIdentifier: app.bundleIdentifier, size: 16)
                            Text(app.name)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .focusEffectDisabled()
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
        }
        .frame(height: min(CGFloat(applications.count) * 28 + 8, 180))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}
