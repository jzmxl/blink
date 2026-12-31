import Foundation

enum FilmShape: String, Codable, CaseIterable {
    case upright, wide, square
    var name: String { switch self { case .upright: "Upright"; case .wide: "Widescreen"; case .square: "Square" } }
    /// Width and height as parts of the short side.
    var sides: (w: Double, h: Double) { switch self { case .upright: (1, 16.0 / 9); case .wide: (16.0 / 9, 1); case .square: (1, 1) } }
}
enum Backdrop: String, Codable, CaseIterable { case blur, black, white; var name: String { rawValue.capitalized } }
enum Corner: String, Codable, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    var left: Bool { self == .topLeft || self == .bottomLeft }
    var top: Bool { self == .topLeft || self == .topRight }
    var name: String { (top ? "Top" : "Bottom") + (left ? " left" : " right") }
}
enum FilmFilter: String, Codable, CaseIterable { case none, warm, vivid, cool, faded, mono; var name: String { self == .none ? "As filmed" : rawValue.capitalized } }

/// How films should look and sound. Remembered between films.
struct FilmOptions: Codable, Equatable {
    var shape = FilmShape.upright, uhd = false, fill = true, backdrop = Backdrop.blur, filter = FilmFilter.none, speed = 1.0
    var date = true, captions = true, places = false, corner = Corner.bottomLeft
    var sound = true, music = "", beat = false, stars = false
    static let speeds = [1, 1.5, 2, 3, 4]

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), o = FilmOptions()
        shape = c.or(.shape, o.shape); uhd = c.or(.uhd, o.uhd); fill = c.or(.fill, o.fill); backdrop = c.or(.backdrop, o.backdrop); filter = c.or(.filter, o.filter); speed = min(4, max(0.25, c.or(.speed, o.speed)))
        date = c.or(.date, o.date); captions = c.or(.captions, o.captions); places = c.or(.places, o.places); corner = c.or(.corner, o.corner)
        sound = c.or(.sound, o.sound); music = c.or(.music, o.music); beat = c.or(.beat, o.beat); stars = c.or(.stars, o.stars)
    }
    var pixels: (w: Double, h: Double) { let k = uhd ? 2160.0 : 1080, s = shape.sides; return ((s.w * k).rounded(), (s.h * k).rounded()) }
}
extension KeyedDecodingContainer {
    /// What was saved, or the usual value if it's missing or no longer makes sense.
    func or<T: Decodable>(_ k: Key, _ usual: T) -> T { (try? decodeIfPresent(T.self, forKey: k)) ?? usual }
}

/// Which days go in a film.
enum FilmRange: Hashable {
    case year(Int), month(Int, Int), dates(Day, Day)
    /// The best minute of a year.
    case best(Int)
    case project(String)
    func has(_ d: Day) -> Bool {
        switch self {
        case .year(let y), .best(let y): d.year == y
        case .month(let y, let m): d.year == y && d.month == m
        case .dates(let a, let b): d >= min(a, b) && d <= max(a, b)
        case .project: false
        }
    }
}

/// Hands out frames clip by clip, so a clip that turns out to be missing never knocks the rest off the beat.
struct Pace {
    let speed: Double, beats: [Double], music: Double
    private var end = 0.0, want = 0.0, i = 0, frames = 0
    init(speed: Double, beats: [Double] = [], music: Double = 0) { self.speed = max(0.25, speed); self.beats = beats.count > 1 && music > 0 ? beats : []; self.music = music }

    private func at(_ i: Int) -> Double { Double(i / beats.count) * music + beats[i % beats.count] }
    /// When this clip should end, in seconds.
    mutating func finish(_ span: Double) -> Double {
        let l = max(0.1, span / speed); want = max(end, want) + l
        guard !beats.isEmpty else { end = want; return end }
        let gap = (beats.last! - beats[0]) / Double(beats.count - 1)
        // The first beat far enough on from the last cut, then onwards while the next one is closer.
        while at(i) < end + gap * 0.6 { i += 1 }
        while abs(at(i + 1) - want) < abs(at(i) - want) { i += 1 }
        end = at(i); return end
    }
    /// Rounding each end, not each length, stops small errors adding up over a year.
    mutating func next(_ span: Double) -> Int { let e = max(frames + 1, Int((finish(span) * Timing.rate).rounded())); defer { frames = e }; return e - frames }
}
