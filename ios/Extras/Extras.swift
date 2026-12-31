import SwiftUI
import WidgetKit

struct Moment: TimelineEntry { let date: Date, page: Glance.Page?, look: Look }
struct Source: TimelineProvider {
    func placeholder(in: Context) -> Moment { Moment(date: Date(), page: nil, look: .wall) }
    func getSnapshot(in: Context, completion: @escaping (Moment) -> Void) { completion(moment(Date())) }
    func getTimeline(in: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let c = Calendar.current, start = c.startOfDay(for: Date())
        // A page for each of the next few days, each starting at midnight.
        let days = [Date()] + (1..<8).compactMap { c.date(byAdding: .day, value: $0, to: start) }
        completion(Timeline(entries: days.map(moment), policy: .atEnd))
    }
    private func moment(_ d: Date) -> Moment { let g = Glance.read(), k = Day(d).key; return Moment(date: d, page: g?.pages.first { $0.day == k }, look: g.flatMap { Look(rawValue: $0.look) } ?? .wall) }
}
struct GlanceView: View {
    @Environment(\.widgetFamily) private var family
    let moment: Moment
    var body: some View {
        let p = moment.page, l = moment.look
        if family == .accessoryRectangular {
            VStack(alignment: .leading) { if let p { Text(ago(p)).font(.headline); Text(p.words.isEmpty ? String(p.year) : "\(p.words), \(String(p.year))") } else { Text("Blink").font(.headline); Text("Film a second of today") } }.frame(maxWidth: .infinity, alignment: .leading)
        } else if let p, let i = UIImage(data: p.picture) {
            Color.clear.overlay { Image(uiImage: i).resizable().scaledToFill() }.clipped().overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) { Text(ago(p)).font(.headline); if !p.words.isEmpty { Text(p.words).font(.caption) } }.foregroundStyle(.white).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12)).padding(10)
            }.accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 4) { Text(moment.date.formatted(.dateTime.day())).font(.system(size: 52, weight: .semibold).width(.condensed)); Text("Film a second of today").font(.subheadline.weight(.medium)).foregroundStyle(l.soft) }.foregroundStyle(l.text).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(16)
        }
    }
    private func ago(_ p: Glance.Page) -> String { p.ago == 1 ? "A year ago" : "\(p.ago) years ago" }
}
@main struct Extras: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "rewind", provider: Source()) { m in GlanceView(moment: m).widgetURL(URL(string: "blink://rewind")).containerBackground(for: .widget) { m.look.bg } }
            .configurationDisplayName("On this day").description("The same date in an earlier year.").supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular]).contentMarginsDisabled()
    }
}
