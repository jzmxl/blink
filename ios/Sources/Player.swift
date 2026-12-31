import AVFoundation
import SwiftUI

/// Plays day after day, a second each. Three players take turns, so the next clip is ready before it's needed.
@MainActor final class Reel: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var index = 0
    let view = UIView()
    private(set) var segments: [Segment] = []
    private var slots: [Slot] = [], job: Task<Void, Never>?

    init() {
        view.clipsToBounds = true; view.isAccessibilityElement = false
        slots = (0..<3).map { _ in Slot(frame: .zero) }
        for s in slots { s.autoresizingMask = [.flexibleWidth, .flexibleHeight]; s.isHidden = true; view.addSubview(s) }
    }

    /// Plays from a day to the end. `moved` is told about each new day as it appears.
    func play(_ list: [Segment], from start: Int, sound: Bool, moved: @escaping (Segment) -> Void) {
        stop(); guard !list.isEmpty else { return }
        segments = list; index = min(max(0, start), list.count - 1); playing = true
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(sound ? .playback : .ambient, options: sound ? [] : .mixWithOthers); try? audio.setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            var shown: Slot?
            for i in index..<list.count {
                let s = slot(i); s.prepare(list[i], i, sound: sound)
                let ok = await s.ready()
                if Task.isCancelled { return }
                guard ok else { continue }
                let began = ContinuousClock.now
                index = i; view.bringSubviewToFront(s); s.isHidden = false; s.start(); moved(list[i])
                if let old = shown, old !== s { old.rest() }
                shown = s
                for k in 1...2 where i + k < list.count && slot(i + k) !== s { slot(i + k).prepare(list[i + k], i + k, sound: sound) }
                try? await Task.sleep(until: began + .seconds(Rules.second), clock: .continuous)
                if Task.isCancelled { return }
            }
            finish()
        }
    }
    private func slot(_ i: Int) -> Slot { slots[i % slots.count] }
    func stop() { job?.cancel(); job = nil; if playing { finish() } }
    private func finish() {
        playing = false; slots.forEach { $0.empty() }; UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private final class Slot: UIView {
        private let film = AVPlayerLayer(), photo = UIImageView(), player = AVPlayer()
        private var number = -1, load: Task<Bool, Never>?, isPhoto = false, shape = CGSize.zero, focus: [Double]?
        override init(frame: CGRect) {
            super.init(frame: frame); backgroundColor = .black; clipsToBounds = true
            film.player = player; film.videoGravity = .resizeAspectFill; layer.addSublayer(film); addSubview(photo)
            player.actionAtItemEnd = .pause; player.automaticallyWaitsToMinimizeStalling = false
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { place() }
        private func place() {
            let r = Rules.filled(shape.width, shape.height, into: bounds.width, bounds.height, focus: focus), box = CGRect(x: r.x, y: r.y, width: r.w, height: r.h)
            if isPhoto { photo.bounds.size = box.size; photo.center = CGPoint(x: box.midX, y: box.midY) } else { CATransaction.begin(); CATransaction.setDisableActions(true); film.frame = box; CATransaction.commit() }
        }

        func prepare(_ s: Segment, _ n: Int, sound: Bool) {
            guard number != n else { return }
            empty(); number = n; player.isMuted = !sound; isPhoto = s.pick.kind == .photo; focus = s.pick.focus; photo.isHidden = !isPhoto; film.isHidden = isPhoto
            let p = s.pick
            load = Task {
                if p.kind == .photo { photo.image = await Pictures.shared.still(p.id, 1100); shape = photo.image?.size ?? .zero; place(); return photo.image != nil }
                guard let a = try? await Library.film(p.id, p.kind), !Task.isCancelled else { return false }
                let i = AVPlayerItem(asset: a); i.forwardPlaybackEndTime = CMTime(seconds: p.start + Rules.second + 0.1, preferredTimescale: 600); player.replaceCurrentItem(with: i)
                for _ in 0..<150 where i.status == .unknown { try? await Task.sleep(for: .milliseconds(20)); if Task.isCancelled { return false } }
                guard i.status == .readyToPlay else { return false }
                shape = i.presentationSize; place()
                return await player.seek(to: CMTime(seconds: p.start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
        func ready() async -> Bool { await load?.value ?? false }
        func start() {
            guard isPhoto else { player.play(); return }
            photo.transform = .identity
            if !UIAccessibility.isReduceMotionEnabled { UIView.animate(withDuration: Rules.second + 0.2, delay: 0, options: .curveLinear) { self.photo.transform = CGAffineTransform(scaleX: 1.07, y: 1.07) } }
        }
        func rest() { player.pause(); isHidden = true }
        func empty() { load?.cancel(); load = nil; number = -1; player.pause(); player.replaceCurrentItem(with: nil); photo.layer.removeAllAnimations(); photo.transform = .identity; photo.image = nil; isHidden = true }
    }
}

struct ReelView: UIViewRepresentable {
    let reel: Reel
    func makeUIView(context: Context) -> Holder { Holder(reel) }
    func updateUIView(_ v: Holder, context: Context) { v.take() }

    /// Whichever screen is showing holds the picture.
    final class Holder: UIView {
        private let reel: Reel
        init(_ r: Reel) { reel = r; super.init(frame: .zero); clipsToBounds = true }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() { take() }
        func take() {
            guard window != nil, reel.view.superview !== self else { return }
            reel.view.frame = bounds; reel.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(reel.view)
        }
    }
}

/// Plays one second round and round, and follows along as it's moved.
struct LoopView: UIViewRepresentable {
    let pick: Pick, sound: Bool, moving: Bool
    func makeUIView(context: Context) -> LoopPlayer { LoopPlayer(frame: .zero) }
    func updateUIView(_ v: LoopPlayer, context: Context) { v.show(pick, sound: sound, moving: moving) }
    static func dismantleUIView(_ v: LoopPlayer, coordinator: ()) { v.close() }
}
final class LoopPlayer: UIView {
    private let player = AVPlayer(), film = AVPlayerLayer(); private var shape = CGSize.zero, focus: [Double]?, id: String?, start = 0.0, watch: Any?, load: Task<Void, Never>?, moving = false, seeking = false
    override init(frame: CGRect) { super.init(frame: frame); film.player = player; film.videoGravity = .resizeAspectFill; layer.addSublayer(film); player.actionAtItemEnd = .none; clipsToBounds = true }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        let r = Rules.filled(shape.width, shape.height, into: bounds.width, bounds.height, focus: focus)
        CATransaction.begin(); CATransaction.setDisableActions(true); film.frame = CGRect(x: r.x, y: r.y, width: r.w, height: r.h); CATransaction.commit()
    }

    func show(_ p: Pick, sound: Bool, moving: Bool) {
        player.isMuted = !sound
        if id != p.id {
            close(); id = p.id; start = p.start; self.moving = moving; focus = p.focus; film.isHidden = true
            load = Task {
                guard let a = try? await Library.film(p.id, p.kind), !Task.isCancelled else { return }
                let i = AVPlayerItem(asset: a); player.replaceCurrentItem(with: i); loop()
                for _ in 0..<150 where i.status == .unknown { try? await Task.sleep(for: .milliseconds(20)); if Task.isCancelled { return } }
                shape = i.presentationSize; film.isHidden = false; setNeedsLayout()
            }
        } else if start != p.start || self.moving != moving { start = p.start; self.moving = moving; if moving { follow() } else { loop() } }
    }
    /// While a finger is on the strip, show the frame under it.
    private func follow() {
        player.pause(); guard !seeking else { return }; seeking = true; let to = start
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: CMTime(value: 60, timescale: 600), toleranceAfter: CMTime(value: 60, timescale: 600)) { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; self.seeking = false; if self.moving && self.start != to { self.follow() } }
        }
    }
    private func loop() {
        if let w = watch { player.removeTimeObserver(w); watch = nil }
        let a = CMTime(seconds: start, preferredTimescale: 600), b = CMTime(seconds: start + Rules.second, preferredTimescale: 600)
        player.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in DispatchQueue.main.async { if let self, !self.moving { self.player.play() } } }
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            guard let self, !self.moving, !self.seeking else { return }
            let end = self.player.currentItem.map { $0.duration.isNumeric && t >= $0.duration - CMTime(value: 1, timescale: 30) } ?? false
            if t >= b || end { self.seeking = true; self.player.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero) { _ in DispatchQueue.main.async { self.seeking = false; if !self.moving { self.player.play() } } } }
        }
    }
    func close() { load?.cancel(); if let w = watch { player.removeTimeObserver(w); watch = nil }; player.pause(); player.replaceCurrentItem(with: nil); id = nil }
}
