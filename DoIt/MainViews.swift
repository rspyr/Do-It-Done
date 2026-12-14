import SwiftUI
import AuthenticationServices

enum AppSheet: Identifiable, Hashable {
    case composer, voice, calendar, settings, lists, history
    case detail(UUID)
    case capture(CaptureDraft)
    case schedule(Set<UUID>)

    var id: String {
        switch self {
        case .composer: "composer"
        case .voice: "voice"
        case .calendar: "calendar"
        case .settings: "settings"
        case .lists: "lists"
        case .history: "history"
        case .detail(let id): "detail-\(id)"
        case .capture(let draft): "capture-\(draft.id)"
        case .schedule(let ids): "schedule-\(ids.count)"
        }
    }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ReminderListScreen: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: AppSheet?
    @State private var isSearching = false
    @State private var didHandleLaunchRoute = false
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var previewID: UUID?
    @State private var pendingRoute: String?
    @AppStorage("hideEmailSetup") private var hideEmailSetup = false

    private var rows: [Reminder] { store.visibleReminders }
    private var picked: [Reminder] { rows.filter { selected.contains($0.id) } }
    private var mainModes: [AppViewMode] { [.inbox, .today, .upcoming] }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let sideBySide = proxy.size.width >= 850
                HStack(spacing: 0) {
                    taskList(sideBySide: sideBySide)
                        .safeAreaInset(edge: .bottom, spacing: 0) { bottomControls }
                    if sideBySide, let task = store.task(previewID), !selecting {
                        Divider()
                        preview(task).frame(width: min(400, proxy.size.width * 0.4))
                    }
                }
            }
            .background(AppTheme.screenBackground)
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: $sheet, onDismiss: presentPendingRoute) { destination in
            sheetView(destination)
                .environmentObject(store)
                .preferredColorScheme(store.settings.appearance.colorScheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            store.sync.checkForRevocation()
        }
        .onOpenURL(perform: handleDeepLink)
        .onReceive(NotificationCenter.default.publisher(for: AppIntentRoute.notificationName)) { _ in
            if let route = AppIntentRoute.consumePendingRoute() { openRoute(route) }
        }
        .onAppear {
            handleLaunchRouteIfNeeded()
            ingest()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                ingest()
                if let route = AppIntentRoute.consumePendingRoute() { openRoute(route) }
            }
        }
        .onChange(of: rows.map(\.id)) { previous, current in
            selected.formIntersection(current)
            if let id = previewID, !current.contains(id) {
                previewID = current.isEmpty ? nil : current[min(previous.firstIndex(of: id) ?? 0, current.count - 1)]
            }
        }
        .alert("Do It Done", isPresented: Binding(
            get: { store.saveError != nil && sheet == nil }, set: { if !$0 { store.saveError = nil } }
        )) {
            if store.recoveryNeeded { Button("Retry") { store.retryLoading() } }
            Button("OK", role: .cancel) {}
        } message: { Text(store.saveError ?? "") }
    }

    private func taskList(sideBySide: Bool) -> some View {
        ScrollViewReader { reader in
            List {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    AccountSyncNotice(sync: store.sync)
                    if isSearching { searchField }
                    if store.viewMode == .today && !hideEmailSetup && !store.settings.emailIntegrationEnabled {
                        emailPrompt
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 10, trailing: 20))
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
                .id("header")

                if rows.isEmpty {
                    TaskEmptyState(capture: quickCapture)
                        .padding(.top, 36)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                } else {
                    ForEach(rows) { item in
                        row(item, sideBySide: sideBySide)
                            .listRowInsets(EdgeInsets(top: store.isCompactView ? 4 : 7, leading: 20, bottom: store.isCompactView ? 4 : 7, trailing: 20))
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                            .id(item.id)
                    }
                }
            }
            .listStyle(.plain)
            .refreshable { await store.sync.refresh() }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.viewTitle) { _, _ in reader.scrollTo("header", anchor: .top) }
            .onChange(of: store.receipt?.id) { _, _ in
                if let receipt = store.receipt, receipt.showsRedo, let id = receipt.focus {
                    reader.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder private func row(_ item: Reminder, sideBySide: Bool) -> some View {
        ReminderCard(reminder: item, selecting: selecting, selected: selected.contains(item.id),
                     focused: sideBySide && previewID == item.id) {
            if selecting {
                if !selected.insert(item.id).inserted { selected.remove(item.id) }
            } else if sideBySide {
                previewID = item.id
            } else { sheet = .detail(item.id) }
        } onSchedule: { sheet = .schedule([item.id]) }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !selecting {
                if item.isOpen {
                    Button(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin") {
                        store.apply(.pin(!item.isPinned), to: [item.id])
                    }.tint(.orange)
                    Button("Complete", systemImage: "checkmark") { store.complete(item) }.tint(.green)
                } else {
                    Button("Restore", systemImage: "arrow.uturn.backward") { store.restore(item) }.tint(.green)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !selecting && item.status != .deleted {
                Button("Trash", systemImage: "trash", role: .destructive) { store.delete(item) }
                if item.isOpen {
                    if item.reviewState != .inbox {
                        Button("Inbox", systemImage: "tray") { store.apply(.inbox, to: [item.id]) }.tint(.blue)
                    } else if item.effectiveDueAt == nil {
                        Button("Later", systemImage: "moon") { store.apply(.later, to: [item.id]) }.tint(.indigo)
                    }
                    Button("Schedule", systemImage: "calendar") { sheet = .schedule([item.id]) }.tint(.teal)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                if textSize.isAccessibilitySize {
                    destinations
                    Spacer()
                } else {
                    Picker("View", selection: Binding(get: { store.viewMode }, set: { navigate($0) })) {
                        ForEach(mainModes) { mode in
                            Text(mode == .inbox && store.inboxCount > 0 && store.viewMode != .inbox ? "Inbox \(store.inboxCount)" : mode.title)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                overflowMenu
            }
            HStack {
                Menu {
                    destinationItems
                } label: {
                    HStack(spacing: 7) {
                        Text(store.viewTitle).font(AppTheme.title).lineLimit(2).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .foregroundStyle(.primary)
                }.accessibilityLabel("Browse \(store.viewTitle)")
                Spacer(minLength: 0)
                if selecting {
                    Button("Done") { finishSelection() }.taskGlass()
                } else {
                    Button("Search", systemImage: "magnifyingglass") {
                        withAnimation(reduceMotion ? nil : .snappy) {
                            isSearching.toggle()
                            if !isSearching { store.searchText = "" }
                        }
                    }.labelStyle(.iconOnly).buttonBorderShape(.circle).taskGlass()
                    Button("Select tasks", systemImage: "checkmark.circle") { selecting = true }
                        .labelStyle(.iconOnly).buttonBorderShape(.circle).taskGlass().disabled(rows.isEmpty)
                }
            }
            if selecting {
                HStack {
                    Text("\(picked.count) selected").foregroundStyle(.secondary)
                    Spacer()
                    Button(picked.count == rows.count ? "Clear selection" : "Select all \(rows.count)") {
                        selected = picked.count == rows.count ? [] : Set(rows.map(\.id))
                    }
                }
                .font(.subheadline.weight(.semibold))
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 9) {
                        Text("\(rows.count) \(rows.count == 1 ? "task" : "tasks")")
                            .foregroundStyle(.secondary)
                        ForEach([AppViewMode.pinned, .later]) { mode in
                            Pill(title: store.count(mode) > 0 ? "\(mode.title) \(store.count(mode))" : mode.title,
                                 systemImage: mode.symbol, isSelected: store.viewMode == mode, background: AppTheme.cardBackground) {
                                navigate(mode)
                            }
                        }
                        Menu {
                            ForEach(store.lists) { list in
                                Button("\(list.name) · \(store.count(for: list))", systemImage: list.symbolName) {
                                    navigate(.all, list: list.id)
                                }
                            }
                            Divider()
                            Button("Filter lists", systemImage: "line.3.horizontal.decrease") { sheet = .lists }
                        } label: {
                            Label("Lists", systemImage: "square.stack.3d.up.fill")
                                .labelStyle(CompactTaskLabelStyle())
                                .padding(.horizontal, 10).frame(height: 32).background(AppTheme.cardBackground, in: Capsule())
                        }
                        if store.hasFilters { Button("Clear filters") { store.clearFilters() } }
                    }.font(.caption.weight(.semibold))
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var destinations: some View {
        Menu("Views", systemImage: "tray.full") { destinationItems }
    }

    @ViewBuilder private var destinationItems: some View {
        ForEach(AppViewMode.allCases) { mode in
            Button("\(mode.title) · \(store.count(mode))", systemImage: mode.symbol) { navigate(mode) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search tasks, quotes, and lists", text: $store.searchText)
                .textInputAutocapitalization(.never)
            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private var emailPrompt: some View {
        HStack(spacing: 12) {
            Image(systemName: "envelope.fill")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("Turn emails into reminders")
                    .font(.subheadline.weight(.semibold))
                Text("Import emails when something needs action.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Button("Set up") {
                sheet = .settings
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(AppTheme.primaryActionForeground)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(AppTheme.primaryActionBackground, in: Capsule())

            Button { hideEmailSetup = true } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(12)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private var bottomControls: some View {
        VStack(spacing: 10) {
            if let receipt = store.receipt { TaskReceiptBar(receipt: receipt) }
            if selecting {
                HStack {
                    if store.viewMode.isArchive {
                        Button("Restore", systemImage: "arrow.uturn.backward") { applySelection(.restore) }.taskGlass()
                    } else {
                        Button("Complete", systemImage: "checkmark") { applySelection(.complete) }.taskGlass()
                        Button(picked.allSatisfy(\.isPinned) && !picked.isEmpty ? "Unpin" : "Pin", systemImage: "pin") {
                            applySelection(.pin(!picked.allSatisfy(\.isPinned)))
                        }.taskGlass()
                    }
                    Spacer()
                    Menu {
                        DecisionMenu(tasks: picked, lists: store.lists, perform: applySelection) { sheet = .schedule(selected) }
                    } label: { Label("Actions", systemImage: "ellipsis.circle") }
                    .taskGlass(prominent: true)
                }.disabled(picked.isEmpty)
            } else {
                HStack(spacing: 12) {
                    Button(action: quickCapture) {
                        Label("Quick Capture", systemImage: "tray.and.arrow.down.fill")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .taskGlass(prominent: true)
                    .accessibilityIdentifier("quick-capture")
                    Spacer(minLength: 0)
                    Button("Create by voice", systemImage: "mic.fill") { sheet = .voice }
                        .labelStyle(.iconOnly).buttonBorderShape(.circle).taskGlass()
                    Button("Create reminder", systemImage: "plus") { sheet = .composer }
                        .labelStyle(.iconOnly).buttonBorderShape(.circle).taskGlass()
                }
            }
        }
        .controlSize(.large)
        .frame(maxWidth: 680)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func preview(_ item: Reminder) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Task").font(.headline)
                    Spacer()
                    Button("Close", systemImage: "xmark") { previewID = nil }.labelStyle(.iconOnly).taskGlass()
                }
                Text(item.title).font(.system(.title2, design: .rounded, weight: .bold))
                if let source = item.origin { SourceCard(origin: source) }
                if !item.notes.isEmpty { Text(item.notes).textSelection(.enabled) }
                if let date = item.effectiveDueAt {
                    Label(DateText.dueLine(for: date, use24HourClock: store.settings.use24HourClock), systemImage: "calendar")
                }
                HStack {
                    Button(item.isOpen ? "Edit task" : "View details") { sheet = .detail(item.id) }.taskGlass()
                    Menu("Actions", systemImage: "ellipsis.circle") {
                        DecisionMenu(tasks: [item], lists: store.lists, perform: { store.apply($0, to: [item.id]) }) {
                            sheet = .schedule([item.id])
                        }
                    }.taskGlass()
                }
            }.padding(AppTheme.gutter)
        }.background(AppTheme.elevatedBackground)
    }

    private func navigate(_ mode: AppViewMode, list: UUID? = nil) {
        finishSelection()
        isSearching = false
        previewID = nil
        store.go(mode, listID: list)
    }

    private func finishSelection() {
        selecting = false
        selected.removeAll()
    }

    private func applySelection(_ action: TaskDecision) {
        if store.apply(action, to: Set(picked.map(\.id))) { finishSelection() }
    }

    private func quickCapture() { sheet = .capture(CaptureDraft(listID: store.currentListID)) }

    private func ingest() {
        if store.drainCaptures() > 0, sheet == nil, !selecting, !isSearching { navigate(.inbox) }
        store.sync.start()
    }

    private func presentPendingRoute() {
        if let route = pendingRoute {
            pendingRoute = nil
            openRoute(route)
        }
    }

    private var overflowMenu: some View {
        Menu {
            destinations
            Button("Undo", systemImage: "arrow.uturn.backward") { store.undo() }.disabled(!store.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { store.redo() }.disabled(!store.canRedo)
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                ForEach(SortMode.allCases) { mode in
                    Button {
                        store.sortMode = mode
                    } label: {
                        Label(mode.title, systemImage: store.sortMode == mode ? "checkmark" : "")
                    }
                }
            }

            Menu("Filter", systemImage: "line.3.horizontal.decrease.circle") {
                ForEach(ReminderFilter.allCases) { filter in
                    Button {
                        store.filter = filter
                    } label: {
                        Label(filter.title, systemImage: store.filter == filter ? "checkmark" : "")
                    }
                }
            }

            Button("Calendar", systemImage: "calendar") {
                sheet = .calendar
            }
            Button("History", systemImage: "clock.arrow.circlepath") {
                sheet = .history
            }
            Button("Select tasks", systemImage: "checkmark.circle") { selecting = true }.disabled(rows.isEmpty)
            Button(store.isCompactView ? "Expanded view" : "Compact view", systemImage: "slider.horizontal.3") {
                store.isCompactView.toggle()
            }
            Button("Settings", systemImage: "gearshape") {
                sheet = .settings
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline.weight(.bold))
                .foregroundStyle(AppTheme.floatingButtonForeground)
                .frame(width: 42, height: 42)
                .background(AppTheme.floatingButtonBackground, in: Circle())
        }
    }

    @ViewBuilder
    private func sheetView(_ destination: AppSheet) -> some View {
        switch destination {
        case .capture(let draft):
            QuickCaptureSheet(draft: draft)
                .presentationDetents([.height(388), .large])
        case .schedule(let ids):
            ScrollView { TaskSchedulePicker(ids: ids) { finishSelection() } }
                .presentationDetents([.large])
        case .composer:
            AddReminderSheet()
                .environmentObject(store)
                .presentationDetents([.medium, .large])
        case .voice:
            VoiceCommandSheet()
                .environmentObject(store)
                .presentationDetents([.large])
        case .calendar:
            CalendarTimelineView()
                .environmentObject(store)
                .presentationDetents([.large])
        case .settings:
            SettingsView()
                .environmentObject(store)
                .presentationDetents([.large])
        case .lists:
            ListSelectorSheet()
                .environmentObject(store)
                .presentationDetents([.medium])
        case .history:
            HistoryView()
                .environmentObject(store)
                .presentationDetents([.large])
        case .detail(let id):
            ReminderDetailSheet(reminderID: id)
                .environmentObject(store)
                .presentationDetents([.large])
        }
    }

    private func handleDeepLink(_ url: URL) {
        let route = url.host ?? url.pathComponents.dropFirst().first ?? ""
        if route == "capture", sheet == nil {
            let values = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let title = values.first { $0.name == "title" }?.value ?? ""
            let address = TaskOrigin.webURL(values.first { $0.name == "url" }?.value)
            sheet = .capture(CaptureDraft(title: title.limit(500), origin: address.map { TaskOrigin(app: "Link", address: $0.absoluteString) }))
        } else { openRoute(route) }
    }

    private func handleLaunchRouteIfNeeded() {
        guard !didHandleLaunchRoute else { return }
        didHandleLaunchRoute = true

        if let route = AppIntentRoute.consumePendingRoute() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                openRoute(route)
            }
            return
        }

        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--route"),
              arguments.indices.contains(index + 1) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            openRoute(arguments[index + 1])
        }
    }

    private func openRoute(_ route: String) {
        guard sheet == nil else { pendingRoute = route; return }
        if let mode = AppViewMode(rawValue: route) { navigate(mode); return }
        switch route {
        case "capture": quickCapture()
        case "composer", "add":
            sheet = .composer
        case "voice":
            sheet = .voice
        case "calendar":
            sheet = .calendar
        case "settings":
            sheet = .settings
        case "lists":
            sheet = .lists
        case "history":
            sheet = .history
        default:
            break
        }
    }
}

struct CalendarTimelineView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate = Date()

    private let hours = Array(7...18)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    calendarHeader
                    timeline
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text("Calendar")
                        .font(.headline)
                }
            }
        }
    }

    private var calendarHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(DateText.monthTitle(selectedDate))
                    .font(.title3.weight(.bold))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                Spacer()
                Button {
                    selectedDate = Date()
                } label: {
                    Text("Today")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(AppTheme.cardBackground, in: Capsule())
                }
            }

            HStack(spacing: 12) {
                ForEach(dayStrip, id: \.self) { date in
                    Button {
                        selectedDate = date
                    } label: {
                        Text(DateText.calendarDay(date))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Calendar.current.isDate(date, inSameDayAs: selectedDate) ? AppTheme.primaryActionForeground : .secondary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Calendar.current.isDate(date, inSameDayAs: selectedDate) ? AppTheme.primaryActionBackground : .clear, in: Capsule())
                    }
                }
            }
        }
    }

    private var timeline: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(hours, id: \.self) { hour in
                    HStack(alignment: .top, spacing: 12) {
                        Text(hourLabel(hour))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .leading)
                        Rectangle()
                            .fill(Color(.separator).opacity(0.5))
                            .frame(height: 1)
                            .padding(.top, 8)
                    }
                    .frame(height: 72, alignment: .top)
                }
            }

            ForEach(remindersForSelectedDay) { reminder in
                calendarBlock(for: reminder)
            }

            if Calendar.current.isDateInToday(selectedDate) {
                currentTimeLine
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat(hours.count) * 72)
    }

    private var currentTimeLine: some View {
        let offset = yOffset(for: Date())
        return HStack(spacing: 8) {
            Spacer()
                .frame(width: 44)
            Rectangle()
                .fill(.primary.opacity(0.28))
                .frame(height: 1)
            Text(DateText.time(Date(), use24HourClock: store.settings.use24HourClock))
                .font(.caption2.weight(.bold))
                .foregroundStyle(AppTheme.primaryActionForeground)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(AppTheme.primaryActionBackground, in: Capsule())
        }
        .offset(y: offset)
    }

    private func calendarBlock(for reminder: Reminder) -> some View {
        let offset = yOffset(for: reminder.effectiveDueAt ?? selectedDate)
        let xOffset = reminder.isUrgent ? 58.0 : 132.0
        return VStack(alignment: .leading, spacing: 3) {
            Text(reminder.title)
                .font(.caption.weight(.bold))
                .lineLimit(1)
            if let dueAt = reminder.effectiveDueAt {
                Text("\(DateText.time(dueAt, use24HourClock: store.settings.use24HourClock))  \(reminder.subtasks.isEmpty ? "" : "\(reminder.completedSubtaskCount) of \(reminder.subtasks.count) done")")
                    .font(.caption2)
            }
            if reminder.hasOverdueFollowUps {
                Text(reminder.alertSummary)
                    .font(.caption2.weight(.semibold))
            }
        }
        .foregroundStyle(reminder.color.foreground)
        .padding(8)
        .frame(width: 142, alignment: .leading)
        .frame(minHeight: 54, alignment: .leading)
        .background(reminder.color.background, in: RoundedRectangle(cornerRadius: 8))
        .offset(x: xOffset, y: offset + 8)
    }

    private var dayStrip: [Date] {
        (-1...3).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }
    }

    private var remindersForSelectedDay: [Reminder] {
        store.calendarReminders.filter { reminder in
            guard let dueAt = reminder.effectiveDueAt else { return false }
            return Calendar.current.isDate(dueAt, inSameDayAs: selectedDate)
        }
    }

    private func yOffset(for date: Date) -> CGFloat {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = components.hour ?? 7
        let minute = components.minute ?? 0
        let clampedHour = min(max(hour, hours.first ?? 7), (hours.last ?? 18) + 1)
        return CGFloat(clampedHour - (hours.first ?? 7)) * 72 + CGFloat(minute) / 60 * 72
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return DateText.time(date, use24HourClock: store.settings.use24HourClock)
    }
}

struct ListSelectorSheet: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 0) {
                    ForEach(store.lists) { list in
                        Button {
                            store.toggleListVisibility(list)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: list.symbolName)
                                    .foregroundStyle(list.color.background)
                                    .frame(width: 34, height: 34)
                                    .background(list.color.background.opacity(0.20), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(list.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(list.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(store.count(for: list))")
                                    .foregroundStyle(.secondary)
                                Image(systemName: store.selectedListIDs.contains(list.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(.primary)
                            }
                            .padding(14)
                        }
                        .buttonStyle(.plain)
                        if list.id != store.lists.last?.id {
                            Divider()
                                .padding(.leading, 64)
                        }
                    }
                }
                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 12) {
                    Button("Show All") {
                        store.showAllLists()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(AppTheme.controlBackground, in: Capsule())

                    Button("Hide All") {
                        store.hideAllLists()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(AppTheme.cardBackground, in: Capsule())
                }
                .font(.subheadline.weight(.semibold))

                Spacer()
            }
            .padding(20)
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Lists")
                        .font(.headline)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if store.completedReminders.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 34, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("Completed reminders will appear here.")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 80)
                    } else {
                        ForEach(store.completedReminders) { reminder in
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reminder.title)
                                        .font(.headline)
                                    Text(reminder.completedAt.map { "Completed \(DateText.dueLine(for: $0, use24HourClock: store.settings.use24HourClock))" } ?? "Completed")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") {
                                    store.restore(reminder)
                                }
                                .font(.caption.weight(.semibold))
                            }
                            .padding(14)
                            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text("History")
                        .font(.headline)
                }
            }
        }
    }
}
