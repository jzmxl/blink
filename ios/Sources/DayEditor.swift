import AVFoundation
import SwiftUI

/// One day: the second that was picked, the clip it came from, and everything else from that day.
struct DayEditor: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var live: Double?

    var body: some View {
        VStack(spacing: 12) {
            if let p = app.pick(day) {
                picture(p).frame(minHeight: 200, idealHeight: 200, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20))
                if p.kind != .photo && p.seconds > Rules.second + 0.1 { strip(p) } else { Text(p.kind == .photo ? "A photo, with a slow zoom" : "The whole clip").font(.subheadline).foregroundStyle(look.soft).frame(maxWidth: .infinity, alignment: .leading) }
                clips(p)
            } else { NothingHere(day: day).frame(minHeight: 200, maxHeight: .infinity) }
        }.onChange(of: day) { live = nil }
    }

    @ViewBuilder private func picture(_ p: Pick) -> some View {
        if p.kind == .photo { Still(pick: p, side: 1100).accessibilityElement(children: .ignore).accessibilityLabel("Photo from \(day.long)") }
        else {
            ZStack { Still(pick: p, side: 700); LoopView(pick: moved(p), sound: app.sound, moving: live != nil) }
                .accessibilityElement().accessibilityLabel("Clip from \(day.long)")
                .overlay(alignment: .bottomTrailing) {
                    Button { app.sound.toggle() } label: { Image(systemName: app.sound ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 36).background(.black.opacity(0.5), in: Circle()).frame(width: 52, height: 52) }
                        .accessibilityLabel(app.sound ? "Turn sound off" : "Turn sound on")
                }
        }
    }
    private func moved(_ p: Pick) -> Pick { var x = p; if let live { x.start = live }; return x }

    private func strip(_ p: Pick) -> some View {
        let at = live ?? p.start, last = max(0, p.seconds - Rules.second)
        func put(_ t: Double) { var x = p; x.start = min(last, max(0, t)); Tap.small(); app.use(x, on: day) }
        return VStack(spacing: 4) {
            StripBar(pick: p, start: at) { live = $0 } done: { live = nil; put($0) }
            HStack {
                Text("Second \(at.formatted(.number.precision(.fractionLength(1)))) of \(p.seconds.formatted(.number.precision(.fractionLength(0...1))))").font(.subheadline).monospacedDigit().foregroundStyle(look.soft)
                Spacer()
                Button { put(at - 0.2) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 40) }.disabled(at <= 0).accessibilityLabel("A little earlier")
                Button { put(at + 0.2) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 40) }.disabled(at >= last).accessibilityLabel("A little later")
            }.foregroundStyle(look.text).font(.body.weight(.semibold))
        }
    }

    @ViewBuilder private func clips(_ p: Pick) -> some View {
        let list = app.clips(day)
        if list.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(list.prefix(120), id: \.id) { i in
                        Button { Tap.small(); live = nil; app.use(i, on: day) } label: { ClipTile(item: i, on: i.id == p.id) }.buttonStyle(.plain)
                    }
                }.padding(3)
            }.frame(height: 74).padding(.horizontal, -3)
        }
    }
}

struct ClipTile: View {
    let item: Item, on: Bool
    @Environment(\.look) private var look
    var body: some View {
        Still(pick: Rules.rough(item), side: 200, opening: false).frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(alignment: .bottomLeading) { if item.kind == .video { Text(lengthWords(max(1, Int(item.seconds.rounded())))).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.55), in: Capsule()).padding(4) } }
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(look.accent, lineWidth: on ? 3.5 : 0) }
            .accessibilityElement().accessibilityLabel("\(item.kind == .video ? "Video, \(lengthWords(max(1, Int(item.seconds.rounded()))))" : item.kind == .live ? "Live Photo" : "Photo"), \(item.date.formatted(date: .omitted, time: .shortened))").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// The clip laid out from start to end, with a window over the second that's used.
struct StripBar: View {
    let pick: Pick, start: Double, moved: (Double) -> Void, done: (Double) -> Void
    @Environment(\.look) private var look
    @State private var frames: [UIImage?] = Array(repeating: nil, count: 9)
    @State private var grab: CGFloat?
    private var last: Double { max(0.01, pick.seconds - Rules.second) }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, window = max(30, w / pick.seconds), room = max(1, w - window), x = room * min(1, max(0, start / last))
            let at: (DragGesture.Value) -> Double = { v in Double(min(1, max(0, (v.location.x - (grab ?? window / 2)) / room))) * last }
            ZStack(alignment: .leading) {
                HStack(spacing: 0) { ForEach(frames.indices, id: \.self) { i in look.raised.overlay { if let f = frames[i] { Image(uiImage: f).resizable().scaledToFill() } }.clipped() } }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                RoundedRectangle(cornerRadius: 9).strokeBorder(look.dark ? look.accent : .white, lineWidth: 4).background(RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.45), lineWidth: 5)).frame(width: window).offset(x: x)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                // Picking up the window keeps it under the finger. Touching anywhere else brings it there.
                if grab == nil { let inside = v.startLocation.x - x; grab = inside >= 0 && inside <= window ? inside : window / 2 }
                moved(at(v))
            }.onEnded { v in let t = at(v); grab = nil; done(t) })
        }
        .frame(height: 56).accessibilityElement().accessibilityLabel("Which second to use").accessibilityValue("\(start.formatted(.number.precision(.fractionLength(1)))) seconds in")
        .accessibilityAdjustableAction { done(min(last, max(0, start + ($0 == .increment ? 0.5 : -0.5)))) }
        .task(id: pick.id) {
            frames = Array(repeating: nil, count: 9)
            guard let film = try? await Library.film(pick.id, pick.kind) else { return }
            for i in 0..<9 { if Task.isCancelled { return }; let f = await Library.frame(film, at: (Double(i) + 0.5) / 9 * pick.seconds, side: 160); if !Task.isCancelled { frames[i] = f } }
        }
    }
}

/// Why a day has no clip, and what can be done about it.
struct NothingHere: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        let s = app.state(day)
        VStack(spacing: 12) {
            Text(["Hidden", "Only in iCloud", "Nothing filmed", "Nothing filmed"][[AppModel.State.hidden, .inCloud, .skipped, .empty].firstIndex(of: s) ?? 3]).font(.headline)
            switch s {
            case .hidden: Text("This day is left out of your films.").foregroundStyle(look.soft); Button("Show this day") { app.change(day) { $0.hidden = false } }.buttonStyle(MainButton()).fixedSize()
            case .inCloud: Text("Open that day in Photos to bring its clips back onto this iPhone. Blink never downloads anything itself.").foregroundStyle(look.soft)
            case .skipped: Text("Blink found only saved videos or paperwork.").foregroundStyle(look.soft)
                if let i = app.clips(day).first { Button("Use one anyway") { app.use(i, on: day) }.buttonStyle(MainButton()).fixedSize() }
            default: EmptyView()
            }
        }.multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(look.raised, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Hide the day, or go back to what Blink picked.
struct DayMenu: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    var body: some View {
        Menu {
            let c = app.choice(day)
            if c.pick != nil { Button("Use Blink's pick", systemImage: "arrow.uturn.backward") { app.change(day) { $0.pick = nil } } }
            Button(c.hidden ? "Show this day" : "Leave this day out", systemImage: c.hidden ? "eye" : "eye.slash") { app.change(day) { $0.hidden.toggle() } }
        } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(RoundButton()).accessibilityLabel("More for this day")
    }
}

/// The editor as a sheet, for the looks that don't have it on the main screen.
struct DaySheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    let day: Day
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) { Text(day.long).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading); DayMenu(day: day); Button { dismiss() } label: { Image(systemName: "checkmark") }.buttonStyle(RoundButton()).accessibilityLabel("Done") }
            DayEditor(day: day)
        }.padding(16).foregroundStyle(look.text).background(look.bg).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
}
