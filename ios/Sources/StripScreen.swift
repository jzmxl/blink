import SwiftUI

/// Look two: one day at a time, with the clip laid out so the second can be chosen by hand.
struct StripScreen: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look

    var body: some View {
        Fits(least: 690) {
            VStack(spacing: 14) {
                TopLine()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.day.long).font(.title3.weight(.semibold))
                        Text(note).font(.subheadline).foregroundStyle(look.soft)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !reel.playing { DayMenu(spot: .day(app.day), editing: true) }
                    Button { if reel.playing { reel.stop() } else { app.playFromHere() } } label: { Image(systemName: reel.playing ? "stop.fill" : "play.fill") }.buttonStyle(RoundButton()).accessibilityLabel(reel.playing ? "Stop" : "Play from here")
                }
                if reel.playing { ReelView(reel: reel).frame(minHeight: 200, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20)) }
                else {
                    NoteLine(day: app.day)
                    DayEditor(spot: .day(app.day))
                    HStack(spacing: 10) {
                        Button("Day before") { go(-1) }.buttonStyle(MainButton(quiet: true)).disabled(app.step(-1) == nil)
                        Button(empty ? "Next day" : app.step(1) == nil ? "Keep" : "Keep, next day") { if !empty { app.change(app.day) { $0.checked = true } }; Tap.big(); go(1) }.buttonStyle(MainButton()).disabled(empty && app.step(1) == nil)
                    }
                }
            }
        }
    }
    private var empty: Bool { app.state(app.day) != .clip }
    private var note: String {
        let kept = app.checked, place = app.cuts(app.day).first.flatMap(app.place)
        return [empty ? "No clip" : place ?? count(max(1, app.clips(app.day).count), "clip") + " that day", kept > 0 ? "\(kept) of \(app.filled.count) days checked" : nil].compactMap { $0 }.joined(separator: ", ")
    }
    private func go(_ by: Int) { if let d = app.step(by) { app.day = d } }
}
