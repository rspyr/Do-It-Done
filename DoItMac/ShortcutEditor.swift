import AppKit
import SwiftUI

struct ShortcutGuide: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ShortcutEditor(done: { dismiss() })
            .frame(width: 552, height: 565)
    }
}

struct ShortcutEditor: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @State private var filter = ""
    @State private var confirmingReset = false
    @State private var anchor = NSView()
    @FocusState private var searching: Bool
    var done: (() -> Void)?

    private var groups: [(title: String, rows: [ShortcutID])] {
        let query = filter.trimmed
        guard !query.isEmpty else { return ShortcutID.groups }
        let terms = query.lowercased()
            .replacingOccurrences(of: "cmd", with: "command")
            .replacingOccurrences(of: "ctrl", with: "control")
            .replacingOccurrences(of: "alt", with: "option")
            .split(whereSeparator: { $0 == "+" || $0.isWhitespace })
        return ShortcutID.groups.compactMap { group in
            let rows = group.rows.filter { id in
                let combo = shortcuts.bindings[id]
                let text = [group.title, id.name, combo.label ?? "", combo.searchTerms].joined(separator: " ")
                return text.localizedStandardContains(query)
                    || (!terms.isEmpty && terms.allSatisfy { text.localizedStandardContains(String($0)) })
            }
            return rows.isEmpty ? nil : (group.title, rows)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Keyboard shortcuts")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    Spacer()
                    if let done { Button("Done", action: done).taskGlass() }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search actions or keys", text: $filter)
                        .textFieldStyle(.plain)
                        .focused($searching)
                    if !filter.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { filter = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                }
                .padding(9)
                .background(AppTheme.controlBackground, in: .rect(cornerRadius: 10))
                Text("Click a shortcut, then press your keys. For modifiers alone, release them to finish. Press Esc to cancel.")
                    .font(.callout).foregroundStyle(AppTheme.secondaryActionInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()

            if groups.isEmpty {
                ContentUnavailableView("No shortcuts found", systemImage: "magnifyingglass")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(groups, id: \.title) { group in
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(group.title).font(.headline)
                                        .padding(.leading, 3).accessibilityAddTraits(.isHeader)
                                    VStack(spacing: 0) {
                                        ForEach(group.rows) { id in
                                            if id != group.rows.first { Divider().padding(.leading, 14) }
                                            ShortcutRow(id: id) { sequence in
                                                searching = false
                                                shortcuts.begin(id, in: anchor.window, sequence: sequence)
                                            }
                                            .id(id)
                                        }
                                    }
                                    .background(AppTheme.elevatedBackground, in: AppTheme.card)
                                    .overlay { AppTheme.card.strokeBorder(AppTheme.cardStroke) }
                                    if group.title == "From any app" {
                                        Text("Open last capture works for six seconds after saving. These shortcuts take priority over other apps.")
                                            .font(.caption).foregroundStyle(AppTheme.secondaryActionInk)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.horizontal, 3)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 14)
                    }
                    .onChange(of: filter) { _, _ in
                        if let first = groups.first?.rows.first { proxy.scrollTo(first, anchor: .center) }
                    }
                    .onChange(of: shortcuts.issueID) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            Divider()
            HStack {
                Button("Restore defaults") { confirmingReset = true }.taskGlass()
                    .disabled(shortcuts.bindings.overrides.isEmpty)
                Spacer()
                if !shortcuts.problems.isEmpty {
                    Button("Retry shortcuts") { shortcuts.register() }.taskGlass()
                } else {
                    Text("⌃ Control   ⌥ Option   ⇧ Shift   ⌘ Command")
                        .font(.caption).foregroundStyle(AppTheme.secondaryActionInk)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(AppTheme.screenBackground)
        .background(ShortcutWindowAnchor(view: anchor))
        .onDisappear { shortcuts.stopRecording() }
        .onExitCommand {
            if shortcuts.recording != nil { shortcuts.stopRecording() }
            else if !filter.isEmpty { filter = "" }
            else { done?() }
        }
        .confirmationDialog("Restore all keyboard shortcuts?", isPresented: $confirmingReset) {
            Button("Restore defaults") { shortcuts.reset() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your custom combinations will be replaced by the original shortcuts.") }
    }
}

private struct ShortcutWindowAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ view: NSView, context: Context) {}
}

private struct ShortcutRow: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @State private var hovered = false
    let id: ShortcutID
    let begin: (Bool) -> Void

    private var current: Bool { shortcuts.recording == id }
    private var message: String? {
        if shortcuts.issueID == id { return shortcuts.issue }
        if case .global(let action) = id { return shortcuts.problems[action] }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(id.name).lineLimit(2)
                Spacer()
                Button { begin(false) } label: {
                    HStack(spacing: 6) {
                        if current {
                            Circle().fill(.blue).frame(width: 6, height: 6)
                            Text(shortcuts.preview)
                        } else if let label = shortcuts.label(id) {
                            Text(label).monospacedDigit()
                        } else {
                            Text("Add shortcut").foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .frame(minWidth: 78, minHeight: 26)
                    .padding(.horizontal, 7)
                    .foregroundStyle(current ? Color.black : Color.primary)
                    .background(current ? ReminderColor.pastelBlue.background : AppTheme.controlBackground,
                                in: .rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(
                            current || hovered ? Color.blue.opacity(0.75) : AppTheme.cardStroke, lineWidth: current ? 1.5 : 1
                        )
                    }
                    .contentShape(.rect)
                }
                .onHover { hovered = $0 }
                .buttonStyle(.plain)
                .help("Record a shortcut for \(id.name)")
                .accessibilityLabel("Record \(id.name)")
                .accessibilityValue(current ? shortcuts.preview : (shortcuts.label(id) ?? "Unassigned"))
                .accessibilityIdentifier("record-\(id.id)")
                Menu {
                    Button("Record shortcut") { begin(false) }
                    if id.scope == .workspace {
                        Button("Record two-key sequence") { begin(true) }
                    }
                    Divider()
                    Button("Clear shortcut") { shortcuts.set(.off, for: id) }
                        .disabled(shortcuts.bindings[id] == .off)
                    Button("Restore default" + (id.standard.label.map { "  " + $0 } ?? "")) {
                        shortcuts.set(id.standard, for: id)
                    }
                    .disabled(shortcuts.bindings[id] == id.standard)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 22, height: 24).contentShape(.rect)
                }
                .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("Options for \(id.name)")
            }
            if let message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.primary)
            }
        }
        .padding(.vertical, 8).padding(.leading, 14).padding(.trailing, 10)
    }
}
