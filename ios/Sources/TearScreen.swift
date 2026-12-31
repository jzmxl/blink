import SwiftUI

/// Look three: a calendar with a page for each day. Playing it tears off a page a second.
struct TearScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pull = CGSize.zero
    @State private var gone: Gone?
    @State private var flown = false
    @State private var editing: Day?
    private struct Gone: Equatable { var day: Day, from: CGSize, id = UUID() }

    var body: some View {
        Fits {
            VStack(spacing: 14) {
                TopLine()
                ZStack {
                    if let next = app.step(1), !reel.playing { Page(day: next, reel: nil) }
                    Page(day: app.day, reel: reel.playing ? reel : nil).offset(pull).rotationEffect(.degrees(pull.width / 22), anchor: .top)
                        .gesture(DragGesture(minimumDistance: 12).onChanged { v in if !reel.playing { pull = v.translation } }.onEnded { v in
                            if !reel.playing, abs(v.predictedEndTranslation.width) + abs(v.predictedEndTranslation.height) > 240, app.step(1) != nil { tear(from: v.translation) } else { withAnimation(.spring(duration: 0.35)) { pull = .zero } }
                        })
                        .onTapGesture { if !reel.playing { editing = app.day } }
                    if let gone { Page(day: gone.day, reel: nil).offset(x: flown ? -260 : gone.from.width, y: flown ? 900 : gone.from.height).rotationEffect(.degrees(flown ? -38 : gone.from.width / 22), anchor: .top).allowsHitTesting(false).accessibilityHidden(true) }
                }.frame(minHeight: 340, idealHeight: 340, maxHeight: .infinity)
                HStack(spacing: 10) {
                    Button { back() } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(RoundButton()).disabled(app.step(-1) == nil || reel.playing).accessibilityLabel("Put the last page back")
                    Button("Change clip") { editing = app.day }.buttonStyle(MainButton(quiet: true)).disabled(reel.playing)
                    Button("Tear off") { tear(from: .zero) }.buttonStyle(MainButton()).disabled(app.step(1) == nil || reel.playing)
                }
                PlayButton(reel: reel, quiet: true)
            }
        }
        .sheet(item: $editing) { DaySheet(spot: .day($0)).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .onAppear { if Trial.value("screen") == "edit" { editing = app.day } }
        .onChange(of: app.day) { was, now in if reel.playing && now > was { fly(was, .zero) } }
    }
    private func tear(from: CGSize) { guard let d = app.step(1) else { return }; let was = app.day; Tap.big(); pull = .zero; fly(was, from); app.day = d }
    private func fly(_ d: Day, _ from: CGSize) {
        guard !still else { return }
        let g = Gone(day: d, from: from); flown = false; gone = g
        DispatchQueue.main.async { withAnimation(.easeIn(duration: 0.42)) { flown = true } completion: { if gone == g { gone = nil } } }
    }
    private func back() { if let d = app.step(-1) { Tap.small(); app.day = d } }

    private struct Page: View {
        let day: Day, reel: Reel?
        @EnvironmentObject private var app: AppModel
        @Environment(\.look) private var look
        var body: some View {
            VStack(spacing: 0) {
                look.accent.frame(height: 14)
                VStack(spacing: 0) {
                    Text("\(day.monthName) \(String(day.year))").font(.headline)
                    Text("\(day.day)").font(.system(size: 128, weight: .semibold).width(.compressed)).foregroundStyle(look.ink(day)).lineLimit(1).frame(height: 116)
                    Text(day.weekday).font(.headline).foregroundStyle(look.ink(day))
                    if let a = app.about(day) { Text(a).font(.subheadline).foregroundStyle(look.soft).lineLimit(1).padding(.horizontal, 14).padding(.top, 2) }
                }.padding(.top, 12).accessibilityElement(children: .ignore).accessibilityLabel(day.long)
                ZStack {
                    if let c = app.cuts(day).first { Still(cut: c, side: 1000).overlay(alignment: .topTrailing) { if reel == nil { Badges(day: day) } } } else { NothingHere(day: day) }
                    if let reel { ReelView(reel: reel) }
                }.frame(minHeight: 120, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 14)).padding(14)
            }.background(look.card).clipShape(UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 22, bottomTrailingRadius: 22, topTrailingRadius: 8)).shadow(color: .black.opacity(0.12), radius: 5, y: 3).foregroundStyle(look.text)
        }
    }
}
