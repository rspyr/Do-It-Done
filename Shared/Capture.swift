import Foundation

/// Deliberately independent of the reminder's due date and completion state.
enum ReviewState: String, Codable, Hashable {
    case inbox, later, reviewed
}

/// References never archive a page, store a local path, or imply a file is reachable elsewhere.
struct TaskOrigin: Codable, Hashable {
    var app: String
    var label: String?
    var address: String?
    var quote: String?
    var capturedAt: Date

    init(app: String, label: String? = nil, address: String? = nil, quote: String? = nil, capturedAt: Date = Date()) {
        self.app = app.trimmed.limit(80)
        self.label = label?.trimmed.nonEmpty?.limit(250)
        self.address = Self.webURL(address)?.absoluteString
        self.quote = quote?.replacingOccurrences(of: "\u{FFFC}", with: " ").trimmed.nonEmpty?.limit(3000)
        self.capturedAt = capturedAt
    }

    var url: URL? { Self.webURL(address) }
    var displayTitle: String { label ?? url?.host ?? app }
    var quality: String {
        if url != nil { return quote == nil ? "Web link" : "Link and selection" }
        if quote != nil { return "Selected text" }
        if label != nil { return "Title only" }
        return "App only"
    }
    var searchText: String { [app, label, address, quote].compactMap { $0 }.joined(separator: " ") }
    var sanitized: Self { .init(app: app, label: label, address: address, quote: quote, capturedAt: capturedAt) }

    static func webURL(_ value: String?) -> URL? {
        guard let raw = value?.trimmed.nonEmpty, raw.utf8.count <= 8192,
              var parts = URLComponents(string: raw),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host?.nonEmpty != nil, parts.user == nil, parts.password == nil else { return nil }
        // Keep narrow, useful page identifiers. Drop credentials, tracking, fragments and unknown queries.
        let safeItems = parts.queryItems?.filter { item in
            guard let value = item.value, value.count <= 100,
                  ["v", "t", "page", "p", "id"].contains(item.name.lowercased()) else { return false }
            return value.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil
        }
        parts.queryItems = safeItems?.isEmpty == false ? safeItems : nil
        parts.fragment = nil
        return parts.url
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonEmpty: String? { isEmpty ? nil : self }
    func limit(_ count: Int) -> String { String(prefix(count)) }
}

struct CaptureDraft: Equatable, Identifiable, Codable {
    var id = UUID()
    var title = ""
    var notes = ""
    var origin: TaskOrigin?
    var listID: UUID?
    var dueAt: Date?
    var addedLink = ""
    var createdAt = Date()

    var hasInvalidLink: Bool { !addedLink.trimmed.isEmpty && TaskOrigin.webURL(addedLink) == nil }
    var canSave: Bool { !title.trimmed.isEmpty && !hasInvalidLink }
    var hasEdits: Bool { !title.isEmpty || !notes.isEmpty || !addedLink.isEmpty || dueAt != nil || listID != nil }
    var suggestedTitle: String? {
        let value = origin?.quote ?? origin?.label ?? origin?.url?.host
        guard let line = value?.split(whereSeparator: \.isNewline).first else { return nil }
        if line.count > 96, let label = origin?.label, label.count <= 96, origin?.url != nil { return label }
        return line.count > 96 ? String(line.prefix(95)) + "…" : String(line)
    }
    var resolvedOrigin: TaskOrigin? {
        guard let url = TaskOrigin.webURL(addedLink) else { return origin?.sanitized }
        var result = origin ?? TaskOrigin(app: "Link")
        result.address = url.absoluteString
        return result.sanitized
    }

    mutating func removeSource() {
        origin = nil
        addedLink = ""
    }
}

protocol CaptureTransferring {
    func pending() throws -> [UUID: Data]
    func acknowledge(_ id: UUID) throws
}

#if os(iOS)
import Security
#endif

/// The extension never opens the task store. Each tiny, device-only handoff has its own key.
struct CaptureQueue: CaptureTransferring {
    static let groupID = "group.com.aaronmakhoffman.doitdone"
    static let countKey = "inboxCount"

    #if os(iOS)
    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccessGroup as String: "KKG4DK653S.com.aaronmakhoffman.doitdone.capture",
         kSecAttrService as String: "com.aaronmakhoffman.doitdone.pending-task",
         kSecAttrSynchronizable as String: false]
    }

    func enqueue(_ draft: CaptureDraft) throws {
        guard draft.canSave else { throw CocoaError(.fileWriteUnknown) }
        var safe = draft
        safe.origin = draft.resolvedOrigin
        safe.addedLink = ""
        var query = base
        query[kSecAttrAccount as String] = draft.id.uuidString
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueData as String] = try JSONEncoder().encode(safe)
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func pending() throws -> [UUID: Data] {
        var query = base
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return [:] }
        guard status == errSecSuccess, let values = items as? [[String: Any]] else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        var pending: [UUID: Data] = [:]
        for value in values {
            if let key = value[kSecAttrAccount as String] as? String, let id = UUID(uuidString: key),
               let data = value[kSecValueData as String] as? Data { pending[id] = data }
        }
        return pending
    }

    func acknowledge(_ id: UUID) throws {
        var query = base
        query[kSecAttrAccount as String] = id.uuidString
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
    #else
    func pending() throws -> [UUID: Data] { [:] }
    func acknowledge(_ id: UUID) throws {}
    #endif
}
