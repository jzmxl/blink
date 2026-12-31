import AVFoundation
import SwiftUI

/// A project: its clips, in the order they'll play.
struct ProjectScreen: View {
    let id: String
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var films: Films
    @ObservedObject var reel: Reel
    @Environment(\.look) private var look
    @State private var editing: Spot?
    @State private var filming = false
    @State private var renaming = false
    @State private var name = ""
    @State private var deleting = false
    private var spot: Spot { .project(id) }

    var body: some View {
        let cuts = app.cuts(spot), n = min(app.part, max(0, cuts.count - 1))
        Fits {
            VStack(spacing: 12) {
                TopLine()
                if cuts.isEmpty { empty } else {
                    ZStack {
                        Still(cut: cuts[n], side: 1000).accessibilityElement(children: .ignore).accessibilityLabel("Clip \(n + 1) of \(cuts.count), \(app.date(spot, n).long)").onTapGesture { if !reel.playing { editing = spot } }
                        ReelView(reel: reel).opacity(reel.playing ? 1 : 0).allowsHitTesting(false)
                    }.frame(minHeight: 180, idealHeight: 180, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 20))
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) { Text(app.date(spot, n).short).font(.headline); if let a = app.about(spot) { Text(a).font(.subheadline).foregroundStyle(look.soft).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
                        if !reel.playing { menu; Button { editing = spot } label: { Image(systemName: "slider.horizontal.below.rectangle") }.buttonStyle(RoundButton()).accessibilityLabel("Change this clip") }
                    }.frame(minHeight: 44)
                    grid(cuts, n)
                }
                HStack(spacing: 10) {
                    Button("Add clips") { reel.stop(); app.adding = spot }.buttonStyle(MainButton(quiet: !cuts.isEmpty))
                    if !cuts.isEmpty { Button(reel.playing ? "Stop" : "Play") { if reel.playing { reel.stop() } else { play(n) } }.buttonStyle(MainButton()) }
                }
            }
        }
        .sheet(item: $editing) { DaySheet(spot: $0).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .sheet(isPresented: $filming) { FilmChooser(preset: .project(id)).environmentObject(app).environmentObject(films).environment(\.look, look) }
        .sheet(item: $app.sending) { f in ShareSheet(url: f.url) }
        .alert("Rename project", isPresented: $renaming) { TextField("Name", text: $name); Button("Save") { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { app.change(id) { $0.name = String(n.prefix(80)) } } }; Button("Cancel", role: .cancel) {} }
        .confirmationDialog("Delete this project?", isPresented: $deleting, titleVisibility: .visible) { Button("Delete project", role: .destructive) { app.remove(id) } } message: { Text("Your photos and videos aren't touched.") }
        .overlay { if let s = app.packing { Packing(share: s) } }
    }

    private var empty: some View {
        VStack(spacing: 10) { Text("Nothing in here yet").font(.headline); Text("Add clips from any date. They stay in your camera roll too.").foregroundStyle(look.soft); menu }.multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(look.raised, in: RoundedRectangle(cornerRadius: 20))
    }
    private var menu: some View {
        Menu {
            let p = app.named(id), none = app.cuts(spot).isEmpty
            Button("Make a film", systemImage: "film") { filming = true }.disabled(none)
            Button("Send to somebody with Blink", systemImage: "square.and.arrow.up") { app.send(id) }.disabled(none)
            Section {
                Picker("Order", selection: Binding { p?.dated ?? true } set: { x in app.change(id) { $0.dated = x; $0.settle() } }) { Text("In date order").tag(true); Text("In my own order").tag(false) }
                Button("Rename", systemImage: "pencil") { name = p?.name ?? ""; renaming = true }
                Button("Delete project", systemImage: "trash", role: .destructive) { deleting = true }
            }
        } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(RoundButton()).accessibilityLabel("More for this project")
    }
    private func grid(_ cuts: [Cut], _ n: Int) -> some View {
        let own = app.named(id)?.dated == false
        return ScrollViewReader { to in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(Array(cuts.enumerated()), id: \.offset) { i, c in
                        let tile = Button { Tap.small(); reel.stop(); app.part = i } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit).overlay { Still(cut: c, side: 240) }.clipShape(RoundedRectangle(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(look.accent, lineWidth: i == n ? 3.5 : 0) }
                                .overlay(alignment: .topTrailing) { if c.star || c.apart { Image(systemName: c.apart ? "lock.fill" : "star.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(4).background(.black.opacity(0.55), in: Circle()).padding(4) } }
                        }.buttonStyle(.plain).id(i).accessibilityLabel("Clip \(i + 1), \(app.date(spot, i).short)").accessibilityAddTraits(i == n ? .isSelected : [])
                        // Hold and drag to change the order, when it's the person's own.
                        if own { tile.draggable(String(i)).dropDestination(for: String.self) { x, _ in guard let f = x.first.flatMap(Int.init), cuts.indices.contains(f), f != i else { return false }; app.edit(spot) { $0.insert($0.remove(at: f), at: i) }; app.part = i; return true } } else { tile }
                    }
                }.padding(8)
            }.frame(height: 196).background(look.card, in: RoundedRectangle(cornerRadius: 20)).onChange(of: n) { _, x in withAnimation { to.scrollTo(x) } }
        }
    }
    private func play(_ n: Int) {
        let list = app.segments(in: .project(id), stars: false), open = app.cuts(spot)
        // Clips kept out of films aren't played, so match them up by the clip itself.
        let from = open.indices.contains(n) ? list.firstIndex { $0.cut == open[n] } ?? 0 : 0
        reel.play(list, from: from >= list.count - 1 ? 0 : from, sound: app.sound) { s in if let i = open.firstIndex(of: s.cut) { app.part = i } }
    }
}

/// Shown while a project's clips are being gathered into one file.
struct Packing: View {
    let share: Double
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    var body: some View {
        VStack(spacing: 14) { Text("Gathering the clips").font(.headline); ProgressView(value: share).tint(look.accent); Text("Only the parts you chose are sent, with a second either side.").font(.footnote).foregroundStyle(look.soft).multilineTextAlignment(.center); Button("Stop") { app.stopSending() }.buttonStyle(MainButton(quiet: true)) }
            .foregroundStyle(look.text).padding(20).background(look.card, in: RoundedRectangle(cornerRadius: 22)).padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.4))
    }
}

// MARK: Sending and receiving

/// A file somebody sent, or one kept as a backup, before it's added.
struct Arrival: Identifiable { enum What { case project(URL), backup(Backup) }; let id = UUID(); let what: What, title: String, about: String }

extension AppModel {
    func start(_ name: String) { let p = Project(name: String((name.trimmingCharacters(in: .whitespaces).isEmpty ? "Project" : name).prefix(80))); add(p); project = p.id; adding = .project(p.id) }

    func send(_ id: String) {
        guard packing == nil, let p = named(id) else { return }
        reel.stop(); packing = 0; let entries = p.entries.filter { !$0.cut.apart }
        packJob = Task {
            var files: [(id: String, url: URL)] = [], out = p, lost = 0; out.entries = []
            defer { packing = nil; for f in files { try? FileManager.default.removeItem(at: f.url) } }
            for (n, e) in entries.enumerated() {
                if Task.isCancelled { return }
                if let (url, cut) = await Packer.piece(e.cut) { var c = cut; c.pick.id = "\(n)"; files.append(("\(n)", url)); out.entries.append(.init(cut: c, date: e.date)) } else { lost += 1 }
                packing = Double(n + 1) / Double(entries.count)
            }
            guard !files.isEmpty else { problem = "None of these clips could be opened. They may only be in iCloud."; return }
            let u = Store.scratch.appendingPathComponent(name(.project(id)) + ".blinkproject"); try? FileManager.default.removeItem(at: u)
            let parcel = out, inside = files
            do { try await Task.detached { try Parcel.write(parcel, inside, to: u) }.value } catch { problem = "The project couldn't be put together. Your iPhone may be out of space."; return }
            if Task.isCancelled { return }
            if lost > 0 { problem = "\(count(lost, "clip was", "clips were")) left out, as they're only in iCloud or have been deleted." }
            sending = Films.Film(url: u, made: Date(), seconds: 0)
        }
    }
    func stopSending() { packJob?.cancel() }

    /// Something was opened with Blink: a project, a backup, or the widget.
    func open(_ u: URL) {
        if u.scheme == "blink" { tab = 1; return }
        let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        // Work on a copy, as the original may only be lent for a moment.
        let copy = Store.scratch.appendingPathComponent(UUID().uuidString); do { try FileManager.default.copyItem(at: u, to: copy) } catch { problem = "That file couldn't be opened."; return }
        if u.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: u) }
        if let d = try? Data(contentsOf: copy, options: .mappedIfSafe), d.prefix(6) == Parcel.mark {
            arrived = Arrival(what: .project(copy), title: "Add “\(u.deletingPathExtension().lastPathComponent)” to your projects?", about: "Its clips are kept inside Blink, not in your camera roll."); return
        }
        if let d = try? Data(contentsOf: copy), let b = try? JSONDecoder().decode(Backup.self, from: d) {
            let days = b.choices.count; arrived = Arrival(what: .backup(b), title: "Add this backup?", about: "It has \(count(days, "day")) and \(count(b.projects.count, "project")). Anything you've already chosen on this iPhone stays as it is.")
        } else { problem = "That isn't a Blink project or backup." }
        try? FileManager.default.removeItem(at: copy)
    }
    func accept(_ a: Arrival) {
        switch a.what {
        case .backup(let b): problem = restore(b)
        case .project(let u):
            Task {
                do { let p = try await Task.detached { try Parcel.read(u, into: Store.clips) }.value; add(p); tab = 0; project = p.id }
                catch { problem = "That project is damaged, or wasn't sent in full. Ask them to send it again." }
                try? FileManager.default.removeItem(at: u)
            }
        }
    }
}

/// Cuts out the part of a clip that's used, with a second either side so it can still be adjusted.
enum Packer {
    static func piece(_ c: Cut) async -> (URL, Cut)? {
        var x = c
        if c.pick.kind == .photo {
            guard let j = await Library.still(c.pick.id, side: 2_400)?.upright.jpegData(compressionQuality: 0.88) else { return nil }
            let u = Store.scratch.appendingPathComponent(UUID().uuidString + ".jpg"); do { try j.write(to: u); return (u, x) } catch { return nil }
        }
        guard let film = try? await Library.film(c.pick.id, c.pick.kind), let whole = try? await film.load(.duration).seconds, whole > 0 else { return nil }
        let from = max(0, c.pick.start - 1), to = min(whole, c.pick.start + c.span + 1); guard to - from > 0.05 else { return nil }
        x.pick.start = c.pick.start - from; x.pick.seconds = to - from; x.pick.kind = .video
        for preset in [AVAssetExportPresetHEVC1920x1080, AVAssetExportPreset1920x1080, AVAssetExportPresetHighestQuality] {
            guard let e = AVAssetExportSession(asset: film, presetName: preset) else { continue }
            let u = Store.scratch.appendingPathComponent(UUID().uuidString + ".mov")
            e.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 6_000), duration: CMTime(seconds: to - from, preferredTimescale: 6_000))
            do { try await e.export(to: u, as: .mov); return (u, x) } catch { try? FileManager.default.removeItem(at: u); if Task.isCancelled { return nil }; Trial.note("packing with \(preset): \(error)") }
        }
        return nil
    }
}
