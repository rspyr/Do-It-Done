import AppKit
import SwiftUI

/// A key panel lets the user type without moving the active document into the background.
private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var cancel: (() -> Void)?
    var commit: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, attachedSheet == nil,
           event.keyCode == 36 || event.keyCode == 76,
           !event.modifierFlags.intersection([.option, .command]).isEmpty {
            if !event.isARepeat { commit?() }
            return
        }
        super.sendEvent(event)
    }
    override func cancelOperation(_ sender: Any?) { cancel?() }
}

@MainActor
final class CaptureController {
    private let store: ReminderStore
    private let shortcuts: GlobalShortcuts
    private weak var previousWindow: NSWindow?
    private var panel: QuickPanel?
    private var banner: NSPanel?
    private var timeout: Task<Void, Never>?
    private var latest: (id: UUID, deadline: ContinuousClock.Instant)?
    var openTask: ((UUID) -> Void)?

    init(store: ReminderStore, shortcuts: GlobalShortcuts) {
        self.store = store
        self.shortcuts = shortcuts
        shortcuts.perform = { [weak self] command in self?.perform(command) }
    }

    func perform(_ command: CaptureCommand) {
        guard command != .recent else { openLatest(); return }
        if let panel {
            // Never replace an edited draft or accidentally show context in blank mode.
            if command == .blank {
                panel.cancel?()
                if self.panel == nil { show(SelectionResult()) }
                else { panel.makeKeyAndOrderFront(nil) }
            } else { panel.makeKeyAndOrderFront(nil) }
            return
        }

        let selection = command == .blank ? SelectionResult() : SelectionReader.current()
        show(selection)
    }

    private func show(_ source: SelectionResult) {
        previousWindow = NSApp.isActive ? NSApp.keyWindow : nil
        let window = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 550, height: 330),
                                styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        // One continuous silhouette. The card draws its own soft shadow inside a clear gutter.
        window.hasShadow = false
        window.level = .floating
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let state = CaptureState(source: source)
        window.commit = { [weak self, weak state] in
            guard let state, state.draft.canSave, !state.discard else { return }
            self?.save(state.draft)
        }
        window.cancel = { [weak self, weak state] in
            guard let state else { return }
            if state.draft.hasEdits { state.discard = true }
            else { self?.close() }
        }
        let view = MacCaptureSheet(state: state, store: store, dismiss: { [weak self] in self?.close() },
                                   save: { [weak self] draft in self?.save(draft) })
            .preferredColorScheme(store.settings.appearance.colorScheme)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        window.contentView = host
        window.setContentSize(host.fittingSize)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main
        if let frame = screen?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: frame.midX - window.frame.width / 2,
                                                y: min(frame.maxY - 24, frame.midY + 216)))
        } else { window.center() }
        panel = window
        window.makeKeyAndOrderFront(nil)
        // A nonactivating panel may not have an editor until the hosting view is attached.
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isKeyWindow else { return }
            if !(window.firstResponder is NSTextView) { window.selectNextKeyView(nil) }
            state.focusTitle = true
        }
    }

    private func close() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        if NSApp.isActive { previousWindow?.makeKey() }
        previousWindow = nil
    }

    private func save(_ draft: CaptureDraft) {
        guard store.capture(draft) else { return }
        close()
        clearBanner()
        latest = (draft.id, .now.advanced(by: .seconds(6)))
        shortcuts.enableRecent(true)
        let alert = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 50),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        alert.backgroundColor = .clear
        alert.isOpaque = false
        alert.level = .floating
        alert.hidesOnDeactivate = false
        alert.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        alert.isReleasedWhenClosed = false
        let name = store.receipt?.message ?? "Task saved"
        let view = HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(name).font(.headline).lineLimit(1)
            Button { [weak self] in self?.openLatest() } label: {
                ActionLabel("Open", "arrow.up.right", shortcuts.label(.recent))
            }.taskGlass()
        }
        .padding(12).floatingSurface(.capsule).padding(9)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        let host = NSHostingView(rootView: view)
        alert.contentView = host
        alert.setContentSize(host.fittingSize)
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main)?.visibleFrame {
            alert.setFrameOrigin(NSPoint(x: frame.midX - alert.frame.width / 2, y: frame.minY + 32))
        }
        banner = alert
        alert.orderFrontRegardless()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.clearBanner() }
        }
    }

    private func clearBanner() {
        timeout?.cancel()
        banner?.orderOut(nil)
        banner = nil
        latest = nil
        shortcuts.enableRecent(false)
    }

    private func openLatest() {
        guard let latest, latest.deadline > .now else { clearBanner(); return }
        clearBanner()
        openTask?(latest.id)
    }
}

@MainActor
private final class CaptureState: ObservableObject {
    @Published var draft: CaptureDraft
    @Published var discard = false
    @Published var focusTitle = false
    let source: SelectionResult

    init(source: SelectionResult) {
        self.source = source
        draft = CaptureDraft(origin: source.origin)
    }
}

private struct MacCaptureSheet: View {
    @ObservedObject var state: CaptureState
    @ObservedObject var store: ReminderStore
    let dismiss: () -> Void
    let save: (CaptureDraft) -> Void
    @FocusState private var focused: Bool
    @State private var scheduling = false
    @State private var addingLink = false
    @Environment(\.colorScheme) private var scheme
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    private var destination: String {
        store.lists.first { $0.id == state.draft.listID }?.name ?? (state.draft.dueAt == nil ? "Inbox" : "Scheduled")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(ReminderColor.pastelBlue.background, in: .rect(cornerRadius: 9))
                Text("Quick Capture").font(.system(.headline, design: .rounded, weight: .semibold))
                Spacer()
                Button {
                    if state.draft.hasEdits { state.discard = true } else { dismiss() }
                } label: {
                    HStack(spacing: 6) { Text("Cancel"); KeyHint("Esc") }
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
            }
            TextField("What needs doing?", text: $state.draft.title)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .textFieldStyle(.plain).focused($focused)
                .onSubmit { submit() }
                .accessibilityIdentifier("capture-title")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField("Add a note…", text: $state.draft.notes, axis: .vertical)
                    .font(.system(size: 14)).textFieldStyle(.plain).lineLimit(1...3)
                if !addingLink && state.draft.origin == nil {
                    Button("Add link", systemImage: "link") { addingLink = true }
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary).buttonStyle(.plain)
                }
            }
            if let note = state.source.note, state.source.origin == nil || state.draft.origin != nil {
                HStack {
                    Text(note).foregroundStyle(.secondary).font(.callout)
                    if state.source.needsAccess {
                        Button("Allow…") { SelectionReader.requestPermission() }.taskGlass()
                    }
                }
            }
            if state.draft.origin != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) { CaptureSourceFields(draft: $state.draft) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 188)
                .fixedSize(horizontal: false, vertical: true)
            } else if addingLink {
                HStack {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("https://…", text: $state.draft.addedLink)
                        .textFieldStyle(.plain).autocorrectionDisabled()
                    Button("Remove link", systemImage: "xmark.circle.fill") {
                        addingLink = false
                        state.draft.addedLink = ""
                    }.labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .padding(10).background(AppTheme.controlBackground, in: AppTheme.card)
                if state.draft.hasInvalidLink { Text("Enter an http or https link.").font(.caption).foregroundStyle(.red) }
            }
            if let error = store.saveError { Text(error).font(.callout).foregroundStyle(.red) }
            Divider()
            HStack(spacing: 10) {
                Menu {
                    Button("Inbox") { state.draft.listID = nil; state.draft.dueAt = nil }
                    ForEach(store.lists) { list in
                        Button(list.name, systemImage: list.symbolName) { state.draft.listID = list.id }
                    }
                } label: { Label(destination, systemImage: "tray") }
                .menuStyle(.button).taskGlass().fixedSize()
                Button {
                    scheduling.toggle()
                } label: {
                    Label(state.draft.dueAt?.formatted(date: .abbreviated, time: .shortened) ?? "No date", systemImage: "calendar")
                }.taskGlass()
                .popover(isPresented: $scheduling) {
                    QuickDatePicker(date: $state.draft.dueAt)
                }
                Spacer()
                Button(action: submit) { ActionLabel("Save", "checkmark", "⌥↵") }
                    .taskGlass(prominent: true).tint(.primary)
                    .keyboardShortcut(.return, modifiers: [.option])
                    .disabled(!state.draft.canSave)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 19)
        .frame(width: 540)
        .background {
            shape.fill(.regularMaterial)
                .overlay { shape.fill(AppTheme.elevatedBackground.opacity(scheme == .dark ? 0.52 : 0.76)) }
                .overlay { shape.strokeBorder(AppTheme.cardStroke, lineWidth: 0.75) }
                .shadow(color: .black.opacity(scheme == .dark ? 0.38 : 0.15), radius: 16, y: 7)
        }
        .padding(46)
        .onChange(of: state.focusTitle, initial: true) { _, value in if value { focused = true } }
        .onExitCommand {
            if scheduling { scheduling = false }
            else if state.draft.hasEdits { state.discard = true }
            else { dismiss() }
        }
        .alert("Discard this capture?", isPresented: $state.discard) {
            Button("Keep editing", role: .cancel) { focused = true }
            Button("Discard", role: .destructive) { dismiss() }
        }
    }

    private func submit() { if state.draft.canSave { save(state.draft) } }
}

private struct QuickDatePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var date: Date?
    @State private var chosen = Date().addingTimeInterval(3600)
    var body: some View {
        VStack(spacing: 14) {
            DatePicker("Deadline", selection: $chosen, in: Date.now...)
            HStack {
                Button("No date") { date = nil; dismiss() }
                Spacer()
                Button("Set date") { date = chosen; dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .onAppear { if let date { chosen = date } }
    }
}
