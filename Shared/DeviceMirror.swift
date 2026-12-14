import Foundation
import CryptoKit

/// Only task data goes on the wire. The authenticated envelope binds each payload to its server revision.
struct PairingKey: Equatable {
    let bytes: Data
    let proof: String?

    init?(_ value: String) {
        let parts = value.trimmed.components(separatedBy: ".")
        guard parts.count >= 2, let raw = Data(base64Encoded: parts[1]), raw.count == 32 else { return nil }
        if parts.count == 2 && parts[0] == "did1" { proof = nil }
        else if parts.count == 3 && parts[0] == "did2" && parts[2].count == 64 &&
                    parts[2].utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) {
            proof = parts[2]
        } else { return nil }
        bytes = raw
    }

    var text: String {
        if let proof { return "did2." + bytes.base64EncodedString() + "." + proof }
        return "did1." + bytes.base64EncodedString()
    }
    var identity: String { SHA256.hash(data: bytes).prefix(12).map { String(format: "%02x", $0) }.joined() }
    var authorization: String {
        let data = Data("do-it-done.device-auth.v1".utf8)
        let hash = HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: bytes))
            .map { String(format: "%02x", $0) }.joined()
        return hash + (proof.map { "." + $0 } ?? "")
    }

    private var encryptionKey: SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: bytes), salt: Data("do-it-done".utf8),
                              info: Data("device-content-v1".utf8), outputByteCount: 32)
    }

    func seal(_ archive: TaskArchive, revision: Int) throws -> String {
        let aad = Data("do-it-done.tasks.v1/\(revision)".utf8)
        let plaintext = try archive.data(pretty: false)
        guard plaintext.count <= 2_800_000 else { throw MirrorError.size }
        let box = try AES.GCM.seal(plaintext, using: encryptionKey, authenticating: aad)
        guard let data = box.combined else { throw MirrorError.invalid }
        return data.base64EncodedString()
    }

    func open(_ envelope: MirrorEnvelope) throws -> TaskArchive {
        if envelope.revision == 0 && envelope.sealed == nil { return TaskArchive(lists: [], reminders: []) }
        guard envelope.revision > 0, let value = envelope.sealed, let data = Data(base64Encoded: value) else {
            throw MirrorError.invalid
        }
        let aad = Data("do-it-done.tasks.v1/\(envelope.revision)".utf8)
        let box = try AES.GCM.SealedBox(combined: data)
        return try TaskArchive.read(AES.GCM.open(box, using: encryptionKey, authenticating: aad))
    }
}

struct MirrorEnvelope: Codable {
    let revision: Int
    let sealed: String?
}

enum MirrorError: LocalizedError {
    case access, storage, disk, invalid, busy, size, offline, changed
    var errorDescription: String? {
        switch self {
        case .access: "Couldn’t verify your account. Sign in again or check your pairing code."
        case .disk: "Couldn’t save the synced copy. Check your storage and try again."
        case .storage: "Keychain is unavailable. Unlock your device and try again."
        case .invalid: "Couldn’t verify the remote copy. Your local tasks are safe."
        case .busy: "Another device is saving. Try syncing again in a moment."
        case .size: "This workspace is too large to sync. Export a task file to keep a backup."
        case .offline: "Can’t reach Do It Done. Local changes are saved. Try again when you’re online."
        case .changed: "This key belongs to another workspace. Your current tasks haven’t been shared."
        }
    }
}

struct SyncLedger: Codable {
    var identity: String
    var revision: Int
    var last: TaskArchive
    var conflicts: [Reminder] = []
    var syncedAt: Date = .now
}

struct MergeResult {
    let archive: TaskArchive
    let conflicts: [Reminder]
}

extension TaskArchive {
    func sameRecords(as other: Self) -> Bool {
        lists == other.lists && reminders == other.reminders
    }

    /// Compare against the last acknowledged snapshot, never device clocks.
    /// If both devices changed a record, retain the alternate version locally for review.
    static func merge(base: Self?, local: Self, remote: Self) -> MergeResult {
        var lists = remote.lists
        var aliases: [UUID: UUID] = [:]
        for list in local.lists {
            if let known = lists.first(where: { $0.id == list.id || $0.name.localizedCaseInsensitiveCompare(list.name) == .orderedSame }) {
                aliases[list.id] = known.id
            } else { lists.append(list) }
        }
        func index(_ array: [Reminder]) -> [UUID: Reminder] {
            var output: [UUID: Reminder] = [:]
            for var item in array {
                if let id = item.listID { item.listID = aliases[id] ?? id }
                output[item.id] = item
            }
            return output
        }
        let known = index(base?.reminders ?? [])
        let mine = index(local.reminders)
        let theirs = index(remote.reminders)
        var result: [Reminder] = []
        var conflicts: [Reminder] = []
        let order = remote.reminders.map(\.id) + local.reminders.map(\.id).filter { theirs[$0] == nil }
        for id in order {
            let old = known[id]
            var left = mine[id]
            let right = theirs[id]
            // Undoing a previously uploaded capture becomes a recoverable deletion.
            if left == nil, var previous = old {
                if previous.status != .deleted { previous.apply(.trash) }
                left = previous
            }
            guard let local = left else {
                if let right { result.append(right) }
                continue
            }
            guard let server = right else { result.append(local); continue }
            if local == server || local == old { result.append(server) }
            else if server == old { result.append(local) }
            else if local.status == .deleted && server.status != .deleted {
                result.append(local)
                conflicts.append(server)
            } else {
                result.append(server)
                conflicts.append(local)
            }
        }
        return MergeResult(archive: TaskArchive(lists: lists, reminders: result), conflicts: conflicts)
    }
}

/// Never forward the pairing credential to redirects, analytics or the automation API.
private final class SyncRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct SyncTransport {
    static let hosted = URL(string: "https://api.doitdone.app/v1/device-sync")!
    var endpoint = hosted
    private static let session = URLSession(configuration: .ephemeral, delegate: SyncRedirectPolicy(), delegateQueue: nil)

    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The server selects the account from the signed Apple token. The client
    /// checks it again before binding any existing local records to that key.
    static func signIn(token: String, nonce: String, subject: String) async throws -> PairingKey {
        struct Credential: Decodable { let key: String; let account: String }
        let url = hosted.deletingLastPathComponent().appendingPathComponent("device-session")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 18)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["identityToken": token, "nonce": nonce])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let result = try? JSONDecoder().decode(Credential.self, from: data),
              result.account == digest(subject), let key = PairingKey(result.key), key.proof != nil
        else { throw MirrorError.access }
        return key
    }

    func request(_ key: PairingKey, change: MirrorEnvelope? = nil, known: Int? = nil) async throws -> MirrorEnvelope {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 18)
        request.setValue("Bearer " + key.authorization, forHTTPHeaderField: "Authorization")
        if let change {
            request.httpMethod = "PUT"
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            request.httpBody = try encoder.encode(change)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let known, known > 0 {
            request.setValue(String(known), forHTTPHeaderField: "X-Do-It-Revision")
        }
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MirrorError.offline }
        switch http.statusCode {
        case 200: break
        case 401, 403: throw MirrorError.access
        case 409: throw MirrorError.busy
        case 413: throw MirrorError.size
        default: throw MirrorError.offline
        }
        guard data.count <= 4_100_000, let envelope = try? JSONDecoder().decode(MirrorEnvelope.self, from: data),
              (0...2_000_000_000).contains(envelope.revision) else { throw MirrorError.invalid }
        return envelope
    }

    func reconcile(_ local: TaskArchive, ledger: SyncLedger?, key: PairingKey) async throws -> SyncLedger {
        if let ledger, ledger.identity != key.identity { throw MirrorError.changed }
        let clean = try TaskArchive.read(local.data(pretty: false))
        for attempt in 0..<3 {
            try Task.checkCancellation()
            let remote: TaskArchive
            var revision: Int
            // Try an atomic write immediately for a local edit. A lost race forces a fresh read.
            if attempt == 0, let ledger, !clean.sameRecords(as: ledger.last) {
                revision = ledger.revision
                remote = ledger.last
            } else {
                let response = try await request(key, known: ledger?.revision)
                guard response.revision >= (ledger?.revision ?? 0) else { throw MirrorError.invalid }
                revision = response.revision
                if let ledger, revision == ledger.revision, response.sealed == nil {
                    remote = ledger.last
                } else { remote = try key.open(response) }
            }
            let merged = TaskArchive.merge(base: ledger?.last, local: clean, remote: remote)
            if !merged.archive.sameRecords(as: remote) {
                let sealed = try key.seal(merged.archive, revision: revision + 1)
                try Task.checkCancellation()
                do {
                    let saved = try await request(key, change: MirrorEnvelope(revision: revision, sealed: sealed))
                    guard saved.revision == revision + 1 else { throw MirrorError.invalid }
                    revision = saved.revision
                } catch MirrorError.busy { continue }
            }
            var conflicts = ledger?.conflicts ?? []
            for conflict in merged.conflicts where !conflicts.contains(conflict) { conflicts.append(conflict) }
            return SyncLedger(identity: key.identity, revision: revision, last: merged.archive, conflicts: conflicts)
        }
        throw MirrorError.busy
    }
}
