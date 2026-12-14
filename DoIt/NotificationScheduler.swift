import Foundation
import UserNotifications

final class NotificationPresentationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresentationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }
}

final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()
    #if os(iOS)
    private let alarmScheduler = AlarmScheduler()
    #endif

    init() {
        center.delegate = NotificationPresentationDelegate.shared
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        await requestNotificationAuthorizationIfNeeded()
    }

    func scheduleTestNotification() async -> Bool {
        guard await requestNotificationAuthorizationIfNeeded() else {
            print("Notification test could not be scheduled because notification permission is not granted.")
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = "Do It Done"
        content.body = "Test alert delivered by this device."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "notification-test-\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        )

        do {
            try await center.add(request)
            return true
        } catch {
            print("Failed to schedule notification test: \(error)")
            return false
        }
    }

    private func requestNotificationAuthorizationIfNeeded() async -> Bool {
        do {
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                return true
            #if os(iOS)
            case .ephemeral:
                return true
            #endif
            case .denied:
                return false
            case .notDetermined:
                _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                let updatedSettings = await center.notificationSettings()
                return updatedSettings.authorizationStatus != .denied
                    && updatedSettings.authorizationStatus != .notDetermined
            @unknown default:
                return false
            }
        } catch {
            print("Failed to request notification authorization: \(error)")
            return false
        }
    }

    private func requestTimeSensitiveAuthorizationIfNeeded() async -> Bool {
        guard await requestNotificationAuthorizationIfNeeded() else { return false }
        let settings = await center.notificationSettings()
        return settings.timeSensitiveSetting == .enabled
    }

    func schedule(reminder: Reminder, settings: AppSettings) async {
        await cancel(reminderID: reminder.id)
        guard settings.notificationsEnabled else { return }
        guard reminder.status == .active || reminder.status == .snoozed else { return }
        guard let dueAt = reminder.effectiveDueAt else { return }

        #if os(iOS)
        let alarmScheduled = reminder.isUrgent
            ? await alarmScheduler.scheduleUrgentAlarm(reminder: reminder, fireDate: dueAt)
            : false
        #else
        let alarmScheduled = false
        #endif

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
        #if os(iOS)
        await alarmScheduler.cancel(reminderID: reminderID)
        #endif
        let prefix = reminderID.uuidString
        let pending = await center.pendingNotificationRequests()
        let identifiers = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func scheduleStage(reminder: Reminder, stage: AlertStage, fireDate: Date) async {
        guard fireDate > Date().addingTimeInterval(-2) else { return }
        guard await requestNotificationAuthorizationIfNeeded() else { return }
        let shouldUseTimeSensitive: Bool
        if stage.delivery == .alarm {
            shouldUseTimeSensitive = await requestTimeSensitiveAuthorizationIfNeeded()
        } else {
            shouldUseTimeSensitive = false
        }

        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = body(for: reminder, stage: stage)
        content.sound = .default
        if shouldUseTimeSensitive {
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
            print("Failed to schedule notification")
            if shouldUseTimeSensitive {
                await scheduleStandardFallback(reminder: reminder, stage: stage, fireDate: fireDate, content: content)
            }
        }
    }

    private func scheduleStandardFallback(
        reminder: Reminder,
        stage: AlertStage,
        fireDate: Date,
        content: UNMutableNotificationContent
    ) async {
        content.interruptionLevel = .active

        let triggerDate = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: fireDate
        )
        let request = UNNotificationRequest(
            identifier: "\(reminder.id.uuidString)-\(stage.kind.rawValue)-\(stage.id.uuidString)",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        )

        do {
            try await center.add(request)
        } catch {
            print("Failed to schedule standard fallback notification")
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
