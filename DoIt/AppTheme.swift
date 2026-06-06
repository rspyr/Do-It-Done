import SwiftUI

enum AppTheme {
    static let screenBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let elevatedBackground = Color(.systemBackground)
    static let controlBackground = Color(.tertiarySystemGroupedBackground)
    static let mutedControlBackground = Color(.systemGray5)
    static let separator = Color(.separator).opacity(0.45)
    static let cardStroke = Color(.separator).opacity(0.24)
    static let primaryActionBackground = Color.primary
    static let primaryActionForeground = Color(.systemBackground)
    static let floatingButtonBackground = Color.white
    static let floatingButtonForeground = Color.black
    static let switchTint = Color.black
}

extension AppAppearance {
    var colorScheme: ColorScheme {
        switch self {
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}
