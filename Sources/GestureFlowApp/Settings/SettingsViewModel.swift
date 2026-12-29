import AppKit
import Foundation
import GestureFlowCore
import UniformTypeIdentifiers

final class SettingsViewModel: ObservableObject {
    @Published private(set) var configuration: AppConfiguration
    @Published var gestureConfiguration: GestureConfiguration
    @Published private(set) var recoveryBackupPath: String?
    @Published private(set) var saveErrorMessage: String?
    @Published private(set) var gestureSaveErrorMessage: String?
    @Published private(set) var conflictingGestureIDs: Set<UUID> = []
    private var gestureMergeConflictIDs: [UUID] = []
    @Published private(set) var isRunning: Bool
    @Published private(set) var isAccessibilityTrusted: Bool
    @Published private(set) var isLaunchAtLoginEnabled: Bool
    @Published private(set) var launchAtLoginErrorMessage: String?
    @Published private(set) var automaticUpdateFrequency: AutomaticUpdateFrequency
    @Published private(set) var canCheckForUpdates: Bool
    @Published var selectedApplicationScope: GestureApplicationScope = .global
    @Published var draftConfigurationDirectoryPath: String
    @Published private(set) var persistedConfigurationDirectoryPath: String
    @Published private(set) var isRelocatingConfigurationDirectory = false
    @Published private(set) var configurationDirectoryErrorMessage: String?
    @Published var isConfigurationDirectoryAdoptionAlertPresented = false

    private var unsavedGestureIDs: Set<UUID> = []
    private var pendingConfigurationDirectoryPath: String?
    private let didRecoverFromCorruption: Bool

    let localizationManager: LocalizationManager
    var onLanguageDidChange: (() -> Void)?

    private let saveConfiguration: (AppConfiguration) throws -> Void
    private let saveGestureConfiguration: (GestureConfiguration) throws -> Void
    private let relocateConfigurationDirectoryAction: (String, ConfigurationDirectoryRelocationMode) throws -> Void
    private let targetHasConfigurationFiles: (String) -> Bool
    private let permissionPrompt: () -> Void
    private let startGestureFlowAction: () -> Void
    private let stopGestureFlowAction: () -> Void
    private let quitApplicationAction: () -> Void
    private let setLaunchAtLoginEnabledAction: (Bool) throws -> Void
    private let launchAtLoginStatusProvider: () -> Bool
    private let setAutomaticUpdateFrequencyAction: (AutomaticUpdateFrequency) -> Void
    private let checkForUpdatesAction: () -> Void
    private let openApplicationPanel: (URL?) -> URL?
    private let installedShortcutNamesLoader: (@escaping ([String]) -> Void) -> Void
    let pauseGestureRecognition: () -> Void
    let resumeGestureRecognition: () -> Void

    init(
        loadResult: ConfigurationLoadResult,
        gestureConfiguration: GestureConfiguration,
        conflictingGestureIDs: [UUID] = [],
        configurationDirectoryPath: String = "~",
        isRunning: Bool,
        isAccessibilityTrusted: Bool,
        isLaunchAtLoginEnabled: Bool = false,
        automaticUpdateFrequency: AutomaticUpdateFrequency = .defaultValue,
        canCheckForUpdates: Bool = true,
        localizationManager: LocalizationManager = LocalizationManager(),
        saveConfiguration: @escaping (AppConfiguration) throws -> Void,
        saveGestureConfiguration: @escaping (GestureConfiguration) throws -> Void,
        relocateConfigurationDirectory: @escaping (String, ConfigurationDirectoryRelocationMode) throws -> Void = { _, _ in },
        targetHasConfigurationFiles: @escaping (String) -> Bool = { _ in false },
        requestAccessibilityPermission: @escaping () -> Void,
        startGestureFlow: @escaping () -> Void,
        stopGestureFlow: @escaping () -> Void,
        quitApplication: @escaping () -> Void,
        setLaunchAtLoginEnabled: @escaping (Bool) throws -> Void = { _ in },
        launchAtLoginStatus: @escaping () -> Bool = { false },
        setAutomaticUpdateFrequency: @escaping (AutomaticUpdateFrequency) -> Void = { _ in },
        checkForUpdates: @escaping () -> Void = {},
        openApplicationPanel: @escaping (URL?) -> URL? = SettingsViewModel.defaultOpenApplicationPanel,
        installedShortcutNamesLoader: @escaping (@escaping ([String]) -> Void) -> Void = SettingsViewModel.defaultLoadInstalledShortcutNames,
        pauseGestureRecognition: @escaping () -> Void,
        resumeGestureRecognition: @escaping () -> Void
    ) {
        self.configuration = loadResult.configuration
        self.gestureConfiguration = gestureConfiguration
        self.didRecoverFromCorruption = loadResult.didRecoverFromCorruption
        self.recoveryBackupPath = loadResult.backupURL?.path
        self.localizationManager = localizationManager
        self.persistedConfigurationDirectoryPath = configurationDirectoryPath
        self.draftConfigurationDirectoryPath = configurationDirectoryPath
        self.isRunning = isRunning
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        self.automaticUpdateFrequency = automaticUpdateFrequency
        self.canCheckForUpdates = canCheckForUpdates
        self.saveConfiguration = saveConfiguration
        self.saveGestureConfiguration = saveGestureConfiguration
        self.relocateConfigurationDirectoryAction = relocateConfigurationDirectory
        self.targetHasConfigurationFiles = targetHasConfigurationFiles
        self.permissionPrompt = requestAccessibilityPermission
        self.startGestureFlowAction = startGestureFlow
        self.stopGestureFlowAction = stopGestureFlow
        self.quitApplicationAction = quitApplication
        self.setLaunchAtLoginEnabledAction = setLaunchAtLoginEnabled
        self.launchAtLoginStatusProvider = launchAtLoginStatus
        self.setAutomaticUpdateFrequencyAction = setAutomaticUpdateFrequency
        self.checkForUpdatesAction = checkForUpdates
        self.openApplicationPanel = openApplicationPanel
        self.installedShortcutNamesLoader = installedShortcutNamesLoader
        self.pauseGestureRecognition = pauseGestureRecognition
        self.resumeGestureRecognition = resumeGestureRecognition
        syncGestureMergeConflicts(conflictingGestureIDs)
    }

    var recoveryNoticeMessage: String? {
        guard didRecoverFromCorruption else { return nil }
        if let recoveryBackupPath {
            return localizationManager.format(.recoveryWithBackup, recoveryBackupPath)
        }
        return localizationManager.string(.recoveryWithoutBackup)
    }

    var registeredApplicationBundleIdentifiers: [String] {
        gestureConfiguration.applicationBundleIdentifiers.filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        }
    }

    func setAppLanguage(_ language: AppLanguage) {
        guard localizationManager.language != language else { return }
        localizationManager.setLanguage(language)
        onLanguageDidChange?()
    }

    func setShowMenuBarIcon(_ show: Bool) {
        configuration.general.showMenuBarIcon = show
        do {
            try saveConfiguration(configuration)
            saveErrorMessage = nil
        } catch {
            configuration.general.showMenuBarIcon = !show
            saveErrorMessage = error.localizedDescription
        }
    }

    func localizedGestureName(_ gesture: GestureDefinition) -> String {
        localizationManager.localizedGestureDisplayName(gesture)
    }

    func gestures(for scopeBundleIdentifier: String?) -> [GestureDefinition] {
        gestureConfiguration.gestures.filter {
            $0.targetBundleIdentifier == scopeBundleIdentifier
        }
    }

    func displayName(for bundleIdentifier: String) -> String {
        Self.displayName(forBundleIdentifier: bundleIdentifier)
    }

    func addApplicationFromPanel() {
        guard let applicationURL = openApplicationPanel(nil) else {
            return
        }

        guard let bundleIdentifier = Bundle(url: applicationURL)?.bundleIdentifier else {
            gestureSaveErrorMessage = localizationManager.string(.errorBundleIdentifierUnreadable)
            return
        }

        guard !gestureConfiguration.applicationBundleIdentifiers.contains(bundleIdentifier) else {
            selectedApplicationScope = .application(bundleIdentifier: bundleIdentifier)
            gestureSaveErrorMessage = nil
            return
        }

        var updatedConfiguration = gestureConfiguration
        updatedConfiguration.applicationBundleIdentifiers.append(bundleIdentifier)
        gestureConfiguration = updatedConfiguration
        selectedApplicationScope = .application(bundleIdentifier: bundleIdentifier)
        persistGestureConfiguration()
    }

    func removeApplication(bundleIdentifier: String) {
        var updatedConfiguration = gestureConfiguration
        updatedConfiguration.applicationBundleIdentifiers.removeAll { $0 == bundleIdentifier }
        updatedConfiguration.gestures.removeAll { $0.targetBundleIdentifier == bundleIdentifier }
        gestureConfiguration = updatedConfiguration

        if selectedApplicationScope.targetBundleIdentifier == bundleIdentifier {
            selectedApplicationScope = .global
        }

        persistGestureConfiguration()
    }

    @discardableResult
    func addGesture() -> UUID {
        let gesture = GestureDefinition(
            targetBundleIdentifier: selectedApplicationScope.targetBundleIdentifier,
            name: localizationManager.string(.gesturesNewGestureName),
            trigger: .rightMouse,
            signature: GestureSignature(tokens: [.down, .right]),
            shortcut: KeyboardShortcutAction(keyCode: 0, modifiers: []),
            source: .custom
        )
        var updatedConfiguration = gestureConfiguration
        updatedConfiguration.gestures.append(gesture)
        gestureConfiguration = updatedConfiguration
        unsavedGestureIDs.insert(gesture.id)
        return gesture.id
    }

    func isGesturePendingSave(id: UUID) -> Bool {
        unsavedGestureIDs.contains(id)
    }

    func deleteGestures(at offsets: IndexSet, in scopeBundleIdentifier: String?) {
        let scopedGestures = gestures(for: scopeBundleIdentifier)
        let idsToDelete = Set(offsets.map { scopedGestures[$0].id })
        deleteGestures(withIDs: idsToDelete)
    }

    func deleteGestures(withIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }

        let shouldPersist = ids.contains { !unsavedGestureIDs.contains($0) }
        var updatedConfiguration = gestureConfiguration
        updatedConfiguration.gestures.removeAll { ids.contains($0.id) }
        gestureConfiguration = updatedConfiguration
        unsavedGestureIDs.subtract(ids)

        if shouldPersist {
            persistGestureConfiguration()
        } else {
            refreshDuplicateConflictState()
            if conflictingGestureIDs.isEmpty && gestureMergeConflictIDs.isEmpty {
                gestureSaveErrorMessage = nil
            }
        }
    }

    func stageGestureUpdate(id: UUID, _ update: (inout GestureDefinition) -> Void) {
        guard let index = gestureConfiguration.gestures.firstIndex(where: { $0.id == id }) else {
            return
        }

        var updatedConfiguration = gestureConfiguration
        update(&updatedConfiguration.gestures[index])
        gestureConfiguration = updatedConfiguration
        unsavedGestureIDs.insert(id)
        refreshDuplicateConflictState()
    }

    func commitGesture(id: UUID) {
        guard unsavedGestureIDs.contains(id) else { return }
        guard let gesture = gestureConfiguration.gestures.first(where: { $0.id == id }) else {
            return
        }

        guard gesture.action.isConfigured else {
            switch gesture.action {
            case .keyboardShortcut:
                gestureSaveErrorMessage = localizationManager.string(.errorRecordShortcut)
            case .openApplication, .openURL, .systemCommand, .runShortcut, .shellScript:
                gestureSaveErrorMessage = localizationManager.string(.errorConfigureAction)
            }
            return
        }

        persistGestureConfiguration()
        if gestureSaveErrorMessage == nil {
            unsavedGestureIDs.remove(id)
        }
    }

    var availableApplicationsForActionPicker: [(bundleIdentifier: String, name: String)] {
        var seen = Set<String>()
        let ownBundleIdentifier = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { application -> (bundleIdentifier: String, name: String)? in
                guard let bundleIdentifier = application.bundleIdentifier,
                      bundleIdentifier != ownBundleIdentifier,
                      seen.insert(bundleIdentifier).inserted else {
                    return nil
                }
                let name = application.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedName = (name?.isEmpty == false) ? name! : Self.displayName(forBundleIdentifier: bundleIdentifier)
                return (bundleIdentifier, resolvedName)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func pickApplicationBundleIdentifierFromPanel() -> String? {
        guard let applicationURL = openApplicationPanel(nil) else {
            return nil
        }
        guard let bundleIdentifier = Bundle(url: applicationURL)?.bundleIdentifier else {
            gestureSaveErrorMessage = localizationManager.string(.errorBundleIdentifierUnreadable)
            return nil
        }
        return bundleIdentifier
    }

    func loadInstalledShortcutNames(completion: @escaping ([String]) -> Void) {
        installedShortcutNamesLoader(completion)
    }

    func updateFeedback(_ update: (inout FeedbackConfiguration) -> Void) {
        update(&configuration.feedback)
        persistAppConfiguration()
    }

    func updateTriggerConfiguration(_ update: (inout GestureTriggerConfiguration) -> Void) {
        update(&configuration.trigger)
        persistAppConfiguration()
    }

    func updateGestureTargetApplication(_ target: GestureTargetApplication) {
        configuration.gestureTargetApplication = target
        persistAppConfiguration()
    }

    var ignoredApplicationBundleIdentifiers: [String] {
        configuration.ignoredApplicationBundleIdentifiers
    }

    var runningApplicationsAvailableForIgnore: [(bundleIdentifier: String, name: String)] {
        let ignored = Set(configuration.ignoredApplicationBundleIdentifiers)
        let ownBundleIdentifier = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { application in
                application.activationPolicy == .regular
                    && application.bundleIdentifier.map { bundleIdentifier in
                        bundleIdentifier != ownBundleIdentifier && !ignored.contains(bundleIdentifier)
                    } ?? false
            }
            .compactMap { application -> (bundleIdentifier: String, name: String)? in
                guard let bundleIdentifier = application.bundleIdentifier else { return nil }
                let name = application.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedName = (name?.isEmpty == false) ? name! : Self.displayName(forBundleIdentifier: bundleIdentifier)
                return (bundleIdentifier, resolvedName)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func addIgnoredApplicationFromPanel() {
        let applicationsDirectory = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        guard let applicationURL = openApplicationPanel(applicationsDirectory) else {
            return
        }

        guard let bundleIdentifier = Bundle(url: applicationURL)?.bundleIdentifier else {
            saveErrorMessage = localizationManager.string(.errorBundleIdentifierUnreadable)
            return
        }

        addIgnoredApplication(bundleIdentifier: bundleIdentifier)
    }

    func addIgnoredApplication(bundleIdentifier: String) {
        guard !isOwnBundleIdentifier(bundleIdentifier) else { return }
        guard !configuration.ignoredApplicationBundleIdentifiers.contains(bundleIdentifier) else { return }

        configuration.ignoredApplicationBundleIdentifiers.append(bundleIdentifier)
        persistAppConfiguration()
    }

    func removeIgnoredApplication(bundleIdentifier: String) {
        configuration.ignoredApplicationBundleIdentifiers.removeAll { $0 == bundleIdentifier }
        persistAppConfiguration()
    }

    func requestAccessibilityPermission() {
        permissionPrompt()
    }

    func setGestureRecognitionEnabled(_ isEnabled: Bool) {
        if isEnabled {
            startGestureFlowAction()
        } else {
            stopGestureFlowAction()
        }
    }

    func setLaunchAtLoginEnabled(_ isEnabled: Bool) {
        do {
            try setLaunchAtLoginEnabledAction(isEnabled)
            launchAtLoginErrorMessage = nil
        } catch {
            launchAtLoginErrorMessage = error.localizedDescription
        }
        isLaunchAtLoginEnabled = launchAtLoginStatusProvider()
    }

    func setAutomaticUpdateFrequency(_ frequency: AutomaticUpdateFrequency) {
        guard automaticUpdateFrequency != frequency else { return }
        setAutomaticUpdateFrequencyAction(frequency)
        automaticUpdateFrequency = frequency
    }

    func checkForUpdates() {
        checkForUpdatesAction()
    }

    func quitApplication() {
        quitApplicationAction()
    }

    var canConfirmConfigurationDirectoryChange: Bool {
        !ConfigurationPathFormatting.normalizedPathsEqual(
            draftConfigurationDirectoryPath,
            persistedConfigurationDirectoryPath
        )
    }

    func prefillDefaultConfigurationDirectory() {
        draftConfigurationDirectoryPath = ConfigurationDirectoryResolver.defaultConfigurationDirectoryDisplayPath
        configurationDirectoryErrorMessage = nil
    }

    func prefillXDGConfigurationDirectory() {
        draftConfigurationDirectoryPath = ConfigurationDirectoryResolver.xdgConfigurationDirectoryDisplayPath()
        configurationDirectoryErrorMessage = nil
    }

    func confirmConfigurationDirectoryChange() {
        guard canConfirmConfigurationDirectoryChange else {
            return
        }

        configurationDirectoryErrorMessage = nil

        if targetHasConfigurationFiles(draftConfigurationDirectoryPath) {
            pendingConfigurationDirectoryPath = draftConfigurationDirectoryPath
            isConfigurationDirectoryAdoptionAlertPresented = true
            return
        }

        performConfigurationDirectoryRelocation(
            path: draftConfigurationDirectoryPath,
            mode: .copyCurrentToEmptyTarget
        )
    }

    func confirmConfigurationDirectoryAdoption() {
        guard let path = pendingConfigurationDirectoryPath else {
            return
        }

        pendingConfigurationDirectoryPath = nil
        isConfigurationDirectoryAdoptionAlertPresented = false
        performConfigurationDirectoryRelocation(
            path: path,
            mode: .adoptTargetAndMergeMissing
        )
    }

    func cancelConfigurationDirectoryAdoption() {
        pendingConfigurationDirectoryPath = nil
        isConfigurationDirectoryAdoptionAlertPresented = false
    }

    private func performConfigurationDirectoryRelocation(
        path: String,
        mode: ConfigurationDirectoryRelocationMode
    ) {
        isRelocatingConfigurationDirectory = true
        defer { isRelocatingConfigurationDirectory = false }

        do {
            try relocateConfigurationDirectoryAction(path, mode)
            persistedConfigurationDirectoryPath = path
            configurationDirectoryErrorMessage = nil
        } catch let error as ConfigurationDirectoryRelocationError {
            configurationDirectoryErrorMessage = localizationManager.message(for: error)
        } catch {
            configurationDirectoryErrorMessage = error.localizedDescription
        }
    }

    func updateRuntimeStatus(
        configuration: AppConfiguration? = nil,
        gestureConfiguration: GestureConfiguration? = nil,
        isRunning: Bool,
        isAccessibilityTrusted: Bool,
        isLaunchAtLoginEnabled: Bool? = nil
    ) {
        if let configuration {
            self.configuration = configuration
        }
        if let gestureConfiguration {
            self.gestureConfiguration = gestureConfiguration
        }
        self.isRunning = isRunning
        self.isAccessibilityTrusted = isAccessibilityTrusted
        if let isLaunchAtLoginEnabled {
            self.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        }
    }

    func syncGestureConfiguration(_ configuration: GestureConfiguration) {
        gestureConfiguration = configuration
        unsavedGestureIDs.removeAll()
        conflictingGestureIDs.removeAll()
    }

    func syncGestureMergeConflicts(_ conflictingGestureIDs: [UUID]) {
        gestureMergeConflictIDs = conflictingGestureIDs
        if !conflictingGestureIDs.isEmpty {
            gestureSaveErrorMessage = localizationManager.string(.errorGestureMergeConflict)
        }
    }

    func restoreDefaultGestureConfiguration() {
        gestureConfiguration = GestureConfiguration.defaultTemplate
        selectedApplicationScope = .global
        unsavedGestureIDs.removeAll()
        conflictingGestureIDs.removeAll()
        persistGestureConfiguration()
    }

    func commitGestureConfigurationToDisk() {
        persistGestureConfiguration()
    }

    func restoreDefaultAdvancedSettings() {
        configuration.feedback = .default
        configuration.trigger = .default
        configuration.gestureTargetApplication = .defaultValue
        configuration.ignoredApplicationBundleIdentifiers = []
        persistAppConfiguration()
    }

    private func isOwnBundleIdentifier(_ bundleIdentifier: String) -> Bool {
        bundleIdentifier == Bundle.main.bundleIdentifier
    }

    private func persistGestureConfiguration() {
        if !gestureMergeConflictIDs.isEmpty {
            gestureSaveErrorMessage = localizationManager.string(.errorGestureMergeConflict)
            return
        }

        let conflicts = ConflictDetector().detect(in: gestureConfiguration.gestures)
        guard conflicts.isEmpty else {
            applyDuplicateConflicts(conflicts)
            return
        }

        conflictingGestureIDs.removeAll()

        do {
            try saveGestureConfiguration(gestureConfiguration)
            gestureSaveErrorMessage = nil
        } catch {
            gestureSaveErrorMessage = error.localizedDescription
        }
    }

    private func applyDuplicateConflicts(_ conflicts: [GestureConflict]) {
        let ids = Set(conflicts.flatMap(\.gestureIDs))
        conflictingGestureIDs = ids
        let names = gestureConfiguration.gestures
            .filter { ids.contains($0.id) }
            .map { localizedGestureName($0) }
            .joined(separator: localizationManager.listSeparator)
        gestureSaveErrorMessage = localizationManager.format(.errorGestureDuplicate, names)
    }

    private func refreshDuplicateConflictState() {
        guard !conflictingGestureIDs.isEmpty else { return }

        let conflicts = ConflictDetector().detect(in: gestureConfiguration.gestures)
        if conflicts.isEmpty {
            conflictingGestureIDs.removeAll()
            if gestureMergeConflictIDs.isEmpty {
                gestureSaveErrorMessage = nil
            }
        } else {
            applyDuplicateConflicts(conflicts)
        }
    }

    private func persistAppConfiguration() {
        do {
            try saveConfiguration(configuration)
            saveErrorMessage = nil
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    private static func defaultOpenApplicationPanel(directory: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        if let directory {
            panel.directoryURL = directory
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func defaultLoadInstalledShortcutNames(completion: @escaping ([String]) -> Void) {
        let executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let outputPipe = Pipe()
            process.executableURL = executableURL
            process.arguments = ["list"]
            process.standardOutput = outputPipe
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let names = String(data: data, encoding: .utf8)?
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty } ?? []
                DispatchQueue.main.async { completion(names) }
            } catch {
                DispatchQueue.main.async { completion([]) }
            }
        }
    }

    static func displayName(forBundleIdentifier bundleIdentifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
              let bundle = Bundle(url: url),
              let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
              !name.isEmpty else {
            return bundleIdentifier
        }
        return name
    }
}
