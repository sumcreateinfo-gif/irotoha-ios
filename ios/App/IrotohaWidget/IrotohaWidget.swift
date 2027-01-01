import WidgetKit
import SwiftUI
import AppIntents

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

struct CalendarEntry: TimelineEntry {
    let date: Date
    let marks: CalendarMarks

    /// いまと、この先14日の0時
    static func days(_ marks: CalendarMarks) -> [CalendarEntry] {
        let now = Date()
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        return [CalendarEntry(date: now, marks: marks)] + (1...14).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { CalendarEntry(date: $0, marks: marks) }
        }
    }
}

/// ウィジェットの設定（iOS 17 から）：印を出すかどうかを、2つ別々に選ぶ
@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct CalendarOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "カレンダー"
    static var description = IntentDescription("カレンダーに付ける印を選びます。")
    @Parameter(title: "良い日（○）と悪い日（×）", default: true) var luck: Bool
    @Parameter(title: "誕生日（♥）", default: true) var birthday: Bool
}

@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct CalendarOptionsProvider: AppIntentTimelineProvider {
    private func marks(_ options: CalendarOptions) -> CalendarMarks { CalendarMarks.load().only(luck: options.luck, birthday: options.birthday) }
    func placeholder(in context: Context) -> CalendarEntry { CalendarEntry(date: Date(), marks: CalendarMarks()) }
    func snapshot(for configuration: CalendarOptions, in context: Context) async -> CalendarEntry { CalendarEntry(date: Date(), marks: marks(configuration)) }
    func timeline(for configuration: CalendarOptions, in context: Context) async -> Timeline<CalendarEntry> {
        Timeline(entries: CalendarEntry.days(marks(configuration)), policy: .atEnd)
    }
}

/// iOS 16：設定を出せないので、印なしのカレンダー
struct PlainCalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry { CalendarEntry(date: Date(), marks: CalendarMarks()) }
    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        completion(Timeline(entries: CalendarEntry.days(CalendarMarks()), policy: .atEnd))
    }
}

/// カレンダー（ロック画面の長方形だけ）。アプリをひらいていない日も、日付は進む
struct IrotohaCalendarWidget: Widget {
    private static let kind = "IrotohaCalendar"

    private func configuration() -> some WidgetConfiguration {
        if #available(iOS 17.0, iOSApplicationExtension 17.0, *) {
            return AppIntentConfiguration(kind: Self.kind, intent: CalendarOptions.self, provider: CalendarOptionsProvider()) { entry in
                LockCalendarWidgetView(date: entry.date, marks: entry.marks)
            }
        } else {
            return StaticConfiguration(kind: Self.kind, provider: PlainCalendarProvider()) { entry in
                LockCalendarWidgetView(date: entry.date, marks: entry.marks)
            }
        }
    }

    var body: some WidgetConfiguration {
        configuration()
            .configurationDisplayName("カレンダー")
            .description("今週と来週のカレンダーです。良い日と悪い日、誕生日の印は、入れるか選べます。")
            .supportedFamilies([.accessoryRectangular])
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
