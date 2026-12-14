import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Only this extension reads the items explicitly sent by the share sheet.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let host = UIHostingController(rootView: SharedTaskView(items: items) { [weak self] saved in
            if saved {
                self?.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        })
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        isModalInPresentation = true
    }
}

private struct SharedTaskView: View {
    let items: [NSExtensionItem]
    let finish: (Bool) -> Void
    @State private var draft = CaptureDraft()
    @State private var loading = true
    @State private var showError = false
    @State private var discard = false
    @State private var saved = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if saved {
                        Label("Queued for Inbox", systemImage: "checkmark.circle.fill")
                            .font(.title2.bold())
                        Text("Open Do It Done to finish adding this task.").foregroundStyle(.secondary)
                    } else {
                        TextField("What needs doing?", text: $draft.title, axis: .vertical)
                            .font(.title2.bold()).lineLimit(1...4).focused($focused)
                            .accessibilityIdentifier("share-title")
                        TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(1...4)
                        if loading { ProgressView("Reading selection…") }
                        else { CaptureSourceFields(draft: $draft) }
                        Label("Inbox · No date", systemImage: "tray")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .padding(AppTheme.gutter)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Quick Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !saved {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if draft.hasEdits { discard = true } else { finish(false) } }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do {
                                try CaptureQueue().enqueue(draft)
                                focused = false
                                saved = true
                            } catch { showError = true }
                        }.disabled(!draft.canSave || loading).accessibilityIdentifier("save-share")
                    }
                }
            }
        }
        .task {
            focused = true
            draft.origin = await loadOrigin()
            loading = false
        }
        .task(id: saved) {
            guard saved else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { finish(true) }
        }
        .alert("Couldn’t queue this task", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: { Text("Your draft is still here. Check storage and try again.") }
        .confirmationDialog("Discard this task?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { finish(false) }
        }
    }

    private func loadOrigin() async -> TaskOrigin? {
        var url: URL?
        var quote: String?
        let label = items.compactMap { $0.attributedTitle?.string }.first
        for provider in items.flatMap({ $0.attachments ?? [] }).prefix(4) {
            if url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil)
                url = TaskOrigin.webURL((item as? URL)?.absoluteString ?? item as? String)
                if let data = item as? Data, let dataURL = URL(dataRepresentation: data, relativeTo: nil) {
                    url = TaskOrigin.webURL(dataURL.absoluteString)
                }
            }
            if quote == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil)
                let value = (item as? String) ?? (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
                if let link = TaskOrigin.webURL(value) { url = url ?? link }
                else { quote = value?.trimmed.nonEmpty }
            }
        }
        if quote == nil, let text = items.compactMap({ $0.attributedContentText?.string }).first {
            if let link = TaskOrigin.webURL(text) { url = url ?? link } else { quote = text }
        }
        guard url != nil || quote != nil else { return nil }
        return TaskOrigin(app: "Share Sheet", label: label, address: url?.absoluteString, quote: quote)
    }
}
