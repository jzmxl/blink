import AVKit
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// The finished films. They stay in the app's own folder unless the person moves them.
@MainActor final class Films: ObservableObject {
    struct Film: Identifiable, Equatable { var url: URL, made: Date, seconds: Int; var id: URL { url }; var name: String { url.deletingPathExtension().lastPathComponent } }
    struct Making: Equatable { var name: String, share: Double, day: Day, again = false }
    @Published private(set) var list: [Film] = []
    @Published private(set) var making: Making?
    @Published var note: String?
    @Published private(set) var newest: URL?
    private var job: Task<Void, Never>?, work: Task<[Day], Error>?, left = false, here = true

    init() { Task { await look() } }

    func look() async {
        var out: [Film] = []
        for u in (try? FileManager.default.contentsOfDirectory(at: Store.films, includingPropertiesForKeys: [.creationDateKey])) ?? [] where u.pathExtension == "mp4" {
            out.append(Film(url: u, made: (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast, seconds: Int(((try? await AVURLAsset(url: u).load(.duration).seconds) ?? 0).rounded())))
        }
        list = out.sorted { $0.made > $1.made }
    }

    /// iOS stops video work when the app is left, which could leave frozen moments in a film. So it starts again on return.
    func phase(_ p: ScenePhase) { if p == .background { left = true; here = false; work?.cancel() } else if p == .active { here = true } }

    func make(_ name: String, _ segments: [Segment], _ options: FilmOptions) {
        guard making == nil, !segments.isEmpty else { return }
        making = Making(name: name, share: 0, day: segments[0].day); UIApplication.shared.isIdleTimerDisabled = true; note = nil
        let half = Store.scratch.appendingPathComponent("film-\(UUID().uuidString).mp4")
        job = Task {
            defer { making = nil; UIApplication.shared.isIdleTimerDisabled = false; try? FileManager.default.removeItem(at: half) }
            for attempt in 1...20 {
                left = false
                let work = Task.detached(priority: .userInitiated) { try await FilmMaker(options).make(segments, to: half) { share, day in Task { @MainActor in if self.making != nil { self.making?.share = share; self.making?.day = day } } } }
                self.work = work
                do {
                    let missing = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                    let u = place(name); try FileManager.default.moveItem(at: half, to: u); Store.local(u); newest = u
                    if !missing.isEmpty { note = "\(count(missing.count, "day was", "days were")) left out, as the clips are only in iCloud or have been deleted." }
                    await look(); UINotificationFeedbackGenerator().notificationOccurred(.success); return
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
    private func place(_ name: String) -> URL {
        var n = 1, u = Store.films.appendingPathComponent(name + ".mp4")
        while FileManager.default.fileExists(atPath: u.path) { n += 1; u = Store.films.appendingPathComponent("\(name) (\(n)).mp4") }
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
    @AppStorage("whole") private var whole = true
    @AppStorage("upright") private var upright = true
    @AppStorage("fill") private var fill = true
    @AppStorage("date") private var date = true
    @AppStorage("clipSound") private var clipSound = true
    @AppStorage("music") private var music = ""
    @State private var month = Calendar.current.component(.month, from: Date())
    @State private var picking = false
    @State private var watching: Films.Film?
    @State private var sharing: Films.Film?
    @State private var saving: Films.Film?
    @State private var deleting: Films.Film?

    private var chosen: [Segment] { whole ? app.segments : app.segments.filter { $0.day.month == month } }
    private var name: String { whole ? String(app.year) : "\(Day(app.year, month, 1).monthName) \(String(app.year))" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text("Films").font(.title.weight(.semibold)); Spacer(); YearMenu() }
                if let m = films.making { Progressing(making: m) } else { maker }
                if !films.list.isEmpty {
                    Text("Your films").font(.title3.weight(.semibold)).padding(.top, 6)
                    VStack(spacing: 0) { ForEach(films.list) { f in FilmRow(film: f, watch: { watching = f }, share: { sharing = f }, save: { saving = f }, delete: { deleting = f }); if f != films.list.last { Divider() } } }.padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
                    Text("Films stay inside Blink and out of iPhone backups. If you delete Blink, they go too.").font(.footnote).foregroundStyle(look.soft)
                }
            }.padding(16)
        }.foregroundStyle(look.text).background(look.bg).coveredClock(look.bg)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in if case .success(let u) = r { bring(u) } }
        .fullScreenCover(item: $watching) { Watch(film: $0) }
        .sheet(item: $sharing) { f in ShareSheet(url: f.url) }
        .confirmationDialog("Save to Photos?", isPresented: asked($saving), titleVisibility: .visible) { Button("Save to Photos") { if let f = saving { Task { await films.saveToPhotos(f) } } } } message: { Text("If you use iCloud Photos, your iPhone will upload the film to iCloud once it's there.") }
        .confirmationDialog("Delete this film?", isPresented: asked($deleting), titleVisibility: .visible) { Button("Delete film", role: .destructive) { if let f = deleting { films.delete(f) } } } message: { Text("Your photos and videos aren't touched. You can make the film again.") }
        .alert(films.note ?? "", isPresented: Binding { films.note != nil } set: { if !$0 { films.note = nil } }) { Button("OK") {} }
        .onAppear { if let m = app.segments.last?.day.month, Trial.value("screen") != nil || !app.segments.contains(where: { $0.day.month == month }) { month = m } }
    }
    private func asked(_ b: Binding<Films.Film?>) -> Binding<Bool> { Binding { b.wrappedValue != nil } set: { if !$0 { b.wrappedValue = nil } } }

    private var maker: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Which days", selection: $whole) { Text("Whole year").tag(true); Text("One month").tag(false) }.pickerStyle(.segmented)
            if !whole { Picker("Month", selection: $month) { ForEach(1...12, id: \.self) { Text(Day(app.year, $0, 1).monthName).tag($0) } }.pickerStyle(.menu).tint(look.text).padding(.leading, -12) }
            HStack(spacing: 12) { shape(true, "Upright", 9, 16); shape(false, "Widescreen", 16, 9) }
            VStack(spacing: 0) {
                Toggle("Fill the screen", isOn: $fill).frame(minHeight: 48); Divider()
                Toggle("Show the date", isOn: $date).frame(minHeight: 48); Divider()
                Toggle("Sound from the clips", isOn: $clipSound).frame(minHeight: 48); Divider()
                HStack {
                    VStack(alignment: .leading) { Text("Music"); if !music.isEmpty { Text(URL(fileURLWithPath: music).deletingPathExtension().lastPathComponent).font(.footnote).foregroundStyle(look.soft).lineLimit(1) } }
                    Spacer()
                    if !music.isEmpty { Button("Remove") { try? FileManager.default.removeItem(at: Store.music.appendingPathComponent(music)); music = "" }.frame(minHeight: 44) }
                    Button(music.isEmpty ? "Choose a file" : "Change") { picking = true }.frame(minHeight: 44)
                }.font(.body).tint(look.dark ? look.accent : look.text).frame(minHeight: 48)
            }.tint(look.accent).padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
            Button(chosen.isEmpty ? "Nothing to film yet" : "Make \(name), \(lengthWords(chosen.count))") { make() }.buttonStyle(MainButton()).disabled(chosen.isEmpty)
            if !fill { Text("Clips that don't fit are shown whole, with a soft copy of the picture behind them.").font(.footnote).foregroundStyle(look.soft) }
        }.onAppear { if Trial.value("screen") == "make" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { make() } } }
    }
    private func shape(_ up: Bool, _ title: String, _ w: CGFloat, _ h: CGFloat) -> some View {
        let on = upright == up
        return Button { upright = up; Tap.small() } label: {
            HStack(spacing: 12) { RoundedRectangle(cornerRadius: 4).strokeBorder(on ? look.onAccent : look.text, lineWidth: 2.5).frame(width: w * 1.7, height: h * 1.7); Text(title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7) }
                .frame(maxWidth: .infinity, minHeight: 56).foregroundStyle(on ? look.onAccent : look.text).background(on ? look.accent : look.card, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func make() {
        let tune = Trial.value("music").map { URL(fileURLWithPath: $0) } ?? (music.isEmpty ? nil : Store.music.appendingPathComponent(music))
        app.reel.stop(); films.make(name, chosen, FilmOptions(upright: upright, fill: fill, date: date, sound: clipSound, music: tune, look: look))
    }
    private func bring(_ u: URL) {
        let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
        for old in (try? FileManager.default.contentsOfDirectory(at: Store.music, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: old) }
        let to = Store.music.appendingPathComponent(u.lastPathComponent)
        do { try FileManager.default.copyItem(at: u, to: to); Store.local(to); music = u.lastPathComponent } catch { music = ""; films.note = "That file couldn't be opened." }
    }
}

private struct Progressing: View {
    let making: Films.Making
    @EnvironmentObject private var films: Films
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Making \(making.name)").font(.headline)
            ProgressView(value: making.share).tint(look.accent)
            HStack { Text(making.day.long).foregroundStyle(look.soft); Spacer(); Text(making.share.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit() }.font(.subheadline)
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
