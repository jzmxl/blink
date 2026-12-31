import AVFoundation
import CoreImage
import CoreLocation
import Photos
import UIKit

/// Reads the camera roll. Every request below tells Photos to use only what is already on this iPhone.
enum Library {
    enum Missing: Error { case inCloud, gone }

    /// Every photo and video by day, from dates alone. Quick, because no picture is opened. Hidden photos are never included.
    static func items() -> [Day: [Item]] {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary]
        options.includeHiddenAssets = false
        let all = PHAsset.fetchAssets(with: options), calendar = Calendar.current
        var out: [Day: [Item]] = [:]
        all.enumerateObjects { a, _, _ in
            guard let date = a.creationDate, a.mediaType == .image || a.mediaType == .video else { return }
            let kind: Kind = a.mediaType == .video ? .video : a.mediaSubtypes.contains(.photoLive) ? .live : .photo
            out[Day(date, calendar), default: []].append(Item(id: a.localIdentifier, kind: kind, date: date, seconds: a.duration, favourite: a.isFavorite, screenshot: a.mediaSubtypes.contains(.photoScreenshot), lat: a.location?.coordinate.latitude, lon: a.location?.coordinate.longitude))
        }
        return out.mapValues { $0.sorted { $0.date < $1.date } }
    }

    /// Where a clip is, if it came with a project instead of being in the camera roll.
    static func own(_ id: String) -> URL? { id.hasPrefix(Parcel.own) ? Store.clips.appendingPathComponent(URL(fileURLWithPath: String(id.dropFirst(Parcel.own.count))).lastPathComponent) : nil }
    private static let opening = DispatchQueue(label: "blink.own", qos: .userInitiated)
    static func asset(_ id: String) -> PHAsset? { PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject }
    /// How big a clip is, the right way up. For clips that came with a project, the picture on screen has the right proportions.
    static func shape(_ p: Pick) -> CGSize {
        if own(p.id) != nil { return Pictures.shared.ready(p, p.kind == .photo ? 1100 : 700)?.size ?? .zero }
        return asset(p.id).map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) } ?? .zero
    }
    static func filename(_ a: PHAsset) -> String { PHAssetResource.assetResources(for: a).first?.originalFilename ?? "" }

    /// A photo, or the picture Photos shows for a video.
    static func still(_ id: String, side: CGFloat, fill: Bool = false) async -> UIImage? {
        if let u = own(id) {
            // Swift's background workers must never be made to wait. There are only a few, and saving needs them too.
            if u.pathExtension == "jpg" { return await within(20, on: opening) { UIImage(contentsOfFile: u.path)?.shrunk(to: side) } ?? nil }
            return await frame(AVURLAsset(url: u), at: 0.2, side: side)
        }
        guard let a = asset(id) else { return nil }
        if let i = await request(a, side, fill, .highQualityFormat) { return i }
        // The full picture may be in iCloud. The smaller copy kept on the phone will do if it's big enough.
        guard let i = await request(a, side, fill, .fastFormat) else { return nil }
        return max(i.size.width * i.scale, i.size.height * i.scale) >= min(700, side * 0.6) ? i : nil
    }
    private static func request(_ a: PHAsset, _ side: CGFloat, _ fill: Bool, _ how: PHImageRequestOptionsDeliveryMode) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = false
        o.deliveryMode = how
        o.resizeMode = .fast
        return await withCheckedContinuation { c in
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: side, height: side), contentMode: fill ? .aspectFill : .aspectFit, options: o) { i, _ in c.resume(returning: i) }
        }
    }

    /// The video for a clip, or the moving part of a Live Photo.
    static func film(_ id: String, _ kind: Kind) async throws -> AVAsset {
        if let u = own(id) { guard FileManager.default.fileExists(atPath: u.path) else { throw Missing.gone }; return AVURLAsset(url: u) }
        guard let a = asset(id) else { throw Missing.gone }
        return kind == .live ? try await moving(a) : try await video(a)
    }
    private static func video(_ a: PHAsset) async throws -> AVAsset {
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = false
        o.deliveryMode = .highQualityFormat
        o.version = .current
        return try await withCheckedThrowingContinuation { c in
            PHImageManager.default().requestAVAsset(forVideo: a, options: o) { film, _, info in
                if let film { c.resume(returning: film) } else { c.resume(throwing: info?[PHImageResultIsInCloudKey] as? Bool == true ? Missing.inCloud : Missing.gone) }
            }
        }
    }
    /// iOS only hands over the moving part as a file, so it goes in a scratch folder that's emptied each time the app opens.
    private static func moving(_ a: PHAsset) async throws -> AVAsset {
        let parts = PHAssetResource.assetResources(for: a)
        guard let r = parts.first(where: { $0.type == .fullSizePairedVideo }) ?? parts.first(where: { $0.type == .pairedVideo }) else { throw Missing.gone }
        let u = scratch(a.localIdentifier)
        if !FileManager.default.fileExists(atPath: u.path) {
            let half = Store.scratch.appendingPathComponent(UUID().uuidString + ".mov"), o = PHAssetResourceRequestOptions()
            o.isNetworkAccessAllowed = false
            do { try await PHAssetResourceManager.default().writeData(for: r, toFile: half, options: o) } catch { try? FileManager.default.removeItem(at: half); throw Missing.inCloud }
            if (try? FileManager.default.moveItem(at: half, to: u)) == nil { try? FileManager.default.removeItem(at: half) }
        }
        return AVURLAsset(url: u)
    }
    private static func scratch(_ id: String) -> URL { Store.scratch.appendingPathComponent(id.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined() + ".mov") }
    static func forget(_ id: String) { try? FileManager.default.removeItem(at: scratch(id)) }

    /// One frame of a clip, the right way up.
    static func frame(_ film: AVAsset, at t: Double, side: CGFloat, exact: Bool = false) async -> UIImage? {
        let g = AVAssetImageGenerator(asset: film)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: side, height: side)
        let slack = CMTime(seconds: exact ? 0.04 : 0.25, preferredTimescale: 600)
        g.requestedTimeToleranceBefore = slack; g.requestedTimeToleranceAfter = slack
        return (try? await g.image(at: CMTime(seconds: t, preferredTimescale: 600))).map { UIImage(cgImage: $0.image) }
    }
}

/// Where the app keeps its own things. All of it is left out of iPhone and iCloud backups.
enum Store {
    static let home = folder(URL.applicationSupportDirectory.appendingPathComponent("Blink"))
    static let films = folder(home.appendingPathComponent("Films"))
    static let music = folder(home.appendingPathComponent("Music"))
    /// Clips that came with projects from other people.
    static let clips = folder(home.appendingPathComponent("Clips"))
    static let scratch = folder(URL.temporaryDirectory.appendingPathComponent("Scratch"))

    private static func folder(_ u: URL) -> URL {
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return local(u)
    }
    @discardableResult static func local(_ u: URL) -> URL {
        var x = u, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? x.setResourceValues(v)
        return u
    }
    static func emptyScratch() { for u in (try? FileManager.default.contentsOfDirectory(at: scratch, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: u) } }
}

/// Pictures already made, so moving through the days is smooth.
actor Pictures {
    static let shared = Pictures()
    nonisolated(unsafe) private let kept = NSCache<NSString, UIImage>()
    init() { kept.totalCostLimit = 120_000_000 }
    private func keep(_ i: UIImage, _ k: String) { kept.setObject(i, forKey: k as NSString, cost: Int(i.size.width * i.scale * i.size.height * i.scale * 4)) }

    /// A picture that's ready this instant, so a page that has only just appeared isn't blank.
    nonisolated func ready(_ p: Pick, _ side: CGFloat) -> UIImage? {
        (p.kind == .photo ? nil : kept.object(forKey: "\(p.id)|\(Int(side))|\(Int(p.start * 10))" as NSString)) ?? kept.object(forKey: "\(p.id)|\(Int(side))" as NSString) ?? kept.object(forKey: "\(p.id)|\(Int(min(side, 500)))" as NSString)
    }
    func still(_ id: String, _ side: CGFloat) async -> UIImage? {
        let k = "\(id)|\(Int(side))"
        if let i = kept.object(forKey: k as NSString) { return i }
        guard let i = await Library.still(id, side: side, fill: true) else { return nil }
        keep(i, k); return i
    }
    /// The first frame of the chosen second.
    func opening(_ p: Pick, _ side: CGFloat) async -> UIImage? {
        if p.kind == .photo { return await still(p.id, side) }
        let k = "\(p.id)|\(Int(side))|\(Int(p.start * 10))"
        if let i = kept.object(forKey: k as NSString) { return i }
        guard let film = try? await Library.film(p.id, p.kind), !Task.isCancelled, let i = await Library.frame(film, at: p.start + 0.05, side: side) else { return nil }
        keep(i, k); return i
    }
}

/// Makes pictures lighter or darker, the way opening up a camera does.
enum Exposure {
    /// How far the brightness slider reaches, in camera stops.
    static let reach = 1.6
    private static let context = CIContext(options: [.cacheIntermediates: false])
    static func apply(_ i: CIImage, _ light: Double) -> CIImage { abs(light) < 0.01 ? i : i.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: light * reach]) }
    static func picture(_ i: UIImage, _ light: Double) async -> UIImage {
        guard abs(light) >= 0.01, let c = i.upright.cgImage else { return i }
        return await Task.detached(priority: .userInitiated) {
            let x = CIImage(cgImage: c); return context.createCGImage(apply(x, light), from: x.extent).map { UIImage(cgImage: $0) } ?? i
        }.value
    }
    /// A value that can change while a clip is playing.
    final class Dial: @unchecked Sendable { private let lock = NSLock(); private var x = 0.0; var light: Double { get { lock.withLock { x } } set { lock.withLock { x = newValue } } } }
    /// Playing a clip through this shows it at whatever the dial says at that moment.
    static func composition(_ film: AVAsset, _ dial: Dial) async -> AVVideoComposition? {
        try? await AVVideoComposition.videoComposition(with: film, applyingCIFiltersWithHandler: { r in r.finish(with: apply(r.sourceImage, dial.light).cropped(to: r.sourceImage.extent), context: nil) })
    }
}

extension UIImage {
    func shrunk(to side: CGFloat) -> UIImage {
        let big = max(size.width, size.height) * scale; guard big > side else { return self }
        let k = side / big, to = CGSize(width: (size.width * scale * k).rounded(), height: (size.height * scale * k).rounded()), f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: to, format: f).image { _ in draw(in: CGRect(origin: .zero, size: to)) }
    }
}

/// Names the town a clip was filmed in, from a list inside the app.
enum Atlas {
    private static let places: Places? = Bundle.main.url(forResource: "places", withExtension: "bin").flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }.flatMap(Places.init)
    static func name(_ i: Item) -> String? { i.lat.flatMap { la in i.lon.flatMap { name(la, $0) } } }
    static func name(_ la: Double, _ lo: Double) -> String? {
        guard let p = places?.nearest(la, lo) else { return nil }
        if p.country == Locale.current.region?.identifier { return p.name }
        return p.name + (Locale.current.localizedString(forRegionCode: p.country).map { ", " + $0 } ?? "")
    }
}
