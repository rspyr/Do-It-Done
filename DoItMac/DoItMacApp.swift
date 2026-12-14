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
        .commands { TaskCommands(desktop: desktop, store: desktop.store) }

        Settings {
            MacPreferences(store: desktop.store, shortcuts: desktop.shortcuts)
                .environmentObject(desktop)
        }

        MenuBarExtra("Do It Done", systemImage: "checkmark.square") {
            CaptureMenu(desktop: desktop, shortcuts: desktop.shortcuts)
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

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Quick Capture") { desktop.run(.capture) }.keyboardShortcut("n")
            Button("New Reminder…") { desktop.activate(); desktop.run(.new) }.keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Open Inbox") { desktop.activate(); desktop.go(.inbox) }.keyboardShortcut("1")
            Button("Show Today") { desktop.activate(); desktop.go(.today) }.keyboardShortcut("2")
            Button("Show Upcoming") { desktop.activate(); desktop.go(.upcoming) }.keyboardShortcut("3")
        }
        CommandGroup(after: .pasteboard) {
            Button("Find Tasks") { desktop.run(.search) }.keyboardShortcut("f").disabled(desktop.sheet != nil)
        }
        CommandMenu("Task") {
            Button("Commands…") { desktop.sheet = .commands }.keyboardShortcut("k").disabled(desktop.sheet != nil)
            Button("Sync Now") {
                if store.sync.enabled { store.sync.sync() } else { desktop.sheet = .sync }
            }.keyboardShortcut("r").disabled(desktop.sheet != nil)
            Divider()
            ForEach([DesktopAction.complete, .pin, .file, .schedule, .snooze, .later, .inbox, .hold, .restore, .trash]) { action in
                Button(desktop.title(action) + "   " + action.key) { desktop.run(action) }
                    .disabled(desktop.sheet != nil || !desktop.available(action))
            }
            Divider()
            Button("Undo Task Change") { desktop.run(.undo) }.disabled(!store.canUndo || desktop.sheet != nil)
            Button("Redo Task Change") { desktop.run(.redo) }.disabled(!store.canRedo || desktop.sheet != nil)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { desktop.sheet = .keys }.keyboardShortcut("/")
        }
    }
}
