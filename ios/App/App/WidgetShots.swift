#if targetEnvironment(simulator)
import SwiftUI
import WidgetKit
import UIKit

/// GitHub の Mac での見た目の確かめだけ（-widgetShots で起動したとき・実機とストアの build には入らない）。
/// 本物の絵を IrotohaArt の道で取り、ウィジェットの大きさごとに画像にして Documents/widget に置く
enum WidgetShots {
    static func runIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-widgetShots") else { return }
        let paths = ProcessInfo.processInfo.arguments.drop { $0 != "-widgetShots" }.dropFirst().prefix(4)
        guard paths.count == 4 else { return }
        let list = Array(paths)
        let items: [[String: Any]] = [
            ["k": "sp", "u": list[0], "m": "trim", "w": 620], ["k": "back", "u": list[1], "w": 512], ["k": "c17", "u": list[2], "w": 512],
            ["k": "sp_face", "u": list[0], "m": "face", "w": 480, "bg": "#D7E3A9"], ["k": "hk_face", "u": list[3], "m": "face", "w": 480, "r": 0.8]
        ]
        IrotohaArt.sync(items) { map in
            DispatchQueue.main.async { MainActor.assumeIsolated { draw(map) } }
        }
    }

    @MainActor private static func draw(_ map: [String: String]) {
        guard let art = IrotohaArt.folder, let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let out = documents.appendingPathComponent("widget", isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (key, name) in map {
            WidgetStore.shots[key] = UIImage(contentsOfFile: art.appendingPathComponent(name).path)
            if key.hasSuffix("_face") { try? FileManager.default.copyItem(at: art.appendingPathComponent(name), to: out.appendingPathComponent(key + ".jpg")) }
        }
        var line = DayLine(day: "2027-01-01", name: "カノレラ", color: "若草色", hex: "#C3D825", word: "ひらく", line: "深呼吸をひとつ。今日のはじまりです。",
                           cardNo: "17", cardWay: "hikari", cardTitle: "虹のしるべ",
                           cardRead: "雨のあとに虹がかかるような日。遠くの希望を信じて。どこまで行っても、帰る道はここにあります。", cardArt: "c17")
        let sizes: [(String, WidgetFamily, CGSize)] = [("s", .systemSmall, CGSize(width: 158, height: 158)), ("m", .systemMedium, CGSize(width: 338, height: 158)),
                                                       ("l", .systemLarge, CGSize(width: 338, height: 354)), ("s_mini", .systemSmall, CGSize(width: 141, height: 141)),
                                                       ("m_mini", .systemMedium, CGSize(width: 292, height: 141))]
        func save(_ name: String, _ family: WidgetFamily, _ size: CGSize, _ hour: Int, _ line: DayLine?) {
            let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
            let view = IrotohaWidgetView(family: family, date: date, line: line).shot
                .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 22))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            try? renderer.uiImage?.pngData()?.write(to: out.appendingPathComponent(name + ".png"))
        }
        for (name, family, size) in sizes {
            line.opened = false
            save(name + "_ura", family, size, 8, line)
            line.opened = true
            save(name + "_omote", family, size, 20, line)
        }
        line.opened = false
        save("s_yoru", .systemSmall, CGSize(width: 158, height: 158), 20, line)
        save("m_hiru", .systemMedium, CGSize(width: 338, height: 158), 13, line)
        save("s_kara", .systemSmall, CGSize(width: 158, height: 158), 8, nil)
        // ロック画面のカレンダー：塗りなし・はじめの濃さ・良い日だけ・誕生日だけ、小さい iPhone、明るい壁紙、2月28日（2月29日生まれ）
        let marks = CalendarMarks(good: ["2026-12-30", "2027-01-01", "2027-01-05", "2027-01-08"], bad: ["2026-12-28", "2027-01-03", "2027-01-09"], birth: ["01-05", "01-07", "02-29"])
        func cal(_ name: String, _ size: CGSize, _ ymd: [Int], _ shades: LockShades, light: Bool = false) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = TimeZone.current
            let date = gregorian.date(from: DateComponents(year: ymd[0], month: ymd[1], day: ymd[2], hour: 9)) ?? Date()
            let view = LockCalendarView(date: date, marks: marks, shades: shades).environment(\.colorScheme, light ? .light : .dark)
                .frame(width: size.width, height: size.height).padding(14)
                .background(light ? Color(red: 0.95, green: 0.87, blue: 0.9) : Color(red: 0.17, green: 0.19, blue: 0.33))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            try? renderer.uiImage?.pngData()?.write(to: out.appendingPathComponent("cal_" + name + ".png"))
        }
        let wide = CGSize(width: 172, height: 76), mini = CGSize(width: 157, height: 67)
        let basic = LockShades(good: 0.46, bad: 0.16, birth: 0.3)
        cal("1_nashi", wide, [2027, 1, 1], LockShades())
        cal("2_hajime", wide, [2027, 1, 1], basic)
        cal("3_yoihi", wide, [2027, 1, 1], LockShades(good: 0.46))
        cal("4_tanjobi", wide, [2027, 1, 1], LockShades(birth: 0.46))
        cal("5_mini", mini, [2027, 1, 1], basic)
        cal("6_akarui", wide, [2027, 1, 1], basic, light: true)
        cal("7_0228", mini, [2027, 2, 27], basic)
        // ホーム画面のカラー：はじめの色・土日も塗る・夜・6段の月・小さい iPhone・明るいラッキーカラー
        func color(_ name: String, _ family: WidgetFamily, _ size: CGSize, _ ymd: [Int], _ paint: CalendarPaint, dark: Bool = false) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = TimeZone.current
            let date = gregorian.date(from: DateComponents(year: ymd[0], month: ymd[1], day: ymd[2], hour: 9)) ?? Date()
            let busy = CalendarMarks(good: marks.good.union(["2027-01-19", "2027-01-23", "2027-01-25", "2027-05-05", "2027-05-31"]),
                                     bad: marks.bad.union(["2027-01-13", "2027-01-22", "2027-05-10"]), birth: ["01-05", "01-22", "05-31"])
            let view = ColorCalendarWidgetView.Shot(inner: ColorCalendarWidgetView(family: family, date: date, marks: busy, paint: paint)).environment(\.colorScheme, dark ? .dark : .light)
                .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 22))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            try? renderer.uiImage?.pngData()?.write(to: out.appendingPathComponent("color_" + name + ".png"))
        }
        let first = CalendarPaint(today: "#7ED957", good: "#FFC61A", bad: "#8FA6C4", birth: "#FF6FAE")
        var week = first
        week.saturday = "#3D82FF"; week.sunday = "#FF4D5E"; week.today = "#FFF7D6"
        let square = CGSize(width: 158, height: 158), tiny = CGSize(width: 141, height: 141)
        // 選べる9色とラッキーカラーの例を1列に
        color("0_zenshoku", .systemMedium, CGSize(width: 338, height: 158), [2027, 1, 1], CalendarPaint(today: "#C3D825", good: "#1FCB74", bad: "#9A63FF", birth: "#1FC3FF", saturday: "#FF8A1F", sunday: "#FF4D5E"))
        color("1_s", .systemSmall, square, [2027, 1, 15], first)
        color("2_s_donichi", .systemSmall, square, [2027, 1, 15], week)
        color("3_s_yoru", .systemSmall, square, [2027, 1, 15], first, dark: true)
        color("4_s_6dan", .systemSmall, tiny, [2027, 5, 31], first)
        color("5_m", .systemMedium, CGSize(width: 338, height: 158), [2027, 1, 1], first)
        color("6_m_yoru", .systemMedium, CGSize(width: 292, height: 141), [2027, 1, 1], week, dark: true)
        WidgetStore.shots = [:]
        save("m_enashi", .systemMedium, CGSize(width: 338, height: 158), 8, line)
        save("s_enashi", .systemSmall, CGSize(width: 158, height: 158), 8, line)
        try? Data("ok \(map.keys.sorted())".utf8).write(to: out.appendingPathComponent("done.txt"))
    }
}
#endif
