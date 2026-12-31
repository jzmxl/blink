import Foundation

/// Finds the nearest town to a spot on the map, from a list inside the app. Town names are GeoNames' (CC BY 4.0).
struct Places {
    private let data: Data, n: Int, codes: [String], lat: Int, lon: Int, off: Int, cc: Int, size: Int, names: Int

    init?(_ d: Data) {
        guard d.count > 12, d.prefix(4) == Data("PLC1".utf8) else { return nil }
        data = d; n = Int(Places.u32(d, 4)); let m = Int(Places.u32(d, 8))
        guard n > 0, d.count > 12 + m * 2 + n * 14 + 4 else { return nil }
        codes = (0..<m).map { String(decoding: d[(d.startIndex + 12 + $0 * 2)..<(d.startIndex + 14 + $0 * 2)], as: UTF8.self) }
        lat = 12 + m * 2; lon = lat + n * 4; off = lon + n * 4; cc = off + (n + 1) * 4; size = cc + n; names = size + n
    }
    private static func u32(_ d: Data, _ at: Int) -> UInt32 { d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian } }

    static func km(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let r = Double.pi / 180, u = sin((b.0 - a.0) * r / 2), v = sin((b.1 - a.1) * r / 2)
        return 12_742 * asin(min(1, (u * u + cos(a.0 * r) * cos(b.0 * r) * v * v).squareRoot()))
    }

    /// Nothing if the nearest place is too far away to be worth naming.
    func nearest(_ la: Double, _ lo: Double, within most: Double = 30) -> (name: String, country: String, km: Double)? {
        guard abs(la) <= 90, abs(lo) <= 180, !(la == 0 && lo == 0) else { return nil }
        return data.withUnsafeBytes { p in
            func i32(_ base: Int, _ i: Int) -> Double { Double(p.loadUnaligned(fromByteOffset: base + i * 4, as: Int32.self).littleEndian) / 1e4 }
            func first(_ v: Double) -> Int { var a = 0, b = n; while a < b { let m = (a + b) / 2; if i32(lat, m) < v { a = m + 1 } else { b = m } }; return a }
            let reach = most / 110, wide = reach / max(0.05, cos(la * .pi / 180))
            var best = -1, top = Double.infinity, far = 0.0, i = first(la - reach)
            while i < n, i32(lat, i) <= la + reach {
                var dx = abs(i32(lon, i) - lo); if dx > 180 { dx = 360 - dx }
                if dx <= wide {
                    let d = Places.km((la, lo), (i32(lat, i), i32(lon, i)))
                    // Bigger places cover more ground, so somewhere in the middle of a city is named after the city and not a district.
                    let v = d - 0.009 * pow(10, Double(p[size + i]) / 30).squareRoot()
                    if d <= most, v < top { top = v; best = i; far = d }
                }
                i += 1
            }
            guard best >= 0 else { return nil }
            let a = Int(p.loadUnaligned(fromByteOffset: off + best * 4, as: UInt32.self).littleEndian), b = Int(p.loadUnaligned(fromByteOffset: off + best * 4 + 4, as: UInt32.self).littleEndian)
            guard names + b <= p.count else { return nil }
            return (String(decoding: UnsafeRawBufferPointer(rebasing: p[(names + a)..<(names + b)]), as: UTF8.self), codes[Int(p[cc + best])], far)
        }
    }
}
