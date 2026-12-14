import SwiftUI
import AuthenticationServices
import CryptoKit

struct AppleAccountButton: View {
    @ObservedObject var sync: SyncController
    var enable = false
    @Environment(\.colorScheme) private var scheme
    @State private var nonce = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SignInWithAppleButton(.continue) { request in
                problem = nil
                let secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
                nonce = secret.map { String(format: "%02x", $0) }.joined()
                request.nonce = SyncTransport.digest(nonce)
            } onCompletion: { result in
                defer { nonce = "" }
                switch result {
                case .success(let authorization):
                    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                          nonce.count == 64 else {
                        problem = "Apple didn’t return an account. Try again."
                        return
                    }
                    sync.acceptApple(credential, nonce: nonce, enable: enable)
                case .failure(let error):
                    if (error as? ASAuthorizationError)?.code != .canceled {
                        problem = "Couldn’t sign in. Check your Apple Account and internet connection."
                    }
                }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .frame(height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .disabled(sync.connecting || sync.running)
            if sync.connecting { ProgressView("Connecting…").font(.caption) }
            if let error = problem ?? sync.message {
                Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct AppleAccountActions: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var sync: SyncController
    @State private var signingOut = false

    var body: some View {
        if store.settings.isSignedInWithApple {
            if sync.needsAppleConfirmation {
                Text("Confirm your Apple account once to sync the tasks already on this device.")
                    .font(.callout).foregroundStyle(.secondary)
                AppleAccountButton(sync: sync, enable: true)
            }
            Button("Sign out") { signingOut = true }
                .frame(maxWidth: .infinity).frame(height: 44)
                .background(AppTheme.controlBackground, in: AppTheme.card)
                .disabled(sync.connecting)
                .confirmationDialog("Sign out on this device?", isPresented: $signingOut, titleVisibility: .visible) {
                    Button("Sign out", role: .destructive) { sync.signOut() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This account’s tasks and alerts will be hidden. Sign back in to restore the local copy, including unsynced changes.")
                }
        } else {
            AppleAccountButton(sync: sync)
        }
    }
}

struct AccountSyncNotice: View {
    @ObservedObject var sync: SyncController
    @State private var dismissed = false
    var body: some View {
        if sync.needsAppleConfirmation && sync.automatic && !dismissed {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Sync your tasks", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { dismissed = true }.labelStyle(.iconOnly)
                }
                Text("Confirm your Apple account to keep this Inbox up to date on your devices.")
                    .font(.callout).foregroundStyle(.secondary)
                AppleAccountButton(sync: sync, enable: true)
            }.padding(16).background(AppTheme.cardBackground, in: AppTheme.card)
        }
    }
}

struct DeviceSyncRow: View {
    @ObservedObject var sync: SyncController
    private var subtitle: String {
        if sync.running || sync.connecting { return "Syncing…" }
        if sync.needsAppleConfirmation { return "Confirm your Apple account" }
        if sync.enabled { return sync.needsUpload || sync.message != nil ? "Sync pending" : "On · Automatic" }
        return sync.automatic ? "Sign in to sync automatically" : "Off on this device"
    }
    var body: some View {
        SettingsRow(title: "Device sync", subtitle: subtitle, systemImage: "arrow.triangle.2.circlepath") {
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
    }
}
