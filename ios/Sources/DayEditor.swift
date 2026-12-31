import AVFoundation
import SwiftUI

/// What can be changed about a clip.
enum Tool: String, CaseIterable {
    case clip, add, length, frame, light, sound
    var name: String { switch self { case .clip: "Clip"; case .add: "Add"; case .length: "Length"; case .frame: "Frame"; case .light: "Light"; case .sound: "Sound" } }
    var icon: String { switch self { case .clip: "film"; case .add: "plus"; case .length: "timer"; case .frame: "crop"; case .light: "sun.max"; case .sound: "speaker.wave.2" } }
}

/// One day: the clips it uses, everything that can be changed about them, and everything else from that day.
struct DayEditor: View {
    let spot: Spot
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var type
    @State private var tool = Trial.value("tool").flatMap(Tool.init(rawValue:)) ?? .clip
    /// The clip as it looks while a finger is still moving something.
    @State private var draft: Cut?
    @State private var scrubbing = false
    /// How the clip was when a pinch or drag began.
    @State private var grip: (cut: Cut, shape: CGSize)?
    @State private var writing = false
    @State private var elsewhere = false

    private var cuts: [Cut] { app.cuts(spot) }
    private var n: Int { min(app.part, max(0, cuts.count - 1)) }
    /// The day the open clip was filmed.
    private var day: Day { app.date(spot, n) }

    var body: some View {
        let all = cuts, at = min(app.part, max(0, all.count - 1))
        VStack(spacing: 12) {
            if all.isEmpty {
                if case .day(let d) = spot { NothingHere(day: d).frame(minHeight: 200, maxHeight: .infinity) }
                if app.choice(day).hidden == false { Button("Add from another date") { elsewhere = true }.buttonStyle(MainButton(quiet: true)) }
            } else {
                let c = draft ?? all[at]
                picture(c, all.count, at).frame(minHeight: 200, idealHeight: 200, maxHeight: .infinity)
                tools(c)
                panel(c, all, at).frame(maxWidth: .infinity, minHeight: c.whole > c.span + 0.05 && c.pick.kind != .photo ? 184 : 104, alignment: .top)
            }
        }
        .onChange(of: spot) { draft = nil; scrubbing = false; grip = nil }.onChange(of: app.part) { draft = nil }
        .onDisappear { commit() }
        .sheet(isPresented: $writing) { CaptionSheet(spot: spot, n: n).environmentObject(app).environment(\.look, look) }
        .sheet(isPresented: $elsewhere) { Elsewhere(spot: spot) { app.add($0, on: spot); tool = .clip }.environmentObject(app).environment(\.look, look) }
        .sheet(item: $films.handed) { ShareSheet(url: $0.url) }
        .onAppear { if Trial.value("sheet") == "caption" { writing = true } else if Trial.value("sheet") == "elsewhere" { elsewhere = true } else if Trial.value("sheet") == "share", let c = cuts.first { app.share(c, day, films) } }
    }

    // MARK: Changing things

    private func put(_ change: (inout Cut) -> Void) { guard cuts.indices.contains(n) else { return }; var c = draft ?? cuts[n]; change(&c); draft = c.settled() }
    private func commit() { guard let d = draft else { return }; let i = n; app.edit(spot) { if $0.indices.contains(i) && $0[i].pick.id == d.pick.id { $0[i] = d } }; draft = nil }
    private func now(_ change: (inout Cut) -> Void) { Tap.small(); put(change); commit() }

    // MARK: The picture

    private func picture(_ c: Cut, _ total: Int, _ at: Int) -> some View {
        GeometryReader { g in
            // While framing, the picture takes the film's shape, so what's shown is what the film gets.
            let framing = tool == .frame, s = app.film.shape.sides, k = min(Double(g.size.width) / s.w, Double(g.size.height) / s.h), box = framing ? CGSize(width: s.w * k, height: s.h * k) : g.size
            ZStack {
                if framing { look.raised }
                shown(c).frame(width: box.width, height: box.height).clipped().contentShape(Rectangle())
                    .gesture(drag(box), including: framing ? .all : .subviews).simultaneousGesture(pinch)
                    .overlay { if framing { Thirds().stroke(.white.opacity(0.45), lineWidth: 1).allowsHitTesting(false) } }
            }.frame(width: g.size.width, height: g.size.height)
        }
        .overlay(alignment: .topLeading) { if total > 1 { numbers(total, at) } }
        .overlay(alignment: .topTrailing) { onPicture(c.star ? "star.fill" : "star", c.star ? "Big moment" : "Mark as a big moment") { now { $0.star.toggle() } } }
        .overlay(alignment: .bottomLeading) { if tool != .frame { caption(c) } }
        .overlay(alignment: .bottomTrailing) { if c.pick.kind != .photo && tool != .frame { onPicture(app.sound ? "speaker.wave.2.fill" : "speaker.slash.fill", app.sound ? "Turn sound off" : "Turn sound on") { app.sound.toggle() } } }
        .overlay { if films.making?.handOver == true { Handing() } }
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    @ViewBuilder private func shown(_ c: Cut) -> some View {
        let words = (c.pick.kind == .photo ? "Photo" : "Clip") + " from \(day.long)" + (c.caption.isEmpty ? "" : ", \(c.caption)")
        ZStack { Still(cut: c, side: c.pick.kind == .photo ? 1100 : 700); if c.pick.kind != .photo { LoopView(cut: c, sound: app.sound, moving: scrubbing) } }.accessibilityElement(children: .ignore).accessibilityLabel(words)
    }
    private func onPicture(_ icon: String, _ name: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 36).background(.black.opacity(0.55), in: Circle()).frame(width: 52, height: 52).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(name)
    }
    private func numbers(_ total: Int, _ at: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(0..<total, id: \.self) { i in
                    Button { Tap.small(); commit(); app.part = i } label: { Text("\(i + 1)").font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(i == at ? .black : .white).frame(width: 32, height: 32).background(i == at ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.55)), in: Circle()).frame(width: 42, height: 52).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Clip \(i + 1) of \(total)").accessibilityAddTraits(i == at ? .isSelected : [])
                }
            }.padding(.leading, 5)
        }.frame(height: 52).padding(.trailing, 60)
    }
    private func caption(_ c: Cut) -> some View {
        Button { commit(); writing = true } label: {
            HStack(spacing: 6) { Image(systemName: "text.bubble").font(.system(size: 13, weight: .semibold)); Text(c.caption.isEmpty ? "Add a caption" : c.caption).lineLimit(2).multilineTextAlignment(.leading) }
                .font(.subheadline.weight(.medium)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 17)).padding(8).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.trailing, 52).accessibilityLabel(c.caption.isEmpty ? "Add a caption" : "Caption, \(c.caption)")
    }

    private func drag(_ box: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3).onChanged { v in
            guard let g = hold() else { return }
            put { $0.pick.focus = Rules.dragged(g.cut, v.translation.width, v.translation.height, g.shape.width, g.shape.height, into: box.width, box.height) }
        }.onEnded { _ in grip = nil; commit() }
    }
    private var pinch: some Gesture {
        MagnifyGesture().onChanged { v in guard let g = hold() else { return }; put { $0.zoom = min(4, max(1, g.cut.zoom * Double(v.magnification))) } }.onEnded { _ in grip = nil; commit() }
    }
    private func hold() -> (cut: Cut, shape: CGSize)? { if grip == nil, cuts.indices.contains(n) { let c = draft ?? cuts[n]; let s = Library.shape(c.pick); if s.width > 0 { grip = (c, s) } }; return grip }

    // MARK: Tools

    private func tools(_ c: Cut) -> some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases, id: \.self) { t in
                let on = t == tool
                Button { Tap.small(); commit(); tool = t } label: {
                    VStack(spacing: 4) { Image(systemName: t.icon).font(.system(size: 18, weight: .medium)).frame(height: 22); if !type.isAccessibilitySize { Text(t.name).font(.caption.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8) } }
                        .foregroundStyle(on ? look.onAccent : look.text).frame(maxWidth: .infinity, minHeight: 52).background(on ? look.accent : .clear, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(t.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(4).background(look.raised, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private func panel(_ c: Cut, _ all: [Cut], _ at: Int) -> some View {
        VStack(spacing: 10) {
            switch tool {
            case .clip: strip(c); row(all, at, adding: false)
            case .add: note("Tap a clip to add it."); row(all, at, adding: true)
            case .length: length(c)
            case .frame: frame(c)
            case .light: slider("Brightness", c.light == 0 ? "As filmed" : (c.light > 0 ? "+" : "−") + "\(Int((abs(c.light) * 100).rounded()))", Binding { c.light } set: { x in put { $0.light = abs(x) < 0.04 ? 0 : x } }, -1...1, "sun.min", "sun.max")
            case .sound:
                if c.pick.kind == .photo { note("Photos have no sound.") }
                else { slider("Volume", c.volume == 0 ? "Off" : "\(Int((c.volume * 100).rounded()))%", Binding { c.volume } set: { x in put { $0.volume = x } }, 0...1, "speaker.slash", "speaker.wave.3"); if !app.sound { note("Sound is off while playing. This changes the film.") } }
            }
        }
    }
    private func note(_ s: String) -> some View { Text(s).font(.subheadline).foregroundStyle(look.soft).frame(maxWidth: .infinity, alignment: .leading) }

    @ViewBuilder private func strip(_ c: Cut) -> some View {
        if c.pick.kind == .photo { note("A photo, with a slow zoom") }
        else if c.whole <= c.span + 0.05 { note("The whole clip") }
        else {
            VStack(spacing: 4) {
                StripBar(cut: c) { t in scrubbing = true; put { $0.pick.start = t } } done: { t in scrubbing = false; Tap.small(); put { $0.pick.start = t }; commit() }
                HStack {
                    Text("\(tenths(c.pick.start)) to \(tenths(c.pick.start + c.span)) of \(tenths(c.whole)) sec").font(.subheadline).monospacedDigit().foregroundStyle(look.soft)
                    Spacer()
                    Button { now { $0.pick.start -= 0.2 } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 40) }.disabled(c.pick.start <= 0).accessibilityLabel("A little earlier")
                    Button { now { $0.pick.start += 0.2 } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 40) }.disabled(c.pick.start >= c.last).accessibilityLabel("A little later")
                }.foregroundStyle(look.text).font(.body.weight(.semibold))
            }
        }
    }
    private func tenths(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1))) }

    private func row(_ all: [Cut], _ at: Int, adding: Bool) -> some View {
        let list = app.clips(spot, n)
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                if adding { Button { elsewhere = true } label: { VStack(spacing: 3) { Image(systemName: "calendar.badge.plus").font(.system(size: 18, weight: .medium)); Text("Other date").font(.system(size: 11, weight: .medium)) }.foregroundStyle(look.text).frame(width: 74, height: 68).background(look.raised, in: RoundedRectangle(cornerRadius: 13)) }.buttonStyle(.plain).accessibilityLabel("Add from another date") }
                ForEach(list.prefix(120), id: \.id) { i in
                    let used = all.indices.first { all[$0].pick.id == i.id }
                    Button { Tap.small(); commit(); if adding { app.add([i], on: spot) } else { app.use(i, on: spot, at: at) } } label: { ClipTile(item: i, on: !adding && all[at].pick.id == i.id, number: all.count > 1 ? used.map { $0 + 1 } : nil) }.buttonStyle(.plain)
                }
            }.padding(3)
        }.frame(height: 74).padding(.horizontal, -3)
    }

    @ViewBuilder private func length(_ c: Cut) -> some View {
        let most = min(Cut.longest, c.whole)
        if most <= 1.05 { note("This clip is only \(tenths(c.whole)) sec long.") }
        else {
            slider("Length", "\(tenths(c.span)) sec", Binding { c.span } set: { x in put { $0.length = (x * 10).rounded() / 10 } }, Cut.shortest...most, "minus", "plus")
            if c.whole > c.span + 0.05 && c.pick.kind != .photo { StripBar(cut: c) { t in scrubbing = true; put { $0.pick.start = t } } done: { t in scrubbing = false; Tap.small(); put { $0.pick.start = t }; commit() } }
        }
    }
    @ViewBuilder private func frame(_ c: Cut) -> some View {
        slider("Zoom", "\(c.zoom.formatted(.number.precision(.fractionLength(1))))×", Binding { c.zoom } set: { x in put { $0.zoom = x } }, 1...4, "minus.magnifyingglass", "plus.magnifyingglass")
        HStack(spacing: 8) {
            Button { now { $0.turn += 1 } } label: { Label("Turn", systemImage: "rotate.right") }
            Button { now { $0.flip.toggle() } } label: { Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
            Button("Reset") { let was = found(c); now { $0.zoom = 1; $0.turn = 0; $0.flip = false; $0.pick.focus = was } }.disabled(c.zoom == 1 && c.turn == 0 && !c.flip && c.pick.focus == found(c))
        }.buttonStyle(MainButton(quiet: true)).lineLimit(1).minimumScaleFactor(0.7)
        note("Drag the picture to move it. This is the shape your films use.")
    }
    /// Where Blink saw a face, before anybody moved the picture.
    private func found(_ c: Cut) -> [Double]? { app.diary.found.values.lazy.flatMap(\.picks).first { $0.id == c.pick.id }?.focus }

    private func slider(_ name: String, _ value: String, _ to: Binding<Double>, _ range: ClosedRange<Double>, _ low: String, _ high: String) -> some View {
        VStack(spacing: 2) {
            HStack { Text(name).font(.subheadline.weight(.medium)); Spacer(); Text(value).font(.subheadline).monospacedDigit().foregroundStyle(look.soft) }
            Slider(value: to, in: range) { Text(name) } minimumValueLabel: { Image(systemName: low).accessibilityHidden(true) } maximumValueLabel: { Image(systemName: high).accessibilityHidden(true) } onEditingChanged: { if !$0 { commit() } }
                .tint(look.accent).frame(minHeight: 44).accessibilityValue(value)
        }
    }
}

/// Lines a third of the way in, for lining things up.
private struct Thirds: SwiftUI.Shape {
    func path(in r: CGRect) -> Path { var p = Path(); for i in [1.0, 2] { let x = r.minX + r.width * i / 3, y = r.minY + r.height * i / 3; p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY)); p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y)) }; return p }
}
/// Shown over the picture while one clip is being made ready to send.
private struct Handing: View {
    @EnvironmentObject private var films: Films
    var body: some View {
        VStack(spacing: 14) { ProgressView().tint(.white); Text("Getting your clip ready").font(.headline); Button("Stop") { films.stop() }.font(.body.weight(.semibold)).frame(minWidth: 80, minHeight: 44) }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.7))
    }
}

struct ClipTile: View {
    let item: Item, on: Bool
    var number: Int?
    @Environment(\.look) private var look
    var body: some View {
        Still(pick: Rules.rough(item), side: 200, opening: false).frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 13))
            .overlay(alignment: .bottomLeading) { if item.kind == .video { Text(lengthWords(max(1, Int(item.seconds.rounded())))).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.55), in: Capsule()).padding(4) } }
            .overlay(alignment: .topTrailing) { if let number { Text("\(number)").font(.system(size: 12, weight: .bold)).foregroundStyle(look.onAccent).frame(width: 21, height: 21).background(look.accent, in: Circle()).padding(4) } }
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(look.accent, lineWidth: on ? 3.5 : 0) }
            .accessibilityElement().accessibilityLabel(words).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
    private var words: String {
        let kind = item.kind == .video ? "Video, \(lengthWords(max(1, Int(item.seconds.rounded()))))" : item.kind == .live ? "Live Photo" : "Photo"
        return "\(kind), \(item.date.formatted(date: .omitted, time: .shortened))" + (number.map { ", clip \($0)" } ?? "")
    }
}

/// The clip laid out from start to end, with a window over the part that's used.
struct StripBar: View {
    let cut: Cut, moved: (Double) -> Void, done: (Double) -> Void
    @Environment(\.look) private var look
    @State private var frames: [UIImage?] = Array(repeating: nil, count: 9)
    @State private var grab: CGFloat?
    init(cut: Cut, _ moved: @escaping (Double) -> Void, done: @escaping (Double) -> Void) { self.cut = cut; self.moved = moved; self.done = done }

    var body: some View {
        let last = max(0.01, cut.last), start = cut.pick.start
        GeometryReader { g in
            let w = g.size.width, window = max(30, w * CGFloat(cut.span / cut.whole)), room = max(1, w - window), x = room * min(1, max(0, start / last))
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
        .frame(height: 56).accessibilityElement().accessibilityLabel("Which part to use").accessibilityValue("\(start.formatted(.number.precision(.fractionLength(1)))) seconds in")
        .accessibilityAdjustableAction { done(min(last, max(0, start + ($0 == .increment ? 0.5 : -0.5)))) }
        .task(id: cut.pick.id) {
            frames = Array(repeating: nil, count: 9); let p = cut.pick, whole = cut.whole
            guard let film = try? await Library.film(p.id, p.kind) else { return }
            for i in 0..<9 { if Task.isCancelled { return }; let f = await Library.frame(film, at: (Double(i) + 0.5) / 9 * whole, side: 160); if !Task.isCancelled { frames[i] = f } }
        }
    }
}

/// Words for a clip, with the place it was filmed ready to use.
private struct CaptionSheet: View {
    let spot: Spot, n: Int
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @FocusState private var typing: Bool
    private var cut: Cut? { let c = app.cuts(spot); return c.indices.contains(n) ? c[n] : nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("Caption").font(.title3.weight(.semibold)); Spacer(); Button { keep() } label: { Image(systemName: "checkmark") }.buttonStyle(RoundButton()).accessibilityLabel("Done") }
            TextField("What happened?", text: $words, axis: .vertical).lineLimit(1...4).focused($typing).submitLabel(.done).padding(14).background(look.card, in: RoundedRectangle(cornerRadius: 14))
                .onChange(of: words) { _, w in if w.contains("\n") { words = w.replacingOccurrences(of: "\n", with: ""); keep() } else if w.count > 120 { words = String(w.prefix(120)) } }
            if let p = cut.flatMap(app.place), !words.contains(p) { Button { words = words.isEmpty ? p : words + ", " + p } label: { Label(p, systemImage: "mappin.and.ellipse") }.buttonStyle(MainButton(quiet: true)) }
            if !app.film.captions { Text("Captions are turned off for films. You can turn them on when you make one.").font(.footnote).foregroundStyle(look.soft) }
            Spacer(minLength: 0)
        }.padding(16).foregroundStyle(look.text).background(look.bg).presentationDetents([.height(300), .large]).presentationDragIndicator(.visible)
            .onAppear { words = cut?.caption ?? ""; typing = true }.onDisappear { save() }
    }
    private func keep() { save(); dismiss() }
    private func save() { let w = words.trimmingCharacters(in: .whitespacesAndNewlines); if let c = cut, c.caption != w { app.edit(spot) { if $0.indices.contains(n) { $0[n].caption = w } } } }
}

/// Everything in the camera roll, a year at a time, to put clips on a day or in a project.
struct Elsewhere: View {
    let spot: Spot, chosen: ([Item]) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var year = 0
    @State private var months: [(month: Int, items: [Item])] = []
    @State private var picked: [Item] = []
    private var title: String { switch spot { case .day(let d): "Add to \(d.noon.formatted(.dateTime.day().month(.wide)))"; case .project(let p): "Add to \(app.named(p)?.name ?? "project")" } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(title).font(.title3.weight(.semibold)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Menu { ForEach(app.years, id: \.self) { y in Button(String(y)) { year = y } } } label: { HStack(spacing: 5) { Text(String(year)).monospacedDigit(); Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)) }.font(.headline).foregroundStyle(look.text).frame(minHeight: 44) }.accessibilityLabel("Year, \(String(year))")
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(RoundButton()).accessibilityLabel("Close")
            }.padding([.horizontal, .top], 16)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), alignment: .leading, spacing: 4) {
                    ForEach(months, id: \.month) { m in
                        Section { ForEach(m.items, id: \.id) { i in Button { tap(i) } label: { tile(i) }.buttonStyle(.plain) } }
                        header: { Text(Day(year, m.month, 1).monthName).font(.headline).padding(.top, 14).padding(.bottom, 2) }
                    }
                }.padding(.horizontal, 16)
                if months.isEmpty { Text("Nothing from \(String(year))").foregroundStyle(look.soft).padding(40).frame(maxWidth: .infinity) }
            }
            Button(picked.isEmpty ? "Tap the clips you want" : "Add \(count(picked.count, "clip"))") { chosen(picked); dismiss() }.buttonStyle(MainButton()).disabled(picked.isEmpty).padding([.horizontal, .bottom], 16)
        }.foregroundStyle(look.text).background(look.bg).presentationDragIndicator(.visible)
            .onAppear { if case .day(let d) = spot { year = d.year } else { year = app.year } }.onChange(of: year) { fill() }
    }
    private func tap(_ i: Item) { Tap.small(); if let n = picked.firstIndex(where: { $0.id == i.id }) { picked.remove(at: n) } else { picked.append(i) } }
    private func fill() {
        var skip: Day?; if case .day(let d) = spot { skip = d }
        let all = app.items.filter { $0.key.year == year && $0.key != skip }
        months = (1...12).reversed().compactMap { (m: Int) -> (month: Int, items: [Item])? in
            var i: [Item] = []; for (d, x) in all where d.month == m { i += x.filter { !$0.screenshot } }
            i.sort { $0.date > $1.date }; return i.isEmpty ? nil : (month: m, items: i)
        }
    }
    private func tile(_ i: Item) -> some View {
        let n = picked.firstIndex { $0.id == i.id }
        return Color.clear.aspectRatio(1, contentMode: .fit).overlay { Still(pick: Rules.rough(i), side: 200, opening: false) }.clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottomLeading) { if i.kind == .video { Text(lengthWords(max(1, Int(i.seconds.rounded())))).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.55), in: Capsule()).padding(4) } }
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(look.accent, lineWidth: n == nil ? 0 : 4) }
            .overlay(alignment: .topTrailing) { if let n { Text("\(n + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(look.onAccent).frame(minWidth: 24, minHeight: 24).background(look.accent, in: Circle()).padding(6) } }
            .accessibilityElement().accessibilityLabel("\(i.kind == .video ? "Video" : "Photo"), \(i.date.formatted(date: .long, time: .shortened))").accessibilityAddTraits(n == nil ? .isButton : [.isButton, .isSelected])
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
                if let i = app.clips(day).first { Button("Use one anyway") { app.use(i, on: .day(day), at: 0) }.buttonStyle(MainButton()).fixedSize() }
            default: EmptyView()
            }
        }.multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(look.raised, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// Write about the day, hide it, or go back to what Blink picked. In the editor it also has the open clip's own choices.
struct DayMenu: View {
    let spot: Spot
    var editing = false
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    @State private var writing = false
    var body: some View {
        Menu {
            let all = app.cuts(spot), n = min(app.part, max(0, all.count - 1)), project: Bool = { if case .project = spot { return true }; return false }(), own: Bool = { if case .project(let p) = spot { return app.named(p)?.dated == false }; return true }()
            if editing, all.indices.contains(n) {
                Section(all.count > 1 ? "Clip \(n + 1) of \(all.count)" : "This clip") {
                    if n > 0 && own { Button("Move earlier", systemImage: "arrow.left") { move(n, n - 1) } }
                    if n < all.count - 1 && own { Button("Move later", systemImage: "arrow.right") { move(n, n + 1) } }
                    Button(all[n].apart ? "Put back in films" : "Keep out of films", systemImage: all[n].apart ? "film" : "lock") { app.edit(spot) { $0[n].apart.toggle() } }
                    Button("Share this clip", systemImage: "square.and.arrow.up") { app.share(all[n], app.date(spot, n), films) }.disabled(films.making != nil)
                    if all.count > 1 || project { Button("Take this clip off", systemImage: "minus.circle", role: .destructive) { app.edit(spot) { _ = $0.remove(at: n) }; app.part = max(0, n - 1) } }
                }
            }
            if case .day(let day) = spot {
                let c = app.choice(day)
                Section {
                    Button(c.note.isEmpty ? "Write a note" : "Read or change the note", systemImage: "square.and.pencil") { writing = true }
                    if c.cuts != nil { Button("Use Blink's pick", systemImage: "arrow.uturn.backward") { app.part = 0; app.change(day) { $0.cuts = nil } } }
                    Button(c.hidden ? "Show this day" : "Leave this day out", systemImage: c.hidden ? "eye" : "eye.slash") { app.change(day) { $0.hidden.toggle() } }
                }
            }
        } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(RoundButton()).accessibilityLabel("More for this day")
        .sheet(isPresented: $writing) { if case .day(let d) = spot { NoteSheet(day: d).environmentObject(app).environment(\.look, look) } }
    }
    private func move(_ a: Int, _ b: Int) { app.edit(spot) { $0.swapAt(a, b) }; app.part = b }
}

/// Words about a whole day. They stay in the diary, and never go in a film.
struct NoteSheet: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(day.long).font(.title3.weight(.semibold)); Spacer(); Button { dismiss() } label: { Image(systemName: "checkmark") }.buttonStyle(RoundButton()).accessibilityLabel("Done") }
            TextEditor(text: $words).focused($typing).scrollContentBackground(.hidden).padding(10).background(look.card, in: RoundedRectangle(cornerRadius: 16)).accessibilityLabel("Note")
            Text("Notes stay in Blink. They don't go in films.").font(.footnote).foregroundStyle(look.soft)
        }.padding(16).foregroundStyle(look.text).background(look.bg).presentationDragIndicator(.visible)
            .onAppear { words = app.choice(day).note; typing = words.isEmpty }
            .onDisappear { let w = words.trimmingCharacters(in: .whitespacesAndNewlines); if w != app.choice(day).note { app.change(day) { $0.note = w } } }
    }
}
/// The start of a day's note. Tapping it opens the rest.
struct NoteLine: View {
    let day: Day
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var open = false
    var body: some View {
        let n = app.choice(day).note
        if !n.isEmpty {
            Button { open = true } label: { Label(n.replacingOccurrences(of: "\n", with: " "), systemImage: "note.text").font(.subheadline).lineLimit(1).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(look.soft).accessibilityLabel("Note, \(n)")
                .sheet(isPresented: $open) { NoteSheet(day: day).environmentObject(app).environment(\.look, look) }
        }
    }
}

/// The editor as a sheet, for the screens that don't have it built in.
struct DaySheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    let spot: Spot
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) { Text(app.date(spot, app.part).long).font(.title3.weight(.semibold)); if let a = app.about(spot) { Text(a).font(.subheadline).foregroundStyle(look.soft).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
                DayMenu(spot: spot, editing: true); Button { dismiss() } label: { Image(systemName: "checkmark") }.buttonStyle(RoundButton()).accessibilityLabel("Done")
            }
            if case .day(let d) = spot { NoteLine(day: d) }
            DayEditor(spot: spot)
        }.padding(16).padding(.top, 6).foregroundStyle(look.text).background(look.bg).presentationDetents([.large]).presentationDragIndicator(.visible)
            .onChange(of: app.cuts(spot).isEmpty) { _, none in if none, case .project = spot { dismiss() } }
    }
}
extension Spot: Identifiable { var id: String { switch self { case .day(let d): d.key; case .project(let p): p } } }
