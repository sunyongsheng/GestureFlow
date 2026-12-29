import GestureFlowCore
import SwiftUI

struct AboutSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @EnvironmentObject private var l10n: LocalizationManager

    private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        ?? "GestureFlow"
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        SettingsPage {
            SettingsCard(
                title: appName,
                description: l10n.string(.aboutTagline)
            ) {
                VStack(alignment: .leading, spacing: 18) {
                    SettingsValueRow(
                        title: l10n.string(.aboutVersionLabel),
                        description: nil,
                        statusText: nil
                    ) {
                        HStack(spacing: 10) {
                            Text(versionDisplayValue)
                                .foregroundColor(.secondary)

                            Button(action: {
                                viewModel.checkForUpdates()
                            }) {
                                Text(l10n.string(.aboutCheckForUpdatesButton))
                            }
                            .focusEffectDisabled()
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .disabled(!viewModel.canCheckForUpdates)
                        }
                    }
                    .frame(height: 24)

                    Divider()

                    SettingsValueRow(
                        title: l10n.string(.aboutAutomaticUpdateTitle),
                        description: nil,
                        statusText: nil
                    ) {
                        Picker("", selection: automaticUpdateFrequencyBinding) {
                            ForEach(AutomaticUpdateFrequency.allCases, id: \.self) { frequency in
                                Text(l10n.localizedDisplayName(for: frequency)).tag(frequency)
                            }
                        }
                        .focusEffectDisabled()
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 240, alignment: .trailing)
                        .accessibilityLabel(l10n.string(.aboutAutomaticUpdateTitle))
                    }
                    .frame(height: 24)

                    Divider()

                    Link(destination: GitHubReleaseClient.repositoryWebURL) {
                        SettingsValueRow(
                            title: l10n.string(.aboutOpenSourceTitle),
                            description: nil,
                            statusText: nil
                        ) {
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }
                    .focusEffectDisabled()
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                    .frame(height: 24)
                }
            }

        }
    }

    private var versionDisplayValue: String {
        version ?? l10n.string(.aboutDevelopmentEnvironment)
    }

    private var automaticUpdateFrequencyBinding: Binding<AutomaticUpdateFrequency> {
        Binding(
            get: { viewModel.automaticUpdateFrequency },
            set: { viewModel.setAutomaticUpdateFrequency($0) }
        )
    }
}
