import AVFoundation
import CoreImage
import SwiftUI

/// Joins the chosen clips into one film. Reads a clip, draws it, writes it, then moves on, so a year needs no more memory than a day.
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
    static let frames = Int(Timing.rate), rate = 44_100

    private let options: FilmOptions, look: Look, size: CGSize, drawing = CIContext(options: [.cacheIntermediates: false]), colour = CGColorSpace(name: CGColorSpace.itur_709)!
    init(_ o: FilmOptions, _ look: Look) { options = o; self.look = look; size = o.size }

    /// Returns the days that had to be left out.
    func make(_ segments: [Segment], to url: URL, progress: @escaping (Double, Day) -> Void) async throws -> [Day] {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let colours = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        // 4K takes four times the room, so it uses the newer format that packs smaller.
        let how: [String: Any] = options.uhd
            ? [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 36_000_000]]
            : [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel] as [String: Any]]
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: how.merging([AVVideoWidthKey: size.width, AVVideoHeightKey: size.height, AVVideoColorPropertiesKey: colours]) { a, _ in a })
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
        picture.expectsMediaDataInRealTime = false; sound.expectsMediaDataInRealTime = false
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
        guard writer.canAdd(picture), writer.canAdd(sound) else { throw Trouble.writing(writer.error) }
        writer.add(picture); writer.add(sound)
        guard writer.startWriting() else { throw Trouble.writing(writer.error) }
        writer.startSession(atSourceTime: .zero)

        var pace = Pace(speed: options.speed)
        if options.beat, let u = options.tune { let t = await Tune.shared.pulse(u); pace = Pace(speed: options.speed, beats: t.beats, music: t.length) }
        // Picture and sound are fed separately. The writer sometimes wants more of one before it will take any more of the other,
        // so feeding them in turn can leave it and us waiting for each other for ever.
        let shelf = Shelf(segments.map(\.cut.span), pace) { [self] n, frames in await open(segments[n].cut, Double(frames) / Timing.rate * options.speed) }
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
            guard let (source, frames) = await shelf.take(n) else { left.append(s.day); continue }
            let label = Words.image(s, options, look, size)
            for k in 0..<frames {
                let seen = await source.frame((Double(k) + 0.5) / Timing.rate * options.speed, Double(k) / Double(frames))
                try await wait(input, writer, "picture")
                try autoreleasepool {
                    guard let pool = pixels.pixelBufferPool else { throw Trouble.writing(writer.error) }
                    var made: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let b = made else { throw Trouble.writing(writer.error) }
                    drawing.render(finish(seen, s.cut, label), to: b, bounds: CGRect(origin: .zero, size: size), colorSpace: colour)
                    if !pixels.append(b, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(Self.frames))) { throw Trouble.writing(writer.error) }
                }
                frame += 1
            }
            source.close(); await shelf.done(n); Trial.note("film \(s.id), \(frames) frames")
        }
        input.markAsFinished(); return left
    }

    private func sounds(_ segments: [Segment], _ shelf: Shelf, _ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        let format = try Self.soundFormat(), music = options.tune.map(Music.init), each = Self.rate / Self.frames, part = 3 * each
        var at = 0
        for (n, s) in segments.enumerated() {
            try Task.checkCancellation()
            guard let (source, frames) = await shelf.take(n) else { continue }
            let much = frames * each
            // A faster film shows more in less time. The sound stays at its own speed, so nobody squeaks.
            var heard = options.sound && s.cut.volume > 0 ? await source.sound(much) : [Float](repeating: 0, count: much * 2)
            if s.cut.volume != 1 { let v = Float(s.cut.volume); for i in heard.indices { heard[i] *= v } }
            if let music {
                let tune = await music.next(much), last = n == segments.count - 1
                for i in heard.indices { let fade = last ? 1 - Float(i) / Float(heard.count) : 1; heard[i] = max(-1, min(1, heard[i] * 0.55 + tune[i] * 0.75 * fade)) }
            }
            for from in stride(from: 0, to: much, by: part) {
                let to = min(much, from + part)
                try await wait(input, writer, "sound")
                if !input.append(try Self.soundBuffer(Array(heard[(from * 2)..<(to * 2)]), at: at, format)) { throw Trouble.writing(writer.error) }
                at += to - from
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

    /// Opens each clip once, for both the picture and the sound, and lets go of it when both have finished. Also decides how long each one gets.
    private actor Shelf {
        private var open: [Int: Task<Source?, Never>] = [:], lengths: [Int: Int] = [:], finished: [Int: Int] = [:], pace: Pace
        private let spans: [Double], make: @Sendable (Int, Int) async -> Source?
        init(_ spans: [Double], _ pace: Pace, _ make: @escaping @Sendable (Int, Int) async -> Source?) { self.spans = spans; self.pace = pace; self.make = make }
        /// Nobody asks for a clip before they've had an answer about the one before it, so the pace is always up to date here.
        func take(_ n: Int) async -> (Source, Int)? {
            if open[n] == nil {
                var after = pace; let frames = after.next(spans[n]), then = after; lengths[n] = frames
                open[n] = Task { let s = await make(n, frames); if s != nil { pace = then }; return s }
            }
            guard let t = open[n], let frames = lengths[n], let s = await t.value else { return nil }
            return (s, frames)
        }
        func done(_ n: Int) { finished[n, default: 0] += 1; if finished[n] == 2 { open[n] = nil; finished[n] = nil } }
    }

    // MARK: Drawing

    /// What one frame of a clip looks like in the film.
    private func finish(_ picture: CIImage, _ cut: Cut, _ label: CIImage?) -> CIImage {
        let image = Self.tint(lay(Exposure.apply(picture, cut.light), cut), options.filter).cropped(to: CGRect(origin: .zero, size: size))
        return label.map { $0.composited(over: image) } ?? image
    }
    /// A frame from the middle of a clip, to show what a film will look like before it's made.
    func sample(_ s: Segment, width: CGFloat) async -> UIImage? {
        guard let i = await Pictures.shared.opening(s.cut.pick, 1100)?.upright.cgImage else { return nil }
        let whole = finish(CIImage(cgImage: i), s.cut, Words.image(s, options, look, size)), k = width / size.width
        return drawing.createCGImage(whole.transformed(by: CGAffineTransform(scaleX: k, y: k)), from: CGRect(x: 0, y: 0, width: width, height: (size.height * k).rounded()), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!).map { UIImage(cgImage: $0) }
    }

    static func tint(_ i: CIImage, _ f: FilmFilter) -> CIImage {
        func gains(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage { i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)]) }
        func controls(_ x: CIImage, _ saturation: Double, _ contrast: Double, _ brightness: Double = 0) -> CIImage { x.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: saturation, kCIInputContrastKey: contrast, kCIInputBrightnessKey: brightness]) }
        switch f {
        case .none: return i
        case .warm: return controls(gains(1.16, 1.0, 0.78), 1.06, 1.02)
        case .cool: return controls(gains(0.86, 0.98, 1.16), 0.95, 1.03)
        case .vivid: return controls(i, 1.35, 1.09)
        case .faded: return controls(gains(1.05, 1.0, 0.93), 0.66, 0.84, 0.035)
        case .mono: return controls(i, 0, 1.14)
        }
    }

    /// Fits a picture to the film: either filling it, or whole with something plain or soft behind.
    private func lay(_ picture: CIImage, _ cut: Cut) -> CIImage {
        let box = CGRect(origin: .zero, size: size)
        func origin(_ i: CIImage) -> CIImage { i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)) }
        let own = picture.extent.size; guard own.width > 0, own.height > 0 else { return CIImage(color: .black).cropped(to: box) }
        // Core Image counts up from the bottom, so a clockwise turn is the other way round here. Exact numbers keep the edges on whole pixels.
        let turns = [CGAffineTransform.identity, CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0), CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0), CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)]
        let i = origin(picture.transformed(by: turns[((cut.turn % 4) + 4) % 4].concatenating(CGAffineTransform(scaleX: cut.flip ? -1 : 1, y: 1)))), e = i.extent
        // The outermost pixels can be half empty, which shows as a thin grey line, so stretch the ones just inside instead.
        let edgeless = i.cropped(to: e.insetBy(dx: 1, dy: 1).integral).clampedToExtent()
        func put(_ r: (x: Double, y: Double, w: Double, h: Double)) -> CIImage {
            // Film counts down from the top, Core Image up from the bottom.
            let k = r.w / e.width, to = CGRect(x: r.x, y: size.height - r.y - r.h, width: r.w, height: r.h)
            return edgeless.transformed(by: CGAffineTransform(scaleX: k, y: k).concatenating(CGAffineTransform(translationX: to.minX, y: to.minY))).cropped(to: to.integral.intersection(box))
        }
        let whole = Rules.framed(own.width, own.height, into: size.width, size.height, cut, fill: false)
        if options.fill || (whole.w > size.width * 0.98 && whole.h > size.height * 0.98) { return put(Rules.framed(own.width, own.height, into: size.width, size.height, cut)) }
        let behind: CIImage
        switch options.backdrop {
        case .black: behind = CIImage(color: .black).cropped(to: box)
        case .white: behind = CIImage(color: .white).cropped(to: box)
        case .blur:
            var plain = cut; plain.zoom = 1
            behind = put(Rules.framed(own.width, own.height, into: size.width, size.height, plain)).clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 46 * min(size.width, size.height) / 1080])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.7]).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.9]).cropped(to: box)
        }
        return put(whole).composited(over: behind)
    }

    /// `need` is how many seconds of the clip will be shown.
    private func open(_ c: Cut, _ need: Double) async -> Source? {
        if c.pick.kind == .photo {
            guard let i = await Library.still(c.pick.id, side: options.uhd ? 4_000 : 2_200)?.upright.cgImage else { return nil }
            return Photo(CIImage(cgImage: i), Rules.drift(need))
        }
        guard let film = try? await Library.film(c.pick.id, c.pick.kind) else { return nil }
        return try? await Clip(film, c.pick.start, need)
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

/// Where one clip's pictures and sound come from. Asks for the picture at so many seconds in, and how far through its turn that is, from 0 to 1.
private protocol Source: Sendable { func frame(_ t: Double, _ share: Double) async -> CIImage; func sound(_ much: Int) async -> [Float]; func close() }

private final class Photo: Source, @unchecked Sendable {
    private let picture: CIImage, drift: Double
    init(_ c: CIImage, _ d: Double) { picture = c; drift = d }
    /// A slow zoom, so a photo doesn't sit still among moving clips.
    func frame(_ t: Double, _ share: Double) async -> CIImage {
        let e = picture.extent, z = 1 + CGFloat(drift * share), w = e.width / z, h = e.height / z
        return picture.cropped(to: CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h))
    }
    func sound(_ much: Int) async -> [Float] { [Float](repeating: 0, count: much * 2) }
    func close() {}
}

private final class Clip: Source, @unchecked Sendable {
    private let film: AVAsset, start: Double, queue = DispatchQueue(label: "blink.clip", qos: .userInitiated)
    private var reader: Frames?, slow: AVAssetImageGenerator?, shown = CIImage.black, waiting: (at: Double, image: CIImage)?
    /// Set once HDR clips have got stuck on this iPhone, so the rest go straight to the other way.
    nonisolated(unsafe) private static var hdrSticks = false

    init(_ film: AVAsset, _ from: Double, _ need: Double) async throws {
        // Cutting on the beat can ask for a little more than was chosen. Starting sooner is better than running out.
        let whole = ((try? await film.load(.duration)) ?? .zero).seconds, start = max(0, min(from, whole - need))
        self.film = film; self.start = start
        let tracks = try await film.loadTracks(withMediaType: .video); guard let track = tracks.first else { throw Library.Missing.gone }
        let hdr = ((try? await track.load(.mediaCharacteristics)) ?? []).contains(.containsHDRVideo)
        if !(hdr && Self.hdrSticks) { do {
            let r = try await Frames(film, tracks, start, need)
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
    func frame(_ t: Double, _ share: Double) async -> CIImage {
        if let slow {
            if share > 0, let i = try? await slow.image(at: CMTime(seconds: start + t, preferredTimescale: 600)).image { shown = CIImage(cgImage: i) }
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

    func sound(_ much: Int) async -> [Float] {
        let quiet = [Float](repeating: 0, count: much * 2), film = film, start = start
        guard let tracks = try? await film.loadTracks(withMediaType: .audio), !tracks.isEmpty else { return quiet }
        return await within(10, on: DispatchQueue(label: "blink.sound", qos: .userInitiated)) {
            var out = quiet
            guard let r = try? AVAssetReader(asset: film) else { return out }
            let o = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: Music.settings)
            r.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 44_100), duration: CMTime(value: CMTimeValue(much), timescale: 44_100))
            guard r.canAdd(o) else { return out }
            r.add(o); guard r.startReading() else { return out }
            while let b = o.copyNextSampleBuffer() {
                let from = Int(((CMSampleBufferGetPresentationTimeStamp(b).seconds - start) * Double(FilmMaker.rate)).rounded()) * 2
                for (i, v) in Music.samples(b).enumerated() where from + i >= 0 && from + i < out.count { out[from + i] = v }
            }
            // Soften each join, so there's no click between days.
            let edge = min(700, much / 2); for i in 0..<edge { let g = Float(i) / Float(edge); for c in 0..<2 { out[i * 2 + c] *= g; out[out.count - 1 - i * 2 - c] *= g } }
            return out
        } ?? quiet
    }

    /// Reads part of a video, one frame after another.
    private final class Frames: @unchecked Sendable {
        private let reader: AVAssetReader, output: AVAssetReaderOutput, start: Double
        private var turn: CGAffineTransform?, ended = false
        init(_ film: AVAsset, _ tracks: [AVAssetTrack], _ start: Double, _ need: Double) async throws {
            self.start = start; reader = try AVAssetReader(asset: film)
            let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            // Asking for anything past the end makes iOS refuse the whole clip.
            let ends = min(try await film.load(.duration).seconds, try await tracks[0].load(.timeRange).end.seconds), much = max(0.03, min(need + 0.1, ends - start - 0.002))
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

/// Finds the beat in the person's own music, and remembers it.
actor Tune {
    static let shared = Tune()
    private var known: [URL: (beats: [Double], length: Double)] = [:]
    /// Different music may turn up under the same name.
    func forget(_ u: URL) { known[u] = nil }
    func pulse(_ u: URL) async -> (beats: [Double], length: Double) {
        if let k = known[u] { return k }
        let rate = 22_050.0, asset = AVURLAsset(url: u); var x: [Float] = []
        if let t = try? await asset.loadTracks(withMediaType: .audio), !t.isEmpty, let r = try? AVAssetReader(asset: asset) {
            let o = AVAssetReaderAudioMixOutput(audioTracks: t, audioSettings: Music.settings.merging([AVSampleRateKey: rate, AVNumberOfChannelsKey: 1]) { _, b in b })
            if r.canAdd(o) { r.add(o); if r.startReading() { while x.count < Int(rate) * 1_200, let b = o.copyNextSampleBuffer() { x += Music.samples(b) } } }
        }
        let out = (beats: Beat.find(x, rate: rate), length: Double(x.count) / rate)
        known[u] = out; Trial.note("beats \(out.beats.count) in \(out.length) sec"); return out
    }
}

/// The date, caption and place drawn on each clip, in the style of the look that's switched on.
enum Words {
    private struct Block { var size: CGSize, draw: (CGPoint) -> Void }

    static func image(_ s: Segment, _ o: FilmOptions, _ look: Look, _ size: CGSize) -> CIImage? {
        guard o.date || (o.captions && !s.cut.caption.isEmpty) || (o.places && s.place != nil) else { return nil }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let u = UIGraphicsImageRenderer(size: size, format: f).image { draw(s, o, look, size, $0.cgContext) }
        return u.cgImage.map { CIImage(cgImage: $0) }
    }
    private static func draw(_ s: Segment, _ o: FilmOptions, _ look: Look, _ size: CGSize, _ c: CGContext) {
        let k = min(size.width, size.height) / 1080, edge = 64 * k, gap = 14 * k
        let dated = o.date ? date(s.day, look, k, c) : nil
        let room = size.width - edge * 2 - (look == .tear ? (dated.map { $0.size.width + gap } ?? 0) : 0)
        let said = words(o.captions ? s.cut.caption : "", o.places ? s.place : nil, look, k, room)
        // The date stays nearest the corner. On the calendar look the words sit beside the page instead.
        if look == .tear {
            let row = (o.corner.left ? [dated, said] : [said, dated]).compactMap { $0 }, wide = row.reduce(0) { $0 + $1.size.width } + gap * CGFloat(row.count - 1)
            var x = o.corner.left ? edge : size.width - edge - wide
            for b in row { b.draw(CGPoint(x: x, y: o.corner.top ? edge : size.height - edge - b.size.height)); x += b.size.width + gap }
        } else {
            let column = (o.corner.top ? [dated, said] : [said, dated]).compactMap { $0 }, tall = column.reduce(0) { $0 + $1.size.height } + gap * CGFloat(column.count - 1)
            var y = o.corner.top ? edge : size.height - edge - tall
            for b in column { b.draw(CGPoint(x: o.corner.left ? edge : size.width - edge - b.size.width, y: y)); y += b.size.height + gap }
        }
    }
    private static func text(_ s: String, _ f: UIFont, _ colour: UIColor) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: colour, .paragraphStyle: p])
    }
    /// A solid patch behind the words, so they can be read over snow or a white sky.
    private static func patch(_ r: CGRect, _ corner: CGFloat, _ colour: UIColor) { colour.setFill(); UIBezierPath(roundedRect: r, cornerRadius: corner).fill() }

    private static func words(_ caption: String, _ place: String?, _ look: Look, _ k: CGFloat, _ room: CGFloat) -> Block? {
        guard !caption.isEmpty || place != nil else { return nil }
        let ink: UIColor = look == .tear ? UIColor(look.text) : .white, soft: UIColor = look == .tear ? UIColor(look.soft) : look == .strip ? UIColor(look.accent) : UIColor(white: 0.86, alpha: 1)
        let back: UIColor = look == .tear ? .white : look == .strip ? UIColor(look.bg).withAlphaComponent(0.93) : UIColor.black.withAlphaComponent(0.86)
        let pad = CGSize(width: 28 * k, height: 18 * k), lines = NSStringDrawingOptions([.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let main = caption.isEmpty ? nil : text(caption, .systemFont(ofSize: 46 * k, weight: .semibold), ink)
        let minor = place.map { text($0, .systemFont(ofSize: main == nil ? 42 * k : 34 * k, weight: .medium), main == nil ? ink : soft) }
        func fit(_ t: NSAttributedString?, _ most: CGFloat) -> CGSize { t.map { let r = $0.boundingRect(with: CGSize(width: room - pad.width * 2, height: most), options: lines, context: nil); return CGSize(width: ceil(r.width), height: ceil(r.height)) } ?? .zero }
        let a = fit(main, 180 * k), b = fit(minor, 100 * k)
        let size = CGSize(width: max(a.width, b.width) + pad.width * 2, height: a.height + b.height + pad.height * 2)
        return Block(size: size) { at in
            patch(CGRect(origin: at, size: size), 24 * k, back)
            main?.draw(with: CGRect(x: at.x + pad.width, y: at.y + pad.height, width: size.width - pad.width * 2, height: a.height), options: lines, context: nil)
            minor?.draw(with: CGRect(x: at.x + pad.width, y: at.y + pad.height + a.height, width: size.width - pad.width * 2, height: b.height), options: lines, context: nil)
        }
    }

    private static func date(_ d: Day, _ look: Look, _ k: CGFloat, _ c: CGContext) -> Block {
        switch look {
        case .wall:
            let t = text(d.noon.formatted(.dateTime.day().month(.wide)), .systemFont(ofSize: 48 * k, weight: .semibold), .white), s = t.size(), size = CGSize(width: s.width + 60 * k, height: s.height + 26 * k)
            return Block(size: size) { at in patch(CGRect(origin: at, size: size), size.height / 2, UIColor.black.withAlphaComponent(0.86)); t.draw(at: CGPoint(x: at.x + 30 * k, y: at.y + 13 * k)) }
        case .strip:
            let t = text(d.noon.formatted(.dateTime.weekday(.wide)), .systemFont(ofSize: 36 * k, weight: .medium), UIColor(look.accent)), n = text(d.noon.formatted(.dateTime.day().month(.wide)), .systemFont(ofSize: 64 * k, weight: .bold, width: .condensed), .white)
            let a = t.size(), b = n.size(), size = CGSize(width: max(a.width, b.width) + 52 * k, height: a.height + b.height + 32 * k)
            return Block(size: size) { at in patch(CGRect(origin: at, size: size), 22 * k, UIColor(look.bg).withAlphaComponent(0.93)); t.draw(at: CGPoint(x: at.x + 26 * k, y: at.y + 16 * k)); n.draw(at: CGPoint(x: at.x + 26 * k, y: at.y + 14 * k + a.height)) }
        case .tear:
            let size = CGSize(width: 170 * k, height: 190 * k)
            let m = text(d.noon.formatted(.dateTime.month(.abbreviated)), .systemFont(ofSize: 32 * k, weight: .semibold), .white), n = text("\(d.day)", .systemFont(ofSize: 118 * k, weight: .semibold, width: .compressed), UIColor(look.ink(d)))
            return Block(size: size) { at in
                let page = CGRect(origin: at, size: size), shape = UIBezierPath(roundedRect: page, cornerRadius: 16 * k)
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 2 * k), blur: 14 * k, color: UIColor.black.withAlphaComponent(0.45).cgColor); UIColor.white.setFill(); shape.fill(); c.restoreGState()
                c.saveGState(); shape.addClip(); UIColor(look.accent).setFill(); c.fill(CGRect(x: page.minX, y: page.minY, width: page.width, height: 52 * k)); c.restoreGState()
                m.draw(at: CGPoint(x: page.midX - m.size().width / 2, y: page.minY + 26 * k - m.size().height / 2)); n.draw(at: CGPoint(x: page.midX - n.size().width / 2, y: page.minY + 121 * k - n.size().height / 2))
            }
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
