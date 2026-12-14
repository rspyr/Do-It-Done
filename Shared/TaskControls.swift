import SwiftUI

struct CompactTaskLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// Mac keycaps and touch menus share the same verbs and eligibility.
struct ActionLabel: View {
    let title: String
    let symbol: String
    var key: String?

    init(_ title: String, _ symbol: String, _ key: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.key = key
    }

    var body: some View {
        HStack(spacing: 6) {
            Label(title, systemImage: symbol)
            #if os(macOS)
            if let key { KeyHint(key) }
            #endif
        }
        .lineLimit(1)
    }
}

#if os(macOS)
struct KeyHint: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 17)
            .background(.primary.opacity(0.07), in: .rect(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.1)) }
            .fixedSize()
            .accessibilityHidden(true)
    }
}
#endif

struct DecisionMenu: View {
    let tasks: [Reminder]
    let lists: [TaskList]
    let perform: (TaskDecision) -> Void
    let schedule: () -> Void

    private var unpin: Bool { tasks.allSatisfy(\.isPinned) }
    var body: some View {
        if let first = tasks.first {
            if !first.isOpen {
                Button(first.status == .deleted ? "Restore" : "Reopen", systemImage: "arrow.uturn.backward") { perform(.restore) }
            } else {
                Button("Complete", systemImage: "checkmark.circle") { perform(.complete) }
                Button(unpin ? "Unpin" : "Pin", systemImage: unpin ? "pin.slash" : "pin") { perform(.pin(!unpin)) }
                Menu("File in list", systemImage: "tray.full") {
                    ForEach(lists) { list in
                        Button(list.name, systemImage: list.symbolName) { perform(.file(list.id)) }
                    }
                    if tasks.contains(where: { $0.listID != nil }) {
                        Button("Remove from list", systemImage: "tray") { perform(.file(nil)) }
                    }
                }
                Button("Schedule…", systemImage: "calendar", action: schedule)
                if tasks.allSatisfy({ $0.effectiveDueAt == nil }) {
                    if tasks.contains(where: { $0.reviewState != .later }) {
                        Button("Later", systemImage: "moon") { perform(.later) }
                    }
                } else if tasks.allSatisfy({ $0.effectiveDueAt != nil }) {
                    Menu("Snooze", systemImage: "clock.arrow.circlepath") {
                        Button("15 minutes") { perform(.snooze(900)) }
                        Button("1 hour") { perform(.snooze(3600)) }
                        Button("1 day") { perform(.snooze(86400)) }
                    }
                }
                if tasks.contains(where: { $0.reviewState != .inbox }) {
                    Button("Move to Inbox", systemImage: "tray.and.arrow.down") { perform(.inbox) }
                }
            }
            if first.status != .deleted {
                Divider()
                Button("Move to Trash", systemImage: "trash", role: .destructive) { perform(.trash) }
            }
        }
    }
}

struct TaskReceiptBar: View {
    @EnvironmentObject private var store: ReminderStore
    let receipt: TaskReceipt

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            Text(receipt.message).font(.callout.weight(.medium)).lineLimit(2)
            Spacer(minLength: 0)
            if receipt.showsRedo && store.canRedo {
                Button { store.redo() } label: { ActionLabel("Redo", "arrow.uturn.forward", "⇧⌘Z") }
            } else if store.canUndo {
                Button { store.undo() } label: { ActionLabel("Undo", "arrow.uturn.backward", "⌘Z") }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .floatingSurface(.rect(cornerRadius: 20))
        .task(id: receipt.id) {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, store.receipt?.id == receipt.id else { return }
            store.receipt = nil
        }
    }
}

struct TaskEmptyState: View {
    @EnvironmentObject private var store: ReminderStore
    let capture: () -> Void

    private var heading: String {
        if store.recoveryNeeded { return "Couldn’t open your tasks" }
        if store.hasFilters { return "No matching tasks" }
        if store.currentListID != nil { return "This list is empty" }
        switch store.viewMode {
        case .inbox: return "Inbox clear"
        case .today: return "All clear for today"
        case .upcoming: return "Nothing scheduled"
        case .later: return "Nothing saved for later"
        case .pinned: return "No pinned tasks"
        case .done: return "No completed tasks"
        case .trash: return "Trash is empty"
        case .all: return "No open tasks"
        }
    }

    var body: some View {
        ContentUnavailableView {
            Label(heading, systemImage: store.hasFilters ? "magnifyingglass" : store.viewMode.symbol)
                .font(.system(.title2, design: .rounded, weight: .bold))
        } description: {
            if store.recoveryNeeded { Text("Your original data is preserved. Unlock the device and retry.") }
            else if store.viewMode == .inbox && !store.hasFilters { Text("Capture a task now. Give it a date when you’re ready.") }
            else if store.viewMode == .later && !store.hasFilters { Text("Choose Later on an undated task to set it aside without an alert.") }
            else if store.viewMode == .pinned && !store.hasFilters { Text("Pin an open task to keep it within reach.") }
        } actions: {
            if store.recoveryNeeded {
                Button("Retry") { store.retryLoading() }.taskGlass()
            } else if store.hasFilters {
                Button("Clear filters") { store.clearFilters() }.taskGlass()
            } else if store.viewMode == .inbox {
                #if os(macOS)
                Button(action: capture) { ActionLabel("Quick Capture", "tray.and.arrow.down", "⌘N") }.taskGlass()
                #endif
            } else if !store.viewMode.isArchive {
                Button("Quick Capture", systemImage: "tray.and.arrow.down", action: capture).taskGlass()
            }
        }
    }
}

struct TaskSchedulePicker: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    let ids: Set<UUID>
    var onSave: () -> Void = {}
    @State private var date = Date().addingTimeInterval(3600)
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ids.count == 1 ? "Schedule task" : "Schedule \(ids.count) tasks")
                .font(.system(.title2, design: .rounded, weight: .bold))
            DatePicker("Deadline", selection: $date, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                #if os(iOS)
                .datePickerStyle(.graphical)
                #endif
            HStack {
                Button("Cancel") { dismiss() }.taskGlass()
                Spacer()
                Button {
                    if store.apply(.schedule(date), to: ids) {
                        onSave()
                        dismiss()
                    }
                } label: { ActionLabel("Schedule", "calendar", "↵") }
                .taskGlass(prominent: true)
                .disabled(date <= .now)
                #if os(macOS)
                .keyboardShortcut(.defaultAction)
                #endif
            }
            if let message = store.saveError { Text(message).font(.caption).foregroundStyle(.red) }
        }
        .padding(AppTheme.gutter)
        .onAppear {
            if ids.count == 1, let current = store.task(ids.first)?.effectiveDueAt, current > Date() { date = current }
        }
    }
}
