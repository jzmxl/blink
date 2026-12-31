import SwiftUI
import UniformTypeIdentifiers

/// Everything about a film before it's made, with a picture of how it will look.
struct FilmChooser: View {
    enum Span: String, CaseIterable { case year, month, dates; var name: String { switch self { case .year: "Year"; case .month: "Month"; case .dates: "Dates" } } }
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var span = Trial.value("range").flatMap(Span.init(rawValue:)) ?? .year
    @State private var month = 1
    @State private var from = Date()
    @State private var to = Date()
    @State private var bringing = false
    /// How fast the music is, or nothing if it has no clear beat.
    @State private var tempo: Int?
    @State private var listening = false
    /// A film that already knows its days: a trip, a project, or the best of a year.
    private let preset: FilmRange?
    init(preset: FilmRange? = nil) {
        self.preset = preset
        if case .dates(let a, let b)? = preset { _span = State(initialValue: .dates); _from = State(initialValue: a.noon); _to = State(initialValue: b.noon) }
    }
    /// These choose their own clips, so there are no days to pick.
    private var fixed: Bool { switch preset { case .best?, .project?: true; default: false } }

    private var range: FilmRange {
        if fixed, let preset { return preset }
        return switch span { case .year: .year(app.year); case .month: .month(app.year, month); case .dates: .dates(Day(from), Day(to)) }
    }

    var body: some View {
        let list = app.segments(in: range, stars: app.film.stars)
        VStack(spacing: 0) {
            HStack { Text(preset == nil ? "Make a film" : app.name(range)).font(.title3.weight(.semibold)).lineLimit(1); Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(RoundButton()).accessibilityLabel("Close") }.padding([.horizontal, .top], 16).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SampleFrame(segment: sample(list))
                    if !fixed { part("Days") { days } } else if case .project? = preset { card { Toggle("Only big moments", isOn: $app.film.stars).frame(minHeight: 50) } }
                    part("Picture") { picture(sample(list)) }
                    part("Speed and sound") { sound }
                    part("Words") { words }
                }.padding(16)
            }.defaultScrollAnchor(Trial.value("end") == nil ? .top : .bottom)
            VStack(spacing: 0) {
                Divider()
                Button(list.isEmpty ? (app.film.stars ? "No big moments on those days" : "Nothing on those days") : "Make film, \(length(list))") { app.make(range, films); dismiss() }.buttonStyle(MainButton()).disabled(list.isEmpty || films.making != nil).padding(16)
            }
        }
        .foregroundStyle(look.text).background(look.bg).presentationDragIndicator(.visible)
        .fileImporter(isPresented: $bringing, allowedContentTypes: [.audio]) { r in if case .success(let u) = r { bring(u) } }
        .onAppear {
            month = app.day.month
            if preset == nil, let last = app.items.keys.max() { to = last.noon; from = max(app.items.keys.min() ?? last, Day(last.year, last.month, 1)).noon }
        }
        .task(id: app.film.music) { await listen() }
    }
    private func part<V: View>(_ title: String, @ViewBuilder _ inside: () -> V) -> some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline); inside() } }
    private func card<V: View>(@ViewBuilder _ inside: () -> V) -> some View { VStack(spacing: 0) { inside() }.tint(look.accent).padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20)) }
    /// A clip with words on it shows the most, so use one if there is one. Otherwise the best clip.
    private func sample(_ list: [Segment]) -> Segment? { list.first { !$0.cut.caption.isEmpty } ?? list.max { $0.pick.score < $1.pick.score } }
    private func length(_ list: [Segment]) -> String { lengthWords(max(1, Timing.seconds(Timing.frames(list.map(\.cut.span), speed: app.film.speed)))) }

    // MARK: Days

    @ViewBuilder private var days: some View {
        Choices(Span.allCases, on: $span) { $0.name }
        card {
            switch span {
            case .year, .month:
                HStack { Text("Year"); Spacer(); Picker("Year", selection: $app.year) { ForEach(app.years, id: \.self) { Text(String($0)).tag($0) } }.labelsHidden().tint(look.text) }.frame(minHeight: 50)
                if span == .month { Divider(); HStack { Text("Month"); Spacer(); Picker("Month", selection: $month) { ForEach(1...12, id: \.self) { Text(Day(app.year, $0, 1).monthName).tag($0) } }.labelsHidden().tint(look.text) }.frame(minHeight: 50) }
            case .dates:
                DatePicker("From", selection: $from, in: ...Date(), displayedComponents: .date).frame(minHeight: 50); Divider()
                DatePicker("To", selection: $to, in: ...Date(), displayedComponents: .date).frame(minHeight: 50)
            }
            Divider(); Toggle("Only big moments", isOn: $app.film.stars).frame(minHeight: 50)
        }
    }

    // MARK: Picture

    @ViewBuilder private func picture(_ s: Segment?) -> some View {
        Choices(all: FilmShape.allCases, on: $app.film.shape, name: \.name) { x in
            HStack(spacing: 8) { RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 2.5).frame(width: x.sides.w * 13, height: x.sides.h * 13); Text(x.name) }
        }
        Filters(segment: s)
        card {
            Toggle("Fill the screen", isOn: $app.film.fill).frame(minHeight: 50); Divider()
            Toggle(isOn: $app.film.uhd) { VStack(alignment: .leading, spacing: 2) { Text("4K"); Text("Sharper, but a bigger file that takes longer").font(.footnote).foregroundStyle(look.soft) } }.padding(.vertical, 8)
        }
        if !app.film.fill { Text("Behind pictures that don't fit").font(.subheadline).foregroundStyle(look.soft); Choices(Backdrop.allCases, on: $app.film.backdrop) { $0.name } }
    }

    // MARK: Speed and sound

    @ViewBuilder private var sound: some View {
        Choices(FilmOptions.speeds, on: $app.film.speed) { $0.formatted(.number.precision(.fractionLength(0...1))) + "×" }
        card {
            Toggle("Sound from the clips", isOn: $app.film.sound).frame(minHeight: 50); Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text("Your own music"); if !app.film.music.isEmpty { Text(URL(fileURLWithPath: app.film.music).deletingPathExtension().lastPathComponent).font(.footnote).foregroundStyle(look.soft).lineLimit(1) } }
                Spacer()
                if !app.film.music.isEmpty { Button("Remove") { try? FileManager.default.removeItem(at: Store.music.appendingPathComponent(app.film.music)); app.film.music = "" }.frame(minHeight: 44) }
                Button(app.film.music.isEmpty ? "Choose a file" : "Change") { bringing = true }.frame(minHeight: 44)
            }.tint(look.dark ? look.accent : look.text).frame(minHeight: 50)
            if !app.film.music.isEmpty {
                Divider()
                Toggle(isOn: $app.film.beat) { VStack(alignment: .leading, spacing: 2) { Text("Cut on the beat"); Text(listening ? "Listening to it" : tempo.map { "About \($0) beats a minute" } ?? "This music has no clear beat").font(.footnote).foregroundStyle(look.soft) } }.disabled(!listening && tempo == nil).padding(.vertical, 8)
            }
        }
    }
    private func listen() async {
        tempo = nil; guard let u = app.film.tune else { listening = false; return }
        listening = true; let p = await Tune.shared.pulse(u); if Task.isCancelled { return }
        if p.beats.count > 1 { tempo = Int((60 * Double(p.beats.count - 1) / max(0.1, p.beats.last! - p.beats[0])).rounded()) }
        listening = false
    }
    private func bring(_ u: URL) {
        let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
        for old in (try? FileManager.default.contentsOfDirectory(at: Store.music, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: old) }
        let to = Store.music.appendingPathComponent(u.lastPathComponent)
        do { try FileManager.default.copyItem(at: u, to: to); Store.local(to); Task { await Tune.shared.forget(to); app.film.music = ""; app.film.music = u.lastPathComponent; await listen() } } catch { app.film.music = ""; films.note = "That file couldn't be opened." }
    }

    // MARK: Words

    @ViewBuilder private var words: some View {
        card {
            Toggle("Date", isOn: $app.film.date).frame(minHeight: 50); Divider()
            Toggle("Captions", isOn: $app.film.captions).frame(minHeight: 50); Divider()
            Toggle(isOn: $app.film.places) { VStack(alignment: .leading, spacing: 2) { Text("Places"); Text("The town each clip was filmed in").font(.footnote).foregroundStyle(look.soft) } }.padding(.vertical, 8)
        }
        if app.film.date || app.film.captions || app.film.places {
            Choices(all: Corner.allCases, on: $app.film.corner, name: \.name) { x in
                RoundedRectangle(cornerRadius: 4).strokeBorder(lineWidth: 2).frame(width: 40, height: 28)
                    .overlay(alignment: Alignment(horizontal: x.left ? .leading : .trailing, vertical: x.top ? .top : .bottom)) { RoundedRectangle(cornerRadius: 2).frame(width: 15, height: 7).padding(5) }
            }
        }
    }
}

/// One moment of the film, drawn the same way the film will be.
private struct SampleFrame: View {
    let segment: Segment?
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var image: UIImage?
    var body: some View {
        let s = app.film.shape.sides, k = min(270 / s.h, 330 / s.w), size = CGSize(width: s.w * k, height: s.h * k)
        look.raised.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else if segment == nil { Image(systemName: "film").font(.largeTitle).foregroundStyle(look.soft) } }
            .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 16)).frame(maxWidth: .infinity).frame(height: 270).accessibilityElement().accessibilityLabel("How the film will look")
            .task(id: Wanted(film: app.film, look: look, segment: segment)) {
                guard var x = segment else { image = nil; return }
                var o = app.film; o.uhd = false; x = app.placed([x], o)[0]
                let i = await FilmMaker(o, look).sample(x, width: (size.width * 3).rounded()); if !Task.isCancelled, let i { image = i }
            }
    }
    private struct Wanted: Equatable { var film: FilmOptions, look: Look, segment: Segment? }
}

private struct Filters: View {
    let segment: Segment?
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @State private var faces: [FilmFilter: UIImage] = [:]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(FilmFilter.allCases, id: \.self) { f in
                    let on = app.film.filter == f
                    Button { app.film.filter = f; Tap.small() } label: {
                        VStack(spacing: 5) {
                            look.raised.overlay { if let i = faces[f] { Image(uiImage: i).resizable().scaledToFill() } }.frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 13)).overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(look.accent, lineWidth: on ? 3.5 : 0) }
                            Text(f.name).font(.caption.weight(on ? .semibold : .regular)).lineLimit(1)
                        }
                    }.buttonStyle(.plain).accessibilityLabel(f.name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal, 16)
        }.padding(.horizontal, -16)
        .task(id: segment?.id) {
            guard let c = segment?.cut else { return }
            for f in FilmFilter.allCases {
                var o = FilmOptions(); o.shape = .square; o.date = false; o.captions = false; o.filter = f
                let i = await FilmMaker(o, look).sample(Segment(day: Day(2026, 1, 1), cut: c), width: 216); if Task.isCancelled { return }
                faces[f] = i
            }
        }
    }
}
