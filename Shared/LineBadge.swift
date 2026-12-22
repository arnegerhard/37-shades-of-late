import SwiftUI

/// What a line's badge looks like: a rectangle for most buses, else as the agency's signs have it.
enum BadgeShape: String, Codable, Hashable {
    case rectangle, circle
    /// Los Angeles' busways, the G and J, where its rail lines have circles.
    case square
    /// New York's 6, 7 and F when they run express, skipping stops their circles make.
    case diamond
}

/// Line number on a colored tag: Muni red (matching the app icon) unless given the line's own colors.
struct LineBadge: View {
    let line: String
    var font: Font = .system(.caption, design: .rounded).weight(.heavy)
    var color: Color = LineBadge.red
    var textColor: Color = .white
    /// A circle (a pill for a longer name, BART's "OAK"), as New York's subway, Muni Metro and Sound Transit have them; see
    /// `shape(of:in:)`. `line` is what it says (see `short`), `spoken` what VoiceOver says, the whole name.
    var shape = BadgeShape.rectangle
    var spoken: String? = nil

    nonisolated static let red = Color(red: 0.75, green: 0.1, blue: 0.15)

    var body: some View {
        // VoiceOver says the whole name: "Yellow", not "Y".
        let text = Text(line).font(font).foregroundStyle(textColor).accessibilityLabel(shape == .diamond ? "\(spoken ?? line) express" : spoken ?? line)
        switch shape {
        case .circle:
            AtLeastSquare { text.padding(.horizontal, 4).padding(.vertical, 2) }
                .background(color, in: Capsule())
        case .square:
            AtLeastSquare { text.padding(.horizontal, 4).padding(.vertical, 2) }
                .background(color, in: RoundedRectangle(cornerRadius: 3))
        case .diamond:
            // Its points reach a little past a circle's edge, as on the signs, so the letter keeps its size.
            AtLeastSquare { text.padding(.horizontal, 4).padding(.vertical, 2) }
                .padding(.horizontal, 2)
                .background { Diamond().fill(color).padding(.vertical, -2) }
        case .rectangle:
            text
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(color, in: RoundedRectangle(cornerRadius: 4))
        }
    }

    /// The shape of `id`'s badge in `city`; `express`, for one of its trains running express.
    static func shape(of id: String, in city: City, express: Bool = false) -> BadgeShape {
        guard isRound([id], in: city) else { return .rectangle }
        if express { return .diamond }
        return city == .la && laBusways.contains(id) ? .square : .circle
    }

    /// Los Angeles' busways: squares on Metro's maps and signs.
    private static let laBusways: Set = ["G", "J"]

    /// Whether `ids` (combined, "KLM") are all lines with a badge each, famously round (or nearly: see `shape`): New York's
    /// subway (one letter or number, and the S shuttles; its buses all have more) and Muni Metro's
    /// J, K, L, M, N and T, and its historic streetcars, the E and F (not the "KBUS" or "FBUS"
    /// standing in for one), BART's lines (a "Y" for Yellow: their names would crowd out everything
    /// next to them, four at a stop), and Sound Transit's 1, 2 and T Lines and its Sounder trains, the N and
    /// S Lines (not King County Metro's RapidRide "A Line" and on, nor the "2 Line Shuttle" bus).
    /// As the site's (pages/s.html, src/card.ts).
    static func isRound(_ ids: [String], in city: City) -> Bool {
        !ids.isEmpty && ids.allSatisfy { id in
            switch city {
            case .nyc: id.count == 1 || id.hasPrefix("S ")
            case .sf: ["E", "F", "J", "K", "L", "M", "N", "T"].contains(id) || bartInitials[id] != nil
            case .seattle: ["1 Line", "2 Line", "T Line", "N Line", "S Line"].contains(id)
            case .boston: bostonSubway[id] != nil
            case .chicago: chicagoL[id] != nil
            case .dc: dcMetro[id] != nil
            case .la: laMetro[id] != nil
            }
        }
    }



    /// Boston's lines' colors: the subway's own (`bostonSubway`), and the rest by what they are: the
    /// Silver Line's buses silver, the other buses the MBTA's yellow, commuter rail purple, ferries teal.
    private static func bostonColor(of id: String) -> (hex: String, darkText: Bool)? {
        if let subway = bostonSubway[id] { return (subway.hex, false) }
        if id.hasPrefix("SL") { return ("#7C878E", false) }
        switch Line.known(id, in: .boston)?.mode {
        case "bus": return ("#FFC72C", true)
        case "rail": return ("#80276C", false)
        case "ferry": return ("#008EAA", false)
        default: return nil
        }
    }

    /// Chicago's 'L', in its colors, as initials (two letters where two lines share one: the Blue and
    /// Brown, the Purple and Pink).
    private static let chicagoL: [String: (short: String, hex: String)] = [
        "Red": ("R", "#C60C30"), "Blue": ("B", "#00A1DE"), "Brown": ("BR", "#62361B"), "Green": ("G", "#009B3A"),
        "Orange": ("O", "#F9461C"), "Purple": ("P", "#522398"), "Pink": ("PK", "#E27EA6"), "Yellow": ("Y", "#F9E300"),
    ]

    /// Washington's Metrorail, as its signs say its lines (two letters each), in their colors.
    private static let dcMetro: [String: (short: String, hex: String, darkText: Bool)] = [
        "Red": ("RD", "#BF0D3E", false), "Orange": ("OR", "#ED8B00", false), "Blue": ("BL", "#009CDE", false),
        "Silver": ("SV", "#919D9D", true), "Green": ("GR", "#00B140", false), "Yellow": ("YL", "#FFD100", true),
    ]

    /// LA Metro's rail lines and busways, by their letters in their colors, as its signs have them.
    private static let laMetro: [String: (hex: String, darkText: Bool)] = [
        "A": ("#0072BC", false), "B": ("#EB131B", false), "C": ("#58A738", false), "D": ("#A05DA5", false),
        "E": ("#FDB913", true), "K": ("#E56DB1", false), "G": ("#FC4C02", false), "J": ("#ADB8BF", true),
    ]

    /// Boston's subway: its lines as the MBTA's signs say them, in their colors (the Green Line's
    /// branches by their letters; the Mattapan trolley's is the Red Line's).
    private static let bostonSubway: [String: (short: String, hex: String)] = [
        "Red": ("RL", "#DA291C"), "Orange": ("OL", "#ED8B00"), "Blue": ("BL", "#003DA5"), "Mattapan": ("M", "#DA291C"),
        "B": ("B", "#00843D"), "C": ("C", "#00843D"), "D": ("D", "#00843D"), "E": ("E", "#00843D"),
    ]

    /// `id` as its badge says it in `city`: BART's Yellow a "Y", Sound Transit's "1 Line" a "1",
    /// Boston's Red Line an "RL"; as it is otherwise. (Red, Orange and Blue are lines in San
    /// Francisco, Boston, Chicago and Washington, so it takes the city.)
    static func short(_ id: String, in city: City) -> String {
        guard isRound([id], in: city) else { return id }
        switch city {
        case .sf: return bartInitials[id] ?? id
        case .boston: return bostonSubway[id]?.short ?? id
        case .chicago: return chicagoL[id]?.short ?? id
        case .dc: return dcMetro[id]?.short ?? id
        case .la: return id
        case .seattle: return id.hasSuffix(" Line") ? String(id.dropLast(5)) : id
        case .nyc: return id
        }
    }

    /// BART's lines, by their colors (the airport connector, "OAK", keeps its name in its circle).
    private static let bartInitials = ["Red": "R", "Orange": "O", "Yellow": "Y", "Green": "G", "Blue": "B", "OAK": "OAK"]
}

/// A square on its point, its corners a little soft.
private struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        let points = [CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY),
                      CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)]
        let radius = min(rect.width, rect.height) * 0.06
        var path = Path()
        path.move(to: CGPoint(x: (points[3].x + points[0].x) / 2, y: (points[3].y + points[0].y) / 2))
        for i in 0..<4 { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 4], radius: radius) }
        path.closeSubpath()
        return path
    }
}

/// At least as wide as it is tall, so one character in a capsule makes a circle.
private struct AtLeastSquare: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: max(size.width, size.height), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size))
    }
}

extension LineBadge {
    /// The colors of the lines with badges of their own, as the agencies publish them (the line
    /// map's GTFS colors): "#RRGGBB", and whether the letters on it are black (New York's yellow
    /// lines). Those with round badges, BART's lines, and Seattle's RapidRide, in its dark red.
    /// A line's colors: those picked here (for trains and named lines, as on their signs), else those its
    /// agency publishes (Muni's buses navy, Seattle's Metro yellow), else none: the app's red.
    static func color(of id: String, in city: City) -> (hex: String, darkText: Bool)? {
        chosenColor(of: id, in: city) ?? PublishedColors.color(of: id, in: city)
    }

    private static func chosenColor(of id: String, in city: City) -> (hex: String, darkText: Bool)? {
        switch city {
        case .nyc:
            switch id {
            case "1", "2", "3": ("#D82233", false)
            case "4", "5", "6": ("#009952", false)
            case "7": ("#9A38A1", false)
            case "A", "C", "E": ("#0062CF", false)
            case "B", "D", "F", "M": ("#EB6800", false)
            case "G": ("#799534", false)
            case "J", "Z": ("#8E5C33", false)
            case "N", "Q", "R", "W": ("#F6BC26", true)
            case "L": ("#7C858C", false)
            case _ where id.hasPrefix("S "): ("#7C858C", false)
            default: nil
            }
        case .sf:
            switch id {
            case "J": ("#A96614", false)
            case "K": ("#437C93", false)
            case "L": ("#942D83", false)
            case "M": ("#008547", false)
            case "N": ("#005B95", false)
            case "T": ("#BF2B45", false)
            // Muni's tan for the F; the E isn't in its data while it isn't running, so the grey its
            // route logo has.
            case "F": ("#B49A36", true)
            case "E": ("#666666", false)
            // BART's lines, by their colors.
            case "Red": ("#FF0000", false)
            case "Orange": ("#FF9933", true)
            case "Yellow": ("#FFFF33", true)
            case "Green": ("#339933", false)
            case "Blue": ("#0099CC", false)
            case "OAK": ("#B0BEC7", true)
            default: nil
            }
        case .seattle:
            switch id {
            case "1 Line": ("#28813F", false)
            case "2 Line": ("#007CAD", false)
            case "T Line": ("#F38B00", true)
            case "N Line", "S Line": ("#9AB6D3", true)
            case "A Line", "B Line", "C Line", "D Line", "E Line", "F Line", "G Line", "H Line": ("#9C182F", false)
            default: nil
            }
        case .boston:
            bostonColor(of: id)
        case .chicago:
            chicagoL[id].map { ($0.hex, $0.hex == "#F9E300") }
        case .dc:
            dcMetro[id].map { ($0.hex, $0.darkText) }
        case .la:
            laMetro[id].map { ($0.hex, $0.darkText) }
        }
    }
}

/// One badge of a choice's: some of its lines, in their color where they have a famous one.
struct BadgePart: Codable, Hashable {
    let label: String
    /// "#RRGGBB"; the app's red without one.
    var color: String? = nil
    var darkText = false
    /// Round, or a rectangle; as the whole choice's (`LineBadges.round`) when not set, as in Live
    /// Activities started before parts had their own.
    var round: Bool? = nil
    /// Its shape, where `round` doesn't say it all; not set in Live Activities started before there were others.
    var shape: BadgeShape? = nil

    /// The same badge for an express train: its line's circle a diamond.
    var express: BadgePart {
        guard round == true else { return self }
        var part = self
        part.shape = .diamond
        return part
    }
}

extension [BadgePart] {
    /// These badges when the train they're next to is `next`: a single line's a diamond if that one runs
    /// express. Several lines' stay as they are, saying which lines, not which train.
    func showing(express: Bool?) -> [BadgePart] {
        count == 1 && express == true ? map(\.express) : self
    }
}

extension Selection {
    /// Whether this choice's badge is round (see `LineBadge.isRound`).
    var roundBadge: Bool { LineBadge.isRound(lineIDs, in: city) }

    /// `lineLabel` with each line as its badge says it, for where there are no badges, only text (the
    /// Lock Screen widgets): "BGRY" for BART's Blue, Green, Red and Yellow, "12" for the 1 and 2 Lines.
    var shortLineLabel: String {
        let ids = lineIDs.map { LineBadge.short($0, in: city) }
        return ids.joined(separator: ids.allSatisfy { $0.count == 1 } ? "" : "·")
    }

    /// Its badges: one, in the app's red ("37", "5·21"), except for lines with badges of their own:
    /// subway, Muni Metro and Sound Transit lines come round and in their colors, a circle each, those
    /// sharing a color next to each other, as on New York's signs (the A, C and E in three blue circles,
    /// then the 2 in red), and RapidRide in its dark red. Any others with them share a red rectangle
    /// (the K, L and M in their circles, then a 24).
    var badgeParts: [BadgePart] {
        guard lineIDs.contains(where: { LineBadge.color(of: $0, in: city) != nil }) else { return [BadgePart(label: lineLabel)] }
        var groups: [(color: (hex: String, darkText: Bool)?, round: Bool, ids: [String])] = []
        // A line caught at more than one stop is one badge.
        for id in lineIDs where !groups.contains(where: { $0.ids.contains(id) }) {
            let color = LineBadge.color(of: id, in: city), round = LineBadge.isRound([id], in: city)
            if let i = groups.firstIndex(where: { $0.color?.hex == color?.hex && $0.round == round }) {
                groups[i].ids.append(id)
            } else {
                groups.append((color, round, [id]))
            }
        }
        // The lines in rectangles (buses, mostly) share one, in the color most of them have (the 14 and 49 in
        // Muni's navy, the 14R with them): split by color, they'd be too small to read.
        let plain = groups.filter { !$0.round }
        if plain.count > 1 {
            let main = plain.max { $0.ids.count < $1.ids.count }!.color
            let ids = lineIDs.filter { id in plain.contains { $0.ids.contains(id) } }
            groups = groups.filter(\.round) + [(main, false, ids.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } })]
        }
        return groups.flatMap { color, round, ids in
            round
                ? ids.map { BadgePart(label: LineBadge.short($0, in: city), color: color?.hex, darkText: color?.darkText ?? false, round: true,
                                      shape: LineBadge.shape(of: $0, in: city)) }
                : [BadgePart(label: ids.joined(separator: ids.allSatisfy { $0.count == 1 } ? "" : "·"),
                             color: color?.hex, darkText: color?.darkText ?? false, round: false)]
        }
    }
}

/// A choice's badges side by side (see `Selection.badgeParts`), or with `columns`, in rows of that
/// many, for where there's height to spare and not width (three or four BART lines at a stop, or
/// four buses, each its own badge then).
struct LineBadges: View {
    let parts: [BadgePart]
    var font: Font = .system(.caption, design: .rounded).weight(.heavy)
    var round = false
    var columns: Int? = nil

    var body: some View {
        // In rows, a rectangle for several lines ("2·120·121·124") is a badge per line, so it stacks too.
        let parts = columns == nil ? parts : parts.flatMap { part in
            let ids = part.label.split(separator: "·").map(String.init)
            return ids.count > 1 ? ids.map { BadgePart(label: $0, color: part.color, darkText: part.darkText, round: part.round, shape: part.shape) } : [part]
        }
        if let columns, parts.count > columns {
            Grid(alignment: .leading, horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(Array(stride(from: 0, to: parts.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(parts[start..<min(start + columns, parts.count)], id: \.self, content: badge)
                    }
                }
            }
        } else {
            HStack(spacing: 3) {
                ForEach(parts, id: \.self, content: badge)
            }
        }
    }

    private func badge(_ part: BadgePart) -> some View {
        LineBadge(line: part.label, font: font, color: Color(hex: part.color) ?? LineBadge.red,
                  textColor: part.darkText ? .black : .white, shape: part.shape ?? (part.round ?? round ? .circle : .rectangle))
    }
}

extension Color {
    /// A "#RRGGBB" color, as the proxy sends official GTFS route colors.
    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

extension LineBadge {
    /// One line's badge, as on the line map: round and in its color where it has one (see
    /// `isRound`, `color`), else a rectangle in its color or the app's red.
    static func single(_ id: String, in city: City, font: Font, express: Bool = false) -> LineBadge {
        let color = Self.color(of: id, in: city)
        return LineBadge(line: short(id, in: city), font: font, color: Color(hex: color?.hex) ?? red,
                         textColor: color?.darkText == true ? .black : .white, shape: shape(of: id, in: city, express: express), spoken: id)
    }
}

/// A stop's next few waits, as `Departure.waits` words them, but for combined lines with each one's
/// badge in front instead of its name: [A] 2 · [C] 5 · [E] 6 min. A single line's are just minutes,
/// but for its express trains, which get their diamond: 4 · <6> 9 min.
/// The minutes take the font and color around it; the badges, `badgeFont`, a size or so smaller.
struct WaitsLabel: View {
    let departures: [Departure]
    let date: Date
    let count: Int
    let city: City
    /// Whether every wait says its line, or only the express ones.
    let isMultiLine: Bool
    /// The line, for departures that don't say theirs.
    let lineID: String
    var unit = true
    var badgeFont: Font = .system(.caption2, design: .rounded).weight(.heavy)

    init(departures: [Departure], date: Date, count: Int, selection: Selection, unit: Bool = true,
         badgeFont: Font = .system(.caption2, design: .rounded).weight(.heavy)) {
        self.init(departures: departures, date: date, count: count, city: selection.city, isMultiLine: selection.isMultiLine,
                  lineID: selection.lineID, unit: unit, badgeFont: badgeFont)
    }

    init(departures: [Departure], date: Date, count: Int, city: City, isMultiLine: Bool = false, lineID: String, unit: Bool = true,
         badgeFont: Font = .system(.caption2, design: .rounded).weight(.heavy)) {
        self.departures = departures
        self.date = date
        self.count = count
        self.city = city
        self.isMultiLine = isMultiLine
        self.lineID = lineID
        self.unit = unit
        self.badgeFont = badgeFont
    }

    var body: some View {
        let next = Array(departures.filter { $0.time > date.addingTimeInterval(-30) }.prefix(count))
        if isMultiLine || next.contains(where: { $0.express == true }) {
            HStack(spacing: 3) {
                ForEach(Array(next.enumerated()), id: \.offset) { i, departure in
                    if i > 0 { Text("·").padding(.horizontal, 1) }
                    if isMultiLine || departure.express == true, let line = departure.line ?? (isMultiLine ? nil : lineID) {
                        LineBadge.single(line, in: city, font: badgeFont, express: departure.express == true).fixedSize()
                    }
                    Text(wait(departure, last: i == next.count - 1))
                }
            }
        } else {
            Text(Departure.waits(next, from: date, count: count, unit: unit) ?? "")
        }
    }

    /// "4", "now", or "16 min" for the last one (but not "now min").
    private func wait(_ departure: Departure, last: Bool) -> String {
        let minutes = max(0, Int(departure.time.timeIntervalSince(date) / 60))
        return minutes == 0 ? "now" : "\(minutes)" + (unit && last ? " min" : "")
    }
}

/// The colors each city's agencies publish for their lines (GTFS route colors), from the line map the
/// app keeps (see `TransitService.cachedLineMap`), read once. The app copies them to the App Group for
/// the widgets, which haven't the line map.
enum PublishedColors {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var loaded: [City: [String: (hex: String, darkText: Bool)]] = [:]

    static func color(of id: String, in city: City) -> (hex: String, darkText: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        if loaded[city] == nil { loaded[city] = read(city) }
        return loaded[city]?[id]
    }

    /// New colors for `city` (a newer line map): kept, and copied for the widgets.
    static func update(_ lines: [(id: String, color: String?, textColor: String?)], in city: City) {
        let colors = table(lines)
        lock.lock()
        loaded[city] = colors
        lock.unlock()
        let stored = colors.mapValues { [$0.hex, $0.darkText ? "1" : "0"] }
        if let url = shared(city), let data = try? JSONEncoder().encode(stored) { try? data.write(to: url, options: .atomic) }
    }

    private static func read(_ city: City) -> [String: (hex: String, darkText: Bool)] {
        if let url = shared(city), let data = try? Data(contentsOf: url),
           let stored = try? JSONDecoder().decode([String: [String]].self, from: data) {
            return stored.compactMapValues { $0.count == 2 ? ($0[0], $0[1] == "1") : nil }
        }
        // In the app, from its line map, and copied for the widgets; a widget has none, and its red.
        let colors = table(TransitService.cachedLineMapColors(in: city))
        if !colors.isEmpty, let url = shared(city),
           let data = try? JSONEncoder().encode(colors.mapValues { [$0.hex, $0.darkText ? "1" : "0"] }) {
            try? data.write(to: url, options: .atomic)
        }
        return colors
    }

    /// Lines with a color worth showing: not none, nor white (a blank on the map).
    private static func table(_ lines: [(id: String, color: String?, textColor: String?)]) -> [String: (hex: String, darkText: Bool)] {
        var colors: [String: (hex: String, darkText: Bool)] = [:]
        for line in lines {
            guard let hex = line.color?.uppercased(), hex.count == 7, hex.hasPrefix("#"), hex != "#FFFFFF" else { continue }
            let dark = line.textColor.map { luminance($0) < 0.5 } ?? (luminance(hex) > 0.6)
            colors[line.id] = (hex, dark)
        }
        return colors
    }

    private static func luminance(_ hex: String) -> Double {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return 0 }
        let r = Double((value >> 16) & 0xFF) / 255, g = Double((value >> 8) & 0xFF) / 255, b = Double(value & 0xFF) / 255
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    private static func shared(_ city: City) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.info.jetsons.bus37")?
            .appending(path: "LineColors-\(city.rawValue).json")
    }
}
