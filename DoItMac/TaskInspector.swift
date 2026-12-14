import SwiftUI

struct TaskInspector: View {
    @EnvironmentObject private var desktop: DesktopController
    @EnvironmentObject private var store: ReminderStore
    @EnvironmentObject private var shortcuts: GlobalShortcuts

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let held = store.task(desktop.held) {
                    HStack {
                        Label("Held reference", systemImage: "pin.fill").font(.headline)
                        Spacer()
                        Button { desktop.held = nil } label: { ActionLabel("Release", "xmark", shortcuts.label(.task(.hold))) }
                            .buttonStyle(.plain).help("Follow the focused task again")
                    }
                    taskSummary(held, readOnly: true)
                    Divider()
                }
                if !desktop.selected.isEmpty {
                    Text("\(desktop.selected.count) selected").font(.system(.title2, design: .rounded, weight: .bold))
                    Text("These actions affect only the selected tasks in \(store.viewTitle).")
                        .font(.callout).foregroundStyle(.secondary)
                    actions
                    Button { desktop.selected.removeAll() } label: { ActionLabel("Clear selection", "xmark", shortcuts.label(.clear)) }
                        .buttonStyle(.plain)
                } else if let item = desktop.current {
                    if desktop.held == nil {
                        HStack {
                            Text("Task details").font(.headline)
                            Spacer()
                            Button { desktop.run(.hold) } label: { ActionLabel("Hold", "sidebar.right", shortcuts.label(.task(.hold))) }
                                .buttonStyle(.plain).help("Keep this reference visible as you move through your tasks")
                        }
                        taskSummary(item, readOnly: false)
                    } else {
                        Text("Actions for \(item.title)").font(.headline).lineLimit(3)
                    }
                    actions
                } else if desktop.held == nil { gettingStarted }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func taskSummary(_ item: Reminder, readOnly: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(item.title).textSelection(.enabled)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            if item.listID != nil { Label(store.listName(for: item), systemImage: "tray.full").foregroundStyle(.secondary) }
            Label(DateText.dueLine(for: item.effectiveDueAt, use24HourClock: store.settings.use24HourClock),
                  systemImage: item.status == .snoozed ? "clock.arrow.circlepath" : "calendar")
                .foregroundStyle(.secondary)
            if item.repeatRule.isRepeating { Label(item.repeatRule.displayTitle, systemImage: "repeat").foregroundStyle(.secondary) }
            if !item.notes.isEmpty { Text(item.notes).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
        }
        if let origin = item.origin { SourceCard(origin: origin) }
        if !item.subtasks.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("Subtasks · \(item.completedSubtaskCount) of \(item.subtasks.count)").font(.headline)
                ForEach(item.subtasks) { child in
                    Button { store.toggleSubtask(child, in: item) } label: {
                        Label(child.title, systemImage: child.isCompleted ? "checkmark.circle.fill" : "circle")
                            .strikethrough(child.isCompleted)
                    }
                    .buttonStyle(.plain).disabled(readOnly || !item.isOpen)
                }
            }
        }
        if !readOnly {
            Text("Captured \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([DesktopAction.edit, .complete, .restore, .pin, .file, .schedule, .snooze, .later, .inbox, .trash]) { action in
                if desktop.available(action) {
                    Button { desktop.run(action) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.symbol).frame(width: 18)
                            Text(desktop.title(action)).fontWeight(.medium)
                            Spacer()
                            if let label = shortcuts.label(.task(action)) { KeyHint(label) }
                        }
                        .frame(minHeight: 34).padding(.horizontal, 10)
                        .contentShape(.rect)
                    }
                    .buttonStyle(InspectorButtonStyle(destructive: action == .trash))
                    .help(shortcuts.title(.task(action), desktop.title(action)))
                }
            }
        }
        .padding(5)
        .background(AppTheme.controlBackground, in: AppTheme.card)
    }

    private var gettingStarted: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "tray.and.arrow.down.fill").font(.title2)
                .frame(width: 46, height: 46)
                .foregroundStyle(.black)
                .background(ReminderColor.pastelBlue.background, in: AppTheme.card)
            Text("Capture from anywhere").font(.system(.title2, design: .rounded, weight: .bold))
            Text("Select a few words in another app. Add your next action and return to what you were doing.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            ForEach([CaptureCommand.contextual, .blank, .recent]) { command in
                HStack {
                    Text(command.name)
                    Spacer()
                    KeyHint(shortcuts.problems[command] == nil ? (shortcuts.label(command) ?? "Off") : "Unavailable")
                }
            }
            Text("Open last capture works for six seconds after saving.").font(.caption).foregroundStyle(.secondary)
            if !SelectionReader.isTrusted {
                Divider()
                Text("Accessibility lets Do It Done read a selection when you ask. Blank capture always skips it.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Allow selection capture…", systemImage: "hand.raised") { SelectionReader.requestPermission() }
                    .taskGlass()
            }
            Button { desktop.run(.keys) } label: { Label("Customize shortcuts", systemImage: "keyboard") }.buttonStyle(.plain)
        }
    }
}

private struct InspectorButtonStyle: ButtonStyle {
    let destructive: Bool
    func makeBody(configuration: Configuration) -> some View {
        InspectorButtonLabel(configuration: configuration, destructive: destructive)
    }
    private struct InspectorButtonLabel: View {
        let configuration: ButtonStyleConfiguration
        let destructive: Bool
        @State private var hovered = false
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            configuration.label
                .foregroundStyle(destructive ? AppTheme.destructiveInk(scheme) : Color.primary)
                .background(Color.primary.opacity(configuration.isPressed ? 0.13 : (hovered ? 0.07 : 0)),
                            in: .rect(cornerRadius: 8))
                .onHover { hovered = $0 }
        }
    }
}
