import SwiftUI

struct MacTaskEditor: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var item: Reminder
    @State private var newChild = ""
    @State private var link = ""
    @State private var discarding = false
    @FocusState private var editingTitle: Bool
    private let original: Reminder
    private let isNew: Bool

    init(item: Reminder?, listID: UUID?) {
        isNew = item == nil
        let value = item ?? Reminder(title: "", listID: listID, dueAt: .now.addingTimeInterval(240), color: .pastelBlue)
        original = value
        _item = State(initialValue: value)
    }

    private var canSave: Bool { !item.title.trimmed.isEmpty && (link.trimmed.isEmpty || TaskOrigin.webURL(link) != nil) }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { cancel() } label: { ActionLabel("Cancel", "xmark", shortcuts.label(.cancelEditor)) }.taskGlass()
                Spacer()
                Text(isNew ? "New reminder" : "Edit task").font(.headline)
                Spacer()
                Button { save() } label: { ActionLabel("Save", "checkmark", shortcuts.label(.saveEditor)) }
                    .taskGlass(prominent: true).disabled(!canSave)
            }.padding(18)
            Divider()
            Form {
                Section {
                    TextField("What needs doing?", text: $item.title)
                        .labelsHidden().font(.system(.title2, design: .rounded, weight: .bold)).focused($editingTitle)
                    TextField("Notes", text: $item.notes, axis: .vertical).lineLimit(2...7)
                    if let source = item.origin {
                        SourceCard(origin: source) { item.origin = nil }
                    }
                    if item.origin?.url == nil {
                        TextField("Web link", text: $link, prompt: Text("Optional"))
                        if !link.trimmed.isEmpty && TaskOrigin.webURL(link) == nil {
                            Text("Enter a full http or https link.").foregroundStyle(.red).font(.caption)
                        }
                    }
                }
                Section("Organize") {
                    Picker("List", selection: $item.listID) {
                        Text("No list").tag(UUID?.none)
                        ForEach(store.lists) { list in Label(list.name, systemImage: list.symbolName).tag(Optional(list.id)) }
                    }
                    Toggle("Pinned", isOn: $item.isPinned)
                    LabeledContent("Color") {
                        HStack(spacing: 5) {
                            ForEach(ReminderColor.pastelPalette.prefix(8)) { color in
                                Button { item.color = color } label: {
                                    Circle().fill(color.background).frame(width: 20, height: 20)
                                        .overlay {
                                            if item.color == color {
                                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(color.foreground)
                                            }
                                        }
                                }.buttonStyle(.plain).help(color.displayName).accessibilityLabel(color.displayName)
                            }
                            Menu("More") {
                                ForEach(ReminderColor.allCases) { color in
                                    Button(color.displayName) { item.color = color }
                                }
                            }.fixedSize()
                        }
                    }
                }
                timing
                Section("Subtasks") {
                    ForEach($item.subtasks) { $child in
                        HStack {
                            TextField("Step", text: $child.title)
                            Button("Remove step", systemImage: "minus.circle") {
                                let id = child.id
                                item.subtasks.removeAll { $0.id == id }
                            }.labelStyle(.iconOnly).buttonStyle(.plain)
                        }
                    }
                    HStack {
                        TextField("Add a step", text: $newChild).onSubmit { addChild() }
                        Button("Add", systemImage: "plus.circle", action: addChild).disabled(newChild.trimmed.isEmpty)
                    }
                }
                if let error = store.saveError { Text(error).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
        }
        .frame(width: 535, height: 565)
        .onAppear { editingTitle = true }
        .background(ShortcutResponder(scope: .editor) { id in
            guard !discarding else { return }
            if id == .saveEditor && canSave { save() }
            else if id == .cancelEditor { cancel() }
        })
        .interactiveDismissDisabled()
        .alert("Discard your changes?", isPresented: $discarding) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        }
    }

    @ViewBuilder private var timing: some View {
        Section("Timing") {
            Toggle("Deadline", isOn: Binding(get: { item.dueAt != nil }, set: { enabled in
                item.dueAt = enabled ? Date().addingTimeInterval(3600) : nil
            }))
            if let date = item.dueAt {
                DatePicker("Date and time", selection: Binding(get: { item.dueAt ?? date }, set: { item.dueAt = $0 }))
                Picker("Repeat", selection: $item.repeatRule.kind) {
                    ForEach(RepeatKind.allCases) { kind in Text(kind.rawValue.capitalized).tag(kind) }
                }
                if item.repeatRule.kind == .custom {
                    HStack {
                        Stepper("Every \(item.repeatRule.interval)", value: $item.repeatRule.interval, in: 1...365)
                        Picker("Unit", selection: $item.repeatRule.customUnit) {
                            ForEach(RepeatIntervalUnit.allCases) { unit in Text(unit.title(for: item.repeatRule.interval)).tag(unit) }
                        }
                    }
                }
                Toggle("Urgent notification", isOn: $item.isUrgent)
                alerts("Pre-reminders", stages: $item.preReminders, kind: .preReminder)
                alerts("Follow-ups", stages: $item.followUps, kind: .followUp)
            }
        }
    }

    private func alerts(_ name: String, stages: Binding<[AlertStage]>, kind: AlertKind) -> some View {
        LabeledContent(name) {
            HStack {
                ForEach(stages.wrappedValue) { stage in
                    Button(DurationFormatter.shortOffset(seconds: stage.offsetSeconds) + " ×") {
                        stages.wrappedValue.removeAll { $0.id == stage.id }
                    }.help("Remove alert")
                }
                Menu("Add") {
                    ForEach([5, 10, 15, 30, 60, 120, 1440], id: \.self) { minutes in
                        Button(DurationFormatter.shortOffset(seconds: minutes * 60)) {
                            stages.wrappedValue.append(AlertStage(kind: kind, offsetSeconds: minutes * 60, delivery: .notification, isEnabled: true))
                        }.disabled(stages.wrappedValue.contains { $0.offsetSeconds == minutes * 60 })
                    }
                }.fixedSize()
            }
        }
    }

    private func addChild() {
        guard !newChild.trimmed.isEmpty else { return }
        item.subtasks.append(Subtask(title: newChild.trimmed, sortPosition: item.subtasks.count))
        newChild = ""
    }

    private func save() {
        guard canSave else { return }
        addChild()
        item.title = item.title.trimmed
        item.subtasks.removeAll { $0.title.trimmed.isEmpty }
        if let url = TaskOrigin.webURL(link) {
            var source = item.origin ?? TaskOrigin(app: "Link")
            source.address = url.absoluteString
            item.origin = source
        }
        if isNew ? store.create(item) : store.update(item) { dismiss() }
    }

    private func cancel() {
        if item != original || !newChild.isEmpty || !link.isEmpty { discarding = true }
        else { dismiss() }
    }
}
