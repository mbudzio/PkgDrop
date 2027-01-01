import Foundation

public enum Language: String, Codable, CaseIterable {
    case system, pl, en

    /// The language used throughout the app right now. Set at launch and when changed in settings.
    public private(set) static var isPolish = Language.systemIsPolish

    static var systemIsPolish: Bool { (Locale.preferredLanguages.first ?? "en").hasPrefix("pl") }

    public func activate() {
        switch self {
        case .system: Language.isPolish = Language.systemIsPolish
        case .pl: Language.isPolish = true
        case .en: Language.isPolish = false
        }
    }
}

public func tr(_ pl: String, _ en: String) -> String { Language.isPolish ? pl : en }

/// An error with a user-facing description.
public struct Problem: Error, Equatable, Codable {
    public let pl: String
    public let en: String
    public init(_ pl: String, _ en: String) { self.pl = pl; self.en = en }
    public var text: String { tr(pl, en) }
}
