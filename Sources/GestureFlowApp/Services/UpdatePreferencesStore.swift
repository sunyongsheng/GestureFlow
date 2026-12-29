import Foundation
import GestureFlowCore

final class UpdatePreferencesStore: @unchecked Sendable {
    static let automaticUpdateFrequencyKey = "automaticUpdateFrequency"
    static let legacyAutomaticUpdateEnabledKey = "automaticUpdateEnabled"
    static let lastUpdateCheckDateKey = "lastUpdateCheckDate"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var automaticUpdateFrequency: AutomaticUpdateFrequency {
        get {
            if let rawValue = defaults.string(forKey: Self.automaticUpdateFrequencyKey),
               let frequency = AutomaticUpdateFrequency(rawValue: rawValue) {
                return frequency
            }

            let resolved: AutomaticUpdateFrequency
            if let legacyEnabled = defaults.object(forKey: Self.legacyAutomaticUpdateEnabledKey) as? Bool {
                resolved = legacyEnabled ? .weekly : .off
            } else {
                resolved = .defaultValue
            }
            defaults.set(resolved.rawValue, forKey: Self.automaticUpdateFrequencyKey)
            return resolved
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.automaticUpdateFrequencyKey)
        }
    }

    var lastUpdateCheckDate: Date? {
        get {
            let interval = defaults.double(forKey: Self.lastUpdateCheckDateKey)
            guard interval > 0 else { return nil }
            return Date(timeIntervalSince1970: interval)
        }
        set {
            if let newValue {
                defaults.set(newValue.timeIntervalSince1970, forKey: Self.lastUpdateCheckDateKey)
            } else {
                defaults.removeObject(forKey: Self.lastUpdateCheckDateKey)
            }
        }
    }
}
