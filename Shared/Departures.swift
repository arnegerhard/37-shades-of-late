import Foundation

/// A city the proxy has live data for.
enum City: String, Codable, CaseIterable, Identifiable {
    case sf, seattle, nyc, boston, chicago, dc, la

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sf: "San Francisco"
        case .seattle: "Seattle"
        case .nyc: "New York"
        case .boston: "Boston"
        case .chicago: "Chicago"
        case .dc: "Washington, D.C."
        case .la: "Los Angeles"
        }
    }

    /// The name ending a sentence: "Washington, D.C." has its period already.
    var endingSentence: String { name.hasSuffix(".") ? name : name + "." }

    /// For the city switcher, where six don't fit with "San Francisco" and "New York" spelled out.
    var shortName: String {
        switch self {
        case .sf: "SF"
        case .nyc: "NYC"
        case .dc: "DC"
        case .la: "LA"
        default: name
        }
    }

    /// Short tag for tight spaces like widgets, where lines from two cities sit side by side.
    var code: String {
        switch self {
        case .sf: "SF"
        case .seattle: "SEA"
        case .nyc: "NYC"
        case .boston: "BOS"
        case .chicago: "CHI"
        case .dc: "DC"
        case .la: "LA"
        }
    }

    /// The city's clock, for the sleeping Lock Screen widgets' time at home.
    var timeZone: TimeZone {
        switch self {
        case .nyc, .boston, .dc: TimeZone(identifier: "America/New_York")!
        case .chicago: TimeZone(identifier: "America/Chicago")!
        case .sf, .seattle, .la: TimeZone(identifier: "America/Los_Angeles")!
        }
    }

    /// What mostly runs here, for the page's wording; a stop's own is `Selection.vehicle`.
    var vehicle: String { [.nyc, .boston, .chicago, .dc].contains(self) ? "train" : "bus" }
    var vehicles: String { vehicle + (vehicle == "bus" ? "es" : "s") }

    /// Where this city's endpoints live on the proxy; SF predates the others and has no prefix.
    fileprivate var pathPrefix: String {
        switch self {
        case .sf: ""
        case .seattle: "seattle/"
        case .nyc: "nyc/"
        case .boston: "boston/"
        case .chicago: "chicago/"
        case .dc: "dc/"
        case .la: "la/"
        }
    }

    /// What a new install shows before anything has been picked.
    var defaultSelection: Selection {
        switch self {
        case .sf:
            // Inbound 37 Corbett toward the Haight at 14th St & Church St, one block from Market & Church.
            Selection(lineID: "37", lineName: "Corbett", directionID: "IB", destination: "Masonic + Haight",
                      stopCode: "13254", stopName: "14th St & Church St")
        case .seattle:
            // The 8 toward Mount Baker on Denny Way, where it's famously late.
            Selection(lineID: "8", lineName: "Seattle Center - Capitol Hill - Rainier Beach", directionID: "1",
                      destination: "Mount Baker Transit Center", stopCode: "1_2260",
                      stopName: "Denny Way & Fairview Ave", city: .seattle)
        case .nyc:
            // The G toward Church Av at Metropolitan Av, where everyone waits for the shortest train in New York.
            Selection(lineID: "G", lineName: "Brooklyn-Queens Crosstown", directionID: "S", destination: "Church Av",
                      stopCode: "G29S", stopName: "Metropolitan Av", city: .nyc)
        case .boston:
            // The Red Line toward Alewife at Park Street, under the Common.
            Selection(lineID: "Red", lineName: "Red Line", directionID: "1", destination: "Alewife",
                      stopCode: "70076", stopName: "Park Street", city: .boston)
        case .chicago:
            // The Red Line toward 95th/Dan Ryan at Fullerton, by DePaul.
            Selection(lineID: "Red", lineName: "Red Line", directionID: "0", destination: "95th/Dan Ryan",
                      stopCode: "30234", stopName: "Fullerton", city: .chicago)
        case .dc:
            // The Red Line toward Shady Grove at Dupont Circle, under the circle.
            Selection(lineID: "Red", lineName: "Red Line", directionID: "1", destination: "Shady Grove",
                      stopCode: "PF_A03_2", stopName: "Dupont Circle", city: .dc)
        case .la:
            // The B Line toward Union Station at Hollywood / Highland, under the Walk of Fame.
            Selection(lineID: "B", lineName: "B Line", directionID: "0", destination: "Union Station",
                      stopCode: "80203", stopName: "Hollywood / Highland", city: .la)
        }
    }
}

extension City {
    private static let chosenKey = "chosenCities"

    /// The cities shown in the app, in their usual order: those picked on the map of them (on the
    /// welcome screen, or from the city picker's edit button), or all of them where nothing's been
    /// picked yet, as before there was a choice.
    static var chosen: [City] {
        get { picked ?? allCases }
        set { AppGroup.defaults.set(allCases.filter(newValue.contains).map(\.rawValue), forKey: chosenKey) }
    }

    /// What was picked, or nil before anything was.
    static var picked: [City]? {
        AppGroup.defaults.stringArray(forKey: chosenKey).map { names in allCases.filter { names.contains($0.rawValue) } }
    }

    /// Where it is, for the map of every city: its downtown, as the proxy measures from (CITIES in
    /// proxy/src/index.ts).
    var center: (lat: Double, lon: Double) {
        switch self {
        case .sf: (37.7749, -122.4194)
        case .seattle: (47.6062, -122.3321)
        case .nyc: (40.7128, -74.006)
        case .boston: (42.3601, -71.0589)
        case .chicago: (41.8781, -87.6298)
        case .dc: (38.9072, -77.0369)
        case .la: (34.0522, -118.2437)
        }
    }
}

/// The line, direction and stop the user picked in the app. The widgets read it from the
/// shared App Group so they always show the same stop as the app.
struct Selection: Codable, Hashable, Identifiable {
    var lineID: String
    var lineName: String
    var directionID: String
    var destination: String
    var stopCode: String
    var stopName: String
    var city: City = .sf
    /// Other lines at the same stop the user is happy to take too, like the L and M besides the K
    /// at Castro toward downtown. Their departures are merged with the main line's.
    var also: [OtherLine] = []

    struct OtherLine: Codable, Hashable {
        var lineID: String
        /// Empty when the stop alone settles it (a nearby Seattle stop faces one way).
        var directionID: String
        /// Where to catch it when that's a nearby stop rather than this one.
        var stopCode: String? = nil
    }

    /// Every line this choice counts, the main one first.
    var lineIDs: [String] { [lineID] + also.map(\.lineID) }

    /// For badges and labels: "37", or "KLM" / "5·21" when several lines are combined.
    var lineLabel: String {
        let ids = lineIDs
        return ids.joined(separator: ids.allSatisfy { $0.count == 1 } ? "" : "·")
    }

    var isMultiLine: Bool { !also.isEmpty }

    /// Whether any of its lines' vehicles show up on the map. Not BART's or PATH's trains: they give
    /// live times but never where the trains are (their stations' arrival boards are all they publish).
    var showsVehicles: Bool {
        lineIDs.contains { id in
            guard let line = Line.known(id, in: city), line.mode == "rail" else { return true }
            return !(city == .sf || (city == .nyc && id != "SIR"))
        }
    }

    /// What comes to this stop, for the wording: "bus", "train", "streetcar", "cable car" or "ferry".
    /// From the line's mode where it's known (Link, Muni Metro and BART are trains; Seattle's Water
    /// Taxi is a ferry, though it's filed with the trains); otherwise from the stop: New York's bus
    /// stops are MTA Bus Time's ("MTA_308214"), its ferry landings NYC Ferry's or the Staten Island
    /// Ferry's or NY Waterway's ("NYCF_4", "SIF_stgeorge", "NYW_4"), the rest of it rails; in San Francisco, BART's platforms
    /// ("M16-1") are trains.
    var vehicle: String {
        if let line = Line.known(lineID, in: city) {
            switch line.mode {
            case "bus": return "bus"
            case "ferry": return "ferry"
            case "cableway": return "cable car"
            case "metro" where line.name.hasPrefix("Water Taxi"): return "ferry"
            case "metro" where line.name.contains("Streetcar") || (city == .sf && line.id == "F"): return "streetcar"
            default: return "train"
            }
        }
        switch city {
        case .nyc: return stopCode.hasPrefix("MTA_") ? "bus" : ["NYCF_", "SIF_", "NYW_"].contains(where: stopCode.hasPrefix) ? "ferry" : "train"
        case .sf: return stopCode.wholeMatch(of: /[A-Z]\d+-\d/) != nil ? "train" : "bus"
        case .seattle, .boston, .chicago, .dc, .la: return "bus"
        }
    }
    var vehicles: String {
        switch vehicle {
        case "bus": "buses"
        case "ferry": "ferries"
        default: vehicle + "s"
        }
    }

    /// The same lines, direction and stop count as one place, whatever the display names say.
    var id: String {
        let extra = also.map { "+\($0.lineID)/\($0.directionID)" + ($0.stopCode.map { "@\($0)" } ?? "") }.sorted().joined()
        return "\(city.rawValue)|\(lineID)|\(directionID)|\(stopCode)\(extra)"
    }

    static var defaultSelection: Selection { City.sf.defaultSelection }

    private static let key = "selection"
    private static let favoritesKey = "favorites"
    private static var defaults: UserDefaults { AppGroup.defaults }

    static var current: Selection {
        get {
            guard let data = defaults.data(forKey: key),
                  let selection = try? JSONDecoder().decode(Selection.self, from: data)
            else { return defaultSelection }
            return selection
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// False until the first line and stop is saved, e.g. on a fresh install.
    static var hasSavedChoice: Bool { defaults.data(forKey: key) != nil }

    /// The stop last open in each city, so switching back returns to it.
    static func lastOpened(in city: City) -> Selection? {
        defaults.data(forKey: "lastOpened-\(city.code)").flatMap { try? JSONDecoder().decode(Selection.self, from: $0) }
    }

    static func setLastOpened(_ selection: Selection) {
        defaults.set(try? JSONEncoder().encode(selection), forKey: "lastOpened-\(selection.city.code)")
    }

    /// What the widgets show: the favorites of the city you're in, in the order you arranged them,
    /// so a widget with room for one shows the top one. Without any there, the stop open in the app
    /// if it's in that city, else the favorites of the city open in the app, else just its open stop.
    /// Only the cities picked in the app count: one taken out keeps its favorites (for if it's picked again), but
    /// they don't come back on the widgets, even there.
    static func widgetSelections(near city: City?) -> [Selection] {
        let chosen = City.chosen
        let favorites = favorites.filter { chosen.contains($0.city) }
        let current = current
        let city = city.flatMap { chosen.contains($0) ? $0 : nil }
        let here = favorites.filter { $0.city == city }
        if !here.isEmpty { return here }
        if current.city == city { return [current] }
        let open = favorites.filter { $0.city == current.city }
        if !open.isEmpty { return open }
        // Somewhere not picked, the open stop in a city not picked either: home's favorites.
        let home = favorites.filter { $0.city == homeCity }
        return home.isEmpty ? (favorites.isEmpty ? [current] : favorites) : home
    }

    /// Stops looked at but not kept: tried from Find a stop and never added, or taken out of the
    /// favorites. Newest first, all of them, for the stop picker to offer again. A stop that
    /// becomes a favorite leaves it.
    static var recent: [Selection] {
        get {
            // Decoded once per change of what's stored: views ask on every redraw.
            let data = UserDefaults.standard.data(forKey: "recentStops")
            let favorites = defaults.data(forKey: favoritesKey)
            if let kept = recentDecoded, kept.recent == data, kept.favorites == favorites { return kept.value }
            let recent = data.flatMap { try? JSONDecoder().decode([Selection].self, from: $0) } ?? []
            let saved = Set(Self.favorites.map(\.id))
            let value = recent.filter { !saved.contains($0.id) }
            recentDecoded = (data, favorites, value)
            return value
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "recentStops") }
    }
    nonisolated(unsafe) private static var recentDecoded: (recent: Data?, favorites: Data?, value: [Selection])?

    /// Puts `stop` at the top of the recent stops.
    static func remember(_ stop: Selection) {
        recent = [stop] + recent.filter { $0.id != stop.id }
    }

    /// Saved lines and stops, in the order the user arranged them.
    static var favorites: [Selection] {
        get {
            guard let data = defaults.data(forKey: favoritesKey),
                  let favorites = try? JSONDecoder().decode([Selection].self, from: data)
            else { return [] }
            return favorites
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: favoritesKey) }
    }
}

/// Settings shared between the app and its widgets.
/// The proxy's rough, IP-based guess of where this device is (see /v1/city).
struct Whereabouts: Decodable {
    /// The nearest supported city.
    let city: City
    /// Kilometers from each supported city, by its raw value (older proxies leave it out).
    var km: [String: Double]?
}

/// Where the widgets think they are, kept in the App Group between widget updates: the latest guess,
/// and whether that's far from all the supported cities, where the Lock Screen widgets sleep.
struct WidgetPlace: Codable, Hashable {
    static let key = "widgetPlace"
    /// Farther than this from every city is away. IP guesses are good to a few dozen km on home
    /// internet, but a carrier's can be a lot further off: AT&T's phones in San Francisco come out in
    /// Fresno, 260 km away. So this is well beyond that, though short of Las Vegas from Los Angeles
    /// (370 km), the nearest real trip to somewhere else.
    static let awayKm: Double = 350

    var city: City?
    var checkedAt: Date?
    /// Guesses in a row far from every city; it takes two to be away.
    var farStreak = 0
    /// How far the latest guess was from the nearest city, in km, so being away is judged by the limit
    /// as it is now, not as it was when the guess came in (a newer app moved it).
    var nearestKm: Double?
    /// Hours the widgets found this device in each city (by raw value), the older ones fading with
    /// a half-life of two weeks: where it spends its time.
    var hours: [String: Double] = [:]

    var isAway: Bool { farStreak >= 2 && (nearestKm ?? 0) > Self.awayKm }

    /// Where most of the last few weeks went, once there's a day's worth to go by.
    var home: City? {
        guard hours.values.reduce(0, +) >= 24, let most = hours.max(by: { $0.value < $1.value }) else { return nil }
        return City(rawValue: most.key)
    }

    mutating func update(with found: Whereabouts, at now: Date = .now) {
        let far = found.km?.values.min().map { $0 > Self.awayKm } ?? false
        if let checkedAt {
            let elapsed = max(0, now.timeIntervalSince(checkedAt))
            let fade = pow(0.5, elapsed / (14 * 86_400))
            hours = hours.mapValues { $0 * fade }
            // The time since the last guess was spent here, if both found the same city. Widgets go
            // hours without an update overnight, so a long gap still counts, up to a point.
            if !far, !isAway, city == found.city {
                hours[found.city.rawValue, default: 0] += min(elapsed, 3 * 3600) / 3600
            }
        }
        farStreak = far ? farStreak + 1 : 0
        nearestKm = found.km?.values.min()
        city = found.city
        checkedAt = now
    }

    /// The last guess the widgets kept.
    static var saved: WidgetPlace? {
        AppGroup.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WidgetPlace.self, from: $0) }
    }

    #if DEBUG
    /// Launch the app with `-fakeAway YES` to see the widgets asleep without travelling (with
    /// `-fakeHome nyc`, as if New York were home). The app hands it to the widgets through the App
    /// Group; launching without it takes it back.
    static let debugKey = "debugWidgetPlace"

    static var debug: WidgetPlace? {
        AppGroup.defaults.data(forKey: debugKey).flatMap { try? JSONDecoder().decode(WidgetPlace.self, from: $0) }
    }

    static func setDebugFromLaunchArguments() {
        // `-widgetCity seattle`: the widgets as if this device were there (for app previews).
        if let city = UserDefaults.standard.string(forKey: "widgetCity").flatMap(City.init(rawValue:)) {
            AppGroup.defaults.set(try? JSONEncoder().encode(WidgetPlace(city: city, nearestKm: 0)), forKey: debugKey)
            return
        }
        guard UserDefaults.standard.bool(forKey: "fakeAway") else {
            AppGroup.defaults.removeObject(forKey: debugKey)
            return
        }
        var place = WidgetPlace(city: .nyc, farStreak: 2, nearestKm: .infinity)
        if let home = UserDefaults.standard.string(forKey: "fakeHome") { place.hours = [home: 100] }
        AppGroup.defaults.set(try? JSONEncoder().encode(place), forKey: debugKey)
    }
    #endif
}

extension Selection {
    /// Home: where the widgets have found this device most over the last few weeks, or before
    /// they've seen enough, where the favorites mostly are (or the city open in the app, without any).
    /// The Home Screen widgets keep showing its favorites while the Lock Screen's sleep.
    static var homeCity: City {
        #if DEBUG
        if let home = WidgetPlace.debug?.home { return home }
        #endif
        let chosen = City.chosen
        // Where the device has mostly been, if that's a city still picked (not one only travelled to, since taken out).
        if let home = WidgetPlace.saved?.home, chosen.contains(home) { return home }
        let favorites = favorites.filter { chosen.contains($0.city) }
        let counts = Dictionary(grouping: favorites, by: \.city).mapValues(\.count)
        // Ties go to the city of the higher favorite.
        var home: City?
        for favorite in favorites where home.map({ counts[favorite.city]! > counts[$0]! }) ?? true { home = favorite.city }
        return home ?? (chosen.contains(current.city) ? current.city : chosen.first ?? current.city)
    }
}

enum AppGroup {
    static var defaults: UserDefaults { UserDefaults(suiteName: "group.info.jetsons.bus37") ?? .standard }

    /// A random ID this install made for itself, sent with requests so the proxy can count
    /// usage per install. It isn't tied to an account, Apple ID or any device identifier.
    static var installID: String {
        if let id = defaults.string(forKey: "installID") { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: "installID")
        defaults.set(Date.now.timeIntervalSince1970, forKey: "installedAt")
        return id
    }

    /// Whether this install is new, within its first two days: a shared link opened then is likely what
    /// brought it. Installs from before this was kept don't know when they began, and aren't new.
    static var isNew: Bool {
        let at = defaults.double(forKey: "installedAt")
        return at > 0 && Date.now.timeIntervalSince1970 - at < 2 * 86_400
    }

    /// A short random code this install puts in the links it shares ("k3x9p2"), to see whose sharing
    /// brings people to the app; the proxy learns which install it is from requests. Not the install ID,
    /// so links don't carry that.
    static var shareCode: String {
        if let code = defaults.string(forKey: "shareCode"), isShareCode(code) { return code }
        let code = String((0..<6).map { _ in shareAlphabet.randomElement()! })
        defaults.set(code, forKey: "shareCode")
        return code
    }

    /// Letters and digits that can't be mistaken for one another.
    private static let shareAlphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")

    static func isShareCode(_ code: String) -> Bool { code.count == 6 && code.allSatisfy(shareAlphabet.contains) }
}

/// Which part of the app made a request, for the proxy's usage statistics.
enum Client: String {
    /// The Home Screen widgets are `widget`; the Lock Screen's, `lockscreen`.
    case app, widget, lockscreen, map
}

extension Selection {
    /// Choices saved before Seattle existed have no city; they're all SF.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lineID = try container.decode(String.self, forKey: .lineID)
        lineName = try container.decode(String.self, forKey: .lineName)
        directionID = try container.decode(String.self, forKey: .directionID)
        destination = try container.decode(String.self, forKey: .destination)
        stopCode = try container.decode(String.self, forKey: .stopCode)
        stopName = try container.decode(String.self, forKey: .stopName)
        city = try container.decodeIfPresent(City.self, forKey: .city) ?? .sf
        also = try container.decodeIfPresent([OtherLine].self, forKey: .also) ?? []
    }
}

struct Departure: Hashable, Codable {
    let time: Date
    let isLive: Bool  // false when there's no bus assigned yet and the time is schedule-based
    var vehicle: Vehicle? = nil
    /// Which line this is, for choices that combine several lines.
    var line: String? = nil
    /// New York's diamond 6, 7 and F: running express, past some of the line's stops. Nil when not.
    var express: Bool? = nil
}

extension Departure {
    /// Minutes until the next `count` departures, like "4 · 16 · 31 min" or "now · 9 min".
    /// With `lines`, each wait gets its line in front: "L 2 · K 5 · M 6 min".
    /// `name` says each line as the text wants it (the Lock Screen's "Y" for BART's Yellow). An express train's
    /// comes with a diamond in front: "⬥4 · 9 min", "⬥6 4 · 5 9 min".
    static func waits(_ departures: [Departure], from date: Date, count: Int, unit: Bool = true, lines: Bool = false,
                      name: (String) -> String = { $0 }) -> String? {
        let next = departures.filter { $0.time > date.addingTimeInterval(-30) }.prefix(count)
        guard !next.isEmpty else { return nil }
        let minutes = next.map { max(0, Int($0.time.timeIntervalSince(date) / 60)) }
        let parts = zip(next, minutes).map { departure, minutes in
            let wait = minutes == 0 ? "now" : "\(minutes)"
            return (departure.express == true ? "⬥" : "")
                + (lines ? "\(departure.line.map(name) ?? "") \(wait)".trimmingCharacters(in: .whitespaces) : wait)
        }
        return parts.joined(separator: " · ") + (unit && minutes.last != 0 ? " min" : "")
    }
}

/// Where a live bus is right now, from its GPS.
struct Vehicle: Hashable, Codable {
    let lat: Double
    let lon: Double
    let bearing: Double?
}

struct Line: Hashable, Decodable, Identifiable {
    let id: String
    let name: String
    let mode: String

    /// `id` in `city`'s lines on the device, looked up once per city (wording asks for it a lot).
    static func known(_ id: String, in city: City) -> Line? {
        knownLock.lock()
        defer { knownLock.unlock() }
        if knownLines[city] == nil {
            knownLines[city] = Dictionary(TransitService.cachedLines(in: city).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return knownLines[city]?[id]
    }

    private static var knownLines: [City: [String: Line]] = [:]
    private static let knownLock = NSLock()
}

/// A line with its route shape, for picking lines on a map.
struct MapLine: Decodable, Identifiable {
    let id: String
    let name: String
    let mode: String
    /// Official GTFS route colors as "#RRGGBB", where the agency publishes them.
    let color: String?
    let textColor: String?
    /// [[lat, lon]] segments.
    let shapes: [[[Double]]]

    var line: Line { Line(id: id, name: name, mode: mode) }
}

/// A line serving a stop, as the proxy reports it from upcoming arrivals.
/// A line to also count at a stop: at the stop itself, or at another one a short walk away.
/// A stop on the map of every stop.
struct MapStop: Hashable, Decodable, Identifiable {
    let code: String
    let lat: Double
    let lon: Double
    /// As riders know it, for the picker's map; not in copies from before names were sent.
    let name: String?
    /// The lines that stop here, where the proxy knows without asking (not for Muni: see `linesAtStop`).
    let lines: [String]?
    var id: String { code }
}

struct StopLine: Hashable, Decodable, Identifiable {
    let line: String
    let direction: String
    let destination: String
    var stop: String? = nil
    var stopName: String? = nil
    /// Meters from the picked stop; 0 (or missing) for the picked stop itself.
    var distance: Int? = nil
    var lat: Double? = nil
    var lon: Double? = nil
    var id: String { "\(line)|\(direction)|\(stop ?? "")" }

    var isNearby: Bool { (distance ?? 0) > 0 }
}

struct Direction: Hashable, Decodable, Identifiable {
    let id: String
    let name: String
    let destination: String
    let stops: [Stop]
    /// The real street-level route as [[lat, lon]] segments, where the city provides it (Seattle).
    let shapes: [[[Double]]]?
}

struct Stop: Hashable, Decodable, Identifiable {
    let code: String
    let name: String
    let lat: Double?
    let lon: Double?
    var id: String { code }
}

enum TransitError: LocalizedError {
    case badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .badResponse(503): return "Transit data is running late too. Retrying soon."
        case .badResponse(let code): return "Transit data went missing (\(code))"
        }
    }
}

/// When the proxy's 511 snapshot was taken and when a newer one will be ready.
struct Refresh: Equatable {
    let fetchedAt: Date
    let nextRefreshAt: Date

    /// Share of the wait left at `date`: 1 just after a refresh, 0 once newer data is ready.
    func remaining(at date: Date) -> Double {
        let total = nextRefreshAt.timeIntervalSince(fetchedAt)
        guard total > 0 else { return 0 }
        return min(1, max(0, nextRefreshAt.timeIntervalSince(date) / total))
    }
}

/// Client for the bus37-proxy Cloudflare Worker (see /proxy), which caches 511.org data
/// for every stop users have picked so all installs share one API key.
enum TransitService {
    static let baseURL: URL = {
        #if DEBUG
        // Launch with `-proxy http://localhost:8787` to try a proxy running under `wrangler dev`.
        if let local = UserDefaults.standard.string(forKey: "proxy").flatMap(URL.init(string:)) { return local.appending(path: "v1/") }
        #endif
        return URL(string: "https://bus37-proxy.arne-5c1.workers.dev/v1/")!
    }()

    /// The stop, line and direction a selection's departures are asked for with (and its share link carries).
    static func departuresQuery(for selection: Selection) -> KeyValuePairs<String, String> {
        [
            // A stop per line once a line is caught at a nearby stop; one stop for all of them otherwise.
            "stop": selection.also.contains { $0.stopCode != nil }
                ? ([selection.stopCode] + selection.also.map { $0.stopCode ?? selection.stopCode }).joined(separator: ",")
                : selection.stopCode,
            "line": selection.lineIDs.joined(separator: ","),
            "direction": ([selection.directionID] + selection.also.map(\.directionID)).joined(separator: ","),
        ]
    }

    /// Has the proxy keep a Live Activity watching `selection` current with pushes to `token`.
    static func watch(_ selection: Selection, token: Data, startedAt: Date) async throws {
        var body: [String: Any] = [
            "token": token.map { String(format: "%02x", $0) }.joined(),
            "city": selection.city.rawValue,
            "startedAt": startedAt.timeIntervalSince1970,
        ]
        #if DEBUG
        body["environment"] = "sandbox"
        #else
        body["environment"] = "production"
        #endif
        for (key, value) in departuresQuery(for: selection) { body[key] = value }
        try await post("activity", body)
    }

    /// Stops the pushes to `token`: its activity has ended.
    static func unwatch(token: Data) async throws {
        try await post("activity/end", ["token": token.map { String(format: "%02x", $0) }.joined()])
    }

    /// Tells the proxy what the widgets now show, for it to push to `token` once that's wrong (see
    /// proxy/src/widgets.ts): each row's next few departures, and when their minutes run out.
    static func reportWidgets(token: Data, rows: [WidgetRow], until: Date) async throws {
        guard let city = rows.first?.selection.city else { return }
        let now = Date.now
        var body: [String: Any] = [
            "token": token.map { String(format: "%02x", $0) }.joined(),
            "city": city.rawValue,
            "until": until.timeIntervalSince1970,
            "rows": rows.filter { $0.selection.city == city }.map { row -> [String: Any] in
                var fields: [String: Any] = ["shown": row.departures.filter { $0.time > now.addingTimeInterval(-30) }
                    .prefix(3).map(\.time.timeIntervalSince1970)]
                for (key, value) in departuresQuery(for: row.selection) { fields[key] = value }
                return fields
            },
        ]
        #if DEBUG
        body["environment"] = "sandbox"
        #else
        body["environment"] = "production"
        #endif
        try await post("widget", body)
    }

    /// Stops the widget pushes to `token`: there are no widgets any more.
    static func forgetWidgets(token: Data) async throws {
        try await post("widget/end", ["token": token.map { String(format: "%02x", $0) }.joined()])
    }

    private static func post(_ path: String, _ body: [String: Any]) async throws {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    }

    static func departures(for selection: Selection = .current, client: Client) async throws -> [Departure] {
        try await snapshot(for: selection, client: client).departures
    }

    /// Departures plus the proxy's refresh schedule. The proxy fetches every Muni stop from 511
    /// in one shared snapshot, so every stop has the same `fetchedAt` and `nextRefreshAt`.
    static func snapshot(for selection: Selection = .current, client: Client) async throws -> (departures: [Departure], refresh: Refresh) {
        struct Response: Decodable {
            struct Item: Decodable {
                let time: Date
                let live: Bool
                let vehicle: Vehicle?
                let line: String?
                let express: Bool?
            }
            let departures: [Item]
            let fetchedAt: Date
            let nextRefreshAt: Date
        }
        var components = URLComponents(url: url(selection.city, "departures"), resolvingAgainstBaseURL: false)!
        components.queryItems = departuresQuery(for: selection).map { URLQueryItem(name: $0.key, value: $0.value) }
        let response: Response = try await get(components.url!, client: client)
        let departures = response.departures.map { Departure(time: $0.time, isLive: $0.live, vehicle: $0.vehicle, line: $0.line, express: $0.express) }
        saveLastKnown(departures, for: selection)
        return (departures, Refresh(fetchedAt: response.fetchedAt, nextRefreshAt: response.nextRefreshAt))
    }

    // MARK: Last known departures
    //
    // Every successful fetch, by the app or a widget, is kept per stop in the App Group, so a widget
    // whose own fetch fails (it gets little time and network in the background) can still show the
    // times the app just showed instead of a dash.

    private static func lastKnownKey(_ selection: Selection) -> String { "lastKnown-\(selection.id)" }

    private static func saveLastKnown(_ departures: [Departure], for selection: Selection) {
        // Bus positions are only for the map, and stale ones are useless; leave them out.
        let trimmed = departures.prefix(10).map { Departure(time: $0.time, isLive: $0.isLive, line: $0.line, express: $0.express) }
        AppGroup.defaults.set(try? JSONEncoder().encode(trimmed), forKey: lastKnownKey(selection))
    }

    /// The departures from the latest successful fetch for `selection`, if any are still ahead.
    static func lastKnownDepartures(for selection: Selection) -> [Departure]? {
        guard let data = AppGroup.defaults.data(forKey: lastKnownKey(selection)),
              let departures = try? JSONDecoder().decode([Departure].self, from: data),
              departures.contains(where: { $0.time > .now })
        else { return nil }
        return departures
    }

    // MARK: What the widgets show
    //
    // Each widget notes the times it was last given. The app, open and with newer ones, has the widgets fetch
    // again when theirs have gone wrong: opened from the Lock Screen, it isn't to say one thing and the widget
    // another. iOS doesn't count reloads against a widget's budget while the app is open.

    private struct ShownTimes: Codable {
        let at: Date
        let times: [String: [Date]]
    }

    private static let shownPrefix = "widgetShown-"

    /// Notes what the widget called `widget` (its size, and whether it's a map's) shows from now on.
    static func noteShown(_ rows: [WidgetRow], in widget: String) {
        let shown = ShownTimes(at: .now, times: Dictionary(rows.map { ($0.selection.id, $0.departures.prefix(10).map(\.time)) },
                                                           uniquingKeysWith: { first, _ in first }))
        AppGroup.defaults.set(try? JSONEncoder().encode(shown), forKey: shownPrefix + widget)
    }

    /// Whether some widget shows other times for `selection` than `departures`: either of its next two a minute
    /// or more off. Not one that hasn't fetched in half a day: it's likely been taken off.
    static func widgetsAreOff(_ departures: [Departure], for selection: Selection, widgets: [String]) -> Bool {
        let past = Date.now.addingTimeInterval(-30)
        func next(_ times: [Date]) -> [Date] { Array(times.filter { $0 > past }.prefix(2)) }
        let actual = next(departures.map(\.time))
        return widgets.contains { widget in
            guard let data = AppGroup.defaults.data(forKey: shownPrefix + widget),
                  let noted = try? JSONDecoder().decode(ShownTimes.self, from: data), noted.at.timeIntervalSinceNow > -12 * 3600,
                  let times = noted.times[selection.id]
            else { return false }
            let shown = next(times)
            return shown.count != actual.count || zip(shown, actual).contains { abs($0.timeIntervalSince($1)) >= 60 }
        }
    }

    // MARK: Line data, available instantly
    //
    // Lines, their map shapes and stops change only with service changes, a few times a year. So they
    // come from the newest copy on the device (saved from the proxy) or, before the first download,
    // from snapshots bundled with the app (App/Snapshots), and show immediately even offline. The
    // proxy is checked for newer data in the background at most once a day.

    private struct LinesResponse: Decodable { let lines: [Line] }
    private struct MapResponse: Decodable { let lines: [MapLine] }
    private struct DirectionsResponse: Decodable { let directions: [Direction] }
    private struct StopsResponse: Decodable { let stops: [MapStop] }

    /// Every line in `city`, from the device without waiting for the network.
    static func cachedLines(in city: City) -> [Line] {
        (LineData.load("lines-\(city.rawValue)", as: LinesResponse.self))?.lines ?? []
    }

    /// Newer lines from the proxy, or nil when the last check was recent or nothing changed.
    static func refreshedLines(in city: City) async -> [Line]? {
        await LineData.refresh("lines-\(city.rawValue)", from: url(city, "lines"), as: LinesResponse.self)?.lines
    }

    /// Every line in `city` with its route shape and colors, from the device without waiting.
    /// Each line's published colors from the line map kept on the device, without its shapes.
    static func cachedLineMapColors(in city: City) -> [(id: String, color: String?, textColor: String?)] {
        struct Colors: Decodable {
            struct Line: Decodable { let id: String; let color: String?; let textColor: String? }
            let lines: [Line]
        }
        return (LineData.load("linemap-\(city.rawValue)", as: Colors.self))?.lines.map { ($0.id, $0.color, $0.textColor) } ?? []
    }

    static func cachedLineMap(in city: City) -> [MapLine] {
        (LineData.load("linemap-\(city.rawValue)", as: MapResponse.self))?.lines ?? []
    }

    /// A newer line map from the proxy, or nil when the last check was recent or nothing changed.
    static func refreshedLineMap(in city: City) async -> [MapLine]? {
        // `v` matches the map format the app understands.
        var components = URLComponents(url: url(city, "map"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "v", value: "2")]
        let lines = await LineData.refresh("linemap-\(city.rawValue)", from: components.url!, as: MapResponse.self)?.lines
        // Its colors, for the badges and routes, here and on the widgets.
        if let lines { PublishedColors.update(lines.map { ($0.id, $0.color, $0.textColor) }, in: city) }
        return lines
    }

    /// Every stop in `city`, from the device without waiting (none before the first download).
    static func cachedStops(in city: City) -> [MapStop] {
        (LineData.load("stops-v2-\(city.rawValue)", as: StopsResponse.self))?.stops ?? []
    }

    /// Newer stops from the proxy, or nil when the last check was recent or nothing changed.
    static func refreshedStops(in city: City) async -> [MapStop]? {
        // `v=2`: with names, and with their lines in San Francisco too; not a copy of the older answer kept a while.
        var components = URLComponents(url: url(city, "stops"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "v", value: "2")]
        return await LineData.refresh("stops-v2-\(city.rawValue)", from: components.url!, as: StopsResponse.self)?.stops
    }

    /// A line's directions and stops: from the device if they were loaded before (and are under a
    /// week old), else from the proxy, then kept for next time.
    static func directions(for line: Line, in city: City, client: Client = .app) async throws -> [Direction] {
        let name = "directions-\(city.rawValue)-\(line.id)"
        if let cached = LineData.load(name, as: DirectionsResponse.self, maxAge: 7 * 86_400) {
            return cached.directions
        }
        let data = try await fetch(url(city, "lines").appending(path: line.id), client: client, timeout: 10)
        let response = try decoder.decode(DirectionsResponse.self, from: data)
        LineData.save(data, as: name)
        return response.directions
    }

    /// The lines currently serving a stop, each with its direction and destination.
    /// The lines at `stop` and at stops within about 150 m going the same way (`direction`, the
    /// picked direction), nearest first.
    static func nearbyLines(_ stop: String, direction: String, in city: City) async throws -> [StopLine] {
        struct Response: Decodable { let lines: [StopLine] }
        var components = URLComponents(url: url(city, "nearby"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "stop", value: stop), URLQueryItem(name: "direction", value: direction)]
        let response: Response = try await get(components.url!, client: .app)
        return response.lines
    }

    static func linesAtStop(_ stop: String, in city: City) async throws -> [StopLine] {
        struct Response: Decodable { let lines: [StopLine] }
        var components = URLComponents(url: url(city, "stop"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "stop", value: stop)]
        let response: Response = try await get(components.url!, client: .app)
        return response.lines
    }

    /// The lines currently serving any of `stops` (Muni's, up to 40), each with its `stop`.
    static func linesAtStops(_ stops: [String], in city: City) async throws -> [StopLine] {
        struct Response: Decodable { let lines: [StopLine] }
        var components = URLComponents(url: url(city, "stop"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "stop", value: stops.prefix(40).joined(separator: ","))]
        let response: Response = try await get(components.url!, client: .app, timeout: 10)
        return response.lines
    }

    /// The ways between two places, as the proxy's trip search has them (Muni's only, so far); nil when it
    /// can't say (another city, still building its network, offline), for the app to look itself.
    static func tripWays(from: (Double, Double), to: (Double, Double), in city: City) async -> [FoundWay]? {
        guard city == .sf else { return nil }
        struct Response: Decodable { let ways: [FoundWay] }
        var components = URLComponents(url: url(city, "trip"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "from", value: "\(from.0),\(from.1)"), URLQueryItem(name: "to", value: "\(to.0),\(to.1)")]
        let found: Response? = try? await get(components.url!, client: .app)
        return found?.ways
    }

    /// Meters above sea level at each point (latitude, longitude), in order; nil where unknown. For trips'
    /// walks, uphill or down (see the proxy's elevation.ts). Asked a hundred at a time.
    static func elevations(of points: [(Double, Double)]) async -> [Double?] {
        struct Response: Decodable { let elevations: [Double?] }
        var heights: [Double?] = []
        for start in stride(from: 0, to: points.count, by: 100) {
            let chunk = points[start..<min(start + 100, points.count)]
            var components = URLComponents(url: baseURL.appending(path: "elevation"), resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "points", value: chunk.map { "\($0.0),\($0.1)" }.joined(separator: "|"))]
            let found: Response? = try? await get(components.url!, client: .app)
            heights += found?.elevations ?? Array(repeating: nil, count: chunk.count)
        }
        return heights
    }

    /// Like `directions`, but only what's already on the device, for showing stops without waiting.
    static func cachedDirections(for line: Line, in city: City) -> [Direction]? {
        LineData.load("directions-\(city.rawValue)-\(line.id)", as: DirectionsResponse.self)?.directions
    }

    /// The supported city nearest to this device, from the proxy's rough IP-based location.
    /// No location permission is involved; the proxy doesn't store anything.
    static func nearestCity(client: Client = .app) async -> City? {
        await whereabouts(client: client)?.city
    }

    /// The proxy's rough guess of where this device is: the nearest supported city, and how far
    /// from each one (older proxies send only the city).
    static func whereabouts(client: Client) async -> Whereabouts? {
        try? await get(baseURL.appending(path: "city"), client: client)
    }

    /// Where the widgets are, from the same rough IP guess (no location permission), asked at most
    /// every 20 minutes. If the guess fails, the last one stands. Far from every city twice running,
    /// the Lock Screen widgets sleep (once could be a phone carrier's address a state over).
    static func widgetPlace() async -> WidgetPlace {
        let defaults = AppGroup.defaults
        var place = WidgetPlace.saved ?? WidgetPlace()
        #if DEBUG
        if let debug = WidgetPlace.debug { return debug }
        #endif
        if let at = place.checkedAt, Date.now.timeIntervalSince(at) < 20 * 60 { return place }
        guard let found = await whereabouts(client: .widget) else { return place }
        place.update(with: found)
        defaults.set(try? JSONEncoder().encode(place), forKey: WidgetPlace.key)
        return place
    }

    private static func url(_ city: City, _ path: String) -> URL {
        baseURL.appending(path: city.pathPrefix + path)
    }

    private static func get<T: Decodable>(_ url: URL, client: Client, timeout: TimeInterval = 60) async throws -> T {
        try decoder.decode(T.self, from: try await fetch(url, client: client, timeout: timeout))
    }

    /// `timeout`: how long to wait on a connection that's gone quiet, in seconds.
    fileprivate static func fetch(_ url: URL, client: Client, timeout: TimeInterval = 60) async throws -> Data {
        #if DEBUG
        // Launch with `-simulateOffline YES` to check what the app shows without a connection.
        if UserDefaults.standard.bool(forKey: "simulateOffline") { throw URLError(.notConnectedToInternet) }
        #endif
        var request = URLRequest(url: url, timeoutInterval: timeout)
        // Anonymous usage statistics; see recordUsage in the proxy.
        request.setValue(AppGroup.installID, forHTTPHeaderField: "X-Install-ID")
        request.setValue(client.rawValue, forHTTPHeaderField: "X-Client")
        request.setValue(String(Selection.favorites.count), forHTTPHeaderField: "X-Favorites")
        request.setValue(AppGroup.shareCode, forHTTPHeaderField: "X-Share-Code")
        // Which cities this install has picked to show, once it has, to see how many ride in more than one.
        if let picked = City.picked { request.setValue(picked.map(\.rawValue).joined(separator: ","), forHTTPHeaderField: "X-Cities") }
        #if DEBUG
        // Builds from Xcode (the simulator, a phone on the cable) aren't users: the stats leave "debug" out.
        // Each reinstall there makes a new install ID, so without this they'd pass for new installs.
        request.setValue("debug", forHTTPHeaderField: "X-App-Version")
        #else
        request.setValue(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                         forHTTPHeaderField: "X-App-Version")
        #endif
        // How people get around the app, since the last request (see Journey).
        let journey = Journey.shared.header()
        if let journey { request.setValue(journey.value, forHTTPHeaderField: "X-Journey") }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if let journey { Journey.shared.delivered(journey.ids, ok: false) }
            throw error
        }
        // Any answer means the proxy has them; it records them as the request comes in.
        if let journey { Journey.shared.delivered(journey.ids, ok: true) }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw TransitError.badResponse(http.statusCode)
        }
        return data
    }

    /// Sends what's waiting of the journey on its own, as the app goes away (when no request will carry it
    /// for a while): to /v1/journey, which records it and answers nothing.
    static func sendJourney() async {
        guard Journey.shared.hasWaiting else { return }
        _ = try? await fetch(baseURL.appending(path: "journey"), client: .app)
    }

    fileprivate static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        // The proxy sends JavaScript ISO dates, which include milliseconds.
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string)
        }
        return decoder
    }()
}

/// Line data kept on the device: the newest download in Caches, else the snapshot in the app bundle.
private enum LineData {
    private static var folder: URL {
        let folder = URL.cachesDirectory.appending(path: "LineData", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func file(_ name: String) -> URL { folder.appending(path: "\(name).json") }

    /// The saved copy (if younger than `maxAge`), else the bundled snapshot, decoded.
    static func load<T: Decodable>(_ name: String, as type: T.Type, maxAge: TimeInterval? = nil) -> T? {
        let saved = file(name)
        if let data = try? Data(contentsOf: saved), let value = try? TransitService.decoder.decode(T.self, from: data) {
            let age = (try? saved.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                .map { Date.now.timeIntervalSince($0) } ?? 0
            if maxAge == nil || age < maxAge! { return value }
        }
        guard let bundled = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: bundled) else { return nil }
        return try? TransitService.decoder.decode(T.self, from: data)
    }

    static func save(_ data: Data, as name: String) {
        try? data.write(to: file(name), options: .atomic)
    }

    /// Downloads `url` at most once a day per `name`; returns the new value only if it decodes and
    /// differs from what's on the device, and saves it for next time. Errors (offline) return nil.
    /// One the proxy couldn't complete is better than none, but only than none: it's asked for again next time.
    static func refresh<T: Decodable>(_ name: String, from url: URL, as type: T.Type) async -> T? {
        let checkedKey = "lineDataChecked.\(name)"
        if let checked = UserDefaults.standard.object(forKey: checkedKey) as? Date, Date.now.timeIntervalSince(checked) < 86_400 {
            return nil
        }
        guard let data = try? await TransitService.fetch(url, client: .app),
              let value = try? TransitService.decoder.decode(T.self, from: data)
        else { return nil }
        let current = (try? Data(contentsOf: file(name)))
            ?? Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        if isPartial(data) {
            // The proxy may still be assembling Seattle's map; never replace a full copy with part of one.
            guard current.map(isPartial) ?? true else { return nil }
        } else {
            UserDefaults.standard.set(Date.now, forKey: checkedKey)
        }
        guard strippingTimestamps(current) != strippingTimestamps(data) else { return nil }
        save(data, as: name)
        return value
    }

    /// Whether the proxy said there's more to this than it had.
    private static func isPartial(_ data: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["complete"] as? Bool == false
    }

    /// The proxy stamps each response with when it was built; ignore that when comparing.
    private static func strippingTimestamps(_ data: Data?) -> Data? {
        guard let data, var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        json["fetchedAt"] = nil
        return try? JSONSerialization.data(withJSONObject: json, options: .sortedKeys)
    }
}

/// A way between two places, as the proxy's trip search finds it: a walk, one ride or two (a walk between
/// them), a walk; each ride with the other lines from the same platform to the same place.
struct FoundWay: Decodable {
    struct Walk: Decodable { let minutes: Int; let climb: Double? }
    struct Place: Decodable { let code: String; let name: String }
    struct Other: Decodable { let line: String; let direction: String; let destination: String; let board: Place; let alight: Place }
    struct Leg: Decodable {
        let line: String
        let direction: String
        let destination: String
        let board: Place
        let alight: Place
        let also: [Other]
        let minutes: Int
    }
    let legs: [Leg]
    let walkBefore: Walk
    let change: Walk?
    let walkAfter: Walk
    let felt: Int
}
