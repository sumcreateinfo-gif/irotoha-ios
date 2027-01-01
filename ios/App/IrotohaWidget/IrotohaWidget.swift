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
        IrotohaColorCalendarWidget()
    }
}

struct CalendarEntry: TimelineEntry {
    let date: Date
    let marks: CalendarMarks
    var shades = LockShades()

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

/// ロック画面の塗りの濃さ
@available(iOS 17.0, iOSApplicationExtension 17.0, *)
enum CalendarShade: String, AppEnum {
    case none, light, middle, deep

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "濃さ"
    static var caseDisplayRepresentations: [CalendarShade: DisplayRepresentation] = [.none: "なし", .light: "うすい", .middle: "ふつう", .deep: "こい"]

    var level: Double {
        switch self {
        case .none: return 0
        case .light: return 0.16
        case .middle: return 0.3
        case .deep: return 0.46
        }
    }
}

/// ウィジェットの設定（iOS 17 から）：数字のうしろの塗りを、1つずつ選ぶ
@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct CalendarOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "カレンダー"
    static var description = IntentDescription("数字のうしろの塗りの濃さを選びます。")
    @Parameter(title: "良い日", default: .deep) var good: CalendarShade
    @Parameter(title: "悪い日", default: .light) var bad: CalendarShade
    @Parameter(title: "誕生日", default: .middle) var birth: CalendarShade
}

@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct CalendarOptionsProvider: AppIntentTimelineProvider {
    private func entries(_ options: CalendarOptions) -> [CalendarEntry] {
        let shades = LockShades(good: options.good.level, bad: options.bad.level, birth: options.birth.level)
        return CalendarEntry.days(CalendarMarks.load()).map { CalendarEntry(date: $0.date, marks: $0.marks, shades: shades) }
    }
    func placeholder(in context: Context) -> CalendarEntry { CalendarEntry(date: Date(), marks: CalendarMarks()) }
    func snapshot(for configuration: CalendarOptions, in context: Context) async -> CalendarEntry { entries(configuration)[0] }
    func timeline(for configuration: CalendarOptions, in context: Context) async -> Timeline<CalendarEntry> {
        Timeline(entries: entries(configuration), policy: .atEnd)
    }
}

/// iOS 16：設定を出せないので、塗りなしのカレンダー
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
                LockCalendarWidgetView(date: entry.date, marks: entry.marks, shades: entry.shades)
            }
        } else {
            return StaticConfiguration(kind: Self.kind, provider: PlainCalendarProvider()) { entry in
                LockCalendarWidgetView(date: entry.date, marks: entry.marks, shades: entry.shades)
            }
        }
    }

    var body: some WidgetConfiguration {
        configuration()
            .configurationDisplayName("カレンダー")
            .description("今週と来週のカレンダーです。良い日・悪い日・誕生日を塗る濃さを選べます。")
            .supportedFamilies([.accessoryRectangular])
            .contentMarginsDisabled()
    }
}

// MARK: - ホーム画面のカラーのカレンダー

struct ColorCalendarEntry: TimelineEntry {
    let date: Date
    let marks: CalendarMarks
    let paint: CalendarPaint

    static let basic = CalendarPaint(today: "#7ED957", good: "#FFC61A", bad: "#8FA6C4", birth: "#FF6FAE")
}

/// 設定で選べる色
@available(iOS 17.0, iOSApplicationExtension 17.0, *)
enum CalendarColor: String, AppEnum {
    case none, lucky, gold, red, pink, orange, green, sky, blue, purple, gray

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "色"
    static var caseDisplayRepresentations: [CalendarColor: DisplayRepresentation] = [
        .none: "なし", .lucky: "今日のラッキーカラー", .gold: "金", .red: "赤", .pink: "ピンク", .orange: "オレンジ",
        .green: "緑", .sky: "水色", .blue: "青", .purple: "紫", .gray: "グレー"
    ]

    func hex(_ lucky: String?) -> String? {
        switch self {
        case .none: return nil
        case .lucky: return lucky ?? "#7ED957"   // まだ届いていない日は緑
        case .gold: return "#FFC61A"
        case .red: return "#FF4D5E"
        case .pink: return "#FF6FAE"
        case .orange: return "#FF8A1F"
        case .green: return "#1FCB74"
        case .sky: return "#1FC3FF"
        case .blue: return "#3D82FF"
        case .purple: return "#9A63FF"
        case .gray: return "#8FA6C4"
        }
    }
}

@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct ColorCalendarOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "カラーのカレンダー"
    static var description = IntentDescription("何を何色にするかを選びます。")
    @Parameter(title: "今日", default: .lucky) var today: CalendarColor
    @Parameter(title: "良い日", default: .gold) var good: CalendarColor
    @Parameter(title: "悪い日", default: .gray) var bad: CalendarColor
    @Parameter(title: "誕生日", default: .pink) var birth: CalendarColor
    @Parameter(title: "土曜日", default: .none) var saturday: CalendarColor
    @Parameter(title: "日曜日", default: .none) var sunday: CalendarColor

    func paint(_ lucky: String?) -> CalendarPaint {
        CalendarPaint(today: today.hex(lucky), good: good.hex(lucky), bad: bad.hex(lucky), birth: birth.hex(lucky),
                      saturday: saturday.hex(lucky), sunday: sunday.hex(lucky))
    }
}

@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct ColorCalendarProvider: AppIntentTimelineProvider {
    private func entries(_ options: ColorCalendarOptions) -> [ColorCalendarEntry] {
        let lines = WidgetStore.days()
        return CalendarEntry.days(CalendarMarks.load()).map { entry in
            let hex = lines[WidgetStore.dayKey(entry.date)]?.hex
            return ColorCalendarEntry(date: entry.date, marks: entry.marks, paint: options.paint(hex?.isEmpty == false ? hex : nil))
        }
    }
    func placeholder(in context: Context) -> ColorCalendarEntry { ColorCalendarEntry(date: Date(), marks: CalendarMarks(), paint: ColorCalendarEntry.basic) }
    func snapshot(for configuration: ColorCalendarOptions, in context: Context) async -> ColorCalendarEntry { entries(configuration)[0] }
    func timeline(for configuration: ColorCalendarOptions, in context: Context) async -> Timeline<ColorCalendarEntry> {
        Timeline(entries: entries(configuration), policy: .atEnd)
    }
}

/// iOS 16：設定を出せないので、はじめの色
struct BasicColorCalendarProvider: TimelineProvider {
    private var entries: [ColorCalendarEntry] {
        CalendarEntry.days(CalendarMarks.load()).map { ColorCalendarEntry(date: $0.date, marks: $0.marks, paint: ColorCalendarEntry.basic) }
    }
    func placeholder(in context: Context) -> ColorCalendarEntry { ColorCalendarEntry(date: Date(), marks: CalendarMarks(), paint: ColorCalendarEntry.basic) }
    func getSnapshot(in context: Context, completion: @escaping (ColorCalendarEntry) -> Void) { completion(entries[0]) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ColorCalendarEntry>) -> Void) { completion(Timeline(entries: entries, policy: .atEnd)) }
}

private struct ColorCalendarEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ColorCalendarEntry
    var body: some View { ColorCalendarWidgetView(family: family, date: entry.date, marks: entry.marks, paint: entry.paint) }
}

struct IrotohaColorCalendarWidget: Widget {
    private static let kind = "IrotohaColorCalendar"

    private func configuration() -> some WidgetConfiguration {
        if #available(iOS 17.0, iOSApplicationExtension 17.0, *) {
            return AppIntentConfiguration(kind: Self.kind, intent: ColorCalendarOptions.self, provider: ColorCalendarProvider()) { ColorCalendarEntryView(entry: $0) }
        } else {
            return StaticConfiguration(kind: Self.kind, provider: BasicColorCalendarProvider()) { ColorCalendarEntryView(entry: $0) }
        }
    }

    var body: some WidgetConfiguration {
        configuration()
            .configurationDisplayName("カラーのカレンダー")
            .description("今日・良い日・悪い日・誕生日に色が付きます。色は1つずつ選べます。")
            .supportedFamilies([.systemSmall, .systemMedium])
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
