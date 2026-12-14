import SwiftUI
import Speech
import AVFoundation

enum VoiceIntent: String {
    case create
    case complete
    case snooze
    case delete
    case query
}

struct VoiceCommandPreview: Identifiable {
    var id = UUID()
    var intent: VoiceIntent
    var summary: String
    var draft: ReminderDraft? = nil
    var targetReminder: Reminder? = nil
    var snoozeDuration: TimeInterval? = nil
    var warnings: [String] = []
    var requiresConfirmation: Bool
}

@MainActor
final class SpeechCaptureService: NSObject, ObservableObject {
    @Published private(set) var transcript = ""
    @Published var isListening = false
    @Published var status = "Ready"

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var committedTranscript = ""
    private var currentTranscript = ""
    private var shouldKeepListening = false
    private var restartTask: Task<Void, Never>?
    private var cachedPermission: Bool?
    private var recognitionGeneration = 0

    func toggleListening() {
        if isListening || shouldKeepListening {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        shouldKeepListening = true
        restartTask?.cancel()
        guard !isListening else { return }
        await startRecognitionCycle()
    }

    private func startRecognitionCycle() async {
        guard shouldKeepListening, !isListening else { return }

        let allowed = await requestPermissions()
        guard allowed else {
            status = "Speech permission is needed for dictation."
            shouldKeepListening = false
            return
        }

        recognitionTask?.cancel()
        recognitionTask = nil
        currentTranscript = ""
        publishTranscript()

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            status = "Microphone setup failed."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.requiresOnDeviceRecognition = recognizer?.supportsOnDeviceRecognition == true
        self.request = request
        recognitionGeneration += 1
        let generation = recognitionGeneration

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1_024, format: recordingFormat) { [weak request] buffer, _ in
            request?.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            isListening = true
            status = "Listening"
        } catch {
            status = "Could not start listening."
            return
        }

        recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                guard generation == self.recognitionGeneration else { return }
                if let result {
                    self.receive(result.bestTranscription.formattedString)
                }
                if error != nil || result?.isFinal == true {
                    self.finishRecognitionCycle(restart: self.shouldKeepListening)
                }
            }
        }
    }

    func stop() {
        shouldKeepListening = false
        restartTask?.cancel()
        finishRecognitionCycle(restart: false)
    }

    private func finishRecognitionCycle(restart: Bool) {
        recognitionGeneration += 1
        commitCurrentTranscript()
        stopAudioResources()
        isListening = false
        status = transcript.isEmpty ? "Ready" : "Captured"

        guard restart, shouldKeepListening else {
            try? AVAudioSession.sharedInstance().setActive(false)
            return
        }

        status = transcript.isEmpty ? "Listening" : "Listening - continue speaking"
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            await self?.restartIfNeeded()
        }
    }

    private func restartIfNeeded() async {
        guard shouldKeepListening, !isListening else { return }
        await startRecognitionCycle()
    }

    private func stopAudioResources() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
    }

    func reset() {
        committedTranscript = ""
        currentTranscript = ""
        publishTranscript()
        status = "Ready"
    }

    private func receive(_ value: String) {
        let cleaned = Self.cleanedTranscript(value)
        guard !cleaned.isEmpty else { return }

        if currentTranscript.isEmpty {
            currentTranscript = cleaned
        } else if Self.canMerge(currentTranscript, cleaned) {
            currentTranscript = Self.joinTranscript(currentTranscript, cleaned)
        } else {
            commitCurrentTranscript()
            currentTranscript = cleaned
        }
        publishTranscript()
    }

    private func commitCurrentTranscript() {
        let cleaned = currentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            currentTranscript = ""
            publishTranscript()
            return
        }

        committedTranscript = Self.joinTranscript(committedTranscript, cleaned)
        currentTranscript = ""
        publishTranscript()
    }

    private func publishTranscript() {
        transcript = Self.joinTranscript(committedTranscript, currentTranscript)
    }

    private static func joinTranscript(_ first: String, _ second: String) -> String {
        let left = cleanedTranscript(first)
        let right = cleanedTranscript(second)
        if left.isEmpty { return right }
        if right.isEmpty { return left }
        if left.localizedCaseInsensitiveContains(right) { return left }
        if right.localizedCaseInsensitiveContains(left) { return right }

        let leftWords = left.split(separator: " ").map(String.init)
        let rightWords = right.split(separator: " ").map(String.init)
        let overlap = wordOverlap(leftWords, rightWords)
        if overlap > 0 {
            return (leftWords + rightWords.dropFirst(overlap)).joined(separator: " ")
        }

        return "\(left) \(right)"
    }

    private static func canMerge(_ first: String, _ second: String) -> Bool {
        let left = cleanedTranscript(first).localizedLowercase
        let right = cleanedTranscript(second).localizedLowercase
        if left.isEmpty || right.isEmpty { return true }
        if left.contains(right) || right.contains(left) { return true }
        return wordOverlap(left.split(separator: " ").map(String.init), right.split(separator: " ").map(String.init)) > 0
    }

    private static func wordOverlap(_ leftWords: [String], _ rightWords: [String]) -> Int {
        let maxOverlap = min(leftWords.count, rightWords.count)
        guard maxOverlap > 0 else { return 0 }

        for count in stride(from: maxOverlap, through: 1, by: -1) {
            let leftSlice = leftWords.suffix(count).map { $0.localizedLowercase }
            let rightSlice = rightWords.prefix(count).map { $0.localizedLowercase }
            if leftSlice == rightSlice {
                return count
            }
        }
        return 0
    }

    private static func cleanedTranscript(_ value: String) -> String {
        value
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func requestPermissions() async -> Bool {
        if let cachedPermission { return cachedPermission }

        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }

        let microphoneAllowed = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { allowed in
                continuation.resume(returning: allowed)
            }
        }

        let allowed = speechAllowed && microphoneAllowed
        cachedPermission = allowed
        return allowed
    }
}

struct VoiceCommandSheet: View {
    @EnvironmentObject private var store: ReminderStore
    @Environment(\.dismiss) private var dismiss
    var autoStartListening = true
    @StateObject private var speech = SpeechCaptureService()
    @State private var commandText = ""
    @State private var lastSyncedSpeechTranscript = ""
    @State private var isEditingCommandManually = false
    @State private var preview: VoiceCommandPreview?
    @State private var hasAutoStartedListening = false

    private var commandBinding: Binding<String> {
        Binding {
            commandText
        } set: { value in
            commandText = value
            if value != lastSyncedSpeechTranscript {
                isEditingCommandManually = true
            }
            preview = nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    commandInput

                    if let preview {
                        previewCard(preview)
                    }
                }
                .padding(20)
            }
            .background(AppTheme.screenBackground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        speech.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .principal) {
                    Text("Voice")
                        .font(.headline)
                }
            }
        }
        .task {
            guard autoStartListening, !hasAutoStartedListening else { return }
            hasAutoStartedListening = true
            await speech.start()
        }
        .onChange(of: speech.transcript) { _, newValue in
            guard !isEditingCommandManually else { return }
            lastSyncedSpeechTranscript = newValue
            commandText = newValue
            preview = nil
        }
        .onDisappear {
            speech.stop()
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    speech.toggleListening()
                } label: {
                    Image(systemName: speech.isListening ? "stop.fill" : "mic.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(speech.isListening ? .white : AppTheme.floatingButtonForeground)
                        .frame(width: 64, height: 64)
                        .background(speech.isListening ? .red : AppTheme.floatingButtonBackground, in: Circle())
                        .shadow(color: .black.opacity(0.10), radius: 14, y: 7)
                }
                .accessibilityLabel(speech.isListening ? "Stop listening" : "Start listening")

                VStack(alignment: .leading, spacing: 3) {
                    Text(speech.isListening ? "Listening" : "Tell Do It Done what to remember")
                        .font(.title3.weight(.bold))
                    Text(speech.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("Try: Create an urgent morning routine for 8:52 with brush teeth, waterpik, tongue scrape, mouthwash, wash face, toner, and moisturizer.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private var commandInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Command")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            TextEditor(text: commandBinding)
                .frame(minHeight: 120)
                .padding(10)
                .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    if commandText.isEmpty {
                        Text("Speak or type a reminder command")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 18)
                    }
                }

            Button {
                preview = VoiceCommandParser.preview(for: commandText, store: store)
            } label: {
                Label("Interpret command", systemImage: "sparkles")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryActionForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AppTheme.mutedControlBackground : AppTheme.primaryActionBackground, in: Capsule())
            }
            .disabled(commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func previewCard(_ preview: VoiceCommandPreview) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(preview.intent.rawValue.capitalized, systemImage: "wand.and.stars")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(preview.summary)
                .font(.title3.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)

            if let draft = preview.draft {
                VStack(alignment: .leading, spacing: 8) {
                    Text(draft.title)
                        .font(.headline)
                    Label(DateText.dueLine(for: draft.dueAt, use24HourClock: store.settings.use24HourClock), systemImage: "clock")
                    if draft.isUrgent {
                        Label("Urgent alarm", systemImage: "alarm.fill")
                    }
                    if draft.repeatRule.isRepeating {
                        Label(draft.repeatRule.displayTitle, systemImage: "repeat")
                    }
                    if !draft.subtasks.isEmpty {
                        Label("\(draft.subtasks.count) subtasks", systemImage: "list.bullet")
                    }
                    if !draft.followUps.isEmpty {
                        Label(draft.followUps.map { DurationFormatter.shortOffset(seconds: $0.offsetSeconds) }.joined(separator: " + "), systemImage: "bell")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            ForEach(preview.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 12) {
                Button("Edit") {
                    isEditingCommandManually = true
                    speech.reset()
                    self.preview = nil
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(AppTheme.controlBackground, in: Capsule())

                Button(preview.requiresConfirmation ? "Confirm" : "Create") {
                    apply(preview)
                }
                .foregroundStyle(AppTheme.primaryActionForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(AppTheme.primaryActionBackground, in: Capsule())
            }
            .font(.subheadline.weight(.bold))
        }
        .padding(18)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private func apply(_ preview: VoiceCommandPreview) {
        switch preview.intent {
        case .create:
            if let draft = preview.draft {
                guard store.create(draft) else { return }
                store.setExternalWriteNote("Voice created \(draft.title)")
            }
        case .complete:
            if let target = preview.targetReminder {
                guard store.complete(target) else { return }
                store.setExternalWriteNote("Voice completed \(target.title)")
            }
        case .snooze:
            if let target = preview.targetReminder {
                guard store.snooze(target, duration: preview.snoozeDuration) else { return }
                store.setExternalWriteNote("Voice snoozed \(target.title)")
            }
        case .delete:
            if let target = preview.targetReminder {
                guard store.delete(target) else { return }
                store.setExternalWriteNote("Voice deleted \(target.title)")
            }
        case .query:
            break
        }
        speech.stop()
        dismiss()
    }
}

@MainActor
enum VoiceCommandParser {
    static func preview(for text: String, store: ReminderStore) -> VoiceCommandPreview {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.localizedLowercase

        if lower.contains("what") || lower.contains("show") || lower.contains("list") {
            let count = store.visibleReminders.count
            return VoiceCommandPreview(
                intent: .query,
                summary: "You have \(count) visible reminder\(count == 1 ? "" : "s").",
                warnings: ["Read-only queries are available in the MCP/API layer too."],
                requiresConfirmation: false
            )
        }

        if lower.contains("delete") || lower.contains("remove") {
            let target = bestReminderMatch(in: lower, store: store)
            return VoiceCommandPreview(
                intent: .delete,
                summary: target.map { "Delete \($0.title)?" } ?? "Choose a reminder to delete.",
                targetReminder: target,
                warnings: target == nil ? ["No clear matching reminder was found."] : ["Delete is a destructive action."],
                requiresConfirmation: true
            )
        }

        if lower.contains("done") || lower.contains("complete") || lower.contains("finished") {
            let target = bestReminderMatch(in: lower, store: store)
            return VoiceCommandPreview(
                intent: .complete,
                summary: target.map { "Mark \($0.title) complete?" } ?? "Choose a reminder to complete.",
                targetReminder: target,
                warnings: target == nil ? ["No clear matching reminder was found."] : [],
                requiresConfirmation: true
            )
        }

        if lower.contains("snooze") || lower.contains("delay") {
            let target = bestReminderMatch(in: lower, store: store)
            let duration = relativeDuration(in: lower) ?? target?.snoozeDefault.seconds
            return VoiceCommandPreview(
                intent: .snooze,
                summary: target.map { "Snooze \($0.title)?" } ?? "Choose a reminder to snooze.",
                targetReminder: target,
                snoozeDuration: duration,
                warnings: target == nil ? ["No clear matching reminder was found."] : [],
                requiresConfirmation: true
            )
        }

        let draft = draftFromCreateCommand(cleaned, store: store)
        var warnings: [String] = []
        if draft.dueAt == nil {
            warnings.append("No deadline was detected.")
        }
        if draft.isUrgent {
            warnings.append("Urgent reminders need Apple alarm permission on the device.")
        }
        return VoiceCommandPreview(
            intent: .create,
            summary: "Create \(draft.title)?",
            draft: draft,
            warnings: warnings,
            requiresConfirmation: draft.isUrgent || !draft.followUps.isEmpty || !draft.subtasks.isEmpty
        )
    }

    private static func draftFromCreateCommand(_ text: String, store: ReminderStore) -> ReminderDraft {
        let lower = text.localizedLowercase
        var title = titleFrom(text)
        if lower.contains("morning routine"), !lower.contains(" to ") {
            title = "Morning routine"
        }
        let repeatRule = repeatRule(in: lower)

        var draft = ReminderDraft()
        draft.title = title.isEmpty ? "New reminder" : title
        draft.notes = lower.contains("do it all") ? "Do it all!" : ""
        draft.dueAt = alignedDueDate(detectedDate(in: text), repeatRule: repeatRule)
        draft.source = .voice
        draft.isUrgent = lower.contains("urgent") || lower.contains("alarm")
        draft.repeatRule = repeatRule
        draft.color = color(in: lower)
        draft.listID = listID(in: lower, store: store)
        draft.subtasks = subtasks(in: text)
        draft.followUps = followUps(in: lower)
        draft.snoozeDefault = lower.contains("snooze one hour") ? .oneHour : .oneDay
        return draft
    }

    private static func titleFrom(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "Remind me to", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Remind me", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Create an", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Create a", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Create", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Add a", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Add", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Schedule a", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "Schedule", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "urgent", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "alarm", with: "", options: [.caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        result = result.replacingOccurrences(
            of: #"(?i)^\s*(a|an|the)?\s*reminder\s+(to\s+)?"#,
            with: "",
            options: .regularExpression
        )

        result = result.replacingOccurrences(
            of: #"(?i)\b(routine\s+)?(sun(day)?|mon(day)?|tue(sday)?|wed(nesday)?|thu(rsday)?|fri(day)?|sat(urday)?)\s+(through|thru|to|-)\s+(sun(day)?|mon(day)?|tue(sday)?|wed(nesday)?|thu(rsday)?|fri(day)?|sat(urday)?)\s*(mornings?|afternoons?|evenings?|nights?)?\b"#,
            with: "",
            options: .regularExpression
        )

        result = result.replacingOccurrences(
            of: #"(?i)^\s*routine\s+"#,
            with: "",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"(?i)^\s*to\s+"#,
            with: "",
            options: .regularExpression
        )

        if let toRange = result.range(of: " to ", options: [.caseInsensitive, .backwards]) {
            result = String(result[toRange.upperBound...])
        }

        if let range = result.range(of: " with ", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }
        if let range = result.range(of: " at ", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }
        if let range = result.range(of: " by ", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }
        if let range = result.range(of: " for ", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }
        if let range = result.range(of: " tomorrow", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }
        if let range = result.range(of: " every ", options: [.caseInsensitive]) {
            result = String(result[..<range.lowerBound])
        }

        return formattedTitle(result)
    }

    private static func formattedTitle(_ value: String) -> String {
        var result = value
            .replacingOccurrences(of: #"(?i)\btake\s+out\s+the\s+trash\b"#, with: "take out trash", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(the|a|an)\s*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .?!,"))

        guard !result.isEmpty else { return "" }
        result = result.localizedLowercase
        return result.prefix(1).uppercased() + String(result.dropFirst())
    }

    private static func repeatRule(in lower: String) -> RepeatRule {
        let mentionsDaily = lower.contains("daily") || lower.contains("every day") || lower.contains("everyday")
        let included = includedWeekdays(in: lower)
        let excluded = excludedWeekdays(in: lower)
        var selectedWeekdays: Set<Int> = mentionsDaily ? Set(1...7) : included

        if mentionsDaily, !included.isEmpty {
            selectedWeekdays = included
        }
        selectedWeekdays.subtract(excluded)

        if !selectedWeekdays.isEmpty {
            let weekdays = Array(selectedWeekdays).sorted()
            if mentionsDaily, weekdays.count == 7 {
                return .daily
            }
            return RepeatRule(kind: .weekly, interval: 1, weekdays: weekdays)
        }

        if mentionsDaily {
            return .daily
        }
        if lower.contains("weekly") || lower.contains("every week") {
            return RepeatRule(kind: .weekly)
        }
        if lower.contains("monthly") || lower.contains("every month") {
            return RepeatRule(kind: .monthly)
        }
        if lower.contains("yearly") || lower.contains("annually") || lower.contains("every year") {
            return RepeatRule(kind: .yearly)
        }
        return .none
    }

    private static func alignedDueDate(_ dueAt: Date?, repeatRule: RepeatRule) -> Date? {
        guard let dueAt else { return nil }
        let now = Date()
        let calendar = Calendar.current

        if repeatRule.kind == .weekly, !repeatRule.weekdays.isEmpty {
            let selectedWeekdays = Set(repeatRule.weekdays)
            for offset in 0...14 {
                guard let candidate = calendar.date(byAdding: .day, value: offset, to: dueAt) else { continue }
                guard candidate > now else { continue }
                if selectedWeekdays.contains(calendar.component(.weekday, from: candidate)) {
                    return candidate
                }
            }
        }

        if dueAt <= now {
            switch repeatRule.kind {
            case .daily:
                return calendar.date(byAdding: .day, value: 1, to: dueAt)
            case .weekly:
                return calendar.date(byAdding: .weekOfYear, value: 1, to: dueAt)
            case .monthly:
                return calendar.date(byAdding: .month, value: 1, to: dueAt)
            case .yearly:
                return calendar.date(byAdding: .year, value: 1, to: dueAt)
            case .custom:
                switch repeatRule.customUnit {
                case .hours:
                    return calendar.date(byAdding: .hour, value: repeatRule.interval, to: dueAt)
                case .days:
                    return calendar.date(byAdding: .day, value: repeatRule.interval, to: dueAt)
                case .weeks:
                    return calendar.date(byAdding: .weekOfYear, value: repeatRule.interval, to: dueAt)
                }
            case .none:
                break
            }
        }

        return dueAt
    }

    private static func includedWeekdays(in lower: String) -> Set<Int> {
        var positiveText = lower
        for marker in [" but not ", " excluding ", " except ", " not "] {
            if let range = positiveText.range(of: marker, options: .caseInsensitive) {
                positiveText = String(positiveText[..<range.lowerBound])
            }
        }
        return weekdays(in: positiveText)
    }

    private static func excludedWeekdays(in lower: String) -> Set<Int> {
        var excluded: Set<Int> = []
        for marker in [" but not ", " excluding ", " except ", " not "] {
            guard let range = lower.range(of: marker, options: .caseInsensitive) else { continue }
            excluded.formUnion(weekdays(in: String(lower[range.upperBound...])))
        }
        return excluded
    }

    private static func weekdays(in text: String) -> Set<Int> {
        let dayPattern = "(sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)"
        var result: Set<Int> = []

        if let regex = try? NSRegularExpression(pattern: "\\b\(dayPattern)\\s*(?:through|thru|to|-)\\s*\(dayPattern)\\b", options: [.caseInsensitive]) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: range) {
                guard let startRange = Range(match.range(at: 1), in: text),
                      let endRange = Range(match.range(at: 2), in: text),
                      let start = weekdayValue(for: String(text[startRange])),
                      let end = weekdayValue(for: String(text[endRange])) else {
                    continue
                }
                result.formUnion(expandedWeekdays(from: start, through: end))
            }
        }

        for weekday in weekdayPatterns {
            if text.range(of: "\\b\(weekday.pattern)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                result.insert(weekday.value)
            }
        }

        return result
    }

    private static let weekdayPatterns: [(value: Int, pattern: String)] = [
        (1, "sun(?:day)?"),
        (2, "mon(?:day)?"),
        (3, "tue(?:sday)?"),
        (4, "wed(?:nesday)?"),
        (5, "thu(?:rsday)?"),
        (6, "fri(?:day)?"),
        (7, "sat(?:urday)?")
    ]

    private static func weekdayValue(for value: String) -> Int? {
        let lower = value.localizedLowercase
        for weekday in weekdayPatterns {
            if lower.range(of: "^\(weekday.pattern)$", options: [.regularExpression, .caseInsensitive]) != nil {
                return weekday.value
            }
        }
        return nil
    }

    private static func expandedWeekdays(from start: Int, through end: Int) -> Set<Int> {
        guard (1...7).contains(start), (1...7).contains(end) else { return [] }
        if start <= end {
            return Set(start...end)
        }

        var result = Set(start...7)
        result.formUnion(1...end)
        return result
    }

    private static func detectedDate(in text: String) -> Date? {
        if let relative = relativeDate(in: text.localizedLowercase) {
            return relative
        }

        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector?.matches(in: text, options: [], range: range).first?.date
    }

    private static func relativeDate(in lower: String) -> Date? {
        let now = Date()
        if let duration = relativeDuration(in: lower) {
            return now.addingTimeInterval(duration)
        }

        var base = now
        if lower.contains("tomorrow") {
            base = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        }

        if let time = explicitTime(in: lower, base: base) {
            return time
        }

        return lower.contains("tomorrow") ? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: base) : nil
    }

    private static func relativeDuration(in lower: String) -> TimeInterval? {
        let patterns: [(String, TimeInterval)] = [
            (#"in\s+(\d+)\s+minutes?"#, 60),
            (#"in\s+(\d+)\s+hours?"#, 3_600),
            (#"in\s+(\d+)\s+days?"#, 86_400),
            (#"for\s+(\d+)\s+hours?"#, 3_600)
        ]

        for (pattern, multiplier) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
            if let match = regex.firstMatch(in: lower, range: range),
               let numberRange = Range(match.range(at: 1), in: lower),
               let value = Double(lower[numberRange]) {
                return value * multiplier
            }
        }
        return nil
    }

    private static func explicitTime(in lower: String, base: Date) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#) else { return nil }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        let matches = regex.matches(in: lower, range: range)
        guard let match = matches.last,
              let hourRange = Range(match.range(at: 1), in: lower),
              var hour = Int(lower[hourRange]) else {
            return nil
        }
        var minute = 0
        if match.range(at: 2).location != NSNotFound,
           let minuteRange = Range(match.range(at: 2), in: lower),
           let parsedMinute = Int(lower[minuteRange]) {
            minute = parsedMinute
        }
        if match.range(at: 3).location != NSNotFound,
           let meridiemRange = Range(match.range(at: 3), in: lower) {
            let meridiem = lower[meridiemRange]
            if meridiem == "pm", hour < 12 { hour += 12 }
            if meridiem == "am", hour == 12 { hour = 0 }
        }
        guard hour <= 23, minute <= 59 else { return nil }
        guard var candidate = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: base) else {
            return nil
        }
        if candidate < Date(), !lower.contains("today"), !lower.contains("tomorrow") {
            candidate = Calendar.current.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    private static func color(in lower: String) -> ReminderColor {
        if lower.contains("pink") { return .pastelPink }
        if lower.contains("blue") { return .pastelBlue }
        if lower.contains("green") { return .pastelGreen }
        if lower.contains("yellow") { return .pastelYellow }
        if lower.contains("purple") { return .pastelLavender }
        if lower.contains("teal") { return .teal }
        return .pastelBlue
    }

    private static func listID(in lower: String, store: ReminderStore) -> UUID? {
        store.lists.first { lower.contains($0.name.localizedLowercase) }?.id
    }

    private static func subtasks(in text: String) -> [Subtask] {
        guard let range = text.range(of: " with ", options: [.caseInsensitive]) else { return [] }
        var remainder = String(text[range.upperBound...])
        if let followRange = remainder.range(of: " follow", options: [.caseInsensitive]) {
            remainder = String(remainder[..<followRange.lowerBound])
        }
        if let makeRange = remainder.range(of: " make ", options: [.caseInsensitive]) {
            remainder = String(remainder[..<makeRange.lowerBound])
        }

        let pieces = remainder
            .replacingOccurrences(of: " and ", with: ",", options: [.caseInsensitive])
            .split(separator: ",")
            .map { rawTitle in
                rawTitle
                    .trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
                    .replacingOccurrences(of: #"^(and|or)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            }
            .filter { !$0.isEmpty && $0.count < 60 }

        guard pieces.count > 1 else { return [] }
        return pieces.enumerated().map { index, title in
            let formattedTitle = title.prefix(1).uppercased() + String(title.dropFirst())
            return Subtask(title: formattedTitle, sortPosition: index)
        }
    }

    private static func followUps(in lower: String) -> [AlertStage] {
        guard lower.contains("follow") else { return [] }
        var stages: [AlertStage] = []
        if lower.contains("15") {
            stages.append(AlertStage(kind: .followUp, offsetSeconds: 15 * 60, delivery: .notification, isEnabled: true))
        }
        if lower.contains("1 hour 15") || lower.contains("one hour 15") {
            stages.append(AlertStage(kind: .followUp, offsetSeconds: 75 * 60, delivery: .notification, isEnabled: true))
        }
        if stages.isEmpty {
            stages.append(AlertStage(kind: .followUp, offsetSeconds: 15 * 60, delivery: .notification, isEnabled: true))
        }
        return stages
    }

    private static func bestReminderMatch(in lower: String, store: ReminderStore) -> Reminder? {
        let active = store.activeReminders
        guard let match = active.max(by: { left, right in
            score(left, lower: lower) < score(right, lower: lower)
        }) else { return nil }
        return score(match, lower: lower) > 0 ? match : nil
    }

    private static func score(_ reminder: Reminder, lower: String) -> Int {
        let words = reminder.title.localizedLowercase.split(separator: " ")
        return words.reduce(0) { partial, word in
            partial + (lower.contains(String(word)) ? 1 : 0)
        }
    }
}
