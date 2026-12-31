import Foundation

extension Day {
    /// Days since 1 January 1970, so two dates can be compared without a calendar.
    var number: Int {
        let y = month <= 2 ? year - 1 : year, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
}

/// Some days away from home.
struct Trip: Hashable, Identifiable {
    var first: Day, last: Day, lat: Double, lon: Double, days: Int
    var id: String { first.key + last.key }
}

/// Works out trips from where photos were taken. Nobody has to say where home is.
enum Trips {
    typealias Spot = (lat: Double, lon: Double)
    static let away = 80.0

    static func find(_ spots: [Day: [Spot]]) -> [Trip] {
        let days = spots.compactMap { d, s in middle(s).map { (day: d, at: $0) } }.sorted { $0.day < $1.day }
        guard days.count > 5 else { return [] }
        let usual = home(days.map(\.at))
        // People move house, so each year has its own home if there's enough to go on.
        var homes: [Int: Spot] = [:]
        for (y, d) in Dictionary(grouping: days, by: { $0.day.year }) { homes[y] = d.count >= 12 ? home(d.map(\.at)) : usual }
        var out: [Trip] = [], run: [(day: Day, at: Spot)] = []
        func close() {
            if let a = run.first, let b = run.last, run.count > 1 { let c = home(run.map(\.at)); out.append(Trip(first: a.day, last: b.day, lat: c.lat, lon: c.lon, days: b.day.number - a.day.number + 1)) }
            run = []
        }
        for x in days {
            let h = homes[x.day.year] ?? usual
            guard Places.km((h.lat, h.lon), (x.at.lat, x.at.lon)) > away else { close(); continue }
            if let l = run.last, x.day.number - l.day.number > 4 { close() }
            run.append(x)
        }
        close(); return out.sorted { $0.first > $1.first }
    }
    /// The spot nearest the middle of a day.
    private static func middle(_ s: [Spot]) -> Spot? {
        guard !s.isEmpty else { return nil }
        let la = s.map(\.lat).sorted()[s.count / 2], lo = s.map(\.lon).sorted()[s.count / 2]
        return s.min { Places.km((la, lo), ($0.lat, $0.lon)) < Places.km((la, lo), ($1.lat, $1.lon)) }
    }
    /// The spot with the most days near it.
    private static func home(_ s: [Spot]) -> Spot {
        let tries = stride(from: 0, to: s.count, by: max(1, s.count / 150)).map { s[$0] }
        var best = s[0], top = -1
        for t in tries { let n = s.reduce(0) { $0 + (abs($1.lat - t.lat) < 0.5 && Places.km((t.lat, t.lon), ($1.lat, $1.lon)) < 40 ? 1 : 0) }; if n > top { top = n; best = t } }
        return best
    }
}

extension Rules {
    /// The best of a long film: big moments first, then the best clips, spread evenly from start to end.
    static func highlights(_ s: [Segment], most: Int) -> [Segment] {
        guard s.count > most, most > 0 else { return s }
        return (0..<most).compactMap { i in s[(i * s.count / most)..<((i + 1) * s.count / most)].max { worth($0.cut) < worth($1.cut) } }
    }
    private static func worth(_ c: Cut) -> Double { c.pick.score + (c.star ? 100 : 0) + (c.caption.isEmpty ? 0 : 2) }
}
