import Foundation

/// Finds the pulse of a piece of music, so a film can cut in time with it.
enum Beat {
    /// The times of the beats, or nothing if there's no clear pulse. Takes one channel of sound.
    static func find(_ x: [Float], rate: Double) -> [Double] {
        let hop = max(1, Int(rate / 100)), n = x.count / hop, tick = Double(hop) / rate
        guard n > 400 else { return [] }
        // How loud the bass, the middle and the top are, a hundredth of a second at a time. A drum under loud chords only shows up in its own part.
        var parts = [[Double]](repeating: [Double](repeating: 0, count: n), count: 3)
        let low = 1 - exp(-2 * .pi * 150 / rate), high = 1 - exp(-2 * .pi * 2_500 / rate)
        x.withUnsafeBufferPointer { p in
            var a = 0.0, a2 = 0.0, b = 0.0
            for i in 0..<n { var e0 = 0.0, e1 = 0.0, e2 = 0.0
                for k in 0..<hop { let v = Double(p[i * hop + k]); a += low * (v - a); a2 += low * (a - a2); b += high * (v - b); e0 += a2 * a2; e1 += (b - a) * (b - a); e2 += (v - b) * (v - b) }
                parts[0][i] = e0; parts[1][i] = e1; parts[2][i] = e2 }
        }
        // How much louder each moment is than the one before.
        var rise = [Double](repeating: 0, count: n)
        for q in parts {
            var before = log1p(1_000 * (q[0] + q[1]) / Double(2 * hop))
            for i in 1..<(n - 1) { let now = log1p(1_000 * (q[i] + q[i + 1]) / Double(2 * hop)); rise[i] += max(0, now - before); before = now }
        }
        // Take away the local average, so a loud chorus doesn't drown out a quiet verse.
        var sum = 0.0; let half = 40; var flat = rise
        for i in 0..<min(n, half) { sum += rise[i] }
        for i in 0..<n { if i + half < n { sum += rise[i + half] }; if i - half - 1 >= 0 { sum -= rise[i - half - 1] }; flat[i] = max(0, rise[i] - sum / Double(min(n, i + half + 1) - max(0, i - half))) }
        let mean = flat.reduce(0, +) / Double(n), spread = (flat.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n)).squareRoot()
        // Anything smaller than this is the wobble of a compressed file, not a drum.
        guard spread > 0.03 else { return [] }
        for i in 0..<n { flat[i] = (flat[i] - mean) / spread }

        // The gap that repeats most strongly, leaning towards 120 beats a minute.
        var best = 0, top = -Double.infinity, all = flat.reduce(0) { $0 + $1 * $1 }; all = max(all, 1e-9)
        for lag in 33...100 {
            var s = 0.0; for i in lag..<n { s += flat[i] * flat[i - lag] }
            var s2 = 0.0; if 2 * lag < n { for i in (2 * lag)..<n { s2 += flat[i] * flat[i - 2 * lag] } }
            let lean = log2(Double(lag) / 50), v = (s + 0.5 * s2) / all * exp(-0.5 * lean * lean / 0.8)
            if v > top { top = v; best = lag }
        }
        guard top > 0.12 else { return [] }

        // Follow the pulse through the song, letting it drift a little.
        let P = Double(best), tight = 90.0
        var score = flat, from = [Int](repeating: -1, count: n)
        for i in 0..<n {
            var b = -Double.infinity, bj = -1
            for j in max(0, i - 2 * best)...max(0, i - best / 2) where j < i { let d = log(Double(i - j) / P), v = score[j] - tight * d * d; if v > b { b = v; bj = j } }
            if bj >= 0, b > 0 { score[i] = flat[i] + b; from[i] = bj }
        }
        var i = (max(0, n - 2 * best)..<n).max { score[$0] < score[$1] } ?? n - 1, out: [Double] = []
        while i >= 0 { out.append(Double(i) * tick); i = from[i] }
        return out.count > 4 ? out.reversed() : []
    }

    /// Moves the end of each clip to the nearest beat, with at least one beat each. The beats start again whenever the song does.
    static func ends(_ lengths: [Double], beats: [Double], music: Double) -> [Double] { var p = Pace(speed: 1, beats: beats, music: music); return lengths.map { p.finish($0) } }
}
