#if DEBUG
import ActivityKit
import SwiftUI
import WidgetKit

/// App Store screenshot support. Launch with `-screen <name>` to open a screen directly:
/// `lines` and `stops` open the picker, `cities` the map of cities to pick; `widgets` and `lock` show the widgets on a mock
/// Home Screen and Lock Screen (iOS doesn't let automation place real widgets); `lockwidget` is a
/// plain Lock Screen with just the clock and the rectangular widget, no captions.
enum ScreenshotScreen: String {
    case lines, stops, widgets, mapwidgets, lock, lockwidget, guide, share, cities

    static var current: ScreenshotScreen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(ScreenshotScreen.init)
    }
}

extension ScreenshotScreen {
    /// Launched with `-seedFavorites YES` (see AppStore/capture.sh): replaces the favorites with a set
    /// worth showing in every city, and opens San Francisco.
    static func seedFavoritesIfAsked() {
        // `-seedCity nyc`: open that city's first favorite.
        if let city = UserDefaults.standard.string(forKey: "seedCity").flatMap(City.init(rawValue:)),
           let first = Selection.favorites.first(where: { $0.city == city }) {
            Selection.current = first
        }
        // `-demoCity seattle`: an app preview's start, as a new rider there would see it: that city only, no
        // favorites, nothing looked at before, no walkthrough, and no Live Activity left from the last take.
        if let city = UserDefaults.standard.string(forKey: "demoCity").flatMap(City.init(rawValue:)) {
            City.chosen = [city]
            Selection.favorites = []
            Selection.current = city.defaultSelection
            UserDefaults.standard.removeObject(forKey: "recentStops")
            UserDefaults.standard.set(true, forKey: "widgetGuideShown")
            UserDefaults.standard.set(true, forKey: "locationOffered")
            Task { for activity in Activity<BusActivity>.activities { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        guard UserDefaults.standard.bool(forKey: "seedFavorites") else { return }
        // Every city, with no map of them to pick from first.
        City.chosen = City.allCases
        let sf = City.sf.defaultSelection
        Selection.favorites = [
            sf,
            Selection(lineID: "14", lineName: "Mission", directionID: "IB", destination: "Ferry Plaza",
                      stopCode: "17841", stopName: "Mission St & Power St"),
            Selection(lineID: "N", lineName: "Judah", directionID: "OB", destination: "Ocean Beach",
                      stopCode: "14447", stopName: "Duboce Ave & Church St"),
            Selection(lineID: "Yellow", lineName: "BART", directionID: "S", destination: "San Francisco International Airport",
                      stopCode: "M50-1", stopName: "16th Street / Mission"),
            City.seattle.defaultSelection,
            Selection(lineID: "1 Line", lineName: "Lynnwood - Federal Way", directionID: "0", destination: "Federal Way Downtown",
                      stopCode: "40_99610", stopName: "Capitol Hill", city: .seattle),
            Selection(lineID: "40", lineName: "Northgte-Ballard-Fremont-Westlake-Downtown Seattle", directionID: "1", destination: "Downtown Seattle Ballard",
                      stopCode: "1_26510", stopName: "Fremont Ave N & N 34th St", city: .seattle),
            Selection(lineID: "C Line", lineName: "C-Line Rapid Ride", directionID: "1", destination: "South Lake Union Downtown Seattle",
                      stopCode: "1_19862", stopName: "SW Alaska St & California Ave SW - Bay 1", city: .seattle),
            City.chicago.defaultSelection,
            Selection(lineID: "Blue", lineName: "Blue Line", directionID: "1", destination: "O'Hare",
                      stopCode: "30115", stopName: "Damen (Blue)", city: .chicago),
            Selection(lineID: "22", lineName: "Clark", directionID: "0", destination: "Clark & Harrison",
                      stopCode: "1828", stopName: "Clark & Belmont", city: .chicago),
            Selection(lineID: "Brown", lineName: "Brown Line", directionID: "back", destination: "Kimball",
                      stopCode: "30090", stopName: "Merchandise Mart (Brown/Purple)", city: .chicago),
            City.dc.defaultSelection,
            Selection(lineID: "Orange", lineName: "Orange Line", directionID: "1", destination: "Vienna/Fairfax-GMU",
                      stopCode: "PF_C01_C", stopName: "Metro Center", city: .dc),
            Selection(lineID: "Silver", lineName: "Silver Line", directionID: "1", destination: "Ashburn",
                      stopCode: "PF_C04_C", stopName: "Foggy Bottom-GWU", city: .dc),
            Selection(lineID: "D40", lineName: "7 St-Georgia Av", directionID: "1", destination: "Archives",
                      stopCode: "7475", stopName: "Georgia Av NW+Columbia Rd NW", city: .dc),
            City.la.defaultSelection,
            Selection(lineID: "E", lineName: "E Line", directionID: "1", destination: "Downtown Santa Monica",
                      stopCode: "80122", stopName: "7th Street / Metro Center", city: .la),
            Selection(lineID: "720", lineName: "Santa Monica-Downtown LA via Wilshire Blvd", directionID: "1", destination: "5th / Colorado",
                      stopCode: "8467", stopName: "Wilshire / Western", city: .la),
            Selection(lineID: "BCT 109", lineName: "Beach Cities Transit", directionID: "1", destination: "Redondo Beach Pier",
                      stopCode: "BCT_5726909", stopName: "Hermosa Ave. / 25th St.", city: .la),
            City.nyc.defaultSelection,
            Selection(lineID: "B63", lineName: "Bay Ridge - Cobble Hill", directionID: "1", destination: "Bay Ridge Shore Rd via 5 Av",
                      stopCode: "MTA_308214", stopName: "5 Av/Union St", city: .nyc),
            // Newark–WTC runs every day; Hoboken–33rd Street doesn't on weekends, which would leave a dash.
            Selection(lineID: "NWK–WTC", lineName: "PATH Newark - World Trade Center", directionID: "Y", destination: "World Trade Center",
                      stopCode: "PGRVY", stopName: "Grove Street", city: .nyc),
        ]
        Selection.current = sf
    }
}

struct WidgetShowcase: View {
    let screen: ScreenshotScreen
    @Environment(\.colorScheme) private var colorScheme
    @State private var entry = DeparturesEntry.sample()

    var body: some View {
        Group {
            switch screen {
            case .lock: lockScreen
            case .lockwidget: plainLockScreen
            case .mapwidgets: mapWidgets
            default: homeScreen
            }
        }
        .task {
            // The favorites with live times, like the real widget shows them.
            var rows = [WidgetRow]()
            var awayFrom: City?
            #if DEBUG
            // With `-fakeAway YES`, asleep as the Lock Screen widgets would be.
            if WidgetPlace.debug?.isAway == true { awayFrom = Selection.homeCity }
            #endif
            for selection in Selection.widgetSelections(near: Selection.current.city).prefix(4) {
                let departures = (try? await TransitService.departures(for: selection, client: .app)) ?? []
                rows.append(WidgetRow(selection: selection, departures: departures))
            }
            if !rows.isEmpty { entry = DeparturesEntry(date: .now, rows: rows, error: nil, awayFrom: awayFrom) }
        }
    }

    private var homeScreen: some View {
        VStack(spacing: 28) {
            caption("Your next bus,\nright on your Home Screen")
            card(Bus37WidgetView(entry: entry, family: .systemMedium), width: 364, height: 170)
            HStack(spacing: 24) {
                card(Bus37WidgetView(entry: entry, family: .systemSmall), width: 170, height: 170)
                VStack(spacing: 6) {
                    Text("37")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(LineBadge.red, in: RoundedRectangle(cornerRadius: 16))
                    Text("37 Shades of Late").font(.caption).foregroundStyle(.white)
                }
                .frame(width: 170)
            }
            Spacer()
        }
        .padding(.top, 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: homeWallpaper,
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    /// The map widget in its three sizes, as on a Home Screen.
    private var mapWidgets: some View {
        VStack(spacing: 20) {
            HStack(spacing: 24) {
                mapCard(.systemSmall, width: 170, height: 170)
                mapCard(.systemSmall, width: 170, height: 170, pinned: 1)
            }
            mapCard(.systemMedium, width: 364, height: 170)
            mapCard(.systemLarge, width: 364, height: 382)
            Spacer()
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: homeWallpaper, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func mapCard(_ family: WidgetFamily, width: CGFloat, height: CGFloat, pinned: Int = 0) -> some View {
        var shown = entry
        if family == .systemSmall, entry.rows.indices.contains(pinned) {
            shown = DeparturesEntry(date: entry.date, rows: [entry.rows[pinned]], error: nil, pinned: entry.rows[pinned].selection.id)
        }
        return MapWidgetView(entry: shown, family: family, inApp: true)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var lockScreen: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text(Selection.current.city.name.uppercased())
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .tracking(2)
                    .opacity(0.7)
                caption(lockCaption)
            }
            .padding(.top, 60)
            .padding(.bottom, 48)
            Bus37WidgetView(entry: entry, family: .accessoryInline)
                .font(.title3.weight(.semibold))
            Text(entry.date.formatted(Date.VerbatimFormatStyle(
                format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits)",
                timeZone: .current, calendar: .current)))
                .font(.system(size: 104, weight: .bold, design: .rounded))
                .monospacedDigit()
            HStack(spacing: 14) {
                Bus37WidgetView(entry: entry, family: .accessoryRectangular)
                    .frame(width: 172, height: 76)
                Bus37WidgetView(entry: entry, family: .accessoryCircular)
                    .frame(width: 76, height: 76)
            }
            .padding(.top, 8)
            Spacer()
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.2), Color(red: 0.3, green: 0.12, blue: 0.3)],
                                   startPoint: .top, endPoint: .bottom))
    }

    /// Each city's own line and station over its Lock Screen: the first favorite there (see seedFavoritesIfAsked).
    private var lockCaption: String {
        switch Selection.current.city {
        case .sf: "The 37 at 14th & Church,\nright on your Lock Screen"
        case .seattle: "The 8 on Denny Way,\nright on your Lock Screen"
        case .nyc: "The G at Metropolitan Av,\nright on your Lock Screen"
        case .boston: "The Red Line at Park Street,\nright on your Lock Screen"
        case .chicago: "The Red Line at Fullerton,\nright on your Lock Screen"
        case .dc: "The Red Line at Dupont Circle,\nright on your Lock Screen"
        case .la: "The B Line at Hollywood/Highland,\nright on your Lock Screen"
        }
    }

    /// Just what a real Lock Screen with the rectangular widget looks like: date, clock, widget.
    private var plainLockScreen: some View {
        VStack(spacing: 0) {
            Text(entry.date, format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 78)
            Text(entry.date.formatted(Date.VerbatimFormatStyle(
                format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits)",
                timeZone: .current, calendar: .current)))
                .font(.system(size: 104, weight: .bold, design: .rounded))
                .monospacedDigit()
            Bus37WidgetView(entry: entry, family: .accessoryRectangular)
                .frame(width: 172, height: 76)
                .padding(.top, 8)
            Spacer()
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.2), Color(red: 0.3, green: 0.12, blue: 0.3)],
                                   startPoint: .top, endPoint: .bottom))
    }

    /// A dimmer wallpaper in dark mode, like iOS's own dark wallpapers.
    private var homeWallpaper: [Color] {
        colorScheme == .dark
            ? [Color(red: 0.05, green: 0.12, blue: 0.28), Color(red: 0.06, green: 0.3, blue: 0.34)]
            : [Color(red: 0.16, green: 0.42, blue: 0.75), Color(red: 0.36, green: 0.78, blue: 0.78)]
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
    }

    private func card(_ content: some View, width: CGFloat, height: CGFloat) -> some View {
        content
            .padding(16)
            .frame(width: width, height: height)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
#endif

