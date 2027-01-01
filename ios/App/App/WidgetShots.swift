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
        // カレンダー：ふつうの月・6段の月（2027年5月）・4段の月（2027年2月）・年をまたぐ週
        func cal(_ name: String, _ family: WidgetFamily, _ size: CGSize, _ ymdh: [Int], _ line: DayLine?) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = TimeZone.current
            let date = gregorian.date(from: DateComponents(year: ymdh[0], month: ymdh[1], day: ymdh[2], hour: ymdh[3])) ?? Date()
            let lock = family == .accessoryRectangular
            let view = CalendarWidgetView(family: family, date: date, line: line).shot
                .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: lock ? 0 : 22))
                .padding(lock ? 14 : 0).background(lock ? Color(red: 0.17, green: 0.19, blue: 0.33) : Color.clear)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            try? renderer.uiImage?.pngData()?.write(to: out.appendingPathComponent(name + ".png"))
        }
        let small = CGSize(width: 158, height: 158), smallMini = CGSize(width: 141, height: 141), medium = CGSize(width: 338, height: 158)
        cal("cal_lock", .accessoryRectangular, CGSize(width: 172, height: 76), [2027, 1, 1, 19], line)
        cal("cal_lock_mini", .accessoryRectangular, CGSize(width: 157, height: 67), [2027, 2, 28, 9], nil)
        cal("cal_s", .systemSmall, small, [2027, 1, 1, 8], line)
        cal("cal_s_6dan", .systemSmall, smallMini, [2027, 5, 31, 20], line)
        cal("cal_s_4dan", .systemSmall, small, [2027, 2, 14, 13], nil)
        cal("cal_m", .systemMedium, medium, [2027, 1, 1, 8], line)
        cal("cal_m_yoru", .systemMedium, CGSize(width: 292, height: 141), [2027, 5, 31, 20], line)
        WidgetStore.shots = [:]
        cal("cal_m_enashi", .systemMedium, medium, [2027, 1, 1, 8], nil)
        save("m_enashi", .systemMedium, CGSize(width: 338, height: 158), 8, line)
        save("s_enashi", .systemSmall, CGSize(width: 158, height: 158), 8, line)
        try? Data("ok \(map.keys.sorted())".utf8).write(to: out.appendingPathComponent("done.txt"))
    }
}
#endif
