import AppKit
import SwiftUI

private struct CommandChoice: Identifiable {
    let id: String
    let symbol: String
    var key: String?
    let perform: () -> Void
}

/// Enter the field as soon as the overlay is attached. A SwiftUI focus
/// request can otherwise race the split view restoring its first responder.
private struct PaletteInput: NSViewRepresentable {
    let prompt: String
    @Binding var text: String

    final class Field: NSTextField, NSTextFieldDelegate {
        var changed: ((String) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.makeFirstResponder(self)
        }

        func controlTextDidChange(_ notification: Notification) {
            changed?(stringValue)
        }
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = field
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.font = .systemFont(ofSize: 15)
        field.lineBreakMode = .byClipping
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
        field.changed = { text = $0 }
        if field.stringValue != text { field.stringValue = text }
    }
}

private struct CommandPicker: View {
    @EnvironmentObject private var desktop: DesktopController
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    let prompt: String
    let choices: [CommandChoice]
    @State private var query = ""
    @State private var index = 0

    private var results: [CommandChoice] {
        query.trimmed.isEmpty ? choices : choices.filter { $0.id.localizedStandardContains(query.trimmed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                PaletteInput(prompt: prompt, text: $query)
                    .onChange(of: query) { _, _ in index = 0 }
                Button { desktop.showPicker(nil) } label: {
                    if let label = shortcuts.label(.closePalette) { KeyHint(label) }
                    else { Image(systemName: "xmark") }
                }.buttonStyle(.plain).accessibilityLabel("Dismiss palette")
            }.padding(16)
            Divider()
            if results.isEmpty {
                ContentUnavailableView("No matches", systemImage: "magnifyingglass")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { offset, choice in
                                Button { choose(choice) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: choice.symbol).frame(width: 20)
                                        Text(choice.id)
                                        Spacer()
                                        if let key = choice.key { KeyHint(key, ink: index == offset ? .black : nil) }
                                    }
                                    .padding(9)
                                    .background(index == offset ? ReminderColor.pastelBlue.background : Color.clear,
                                                in: .rect(cornerRadius: 8))
                                    .foregroundStyle(index == offset ? Color.black : Color.primary)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .id(offset)
                            }
                        }.padding(8)
                    }
                    .onChange(of: index) { _, value in proxy.scrollTo(value) }
                }
            }
        }
        .frame(width: 460, height: min(CGFloat(choices.count) * 42 + 80, 410))
        .background(AppTheme.elevatedBackground, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(AppTheme.cardStroke) }
        .clipShape(.rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.17), radius: 24, y: 8)
        .background(ShortcutResponder(scope: .palette) { id in
            switch id {
            case .choose:
                if results.indices.contains(index) { choose(results[index]) }
            case .nextResult: index = min(index + 1, max(0, results.count - 1))
            case .previousResult: index = max(index - 1, 0)
            case .closePalette: desktop.showPicker(nil)
            default: break
            }
        })
    }

    private func choose(_ choice: CommandChoice) {
        desktop.showPicker(nil)
        choice.perform()
    }
}

struct FilePicker: View {
    @EnvironmentObject private var store: ReminderStore
    @EnvironmentObject private var desktop: DesktopController
    let ids: Set<UUID>
    var body: some View {
        CommandPicker(prompt: "File \(ids.count == 1 ? "task" : "\(ids.count) tasks") in…",
                      choices: store.lists.map { list in
            CommandChoice(id: list.name, symbol: list.symbolName) { desktop.decide(.file(list.id), ids: ids) }
        })
    }
}

struct CommandPalette: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @EnvironmentObject private var desktop: DesktopController
    @EnvironmentObject private var store: ReminderStore
    private var commands: [CommandChoice] {
        let actions = DesktopAction.allCases.filter(desktop.available).map { action in
            CommandChoice(id: desktop.title(action), symbol: action.symbol, key: shortcuts.label(.task(action))) { desktop.run(action) }
        }
        let destinations = AppViewMode.allCases.map { mode in
            CommandChoice(id: "Go to \(mode.title)", symbol: mode.symbol, key: shortcuts.label(.go(mode)) ?? shortcuts.label(.direct(mode))) { desktop.go(mode) }
        }
        let lists = store.lists.map { list in
            CommandChoice(id: "Open \(list.name)", symbol: list.symbolName) { desktop.go(.all, listID: list.id) }
        }
        let utilities: [(ShortcutID, String)] = [
            (.syncSettings, "arrow.triangle.2.circlepath"), (.sync, "arrow.clockwise"),
            (.transfer, "square.and.arrow.up"), (.inspector, "sidebar.right")
        ]
        return actions + destinations + lists + utilities.map { id, symbol in
            CommandChoice(id: id.name, symbol: symbol, key: shortcuts.label(id)) { desktop.perform(id) }
        }
    }
    var body: some View { CommandPicker(prompt: "Find a command or view", choices: commands) }
}

struct MacPreferences: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var shortcuts: GlobalShortcuts
    @State private var trusted = SelectionReader.isTrusted
    @State private var transfer = false
    @State private var syncSettings = false

    var body: some View {
        TabView {
            Tab("Shortcuts", systemImage: "keyboard") {
                ShortcutEditor()
                    .environmentObject(shortcuts)
            }
            Tab("General", systemImage: "gearshape") { general }
        }
        .frame(width: 552, height: 604)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = SelectionReader.isTrusted
        }
        .sheet(isPresented: $syncSettings) { SyncSettings(store: store) }
        .sheet(isPresented: $transfer) { TaskTransferView().environmentObject(store) }
    }

    private var general: some View {
        Form {
            Section("Capture privacy") {
                HStack {
                    Label(trusted ? "Selection capture allowed" : "Accessibility is off", systemImage: "hand.raised")
                    Spacer()
                    if !trusted { Button("Allow…") { SelectionReader.requestPermission() } }
                }
                Text("Modifier shortcuts cancel if you type or click. Do It Done never reads what you type in other apps. Only Capture selection asks for selected text, the app title and an available page address.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("General") {
                Picker("Appearance", selection: $store.settings.appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Compact cards", isOn: $store.isCompactView)
                Toggle("24-hour clock", isOn: $store.settings.use24HourClock)
                Toggle("Reminder notifications", isOn: $store.settings.notificationsEnabled)
                    .onChange(of: store.settings.notificationsEnabled) { _, _ in store.rescheduleAll() }
                HStack {
                    Button("Device sync…", systemImage: "arrow.triangle.2.circlepath") { syncSettings = true }
                    Button("Transfer tasks…") { transfer = true }
                }
            }
        }
        .formStyle(.grouped)
    }
}
