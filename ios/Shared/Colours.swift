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
