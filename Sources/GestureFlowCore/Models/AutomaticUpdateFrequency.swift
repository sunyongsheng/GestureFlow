import Foundation

public enum AutomaticUpdateFrequency: String, Codable, CaseIterable, Sendable {
    case off
    case daily
    case weekly
    case monthly

    public static let defaultValue: AutomaticUpdateFrequency = .weekly

    public var interval: TimeInterval? {
        switch self {
        case .off:
            return nil
        case .daily:
            return 86_400
        case .weekly:
            return 604_800
        case .monthly:
            return 2_592_000
        }
    }
}
