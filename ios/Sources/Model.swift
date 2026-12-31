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
    @Published private(set) var segments: [Segment] = []
    @Published var year: Int { didSet { if year != oldValue { yearChanged() } } }
    @Published var day: Day
    @Published var tab = 0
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
            let first = !loaded; items = found; loaded = true; Trial.note("\(found.values.map(\.count).reduce(0, +)) items")
            if first { start() }
            refresh(); measure()
        }
    }
    /// Opens on this year, or last year if this one has only just begun.
    private func start() {
        if let y = Trial.value("year").flatMap(Int.init) { year = y } else if days(year).count < 14, days(year - 1).count > days(year).count { year -= 1 }
        refresh()
        if let d = Trial.value("day").flatMap(Day.init(key:)) { day = d } else if let last = segments.last?.day { day = last }
    }
    var years: [Int] { Set(items.keys.map(\.year)).union([year]).sorted(by: >) }
    func days(_ y: Int) -> [Day] { items.keys.filter { $0.year == y } }
    private func yearChanged() { reel.stop(); refresh(); if day.year != year { day = segments.last?.day ?? Day(year, 1, 1) }; if loaded { measure() } }

    /// Looks closely at each day that's new or has changed, newest first, a few at a time.
    func measure() {
        measuring?.cancel()
        let wanted = days(year).sorted(by: >).filter { diary.found[$0.key]?.mark != Rules.mark(items[$0] ?? [], savedToo: savedToo) }
        guard !wanted.isEmpty else { progress = nil; return }
        let all = items, saved = self.savedToo, total = wanted.count
        progress = (0, total)
        measuring = Task {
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
    }
    func measureAgain() { for d in days(year) { diary.found[d.key] = nil }; refresh(); measure() }

    // MARK: Days

    private func refresh() { segments = diary.segments(days(year), items) }
    func pick(_ d: Day) -> Pick? { items[d].flatMap { diary.pick(d, $0) } }
    func choice(_ d: Day) -> Choice { diary.choices[d.key] ?? Choice() }
    /// The clips a day offers: the ones that were measured first, then the rest.
    func clips(_ d: Day) -> [Item] {
        let list = (items[d] ?? []).filter { !$0.screenshot }, order = (diary.found[d.key]?.picks ?? []).map(\.id)
        return order.compactMap { id in list.first { $0.id == id } } + list.filter { !order.contains($0.id) }
    }
    func use(_ i: Item, on d: Day) { let p = diary.found[d.key]?.picks.first { $0.id == i.id } ?? Rules.rough(i); change(d) { $0.pick = p; $0.hidden = false } }
    func use(_ p: Pick, on d: Day) { change(d) { $0.pick = p; $0.hidden = false } }
    func change(_ d: Day, _ edit: (inout Choice) -> Void) { diary.change(d, edit); refresh(); save() }

    enum State { case clip, hidden, inCloud, skipped, empty }
    func state(_ d: Day) -> State {
        if choice(d).hidden { return .hidden }; if pick(d) != nil { return .clip }
        guard let f = diary.found[d.key], !(items[d] ?? []).isEmpty else { return .empty }
        return f.inCloud > 0 ? .inCloud : f.skipped > 0 ? .skipped : .empty
    }
    var inCloud: [Day] { days(year).filter { state($0) == .inCloud }.sorted() }
    func step(_ by: Int) -> Day? {
        let list = segments.map(\.day)
        return by > 0 ? list.first { $0 > day } : list.last { $0 < day }
    }
    var checked: Int { segments.filter { choice($0.day).checked }.count }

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
