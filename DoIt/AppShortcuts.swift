import AppIntents
import Foundation

enum AppIntentRoute {
    static let notificationName = Notification.Name("DoItOpenAppRoute")
    private static let pendingRouteKey = "DoItPendingAppRoute"

    @MainActor
    static func request(_ route: String) {
        UserDefaults.standard.set(route, forKey: pendingRouteKey)
        NotificationCenter.default.post(name: notificationName, object: route)
    }

    static func consumePendingRoute() -> String? {
        let route = UserDefaults.standard.string(forKey: pendingRouteKey)
        UserDefaults.standard.removeObject(forKey: pendingRouteKey)
        return route
    }
}

struct OpenTodayRemindersIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today"
    static let description = IntentDescription("Open Do It Done to today's reminders.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppIntentRoute.request("today")
        return .result()
    }
}

struct NewReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "New Reminder"
    static let description = IntentDescription("Open Do It Done ready to create a reminder.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppIntentRoute.request("composer")
        return .result()
    }
}

struct StartVoiceReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Voice Reminder"
    static let description = IntentDescription("Open Do It Done ready for voice capture.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppIntentRoute.request("voice")
        return .result()
    }
}

struct DoItDoneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenTodayRemindersIntent(),
            phrases: [
                "Open \(.applicationName)",
                "Show today in \(.applicationName)",
                "Show my reminders in \(.applicationName)"
            ],
            shortTitle: "Open Today",
            systemImageName: "checklist"
        )

        AppShortcut(
            intent: NewReminderIntent(),
            phrases: [
                "New reminder in \(.applicationName)",
                "Create a reminder in \(.applicationName)",
                "Add a reminder in \(.applicationName)"
            ],
            shortTitle: "New Reminder",
            systemImageName: "plus"
        )

        AppShortcut(
            intent: StartVoiceReminderIntent(),
            phrases: [
                "Start voice reminder in \(.applicationName)",
                "Start voice input in \(.applicationName)",
                "Add by voice in \(.applicationName)"
            ],
            shortTitle: "Voice Reminder",
            systemImageName: "mic"
        )
    }
}
