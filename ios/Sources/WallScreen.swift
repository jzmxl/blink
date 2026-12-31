import SwiftUI

/// Look one: the year as a wall of colour, one tile for each day.
struct WallScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look
    @State private var editing: Day?

    var body: some View {
        Fits {
            VStack(spacing: 12) {
                TopLine()
                picture.frame(minHeight: 180, idealHeight: 180, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) { Text(app.day.long).font(.headline); if let a = app.about(app.day) { Text(a).font(.subheadline).foregroundStyle(look.soft).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
                    if !reel.playing { DayMenu(spot: .day(app.day)); Button { editing = app.day } label: { Image(systemName: "slider.horizontal.below.rectangle") }.buttonStyle(RoundButton()).accessibilityLabel("Change this day's clips") }
                }.frame(minHeight: 44)
                WallView(year: app.year, day: app.day) { d in if d != app.day { reel.stop(); app.day = d; Tap.small() } }
                PlayButton(reel: reel)
            }
        }.sheet(item: $editing) { DaySheet(spot: .day($0)).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .onAppear { if Trial.value("screen") == "edit" { editing = app.day } }
    }
    @ViewBuilder private var picture: some View {
        ZStack {
            if let c = app.cuts(app.day).first { Still(cut: c, side: 1000).accessibilityElement(children: .ignore).accessibilityLabel("Clip from \(app.day.long)").onTapGesture { if !reel.playing { editing = app.day } }.overlay(alignment: .topTrailing) { if !reel.playing { Badges(day: app.day) } } } else { NothingHere(day: app.day) }
            ReelView(reel: reel).opacity(reel.playing ? 1 : 0).allowsHitTesting(false)
        }
    }
}

struct WallView: View {
    let year: Int, day: Day, chosen: (Day) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    private let gutter: CGFloat = 20
    /// Room for the chosen tile to grow past the edge.
    private let spare: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - gutter, cell = CGSize(width: w / 31, height: g.size.height / 12)
            Canvas { all, _ in
                var c = all; c.translateBy(x: spare, y: spare)
                for m in 1...12 {
                    let name = Text(Calendar.current.veryShortStandaloneMonthSymbols[m - 1]).font(.system(size: 11, weight: day.month == m ? .bold : .regular)).foregroundStyle(day.month == m ? look.text : look.soft)
                    c.draw(name, at: CGPoint(x: 5, y: (CGFloat(m) - 0.5) * cell.height))
                }
                for d in Day.all(in: year) where d != day { tile(d, c, cell) }
                // The chosen day goes on last and largest, so it's easy to find.
                if day.year == year { tile(day, c, cell) }
            }
            .padding(-spare).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in chosen(Wall.day(x: (v.location.x - gutter) / w, y: v.location.y / g.size.height, year: year)) })
        }
        .aspectRatio(1.62, contentMode: .fit).padding(12).background(look.card, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement().accessibilityLabel("The year, a tile for each day").accessibilityValue(day.long)
        .accessibilityAdjustableAction { if let d = app.step($0 == .increment ? 1 : -1) { chosen(d) } }
    }
    private func tile(_ d: Day, _ c: GraphicsContext, _ cell: CGSize) {
        let on = d == day, grow: CGFloat = on ? 5 : -0.75
        let r = CGRect(x: gutter + CGFloat(d.day - 1) * cell.width, y: CGFloat(d.month - 1) * cell.height, width: cell.width, height: cell.height).insetBy(dx: -grow, dy: -grow)
        let shape = Path(roundedRect: r, cornerRadius: on ? 5 : 2.5), s = app.state(d)
        if on { c.fill(Path(roundedRect: r.insetBy(dx: -2.5, dy: -2.5), cornerRadius: 7), with: .color(look.text)); c.fill(Path(roundedRect: r.insetBy(dx: -0.5, dy: -0.5), cornerRadius: 5), with: .color(look.card)) }
        switch s {
        case .clip:
            let t = app.diary.found[d.key]?.tone
            c.fill(shape, with: .color(t.map { Color(red: $0[0], green: $0[1], blue: $0[2]) } ?? Look.hex(0xAEB8C4)))
        case .hidden, .inCloud: c.stroke(Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 2), with: .color(look.soft.opacity(0.7)), lineWidth: 1)
        default: c.fill(shape, with: .color(look.raised.opacity(0.65)))
        }
    }
}

/// The year or project, how much of it there is, and how the search is going.
struct TopLine: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var filming = false
    var body: some View {
        let list = app.project.map { app.segments(in: .project($0), stars: false) } ?? app.segments, much = lengthWords(Int(list.reduce(0) { $0 + $1.cut.span }.rounded()))
        HStack(spacing: 12) {
            YearMenu(); Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                Text(app.project == nil ? count(Set(list.map(\.day)).count, "day") : count(list.count, "clip")).font(.subheadline.weight(.medium))
                if let p = app.progress { Text("Looking, \(p.done) of \(p.of)").foregroundStyle(look.soft) } else { Text(much).foregroundStyle(look.soft) }
            }.font(.subheadline).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.8)
            Button { if Camera.ready { app.reel.stop(); filming = true } else { app.problem = "The camera can't be used right now." } } label: { Image(systemName: "video.fill") }.buttonStyle(RoundButton()).accessibilityLabel("Film something now")
        }.fullScreenCover(isPresented: $filming) { Camera { u in Task { await app.keep(u) } }.ignoresSafeArea() }
    }
}
struct YearMenu: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var naming = false
    @State private var name = ""
    private var title: String { app.project.flatMap(app.named)?.name ?? String(app.year) }
    var body: some View {
        Menu {
            Section("Years") { ForEach(app.years, id: \.self) { y in Button { app.year = y } label: { if y == app.year && app.project == nil { Label(String(y), systemImage: "checkmark") } else { Text(String(y)) } } } }
            Section("Projects") {
                ForEach(app.diary.projects) { p in Button { app.project = p.id } label: { if p.id == app.project { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } } }
                Button("New project", systemImage: "plus") { name = ""; naming = true }
            }
        } label: { HStack(spacing: 5) { Text(title).font(.title.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6); Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)) }.foregroundStyle(look.text).frame(minHeight: 44) }
            .accessibilityLabel(app.project == nil ? "Year, \(title)" : "Project, \(title)")
            .alert("New project", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Create") { app.start(name) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("A film about one thing, with clips from any date.") }
    }
}

struct PlayButton: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var reel: Reel
    var quiet = false
    var body: some View {
        Button(reel.playing ? "Stop" : "Play from here") { if reel.playing { reel.stop() } else { app.playFromHere() } }.buttonStyle(MainButton(quiet: quiet)).disabled(app.segments.isEmpty)
    }
}
extension AppModel {
    func playFromHere() {
        // From the last day there's nowhere to go, so start the year again.
        let i = segments.firstIndex { $0.day >= day } ?? 0, last = segments.last?.day
        reel.play(segments, from: segments.isEmpty || segments[i].day == last ? 0 : i, sound: sound) { [weak self] s in self?.day = s.day }
    }
}

/// How many clips a day has, and whether it's a big moment.
struct Badges: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    var body: some View {
        let c = app.cuts(day), star = c.contains(where: \.star)
        if c.count > 1 || star {
            HStack(spacing: 6) { if star { Image(systemName: "star.fill").accessibilityLabel("Big moment") }; if c.count > 1 { Text("\(c.count) clips") } }
                .font(.footnote.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6).background(.black.opacity(0.55), in: Capsule()).padding(10).allowsHitTesting(false)
        }
    }
}

/// Uses the whole screen when there's room, and scrolls on a small phone or with very large text.
struct Fits<Content: View>: View {
    /// The shortest screen everything fits on.
    var least: CGFloat = 600
    @ViewBuilder let content: Content
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        GeometryReader { g in
            Group {
                if type.isAccessibilitySize || g.size.height < least { ScrollView { content.padding(.vertical, 8) }.scrollIndicators(.hidden).coveredClock(look.bg) }
                else { content.padding(.top, 4).padding(.bottom, 12) }
            }.padding(.horizontal, 16).frame(width: g.size.width, height: g.size.height)
        }.foregroundStyle(look.text).background(look.bg)
    }
}
