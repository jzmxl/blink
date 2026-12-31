import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    private var hidden: [Day] { app.days(app.year).filter { app.choice($0).hidden }.sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Settings").font(.title.weight(.semibold)).frame(minHeight: 44)
                Text("Look").font(.title3.weight(.semibold))
                VStack(spacing: 10) { ForEach(Look.allCases) { l in LookRow(option: l, on: l == look) { app.reel.stop(); Tap.big(); withAnimation(.easeInOut(duration: 0.25)) { app.look = l } } } }

                Text("Clips").font(.title3.weight(.semibold)).padding(.top, 8)
                Group {
                    if app.access == .some {
                        Text("Blink can only see the photos you picked, so some days will be missing.").foregroundStyle(look.soft)
                        Button("Allow all photos") { openSettings() }.buttonStyle(MainButton())
                    }
                    VStack(spacing: 0) {
                        Toggle(isOn: $app.savedToo) { VStack(alignment: .leading, spacing: 2) { Text("Use saved videos too"); Text("From TikTok, WhatsApp and other apps").font(.footnote).foregroundStyle(look.soft) } }.padding(.vertical, 8); Divider()
                        Toggle("Sound while playing", isOn: $app.sound).frame(minHeight: 52); Divider()
                        Button { app.measureAgain(); app.tab = 0 } label: { Text("Pick \(String(app.year)) again").frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
                    }.tint(look.accent).padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
                    Text("Picking again keeps every change you've made yourself.").font(.footnote).foregroundStyle(look.soft)
                }
                EverydaySettings()
                if !app.inCloud.isEmpty { days("Only in iCloud", "These days are left out, because their clips aren't on this iPhone. Open them in Photos to bring them back.", app.inCloud) { Text($0.long) } }
                if !hidden.isEmpty { days("Left out by you", nil, hidden) { d in HStack { Text(d.long); Spacer(); Button("Show") { app.change(d) { $0.hidden = false } }.fontWeight(.semibold).tint(look.text).frame(minHeight: 44) } } }

                Text("Your privacy").font(.title3.weight(.semibold)).padding(.top, 8)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Nothing leaves this iPhone").font(.headline)
                    Text("Blink has no internet code, no account and no tracking. Clips are picked, and films are made, on this iPhone. It never changes or deletes your photos, and it can't see your Hidden album.")
                    Text("Films, projects and backups only leave Blink if you send or save them yourself.")
                    Text("To check for yourself, open Settings, then Privacy & Security, then App Privacy Report. Blink shouldn't be listed under network activity.")
                }.font(.subheadline).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(look.card, in: RoundedRectangle(cornerRadius: 20))
                Text("Town names come from GeoNames (geonames.org), under CC BY 4.0. They're kept inside the app, so nothing is looked up online.").font(.footnote).foregroundStyle(look.soft)
                Text("Blink \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))").font(.footnote).foregroundStyle(look.soft)
            }.padding(16)
        }.foregroundStyle(look.text).background(look.bg).coveredClock(look.bg).defaultScrollAnchor(Trial.value("end") == nil ? .top : .bottom)
    }
    private func days<R: View>(_ title: String, _ about: String?, _ list: [Day], @ViewBuilder _ row: @escaping (Day) -> R) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold)).padding(.top, 8)
            if let about { Text(about).font(.subheadline).foregroundStyle(look.soft) }
            LazyVStack(alignment: .leading, spacing: 0) { ForEach(list) { d in row(d).frame(minHeight: 46); if d != list.last { Divider() } } }.padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}
@MainActor func openSettings() { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }

/// A small drawing of each look, in its own colours.
private struct LookRow: View {
    let option: Look, on: Bool, tap: () -> Void
    @Environment(\.look) private var look
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                sketch.frame(width: 58, height: 70).background(option.bg, in: RoundedRectangle(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(look.soft.opacity(0.35)) }
                VStack(alignment: .leading, spacing: 3) { Text(option.name).font(.headline); Text(option.about).font(.subheadline).foregroundStyle(look.soft).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(on ? look.accent : look.soft)
            }.padding(12).background(look.card, in: RoundedRectangle(cornerRadius: 20)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var sketch: some View {
        switch option {
        case .wall:
            Canvas { c, s in
                let tones = [0x5BA7C4, 0xD98A4E, 0x7DAA63, 0xC95F4A, 0x6A5FA0, 0xE0BE5B, 0x8A9AA8]
                for y in 0..<7 { for x in 0..<6 { c.fill(Path(roundedRect: CGRect(x: 7 + CGFloat(x) * 7.5, y: 8 + CGFloat(y) * 7.9, width: 6.4, height: 6.8), cornerRadius: 1.4), with: .color(Look.hex(tones[(x * 3 + y * 5 + x * y) % 7]))) } }
            }
        case .strip:
            VStack(spacing: 6) { RoundedRectangle(cornerRadius: 5).fill(Look.hex(0x5BA7C4)).frame(height: 34); HStack(spacing: 1.5) { ForEach(0..<6) { i in Rectangle().fill(Look.hex(0x7E6A92)).overlay { if i == 3 { Rectangle().strokeBorder(option.accent, lineWidth: 2) } } } }.frame(height: 12) }.padding(7)
        case .tear:
            VStack(spacing: 0) { option.accent.frame(height: 9); Text("31").font(.system(size: 34, weight: .semibold).width(.compressed)).foregroundStyle(option.text).frame(maxHeight: .infinity) }.background(.white).clipShape(RoundedRectangle(cornerRadius: 5)).padding(8)
        }
    }
}
