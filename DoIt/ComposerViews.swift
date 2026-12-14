import SwiftUI

enum ComposerEditor: Identifiable, Hashable {
    case deadline
    case repeatRule
    case customize
    case urgent
    case preReminders
    case followUps
    case snooze
    case subtasks

    var id: String {
        switch self {
        case .deadline: return "deadline"
        case .repeatRule: return "repeat"
        case .customize: return "customize"
        case .urgent: return "urgent"
        case .preReminders: return "pre"
        case .followUps: return "follow"
        case .snooze: return "snooze"
        case .subtasks: return "subtasks"
        }
    }
}

struct AddReminderSheet: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ReminderDraft()
    @State private var editor: ComposerEditor?
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        TextField("New Reminder", text: $draft.title, axis: .vertical)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1...3)
                            .focused($isTitleFocused)

                        TextField("Notes", text: $draft.notes, axis: .vertical)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(2...6)

                        quickChips
                        actionChips
                    }
                    .padding(20)
                }

                if draft.subtasks.isEmpty == false || draft.followUps.isEmpty == false || draft.isPinned {
                    summaryBar
                }
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create") {
                        create()
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.primaryActionForeground)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(draft.canCreate ? AppTheme.primaryActionBackground : AppTheme.mutedControlBackground, in: Capsule())
                    .disabled(!draft.canCreate)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { isTitleFocused = true }
        .sheet(item: $editor) { editor in
            editorView(editor)
        }
    }

    private var quickChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Pill(title: "Keep open", systemImage: draft.keepOpen ? "checkmark.circle.fill" : "circle", isSelected: draft.keepOpen) {
                    draft.keepOpen.toggle()
                }
                Pill(title: store.lists.first(where: { $0.id == draft.listID })?.name ?? "No List", systemImage: "tray.full") {
                    draft.listID = nextListID(after: draft.listID)
                }
                Pill(title: DateText.dueLine(for: draft.dueAt, use24HourClock: store.settings.use24HourClock), systemImage: "calendar") {
                    editor = .deadline
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var actionChips: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ComposerActionChip(title: "Deadline", systemImage: "target") {
                    editor = .deadline
                }
                ComposerActionChip(
                    title: draft.repeatRule.isRepeating ? draft.repeatRule.displayTitle : "Repeat",
                    systemImage: "repeat",
                    isSelected: draft.repeatRule.isRepeating
                ) {
                    editor = .repeatRule
                }
            }

            HStack(spacing: 8) {
                ComposerActionChip(title: "Customize", systemImage: "slider.horizontal.3") {
                    editor = .customize
                }
                ComposerActionChip(title: "Urgent", systemImage: "alarm.fill", isSelected: draft.isUrgent) {
                    draft.isUrgent.toggle()
                }
                Menu {
                    Button("Pre-reminders", systemImage: "bell.badge") { editor = .preReminders }
                    Button("Follow-ups", systemImage: "bell.and.waves.left.and.right") { editor = .followUps }
                    Button("Snooze", systemImage: "clock.badge") { editor = .snooze }
                    Button("Subtasks", systemImage: "list.bullet") { editor = .subtasks }
                    Button("Background colour", systemImage: "paintpalette") { editor = .customize }
                    Button(draft.isUrgent ? "Turn off urgent" : "Mark urgent", systemImage: "alarm.fill") { draft.isUrgent.toggle() }
                    Button(draft.isPinned ? "Unpin" : "Pinned", systemImage: "pin") { draft.isPinned.toggle() }
                    Button("Edit Task Actions", systemImage: "slider.horizontal.3") { editor = .customize }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 36)
                        .background(AppTheme.controlBackground, in: Capsule())
                }
            }
        }
    }

    private var summaryBar: some View {
        HStack(spacing: 10) {
            if draft.isPinned {
                Label("Pinned", systemImage: "pin.fill")
            }
            if !draft.preReminders.isEmpty {
                Label("\(draft.preReminders.count) pre", systemImage: "bell.badge")
            }
            if !draft.subtasks.isEmpty {
                Label("\(draft.subtasks.count) subtasks", systemImage: "list.bullet")
            }
            if !draft.followUps.isEmpty {
                Label(draft.followUps.map { DurationFormatter.shortOffset(seconds: $0.offsetSeconds) }.joined(separator: " + "), systemImage: "bell")
            }
            Spacer()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(AppTheme.cardBackground)
    }

    private func create() {
        guard store.create(draft) else { return }
        if draft.keepOpen {
            let keepList = draft.listID
            let keepOpen = draft.keepOpen
            draft = ReminderDraft(listID: keepList, keepOpen: keepOpen)
            isTitleFocused = true
        } else {
            dismiss()
        }
    }

    private func nextListID(after current: UUID?) -> UUID? {
        guard !store.lists.isEmpty else { return nil }
        guard let current, let index = store.lists.firstIndex(where: { $0.id == current }) else {
            return store.lists.first?.id
        }
        let next = store.lists.index(after: index)
        return next < store.lists.endIndex ? store.lists[next].id : nil
    }

    @ViewBuilder
    private func editorView(_ editor: ComposerEditor) -> some View {
        switch editor {
        case .deadline:
            DeadlineEditor(dueAt: $draft.dueAt)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .repeatRule:
            RepeatEditor(repeatRule: $draft.repeatRule)
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .customize:
            CustomizeDraftEditor(draft: $draft)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .urgent:
            UrgentEditor(isUrgent: $draft.isUrgent)
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .preReminders:
            PreRemindersEditor(preReminders: $draft.preReminders, dueAt: draft.dueAt)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .followUps:
            FollowUpsEditor(followUps: $draft.followUps)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .snooze:
            SnoozeEditor(snooze: $draft.snoozeDefault)
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .subtasks:
            SubtasksEditor(subtasks: $draft.subtasks)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        }
    }
}

struct ComposerActionChip: View {
    var title: String
    var systemImage: String
    var isSelected = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .foregroundStyle(isSelected ? AppTheme.primaryActionForeground : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .padding(.horizontal, 10)
            .background(isSelected ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct DeadlineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var dueAt: Date?
    @State private var date = Date().addingTimeInterval(5 * 60)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: "Deadline") {
                        DatePicker("Due time", selection: $date, displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.graphical)
                            .tint(.primary)
                            .padding(14)
                            .frame(maxWidth: .infinity)
                    }

                    HStack(spacing: 12) {
                        Button("No deadline") {
                            dueAt = nil
                            dismiss()
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(AppTheme.controlBackground, in: Capsule())

                        Button("Use time") {
                            dueAt = date
                            dismiss()
                        }
                        .foregroundStyle(AppTheme.primaryActionForeground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(AppTheme.primaryActionBackground, in: Capsule())
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Deadline").font(.headline) }
            }
            .onAppear { date = dueAt ?? date }
        }
        .presentationBackground(AppTheme.screenBackground)
    }
}

struct RepeatEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var repeatRule: RepeatRule
    @State private var selectedKind: RepeatKind = .none
    @State private var interval = 1
    @State private var customUnit: RepeatIntervalUnit = .days
    @State private var selectedWeekdays: Set<Int> = Set(1...7)

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SectionPanel(title: "Repeat") {
                            ForEach([RepeatKind.none, .daily, .weekly, .monthly, .yearly, .custom]) { kind in
                                Button {
                                    select(kind)
                                } label: {
                                    HStack {
                                        Text(title(for: kind))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: selectedKind == kind ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(.primary)
                                    }
                                    .padding(14)
                                }
                                .buttonStyle(.plain)
                                if kind != .custom { Divider().padding(.leading, 14) }
                            }
                        }

                        if showsWeekdayTokens {
                            SectionPanel(title: "Days") {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), alignment: .leading, spacing: 8) {
                                    ForEach(Self.weekdayTokens, id: \.value) { day in
                                        Button {
                                            toggleWeekday(day.value)
                                        } label: {
                                            Text(day.title)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(selectedWeekdays.contains(day.value) ? AppTheme.primaryActionForeground : .primary)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 34)
                                                .background(selectedWeekdays.contains(day.value) ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(14)
                            }
                        }

                        if selectedKind == .custom {
                            SectionPanel(title: "Custom interval") {
                                HStack(spacing: 12) {
                                    Text("Every")
                                        .font(.headline)
                                    Stepper(value: $interval, in: 1...99) {
                                        HStack(spacing: 8) {
                                            Text("\(interval)")
                                                .font(.headline)
                                                .monospacedDigit()
                                                .frame(minWidth: 24)
                                            Menu {
                                                ForEach(RepeatIntervalUnit.allCases) { unit in
                                                    Button(unit.title(for: interval)) {
                                                        customUnit = unit
                                                    }
                                                }
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Text(customUnit.title(for: interval))
                                                    Image(systemName: "chevron.up.chevron.down")
                                                        .font(.caption2.weight(.bold))
                                                }
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(14)

                                DividerLine()

                                Picker("Unit", selection: $customUnit) {
                                    Text("Hours").tag(RepeatIntervalUnit.hours)
                                    Text("Days").tag(RepeatIntervalUnit.days)
                                    Text("Weeks").tag(RepeatIntervalUnit.weeks)
                                }
                                .pickerStyle(.segmented)
                                .padding(14)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 92)
                    .padding(.bottom, 116)
                }

                Button("Done") {
                    repeatRule = ruleForSelection()
                    dismiss()
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AppTheme.primaryActionForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(AppTheme.primaryActionBackground, in: Capsule())
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Repeat").font(.headline) }
            }
            .onAppear {
                selectedKind = repeatRule.kind
                interval = repeatRule.interval
                customUnit = repeatRule.customUnit
                selectedWeekdays = repeatRule.weekdays.isEmpty ? Set(1...7) : Set(repeatRule.weekdays)
            }
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private var showsWeekdayTokens: Bool {
        selectedKind == .daily || selectedKind == .weekly
    }

    private static let weekdayTokens: [(title: String, value: Int)] = [
        ("Sun", 1),
        ("Mon", 2),
        ("Tue", 3),
        ("Wed", 4),
        ("Thu", 5),
        ("Fri", 6),
        ("Sat", 7)
    ]

    private func select(_ kind: RepeatKind) {
        selectedKind = kind
        if kind == .daily {
            selectedWeekdays = Set(1...7)
        } else if kind == .weekly, selectedWeekdays.isEmpty {
            selectedWeekdays = Set(1...7)
        }
    }

    private func toggleWeekday(_ weekday: Int) {
        if selectedWeekdays.contains(weekday) {
            guard selectedWeekdays.count > 1 else { return }
            selectedWeekdays.remove(weekday)
        } else {
            selectedWeekdays.insert(weekday)
        }
    }

    private func ruleForSelection() -> RepeatRule {
        if selectedKind == .daily {
            let weekdays = Array(selectedWeekdays).sorted()
            if weekdays.count == 7 {
                return .daily
            }
            return RepeatRule(kind: .weekly, interval: 1, weekdays: weekdays)
        }
        if selectedKind == .weekly, !selectedWeekdays.isEmpty, selectedWeekdays.count < 7 {
            return RepeatRule(kind: .weekly, interval: 1, weekdays: Array(selectedWeekdays).sorted())
        }
        return RepeatRule(kind: selectedKind, interval: interval, customUnit: customUnit)
    }

    private func title(for kind: RepeatKind) -> String {
        switch kind {
        case .none: return "No repeat"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        case .yearly: return "Yearly"
        case .custom: return "Custom"
        }
    }
}

struct CustomizeDraftEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: ReminderDraft
    @State private var editor: ComposerEditor?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: "Alerts") {
                        navRow(title: "Pre-reminders", subtitle: preReminderSummary, systemImage: "bell.badge") {
                            editor = .preReminders
                        }
                        DividerLine()
                        navRow(title: "Follow-ups", subtitle: followUpSummary, systemImage: "bell.and.waves.left.and.right") {
                            editor = .followUps
                        }
                        DividerLine()
                        navRow(title: "Snooze", subtitle: draft.snoozeDefault.displayTitle, systemImage: "clock.badge") {
                            editor = .snooze
                        }
                    }

                    SectionPanel(title: "Subtasks") {
                        Button {
                            editor = .subtasks
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "list.bullet")
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(draft.subtasks.isEmpty ? "None" : "\(draft.subtasks.count) subtasks")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Add tasks for this reminder")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !draft.subtasks.isEmpty {
                            Divider()
                            ForEach(draft.subtasks.prefix(5)) { subtask in
                                HStack {
                                    Image(systemName: "circle")
                                        .font(.caption)
                                    Text(subtask.title)
                                        .font(.caption)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                        }
                    }

                    SectionPanel(title: "Background colour") {
                        ColorSwatchGrid(selection: $draft.color)
                            .padding(14)
                    }

                    SectionPanel(title: "Behavior") {
                        SettingsRow(title: "Urgent", subtitle: urgentSubtitle, systemImage: "alarm.fill") {
                            Toggle("", isOn: $draft.isUrgent)
                                .labelsHidden()
                                .appSwitchTint()
                        }
                        DividerLine()
                        Toggle(isOn: $draft.isPinned) {
                            Text("Pinned")
                                .font(.subheadline.weight(.semibold))
                        }
                        .appSwitchTint()
                        .padding(14)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Customize").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .sheet(item: $editor) { editor in
            nestedEditorView(editor)
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private var preReminderSummary: String {
        if draft.preReminders.isEmpty { return "Off" }
        return draft.preReminders
            .sorted { $0.offsetSeconds < $1.offsetSeconds }
            .map { "\(DurationFormatter.shortOffset(seconds: $0.offsetSeconds)) before" }
            .joined(separator: " + ")
    }

    private var followUpSummary: String {
        if draft.followUps.isEmpty { return "Off" }
        return draft.followUps
            .sorted { $0.offsetSeconds < $1.offsetSeconds }
            .map { DurationFormatter.shortOffset(seconds: $0.offsetSeconds) }
            .joined(separator: " + ")
    }

    private var urgentSubtitle: String {
        draft.isUrgent ? "Alarm-style delivery requested" : "Off"
    }

    @ViewBuilder
    private func nestedEditorView(_ editor: ComposerEditor) -> some View {
        switch editor {
        case .preReminders:
            PreRemindersEditor(preReminders: $draft.preReminders, dueAt: draft.dueAt)
                .presentationDetents([.large])
        case .followUps:
            FollowUpsEditor(followUps: $draft.followUps)
                .presentationDetents([.large])
        case .snooze:
            SnoozeEditor(snooze: $draft.snoozeDefault)
                .presentationDetents([.medium])
        case .subtasks:
            SubtasksEditor(subtasks: $draft.subtasks)
                .presentationDetents([.large])
        case .deadline, .repeatRule, .customize:
            EmptyView()
        case .urgent:
            EmptyView()
        }
    }

    private func navRow(title: String, subtitle: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .frame(width: 24)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct UrgentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var isUrgent: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                SectionPanel(title: "Urgent") {
                    Toggle(isOn: $isUrgent) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Urgent alarm")
                                .font(.title3.weight(.bold))
                            Text("Use this only when the reminder needs to break through like an alarm instead of a standard notification.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .appSwitchTint()
                    .padding(14)
                }

                SectionPanel(title: "Delivery behavior") {
                    SettingsRow(title: "Standard", subtitle: "Uses normal notification timing and respects quieter notification behavior.", systemImage: "bell") {
                        Image(systemName: isUrgent ? "circle" : "checkmark.circle.fill")
                            .foregroundStyle(.primary)
                    }
                    DividerLine()
                    SettingsRow(title: "Urgent", subtitle: "Requests alarm-style delivery. Apple alarm permission is required on the device.", systemImage: "alarm.fill") {
                        Image(systemName: isUrgent ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(.primary)
                    }
                }

                Spacer()
            }
            .padding(20)
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Urgent").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .presentationBackground(AppTheme.screenBackground)
    }
}

struct PreRemindersEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var preReminders: [AlertStage]
    var dueAt: Date?
    @State private var editingRoute: AlertEditorRoute?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: "Pre-reminders") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(summaryTitle)
                                .font(.title3.weight(.bold))
                            Text(preReminders.isEmpty ? "Final alert only." : "Add reminders before the final due-time alert.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                    }

                    if dueAt == nil {
                        Label("Set a deadline before using pre-reminders.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                    }

                    SectionPanel(title: "Alerts") {
                        HStack {
                            Image(systemName: "clock.fill")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Final alert")
                                    .font(.subheadline.weight(.semibold))
                                Text("At the due time. Always included.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)

                        DividerLine()

                        ForEach(sortedStages) { stage in
                            HStack(spacing: 12) {
                                Image(systemName: stage.delivery == .alarm ? "alarm.fill" : "bell")
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Pre-reminder")
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(DurationFormatter.shortOffset(seconds: stage.offsetSeconds)) before due time")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Edit") {
                                    editingRoute = AlertEditorRoute(id: stage.id)
                                }
                                .font(.caption.weight(.semibold))
                                Button(role: .destructive) {
                                    preReminders.removeAll { $0.id == stage.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(14)
                            if stage.id != sortedStages.last?.id {
                                DividerLine()
                            }
                        }

                        Button {
                            addAndEdit(minutes: preReminders.isEmpty ? 15 : 30)
                        } label: {
                            Label("Add pre-reminder", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                        }
                        .foregroundStyle(.primary)
                        .disabled(dueAt == nil)
                        .opacity(dueAt == nil ? 0.45 : 1)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Pre-reminders").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .sheet(item: $editingRoute) { route in
            AlertTimingEditor(
                title: "Edit Pre-reminder",
                kindTitle: "Pre-reminder",
                guidance: "Pick exactly when this pre-reminder should appear before the final due time.",
                stage: binding(for: route.id),
                quickMinutes: [5, 10, 15, 30, 60, 120],
                allowsDelivery: true
            )
            .presentationDetents([.large])
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private var sortedStages: [AlertStage] {
        preReminders.sorted { $0.offsetSeconds < $1.offsetSeconds }
    }

    private var summaryTitle: String {
        guard !preReminders.isEmpty else { return "Off" }
        return sortedStages
            .map { "\(DurationFormatter.shortOffset(seconds: $0.offsetSeconds)) before" }
            .joined(separator: " + ")
    }

    private func addAndEdit(minutes: Int) {
        guard dueAt != nil else { return }
        let seconds = minutes * 60
        let stage = AlertStage(kind: .preReminder, offsetSeconds: seconds, delivery: .notification, isEnabled: true)
        preReminders.append(stage)
        preReminders.sort { $0.offsetSeconds < $1.offsetSeconds }
        editingRoute = AlertEditorRoute(id: stage.id)
    }

    private func binding(for id: UUID) -> Binding<AlertStage> {
        Binding {
            preReminders.first(where: { $0.id == id }) ?? AlertStage(kind: .preReminder, offsetSeconds: 15 * 60, delivery: .notification, isEnabled: true)
        } set: { updated in
            guard let index = preReminders.firstIndex(where: { $0.id == id }) else { return }
            preReminders[index] = updated
            preReminders.sort { $0.offsetSeconds < $1.offsetSeconds }
        }
    }
}

struct FollowUpsEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var followUps: [AlertStage]
    @State private var editingRoute: AlertEditorRoute?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: "Overdue follow-ups") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(followUps.isEmpty ? "Off" : followUps.map { DurationFormatter.shortOffset(seconds: $0.offsetSeconds) }.joined(separator: " + "))
                                .font(.title3.weight(.bold))
                            Text("Follow up after the due time until the reminder is handled.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Pill(title: "Off", isSelected: followUps.isEmpty) {
                                    followUps.removeAll()
                                }
                                Pill(title: "On", isSelected: !followUps.isEmpty) {
                                    if followUps.isEmpty { addFollowUp(minutes: 15) }
                                }
                            }
                        }
                        .padding(14)
                    }

                    SectionPanel(title: "Follow-ups") {
                        ForEach(sortedStages) { stage in
                            HStack(spacing: 12) {
                                Image(systemName: stage.delivery == .alarm ? "alarm.fill" : "bell.and.waves.left.and.right")
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Follow-up")
                                        .font(.subheadline.weight(.semibold))
                                    Text("After \(DurationFormatter.shortOffset(seconds: stage.offsetSeconds))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Edit") {
                                    editingRoute = AlertEditorRoute(id: stage.id)
                                }
                                .font(.caption.weight(.semibold))
                                Button(role: .destructive) {
                                    followUps.removeAll { $0.id == stage.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(14)
                            if stage.id != sortedStages.last?.id {
                                DividerLine()
                            }
                        }

                        Button {
                            addFollowUp(minutes: followUps.isEmpty ? 15 : 75)
                        } label: {
                            Label("Add another follow-up", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                        }
                        .foregroundStyle(.primary)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Follow-ups").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .sheet(item: $editingRoute) { route in
            AlertTimingEditor(
                title: "Edit Follow-up",
                kindTitle: "Follow-up",
                guidance: "Pick exactly when this overdue follow-up should appear.",
                stage: binding(for: route.id),
                quickMinutes: [15, 30, 60, 120, 180, 360, 720],
                allowsDelivery: true
            )
            .presentationDetents([.large])
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private var sortedStages: [AlertStage] {
        followUps.sorted { $0.offsetSeconds < $1.offsetSeconds }
    }

    private func addFollowUp(minutes: Int) {
        let seconds = minutes * 60
        let stage = AlertStage(kind: .followUp, offsetSeconds: seconds, delivery: .notification, isEnabled: true)
        followUps.append(stage)
        followUps.sort { $0.offsetSeconds < $1.offsetSeconds }
        editingRoute = AlertEditorRoute(id: stage.id)
    }

    private func binding(for id: UUID) -> Binding<AlertStage> {
        Binding {
            followUps.first(where: { $0.id == id }) ?? AlertStage(kind: .followUp, offsetSeconds: 15 * 60, delivery: .notification, isEnabled: true)
        } set: { updated in
            guard let index = followUps.firstIndex(where: { $0.id == id }) else { return }
            followUps[index] = updated
            followUps.sort { $0.offsetSeconds < $1.offsetSeconds }
        }
    }
}

struct AlertEditorRoute: Identifiable {
    var id: UUID
}

struct AlertTimingEditor: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var kindTitle: String
    var guidance: String
    @Binding var stage: AlertStage
    var quickMinutes: [Int]
    var allowsDelivery: Bool

    @State private var days = 0
    @State private var hours = 0
    @State private var minutes = 15

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: nil) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(DurationFormatter.shortOffset(seconds: stage.offsetSeconds))
                                .font(.title3.weight(.bold))
                            Text(guidance)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                    }

                    if allowsDelivery {
                        SectionPanel(title: "Delivery") {
                            Picker("Delivery", selection: $stage.delivery) {
                                Text("Notification").tag(DeliveryMode.notification)
                                Text("Alarm").tag(DeliveryMode.alarm)
                            }
                            .pickerStyle(.segmented)
                            .padding(14)

                            Text("Alarm stages can break through Focus and mute. Standard notification stages stay quieter.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 14)
                        }
                    }

                    SectionPanel(title: "Quick picks") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(quickMinutes, id: \.self) { option in
                                    Button(shortMinutes(option)) {
                                        stage.offsetSeconds = option * 60
                                        syncComponentsFromStage()
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(stage.offsetSeconds == option * 60 ? AppTheme.primaryActionForeground : .primary)
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .background(stage.offsetSeconds == option * 60 ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Capsule())
                                }
                            }
                            .padding(14)
                        }
                    }

                    SectionPanel(title: "Custom time") {
                        HStack(spacing: 0) {
                            timePicker(title: "Days", value: $days, range: 0...14)
                            timePicker(title: "Hours", value: $hours, range: 0...23)
                            timePicker(title: "Minutes", value: $minutes, range: 0...59)
                        }
                        .frame(height: 150)
                        .onChange(of: days) { _, _ in updateStageFromComponents() }
                        .onChange(of: hours) { _, _ in updateStageFromComponents() }
                        .onChange(of: minutes) { _, _ in updateStageFromComponents() }
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text(title).font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .onAppear {
                syncComponentsFromStage()
            }
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private func timePicker(title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(height: 22)
            Picker(title, selection: value) {
                ForEach(Array(range), id: \.self) { number in
                    Text("\(number)").tag(number)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .clipped()
        }
    }

    private func syncComponentsFromStage() {
        let totalMinutes = max(stage.offsetSeconds / 60, 1)
        days = totalMinutes / 1_440
        hours = (totalMinutes % 1_440) / 60
        minutes = totalMinutes % 60
        if days == 0, hours == 0, minutes == 0 {
            minutes = 1
        }
    }

    private func updateStageFromComponents() {
        let totalMinutes = max((days * 1_440) + (hours * 60) + minutes, 1)
        stage.offsetSeconds = totalMinutes * 60
    }

    private func shortMinutes(_ value: Int) -> String {
        value >= 60 ? "\(value / 60)h" : "\(value)m"
    }
}

private enum SnoozeSelectionMode {
    case off
    case oneHour
    case oneDay
    case oneWeek
    case custom
}

struct SnoozeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var snooze: SnoozeDefault
    @State private var selectedMode: SnoozeSelectionMode = .off

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                SectionPanel(title: "Snooze") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(snooze.displayTitle)
                            .font(.title3.weight(.bold))
                        Text("Default delay when snoozed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                }

                SectionPanel(title: "Delay") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Pill(title: "Off", isSelected: selectedMode == .off) {
                                snooze.isEnabled = false
                                selectedMode = .off
                            }
                            Pill(title: "1 hour", isSelected: selectedMode == .oneHour) {
                                snooze = SnoozeDefault(value: 1, unit: .hours)
                                selectedMode = .oneHour
                            }
                            Pill(title: "1 day", isSelected: selectedMode == .oneDay) {
                                snooze = .oneDay
                                selectedMode = .oneDay
                            }
                            Pill(title: "1 week", isSelected: selectedMode == .oneWeek) {
                                snooze = SnoozeDefault(value: 1, unit: .weeks)
                                selectedMode = .oneWeek
                            }
                            Pill(title: "Custom", isSelected: selectedMode == .custom) {
                                selectCustom()
                            }
                        }
                        .padding(14)
                    }

                    DividerLine()

                    Picker("Unit", selection: snoozeUnitBinding) {
                        Text("Hours").tag(SnoozeUnit.hours)
                        Text("Days").tag(SnoozeUnit.days)
                        Text("Weeks").tag(SnoozeUnit.weeks)
                    }
                    .pickerStyle(.segmented)
                    .padding(14)
                    .disabled(selectedMode != .custom)

                    HStack(spacing: 12) {
                        Text("Snooze for")
                            .font(.headline)
                        Stepper(value: snoozeValueBinding, in: 1...30) {
                            HStack(spacing: 8) {
                                Text("\(snooze.value)")
                                    .font(.headline)
                                    .monospacedDigit()
                                Text(snooze.unit.title(for: snooze.value))
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .disabled(selectedMode != .custom)
                    .opacity(selectedMode == .custom ? 1 : 0.55)
                }

                Spacer()
            }
            .padding(20)
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Snooze").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .onAppear(perform: syncSelectedMode)
        }
        .presentationBackground(AppTheme.screenBackground)
    }

    private var snoozeUnitBinding: Binding<SnoozeUnit> {
        Binding {
            snooze.unit
        } set: { newValue in
            snooze.unit = newValue
            selectCustom()
        }
    }

    private var snoozeValueBinding: Binding<Int> {
        Binding {
            snooze.value
        } set: { newValue in
            snooze.value = newValue
            selectCustom()
        }
    }

    private func selectCustom() {
        selectedMode = .custom
        snooze.isEnabled = true
        if snooze.value < 1 {
            snooze.value = 1
        }
    }

    private func syncSelectedMode() {
        if !snooze.isEnabled {
            selectedMode = .off
        } else if snooze.value == 1, snooze.unit == .hours {
            selectedMode = .oneHour
        } else if snooze.value == 1, snooze.unit == .days {
            selectedMode = .oneDay
        } else if snooze.value == 1, snooze.unit == .weeks {
            selectedMode = .oneWeek
        } else {
            selectedMode = .custom
        }
    }
}

struct SubtasksEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var subtasks: [Subtask]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach($subtasks) { $subtask in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Step \(displayIndex(for: subtask))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(role: .destructive) {
                                    subtasks.removeAll { $0.id == subtask.id }
                                    renumber()
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red)
                                }
                            }
                            TextField("Title", text: $subtask.title)
                                .font(.headline)
                            TextField("Description (optional)", text: $subtask.detail, axis: .vertical)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                    }

                    Button {
                        subtasks.append(Subtask(title: "", sortPosition: subtasks.count))
                    } label: {
                        Label("Add another subtask", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppTheme.cardBackground, in: Capsule())
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Subtasks").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        subtasks.removeAll { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        renumber()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if subtasks.isEmpty {
                    subtasks.append(Subtask(title: "", sortPosition: 0))
                }
            }
        }
    }

    private func displayIndex(for subtask: Subtask) -> Int {
        (subtasks.firstIndex(where: { $0.id == subtask.id }) ?? 0) + 1
    }

    private func renumber() {
        for index in subtasks.indices {
            subtasks[index].sortPosition = index
        }
    }
}

struct ReminderDetailSheet: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    var reminderID: UUID

    @State private var reminder: Reminder?
    @State private var editor: ComposerEditor?
    @State private var isDetailsExpanded = false

    var body: some View {
        NavigationStack {
            Group {
                if let reminder {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            TextField("Title", text: binding(\.title, default: reminder.title))
                                .font(.title2.weight(.bold))
                                .disabled(!reminder.isOpen)
                                .padding(14)
                                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))

                            TextField("Notes", text: binding(\.notes, default: reminder.notes), axis: .vertical)
                                .lineLimit(2...8)
                                .disabled(!reminder.isOpen)
                                .padding(14)
                                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))

                            if let source = reminder.origin {
                                SourceCard(origin: source, onRemove: reminder.isOpen ? { self.reminder?.origin = nil } : nil)
                            }
                            if let message = store.saveError {
                                Text(message).foregroundStyle(.red).font(.footnote)
                            }
                            if reminder.isOpen {
                                SectionPanel {
                                    Picker("List", selection: bindingValue(\.listID, default: reminder.listID)) {
                                        Text("No list").tag(UUID?.none)
                                        ForEach(store.lists) { list in Text(list.name).tag(Optional(list.id)) }
                                    }
                                    .pickerStyle(.menu)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                }
                            }
                            if !reminder.subtasks.isEmpty {
                                SectionPanel(title: "Subtasks") {
                                    ForEach(reminder.subtasks) { subtask in
                                        Button {
                                            if store.update(reminder, applying: .child(subtask.id)) {
                                                reload()
                                                if self.reminder?.isOpen == false { dismiss() }
                                            }
                                        } label: {
                                            HStack {
                                                Image(systemName: subtask.isCompleted ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(subtask.isCompleted ? .green : .secondary)
                                                Text(subtask.title)
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                            }
                                            .padding(14)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!reminder.isOpen)
                                        if subtask.id != reminder.subtasks.last?.id {
                                            Divider().padding(.leading, 42)
                                        }
                                    }
                                }
                            }

                            if reminder.isOpen {
                                detailAccordion(reminder)
                                actionButtons(reminder)
                            } else {
                                Button(reminder.isComplete ? "Reopen" : "Restore from Trash") {
                                    if store.restore(reminder) { dismiss() }
                                }.taskGlass(prominent: true)
                            }
                        }
                        .padding(20)
                    }
                    .background(AppTheme.screenBackground)
                } else {
                    ContentUnavailableView("Reminder not found", systemImage: "exclamationmark.triangle")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Reminder").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if let reminder, store.update(reminder) { dismiss() }
                    }
                    .disabled(reminder?.title.trimmed.isEmpty != false || reminder?.isOpen != true)
                }
            }
        }
        .onAppear {
            isDetailsExpanded = false
            reload()
        }
        .sheet(item: $editor) { editor in
            if let reminder {
                detailEditor(editor, reminder: reminder)
            }
        }
    }

    private func reload() {
        reminder = store.reminders.first(where: { $0.id == reminderID })
    }

    private func binding(_ keyPath: WritableKeyPath<Reminder, String>, default fallback: String) -> Binding<String> {
        Binding {
            reminder?[keyPath: keyPath] ?? fallback
        } set: { newValue in
            reminder?[keyPath: keyPath] = newValue
        }
    }

    private func bindingValue<Value>(_ keyPath: WritableKeyPath<Reminder, Value>, default fallback: Value) -> Binding<Value> {
        Binding {
            reminder?[keyPath: keyPath] ?? fallback
        } set: { newValue in
            reminder?[keyPath: keyPath] = newValue
        }
    }

    private func detailAccordion(_ reminder: Reminder) -> some View {
        SectionPanel(title: "Details") {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    isDetailsExpanded.toggle()
                }
            } label: {
                SettingsRow(title: "Reminder settings", subtitle: detailSummaryLine(for: reminder), systemImage: "slider.horizontal.3") {
                    Image(systemName: isDetailsExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            if isDetailsExpanded {
                DividerLine()
                detailRows(reminder)
            }
        }
    }

    @ViewBuilder
    private func detailRows(_ reminder: Reminder) -> some View {
        Group {
            Button {
                editor = .deadline
            } label: {
                SettingsRow(title: DateText.dueLine(for: reminder.effectiveDueAt, use24HourClock: store.settings.use24HourClock), subtitle: "Deadline", systemImage: "calendar") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                editor = .repeatRule
            } label: {
                SettingsRow(title: reminder.repeatRule.displayTitle, subtitle: "Repeat", systemImage: "repeat") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                editor = .preReminders
            } label: {
                SettingsRow(title: preReminderSummary(for: reminder), subtitle: "Pre-reminders", systemImage: "bell.badge") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                editor = .followUps
            } label: {
                SettingsRow(title: reminder.alertSummary, subtitle: "Follow-ups", systemImage: "bell.and.waves.left.and.right") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                editor = .snooze
            } label: {
                SettingsRow(title: reminder.snoozeDefault.displayTitle, subtitle: "Snooze", systemImage: "clock.badge") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                editor = .subtasks
            } label: {
                SettingsRow(title: reminder.subtasks.isEmpty ? "None" : "\(reminder.subtasks.count) subtasks", subtitle: "Subtasks", systemImage: "list.bullet") {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Toggle(isOn: bindingBool(\.isUrgent)) {
                Label("Urgent alarm", systemImage: "alarm.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
            DividerLine()
            Toggle(isOn: bindingBool(\.isPinned)) {
                Label("Pinned", systemImage: "pin.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
        }
    }

    private func detailSummaryLine(for reminder: Reminder) -> String {
        var parts: [String] = []
        parts.append(DateText.dueLine(for: reminder.effectiveDueAt, use24HourClock: store.settings.use24HourClock))
        if reminder.repeatRule.isRepeating {
            parts.append(reminder.repeatRule.displayTitle)
        }
        let alertCount = reminder.preReminders.count + reminder.followUps.count
        if alertCount > 0 {
            parts.append("\(alertCount) \(alertCount == 1 ? "alert" : "alerts")")
        }
        if reminder.isUrgent {
            parts.append("Urgent")
        }
        return parts.prefix(3).joined(separator: " · ")
    }

    private func bindingBool(_ keyPath: WritableKeyPath<Reminder, Bool>) -> Binding<Bool> {
        Binding {
            reminder?[keyPath: keyPath] ?? false
        } set: { newValue in
            reminder?[keyPath: keyPath] = newValue
        }
    }

    private func actionButtons(_ reminder: Reminder) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button(reminder.effectiveDueAt != nil ? "Snooze" : (reminder.reviewState == .later ? "To Inbox" : "Later")) {
                    let decision: TaskDecision = reminder.effectiveDueAt != nil
                        ? .snooze(reminder.snoozeDefault.seconds)
                        : (reminder.reviewState == .later ? .inbox : .later)
                    if store.update(reminder, applying: decision) { dismiss() }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(AppTheme.controlBackground, in: Capsule())

                Button("Complete") {
                    if store.update(reminder, applying: .complete) { dismiss() }
                }
                .foregroundStyle(AppTheme.primaryActionForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(AppTheme.primaryActionBackground, in: Capsule())
            }
            .font(.subheadline.weight(.bold))

            Button(role: .destructive) {
                if store.update(reminder, applying: .trash) { dismiss() }
            } label: {
                Text("Move to Trash")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
            }
        }
    }

    @ViewBuilder
    private func detailEditor(_ editor: ComposerEditor, reminder: Reminder) -> some View {
        switch editor {
        case .deadline:
            DeadlineEditor(dueAt: bindingValue(\.dueAt, default: reminder.dueAt))
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .repeatRule:
            RepeatEditor(repeatRule: bindingValue(\.repeatRule, default: reminder.repeatRule))
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .preReminders:
            PreRemindersEditor(preReminders: bindingValue(\.preReminders, default: reminder.preReminders), dueAt: reminder.dueAt)
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .followUps:
            FollowUpsEditor(followUps: bindingValue(\.followUps, default: reminder.followUps))
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .snooze:
            SnoozeEditor(snooze: bindingValue(\.snoozeDefault, default: reminder.snoozeDefault))
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .subtasks:
            SubtasksEditor(subtasks: bindingValue(\.subtasks, default: reminder.subtasks))
                .presentationDetents([.large])
                .presentationBackground(AppTheme.screenBackground)
        case .urgent:
            UrgentEditor(isUrgent: bindingBool(\.isUrgent))
                .presentationDetents([.medium])
                .presentationBackground(AppTheme.screenBackground)
        case .customize:
            EmptyView()
        }
    }

    private func preReminderSummary(for reminder: Reminder) -> String {
        guard !reminder.preReminders.isEmpty else { return "Off" }
        return reminder.preReminders
            .sorted { $0.offsetSeconds < $1.offsetSeconds }
            .map { "\(DurationFormatter.shortOffset(seconds: $0.offsetSeconds)) before" }
            .joined(separator: " + ")
    }
}
