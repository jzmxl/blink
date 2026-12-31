import Foundation

var bad = 0
func check(_ n: String, _ ok: Bool, _ extra: Any = "") { print(ok ? "ok   \(n)" : "FAIL \(n) \(extra)"); if !ok { bad += 1 } }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/London")!
func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
func item(_ id: String, _ k: Kind, _ time: String = "2026-03-04T12:00:00Z", _ s: Double = 0, fav: Bool = false, shot: Bool = false) -> Item { Item(id: id, kind: k, date: at(time), seconds: s, favourite: fav, screenshot: shot) }

// Days
check("a clip just before midnight stays on its own day", Day(at("2026-12-31T23:59:59Z"), cal) == Day(2026, 12, 31))
check("a clip just after midnight is the new year", Day(at("2027-01-01T00:00:01Z"), cal) == Day(2027, 1, 1))
check("summer time counts", Day(at("2026-06-30T23:30:00Z"), cal) == Day(2026, 7, 1))
check("2026 has 365 days and 2028 has 366", Day.all(in: 2026).count == 365 && Day.all(in: 2028).count == 366)
check("29 February is there in a leap year", Day.all(in: 2028).contains(Day(2028, 2, 29)) && !Day.all(in: 2026).contains(Day(2026, 2, 29)))
check("days sort and survive being written down", Day(2026, 2, 28) < Day(2026, 3, 1) && Day(key: Day(2026, 3, 4).key) == Day(2026, 3, 4) && Day(key: "junk") == nil)

// Shortlist
let mixed = [item("p", .photo), item("v", .video, "2026-03-04T15:00:00Z", 8), item("l", .live, "2026-03-04T09:00:00Z", 3), item("s", .photo, "2026-03-04T10:00:00Z", shot: true)]
check("video, then Live Photo, then photo", Rules.shortlist(mixed, max: 5).map(\.id) == ["v", "l", "p"], Rules.shortlist(mixed, max: 5).map(\.id))
check("a favourite photo beats a plain video", Rules.shortlist(mixed + [item("f", .photo, "2026-03-04T18:00:00Z", fav: true)], max: 1).first?.id == "f")
let burst = (0..<30).map { item("b\($0)", .video, "2026-03-04T12:00:\(String(format: "%02d", $0))Z", 5) } + [item("tea", .live, "2026-03-04T18:00:00Z", 3)]
check("choices are spread over the day", Rules.shortlist(burst, max: 3).map(\.id).contains("tea"), Rules.shortlist(burst, max: 3).map(\.id))
check("a video under a second drops below a Live Photo", Rules.shortlist([item("tiny", .video, "2026-03-04T12:00:00Z", 0.4), item("l", .live, "2026-03-04T15:00:00Z", 3)], max: 1).first?.id == "l")
check("only screenshots means nothing", Rules.shortlist([item("s", .photo, shot: true)], max: 3).isEmpty)
let busy = (0..<3000).map { item("x\($0)", .photo, "2026-08-01T10:00:00Z") }, t0 = Date(); _ = Rules.shortlist(busy, max: 5)
check("3,000 photos in a day is quick", Date().timeIntervalSince(t0) < 0.5, Date().timeIntervalSince(t0))

// Saved videos
for n in ["IMG_1234.MOV", "IMG_E1234.MOV", "PXL_20260304_120000.mp4", "20260304_120000.mp4", "GH010023.MP4", "DJI_0042.MP4", "MVI_0099.MOV", "FullSizeRender.mov"] { check("\(n) was filmed", !Rules.isSaved(filename: n, hasPlace: false)) }
for n in ["v12044gd0000cq1.mp4", "3f2b8c9e-1d2a-4c55-9d1e-aa01bb02cc03.mp4", "RPReplay_Final1767168000.mp4", "WhatsApp Video 2026-03-04.mp4", "VID-20260304-WA0007.mp4", "download.mp4", "ScreenRecording_03-04-2026.mov"] { check("\(n) was saved", Rules.isSaved(filename: n, hasPlace: false)) }
check("a clip with a place was filmed, whatever it's called", !Rules.isSaved(filename: "a8f3.mov", hasPlace: true))
check("a screen recording is never a clip", Rules.isSaved(filename: "RPReplay_Final1.mp4", hasPlace: true))

// The best second
func clip(_ n: Int, _ f: (Double) -> Sample) -> [Sample] { (0..<n).map { f(Double($0) * 0.5) } }
let blurred = clip(13) { Sample(at: $0, sharp: (3.0...4.5).contains($0) ? 0.6 : 0.05, light: 0.5, change: 0.06) }
var b = Rules.bestSecond(blurred, seconds: 6); check("finds the sharp part", (2.9...3.6).contains(b.start), b)
b = Rules.bestSecond(clip(13) { Sample(at: $0, sharp: 0.5, light: 0.5, change: 0.06, faces: $0 >= 2 && $0 <= 3 ? 0.9 : 0) }, seconds: 6); check("finds the face", (1.9...2.1).contains(b.start), b)
b = Rules.bestSecond(clip(13) { $0 < 3 ? Sample(at: $0, sharp: 1, light: 0.5, change: 0.1) : Sample(at: $0, sharp: 0.25, light: 0.6, change: 0.02, faces: 0.6) }, seconds: 6); check("a face beats sharp grass", b.start >= 3, b)
b = Rules.bestSecond(clip(13) { $0 < 3 ? Sample(at: $0, sharp: 0.02, light: 0.5, change: 0.06, faces: 0.4) : Sample(at: $0, sharp: 0.5, light: 0.5, change: 0.06, faces: 0.4) }, seconds: 6); check("a sharp face beats a blurred one", b.start >= 3, b)
b = Rules.bestSecond(clip(13) { Sample(at: $0, sharp: 0.5, light: 0.5, change: $0 < 4 ? 0.6 : 0.06) }, seconds: 6); check("avoids the phone being waved about", b.start >= 4, b)
b = Rules.bestSecond(clip(13) { Sample(at: $0, sharp: 0.5, light: 0.5, change: 0.06) }, seconds: 6); check("doesn't start as the button is pressed", b.start >= 0.4 && b.start <= 4.6, b)
b = Rules.bestSecond(clip(13) { Sample(at: $0, sharp: 0.5, light: $0 < 3 ? 0.03 : 0.5, change: 0.06) }, seconds: 6); check("avoids the dark", b.start >= 3, b)
b = Rules.bestSecond([Sample(at: 0, sharp: 0.5, light: 0.5, change: 0), Sample(at: 0.3, sharp: 0.9, light: 0.5, change: 0)], seconds: 0.6); check("a clip under a second starts at the start", b.start == 0, b)
check("no frames is not a crash", Rules.bestSecond([], seconds: 0).start == 0)
b = Rules.bestSecond(clip(13) { Sample(at: $0, sharp: $0 > 5.4 ? 0.9 : 0.1, light: 0.5, change: 0) }, seconds: 6); check("never runs past the end", b.start <= 5, b)
check("rough starts are inside the clip", Rules.roughStart(item("v", .video, "2026-03-04T12:00:00Z", 0.5)) == 0 && Rules.roughStart(item("v", .video, "2026-03-04T12:00:00Z", 10)) < 9 && Rules.roughStart(item("l", .live)) == 1)
check("a good photo doesn't beat an ordinary video", Rules.worth(item("v", .video), 0.9) > Rules.worth(item("p", .photo), 1.5) && Rules.worth(item("p", .photo, fav: true), 1) > Rules.worth(item("v", .video), 1))

// Filling a space
var r = Rules.filled(720, 1280, into: 400, 340, focus: [0.5, 0.2]); check("a face near the top isn't cut off", r.w == 400 && -r.y <= 0.2 * r.h - 40 + 1e-6 && r.y <= 0, r)
r = Rules.filled(1920, 1080, into: 1080, 1920, focus: [0.15, 0.5]); check("a face at the side stays in an upright film", -r.x <= 0.15 * r.w && 0.15 * r.w + r.x < 1080 && r.h == 1920, r)
for f in [nil, [0.0, 0.0], [1.0, 1.0], [0.5, 0.5]] as [[Double]?] { for (w, h) in [(720.0, 1280.0), (1280, 720), (500, 500)] { let q = Rules.filled(w, h, into: 390, 300, focus: f); check("no gaps, \(Int(w))x\(Int(h)) \(f ?? [])", q.x <= 1e-9 && q.y <= 1e-9 && q.x + q.w >= 390 - 1e-9 && q.y + q.h >= 300 - 1e-9, q) } }
check("a pick without a face still opens", (try? JSONDecoder().decode(Pick.self, from: Data(#"{"id":"a","kind":2,"start":1,"seconds":3,"score":0}"#.utf8)))?.focus == nil)

// The diary
let d = Day(2026, 3, 4), pv = Pick(id: "v", kind: .video, start: 2, seconds: 8), pl = Pick(id: "l", kind: .live, start: 1, seconds: 3), pp = Pick(id: "p", kind: .photo, start: 0, seconds: 0)
let here = Set(mixed.map(\.id)); func without(_ x: String...) -> Set<String> { here.subtracting(x) }
var diary = Diary(); func ids(_ alive: Set<String>) -> [String] { diary.cuts(d, mixed, alive: alive).map(\.pick.id) }
check("works before anything has been measured", ids(here) == ["v"])
diary.found[d.key] = DayFound(picks: [pv, pl], tone: nil, mark: ""); check("uses what it measured", diary.cuts(d, mixed, alive: here).first?.pick.start == 2)
diary.change(d) { $0.cuts = [Cut(pp)] }; check("your choice wins", ids(here) == ["p"])
check("a deleted choice falls back", ids(without("p")) == ["v"]); check("so does a deleted best clip", ids(without("p", "v")) == ["l"]); check("an emptied day is empty", ids([]) == [])
diary.change(d) { $0.cuts = [Cut(pp), Cut(pl), Cut(pv)] }; check("several clips keep their order", ids(here) == ["p", "l", "v"]); check("deleting one leaves the others", ids(without("l")) == ["p", "v"])
diary.change(d) { $0.cuts![1].apart = true; $0.cuts![2].star = true }
check("a clip kept out of films stays in the day", ids(here).count == 3 && diary.segments([d], [d: mixed], alive: here).map(\.pick.id) == ["p", "v"])
check("a film of big moments has only those", diary.segments([d], [d: mixed], alive: here, starsOnly: true).map(\.pick.id) == ["v"])
check("two clips from one day are told apart", Set(diary.segments([d], [d: mixed], alive: here).map(\.id)).count == 2)
let back = try! JSONDecoder().decode(Diary.self, from: JSONEncoder().encode(diary)); check("choices are kept", back.choices == diary.choices && back.found[d.key]?.picks == [pv, pl])
diary.change(d) { $0.hidden = true }; check("a hidden day is left out", diary.segments([d], [d: mixed], alive: here).isEmpty)
diary.change(d) { $0 = Choice() }; check("undoing everything leaves nothing behind", diary.choices.isEmpty)
diary.change(d) { $0.cuts = [] }; check("taking the last clip off goes back to Blink's pick", diary.choices.isEmpty && ids(here) == ["v"])
check("a damaged file keeps the choices", (try? JSONDecoder().decode(Diary.self, from: Data(#"{"found":{"x":1},"choices":{"2026-03-04":{"hidden":true,"checked":false}}}"#.utf8)))?.choices.count == 1)
let old = #"{"choices":{"2026-03-04":{"checked":true,"hidden":false,"pick":{"focus":[0.5,0.2],"id":"l","kind":1,"score":1.5,"seconds":3,"start":1.4}},"2026-03-05":{"checked":false,"hidden":true}},"found":{}}"#
let opened = try? JSONDecoder().decode(Diary.self, from: Data(old.utf8)), first = opened?.choices[d.key]
check("choices from version 1.0 open unchanged", first?.checked == true && first?.cuts?.count == 1 && first?.cuts?[0].pick.start == 1.4 && first?.cuts?[0].pick.focus == [0.5, 0.2] && first?.cuts?[0].length == 1 && opened?.choices["2026-03-05"]?.hidden == true)
let e = Day(2026, 3, 5); var cloudy = Diary(); cloudy.found[e.key] = DayFound(picks: [], tone: nil, inCloud: 1, mark: ""); check("a day that's only in iCloud is skipped", cloudy.cuts(e, [item("c", .video)], alive: ["c"]).isEmpty)
check("films run in date order", Diary().segments([e, d], [d: mixed, e: [item("z", .photo)]], alive: here.union(["z"])).map(\.day) == [d, e])
check("an empty year is not a crash", Diary().segments(Day.all(in: 1999), [:], alive: []).isEmpty)
check("a new clip changes the mark, order doesn't", Rules.mark(mixed, savedToo: false) == Rules.mark(mixed.reversed(), savedToo: false) && Rules.mark(mixed, savedToo: false) != Rules.mark(burst, savedToo: false) && Rules.mark(mixed, savedToo: false) != Rules.mark(mixed, savedToo: true))

// Cuts
var cut = Cut(pv); cut.length = 6; cut = cut.settled(); check("a longer cut still fits its clip", cut.span == 6 && cut.pick.start == 2)
cut.length = 10; cut = cut.settled(); check("a cut can't outlast its clip", cut.span == 8 && cut.pick.start == 0, cut)
cut = Cut(pv); cut.pick.start = 99; check("a cut can't start past the end", cut.settled().pick.start == 7); cut.pick.start = -4; check("or before the beginning", cut.settled().pick.start == 0)
cut = Cut(Pick(id: "t", kind: .video, start: 0, seconds: 0.5)); check("a tiny clip still gets its second", cut.span == 1 && cut.settled().pick.start == 0)
cut = Cut(pp); cut.length = 7; check("a photo can last as long as you like", cut.settled().span == 7); cut.length = 0.1; check("nothing is too short to see", cut.settled().length == 0.5)
cut = Cut(Pick(id: "l", kind: .live, start: 1, seconds: 0)); check("an unopened Live Photo is taken as three seconds", cut.last == 2)
cut = Cut(pv); cut.caption = "Tea"; cut.length = 2; cut.zoom = 2; let other = cut.swapped(pl); check("swapping keeps the length but not the caption", other.length == 2 && other.caption.isEmpty && other.zoom == 1 && other.pick.id == "l")

// Turning and zooming
for t in 0..<4 { for f in [false, true] { let q = Rules.unturned(Rules.turned([0.2, 0.7], t, f), t, f); check("turning \(t) \(f) and back", abs(q[0] - 0.2) < 1e-9 && abs(q[1] - 0.7) < 1e-9, q) } }
check("the top goes to the right in one turn", Rules.turned([0.5, 0], 1, false) == [1, 0.5])
for t in 0..<4 { for z in [1.0, 1.7, 3] { for f in [nil, [0.1, 0.1], [0.9, 0.5]] as [[Double]?] {
    var c = Cut(pv); c.turn = t; c.zoom = z; c.flip = t == 2; c.pick.focus = f; let q = Rules.framed(1280, 720, into: 390, 300, c)
    check("no gaps, turned \(t) zoomed \(z) \(f ?? [])", q.x <= 1e-9 && q.y <= 1e-9 && q.x + q.w >= 390 - 1e-9 && q.y + q.h >= 300 - 1e-9 && abs(q.w / q.h - (t % 2 == 0 ? 1280.0 / 720 : 720.0 / 1280)) < 1e-9, q)
} } }
do { let a = Rules.framed(720, 1280, into: 400, 340, { var c = Cut(pv); c.pick.focus = [0.5, 0.2]; return c }()), b = Rules.filled(720, 1280, into: 400, 340, focus: [0.5, 0.2]); check("an unedited clip looks the same as before", a == b, (a, b)) }
do { var c = Cut(pv); c.zoom = 2; c.turn = 1; c.pick.focus = [0.5, 0.5]; let a = Rules.framed(1280, 720, into: 390, 300, c); c.pick.focus = Rules.dragged(c, 30, -20, 1280, 720, into: 390, 300); let b = Rules.framed(1280, 720, into: 390, 300, c); check("the picture follows the finger", abs(b.x - a.x - 30) < 1e-6 && abs(b.y - a.y + 20) < 1e-6, (a, b)) }

// Film timing
check("a second each is 30 frames each", Timing.frames([1, 1, 1], speed: 1) == [30, 30, 30]); check("twice as fast is half as long", Timing.frames([1, 1, 2], speed: 2) == [15, 15, 30])
let year = Timing.frames(Array(repeating: 1, count: 365), speed: 3.5); check("a fast year adds up", year.reduce(0, +) == Int((365 / 3.5 * 30).rounded()) && year.min()! >= 8, year.reduce(0, +)); check("nothing vanishes", Timing.frames([0.01, 0.01], speed: 4).allSatisfy { $0 >= 1 })
func ticks(_ gap: (Double) -> Double, _ secs: Double, first: Double = 0.31, noise: Float = 0.02) -> ([Float], [Double]) {
    var x = (0..<Int(secs * 22_050)).map { _ in Float.random(in: -noise...noise) }, t = first, at: [Double] = []
    while t < secs - 0.1 { at.append(t); for k in 0..<1_200 { x[Int(t * 22_050) + k] += Float(sin(Double(k) * 0.35) * exp(-Double(k) / 250)) * 0.7 }; t += gap(t) }
    return (x, at)
}
for bpm in [72.0, 100, 128, 150] { let (x, real) = ticks({ _ in 60 / bpm }, 40), f = Beat.find(x, rate: 22_050)
    let close = f.dropFirst(2).dropLast(2).filter { b in real.contains { abs($0 - b) < 0.035 } }.count; check("finds the beat at \(Int(bpm))", f.count > 20 && Double(close) >= 0.95 * Double(f.count - 4), (f.count, real.count, close)) }
do { let (x, real) = ticks({ 0.5 + 0.06 * sin($0 / 9) }, 60), f = Beat.find(x, rate: 22_050); let close = f.filter { b in real.contains { abs($0 - b) < 0.05 } }.count; check("follows a song that speeds up and slows down", f.count > 90 && Double(close) > 0.9 * Double(f.count), (f.count, close)) }
do { let hum = (0..<441_000).map { (i: Int) -> Float in let t = Double(i), swell = 1 + 0.02 * sin(t / 1_400); return Float(0.1 * sin(t * 0.25) * swell) }; check("a steady hum has no beat, even with a faint wobble", Beat.find(hum, rate: 22_050).isEmpty) }
do { let soft = (0..<441_000).map { (i: Int) -> Float in let t = Double(i) / 22_050, kick = 0.08 * sin(500 * t) * exp(-20 * t.truncatingRemainder(dividingBy: 0.5)); return Float(kick + 0.12 * sin(2_073 * t) + 0.1 * sin(2_607 * t)) }; check("a soft drum under loud chords still counts", Beat.find(soft, rate: 22_050).count > 35) }
check("silence has no beat", Beat.find([Float](repeating: 0, count: 441_000), rate: 22_050).isEmpty); check("neither does a steady hiss", Beat.find((0..<661_500).map { _ in Float.random(in: -0.3...0.3) }, rate: 22_050).isEmpty); check("or a scrap of sound", Beat.find([0.1, 0.2], rate: 22_050).isEmpty)
let pulse = (0..<14).map { 0.25 + 0.5 * Double($0) }, ends = Beat.ends(Array(repeating: 1, count: 30), beats: pulse, music: 7)
check("cuts land on beats, song after song", ends.allSatisfy { e in let r = e.truncatingRemainder(dividingBy: 7); return pulse.contains { abs($0 - r) < 1e-9 } }, ends); check("and stay about a second apart", zip(ends, ends.dropFirst()).allSatisfy { $1 - $0 > 0.45 && $1 - $0 < 1.6 } && abs(ends.last! - 30) < 1.1, ends)
check("short clips still get a beat each", zip(Beat.ends(Array(repeating: 0.2, count: 20), beats: pulse, music: 7), Beat.ends(Array(repeating: 0.2, count: 20), beats: pulse, music: 7).dropFirst()).allSatisfy { $1 > $0 })

do { // A clip that can't be opened: the ones after it still land on beats.
    var p = Pace(speed: 1, beats: pulse, music: 7), ok = true, t = 0; for n in 0..<20 where n % 6 != 3 { t += p.next(1); ok = ok && pulse.contains { abs($0 - (Double(t) / 30).truncatingRemainder(dividingBy: 7)) < 0.02 } }
    check("a missing clip doesn't knock the rest off the beat", ok) }

// Fitting a whole picture in
do { let c = Cut(pv), q = Rules.framed(1280, 720, into: 1080, 1920, c, fill: false); check("a whole picture sits in the middle", abs(q.w - 1080) < 1e-9 && abs(q.h - 607.5) < 1e-9 && abs(q.y - 656.25) < 1e-9 && q.x == 0, q)
    var z = c; z.zoom = 2; let r = Rules.framed(1280, 720, into: 1080, 1920, z, fill: false); check("zooming a whole picture keeps it covering the width", r.x <= 0 && r.x + r.w >= 1080 && r.y > 0, r) }

// Film options
var fo = FilmOptions(); fo.shape = .square; fo.speed = 1.5; fo.filter = .mono; fo.music = "tune.m4a"
check("film options are kept", (try? JSONDecoder().decode(FilmOptions.self, from: JSONEncoder().encode(fo))) == fo)
let odd = try? JSONDecoder().decode(FilmOptions.self, from: Data(#"{"shape":"round","speed":900,"fill":false}"#.utf8)); check("options that make no sense go back to normal", odd?.shape == .upright && odd?.speed == 4 && odd?.fill == false && odd?.date == true, odd as Any)
fo.uhd = true; check("4K square", fo.pixels == (2160, 2160)); check("HD upright", FilmOptions().pixels == (1080, 1920)); check("every size is even", FilmShape.allCases.allSatisfy { s in [true, false].allSatisfy { u in var o = FilmOptions(); o.shape = s; o.uhd = u; return Int(o.pixels.w) % 2 == 0 && Int(o.pixels.h) % 2 == 0 } })
check("dates work whichever way round they're chosen", FilmRange.dates(Day(2026, 3, 4), Day(2025, 12, 30)).has(Day(2026, 1, 1)) && !FilmRange.dates(Day(2025, 12, 30), Day(2026, 3, 4)).has(Day(2026, 3, 5)))
check("a month is one month of one year", FilmRange.month(2026, 2).has(Day(2026, 2, 28)) && !FilmRange.month(2026, 2).has(Day(2025, 2, 28)))

// Rewind
check("the same date in other years", Day(2026, 12, 31).again(in: 2019) == [Day(2019, 12, 31)]); check("29 February isn't lost", Day(2026, 2, 28).again(in: 2024) == [Day(2024, 2, 28), Day(2024, 2, 29)] && Day(2024, 2, 28).again(in: 2020) == [Day(2020, 2, 28)] && Day(2024, 2, 29).again(in: 2023).isEmpty && Day(2024, 2, 29).again(in: 2020) == [Day(2020, 2, 29)])

// Trips
check("days are counted properly", Day(1970, 1, 1).number == 0 && Day(2026, 3, 1).number - Day(2026, 2, 28).number == 1 && Day(2024, 3, 1).number - Day(2024, 2, 28).number == 2 && Day(2027, 1, 1).number - Day(2026, 1, 1).number == 365)
let nott = (lat: 52.954, lon: -1.15), dub = (lat: 25.2, lon: 55.27), lond = (lat: 51.5, lon: -0.12), derb = (lat: 52.92, lon: -1.47)
var spots: [Day: [Trips.Spot]] = [:]; for (n, x) in Day.all(in: 2026).enumerated() where n % 3 != 1 { spots[x] = [nott, nott, derb] }
check("staying at home is not a trip", Trips.find(spots).isEmpty)
for n in 1...13 { spots[Day(2026, 6, n)] = [dub] }; spots[Day(2026, 6, 5)] = nil; spots[Day(2026, 6, 6)] = nil; spots[Day(2026, 9, 9)] = [lond]; spots[Day(2026, 10, 3)] = [lond]; spots[Day(2026, 10, 4)] = [lond, nott, lond]
let away = Trips.find(spots); check("finds a holiday and a weekend, newest first", away.count == 2 && away.first?.first == Day(2026, 10, 3) && away.first?.days == 2 && away.last?.first == Day(2026, 6, 1) && away.last?.last == Day(2026, 6, 13) && abs((away.last?.lat ?? 0) - 25.2) < 0.01, away)
for x in Day.all(in: 2027) { spots[x] = [lond] }; check("moving house isn't one long trip", Trips.find(spots).allSatisfy { $0.days < 20 }, Trips.find(spots)); check("no places at all is fine", Trips.find([:]).isEmpty && Trips.find([d: []]).isEmpty)

// Highlights
let long = Day.all(in: 2026).enumerated().map { n, x in var c = Cut(Pick(id: "\(n)", kind: .video, start: 0, seconds: 5, score: Double((n * 37) % 101) / 50)); c.star = n == 200 || n == 7; return Segment(day: x, cut: c) }, sixty = Rules.highlights(long, most: 60)
check("a year in a minute", sixty.count == 60 && sixty.map(\.day) == sixty.map(\.day).sorted() && Set(sixty.map(\.day.month)).count == 12); check("it keeps the big moments", sixty.filter(\.cut.star).count == 2); check("a short year is used whole", Rules.highlights(Array(long.prefix(20)), most: 60).count == 20)

// Projects
var pro = Project(name: "Garden"); pro.entries = [.init(cut: Cut(pv), date: Date(timeIntervalSince1970: 500)), .init(cut: Cut(pl), date: Date(timeIntervalSince1970: 10)), .init(cut: Cut(pp), date: Date(timeIntervalSince1970: 10))]; pro.settle(); check("a project goes in date order", pro.entries.map(\.cut.pick.id) == ["l", "p", "v"])
pro.dated = false; pro.entries.swapAt(0, 2); pro.settle(); check("or in your own", pro.entries.map(\.cut.pick.id) == ["v", "p", "l"]); check("a deleted clip is left out of its film", pro.segments(alive: ["v", "l"]).map(\.pick.id) == ["v", "l"] && Set(pro.segments(alive: ["v", "l"]).map(\.id)).count == 2)

// Backups
var mine = Diary(); let roll = Dictionary(uniqueKeysWithValues: mixed.map { ($0.id, $0) })
mine.change(d) { $0.cuts = [Cut(pv), Cut(pp)]; $0.note = "Rain" }; mine.change(e) { $0.hidden = true }; mine.projects = [pro]
let kept = try! JSONDecoder().decode(Backup.self, from: JSONEncoder().encode(mine.backup(roll)))
var fresh = Diary(); let got = fresh.add(kept, roll); check("restoring onto an empty app brings everything back", fresh.choices == mine.choices && fresh.projects == mine.projects && got.days == 2 && got.projects == 1 && got.lost == 0, got)
let again = fresh.add(kept, roll); check("restoring twice changes nothing", again.days == 0 && again.projects == 0 && fresh.choices == mine.choices)
let moved = Dictionary(uniqueKeysWithValues: mixed.map { i in var x = i; x.id = "new-" + i.id; return (x.id, x) }); var phone = Diary(); let onto = phone.add(kept, moved); check("a new iPhone finds the same photos", phone.choices[d.key]?.cuts?.map(\.pick.id) == ["new-v", "new-p"] && phone.projects[0].entries[0].cut.pick.id == "new-v" && onto.lost == 0, (phone, onto))
var settled = Diary(); settled.change(d) { $0.cuts = [Cut(pl)] }; _ = settled.add(kept, roll); check("what's already chosen stays, and the note is added", settled.choices[d.key]?.cuts?.map(\.pick.id) == ["l"] && settled.choices[d.key]?.note == "Rain" && settled.choices[e.key]?.hidden == true)
var bare = Diary(); check("clips that aren't on this iPhone are counted", bare.add(kept, [:]).lost == 5 && bare.cuts(d, [], alive: []).isEmpty); check("some other file isn't a backup", (try? JSONDecoder().decode(Backup.self, from: Data("{\"a\":1}".utf8))) == nil)

// Sending a project
let box = FileManager.default.temporaryDirectory.appendingPathComponent("blink-\(UUID().uuidString)"); try! FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
func file(_ n: String, _ size: Int) -> URL { let u = box.appendingPathComponent(n); try! Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: u); return u }
do {
    let a = file("a.mov", 2_500_000), b = file("b.jpg", 77), out = box.appendingPathComponent("Garden.blinkproject"), inside = box.appendingPathComponent("in"); try! FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
    try! Parcel.write(pro, [("v", a), ("p", b)], to: out); let p = try! Parcel.read(out, into: inside), ids = p.entries.map(\.cut.pick.id)
    check("a project arrives with its clips", p.name == "Garden" && ids.count == 2 && ids.allSatisfy { $0.hasPrefix(Parcel.own) } && p.id != pro.id, ids)
    check("the clips are the same, byte for byte", (try? Data(contentsOf: inside.appendingPathComponent(String(ids[0].dropFirst(4))))) == (try? Data(contentsOf: a)) && (try? Data(contentsOf: inside.appendingPathComponent(String(ids[1].dropFirst(4)))))?.count == 77)
    let whole = try! Data(contentsOf: out), files = { (try? FileManager.default.contentsOfDirectory(atPath: inside.path).count) ?? 0 }, had = files(); var ok = true
    for bad in [Data(), Data("hello there".utf8), whole.prefix(9), whole.prefix(200), whole.prefix(whole.count - 5), whole + Data([1]), Data("BLINK1".utf8) + Data([255, 255, 255, 255]) + whole.suffix(50)] { let u = box.appendingPathComponent("bad"); try! Data(bad).write(to: u); if (try? Parcel.read(u, into: inside)) != nil { ok = false } }
    check("a broken file is refused and leaves nothing behind", ok && files() == had, (files(), had))
    let l = Parcel.Label(project: pro, files: [.init(id: "../../x", type: "../sh", size: 3)]), j = try! JSONEncoder().encode(l); var n = UInt32(j.count).littleEndian
    let u = box.appendingPathComponent("nasty"); try! (Parcel.mark + Data(bytes: &n, count: 4) + j + Data([1, 2, 3])).write(to: u); check("a file can't choose where it's written", (try? Parcel.read(u, into: inside)) == nil && files() == had)
}
try? FileManager.default.removeItem(at: box)

// Places
if CommandLine.arguments.count > 1, let places = Places(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) {
    for (n, c, a, o) in [("Nottingham", "GB", 52.9540, -1.1500), ("Arnold", "GB", 53.0050, -1.1270), ("London", "GB", 51.5080, -0.1280), ("Dubai", "AE", 25.2048, 55.2708), ("Derby", "GB", 52.9220, -1.4760), ("Manchester", "GB", 53.4800, -2.2430), ("Monastir", "TN", 35.7770, 10.8260), ("Auckland", "NZ", -36.8500, 174.7600), ("New York City", "US", 40.7130, -74.0060)] {
        let p = places.nearest(a, o); check("knows it's in \(n)", p?.name == n && p?.country == c, p as Any) }
    check("says nothing far out at sea", places.nearest(48, -30) == nil && places.nearest(0, 0) == nil); check("the poles and the date line are safe", places.nearest(90, 0) == nil && places.nearest(-17.7, 179.99, within: 300) != nil)
    let t = Date(); for i in 0..<2_000 { _ = places.nearest(Double(i % 60), Double(i % 170)) }; check("2,000 places are quick", Date().timeIntervalSince(t) < 2, Date().timeIntervalSince(t))
} else { check("the place list opens", false) }
check("a broken place list is refused", Places(Data([1, 2, 3])) == nil && Places(Data("PLC1".utf8) + Data(repeating: 255, count: 40)) == nil)

// The wall
for y in [2026, 2028] { check("a touch on the wall lands on the day drawn there, \(y)", Day.all(in: y).allSatisfy { let p = Wall.spot($0); return Wall.day(x: p.x, y: p.y, year: y) == $0 }) }
check("a touch past the end of February is its last day", Wall.day(x: 0.99, y: 1.5 / 12, year: 2026) == Day(2026, 2, 28))
check("a touch outside the wall is safe", Wall.day(x: -3, y: 9, year: 2026) == Day(2026, 12, 1))

// Colours and words
func px(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ n: Int) -> [UInt8] { (0..<n).flatMap { _ in [r, g, b, 255] } }
let sea = Rules.tone(px(120, 118, 115, 200) + px(20, 120, 200, 56)); check("a blue sea on a grey day is blue", sea[2] > sea[0] + 0.2, sea)
let fog = Rules.tone(px(150, 150, 152, 256)); check("fog is grey", abs(fog[0] - fog[2]) < 0.01, fog)
check("no pixels is not a crash", Rules.tone([]).count == 3)
check("lengths read well", lengthWords(319) == "5 min 19 sec" && lengthWords(60) == "1 min" && lengthWords(7) == "7 sec")
check("counts read well", count(1, "day") == "1 day" && count(3, "day") == "3 days")
print(bad == 0 ? "All good" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
