import SwiftUI
import WidgetKit

/// First-launch walkthrough for adding the Lock Screen widget, then for watching one stop live on the
/// Dynamic Island. iOS has no way for an app to add a widget itself, so each step shows a drawn iPhone
/// doing exactly what the user's will do, with an animated finger on the spot to touch. The ? on the home
/// screen opens it again.
struct WidgetGuide: View {
    /// Just the last page, asking about location: for those who updated from before it was there.
    var onlyLocation = false
    let onDone: () -> Void

    /// `-guideStep 8` (Debug): opens on that step, for screenshots.
    @State private var page: Int = {
        #if DEBUG
        return UserDefaults.standard.integer(forKey: "guideStep")
        #else
        return 0
        #endif
    }()
    private var steps: [Step] { onlyLocation ? [.location] : Step.allCases }
    @State private var location = LocationAccess.shared
    /// Seen before (opened again from the home screen), it closes with a ✕, on any step; the first
    /// time, on the first launch, it's skipped.
    private let seenBefore = WidgetGuide.hasBeenShown

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if onlyLocation {
                    EmptyView()
                } else if seenBefore {
                    Button { Journey.shared.tap("guide.close", "step \(page + 1)"); onDone() } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                } else {
                    // Past the widget's steps to the last, which asks a question rather than shows how.
                    Button("Skip") {
                        Journey.shared.tap("guide.skip", "step \(page + 1)")
                        if location.undecided { withAnimation(.snappy) { page = steps.count - 1 } } else { onDone() }
                    }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .opacity(page == steps.count - 1 ? 0 : 1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)

            TabView(selection: $page) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    StepPage(step: step, number: index).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 8) {
                ForEach(steps.count > 1 ? Array(steps.indices) : [], id: \.self) { index in
                    Capsule()
                        .fill(index == page ? LineBadge.red : Color.secondary.opacity(0.35))
                        .frame(width: index == page ? 22 : 8, height: 8)
                }
            }
            .animation(.snappy, value: page)
            .padding(.bottom, 20)

            Button {
                if steps[page] == .location, location.undecided {
                    Journey.shared.tap("guide.location", "ask")
                    Task {
                        await location.request()
                        Journey.shared.tap("guide.location", location.allowed ? "allowed" : "declined")
                        onDone()
                    }
                } else if page < steps.count - 1 {
                    Journey.shared.tap("guide.next", "step \(page + 1)")
                    withAnimation(.snappy) { page += 1 }
                } else {
                    Journey.shared.tap("guide.done")
                    onDone()
                }
            } label: {
                Text(steps[page] == .location && location.undecided ? "Use my location" : steps[page].button)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(LineBadge.red)
            .padding(.horizontal, 24)
            .padding(.bottom, steps[page] == .location ? 4 : 16)

            // The location page's other answer: still optional, now or later.
            if steps[page] == .location {
                Group {
                    if location.undecided {
                        Button("Not now") { Journey.shared.tap("guide.location", "not now"); onDone() }
                    } else if !location.allowed {
                        Button("Turn it on in Settings") {
                            Journey.shared.tap("guide.location", "settings")
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    } else {
                        Text("It's on. Turn it off anytime in Settings.").foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(height: 36)
                .padding(.bottom, 8)
            }
        }
        // Seen once, it isn't brought up again after an update; the ? still has it.
        .onChange(of: page, initial: true) { if steps[page] == .location { LocationAccess.offered = true } }
        .background(Color(.systemBackground))
        .preferredColorScheme(.dark)
        .journeyScreen("guide")
        // Swiping between steps, as well as the button.
        .onChange(of: page) { Journey.shared.show("guide", detail: "step \(page + 1)") }
    }
}

// MARK: - Steps

private enum Step: CaseIterable {
    case intro, hold, customize, lockScreen, area, pick, done, pill, island, location

    /// The steps of adding the widget, numbered; the Live Activity's have their own heading.
    var kicker: (text: String, number: Bool)? {
        switch self {
        case .intro, .done: nil
        case .pill, .island: ("LIVE ON THE ISLAND", false)
        case .location: ("OPTIONAL", false)
        default: ("STEP", true)
        }
    }

    var title: String {
        switch self {
        case .intro: "Be let down without unlocking"
        case .hold: "Press and hold the Lock Screen"
        case .customize: "Tap Customize"
        case .lockScreen: "Choose the Lock Screen"
        case .area: "Tap under the clock"
        case .pick: "Pick 37 Shades of Late"
        case .done: "Tap Done. That's it."
        case .pill: "Waiting for one bus? Tap its pill"
        case .island: "Now it waits with you"
        case .location: "Start at the corner you're on"
        }
    }

    var detail: String {
        switch self {
        case .intro: "The best part of this app isn't in the app. Raise your phone, see the minutes, put it back. Setup takes 30 seconds, which is less than you'll wait for anything here."
        case .hold: "Wake your iPhone and let Face ID unlock it, but don't swipe up. Then press anywhere until the screen shrinks. Firmly, like you've been waiting a while."
        case .customize: "Bottom of the screen. It's been there the whole time."
        case .lockScreen: "Lock Screen on the left, Home Screen on the right. Tap the left one."
        case .area: "It may say Add Widgets. Already full? Remove one with the minus. Your ride deserves the space."
        case .pick: "Scroll or search, then tap the wide widget: all your favorites, with the minutes until each one shows."
        case .done: "Top right. Your Lock Screen now does the waiting for you, in the order of your favorites."
        case .pill: "On any of your stops, tap the black pill at the bottom with the line, the stop and the countdown. It's a Live Activity, so it has to be the one you're actually waiting for."
        case .location: "Let the stop picker open where you are, with the stops around you already in its circle. It's optional: without it, slide the map to your corner yourself. Your location stays on your iPhone, and is only used while the app is open."
        case .island: "The countdown moves up to the Dynamic Island and onto your Lock Screen, live, until your bus has come and gone (an hour at most). Tap the pill again to let it go sooner."
        }
    }

    var button: String {
        switch self {
        case .intro: "Show me how"
        case .island: "Next"
        case .location: "Start waiting"
        default: "Next"
        }
    }
}

private struct StepPage: View {
    let step: Step
    let number: Int

    var body: some View {
        VStack(spacing: 22) {
            MockPhone(step: step)
                .frame(maxHeight: .infinity)
            VStack(spacing: 10) {
                if let kicker = step.kicker {
                    Text(kicker.number ? "\(kicker.text) \(number)" : kicker.text)
                        .font(.caption.weight(.heavy))
                        .tracking(1.5)
                        .foregroundStyle(LineBadge.red)
                }
                Text(step.title)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(step.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            // At least as tall as most steps need, so the phone above doesn't jump between pages;
            // with large text it grows and the phone shrinks instead of cutting off the title.
            .frame(minHeight: 150, alignment: .top)
            .layoutPriority(1)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - The drawn iPhone

/// A small iPhone showing what each step looks like, with a pulsing finger where to touch.
private struct MockPhone: View {
    let step: Step

    private var entry: DeparturesEntry { .sample() }

    var body: some View {
        GeometryReader { geometry in
            let height = min(geometry.size.height, 440)
            let width = height * 0.49
            ZStack {
                screen
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: width * 0.16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                        .strokeBorder(Color(white: 0.35), lineWidth: 5))
                    .overlay(alignment: .top) {
                        Capsule().fill(.black).frame(width: width * 0.32, height: 18).padding(.top, 12)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 20, y: 10)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private var wallpaper: some View {
        LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.22), Color(red: 0.32, green: 0.12, blue: 0.3)],
                       startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder private var screen: some View {
        switch step {
        case .intro, .done: lockScreen(widget: true, editing: false)
        case .hold: lockScreen(widget: false, editing: false).overlay { Finger(hold: true).offset(y: 40) }
        case .customize: switcher
        case .lockScreen: switcher.overlay { Finger().offset(x: -46, y: -20) }
        case .area: lockScreen(widget: false, editing: true).overlay { Finger().offset(y: -18) }
        case .pick: gallery
        case .pill: stopPage
        case .island: liveActivity
        case .location: nearby
        }
    }

    /// The stop picker opened where the phone is: a few lines on a dark map, the blue dot of where you are, and
    /// the picker's circle around it gathering the stops there.
    private var nearby: some View {
        ZStack {
            Color(red: 0.11, green: 0.12, blue: 0.16)
            Canvas { context, size in
                let w = size.width, h = size.height
                func road(_ points: [CGPoint], _ color: Color, _ width: CGFloat) {
                    var path = Path()
                    path.addLines(points.map { CGPoint(x: $0.x * w, y: $0.y * h) })
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
                for x in stride(from: 0.1, through: 0.9, by: 0.2) { road([CGPoint(x: x, y: 0), CGPoint(x: x, y: 1)], .white.opacity(0.06), 6) }
                for y in stride(from: 0.08, through: 0.95, by: 0.12) { road([CGPoint(x: 0, y: y), CGPoint(x: 1, y: y)], .white.opacity(0.06), 6) }
                road([CGPoint(x: -0.1, y: 0.75), CGPoint(x: 0.5, y: 0.44), CGPoint(x: 1.1, y: 0.12)], Color(red: 0.2, green: 0.8, blue: 0.5), 4)
                road([CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 0.44), CGPoint(x: 0.5, y: 1)], Color(red: 0.0, green: 0.45, blue: 0.85), 4)
                road([CGPoint(x: 0, y: 0.32), CGPoint(x: 0.7, y: 0.32), CGPoint(x: 0.7, y: 1)], Color(red: 0.85, green: 0.2, blue: 0.3), 4)
            }
            Circle().fill(.blue.opacity(0.12)).stroke(.blue, lineWidth: 2)
                .frame(width: 110, height: 110)
                .offset(y: -18)
            Circle().fill(.blue).stroke(.white, lineWidth: 3)
                .frame(width: 18, height: 18)
                .shadow(color: .blue.opacity(0.8), radius: 6)
                .offset(y: -18)
            VStack {
                Spacer()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Where are you going?").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach([("K", "To Balboa Park", "3 · 14"), ("22", "To Bay Street", "6 · 18")], id: \.0) { line, to, minutes in
                        HStack(spacing: 6) {
                            Text(line).font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                                .frame(width: 20, height: 16).background(Color(red: 0.0, green: 0.45, blue: 0.85), in: RoundedRectangle(cornerRadius: 3))
                            Text(to).font(.system(size: 10, weight: .semibold))
                            Spacer()
                            Text(minutes).font(.system(size: 10, weight: .semibold)).foregroundStyle(.green)
                        }
                    }
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(10)
            }
            .foregroundStyle(.white)
        }
    }

    /// The Lock Screen: date, clock, and either the widget or the empty space for it.
    private func lockScreen(widget: Bool, editing: Bool) -> some View {
        ZStack {
            wallpaper
            VStack(spacing: 2) {
                Text("Monday, October 26").font(.system(size: 11, weight: .semibold))
                Text("9:41").font(.system(size: 56, weight: .bold, design: .rounded))
                if widget {
                    Bus37WidgetView(entry: entry, family: .accessoryRectangular)
                        .frame(width: 150, height: 66)
                        .environment(\.colorScheme, .dark)
                        .padding(.top, 2)
                } else {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(.white.opacity(editing ? 0.9 : 0), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(editing ? 0.15 : 0)))
                        .overlay {
                            if editing {
                                Label("Add Widgets", systemImage: "plus").font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .frame(width: 150, height: 52)
                        .padding(.top, 4)
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.top, editing ? 58 : 44)
            if editing {
                VStack {
                    HStack {
                        Spacer()
                        Text("Done").font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.white.opacity(0.25), in: Capsule())
                    }
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.top, 34)
            }
        }
    }

    private func thumbnail(width: CGFloat) -> some View {
        lockScreen(widget: false, editing: false)
            .frame(width: 215, height: 440)
            .scaleEffect(width / 215)
            .frame(width: width, height: width * 440 / 215)
            .clipShape(RoundedRectangle(cornerRadius: width * 0.12))
    }

    /// After the long press: the Lock Screen shrunk, with Customize below; then Lock vs Home Screen.
    private var switcher: some View {
        ZStack {
            Color(white: 0.08)
            VStack(spacing: 14) {
                if step == .customize {
                    thumbnail(width: 128)
                        .padding(.top, 20)
                    Text("Customize")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 22).padding(.vertical, 8)
                        .background(.white.opacity(0.18), in: Capsule())
                        .overlay(alignment: .trailing) { Finger().offset(x: 14) }
                } else {
                    HStack(spacing: 8) {
                        thumbnail(width: 84)
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2))
                        LinearGradient(colors: [.teal.opacity(0.7), .blue.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(Text("Home\nScreen").font(.system(size: 9, weight: .semibold)).multilineTextAlignment(.center))
                            .frame(width: 84, height: 84 * 440 / 215)
                    }
                    .padding(.top, 50)
                    Text("Lock Screen").font(.system(size: 10, weight: .semibold)).offset(x: -46)
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(.top, 30)
        }
    }

    /// A stop's page in the app: a sketch of its map and route, and the pill along the bottom, tapped.
    private var stopPage: some View {
        ZStack(alignment: .bottom) {
            Color(red: 0.93, green: 0.92, blue: 0.88)
            Path { path in
                path.move(to: CGPoint(x: 40, y: 80)); path.addLine(to: CGPoint(x: 60, y: 210))
                path.addLine(to: CGPoint(x: 150, y: 170)); path.addLine(to: CGPoint(x: 120, y: 330))
            }
            .stroke(LineBadge.red, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            VStack(alignment: .leading, spacing: 6) {
                pill.overlay(alignment: .trailing) { Finger().offset(x: -30) }
                Text("To Masonic + Haight").font(.system(size: 10, weight: .semibold))
                Text("Stay put, lazy bastard.").font(.system(size: 8)).italic()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
        }
    }

    /// The pill, as on a stop's page.
    private var pill: some View {
        HStack(spacing: 5) {
            LineBadge(line: "37", font: .system(size: 9, weight: .heavy, design: .rounded))
            Text("14th St & Church").font(.system(size: 9, weight: .semibold)).lineLimit(1)
            Text("4:12").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(.green)
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(.black, in: Capsule())
    }

    /// The Lock Screen with the Live Activity on it, and the Dynamic Island counting down at the top.
    private var liveActivity: some View {
        ZStack(alignment: .top) {
            lockScreen(widget: false, editing: false)
            // Over the drawn island: the countdown on either side of the camera.
            HStack {
                LineBadge(line: "37", font: .system(size: 8, weight: .heavy, design: .rounded))
                Spacer()
                Text("4m").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(.green)
            }
            .padding(.horizontal, 8)
            .frame(width: 118, height: 20)
            .background(.black, in: Capsule())
            .padding(.top, 11)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    LineBadge(line: "37", font: .system(size: 11, weight: .heavy, design: .rounded))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("14th St & Church St").font(.system(size: 10, weight: .semibold))
                        Text("To Masonic + Haight").font(.system(size: 8)).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Text("4 min").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(.green)
                }
                Capsule().fill(.white.opacity(0.2)).frame(height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(LineBadge.red).frame(width: 110, height: 4) }
            }
            .foregroundStyle(.white)
            .padding(10)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 36)
        }
    }

    /// The widget gallery sheet with this app's wide widget offered.
    private var gallery: some View {
        ZStack(alignment: .bottom) {
            lockScreen(widget: false, editing: true).blur(radius: 2)
            VStack(alignment: .leading, spacing: 10) {
                Capsule().fill(.white.opacity(0.4)).frame(width: 36, height: 4).frame(maxWidth: .infinity)
                Text("Add Widgets").font(.system(size: 13, weight: .bold))
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6).fill(LineBadge.red).frame(width: 24, height: 24)
                        .overlay(Text("37").font(.system(size: 10, weight: .heavy, design: .rounded)))
                    Text("37 Shades of Late").font(.system(size: 12, weight: .semibold))
                }
                Bus37WidgetView(entry: entry, family: .accessoryRectangular)
                    .frame(width: 150, height: 62)
                    .padding(8)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    .environment(\.colorScheme, .dark)
                    .overlay(alignment: .bottomTrailing) { Finger().offset(x: 6, y: 6) }
                HStack(spacing: 8) {
                    Circle().fill(.white.opacity(0.12)).frame(width: 52, height: 52)
                        .overlay(Text("37\n8m").font(.system(size: 9, weight: .bold)).multilineTextAlignment(.center))
                    Text("…or the round one for just your open stop")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.16), in: UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22))
        }
    }
}

/// A fingertip that taps (or presses and holds) its spot, over and over.
private struct Finger: View {
    var hold = false

    @State private var down = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(down ? 0 : 0.8), lineWidth: 2)
                .frame(width: down ? 64 : 30, height: down ? 64 : 30)
            Circle()
                .fill(.white.opacity(0.85))
                .frame(width: 26, height: 26)
                .scaleEffect(down ? 0.8 : 1)
                .shadow(color: .black.opacity(0.4), radius: 4)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: hold ? 1.4 : 0.8).repeatForever(autoreverses: true)) { down = true }
        }
    }
}

extension WidgetGuide {
    /// Shown once, on the first launch after this version is installed.
    static var hasBeenShown: Bool {
        get {
            #if DEBUG
            // Screenshot runs open a specific screen; don't cover it with the guide.
            if UserDefaults.standard.string(forKey: "screen") != nil { return true }
            #endif
            return UserDefaults.standard.bool(forKey: "widgetGuideShown")
        }
        set { UserDefaults.standard.set(newValue, forKey: "widgetGuideShown") }
    }
}
