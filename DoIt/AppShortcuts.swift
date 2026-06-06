import AppIntents

struct OpenTodayRemindersIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today"
    static let description = IntentDescription("Open Do It Done to today's reminders.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct StartVoiceReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Voice Reminder"
    static let description = IntentDescription("Open Do It Done ready for voice capture.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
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
            intent: StartVoiceReminderIntent(),
            phrases: [
                "Add a reminder in \(.applicationName)",
                "Start voice reminder in \(.applicationName)"
            ],
            shortTitle: "Voice Reminder",
            systemImageName: "mic"
        )
    }
}
