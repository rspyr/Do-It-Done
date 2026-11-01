import SwiftUI

enum AppSheet: Identifiable, Hashable {
    case composer
    case voice
    case calendar
    case settings
    case lists
    case history
    case detail(UUID)

    var id: String {
        switch self {
        case .composer:
            return "composer"
        case .voice:
            return "voice"
        case .calendar:
            return "calendar"
        case .settings:
            return "settings"
        case .lists:
            return "lists"
        case .history:
            return "history"
        case .detail(let id):
            return "detail-\(id.uuidString)"
        }
    }
}

struct ReminderListScreen: View {
    @EnvironmentObject private var store: ReminderStore
    @State private var sheet: AppSheet?
    @State private var isSearching = false
    @State private var didHandleLaunchRoute = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header

                        if isSearching {
                            searchField
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        if store.viewMode == .today {
                            emailPrompt
                        }

                        reminderList
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 112)
                }
                .background(AppTheme.screenBackground)

                floatingActions
                    .padding(.trailing, 20)
                    .padding(.bottom, 20)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: $sheet) { destination in
            sheetView(destination)
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onReceive(NotificationCenter.default.publisher(for: AppIntentRoute.notificationName)) { notification in
            guard let route = notification.object as? String else { return }
            openRoute(route)
        }
        .onAppear {
            handleLaunchRouteIfNeeded()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Picker("View", selection: $store.viewMode) {
                    ForEach(AppViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 214)

                Spacer()

                Button {
                    withAnimation(.snappy) {
                        isSearching.toggle()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.headline)
                        .frame(width: 42, height: 42)
                        .background(AppTheme.floatingButtonBackground, in: Circle())
                }
                .foregroundStyle(AppTheme.floatingButtonForeground)

                overflowMenu
            }

            Text(store.viewMode.title)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack {
                Text("\(store.visibleReminders.count) \(store.visibleReminders.count == 1 ? "reminder" : "reminders")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(AppTheme.controlBackground, in: Capsule())

                Spacer()

                Button {
                    sheet = .lists
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.stack.3d.up.fill")
                        Text("Lists")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.floatingButtonForeground)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(AppTheme.floatingButtonBackground, in: Capsule())
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search reminders, notes, and subtasks", text: $store.searchText)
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

            Button {} label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(12)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var reminderList: some View {
        if store.visibleReminders.isEmpty {
            emptyState
        } else {
            LazyVStack(spacing: store.isCompactView ? 10 : 14) {
                ForEach(store.visibleReminders) { reminder in
                    ReminderCard(reminder: reminder) {
                        sheet = .detail(reminder.id)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "checklist.unchecked")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Nothing needs your attention here.")
                .font(.headline)
            Button("Create reminder") {
                sheet = .composer
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.primaryActionForeground)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(AppTheme.primaryActionBackground, in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private var floatingActions: some View {
        HStack(spacing: 12) {
            Button {
                sheet = .voice
            } label: {
                Image(systemName: "mic.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.floatingButtonForeground)
                    .frame(width: 54, height: 54)
                    .background(AppTheme.floatingButtonBackground, in: Circle())
                    .shadow(color: .black.opacity(0.10), radius: 16, y: 8)
            }
            .accessibilityLabel("Create by voice")

            Button {
                sheet = .composer
            } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AppTheme.floatingButtonForeground)
                    .frame(width: 58, height: 58)
                    .background(AppTheme.floatingButtonBackground, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
            }
            .accessibilityLabel("Create reminder")
        }
    }

    private var overflowMenu: some View {
        Menu {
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
            Button("Select reminders", systemImage: "checkmark.circle") {}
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
        openRoute(route)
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
        switch route {
        case "today":
            store.viewMode = .today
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
