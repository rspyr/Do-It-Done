import SwiftUI

private enum Destination: Hashable {
    case queue(AppViewMode)
    case list(UUID)
}

struct MacWorkspace: View {
    @EnvironmentObject private var desktop: DesktopController
    @EnvironmentObject private var store: ReminderStore
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @FocusState private var searchFocused: Bool
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    private var location: Binding<Destination?> {
        Binding {
            store.currentListID.map(Destination.list) ?? .queue(store.viewMode)
        } set: { value in
            switch value {
            case .queue(let mode): desktop.go(mode)
            case .list(let id): desktop.go(.all, listID: id)
            case nil: break
            }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar.navigationSplitViewColumnWidth(min: 168, ideal: 202, max: 258)
        } detail: {
            HSplitView {
                taskColumn.frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)
                if desktop.inspectorVisible {
                    TaskInspector()
                        .frame(minWidth: 302, idealWidth: 353, maxWidth: 500, maxHeight: .infinity)
                        .background(AppTheme.elevatedBackground.opacity(0.66))
                }
            }
            .background(AppTheme.screenBackground)
            .navigationTitle("Do It Done")
            .toolbar { toolbar }
        }
        .tint(.primary)
        .allowsHitTesting(desktop.picker == nil)
        .accessibilityHidden(desktop.picker != nil)
        .overlay {
            if let picker = desktop.picker {
                ZStack {
                    Color.black.opacity(0.13)
                        .ignoresSafeArea()
                        .onTapGesture { desktop.showPicker(nil) }
                        .accessibilityHidden(true)
                    switch picker {
                    case .commands: CommandPalette()
                    case .file(let ids): FilePicker(ids: ids)
                    }
                }
                .accessibilityAddTraits(.isModal)
                .transition(.identity)
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
        }
        .sheet(item: $desktop.sheet) { modal in
            sheetContent(modal)
                .environmentObject(store).environmentObject(desktop).environmentObject(shortcuts)
                .preferredColorScheme(store.settings.appearance.colorScheme)
        }
        .alert("Do It Done", isPresented: Binding(
            get: { store.saveError != nil && desktop.sheet == nil && desktop.window?.isKeyWindow == true },
            set: { if !$0 { store.saveError = nil } }
        )) {
            if store.recoveryNeeded { Button("Retry") { store.retryLoading() } }
            Button("OK", role: .cancel) {}
        } message: { Text(store.saveError ?? "") }
    }

    private var sidebar: some View {
        List(selection: location) {
            Section {
                ForEach([AppViewMode.inbox, .today, .upcoming]) { mode in sideRow(mode) }
            }
            Section("Review") {
                ForEach([AppViewMode.pinned, .later, .all]) { mode in sideRow(mode) }
            }
            Section("Lists") {
                ForEach(store.lists) { list in
                    Label {
                        Text(list.name)
                    } icon: {
                        Image(systemName: list.symbolName).font(.caption.weight(.bold))
                            .foregroundStyle(list.color.foreground)
                            .frame(width: 21, height: 21)
                            .background(list.color.background, in: .rect(cornerRadius: 6))
                    }
                    .badge(store.count(for: list))
                    .tag(Destination.list(list.id))
                    .padding(.vertical, 3)
                }
            }
            Section {
                sideRow(.done)
                sideRow(.trash)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                    .buttonStyle(.plain)
                Spacer()
                MacSyncStatus(sync: store.sync) { desktop.sheet = .sync }
                Button { desktop.run(.keys) } label: { Image(systemName: "keyboard") }
                    .buttonStyle(.plain).help(shortcuts.title(.task(.keys), "Keyboard shortcuts"))
            }
            .padding(16).foregroundStyle(.secondary)
        }
    }

    private func sideRow(_ mode: AppViewMode) -> some View {
        Label(mode.title, systemImage: mode.symbol)
            .padding(.vertical, 4).badge(store.count(mode)).tag(Destination.queue(mode))
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { desktop.run(.search) } label: { Image(systemName: "magnifyingglass") }
                .help(shortcuts.title(.task(.search), "Find tasks")).accessibilityLabel("Find tasks")
            Button { desktop.toggleCommands() } label: { ActionLabel("Commands", "command", shortcuts.label(.commands)) }
                .labelStyle(.titleAndIcon).help(shortcuts.title(.commands, "Commands"))
            Button { desktop.run(.new) } label: { Image(systemName: "plus") }
                .help(shortcuts.title(.task(.new), "New reminder")).accessibilityLabel("New reminder")
            Button { desktop.run(.capture) } label: { ActionLabel("Quick Capture", "tray.and.arrow.down", shortcuts.label(.task(.capture))) }
                .labelStyle(.titleAndIcon).help(shortcuts.title(.task(.capture), "Quick Capture"))
            Button {
                desktop.inspectorVisible.toggle()
            } label: { Image(systemName: "sidebar.right") }
            .help(shortcuts.title(.inspector)).accessibilityLabel("Toggle task details")
        }
    }

    private var taskColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 9) {
                Text(store.viewTitle).font(AppTheme.title).lineLimit(1).minimumScaleFactor(0.75)
                Text("\(store.visibleReminders.count)").font(.callout.bold()).monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(AppTheme.controlBackground, in: Capsule()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if !desktop.selected.isEmpty {
                    Button("\(desktop.selected.count) selected  ×") { desktop.selected.removeAll() }
                        .taskGlass().help(shortcuts.title(.clear, "Clear selection"))
                }
                filterMenu
            }
            .padding(.horizontal, AppTheme.gutter).padding(.top, 18).padding(.bottom, 12)
            if desktop.searching {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search titles, lists, quotes and notes", text: $store.searchText)
                        .textFieldStyle(.plain).focused($searchFocused)
                        .onSubmit { desktop.window?.makeFirstResponder(nil) }
                        .onExitCommand { desktop.leaveSearch() }
                        .onAppear { searchFocused = true }
                    Button("Close search", systemImage: "xmark.circle.fill") { desktop.leaveSearch() }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .padding(10).background(AppTheme.cardBackground, in: AppTheme.card)
                .padding(.horizontal, AppTheme.gutter).padding(.bottom, 8)
                .onChange(of: desktop.searchRequest) { _, _ in searchFocused = true }
            }
            if store.filter != .all {
                Button("\(store.filter.title)  ×") { store.filter = .all }
                    .taskGlass().padding(.leading, AppTheme.gutter)
            }
            taskRows
            if let receipt = store.receipt {
                TaskReceiptBar(receipt: receipt).padding(.horizontal, 16).padding(.vertical, 6)
            }
            if !shortcuts.problems.isEmpty {
                Button { desktop.run(.keys) } label: {
                    Label("A capture shortcut needs attention", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).padding(.horizontal, AppTheme.gutter)
            }
            footer
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if let prefix = desktop.prefix {
                KeyHint(prefix.label)
                ScrollView(.horizontal) {
                    HStack(spacing: 9) {
                        ForEach(shortcuts.bindings.continuations(prefix)) { id in
                            if let key = shortcuts.bindings[id].second {
                                HStack(spacing: 4) {
                                    KeyHint(key.label)
                                    Text(id.name.replacingOccurrences(of: "Go to ", with: ""))
                                }
                            }
                        }
                    }
                }.scrollIndicators(.hidden).frame(height: 21)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        let move = [shortcuts.label(.down), shortcuts.label(.up)].compactMap { $0 }.joined(separator: " ")
                        if !move.isEmpty { KeyHint(move); Text("Move") }
                        if let select = shortcuts.label(.task(.select)) { KeyHint(select); Text("Select") }
                    }.fixedSize()
                    Color.clear.frame(width: 0, height: 1)
                }
                Spacer()
                Button { desktop.run(.keys) } label: { ActionLabel("Shortcuts", "keyboard", shortcuts.label(.task(.keys))) }
                    .buttonStyle(.plain)
            }
        }
        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        .padding(.horizontal, AppTheme.gutter).padding(.vertical, 12)
    }

    private var filterMenu: some View {
        Menu {
            Picker("Sort by", selection: $store.sortMode) {
                ForEach(SortMode.allCases) { Text($0.title).tag($0) }
            }
            Picker("Filter", selection: $store.filter) {
                ForEach(ReminderFilter.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Compact cards", isOn: $store.isCompactView)
            Button("Select all visible") { desktop.run(.all) }
        } label: { Image(systemName: "line.3.horizontal.decrease") }
        .menuIndicator(.hidden).fixedSize().help("Filter and sort")
    }

    private var taskRows: some View {
        let rows = store.visibleReminders
        return ScrollViewReader { reader in
            ScrollView {
                if rows.isEmpty {
                    TaskEmptyState(capture: { desktop.run(.capture) })
                        .padding(.top, 72)
                } else {
                    LazyVStack(spacing: store.isCompactView ? 7 : 11) {
                        ForEach(rows) { item in
                            ReminderCard(reminder: item, selecting: !desktop.selected.isEmpty,
                                         selected: desktop.selected.contains(item.id), focused: desktop.focus == item.id,
                                         onOpen: { desktop.click(item.id) },
                                         onSchedule: { desktop.sheet = .schedule([item.id]) },
                                         onDecision: { desktop.decide($0, ids: [item.id]) })
                                .id(item.id)
                        }
                    }
                    .padding(.horizontal, AppTheme.gutter).padding(.vertical, 7)
                }
            }
            .onChange(of: rows.map(\.id)) { old, new in desktop.adjustFocus(old: old, new: new) }
            .onChange(of: desktop.focus) { _, value in if let value { reader.scrollTo(value) } }
            .onChange(of: store.receipt?.id) { _, _ in
                if let receipt = store.receipt, let id = receipt.focus, rows.contains(where: { $0.id == id }),
                   receipt.showsRedo || receipt.message.hasPrefix("Saved") || receipt.message.hasPrefix("Created") {
                    desktop.focus = id
                }
            }
        }
    }

    @ViewBuilder private func sheetContent(_ sheet: DesktopSheet) -> some View {
        switch sheet {
        case .edit(let id): MacTaskEditor(item: store.task(id), listID: store.currentListID)
        case .schedule(let ids): TaskSchedulePicker(ids: ids) { desktop.selected.removeAll() }.frame(width: 412)
        case .keys: ShortcutGuide()
        case .transfer: TaskTransferView()
        case .sync: SyncSettings(store: store)
        }
    }
}

private struct MacSyncStatus: View {
    @EnvironmentObject private var shortcuts: GlobalShortcuts
    @ObservedObject var sync: SyncController
    var show: () -> Void

    private var description: String {
        if sync.running { return "Syncing…" }
        if let message = sync.message { return message }
        if sync.needsUpload { return "Changes waiting to sync" }
        return sync.enabled ? shortcuts.title(.sync, "Device sync is on. Sync now") : "Set up device sync"
    }

    var body: some View {
        Button(action: show) {
            if sync.running { ProgressView().controlSize(.small) }
            else {
                Image(systemName: sync.message != nil ? "icloud.and.arrow.up" :
                        (sync.enabled ? "checkmark.icloud" : "arrow.triangle.2.circlepath"))
                    .foregroundStyle(sync.message != nil ? Color.orange : Color.secondary)
            }
        }
        .frame(width: 24, height: 24)
        .buttonStyle(.plain)
        .accessibilityLabel("Device sync")
        .accessibilityValue(description)
        .help(description)
    }
}
