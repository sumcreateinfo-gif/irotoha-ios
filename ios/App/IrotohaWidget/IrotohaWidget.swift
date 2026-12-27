import WidgetKit
import SwiftUI

/// 色と葉占いのウィジェット（ホーム画面の小・中、ロック画面の長方形・時計の上の1行）。
/// 押すと、アプリの「今日の運勢」がひらく（irotoha://today）。
/// ロック画面に出すのは、ラッキーカラーの名前と今日のことばだけ（日記・誕生日・相手の名前は、置き場にも入っていない）。
/// 出すのは、今日の精霊・ラッキーカラー・ひとこと。文は、アプリが端末の中の置き場（App Group）に書いた、この先の日々のもの。
/// ウィジェットは通信しない。アプリをひらいていない間に日が足りなくなったら、ひらく案内を出す

private let sharedGroup = "group.com.irotoha.app"
private let sharedDaysKey = "days"

struct DayLine: Hashable {
    var day: String
    var name: String
    var color: String
    var hex: String
    var word: String
    var line: String
}

struct IrotohaEntry: TimelineEntry {
    let date: Date
    let line: DayLine?
}

/// 端末の日付（西暦）。端末の暦が和暦でも、アプリが書いた日付（西暦）と合うようにする
private func dayKey(_ date: Date) -> String {
    var gregorian = Calendar(identifier: .gregorian)
    gregorian.timeZone = TimeZone.current
    let parts = gregorian.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

private func loadDays() -> [String: DayLine] {
    guard let store = UserDefaults(suiteName: sharedGroup),
          let data = store.data(forKey: sharedDaysKey),
          let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: String]] else { return [:] }
    var out: [String: DayLine] = [:]
    for row in rows {
        guard let day = row["d"] else { continue }
        out[day] = DayLine(day: day, name: row["name"] ?? "", color: row["color"] ?? "", hex: row["hex"] ?? "",
                           word: row["word"] ?? "", line: row["line"] ?? "")
    }
    return out
}

private let sampleLine = DayLine(day: "", name: "カンデリオ", color: "若草色", hex: "#C3D825", word: "ひらく", line: "深呼吸をひとつ。今日のはじまりです。")

struct IrotohaProvider: TimelineProvider {
    func placeholder(in context: Context) -> IrotohaEntry {
        IrotohaEntry(date: Date(), line: sampleLine)
    }

    func getSnapshot(in context: Context, completion: @escaping (IrotohaEntry) -> Void) {
        let now = Date()
        completion(IrotohaEntry(date: now, line: context.isPreview ? sampleLine : loadDays()[dayKey(now)]))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<IrotohaEntry>) -> Void) {
        let days = loadDays()
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.startOfDay(for: now)
        var entries: [IrotohaEntry] = [IrotohaEntry(date: now, line: days[dayKey(now)])]
        for offset in 1...7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            entries.append(IrotohaEntry(date: date, line: days[dayKey(date)]))
        }
        let next = calendar.date(byAdding: .day, value: 7, to: start) ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

private extension Color {
    /// "#RRGGBB" の色。読めないときは金
    init(hexText: String) {
        var text = hexText.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        if text.count == 6, Scanner(string: text).scanHexInt64(&value) {
            self.init(red: Double((value >> 16) & 0xFF) / 255.0, green: Double((value >> 8) & 0xFF) / 255.0, blue: Double(value & 0xFF) / 255.0)
        } else {
            self.init(red: 0.725, green: 0.592, blue: 0.290)
        }
    }
}

private let paper = Color(red: 0xF8 / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0)
private let ink = Color(red: 0x3B / 255.0, green: 0x3A / 255.0, blue: 0x33 / 255.0)
private let gold = Color(red: 0xB9 / 255.0, green: 0x97 / 255.0, blue: 0x4A / 255.0)

private func mincho(_ size: CGFloat, bold: Bool = false) -> Font {
    .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size)
}

private func dateText(_ date: Date) -> String {
    let parts = Calendar.current.dateComponents([.month, .day, .weekday], from: date)
    let week = ["日", "月", "火", "水", "木", "金", "土"]
    let index = max(1, min(7, parts.weekday ?? 1)) - 1
    return "\(parts.month ?? 1)月\(parts.day ?? 1)日（\(week[index])）"
}

/// ラッキーカラーの丸（金の細い輪つき）
private struct ColorDrop: View {
    let hex: String
    let size: CGFloat
    var body: some View {
        Circle()
            .fill(Color(hexText: hex))
            .frame(width: size, height: size)
            .overlay(Circle().stroke(gold, lineWidth: 1.5))
            .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1).padding(2.5))
    }
}

private struct EmptyBody: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("色と葉占い").font(mincho(13, bold: true)).foregroundColor(gold)
            Text("アプリをひらくと、\n今日の色がとどきます").font(mincho(13)).foregroundColor(ink)
                .multilineTextAlignment(.center).lineSpacing(3)
        }
    }
}

private struct SmallBody: View {
    let entry: IrotohaEntry
    var body: some View {
        if let line = entry.line {
            VStack(alignment: .leading, spacing: 5) {
                Text(dateText(entry.date)).font(mincho(11)).foregroundColor(gold)
                HStack(spacing: 8) {
                    ColorDrop(hex: line.hex, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ラッキーカラー").font(mincho(9)).foregroundColor(ink.opacity(0.7))
                        Text(line.color).font(mincho(15, bold: true)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                Spacer(minLength: 0)
                Text(line.name).font(mincho(12, bold: true)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
                Text(line.word.isEmpty ? line.line : "今日のことば「\(line.word)」")
                    .font(mincho(11)).foregroundColor(ink).lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            EmptyBody()
        }
    }
}

private struct MediumBody: View {
    let entry: IrotohaEntry
    var body: some View {
        if let line = entry.line {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 6) {
                    ColorDrop(hex: line.hex, size: 54)
                    Text(line.color).font(mincho(13, bold: true)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text("ラッキーカラー").font(mincho(9)).foregroundColor(ink.opacity(0.7))
                }
                .frame(width: 92)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(dateText(entry.date)).font(mincho(11)).foregroundColor(gold)
                        Spacer(minLength: 4)
                        if !line.word.isEmpty {
                            Text("「\(line.word)」").font(mincho(11)).foregroundColor(gold).lineLimit(1)
                        }
                    }
                    Text(line.name).font(mincho(15, bold: true)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
                    Text(line.line).font(mincho(12)).foregroundColor(ink).lineSpacing(3).lineLimit(4).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            EmptyBody()
        }
    }
}

/// ロック画面の長方形。色は付かないので、色の名前を字で出す
private struct LockRectBody: View {
    let entry: IrotohaEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let line = entry.line {
                Text("今日の色").font(.caption2).widgetAccentable()
                Text(line.color).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
                if !line.word.isEmpty {
                    Text("ことば「\(line.word)」").font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                Text("色と葉占い").font(.caption2).widgetAccentable()
                Text("アプリをひらくと、今日の色がとどきます").font(.caption).lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// ロック画面の時計の上の1行
private struct LockInlineBody: View {
    let entry: IrotohaEntry
    var body: some View {
        if let line = entry.line {
            Text("今日の色　\(line.color)")
        } else {
            Text("色と葉占い")
        }
    }
}

struct IrotohaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: IrotohaEntry

    private var onLock: Bool { family == .accessoryRectangular || family == .accessoryInline }

    @ViewBuilder private var content: some View {
        switch family {
        case .systemMedium: MediumBody(entry: entry)
        case .accessoryRectangular: LockRectBody(entry: entry)
        case .accessoryInline: LockInlineBody(entry: entry)
        default: SmallBody(entry: entry)
        }
    }

    @ViewBuilder private var framed: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { onLock ? Color.clear : paper }
        } else if onLock {
            content
        } else {
            content.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(paper)
        }
    }

    /// 押すと「今日の運勢」（アプリの側は、決まった名前だけを受ける）
    var body: some View {
        framed.widgetURL(URL(string: "irotoha://today"))
    }
}

@main
struct IrotohaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "IrotohaToday", provider: IrotohaProvider()) { entry in
            IrotohaWidgetView(entry: entry)
        }
        .configurationDisplayName("今日の色")
        .description("今日のラッキーカラーと、精霊からのひとことを出します。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
