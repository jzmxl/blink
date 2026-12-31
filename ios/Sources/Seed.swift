import AVFoundation
import CoreLocation
import ImageIO
import Photos

/// Fills a simulated iPhone with a pretend camera roll for the automatic checks. On a real iPhone this does nothing.
enum Seed {
    @MainActor static func run(_ app: AppModel) async {
        #if targetEnvironment(simulator)
        try? "\(app.access)".write(to: URL.documentsDirectory.appendingPathComponent("access.txt"), atomically: true, encoding: .utf8)
        guard let folder = Trial.value("seed").map({ URL(fileURLWithPath: $0) }), let plan = try? String(contentsOf: folder.appendingPathComponent("plan.txt"), encoding: .utf8) else { return }
        var log: [String] = []
        for line in plan.split(separator: "\n") {
            let p = line.split(separator: " ").map(String.init), when = ISO8601DateFormatter().date(from: p[0])!, file = folder.appendingPathComponent(p[1]), photo = p[1].hasSuffix("jpg")
            do {
                var pair: (URL, URL)?; if p.count > 2, p[2].hasSuffix("mov") { pair = try await live(file, folder.appendingPathComponent(p[2])) }
                let both = pair, at = p.last { $0.hasPrefix("@") }.map { $0.dropFirst().split(separator: ",").compactMap { Double($0) } }, spot = at.map { CLLocation(latitude: $0[0], longitude: $0[1]) }
                try await PHPhotoLibrary.shared().performChanges {
                    let r = PHAssetCreationRequest.forAsset(), o = PHAssetResourceCreationOptions(); r.creationDate = when; r.isFavorite = p.contains("favourite"); r.location = spot; o.originalFilename = p[1]
                    if let both { r.addResource(with: .photo, fileURL: both.0, options: nil); r.addResource(with: .pairedVideo, fileURL: both.1, options: nil) } else { r.addResource(with: photo ? .photo : .video, fileURL: file, options: o) }
                }
            } catch { log.append("\(line): \(error)") }
        }
        try? log.joined(separator: "\n").write(to: URL.documentsDirectory.appendingPathComponent("seeded.txt"), atomically: true, encoding: .utf8)
        #endif
    }
    #if targetEnvironment(simulator)
    /// Ties a photo and a video together the way a Live Photo does.
    private static func live(_ photo: URL, _ video: URL) async throws -> (URL, URL) {
        let id = UUID().uuidString, a = URL.temporaryDirectory.appendingPathComponent(id + ".jpg"), b = URL.temporaryDirectory.appendingPathComponent(id + ".mov")
        guard let s = CGImageSourceCreateWithURL(photo as CFURL, nil), let d = CGImageDestinationCreateWithURL(a as CFURL, "public.jpeg" as CFString, 1, nil) else { throw CocoaError(.fileReadUnknown) }
        CGImageDestinationAddImageFromSource(d, s, 0, [kCGImagePropertyMakerAppleDictionary: ["17": id]] as CFDictionary); CGImageDestinationFinalize(d)
        guard let e = AVAssetExportSession(asset: AVURLAsset(url: video), presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileReadUnknown) }
        let m = AVMutableMetadataItem(); m.keySpace = .quickTimeMetadata; m.key = "com.apple.quicktime.content.identifier" as NSString; m.value = id as NSString; m.dataType = "com.apple.metadata.datatype.UTF-8"; e.metadata = [m]
        try await e.export(to: b, as: .mov); return (a, b)
    }
    #endif
}
