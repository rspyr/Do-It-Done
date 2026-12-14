import SwiftUI

/// Tiny second app, installed only in a disposable simulator by the UI test script.
@main
struct ShareHost: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 30) {
                ShareLink("Share link", item: URL(string: "https://example.com/orchid?token=never-save&page=3")!)
                ShareLink("Share selection", item: "Orchid leaf detail from an article")
            }
        }
    }
}
