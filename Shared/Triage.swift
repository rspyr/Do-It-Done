import Foundation

/// All entry points share the same transitions, including batches and detail edits.
enum TaskDecision {
    case pin(Bool), file(UUID?), later, inbox, schedule(Date), snooze(TimeInterval)
    case complete, trash, restore, child(UUID)

    var receipt: String {
        switch self {
        case .pin(let pinned): pinned ? "Pinned" : "Unpinned"
        case .file: "Filed"
        case .later: "Moved to Later"
        case .inbox: "Moved to Inbox"
        case .schedule: "Scheduled"
        case .snooze: "Snoozed"
        case .complete: "Completed"
        case .trash: "Moved to Trash"
        case .restore: "Restored"
        case .child: "Updated subtask"
        }
    }

    func allowed(for task: Reminder) -> Bool {
        switch self {
        case .restore: !task.isOpen
        case .trash: task.status != .deleted
        case .later: task.isOpen && task.effectiveDueAt == nil
        case .snooze(let interval): task.isOpen && task.effectiveDueAt != nil && interval > 0
        case .child(let id): task.isOpen && task.subtasks.contains { $0.id == id }
        default: task.isOpen
        }
    }
}

extension CaptureDraft {
    func makeTask() -> Reminder {
        Reminder(id: id, title: title.trimmed, notes: notes.trimmed, listID: listID, dueAt: dueAt,
                 color: .pastelBlue, createdAt: createdAt,
                 reviewState: dueAt == nil && listID == nil ? .inbox : .reviewed, origin: resolvedOrigin)
    }
}

extension Reminder {
    var isOpen: Bool { status == .active || status == .snoozed }

    func matches(_ mode: AppViewMode, now: Date = .now, calendar: Calendar = .current) -> Bool {
        if mode == .done { return status == .completed }
        if mode == .trash { return status == .deleted }
        guard isOpen else { return false }
        switch mode {
        case .inbox: return reviewState == .inbox
        case .later: return reviewState == .later
        case .pinned: return isPinned
        case .all: return true
        case .today, .upcoming:
            guard let date = effectiveDueAt else { return reviewState == nil }
            if mode == .today { return date < now || calendar.isDate(date, inSameDayAs: now) }
            return date >= calendar.startOfDay(for: now)
        case .done, .trash: return false
        }
    }

    mutating func apply(_ decision: TaskDecision, now: Date = .now) {
        guard decision.allowed(for: self) else { return }
        switch decision {
        case .pin(let target):
            guard isPinned != target else { return }
            isPinned = target
            if target {
                if reviewState == .inbox || reviewState == .later {
                    reviewBeforePin = reviewState
                    reviewState = .reviewed
                }
            } else {
                if let previous = reviewBeforePin { reviewState = previous }
                reviewBeforePin = nil
            }
        case .file(let id):
            listID = id
            reviewState = .reviewed
            reviewBeforePin = nil
        case .later, .inbox:
            if case .later = decision { reviewState = .later } else { reviewState = .inbox }
            isPinned = false
            reviewBeforePin = nil
        case .schedule(let date):
            dueAt = date
            status = .active
            snoozedUntil = nil
            reviewState = .reviewed
            reviewBeforePin = nil
        case .snooze(let delay):
            status = .snoozed
            snoozedUntil = now.addingTimeInterval(delay)
        case .trash:
            statusBeforeTrash = status
            status = .deleted
            deletedAt = now
        case .restore:
            if status == .deleted {
                status = statusBeforeTrash ?? (snoozedUntil == nil ? .active : .snoozed)
                statusBeforeTrash = nil
                deletedAt = nil
            } else {
                status = .active
                completedAt = nil
                for index in subtasks.indices {
                    subtasks[index].isCompleted = false
                    subtasks[index].completedAt = nil
                }
            }
        case .child(let id):
            guard let index = subtasks.firstIndex(where: { $0.id == id }) else { return }
            subtasks[index].isCompleted.toggle()
            subtasks[index].completedAt = subtasks[index].isCompleted ? now : nil
            if subtasks.allSatisfy(\.isCompleted) { finish(now) }
        case .complete: finish(now)
        }
        updatedAt = now
    }

    private mutating func finish(_ now: Date) {
        let next = repeatRule.isRepeating ? dueAt.flatMap { repeatRule.nextDate(after: $0) } : nil
        if let next {
            dueAt = next
            status = .active
            snoozedUntil = nil
            completedAt = nil
        } else {
            status = .completed
            completedAt = now
        }
        for index in subtasks.indices {
            subtasks[index].isCompleted = next == nil
            subtasks[index].completedAt = next == nil ? (subtasks[index].completedAt ?? now) : nil
        }
    }

    mutating func reconcileEdit(from original: Reminder) {
        title = title.trimmed
        origin = origin?.sanitized
        let pinChange = isPinned != original.isPinned
        if pinChange {
            isPinned = original.isPinned
            apply(.pin(!isPinned))
        }
        if listID != original.listID { apply(.file(listID)) }
        if dueAt != original.dueAt {
            if let dueAt { apply(.schedule(dueAt)) }
            else {
                snoozedUntil = nil
                if status == .snoozed { status = .active }
            }
        }
        updatedAt = .now
    }
}
