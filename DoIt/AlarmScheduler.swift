import Foundation
import SwiftUI
import AlarmKit

final class AlarmScheduler {
    func scheduleUrgentAlarm(reminder: Reminder, fireDate: Date) async -> Bool {
        guard fireDate > Date().addingTimeInterval(-2) else { return false }
        guard #available(iOS 26.0, *) else { return false }

        do {
            return try await AlarmKitBridge.schedule(reminder: reminder, fireDate: fireDate)
        } catch {
            print("Failed to schedule AlarmKit alarm for \(reminder.title): \(error)")
            return false
        }
    }

    func cancel(reminderID: UUID) async {
        guard #available(iOS 26.0, *) else { return }
        AlarmKitBridge.cancel(id: reminderID)
    }
}

@available(iOS 26.0, *)
private enum AlarmKitBridge {
    static func schedule(reminder: Reminder, fireDate: Date) async throws -> Bool {
        let manager = AlarmManager.shared
        let authorization = try await authorizationState(for: manager)
        guard authorization == .authorized else { return false }

        try? manager.cancel(id: reminder.id)

        let attributes = AlarmAttributes(
            presentation: presentation(for: reminder),
            metadata: ReminderAlarmMetadata(reminderID: reminder.id, title: reminder.title),
            tintColor: .black
        )
        let configuration = AlarmManager.AlarmConfiguration.alarm(
            schedule: schedule(for: reminder, fireDate: fireDate),
            attributes: attributes
        )

        _ = try await manager.schedule(id: reminder.id, configuration: configuration)
        return true
    }

    static func cancel(id: UUID) {
        try? AlarmManager.shared.cancel(id: id)
    }

    private static func authorizationState(for manager: AlarmManager) async throws -> AlarmManager.AuthorizationState {
        switch manager.authorizationState {
        case .authorized:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return try await manager.requestAuthorization()
        @unknown default:
            return .denied
        }
    }

    private static func schedule(for reminder: Reminder, fireDate: Date) -> Alarm.Schedule {
        if reminder.snoozedUntil == nil,
           let recurrence = recurrence(for: reminder, fireDate: fireDate) {
            let components = Calendar.current.dateComponents([.hour, .minute], from: fireDate)
            let time = Alarm.Schedule.Relative.Time(
                hour: components.hour ?? 9,
                minute: components.minute ?? 0
            )
            return .relative(Alarm.Schedule.Relative(time: time, repeats: recurrence))
        }

        return .fixed(fireDate)
    }

    private static func recurrence(for reminder: Reminder, fireDate: Date) -> Alarm.Schedule.Relative.Recurrence? {
        switch reminder.repeatRule.kind {
        case .daily:
            return .weekly(Locale.Weekday.doItAllWeekdays)
        case .weekly:
            let weekdays = reminder.repeatRule.weekdays.isEmpty
                ? [Calendar.current.component(.weekday, from: fireDate)]
                : reminder.repeatRule.weekdays
            return .weekly(weekdays.compactMap(Locale.Weekday.doItWeekday))
        case .none, .monthly, .yearly, .custom:
            return nil
        }
    }

    private static func presentation(for reminder: Reminder) -> AlarmPresentation {
        let title = LocalizedStringResource(stringLiteral: reminder.title)
        let alert: AlarmPresentation.Alert

        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title)
        } else {
            let stopButton = AlarmButton(
                text: "Stop",
                textColor: .black,
                systemImageName: "stop.fill"
            )
            alert = AlarmPresentation.Alert(title: title, stopButton: stopButton)
        }

        return AlarmPresentation(alert: alert)
    }
}

@available(iOS 26.0, *)
private struct ReminderAlarmMetadata: AlarmMetadata {
    var reminderID: UUID
    var title: String
}

@available(iOS 26.0, *)
private extension Locale.Weekday {
    static let doItAllWeekdays: [Locale.Weekday] = [
        .sunday,
        .monday,
        .tuesday,
        .wednesday,
        .thursday,
        .friday,
        .saturday
    ]

    static func doItWeekday(_ calendarWeekday: Int) -> Locale.Weekday? {
        switch calendarWeekday {
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        case 6: return .friday
        case 7: return .saturday
        default: return nil
        }
    }
}
