import SwiftUI

/// This date in every year of the camera roll.
struct RewindScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look
    @State private var date = Trial.value("rewind").flatMap(Day.init(key:)) ?? Day(Date())
    @State private var editing: Spot?
    @State private var showing: Day?
    @State private var cinema = false

    /// Years that have something on this date, newest first.
    private var years: [Day] { app.anniversaries(date) }
    private var today: Bool { let t = Day(Date()); return t.month == date.month && t.day == date.day }

    var body: some View {
        let list = years
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) { Text(date.noon.formatted(.dateTime.day().month(.wide))).font(.title.weight(.semibold)); Text(list.isEmpty ? "Nothing yet" : list.count == 1 ? "One year" : "\(list.count) years").font(.subheadline).foregroundStyle(look.soft) }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                    if !today { Button("Today") { go(Day(Date())) }.font(.body.weight(.semibold)).foregroundStyle(look.text).frame(minWidth: 44, minHeight: 44) }
                    Button { go(date.moved(-1)) } label: { Image(systemName: "chevron.left") }.buttonStyle(RoundButton()).accessibilityLabel("Day before")
                    Button { go(date.moved(1)) } label: { Image(systemName: "chevron.right") }.buttonStyle(RoundButton()).accessibilityLabel("Next day")
                }
                if list.isEmpty { nothing } else {
                    if list.count > 1 { Button("Play them all") { play(list) }.buttonStyle(MainButton()) }
                    ForEach(list) { d in card(d) }
                }
            }.padding(16)
        }.foregroundStyle(look.text).background(look.bg).coveredClock(look.bg)
        .task(id: date) { await app.finish(list) }
        .sheet(item: $editing) { DaySheet(spot: $0).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .fullScreenCover(isPresented: $cinema) { Cinema(reel: reel, showing: showing, open: $cinema) }
        .onAppear { if Trial.value("screen") == "cinema" { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { play(app.anniversaries(date)) } } }
    }
    private func go(_ d: Day) { Tap.small(); reel.stop(); date = d }
    private func play(_ list: [Day]) {
        let s = list.sorted().flatMap { d in app.cuts(d).enumerated().map { Segment(day: d, cut: $1, n: $0) } }; guard let first = s.first else { return }
        showing = first.day; cinema = true; reel.play(s, from: 0, sound: app.sound) { showing = $0.day }
    }
    private func card(_ d: Day) -> some View {
        let now = Day(Date()).year, ago = now - d.year, note = app.choice(d).note
        return Button { app.part = 0; editing = .day(d) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let c = app.cuts(d).first { Still(cut: c, side: 1000).frame(height: 230).overlay(alignment: .topTrailing) { Badges(day: d) } }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) { Text(String(d.year)).font(.title2.weight(.semibold)).monospacedDigit(); Spacer(); Text(ago == 0 ? "This year" : ago == 1 ? "A year ago" : "\(ago) years ago").font(.subheadline).foregroundStyle(look.soft) }
                    if let a = app.about(d) { Text(a).font(.subheadline).foregroundStyle(look.soft) }
                    if !note.isEmpty { Text(note).font(.subheadline).lineLimit(3).multilineTextAlignment(.leading).padding(.top, 4) }
                }.padding(14)
            }.background(look.card).clipShape(RoundedRectangle(cornerRadius: 20)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
    private var nothing: some View {
        VStack(spacing: 14) {
            Text("Nothing was filmed on this date in any year.").foregroundStyle(look.soft).multilineTextAlignment(.center)
            if let d = nearest { Button("Go to \(d.noon.formatted(.dateTime.day().month(.wide)))") { go(d) }.buttonStyle(MainButton()).fixedSize() }
        }.padding(30).frame(maxWidth: .infinity)
    }
    private var nearest: Day? { (1...183).lazy.flatMap { [date.moved(-$0), date.moved($0)] }.first { !app.anniversaries($0).isEmpty } }
}
extension Day {
    func moved(_ by: Int) -> Day { Day(Calendar.current.date(byAdding: .day, value: by, to: noon) ?? noon) }
}
extension AppModel {
    /// The same date in every year that has something on it, newest first.
    func anniversaries(_ d: Day) -> [Day] { years.map { Day($0, d.month, d.day) }.filter { $0.day <= Day.length(ofMonth: $0.month, $0.year) && !cuts($0).isEmpty } }
}

/// Clips one after another, on the whole screen.
private struct Cinema: View {
    @ObservedObject var reel: Reel
    let showing: Day?
    @Binding var open: Bool
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.ignoresSafeArea(); ReelView(reel: reel).ignoresSafeArea()
            if let d = showing { Text(String(d.year)).font(.system(size: 54, weight: .bold)).monospacedDigit().foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 8).padding(24).allowsHitTesting(false) }
        }
        .overlay(alignment: .topTrailing) { Button { open = false } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle()) }.padding(16).accessibilityLabel("Close") }
        .onChange(of: reel.playing) { _, on in if !on { open = false } }.onDisappear { reel.stop() }.statusBarHidden()
    }
}
