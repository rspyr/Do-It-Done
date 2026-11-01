import SwiftUI
import UIKit
import AuthenticationServices

enum SettingsSheet: Identifiable {
    case calendar
    case emails
    case automation
    case subscription

    var id: String {
        switch self {
        case .calendar: return "calendar"
        case .emails: return "emails"
        case .automation: return "automation"
        case .subscription: return "subscription"
        }
    }
}

final class AppleSignInCoordinator: NSObject, ObservableObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    enum ScopeMode {
        case accountOnly
        case profile
    }

    @Published private(set) var isSigningIn = false
    private var completion: ((Result<ASAuthorization, Error>) -> Void)?

    func signIn(scopeMode: ScopeMode = .accountOnly, completion: @escaping (Result<ASAuthorization, Error>) -> Void) {
        guard !isSigningIn else { return }
        self.completion = completion
        isSigningIn = true

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedOperation = .operationLogin
        if scopeMode == .profile {
            request.requestedScopes = [.fullName, .email]
        }

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        finish(.success(authorization))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(.failure(error))
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        isSigningIn = false
        completion?(result)
        completion = nil
    }
}

struct AppleSignInControl: UIViewRepresentable {
    var style: ASAuthorizationAppleIDButton.Style
    var action: () -> Void

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: style)
        button.cornerRadius = 8
        button.addTarget(context.coordinator, action: #selector(Coordinator.didTap), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func didTap() {
            action()
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var appleSignIn = AppleSignInCoordinator()
    @State private var sheet: SettingsSheet?
    @State private var signInError: String?
    @State private var notificationTestMessage: String?
    @State private var isSchedulingNotificationTest = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    accountSection
                    subscriptionSection
                    integrationsSection
                    appSection
                    automationSection
                    aboutSection
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.headline)
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .calendar:
                CalendarSetupView()
                    .environmentObject(store)
                    .presentationDetents([.large])
            case .emails:
                EmailSetupView()
                    .environmentObject(store)
                    .presentationDetents([.medium])
            case .automation:
                AutomationSettingsView()
                    .environmentObject(store)
                    .presentationDetents([.large])
            case .subscription:
                SubscriptionView()
                    .presentationDetents([.medium])
            }
        }
    }

    private var accountSection: some View {
        SectionPanel(title: "Account") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Image("BrandIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.settings.isSignedInWithApple ? store.settings.accountDisplayName : "Create your account")
                            .font(.subheadline.weight(.semibold))
                        Text(store.settings.isSignedInWithApple ? "Cloud sync, backup, API, and MCP access are unlocked." : "Sign in with Apple to enable cloud sync, backup, API, and MCP access.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let signInError {
                    Text(signInError)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }

                if store.settings.isSignedInWithApple {
                    Button {
                        store.updateSettings {
                            $0.appleUserIdentifier = nil
                            $0.appleAccountEmail = nil
                            $0.appleAccountName = nil
                            $0.apiAccessEnabled = false
                            $0.mcpAccessEnabled = false
                            $0.voiceAutoCreateEnabled = false
                            $0.syncStatus = "Local only"
                            $0.automationLastEvent = "Signed out"
                        }
                    } label: {
                        Text("Sign out")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                } else {
                    ZStack {
                        AppleSignInControl(style: store.settings.appearance == .dark ? .white : .black) {
                            signInError = nil
                            appleSignIn.signIn(scopeMode: .accountOnly) { result in
                                handleAppleSignIn(result)
                            }
                        }
                        .allowsHitTesting(!appleSignIn.isSigningIn)

                        if appleSignIn.isSigningIn {
                            ProgressView()
                                .controlSize(.regular)
                                .tint(store.settings.appearance == .dark ? .black : .white)
                        }
                    }
                    .frame(height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(14)
        }
    }

    private var subscriptionSection: some View {
        SectionPanel(title: "Subscription") {
            Button {
                sheet = .subscription
            } label: {
                SettingsRow(title: "Subscription", subtitle: nil, systemImage: "creditcard") {
                    HStack {
                        Text("Free Plan")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            SettingsRow(title: "Restore subscriptions", subtitle: nil, systemImage: "arrow.clockwise.circle") {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var integrationsSection: some View {
        SectionPanel(title: "Integrations") {
            Button {
                sheet = .calendar
            } label: {
                SettingsRow(title: "Calendars", subtitle: nil, systemImage: "calendar") {
                    HStack {
                        Text(store.settings.calendarIntegrationEnabled ? "On" : "Off")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(AppTheme.controlBackground, in: Capsule())
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            DividerLine()
            Button {
                sheet = .emails
            } label: {
                SettingsRow(title: "Emails", subtitle: nil, systemImage: "envelope") {
                    HStack {
                        Text(store.settings.emailIntegrationEnabled ? "On" : "Off")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(AppTheme.controlBackground, in: Capsule())
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var appSection: some View {
        SectionPanel(title: "App") {
            SettingsRow(title: "Appearance", subtitle: "Choose the app theme.", systemImage: "circle.lefthalf.filled") {
                Picker("Appearance", selection: appearanceBinding) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 142)
            }
            DividerLine()
            Toggle(isOn: $store.settings.notificationsEnabled) {
                Label("Notifications", systemImage: "bell")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
            .onChange(of: store.settings.notificationsEnabled) { _, _ in
                store.rescheduleAll()
            }
            DividerLine()
            SettingsRow(
                title: "Test alert",
                subtitle: notificationTestMessage ?? "Sends a device notification in 5 seconds.",
                systemImage: "bell.badge"
            ) {
                Button {
                    sendNotificationTest()
                } label: {
                    HStack(spacing: 6) {
                        if isSchedulingNotificationTest {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.caption.weight(.bold))
                        }
                        Text(isSchedulingNotificationTest ? "Sending" : "Test")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(isSchedulingNotificationTest)
                .accessibilityLabel("Send test alert")
            }
            DividerLine()
            SettingsRow(title: "Sync across devices", subtitle: nil, systemImage: "icloud") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.settings.isSignedInWithApple ? .green : .gray)
                        .frame(width: 7, height: 7)
                    Text(store.settings.isSignedInWithApple ? store.settings.syncStatus : "Sign in required")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            DividerLine()
            SettingsRow(title: "Accent color", subtitle: nil, systemImage: "paintpalette") {
                Text("Default")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            DividerLine()
            Toggle(isOn: $store.settings.hapticsEnabled) {
                Label("Haptic feedback", systemImage: "dot.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
            DividerLine()
            Toggle(isOn: $store.settings.shakeToUndoEnabled) {
                Label("Shake to undo", systemImage: "arrow.uturn.backward.circle")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
            DividerLine()
            Toggle(isOn: $store.settings.use24HourClock) {
                Label("24-hour clock", systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
            }
            .appSwitchTint()
            .padding(14)
        }
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { store.settings.appearance },
            set: { appearance in
                store.updateSettings { $0.appearance = appearance }
            }
        )
    }

    private func sendNotificationTest() {
        guard !isSchedulingNotificationTest else { return }
        isSchedulingNotificationTest = true
        notificationTestMessage = "Scheduling test alert..."

        Task {
            let didSchedule = await store.sendTestNotification()
            await MainActor.run {
                isSchedulingNotificationTest = false
                notificationTestMessage = didSchedule
                    ? "Check your device in 5 seconds."
                    : "Notifications are blocked in iOS Settings."
            }
        }
    }

    private var automationSection: some View {
        SectionPanel(title: "Automation & API") {
            Button {
                if store.settings.isSignedInWithApple {
                    sheet = .automation
                } else {
                    store.setExternalWriteNote("Sign in with Apple required for API and MCP access")
                }
            } label: {
                SettingsRow(title: "API and MCP access", subtitle: automationSubtitle, systemImage: "terminal") {
                    HStack(spacing: 8) {
                        Text(automationBadgeTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(AppTheme.controlBackground, in: Capsule())
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var automationSubtitle: String {
        guard store.settings.isSignedInWithApple else {
            return "Sign in required for cloud sync and external access"
        }
        if store.settings.apiAccessEnabled || store.settings.mcpAccessEnabled {
            return "Connection details ready"
        }
        return store.lastAutomationEvent
    }

    private var automationBadgeTitle: String {
        guard store.settings.isSignedInWithApple else { return "Locked" }
        return store.settings.apiAccessEnabled || store.settings.mcpAccessEnabled ? "On" : "Off"
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                signInError = "Apple sign-in did not return an account."
                return
            }
            signInError = nil
            store.updateSettings {
                $0.appleUserIdentifier = credential.user
                if let email = credential.email {
                    $0.appleAccountEmail = email
                }
                let formattedName = PersonNameComponentsFormatter().string(from: credential.fullName ?? PersonNameComponents())
                if !formattedName.isEmpty {
                    $0.appleAccountName = formattedName
                }
                $0.syncStatus = "Cloud ready"
                $0.automationLastEvent = "Signed in with Apple"
            }
        case .failure(let error):
            signInError = appleSignInMessage(for: error)
        }
    }

    private func appleSignInMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == "com.apple.AuthenticationServices.AuthorizationError",
           let code = ASAuthorizationError.Code(rawValue: nsError.code) {
            switch code {
            case .canceled:
                return "Apple stopped sign-in before returning an account. Try again, and make sure this iPhone is signed into iCloud."
            case .failed:
                return "Apple sign-in failed on this device. Check iCloud sign-in and try again."
            case .invalidResponse:
                return "Apple returned an incomplete sign-in response. Try again."
            case .notHandled:
                return "Apple sign-in was not handled by iOS. Restart the app and try again."
            case .unknown:
                return "Apple sign-in could not complete. Try again in a moment."
            @unknown default:
                return "Apple sign-in could not complete. Try again in a moment."
            }
        }

        return error.localizedDescription
    }

    private var aboutSection: some View {
        SectionPanel(title: "About") {
            SettingsRow(title: "Share feedback", subtitle: nil, systemImage: "text.bubble") {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            DividerLine()
            SettingsRow(title: "Support", subtitle: nil, systemImage: "questionmark.circle") {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            DividerLine()
            SettingsRow(title: "Terms of Use", subtitle: nil, systemImage: "doc.text") {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            DividerLine()
            SettingsRow(title: "Privacy Policy", subtitle: nil, systemImage: "hand.raised") {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            DividerLine()
            SettingsRow(title: "Do It Done for iOS", subtitle: nil, systemImage: "app.badge") {
                Text(appVersionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var appVersionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version) (\(build))"
    }
}

struct CalendarSetupView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("See reminders in your calendar")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Choose a destination calendar and new reminders can appear there automatically.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                calendarPreview

                Spacer()

                Button {
                    store.settings.calendarIntegrationEnabled = true
                    store.setExternalWriteNote("Calendar sync waiting for Google OAuth credentials")
                    dismiss()
                } label: {
                    HStack {
                        Text("Enable Calendar sync")
                        Image(systemName: "arrow.right.circle.fill")
                    }
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryActionForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppTheme.primaryActionBackground, in: Capsule())
                }
            }
            .padding(24)
            .background(AppTheme.elevatedBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Calendars").font(.headline) }
            }
        }
    }

    private var calendarPreview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SUN")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text("9")
                        .font(.title.weight(.bold))
                }
                Spacer()
                Image(systemName: "calendar")
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 12) {
                Text("9:00")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Register by Monday")
                        .font(.headline)
                    Text("Do It Done")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.cardStroke))
    }
}

struct EmailSetupView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Turn emails into reminders")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("Do It Done will connect to Gmail, find action items, and create reviewable reminder drafts.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                SectionPanel(title: "Import behavior") {
                    SettingsRow(title: "Draft suggestions", subtitle: "Recommended until you trust the automation.", systemImage: "sparkles") {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    DividerLine()
                    SettingsRow(title: "Source links", subtitle: "Imported reminders keep a link back to the original email.", systemImage: "link") {
                        EmptyView()
                    }
                }

                Spacer()

                Button {
                    store.settings.emailIntegrationEnabled = true
                    store.setExternalWriteNote("Email setup waiting for Google OAuth credentials")
                    dismiss()
                } label: {
                    Text("Prepare Gmail setup")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.primaryActionForeground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(AppTheme.primaryActionBackground, in: Capsule())
                }
            }
            .padding(24)
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Emails").font(.headline) }
            }
        }
    }
}

struct AutomationSettingsView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var copiedID: String?

    private let backendDirectory = "/Users/aaronmakhoffman/Documents/Codex Projects/Do It/Backend"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionPanel(title: "Access") {
                        Toggle(isOn: settingBinding(\.apiAccessEnabled)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("API access")
                                    .font(.subheadline.weight(.semibold))
                                Text("Allow trusted clients to read, create, update, snooze, complete, and delete reminders.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .appSwitchTint()
                        .padding(14)
                        DividerLine()
                        Toggle(isOn: settingBinding(\.mcpAccessEnabled)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("MCP server")
                                    .font(.subheadline.weight(.semibold))
                                Text("Expose reminder tools to AI clients using scoped access.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .appSwitchTint()
                        .padding(14)
                        DividerLine()
                        Toggle(isOn: settingBinding(\.voiceAutoCreateEnabled)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Voice apply")
                                    .font(.subheadline.weight(.semibold))
                                Text("Let voice commands translate and write reminders through the same API contract.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .appSwitchTint()
                        .padding(14)
                    }

                    SectionPanel(title: "Connection") {
                        backendURLRow
                        DividerLine()
                        ConnectionValueRow(
                            title: "API key",
                            subtitle: "Use as Bearer token",
                            value: store.settings.apiToken,
                            systemImage: "key.fill",
                            copied: copiedID == "api-key",
                            onCopy: { copy(store.settings.apiToken, id: "api-key") }
                        )
                        DividerLine()
                        ConnectionValueRow(
                            title: "MCP URL",
                            subtitle: "HTTP endpoint for AI clients",
                            value: mcpURL,
                            systemImage: "point.3.connected.trianglepath.dotted",
                            copied: copiedID == "mcp-url",
                            onCopy: { copy(mcpURL, id: "mcp-url") }
                        )
                        DividerLine()
                        ConnectionValueRow(
                            title: "MCP command",
                            subtitle: "Use when a client asks for stdio",
                            value: store.settings.mcpServerCommand,
                            systemImage: "terminal",
                            copied: copiedID == "mcp-command",
                            onCopy: { copy(store.settings.mcpServerCommand, id: "mcp-command") }
                        )
                    }

                    if isLocalBackendURL {
                        SectionPanel(title: "Start local backend") {
                            ConnectionValueRow(
                                title: "Server command",
                                subtitle: "Run this on your Mac before connecting tools",
                                value: startCommand,
                                systemImage: "play.circle",
                                copied: copiedID == "start-command",
                                onCopy: { copy(startCommand, id: "start-command") }
                            )
                            DividerLine()
                            SettingsRow(title: "REST reminders", subtitle: remindersURL, systemImage: "network") {
                                CopyMiniButton(copied: copiedID == "reminders-url") {
                                    copy(remindersURL, id: "reminders-url")
                                }
                            }
                            DividerLine()
                            SettingsRow(title: "Voice apply", subtitle: voiceApplyURL, systemImage: "waveform") {
                                CopyMiniButton(copied: copiedID == "voice-url") {
                                    copy(voiceApplyURL, id: "voice-url")
                                }
                            }
                        }
                    } else {
                        SectionPanel(title: "Hosted backend") {
                            SettingsRow(title: "Server", subtitle: "Managed by the \(BackendConfiguration.environmentName) build configuration.", systemImage: "server.rack") {
                                Text("Hosted")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            DividerLine()
                            SettingsRow(title: "REST reminders", subtitle: remindersURL, systemImage: "network") {
                                CopyMiniButton(copied: copiedID == "reminders-url") {
                                    copy(remindersURL, id: "reminders-url")
                                }
                            }
                            DividerLine()
                            SettingsRow(title: "Voice apply", subtitle: voiceApplyURL, systemImage: "waveform") {
                                CopyMiniButton(copied: copiedID == "voice-url") {
                                    copy(voiceApplyURL, id: "voice-url")
                                }
                            }
                        }
                    }

                    SectionPanel(title: "Security") {
                        SettingsRow(title: "Regenerate API key", subtitle: "Old clients will need the new key.", systemImage: "arrow.clockwise") {
                            Button {
                                store.updateSettings {
                                    $0.apiToken = AppSettings.generateAPIToken()
                                    $0.automationLastEvent = "API key regenerated"
                                }
                            } label: {
                                Text("Regenerate")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppTheme.primaryActionForeground)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(AppTheme.primaryActionBackground, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    SectionPanel(title: "Audit") {
                        SettingsRow(title: "Last external write", subtitle: store.lastAutomationEvent, systemImage: "clock.arrow.circlepath") {
                            EmptyView()
                        }
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) { Text("Automation").font(.headline) }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .onChange(of: store.settings.apiAccessEnabled) { _, enabled in
                store.setExternalWriteNote(enabled ? "API access enabled" : "API access turned off")
            }
            .onChange(of: store.settings.mcpAccessEnabled) { _, enabled in
                store.setExternalWriteNote(enabled ? "MCP access enabled" : "MCP access turned off")
            }
        }
    }

    private var backendURLRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "link")
                .font(.body.weight(.semibold))
                .frame(width: 24)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Backend URL")
                        .font(.subheadline.weight(.semibold))
                    Text(store.settings.usesCustomAPIBaseURL ? "Custom" : BackendConfiguration.environmentName)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(store.settings.usesCustomAPIBaseURL ? AppTheme.primaryActionForeground : .secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(store.settings.usesCustomAPIBaseURL ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Capsule())
                }

                if store.settings.usesCustomAPIBaseURL {
                    TextField(AppSettings.defaultAPIBaseURL, text: settingBinding(\.apiBaseURL))
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text(apiBaseURL)
                        .font(.caption.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 8))
                }

                Toggle(isOn: customBackendBinding) {
                    Text("Use custom URL")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .appSwitchTint()

                Text(store.settings.usesCustomAPIBaseURL ? "Use this for a Mac LAN address or temporary staging server." : "Release and TestFlight builds follow the hosted backend automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            CopyMiniButton(copied: copiedID == "api-base-url") {
                copy(apiBaseURL, id: "api-base-url")
            }
            .padding(.top, 28)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var apiBaseURL: String {
        BackendConfiguration.normalizedURL(store.settings.resolvedAPIBaseURL)
    }

    private var remindersURL: String {
        "\(apiBaseURL)/v1/reminders"
    }

    private var voiceApplyURL: String {
        "\(apiBaseURL)/v1/voice/apply"
    }

    private var mcpURL: String {
        "\(apiBaseURL)/mcp"
    }

    private var isLocalBackendURL: Bool {
        let lowercased = apiBaseURL.lowercased()
        return lowercased.contains("localhost")
            || lowercased.contains("127.0.0.1")
            || lowercased.contains(".local")
            || lowercased.contains("://10.")
            || lowercased.contains("://192.168.")
            || lowercased.range(of: #"://172\.(1[6-9]|2[0-9]|3[0-1])\."#, options: .regularExpression) != nil
    }

    private var startCommand: String {
        "cd \"\(backendDirectory)\" && DOIT_API_TOKEN=\(store.settings.apiToken) npm run api"
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.updateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private var customBackendBinding: Binding<Bool> {
        Binding(
            get: { store.settings.usesCustomAPIBaseURL },
            set: { isCustom in
                store.updateSettings {
                    $0.usesCustomAPIBaseURL = isCustom
                    $0.apiBaseURL = isCustom ? $0.resolvedAPIBaseURL : AppSettings.defaultAPIBaseURL
                    $0.automationLastEvent = isCustom ? "Custom backend URL enabled" : "Automatic backend URL restored"
                }
            }
        )
    }

    private func copy(_ value: String, id: String) {
        UIPasteboard.general.string = value
        copiedID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copiedID == id {
                copiedID = nil
            }
        }
    }
}

private struct ConnectionValueRow: View {
    var title: String
    var subtitle: String
    var value: String
    var systemImage: String
    var copied: Bool
    var onCopy: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 24)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.82)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 8))
            }

            CopyMiniButton(copied: copied, action: onCopy)
                .padding(.top, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

private struct CopyMiniButton: View {
    var copied: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.caption.weight(.bold))
                .foregroundStyle(copied ? AppTheme.primaryActionForeground : .primary)
                .frame(width: 32, height: 32)
                .background(copied ? AppTheme.primaryActionBackground : AppTheme.controlBackground, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : "Copy")
    }
}

struct SubscriptionView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "infinity.circle.fill")
                    .font(.system(size: 48))
                Text("You've got 1 reminder left")
                    .font(.title2.weight(.bold))
                Text("Upgrade any time to unlock unlimited reminders with a 30-day trial.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Not now") {
                        dismiss()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AppTheme.controlBackground, in: Capsule())

                    Button("See Pro") {
                        dismiss()
                    }
                    .foregroundStyle(AppTheme.primaryActionForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AppTheme.primaryActionBackground, in: Capsule())
                }
                .font(.subheadline.weight(.bold))
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close") { dismiss() } }
            }
        }
    }
}
