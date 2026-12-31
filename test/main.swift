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
let d = Day(2026, 3, 4), pv = Pick(id: "v", kind: .video, start: 2, seconds: 8), pl = Pick(id: "l", kind: .live, start: 1, seconds: 3)
var diary = Diary(); check("works before anything has been measured", diary.pick(d, mixed)?.id == "v")
diary.found[d.key] = DayFound(picks: [pv, pl], tone: nil, mark: ""); check("uses what it measured", diary.pick(d, mixed)?.start == 2)
diary.change(d) { $0.pick = Pick(id: "p", kind: .photo, start: 0, seconds: 0) }; check("your choice wins", diary.pick(d, mixed)?.id == "p")
check("a deleted choice falls back", diary.pick(d, mixed.filter { $0.id != "p" })?.id == "v")
check("so does a deleted best clip", diary.pick(d, mixed.filter { $0.id != "p" && $0.id != "v" })?.id == "l")
check("an emptied day is empty", diary.pick(d, []) == nil)
diary.change(d) { $0.hidden = true }; check("a hidden day is left out", diary.segments([d], [d: mixed]).isEmpty)
let back = try! JSONDecoder().decode(Diary.self, from: JSONEncoder().encode(diary)); check("choices are kept", back.choices == diary.choices && back.found[d.key]?.picks == [pv, pl])
diary.change(d) { $0 = Choice() }; check("undoing everything leaves nothing behind", diary.choices.isEmpty)
check("a damaged file keeps the choices", (try? JSONDecoder().decode(Diary.self, from: Data(#"{"found":{"x":1},"choices":{"2026-03-04":{"hidden":true,"checked":false}}}"#.utf8)))?.choices.count == 1)
let e = Day(2026, 3, 5); var cloudy = Diary(); cloudy.found[e.key] = DayFound(picks: [], tone: nil, inCloud: 1, mark: ""); check("a day that's only in iCloud is skipped", cloudy.pick(e, [item("c", .video)]) == nil)
check("films run in date order", diary.segments([e, d], [d: mixed, e: [item("z", .photo)]]).map(\.day) == [d, e])
check("an empty year is not a crash", diary.segments(Day.all(in: 1999), [:]).isEmpty)
check("a new clip changes the mark, order doesn't", Rules.mark(mixed, savedToo: false) == Rules.mark(mixed.reversed(), savedToo: false) && Rules.mark(mixed, savedToo: false) != Rules.mark(burst, savedToo: false) && Rules.mark(mixed, savedToo: false) != Rules.mark(mixed, savedToo: true))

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
