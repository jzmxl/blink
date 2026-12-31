import AVFoundation
import CoreImage
import SwiftUI

struct FilmOptions: Equatable {
    var upright = true, fill = true, date = true, sound = true, music: URL?, look = Look.wall
    var size: CGSize { upright ? CGSize(width: 1080, height: 1920) : CGSize(width: 1920, height: 1080) }
}

/// Joins the chosen seconds into one film. Reads a day, draws it, writes it, then moves on, so a year needs no more memory than a day.
final class FilmMaker: @unchecked Sendable {
    enum Trouble: LocalizedError {
        case nothing, writing(Error?)
        var errorDescription: String? {
            switch self {
            case .nothing: "None of these clips could be opened. They may only be in iCloud."
            case .writing(let e): "The film couldn't be written. Check your iPhone has space free, then try again." + (e.map { " (\($0.localizedDescription))" } ?? "")
            }
        }
    }
    static let frames = 30, rate = 44_100

    private let options: FilmOptions, size: CGSize, drawing = CIContext(options: [.cacheIntermediates: false]), colour = CGColorSpace(name: CGColorSpace.itur_709)!
    init(_ o: FilmOptions) { options = o; size = o.size }

    /// Returns the days that had to be left out.
    func make(_ segments: [Segment], to url: URL, progress: @escaping (Double, Day) -> Void) async throws -> [Day] {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]])
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
        picture.expectsMediaDataInRealTime = false; sound.expectsMediaDataInRealTime = false
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
        writer.add(picture); writer.add(sound)
        guard writer.startWriting() else { throw Trouble.writing(writer.error) }
        writer.startSession(atSourceTime: .zero)

        // Picture and sound are fed separately. The writer sometimes wants more of one before it will take any more of the other,
        // so feeding them in turn can leave it and us waiting for each other for ever.
        let shelf = Shelf { [self] n in guard segments.indices.contains(n) else { return nil }; return await open(segments[n].pick) }
        do {
            let left = try await withThrowingTaskGroup(of: [Day].self) { both in
                both.addTask { [self] in try await pictures(segments, shelf, picture, pixels, writer, progress) }
                both.addTask { [self] in try await sounds(segments, shelf, sound, writer); return [] }
                var left: [Day] = []; for try await x in both { left += x }; return left
            }
            if left.count == segments.count { throw Trouble.nothing }
            await writer.finishWriting()
            guard writer.status == .completed else { throw Trouble.writing(writer.error) }
            return left
        } catch { if writer.status == .writing { writer.cancelWriting() }; try? FileManager.default.removeItem(at: url); throw error }
    }

    private func pictures(_ segments: [Segment], _ shelf: Shelf, _ input: AVAssetWriterInput, _ pixels: AVAssetWriterInputPixelBufferAdaptor, _ writer: AVAssetWriter, _ progress: @escaping (Double, Day) -> Void) async throws -> [Day] {
        var frame = 0, left: [Day] = []
        for (n, s) in segments.enumerated() {
            try Task.checkCancellation()
            progress(Double(n) / Double(segments.count), s.day)
            guard let source = await shelf.take(n) else { left.append(s.day); continue }
            let label = options.date ? DateLabel.image(s.day, options.look, size) : nil
            for k in 0..<Self.frames {
                let seen = await source.frame(k)
                try await wait(input, writer, "picture")
                try autoreleasepool {
                    guard let pool = pixels.pixelBufferPool else { throw Trouble.writing(writer.error) }
                    var made: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let b = made else { throw Trouble.writing(writer.error) }
                    var image = lay(seen, s.pick.focus); if let label { image = label.composited(over: image) }
                    drawing.render(image, to: b, bounds: CGRect(origin: .zero, size: size), colorSpace: colour)
                    if !pixels.append(b, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(Self.frames))) { throw Trouble.writing(writer.error) }
                }
                frame += 1
            }
            source.close(); await shelf.done(n); Trial.note("film \(s.day.key)")
        }
        input.markAsFinished(); return left
    }

    private func sounds(_ segments: [Segment], _ shelf: Shelf, _ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        let format = try Self.soundFormat(), music = options.music.map(Music.init), part = Self.rate / 10
        var at = 0
        for n in segments.indices {
            try Task.checkCancellation()
            guard let source = await shelf.take(n) else { continue }
            var heard = options.sound ? await source.sound() : [Float](repeating: 0, count: Self.rate * 2)
            if let music {
                let tune = await music.next(Self.rate)
                for i in heard.indices { heard[i] = max(-1, min(1, heard[i] * 0.55 + tune[i] * 0.75)) }
            }
            for k in 0..<10 {
                try await wait(input, writer, "sound")
                if !input.append(try Self.soundBuffer(Array(heard[(k * part * 2)..<((k + 1) * part * 2)]), at: at, format)) { throw Trouble.writing(writer.error) }
                at += part
            }
            await shelf.done(n)
        }
        input.markAsFinished()
    }

    private func wait(_ i: AVAssetWriterInput, _ w: AVAssetWriter, _ what: String) async throws {
        var turns = 0
        while !i.isReadyForMoreMediaData {
            if w.status != .writing { throw Trouble.writing(w.error) }
            try await Task.sleep(for: .milliseconds(3)); turns += 1
            if turns == 2_000 { Trial.note("waiting to write \(what)") }
            if turns > 20_000 { throw Trouble.writing(nil) }
        }
    }

    /// Opens each day once, for both the picture and the sound, and lets go of it when both have finished.
    private actor Shelf {
        private var open: [Int: Task<Source?, Never>] = [:], finished: [Int: Int] = [:]
        private let make: @Sendable (Int) async -> Source?
        init(_ make: @escaping @Sendable (Int) async -> Source?) { self.make = make }
        func take(_ n: Int) async -> Source? {
            if open[n] == nil { let make = make; open[n] = Task { await make(n) } }
            return await open[n]!.value
        }
        func done(_ n: Int) { finished[n, default: 0] += 1; if finished[n] == 2 { open[n] = nil; finished[n] = nil } }
    }

    // MARK: Drawing

    /// Fits a picture to the film: either filling it, or whole with a soft copy of itself behind.
    private func lay(_ picture: CIImage, _ focus: [Double]?) -> CIImage {
        let box = CGRect(origin: .zero, size: size), i = picture.transformed(by: CGAffineTransform(translationX: -picture.extent.minX, y: -picture.extent.minY)), e = i.extent
        guard e.width > 0, e.height > 0 else { return CIImage(color: .black).cropped(to: box) }
        let big = max(size.width / e.width, size.height / e.height), whole = min(size.width / e.width, size.height / e.height)
        func placed(_ k: CGFloat) -> CIImage { i.transformed(by: CGAffineTransform(scaleX: k, y: k).concatenating(CGAffineTransform(translationX: (size.width - e.width * k) / 2, y: (size.height - e.height * k) / 2))) }
        // Video counts down from the top, Core Image counts up from the bottom.
        let r = Rules.filled(e.width, e.height, into: size.width, size.height, focus: focus)
        // The outermost pixels can be half empty, which shows as a thin grey line, so stretch the ones just inside instead.
        let full = i.cropped(to: e.insetBy(dx: 1, dy: 1).integral).clampedToExtent().transformed(by: CGAffineTransform(scaleX: big, y: big).concatenating(CGAffineTransform(translationX: r.x, y: size.height - r.y - r.h))).cropped(to: box)
        if options.fill || big / whole < 1.02 { return full }
        let soft = full.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 46]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.7]).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.9]).cropped(to: box)
        return placed(whole).composited(over: soft)
    }

    private func open(_ p: Pick) async -> Source? {
        if p.kind == .photo {
            guard let i = await Library.still(p.id, side: 2200), let c = CIImage(image: i, options: [.applyOrientationProperty: true]) else { return nil }
            let turned = i.cgImage != nil && i.imageOrientation != .up ? CIImage(cgImage: i.upright.cgImage!) : c
            return Photo(turned)
        }
        guard let film = try? await Library.film(p.id, p.kind) else { return nil }
        return try? await Clip(film, p.start)
    }

    // MARK: Sound

    static func soundFormat() throws -> CMAudioFormatDescription {
        var d = AudioStreamBasicDescription(mSampleRate: Float64(rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var f: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f)
        guard let f else { throw Trouble.writing(nil) }
        return f
    }
    static func soundBuffer(_ x: [Float], at sample: Int, _ f: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let bytes = x.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?, out: CMSampleBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block else { throw Trouble.writing(nil) }
        _ = x.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: f, sampleCount: x.count / 2, presentationTimeStamp: CMTime(value: CMTimeValue(sample), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &out)
        guard let out else { throw Trouble.writing(nil) }
        return out
    }
}

/// Where one day's frames and sound come from.
private protocol Source: Sendable { func frame(_ k: Int) async -> CIImage; func sound() async -> [Float]; func close() }

private final class Photo: Source, @unchecked Sendable {
    private let picture: CIImage
    init(_ c: CIImage) { picture = c }
    /// A slow zoom, so a photo doesn't sit still among moving clips.
    func frame(_ k: Int) async -> CIImage {
        let e = picture.extent, z = 1 + 0.06 * CGFloat(k) / CGFloat(FilmMaker.frames), w = e.width / z, h = e.height / z
        return picture.cropped(to: CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h))
    }
    func sound() async -> [Float] { [Float](repeating: 0, count: FilmMaker.rate * 2) }
    func close() {}
}

private final class Clip: Source, @unchecked Sendable {
    private let film: AVAsset, start: Double, queue = DispatchQueue(label: "blink.clip", qos: .userInitiated)
    private var reader: Frames?, slow: AVAssetImageGenerator?, shown = CIImage.black, waiting: (at: Double, image: CIImage)?
    /// Set once HDR clips have got stuck on this iPhone, so the rest go straight to the other way.
    nonisolated(unsafe) private static var hdrSticks = false

    init(_ film: AVAsset, _ start: Double) async throws {
        self.film = film; self.start = start
        let tracks = try await film.loadTracks(withMediaType: .video); guard let track = tracks.first else { throw Library.Missing.gone }
        let hdr = ((try? await track.load(.mediaCharacteristics)) ?? []).contains(.containsHDRVideo)
        if !(hdr && Self.hdrSticks) { do {
            let r = try await Frames(film, tracks, start)
            if let first = await within(8, on: queue, { r.next() }) { if let first { reader = r; shown = first.image } else { Trial.note("no first frame at \(start): \(r.trouble)") } } else { Trial.note("a clip got stuck, hdr \(hdr)"); if hdr { Self.hdrSticks = true }; r.stop() }
        } catch { Trial.note("a clip wouldn't open at \(start): \(error)") } }
        guard reader == nil else { return }
        // Slower, but it copes with anything Photos can show: ask for each frame as a picture.
        let g = AVAssetImageGenerator(asset: film); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 2200, height: 2200)
        g.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60); g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        guard let first = try? await g.image(at: CMTime(seconds: start, preferredTimescale: 600)).image else { throw Library.Missing.gone }
        slow = g; shown = CIImage(cgImage: first); Trial.note("reading a clip frame by frame, hdr \(hdr)")
    }
    /// The frame showing at this moment. If the clip runs out, its last frame stays up.
    func frame(_ k: Int) async -> CIImage {
        let t = (Double(k) + 0.5) / Double(FilmMaker.frames)
        if let slow {
            if k > 0, let i = try? await slow.image(at: CMTime(seconds: start + Double(k) / Double(FilmMaker.frames), preferredTimescale: 600)).image { shown = CIImage(cgImage: i) }
            return shown
        }
        while let r = reader {
            if waiting == nil {
                guard let got = await within(8, on: queue, { r.next() }) else { r.stop(); reader = nil; break }
                waiting = got
            }
            guard let w = waiting, w.at <= t else { break }
            shown = w.image; waiting = nil
        }
        return shown
    }
    func close() { reader?.stop() }

    func sound() async -> [Float] {
        let quiet = [Float](repeating: 0, count: FilmMaker.rate * 2), film = film, start = start
        guard let tracks = try? await film.loadTracks(withMediaType: .audio), !tracks.isEmpty else { return quiet }
        return await within(10, on: DispatchQueue(label: "blink.sound", qos: .userInitiated)) {
            var out = quiet
            guard let r = try? AVAssetReader(asset: film) else { return out }
            let o = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: Music.settings)
            r.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 44_100), duration: CMTime(seconds: Rules.second, preferredTimescale: 44_100))
            guard r.canAdd(o) else { return out }
            r.add(o); guard r.startReading() else { return out }
            while let b = o.copyNextSampleBuffer() {
                let from = Int(((CMSampleBufferGetPresentationTimeStamp(b).seconds - start) * Double(FilmMaker.rate)).rounded()) * 2
                for (i, v) in Music.samples(b).enumerated() where from + i >= 0 && from + i < out.count { out[from + i] = v }
            }
            // Soften each join, so there's no click between days.
            let edge = 700; for i in 0..<edge { let g = Float(i) / Float(edge); for c in 0..<2 { out[i * 2 + c] *= g; out[out.count - 1 - i * 2 - c] *= g } }
            return out
        } ?? quiet
    }

    /// Reads a second of video, one frame after another.
    private final class Frames: @unchecked Sendable {
        private let reader: AVAssetReader, output: AVAssetReaderOutput, start: Double
        private var turn: CGAffineTransform?, ended = false
        init(_ film: AVAsset, _ tracks: [AVAssetTrack], _ start: Double) async throws {
            self.start = start; reader = try AVAssetReader(asset: film)
            let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            // Asking for anything past the end makes iOS refuse the whole clip.
            let ends = min(try await film.load(.duration).seconds, try await tracks[0].load(.timeRange).end.seconds), much = max(0.03, min(Rules.second + 0.1, ends - start - 0.002))
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 6_000), duration: CMTime(seconds: much, preferredTimescale: 6_000))
            // This turns the picture the right way up, evens out the frame rate, and brings HDR down to ordinary colour.
            if let c = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: film), c.renderSize.width > 0 {
                c.frameDuration = CMTime(value: 1, timescale: CMTimeScale(FilmMaker.frames))
                c.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; c.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; c.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
                let o = AVAssetReaderVideoCompositionOutput(videoTracks: tracks, videoSettings: pixels); o.videoComposition = c; output = o
            } else {
                output = AVAssetReaderTrackOutput(track: tracks[0], outputSettings: pixels); turn = try await tracks[0].load(.preferredTransform)
            }
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw Library.Missing.gone }
            reader.add(output); guard reader.startReading() else { throw reader.error ?? Library.Missing.gone }
        }
        func next() -> (at: Double, image: CIImage)? {
            while !ended {
                guard let b = output.copyNextSampleBuffer() else { ended = true; return nil }
                guard let p = CMSampleBufferGetImageBuffer(b) else { continue }
                var i = CIImage(cvPixelBuffer: p)
                if let turn, turn != .identity { // Core Image counts up from the bottom, video counts down from the top.
                    let flip = CGAffineTransform(scaleX: 1, y: -1); i = i.transformed(by: flip.concatenating(turn).concatenating(flip))
                }
                return (CMSampleBufferGetPresentationTimeStamp(b).seconds - start, i)
            }
            return nil
        }
        var trouble: String { reader.error.map { "\($0)" } ?? "no reason given" }
        func stop() { DispatchQueue.global(qos: .utility).async { if self.reader.status == .reading { self.reader.cancelReading() } } }
    }
}

/// The person's own music, starting again if the film is longer.
final class Music {
    static let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: FilmMaker.rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]
    static func samples(_ b: CMSampleBuffer) -> [Float] {
        guard let block = CMSampleBufferGetDataBuffer(b) else { return [] }
        let n = CMBlockBufferGetDataLength(block); var x = [Float](repeating: 0, count: n / 4)
        _ = x.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n / 4 * 4, destination: $0.baseAddress!) }
        return x
    }
    private let asset: AVAsset; private var reader: AVAssetReader?, output: AVAssetReaderOutput?, kept: [Float] = [], silent = false
    init(_ u: URL) { asset = AVURLAsset(url: u) }

    func next(_ frames: Int) async -> [Float] {
        let n = frames * 2; var restarts = 0
        while kept.count < n && !silent {
            if output == nil { restarts += 1; if restarts > 200 { silent = true }; await open() }
            if let b = output?.copyNextSampleBuffer() { kept += Self.samples(b) } else { output = nil; reader = nil }
        }
        if kept.count < n { kept += [Float](repeating: 0, count: n - kept.count) }
        let x = Array(kept.prefix(n)); kept.removeFirst(n); return x
    }
    private func open() async {
        guard let t = try? await asset.loadTracks(withMediaType: .audio), !t.isEmpty, let r = try? AVAssetReader(asset: asset) else { silent = true; return }
        let o = AVAssetReaderAudioMixOutput(audioTracks: t, audioSettings: Self.settings)
        guard r.canAdd(o) else { silent = true; return }
        r.add(o); if r.startReading() { reader = r; output = o } else { silent = true }
    }
}

/// The date drawn on each day, in the style of the look that's switched on.
enum DateLabel {
    static func image(_ d: Day, _ look: Look, _ size: CGSize) -> CIImage? {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let u = UIGraphicsImageRenderer(size: size, format: f).image { draw(d, look, size, $0.cgContext) }
        return u.cgImage.map { CIImage(cgImage: $0) }
    }
    static func draw(_ d: Day, _ look: Look, _ size: CGSize, _ c: CGContext) {
        let k = min(size.width, size.height) / 1080, edge = 64 * k
        func text(_ s: String, _ f: UIFont, _ colour: UIColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: colour]) }
        /// A dark patch behind the words, so they can be read over snow or a white sky.
        func patch(_ r: CGRect, _ corner: CGFloat, _ colour: UIColor) { colour.setFill(); UIBezierPath(roundedRect: r, cornerRadius: corner).fill() }
        switch look {
        case .wall:
            let t = text(d.noon.formatted(.dateTime.day().month(.wide)), .systemFont(ofSize: 48 * k, weight: .semibold), .white), s = t.size(), h = s.height + 26 * k
            let r = CGRect(x: edge, y: size.height - edge - h, width: s.width + 60 * k, height: h)
            patch(r, h / 2, UIColor.black.withAlphaComponent(0.86)); t.draw(at: CGPoint(x: r.minX + 30 * k, y: r.midY - s.height / 2))
        case .strip:
            let t = text(d.noon.formatted(.dateTime.weekday(.wide)), .systemFont(ofSize: 36 * k, weight: .medium), UIColor(look.accent)), n = text(d.noon.formatted(.dateTime.day().month(.wide)), .systemFont(ofSize: 64 * k, weight: .bold, width: .condensed), .white)
            let a = t.size(), b = n.size(), r = CGRect(x: edge, y: size.height - edge - a.height - b.height - 32 * k, width: max(a.width, b.width) + 52 * k, height: a.height + b.height + 32 * k)
            patch(r, 22 * k, UIColor(look.bg).withAlphaComponent(0.93)); t.draw(at: CGPoint(x: r.minX + 26 * k, y: r.minY + 16 * k)); n.draw(at: CGPoint(x: r.minX + 26 * k, y: r.minY + 14 * k + a.height))
        case .tear:
            let page = CGRect(x: edge, y: size.height - edge - 190 * k, width: 170 * k, height: 190 * k)
            c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 2 * k), blur: 14 * k, color: UIColor.black.withAlphaComponent(0.45).cgColor); UIColor.white.setFill(); let shape = UIBezierPath(roundedRect: page, cornerRadius: 16 * k); shape.fill(); c.restoreGState()
            c.saveGState(); shape.addClip(); UIColor(look.accent).setFill(); c.fill(CGRect(x: page.minX, y: page.minY, width: page.width, height: 52 * k)); c.restoreGState()
            let m = text(d.noon.formatted(.dateTime.month(.abbreviated)), .systemFont(ofSize: 32 * k, weight: .semibold), .white), n = text("\(d.day)", .systemFont(ofSize: 118 * k, weight: .semibold, width: .compressed), UIColor(look.ink(d)))
            m.draw(at: CGPoint(x: page.midX - m.size().width / 2, y: page.minY + 26 * k - m.size().height / 2)); n.draw(at: CGPoint(x: page.midX - n.size().width / 2, y: page.minY + 121 * k - n.size().height / 2))
        }
    }
}

extension UIImage {
    var upright: UIImage {
        if imageOrientation == .up { return self }
        let f = UIGraphicsImageRendererFormat(); f.scale = scale
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
