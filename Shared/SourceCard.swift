import SwiftUI

struct SourceCard: View {
    let origin: TaskOrigin
    var onRemove: (() -> Void)?
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: origin.url == nil ? "text.quote" : "link")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(origin.displayTitle).font(.headline).lineLimit(2)
                    Text([origin.app == origin.displayTitle ? nil : origin.app, origin.quality].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let onRemove {
                    Button("Remove source", systemImage: "xmark.circle.fill", action: onRemove)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove the source and quote")
                }
            }
            if let quote = origin.quote {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(.secondary.opacity(0.45)).frame(width: 3)
                    Text(quote).font(.callout).lineLimit(expanded ? nil : 3)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
                if quote.count > 110 || quote.split(whereSeparator: \.isNewline).count > 3 {
                    Button(expanded ? "Show less" : "Show full quote") { expanded.toggle() }
                        .font(.caption.bold()).buttonStyle(.plain)
                }
            }
            if let url = origin.url {
                Link(destination: url) {
                    Label("Open \(url.host ?? "original")", systemImage: "arrow.up.right.square")
                        .lineLimit(1).truncationMode(.middle)
                }
                .font(.callout.weight(.semibold))
                .help(url.absoluteString)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.spacing)
        .background(AppTheme.controlBackground, in: AppTheme.card)
        .overlay { AppTheme.card.strokeBorder(AppTheme.cardStroke) }
    }
}

struct CaptureSourceFields: View {
    @Binding var draft: CaptureDraft
    @State private var addingLink = false

    var body: some View {
        if let origin = draft.origin {
            SourceCard(origin: origin) {
                draft.removeSource()
                addingLink = false
            }
            if draft.title.trimmed.isEmpty, let suggestion = draft.suggestedTitle {
                Button("Use as task title", systemImage: "text.insert") { draft.title = suggestion }
                    .buttonStyle(.plain).font(.callout.weight(.medium))
            }
        }
        if addingLink || !draft.addedLink.isEmpty {
            HStack {
                Image(systemName: "link").foregroundStyle(.secondary)
                TextField("https://…", text: $draft.addedLink)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                Button("Clear link", systemImage: "xmark.circle.fill") {
                    draft.addedLink = ""
                    addingLink = false
                }
                .labelStyle(.iconOnly).buttonStyle(.plain)
            }
            if draft.hasInvalidLink {
                Text("Use a full web address beginning with https:// or http://.")
                    .font(.caption).foregroundStyle(.red)
            } else if let safe = TaskOrigin.webURL(draft.addedLink), safe.absoluteString != draft.addedLink.trimmed {
                Text("Saved link · \(safe.absoluteString)").font(.caption).foregroundStyle(.secondary)
            }
        } else if draft.origin?.url == nil {
            Button("Add link", systemImage: "link.badge.plus") { addingLink = true }
                .buttonStyle(.plain).font(.callout.weight(.medium))
        }
    }
}

extension View {
    @ViewBuilder
    func taskGlass(prominent: Bool = false) -> some View {
        #if os(macOS)
        buttonStyle(MacTaskControl(prominent: prominent))
        #else
        if #available(iOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) }
            else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) }
            else { buttonStyle(.bordered) }
        }
        #endif
    }

    @ViewBuilder
    func floatingSurface<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
