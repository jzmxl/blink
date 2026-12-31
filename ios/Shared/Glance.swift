import Foundation

/// What the widget shows. The app writes it, and the widget reads it.
struct Glance: Codable, Equatable {
    /// One day's worth: the same date in an earlier year.
    struct Page: Codable, Equatable { var day: String, year: Int, ago: Int, words: String, picture: Data }
    var look: String, pages: [Page]

    /// Signing services often rename app groups, so ask the signature which one we were given. Without one there's no widget, and nothing else changes.
    static var folder: URL? {
        #if targetEnvironment(simulator)
        let u = URL(fileURLWithPath: "/tmp/blink-glance"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
        #else
        var ids = ["group.uk.co.jzmxl.blink"]
        if let p = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: p),
           let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
           let l = try? PropertyListSerialization.propertyList(from: d.subdata(in: a.lowerBound..<b.upperBound), format: nil) as? [String: Any],
           let e = l["Entitlements"] as? [String: Any], let g = e["com.apple.security.application-groups"] as? [String] { ids = g.filter { $0.contains("blink") } + g + ids }
        return ids.lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
        #endif
    }
    static func read() -> Glance? { folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("glance.json")) }.flatMap { try? JSONDecoder().decode(Glance.self, from: $0) } }
    func write() {
        guard var u = Glance.folder?.appendingPathComponent("glance.json"), let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: u, options: .atomic); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
    }
}
