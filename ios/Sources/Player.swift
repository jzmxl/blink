import AVFoundation
import SwiftUI

extension CALayer {
    /// Puts a clip where it should sit in a space, once it's been turned, flipped and zoomed.
    func place(_ shape: CGSize, _ cut: Cut, in box: CGSize) {
        let r = Rules.framed(shape.width, shape.height, into: box.width, box.height, cut), sideways = cut.turn % 2 != 0
        CATransaction.begin(); CATransaction.setDisableActions(true)
        setAffineTransform(.identity)
        bounds = CGRect(x: 0, y: 0, width: sideways ? r.h : r.w, height: sideways ? r.w : r.h); position = CGPoint(x: r.x + r.w / 2, y: r.y + r.h / 2)
        setAffineTransform(cut.stance); CATransaction.commit()
    }
}
extension Cut { var stance: CGAffineTransform { CGAffineTransform(rotationAngle: CGFloat(turn) * .pi / 2).concatenating(CGAffineTransform(scaleX: flip ? -1 : 1, y: 1)) } }

/// Plays clip after clip. Three players take turns, so the next clip is ready before it's needed.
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

    /// Plays from a clip to the end. `moved` is told about each new clip as it appears.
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
                try? await Task.sleep(until: began + .seconds(list[i].cut.span), clock: .continuous)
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
        private var number = -1, load: Task<Bool, Never>?, shape = CGSize.zero, cut: Cut?
        private var isPhoto: Bool { cut?.pick.kind == .photo }
        override init(frame: CGRect) {
            super.init(frame: frame); backgroundColor = .black; clipsToBounds = true
            film.player = player; film.videoGravity = .resizeAspectFill; layer.addSublayer(film); addSubview(photo)
            player.actionAtItemEnd = .pause; player.automaticallyWaitsToMinimizeStalling = false
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { place() }
        private func place() { guard let cut else { return }; (isPhoto ? photo.layer : film).place(shape, cut, in: bounds.size) }

        func prepare(_ s: Segment, _ n: Int, sound: Bool) {
            guard number != n else { return }
            empty(); let c = s.cut, p = c.pick; number = n; cut = c; player.isMuted = !sound; player.volume = Float(c.volume); photo.isHidden = !isPhoto; film.isHidden = isPhoto
            load = Task {
                if p.kind == .photo {
                    guard let i = await Pictures.shared.still(p.id, 1100) else { return false }
                    let lit = await Exposure.picture(i, c.light); if Task.isCancelled { return false }
                    photo.image = lit; shape = lit.size; place(); return true
                }
                guard let a = try? await Library.film(p.id, p.kind), !Task.isCancelled else { return false }
                let i = AVPlayerItem(asset: a); i.forwardPlaybackEndTime = CMTime(seconds: p.start + c.span + 0.1, preferredTimescale: 600)
                if c.light != 0 { let d = Exposure.Dial(); d.light = c.light; i.videoComposition = await Exposure.composition(a, d); if Task.isCancelled { return false } }
                player.replaceCurrentItem(with: i)
                for _ in 0..<150 where i.status == .unknown { try? await Task.sleep(for: .milliseconds(20)); if Task.isCancelled { return false } }
                guard i.status == .readyToPlay else { return false }
                shape = i.presentationSize; place()
                return await player.seek(to: CMTime(seconds: p.start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
        func ready() async -> Bool { await load?.value ?? false }
        func start() {
            guard isPhoto, let cut else { player.play(); return }
            if !UIAccessibility.isReduceMotionEnabled { let k = 1 + Rules.drift(cut.span); UIView.animate(withDuration: cut.span + 0.1, delay: 0, options: .curveLinear) { self.photo.transform = cut.stance.scaledBy(x: k, y: k) } }
        }
        func rest() { player.pause(); isHidden = true }
        func empty() { load?.cancel(); load = nil; number = -1; cut = nil; shape = .zero; player.pause(); player.replaceCurrentItem(with: nil); photo.layer.removeAllAnimations(); photo.transform = .identity; photo.image = nil; isHidden = true }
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

/// Plays one clip round and round, and follows along as it's changed.
struct LoopView: UIViewRepresentable {
    let cut: Cut, sound: Bool, moving: Bool
    func makeUIView(context: Context) -> LoopPlayer { LoopPlayer(frame: .zero) }
    func updateUIView(_ v: LoopPlayer, context: Context) { v.show(cut, sound: sound, moving: moving) }
    static func dismantleUIView(_ v: LoopPlayer, coordinator: ()) { v.close() }
}
final class LoopPlayer: UIView {
    private let player = AVPlayer(), film = AVPlayerLayer(), dial = Exposure.Dial()
    private var shape = CGSize.zero, cut: Cut?, asset: AVAsset?, watch: Any?, load: Task<Void, Never>?, moving = false, seeking = false, lit = false
    override init(frame: CGRect) { super.init(frame: frame); film.player = player; film.videoGravity = .resizeAspectFill; layer.addSublayer(film); player.actionAtItemEnd = .none; clipsToBounds = true }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() { if let cut { film.place(shape, cut, in: bounds.size) } }

    func show(_ c: Cut, sound: Bool, moving: Bool) {
        let was = cut; if was?.pick.id != c.pick.id { close() }
        cut = c; dial.light = c.light; player.isMuted = !sound; player.volume = Float(c.volume)
        guard let was, was.pick.id == c.pick.id else {
            self.moving = moving; film.isHidden = true
            load = Task {
                guard let a = try? await Library.film(c.pick.id, c.pick.kind), !Task.isCancelled else { return }
                asset = a; let i = AVPlayerItem(asset: a); player.replaceCurrentItem(with: i); lighten(); loop()
                for _ in 0..<150 where i.status == .unknown { try? await Task.sleep(for: .milliseconds(20)); if Task.isCancelled { return } }
                shape = i.presentationSize; film.isHidden = false; setNeedsLayout()
            }
            return
        }
        if was.turn != c.turn || was.flip != c.flip || was.zoom != c.zoom || was.pick.focus != c.pick.focus { setNeedsLayout() }
        lighten()
        if was.pick.start != c.pick.start || was.span != c.span || self.moving != moving { self.moving = moving; if moving { follow() } else { loop() } }
    }
    /// Only clips that have been lightened or darkened go the longer way round.
    private func lighten() {
        guard !lit, dial.light != 0, let a = asset, let i = player.currentItem else { return }
        lit = true; Task { if let v = await Exposure.composition(a, dial), player.currentItem === i { i.videoComposition = v } }
    }
    /// While a finger is on the strip, show the frame under it.
    private func follow() {
        player.pause(); guard !seeking, let to = cut?.pick.start else { return }; seeking = true
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: CMTime(value: 60, timescale: 600), toleranceAfter: CMTime(value: 60, timescale: 600)) { [weak self] _ in
            DispatchQueue.main.async { guard let self else { return }; self.seeking = false; if self.moving && self.cut?.pick.start != to { self.follow() } }
        }
    }
    private func loop() {
        if let w = watch { player.removeTimeObserver(w); watch = nil }
        guard let cut else { return }
        let a = CMTime(seconds: cut.pick.start, preferredTimescale: 600), b = CMTime(seconds: cut.pick.start + cut.span, preferredTimescale: 600)
        player.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in DispatchQueue.main.async { if let self, !self.moving { self.player.play() } } }
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            guard let self, !self.moving, !self.seeking else { return }
            let end = self.player.currentItem.map { $0.duration.isNumeric && t >= $0.duration - CMTime(value: 1, timescale: 30) } ?? false
            if t >= b || end { self.seeking = true; self.player.seek(to: a, toleranceBefore: .zero, toleranceAfter: .zero) { _ in DispatchQueue.main.async { self.seeking = false; if !self.moving { self.player.play() } } } }
        }
    }
    func close() { load?.cancel(); if let w = watch { player.removeTimeObserver(w); watch = nil }; player.pause(); player.replaceCurrentItem(with: nil); cut = nil; asset = nil; lit = false; seeking = false }
}
