import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import WidgetKit

/// Apple's own camera screen, set to film a few seconds.
struct Camera: UIViewControllerRepresentable {
    static var ready: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    let filmed: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeCoordinator() -> Holder { Holder(filmed) { dismiss() } }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController(); c.sourceType = .camera; c.mediaTypes = [UTType.movie.identifier]; c.cameraCaptureMode = .video; c.videoQuality = .typeHigh; c.videoMaximumDuration = Cut.longest; c.delegate = context.coordinator; return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    final class Holder: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let filmed: (URL) -> Void, close: () -> Void
        init(_ f: @escaping (URL) -> Void, _ c: @escaping () -> Void) { filmed = f; close = c }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            // The camera tidies its own copy away when it closes, so take one first.
            if let u = info[.mediaURL] as? URL { let to = Store.scratch.appendingPathComponent(UUID().uuidString + ".mov"); if (try? FileManager.default.copyItem(at: u, to: to)) != nil { filmed(to) } }
            close()
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { close() }
    }
}

/// A nudge at the same time each day. The iPhone does this by itself, without the internet.
enum Reminder {
    private static let id = "daily"
    /// Says whether it's allowed.
    static func set(_ minutes: Int?) async -> Bool {
        let n = UNUserNotificationCenter.current(); n.removePendingNotificationRequests(withIdentifiers: [id])
        guard let minutes else { return true }
        guard (try? await n.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let c = UNMutableNotificationContent(); c.title = "Film a second of today"; c.body = "Anything will do. You'll be glad of it next year."; c.sound = .default
        let when = DateComponents(hour: minutes / 60, minute: minutes % 60)
        return (try? await n.add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))) != nil
    }
}

extension UTType {
    static let blinkProject = UTType(exportedAs: "uk.co.jzmxl.blink.project"), blinkBackup = UTType(exportedAs: "uk.co.jzmxl.blink.backup")
}
struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.blinkBackup]
    let data: Data
    init(_ b: Backup) { data = (try? JSONEncoder().encode(b)) ?? Data() }
    init(configuration c: ReadConfiguration) throws { data = c.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// The parts of Settings about every day, and about keeping things safe.
struct EverydaySettings: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.look) private var look
    @AppStorage("reminder") private var reminder = -1
    @State private var refused = false
    @State private var saving = false
    @State private var choosing = false
    private var time: Binding<Date> { Binding { Calendar.current.date(bySettingHour: max(0, reminder) / 60, minute: max(0, reminder) % 60, second: 0, of: Date()) ?? Date() } set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); set((c.hour ?? 20) * 60 + (c.minute ?? 0)) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Every day").font(.title3.weight(.semibold)).padding(.top, 8)
            VStack(spacing: 0) {
                Toggle("Remind me to film", isOn: Binding { reminder >= 0 } set: { set($0 ? 20 * 60 : -1) }).frame(minHeight: 52)
                if reminder >= 0 { Divider(); DatePicker("At", selection: time, displayedComponents: .hourAndMinute).frame(minHeight: 52) }
            }.tint(look.accent).padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
            if refused { Text("Blink isn't allowed to send notifications. You can change that in Settings.").font(.footnote).foregroundStyle(look.soft); Button("Open Settings") { openSettings() }.buttonStyle(MainButton(quiet: true)) }
            Text("Clips you film in Blink go to your camera roll, like the Camera app's do.").font(.footnote).foregroundStyle(look.soft)

            Text("Backup").font(.title3.weight(.semibold)).padding(.top, 8)
            VStack(spacing: 0) {
                row("Save a backup") { saving = true }; Divider(); row("Add from a backup") { choosing = true }
            }.padding(.horizontal, 14).background(look.card, in: RoundedRectangle(cornerRadius: 20))
            Text("A backup has your choices, captions, notes and projects, but no photos. Adding one never replaces what's already here. To keep it out of iCloud, save it to On My iPhone.").font(.footnote).foregroundStyle(look.soft)
        }
        .fileExporter(isPresented: $saving, document: saving ? BackupFile(app.backup) : nil, contentType: .blinkBackup, defaultFilename: "Blink \(Day(Date()).short)") { if case .failure = $0 { app.problem = "The backup couldn't be saved there." } }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.blinkBackup, .blinkProject, .data]) { if case .success(let u) = $0 { app.open(u) } }
    }
    private func row(_ name: String, _ tap: @escaping () -> Void) -> some View { Button(action: tap) { Text(name).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) }
    private func set(_ m: Int) { reminder = m; Task { let ok = await Reminder.set(m < 0 ? nil : m); refused = !ok; if !ok { reminder = -1 } } }
}

extension AppModel {
    /// Gives the widget its pictures for the next week, so it changes each day without Blink being opened.
    func glance() {
        guard Glance.folder != nil else { return }
        glancing?.cancel()
        glancing = Task(priority: .utility) {
            var out: [Glance.Page] = []; let today = Day(Date())
            for n in 0..<8 {
                if Task.isCancelled { return }
                let d = today.moved(n); guard let then = anniversaries(d).first(where: { $0.year < d.year }), let c = cuts(then).first, let i = await Pictures.shared.opening(c.pick, 700) else { continue }
                let lit = await Exposure.picture(i, c.light), size = CGSize(width: 680, height: 680), r = Rules.framed(lit.size.width, lit.size.height, into: 680, 680, c), f = UIGraphicsImageRendererFormat(); f.scale = 1
                let own = c.turn % 2 != 0 ? CGSize(width: r.h, height: r.w) : CGSize(width: r.w, height: r.h)
                let j = UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.75) { x in
                    x.cgContext.translateBy(x: r.x + r.w / 2, y: r.y + r.h / 2); x.cgContext.concatenate(c.stance)
                    lit.draw(in: CGRect(x: -own.width / 2, y: -own.height / 2, width: own.width, height: own.height))
                }
                out.append(Glance.Page(day: d.key, year: then.year, ago: d.year - then.year, words: about(then) ?? "", picture: j))
            }
            let g = Glance(look: look.rawValue, pages: out); if g != Glance.read() { g.write(); WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}
