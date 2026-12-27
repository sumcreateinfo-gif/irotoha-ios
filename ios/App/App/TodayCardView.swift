import SwiftUI

/// 読みこめないとき（電波が無い・サーバーに届かない）に出す「今日の色」の札。
/// 出すのは、アプリが端末の中の置き場（App Group）に書いておいた今日の分だけ（精霊の名前・ラッキーカラー・今日のことば・ひとこと）。
/// 通信はしない。日記・誕生日・相手の名前は、置き場に入っていないので出ない

struct TodayColor: Equatable {
    var name: String
    var color: String
    var hex: String
    var word: String
    var line: String
}

enum TodayStore {
    /// 端末の日付（西暦・端末の時刻）。Web の側の日付の決め方と同じ
    static func dayKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func dateText(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
        let week = ["日", "月", "火", "水", "木", "金", "土"]
        let index = max(1, min(7, parts.weekday ?? 1)) - 1
        return "\(parts.month ?? 1)月\(parts.day ?? 1)日（\(week[index])）"
    }

    /// その日の分。無い・色が読めないときは nil（前の日の分を「今日」として出さない）
    static func load(for date: Date) -> TodayColor? {
        guard let store = UserDefaults(suiteName: IrotohaShared.group),
              let data = store.data(forKey: IrotohaShared.daysKey),
              let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: String]] else { return nil }
        let key = dayKey(date)
        guard let row = rows.first(where: { $0["d"] == key }),
              let hex = row["hex"], hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil,
              let color = row["color"], !color.isEmpty else { return nil }
        return TodayColor(name: String((row["name"] ?? "").prefix(40)), color: String(color.prefix(40)), hex: hex,
                          word: String((row["word"] ?? "").prefix(40)), line: String((row["line"] ?? "").prefix(120)))
    }
}

final class TodayCardState: ObservableObject {
    @Published var date = Date()
    @Published var today: TodayColor?
    @Published var loading = false
    @Published var failed = false
    var onReload: (() -> Void)?

    func refresh() {
        date = Date()
        today = TodayStore.load(for: date)
    }
}

private let cardPaper = Color(red: 0xF8 / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0)
private let cardInk = Color(red: 0x3B / 255.0, green: 0x3A / 255.0, blue: 0x33 / 255.0)
private let cardGold = Color(red: 0xB9 / 255.0, green: 0x97 / 255.0, blue: 0x4A / 255.0)

private func cardMincho(_ size: CGFloat, bold: Bool = false) -> Font {
    .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size)
}

private func cardColor(_ hexText: String) -> Color {
    var text = hexText
    if text.hasPrefix("#") { text.removeFirst() }
    var value: UInt64 = 0
    guard text.count == 6, Scanner(string: text).scanHexInt64(&value) else { return cardGold }
    return Color(red: Double((value >> 16) & 0xFF) / 255.0, green: Double((value >> 8) & 0xFF) / 255.0, blue: Double(value & 0xFF) / 255.0)
}

struct TodayCardView: View {
    @ObservedObject var state: TodayCardState

    var body: some View {
        ZStack {
            cardPaper.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Text("色と葉占い").font(cardMincho(15, bold: true)).foregroundColor(cardGold)
                    if let today = state.today {
                        card(today)
                        Text("いまは読みこめないため、この端末に保存してある今日の色を出しています。占いの全文と記録は、つながる場所でひらけます。")
                            .font(cardMincho(13)).foregroundColor(cardInk.opacity(0.8)).lineSpacing(5)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("いまは読みこめませんでした。\nつながる場所で、もう一度読み込んでください。")
                            .font(cardMincho(16)).foregroundColor(cardInk).lineSpacing(7)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 40)
                    }
                    if state.failed && !state.loading {
                        Text("まだ、つながりませんでした。")
                            .font(cardMincho(13)).foregroundColor(cardInk.opacity(0.8))
                    }
                    Button(action: { state.onReload?() }) {
                        HStack(spacing: 8) {
                            if state.loading { ProgressView() }
                            Text(state.loading ? "読み込んでいます" : "もう一度読み込む")
                                .font(cardMincho(16, bold: true)).foregroundColor(cardInk)
                        }
                        .padding(.horizontal, 32).padding(.vertical, 14)
                        .frame(minWidth: 220, minHeight: 48)
                        .background(Capsule().fill(Color.white))
                        .overlay(Capsule().stroke(cardGold, lineWidth: 1.5))
                    }
                    .disabled(state.loading)
                }
                .padding(.horizontal, 24).padding(.vertical, 32)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func card(_ today: TodayColor) -> some View {
        VStack(spacing: 14) {
            Text(TodayStore.dateText(state.date)).font(cardMincho(14)).foregroundColor(cardGold)
            Text("今日の色").font(cardMincho(13)).foregroundColor(cardInk.opacity(0.7))
            Circle()
                .fill(cardColor(today.hex))
                .frame(width: 104, height: 104)
                .overlay(Circle().stroke(cardGold, lineWidth: 2))
                .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1.5).padding(4))
                .accessibilityHidden(true)
            Text(today.color).font(cardMincho(26, bold: true)).foregroundColor(cardInk)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("ラッキーカラー").font(cardMincho(11)).foregroundColor(cardInk.opacity(0.7))
            Rectangle().fill(cardGold.opacity(0.5)).frame(width: 56, height: 1).padding(.vertical, 2)
            if !today.name.isEmpty {
                Text(today.name).font(cardMincho(17, bold: true)).foregroundColor(cardInk)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            if !today.word.isEmpty {
                Text("今日のことば「\(today.word)」").font(cardMincho(15)).foregroundColor(cardGold)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            if !today.line.isEmpty {
                Text(today.line).font(cardMincho(15)).foregroundColor(cardInk).lineSpacing(6)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(cardGold, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
    }
}
