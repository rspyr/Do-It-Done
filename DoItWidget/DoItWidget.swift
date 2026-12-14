import SwiftUI
import WidgetKit

struct DoItWidgetEntry: TimelineEntry {
    let date: Date
    var count: Int = UserDefaults(suiteName: "group.com.aaronmakhoffman.doitdone")?.integer(forKey: "inboxCount") ?? 0
    var inboxLabel: String { count == 0 ? "Inbox clear" : "\(count) in Inbox" }
}

struct DoItWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> DoItWidgetEntry {
        DoItWidgetEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (DoItWidgetEntry) -> Void) {
        completion(DoItWidgetEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DoItWidgetEntry>) -> Void) {
        let entry = DoItWidgetEntry(date: Date())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct DoItWidgetView: View {
    var entry: DoItWidgetEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "checkmark.circle")
                .font(.title2.weight(.bold))
                .widgetAccentable()
        case .accessoryInline:
            Label("Do It Done", systemImage: "checkmark.circle")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Label("Do It Done", systemImage: "checkmark.circle")
                    .font(.caption.weight(.bold))
                Text(entry.inboxLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        default:
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(.secondarySystemBackground))
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.title2.weight(.black))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Do It Done")
                        .font(.headline.weight(.bold))
                    Text(entry.inboxLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if family == .systemMedium, let url = URL(string: "doitdone://capture") {
                    Link(destination: url) { Label("Quick Capture", systemImage: "plus.circle.fill").font(.caption.bold()) }
                }
                Spacer(minLength: 0)
            }
            .containerBackground(Color(.systemBackground), for: .widget)
        }
    }
}

struct DoItWidget: Widget {
    let kind = "DoItDoneWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DoItWidgetProvider()) { entry in
            DoItWidgetView(entry: entry)
                .widgetURL(URL(string: entry.count > 0 ? "doitdone://inbox" : "doitdone://today"))
        }
        .configurationDisplayName("Do It Done")
        .description("Open Today or review your Inbox. Quick Capture is available on the medium widget.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryInline,
            .accessoryRectangular
        ])
    }
}

@main
struct DoItWidgetBundle: WidgetBundle {
    var body: some Widget {
        DoItWidget()
    }
}
