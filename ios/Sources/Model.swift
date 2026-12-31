import Photos
import SwiftUI

/// Where a set of clips belongs.
enum Spot: Hashable { case day(Day), project(String) }

@MainActor final class AppModel: NSObject, ObservableObject {
    enum Access { case ask, all, some, none }

    @Published var access = Access.ask
    @Published private(set) var loaded = false
    @Published private(set) var items: [Day: [Item]] = [:]
    @Published private(set) var diary = Diary()
    /// How many days have been looked at closely, while that's going on.
    @Published private(set) var progress: (done: Int, of: Int)?
    /// Every clip in this year's film.
    @Published private(set) var segments: [Segment] = []
    /// This year's days that have something on them.
    private(set) var filled: [Day] = []
    private var states: [Day: State] = [:], known: [String: Item] = [:], alive: Set<String> = [], towns: [String: String?] = [:]
    @Published var year: Int { didSet { project = nil; if year != oldValue { yearChanged() } } }
    @Published var day: Day { didSet { if day != oldValue { part = 0 } } }
    /// Which of the day's clips is open.
    @Published var part = 0
    /// The project that's open instead of a year.
    @Published var project: String? { didSet { if project != oldValue { part = 0; reel.stop() } } }
    @Published private(set) var trips: [Trip] = []
    /// Something that was sent to Blink, waiting for a yes.
    @Published var arrived: Arrival?
    /// A project that's ready to send, and how far along the next one is.
    @Published var sending: Films.Film?
    @Published var packing: Double?
    var packJob: Task<Void, Never>?, glancing: Task<Void, Never>?
    /// Somewhere to put clips, while they're being chosen.
    @Published var adding: Spot?
    @Published var tab = 0
    @Published var film: FilmOptions { didSet { if let d = try? JSONEncoder().encode(film) { UserDefaults.standard.set(d, forKey: "film") } } }
    @Published var look: Look { didSet { UserDefaults.standard.set(look.rawValue, forKey: "look") } }
    @Published var savedToo: Bool { didSet { UserDefaults.standard.set(savedToo, forKey: "savedToo"); if savedToo != oldValue { measure() } } }
    @Published var sound: Bool { didSet { UserDefaults.standard.set(sound, forKey: "sound") } }
    @Published var problem: String?

    let reel = Reel()
    private var measuring: Task<Void, Never>?, saving: Task<Void, Never>?, reloading: Task<Void, Never>?, watching = false
    private let file = Store.home.appendingPathComponent("diary.json")

    override init() {
        let today = Day(Date())
        day = today; year = today.year
        look = Trial.value("look").flatMap(Look.init(rawValue:)) ?? UserDefaults.standard.string(forKey: "look").flatMap(Look.init(rawValue:)) ?? .wall
        film = FilmOptions.kept()
        savedToo = UserDefaults.standard.bool(forKey: "savedToo")
        sound = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true
        super.init()
        Store.emptyScratch(); open(); check()
        if access == .all || access == .some { load() }
    }

    // MARK: Permission

    func check() { set(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }
    private func set(_ s: PHAuthorizationStatus) { access = s == .authorized ? .all : s == .limited ? .some : s == .notDetermined ? .ask : .none }
    func ask() async { set(await PHPhotoLibrary.requestAuthorization(for: .readWrite)); if access == .all || access == .some { load() } }
    /// Coming back from Settings may have changed what the app can see.
    func returned() { let was = access; check(); if access != was, access == .all || access == .some { load() } else if loaded && progress == nil { measure() } }

    // MARK: The camera roll

    func load() {
        if !watching { watching = true; PHPhotoLibrary.shared().register(self) }
        reloading?.cancel()
        reloading = Task {
            let found = await Task.detached(priority: .userInitiated) { Library.items() }.value
            if Task.isCancelled { return }
            // Photos reports lots of changes that don't matter here. Starting again for each one would mean never finishing.
            if loaded && found == items { return }
            let first = !loaded; items = found; loaded = true
            known = Dictionary(found.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); towns = [:]; ownClips(); Trial.note("\(found.values.map(\.count).reduce(0, +)) items")
            if first { start() }
            refresh(); measure(); findTrips()
        }
    }
    /// Clips that came with projects aren't in the camera roll, so they're listed separately.
    private func ownClips() {
        for e in diary.projects.flatMap(\.entries) { if let u = Library.own(e.cut.pick.id), FileManager.default.fileExists(atPath: u.path) { known[e.cut.pick.id] = Item(id: e.cut.pick.id, kind: e.cut.pick.kind, date: e.date, seconds: e.cut.pick.seconds) } }
        alive = Set(known.keys)
    }
    private func findTrips() {
        let all = items
        Task { trips = await Task.detached(priority: .utility) { Trips.find(all.mapValues { d in d.compactMap { i in i.lat.flatMap { la in i.lon.map { (lat: la, lon: $0) } } } }) }.value }
    }
    /// Opens on this year, or last year if this one has only just begun.
    private func start() {
        if let y = Trial.value("year").flatMap(Int.init) { year = y } else if days(year).count < 14, days(year - 1).count > days(year).count { year -= 1 }
        refresh()
        if let d = Trial.value("day").flatMap(Day.init(key:)) { day = d } else if let last = filled.last { day = last }
    }
    var years: [Int] { Set(items.keys.map(\.year)).union(diary.choices.filter { $0.value.cuts != nil }.keys.compactMap { Day(key: $0)?.year }).union([year]).sorted(by: >) }
    func days(_ y: Int) -> [Day] { days(in: .year(y)) }
    private func yearChanged() { reel.stop(); refresh(); if day.year != year { day = filled.last ?? Day(year, 1, 1) }; if loaded { measure() } }

    /// Looks closely at each day that's new or has changed, newest first, a few at a time.
    func measure() {
        measuring?.cancel()
        let wanted = stale(days(year)); guard !wanted.isEmpty else { progress = nil; glance(); return }
        measuring = Task { await closely(wanted) }
    }
    private func stale(_ d: [Day]) -> [Day] { d.sorted(by: >).filter { diary.found[$0.key]?.mark != Rules.mark(items[$0] ?? [], savedToo: savedToo) } }
    private func closely(_ wanted: [Day]) async {
        let all = items, saved = self.savedToo, total = wanted.count
        progress = (0, total)
        var done = 0, next = 0
        await withTaskGroup(of: (Day, DayFound).self) { group in
            func add() { guard next < wanted.count else { return }; let d = wanted[next]; next += 1; group.addTask(priority: .utility) { (d, await Measure.day(all[d] ?? [], savedToo: saved)) } }
            for _ in 0..<3 { add() }
            for await (d, f) in group {
                if Task.isCancelled { group.cancelAll(); return }
                done += 1; diary.found[d.key] = f; add(); Trial.note("\(d.key) done")
                if done % 4 == 0 || done == total { refresh(); progress = (done, total) }
                if done % 10 == 0 { write() }
            }
        }
        if Task.isCancelled { return }
        progress = nil; refresh(); save(); glance()
    }
    /// Finishes looking at these days, so a film is made from the best second of each.
    func finish(_ d: [Day]) async {
        guard !stale(d).isEmpty else { return }
        // Something else may ask for other days meanwhile, so keep going until these are done.
        for _ in 0..<20 where !Task.isCancelled {
            let wanted = stale(d); if wanted.isEmpty { break }
            measuring?.cancel(); let t = Task { await closely(wanted) }; measuring = t
            await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
        }
        measure()
    }
    func measureAgain() { for d in days(year) { diary.found[d.key] = nil }; refresh(); measure() }

    // MARK: Days

    private func refresh() {
        let list = days(year).sorted(); var now: [Day: State] = [:]
        for d in list { now[d] = work(d) }
        states = now; filled = list.filter { now[$0] == .clip }
        segments = diary.segments(filled, items, alive: alive)
    }
    /// The day's clips, in order.
    func cuts(_ d: Day) -> [Cut] { diary.cuts(d, items[d] ?? [], alive: alive) }
    func choice(_ d: Day) -> Choice { diary.choices[d.key] ?? Choice() }
    /// The clips a day offers: the ones that were measured first, then the rest.
    func clips(_ d: Day) -> [Item] {
        let list = (items[d] ?? []).filter { !$0.screenshot }, order = (diary.found[d.key]?.picks ?? []).map(\.id)
        return order.compactMap { id in list.first { $0.id == id } } + list.filter { !order.contains($0.id) }
    }
    private func best(_ i: Item) -> Pick { diary.found[Day(i.date).key]?.picks.first { $0.id == i.id } ?? Rules.rough(i) }

    /// Changes a day's clips. If they were Blink's picks, they become the person's own.
    func edit(_ d: Day, _ change: (inout [Cut]) -> Void) {
        var mine = cuts(d); change(&mine)
        // Clips Blink can't see at the moment stay on the list, in case they come back.
        let gone = (choice(d).cuts ?? []).filter { !alive.contains($0.pick.id) }
        self.change(d) { $0.cuts = mine.map { $0.settled() } + gone; $0.hidden = false }
    }
    // MARK: Days and projects alike

    func cuts(_ s: Spot) -> [Cut] { switch s { case .day(let d): cuts(d); case .project(let p): entries(p).map(\.cut) } }
    private func entries(_ p: String) -> [Project.Entry] { (named(p)?.entries ?? []).filter { alive.contains($0.cut.pick.id) } }
    func named(_ p: String) -> Project? { diary.projects.first { $0.id == p } }
    func change(_ p: String, _ edit: (inout Project) -> Void) { guard let n = diary.projects.firstIndex(where: { $0.id == p }) else { return }; edit(&diary.projects[n]); save() }
    func add(_ p: Project) { diary.projects.append(p); ownClips(); write() }
    func remove(_ p: String) {
        project = nil; diary.projects.removeAll { $0.id == p }; write()
        // Clips that came with it and aren't used anywhere else go too. The camera roll is never touched.
        let used = Set(diary.projects.flatMap(\.entries).compactMap { Library.own($0.cut.pick.id)?.lastPathComponent })
        for u in (try? FileManager.default.contentsOfDirectory(at: Store.clips, includingPropertiesForKeys: nil)) ?? [] where !used.contains(u.lastPathComponent) { try? FileManager.default.removeItem(at: u) }
    }
    var backup: Backup { diary.backup(known) }
    /// Adds a backup to what's here, and says what happened.
    func restore(_ b: Backup) -> String {
        let x = diary.add(b, known); ownClips(); refresh(); write()
        if x.days + x.projects == 0 { return "Everything in that backup is already here." }
        return "Added \(count(x.days, "day")) and \(count(x.projects, "project"))." + (x.lost > 0 ? " \(count(x.lost, "clip isn't", "clips aren't")) on this iPhone, so Blink's own picks are used until they are." : "")
    }
    /// Puts something just filmed in the camera roll, the same as the Camera app would.
    func keep(_ u: URL) async {
        do {
            try await PHPhotoLibrary.shared().performChanges { let o = PHAssetResourceCreationOptions(); o.originalFilename = "IMG_Blink.mov"; PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: u, options: o) }
            let t = Day(Date()); year = t.year; day = t; tab = 0
        } catch { problem = "That clip couldn't be saved to Photos." }
        try? FileManager.default.removeItem(at: u)
    }
    /// The day a clip was filmed.
    func date(_ s: Spot, _ n: Int) -> Day { switch s { case .day(let d): return d; case .project(let p): let e = entries(p); return e.indices.contains(n) ? Day(e[n].date) : day } }
    /// What else was filmed that day.
    func clips(_ s: Spot, _ n: Int) -> [Item] { clips(date(s, n)) }
    func edit(_ s: Spot, _ change: (inout [Cut]) -> Void) {
        switch s {
        case .day(let d): edit(d, change)
        case .project(let p):
            let was = entries(p), dates = Dictionary(was.map { ($0.cut.pick.id, $0.date) }, uniquingKeysWith: { a, _ in a }); var mine = was.map(\.cut); change(&mine)
            let open = mine.indices.contains(part) ? mine[part] : nil
            self.change(p) { x in
                let gone = x.entries.filter { !alive.contains($0.cut.pick.id) }
                x.entries = mine.map { Project.Entry(cut: $0.settled(), date: dates[$0.pick.id] ?? known[$0.pick.id]?.date ?? Date()) } + gone; x.settle()
            }
            // Date order may have moved it, so stay on the same clip.
            if let open, let n = cuts(s).firstIndex(where: { $0.pick.id == open.pick.id && $0.pick.start == open.settled().pick.start }) { part = n }
        }
    }
    func use(_ i: Item, on s: Spot, at n: Int) { let p = best(i); edit(s) { if $0.indices.contains(n) { $0[n] = $0[n].swapped(p) } else { $0.append(Cut(p)) } }; learn(s, i.id) }
    func add(_ i: [Item], on s: Spot) {
        let p = i.map(best); edit(s) { $0 += p.map(Cut.init) }; i.forEach { learn(s, $0.id) }
        if let last = p.last, let n = cuts(s).lastIndex(where: { $0.pick.id == last.id }) { part = n }
    }
    /// Live Photos don't say how long they are until they're opened.
    private func learn(_ s: Spot, _ id: String) {
        guard cuts(s).contains(where: { $0.pick.id == id && $0.pick.kind == .live && $0.pick.seconds == 0 }) else { return }
        Task {
            guard let film = try? await Library.film(id, .live), let t = try? await film.load(.duration).seconds, t > 0 else { return }
            edit(s) { for n in $0.indices where $0[n].pick.id == id && $0[n].pick.seconds == 0 { $0[n].pick.seconds = t } }
        }
    }
    func change(_ d: Day, _ edit: (inout Choice) -> Void) { diary.change(d, edit); refresh(); save() }
    enum State { case clip, hidden, inCloud, skipped, empty }
    func state(_ d: Day) -> State { d.year == year ? states[d] ?? .empty : work(d) }
    private func work(_ d: Day) -> State {
        if choice(d).hidden { return .hidden }; if !cuts(d).isEmpty { return .clip }
        guard let f = diary.found[d.key], !(items[d] ?? []).isEmpty else { return .empty }
        return f.inCloud > 0 ? .inCloud : f.skipped > 0 ? .skipped : .empty
    }
    var inCloud: [Day] { days(year).filter { state($0) == .inCloud }.sorted() }
    func step(_ by: Int) -> Day? { by > 0 ? filled.first { $0 > day } : filled.last { $0 < day } }
    var checked: Int { filled.filter { choice($0).checked }.count }

    /// The town a clip was filmed in.
    func place(_ c: Cut) -> String? {
        if let n = towns[c.pick.id] { return n }
        let n = known[c.pick.id].flatMap(Atlas.name); towns[c.pick.id] = .some(n); return n
    }
    /// A line about the day: what was written on it, or else where it was.
    func about(_ s: Spot) -> String? { switch s { case .day(let d): about(d); case .project: cuts(s).indices.contains(part) ? about(cuts(s)[part]) : nil } }
    private func about(_ c: Cut) -> String? { c.caption.isEmpty ? place(c) : c.caption }
    func about(_ d: Day) -> String? { let c = cuts(d); return c.first { !$0.caption.isEmpty }?.caption ?? c.first.flatMap(place) }

    // MARK: Films

    /// Days with something in the camera roll, or with a clip put on them from another date.
    func days(in r: FilmRange) -> [Day] { Set(items.keys.filter(r.has)).union(diary.choices.filter { $0.value.cuts != nil }.keys.compactMap(Day.init(key:)).filter(r.has)).sorted() }
    func segments(in r: FilmRange, stars: Bool) -> [Segment] {
        switch r {
        case .project(let p): return named(p)?.segments(alive: alive, starsOnly: stars) ?? []
        case .best: return Rules.highlights(diary.segments(days(in: r), items, alive: alive), most: 60)
        default: return diary.segments(days(in: r), items, alive: alive, starsOnly: stars)
        }
    }
    func name(_ r: FilmRange) -> String {
        switch r {
        case .year(let y): return String(y)
        case .month(let y, let m): return "\(Day(y, m, 1).monthName) \(y)"
        case .dates(let a, let b):
            if let t = trips.first(where: { $0.first == min(a, b) && $0.last == max(a, b) }) { return (tripName(t).components(separatedBy: ", ").first ?? "Trip") + " " + String(t.first.year) }
            return a == b ? a.short : "\(min(a, b).short) to \(max(a, b).short)"
        case .best(let y): return "\(y) in a minute"
        case .project(let p): return (named(p)?.name ?? "Project").components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: " ")
        }
    }
    func tripName(_ t: Trip) -> String { Atlas.name(t.lat, t.lon) ?? "Trip" }
    func make(_ r: FilmRange, _ films: Films) {
        reel.stop(); let o = film, big: Bool = { if case .best = r { return false }; return o.stars }()
        films.make(name(r) + (big ? ", big moments" : ""), o, look) { [weak self] in
            guard let self else { return [] }
            await self.finish(self.days(in: r)); return self.placed(self.segments(in: r, stars: big), o)
        }
    }
    /// One clip by itself, ready to send to somebody.
    func share(_ c: Cut, _ d: Day, _ films: Films) {
        reel.stop(); var plain = film; plain.music = ""; plain.beat = false; plain.speed = 1; let o = plain
        films.make(d.noon.formatted(.dateTime.day().month(.wide).year()), o, look, handOver: true) { [weak self] in self?.placed([Segment(day: d, cut: c)], o) ?? [] }
    }
    func placed(_ s: [Segment], _ o: FilmOptions) -> [Segment] { o.places ? s.map { var x = $0; x.place = place($0.cut); return x } : s }

    // MARK: Keeping it

    private func open() {
        guard let data = try? Data(contentsOf: file) else { return }
        if let d = try? JSONDecoder().decode(Diary.self, from: data) { diary = d } else {
            // Never write over something that can't be read.
            try? FileManager.default.moveItem(at: file, to: Store.home.appendingPathComponent("diary-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }
    private func save() {
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { write() } }
    }
    func write() {
        do { try JSONEncoder().encode(diary).write(to: file, options: .atomic); Store.local(file) }
        catch { problem = "Your choices couldn't be saved. Your iPhone may be out of space." }
    }
}

extension AppModel: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ c: PHChange) { Task { @MainActor in self.changed() } }
    private func changed() {
        reloading?.cancel()
        reloading = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { load() } }
    }
}

/// Lets the automatic checks open a certain screen. It only works in the simulator.
enum Trial {
    static func value(_ k: String) -> String? {
        #if targetEnvironment(simulator)
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: "-" + k).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
        #else
        return nil
        #endif
    }
    static func note(_ s: String) {
        #if targetEnvironment(simulator)
        let u = URL.documentsDirectory.appendingPathComponent("notes.txt"), line = Data("\(Date().formatted(date: .omitted, time: .standard)) \(s)\n".utf8)
        if let h = try? FileHandle(forWritingTo: u) { _ = try? h.seekToEnd(); try? h.write(contentsOf: line); try? h.close() } else { try? line.write(to: u) }
        #endif
    }
}

extension FilmOptions {
    /// What was used last time. Version 1.0 kept some of these one by one.
    static func kept() -> FilmOptions {
        let d = UserDefaults.standard; var o = FilmOptions()
        if let x = d.data(forKey: "film").flatMap({ try? JSONDecoder().decode(FilmOptions.self, from: $0) }) { o = x } else {
            if d.object(forKey: "upright") as? Bool == false { o.shape = .wide }
            if d.object(forKey: "fill") as? Bool == false { o.fill = false }
            if d.object(forKey: "date") as? Bool == false { o.date = false }
            if d.object(forKey: "clipSound") as? Bool == false { o.sound = false }
            o.music = d.string(forKey: "music") ?? ""
        }
        if let t = Trial.value("film"), let x = try? JSONDecoder().decode(FilmOptions.self, from: Data(t.utf8)) { o = x }
        return o
    }
    var size: CGSize { CGSize(width: pixels.w, height: pixels.h) }
    var tune: URL? { music.isEmpty ? nil : Trial.value("music").map { URL(fileURLWithPath: $0) } ?? Store.music.appendingPathComponent(music) }
}
