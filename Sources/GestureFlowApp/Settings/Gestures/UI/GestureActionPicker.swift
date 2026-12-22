import SwiftUI
import GestureFlowCore

struct GestureActionPicker: View {
    @EnvironmentObject private var l10n: LocalizationManager
    let action: GestureAction
    let availableApplications: [(bundleIdentifier: String, name: String)]
    let displayNameForBundleIdentifier: (String) -> String
    let onPickApplicationFromPanel: () -> String?
    let onLoadInstalledShortcuts: (@escaping ([String]) -> Void) -> Void
    let onCommitAction: (GestureAction) -> Void
    let onPopoverWillOpen: () -> Void

    @Binding var isPopoverPresented: Bool

    @State private var selectedKind: GestureActionKind = .keyboardShortcut
    @State private var shortcutDraft = KeyboardShortcutAction(keyCode: 0, modifiers: [])
    @State private var isRecordingShortcut = false
    @State private var appBundleIDDraft = ""
    @State private var urlDraft = ""
    @State private var urlErrorMessage: String?
    @State private var systemCommandDraft: SystemCommandAction = .showDesktop
    @State private var runShortcutNameDraft = ""
    @State private var runShortcutPassClipboardDraft = false
    @State private var installedShortcuts: [String] = []
    @State private var isLoadingShortcuts = false
    @State private var hasLoadedShortcuts = false
    @State private var shellDraft = ShellScriptAction.defaultShell
    @State private var scriptDraft = ""
    @State private var timeoutDraft = ShellScriptAction.defaultTimeoutSeconds
    @State private var isShellEditorSheetPresented = false

    var body: some View {
        Button {
            onPopoverWillOpen()
            syncDraftsFromAction()
            isPopoverPresented.toggle()
        } label: {
            GestureActionChipView(
                action: action,
                isActive: isPopoverPresented,
                displayNameForBundleIdentifier: displayNameForBundleIdentifier
            )
        }
        .buttonStyle(.plain)
        .help(actionHelpText)
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            popoverContent
                .frame(width: 308)
                .padding(12)
        }
        .sheet(isPresented: $isShellEditorSheetPresented) {
            GestureShellScriptEditorSheet(
                shell: shellDraft,
                script: scriptDraft,
                timeoutSeconds: timeoutDraft,
                onSave: { newShell, newScript, newTimeout in
                    shellDraft = newShell
                    scriptDraft = newScript
                    timeoutDraft = newTimeout
                    isShellEditorSheetPresented = false
                    let trimmed = newScript.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        onCommitAction(
                            .shellScript(
                                ShellScriptAction(
                                    shell: newShell,
                                    script: newScript,
                                    timeoutSeconds: newTimeout
                                )
                            )
                        )
                    }
                },
                onCancel: {
                    isShellEditorSheetPresented = false
                }
            )
        }
        .onChange(of: isPopoverPresented) { _, presented in
            if presented {
                syncDraftsFromAction()
                if selectedKind == .runShortcut {
                    loadShortcutsIfNeeded()
                }
            } else {
                isRecordingShortcut = false
            }
        }
        .onChange(of: selectedKind) { _, newKind in
            isRecordingShortcut = (newKind == .keyboardShortcut)
            urlErrorMessage = nil
            if newKind == .runShortcut {
                loadShortcutsIfNeeded()
            }
        }
    }

    private var popoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(l10n.string(.actionTypeLabel))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Picker("", selection: $selectedKind) {
                    ForEach(GestureActionKind.allCases) { kind in
                        Text(localizedKindName(kind)).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            Divider()

            switch selectedKind {
            case .keyboardShortcut:
                keyboardShortcutEditor
            case .openApplication:
                openApplicationEditor
            case .openURL:
                openURLEditor
            case .systemCommand:
                systemCommandEditor
            case .runShortcut:
                runShortcutEditor
            case .shellScript:
                shellScriptEditor
            }
        }
    }

    private var keyboardShortcutEditor: some View {
        ZStack {
            HStack(spacing: 8) {
                Button {
                    isRecordingShortcut = true
                } label: {
                    HStack {
                        if isRecordingShortcut {
                            Text(l10n.string(.shortcutRecording))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                        } else if shortcutDraft.isRecorded {
                            Text(GestureShortcutFormatting.displayString(for: shortcutDraft))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                        } else {
                            Text(l10n.string(.shortcutClickToRecord))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                isRecordingShortcut
                                    ? Color.accentColor.opacity(0.12)
                                    : Color(nsColor: .quaternarySystemFill)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isRecordingShortcut ? Color.accentColor : Color.primary.opacity(0.14),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)

                if shortcutDraft.isRecorded {
                    Button(l10n.string(.actionShortcutReRecord)) {
                        shortcutDraft = KeyboardShortcutAction(keyCode: 0, modifiers: [])
                        isRecordingShortcut = true
                    }
                    .controlSize(.small)
                }
            }

            GestureShortcutRecorder(
                isRecording: isPopoverPresented && selectedKind == .keyboardShortcut && isRecordingShortcut,
                onCapture: { shortcut in
                    shortcutDraft = shortcut
                    isRecordingShortcut = false
                    onCommitAction(.keyboardShortcut(shortcut))
                    isPopoverPresented = false
                },
                onCancel: {
                    isRecordingShortcut = false
                }
            )
            .frame(width: 0, height: 0)
        }
    }

    private var openApplicationEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !appBundleIDDraft.isEmpty {
                HStack(spacing: 8) {
                    ApplicationBundleIconView(bundleIdentifier: appBundleIDDraft, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(displayNameForBundleIdentifier(appBundleIDDraft))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(appBundleIDDraft)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .quaternarySystemFill))
                )
            }

            if !availableApplications.isEmpty {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(availableApplications, id: \.bundleIdentifier) { app in
                            let isSelected = app.bundleIdentifier == appBundleIDDraft
                            Button {
                                appBundleIDDraft = app.bundleIdentifier
                                onCommitAction(.openApplication(OpenApplicationAction(bundleIdentifier: app.bundleIdentifier)))
                                isPopoverPresented = false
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
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                }
                .frame(height: min(CGFloat(availableApplications.count) * 28 + 8, 180))
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }

            HStack {
                Button(l10n.string(.actionApplicationChoose)) {
                    if let bundleIdentifier = onPickApplicationFromPanel() {
                        appBundleIDDraft = bundleIdentifier
                        onCommitAction(.openApplication(OpenApplicationAction(bundleIdentifier: bundleIdentifier)))
                        isPopoverPresented = false
                    }
                }
                .controlSize(.small)

                Spacer()

                Button(l10n.string(.actionDone)) {
                    guard !appBundleIDDraft.isEmpty else { return }
                    onCommitAction(.openApplication(OpenApplicationAction(bundleIdentifier: appBundleIDDraft)))
                    isPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(appBundleIDDraft.isEmpty)
            }
        }
    }

    private var openURLEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(l10n.string(.actionURLPlaceholder), text: $urlDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    commitURLDraft()
                }
                .onChange(of: urlDraft) { _, _ in
                    urlErrorMessage = nil
                }

            if let urlErrorMessage {
                Text(urlErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(l10n.string(.actionDone)) {
                    commitURLDraft()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var systemCommandEditor: some View {
        VStack(spacing: 2) {
            ForEach(SystemCommandAction.allCases, id: \.self) { command in
                let isSelected = (action == .systemCommand(command)) || systemCommandDraft == command
                Button {
                    systemCommandDraft = command
                    onCommitAction(.systemCommand(command))
                    isPopoverPresented = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: Self.symbolName(for: command))
                            .frame(width: 16)
                            .foregroundStyle(.secondary)
                        Text(localizedSystemCommandName(command))
                            .font(.subheadline)
                        Spacer(minLength: 0)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var runShortcutEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(l10n.string(.actionRunShortcutPlaceholder), text: $runShortcutNameDraft)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    commitRunShortcutDraft()
                }

            Group {
                if isLoadingShortcuts {
                    Text(l10n.string(.actionRunShortcutLoading))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else if installedShortcuts.isEmpty {
                    Text(l10n.string(.actionRunShortcutEmpty))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(installedShortcuts, id: \.self) { name in
                                let isSelected = runShortcutNameDraft == name
                                Button {
                                    runShortcutNameDraft = name
                                } label: {
                                    HStack {
                                        Text(name)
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
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                    }
                    .frame(height: min(CGFloat(installedShortcuts.count) * 28 + 8, 160))
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

            Toggle(l10n.string(.actionRunShortcutPassClipboard), isOn: $runShortcutPassClipboardDraft)
                .font(.caption)

            HStack {
                Spacer()
                Button(l10n.string(.actionDone)) {
                    commitRunShortcutDraft()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(runShortcutNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var shellScriptEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(l10n.string(.actionShellInterpreterLabel))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: $shellDraft) {
                    ForEach(ShellScriptAction.availableShells, id: \.self) { shell in
                        Text(shell).tag(shell)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            TextEditor(text: $scriptDraft)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 68)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                )

            HStack {
                Button(l10n.string(.actionShellExpandEditor)) {
                    isPopoverPresented = false
                    isShellEditorSheetPresented = true
                }
                .controlSize(.small)

                Spacer()

                Button(l10n.string(.actionDone)) {
                    let trimmed = scriptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    onCommitAction(
                        .shellScript(
                            ShellScriptAction(
                                shell: shellDraft,
                                script: scriptDraft,
                                timeoutSeconds: timeoutDraft
                            )
                        )
                    )
                    isPopoverPresented = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(scriptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func commitURLDraft() {
        let trimmed = urlDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else {
            urlErrorMessage = l10n.string(.actionURLInvalid)
            return
        }
        onCommitAction(.openURL(OpenURLAction(url: url)))
        isPopoverPresented = false
    }

    private func commitRunShortcutDraft() {
        let trimmed = runShortcutNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onCommitAction(
            .runShortcut(
                RunShortcutAction(
                    shortcutName: trimmed,
                    passClipboardText: runShortcutPassClipboardDraft
                )
            )
        )
        isPopoverPresented = false
    }

    private func syncDraftsFromAction() {
        selectedKind = action.kind
        urlErrorMessage = nil
        switch action {
        case let .keyboardShortcut(shortcut):
            shortcutDraft = shortcut
            isRecordingShortcut = true
        case let .openApplication(application):
            appBundleIDDraft = application.bundleIdentifier
            isRecordingShortcut = false
        case let .openURL(urlAction):
            urlDraft = urlAction.url.absoluteString
            isRecordingShortcut = false
        case let .systemCommand(command):
            systemCommandDraft = command
            isRecordingShortcut = false
        case let .runShortcut(shortcut):
            runShortcutNameDraft = shortcut.shortcutName
            runShortcutPassClipboardDraft = shortcut.passClipboardText
            isRecordingShortcut = false
        case let .shellScript(script):
            shellDraft = script.shell
            scriptDraft = script.script
            timeoutDraft = script.timeoutSeconds
            isRecordingShortcut = false
        }
    }

    private func loadShortcutsIfNeeded() {
        guard !hasLoadedShortcuts, !isLoadingShortcuts else { return }
        isLoadingShortcuts = true
        onLoadInstalledShortcuts { names in
            installedShortcuts = names
            isLoadingShortcuts = false
            hasLoadedShortcuts = true
        }
    }

    private func localizedKindName(_ kind: GestureActionKind) -> String {
        switch kind {
        case .keyboardShortcut:
            return l10n.string(.actionTypeKeyboardShortcut)
        case .openApplication:
            return l10n.string(.actionTypeOpenApplication)
        case .openURL:
            return l10n.string(.actionTypeOpenURL)
        case .systemCommand:
            return l10n.string(.actionTypeSystemCommand)
        case .runShortcut:
            return l10n.string(.actionTypeRunShortcut)
        case .shellScript:
            return l10n.string(.actionTypeShellScript)
        }
    }

    private func localizedSystemCommandName(_ command: SystemCommandAction) -> String {
        Self.localizedSystemCommandName(command, l10n: l10n)
    }

    static func localizedSystemCommandName(_ command: SystemCommandAction, l10n: LocalizationManager) -> String {
        switch command {
        case .showDesktop:
            return l10n.string(.actionSystemCommandShowDesktop)
        case .lockScreen:
            return l10n.string(.actionSystemCommandLockScreen)
        case .missionControl:
            return l10n.string(.actionSystemCommandMissionControl)
        case .appExpose:
            return l10n.string(.actionSystemCommandAppExpose)
        case .launchpad:
            return l10n.string(.actionSystemCommandLaunchpad)
        }
    }

    static func symbolName(for command: SystemCommandAction) -> String {
        switch command {
        case .showDesktop:
            return "macwindow"
        case .lockScreen:
            return "lock"
        case .missionControl:
            return "rectangle.3.group"
        case .appExpose:
            return "square.on.square"
        case .launchpad:
            return "square.grid.2x2"
        }
    }

    private var actionHelpText: String {
        guard action.isConfigured else {
            return l10n.string(.actionClickToConfigure)
        }
        switch action {
        case let .keyboardShortcut(shortcut):
            return GestureShortcutFormatting.displayString(for: shortcut)
        case let .openApplication(application):
            return "\(displayNameForBundleIdentifier(application.bundleIdentifier)) (\(application.bundleIdentifier))"
        case let .openURL(urlAction):
            return urlAction.url.absoluteString
        case let .systemCommand(command):
            return localizedSystemCommandName(command)
        case let .runShortcut(shortcut):
            return shortcut.shortcutName
        case let .shellScript(script):
            return script.script
        }
    }
}

struct GestureActionChipView: View {
    @EnvironmentObject private var l10n: LocalizationManager
    let action: GestureAction
    var isActive: Bool = false
    let displayNameForBundleIdentifier: (String) -> String

    var body: some View {
        HStack(spacing: 5) {
            if action.isConfigured {
                leadingIcon
                Text(summaryText)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text(l10n.string(.actionClickToConfigure))
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .foregroundStyle(foregroundColor)
        .background(backgroundColor)
        .overlay {
            if !action.isConfigured {
                Capsule(style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            } else if isActive {
                Capsule(style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.75)
            }
        }
        .clipShape(Capsule(style: .continuous))
    }

    @ViewBuilder
    private var leadingIcon: some View {
        switch action {
        case .keyboardShortcut:
            EmptyView()
        case let .openApplication(application):
            ApplicationBundleIconView(bundleIdentifier: application.bundleIdentifier, size: 15)
        case .openURL:
            Image(systemName: "globe")
                .font(.caption2)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        case let .systemCommand(command):
            Image(systemName: GestureActionPicker.symbolName(for: command))
                .font(.caption2)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        case .runShortcut:
            Image(systemName: "square.2.layers.3d")
                .font(.caption2)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        case .shellScript:
            Image(systemName: "terminal")
                .font(.caption2)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
        }
    }

    private var summaryText: String {
        switch action {
        case let .keyboardShortcut(shortcut):
            return GestureShortcutFormatting.displayString(for: shortcut)
        case let .openApplication(application):
            return displayNameForBundleIdentifier(application.bundleIdentifier)
        case let .openURL(urlAction):
            return Self.shortURLSummary(urlAction.url)
        case let .systemCommand(command):
            return GestureActionPicker.localizedSystemCommandName(command, l10n: l10n)
        case let .runShortcut(shortcut):
            return shortcut.shortcutName
        case let .shellScript(script):
            return Self.shortScriptSummary(script.script, fallback: l10n.string(.actionTypeShellScript))
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return Color.accentColor
        }
        if !action.isConfigured {
            return Color.secondary
        }
        return Color.primary
    }

    private var backgroundColor: Color {
        if isActive {
            return Color.accentColor.opacity(0.14)
        }
        if !action.isConfigured {
            return Color.clear
        }
        return Color(nsColor: .quaternaryLabelColor).opacity(0.45)
    }

    static func shortURLSummary(_ url: URL) -> String {
        if let host = url.host, !host.isEmpty {
            let path = url.path
            if !path.isEmpty, path != "/" {
                return host + path
            }
            return host
        }
        return url.absoluteString
    }

    static func shortScriptSummary(_ script: String, fallback: String) -> String {
        let firstMeaningfulLine = script
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !$0.hasPrefix("#") }
        return firstMeaningfulLine ?? fallback
    }
}

private struct GestureShellScriptEditorSheet: View {
    @EnvironmentObject private var l10n: LocalizationManager
    @State var shell: String
    @State var script: String
    @State var timeoutSeconds: Int
    let onSave: (String, String, Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(l10n.string(.actionShellEditorTitle))
                .font(.headline)

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(l10n.string(.actionShellInterpreterLabel))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $shell) {
                        ForEach(ShellScriptAction.availableShells, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .labelsHidden()
                }

                HStack(spacing: 6) {
                    Text(l10n.string(.actionShellTimeoutLabel))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $timeoutSeconds) {
                        ForEach(ShellScriptAction.availableTimeouts, id: \.self) { seconds in
                            Text(l10n.format(.actionShellTimeoutSecondsFormat, seconds)).tag(seconds)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 88)
                }
            }

            TextEditor(text: $script)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 160)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                )

            Text(l10n.string(.actionShellEditorNote))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button(l10n.string(.settingsCancel), role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(l10n.string(.actionSave)) {
                    onSave(shell, script, timeoutSeconds)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}
