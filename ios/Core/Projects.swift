import Foundation

/// A film about one thing, with clips from any date.
struct Project: Codable, Equatable, Identifiable {
    struct Entry: Codable, Equatable { var cut: Cut, date: Date }
    var id = UUID().uuidString, name: String
    /// In the order they were filmed. If not, they stay in the order they were put.
    var dated = true
    var entries: [Entry] = []

    init(name: String, dated: Bool = true) { self.name = name; self.dated = dated }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = c.or(.id, UUID().uuidString); name = c.or(.name, "Project"); dated = c.or(.dated, true); entries = c.or(.entries, [])
    }
    /// Clips filmed at the same moment keep the order they were added in.
    mutating func settle() { if dated { entries = entries.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element) } }
    func segments(alive: Set<String>, starsOnly: Bool = false) -> [Segment] {
        entries.filter { alive.contains($0.cut.pick.id) && !$0.cut.apart && (!starsOnly || $0.cut.star) }.enumerated().map { Segment(day: Day($1.date), cut: $1.cut, n: $0) }
    }
}

/// Everything the person has chosen, and enough about each clip to find it again on a new iPhone. No photos are inside.
struct Backup: Codable {
    struct Print: Codable, Hashable { var date: Double, kind: Kind, seconds: Double }
    var blink = 2, choices: [String: Choice] = [:], projects: [Project] = [], prints: [String: Print] = [:]

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        // Without this, any old file would look like an empty backup.
        blink = try c.decode(Int.self, forKey: .blink); choices = c.or(.choices, [:]); projects = c.or(.projects, []); prints = c.or(.prints, [:])
    }
}

extension Diary {
    func backup(_ known: [String: Item]) -> Backup {
        var b = Backup(); b.choices = choices; b.projects = projects
        for id in choices.values.flatMap({ $0.cuts ?? [] }).map(\.pick.id) + projects.flatMap(\.entries).map(\.cut.pick.id) {
            if let i = known[id] { b.prints[id] = Backup.Print(date: i.date.timeIntervalSince1970, kind: i.kind, seconds: i.seconds) }
        }
        return b
    }
    /// Adds a backup to what's already here. Anything already chosen on this iPhone stays as it is.
    mutating func add(_ b: Backup, _ known: [String: Item]) -> (days: Int, projects: Int, lost: Int) {
        // A new iPhone gives the same photos new names, so look for the same moment instead.
        var moments: [Int: [Item]] = [:]
        if b.prints.keys.contains(where: { known[$0] == nil }) { for i in known.values { moments[Int((i.date.timeIntervalSince1970 * 10).rounded()), default: []].append(i) } }
        var names: [String: String] = [:], lost = 0
        for (id, p) in b.prints where known[id] == nil {
            let t = Int((p.date * 10).rounded()), near = (t - 1...t + 1).flatMap { moments[$0] ?? [] }.filter { $0.kind == p.kind && abs($0.seconds - p.seconds) < 0.2 }
            names[id] = near.min { abs($0.date.timeIntervalSince1970 - p.date) < abs($1.date.timeIntervalSince1970 - p.date) }?.id
        }
        func here(_ c: Cut) -> Cut { var x = c; if known[c.pick.id] == nil { if let n = names[c.pick.id] { x.pick.id = n } else { lost += 1 } }; return x }
        var days = 0, added = 0
        for (key, theirs) in b.choices where Day(key: key) != nil {
            var mine = choices[key] ?? Choice(); let was = mine
            if mine.cuts == nil, let c = theirs.cuts { mine.cuts = c.map(here) }
            if was.isEmpty { mine.hidden = theirs.hidden }
            mine.checked = mine.checked || theirs.checked; if mine.note.isEmpty { mine.note = theirs.note }
            if mine != was { choices[key] = mine; days += 1 }
        }
        for p in b.projects {
            var theirs = p; theirs.entries = p.entries.map { Project.Entry(cut: here($0.cut), date: $0.date) }
            if let n = projects.firstIndex(where: { $0.id == p.id }) {
                let new = theirs.entries.filter { e in !projects[n].entries.contains { $0.cut.pick.id == e.cut.pick.id } }
                if !new.isEmpty { projects[n].entries += new; projects[n].settle(); added += 1 }
            } else { projects.append(theirs); added += 1 }
        }
        return (days, added, lost)
    }
}

/// A project and its clips in one file, for sending to somebody else who has Blink.
/// It's "BLINK1", the length of a description, the description, then each clip one after another.
enum Parcel {
    enum Bad: Error { case notOurs, broken }
    struct Label: Codable { struct File: Codable { var id: String, type: String, size: Int }; var project: Project, files: [File] }
    static let mark = Data("BLINK1".utf8), types = ["mov", "mp4", "jpg"], chunk = 1 << 20

    static func write(_ p: Project, _ files: [(id: String, url: URL)], to out: URL) throws {
        let list = try files.map { f in Label.File(id: f.id, type: f.url.pathExtension.lowercased(), size: try size(f.url)) }
        let label = try JSONEncoder().encode(Label(project: p, files: list)); var n = UInt32(label.count).littleEndian
        try (mark + Data(bytes: &n, count: 4) + label).write(to: out)
        let to = try FileHandle(forWritingTo: out); defer { try? to.close() }; try to.seekToEnd()
        for f in files { let from = try FileHandle(forReadingFrom: f.url); defer { try? from.close() }; while let d = try from.read(upToCount: chunk), !d.isEmpty { try to.write(contentsOf: d) } }
    }
    /// Unpacks into a folder. The clips get new names made here, so a file from somebody else can't choose where anything is written.
    static func read(_ u: URL, into folder: URL) throws -> Project {
        let total = try size(u), from = try FileHandle(forReadingFrom: u); defer { try? from.close() }
        guard let head = try from.read(upToCount: 10), head.count == 10, head.prefix(6) == mark else { throw Bad.notOurs }
        let n = head.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        guard n > 0, n < 20_000_000, 10 + n <= total, let d = try from.read(upToCount: n), d.count == n, let label = try? JSONDecoder().decode(Label.self, from: d) else { throw Bad.broken }
        guard label.files.count <= 5_000, label.files.allSatisfy({ $0.size > 0 && $0.size <= total && types.contains($0.type) }), 10 + n + label.files.reduce(0, { $0 + $1.size }) == total else { throw Bad.broken }
        var made: [URL] = [], names: [String: String] = [:]
        do {
            for f in label.files {
                let name = UUID().uuidString + "." + f.type, to = folder.appendingPathComponent(name)
                guard FileManager.default.createFile(atPath: to.path, contents: nil) else { throw Bad.broken }
                made.append(to); let h = try FileHandle(forWritingTo: to); defer { try? h.close() }
                var left = f.size; while left > 0 { guard let d = try from.read(upToCount: min(chunk, left)), !d.isEmpty else { throw Bad.broken }; try h.write(contentsOf: d); left -= d.count }
                names[f.id] = own + name
            }
        } catch { for m in made { try? FileManager.default.removeItem(at: m) }; throw error }
        var p = label.project; p.id = UUID().uuidString; p.name = String(p.name.prefix(80))
        p.entries = p.entries.compactMap { e in names[e.cut.pick.id].map { var x = e; x.cut.pick.id = $0; x.cut = x.cut.settled(); return x } }
        return p
    }
    /// Clips kept inside Blink have names that start like this. Everything else is in the camera roll.
    static let own = "own:"
    private static func size(_ u: URL) throws -> Int { (try FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.intValue ?? 0 }
}
