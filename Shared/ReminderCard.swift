import SwiftUI

struct ReminderCard: View {
    @EnvironmentObject private var store: ReminderStore
    let reminder: Reminder
    var selecting = false
    var selected = false
    var focused = false
    let onOpen: () -> Void
    let onSchedule: () -> Void
    var onDecision: ((TaskDecision) -> Void)?

    private var ink: Color { reminder.color.foreground }
    private var compact: Bool { store.isCompactView }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                if selecting { onOpen() }
                else { decide(reminder.isOpen ? .complete : .restore) }
            } label: {
                Image(systemName: checkIcon)
                    .font(.title3.weight(.semibold))
                    .frame(width: 28, height: 30)
                    .contentShape(.rect)
            }
            .accessibilityLabel(checkLabel)
            .help(checkLabel)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: compact ? 3 : 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if reminder.isPinned { Image(systemName: "pin.fill").font(.caption) }
                        Text(reminder.title)
                            .font(.headline.weight(.semibold))
                            .strikethrough(reminder.isComplete)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    metadata
                        .labelStyle(CompactTaskLabelStyle())
                        .font(.caption.weight(.medium))
                        .foregroundStyle(reminder.color.metadataForeground)
                }
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("task-\(reminder.id)")
            if !selecting {
                Menu {
                    DecisionMenu(tasks: [reminder], lists: store.lists, perform: decide, schedule: onSchedule)
                } label: {
                    Image(systemName: "ellipsis").font(.headline.weight(.bold))
                        .frame(width: 28, height: 30).contentShape(.rect)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Actions for \(reminder.title)")
                .help("Task actions")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
        .tint(ink)
        .padding(.horizontal, AppTheme.spacing)
        .padding(.vertical, compact ? 6 : 10)
        .background(reminder.color.background, in: AppTheme.card)
        .overlay {
            AppTheme.card.strokeBorder(
                selected || focused ? ink.opacity(selected ? 0.9 : 0.54) : AppTheme.cardStroke,
                lineWidth: selected ? 2.5 : (focused ? 1.5 : 1)
            ).allowsHitTesting(false)
        }
        .contextMenu {
            if !selecting {
                DecisionMenu(tasks: [reminder], lists: store.lists, perform: decide, schedule: onSchedule)
            }
        }
    }

    private func decide(_ action: TaskDecision) {
        if let onDecision { onDecision(action) }
        else { store.apply(action, to: [reminder.id]) }
    }

    private var checkIcon: String {
        if selecting { return selected ? "checkmark.circle.fill" : "circle.dashed" }
        return reminder.isOpen ? "circle" : "arrow.uturn.backward.circle"
    }
    private var checkLabel: String {
        if selecting { return (selected ? "Deselect " : "Select ") + reminder.title }
        return (reminder.isOpen ? "Complete " : "Restore ") + reminder.title
    }

    @ViewBuilder private var metadata: some View {
        if let date = reminder.effectiveDueAt {
            HStack(spacing: 6) {
                Image(systemName: reminder.status == .snoozed ? "clock.arrow.circlepath" : "clock")
                Text(DateText.dueLine(for: date, use24HourClock: store.settings.use24HourClock))
                if reminder.isUrgent { Image(systemName: "alarm.fill").accessibilityLabel("Urgent") }
            }
        } else if let origin = reminder.origin {
            Label(origin.displayTitle, systemImage: origin.url == nil ? "text.quote" : "link").lineLimit(1)
        } else if reminder.listID != nil {
            Label(store.listName(for: reminder), systemImage: "tray.full")
        } else {
            Label(reminder.reviewState == .later ? "Later" : "No deadline", systemImage: reminder.reviewState == .later ? "moon" : "clock")
        }
        if !compact {
            if reminder.repeatRule.isRepeating { Label(reminder.repeatRule.displayTitle, systemImage: "repeat") }
            if !reminder.subtasks.isEmpty {
                Label("\(reminder.completedSubtaskCount) of \(reminder.subtasks.count) done", systemImage: "list.bullet")
            }
            if reminder.hasOverdueFollowUps { Label(reminder.alertSummary, systemImage: "bell.and.waves.left.and.right") }
            if let quote = reminder.origin?.quote { Text("“\(quote)”").lineLimit(2) }
            else if !reminder.notes.isEmpty { Text(reminder.notes).lineLimit(2) }
        }
    }
}
