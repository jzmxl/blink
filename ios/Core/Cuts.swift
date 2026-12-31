import Foundation

/// A piece of a clip somebody keeps, and how it should look and sound.
struct Cut: Codable, Hashable {
    var pick: Pick
    var length = Rules.second, zoom = 1.0, light = 0.0, volume = 1.0
    /// Quarter turns, clockwise.
    var turn = 0, flip = false
    var caption = "", star = false
    /// Kept in the diary, but left out of films.
    var apart = false

    static let shortest = 0.5, longest = 10.0
    init(_ p: Pick) { pick = p }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        pick = try c.decode(Pick.self, forKey: .pick)
        length = try c.decodeIfPresent(Double.self, forKey: .length) ?? Rules.second
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        light = try c.decodeIfPresent(Double.self, forKey: .light) ?? 0
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        turn = try c.decodeIfPresent(Int.self, forKey: .turn) ?? 0
        flip = try c.decodeIfPresent(Bool.self, forKey: .flip) ?? false
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
        star = try c.decodeIfPresent(Bool.self, forKey: .star) ?? false
        apart = try c.decodeIfPresent(Bool.self, forKey: .apart) ?? false
    }

    /// How long the clip itself is. Live Photos don't say until they've been opened, but they're about three seconds.
    var whole: Double { pick.kind == .photo ? Cut.longest : pick.seconds > 0 ? pick.seconds : 3 }
    /// How long it's on screen. It can't outlast the clip, but a tiny clip still gets its second.
    var span: Double { min(length, max(Rules.second, whole)) }
    /// The latest it can start and still fit.
    var last: Double { max(0, whole - span) }
    /// Keeps the start inside the clip after the length or the start has changed.
    func settled() -> Cut { var c = self; c.length = min(Cut.longest, max(Cut.shortest, length)); c.pick.start = pick.kind == .photo ? 0 : min(c.last, max(0, pick.start)); c.turn = ((turn % 4) + 4) % 4; return c }
    /// The same clip and nothing else, so a swap doesn't carry over a caption about something different.
    func swapped(_ p: Pick) -> Cut { var c = Cut(p); c.length = length; return c.settled() }
}

/// What the person decided about a day.
struct Choice: Codable, Equatable {
    /// Nothing here means Blink's own pick is used.
    var cuts: [Cut]?
    var hidden = false, checked = false, note = ""
    var isEmpty: Bool { self == Choice() }

    init() {}
    private enum Key: String, CodingKey { case cuts, pick, hidden, checked, note }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        // Version 1.0 kept one pick a day.
        cuts = try c.decodeIfPresent([Cut].self, forKey: .cuts) ?? c.decodeIfPresent(Pick.self, forKey: .pick).map { [Cut($0)] }
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        checked = try c.decodeIfPresent(Bool.self, forKey: .checked) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encodeIfPresent(cuts, forKey: .cuts); try c.encode(hidden, forKey: .hidden); try c.encode(checked, forKey: .checked)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
    }
}

/// What the app worked out about a day.
struct DayFound: Codable { var picks: [Pick], tone: [Double]?, inCloud = 0, skipped = 0, mark: String }

/// One clip in a film.
struct Segment: Hashable, Identifiable { var day: Day, cut: Cut, n = 0; var id: String { "\(day.key)-\(n)" }; var pick: Pick { cut.pick } }

/// Everything the app has worked out, and everything the person has chosen.
struct Diary: Codable {
    var found: [String: DayFound] = [:], choices: [String: Choice] = [:]

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        choices = try c.decodeIfPresent([String: Choice].self, forKey: .choices) ?? [:]
        // The worked-out part can always be worked out again, so a bad copy of it never costs anybody their choices.
        found = (try? c.decodeIfPresent([String: DayFound].self, forKey: .found)) ?? [:]
    }

    /// The clips for a day, in order. Empty if the day is hidden or there's nothing to use. Skips clips that have since been deleted.
    func cuts(_ day: Day, _ items: [Item], alive: Set<String>) -> [Cut] {
        let c = choices[day.key]; if c?.hidden == true { return [] }
        if let mine = c?.cuts?.filter({ alive.contains($0.pick.id) }), !mine.isEmpty { return mine }
        return auto(day, items, alive: alive).map { [Cut($0)] } ?? []
    }
    /// What Blink would use by itself.
    func auto(_ day: Day, _ items: [Item], alive: Set<String>) -> Pick? {
        if let f = found[day.key] {
            if let p = f.picks.first(where: { alive.contains($0.id) }) { return p }
            // It has been looked at, and there was nothing fit to use.
            if !f.picks.isEmpty || f.inCloud + f.skipped > 0 { return nil }
        }
        return Rules.shortlist(items.filter { alive.contains($0.id) }, max: 1).first.map(Rules.rough)
    }
    /// Everything that goes in a film of these days.
    func segments(_ days: [Day], _ items: [Day: [Item]], alive: Set<String>, starsOnly: Bool = false) -> [Segment] {
        days.sorted().flatMap { d in cuts(d, items[d] ?? [], alive: alive).filter { !$0.apart && (!starsOnly || $0.star) }.enumerated().map { Segment(day: d, cut: $1, n: $0) } }
    }
    mutating func change(_ day: Day, _ edit: (inout Choice) -> Void) {
        var c = choices[day.key] ?? Choice(); edit(&c); if c.cuts?.isEmpty == true { c.cuts = nil }; choices[day.key] = c.isEmpty ? nil : c
    }
}

/// How many frames each clip in a film gets.
enum Timing {
    static let rate = 30.0

    static func frames(_ spans: [Double], speed: Double, beats: [Double] = [], music: Double = 0) -> [Int] {
        let wanted = spans.map { max(0.1, $0 / max(0.25, speed)) }
        var ends: [Double] = [], t = 0.0
        if beats.count > 1, music > 0 { ends = Beat.ends(wanted, beats: beats, music: music) } else { for w in wanted { t += w; ends.append(t) } }
        // Rounding each end, not each length, stops small errors adding up over a year.
        var before = 0
        return ends.map { let e = max(before + 1, Int(($0 * rate).rounded())); defer { before = e }; return e - before }
    }
    static func seconds(_ frames: [Int]) -> Int { Int((Double(frames.reduce(0, +)) / rate).rounded()) }
}

extension Rules {
    /// Where a point ends up once the picture has been turned and flipped. Points run from 0 to 1, across and down.
    static func turned(_ p: [Double], _ turn: Int, _ flip: Bool) -> [Double] {
        var q = p; for _ in 0..<(((turn % 4) + 4) % 4) { q = [1 - q[1], q[0]] }
        return flip ? [1 - q[0], q[1]] : q
    }
    /// The other way round: which part of the original a point on screen came from.
    static func unturned(_ p: [Double], _ turn: Int, _ flip: Bool) -> [Double] {
        var q = flip ? [1 - p[0], p[1]] : p; for _ in 0..<(((turn % 4) + 4) % 4) { q = [q[1], 1 - q[0]] }
        return q
    }
    /// Where a clip goes to fill a space once it's been turned, flipped and zoomed. `w` and `h` are the picture's own size.
    static func framed(_ w: Double, _ h: Double, into W: Double, _ H: Double, _ c: Cut) -> (x: Double, y: Double, w: Double, h: Double) {
        let sideways = c.turn % 2 != 0, tw = sideways ? h : w, th = sideways ? w : h
        guard tw > 0, th > 0, W > 0, H > 0 else { return (0, 0, W, H) }
        let k = max(W / tw, H / th) * max(1, c.zoom), sw = tw * k, sh = th * k
        let f = c.pick.focus.flatMap { $0.count == 2 ? turned($0, c.turn, c.flip) : nil } ?? [0.5, th > tw ? 0.42 : 0.5]
        return (min(0, max(W - sw, W / 2 - f[0] * sw)), min(0, max(H - sh, H * (c.pick.focus == nil ? 0.5 : 0.44) - f[1] * sh)), sw, sh)
    }
    /// The focus after a finger has dragged the picture this far, as shown in a space of `W` by `H`.
    static func dragged(_ c: Cut, _ dx: Double, _ dy: Double, _ w: Double, _ h: Double, into W: Double, _ H: Double) -> [Double] {
        let r = framed(w, h, into: W, H, c); guard r.w > 0, r.h > 0 else { return c.pick.focus ?? [0.5, 0.5] }
        let x = min(0, max(W - r.w, r.x + dx)), y = min(0, max(H - r.h, r.y + dy))
        return unturned([min(1, max(0, (W / 2 - x) / r.w)), min(1, max(0, (H * 0.44 - y) / r.h))], c.turn, c.flip)
    }
}
