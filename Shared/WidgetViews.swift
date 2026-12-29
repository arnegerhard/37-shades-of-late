import AppIntents
import SwiftUI
import WidgetKit

// Widget views live here so the app can render them too (see Screenshots.swift).

/// One favorite and its upcoming departures.
struct WidgetRow: Hashable {
    let selection: Selection
    let departures: [Departure]
    /// Set when this favorite's times couldn't be loaded.
    var failed = false
    /// Set when the latest fetch failed, so the widget should try again soon.
    var stale = false
}

/// The widgets show the favorites, in the order the user arranged them, as line names and
/// minutes until the next departures; with no favorites saved, the line and stop open in the app.
struct DeparturesEntry: TimelineEntry {
    let date: Date
    let rows: [WidgetRow]
    let error: String?
    /// Home, when far from it and every other city: the Lock Screen widgets sleep rather than show
    /// times from somewhere you aren't.
    var awayFrom: City? = nil
    /// The favorite a map widget is set to show first (see `MapWidgetIntent`), by id.
    var pinned: String? = nil

    /// Home's clock, unless it's the one on the Lock Screen already.
    var homeTimeZone: TimeZone? {
        guard let awayFrom else { return nil }
        let home = awayFrom.timeZone
        return home.secondsFromGMT(for: date) == TimeZone.current.secondsFromGMT(for: date) ? nil : home
    }

    /// Departures that haven't left yet at this entry's time.
    func upcoming(_ row: WidgetRow) -> [Departure] {
        row.departures.filter { $0.time > date.addingTimeInterval(-30) }
    }

    func minutes(until departure: Departure) -> Int {
        max(0, Int(departure.time.timeIntervalSince(date) / 60))
    }

    /// "4 · 16 · 31 min", or "now · 9 min".
    func waits(_ row: WidgetRow, count: Int, unit: Bool = true) -> String? {
        Departure.waits(upcoming(row), from: date, count: count, unit: unit, lines: row.selection.isMultiLine,
                        name: { LineBadge.short($0, in: row.selection.city) })
    }

    /// With favorites from more than one city, each row is tagged with its city ("SF", "SEA"),
    /// since line numbers repeat between cities (both have an 8, a 14, a 1 Line...).
    /// Only the rows a widget actually shows count (`visible`), so a Seattle favorite further down
    /// doesn't tag an all-SF Lock Screen.
    func cityTag(for row: WidgetRow, visible: Int) -> String? {
        Set(rows.prefix(visible).map(\.selection.city)).count > 1 ? row.selection.city.code : nil
    }

    /// The same line saved twice in one city (two stops or directions) gets its destination added
    /// to tell them apart.
    func label(for row: WidgetRow) -> String? {
        rows.filter { $0.selection.lineLabel == row.selection.lineLabel && $0.selection.city == row.selection.city }.count > 1
            ? String(row.selection.destination.split(separator: " ").first ?? "")
            : nil
    }

    /// Placeholder rows for previews and the widget gallery.
    static func sample(at date: Date = .now) -> DeparturesEntry {
        let rows = [(Selection.defaultSelection, [4, 16, 31]),
                    (Selection(lineID: "N", lineName: "Judah", directionID: "OB", destination: "Ocean Beach",
                               stopCode: "14447", stopName: "Duboce Ave & Church St"), [2, 11, 20]),
                    (Selection(lineID: "22", lineName: "Fillmore", directionID: "IB", destination: "Mission Bay",
                               stopCode: "13254", stopName: "Church St & Market St"), [9, 21])]
            .map { selection, waits in
                WidgetRow(selection: selection, departures: waits.map { Departure(time: date + Double($0) * 60 + 20, isLive: true) })
            }
        return DeparturesEntry(date: date, rows: rows, error: nil)
    }
}

extension DeparturesEntry {
    /// The sleeping widgets, for previews.
    static var sampleAsleep: DeparturesEntry {
        DeparturesEntry(date: .now, rows: [], error: nil, awayFrom: .nyc)
    }
}

extension Selection {
    /// bus37://open?s=… with the whole choice inside, so a widget tap opens exactly this line and
    /// stop on the app's map, favorite or not.
    var openURL: URL {
        var components = URLComponents()
        components.scheme = "bus37"
        components.host = "open"
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        components.queryItems = [URLQueryItem(name: "s", value: data.base64EncodedString())]
        return components.url!
    }

    /// The choice a widget tap's `openURL` carries, or nil for any other link.
    init?(openURL url: URL) {
        guard url.scheme == "bus37", url.host() == "open",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "s" })?.value,
              let data = Data(base64Encoded: value),
              let selection = try? JSONDecoder().decode(Selection.self, from: data)
        else { return nil }
        self = selection
    }
}

extension URL {
    /// This widget link, saying where it was tapped: "home" (a Home Screen widget), "lock" (a Lock Screen
    /// widget), "activity" (a Live Activity on the Lock Screen) or "island" (the Dynamic Island), for Journey.
    func tapped(on place: String) -> URL { appending(queryItems: [URLQueryItem(name: "on", value: place)]) }

    /// Where a widget link was tapped, if it says.
    var tappedOn: String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on" }?.value
    }
}

/// A tap target for one row: the whole widget opens the first row, and where iOS allows it each
/// row opens its own line. The medium widget takes a Link per row; the Lock Screen and small widget
/// only take one URL for the whole widget, but from iOS 18 a button can open a URL there too.
private struct OpensRow: ViewModifier {
    let row: WidgetRow
    let family: WidgetFamily

    func body(content: Content) -> some View {
        switch family {
        case .systemMedium, .systemLarge:
            Link(destination: row.selection.openURL.tapped(on: "home")) { content }
        case .accessoryRectangular:
            // Not OpenURLIntent: from the Lock Screen it runs (the row blinks) but doesn't open the app
            // for a bus37:// link. An intent that opens the app and leaves the stop for it does.
            Button(intent: OpenStopIntent(row.selection)) { content }.buttonStyle(.plain)
        default:
            content
        }
    }
}

/// A Lock Screen row's tap: opens the app, which then shows that row's line and stop on its map.
/// The stop waits in the App Group until the app takes it (see `WidgetTap`), so it gets there whether
/// iOS runs this in the app or in the widget.
struct OpenStopIntent: AppIntent {
    static var title: LocalizedStringResource = "Open stop"
    static var openAppWhenRun = true
    static var isDiscoverable = false

    @Parameter(title: "Stop") var link: String

    init() {}

    init(_ selection: Selection) {
        link = selection.openURL.tapped(on: "lock").absoluteString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppGroup.defaults.set(link, forKey: WidgetTap.linkKey)
        AppGroup.defaults.set(Date.now, forKey: WidgetTap.dateKey)
        NotificationCenter.default.post(name: WidgetTap.notification, object: nil)
        return .result()
    }
}

/// The stop a Lock Screen row was tapped for, handed from `OpenStopIntent` to the app.
enum WidgetTap {
    static let linkKey = "widgetTapLink"
    static let dateKey = "widgetTapDate"
    static let notification = Notification.Name("widgetTap")

    /// The tapped stop's link, once: taken out as it's read, and only if it was tapped just now.
    static func take() -> URL? {
        let defaults = AppGroup.defaults
        defer {
            defaults.removeObject(forKey: linkKey)
            defaults.removeObject(forKey: dateKey)
        }
        guard let link = defaults.string(forKey: linkKey).flatMap(URL.init(string:)),
              let date = defaults.object(forKey: dateKey) as? Date, Date.now.timeIntervalSince(date) < 60
        else { return nil }
        return link
    }
}

struct RefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh departures"
    func perform() async throws -> some IntentResult { .result() }
}

struct Bus37WidgetView: View {
    let entry: DeparturesEntry
    let family: WidgetFamily

    private let maxRows = 4

    var body: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline:
            LockScreenView(entry: entry, family: family)
        default:
            homeScreen
        }
    }

    private var homeScreen: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 7 : 6) {
            if let error = entry.error, entry.rows.isEmpty {
                Spacer()
                Text(error).font(.caption).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(entry.rows.prefix(maxRows), id: \.self) { row($0).modifier(OpensRow(row: $0, family: family)) }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(entry.rows.first?.selection.openURL.tapped(on: "home"))
        .overlay(alignment: .bottomTrailing) {
            Button(intent: RefreshIntent()) {
                Image(systemName: "arrow.clockwise").font(.caption2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
        }
        // Four rows only fit up to "large" text; beyond that iOS would push the last one out.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func row(_ row: WidgetRow) -> some View {
        let next = entry.upcoming(row).first
        let small = family == .systemSmall
        return HStack(alignment: .center, spacing: small ? 5 : 8) {
            if let tag = entry.cityTag(for: row, visible: maxRows) {
                if small {
                    // No room for the outlined tag in the small widget: a tiny code before the badge.
                    Text(tag)
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 19, alignment: .leading)
                } else {
                    CityTag(code: tag)
                }
            }
            // The badge always shows the whole line name ("37", "C Line"): it keeps its full width and
            // the waits shrink instead. Long names get a smaller font in the small widget.
            let longName = row.selection.lineLabel.count > 3
            LineBadges(parts: row.selection.badgeParts,
                       font: .system(small ? (longName ? .caption2 : .footnote) : .subheadline, design: .rounded).weight(.heavy),
                       round: row.selection.roundBadge)
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(2)
            if !small, let label = entry.label(for: row) {
                Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 2)
            // The small widget drops "min" so two waits always fit next to the badge.
            Group {
                if entry.upcoming(row).isEmpty {
                    Text(row.failed ? "–" : "none")
                } else {
                    // Combined lines get a badge per wait: one fewer of them fits.
                    WaitsLabel(departures: entry.upcoming(row), date: entry.date,
                               count: (small ? 2 : 4) - (row.selection.isMultiLine ? 1 : 0), selection: row.selection,
                               unit: !small, badgeFont: .system(size: small ? 9 : 10, weight: .heavy, design: .rounded))
                }
            }
                .font(.system(small ? .callout : .subheadline, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
                .foregroundStyle(next?.isLive == true ? .green : .secondary)
        }
    }
}

/// Lock Screen layouts. iOS tints these monochrome, so they rely on weight and layout, not color.
struct LockScreenView: View {
    let entry: DeparturesEntry
    let family: WidgetFamily

    var body: some View {
        Group {
            if let home = entry.awayFrom {
                asleep(home: home)
            } else {
                switch family {
                case .accessoryCircular: circular
                case .accessoryInline: inline
                default: rectangular
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(entry.rows.first?.selection.openURL.tapped(on: "lock"))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 0) {
            if entry.rows.isEmpty {
                Text(entry.error ?? "No favorites yet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(entry.rows.prefix(3), id: \.self) { row in
                HStack(spacing: 6) {
                    if let tag = entry.cityTag(for: row, visible: 3) {
                        Text(tag).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                            .frame(width: 22, alignment: .leading)
                    }
                    Text(row.selection.shortLineLabel)
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .widgetAccentable()
                    if let label = entry.label(for: row) {
                        Text(label).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    Text(entry.waits(row, count: 2) ?? "–")
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .modifier(OpensRow(row: row, family: family))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The first favorite only: its line and the minutes to its next departure.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -2) {
                // The line that comes next, for a combined stop; with a diamond, an express train.
                Text((entry.rows.first.flatMap { entry.upcoming($0).first?.express } == true ? "⬥" : "")
                     + (entry.rows.first.flatMap { row in entry.upcoming(row).first?.line.map { LineBadge.short($0, in: row.selection.city) } }
                     ?? entry.rows.first?.selection.shortLineLabel ?? "–"))
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .widgetAccentable()
                if let row = entry.rows.first, let next = entry.upcoming(row).first {
                    Text("\(entry.minutes(until: next))")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("min").font(.system(size: 10))
                } else {
                    Text("–").font(.system(size: 22, weight: .semibold, design: .rounded))
                }
            }
        }
    }

    /// "37 4m · N 2m · 22 9m": each favorite's next departure.
    private var inline: some View {
        let parts = entry.rows.prefix(3).map { row -> String in
            let name = [entry.cityTag(for: row, visible: 3), row.selection.shortLineLabel].compactMap { $0 }.joined(separator: " ")
            guard let next = entry.upcoming(row).first else { return "\(name) –" }
            let minutes = entry.minutes(until: next)
            return "\(name) \(next.express == true ? "⬥" : "")\(minutes == 0 ? "now" : "\(minutes)m")"
        }
        return Text(parts.isEmpty ? "No favorites yet" : parts.joined(separator: " · "))
    }

    /// Far from every city: above the clock, the date, as if there were no widget at all; in the
    /// others, dimmed, the time at home and that it'll be back with you. With home's clock the same as
    /// this one, just "zzz" (not a moon: it sleeps all day too).
    @ViewBuilder private func asleep(home: City) -> some View {
        let zzz = Image(systemName: "zzz")
        switch family {
        case .accessoryInline:
            Text(entry.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground().opacity(0.5)
                if let timeZone = entry.homeTimeZone {
                    VStack(spacing: -1) {
                        Text(home.code).font(.system(size: 10, weight: .heavy, design: .rounded))
                        // "7:45", as the Lock Screen's clock has it.
                        Text(entry.date.formatted(Date.VerbatimFormatStyle(
                            format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits)",
                            timeZone: timeZone, calendar: .current)))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(.secondary)
                } else {
                    zzz.font(.system(size: 20)).foregroundStyle(.secondary)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                if let timeZone = entry.homeTimeZone {
                    HStack(spacing: 6) {
                        Text(home.code).font(.system(.headline, design: .rounded).weight(.heavy))
                        Text(entry.date.formatted(Self.clock(in: timeZone)))
                            .font(.system(.headline, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                    }
                }
                Text("\(zzz) till you're back").font(.caption)
            }
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// "1:40 PM" in `timeZone`.
    private static func clock(in timeZone: TimeZone) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = timeZone
        return style
    }
}

/// A small outlined city code ("SF", "SEA") in front of a line badge, in widgets and the favorites list.
struct CityTag: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.secondary)
            .frame(width: 24)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.6), lineWidth: 1))
    }
}

/// Has the widgets fetch again when the app, open, has newer times than they show (see `TransitService.noteShown`).
enum WidgetsInStep {
    static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline]

    static func name(_ family: WidgetFamily, isMap: Bool) -> String { "\(isMap ? "map" : "list")-\(family.rawValue)" }

    @MainActor private static var reloadedAt = Date.distantPast

    /// At most every half a minute: a widget whose fetch failed, or that hasn't got to it yet, isn't hurried.
    @MainActor static func check(_ departures: [Departure], for selection: Selection) {
        guard Date.now.timeIntervalSince(reloadedAt) > 30,
              TransitService.widgetsAreOff(departures, for: selection, widgets: families.flatMap { [name($0, isMap: false), name($0, isMap: true)] })
        else { return }
        reloadedAt = .now
        WidgetCenter.shared.reloadAllTimelines()
    }
}
