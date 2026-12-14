import SwiftUI
import UniformTypeIdentifiers

/// Portable task data only. This type cannot encode account details, tokens or settings.
struct TaskArchive: Codable {
    var format = "do-it-done.tasks.v1"
    var exportedAt = Date()
    var lists: [TaskList]
    var reminders: [Reminder]

    init(lists: [TaskList], reminders: [Reminder]) {
        self.lists = lists
        self.reminders = reminders.map { item in
            var copy = item
            copy.externalCalendarEventID = nil
            copy.calendarSyncStatus = "Not synced"
            copy.origin = item.origin?.sanitized
            return copy
        }
    }

    func data(pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted] : [.withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func read(_ data: Data) throws -> TaskArchive {
        guard data.count <= 48 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(TaskArchive.self, from: data)
        guard archive.format == "do-it-done.tasks.v1",
              Set(archive.reminders.map(\.id)).count == archive.reminders.count,
              Set(archive.lists.map(\.id)).count == archive.lists.count,
              archive.lists.allSatisfy({ !$0.name.trimmed.isEmpty }),
              archive.reminders.allSatisfy({ item in
                  !item.title.trimmed.isEmpty && item.repeatRule.interval <= 100_000 &&
                  (0...100_000).contains(item.snoozeDefault.value) &&
                  Set(item.subtasks.map(\.id)).count == item.subtasks.count &&
                  (item.preReminders + item.followUps).allSatisfy { (-31_536_000...31_536_000).contains($0.offsetSeconds) }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return TaskArchive(lists: archive.lists, reminders: archive.reminders)
    }
}

private struct TaskDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var archive: TaskArchive

    init(archive: TaskArchive) { self.archive = archive }
    init(configuration: ReadConfiguration) throws {
        archive = try TaskArchive.read(configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try archive.data())
    }
}

struct TaskTransferView: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var exporting = false
    @State private var pending: TaskArchive?
    @State private var message: String?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Transfer tasks").font(.system(.title2, design: .rounded, weight: .bold))
                Spacer()
                Button("Done") { dismiss() }.taskGlass()
            }
            Text("Save a file to Files or iCloud Drive and import it on your other device. This is a one-time transfer.")
                .fixedSize(horizontal: false, vertical: true)
            Text("The file includes your lists, notes, source quotes, completed tasks and Trash. Keep it private. Account details and API keys are excluded.")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Export", systemImage: "square.and.arrow.up") { exporting = true }.taskGlass(prominent: true)
                Button("Import", systemImage: "square.and.arrow.down") { importing = true }.taskGlass()
            }
            .disabled(loading || store.recoveryNeeded)
            if loading { ProgressView() }
            if let pending {
                let new = pending.reminders.filter { store.task($0.id) == nil }
                Text("\(new.count) new tasks · \(pending.reminders.count - new.count) already here")
                    .font(.headline)
                Text("Existing tasks stay unchanged. Scheduled reminders may send alerts on this device.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Add new tasks") {
                        if store.importNew(pending) {
                            message = "Imported \(new.count) tasks."
                            self.pending = nil
                        } else { message = store.saveError }
                    }.disabled(new.isEmpty).taskGlass(prominent: true)
                    Button("Cancel") { self.pending = nil }.taskGlass()
                }
            }
            if let message { Text(message).font(.callout) }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 445)
        #endif
        .fileExporter(isPresented: $exporting,
                      document: TaskDocument(archive: TaskArchive(lists: store.lists, reminders: store.reminders)),
                      contentType: .json, defaultFilename: "Do It Done Tasks") { result in
            switch result {
            case .success: message = "Task file saved."
            case .failure: message = "Couldn’t export tasks. Choose a writable folder and try again."
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            loading = true
            pending = nil
            message = nil
            Task {
                defer { loading = false }
                do {
                    pending = try await Task.detached(priority: .userInitiated) {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 48 * 1024 * 1024 else {
                            throw CocoaError(.fileReadTooLarge)
                        }
                        return try TaskArchive.read(Data(contentsOf: url))
                    }.value
                } catch { message = "Choose a Do It Done task export under 48 MB." }
            }
        }
    }
}
