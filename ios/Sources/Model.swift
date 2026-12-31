import Photos
import SwiftUI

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
    private var states: [Day: State] = [:], known: [String: Item] = [:], alive: Set<String> = [], named: [String: String?] = [:]
    @Published var year: Int { didSet { if year != oldValue { yearChanged() } } }
    @Published var day: Day { didSet { if day != oldValue { part = 0 } } }
    /// Which of the day's clips is open.
    @Published var part = 0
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
            known = Dictionary(found.values.joined().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); alive = Set(known.keys); Trial.note("\(found.values.map(\.count).reduce(0, +)) items")
            if first { start() }
            refresh(); measure()
        }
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
        let wanted = stale(days(year)); guard !wanted.isEmpty else { progress = nil; return }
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
        progress = nil; refresh(); save()
    }
    /// Finishes looking at these days, so a film is made from the best second of each.
    private func finish(_ d: [Day]) async {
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
    func use(_ i: Item, on d: Day, at n: Int) { let p = best(i); edit(d) { if $0.indices.contains(n) { $0[n] = $0[n].swapped(p) } else { $0.append(Cut(p)) } }; learn(d, i.id) }
    func add(_ i: Item, on d: Day) { let p = best(i); edit(d) { $0.append(Cut(p)) }; if d == day { part = max(0, cuts(d).count - 1) }; learn(d, i.id) }
    func change(_ d: Day, _ edit: (inout Choice) -> Void) { diary.change(d, edit); refresh(); save() }
    /// Live Photos don't say how long they are until they're opened.
    private func learn(_ d: Day, _ id: String) {
        guard cuts(d).contains(where: { $0.pick.id == id && $0.pick.kind == .live && $0.pick.seconds == 0 }) else { return }
        Task {
            guard let film = try? await Library.film(id, .live), let s = try? await film.load(.duration).seconds, s > 0 else { return }
            edit(d) { for n in $0.indices where $0[n].pick.id == id && $0[n].pick.seconds == 0 { $0[n].pick.seconds = s } }
        }
    }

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
        if let n = named[c.pick.id] { return n }
        let n = known[c.pick.id].flatMap(Atlas.name); named[c.pick.id] = .some(n); return n
    }
    /// A line about the day: what was written on it, or else where it was.
    func about(_ d: Day) -> String? { let c = cuts(d); return c.first { !$0.caption.isEmpty }?.caption ?? c.first.flatMap(place) }

    // MARK: Films

    /// Days with something in the camera roll, or with a clip put on them from another date.
    func days(in r: FilmRange) -> [Day] { Set(items.keys.filter(r.has)).union(diary.choices.filter { $0.value.cuts != nil }.keys.compactMap(Day.init(key:)).filter(r.has)).sorted() }
    func segments(in r: FilmRange, stars: Bool) -> [Segment] { diary.segments(days(in: r), items, alive: alive, starsOnly: stars) }
    func make(_ r: FilmRange, _ films: Films) {
        reel.stop(); let o = film
        films.make(r.name + (o.stars ? ", big moments" : ""), o, look) { [weak self] in
            guard let self else { return [] }
            await self.finish(self.days(in: r)); return self.placed(self.segments(in: r, stars: o.stars), o)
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
extension FilmRange {
    var name: String {
        switch self {
        case .year(let y): String(y)
        case .month(let y, let m): "\(Day(y, m, 1).monthName) \(y)"
        case .dates(let a, let b): a == b ? a.short : "\(min(a, b).short) to \(max(a, b).short)"
        case .best(let y): "\(y) in a minute"
        case .project: "Project"
        }
    }
}
