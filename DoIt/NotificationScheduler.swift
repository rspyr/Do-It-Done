import Foundation
import UserNotifications

final class NotificationPresentationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresentationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }
}

final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()
    private let alarmScheduler = AlarmScheduler()

    init() {
        center.delegate = NotificationPresentationDelegate.shared
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        do {
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                if settings.timeSensitiveSetting == .enabled {
                    return true
                }
                return try await center.requestAuthorization(options: [.alert, .sound, .badge, .timeSensitive])
            case .denied:
                return false
            case .notDetermined:
                return try await center.requestAuthorization(options: [.alert, .sound, .badge, .timeSensitive])
            @unknown default:
                return false
            }
        } catch {
            return false
        }
    }

    func schedule(reminder: Reminder, settings: AppSettings) async {
        await cancel(reminderID: reminder.id)
        guard settings.notificationsEnabled else { return }
        guard reminder.status == .active || reminder.status == .snoozed else { return }
        guard let dueAt = reminder.effectiveDueAt else { return }

        let alarmScheduled = reminder.isUrgent
            ? await alarmScheduler.scheduleUrgentAlarm(reminder: reminder, fireDate: dueAt)
            : false

        if !alarmScheduled {
            let finalDelivery: DeliveryMode = reminder.isUrgent ? .alarm : .notification
            await scheduleStage(
                reminder: reminder,
                stage: AlertStage(kind: .final, offsetSeconds: 0, delivery: finalDelivery, isEnabled: true),
                fireDate: dueAt
            )
        }

        if reminder.snoozedUntil == nil {
            for preReminder in reminder.preReminders where preReminder.isEnabled {
                let fireDate = dueAt.addingTimeInterval(TimeInterval(-abs(preReminder.offsetSeconds)))
                guard fireDate > Date() else { continue }
                await scheduleStage(reminder: reminder, stage: preReminder, fireDate: fireDate)
            }
        }

        for followUp in reminder.followUps where followUp.isEnabled {
            let fireDate = dueAt.addingTimeInterval(TimeInterval(abs(followUp.offsetSeconds)))
            guard fireDate > Date() else { continue }
            await scheduleStage(reminder: reminder, stage: followUp, fireDate: fireDate)
        }
    }

    func cancel(reminderID: UUID) async {
        await alarmScheduler.cancel(reminderID: reminderID)
        let prefix = reminderID.uuidString
        let pending = await center.pendingNotificationRequests()
        let identifiers = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func scheduleStage(reminder: Reminder, stage: AlertStage, fireDate: Date) async {
        guard fireDate > Date().addingTimeInterval(-2) else { return }
        guard await requestAuthorizationIfNeeded() else { return }

        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = body(for: reminder, stage: stage)
        content.sound = .default
        if stage.delivery == .alarm {
            content.interruptionLevel = .timeSensitive
        }
        content.userInfo = [
            "reminderID": reminder.id.uuidString,
            "stageID": stage.id.uuidString,
            "kind": stage.kind.rawValue
        ]

        let triggerDate = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        let request = UNNotificationRequest(
            identifier: "\(reminder.id.uuidString)-\(stage.kind.rawValue)-\(stage.id.uuidString)",
            content: content,
            trigger: trigger
        )

        do {
            try await center.add(request)
        } catch {
            print("Failed to schedule notification for \(reminder.title): \(error)")
        }
    }

    private func body(for reminder: Reminder, stage: AlertStage) -> String {
        switch stage.kind {
        case .preReminder:
            return reminder.notes.isEmpty ? "Coming up soon." : reminder.notes
        case .final:
            return reminder.isUrgent ? "Urgent reminder due now." : (reminder.notes.isEmpty ? "Due now." : reminder.notes)
        case .followUp:
            let offset = DurationFormatter.shortOffset(seconds: stage.offsetSeconds)
            return "Still open after \(offset)."
        }
    }
}
