import AppKit
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case advanced
    case gestures
    case about

    var id: String { rawValue }

    func title(using l10n: LocalizationManager) -> String {
        switch self {
        case .general:
            return l10n.string(.settingsSectionGeneral)
        case .advanced:
            return l10n.string(.settingsSectionAdvanced)
        case .gestures:
            return l10n.string(.settingsSectionGestures)
        case .about:
            return l10n.string(.settingsSectionAbout)
        }
    }

    var symbolName: String {
        switch self {
        case .general:
            return "gearshape"
        case .advanced:
            return "slider.horizontal.3"
        case .gestures:
            return "hand.draw"
        case .about:
            return "info.circle"
        }
    }
}

struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String?
    let description: String?
    @ViewBuilder let content: Content

    private var showsHeader: Bool {
        title != nil || description != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsHeader {
                VStack(alignment: .leading, spacing: 4) {
                    if let title {
                        Text(title)
                            .font(.headline)
                    }

                    if let description {
                        Text(description)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 12)

                Divider()
            }

            content
                .padding(.horizontal, 18)
                .padding(.vertical, showsHeader ? 12 : 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

struct SettingsGroupedRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
    }
}

struct SettingsRowDivider: View {
    var body: some View {
        Divider()
            .padding(.vertical, 10)
    }
}

struct SettingsSliderRow: View {
    let title: String
    var description: String? = nil
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let precision: Int
    var valueSuffix: String = ""
    var usesIntegerDisplay: Bool = false
    @FocusState.Binding var isFocused: Bool

    /// Fixed columns keep every slider track aligned across rows and cards.
    private let rangeLabelWidth: CGFloat = 44
    private let sliderWidth: CGFloat = 136
    private let valueFieldWidth: CGFloat = 56

    private var snappedValue: Binding<Double> {
        $value.snapping(to: step, in: range)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))

                if let description {
                    Text(description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minWidth: 148, alignment: .leading)

            Spacer(minLength: 12)

            HStack(spacing: 4) {
                Text(rangeBoundLabel(range.lowerBound))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                    .frame(width: rangeLabelWidth, alignment: .trailing)

                Slider(value: snappedValue, in: range)
                    .frame(width: sliderWidth)
                    .onTapGesture {
                        isFocused = false
                    }
                    .onChange(of: snappedValue.wrappedValue) { _, _ in
                        if isFocused {
                            isFocused = false
                        }
                    }

                Text(rangeBoundLabel(range.upperBound))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                    .frame(width: rangeLabelWidth, alignment: .leading)
            }

            EditableSliderValueField(
                value: snappedValue,
                range: range,
                step: step,
                precision: precision,
                suffix: valueSuffix,
                usesIntegerDisplay: usesIntegerDisplay,
                fieldWidth: valueFieldWidth,
                isFocused: $isFocused
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rangeBoundLabel(_ bound: Double) -> String {
        SliderValueFormatting.displayText(
            for: bound,
            precision: precision,
            suffix: valueSuffix,
            usesIntegerDisplay: usesIntegerDisplay
        )
    }
}

private struct EditableSliderValueField: View {
    @EnvironmentObject private var l10n: LocalizationManager
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let precision: Int
    let suffix: String
    let usesIntegerDisplay: Bool
    let fieldWidth: CGFloat
    @FocusState.Binding var isFocused: Bool

    @State private var isEditing = false
    @State private var draftText = ""

    var body: some View {
        valueContent
            .frame(width: fieldWidth, alignment: .center)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .fixedSize(horizontal: true, vertical: false)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .help(l10n.string(.sliderValueFieldHelp))
            .onChange(of: isFocused) { _, focused in
                if !focused, isEditing {
                    commitDraft()
                }
            }
    }

    @ViewBuilder
    private var valueContent: some View {
        if isEditing {
            TextField("", text: $draftText)
                .textFieldStyle(.plain)
                .font(valueFont)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .focused($isFocused)
                .onSubmit(commitDraft)
        } else {
            Text(displayText)
                .font(valueFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .onTapGesture { beginEditing() }
        }
    }

    private var valueFont: Font {
        .subheadline.weight(.medium).monospacedDigit()
    }

    private var displayText: String {
        SliderValueFormatting.displayText(
            for: value,
            precision: precision,
            suffix: suffix,
            usesIntegerDisplay: usesIntegerDisplay
        )
    }

    private func beginEditing() {
        draftText = editableDraftText(for: value)
        isEditing = true
        isFocused = true
    }

    private func commitDraft() {
        defer {
            isEditing = false
            isFocused = false
        }

        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = Double(trimmed) else {
            draftText = editableDraftText(for: value)
            return
        }

        value = SliderValueFormatting.quantized(parsed, step: step, in: range)
        draftText = editableDraftText(for: value)
    }

    private func editableDraftText(for value: Double) -> String {
        if usesIntegerDisplay {
            return String(Int(value.rounded()))
        }
        return String(format: "%.\(precision)f", value)
    }
}

private enum SliderValueFormatting {
    static func displayText(
        for value: Double,
        precision: Int,
        suffix: String,
        usesIntegerDisplay: Bool
    ) -> String {
        if usesIntegerDisplay {
            return "\(Int(value.rounded()))\(suffix)"
        }
        return String(format: "%.\(precision)f", value) + suffix
    }

    static func quantized(_ value: Double, step: Double, in range: ClosedRange<Double>) -> Double {
        let clamped = Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
        let quantized = (clamped / step).rounded() * step
        return Swift.min(Swift.max(quantized, range.lowerBound), range.upperBound)
    }
}

extension Binding where Value == Double {
    /// Quantizes slider values without `Slider(step:)`, which draws tick marks on macOS.
    func snapping(to step: Double, in range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { wrappedValue },
            set: { newValue in
                wrappedValue = SliderValueFormatting.quantized(newValue, step: step, in: range)
            }
        )
    }
}

struct SettingsValueRow<Control: View>: View {
    let title: String
    let description: String?
    let statusText: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))

                if let description {
                    Text(description)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minWidth: 148, alignment: .leading)
            .layoutPriority(1)

            Spacer(minLength: 12)

            if let statusText {
                Text(statusText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            HStack {
                Spacer(minLength: 0)
                control
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

