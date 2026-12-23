import SwiftUI
import GestureFlowCore

struct IgnoredApplicationsSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @EnvironmentObject private var l10n: LocalizationManager
    @State private var isAddApplicationPopoverPresented = false

    var body: some View {
        SettingsCard(
            title: l10n.string(.advancedIgnoredAppsTitle),
            description: l10n.string(.advancedIgnoredAppsDescription)
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if viewModel.ignoredApplicationBundleIdentifiers.isEmpty {
                    Text(l10n.string(.advancedIgnoredAppsEmpty))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.ignoredApplicationBundleIdentifiers.enumerated()), id: \.element) { index, bundleIdentifier in
                            if index > 0 {
                                SettingsRowDivider()
                            }

                            ignoredApplicationRow(bundleIdentifier: bundleIdentifier)
                        }
                    }
                }

                addApplicationButton
            }
        }
    }

    private func ignoredApplicationRow(bundleIdentifier: String) -> some View {
        HStack(spacing: 8) {
            ApplicationBundleIconView(bundleIdentifier: bundleIdentifier)

            Text(viewModel.displayName(for: bundleIdentifier))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                viewModel.removeIgnoredApplication(bundleIdentifier: bundleIdentifier)
            } label: {
                Image(systemName: "minus.circle")
            }
            .focusEffectDisabled()
            .buttonStyle(.plain)
            .help(l10n.string(.advancedIgnoredAppsRemoveHelp))
        }
        .padding(.vertical, 4)
    }

    private var addApplicationButton: some View {
        Button {
            isAddApplicationPopoverPresented.toggle()
        } label: {
            Label(l10n.string(.advancedIgnoredAppsAdd), systemImage: "plus")
                .foregroundStyle(.primary)
        }
        .focusEffectDisabled()
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: $isAddApplicationPopoverPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.string(.advancedIgnoredAppsAddFromRunning))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                let runningApplications = viewModel.runningApplicationsAvailableForIgnore
                if runningApplications.isEmpty {
                    Text(l10n.string(.advancedIgnoredAppsRunningEmpty))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ApplicationPickerList(applications: runningApplications) { bundleIdentifier in
                        isAddApplicationPopoverPresented = false
                        viewModel.addIgnoredApplication(bundleIdentifier: bundleIdentifier)
                    }
                }

                Button(l10n.string(.advancedIgnoredAppsAddFromFile)) {
                    isAddApplicationPopoverPresented = false
                    viewModel.addIgnoredApplicationFromPanel()
                }
                .focusEffectDisabled()
                .controlSize(.small)
            }
            .frame(width: 308, alignment: .leading)
            .padding(12)
        }
    }
}
