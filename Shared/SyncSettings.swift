import SwiftUI
import CoreImage.CIFilterBuiltins
#if os(iOS)
import VisionKit
import AVFoundation
#endif

struct SyncSettings: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var sync: SyncController
    @State private var key = ""
    @State private var pairingImage: CGImage?
    @State private var reveal = false
    @State private var forget = false
    @State private var scan = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(store: ReminderStore) {
        self.store = store
        self.sync = store.sync
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Device sync", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                Spacer()
                Button("Done") { dismiss() }.taskGlass()
            }.padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        if sync.running || sync.connecting { ProgressView().controlSize(.small) }
                        else {
                            Circle().fill(sync.message != nil ? Color.orange : (sync.enabled ? .green : .secondary))
                                .frame(width: 8, height: 8)
                        }
                        Text(status).font(.headline)
                    }
                    if let error = problem ?? sync.message { Text(error).font(.callout).foregroundStyle(.secondary) }
                    if !sync.enabled {
                        Text("Sync tasks and lists between your devices. Your first sync combines both copies, including notes, source quotes, Done and Trash. Settings stay on this device.")
                            .fixedSize(horizontal: false, vertical: true)
                        #if os(iOS)
                        if !store.settings.isSignedInWithApple || sync.needsAppleConfirmation {
                            AppleAccountButton(sync: sync, enable: true)
                            if sync.canUseCode && !sync.paired {
                                DisclosureGroup("Connect with a private code") { connectButton }
                            }
                        } else { connectButton }
                        #else
                        connectButton
                        #endif
                    } else {
                        HStack {
                            Button("Sync now", systemImage: "arrow.clockwise") { sync.sync() }
                                .taskGlass().disabled(sync.running)
                            Button("Turn off") { sync.setEnabled(false) }.taskGlass()
                        }
                        Text("Sync runs after edits and when you return to the app. While idle, it sleeps. Turning sync off keeps both copies.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let conflicts = store.syncLedger?.conflicts, !conflicts.isEmpty {
                        Divider()
                        Text("Review conflicting edits").font(.headline)
                        Text("Two devices changed the same task. Keep the current version or save the alternate version as a new task.")
                            .font(.callout).foregroundStyle(.secondary)
                        ForEach(Array(conflicts.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Current · " + (store.task(item.id)?.title ?? "Removed")).font(.callout)
                                Text("Alternate · \(item.title)").bold()
                                if !item.notes.isEmpty { Text(item.notes) }
                                Text(item.status.rawValue.capitalized + " · " + DateText.dueLine(for: item.effectiveDueAt)).font(.caption)
                                HStack {
                                    Button("Keep current") { store.resolveConflict(item, keepCopy: false) }
                                    Button("Save copy") { store.resolveConflict(item, keepCopy: true) }
                                }.disabled(sync.running)
                            }
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.controlBackground, in: AppTheme.card)
                        }
                    }
                    if sync.paired {
                        if sync.relayUnavailable {
                            Text("Automatic pairing is unavailable here. Use a private code on your other device.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Divider()
                        Button("Pair another device", systemImage: "qrcode") { showKey() }.taskGlass()
                        Text("Only share your pairing code with your own devices. Anyone with it can read or change this workspace.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !sync.enabled {
                            Button("Forget key on this device", role: .destructive) { forget = true }
                                .disabled(store.syncLedger?.conflicts.isEmpty == false || sync.running)
                        }
                    }
                    Label("Tasks are encrypted on this device before upload. Your pairing key stays in Keychain.", systemImage: "lock.shield")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .background(AppTheme.screenBackground)
        #if os(macOS)
        .frame(width: 465, height: 510)
        #endif
        .onAppear { sync.refreshPairing() }
        .onChange(of: sync.paired) { _, paired in if paired { key = "" } }
        .confirmationDialog("Forget this device’s pairing key?", isPresented: $forget, titleVisibility: .visible) {
            Button("Forget key", role: .destructive) { sync.forget() }
        } message: { Text("Make sure another device has the key. Your tasks stay here.") }
        .sheet(isPresented: $reveal, onDismiss: { pairingImage = nil }) {
            VStack(spacing: 14) {
                Text("Pair your other device").font(.headline)
                Text("On your other device, open Settings → Device sync. Scan this code on iPhone or paste the private key on Mac.")
                    .multilineTextAlignment(.center).font(.callout)
                if let image = pairingImage {
                    Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                        .frame(width: 214, height: 214).padding(14).background(.white, in: AppTheme.card)
                        .privacySensitive()
                }
                Button("Copy private key", systemImage: "doc.on.doc") { copyKey() }.taskGlass()
                Button("Hide code") { reveal = false }.taskGlass(prominent: true)
            }
            .padding(24).frame(maxWidth: 370)
            .task {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { reveal = false }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $scan) {
            NavigationStack {
                PairScanner { value in key = value; scan = false }
                    .navigationTitle("Scan pairing code")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scan = false } } }
            }
        }
        #endif
    }

    private var status: String {
        if sync.running || sync.connecting { return "Syncing…" }
        if sync.needsAppleConfirmation { return "Confirm your Apple account" }
        if !sync.enabled { return "Local only" }
        if sync.needsUpload || sync.message != nil { return "Sync pending" }
        if let date = store.syncLedger?.syncedAt { return "Synced \(date.formatted(date: .abbreviated, time: .shortened))" }
        return "Waiting to sync"
    }

    @ViewBuilder private var connectButton: some View {
        if !sync.paired { pairingEntry }
        Button(sync.paired ? "Turn on sync" : (key.isEmpty ? "Check iCloud Keychain" : "Pair and turn on sync"), systemImage: "lock.fill") {
            problem = nil
            sync.setEnabled(true, using: key)
        }
        .taskGlass(prominent: true)
        .disabled(sync.running || sync.connecting || (!sync.paired && !key.isEmpty && PairingKey(key) == nil) || store.recoveryNeeded)
    }

    @ViewBuilder private var pairingEntry: some View {
        Text("Sign in on iPhone with Apple. Your devices connect automatically through iCloud Keychain. You can also use the private code from another device.")
            .font(.callout).foregroundStyle(.secondary)
        #if os(iOS)
        if DataScannerViewController.isSupported {
            Button("Scan code", systemImage: "qrcode.viewfinder") {
                Task {
                    let allowed = await AVCaptureDevice.requestAccess(for: .video)
                    if allowed && DataScannerViewController.isAvailable { scan = true }
                    else { problem = "The camera is unavailable. Paste your private pairing key below." }
                }
            }.taskGlass()
        }
        #endif
        SecureField("Paste private pairing key", text: $key).textFieldStyle(.roundedBorder)
            .privacySensitive().autocorrectionDisabled()
    }

    private func showKey() {
        guard let value = sync.localKey() else { problem = MirrorError.storage.localizedDescription; return }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage,
              let image = CIContext().createCGImage(code, from: code.extent) else { return }
        pairingImage = image
        reveal = true
    }

    private func copyKey() {
        guard let value = sync.localKey() else { return }
        #if os(iOS)
        UIPasteboard.general.setItems([["public.utf8-plain-text": value.text]], options: [.expirationDate: Date().addingTimeInterval(60)])
        #else
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value.text, forType: .string)
        let version = board.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            if board.changeCount == version { board.clearContents() }
        }
        #endif
        reveal = false
    }
}

#if os(iOS)
private struct PairScanner: UIViewControllerRepresentable {
    let receive: (String) -> Void

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let receive: (String) -> Void
        init(receive: @escaping (String) -> Void) { self.receive = receive }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue, PairingKey(text) != nil {
                    dataScanner.stopScanning()
                    receive(text)
                    return
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(receive: receive) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                qualityLevel: .balanced, recognizesMultipleItems: false,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }
    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }
}
#endif
