import AVFoundation
import CoreGraphics
import Vision

/// Looks closely at a day's clips and finds the best second in each. All of it runs on this iPhone.
enum Measure {
    struct Look { var sample: Sample, small: [Float], colours: [UInt8], paperwork: Bool, focus: [Double]? }

    static func day(_ items: [Item], savedToo: Bool) async -> DayFound {
        var out = DayFound(picks: [], tone: nil, mark: Rules.mark(items, savedToo: savedToo)), tones: [String: [Double]] = [:], videos = 0
        for i in Rules.shortlist(items, max: 14) {
            if out.picks.count >= 4 || Task.isCancelled { break }
            if i.kind == .video {
                if videos >= 3 { continue }
                if !savedToo, let a = Library.asset(i.id), Rules.isSaved(filename: Library.filename(a), hasPlace: i.hasPlace) { out.skipped += 1; continue }
            }
            if i.kind == .photo {
                guard let p = await Library.still(i.id, side: 480)?.cgImage else { out.inCloud += 1; continue }
                let l = await look(p, at: 0, before: nil)
                // Receipts, documents and the like.
                if l.paperwork && !i.favourite { out.skipped += 1; continue }
                tones[i.id] = Rules.tone(l.colours)
                out.picks.append(Pick(id: i.id, kind: .photo, start: 0, seconds: 0, score: Rules.worth(i, Rules.quality(l.sample, sharpest: l.sample.sharp)), focus: l.focus))
                continue
            }
            do {
                let film = try await Library.film(i.id, i.kind), seconds = max(0.1, try await film.load(.duration).seconds); Trial.note("opened \(i.id.prefix(6)), \(seconds) sec")
                let r = await second(film, seconds)
                if i.kind == .video { videos += 1 } else { Library.forget(i.id) }
                guard let r else { out.skipped += 1; continue }
                tones[i.id] = Rules.tone(r.colours)
                out.picks.append(Pick(id: i.id, kind: i.kind, start: r.start, seconds: seconds, score: Rules.worth(i, r.score), focus: r.focus))
            } catch Library.Missing.inCloud { out.inCloud += 1 } catch { out.skipped += 1 }
        }
        out.picks.sort { $0.score > $1.score }
        out.tone = out.picks.first.flatMap { tones[$0.id] }
        return out
    }

    /// Short clips are read all the way through. Long ones get a skim first, then a proper look at the two best places.
    private static func second(_ film: AVAsset, _ seconds: Double) async -> (start: Double, score: Double, colours: [UInt8], focus: [Double]?)? {
        var looks: [Look]
        if seconds <= 9 { looks = await read(film, Array(stride(from: 0, through: max(0, seconds - 0.05), by: 0.5)), run: true) }
        else {
            let step = seconds / 14, skim = await read(film, (0..<14).map { (Double($0) + 0.5) * step }, run: false)
            let sharpest = skim.map(\.sample.sharp).max() ?? 0
            let best = skim.sorted { Rules.quality($0.sample, sharpest: sharpest) > Rules.quality($1.sample, sharpest: sharpest) }.prefix(2)
            looks = []
            for b in best { let a = max(0, min(b.sample.at - 1.25, seconds - 2.55)); looks += await read(film, (0..<6).map { a + Double($0) * 0.5 }, run: true) }
        }
        guard !looks.isEmpty else { return nil }
        let b = Rules.bestSecond(looks.map(\.sample).sorted { $0.at < $1.at }, seconds: seconds)
        let c = looks.min { abs($0.sample.at - b.start) < abs($1.sample.at - b.start) }!
        let faces = looks.filter { $0.focus != nil && $0.sample.at >= b.start - 0.3 && $0.sample.at <= b.start + Rules.second + 0.3 }
        return (b.start, b.score, c.colours, faces.max { $0.sample.faces < $1.sample.faces }?.focus)
    }

    private static func read(_ film: AVAsset, _ times: [Double], run: Bool) async -> [Look] {
        let g = AVAssetImageGenerator(asset: film)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 480, height: 480)
        let slack = CMTime(seconds: 0.15, preferredTimescale: 600)
        g.requestedTimeToleranceBefore = slack; g.requestedTimeToleranceAfter = slack
        var out: [Look] = []
        for await r in g.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            if Task.isCancelled { break }
            guard case .success(let asked, let image, _) = r else { continue }
            out.append(await look(image, at: asked.seconds, before: run ? out.last?.small : nil))
        }
        return out
    }

    static func look(_ image: CGImage, at t: Double, before: [Float]?) async -> Look {
        let w = 256, h = max(16, min(512, image.height * w / max(1, image.width))), g = grey(image, w, h)
        // How crisp the edges are.
        var edges = 0.0, light = 0.0
        g.withUnsafeBufferPointer { p in
            for y in 1..<(h - 1) { for x in 1..<(w - 1) {
                let i = y * w + x, l = 4 * p[i] - p[i - 1] - p[i + 1] - p[i - w] - p[i + w]
                edges += Double(l * l); light += Double(p[i])
            } }
        }
        let n = Double((w - 2) * (h - 2)), small = grey(image, 32, 32)
        let change = before.map { b in zip(b, small).reduce(0.0) { $0 + Double(abs($1.0 - $1.1)) } / Double(small.count) } ?? 0.06
        var s = Sample(at: t, sharp: min(1, (edges / n).squareRoot() / 0.16), light: light / n, change: min(1, change * 2))
        let seen = await Eyes.see(image); s.faces = seen.faces; s.beauty = seen.beauty
        return Look(sample: s, small: small, colours: colours(image), paperwork: seen.paperwork, focus: seen.focus)
    }
    private static func grey(_ i: CGImage, _ w: Int, _ h: Int) -> [Float] {
        var px = [UInt8](repeating: 0, count: w * h)
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            c?.interpolationQuality = .medium; c?.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return px.map { Float($0) / 255 }
    }
    private static func colours(_ i: CGImage) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: 24 * 24 * 4)
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            c?.interpolationQuality = .medium; c?.draw(i, in: CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        return px
    }
}

/// Apple's built-in face and picture-quality checks. If one can't run, or never answers, the clip is judged without it.
private enum Eyes {
    typealias Seen = (faces: Double, beauty: Double, paperwork: Bool, focus: [Double]?)
    private static let queue = DispatchQueue(label: "blink.eyes", qos: .utility, attributes: .concurrent), lock = NSLock()
    nonisolated(unsafe) private static var silences = 0

    static func see(_ image: CGImage) async -> Seen {
        if lock.withLock({ silences >= 3 }) { return (0, 0, false, nil) }
        return await withCheckedContinuation { c in
            let once = Once(c)
            queue.async { if once.answer(look(image)) { lock.withLock { silences = 0 } } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8) { if once.answer((0, 0, false, nil)) { lock.withLock { silences += 1 }; Trial.note("no answer from Vision") } }
        }
    }
    private final class Once: @unchecked Sendable {
        private var waiting: CheckedContinuation<Seen, Never>?; private let lock = NSLock()
        init(_ c: CheckedContinuation<Seen, Never>) { waiting = c }
        func answer(_ s: Seen) -> Bool { let c = lock.withLock { let c = waiting; waiting = nil; return c }; c?.resume(returning: s); return c != nil }
    }

    private static func look(_ image: CGImage) -> Seen {
        let run = VNImageRequestHandler(cgImage: image), quality = VNDetectFaceCaptureQualityRequest(), looks = VNCalculateImageAestheticsScoresRequest()
        var found: [VNFaceObservation] = [], beauty = 0.0, paperwork = false
        if (try? run.perform([quality])) != nil { found = quality.results ?? [] }
        else { let plain = VNDetectFaceRectanglesRequest(); if (try? run.perform([plain])) != nil { found = plain.results ?? [] } }
        let best = found.map { (box: $0.boundingBox, worth: worth($0.boundingBox, Double($0.faceCaptureQuality ?? 0.5))) }.max { $0.worth < $1.worth }
        if (try? run.perform([looks])) != nil, let r = looks.results?.first { beauty = max(0, min(1, (Double(r.overallScore) + 0.3) / 1.1)); paperwork = r.isUtility }
        return (best?.worth ?? 0, beauty, paperwork, best.map { [Double($0.box.midX), 1 - Double($0.box.midY)] })
    }
    /// A clear face counts for more than somebody far away in the background.
    private static func worth(_ box: CGRect, _ quality: Double) -> Double { min(1, 0.35 + quality * 0.65) * min(1, Double(box.width * box.height) / 0.02) }
}
