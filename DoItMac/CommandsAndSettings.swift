import SwiftUI

private struct CommandChoice: Identifiable {
    let id: String
    let symbol: String
    var key: String?
    let perform: () -> Void
}

private struct CommandPicker: View {
    @Environment(\.dismiss) private var dismiss
    let prompt: String
    let choices: [CommandChoice]
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var results: [CommandChoice] {
        query.trimmed.isEmpty ? choices : choices.filter { $0.id.localizedStandardContains(query.trimmed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $query)
                    .textFieldStyle(.plain).font(.title3).focused($focused)
                    .onSubmit {
                        if results.indices.contains(index) { choose(results[index]) }
                    }
                    .onChange(of: query) { _, _ in index = 0 }
                Button { dismiss() } label: { KeyHint("Esc") }.buttonStyle(.plain)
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
                                        if let key = choice.key { KeyHint(key) }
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
        .onKeyPress(.downArrow) { index = min(index + 1, max(0, results.count - 1)); return .handled }
        .onKeyPress(.upArrow) { index = max(0, index - 1); return .handled }
        .onExitCommand { dismiss() }
        .onAppear { focused = true }
    }

    private func choose(_ choice: CommandChoice) {
        dismiss()
        Task { @MainActor in
            await Task.yield()
            choice.perform()
        }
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
    @EnvironmentObject private var desktop: DesktopController
    @EnvironmentObject private var store: ReminderStore
    private var commands: [CommandChoice] {
        let actions = DesktopAction.allCases.filter(desktop.available).map { action in
            CommandChoice(id: desktop.title(action), symbol: action.symbol, key: action.key) { desktop.run(action) }
        }
        let destinations = AppViewMode.allCases.map { mode in
            CommandChoice(id: "Go to \(mode.title)", symbol: mode.symbol, key: mode.routeKey) { desktop.go(mode) }
        }
        let lists = store.lists.map { list in
            CommandChoice(id: "Open \(list.name)", symbol: list.symbolName) { desktop.go(.all, listID: list.id) }
        }
        return actions + destinations + lists + [
            CommandChoice(id: "Device sync", symbol: "arrow.triangle.2.circlepath") { desktop.sheet = .sync },
            CommandChoice(id: "Sync now", symbol: "arrow.clockwise", key: "⌘R") {
                if store.sync.enabled { store.sync.sync() } else { desktop.sheet = .sync }
            },
            CommandChoice(id: "Transfer tasks", symbol: "square.and.arrow.up") { desktop.sheet = .transfer }
        ]
    }
    var body: some View { CommandPicker(prompt: "Find a command or view", choices: commands) }
}

private extension AppViewMode {
    var routeKey: String? {
        switch self {
        case .inbox: "G T"
        case .today: "G D"
        case .upcoming: "G U"
        case .pinned: "G 1"
        case .later: "G 2"
        case .all: "G A"
        default: nil
        }
    }
}

struct ShortcutGuide: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Keyboard shortcuts").font(.system(.title, design: .rounded, weight: .bold))
                Spacer()
                Button("Done") { dismiss() }.taskGlass().keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text("From any app").font(.headline)
                    ForEach(CaptureCommand.allCases) { command in
                        line(command.name, shortcuts.label(command) ?? "Off")
                    }
                    line("Save capture", "⌥↵")
                    Divider()
                    Text("Navigate").font(.headline)
                    line("Commands", "⌘K")
                    line("Sync now", "⌘R")
                    line("Move down or up", "J K   ↓ ↑")
                    line("Clear selection or close", "Esc")
                    ForEach(AppViewMode.allCases) { mode in
                        if let key = mode.routeKey { line("Go to \(mode.title)", key) }
                    }
                    Divider()
                    Text("Tasks").font(.headline)
                    ForEach(DesktopAction.allCases) { action in line(action.rawValue, action.key) }
                }.padding(.trailing, 8)
            }
            Text("G starts a two-key sequence. Single letters are reserved for typing while a text field is active.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 456, height: 490)
    }
    private func line(_ title: String, _ key: String) -> some View {
        HStack { Text(title); Spacer(); KeyHint(key) }
    }
}

struct MacPreferences: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var shortcuts: GlobalShortcuts
    @State private var trusted = SelectionReader.isTrusted
    @State private var transfer = false
    @State private var syncSettings = false

    var body: some View {
        Form {
            Section("Global shortcuts") {
                ForEach(CaptureCommand.allCases) { command in
                    Picker(command.name, selection: Binding(get: { shortcuts.choices[command] ?? .off },
                                                             set: { shortcuts.choose($0, for: command) })) {
                        ForEach(KeyChoice.allCases) { key in Text(key.rawValue).tag(key) }
                    }
                    if let issue = shortcuts.problems[command] {
                        Text(issue).foregroundStyle(.orange).font(.caption)
                    }
                }
                Text("Open last capture is active for six seconds after a save. Choosing ⌘L can override the address bar shortcut in browsers.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Retry shortcuts") { shortcuts.register() }
                    Button("Restore defaults") {
                        for command in CaptureCommand.allCases { shortcuts.choose(command.initial, for: command) }
                    }
                }
            }
            Section("Capture privacy") {
                HStack {
                    Label(trusted ? "Selection capture allowed" : "Accessibility is off", systemImage: "hand.raised")
                    Spacer()
                    if !trusted { Button("Allow…") { SelectionReader.requestPermission() } }
                }
                Text("Selection capture reads the focused app’s title, selected text and available page address. Blank capture skips those steps. No screenshots or clipboard history.")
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
        .frame(width: 500, height: 584)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = SelectionReader.isTrusted
        }
        .sheet(isPresented: $syncSettings) { SyncSettings(store: store) }
        .sheet(isPresented: $transfer) { TaskTransferView().environmentObject(store) }
    }
}
