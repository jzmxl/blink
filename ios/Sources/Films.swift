import AVKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// The finished films. They stay in the app's own folder unless the person moves them.
@MainActor final class Films: ObservableObject {
    struct Film: Identifiable, Equatable { var url: URL, made: Date, seconds: Int; var id: URL { url }; var name: String { url.deletingPathExtension().lastPathComponent } }
    struct Making: Equatable {
        var name: String, share = 0.0, day: Day? = nil, again = false
        /// Still choosing the best second of days nobody has looked at yet.
        var choosing = true
        /// One clip on its way to somebody, not a film to keep.
        var handOver = false
    }
    @Published private(set) var list: [Film] = []
    @Published private(set) var making: Making?
    @Published var note: String?
    @Published private(set) var newest: URL?
    /// A clip that's ready to send.
    @Published var handed: Film?
    private var job: Task<Void, Never>?, work: Task<[Day], Error>?, left = false, here = true

    init() { Task { await gather() } }

    func gather() async {
        var out: [Film] = []
        for u in (try? FileManager.default.contentsOfDirectory(at: Store.films, includingPropertiesForKeys: [.creationDateKey])) ?? [] where u.pathExtension == "mp4" {
            out.append(Film(url: u, made: (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast, seconds: Int(((try? await AVURLAsset(url: u).load(.duration).seconds) ?? 0).rounded())))
        }
        list = out.sorted { $0.made > $1.made }
    }

    /// iOS stops video work when the app is left, which could leave frozen moments in a film. So it starts again on return.
    func phase(_ p: ScenePhase) { if p == .background { left = true; here = false; work?.cancel() } else if p == .active { here = true } }

    func make(_ name: String, _ options: FilmOptions, _ look: Look, handOver: Bool = false, _ choose: @escaping @MainActor () async -> [Segment]) {
        guard making == nil else { return }
        making = Making(name: name, handOver: handOver); UIApplication.shared.isIdleTimerDisabled = true; note = nil
        let half = Store.scratch.appendingPathComponent("film-\(UUID().uuidString).mp4")
        job = Task {
            defer { making = nil; UIApplication.shared.isIdleTimerDisabled = false; try? FileManager.default.removeItem(at: half) }
            let segments = await choose(); if Task.isCancelled { return }
            guard !segments.isEmpty else { note = "There's nothing on those days to make a film from."; return }
            making?.choosing = false; making?.day = segments[0].day
            for attempt in 1...20 {
                left = false
                let work = Task.detached(priority: .userInitiated) { try await FilmMaker(options, look).make(segments, to: half) { share, day in Task { @MainActor in if self.making != nil { self.making?.share = share; self.making?.day = day } } } }
                self.work = work
                do {
                    let missing = Set(try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() })
                    let u = place(name, in: handOver ? Store.scratch : Store.films); try FileManager.default.moveItem(at: half, to: u); Store.local(u)
                    if handOver { handed = Film(url: u, made: Date(), seconds: 1); return }
                    newest = u
                    if !missing.isEmpty { note = "\(count(missing.count, "day was", "days were")) left out, as the clips are only in iCloud or have been deleted." }
                    await gather(); UINotificationFeedbackGenerator().notificationOccurred(.success); return
                } catch {
                    if Task.isCancelled { return }
                    Trial.note("film stopped, left the app \(left): \(error)")
                    guard left, attempt < 20 else { note = error.localizedDescription; return }
                    while !here { try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return } }
                    making?.share = 0; making?.again = true
                }
            }
        }
    }
    func stop() { job?.cancel() }
    private func place(_ name: String, in folder: URL) -> URL {
        var n = 1, u = folder.appendingPathComponent(name + ".mp4")
        while FileManager.default.fileExists(atPath: u.path) { n += 1; u = folder.appendingPathComponent("\(name) (\(n)).mp4") }
        return u
    }
    func delete(_ f: Film) { try? FileManager.default.removeItem(at: f.url); list.removeAll { $0 == f }; if newest == f.url { newest = nil } }
    func saveToPhotos(_ f: Film) async {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { note = "Blink isn't allowed to add to Photos. You can change that in Settings."; return }
        do {
            try await PHPhotoLibrary.shared().performChanges { let o = PHAssetResourceCreationOptions(); o.originalFilename = "Blink " + f.url.lastPathComponent; PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: f.url, options: o) }
            note = "Saved to Photos."
        } catch { note = "The film couldn't be saved to Photos." }
    }
}

struct FilmsScreen: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    @State private var choosing = false
    @State private var preset: Ready?
    @State private var watching: Films.Film?
    @State private var sharing: Films.Film?
    @State private var saving: Films.Film?
    @State private var deleting: Films.Film?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Films").font(.title.weight(.semibold)).frame(minHeight: 44)
                if let m = films.making, !m.handOver { Progressing(making: m) }
                else { Button("Make a film") { app.reel.stop(); choosing = true }.buttonStyle(MainButton()).disabled(films.making != nil) }
                ready
                if films.list.isEmpty {
                    if films.making == nil { Text("A year, a month or a trip, a second at a time. Choose the shape, the music and how it looks.").foregroundStyle(look.soft) }
                } else {
                    Text("Your films").font(.title3.weight(.semibold)).padding(.top, 6)
                    VStack(spacing: 0) { ForEach(films.list) { f in FilmRow(film: f, watch: { watching = f }, share: { sharing = f }, save: { saving = f }, delete: { deleting = f }); if f != films.list.last { Divider() } } }.padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
                    Text("Films stay inside Blink and out of iPhone backups. If you delete Blink, they go too.").font(.footnote).foregroundStyle(look.soft)
                }
            }.padding(16)
        }.foregroundStyle(look.text).background(look.bg).coveredClock(look.bg)
        .sheet(isPresented: $choosing) { FilmChooser().environmentObject(app).environmentObject(films).environment(\.look, look) }
        .sheet(item: $preset) { FilmChooser(preset: $0.range).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .fullScreenCover(item: $watching) { Watch(film: $0) }
        .sheet(item: $sharing) { f in ShareSheet(url: f.url) }
        .confirmationDialog("Save to Photos?", isPresented: asked($saving), titleVisibility: .visible) { Button("Save to Photos") { if let f = saving { Task { await films.saveToPhotos(f) } } } } message: { Text("If you use iCloud Photos, your iPhone will upload the film to iCloud once it's there.") }
        .confirmationDialog("Delete this film?", isPresented: asked($deleting), titleVisibility: .visible) { Button("Delete film", role: .destructive) { if let f = deleting { films.delete(f) } } } message: { Text("Your photos and videos aren't touched. You can make the film again.") }
        .alert(films.note ?? "", isPresented: Binding { films.note != nil } set: { if !$0 { films.note = nil } }) { Button("OK") {} }
        .onAppear { if Trial.value("screen") == "maker" { if let p = Trial.value("preset") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { preset = p == "trip" ? app.trips.first.map { Ready(range: .dates($0.first, $0.last), title: "", about: "", face: nil) } : Ready(range: .best(app.year), title: "", about: "", face: nil) } } else { choosing = true } } else if Trial.value("screen") == "make" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { app.make(FilmRange.trial(app), films) } } }
    }
    /// Films that only need a yes: the best of the year, and each trip away.
    private struct Ready: Identifiable { var range: FilmRange, title: String, about: String, face: Cut?; var id: FilmRange { range } }
    private var suggestions: [Ready] {
        var out: [Ready] = []; let y = app.year, now = Day(Date()), star = app.filled.max { score($0) < score($1) }.flatMap { app.cuts($0).first }
        // Around New Year, the whole year comes first.
        if app.filled.count > 1, (now.month == 12 && now.day > 25 && now.year == y) || (now.month == 1 && now.year == y + 1) { out.append(Ready(range: .year(y), title: "All of \(y)", about: count(app.filled.count, "day"), face: star)) }
        if app.filled.count > 90 { out.append(Ready(range: .best(y), title: "\(y) in a minute", about: "The best 60 clips", face: app.cuts(app.filled[app.filled.count / 2]).first)) }
        for t in app.trips.prefix(20) {
            let days = app.days(in: .dates(t.first, t.last)); guard let best = days.max(by: { score($0) < score($1) }), let c = app.cuts(best).first else { continue }
            let same = t.first.month == t.last.month && t.first.year == t.last.year
            out.append(Ready(range: .dates(t.first, t.last), title: app.tripName(t), about: (same ? "\(t.first.day)" : t.first.noon.formatted(.dateTime.day().month(.abbreviated))) + " to " + t.last.short, face: c))
        }
        return out
    }
    private func score(_ d: Day) -> Double { app.diary.found[d.key]?.picks.first?.score ?? 0 }
    @ViewBuilder private var ready: some View {
        let list = suggestions
        if !list.isEmpty {
            Text("Ready to make").font(.title3.weight(.semibold)).padding(.top, 6)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(list) { r in
                        Button { app.reel.stop(); preset = r } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Group { if let c = r.face { Still(cut: c, side: 500) } else { look.raised } }.frame(width: 156, height: 156).clipShape(RoundedRectangle(cornerRadius: 18))
                                Text(r.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading); Text(r.about).font(.subheadline).foregroundStyle(look.soft).lineLimit(1)
                            }.frame(width: 156, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                    }
                }.padding(.horizontal, 16)
            }.frame(height: 236).padding(.horizontal, -16)
        }
    }
    private func asked(_ b: Binding<Films.Film?>) -> Binding<Bool> { Binding { b.wrappedValue != nil } set: { if !$0 { b.wrappedValue = nil } } }
}
extension FilmRange {
    /// Lets the automatic checks film a few days instead of a year.
    @MainActor static func trial(_ app: AppModel) -> FilmRange {
        if Trial.value("preset") == "project", let p = app.diary.projects.last { return .project(p.id) }; if Trial.value("preset") == "best" { return .best(app.year) }
        if let a = Trial.value("from").flatMap(Day.init(key:)), let b = Trial.value("to").flatMap(Day.init(key:)) { return .dates(a, b) }
        return .month(app.year, app.filled.last?.month ?? 12)
    }
}

private struct Progressing: View {
    let making: Films.Making
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    private var share: Double { making.choosing ? app.progress.map { Double($0.done) / Double(max(1, $0.of)) } ?? 0 : making.share }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Making \(making.name)").font(.headline)
            ProgressView(value: share).tint(look.accent)
            HStack { Text(making.choosing ? "Choosing the best clips" : making.day?.long ?? "").foregroundStyle(look.soft); Spacer(); Text(share.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit() }.font(.subheadline)
            Text(making.again ? "Blink had to start again because you left the app. Keep it open until this finishes." : "Keep Blink open until this finishes.").font(.footnote).foregroundStyle(look.soft)
            Button("Stop") { films.stop() }.buttonStyle(MainButton(quiet: true))
        }.padding(16).background(look.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct FilmRow: View {
    let film: Films.Film, watch: () -> Void, share: () -> Void, save: () -> Void, delete: () -> Void
    @Environment(\.look) private var look
    @State private var image: UIImage?
    var body: some View {
        HStack(spacing: 12) {
            Button(action: watch) {
                HStack(spacing: 12) {
                    look.raised.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }.overlay { Image(systemName: "play.fill").font(.system(size: 14)).foregroundStyle(.white).shadow(radius: 3) }.frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) { Text(film.name).font(.body.weight(.semibold)); Text("\(lengthWords(film.seconds)), made \(film.made.formatted(date: .abbreviated, time: .omitted))").font(.subheadline).foregroundStyle(look.soft) }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Play \(film.name), \(lengthWords(film.seconds))")
            Menu { Button("Share", systemImage: "square.and.arrow.up", action: share); Button("Save to Photos", systemImage: "photo.badge.arrow.down", action: save); Button("Delete", systemImage: "trash", role: .destructive, action: delete) }
                label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle()) }.tint(look.text).accessibilityLabel("More for \(film.name)")
        }.padding(.vertical, 10).task(id: film.url) { image = await Library.frame(AVURLAsset(url: film.url), at: 0.5, side: 240) }
    }
}

/// Plays a finished film with the usual iPhone controls.
struct Watch: UIViewControllerRepresentable {
    let film: Films.Film
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        let v = AVPlayerViewController(); v.player = AVPlayer(url: film.url); v.player?.play(); return v
    }
    func updateUIViewController(_ v: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ v: AVPlayerViewController, coordinator: ()) { v.player?.pause() }
}
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let v = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // Saving to Photos has its own button, because it needs the iCloud warning.
        v.excludedActivityTypes = [.saveToCameraRoll]; return v
    }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}
