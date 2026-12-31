import SwiftUI

@main struct BlinkApp: App {
    @StateObject private var app = AppModel()
    @StateObject private var films = Films()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(app).environmentObject(films).environment(\.look, app.look).preferredColorScheme(app.look.dark ? .dark : .light).tint(app.look.accent)
                .task { await Seed.run(app) }
        }.onChange(of: phase) { _, p in
            films.phase(p)
            if p == .active { app.returned() } else if p == .background { app.reel.stop(); app.write() }
        }
    }
}

struct Root: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        Group {
            switch app.access {
            case .ask: Welcome()
            case .none: NoAccess()
            default: if app.loaded { tabs } else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity).background(look.bg) }
            }
        }
        .alert(app.problem ?? "", isPresented: Binding { app.problem != nil } set: { if !$0 { app.problem = nil } }) { Button("OK") {} }
        .alert(app.arrived?.title ?? "", isPresented: Binding { app.arrived != nil } set: { if !$0 { app.arrived = nil } }, presenting: app.arrived) { a in Button("Add") { app.accept(a) }; Button("Cancel", role: .cancel) {} } message: { Text($0.about) }
        .onOpenURL { app.open($0) }
    }
    private var tabs: some View {
        TabView(selection: $app.tab) {
            Days().tabItem { Label("Days", systemImage: "square.grid.3x3.fill") }.tag(0)
            RewindScreen(reel: app.reel).tabItem { Label("Rewind", systemImage: "clock.arrow.circlepath") }.tag(1)
            FilmsScreen().tabItem { Label("Films", systemImage: "film") }.tag(2)
            SettingsScreen().tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .onChange(of: app.tab) { app.reel.stop() }
        .sheet(item: $app.adding) { s in Elsewhere(spot: s) { app.add($0, on: s) }.environmentObject(app).environment(\.look, look) }
        .onAppear {
            if let p = Trial.value("open") { app.open(URL(fileURLWithPath: p)); if Trial.value("accept") != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if let a = app.arrived { app.arrived = nil; app.accept(a) } } } }
            switch Trial.value("screen") {
            case "films", "make", "maker": app.tab = 2; case "settings": app.tab = 3; case "rewind", "cinema": app.tab = 1
            case "project": if let p = app.diary.projects.first { app.project = p.id; if Trial.value("send") != nil { app.send(p.id) } }
            case "newproject": app.start("Garden")
            case "play": DispatchQueue.main.asyncAfter(deadline: .now() + 2) { app.playFromHere() }
            default: break
            }
        }
    }
}

/// Whichever look is on, or the project that's open.
private struct Days: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        if let p = app.project, app.named(p) != nil { ProjectScreen(id: p, reel: app.reel) } else {
            Group { switch look { case .wall: WallScreen(reel: app.reel); case .strip: StripScreen(reel: app.reel); case .tear: TearScreen(reel: app.reel) } }
                .overlay { if app.filled.isEmpty && app.progress == nil { Empty() } }
        }
    }
}

private struct Empty: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        VStack(spacing: 14) { YearMenu(); Text("Nothing from \(String(app.year)) yet").font(.headline); Text("Film a second of today and it'll show up here, or choose another year.").foregroundStyle(look.soft).multilineTextAlignment(.center) }.padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(look.text).background(look.bg)
    }
}

private struct Welcome: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Tiles().frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityHidden(true)
            Text("Your year, one second a day").font(.largeTitle.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Text("Blink goes through your camera roll and picks the best second of every day. You can change any of them.").font(.title3)
            Text("It all happens on this iPhone. Nothing is uploaded, and your photos are never changed. Choose Allow Full Access, or most days will be missing.").foregroundStyle(look.soft)
            Button("Look through my camera roll") { Task { await app.ask() } }.buttonStyle(MainButton())
        }.padding(22).foregroundStyle(look.text).background(look.bg)
    }
}
/// A small wall of days, with one of them open.
private struct Tiles: View {
    @Environment(\.look) private var look
    var body: some View {
        Canvas { c, s in
            let tones = [0x5BA7C4, 0xD98A4E, 0x7DAA63, 0xC95F4A, 0x6A5FA0, 0xE0BE5B, 0x8A9AA8, 0xCF7F96], n = 9, w = s.width / CGFloat(n), rows = Int(s.height / w)
            for y in 0..<rows { for x in 0..<n { c.fill(Path(roundedRect: CGRect(x: CGFloat(x) * w, y: CGFloat(y) * w, width: w, height: w).insetBy(dx: 2, dy: 2), cornerRadius: 6), with: .color(Look.hex(tones[(x * 5 + y * 3 + x * y * 2) % 8]).opacity((x * 7 + y * 11) % 6 == 0 ? 0.25 : 1))) } }
            let r = CGRect(x: w * 3, y: CGFloat(rows / 2 - 1) * w, width: w * 3, height: w * 2)
            c.fill(Path(roundedRect: r.insetBy(dx: -5, dy: -5), cornerRadius: 16), with: .color(look.bg)); c.fill(Path(roundedRect: r, cornerRadius: 12), with: .color(Look.hex(0xF2B56B)))
            c.clip(to: Path(roundedRect: r, cornerRadius: 12)); c.fill(Path(ellipseIn: CGRect(x: r.midX + w * 0.3, y: r.minY + w * 0.35, width: w * 0.6, height: w * 0.6)), with: .color(Look.hex(0xFBE3B0)))
            var hill = Path(); hill.move(to: CGPoint(x: r.minX, y: r.maxY)); hill.addLine(to: CGPoint(x: r.minX, y: r.minY + w * 1.3)); hill.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + w * 1.2), control: CGPoint(x: r.minX + w, y: r.minY + w * 0.7)); hill.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); hill.closeSubpath(); c.fill(hill, with: .color(Look.hex(0x8C5A4A)))
        }
    }
}
private struct NoAccess: View {
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Blink can't see your photos").font(.title.weight(.semibold)); Text("Open Settings, tap Photos, then choose Full Access. Blink only reads your camera roll on this iPhone.").foregroundStyle(look.soft)
            Button("Open Settings") { openSettings() }.buttonStyle(MainButton())
        }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(look.text).background(look.bg)
    }
}
