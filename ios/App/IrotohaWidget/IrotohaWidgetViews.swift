import WidgetKit
import SwiftUI
import AppIntents

/// ウィジェットの中身（見た目・端末の中の置き場の読み書き・札をめくる動き）。
/// 出すのは、アプリが端末の中の置き場（App Group）に書いた、この先の日々のもの。ウィジェットは通信しない。
/// 札は、アプリの「今日の札」と同じ札（アプリの側が14日ぶんを先に決めて書く）。めくると、その日を控え（drawn）に残し、次にアプリをひらいたときに記録される。
/// ロック画面に出すのは、ラッキーカラーの名前と今日のことばだけ（日記・誕生日・相手の名前は、置き場にも入っていない）。
/// このファイルはアプリの側にも入れてある（札をめくる AppIntent を両方に置く決まりと、GitHub の Mac での見た目の確かめのため）

struct DayLine: Hashable {
    var day: String
    var name: String
    var color: String
    var hex: String
    var word: String
    var line: String
    // 今日の札
    var cardNo = ""
    var cardWay = ""
    var cardTitle = ""
    var cardRead = ""
    var cardArt = ""
    var opened = false

    var hasCard: Bool { !cardNo.isEmpty && !cardTitle.isEmpty }
}

enum WidgetStore {
    static let group = "group.com.irotoha.app"
    static let daysKey = "days"
    static let drawnKey = "drawn"
    static let artKey = "art"

    /// 端末の日付（西暦）。端末の暦が和暦でも、アプリが書いた日付（西暦）と合うようにする
    static func dayKey(_ date: Date) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone.current
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func rows(_ key: String) -> [[String: String]] {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: key) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: String]] ?? []
    }

    static func days() -> [String: DayLine] {
        let drawn = Dictionary(rows(drawnKey).compactMap { row in row["d"].map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
        var out: [String: DayLine] = [:]
        for row in rows(daysKey) {
            guard let day = row["d"] else { continue }
            var line = DayLine(day: day, name: row["name"] ?? "", color: row["color"] ?? "", hex: row["hex"] ?? "",
                               word: row["word"] ?? "", line: row["line"] ?? "")
            line.cardNo = row["ci"] ?? ""
            line.cardWay = row["cd"] ?? ""
            line.cardTitle = row["ct"] ?? ""
            line.cardRead = row["cr"] ?? ""
            line.cardArt = row["ck"] ?? ""
            line.opened = row["op"] == "1" || drawn[day] != nil
            out[day] = line
        }
        return out
    }

    /// 今日の札をめくった、と控える。もうめくった日・今日でない日・札の無い日は何もしない
    static func draw(_ day: String) {
        guard day == dayKey(Date()), let line = days()[day], line.hasCard, !line.opened else { return }
        var list = Array(rows(drawnKey).suffix(20))
        list.append(["d": day, "i": line.cardNo, "r": line.cardWay, "at": String(Int64(Date().timeIntervalSince1970 * 1000))])
        if let data = try? JSONSerialization.data(withJSONObject: list) { UserDefaults(suiteName: group)?.set(data, forKey: drawnKey) }
    }

    /// 絵の名前（sp＝精霊・back＝札の裏・c…＝札）から、置き場の絵。まだ届いていなければ nil
    static func picture(_ key: String) -> UIImage? {
        #if targetEnvironment(simulator)
        if let shot = shots[key] { return shot }
        #endif
        guard !key.isEmpty, let map = UserDefaults(suiteName: group)?.dictionary(forKey: artKey) as? [String: String], let name = map[key],
              name.range(of: "^[0-9a-f]{24}\\.(png|jpg)$", options: .regularExpression) != nil,
              let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return UIImage(contentsOfFile: base.appendingPathComponent("art/" + name).path)
    }
    #if targetEnvironment(simulator)
    static var shots: [String: UIImage] = [:]   // 見た目の確かめだけ
    #endif
}

/// 札の裏を押した：アプリをひらかずに、その場で表にする（iOS 17 から）
@available(iOS 17.0, iOSApplicationExtension 17.0, *)
struct DrawCardIntent: AppIntent {
    static var title: LocalizedStringResource = "今日の札をめくる"
    static var isDiscoverable: Bool = false
    @Parameter(title: "日") var day: String

    init() {}
    init(day: String) { self.day = day }

    func perform() async throws -> some IntentResult {
        WidgetStore.draw(day)
        WidgetCenter.shared.reloadAllTimelines()   // 大きさのちがうウィジェットも、同じ札に
        return .result()
    }
}

/// 時間で変わる地の色（朝 5時〜・昼 11時〜・夜 17時〜）
struct DayTone: Equatable {
    var top: Color
    var bottom: Color
    var ink: Color
    var gold: Color

    static let morning = DayTone(top: Color(rgb: 0xFBFAF4), bottom: Color(rgb: 0xE6EFC6), ink: Color(rgb: 0x3B3A33), gold: Color(rgb: 0x7A5F1F))
    static let noon = DayTone(top: Color(rgb: 0xFBFAF4), bottom: Color(rgb: 0xF6E7BE), ink: Color(rgb: 0x3B3A33), gold: Color(rgb: 0x7A5F1F))
    static let night = DayTone(top: Color(rgb: 0x2F3C54), bottom: Color(rgb: 0x53617B), ink: Color(rgb: 0xFBF7EA), gold: Color(rgb: 0xF1DDA6))

    static func at(_ date: Date) -> DayTone {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 17 || hour < 5 ? night : hour >= 11 ? noon : morning
    }

    var paper: LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

private let rim = Color(rgb: 0xB9974A)

private extension Color {
    init(rgb: UInt64) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255.0, green: Double((rgb >> 8) & 0xFF) / 255.0, blue: Double(rgb & 0xFF) / 255.0)
    }

    /// "#RRGGBB" の色。読めないときは金
    init(hexText: String) {
        var text = hexText.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        self.init(rgb: text.count == 6 && Scanner(string: text).scanHexInt64(&value) ? value : 0xB9974A)
    }
}

private func mincho(_ size: CGFloat, bold: Bool = false) -> Font {
    .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size)
}

private func dateText(_ date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone.current
    let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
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
            .overlay(Circle().stroke(rim, lineWidth: size > 24 ? 1.5 : 1))
    }
}

/// 絵。ホーム画面を1色に染める設定（iOS 18）のときも、絵はもとの色のまま
private struct Picture: View {
    let image: UIImage
    var body: some View {
        if #available(iOS 18.0, iOSApplicationExtension 18.0, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit()
        } else {
            Image(uiImage: image).resizable().scaledToFit()
        }
    }
}

/// 日付とラッキーカラー
private struct Heading: View {
    let date: Date
    let line: DayLine
    let tone: DayTone
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dateText(date)).font(mincho(11)).foregroundColor(tone.gold).lineLimit(1)
            HStack(spacing: 6) {
                ColorDrop(hex: line.hex, size: 14)
                Text(line.color).font(mincho(15, bold: true)).foregroundColor(tone.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("ラッキーカラー　\(line.color)")
        }
    }
}

/// 今日の札。裏のときは押すとめくれる（iOS 16 は、アプリの今日の札がひらく）
private struct CardFace: View {
    let line: DayLine
    var body: some View {
        if line.opened {
            face(WidgetStore.picture(line.cardArt)).accessibilityLabel("今日の札　\(line.cardTitle)")
        } else if #available(iOS 17.0, iOSApplicationExtension 17.0, *) {
            Button(intent: DrawCardIntent(day: line.day)) { face(WidgetStore.picture("back")) }
                .buttonStyle(.plain)
                .accessibilityLabel("今日の札をめくる")
        } else if let url = URL(string: "irotoha://fuda") {
            Link(destination: url) { face(WidgetStore.picture("back")) }.accessibilityLabel("今日の札をめくる")
        }
    }

    @ViewBuilder private func face(_ image: UIImage?) -> some View {
        if let image = image {
            Picture(image: image)
        } else {
            // 絵がまだ届いていない：地の色と名前だけの札
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(rgb: 0x24463A))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(rim, lineWidth: 1.5).padding(4))
                .overlay(Text(line.opened ? line.cardTitle : "今日の札").font(mincho(12, bold: true)).foregroundColor(Color(rgb: 0xF1DDA6))
                    .multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(10))
                .aspectRatio(288.0 / 512.0, contentMode: .fit)
        }
    }
}

private struct EmptyBody: View {
    let tone: DayTone
    var body: some View {
        VStack(spacing: 6) {
            Text("色と葉占い").font(mincho(13, bold: true)).foregroundColor(tone.gold)
            Text("アプリをひらくと、\n今日の色がとどきます").font(mincho(13)).foregroundColor(tone.ink)
                .multilineTextAlignment(.center).lineSpacing(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
    }
}

/// 札の名前の縦書き（小の幅では、横だと名前の途中で折れる）
private struct UprightTitle: View {
    let text: String
    let color: Color
    var body: some View {
        GeometryReader { area in
            let letters = Array(text)
            let size = min(16, area.size.height / (CGFloat(max(1, letters.count)) * 1.18))
            VStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { index in
                    Text(String(letters[index])).font(mincho(size, bold: true)).foregroundColor(color)
                        .rotationEffect(.degrees(letters[index] == "ー" ? 90 : 0))
                        .frame(height: size * 1.18)
                }
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .accessibilityHidden(true)   // 札のほうが名前を読む
    }
}

/// 小：精霊と今日の色。札をめくった日は、今日の札
private struct SmallBody: View {
    let date: Date
    let line: DayLine
    let tone: DayTone
    var body: some View {
        if line.opened && line.hasCard {
            HStack(alignment: .center, spacing: 0) {
                UprightTitle(text: line.cardTitle, color: tone.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
                CardFace(line: line)
            }
            .padding(12)
        } else {
            GeometryReader { area in
                ZStack(alignment: .topLeading) {
                    if let spirit = WidgetStore.picture("sp") {
                        // 頭から上半身が大きく見えるように、下を枠の外へ出す
                        Picture(image: spirit)
                            .frame(height: area.size.height * 1.08)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .offset(x: -area.size.width * 0.02, y: area.size.height * 0.31)
                            .accessibilityLabel(line.name)
                    } else {
                        VStack(alignment: .leading, spacing: 3) {
                            Spacer(minLength: 0)
                            Text(line.name).font(mincho(13, bold: true)).foregroundColor(tone.ink).lineLimit(1).minimumScaleFactor(0.7)
                            Text(line.word.isEmpty ? line.line : "今日のことば「\(line.word)」").font(mincho(11)).foregroundColor(tone.ink).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(14)
                    }
                    Heading(date: date, line: line, tone: tone).padding(.horizontal, 14).padding(.top, 13)
                }
            }
            .clipped()
        }
    }
}

/// 中：左に精霊か札の読み・右に札
private struct MediumBody: View {
    let date: Date
    let line: DayLine
    let tone: DayTone
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if line.opened && line.hasCard {
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日の札").font(mincho(11)).foregroundColor(tone.gold)
                    Text(line.cardTitle).font(mincho(16, bold: true)).foregroundColor(tone.ink).lineLimit(1).minimumScaleFactor(0.7)
                    Text(line.cardRead).font(mincho(12)).foregroundColor(tone.ink).lineSpacing(3).lineLimit(6).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.vertical, 14)
            } else {
                GeometryReader { area in
                    ZStack(alignment: .topLeading) {
                        if let spirit = WidgetStore.picture("sp") {
                            Picture(image: spirit)
                                .frame(height: area.size.height * 1.3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .offset(y: area.size.height * 0.1)
                                .accessibilityLabel(line.name)
                        } else {
                            Text(line.line).font(mincho(12)).foregroundColor(tone.ink).lineSpacing(3).lineLimit(4)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.bottom, 14)
                        }
                        Heading(date: date, line: line, tone: tone).padding(.top, 14)
                        if WidgetStore.picture("sp") != nil && !line.word.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("今日のことば").font(mincho(10)).foregroundColor(tone.gold)
                                Text(line.word).font(mincho(15, bold: true)).foregroundColor(tone.ink).lineLimit(1)
                            }
                            .padding(.bottom, 14)
                            .frame(width: area.size.width, height: area.size.height, alignment: .bottomLeading)   // 絵は枠より高いので、枠の高さで置く
                        }
                    }
                }
            }
            if line.hasCard { CardFace(line: line).padding(.vertical, 12) }
        }
        .padding(.horizontal, 16)
        .clipped()
    }
}

/// 大：上に日付と今日のことば、下に精霊（めくったあとは札の読み）と、大きな札
private struct LargeBody: View {
    let date: Date
    let line: DayLine
    let tone: DayTone
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Heading(date: date, line: line, tone: tone)
                Spacer(minLength: 8)
                if !line.word.isEmpty { Text("「\(line.word)」").font(mincho(14)).foregroundColor(tone.gold).lineLimit(1) }
            }
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    if line.opened && line.hasCard {
                        Text("今日の札").font(mincho(12)).foregroundColor(tone.gold)
                        Text(line.cardTitle).font(mincho(19, bold: true)).foregroundColor(tone.ink).lineLimit(2).minimumScaleFactor(0.7)
                        Text(line.cardRead).font(mincho(14)).foregroundColor(tone.ink).lineSpacing(5).minimumScaleFactor(0.75)
                    } else {
                        if let spirit = WidgetStore.picture("sp") {
                            Picture(image: spirit).frame(maxWidth: .infinity).accessibilityLabel(line.name)
                        }
                        Text(line.line).font(mincho(13)).foregroundColor(tone.ink).lineSpacing(3).lineLimit(3).minimumScaleFactor(0.8)
                            .layoutPriority(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if line.hasCard { CardFace(line: line) }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(16)
    }
}

/// ロック画面の長方形。色は付かないので、色の名前を字で出す
private struct LockRectBody: View {
    let line: DayLine?
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let line = line {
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

/// ロック画面の丸：今日の色の名前
private struct LockCircleBody: View {
    let line: DayLine?
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: "leaf.fill").font(.system(size: 11)).widgetAccentable()
                Text(line?.color ?? "色と葉").font(.system(size: 13, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.map { "今日の色　\($0.color)" } ?? "色と葉占い")
    }
}

struct IrotohaWidgetView: View {
    let family: WidgetFamily
    let date: Date
    let line: DayLine?

    private var tone: DayTone { DayTone.at(date) }
    private var onLock: Bool { family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular }

    @ViewBuilder var content: some View {
        switch family {
        case .accessoryRectangular: LockRectBody(line: line)
        case .accessoryCircular: LockCircleBody(line: line)
        case .accessoryInline: Text(line.map { "今日の色　\($0.color)" } ?? "色と葉占い")
        default:
            if let line = line {
                switch family {
                case .systemMedium: MediumBody(date: date, line: line, tone: tone)
                case .systemLarge: LargeBody(date: date, line: line, tone: tone)
                default: SmallBody(date: date, line: line, tone: tone)
                }
            } else {
                EmptyBody(tone: tone)
            }
        }
    }

    @ViewBuilder private var framed: some View {
        if #available(iOS 17.0, iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { if !onLock { tone.paper } }
        } else if onLock {
            content
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tone.paper)
        }
    }

    /// 札のほかの所を押すと「今日の運勢」（アプリの側は、決まった名前だけを受ける）
    var body: some View { framed.widgetURL(URL(string: "irotoha://today")) }

    #if targetEnvironment(simulator)
    var shot: some View { content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tone.paper) }
    #endif
}

// MARK: - カレンダー（ロック画面は今週と来週、ホーム画面は今月。月曜はじまり）

/// 日付の計算。端末の暦が和暦でも西暦で数える
enum CalendarDays {
    struct Cell: Hashable {
        var number: Int
        var isToday: Bool
        var isWeekend: Bool
    }

    static let week = ["月", "火", "水", "木", "金", "土", "日"]

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// 月曜を 0 とした曜日
    private static func column(_ date: Date) -> Int { (gregorian.component(.weekday, from: date) + 5) % 7 }

    /// 今週の月曜から2週間
    static func twoWeeks(_ today: Date) -> [[Cell?]] {
        let calendar = gregorian
        let start = calendar.startOfDay(for: today)
        let back = column(start)
        return (0..<2).map { row in
            (0..<7).map { column in
                guard let day = calendar.date(byAdding: .day, value: row * 7 + column - back, to: start) else { return nil }
                return Cell(number: calendar.component(.day, from: day), isToday: row == 0 && column == back, isWeekend: column > 4)
            }
        }
    }

    /// 今月（4〜6段）。ほかの月の日は空ける
    static func month(_ today: Date) -> [[Cell?]] {
        let calendar = gregorian
        guard let first = calendar.date(from: calendar.dateComponents([.year, .month], from: today)),
              let count = calendar.range(of: .day, in: .month, for: today)?.count else { return [] }
        let blank = column(first)
        let now = calendar.component(.day, from: today)
        return (0..<(blank + count + 6) / 7).map { row in
            (0..<7).map { column in
                let number = row * 7 + column - blank + 1
                return number >= 1 && number <= count ? Cell(number: number, isToday: number == now, isWeekend: column > 4) : nil
            }
        }
    }

    static func monthName(_ today: Date) -> String { "\(gregorian.component(.month, from: today))月" }
}

/// 曜日と日付の表。今日は塗って、数字をくりぬく（ロック画面やホーム画面が1色に染まる設定でも読める）
private struct CalendarGrid: View {
    let rows: [[CalendarDays.Cell?]]
    let ink: Color
    let size: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                    Text(CalendarDays.week[column]).font(.system(size: size * 0.92, weight: .semibold)).opacity(column > 4 ? 0.7 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        cell(rows[row][column]).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .foregroundColor(ink)
    }

    @ViewBuilder private func cell(_ day: CalendarDays.Cell?) -> some View {
        if let day = day {
            let number = Text("\(day.number)").font(.system(size: size, weight: day.isToday ? .bold : .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            if day.isToday {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.34).fill(ink).frame(width: size * 1.7, height: size * 1.32)
                    number.blendMode(.destinationOut)
                }
                .compositingGroup()
                .widgetAccentable()
            } else {
                number.opacity(day.isWeekend ? 0.7 : 1)
            }
        } else {
            Color.clear
        }
    }
}

/// 月の名前と、今日のラッキーカラー（まだ届いていない日は月の名前だけ）
private struct CalendarHeading: View {
    let date: Date
    let line: DayLine?
    let tone: DayTone
    var body: some View {
        HStack(spacing: 5) {
            Text(CalendarDays.monthName(date)).font(mincho(15, bold: true)).foregroundColor(tone.ink).fixedSize()
            Spacer(minLength: 4)
            if let line = line, !line.color.isEmpty {
                ColorDrop(hex: line.hex, size: 11)
                Text(line.color).font(mincho(11)).foregroundColor(tone.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct CalendarWidgetView: View {
    let family: WidgetFamily
    let date: Date
    let line: DayLine?

    private var tone: DayTone { DayTone.at(date) }
    private var onLock: Bool { family == .accessoryRectangular }

    private var monthBody: some View {
        GeometryReader { area in
            VStack(spacing: 3) {
                CalendarHeading(date: date, line: line, tone: tone)
                CalendarGrid(rows: CalendarDays.month(date), ink: tone.ink, size: min(11, area.size.height / 12.4))
            }
        }
    }

    @ViewBuilder var content: some View {
        switch family {
        case .accessoryRectangular:
            GeometryReader { area in
                CalendarGrid(rows: CalendarDays.twoWeeks(date), ink: .primary, size: min(14, area.size.height / 4.9))
            }
        case .systemMedium:
            HStack(spacing: 10) {
                GeometryReader { area in
                    if let spirit = WidgetStore.picture("sp") {
                        Picture(image: spirit)
                            .frame(height: area.size.height * 1.22)
                            .frame(width: area.size.width, height: area.size.height, alignment: .top)
                            .offset(y: area.size.height * 0.06)
                            .accessibilityLabel(line?.name ?? "")
                    } else {
                        Text(line?.line ?? "アプリをひらくと、\n精霊がここに来ます").font(mincho(12)).foregroundColor(tone.ink).lineSpacing(3)
                            .multilineTextAlignment(.center).lineLimit(5)
                            .frame(width: area.size.width, height: area.size.height)
                    }
                }
                .frame(maxWidth: 112)   // 残りはカレンダー
                monthBody.frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .padding(.horizontal, 14)
            .clipped()
        default:
            monthBody.padding(.horizontal, 9).padding(.vertical, 11)
        }
    }

    @ViewBuilder private var framed: some View {
        if #available(iOS 17.0, iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { if !onLock { tone.paper } }
        } else if onLock {
            content
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tone.paper)
        }
    }

    var body: some View {
        framed
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("カレンダー　今日は\(dateText(date))")
            .widgetURL(URL(string: "irotoha://today"))
    }

    #if targetEnvironment(simulator)
    @ViewBuilder var shot: some View {
        if onLock {
            content.environment(\.colorScheme, .dark)
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tone.paper)
        }
    }
    #endif
}
