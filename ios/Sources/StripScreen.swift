import SwiftUI

/// Look two: one day at a time, with the clip laid out so the second can be chosen by hand.
struct StripScreen: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look

    var body: some View {
        Fits {
            VStack(spacing: 14) {
                TopLine()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.day.long).font(.title3.weight(.semibold))
                        Text(note).font(.subheadline).foregroundStyle(look.soft)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !reel.playing { DayMenu(day: app.day) }
                    Button { if reel.playing { reel.stop() } else { app.playFromHere() } } label: { Image(systemName: reel.playing ? "stop.fill" : "play.fill") }.buttonStyle(RoundButton()).accessibilityLabel(reel.playing ? "Stop" : "Play from here")
                }
                if reel.playing { ReelView(reel: reel).frame(minHeight: 200, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20)) }
                else {
                    DayEditor(day: app.day)
                    HStack(spacing: 10) {
                        Button("Day before") { go(-1) }.buttonStyle(MainButton(quiet: true)).disabled(app.step(-1) == nil)
                        Button(app.pick(app.day) == nil ? "Next day" : app.step(1) == nil ? "Keep" : "Keep, next day") { if app.pick(app.day) != nil { app.change(app.day) { $0.checked = true } }; Tap.big(); go(1) }.buttonStyle(MainButton()).disabled(app.pick(app.day) == nil && app.step(1) == nil)
                    }
                }
            }
        }
    }
    private var note: String {
        let n = app.clips(app.day).count, kept = app.checked
        return (n == 0 || app.pick(app.day) == nil ? "No clip" : count(n, "clip") + " that day") + (kept > 0 ? ", \(kept) of \(app.segments.count) days checked" : "")
    }
    private func go(_ by: Int) { if let d = app.step(by) { app.day = d } }
}
