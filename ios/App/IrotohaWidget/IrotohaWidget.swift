import WidgetKit
import SwiftUI

/// 色と葉占いのウィジェット（ホーム画面の小・中・大、ロック画面の長方形・丸・時計の上の1行）。見た目と札をめくる動きは IrotohaWidgetViews.swift

struct IrotohaEntry: TimelineEntry {
    let date: Date
    let line: DayLine?
}

private let sampleLine = DayLine(day: "", name: "カンデリオ", color: "若草色", hex: "#C3D825", word: "ひらく", line: "深呼吸をひとつ。今日のはじまりです。",
                                 cardNo: "17", cardWay: "hikari", cardTitle: "虹のしるべ", cardRead: "雨のあとに虹がかかるような日。遠くの希望を信じて。")

struct IrotohaProvider: TimelineProvider {
    func placeholder(in context: Context) -> IrotohaEntry {
        IrotohaEntry(date: Date(), line: sampleLine)
    }

    func getSnapshot(in context: Context, completion: @escaping (IrotohaEntry) -> Void) {
        let now = Date()
        let today = WidgetStore.days()[WidgetStore.dayKey(now)]
        completion(IrotohaEntry(date: now, line: context.isPreview ? today ?? sampleLine : today))
    }

    /// 今日から3日ぶん。0時に日が変わり、5時・11時・17時に地の色が変わる
    func getTimeline(in context: Context, completion: @escaping (Timeline<IrotohaEntry>) -> Void) {
        let days = WidgetStore.days()
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.startOfDay(for: now)
        var entries: [IrotohaEntry] = [IrotohaEntry(date: now, line: days[WidgetStore.dayKey(now)])]
        for offset in 0..<3 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            for hour in [0, 5, 11, 17] {
                guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), date > now else { continue }
                entries.append(IrotohaEntry(date: date, line: days[WidgetStore.dayKey(date)]))
            }
        }
        let next = calendar.date(byAdding: .day, value: 3, to: start) ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

private struct EntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: IrotohaEntry
    var body: some View { IrotohaWidgetView(family: family, date: entry.date, line: entry.line) }
}

@main
struct IrotohaWidgets: WidgetBundle {
    var body: some Widget {
        IrotohaWidget()
        IrotohaCalendarWidget()
    }
}

private struct CalendarEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: IrotohaEntry
    var body: some View { CalendarWidgetView(family: family, date: entry.date, line: entry.line) }
}

/// カレンダー（ロック画面の長方形＝今週と来週・ホーム画面の小と中＝今月）。アプリをひらいていない日も、日付は進む
struct IrotohaCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "IrotohaCalendar", provider: IrotohaProvider()) { entry in
            CalendarEntryView(entry: entry)
        }
        .configurationDisplayName("カレンダー")
        .description("ロック画面には今週と来週、ホーム画面には今月のカレンダーを出します。")
        .supportedFamilies([.accessoryRectangular, .systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct IrotohaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "IrotohaToday", provider: IrotohaProvider()) { entry in
            EntryView(entry: entry)
        }
        .configurationDisplayName("今日の色と札")
        .description("あなたの精霊と、今日のラッキーカラー、今日の札を出します。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .contentMarginsDisabled()
    }
}
