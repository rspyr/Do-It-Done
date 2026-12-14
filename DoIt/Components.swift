import SwiftUI

struct Pill: View {
    var title: String
    var systemImage: String?
    var isSelected = false
    var foreground: Color = .primary
    var background: Color = AppTheme.controlBackground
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
            .background(isSelected ? AppTheme.primaryActionBackground : background, in: Capsule())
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
