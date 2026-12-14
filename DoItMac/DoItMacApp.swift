import Carbon.HIToolbox
import SwiftUI
import AppKit

@main
struct DoItMacApp: App {
    @StateObject private var desktop = DesktopController()

    init() { PairingVault.handleSetup() }

    var body: some Scene {
        WindowGroup("Do It Done", id: "tasks") {
            WorkspaceRoot(desktop: desktop, store: desktop.store)
                .environmentObject(desktop)
                .environmentObject(desktop.store)
                .environmentObject(desktop.shortcuts)
        }
        .defaultSize(width: 1120, height: 740)
        .commands { TaskCommands(desktop: desktop, store: desktop.store, shortcuts: desktop.shortcuts) }

        Settings {
            MacPreferences(store: desktop.store, shortcuts: desktop.shortcuts)
                .environmentObject(desktop)
        }

        MenuBarExtra {
            CaptureMenu(desktop: desktop, shortcuts: desktop.shortcuts)
        } label: {
            Image(nsImage: MenuBarMark.image).renderingMode(.template).accessibilityLabel("Do It Done")
        }
    }
}

private struct WorkspaceRoot: View {
    @ObservedObject var desktop: DesktopController
    @ObservedObject var store: ReminderStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        MacWorkspace()
            .frame(minWidth: 850, minHeight: 515)
            .preferredColorScheme(store.settings.appearance.colorScheme)
            .background(WindowReader { window in desktop.window = window })
            .onAppear {
                desktop.launchMain = { openWindow(id: "tasks") }
                store.sync.start()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
                desktop.cancelSequence()
                if desktop.picker != nil { desktop.showPicker(nil) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                store.sync.start()
            }
    }
}

private struct WindowReader: NSViewRepresentable {
    var receive: (NSWindow) -> Void
    func makeNSView(context: Context) -> AppWindowObserver {
        let view = AppWindowObserver()
        view.onWindow = receive
        return view
    }
    func updateNSView(_ view: AppWindowObserver, context: Context) {}
    final class AppWindowObserver: NSView {
        var onWindow: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { onWindow?(window) }
        }
    }
}

private struct CaptureMenu: View {
    @ObservedObject var desktop: DesktopController
    @ObservedObject var shortcuts: GlobalShortcuts
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach([CaptureCommand.contextual, .blank]) { command in
            Button(command.name + (shortcuts.label(command).map { "   " + $0 } ?? "")) {
                desktop.capture.perform(command)
            }
        }
        Divider()
        Button("Open Inbox") {
            desktop.go(.inbox)
            if desktop.window == nil { openWindow(id: "tasks") }
            else { desktop.activate() }
        }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit Do It Done") { NSApp.terminate(nil) }
    }
}

private struct TaskCommands: Commands {
    @ObservedObject var desktop: DesktopController
    @ObservedObject var store: ReminderStore
    @ObservedObject var shortcuts: GlobalShortcuts

    private var busy: Bool { desktop.sheet != nil || desktop.picker != nil || shortcuts.recording != nil }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            command(.task(.capture))
            command(.task(.new), "New Reminder…")
            Divider()
            command(.direct(.inbox), "Open Inbox")
            command(.direct(.today), "Show Today")
            command(.direct(.upcoming), "Show Upcoming")
        }
        CommandGroup(after: .pasteboard) { command(.task(.search), "Find Tasks") }
        CommandMenu("Task") {
            command(.commands, "Commands…")
            command(.sync, "Sync Now")
            command(.inspector)
            Divider()
            ForEach([DesktopAction.complete, .pin, .file, .schedule, .snooze, .later, .inbox, .hold, .restore, .trash]) { action in
                command(.task(action), desktop.title(action))
                    .disabled(!desktop.available(action))
            }
            Divider()
            command(.task(.undo), "Undo Task Change").disabled(!store.canUndo)
            command(.task(.redo), "Redo Task Change").disabled(!store.canRedo)
        }
        CommandGroup(replacing: .help) {
            command(.task(.keys), "Keyboard Shortcuts")
        }
    }

    private func command(_ id: ShortcutID, _ text: String? = nil) -> some View {
        let key = shortcuts.bindings[id].menuKey
        return Button(key == nil ? shortcuts.title(id, text) : text ?? id.name) {
            if id != .task(.capture), desktop.window?.isVisible != true { desktop.activate() }
            desktop.perform(id)
        }
        .keyboardShortcut(busy ? nil : key)
        .disabled(busy)
    }
}

private extension KeyCombo {
    /// Only install printable, Command-based equivalents in the system menu.
    /// Unmodified keys and sequences are scoped to the workspace by the router.
    var menuKey: KeyboardShortcut? {
        guard second == nil, let code = first.code, first.modifiers.contains(.command),
              KeyStroke(code).label.count == 1,
              let character = KeyStroke(code).label.lowercased().first, character.isASCII,
              ![kVK_ANSI_A, kVK_ANSI_Z].contains(code) else { return nil }
        var mask: SwiftUI.EventModifiers = .command
        if first.modifiers.contains(.shift) { mask.insert(.shift) }
        if first.modifiers.contains(.option) { mask.insert(.option) }
        if first.modifiers.contains(.control) { mask.insert(.control) }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: mask)
    }
}
