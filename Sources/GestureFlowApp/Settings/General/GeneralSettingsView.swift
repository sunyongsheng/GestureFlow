import GestureFlowCore
import SwiftUI

enum GeneralSettingsContent {
    static let controlCardTitle: String? = nil
    static let controlCardDescription: String? = nil
    static let quitSectionTitle: String? = nil
    static let quitSectionDescription: String? = nil

    static func gestureRecognitionStatusText(isRunning: Bool) -> String? {
        nil
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @EnvironmentObject private var l10n: LocalizationManager

    private static let trustedBadgeColor = Color(red: 0.08, green: 0.45, blue: 0.20)

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 16) {
                gestureServiceCard
                startupAndInterfaceCard
                configurationDirectoryCard
                quitSection
            }
        }
        .alert(
            l10n.string(.generalConfigAdoptionAlertTitle),
            isPresented: $viewModel.isConfigurationDirectoryAdoptionAlertPresented
        ) {
            Button(l10n.string(.generalConfigAdoptionAlertNo), role: .cancel) {
                viewModel.cancelConfigurationDirectoryAdoption()
            }
            Button(l10n.string(.generalConfigAdoptionAlertYes)) {
                viewModel.confirmConfigurationDirectoryAdoption()
            }
        } message: {
            Text(l10n.string(.generalConfigAdoptionAlertMessage))
        }
    }

    private var gestureServiceCard: some View {
        SettingsCard(
            title: l10n.string(.generalGestureServiceCardTitle),
            description: nil
        ) {
            SettingsGroupedRows {
                SettingsValueRow(
                    title: l10n.string(.generalGestureRecognitionTitle),
                    description: l10n.string(.generalGestureRecognitionDescription),
                    statusText: GeneralSettingsContent.gestureRecognitionStatusText(
                        isRunning: viewModel.isRunning
                    )
                ) {
                    Toggle("", isOn: gestureRecognitionBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                SettingsRowDivider()

                SettingsValueRow(
                    title: l10n.string(.generalAccessibilityTitle),
                    description: viewModel.isAccessibilityTrusted
                        ? l10n.string(.generalAccessibilityTrustedDescription)
                        : l10n.string(.generalAccessibilityUntrustedDescription),
                    statusText: nil
                ) {
                    if viewModel.isAccessibilityTrusted {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(l10n.string(.generalAccessibilityTrustedBadge))
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundColor(Self.trustedBadgeColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Self.trustedBadgeColor.opacity(0.10))
                        )
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(l10n.string(.generalAccessibilityTrustedButton))
                    } else {
                        Button(action: {
                            viewModel.requestAccessibilityPermission()
                        }) {
                            Label(
                                l10n.string(.generalAccessibilityRequestButton),
                                systemImage: "arrow.up.right.square"
                            )
                        }
                        .focusEffectDisabled()
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .fixedSize()
                    }
                }
            }
        }
    }

    private var startupAndInterfaceCard: some View {
        SettingsCard(
            title: l10n.string(.generalStartupAndInterfaceCardTitle),
            description: nil
        ) {
            SettingsGroupedRows {
                SettingsValueRow(
                    title: l10n.string(.generalLaunchAtLoginTitle),
                    description: l10n.string(.generalLaunchAtLoginDescription),
                    statusText: nil
                ) {
                    Toggle("", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                if let errorMessage = viewModel.launchAtLoginErrorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .padding(.top, 6)
                }

                SettingsRowDivider()

                SettingsValueRow(
                    title: l10n.string(.generalMenuBarIconTitle),
                    description: l10n.string(.generalMenuBarIconDescription),
                    statusText: nil
                ) {
                    Toggle("", isOn: menuBarIconBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                SettingsRowDivider()

                SettingsValueRow(
                    title: l10n.string(.generalAppLanguageTitle),
                    description: l10n.string(.generalAppLanguageDescription),
                    statusText: nil
                ) {
                    Picker("", selection: appLanguageBinding) {
                        ForEach(AppLanguage.allCases, id: \.self) { language in
                            Text(language.nativeDisplayName).tag(language)
                        }
                    }
                    .focusEffectDisabled()
                    .labelsHidden()
                    .frame(maxWidth: 220, alignment: .trailing)
                }
            }
        }
    }

    private var configurationDirectoryCard: some View {
        SettingsCard(
            title: l10n.string(.generalConfigDirectoryTitle),
            description: l10n.string(.generalConfigDirectoryMigrationDescription)
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField(
                        l10n.string(.generalConfigDirectoryPathPlaceholder),
                        text: $viewModel.draftConfigurationDirectoryPath
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(viewModel.isRelocatingConfigurationDirectory)

                    Button(l10n.string(.generalConfigDirectoryApplyButton)) {
                        viewModel.confirmConfigurationDirectoryChange()
                    }
                    .focusEffectDisabled()
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(
                        !viewModel.canConfirmConfigurationDirectoryChange
                            || viewModel.isRelocatingConfigurationDirectory
                    )
                }

                HStack(spacing: 8) {
                    Text(l10n.string(.generalConfigDirectoryPresetLabel))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Button(l10n.string(.generalConfigDirectoryDefaultPresetButton)) {
                        viewModel.prefillDefaultConfigurationDirectory()
                    }
                    .focusEffectDisabled()
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isRelocatingConfigurationDirectory)

                    Button(l10n.string(.generalConfigDirectoryXDGPresetButton)) {
                        viewModel.prefillXDGConfigurationDirectory()
                    }
                    .focusEffectDisabled()
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isRelocatingConfigurationDirectory)

                    Spacer()

                    Text(
                        viewModel.canConfirmConfigurationDirectoryChange
                            ? l10n.string(.generalConfigDirectoryStatusPending)
                            : l10n.string(.generalConfigDirectoryStatusActive)
                    )
                    .font(.caption)
                    .foregroundColor(
                        viewModel.canConfirmConfigurationDirectoryChange ? .orange : .secondary
                    )
                }

                if let errorMessage = viewModel.configurationDirectoryErrorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundColor(.red)
                }
            }
        }
    }

    private var quitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let quitSectionTitle = GeneralSettingsContent.quitSectionTitle {
                Text(quitSectionTitle)
                    .font(.body.weight(.medium))
            }

            if let quitSectionDescription = GeneralSettingsContent.quitSectionDescription {
                Text(quitSectionDescription)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Button(action: {
                viewModel.quitApplication()
            }) {
                Text(l10n.string(.generalQuitApplication))
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(nsColor: .systemRed))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .focusEffectDisabled()
            .buttonStyle(.plain)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isLaunchAtLoginEnabled },
            set: { viewModel.setLaunchAtLoginEnabled($0) }
        )
    }

    private var appLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { viewModel.localizationManager.language },
            set: { viewModel.setAppLanguage($0) }
        )
    }

    private var gestureRecognitionBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isRunning },
            set: { newValue in
                viewModel.setGestureRecognitionEnabled(newValue)
            }
        )
    }

    private var menuBarIconBinding: Binding<Bool> {
        Binding(
            get: { viewModel.configuration.general.showMenuBarIcon },
            set: { viewModel.setShowMenuBarIcon($0) }
        )
    }
}
