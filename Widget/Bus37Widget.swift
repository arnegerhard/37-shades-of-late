import SwiftUI
import WidgetKit

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> DeparturesEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (DeparturesEntry) -> Void) {
        if context.isPreview { return completion(.sample()) }
        Task { completion(await load(for: context.family).first ?? .sample()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeparturesEntry>) -> Void) {
        Task {
            let entries = await load(for: context.family)
            // Tells the proxy what's showing now, for it to push once that's wrong (iOS 26 on).
            if let rows = entries.first?.rows, !rows.isEmpty, let until = entries.last?.date {
                await WidgetPushes.report(rows: rows, until: until.addingTimeInterval(60))
            }
            // Ask for fresh live data in 5 minutes; iOS may stretch this to save battery. After a failed
            // fetch, try again in a minute. Asleep, there's nothing to fetch: just whether it's time to
            // wake up, every 20 minutes (as often as the place is asked).
            let failed = entries.first?.rows.contains(where: \.stale) ?? false
            let wait: TimeInterval = entries.first?.awayFrom != nil ? 20 * 60 : failed ? 60 : 5 * 60
            completion(Timeline(entries: entries, policy: .after(.now + wait)))
        }
    }

    /// The favorites of the city you're in, in their saved order. Fetched together, then an entry
    /// per minute so the minutes count down between refreshes. Far from every city, the Lock Screen
    /// widgets sleep, fetching nothing, and the Home Screen's show home's (the city with the most
    /// favorites).
    private func load(for family: WidgetFamily) async -> [DeparturesEntry] { await loadEntries(for: family) }
}

/// The favorites of the city you're in, in their saved order (see `Provider.load`). `pinned`: a map
/// widget's favorite, shown whatever city it's in: the small one shows only it, the others it too.
func loadEntries(for family: WidgetFamily, pinned: Selection? = nil) async -> [DeparturesEntry] {
        let now = Date.now
        let place = await TransitService.widgetPlace()
        if place.isAway, [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) {
            // An entry a minute, on the minute, for home's clock.
            let minute = (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
            return (0..<30).map { DeparturesEntry(date: Date(timeIntervalSinceReferenceDate: minute + Double($0) * 60),
                                                 rows: [], error: nil, awayFrom: Selection.homeCity) }
        }
        var selections = Array(Selection.widgetSelections(near: place.isAway ? Selection.homeCity : place.city).prefix(4))
        if let pinned {
            if family == .systemSmall { selections = [pinned] }
            else if !selections.contains(where: { $0.id == pinned.id }) { selections = Array(([pinned] + selections).prefix(4)) }
        }
        let client: Client = [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) ? .lockscreen : .widget
        let rows = await withTaskGroup(of: (Int, WidgetRow).self) { group in
            for (index, selection) in selections.enumerated() {
                group.addTask {
                    do {
                        let departures = try await TransitService.departures(for: selection, client: client)
                        return (index, WidgetRow(selection: selection, departures: departures))
                    } catch {
                        // Show the times the app (or an earlier widget update) last saw, rather than a dash.
                        if let lastKnown = TransitService.lastKnownDepartures(for: selection) {
                            return (index, WidgetRow(selection: selection, departures: lastKnown, stale: true))
                        }
                        return (index, WidgetRow(selection: selection, departures: [], failed: true, stale: true))
                    }
                }
            }
            var rows = [(Int, WidgetRow)]()
            for await row in group { rows.append(row) }
            return rows.sorted { $0.0 < $1.0 }.map(\.1)
        }
        TransitService.noteShown(rows, in: WidgetsInStep.name(family, isMap: pinned != nil))
        let error = rows.allSatisfy(\.failed) ? "Departures are late too" : nil
        return (0..<15).map { DeparturesEntry(date: now + Double($0) * 60, rows: rows, error: error, pinned: pinned?.id) }
}

/// Reads the family from the widget environment and hands it to the shared views.
struct WidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeparturesEntry

    var body: some View { Bus37WidgetView(entry: entry, family: family) }
}

struct Bus37Widget: Widget {
    /// From iOS 26, the widget is `Bus37PushedWidget`, of the same kind; this one, there too as a widget
    /// bundle can only add widgets for a newer iOS, never leave one out, is then another kind, of no size.
    var body: some WidgetConfiguration {
        if #available(iOS 26.0, *) { Self.configuration(kind: "Bus37Widget.beforePushes", families: []) }
        else { Self.configuration(kind: Self.kind, families: Self.families) }
    }

    static let kind = "Bus37Widget"
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline]

    static func configuration(kind: String = kind, families: [WidgetFamily] = families) -> some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Favorites")
        .description("Minutes until your favorites show up, in the order you arranged them. Be let down without unlocking.")
        .supportedFamilies(families)
    }
}

/// The same widget, fetching again when the proxy pushes that what it shows has gone wrong (iOS 26 on).
@available(iOS 26.0, *)
struct Bus37PushedWidget: Widget {
    var body: some WidgetConfiguration {
        Bus37Widget.configuration().pushHandler(WidgetPushes.self)
    }
}

/// The map widget's timelines: as the favorites widget's, with the favorite it's set to show.
struct MapProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DeparturesEntry { .sample() }

    func snapshot(for configuration: MapWidgetIntent, in context: Context) async -> DeparturesEntry {
        if context.isPreview { return .sample() }
        return await loadEntries(for: context.family, pinned: pinned(configuration)).first ?? .sample()
    }

    func timeline(for configuration: MapWidgetIntent, in context: Context) async -> Timeline<DeparturesEntry> {
        let entries = await loadEntries(for: context.family, pinned: pinned(configuration))
        if let rows = entries.first?.rows, !rows.isEmpty, let until = entries.last?.date {
            await WidgetPushes.report(rows: rows, until: until.addingTimeInterval(60))
        }
        let failed = entries.first?.rows.contains(where: \.stale) ?? false
        return Timeline(entries: entries, policy: .after(.now + (failed ? 60 : 5 * 60)))
    }

    private func pinned(_ configuration: MapWidgetIntent) -> Selection? {
        configuration.favorite.flatMap { chosen in Selection.favorites.first { $0.id == chosen.id } }
    }
}

struct MapWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeparturesEntry

    var body: some View { MapWidgetView(entry: entry, family: family) }
}

/// A favorite's map, with the buses and every favorite's times (see `MapWidgetView`). From iOS 26 it's
/// `Bus37PushedMapWidget`, as the favorites widget is (see `Bus37Widget.body`).
struct Bus37MapWidget: Widget {
    var body: some WidgetConfiguration {
        if #available(iOS 26.0, *) { Self.configuration(kind: "Bus37MapWidget.beforePushes", families: []) }
        else { Self.configuration(kind: Self.kind, families: Self.families) }
    }

    static let kind = "Bus37MapWidget"
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]

    static func configuration(kind: String = kind, families: [WidgetFamily] = families) -> some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MapWidgetIntent.self, provider: MapProvider()) { entry in
            MapWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Favorites map")
        .description("Your stop's route and its buses, with every favorite's minutes. Tap a favorite to put it on the map.")
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}

@available(iOS 26.0, *)
struct Bus37PushedMapWidget: Widget {
    var body: some WidgetConfiguration {
        Bus37MapWidget.configuration().pushHandler(WidgetPushes.self)
    }
}

/// The widgets' push token (one for all of them), and what they show, for the proxy (see
/// proxy/src/widgets.ts): it pushes when a bus they show has moved, and iOS has them fetch again.
struct WidgetPushes {
    private static let tokenKey = "widgetPushToken"
    private static let rowsKey = "widgetPushRows"

    /// After a fetch: what the widgets show now, kept for when the token changes, and sent with it.
    static func report(rows: [WidgetRow], until: Date) async {
        AppGroup.defaults.set(until, forKey: rowsKey)
        lastRows = rows
        guard let token = AppGroup.defaults.data(forKey: tokenKey) else { return }
        try? await TransitService.reportWidgets(token: token, rows: rows, until: until)
    }

    /// The rows last reported, while the extension's still running (a new token sends them again).
    nonisolated(unsafe) private static var lastRows: [WidgetRow] = []

    fileprivate static func tokenChanged(_ token: Data, anyWidgets: Bool) async {
        guard anyWidgets else {
            AppGroup.defaults.removeObject(forKey: tokenKey)
            try? await TransitService.forgetWidgets(token: token)
            return
        }
        AppGroup.defaults.set(token, forKey: tokenKey)
        // The rows as last fetched, if this extension fetched them; else the widgets' next fetch sends them.
        if let until = AppGroup.defaults.object(forKey: rowsKey) as? Date, until > .now, !lastRows.isEmpty {
            try? await TransitService.reportWidgets(token: token, rows: lastRows, until: until)
        }
    }
}

@available(iOS 26.0, *)
extension WidgetPushes: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        let token = pushInfo.token, any = !widgets.isEmpty
        Task { await Self.tokenChanged(token, anyWidgets: any) }
    }
}

/// A watched stop on the Dynamic Island and the Lock Screen (see BusActivity.swift).
struct BusActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BusActivity.self) { context in
            BusActivityView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .padding()
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.attributes.link.tapped(on: "activity"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    // Clear of the island's rounded ends.
                    BusActivityView(attributes: context.attributes, state: state, isStale: context.isStale)
                        .padding(.horizontal, 10)
                }
            } compactLeading: {
                // Shrinks rather than cutting "131" down to "13…".
                LineBadges(parts: context.attributes.badgeParts.showing(express: state.nextIsExpress), font: .system(.caption, design: .rounded).weight(.heavy),
                           round: context.attributes.round ?? false)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } compactTrailing: {
                // A fixed width, its digits against the right end: a timer is laid out as wide as its widest
                // value, and left to itself it pushed the badge into "13…" and its own digits out of sight.
                // Wide enough for two-digit minutes, which a 42-point width cut short as "12:…".
                Group {
                    if context.isStale {
                        Text("gone")
                    } else {
                        Countdown(date: state.next, from: context.attributes.startedAt)
                            .foregroundStyle(state.nextIsLive ? .green : .secondary)
                    }
                }
                // A fixed size, not one that grows with the text size setting: "12:34" has to fit as well as "4:12".
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.trailing)
                .frame(width: 50, alignment: .trailing)
            } minimal: {
                // Sharing the island with another app's activity: what matters from the train is how long
                // there is, so the minutes, green when the bus is on the map. Which bus it is, they know.
                if context.isStale {
                    Image(systemName: "checkmark")
                } else {
                    MinutesLeft(date: state.next, from: context.attributes.startedAt)
                        .foregroundStyle(state.nextIsLive ? .green : .white)
                }
            }
            .widgetURL(context.attributes.link.tapped(on: "island"))
            .keylineTint(LineBadge.red)
        }
    }
}

@main
struct Bus37WidgetBundle: WidgetBundle {
    var body: some Widget {
        // The favorites widget, with pushes where there are any (see `Bus37Widget.body`).
        Bus37Widget()
        Bus37MapWidget()
        if #available(iOS 26.0, *) {
            Bus37PushedWidget()
            Bus37PushedMapWidget()
        }
        BusActivityWidget()
    }
}

#Preview(as: .systemSmall) {
    Bus37Widget()
} timeline: {
    DeparturesEntry.sample()
}

#Preview(as: .accessoryRectangular) {
    Bus37Widget()
} timeline: {
    DeparturesEntry.sample()
    DeparturesEntry.sampleAsleep
}

#Preview(as: .accessoryCircular) {
    Bus37Widget()
} timeline: {
    DeparturesEntry.sampleAsleep
}

#Preview(as: .systemMedium) {
    Bus37MapWidget()
} timeline: {
    DeparturesEntry.sample()
}
