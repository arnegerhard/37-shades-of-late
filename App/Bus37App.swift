import CoreLocation
import MapKit
import StoreKit
import SwiftUI
import TipKit
import WidgetKit

@main
struct Bus37App: App {
    /// The widget walkthrough and the map of cities, before the home screen: on the first launch, and
    /// once for those who updated from before there were cities to pick.
    @State private var welcoming = Welcome.isNeeded

    init() {
        #if DEBUG
        ScreenshotScreen.seedFavoritesIfAsked()
        // `-resetTips YES`: as if no tip had been seen, closed or outgrown; `-showTips YES`: every tip,
        // whatever its rules say.
        if UserDefaults.standard.bool(forKey: "resetTips") { try? Tips.resetDatastore() }
        if UserDefaults.standard.bool(forKey: "showTips") { Tips.showAllTipsForTesting() }
        // `-hideTips YES`: none, for screenshots (see AppStore/capture.sh).
        if UserDefaults.standard.bool(forKey: "hideTips") { Tips.hideAllTipsForTesting() }
        // `-fakeAway YES`: the Lock Screen widgets asleep, as far from every city (see WidgetPlace.debug).
        WidgetPlace.setDebugFromLaunchArguments()
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        try? Tips.configure()
        #if DEBUG
        // `-reorderTip YES`: as just after a city's second favorite, with the pill's tip out of the way.
        if UserDefaults.standard.bool(forKey: "reorderTip") {
            ReorderTip.hasTwo = true
            StalkTip.hasLetGo = true
        }
        #endif
        SystemDiagnostics.shared.start()
    }

    private var home: some View {
        Group {
            if welcoming {
                Welcome {
                    WidgetGuide.hasBeenShown = true
                    withAnimation { welcoming = false }
                }
            } else {
                // Over everything, where the island is: it opens out there when handed a watch.
                ContentView().overlay { IslandShowOffView() }
            }
        }
        .journeySessions()
        // The map of cities' pictures, made in the background from the start, so it opens with them.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { CityPictures.shared.prepare(forScreen: $0) }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = ScreenshotScreen.current, [.widgets, .mapwidgets, .lock, .lockwidget].contains(screen) {
                WidgetShowcase(screen: screen)
            } else {
                home
            }
            #else
            home
            #endif
        }
    }
}


/// The home screen, as reels: each favorite a map over the whole screen, swiped up and down, a city's
/// favorites one after another with the stop picker after the last. Swiped sideways, the next city's;
/// past the last city, the map of cities to choose them. Holding a map zooms out to all of the city's,
/// to move it about, or drop it on the bin.
struct ContentView: View {
    @State private var selection = Selection.current
    @State private var feed = DepartureFeed()
    @State private var favoritesFeed = FavoritesFeed()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    /// The lines by number or name, from the picker's side, for those who know theirs.
    @State private var searchingLines = false
    @State private var pickerPath: [Line] = []
    /// The stop being shared.
    @State private var sharing: Selection?
    /// Where the share was opened, for Journey.
    @State private var sharingFrom = "map"
    /// A stop from a shared link, waiting for "Add".
    @State private var incoming: Selection?
    /// Who shared the incoming stop (see Selection.sharer), for Journey.
    @State private var sharedBy: String?
    @State private var favorites = Selection.favorites
    /// Commutes, each a page ahead of its city's favorites (see Trips.swift), and the one being set up.
    @State private var trips = Trip.enabled ? Trip.all : []
    @State private var editingTrip: Trip?
    /// The widget walkthrough, from the picker's side (and screenshot runs).
    @State private var showingGuide = false
    /// The cities shown, with a page each (see `City.chosen`).
    @State private var cities = City.chosen
    /// The page showing across: a city's (by its raw value), or the cities past the last (`citiesPage`).
    @State private var page: String? = Selection.current.city.rawValue
    /// The page showing in each city, up and down: a favorite's id, or the picker (`pickerPage`).
    @State private var reels: [City: String] = [:]
    /// Each city's picker, made afresh once a stop has been picked from it.
    @State private var pickerRounds: [City: Int] = [:]
    /// How many times the search button has been tapped in each city: each has the picker start where the phone is.
    @State private var searches: [City: Int] = [:]
    /// Two fingers moving a map, as they go, and which page's map (see `MapTouches`).
    @State private var mapGesture: (page: String, gesture: MapGesture)?
    /// Where the buttons along the side of a city's picker are.
    @State private var pickerRails: [City: CGRect] = [:]
    /// Where what lies over each city's pages is (the title, the favorites down the side), whose taps
    /// aren't the picker's either.
    @State private var overMaps: [String: CGRect] = [:]
    /// How far each city's pages are swiped, in pages (1.5: halfway from its second favorite to its third),
    /// for the ring down the side to follow.
    @State private var reelProgress: [City: CGFloat] = [:]
    /// A stop picked in each city's top page, open there for now: not a favorite until it's added.
    @State private var browsing: [City: Selection] = [:]
    /// The cities whose pages stand still under their picker's map, which takes one finger: only once they've come
    /// to rest on it. Stopping them on their way there leaves them halfway, which sends them there again, for good.
    @State private var pickerLocked: Set<City> = []
    /// The other lines offered with the stop open for now (those at its stop going its way), on or off.
    @State private var browsingOffered: [City: [Selection.OtherLine]] = [:]
    /// The favorite being changed, in the stop picker over its page (the pencil above sharing).
    @State private var editing: Selection?
    /// A favorite held down the side, being moved among the others there, and where each circle is.
    @State private var sideDrag: SideDrag?
    @State private var storyFrames: [String: CGRect] = [:]
    /// Where the + below each city's favorites is, and their column's scrolling content, in the window: the
    /// + is a bin while one's moved, and the finger moving it is in the column's own space.
    @State private var sideBins: [City: CGRect] = [:]
    @State private var columnOrigins: [City: CGPoint] = [:]
    /// Bumped to have a city's pages jump to the page showing, where it's moved to (its id stays the same, so
    /// setting it again wouldn't move them).
    @State private var pageJumps: [City: Int] = [:]
    /// Bumped for `city`'s pages to go straight back to the picker they're locked on (see its `PageProgress`).
    @State private var pageSnaps: [City: Int] = [:]
    /// The favorite moved down the side is over the bin.
    @State private var overSideBin = false
    /// Where the city switch under way came from, for Journey ("button", "travel", "cities", ...).
    @State private var switchingFrom: String?
    /// The supported city the proxy's rough IP guess puts this device in, when it's near one.
    @State private var here: City?
    /// When `here` was last asked, so coming back to the app asks again only now and then.
    @State private var hereAsked: Date?
    /// The cities out of the city button, to go to one.
    @State private var citiesOpen = false
    /// Cities whose "Where do you wait?" has gone, the map touched: it said its piece.
    @State private var welcomeGone: Set<City> = []
    /// The last city the "You're in" prompt was answered for (or that was already showing): it asks once
    /// per arrival, not each time the app opens.
    @AppStorage("travelAnswered") private var travelAnswered = ""
    /// The screen's height, for the favorites' share of it.
    @State private var screenHeight: CGFloat = 0
    /// A city's favorites zoomed out to move about, after holding one.
    @State private var reordering: Reordering?
    /// Where each zoomed-out favorite is, and the bin, in the window.
    @State private var cellFrames: [String: CGRect] = [:]
    /// The size of the zoomed-out favorites' screen, to place the held one in it.
    @State private var gridScreen: CGSize = .zero
    @State private var binFrame: CGRect = .null
    /// The screen's safe area: the pages go under it, what's over them stays clear of it.
    @State private var insets = EdgeInsets()
    /// The pill hopping toward the island, the first time it's there: it goes up there.
    @State private var pillNudge: CGFloat = 0
    @AppStorage("pillNudged") private var pillNudged = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let citiesPage = "cities"
    private static let pickerPage = "picker"
    /// What lies over the bottom of a favorite's map: its caption and Apple's logo below it.
    private static let captionRoom: CGFloat = 150
    /// The room under the caption for the Apple Maps logo and Legal link.
    private static let logoRoom: CGFloat = 46

    private var departures: [Departure] { feed.departures }
    private var loaded: Selection? { feed.loaded }
    private var isStale: Bool { loaded?.id != selection.id }

    var body: some View {
        GeometryReader { geometry in
            pages
                .ignoresSafeArea()
                .onAppear {
                    insets = geometry.safeAreaInsets
                    screenHeight = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
                    Island.note(width: geometry.size.width, safeTop: geometry.safeAreaInsets.top)
                }
                .onChange(of: geometry.safeAreaInsets) {
                    insets = geometry.safeAreaInsets
                    Island.note(width: geometry.size.width, safeTop: geometry.safeAreaInsets.top)
                }
                .onChange(of: geometry.size.height) { screenHeight = geometry.size.height + insets.top + insets.bottom }
        }
        .background(.black)
        .overlay {
            if let reordering {
                grid(reordering)
                    .transition(.opacity.combined(with: .scale(scale: 1.4)))
            }
        }
        .journeyScreen("home")
        .onAppear { appeared() }
        // Only the times of a favorite, or of a stop open for now on the top page, are followed live.
        .task(id: followsLive(selection) ? selection : nil) {
            if followsLive(selection) { await feed.follow(selection) }
        }
        .task(id: favorites) { await favoritesFeed.follow(favorites) }
        .task { await startInNearestCity() }
        // How far each city's maps zoom out, worked out in the background before its page is swiped to.
        .task(id: cities) { City.prepareNetwork(for: shownCities) }
        // Counts the visits with a favorite, for when to point out its pill.
        .task {
            StalkTip.canWatch = BusActivities.shared.isAvailable
            if !favorites.isEmpty { await StalkTip.homeWithFavorite.donate() }
        }
        .task { if !favorites.isEmpty { RatingPrompt.noteDay() } }
        // A kept stop's live times just came in, on a day it's been used enough: maybe now's the time to ask.
        .task(id: feed.loaded) { await askForRating() }
        // A Lock Screen row's tap (see OpenStopIntent): as the app opens, or once it's open.
        .onReceive(NotificationCenter.default.publisher(for: WidgetTap.notification)) { _ in takeWidgetTap() }
        .onChange(of: scenePhase) { phaseChanged() }
        .onChange(of: selection.city) { if page != selection.city.rawValue { page = selection.city.rawValue } }
        .onOpenURL { url in
            // A widget tap: that line and stop.
            if let tapped = Selection(openURL: url) { return openFromWidget(tapped, on: url.tappedOn) }
            // A friend's stop, from a 37shadesoflate.com/s link (or its QR code), with who shared it.
            sharedBy = Selection.sharer(of: url)
            Journey.shared.tap("link.open", sharedBy)
            Task { incoming = await Selection.shared(by: url) }
        }
        .alert(incoming.map { "Add the \($0.spokenLines) at \($0.stopName)?" } ?? "",
               isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } })) {
            Button("Add to favorites") {
                Journey.shared.tap("link.add", sharedBy)
                if let picked = incoming {
                    // A friend's stop in a city left out brings the city back.
                    if !cities.contains(picked.city) { setCities(cities + [picked.city]) }
                    if !favorites.contains(where: { $0.id == picked.id }) {
                        favorites.append(picked)
                        Journey.shared.tap("favorite.added", Journey.from("link"))
                    }
                    Journey.shared.tap("stop.open", Journey.from("link"))
                    show(picked)
                }
            }
            Button("Not now", role: .cancel) { Journey.shared.tap("link.dismiss", sharedBy) }
        } message: {
            if let incoming { Text("To \(incoming.destination), in \(incoming.city.endingSentence) It joins your favorites there.") }
        }
        // The map widget's pictures of each favorite, drawn here: the widget hasn't the memory to.
        .task { WidgetMapPainter.paint(favorites) }
        .onChange(of: trips) { if Trip.enabled { Trip.all = trips } }
        .sheet(item: $editingTrip) { trip in
            TripEditor(trip: trip, stops: favorites.filter { $0.city == trip.city }) { saved in
                if let index = trips.firstIndex(where: { $0.id == saved.id }) { trips[index] = saved } else { trips.append(saved) }
                Journey.shared.tap("trip.saved", "\(saved.toHome.count + saved.toWork.count) ways")
                go(to: Self.tripPage(saved), in: saved.city)
            } onDelete: {
                Journey.shared.tap("trip.delete")
                trips.removeAll { $0.id == trip.id }
            }
        }
        .onChange(of: favorites) {
            Selection.favorites = favorites
            // A city's second favorite: they can be put in order now.
            if Dictionary(grouping: favorites, by: \.city).values.contains(where: { $0.count >= 2 }) { ReorderTip.hasTwo = true }
            WidgetMapPainter.paint(favorites)
            // The widgets list the favorites in order, so any change shows up there right away.
            WidgetCenter.shared.reloadAllTimelines()
        }
        #if DEBUG
        .task {
            // `-openLink <url>`: as if a shared link were opened.
            if let link = UserDefaults.standard.string(forKey: "openLink").flatMap(URL.init(string:)) {
                incoming = await Selection.shared(by: link)
            }
        }
        .onAppear {
            switch ScreenshotScreen.current {
            case .guide: showingGuide = true
            case .share:
                Task { try? await Task.sleep(for: .seconds(1.5)); sharingFrom = "map"; sharing = selection }
            case .lines:
                // Once the pages are laid out, as the search button goes there (set at once, they stay put).
                let city = selection.city
                Task { try? await Task.sleep(for: .seconds(1)); go(to: Self.pickerPage, in: city) }
            case .cities: page = Self.citiesPage
            case .stops:
                reels[selection.city] = Self.pickerPage
                searchingLines = true
                // After the sheet is up: pushed in the same moment, the title draws twice.
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    pickerPath = [Line(id: selection.lineID, name: selection.lineName, mode: "bus")]
                }
            default: break
            }
        }
        #endif
        .sheet(item: $sharing) { stop in
            ShareSheet(selection: stop, departures: shownDepartures(for: stop).departures, from: sharingFrom)
        }
        .sheet(isPresented: $searchingLines, onDismiss: { pickerPath = [] }) {
            NavigationStack(path: $pickerPath) {
                LinePicker { stop in if let editing { edited(editing, to: stop) } else { picked(stop) } }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { searchingLines = false } }
                    }
            }
        }
        .fullScreenCover(isPresented: $showingGuide) {
            WidgetGuide { showingGuide = false }
        }
    }

    // MARK: - Pages

    /// The city whose pages are on screen (not the open stop's, until one's opened there).
    private var cityShown: City { page.flatMap(City.init(rawValue:)) ?? selection.city }

    /// The cities side by side, a page each, and the map of cities past the last. They don't swipe: one
    /// city is the usual, and the city button under the ? goes to the others.
    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(shownCities) { city in
                    cityPage(city)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(city.rawValue)
                }
                CityChooser(onCancel: backFromCities) {
                    setCities(City.chosen)
                    backFromCities()
                }
                // Clear of the status bar and the home indicator, the pages going under them.
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom)
                .background(Color(.systemBackground).environment(\.colorScheme, .dark))
                .containerRelativeFrame([.horizontal, .vertical])
                .id(Self.citiesPage)
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        // A stop opened on the picker's page takes swipes again; dropped, the picker's map has them.
        .onChange(of: browsing.mapValues(\.id)) { relockPickers() }
        .scrollDisabled(true)
        .onChange(of: page) { old, new in
            citiesOpen = false
            // What's in front for Journey: the map of cities, or a city's picker, come and gone with its page.
            if old == Self.citiesPage { Journey.shared.hide("cities") }
            if let left = old.flatMap(City.init(rawValue:)), reels[left] == Self.pickerPage { Journey.shared.hide("picker.map") }
            if new == Self.citiesPage { Journey.shared.show("cities", detail: "edit") }
            if let city = new.flatMap(City.init(rawValue:)), reel(in: city).wrappedValue == Self.pickerPage { Journey.shared.show("picker.map") }
            if let city = new.flatMap(City.init(rawValue:)) {
                switchCity(to: city, from: switchingFrom ?? "cities")
                // Arrived where the device is: nothing more to point out about it.
                if city == here { travelAnswered = city.rawValue }
            }
            switchingFrom = nil
        }
        // The favorites zoomed out, as a screen of their own.
        .onChange(of: reordering == nil) { _, closed in
            if closed { Journey.shared.hide("favorites.grid") } else { Journey.shared.show("favorites.grid") }
        }
    }

    /// One city: the stop picker on top, then its favorites one under another, a screen each. The maps
    /// next to the one showing are made ahead, so they've framed their route by the time they slide in;
    /// those further away are left out until then.
    private func cityPage(_ city: City) -> some View {
        let cityFavorites = favorites.filter { $0.city == city }
        let shown = reel(in: city).wrappedValue
        let tripCount = trips.filter { $0.city == city }.count
        let at = Int(pageIndex(of: shown, in: city))
        // Where the pages actually are, which a page view just made may not have scrolled to yet.
        let showing = reelProgress[city].map { Int($0.rounded()) }
        let near = { (page: Int) in abs(page - at) <= 1 || showing.map({ abs(page - $0) <= 1 }) == true }
        let cityTrips = trips.filter { $0.city == city }
        return ScrollViewReader { scroller in
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Group {
                    if !near(0) {
                        Color.black
                    } else if let stop = browsing[city] {
                        reel(stop, browsed: true).transition(.opacity)
                    } else {
                        pickerReel(city, first: cityFavorites.isEmpty).transition(.opacity)
                    }
                }
                .containerRelativeFrame([.horizontal, .vertical])
                .id(Self.pickerPage)
                ForEach(cityTrips) { trip in
                    TripPage(trip: trip, topInset: routeTop(city), bottomInset: insets.bottom, leadingInset: routeLeading(city)) {
                        Journey.shared.tap("trip.edit")
                        editingTrip = trip
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(Self.tripPage(trip))
                }
                ForEach(Array(cityFavorites.enumerated()), id: \.element.id) { index, favorite in
                    Group {
                        if near(1 + tripCount + index) { reel(favorite) } else { Color.black }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(favorite.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: reel(in: city))
        .scrollIndicators(.hidden)
        .scrollDisabled(reordering != nil || editing != nil || pickerLocked.contains(city))
        .modifier(PageProgress { progress in
            reelProgress[city] = progress
            // Come to rest on the picker: its map takes the finger from here (see `pickerLocked`).
            if abs(progress) < 0.01, onPicker(city), !pickerLocked.contains(city) { pickerLocked.insert(city) }
            // Locked on the picker, the pages can't be swiped, and nothing's asked them to go: moved anyway (the
            // scroll view's own idea of its page, out of step after a direct scroll, comes back as a finger
            // lands), they're put straight back, before the touch goes to the map below.
            if pickerLocked.contains(city), reels[city] == Self.pickerPage, abs(progress) > 0.01 {
                pageSnaps[city, default: 0] += 1
            }
        })
        .onChange(of: pageSnaps[city]) { scroller.scrollTo(Self.pickerPage, anchor: .top) }
        .onChange(of: pageJumps[city]) {
            guard let shown = reel(in: city).wrappedValue else { return }
            withAnimation(.smooth(duration: 0.4)) { scroller.scrollTo(shown, anchor: .top) }
        }
        // Made, a page view starts at its top whatever its position says: to the one it's to show.
        .onAppear {
            guard let shown else { return }
            // Once it's laid out: before, there's nowhere to scroll to.
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                scroller.scrollTo(shown, anchor: .top)
            }
        }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 10) {
                header(city)
                side(city)
            }
            .padding(.top, insets.top + 2)
        }
        .overlay {
            // The cities out: a touch anywhere else, tap or swipe, puts them away (and does nothing more).
            if citiesOpen {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in
                        withAnimation(.snappy(duration: 0.25)) { citiesOpen = false }
                    })
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: Self.columnSpacing) {
                helpButton(city)
                cityButton(city)
                cityChoices(city)
            }
            .padding(.trailing, 10)
            .padding(.top, Self.columnTop(insets))
            .environment(\.colorScheme, .dark)
        }
    }

    /// Which page `city` shows: the one it was left on, else the open stop or the favorite switching there
    /// opens, else its picker. Swiping to a favorite makes it the open stop.
    private func reel(in city: City) -> Binding<String?> {
        Binding {
            if let shown = reels[city], shown == Self.pickerPage || favorites.contains(where: { $0.id == shown })
                || trips.contains(where: { $0.city == city && Self.tripPage($0) == shown }) { return shown }
            // The open stop, where it's this city's; else the one switching here opens.
            let opening = city == selection.city && isFavorite(selection) ? selection : opening(city)
            return favorites.contains { $0.id == opening.id } ? opening.id : Self.pickerPage
        } set: { new in
            guard let new else { return }
            let old = reels[city]
            // Off the picker (or on its way off): the pages scroll again, before they're asked to.
            if new != Self.pickerPage { pickerLocked.remove(city) }
            reels[city] = new
            if new == Self.pickerPage, old != Self.pickerPage { Journey.shared.show("picker.map") }
            if old == Self.pickerPage, new != Self.pickerPage {
                Journey.shared.hide("picker.map")
            }
            let stop = new == Self.pickerPage ? browsing[city] : favorites.first(where: { $0.id == new })
            guard city == selection.city, let stop, stop.id != selection.id else { return }
            Journey.shared.tap("stop.open", Journey.from("swipe"))
            select(stop)
        }
    }

    /// A trip's page, by its id.
    static func tripPage(_ trip: Trip) -> String { "trip:\(trip.id)" }

    /// Whether `city` shows its stop picker's map, which takes one finger itself: the pages, up and down and
    /// across to the other cities, stand still under it.
    /// `arrived`: and the pages are there, not on their way. Turning the pages' scrolling off as they scroll to
    /// the picker stops them halfway, back on the page they came from, which sends them to the picker again,
    /// and round, for good.

    /// The pickers' locks again, as the stops open on them come and go (see `pickerLocked`).
    private func relockPickers() {
        for city in City.allCases {
            let resting = reelProgress[city].map { abs($0) < 0.01 } ?? false
            if onPicker(city), resting { pickerLocked.insert(city) } else if !onPicker(city) { pickerLocked.remove(city) }
        }
    }

    private func onPicker(_ city: City) -> Bool {
        reel(in: city).wrappedValue == Self.pickerPage && browsing[city] == nil
    }

    /// Where `page` is in `city`'s pages, top first: the picker, the trips, then the favorites.
    private func pageIndex(of page: String?, in city: City) -> CGFloat {
        if page == Self.pickerPage { return 0 }
        let cityTrips = trips.filter { $0.city == city }
        if let trip = cityTrips.firstIndex(where: { Self.tripPage($0) == page }) { return CGFloat(1 + trip) }
        return CGFloat(1 + cityTrips.count + (favorites.filter { $0.city == city }.firstIndex { $0.id == page } ?? 0))
    }

    /// The app's name over the top of the pages, as the icon has it.
    private func header(_ city: City) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("37")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .padding(.horizontal, 5)
                    .background(LineBadge.red, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text("Shades of Late")
                    .font(.title3.weight(.bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 4, y: 1)
            .padding(.leading, 4)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { overMaps["\(city.rawValue) header"] = $0 }
    }

    /// Where the picker's buttons for the kinds of lines go: under the ? and the city button.
    /// The ? column top, and its buttons' 44 pt frames apart, the kinds' as well as the cities'.
    static func kindsTop(_ insets: EdgeInsets) -> CGFloat { columnTop(insets) + 2 * (44 + columnSpacing) }
    static func columnTop(_ insets: EdgeInsets) -> CGFloat { insets.top - 6 }
    static let columnSpacing: CGFloat = 8

    /// The ?, across from the title: how to put the stops on the Lock Screen, and watch one from the island.
    private func helpButton(_ city: City) -> some View {
        Button {
            Journey.shared.tap("guide.open", Journey.from("help"))
            showingGuide = true
        } label: {
            Image(systemName: "questionmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .glass(in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("How it works")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { overMaps["\(city.rawValue) help"] = $0 }
    }

    /// The city traveled to, when the IP guess has the device near a city other than the one showing, and
    /// that hasn't been answered yet.
    private var travelingTo: City? {
        guard let here, here != cityShown, here.rawValue != travelAnswered,
              reordering == nil, editing == nil else { return nil }
        return here
    }

    /// Under the ?, quietly: the city's code, a menu of the cities to go to and, past them, the map of cities
    /// to add some or leave some out. Somewhere else, it grows to say so ("You're in Seattle"), and goes there.
    @ViewBuilder private func cityButton(_ city: City) -> some View {
        Group {
            if let traveling = travelingTo {
                Button {
                    Journey.shared.tap("city.travel", traveling.rawValue)
                    travelAnswered = traveling.rawValue
                    // A city left out comes back.
                    if !cities.contains(traveling) { setCities(cities + [traveling]) }
                    go(toCity: traveling, from: "travel")
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("You're in \(traveling.shortName)")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(LineBadge.red))
                    .phaseAnimator([false, true]) { label, up in
                        label.scaleEffect(up ? 1.06 : 1)
                    } animation: { _ in .easeInOut(duration: 0.9) }
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("You're in \(traveling.name). Go there")
                // Not taken up for a while: it goes quiet, the menu still a tap away.
                .task(id: traveling) {
                    try? await Task.sleep(for: .seconds(15))
                    if !Task.isCancelled { travelAnswered = traveling.rawValue }
                }
                .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            } else {
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    if !citiesOpen { Journey.shared.tap("cities.open", "button") }
                    withAnimation(.snappy(duration: 0.3)) { citiesOpen.toggle() }
                } label: {
                    cityChip(city.code, current: citiesOpen)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cities, \(city.name) showing")
                .accessibilityHint(citiesOpen ? "Closes the cities" : "Shows your other cities")
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.3), value: travelingTo)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { overMaps["\(city.rawValue) city"] = $0 }
    }

    /// A city's code in a glass capsule, as the city button has it; the open city ringed while they're out.
    private func cityChip(_ code: String, current: Bool = false) -> some View {
        Text(code)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(minWidth: 34, minHeight: 34)
            .glass(in: Capsule())
            .overlay(Capsule().strokeBorder(LineBadge.red, lineWidth: 2).opacity(current ? 1 : 0))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// Out of the city button, down: the other cities to go to, then a pencil to change which (a + while
    /// there's only the one), all as the button looks.
    @ViewBuilder private func cityChoices(_ city: City) -> some View {
        if citiesOpen, travelingTo == nil {
            let others = shownCities.filter { $0 != city }
            VStack(alignment: .trailing, spacing: Self.columnSpacing) {
                ForEach(Array(others.enumerated()), id: \.element) { index, other in
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { citiesOpen = false }
                        go(toCity: other, from: "button")
                    } label: {
                        cityChip(other.code)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(other.name)
                    .transition(.scale(scale: 0.3, anchor: .top).combined(with: .opacity)
                        .animation(.snappy(duration: 0.3).delay(0.03 * Double(index))))
                }
                Button {
                    Journey.shared.tap("cities.edit", "button")
                    withAnimation(.snappy(duration: 0.25)) { citiesOpen = false }
                    switchingFrom = "button"
                    withAnimation(.smooth(duration: 0.4)) { page = Self.citiesPage }
                } label: {
                    Image(systemName: others.isEmpty ? "plus" : "pencil")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .glass(in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(others.isEmpty ? "Add a city" : "Change your cities")
                .transition(.scale(scale: 0.3, anchor: .top).combined(with: .opacity)
                    .animation(.snappy(duration: 0.3).delay(0.03 * Double(others.count))))
            }
        }
    }

    /// Across to `other`'s pages.
    private func go(toCity other: City, from: String) {
        guard page != other.rawValue else { return }
        switchingFrom = from
        withAnimation(.smooth(duration: 0.4)) { page = other.rawValue }
    }

    /// Down the left, as stories are: the stop picker, then the city's favorites, to jump to, in up to a
    /// share of the screen (a slice of the next saying there are more, the rest a scroll away). Changing one
    /// (the pencil), they fold away and an ✕ leaves it as it was.
    @ViewBuilder private func side(_ city: City) -> some View {
        let cityFavorites = favorites.filter { $0.city == city }
        if !cityFavorites.isEmpty || trips.contains(where: { $0.city == city }) {
            VStack(spacing: 10) {
                // While one's moved, in the order it's being moved into.
                let shown = sideDrag?.city == city
                    ? sideDrag!.order.compactMap { id in cityFavorites.first { $0.id == id } } : cityFavorites
                let changing = editing?.city == city
                // Changing one, the others fold away up under the title, the ✕ taking their place.
                favoritesColumn(shown, shown: reel(in: city).wrappedValue, in: city)
                    .modifier(ReorderTipAnchor(shows: !changing && cityFavorites.count >= 2 && city == cityShown))
                    .scaleEffect(x: 1, y: changing ? 0.01 : 1, anchor: .top)
                    .opacity(changing ? 0 : 1)
                    .frame(height: changing ? 0 : nil, alignment: .top)
                    .allowsHitTesting(!changing)
                // Changing one, an ✕ leaves it as it was; moving one, a bin to drop it on. (Adding one is the
                // search's, on top.)
                let binning = sideDrag?.city == city
                if changing || binning {
                sideCircle {
                    Image(systemName: binning ? "trash" : "xmark")
                        .font(.system(size: 20, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                } action: {
                    if changing { stopEditing(saved: false) }
                }
                .background(Circle().fill(LineBadge.red).opacity(binning && overSideBin ? 1 : 0))
                .scaleEffect(binning && overSideBin ? 1.15 : 1)
                .animation(.snappy(duration: 0.2), value: overSideBin)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { sideBins[city] = $0 }
                .accessibilityLabel(binning ? "Drop here to remove" : "Leave it as it was")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: editing?.city == city || sideDrag?.city == city)
            .padding(.leading, 12)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { overMaps["\(city.rawValue) side"] = $0 }
        }
    }

    /// The pencil: the favorite open in the stop picker, over its page, to change its stop, way or lines.
    private func startEditing(_ favorite: Selection) {
        Journey.shared.tap("favorite.edit")
        withAnimation(.smooth(duration: 0.45)) { editing = favorite }
    }

    /// Back to the favorite, changed or (the ✕) as it was.
    private func stopEditing(saved: Bool) {
        if !saved { Journey.shared.tap("favorite.edit.cancel") }
        withAnimation(.smooth(duration: 0.45)) { editing = nil }
    }

    /// A stop kept in the picker while changing `old`: it takes the favorite's place, where it was in their
    /// order (or, already a favorite itself, the old one just goes).
    private func edited(_ old: Selection, to new: Selection) {
        searchingLines = false
        guard new.id != old.id else { return stopEditing(saved: true) }
        Journey.shared.tap("favorite.edited")
        if favorites.contains(where: { $0.id == new.id }) {
            favorites.removeAll { $0.id == old.id }
        } else if let index = favorites.firstIndex(where: { $0.id == old.id }) {
            favorites[index] = new
        }
        // Watching the old one on the island, the new one instead.
        if BusActivities.shared.isWatching(old) { BusActivities.shared.toggle(old, departures: [], fetchedAt: .now) }
        reels[new.city] = new.id
        select(new)
        stopEditing(saved: true)
    }

    /// A round button down the side, dark glass as the favorites' column is.
    private func sideCircle(@ViewBuilder _ label: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(.white)
                .frame(width: Self.sideWidth, height: Self.sideWidth)
                .glass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private static let sideWidth: CGFloat = 52
    /// A favorite's circle down the side, and the room between them.
    private static let storySize: CGFloat = 44
    private static let storyGap: CGFloat = 8
    /// How much of the screen's height the favorites may take, at most.
    private static let sideShare: CGFloat = 0.45

    /// The favorites column's scrolling content, where its circles are and a finger moving one is.
    static let columnSpace = "favorites column"

    /// How much bigger the circle showing is than the others, standing out past the column's edges.
    private static let shownScale: CGFloat = 0.28
    /// How far (in circles) the magnifying reaches either side of the one showing, as along the Mac's Dock.
    private static let dockReach: CGFloat = 1.6

    /// Where the ring down the side is, in circles (the picker's first): following the pages as they're
    /// swiped (from iOS 18), else on the one showing.
    private func progress(in city: City, shown: String?) -> CGFloat {
        if let swiped = reelProgress[city] { return max(swiped, 0) }
        return pageIndex(of: shown, in: city)
    }

    /// How big the circle at `index` is, as on the Mac's Dock: the one showing biggest, its neighbours a little
    /// bigger too, all of it moving along as the pages are swiped. Not while one's being moved.
    private func storyScale(_ index: Int, at: CGFloat) -> CGFloat {
        guard sideDrag == nil else { return 1 }
        let near = max(0, 1 - pow(abs(CGFloat(index) - at) / Self.dockReach, 2))
        return 1 + Self.shownScale * near
    }

    /// A circle in the column at its size, taking up its room so the others make way, as on the Dock.
    private func docked(_ story: some View, _ index: Int, at: CGFloat) -> some View {
        let scale = storyScale(index, at: at)
        return story
            .scaleEffect(scale)
            .frame(width: Self.storySize * scale, height: Self.storySize * scale)
    }

    /// The middle of the circle at `index`, from the top of the column, with every circle at its size.
    private func storyCenter(_ index: Int, at: CGFloat) -> CGFloat {
        var y = Self.storyGap
        for before in 0..<index { y += Self.storySize * storyScale(before, at: at) + Self.storyGap }
        return y + Self.storySize * storyScale(index, at: at) / 2
    }

    /// The city's favorites, a circle each, the one showing ringed and magnified. As many as fit in their
    /// share of the screen; past that, a slice of the next shows, and the column scrolls.
    private func favoritesColumn(_ cityFavorites: [Selection], shown: String?, in city: City) -> some View {
        let step = Self.storySize + Self.storyGap
        let room = max(screenHeight * Self.sideShare, step)
        let fit = max(Int((room - Self.storyGap) / step), 1)
        // The picker, the trips, then the favorites: a circle each.
        let cityTrips = trips.filter { $0.city == city }
        let count = 1 + cityTrips.count + cityFavorites.count
        let at = progress(in: city, shown: shown)
        // Room for the magnified ones too: the one showing and its neighbours, at most.
        let magnified = Self.storySize * Self.shownScale * (1 + 2 * (1 - pow(1 / Self.dockReach, 2)))
        let height = count <= fit
            ? CGFloat(count) * step + Self.storyGap + magnified
            : CGFloat(fit) * step + Self.storyGap + Self.storySize * 0.4
        return ScrollViewReader { scroller in
            ScrollView(.vertical) {
                VStack(spacing: Self.storyGap) {
                    docked(pickerStory(in: city), 0, at: at)
                    ForEach(Array(cityTrips.enumerated()), id: \.element.id) { index, trip in
                        docked(TripStory(home: Trip.homeByDefault)
                            .frame(width: Self.storySize, height: Self.storySize)
                            .contentShape(Circle())
                            .onTapGesture { go(to: Self.tripPage(trip), in: city) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel("Trip \(Trip.homeByDefault ? "home" : "to work")"), 1 + index, at: at)
                            .id(Self.tripPage(trip))
                    }
                    ForEach(Array(cityFavorites.enumerated()), id: \.element.id) { index, favorite in
                        docked(story(favorite, in: city), 1 + cityTrips.count + index, at: at)
                            // The held one under the finger: its slot and its offset change together, unanimated, so
                            // it stays put as the others slide round it.
                            .offset(y: heldOffset(favorite.id, slot: 1 + cityTrips.count + index, in: city))
                            .animation(sideDrag?.held == favorite.id ? nil : .snappy(duration: 0.25), value: sideDrag?.order)
                            .id(favorite.id)
                    }
                }
                .padding(.vertical, Self.storyGap)
                .coordinateSpace(.named(Self.columnSpace))
                .onGeometryChange(for: CGPoint.self, of: { $0.frame(in: .global).origin }) { columnOrigins[city] = $0 }
                // The ring over the one showing, sliding from circle to circle as the pages are swiped.
                .overlay(alignment: .top) {
                    let ringAt = min(at, CGFloat(count - 1))
                    let below = Int(ringAt.rounded(.down)), above = min(below + 1, count - 1)
                    let between = ringAt - CGFloat(below)
                    let size = Self.storySize * ((1 - between) * storyScale(below, at: at) + between * storyScale(above, at: at))
                    let center = (1 - between) * storyCenter(below, at: at) + between * storyCenter(above, at: at)
                    Circle()
                        .strokeBorder(LineBadge.red, lineWidth: 3)
                        .frame(width: size, height: size)
                        .offset(y: center - size / 2)
                        .opacity(sideDrag?.city == city ? 0 : 1)
                        .allowsHitTesting(false)
                }
                .animation(.smooth(duration: 0.3), value: shown)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(sideDrag != nil)
            // The one showing stands out past the column's sides; above and below, the circles scrolling out
            // of it are cut off at its ends.
            .scrollClipDisabled()
            .frame(width: Self.sideWidth, height: height)
            .glass(in: Capsule())
            .mask { Rectangle().padding(.horizontal, -12) }
            .environment(\.colorScheme, .dark)
            // The one showing kept in view as the pages are swiped, and from the start.
            .onChange(of: shown) {
                guard let shown else { return }
                withAnimation(.smooth(duration: 0.3)) { scroller.scrollTo(shown) }
            }
            .onAppear {
                guard let shown else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(100))
                    scroller.scrollTo(shown)
                }
            }
        }
    }

    /// A favorite down the side: a tap opens it; held, it's picked up, to drag to its new place there.
    private func story(_ favorite: Selection, in city: City) -> some View {
        let held = sideDrag?.held == favorite.id
        return FavoriteStory(favorite: favorite, departures: times(for: favorite))
            .frame(width: Self.storySize, height: Self.storySize)
            .contentShape(Circle())
            .scaleEffect(held ? 1.15 : 1)
            .shadow(color: .black.opacity(held ? 0.5 : 0), radius: 6, y: 2)
            .zIndex(held ? 1 : 0)
            // In the column's own scrolled space, as the finger moving one is: wherever it's scrolled to.
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.columnSpace)) }) { storyFrames[favorite.id] = $0 }
            .onTapGesture {
                Journey.shared.tap("favorite.open", "side")
                go(to: favorite.id, in: city)
            }
            .modifier(ColumnHold { hold in
                switch hold {
                case .began(let at): if sideDrag == nil { pickUp(favorite, in: city, at: at) }
                case .moved(let at): moveHeld(to: at)
                case .ended: dropHeld()
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("\(favorite.lineLabel) at \(favorite.stopName)")
            .accessibilityAction { go(to: favorite.id, in: city) }
    }

    /// The top page's circle, first down the side: a magnifying glass for the stop picker, or the stop
    /// opened from it for now (not a favorite: a dashed ring).
    private func pickerStory(in city: City) -> some View {
        Group {
            if let stop = browsing[city] {
                FavoriteStory(favorite: stop, departures: times(for: stop))
                    .overlay(Circle().strokeBorder(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.storySize, height: Self.storySize)
                    .background(Circle().fill(.black.opacity(0.55)).padding(4))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).padding(1.5))
            }
        }
        .frame(width: Self.storySize, height: Self.storySize)
        .contentShape(Circle())
        .onTapGesture {
            Journey.shared.tap("picker.open", "side")
            // To the map, not to a stop open on it: where the phone is now, not where the map was left.
            if browsing[city] == nil { searches[city, default: 0] += 1 }
            go(to: Self.pickerPage, in: city)
        }
        .id(Self.pickerPage)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(browsing[city].map { "\($0.lineLabel) at \($0.stopName), not a favorite" } ?? "Find a stop")
    }

    struct SideDrag {
        let city: City
        var order: [String]
        let held: String
        /// Where the finger is, down the column's content, and how far below the held circle's middle it took
        /// hold: the circle follows it, kept that far above.
        var y: CGFloat
        let grab: CGFloat
    }

    /// The middle of the circle at `slot` down the column (the picker's is 0), all at their own size, as while
    /// one's moved.
    private static func slotCenter(_ slot: Int) -> CGFloat {
        storyGap + CGFloat(slot) * (storySize + storyGap) + storySize / 2
    }

    /// How far the held circle is drawn from its slot: under the finger, wherever that is.
    private func heldOffset(_ id: String, slot: Int, in city: City) -> CGFloat {
        guard let drag = sideDrag, drag.city == city, drag.held == id else { return 0 }
        return drag.y - drag.grab - Self.slotCenter(slot)
    }

    private func pickUp(_ favorite: Selection, in city: City, at: CGPoint) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Journey.shared.tap("favorite.hold", "side")
        withAnimation(.snappy(duration: 0.2)) {
            let order = favorites.filter { $0.city == city }.map(\.id)
            let slot = 1 + trips.filter { $0.city == city }.count + (order.firstIndex(of: favorite.id) ?? 0)
            sideDrag = SideDrag(city: city, order: order, held: favorite.id, y: at.y, grab: at.y - Self.slotCenter(slot))
        }
    }

    /// The held favorite takes the place of the one the finger is over, the others making way.
    private func moveHeld(to at: CGPoint) {
        // Over the bin below them (where it is in the column's space, as the finger is).
        if let moving = sideDrag, let bin = sideBins[moving.city], let origin = columnOrigins[moving.city] {
            let over = bin.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -6, dy: -6).contains(at)
            if over != overSideBin {
                if over { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
                overSideBin = over
            }
            if over { return }
        }
        guard var moving = sideDrag, let from = moving.order.firstIndex(of: moving.held) else { return }
        // Kept within the column, from the first favorite's slot to the last's.
        let first = 1 + trips.filter { $0.city == moving.city }.count
        let lowest = Self.slotCenter(first) + moving.grab, highest = Self.slotCenter(first + moving.order.count - 1) + moving.grab
        moving.y = min(max(at.y, lowest), highest)
        // Its place: the slot its middle is nearest, from where the slots are, not where the circles are just now
        // (still sliding, they'd have it swap back and forth).
        let middle = moving.y - moving.grab
        let to = min(max(Int(((middle - Self.slotCenter(0)) / (Self.storySize + Self.storyGap)).rounded()) - first, 0), moving.order.count - 1)
        guard to != from else { return sideDrag = moving }
        moving.order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.snappy(duration: 0.25)) { sideDrag = moving }
    }

    /// Let go of: the city's favorites in their new order (the others' as they were).
    private func dropHeld() {
        guard let moving = sideDrag else { return }
        if overSideBin, let favorite = favorites.first(where: { $0.id == moving.held }) {
            overSideBin = false
            Journey.shared.tap("favorite.delete", "side")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let rest = moving.order.filter { $0 != moving.held }
            withAnimation(.smooth(duration: 0.3)) {
                favorites.removeAll { $0.id == moving.held }
                sideDrag = nil
            }
            Selection.remember(favorite)
            // Watching it on the island, no more.
            if BusActivities.shared.isWatching(favorite) { BusActivities.shared.toggle(favorite, departures: [], fetchedAt: .now) }
            // It was showing: the next one, or the picker when it was the last.
            if reels[moving.city] == favorite.id {
                reelProgress[moving.city] = nil
                go(to: rest.first ?? Self.pickerPage, in: moving.city)
            }
            if favorite.id == selection.id, let next = rest.first.flatMap({ id in favorites.first { $0.id == id } }) { select(next) }
            return
        }
        overSideBin = false
        if favorites.filter({ $0.city == moving.city }).map(\.id) != moving.order {
            Journey.shared.tap("favorite.reorder", "side")
            ReorderTip().invalidate(reason: .actionPerformed)
            // The page showing stays, wherever it's moved to: the pages would otherwise stay where they
            // are, on whichever favorite took its place.
            favorites = favorites.filter { $0.city != moving.city } + moving.order.compactMap { id in favorites.first { $0.id == id } }
            // The ring goes by the page showing, not where the pages were scrolled to before they moved; and the
            // pages, laid out again in the new order, to that page.
            reelProgress[moving.city] = nil
            Task {
                try? await Task.sleep(for: .milliseconds(30))
                pageJumps[moving.city, default: 0] += 1
            }
        }
        withAnimation(.snappy(duration: 0.25)) { sideDrag = nil }
    }

    /// Where a route is kept below, and right of: what lies over the top and down the side of the map.
    /// From their sizes, not where they are on screen: that changes as the page slides in, and the map
    /// would be framed again and again on its way.
    private func routeTop(_ city: City) -> CGFloat {
        insets.top + 2 + (overMaps["\(city.rawValue) header"]?.height ?? 30) + 8
    }
    private func routeLeading(_ city: City) -> CGFloat {
        12 + Self.sideWidth + 8
    }

    /// Whether `spot` (in the window) is on what lies over `city`'s maps: the title, the favorites down the side.
    private func isOverMap(_ spot: CGPoint, in city: City) -> Bool {
        return overMaps.contains { $0.key.hasPrefix(city.rawValue) && $0.value.contains(spot) }
    }

    /// Opens `page` (a favorite, or the picker) in `city`, as a swipe to it would.
    private func go(to page: String, in city: City) {
        // Already the one it's to show, but not where the pages are (they were scrolled from under it, or are on
        // their way): scrolled there directly, as setting it again moves nothing. Not by letting go of it and
        // setting it again: under a scroll on its way, that has the two take turns at the pages, for good.
        if reels[city] == page, let swiped = reelProgress[city], Int(swiped.rounded()) != Int(pageIndex(of: page, in: city)) {
            pageJumps[city, default: 0] += 1
            return
        }
        let before = reelProgress[city]
        withAnimation(.smooth(duration: 0.4)) { reel(in: city).wrappedValue = page }
        // Pages put in place by hand as they were made (see their `onAppear`) leave their position thinking
        // they're on the first page: told the picker, they don't move, and the map under the finger is still
        // the favorite's. Not moved off by now, they're scrolled there directly.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard reels[city] == page, let now = reelProgress[city], now == before,
                  Int(now.rounded()) != Int(pageIndex(of: page, in: city)) else { return }
            pageJumps[city, default: 0] += 1
        }
    }

    /// A favorite, over the whole screen: its route and buses, and over the bottom, what and when, with
    /// what to do with it along the right.
    private func reel(_ favorite: Selection, browsed: Bool = false) -> some View {
        let id = browsed ? "\(favorite.city.rawValue) \(Self.pickerPage)" : favorite.id
        // Changing it (the pencil), this same map turns into the stop picker, just where it is: the city's
        // lines blend in over the route, and the map is the fingers' own.
        let changing = editing?.id == id
        return HomeMap(city: favorite.city, open: favorite, feed: feed, expanded: changing, picking: changing, opened: changing,
                       topInset: routeTop(favorite.city), bottomInset: (changing ? 0 : Self.captionRoom) + insets.bottom,
                       leadingInset: routeLeading(favorite.city), gesture: mapGesture?.page == id ? mapGesture?.gesture : nil,
                       editing: changing ? favorite : nil, kindsTop: changing && !citiesOpen ? Self.kindsTop(insets) : nil) { edited(favorite, to: $0) }
            .overlay {
                if !changing {
                    MapTouches(onGesture: { gesture in mapGesture = gesture.map { (id, $0) } },
                               onHold: browsed ? nil : { hold($0, favorite) },
                               // Not with the favorites zoomed out over it: a hold there is on one of theirs.
                               ignores: { reordering != nil || isOverMap($0, in: favorite.city) })
                }
            }
            .overlay(alignment: .bottom) {
                if !changing { caption(favorite, browsed: browsed).transition(.opacity) }
            }
            .overlay(alignment: .trailing) {
                if changing {
                    railButton("list.bullet", label: "Lines by number") {
                        Journey.shared.tap("picker.toggle", "list")
                        searchingLines = true
                    }
                    .padding(.trailing, 8)
                    .padding(.bottom, 80)
                    .transition(.opacity)
                }
            }
            .modifier(JourneyScreenWhile(shows: changing, name: "picker.map", detail: "edit"))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(favorite.lineLabel) to \(favorite.destination)")
    }

    /// The city's stop picker, after its favorites (or alone, before there are any): a stop picked there
    /// joins them, and opens.
    private func pickerReel(_ city: City, first: Bool) -> some View {
        // The map is the fingers' own here, one finger moving it as on any map: the pages stand still under
        // it (see `onPicker`), the column down the side the way to the others.
        return HomeMap(city: city, expanded: true, picking: true, opened: true, topInset: insets.top + 120, bottomInset: insets.bottom,
                       kindsTop: citiesOpen ? nil : Self.kindsTop(insets),
                       onScreen: page == city.rawValue && reel(in: city).wrappedValue == Self.pickerPage,
                       searches: searches[city] ?? 0, onPick: picked)
            .id(pickerRounds[city] ?? 0)
            .overlay(alignment: .top) {
                if first, !welcomeGone.contains(city) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Where do you wait?").font(.headline)
                        Text("Tap a line, then your stop, and watch the \(city.vehicles) not come, live. Add the ones you wait at to your favorites: they line up down the side, and on your widgets.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    // Clear of the kinds of lines down the right.
                    .padding(.leading, 12)
                    .padding(.trailing, 60)
                    .padding(.top, insets.top + 120)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            // Any touch on the map, a tap, pan or pinch, and the welcome has said its piece.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
                guard first, !welcomeGone.contains(city) else { return }
                _ = withAnimation(.easeOut(duration: 0.3)) { welcomeGone.insert(city) }
            })
            .overlay(alignment: .trailing) {
                VStack(spacing: 14) {
                    railButton("list.bullet", label: "Lines by number") {
                        Journey.shared.tap("picker.toggle", "list")
                        searchingLines = true
                    }
                }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { pickerRails[city] = $0 }
                .padding(.trailing, 8)
                .padding(.bottom, 80)
            }
    }

    /// A favorite's caption, as a post's: the pill (which puts it up on the island), where it goes and
    /// the next ones after, and a comment on the wait. Along the right, sharing it. Below, the bar
    /// counting down to its next update.
    private func caption(_ favorite: Selection, browsed: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 0) {
                        openFavoriteCard(favorite)
                            .offset(y: favorite.id == selection.id ? pillNudge : 0)
                            .task { if favorite.id == selection.id { await nudgePill() } }
                        if browsed {
                            // Only open for now: a + by its pill keeps it (the first time, a tip over it says so).
                            sideCircle {
                                Image(systemName: "plus").font(.system(size: 20, weight: .semibold))
                            } action: {
                                FavoritesTip().invalidate(reason: .actionPerformed)
                                addFavorite(favorite)
                            }
                            .popoverTip(FavoritesTip(), arrowEdge: .bottom)
                            .padding(.leading, 8)
                            .accessibilityLabel("Add to favorites")
                            .transition(.scale.combined(with: .opacity))
                        }
                        Spacer(minLength: 0)
                    }
                    details(favorite)
                    if browsed { alsoChips(favorite) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 6) {
                    if browsed {
                        // Only open for now: back to the map for another.
                        railButton("magnifyingglass", label: "Find another stop") { stopBrowsing(in: favorite.city) }
                    } else {
                        railButton("pencil", label: "Change this favorite") { startEditing(favorite) }
                    }
                    railButton("paperplane", label: "Share this stop") {
                        Journey.shared.tap("share.open", Journey.from("map"))
                        sharingFrom = "map"
                        sharing = favorite
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.bottom, Self.logoRoom + insets.bottom)
            .overlay(alignment: .bottom) {
                RefreshBar(refresh: feed.loaded?.id == favorite.id ? feed.refresh : nil)
                    .opacity(0.8)
            }
        }
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.4), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -50)
                .allowsHitTesting(false)
        }
    }

    /// Where it goes and the next ones after the pill's, and a comment on the one that comes next.
    private func details(_ favorite: Selection) -> some View {
        TimelineView(.everyMinute) { context in
            let loaded = times(for: favorite)
            let upcoming = (loaded ?? []).filter { $0.time > context.date.addingTimeInterval(-30) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("To \(favorite.destination)").font(.subheadline.weight(.semibold))
                    if upcoming.count > 1 {
                        Text("then").font(.subheadline)
                        WaitsLabel(departures: Array(upcoming.dropFirst()), date: context.date, count: 2, selection: favorite,
                                   badgeFont: .system(size: 10, weight: .heavy, design: .rounded))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
                .lineLimit(1)
                if loaded != nil {
                    // About the line that actually comes next. The punchline matters: it may take a second line.
                    Text(upcoming.first.map { Quip.forWait(until: $0.time, from: context.date, line: $0.line ?? favorite.lineLabel) }
                         ?? Quip.noPrediction(line: favorite.lineLabel))
                        .font(.footnote)
                        .italic()
                        .lineLimit(2)
                        .opacity(0.85)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
        }
    }

    /// Under a stop open for now, the other lines at its stop going its way: each on (counted with it, on the
    /// favorite once kept) or off, a tap each.
    @ViewBuilder private func alsoChips(_ stop: Selection) -> some View {
        let offered = browsingOffered[stop.city] ?? []
        if !offered.isEmpty {
            HStack(spacing: 6) {
                Text("Also fine with").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                ForEach(offered, id: \.lineID) { other in
                    let on = stop.also.contains { $0.lineID == other.lineID }
                    let color = LineBadge.color(of: other.lineID, in: stop.city)
                    Button {
                        Journey.shared.tap("picker.also", on ? "remove" : "add")
                        guard var open = browsing[stop.city] else { return }
                        if on { open.also.removeAll { $0.lineID == other.lineID } } else {
                            open.also = offered.filter { o in o.lineID == other.lineID || open.also.contains { $0.lineID == o.lineID } }
                        }
                        withAnimation(.snappy(duration: 0.2)) { browsing[stop.city] = open }
                        select(open)
                    } label: {
                        // A toggle you can't miss: "+ K" outlined while it's not counted, "✓ K" in the line's color once it is.
                        let fill = Color(hex: color?.hex) ?? LineBadge.red
                        HStack(spacing: 4) {
                            Image(systemName: on ? "checkmark" : "plus")
                                .font(.system(size: 13, weight: .heavy))
                            Text(LineBadge.short(other.lineID, in: stop.city))
                                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                        }
                        .foregroundStyle(on ? (color?.darkText == true ? Color.black : Color.white) : Color.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(Capsule().fill(on ? fill : Color.white.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.8), lineWidth: 1.5))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(other.lineID), \(on ? "counted" : "not counted")")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .background(Capsule().fill(.black.opacity(0.55)))
            .environment(\.colorScheme, .dark)
        }
    }

    /// A button along the right of a page, as on a reel: an icon on the map, no button around it.
    private func railButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .frame(width: 48, height: 48)
                // A soft shade behind it, for a light map.
                .background(Circle().fill(.black.opacity(0.22)).blur(radius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Moving favorites about

    /// A city's favorites zoomed out, in order, the one held following the finger.
    struct Reordering {
        let city: City
        var order: [String]
        var held: String?
        /// Where the finger is, in the window.
        var at: CGPoint = .zero
        /// Held on its page: where the finger came down, and the favorite's place among them then. The
        /// zoomed-out favorites are moved so its own place is under the finger, until it's let go.
        var anchor: (point: CGPoint, index: Int)?
    }

    /// A map held, and moved, and let go of: zoomed out to the city's favorites, to move it among them.
    private func hold(_ event: MapTouches.Hold, _ favorite: Selection) {
        switch event {
        case .began(let at):
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Journey.shared.tap("favorite.hold")
            withAnimation(.smooth(duration: 0.35)) {
                let order = favorites.filter { $0.city == favorite.city }.map(\.id)
                reordering = Reordering(city: favorite.city, order: order, held: favorite.id, at: at,
                                        anchor: (at, order.firstIndex(of: favorite.id) ?? 0))
            }
        case .moved(let at): drag(to: at)
        case .ended: drop()
        }
    }

    /// The held favorite under the finger: it takes the place of the one it's over, the others making way.
    private func drag(to at: CGPoint) {
        guard var moving = reordering, let held = moving.held else { return }
        moving.at = at
        // Moving off where it was held: the others glide back to the middle, every one in reach.
        if let anchor = moving.anchor, hypot(at.x - anchor.point.x, at.y - anchor.point.y) > 30 {
            moving.anchor = nil
            withAnimation(.smooth(duration: 0.4)) { reordering = moving }
            return
        }
        // Its place: the one nearest the finger, wherever that is, but not while it's over the bin.
        let layout = gridLayout(count: moving.order.count, screen: gridScreen)
        if gridScreen != .zero, !binFrame.contains(at), let from = moving.order.firstIndex(of: held),
           case let to = layout.place(at: at), to != from {
            withAnimation(.snappy(duration: 0.25)) {
                moving.order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
                reordering = moving
            }
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            reordering = moving
        }
    }

    /// Let go of: on the bin, deleted; anywhere else, in its new place.
    private func drop() {
        guard var moving = reordering, let held = moving.held else { return }
        moving.held = nil
        // Back in the middle, now nothing's held.
        moving.anchor = nil
        if binFrame.contains(moving.at), let favorite = favorites.first(where: { $0.id == held }) {
            Journey.shared.tap("favorite.delete")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            moving.order.removeAll { $0 == held }
            withAnimation(.smooth(duration: 0.3)) {
                favorites.removeAll { $0.id == held }
                reordering = moving
            }
            Selection.remember(favorite)
            if held == selection.id, let next = moving.order.first.flatMap({ id in favorites.first { $0.id == id } }) { select(next) }
            if moving.order.isEmpty { closeGrid(on: Self.pickerPage) }
            return
        }
        let before = favorites.filter { $0.city == moving.city }.map(\.id)
        if before != moving.order {
            Journey.shared.tap("favorite.reorder")
            ReorderTip().invalidate(reason: .actionPerformed)
            // Only this city's order changes; each city keeps its own list.
            favorites = favorites.filter { $0.city != moving.city } + moving.order.compactMap { id in favorites.first { $0.id == id } }
        }
        withAnimation(.snappy(duration: 0.25)) { reordering = moving }
    }

    /// Back to the reels, on `page` (the open favorite, unless given).
    private func closeGrid(on page: String? = nil) {
        guard let city = reordering?.city else { return }
        reels[city] = page ?? (selection.city == city && isFavorite(selection) ? selection.id : reels[city])
        withAnimation(.smooth(duration: 0.35)) { reordering = nil }
    }

    /// The zoomed-out favorites, as many to a row as fit them all on the screen, and the bin below them
    /// while one is held.
    /// Where the zoomed-out favorites are laid out: how many across, each one's size, and where the grid
    /// starts, `count` of them on a `screen`.
    struct GridLayout {
        let columns: Int
        let width: CGFloat
        let cellHeight: CGFloat
        let gap: CGFloat
        let top: CGFloat
        let count: Int

        /// The middle of the place at `index`.
        func middle(_ index: Int) -> CGPoint {
            CGPoint(x: gap + CGFloat(index % columns) * (width + gap) + width / 2,
                    y: top + CGFloat(index / columns) * (cellHeight + gap) + cellHeight / 2)
        }

        /// The place nearest `point`: from the grid's layout, not where the cards are just now (still sliding,
        /// they'd have the held one swap back and forth). Above the first row, the first; past the last one
        /// (the rest of its row, below it), the last.
        func place(at point: CGPoint) -> Int {
            let column = min(max(Int((point.x - gap / 2) / (width + gap)), 0), columns - 1)
            let row = max(Int(floor((point.y - top + gap / 2) / (cellHeight + gap))), 0)
            return min(row * columns + column, count - 1)
        }
    }

    private func gridLayout(count: Int, screen: CGSize) -> GridLayout {
        let gap: CGFloat = 12
        let top = insets.top + 56, bottom = insets.bottom + 110
        // Two to a row if they fit, else more.
        let columns = (2...4).first { columns in
            let width = (screen.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
            let rows = (count + columns - 1) / columns
            return CGFloat(rows) * (width * screen.height / screen.width + gap) <= screen.height - top - bottom
        } ?? 4
        let width = (screen.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
        let cellHeight = width * screen.height / screen.width
        let rows = (count + columns - 1) / columns
        // In the middle of the room for them.
        let tall = CGFloat(rows) * (cellHeight + gap) - gap
        return GridLayout(columns: columns, width: width, cellHeight: cellHeight, gap: gap,
                          top: max(top, top + (screen.height - top - bottom - tall) / 2), count: count)
    }

    private func grid(_ moving: Reordering) -> some View {
        GeometryReader { geometry in
            let screen = geometry.size
            let shown = moving.order.compactMap { id in favorites.first { $0.id == id } }
            let layout = gridLayout(count: shown.count, screen: screen)
            let gap = layout.gap, columns = layout.columns, width = layout.width
            let scale = width / screen.width
            let gridTop = layout.top
            // Held on its page: its own place under the finger, the others around it in their order.
            let shift: CGSize = moving.anchor.map { anchor in
                let middle = layout.middle(anchor.index)
                return CGSize(width: anchor.point.x - middle.x, height: anchor.point.y - middle.y)
            } ?? .zero
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.94)
                    .onTapGesture { closeGrid() }
                HStack {
                    Text(moving.held == nil ? "Hold one to move it" : "Drop it where it goes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Done") { Journey.shared.tap("favorite.grid.done"); closeGrid() }
                        .font(.headline)
                        .tint(.white)
                }
                .padding(.horizontal, 16)
                .padding(.top, insets.top + 12)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: gap), count: columns), spacing: gap) {
                    ForEach(shown) { favorite in
                        gridCell(favorite, held: moving.held == favorite.id, screen: screen, scale: scale)
                    }
                }
                .padding(.horizontal, gap)
                .padding(.top, gridTop)
                .offset(shift)
                // The one held, under the finger, and the bin to drop it on.
                if let held = moving.held, let favorite = favorites.first(where: { $0.id == held }) {
                    heldCard(favorite, at: moving.at, screen: screen, scale: scale)
                    bin(over: binFrame.contains(moving.at), screen: screen)
                }
            }
        }
        .ignoresSafeArea()
        .onGeometryChange(for: CGSize.self, of: \.size) { gridScreen = $0 }
        .environment(\.colorScheme, .dark)
    }

    /// A favorite zoomed out, to tap open or hold to move.
    private func gridCell(_ favorite: Selection, held: Bool, screen: CGSize, scale: CGFloat) -> some View {
        card(favorite, screen: screen, scale: scale)
            .opacity(held ? 0 : 1)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { cellFrames[favorite.id] = $0 }
            .onTapGesture {
                Journey.shared.tap("stop.open", Journey.from("grid"))
                select(favorite)
                closeGrid(on: favorite.id)
            }
            .gesture(LongPressGesture(minimumDuration: 0.25)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                .onChanged { value in
                    guard case .second(true, let drag?) = value else { return }
                    if reordering?.held == nil {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.snappy(duration: 0.2)) {
                            reordering?.held = favorite.id
                            reordering?.at = drag.location
                        }
                    }
                    self.drag(to: drag.location)
                }
                .onEnded { _ in drop() })
    }

    /// The favorite being moved, a little bigger than the rest, shrinking over the bin.
    private func heldCard(_ favorite: Selection, at: CGPoint, screen: CGSize, scale: CGFloat) -> some View {
        let over = binFrame.contains(at)
        return card(favorite, screen: screen, scale: scale)
            .scaleEffect(over ? 0.7 : 1.08)
            .opacity(over ? 0.6 : 1)
            .shadow(color: .black.opacity(0.6), radius: 16, y: 6)
            .position(at)
            .allowsHitTesting(false)
            .animation(.snappy(duration: 0.2), value: over)
    }

    /// Where a favorite let go of is deleted.
    private func bin(over: Bool, screen: CGSize) -> some View {
        Image(systemName: "trash")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: over ? 72 : 60, height: over ? 72 : 60)
            .background(over ? Color.red : Color.white.opacity(0.18), in: Circle())
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global).insetBy(dx: -16, dy: -16) }) { binFrame = $0 }
            .onDisappear { binFrame = .null }
            .position(x: screen.width / 2, y: screen.height - insets.bottom - 56)
            .accessibilityLabel("Delete")
            .animation(.snappy(duration: 0.2), value: over)
            .transition(.scale.combined(with: .opacity))
    }

    /// A favorite's page, zoomed out: its map as it shows on the screen, `scale` as big, and its pill.
    private func card(_ favorite: Selection, screen: CGSize, scale: CGFloat) -> some View {
        // A picture of its map, drawn ahead of time with the widgets' (see WidgetMapPainter): a live map each
        // would load at once as the grid zooms out, and make it stutter.
        PagePicture(favorite: favorite, dark: colorScheme == .dark) {
            HomeMap(city: favorite.city, open: favorite, topInset: insets.top + 120, bottomInset: insets.bottom + 60)
                .frame(width: screen.width, height: screen.height)
                .scaleEffect(scale, anchor: .topLeading)
                .environment(\.colorScheme, colorScheme)
        }
            .frame(width: screen.width * scale, height: screen.height * scale, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(false)
            // Along the top: Apple's mark and its legal link are on the picture's bottom, and stay in sight.
            .overlay(alignment: .topLeading) {
                HStack(spacing: 5) {
                    LineBadges(parts: favorite.badgeParts, font: .system(.caption2, design: .rounded).weight(.heavy), round: favorite.roundBadge)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(favorite.stopName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(favorite.id == selection.id ? 0.7 : 0.15), lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(favorite.lineLabel) at \(favorite.stopName)")
    }

    // MARK: - The open stop

    /// The favorite's pill: line, stop and the next departure, as the Dynamic Island would show it. Tapping
    /// it puts it up there (or on the Lock Screen, without an island), or takes it off again.
    private func openFavoriteCard(_ open: Selection) -> some View {
        let (departures, dimmed) = shownDepartures(for: open)
        let canWatch = BusActivities.shared.isAvailable
        let watching = BusActivities.shared.isWatching(open)
        return Button {
            Journey.shared.tap("pill", watching ? "unwatch" : "watch")
            BusActivities.shared.toggle(open, departures: departures,
                                        fetchedAt: open.id == selection.id ? feed.refresh?.fetchedAt ?? .now : .now)
        } label: {
            TimelineView(.everyMinute) { context in
                let next = departures.first { $0.time > context.date.addingTimeInterval(-30) }
                let showsTime = open.id != selection.id || feed.error == nil
                // Up on the island, it leaves its outline here, still saying what's up there.
                IslandPill(badges: open.badgeParts.showing(express: showsTime ? next?.express : nil), round: open.roundBadge, next: showsTime ? next : nil, middle: open.stopName, dimmed: dimmed, lifted: watching)
                    .frame(height: 36)
                    // A little of the map through it, as through what else lies over the map.
                    .opacity(0.88)
            }
        }
        .buttonStyle(.plain)
        // Without Live Activities (turned off in Settings) there's nowhere for it to go.
        .disabled(!canWatch)
        .modifier(StalkTipAnchor(shows: open.id == selection.id))
        .accessibilityLabel("\(open.lineLabel) at \(open.stopName)")
        .accessibilityHint(!canWatch ? ""
                           : watching ? "Stops watching it from \(Island.frame != nil ? "the Dynamic Island" : "the Lock Screen")"
                           : "Watches it from \(Island.frame != nil ? "the Dynamic Island" : "the Lock Screen")")
    }

    /// Hops the pill up toward the island and back, once ever, a moment after it first shows: a hint
    /// that it goes up there. The tip by it says so in words.
    private func nudgePill() async {
        guard !pillNudged, !reduceMotion, BusActivities.shared.isAvailable, Island.frame != nil else { return }
        try? await Task.sleep(for: .seconds(1.2))
        guard !Task.isCancelled else { return }
        pillNudged = true
        for _ in 0..<2 {
            withAnimation(.spring(duration: 0.25, bounce: 0.2)) { pillNudge = -7 }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.spring(duration: 0.45, bounce: 0.55)) { pillNudge = 0 }
            try? await Task.sleep(for: .milliseconds(450))
        }
    }

    /// The departures shown for `open`: the open stop's live feed (dimmed while it still holds the
    /// previous stop's), or for any other, what the favorites feed has.
    private func shownDepartures(for open: Selection) -> (departures: [Departure], dimmed: Bool) {
        if open.id == selection.id { return (departures, isStale) }
        return (favoritesFeed.departures[open.id] ?? [], false)
    }

    /// The departures known for `favorite`, or none yet.
    private func times(for favorite: Selection) -> [Departure]? {
        if favorite.id == selection.id, loaded?.id == favorite.id { return departures }
        return favoritesFeed.departures[favorite.id]
    }

    // MARK: - Opening stops

    /// A stop picked, on the map or from the lines by number: it opens on the top page, for now, to be
    /// added to the favorites or not. One that's a favorite already just opens.
    private func picked(_ picked: Selection) {
        Journey.shared.tap("stop.open", Journey.from("picker"))
        searchingLines = false
        if isFavorite(picked) { return show(picked) }
        // Looked at: offered again on the picker ("Looked at before") until it's kept.
        Selection.remember(picked)
        browsingOffered[picked.city] = []
        withAnimation(.smooth(duration: 0.35)) { browsing[picked.city] = picked }
        select(picked)
        withAnimation(.smooth(duration: 0.4)) { page = picked.city.rawValue }
        go(to: Self.pickerPage, in: picked.city)
    }

    /// The stop open on the top page, kept: it joins the favorites (at the end) and opens there, the top
    /// page going back to the map for the next.
    private func addFavorite(_ stop: Selection, from place: String = "pill") {
        Journey.shared.tap("favorite.added", Journey.from(place))
        if !isFavorite(stop) { favorites.append(stop) }
        show(stop)
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            browsing[stop.city] = nil
            pickerRounds[stop.city, default: 0] += 1
        }
    }

    /// Back to the map on the top page, for another stop.
    private func stopBrowsing(in city: City) {
        Journey.shared.tap("picker.again")
        pickerRounds[city, default: 0] += 1
        withAnimation(.smooth(duration: 0.35)) { browsing[city] = nil }
    }

    /// Opens `stop`: its city's page, and its own in it, if it's a favorite.
    private func show(_ stop: Selection) {
        select(stop)
        withAnimation(.smooth(duration: 0.4)) {
            page = stop.city.rawValue
            if isFavorite(stop) { reels[stop.city] = stop.id }
        }
    }

    /// Back from the map of cities to the open one's page.
    private func backFromCities() {
        withAnimation(.smooth(duration: 0.4)) { page = selection.city.rawValue }
    }

    /// Whether `stop`'s times are followed live: a favorite, or the stop open for now in its city.
    /// Asks for a rating once a favorite's departures are showing, if RatingPrompt says it's time, and nothing
    /// else is going on: no sheet, no reordering, no walkthrough. A moment's wait, so it isn't in the way of
    /// the times themselves, and only if the same favorite is still there.
    private func askForRating() async {
        guard RatingPrompt.isDue, let shown = loaded, shown.id == selection.id, !departures.isEmpty,
              favorites.contains(where: { $0.id == shown.id }) else { return }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, scenePhase == .active, loaded?.id == shown.id, selection.id == shown.id,
              sharing == nil, editing == nil, editingTrip == nil, incoming == nil, reordering == nil,
              !searchingLines, !showingGuide, !citiesOpen else { return }
        RatingPrompt.asked()
        Journey.shared.tap("rating.asked")
        requestReview()
    }

    private func followsLive(_ stop: Selection) -> Bool {
        isFavorite(stop) || browsing[stop.city]?.id == stop.id
    }

    private func isFavorite(_ stop: Selection) -> Bool {
        favorites.contains { $0.id == stop.id }
    }

    /// On a fresh install, start with the default stop of whichever supported city the proxy
    /// thinks we're in (a rough IP-based guess: no location permission, nothing stored).
    /// Also notes where the device is (`here`), for the city button's "You're in".
    private func startInNearestCity() async {
        let guess = await askWhere()
        guard !Selection.hasSavedChoice else { return }
        let start = (guess ?? .sf).defaultSelection
        Selection.current = start
        if start.id != selection.id { selection = start }
    }

    /// The supported city the proxy's IP guess is near (within `WidgetPlace.awayKm`), kept in `here`. The city
    /// already showing then counts as answered: arriving there isn't news.
    @discardableResult private func askWhere() async -> City? {
        hereAsked = .now
        #if DEBUG
        // `-here seattle`: as if the IP guess put the device there, for the "You're in" prompt.
        if let faked = UserDefaults.standard.string(forKey: "here").flatMap(City.init(rawValue:)) {
            here = faked
            return faked
        }
        #endif
        guard let whereabouts = await TransitService.whereabouts(client: .app) else { return nil }
        let near = whereabouts.km?[whereabouts.city.rawValue].map { $0 <= WidgetPlace.awayKm } ?? true
        here = near ? whereabouts.city : nil
        if let here, here == cityShown { travelAnswered = here.rawValue }
        return whereabouts.city
    }

    /// Opens the line a widget row showed, over whatever was on screen.
    /// `on`: where it was tapped, "home", "lock", "activity" or "island" (see `URL.tapped(on:)`).
    private func openFromWidget(_ tapped: Selection, on place: String?) {
        Journey.shared.tap("widget.open", place)
        Journey.shared.tap("stop.open", Journey.from(place.map { "widget \($0)" } ?? "widget"))
        searchingLines = false
        sharing = nil
        reordering = nil
        show(tapped)
    }

    private func appeared() {
        Journey.shared.setCity(selection.city.rawValue)
        // Started fresh after hours away (iOS lets go of an app left that long): the picker too.
        if AwayFromApp.wasLong { backToPicker() }
    }

    /// Into the background, or back.
    private func phaseChanged() {
        if scenePhase == .background { AwayFromApp.leave() }
        guard scenePhase == .active else { return }
        if AwayFromApp.wasLong { backToPicker() }
        takeWidgetTap()
        if !favorites.isEmpty { RatingPrompt.noteDay() }
        // Back after a while: maybe somewhere else now.
        if hereAsked.map({ Date.now.timeIntervalSince($0) > 20 * 60 }) ?? false { Task { await askWhere() } }
        // Live Activities can't end themselves once their bus is gone.
        BusActivities.shared.endFinished()
    }

    /// Back after hours away: the trip that stop was for is likely over, so each city opens on its stop
    /// picker, for wherever the next one starts, rather than on the stop last open. Not while that stop's
    /// on the Lock Screen (still being waited at), and a widget's tap still opens its stop over this.
    private func backToPicker() {
        guard UserDefaults.standard.string(forKey: "screen") == nil, !BusActivities.shared.isWatching(selection) else { return }
        Journey.shared.tap("app.back", "picker")
        browsing = [:]
        // Every kind of line shown again, in the cities whose pickers aren't up to hear it too (see `HomeMap`).
        for city in City.allCases { LineKind.save([], in: city) }
        for city in shownCities where city != selection.city { reels[city] = Self.pickerPage }
        go(to: Self.pickerPage, in: selection.city)
        // The picker, to where the phone is now, if allowed.
        NotificationCenter.default.post(name: AwayFromApp.backNotification, object: nil)
    }

    private func takeWidgetTap() {
        if let link = WidgetTap.take(), let tapped = Selection(openURL: link) { openFromWidget(tapped, on: link.tappedOn) }
    }

    /// Makes `picked` the line and stop open in the app.
    private func select(_ picked: Selection) {
        guard picked.id != selection.id else { return }
        Selection.current = picked
        Journey.shared.setCity(picked.city.rawValue)
        selection = picked
    }

    /// The stop switching to `city` opens: the one you last had open there if it's a favorite,
    /// else your first favorite there, else the city's default stop.
    private func opening(_ city: City) -> Selection {
        let cityFavorites = favorites.filter { $0.city == city }
        let last = Selection.lastOpened(in: city)
        return cityFavorites.first { $0.id == last?.id } ?? cityFavorites.first ?? city.defaultSelection
    }

    /// The cities with a page: the chosen ones, and the open one should it not be (a widget's tap,
    /// before the welcome map's Done).
    private var shownCities: [City] { City.allCases.filter { cities.contains($0) || $0 == selection.city } }

    /// Saves which cities to show; when the open one is left out, the first one left opens.
    private func setCities(_ chosen: [City]) {
        City.chosen = chosen
        cities = City.chosen
        // The widgets show only the cities picked.
        WidgetCenter.shared.reloadAllTimelines()
        if !cities.contains(selection.city), let first = cities.first { switchCity(to: first, from: "cities") }
    }

    /// `from`: how, for Journey: "swipe", "dots", or "cities" (the open one left out on the map of them).
    private func switchCity(to city: City, from: String) {
        guard city != selection.city else { return }
        Journey.shared.tap("city.switch", "\(city.rawValue), \(Journey.from(from))")
        Selection.setLastOpened(selection)
        let shown = reels[city].flatMap { id in favorites.first { $0.id == id } }
        select(shown ?? opening(city))
    }
}


/// Where the phone is, for the stop picker to open there: only if the user lets it (the last page of the
/// walkthrough offers it), only while the app is open, and never sent anywhere.
@MainActor @Observable
final class LocationAccess: NSObject, CLLocationManagerDelegate {
    static let shared = LocationAccess()

    private(set) var status: CLAuthorizationStatus
    private(set) var last: CLLocation?
    private let manager = CLLocationManager()
    private var asked: [CheckedContinuation<Void, Never>] = []
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        // A corner's worth: the picker's circle gathers the stops within a short walk anyway.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var undecided: Bool { status == .notDetermined }

    /// Whether the walkthrough's location page has been seen: it's shown once to those who updated from
    /// before it was there.
    static var offered: Bool {
        get { UserDefaults.standard.bool(forKey: "locationOffered") }
        set { UserDefaults.standard.set(newValue, forKey: "locationOffered") }
    }

    /// iOS's question, answered (or not asked, already answered once).
    func request() async {
        guard undecided else { return }
        await withCheckedContinuation { continuation in
            asked.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    /// The last place known, if it's no more than a quarter of an hour old.
    private var recent: CLLocation? {
        [last, manager.location].compactMap { $0 }.max { $0.timestamp < $1.timestamp }
            .flatMap { $0.timestamp.timeIntervalSinceNow > -15 * 60 ? $0 : nil }
    }

    /// Where the phone is now, or a minute ago. Slow to say, or unable to (down in a station), where it was a few
    /// minutes ago; nil if not allowed or not to be had.
    func here() async -> CLLocation? {
        guard allowed else { return nil }
        if let last, last.timestamp.timeIntervalSinceNow > -60 { return last }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            guard waiting.count == 1 else { return }
            manager.requestLocation()
            Task {
                try? await Task.sleep(for: .seconds(2))
                if let recent { finish(recent) }
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.status = status
            guard status != .notDetermined else { return }
            asked.forEach { $0.resume() }
            asked = []
            if !allowed { finish(nil) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            if let location { last = location }
            finish(location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(recent) }
    }

    private func finish(_ location: CLLocation?) {
        waiting.forEach { $0.resume(returning: location) }
        waiting = []
    }
}

/// When the app was last left, kept across launches: back after `long`, it opens on the stop picker.
enum AwayFromApp {
    static let long: TimeInterval = 2 * 3600
    /// Posted when the app's back after `long`, for the picker to start where the phone is again.
    static let backNotification = Notification.Name("AwayFromApp.back")
    private static let key = "leftAppAt"

    static func leave() { UserDefaults.standard.set(Date.now, forKey: key) }

    /// Whether the app was left at least `long` ago; asking forgets it, so it's said once a return.
    static var wasLong: Bool {
        guard let left = UserDefaults.standard.object(forKey: key) as? Date else { return false }
        UserDefaults.standard.removeObject(forKey: key)
        return Date.now.timeIntervalSince(left) >= long
    }
}

/// Editorial commentary on the wait, shown in small text under predictions in the app
/// (never on widgets).
/// When to ask for a rating: on the fifth day the app has been opened with a favorite kept, once per version
/// (iOS itself shows it at most three times a year, and not at all to those who turned it off). Never in a
/// screenshot run.
enum RatingPrompt {
    static let daysBeforeAsking = 5
    private static let defaults = UserDefaults.standard

    static var isDue: Bool {
        #if DEBUG
        // `-askRating YES`: due now, for trying it out.
        if defaults.bool(forKey: "askRating") { return true }
        #endif
        if defaults.string(forKey: "screen") != nil { return false }
        return defaults.integer(forKey: "ratingDays") >= daysBeforeAsking
            && defaults.string(forKey: "ratingAskedVersion") != version
    }

    /// Today counts as a day of use, once.
    static func noteDay() {
        let today = Date.now.formatted(.iso8601.year().month().day())
        guard defaults.string(forKey: "ratingLastDay") != today else { return }
        defaults.set(today, forKey: "ratingLastDay")
        defaults.set(defaults.integer(forKey: "ratingDays") + 1, forKey: "ratingDays")
    }

    static func asked() {
        defaults.set(version, forKey: "ratingAskedVersion")
    }

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}

enum Quip {
    static func forWait(until time: Date, from now: Date = .now, line: String) -> String {
        switch Int(time.timeIntervalSince(now) / 60) {
        case ..<4: "Holy shit, the \(line) is real."
        case ..<9: "Stay put, lazy bastard."
        case ..<16: "Make coffee. Reconsider your life."
        default: "Walking is starting to look attractive."
        }
    }

    static func noPrediction(line: String) -> String {
        "Schrödinger's \(line): both coming and not coming."
    }
}

struct QuipText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .italic()
            .foregroundStyle(.secondary)
    }
}

/// A page's map's touches, watched without taking them: one finger's go on to the pages (and taps to
/// the map, for the picker). Two fingers move the map instead, through `onGesture`, the pages holding
/// still meanwhile; and a finger held still, `onHold`, then as it moves and lets go.
///
/// The gestures watch the whole window, not the map: UIKit hands a touch to the view it lands on, and
/// SwiftUI doesn't land a second finger where the first one went.
struct MapTouches: UIViewRepresentable {
    let onGesture: (MapGesture?) -> Void
    var onHold: ((Hold) -> Void)? = nil
    /// A tap that's only a tap, where it landed in the window. SwiftUI's buttons over the map aren't
    /// views of their own, so a tap on one comes here too.
    /// Where in the window a finger held or tapped isn't the map's (what lies over it has its own).
    var ignores: (CGPoint) -> Bool = { _ in false }
    var onTap: ((CGPoint) -> Void)? = nil

    /// A finger held on the map, where it is in the window.
    enum Hold {
        case began(CGPoint), moved(CGPoint), ended
    }

    func makeUIView(context: Context) -> Watcher { Watcher() }

    func updateUIView(_ view: Watcher, context: Context) {
        view.onGesture = onGesture
        view.onHold = onHold
        view.onTap = onTap
        view.ignores = ignores
    }

    final class Watcher: UIView, UIGestureRecognizerDelegate {
        var onGesture: ((MapGesture?) -> Void)?
        var onHold: ((Hold) -> Void)?
        var onTap: ((CGPoint) -> Void)?
        var ignores: (CGPoint) -> Bool = { _ in false }
        private let tap = UITapGestureRecognizer()
        private let pinch = UIPinchGestureRecognizer()
        private let pan = UIPanGestureRecognizer()
        private let hold = UILongPressGestureRecognizer()
        /// The pages around the map, and where they were as the fingers came down: held there while
        /// two fingers move the map or one holds it, as the first may have started scrolling them.
        private var stilled: [(view: UIScrollView, offset: CGPoint)] = []
        private var start: CGPoint?

        override init(frame: CGRect) {
            super.init(frame: frame)
            for recognizer in [pinch, pan, hold, tap] as [UIGestureRecognizer] {
                recognizer.delegate = self
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesEnded = false
            }
            pinch.addTarget(self, action: #selector(moved))
            pan.addTarget(self, action: #selector(moved))
            pan.minimumNumberOfTouches = 2
            hold.addTarget(self, action: #selector(held(_:)))
            tap.addTarget(self, action: #selector(tapped))
            hold.minimumPressDuration = 0.4
            // Held, a tap on what's under the finger (the pill, say) isn't one.
            hold.cancelsTouchesInView = true
        }

        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            for recognizer in [pinch, pan, hold, tap] as [UIGestureRecognizer] {
                recognizer.view?.removeGestureRecognizer(recognizer)
                window?.addGestureRecognizer(recognizer)
            }
        }

        /// Takes no touches itself: they go to the map and the pages.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

        /// Only touches on this map, on the page that's showing.
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard window != nil, bounds.contains(touch.location(in: self)) else { return false }
            if gesture === hold, onHold == nil { return false }
            if gesture === hold || gesture === tap, ignores(touch.location(in: nil)) { return false }
            if gesture === tap, onTap == nil { return false }
            // The first finger down: where everything is, before it scrolls anything.
            if gesture === pinch, pinch.numberOfTouches == 0 {
                stilled = []
                var view = superview
                while let current = view {
                    if let scrollView = current as? UIScrollView { stilled.append((scrollView, scrollView.contentOffset)) }
                    view = current.superview
                }
            }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        /// Turning a scroll view's pan off and on again stops whatever it had started.
        private func still() {
            for (view, offset) in stilled {
                view.panGestureRecognizer.isEnabled = false
                view.setContentOffset(offset, animated: false)
            }
        }

        private func release() {
            stilled.forEach { $0.view.panGestureRecognizer.isEnabled = true }
            stilled = []
        }

        @objc private func moved(_ gesture: UIGestureRecognizer) {
            switch gesture.state {
            case .began:
                still()
                if start == nil { start = gesture.location(in: self) }
                report()
            case .changed:
                report()
            default:
                // Both end; the gesture is over once neither is going.
                guard ![pinch, pan].contains(where: { $0.state == .began || $0.state == .changed }) else { return }
                if hold.state != .began, hold.state != .changed { release() }
                start = nil
                onGesture?(nil)
            }
        }

        @objc private func tapped() { onTap?(tap.location(in: nil)) }

        @objc private func held(_ hold: UILongPressGestureRecognizer) {
            let at = hold.location(in: nil)
            switch hold.state {
            case .began:
                still()
                onHold?(.began(at))
            case .changed:
                onHold?(.moved(at))
            default:
                release()
                onHold?(.ended)
            }
        }

        private func report() {
            guard let start else { return }
            let going = pan.state == .began || pan.state == .changed
            onGesture?(MapGesture(scale: pinch.state == .began || pinch.state == .changed ? pinch.scale : 1,
                                  translation: going ? pan.translation(in: self) : .zero, start: start))
        }

        deinit {
            for recognizer in [pinch, pan, hold, tap] as [UIGestureRecognizer] { recognizer.view?.removeGestureRecognizer(recognizer) }
        }
    }
}

/// Held, a favorite down the side is picked up to move. From iOS 18 by UIKit's own long press, as SwiftUI's
/// there stops the column from scrolling at all; a finger that moves first scrolls it instead, and once one's
/// held the column stands still (`scrollDisabled`).
private struct ColumnHold: ViewModifier {
    let onHold: (MapTouches.Hold) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(Recognizer(onHold: onHold))
        } else {
            content.gesture(LongPressGesture(minimumDuration: 0.4)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(ContentView.columnSpace)))
                .onChanged { value in
                    guard case .second(true, let drag) = value else { return }
                    onHold(.began(drag?.location ?? .zero))
                    if let drag { onHold(.moved(drag.location)) }
                }
                .onEnded { _ in onHold(.ended) })
        }
    }

    @available(iOS 18.0, *)
    struct Recognizer: UIGestureRecognizerRepresentable {
        let onHold: (MapTouches.Hold) -> Void

        func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
            let hold = UILongPressGestureRecognizer()
            hold.minimumPressDuration = 0.4
            hold.delegate = context.coordinator
            return hold
        }

        func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

        func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
            let at = context.converter.location(in: .named(ContentView.columnSpace))
            switch hold.state {
            case .began: onHold(.began(at))
            case .changed: onHold(.moved(at))
            case .ended, .cancelled, .failed: onHold(.ended)
            default: break
            }
        }

        final class Coordinator: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        }
    }
}

/// A favorite's page as a picture (WidgetMapShape.page), read once and kept; until there is one, `fallback`.
private struct PagePicture<Fallback: View>: View {
    let favorite: Selection
    let dark: Bool
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        if let image = Self.image(favorite, dark: dark) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            fallback()
        }
    }

    private static func image(_ favorite: Selection, dark: Bool) -> UIImage? {
        let key = favorite.id + (dark ? "-dark" : "")
        if let kept = pagePictures[key] { return kept }
        guard let url = WidgetMaps.imageURL(favorite, .page, dark: dark),
              let image = UIImage(contentsOfFile: url.path(percentEncoded: false)) else { return nil }
        pagePictures[key] = image
        return image
    }
}

/// The pictures PagePicture has read, by favorite and appearance.
@MainActor private var pagePictures: [String: UIImage] = [:]

/// The tip about putting favorites in order, pointing at the column of them.
private struct ReorderTipAnchor: ViewModifier {
    let shows: Bool

    func body(content: Content) -> some View {
        // One tip at a time: the pill's first, while it's up.
        if shows, !StalkTip(island: Island.frame != nil).shouldDisplay {
            content.popoverTip(ReorderTip(), arrowEdge: .leading)
        } else {
            content
        }
    }
}

/// The tip about putting the pill up on the island, by the open favorite's pill only.
private struct StalkTipAnchor: ViewModifier {
    let shows: Bool

    func body(content: Content) -> some View {
        if shows {
            content.popoverTip(StalkTip(island: Island.frame != nil), arrowEdge: .bottom)
        } else {
            content
        }
    }
}

/// A favorite on the top bar, as a story: its lines, condensed, and when the next one comes, in a ring of
/// its lines' colors.
private struct FavoriteStory: View {
    let favorite: Selection
    let departures: [Departure]?

    var body: some View {
        let colors = favorite.badgeParts.map { Color(hex: $0.color) ?? LineBadge.red }
        TimelineView(.everyMinute) { context in
            let next = departures?.first { $0.time > context.date.addingTimeInterval(-30) }
            VStack(spacing: 1) {
                LineBadges(parts: favorite.badgeParts.showing(express: next?.express), font: .system(size: 10, weight: .heavy, design: .rounded), round: favorite.roundBadge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: 36)
                Text(next.map { Self.minutes(until: $0.time, from: context.date) } ?? (departures == nil ? "…" : "–"))
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(next?.isLive == true ? .green : .gray)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.7), in: Circle())
            .padding(3)
            .overlay {
                Circle().strokeBorder(AngularGradient(colors: colors + [colors[0]], center: .center), lineWidth: 1.5)
                    .opacity(0.55)
            }
        }
    }

    /// "now", "4m", "1h"…, as short as a circle needs.
    static func minutes(until time: Date, from now: Date) -> String {
        let minutes = Int(time.timeIntervalSince(now) / 60)
        if minutes < 1 { return "now" }
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }
}

/// Reports how far a paging scroll view is scrolled, in pages. Needs iOS 18; before that, nothing.
private struct PageProgress: ViewModifier {
    var axis: Axis = .vertical
    let onChange: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                axis == .vertical
                    ? geometry.containerSize.height > 0 ? geometry.contentOffset.y / geometry.containerSize.height : 0
                    : geometry.containerSize.width > 0 ? geometry.contentOffset.x / geometry.containerSize.width : 0
            } action: { _, new in
                onChange(new)
            }
        } else {
            content
        }
    }
}

private extension View {
    /// The dark glass of what lies over the maps: a little of the map shows through.
    func glass(in shape: some Shape) -> some View {
        background(shape.fill(.black.opacity(0.3)))
            .background(shape.fill(.ultraThinMaterial).opacity(0.75))
    }
}

/// Tells Journey a screen is in front while `shows`, and gone again after.
private struct JourneyScreenWhile: ViewModifier {
    let shows: Bool
    let name: String
    let detail: String

    func body(content: Content) -> some View {
        content.onChange(of: shows) { _, now in
            if now { Journey.shared.show(name, detail: detail) } else { Journey.shared.hide(name) }
        }
    }
}
