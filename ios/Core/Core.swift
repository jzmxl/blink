import Foundation

// The rules behind Blink. Nothing here touches Apple's frameworks, so test/run.sh can check it anywhere.

/// A date on the calendar, without a time.
struct Day: Hashable, Comparable, Codable, Identifiable {
    var year: Int, month: Int, day: Int
    var id: String { key }
    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    init(_ year: Int, _ month: Int, _ day: Int) { self.year = year; self.month = month; self.day = day }
    init(_ date: Date, _ calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
    init?(key: String) {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        self.init(p[0], p[1], p[2])
    }
    static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
    static func length(ofMonth m: Int, _ y: Int) -> Int { m == 2 ? (isLeap(y) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31 }
    static func all(in year: Int) -> [Day] { (1...12).flatMap { m in (1...length(ofMonth: m, year)).map { Day(year, m, $0) } } }
    /// Noon, so no clock change can move it to another date.
    var noon: Date { Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date(timeIntervalSince1970: 0) }
}

enum Kind: Int, Codable { case photo, live, video }

/// One thing in the camera roll.
struct Item: Hashable {
    var id: String, kind: Kind, date: Date
    var seconds = 0.0, favourite = false, screenshot = false, hasPlace = false
}

/// What one frame of a clip looks like. Everything but `at` runs from 0 to 1.
struct Sample { var at: Double, sharp: Double, light: Double, change: Double, faces = 0.0, beauty = 0.0 }

/// A second somebody could keep: which clip, and where it starts.
struct Pick: Codable, Hashable {
    var id: String, kind: Kind, start: Double, seconds: Double, score = 0.0
    /// Where the clearest face is, across and down from the top left, from 0 to 1.
    var focus: [Double]?
}

/// What the person decided about a day.
struct Choice: Codable, Equatable {
    var pick: Pick?, hidden = false, checked = false
    var isEmpty: Bool { self == Choice() }
}

/// What the app worked out about a day.
struct DayFound: Codable { var picks: [Pick], tone: [Double]?, inCloud = 0, skipped = 0, mark: String }

struct Segment: Hashable, Identifiable { var day: Day, pick: Pick; var id: String { day.key } }

enum Rules {
    /// How long each day gets.
    static let second = 1.0

    /// Where a clip starts before anybody has looked at it closely.
    static func roughStart(_ i: Item) -> Double {
        switch i.kind {
        case .photo: 0
        case .live: max(0, (i.seconds > 0 ? i.seconds : 3) / 2 - second / 2)
        case .video: max(0, (i.seconds - second) * 0.4)
        }
    }
    static func rough(_ i: Item) -> Pick { Pick(id: i.id, kind: i.kind, start: roughStart(i), seconds: i.seconds) }

    /// The few clips from a day that are worth a proper look, best guess first. Spreads them over the day, so the choices differ.
    static func shortlist(_ items: [Item], max most: Int) -> [Item] {
        var left = items.filter { !$0.screenshot }.map { i -> (Item, Double) in
            let kind = [Kind.photo: 1.0, .live: 2.0, .video: i.seconds < second ? 1.6 : 3.0][i.kind]!
            return (i, kind + (i.favourite ? 2.5 : 0))
        }
        var out: [Item] = []
        while out.count < most, !left.isEmpty {
            var best = 0, top = -Double.infinity
            for (n, x) in left.enumerated() {
                let near = out.contains { abs($0.date.timeIntervalSince(x.0.date)) < 120 }
                let v = x.1 - (near ? 1.7 : 0)
                if v > top || (v == top && x.0.date < left[best].0.date) { top = v; best = n }
            }
            out.append(left.remove(at: best).0)
        }
        return out
    }

    /// Saved videos have made-up names. A phone or camera numbers its own.
    static func isSaved(filename: String, hasPlace: Bool) -> Bool {
        let name = filename.uppercased()
        if name.hasPrefix("RPREPLAY") || name.contains("SCREENRECORDING") || name.contains("SCREEN RECORDING") { return true }
        if name.hasPrefix("WHATSAPP") || name.contains("-WA0") { return true }
        if hasPlace { return false }
        let ours = #"^(IMG|MOV|DSC|DSCF|DSCN|DCIM|MVI|PXL|VID|GOPR|G[HXPL]\d{2}|DJI|C\d{4}|P\d{6,7}|SAM|TRIM|FULLSIZERENDER|[A-Z]{4}\d{4}\.|\d{8}_\d{6})"#
        return name.range(of: ours, options: .regularExpression) == nil
    }

    static func quality(_ s: Sample, sharpest: Double) -> Double {
        // Sharp enough is sharp enough. Otherwise grass and gravel, which are all edges, would always beat somebody's face.
        let sharp = sharpest > 0 ? 0.4 * min(1, s.sharp / (sharpest * 0.5)) + 0.3 * min(1, s.sharp / 0.3) : 0
        let dark = max(0, 0.22 - s.light) / 0.22, bright = max(0, s.light - 0.86) / 0.14
        // A little movement is alive. A lot is somebody waving the phone about.
        let moving = s.change < 0.25 ? 0.3 * min(1, s.change / 0.05) : 0.3 - min(1, (s.change - 0.25) / 0.25) * 0.8
        return sharp + moving + 0.8 * min(1, s.faces) + 0.5 * s.beauty - 0.7 * dark - 0.4 * bright
    }

    /// The best place for the second to start, and how good it is.
    static func bestSecond(_ samples: [Sample], seconds: Double) -> (start: Double, score: Double) {
        guard !samples.isEmpty else { return (0, 0) }
        let sharpest = samples.map(\.sharp).max() ?? 0, last = max(0, seconds - second)
        var best = (start: 0.0, score: -Double.infinity)
        for s in samples {
            let start = min(s.at, last), inside = samples.filter { $0.at >= start - 0.01 && $0.at <= start + second + 0.01 }
            let list = inside.isEmpty ? [s] : inside
            var v = list.map { quality($0, sharpest: sharpest) }.reduce(0, +) / Double(list.count)
            // Phones wobble as people press the button.
            if seconds > 2.5 { if start < 0.4 { v -= 0.15 }; if start > last - 0.4 { v -= 0.15 } }
            if v > best.score + 1e-9 { best = (start, v) }
        }
        return best
    }

    /// Where a picture goes to fill a space, measured from the top left. Keeps the face in view, or leans towards the top of an upright picture, because that's where people are.
    static func filled(_ w: Double, _ h: Double, into W: Double, _ H: Double, focus: [Double]?) -> (x: Double, y: Double, w: Double, h: Double) {
        guard w > 0, h > 0, W > 0, H > 0 else { return (0, 0, W, H) }
        let k = max(W / w, H / h), sw = w * k, sh = h * k, f = focus?.count == 2 ? focus! : [0.5, h > w ? 0.42 : 0.5]
        return (min(0, max(W - sw, W / 2 - f[0] * sw)), min(0, max(H - sh, H * (focus == nil ? 0.5 : 0.44) - f[1] * sh)), sw, sh)
    }

    /// Puts the clips of one day in order.
    static func worth(_ i: Item, _ quality: Double) -> Double { quality + [Kind.photo: 0, .live: 0.35, .video: 0.9][i.kind]! + (i.favourite ? 1.2 : 0) }

    /// Changes whenever something is added to or removed from a day.
    static func mark(_ items: [Item], savedToo: Bool) -> String {
        var h: UInt64 = savedToo ? 7 : 1_469_598_103_934_665_603
        for i in items.map({ $0.id + ($0.favourite ? "*" : "") }).sorted() { for b in i.utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 } }
        return "\(items.count)-\(String(h, radix: 36))"
    }

    /// The colour a day gets on the wall: its strongest colour, not a muddy average. Takes pixels as red, green, blue, spare.
    static func tone(_ px: [UInt8]) -> [Double] {
        var weight = [Double](repeating: 0, count: 12), sum = [[Double]](repeating: [0, 0, 0], count: 12), grey = [0.0, 0, 0], n = 0.0
        for i in stride(from: 0, to: px.count - 3, by: 4) {
            let c = [Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255]
            let (h, s, v) = hsv(c), w = s * s * v, b = min(11, Int(h * 12))
            weight[b] += w; n += 1; for k in 0..<3 { sum[b][k] += c[k] * w; grey[k] += c[k] }
        }
        guard n > 0 else { return [0.6, 0.6, 0.6] }
        let top = weight.indices.max { weight[$0] < weight[$1] }!
        if weight[top] / n < 0.012 { let v = grey.reduce(0, +) / 3 / n, g = min(0.82, max(0.3, v)); return [g, g, g] }
        let (h, s, v) = hsv(sum[top].map { $0 / weight[top] })
        return rgb(h, min(0.78, s * 1.1 + 0.05), min(0.88, max(0.42, v)))
    }
    static func hsv(_ c: [Double]) -> (Double, Double, Double) {
        let hi = c.max()!, lo = c.min()!, d = hi - lo; guard d > 0 else { return (0, 0, hi) }
        var h = hi == c[0] ? (c[1] - c[2]) / d : hi == c[1] ? 2 + (c[2] - c[0]) / d : 4 + (c[0] - c[1]) / d
        h /= 6; if h < 0 { h += 1 }; return (h, d / hi, hi)
    }
    static func rgb(_ h: Double, _ s: Double, _ v: Double) -> [Double] {
        [5.0, 3, 1].map { n in let k = (n + h * 6).truncatingRemainder(dividingBy: 6); return v - v * s * max(0, min(k, 4 - k, 1)) }
    }
}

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

    /// The second to use for a day, or nothing if it's hidden or empty. Skips clips that have since been deleted.
    func pick(_ day: Day, _ items: [Item]) -> Pick? {
        let c = choices[day.key]; if c?.hidden == true { return nil }
        let here = Set(items.map(\.id))
        if let p = c?.pick, here.contains(p.id) { return p }
        if let f = found[day.key] {
            if let p = f.picks.first(where: { here.contains($0.id) }) { return p }
            // It has been looked at, and there was nothing fit to use.
            if !f.picks.isEmpty || f.inCloud + f.skipped > 0 { return nil }
        }
        return Rules.shortlist(items, max: 1).first.map(Rules.rough)
    }
    func segments(_ days: [Day], _ items: [Day: [Item]]) -> [Segment] {
        days.sorted().compactMap { d in items[d].flatMap { pick(d, $0) }.map { Segment(day: d, pick: $0) } }
    }
    mutating func change(_ day: Day, _ edit: (inout Choice) -> Void) {
        var c = choices[day.key] ?? Choice(); edit(&c); choices[day.key] = c.isEmpty ? nil : c
    }
}

/// The year as a grid: a row for each month, a column for each day. Positions run from 0 to 1.
enum Wall {
    static func day(x: Double, y: Double, year: Int) -> Day {
        let m = min(12, max(1, Int((y * 12).rounded(.down)) + 1))
        return Day(year, m, min(Day.length(ofMonth: m, year), max(1, Int((x * 31).rounded(.down)) + 1)))
    }
    static func spot(_ d: Day) -> (x: Double, y: Double) { ((Double(d.day) - 0.5) / 31, (Double(d.month) - 0.5) / 12) }
}

/// "5 min 19 sec"
func lengthWords(_ seconds: Int) -> String {
    let m = seconds / 60, s = seconds % 60
    return m == 0 ? "\(s) sec" : s == 0 ? "\(m) min" : "\(m) min \(s) sec"
}
func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
