import SwiftUI

struct QuickCaptureSheet: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CaptureDraft
    @State private var discard = false
    @State private var keepOpen = false
    @State private var saved = false
    @FocusState private var titleFocused: Bool

    init(draft: CaptureDraft = CaptureDraft()) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextField("What needs doing?", text: $draft.title, axis: .vertical)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .lineLimit(1...4)
                        .focused($titleFocused)
                        .accessibilityIdentifier("capture-title")
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(1...6)
                    CaptureSourceFields(draft: $draft)
                    SectionPanel {
                        HStack {
                            Label("Destination", systemImage: "tray")
                            Spacer()
                            Picker("Destination", selection: $draft.listID) {
                                Text(draft.dueAt == nil ? "Inbox" : "No list").tag(UUID?.none)
                                ForEach(store.lists) { list in
                                    Label(list.name, systemImage: list.symbolName).tag(Optional(list.id))
                                }
                            }.labelsHidden()
                            .pickerStyle(.menu)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        DividerLine()
                        Toggle(isOn: Binding(get: { draft.dueAt != nil }, set: { value in
                            draft.dueAt = value ? Date().addingTimeInterval(3600) : nil
                        })) {
                            Label(draft.dueAt == nil ? "No date" : "Scheduled", systemImage: "calendar")
                        }.padding(14)
                        if let date = draft.dueAt {
                            DatePicker("Deadline", selection: Binding(get: { draft.dueAt ?? date }, set: { draft.dueAt = $0 }), in: Date.now...)
                                .labelsHidden().padding(.bottom, 12)
                        }
                    }
                    Toggle("Keep open for another task", isOn: $keepOpen)
                        .font(.subheadline)
                    if let error = store.saveError { Text(error).foregroundStyle(.red).font(.footnote) }
                    if saved { Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                }
                .tint(.primary)
                .padding(AppTheme.gutter)
            }
            .background(AppTheme.screenBackground)
            .navigationTitle("Quick Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if draft.hasEdits { discard = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard store.capture(draft) else { return }
                        if keepOpen {
                            draft = CaptureDraft(listID: draft.listID)
                            titleFocused = true
                            saved = true
                        } else { dismiss() }
                    }
                    .disabled(!draft.canSave || (draft.dueAt.map { $0 <= .now } ?? false))
                    .accessibilityIdentifier("save-capture")
                }
            }
        }
        .onAppear { titleFocused = true }
        .onChange(of: draft.title) { _, text in if !text.isEmpty { saved = false } }
        .interactiveDismissDisabled(draft.hasEdits)
        .confirmationDialog("Discard your task?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
    }
}
