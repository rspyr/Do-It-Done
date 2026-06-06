import SwiftUI

extension ReminderColor {
    var background: Color {
        switch self {
        case .none:
            return AppTheme.cardBackground
        case .white:
            return .white
        case .charcoal:
            return Color(red: 0.12, green: 0.13, blue: 0.15)
        case .navy:
            return Color(red: 0.09, green: 0.11, blue: 0.20)
        case .green:
            return Color(red: 0.10, green: 0.43, blue: 0.28)
        case .indigo:
            return Color(red: 0.24, green: 0.22, blue: 0.62)
        case .purple:
            return Color(red: 0.40, green: 0.18, blue: 0.53)
        case .teal:
            return Color(red: 0.08, green: 0.48, blue: 0.46)
        case .blue:
            return Color(red: 0.23, green: 0.53, blue: 0.89)
        case .red:
            return Color(red: 0.82, green: 0.28, blue: 0.34)
        case .gray:
            return Color(red: 0.53, green: 0.58, blue: 0.61)
        case .pastelBlue:
            return Color(red: 0.78, green: 0.88, blue: 0.98)
        case .pastelLavender:
            return Color(red: 0.84, green: 0.80, blue: 0.96)
        case .pastelMint:
            return Color(red: 0.79, green: 0.93, blue: 0.87)
        case .pastelPeach:
            return Color(red: 0.97, green: 0.82, blue: 0.70)
        case .pastelGreen:
            return Color(red: 0.82, green: 0.93, blue: 0.76)
        case .pastelPink:
            return Color(red: 0.94, green: 0.76, blue: 0.88)
        case .pastelYellow:
            return Color(red: 0.98, green: 0.89, blue: 0.56)
        case .pastelSage:
            return Color(red: 0.78, green: 0.88, blue: 0.72)
        case .pastelSlate:
            return Color(red: 0.79, green: 0.85, blue: 0.90)
        case .pastelLilac:
            return Color(red: 0.88, green: 0.80, blue: 0.93)
        case .pastelCoral:
            return Color(red: 0.95, green: 0.72, blue: 0.68)
        case .pastelSand:
            return Color(red: 0.88, green: 0.82, blue: 0.70)
        }
    }

    var foreground: Color {
        switch self {
        case .charcoal, .navy, .green, .indigo, .purple, .teal, .blue, .red:
            return .white
        case .white, .pastelBlue, .pastelLavender, .pastelMint, .pastelPeach, .pastelGreen, .pastelPink, .pastelYellow, .pastelSage, .pastelSlate, .pastelLilac, .pastelCoral, .pastelSand:
            return .black
        default:
            return Color(.label)
        }
    }

    static var solidPalette: [ReminderColor] {
        [.charcoal, .navy, .green, .indigo, .purple, .teal, .blue, .red, .gray]
    }

    static var pastelPalette: [ReminderColor] {
        [.pastelBlue, .pastelLavender, .pastelMint, .pastelPeach, .pastelGreen, .pastelPink, .pastelYellow, .pastelSage, .pastelSlate, .pastelLilac, .pastelCoral, .pastelSand]
    }
}

enum DateText {
    static func dueLine(for date: Date?, use24HourClock: Bool = false) -> String {
        guard let date else { return "No deadline" }
        let calendar = Calendar.current
        let time = timeFormatter(use24HourClock: use24HourClock).string(from: date)
        if calendar.isDateInToday(date) {
            let minutes = Int(date.timeIntervalSinceNow / 60)
            if minutes >= 0, minutes < 60 {
                return "In \(max(minutes, 1))m - \(time)"
            }
            return "Today - \(time)"
        }
        if calendar.isDateInTomorrow(date) {
            return "Tomorrow - \(time)"
        }
        return "\(dateFormatter.string(from: date)) - \(time)"
    }

    static func calendarDay(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    static func monthTitle(_ date: Date) -> String {
        monthFormatter.string(from: date)
    }

    static func time(_ date: Date, use24HourClock: Bool = false) -> String {
        timeFormatter(use24HourClock: use24HourClock).string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private static func timeFormatter(use24HourClock: Bool) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = use24HourClock ? "HH:mm" : "h:mm a"
        return formatter
    }
}

struct Pill: View {
    var title: String
    var systemImage: String?
    var isSelected = false
    var foreground: Color = .primary
    var action: (() -> Void)?

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? AppTheme.primaryActionForeground : foreground)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(isSelected ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SectionPanel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .padding(.horizontal, 4)
            }
            VStack(spacing: 0) {
                content
            }
            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct SettingsRow<Accessory: View>: View {
    var title: String
    var subtitle: String?
    var systemImage: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 24)
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct DividerLine: View {
    var body: some View {
        Divider()
            .padding(.leading, 54)
    }
}

extension View {
    func appSwitchTint() -> some View {
        tint(AppTheme.switchTint)
    }
}

struct ReminderCard: View {
    @EnvironmentObject private var store: ReminderStore
    var reminder: Reminder
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 10) {
                completionButton
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: store.isCompactView ? 4 : 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(reminder.title)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(reminder.color.foreground)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Menu {
                            Button("Snooze 1 hour", systemImage: "clock.badge") {
                                store.snooze(reminder, duration: 60 * 60)
                            }
                            Button("Complete", systemImage: "checkmark.circle") {
                                store.complete(reminder)
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                store.delete(reminder)
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(reminder.color.foreground.opacity(0.74))
                                .frame(width: 28, height: 24)
                        }
                        .buttonStyle(.plain)
                    }

                    if !store.isCompactView {
                        metaRows
                    } else {
                        HStack(spacing: 8) {
                            Label(DateText.dueLine(for: reminder.effectiveDueAt, use24HourClock: store.settings.use24HourClock), systemImage: "clock")
                            if reminder.isUrgent {
                                Image(systemName: "alarm.fill")
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(reminder.color.foreground.opacity(0.82))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(reminder.color.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(AppTheme.cardStroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var completionButton: some View {
        Button {
            store.complete(reminder)
        } label: {
            Image(systemName: reminder.status == .completed ? "checkmark.circle.fill" : "circle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(reminder.status == .completed ? .black : reminder.color.foreground.opacity(0.72))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Complete \(reminder.title)")
    }

    private var metaRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "clock")
                Text(DateText.dueLine(for: reminder.effectiveDueAt, use24HourClock: store.settings.use24HourClock))
                if reminder.isUrgent {
                    Image(systemName: "alarm.fill")
                        .accessibilityLabel("Urgent alarm")
                }
            }

            if reminder.repeatRule.isRepeating {
                HStack(spacing: 7) {
                    Image(systemName: "repeat")
                    Text(reminder.repeatRule.displayTitle)
                }
            }

            if !reminder.subtasks.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "list.bullet")
                    Text("\(reminder.completedSubtaskCount) of \(reminder.subtasks.count) done")
                }
            }

            if reminder.hasOverdueFollowUps {
                HStack(spacing: 7) {
                    Image(systemName: "bell.and.waves.left.and.right")
                    Text(reminder.alertSummary)
                }
            }

            if !reminder.notes.isEmpty {
                Text(reminder.notes)
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(reminder.color.foreground.opacity(0.78))
                    .padding(.top, 2)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(reminder.color.foreground.opacity(0.82))
    }

    private var accessibilityLabel: String {
        var parts = [reminder.title]
        if let due = reminder.effectiveDueAt {
            parts.append(DateText.dueLine(for: due, use24HourClock: store.settings.use24HourClock))
        }
        if reminder.isUrgent {
            parts.append("Urgent alarm")
        }
        if !reminder.subtasks.isEmpty {
            parts.append("\(reminder.completedSubtaskCount) of \(reminder.subtasks.count) subtasks complete")
        }
        return parts.joined(separator: ", ")
    }
}

struct ColorSwatchGrid: View {
    @Binding var selection: ReminderColor

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            swatchRow(title: "General", colors: [.none, .white])
            swatchRow(title: "Solid", colors: ReminderColor.solidPalette)
            swatchRow(title: "Pastel", colors: ReminderColor.pastelPalette)
        }
    }

    private func swatchRow(title: String, colors: [ReminderColor]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 12), count: 6), alignment: .leading, spacing: 12) {
                ForEach(colors) { color in
                    Button {
                        selection = color
                    } label: {
                        Circle()
                            .fill(color.background)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(AppTheme.cardStroke, lineWidth: 1))
                            .overlay {
                                if selection == color {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(color.foreground)
                                }
                            }
                    }
                    .accessibilityLabel(color.displayName)
                }
            }
        }
    }
}
