import SwiftUI

/// The three looks. Every colour on screen comes from here.
enum Look: String, CaseIterable, Identifiable {
    case wall, strip, tear
    var id: String { rawValue }
    private var n: Int { Look.allCases.firstIndex(of: self)! }
    var name: String { ["Year wall", "Pick the second", "Tear-off calendar"][n] }
    var about: String { ["The whole year at once. Drag across it to move through the days.", "One day at a time. Slide along the clip to choose the second.", "A page for each day. Tear one off to see the next."][n] }
    var dark: Bool { self == .strip }

    var bg: Color { Self.hex([0xEDF0F4, 0x2B2036, 0xCFDDD4][n]) }
    var card: Color { Self.hex([0xFFFFFF, 0x3A2C48, 0xFFFFFF][n]) }
    var raised: Color { Self.hex([0xDDE2E9, 0x4D3D5C, 0xBACCC1][n]) }
    var text: Color { Self.hex([0x14181D, 0xF1E9F5, 0x173B2C][n]) }
    var soft: Color { Self.hex([0x525C67, 0xC6B6D1, 0x3F5C4D][n]) }
    var accent: Color { Self.hex([0x14181D, 0xFFB88A, 0x1F5A41][n]) }
    var onAccent: Color { Self.hex([0xFFFFFF, 0x3A1C0B, 0xFFFFFF][n]) }
    /// Sundays are red on the calendar, as they always were.
    func ink(_ d: Day) -> Color { self == .tear && Calendar.current.component(.weekday, from: d.noon) == 1 ? Self.hex(0xB3362B) : text }

    static func hex(_ v: Int) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
}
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
    let pick: Pick, side: CGFloat, opening: Bool
    @State private var image: UIImage?
    @Environment(\.look) private var look
    init(pick: Pick, side: CGFloat, opening: Bool = true) { self.pick = pick; self.side = side; self.opening = opening; _image = State(initialValue: Pictures.shared.ready(pick, side)) }
    var body: some View {
        look.raised.overlay {
            GeometryReader { g in
                if let image { let r = Rules.filled(image.size.width, image.size.height, into: g.size.width, g.size.height, focus: pick.focus); Image(uiImage: image).resizable().frame(width: r.w, height: r.h).offset(x: r.x, y: r.y) }
            }
        }.clipped().accessibilityHidden(true)
            .task(id: "\(pick.id)|\(Int(pick.start * 10))|\(Int(side))") {
                // The picture Photos already has comes first, then the frame that was chosen.
                if let i = Pictures.shared.ready(pick, side) { image = i } else if let i = await Pictures.shared.still(pick.id, min(side, 500)), !Task.isCancelled { image = i }
                guard opening else { return }
                try? await Task.sleep(for: .milliseconds(80)); if Task.isCancelled { return }
                if let i = await Pictures.shared.opening(pick, side), !Task.isCancelled { image = i }
            }
    }
}

extension View {
    /// Stops scrolled words running under the clock.
    func coveredClock(_ c: Color) -> some View { overlay(alignment: .top) { c.frame(height: 0).background(c, ignoresSafeAreaEdges: .top).accessibilityHidden(true) } }
}
extension Day {
    var long: String { noon.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
    var weekday: String { noon.formatted(.dateTime.weekday(.wide)) }
    var monthName: String { noon.formatted(.dateTime.month(.wide)) }
}
@MainActor enum Tap {
    private static let tick = UISelectionFeedbackGenerator(), thud = UIImpactFeedbackGenerator(style: .rigid)
    static func small() { tick.selectionChanged() }
    static func big() { thud.impactOccurred() }
}
