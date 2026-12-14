import SwiftUI

enum AppTheme {
    static let cardRadius: CGFloat = 12
    static let spacing: CGFloat = 12
    static let gutter: CGFloat = 20
    static let title = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static var card: RoundedRectangle { .init(cornerRadius: cardRadius, style: .continuous) }

    #if os(macOS)
    static let screenBackground = Color(nsColor: .windowBackgroundColor)
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
    static let elevatedBackground = Color(nsColor: .textBackgroundColor)
    static let controlBackground = Color.primary.opacity(0.065)
    static let mutedControlBackground = Color.primary.opacity(0.1)
    static let separator = Color(nsColor: .separatorColor).opacity(0.65)
    static let cardStroke = Color.primary.opacity(0.10)
    static let primaryActionForeground = Color(nsColor: .windowBackgroundColor)
    static let secondaryActionInk = Color.primary.opacity(0.74)
    static func destructiveInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.50, blue: 0.52) : Color(red: 0.70, green: 0.09, blue: 0.14)
    }

    // Inactive panels lose the system accent fill. Draw the fill and its ink as
    // a pair so neither focus changes nor a light material can wash out a label.
    struct ActionColors {
        let fill: Color
        let ink: Color

        init(scheme: ColorScheme, enabled: Bool, pressed: Bool) {
            let dark = scheme == .dark
            if enabled {
                fill = Color(white: dark ? (pressed ? 0.82 : 0.97) : (pressed ? 0.27 : 0.13))
                ink = dark ? .black : .white
            } else {
                fill = Color(white: dark ? 0.25 : 0.91)
                ink = Color(white: dark ? 0.79 : 0.33)
            }
        }
    }
    #else
    static let screenBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let elevatedBackground = Color(.systemBackground)
    static let controlBackground = Color(.tertiarySystemGroupedBackground)
    static let mutedControlBackground = Color(.systemGray5)
    static let separator = Color(.separator).opacity(0.45)
    static let cardStroke = Color(.separator).opacity(0.24)
    static let primaryActionForeground = Color(.systemBackground)
    #endif
    static let primaryActionBackground = Color.primary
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

extension ReminderColor {
    var background: Color {
        switch self {
        case .none:
            return AppTheme.cardBackground
        case .white:
            return .white
        case .charcoal:
            return Color(red: 0.12, green: 0.13, blue: 0.15)
        case .navy:
            return Color(red: 0.09, green: 0.11, blue: 0.20)
        case .green:
            return Color(red: 0.10, green: 0.43, blue: 0.28)
        case .indigo:
            return Color(red: 0.24, green: 0.22, blue: 0.62)
        case .purple:
            return Color(red: 0.40, green: 0.18, blue: 0.53)
        case .teal:
            return Color(red: 0.08, green: 0.48, blue: 0.46)
        case .blue:
            return Color(red: 0.23, green: 0.53, blue: 0.89)
        case .red:
            return Color(red: 0.82, green: 0.28, blue: 0.34)
        case .gray:
            return Color(red: 0.53, green: 0.58, blue: 0.61)
        case .pastelBlue:
            return Color(red: 0.78, green: 0.88, blue: 0.98)
        case .pastelLavender:
            return Color(red: 0.84, green: 0.80, blue: 0.96)
        case .pastelMint:
            return Color(red: 0.79, green: 0.93, blue: 0.87)
        case .pastelPeach:
            return Color(red: 0.97, green: 0.82, blue: 0.70)
        case .pastelGreen:
            return Color(red: 0.82, green: 0.93, blue: 0.76)
        case .pastelPink:
            return Color(red: 0.94, green: 0.76, blue: 0.88)
        case .pastelYellow:
            return Color(red: 0.98, green: 0.89, blue: 0.56)
        case .pastelSage:
            return Color(red: 0.78, green: 0.88, blue: 0.72)
        case .pastelSlate:
            return Color(red: 0.79, green: 0.85, blue: 0.90)
        case .pastelLilac:
            return Color(red: 0.88, green: 0.80, blue: 0.93)
        case .pastelCoral:
            return Color(red: 0.95, green: 0.72, blue: 0.68)
        case .pastelSand:
            return Color(red: 0.88, green: 0.82, blue: 0.70)
        }
    }

    var foreground: Color {
        switch self {
        case .charcoal, .navy, .green, .indigo, .purple, .teal:
            return .white
        case .white, .blue, .red, .gray, .pastelBlue, .pastelLavender, .pastelMint, .pastelPeach, .pastelGreen, .pastelPink, .pastelYellow, .pastelSage, .pastelSlate, .pastelLilac, .pastelCoral, .pastelSand:
            return .black
        default:
            return Color.primary
        }
    }

    // On medium-value fills a translucent secondary label loses contrast.
    // Keep the title and metadata legible even when the system theme flips.
    var metadataForeground: Color {
        switch self {
        case .green, .teal, .blue, .red, .gray: foreground
        default: foreground.opacity(0.78)
        }
    }

    static var solidPalette: [ReminderColor] {
        [.charcoal, .navy, .green, .indigo, .purple, .teal, .blue, .red, .gray]
    }

    static var pastelPalette: [ReminderColor] {
        [.pastelBlue, .pastelLavender, .pastelMint, .pastelPeach, .pastelGreen, .pastelPink, .pastelYellow, .pastelSage, .pastelSlate, .pastelLilac, .pastelCoral, .pastelSand]
    }
}

enum DateText {
    static func dueLine(for date: Date?, use24HourClock: Bool = false) -> String {
        guard let date else { return "No deadline" }
        let calendar = Calendar.current
        let time = timeFormatter(use24HourClock: use24HourClock).string(from: date)
        if calendar.isDateInToday(date) {
            let minutes = Int(date.timeIntervalSinceNow / 60)
            if minutes >= 0, minutes < 60 {
                return "In \(max(minutes, 1))m - \(time)"
            }
            return "Today - \(time)"
        }
        if calendar.isDateInTomorrow(date) {
            return "Tomorrow - \(time)"
        }
        return "\(dateFormatter.string(from: date)) - \(time)"
    }

    static func calendarDay(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    static func monthTitle(_ date: Date) -> String {
        monthFormatter.string(from: date)
    }

    static func time(_ date: Date, use24HourClock: Bool = false) -> String {
        timeFormatter(use24HourClock: use24HourClock).string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private static func timeFormatter(use24HourClock: Bool) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = use24HourClock ? "HH:mm" : "h:mm a"
        return formatter
    }
}
