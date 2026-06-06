import SwiftUI

@main
struct DoItApp: App {
    @StateObject private var store = ReminderStore()

    var body: some Scene {
        WindowGroup {
            ReminderListScreen()
                .preferredColorScheme(store.settings.appearance.colorScheme)
                .tint(.primary)
                .environmentObject(store)
        }
    }
}
