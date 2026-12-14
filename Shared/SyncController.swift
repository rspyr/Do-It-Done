import Foundation
import Security
import Combine
#if os(iOS)
import AuthenticationServices
#endif

enum PairingVault {
    static var service: String { (Bundle.main.bundleIdentifier ?? "DoItDone") + ".device-pairing.v1" }
    private static func query(_ account: String?) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account ?? "Device Sync", kSecAttrSynchronizable as String: false]
    }

    static func current(_ account: String? = nil) throws -> PairingKey? {
        var lookup = query(account)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data, let key = PairingKey(String(decoding: data, as: UTF8.self)) else {
            throw MirrorError.storage
        }
        return key
    }

    static func install(_ key: PairingKey, account: String? = nil) throws {
        if let existing = try current(account) {
            guard existing == key else { throw MirrorError.changed }
            return
        }
        var record = query(account)
        record[kSecValueData as String] = Data(key.text.utf8)
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw MirrorError.storage }
    }

    static func remove(_ account: String? = nil) throws {
        let result = SecItemDelete(query(account) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw MirrorError.storage }
    }

    #if os(macOS)
    /// Local setup via a private pipe. Never pass the key in command arguments or user defaults.
    static func handleSetup() {
        if CommandLine.arguments.contains("--install-device-key") {
            guard isatty(STDIN_FILENO) == 0,
                  let raw = try? FileHandle.standardInput.readToEnd(), let key = PairingKey(String(decoding: raw, as: UTF8.self))
            else { exit(2) }
            do { try install(key); exit(0) } catch { exit(3) }
        }
        if CommandLine.arguments.contains("--verify-device-key") {
            do { exit(try current() == nil ? 1 : 0) } catch { exit(2) }
        }
        if CommandLine.arguments.contains("--verify-device-link") {
            guard let key = try? current(), let link = SyncRelay.discover() else { exit(1) }
            exit(link.key == key.text ? 0 : 2)
        }
    }
    #endif
}

@MainActor
final class SyncController: ObservableObject {
    private weak var store: ReminderStore?
    private var job: Task<Void, Never>?
    private var delay: Task<Void, Never>?
    private var lastAttempt: ContinuousClock.Instant?
    private var generation = UUID()
    private var publishedIdentity: String?
    private var checkedSubject: String?
    var canUseCode: Bool { checkedSubject != nil }
    @Published private(set) var enabled = false
    @Published private(set) var running = false
    @Published private(set) var message: String?
    @Published private(set) var paired = false
    @Published private(set) var needsUpload = false
    @Published private(set) var needsAppleConfirmation = false
    @Published private(set) var connecting = false
    @Published private(set) var relayUnavailable = false

    init(store: ReminderStore) { self.store = store }

    var account: String? {
        store?.settings.appleUserIdentifier?.nonEmpty.map(SyncTransport.digest)
    }
    private var flag: String { "deviceMirrorEnabled." + (account ?? "local") }
    var automatic: Bool { UserDefaults.standard.object(forKey: flag) as? Bool ?? true }

    func refreshPairing() {
        do { paired = try PairingVault.current(account) != nil }
        catch { message = MirrorError.storage.localizedDescription }
    }

    func localKey() -> PairingKey? { try? PairingVault.current(account) }

    /// No timer. App activation, an explicit refresh or a committed local edit are
    /// the only reasons to sync. Ignore duplicate activation events on launch.
    func start() {
        guard automatic, !running, !connecting, let store, !store.recoveryNeeded else { return }
        if let lastAttempt, lastAttempt.duration(to: .now) < .seconds(15), !needsUpload { return }
        #if os(iOS)
        guard let subject = store.settings.appleUserIdentifier?.nonEmpty else { return }
        if checkedSubject != subject {
            let run = generation
            connecting = true
            job = Task { [weak self] in
                guard let self else { return }
                let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: subject)
                guard run == self.generation, self.store?.settings.appleUserIdentifier == subject else { return }
                self.connecting = false
                guard state == .authorized else {
                    self.needsAppleConfirmation = true
                    self.enabled = false
                    return
                }
                self.checkedSubject = subject
                self.connectExisting()
            }
            return
        }
        #endif
        connectExisting()
    }

    private func connectExisting() {
        do {
            if let local = try PairingVault.current(account) {
                try activate(local)
            } else if let linked = SyncRelay.discover()?.matching(account) {
                try activate(linked)
            } else {
                #if os(iOS)
                needsAppleConfirmation = account != nil
                #endif
            }
        } catch { message = error.localizedDescription }
    }

    private func activate(_ key: PairingKey) throws {
        if let ledger = store?.syncLedger, key.identity != ledger.identity { throw MirrorError.changed }
        try PairingVault.install(key, account: account)
        paired = true
        enabled = true
        needsAppleConfirmation = false
        if publishedIdentity != key.identity {
            relayUnavailable = !SyncRelay.publish(key, account: account)
            if !relayUnavailable { publishedIdentity = key.identity }
        }
        sync()
    }

    #if os(iOS)
    func acceptApple(_ credential: ASAuthorizationAppleIDCredential, nonce: String, enable: Bool) {
        guard !connecting, !running, let store, !store.recoveryNeeded else { return }
        let subject = credential.user
        guard !subject.isEmpty, let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            message = "Apple couldn’t confirm this account. Please try again."
            return
        }
        if let existing = store.settings.appleUserIdentifier, !existing.isEmpty && existing != subject {
            message = "Sign out before connecting a different Apple account."
            return
        }
        let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }?.nonEmpty
        let email = credential.email
        let digest = SyncTransport.digest(subject)
        let run = generation
        connecting = true
        message = nil
        job = Task { [weak self] in
            guard let self else { return }
            defer { if run == self.generation { self.connecting = false } }
            do {
                let key: PairingKey
                if let local = try PairingVault.current(digest) { key = local }
                else if let link = SyncRelay.discover()?.matching(digest) { key = link }
                else { key = try await SyncTransport.signIn(token: token, nonce: nonce, subject: subject) }
                try Task.checkCancellation()
                guard run == self.generation else { return }
                guard store.openAccount(subject: subject, name: name, email: email, identity: key.identity) else {
                    self.message = store.saveError ?? MirrorError.changed.localizedDescription
                    return
                }
                self.checkedSubject = subject
                self.needsAppleConfirmation = false
                try PairingVault.install(key, account: digest)
                self.paired = true
                if enable { UserDefaults.standard.set(true, forKey: self.flag) }
                if self.automatic { try self.activate(key) }
            } catch {
                guard run == self.generation else { return }
                self.message = error is URLError ? MirrorError.offline.localizedDescription : error.localizedDescription
            }
        }
    }

    func checkForRevocation() {
        guard let user = store?.settings.appleUserIdentifier else { return }
        Task { [weak self] in
            let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: user)
            guard let self, self.store?.settings.appleUserIdentifier == user else { return }
            if state == .revoked || state == .notFound || state == .transferred { self.signOut() }
        }
    }
    #endif

    func signOut() {
        guard let store else { return }
        let signedIn = account
        stop()
        guard store.closeAccount() else { message = store.saveError; return }
        if let signedIn { try? PairingVault.remove(signedIn) }
        paired = false
        checkedSubject = nil
        needsAppleConfirmation = false
        publishedIdentity = nil
    }

    private func stop() {
        generation = UUID()
        job?.cancel()
        delay?.cancel()
        lastAttempt = nil
        job = nil
        needsUpload = false
        running = false
        connecting = false
        enabled = false
        message = nil
    }

    func setEnabled(_ active: Bool, using text: String = "") {
        if !active {
            UserDefaults.standard.set(false, forKey: flag)
            stop()
            return
        }
        guard !running, !connecting else { return }
        #if os(iOS)
        guard let subject = store?.settings.appleUserIdentifier, checkedSubject == subject else {
            needsAppleConfirmation = true
            return
        }
        #endif
        do {
            if let key = try PairingVault.current(account) {
                UserDefaults.standard.set(true, forKey: flag)
                try activate(key)
            } else if let key = PairingKey(text) {
                sync(pairing: key)
            } else if let linked = SyncRelay.discover()?.matching(account) {
                UserDefaults.standard.set(true, forKey: flag)
                try activate(linked)
            } else { throw MirrorError.access }
        } catch { message = error.localizedDescription }
    }

    func forget() {
        setEnabled(false)
        do {
            try PairingVault.remove(account)
            paired = false
            // Retain the workspace fingerprint: a different key must not receive these tasks.
        } catch { message = error.localizedDescription }
    }

    func localChanges() {
        guard enabled else { return }
        needsUpload = true
        delay?.cancel()
        delay = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { self?.sync() }
        }
    }

    func sync(pairing key: PairingKey? = nil) {
        guard let store, !store.recoveryNeeded, enabled || key != nil, !running else { return }
        delay?.cancel()
        delay = nil
        lastAttempt = .now
        running = true
        message = nil
        let run = generation
        let starting = TaskArchive(lists: store.lists, reminders: store.reminders)
        let baseline = store.syncLedger
        let owner = account
        job = Task { [weak self] in
            guard let self else { return }
            defer {
                if run == self.generation {
                    self.running = false
                    self.job = nil
                }
            }
            do {
                guard let current = try key ?? PairingVault.current(owner) else { throw MirrorError.storage }
                let ledger = try await SyncTransport().reconcile(starting, ledger: baseline, key: current)
                try Task.checkCancellation()
                guard run == self.generation, owner == self.account else { return }
                if key != nil {
                    try PairingVault.install(current, account: owner)
                    self.paired = true
                    self.enabled = true
                    self.relayUnavailable = !SyncRelay.publish(current, account: owner)
                    UserDefaults.standard.set(true, forKey: self.flag)
                }
                guard store.acceptSync(ledger, sent: starting) else { throw MirrorError.disk }
                self.needsUpload = !TaskArchive(lists: store.lists, reminders: store.reminders).sameRecords(as: ledger.last)
                if self.needsUpload { self.localChanges() }
            } catch is CancellationError { return }
            catch {
                guard run == self.generation else { return }
                if let issue = error as? MirrorError { self.message = issue.localizedDescription }
                else if error is URLError { self.message = MirrorError.offline.localizedDescription }
                else { self.message = MirrorError.invalid.localizedDescription }
            }
        }
    }

    func refresh() async {
        if enabled { sync() } else { start() }
        await job?.value
    }
}
