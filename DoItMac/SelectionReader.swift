import AppKit
import ApplicationServices

struct SelectionResult {
    var origin: TaskOrigin?
    var note: String?
    var needsAccess = false
}

/// Read just the focused control and its parent chain on explicit invocation.
/// No clipboard changes, document contents, screenshots or background monitoring.
enum SelectionReader {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    @MainActor static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor static func current() -> SelectionResult {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return SelectionResult() }
        guard isTrusted else {
            return SelectionResult(note: "Allow Accessibility to include selected text. You can still type a task.", needsAccess: true)
        }
        let excluded = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.", "com.agilebits.", "com.bitwarden."]
        if excluded.contains(where: { (front.bundleIdentifier ?? "").lowercased().hasPrefix($0.lowercased()) }) {
            return SelectionResult(note: "Private window · Nothing attached")
        }
        let source = read(pid: front.processIdentifier, app: front.localizedName ?? "Application")
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front.processIdentifier else {
            return SelectionResult(note: "The active app changed. Nothing attached.")
        }
        return source
    }

    static func read(pid: pid_t, app: String) -> SelectionResult {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.14)
        guard let window = child(element, kAXFocusedWindowAttribute),
              let focus = child(element, kAXFocusedUIElementAttribute) else {
            return SelectionResult(note: "No accessible selection. You can add a link below.")
        }
        let title = string(window, kAXTitleAttribute)
        let privacyFlags = ["incognito", "private browsing", "private window", "inprivate"]
        if privacyFlags.contains(where: { title?.localizedCaseInsensitiveContains($0) ?? false }) {
            return SelectionResult(note: "Private window · Nothing attached")
        }
        var chain = [focus]
        let cutoff = Date().addingTimeInterval(0.35)
        while chain.count < 8, Date() < cutoff,
              let parent = child(chain[chain.count - 1], kAXParentAttribute),
              !CFEqual(parent, window), !CFEqual(parent, element) {
            chain.append(parent)
        }
        for item in chain {
            let subrole = string(item, kAXSubroleAttribute) ?? ""
            if subrole == kAXSecureTextFieldSubrole || (attribute(item, "AXProtectedContent") as? Bool == true) {
                return SelectionResult(note: "Protected field · Nothing attached")
            }
        }
        var selection: String?
        var pageTitle: String?
        var address = TaskOrigin.webURL(string(window, kAXDocumentAttribute))
        for item in chain {
            if selection == nil { selection = string(item, kAXSelectedTextAttribute)?.trimmed.nonEmpty }
            if string(item, kAXRoleAttribute) == "AXWebArea" {
                pageTitle = string(item, kAXTitleAttribute)?.trimmed.nonEmpty ?? pageTitle
                address = address ?? TaskOrigin.webURL(string(item, kAXURLAttribute)) ?? TaskOrigin.webURL(string(item, kAXDocumentAttribute))
            }
        }
        let safeTitle: String?
        // Browser window titles can include private workspace names. Prefer the
        // page's own title and fall back to its host for linked pages.
        let candidate = address == nil ? title : pageTitle ?? address?.host
        if let candidate, candidate.hasPrefix("/") || candidate.hasPrefix("file://") {
            safeTitle = (candidate as NSString).lastPathComponent
        } else if let link = TaskOrigin.webURL(candidate) {
            safeTitle = link.host
        } else { safeTitle = candidate }
        let reference = TaskOrigin(app: app, label: safeTitle, address: address?.absoluteString, quote: selection)
        var note: String?
        if let selection, selection.count > 3000 { note = "Only the first 3,000 characters are attached." }
        else if selection == nil && address == nil { note = "No selected text or web address was available." }
        return SelectionResult(origin: reference, note: note)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    private static func child(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private static func string(_ element: AXUIElement, _ name: String) -> String? {
        let value = attribute(element, name)
        if let url = value as? URL { return url.absoluteString }
        return value as? String
    }
}
