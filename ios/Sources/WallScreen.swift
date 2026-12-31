import SwiftUI

/// Look one: the year as a wall of colour, one tile for each day.
struct WallScreen: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look
    @State private var editing: Day?

    var body: some View {
        Fits {
            VStack(spacing: 12) {
                TopLine()
                picture.frame(minHeight: 180, idealHeight: 180, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20))
                HStack(spacing: 10) {
                    Text(app.day.long).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    if !reel.playing { DayMenu(day: app.day); Button { editing = app.day } label: { Image(systemName: "slider.horizontal.below.rectangle") }.buttonStyle(RoundButton()).accessibilityLabel("Change this day's clip") }
                }.frame(minHeight: 44)
                WallView(year: app.year, day: app.day) { d in if d != app.day { reel.stop(); app.day = d; Tap.small() } }
                PlayButton(reel: reel)
            }
        }.sheet(item: $editing) { DaySheet(day: $0).environmentObject(app).environment(\.look, look) }
        .onAppear { if Trial.value("screen") == "edit" { editing = app.day } }
    }
    @ViewBuilder private var picture: some View {
        ZStack {
            if let p = app.pick(app.day) { Still(pick: p, side: 1000).accessibilityElement(children: .ignore).accessibilityLabel("Clip from \(app.day.long)").onTapGesture { if !reel.playing { editing = app.day } } } else { NothingHere(day: app.day) }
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

/// The year, how much of it there is, and how the search is going.
struct TopLine: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            YearMenu(); Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(count(app.segments.count, "day")), \(lengthWords(app.segments.count))").font(.subheadline).monospacedDigit()
                if let p = app.progress { Text("Looking closely, \(p.done) of \(p.of)").font(.caption).monospacedDigit().foregroundStyle(look.soft) }
            }.multilineTextAlignment(.trailing)
        }
    }
}
struct YearMenu: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        Menu { ForEach(app.years, id: \.self) { y in Button { app.year = y } label: { if y == app.year { Label(String(y), systemImage: "checkmark") } else { Text(String(y)) } } } }
        label: { HStack(spacing: 5) { Text(String(app.year)).font(.title.weight(.semibold)).monospacedDigit(); Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)) }.foregroundStyle(look.text).frame(minHeight: 44) }
            .accessibilityLabel("Year, \(String(app.year))")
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
        let i = segments.firstIndex { $0.day >= day } ?? 0
        reel.play(segments, from: i >= segments.count - 1 ? 0 : i, sound: sound) { [weak self] s in self?.day = s.day }
    }
}

/// Uses the whole screen when there's room, and scrolls on a small phone or with very large text.
struct Fits<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        GeometryReader { g in
            Group {
                if type.isAccessibilitySize || g.size.height < 600 { ScrollView { content.padding(.vertical, 8) }.scrollIndicators(.hidden).coveredClock(look.bg) }
                else { content.padding(.top, 4).padding(.bottom, 12) }
            }.padding(.horizontal, 16).frame(width: g.size.width, height: g.size.height)
        }.foregroundStyle(look.text).background(look.bg)
    }
}
