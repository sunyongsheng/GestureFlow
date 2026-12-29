import Combine
import Foundation
import GestureFlowCore

final class LocalizationManager: ObservableObject {
    static let defaultsKey = "AppleLanguages"

    @Published private(set) var language: AppLanguage

    init(defaults: UserDefaults = .standard) {
        self.language = Self.resolvedLanguage(from: defaults)
    }

    init(language: AppLanguage) {
        self.language = language
    }

    func setLanguage(_ language: AppLanguage, defaults: UserDefaults = .standard) {
        guard self.language != language else { return }
        self.language = language
        defaults.set([language.rawValue], forKey: Self.defaultsKey)
    }

    static func resolvedLanguage(from defaults: UserDefaults = .standard) -> AppLanguage {
        if let languages = defaults.array(forKey: defaultsKey) as? [String],
           let first = languages.first,
           let language = AppLanguage(matchingLocaleIdentifier: first) {
            return language
        }
        return AppLanguage.resolvingSystemPreferred()
    }

    func string(_ key: L10nKey) -> String {
        L10nTables.table(for: language)[key] ?? key.rawValue
    }

    func format(_ key: L10nKey, _ arguments: CVarArg...) -> String {
        String(format: string(key), arguments: arguments)
    }

    func message(for error: GitHubReleaseClientError) -> String {
        switch error {
        case .missingAppcastAsset:
            return string(.aboutUpdateCheckFailedMissingAppcast)
        case .httpError(let statusCode):
            if statusCode == 403 {
                return string(.aboutUpdateCheckFailedRateLimited)
            }
            return format(.aboutUpdateCheckFailedHTTP, statusCode)
        case .invalidTagName:
            return string(.aboutUpdateCheckFailedInvalidRelease)
        case .invalidResponse:
            return string(.aboutUpdateCheckFailedGeneric)
        }
    }

    func message(for error: ConfigurationDirectoryRelocationError) -> String {
        switch error {
        case .invalidPath:
            return string(.errorConfigDirectoryInvalidPath)
        case .notADirectory:
            return string(.errorConfigDirectoryNotADirectory)
        case .directoryNotWritable:
            return string(.errorConfigDirectoryNotWritable)
        case .sameAsCurrentDirectory:
            return string(.errorConfigDirectoryUnchanged)
        case .copyFailed:
            return string(.errorConfigDirectoryCopyFailed)
        case .configurationDirectoryWriteFailed:
            return string(.errorConfigDirectoryWriteFailed)
        case .invalidConfigurationContent:
            return string(.errorConfigDirectoryInvalidContent)
        }
    }

    func localizedDisplayName(for target: GestureTargetApplication) -> String {
        switch target {
        case .foreground:
            return string(.gestureTargetForeground)
        case .underMouse:
            return string(.gestureTargetUnderMouse)
        }
    }

    func localizedDisplayName(for frequency: AutomaticUpdateFrequency) -> String {
        switch frequency {
        case .off:
            return string(.aboutAutomaticUpdateFrequencyOff)
        case .daily:
            return string(.aboutAutomaticUpdateFrequencyDaily)
        case .weekly:
            return string(.aboutAutomaticUpdateFrequencyWeekly)
        case .monthly:
            return string(.aboutAutomaticUpdateFrequencyMonthly)
        }
    }

    func localizedDisplayName(for direction: GestureDirection) -> String {
        switch direction {
        case .up:
            return string(.gestureDirectionUp)
        case .down:
            return string(.gestureDirectionDown)
        case .left:
            return string(.gestureDirectionLeft)
        case .right:
            return string(.gestureDirectionRight)
        }
    }

    func localizedDisplayName(for signature: GestureSignature) -> String {
        signature.tokens
            .map { localizedDisplayName(for: $0) }
            .joined(separator: listSeparator)
    }

    var listSeparator: String {
        switch language {
        case .zhHans, .zhHant, .ja, .ko:
            return "、"
        case .en, .hi, .es, .fr:
            return ", "
        }
    }

    private static let builtInNameKeys: [UUID: L10nKey] = [
        BuiltInGestureSeeds.closeWindowID: .builtInCloseWindowGestureName,
        BuiltInGestureSeeds.backID: .builtInBackGestureName,
        BuiltInGestureSeeds.forwardID: .builtInForwardGestureName,
        BuiltInGestureSeeds.newTabID: .builtInNewTabGestureName,
        BuiltInGestureSeeds.refreshID: .builtInRefreshGestureName,
        BuiltInGestureSeeds.minimizeID: .builtInMinimizeGestureName,
        BuiltInGestureSeeds.undoID: .builtInUndoGestureName,
        BuiltInGestureSeeds.redoID: .builtInRedoGestureName,
        BuiltInGestureSeeds.copyID: .builtInCopyGestureName,
        BuiltInGestureSeeds.pasteID: .builtInPasteGestureName,
        BuiltInGestureSeeds.findID: .builtInFindGestureName,
        BuiltInGestureSeeds.quitAppID: .builtInQuitAppGestureName,
        BuiltInGestureSeeds.chromeScrollToTopID: .builtInChromeScrollToTopGestureName,
        BuiltInGestureSeeds.chromeScrollToBottomID: .builtInChromeScrollToBottomGestureName,
        BuiltInGestureSeeds.chromeReopenClosedTabID: .builtInChromeReopenClosedTabGestureName,
        BuiltInGestureSeeds.chromeFocusAddressBarID: .builtInChromeFocusAddressBarGestureName,
        BuiltInGestureSeeds.finderParentFolderID: .builtInFinderParentFolderGestureName,
        BuiltInGestureSeeds.finderOpenItemID: .builtInFinderOpenItemGestureName,
        BuiltInGestureSeeds.finderNewFolderID: .builtInFinderNewFolderGestureName,
    ]

    func localizedGestureDisplayName(id: UUID, storedName: String?) -> String {
        if let storedName, !storedName.isEmpty {
            return storedName
        }
        if let key = Self.builtInNameKeys[id] {
            return string(key)
        }
        return storedName ?? ""
    }

    func localizedGestureDisplayName(_ gesture: GestureDefinition) -> String {
        localizedGestureDisplayName(id: gesture.id, storedName: gesture.name)
    }
}

enum AppServices {
    static var localization = LocalizationManager()
}
