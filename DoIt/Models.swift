import Foundation

enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }
}

enum BackendConfiguration {
    static let localSimulatorURL = "http://127.0.0.1:8787"
    static let hostedProductionURL = "https://api.doitdone.app"

    static var defaultAPIBaseURL: String {
        let configured = normalizedURL(infoString("DoItBackendBaseURL"))
        if !configured.isEmpty, !configured.contains("$(") {
            return configured
        }

        #if DEBUG
        return localSimulatorURL
        #else
        return hostedProductionURL
        #endif
    }

    static var environmentName: String {
        let configured = infoString("DoItBuildEnvironment").trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty, !configured.contains("$(") {
            return configured
        }

        #if DEBUG
        return "Development"
        #else
        return "Production"
        #endif
    }

    static func normalizedURL(_ value: String?) -> String {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func isBundledDefaultOrLegacy(_ value: String?) -> Bool {
        let normalized = normalizedURL(value)
        guard !normalized.isEmpty else { return true }
        return [
            localSimulatorURL,
            hostedProductionURL,
            defaultAPIBaseURL
        ].contains(normalized)
    }

    private static func infoString(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}

enum ReminderStatus: String, Codable, CaseIterable, Identifiable {
    case active
    case snoozed
    case completed
    case deleted

    var id: String { rawValue }
}

enum ReminderSource: String, Codable, CaseIterable, Identifiable {
    case manual
    case voice
    case api
    case mcp
    case email
    case calendar
    case shortcut

    var id: String { rawValue }
}

enum DeliveryMode: String, Codable, CaseIterable, Identifiable {
    case notification
    case alarm

    var id: String { rawValue }
}

enum AlertKind: String, Codable, CaseIterable {
    case preReminder
    case final
    case followUp
}

struct AlertStage: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var kind: AlertKind
    var offsetSeconds: Int
    var delivery: DeliveryMode
    var isEnabled: Bool

    static let final = AlertStage(kind: .final, offsetSeconds: 0, delivery: .notification, isEnabled: true)
}

enum RepeatKind: String, Codable, CaseIterable, Identifiable {
    case none
    case daily
    case weekly
    case monthly
    case yearly
    case custom

    var id: String { rawValue }
}

enum RepeatIntervalUnit: String, Codable, CaseIterable, Identifiable {
    case hours
    case days
    case weeks

    var id: String { rawValue }

    var singularTitle: String {
        switch self {
        case .hours:
            return "hour"
        case .days:
            return "day"
        case .weeks:
            return "week"
        }
    }

    func title(for value: Int) -> String {
        "\(singularTitle)\(value == 1 ? "" : "s")"
    }
}

struct RepeatRule: Codable, Equatable, Hashable {
    var kind: RepeatKind = .none
    var interval: Int = 1
    var customUnit: RepeatIntervalUnit = .days
    var weekdays: [Int] = []
    var endDate: Date?

    static let none = RepeatRule(kind: .none)
    static let daily = RepeatRule(kind: .daily)

    enum CodingKeys: String, CodingKey {
        case kind
        case interval
        case customUnit
        case weekdays
        case endDate
    }

    init(
        kind: RepeatKind = .none,
        interval: Int = 1,
        customUnit: RepeatIntervalUnit = .days,
        weekdays: [Int] = [],
        endDate: Date? = nil
    ) {
        self.kind = kind
        self.interval = max(interval, 1)
        self.customUnit = customUnit
        self.weekdays = weekdays
        self.endDate = endDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(RepeatKind.self, forKey: .kind) ?? .none
        interval = max(try container.decodeIfPresent(Int.self, forKey: .interval) ?? 1, 1)
        customUnit = try container.decodeIfPresent(RepeatIntervalUnit.self, forKey: .customUnit) ?? .days
        weekdays = try container.decodeIfPresent([Int].self, forKey: .weekdays) ?? []
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
    }

    var isRepeating: Bool {
        kind != .none
    }

    var displayTitle: String {
        switch kind {
        case .none:
            return "No repeat"
        case .daily:
            return interval == 1 ? "Daily" : "Every \(interval) days"
        case .weekly:
            if let weekdayTitle = Self.weekdayTitle(for: weekdays) {
                return "Every \(weekdayTitle)"
            }
            return interval == 1 ? "Weekly" : "Every \(interval) weeks"
        case .monthly:
            return interval == 1 ? "Monthly" : "Every \(interval) months"
        case .yearly:
            return interval == 1 ? "Yearly" : "Every \(interval) years"
        case .custom:
            return "Every \(interval) \(customUnit.title(for: interval))"
        }
    }

    func nextDate(after date: Date, calendar: Calendar = .current) -> Date? {
        switch kind {
        case .none:
            return nil
        case .daily:
            return calendar.date(byAdding: .day, value: max(interval, 1), to: date)
        case .weekly:
            if !weekdays.isEmpty,
               let nextWeekdayDate = nextSelectedWeekdayDate(after: date, calendar: calendar) {
                return nextWeekdayDate
            }
            return calendar.date(byAdding: .weekOfYear, value: max(interval, 1), to: date)
        case .monthly:
            return calendar.date(byAdding: .month, value: max(interval, 1), to: date)
        case .yearly:
            return calendar.date(byAdding: .year, value: max(interval, 1), to: date)
        case .custom:
            switch customUnit {
            case .hours:
                return calendar.date(byAdding: .hour, value: max(interval, 1), to: date)
            case .days:
                return calendar.date(byAdding: .day, value: max(interval, 1), to: date)
            case .weeks:
                return calendar.date(byAdding: .weekOfYear, value: max(interval, 1), to: date)
            }
        }
    }

    private func nextSelectedWeekdayDate(after date: Date, calendar: Calendar) -> Date? {
        let selectedWeekdays = Set(weekdays.filter { (1...7).contains($0) })
        guard !selectedWeekdays.isEmpty else { return nil }

        for offset in 1...14 {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if selectedWeekdays.contains(calendar.component(.weekday, from: candidate)) {
                return candidate
            }
        }
        return nil
    }

    private static func weekdayTitle(for weekdays: [Int]) -> String? {
        let unique = Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
        guard !unique.isEmpty else { return nil }
        if unique == [1, 2, 3, 4, 5, 6, 7] { return "day" }
        if unique == [2, 3, 4, 5, 6] { return "weekday" }
        if unique == [1, 7] { return "weekend" }

        if let rangeTitle = consecutiveWeekdayRangeTitle(for: unique) {
            return rangeTitle
        }

        return unique.map { weekdayShortName($0) }.joined(separator: ", ")
    }

    private static func consecutiveWeekdayRangeTitle(for sortedWeekdays: [Int]) -> String? {
        guard sortedWeekdays.count > 1 else {
            return sortedWeekdays.first.map { weekdayShortName($0) }
        }

        for index in 1..<sortedWeekdays.count {
            guard sortedWeekdays[index] == sortedWeekdays[index - 1] + 1 else {
                return nil
            }
        }

        guard let first = sortedWeekdays.first, let last = sortedWeekdays.last else { return nil }
        return "\(weekdayShortName(first))-\(weekdayShortName(last))"
    }

    private static func weekdayShortName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return "Sun"
        case 2: return "Mon"
        case 3: return "Tue"
        case 4: return "Wed"
        case 5: return "Thu"
        case 6: return "Fri"
        case 7: return "Sat"
        default: return ""
        }
    }
}

enum SnoozeUnit: String, Codable, CaseIterable, Identifiable {
    case hours
    case days
    case weeks

    var id: String { rawValue }

    var singularTitle: String {
        switch self {
        case .hours:
            return "hour"
        case .days:
            return "day"
        case .weeks:
            return "week"
        }
    }

    func title(for value: Int) -> String {
        "\(singularTitle)\(value == 1 ? "" : "s")"
    }
}

struct SnoozeDefault: Codable, Equatable, Hashable {
    var isEnabled: Bool = true
    var value: Int = 1
    var unit: SnoozeUnit = .days

    static let oneDay = SnoozeDefault(value: 1, unit: .days)
    static let oneHour = SnoozeDefault(value: 1, unit: .hours)

    var seconds: TimeInterval {
        guard isEnabled else { return 0 }
        switch unit {
        case .hours:
            return TimeInterval(value * 60 * 60)
        case .days:
            return TimeInterval(value * 24 * 60 * 60)
        case .weeks:
            return TimeInterval(value * 7 * 24 * 60 * 60)
        }
    }

    var displayTitle: String {
        guard isEnabled else { return "Off" }
        let singular: String
        switch unit {
        case .hours:
            singular = "hour"
        case .days:
            singular = "day"
        case .weeks:
            singular = "week"
        }
        return "\(value) \(singular)\(value == 1 ? "" : "s")"
    }
}

enum ReminderColor: String, Codable, CaseIterable, Identifiable {
    case none
    case white
    case charcoal
    case navy
    case green
    case indigo
    case purple
    case teal
    case blue
    case red
    case gray
    case pastelBlue
    case pastelLavender
    case pastelMint
    case pastelPeach
    case pastelGreen
    case pastelPink
    case pastelYellow
    case pastelSage
    case pastelSlate
    case pastelLilac
    case pastelCoral
    case pastelSand

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none:
            return "Default"
        case .white:
            return "White"
        case .pastelBlue:
            return "Pastel blue"
        case .pastelLavender:
            return "Pastel lavender"
        case .pastelMint:
            return "Pastel mint"
        case .pastelPeach:
            return "Pastel peach"
        case .pastelGreen:
            return "Pastel green"
        case .pastelPink:
            return "Pastel pink"
        case .pastelYellow:
            return "Pastel yellow"
        case .pastelSage:
            return "Pastel sage"
        case .pastelSlate:
            return "Pastel slate"
        case .pastelLilac:
            return "Pastel lilac"
        case .pastelCoral:
            return "Pastel coral"
        case .pastelSand:
            return "Pastel sand"
        default:
            return rawValue.capitalized
        }
    }
}

struct TaskList: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var subtitle: String
    var symbolName: String
    var color: ReminderColor
    var isVisible: Bool = true
    var sortPosition: Int = 0
}

struct Subtask: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var title: String
    var detail: String = ""
    var isCompleted: Bool = false
    var sortPosition: Int = 0
    var completedAt: Date?
}

struct Reminder: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var title: String
    var notes: String = ""
    var listID: UUID?
    var dueAt: Date?
    var timezoneIdentifier: String = TimeZone.current.identifier
    var repeatRule: RepeatRule = .none
    var color: ReminderColor = .none
    var isUrgent: Bool = false
    var isPinned: Bool = false
    var status: ReminderStatus = .active
    var source: ReminderSource = .manual
    var snoozeDefault: SnoozeDefault = .oneDay
    var snoozedUntil: Date?
    var preReminders: [AlertStage] = []
    var followUps: [AlertStage] = []
    var subtasks: [Subtask] = []
    var externalCalendarEventID: String?
    var calendarSyncStatus: String = "Not synced"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var completedAt: Date?
    var deletedAt: Date?
    // Optional fields keep all pre-Inbox snapshots decodable without guessing the user's intent.
    var reviewState: ReviewState?
    var reviewBeforePin: ReviewState?
    var statusBeforeTrash: ReminderStatus?
    var origin: TaskOrigin?

    var effectiveDueAt: Date? {
        snoozedUntil ?? dueAt
    }

    var isComplete: Bool {
        status == .completed
    }

    var completedSubtaskCount: Int {
        subtasks.filter(\.isCompleted).count
    }

    var hasOverdueFollowUps: Bool {
        !followUps.isEmpty
    }

    var alertSummary: String {
        guard !followUps.isEmpty else { return "Off" }
        return followUps
            .sorted { $0.offsetSeconds < $1.offsetSeconds }
            .map { DurationFormatter.shortOffset(seconds: $0.offsetSeconds) }
            .joined(separator: " + ")
    }
}

struct AppSettings: Codable, Equatable {
    var notificationsEnabled: Bool = true
    var syncStatus: String = "Ready"
    var accentColor: ReminderColor = .green
    var appearance: AppAppearance = .light
    var hapticsEnabled: Bool = true
    var shakeToUndoEnabled: Bool = true
    var use24HourClock: Bool = false
    var calendarIntegrationEnabled: Bool = false
    var emailIntegrationEnabled: Bool = false
    var apiAccessEnabled: Bool = false
    var mcpAccessEnabled: Bool = false
    var voiceAutoCreateEnabled: Bool = false
    var apiBaseURL: String = Self.defaultAPIBaseURL
    var usesCustomAPIBaseURL: Bool = false
    var apiToken: String = Self.generateAPIToken()
    var mcpServerCommand: String = Self.defaultMCPServerCommand
    var automationLastEvent: String = "No external writes yet"
    var appleUserIdentifier: String?
    var appleAccountEmail: String?
    var appleAccountName: String?

    static var defaultAPIBaseURL: String {
        BackendConfiguration.defaultAPIBaseURL
    }

    static let defaultMCPServerCommand = "node \"/Users/aaronmakhoffman/Documents/Codex Projects/Do It/Backend/mcp-server.mjs\""

    var resolvedAPIBaseURL: String {
        if usesCustomAPIBaseURL {
            return BackendConfiguration.normalizedURL(apiBaseURL)
        }
        return AppSettings.defaultAPIBaseURL
    }

    var isSignedInWithApple: Bool {
        !(appleUserIdentifier ?? "").isEmpty
    }

    var accountDisplayName: String {
        if let appleAccountName, !appleAccountName.isEmpty {
            return appleAccountName
        }
        if let appleAccountEmail, !appleAccountEmail.isEmpty {
            return appleAccountEmail
        }
        return "Apple account connected"
    }

    init() {}

    enum CodingKeys: String, CodingKey {
        case notificationsEnabled
        case syncStatus
        case accentColor
        case appearance
        case hapticsEnabled
        case shakeToUndoEnabled
        case use24HourClock
        case calendarIntegrationEnabled
        case emailIntegrationEnabled
        case apiAccessEnabled
        case mcpAccessEnabled
        case voiceAutoCreateEnabled
        case apiBaseURL
        case usesCustomAPIBaseURL
        case apiToken
        case mcpServerCommand
        case automationLastEvent
        case appleUserIdentifier
        case appleAccountEmail
        case appleAccountName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? defaults.notificationsEnabled
        syncStatus = try container.decodeIfPresent(String.self, forKey: .syncStatus) ?? defaults.syncStatus
        accentColor = try container.decodeIfPresent(ReminderColor.self, forKey: .accentColor) ?? defaults.accentColor
        appearance = try container.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? defaults.appearance
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? defaults.hapticsEnabled
        shakeToUndoEnabled = try container.decodeIfPresent(Bool.self, forKey: .shakeToUndoEnabled) ?? defaults.shakeToUndoEnabled
        use24HourClock = try container.decodeIfPresent(Bool.self, forKey: .use24HourClock) ?? defaults.use24HourClock
        calendarIntegrationEnabled = try container.decodeIfPresent(Bool.self, forKey: .calendarIntegrationEnabled) ?? defaults.calendarIntegrationEnabled
        emailIntegrationEnabled = try container.decodeIfPresent(Bool.self, forKey: .emailIntegrationEnabled) ?? defaults.emailIntegrationEnabled
        apiAccessEnabled = try container.decodeIfPresent(Bool.self, forKey: .apiAccessEnabled) ?? defaults.apiAccessEnabled
        mcpAccessEnabled = try container.decodeIfPresent(Bool.self, forKey: .mcpAccessEnabled) ?? defaults.mcpAccessEnabled
        voiceAutoCreateEnabled = try container.decodeIfPresent(Bool.self, forKey: .voiceAutoCreateEnabled) ?? defaults.voiceAutoCreateEnabled
        let decodedAPIBaseURL = try container.decodeIfPresent(String.self, forKey: .apiBaseURL)
        let decodedUsesCustomURL = try container.decodeIfPresent(Bool.self, forKey: .usesCustomAPIBaseURL)
        usesCustomAPIBaseURL = decodedUsesCustomURL ?? !BackendConfiguration.isBundledDefaultOrLegacy(decodedAPIBaseURL)
        apiBaseURL = usesCustomAPIBaseURL ? BackendConfiguration.normalizedURL(decodedAPIBaseURL) : AppSettings.defaultAPIBaseURL
        apiToken = try container.decodeIfPresent(String.self, forKey: .apiToken) ?? AppSettings.generateAPIToken()
        mcpServerCommand = try container.decodeIfPresent(String.self, forKey: .mcpServerCommand) ?? defaults.mcpServerCommand
        automationLastEvent = try container.decodeIfPresent(String.self, forKey: .automationLastEvent) ?? defaults.automationLastEvent
        appleUserIdentifier = try container.decodeIfPresent(String.self, forKey: .appleUserIdentifier)
        appleAccountEmail = try container.decodeIfPresent(String.self, forKey: .appleAccountEmail)
        appleAccountName = try container.decodeIfPresent(String.self, forKey: .appleAccountName)
    }

    static func generateAPIToken() -> String {
        "doitdone_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())"
    }
}

struct ReminderDraft: Equatable {
    var title: String = ""
    var notes: String = ""
    var listID: UUID?
    var dueAt: Date? = Date().addingTimeInterval(4 * 60)
    var repeatRule: RepeatRule = .none
    var color: ReminderColor = .none
    var isUrgent: Bool = false
    var isPinned: Bool = false
    var keepOpen: Bool = false
    var snoozeDefault: SnoozeDefault = .oneDay
    var preReminders: [AlertStage] = []
    var followUps: [AlertStage] = []
    var subtasks: [Subtask] = []
    var source: ReminderSource = .manual

    var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func makeReminder() -> Reminder {
        Reminder(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            listID: listID,
            dueAt: dueAt,
            repeatRule: repeatRule,
            color: color,
            isUrgent: isUrgent,
            isPinned: isPinned,
            source: source,
            snoozeDefault: snoozeDefault,
            preReminders: preReminders,
            followUps: followUps,
            subtasks: subtasks
        )
    }
}

enum SortMode: String, CaseIterable, Identifiable {
    case newest
    case nextDue
    case earliestDeadline

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest:
            return "Newest"
        case .nextDue:
            return "Next due"
        case .earliestDeadline:
            return "Earliest deadline"
        }
    }
}

enum ReminderFilter: String, CaseIterable, Identifiable {
    case all
    case hasDeadline
    case noDeadline
    case dueToday
    case overdue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return "All reminders"
        case .hasDeadline:
            return "Has deadline"
        case .noDeadline:
            return "No deadline"
        case .dueToday:
            return "Due today"
        case .overdue:
            return "Overdue"
        }
    }
}

enum AppViewMode: String, CaseIterable, Identifiable {
    case inbox, today, upcoming, pinned, later, all, done, trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All active"
        default: rawValue.capitalized
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .today: "sun.max"
        case .upcoming: "calendar"
        case .pinned: "pin"
        case .later: "moon"
        case .all: "square.stack.3d.up"
        case .done: "checkmark.circle"
        case .trash: "trash"
        }
    }

    var isArchive: Bool { self == .done || self == .trash }
}

enum DurationFormatter {
    static func shortOffset(seconds: Int) -> String {
        let minutes = max(seconds / 60, 0)
        let days = minutes / 1_440
        let hours = (minutes % 1_440) / 60
        let mins = minutes % 60

        var parts: [String] = []
        if days > 0 { parts.append("\(days)d") }
        if hours > 0 { parts.append("\(hours)h") }
        if mins > 0 || parts.isEmpty { parts.append("\(mins)m") }
        return parts.joined(separator: " ")
    }
}
