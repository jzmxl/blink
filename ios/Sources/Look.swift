import SwiftUI

private struct LookKey: EnvironmentKey { static let defaultValue = Look.wall }
extension EnvironmentValues { var look: Look { get { self[LookKey.self] } set { self[LookKey.self] = newValue } } }

struct MainButton: ButtonStyle {
    var quiet = false
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.body.weight(.semibold)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(quiet ? look.text : look.onAccent).background(quiet ? look.raised : look.accent, in: Capsule())
            .opacity(enabled ? 1 : 0.38).scaleEffect(c.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed).contentShape(Capsule())
    }
}
struct RoundButton: ButtonStyle {
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).foregroundStyle(look.text).background(look.raised, in: Circle()).opacity(!enabled ? 0.38 : c.isPressed ? 0.7 : 1).contentShape(Circle())
    }
}

/// A picture that fills its space, and loads when it's needed.
struct Still: View {
    let cut: Cut, side: CGFloat, opening: Bool
    @State private var image: UIImage?
    /// The same picture, lighter or darker.
    @State private var lit: UIImage?
    @Environment(\.look) private var look
    private var pick: Pick { cut.pick }
    init(cut: Cut, side: CGFloat, opening: Bool = true) { self.cut = cut; self.side = side; self.opening = opening; _image = State(initialValue: Pictures.shared.ready(cut.pick, side)) }
    init(pick: Pick, side: CGFloat, opening: Bool = true) { self.init(cut: Cut(pick), side: side, opening: opening) }
    var body: some View {
        look.raised.overlay {
            GeometryReader { g in if let i = (cut.light == 0 ? nil : lit) ?? image { Placed(image: i, cut: cut, space: g.size) } }
        }.clipped().accessibilityHidden(true)
            .task(id: "\(pick.id)|\(Int(pick.start * 10))|\(Int(side))") {
                // The picture Photos already has comes first, then the frame that was chosen.
                if let i = Pictures.shared.ready(pick, side) { image = i } else if let i = await Pictures.shared.still(pick.id, min(side, 500)), !Task.isCancelled { image = i }
                guard opening else { return }
                try? await Task.sleep(for: .milliseconds(80)); if Task.isCancelled { return }
                if let i = await Pictures.shared.opening(pick, side), !Task.isCancelled { image = i }
            }
            .task(id: Lighting(light: cut.light, of: image.map(ObjectIdentifier.init))) {
                guard cut.light != 0, let image else { lit = nil; return }
                let i = await Exposure.picture(image, cut.light); if !Task.isCancelled { lit = i }
            }
    }
    private struct Lighting: Equatable { var light: Double, of: ObjectIdentifier? }
}
private struct Placed: View {
    let image: UIImage, cut: Cut, space: CGSize
    var body: some View {
        let r = Rules.framed(image.size.width, image.size.height, into: space.width, space.height, cut), sideways = cut.turn % 2 != 0
        Image(uiImage: image).resizable().frame(width: sideways ? r.h : r.w, height: sideways ? r.w : r.h)
            .rotationEffect(.degrees(Double(cut.turn) * 90)).scaleEffect(x: cut.flip ? -1 : 1, y: 1)
            .frame(width: r.w, height: r.h).offset(x: r.x, y: r.y)
    }
}

extension View {
    /// Stops scrolled words running under the clock.
    func coveredClock(_ c: Color) -> some View { overlay(alignment: .top) { c.frame(height: 0).background(c, ignoresSafeAreaEdges: .top).accessibilityHidden(true) } }
}
extension Day {
    var long: String { noon.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
    var weekday: String { noon.formatted(.dateTime.weekday(.wide)) }
    var short: String { noon.formatted(.dateTime.day().month(.abbreviated).year()) }
    var monthName: String { noon.formatted(.dateTime.month(.wide)) }
}
@MainActor enum Tap {
    private static let tick = UISelectionFeedbackGenerator(), thud = UIImpactFeedbackGenerator(style: .rigid)
    static func small() { tick.selectionChanged() }
    static func big() { thud.impactOccurred() }
}

/// A row of choices where one is on.
struct Choices<T: Hashable, Face: View>: View {
    let all: [T]; @Binding var on: T; let name: (T) -> String; @ViewBuilder let face: (T) -> Face
    @Environment(\.look) private var look
    var body: some View {
        HStack(spacing: 8) {
            ForEach(all, id: \.self) { x in
                Button { on = x; Tap.small() } label: {
                    face(x).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(x == on ? look.onAccent : look.text).background(x == on ? look.accent : look.raised, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(name(x)).accessibilityAddTraits(x == on ? .isSelected : [])
            }
        }
    }
}
extension Choices where Face == Text { init(_ all: [T], on: Binding<T>, name: @escaping (T) -> String) { self.init(all: all, on: on, name: name) { Text(name($0)) } } }
