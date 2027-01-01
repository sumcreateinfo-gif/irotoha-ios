import Foundation
import UIKit
import WebKit
import SafariServices
import WidgetKit
import Photos
import AVFoundation
import StoreKit
import SwiftUI
import Capacitor

/// アプリとウィジェットで分け合う置き場（App Group）。端末の中だけにあり、どこにも送らない
enum IrotohaShared {
    static let group = "group.com.irotoha.app"
    static let daysKey = "days"
    static let drawnKey = "drawn"   // ウィジェットでめくった札の控え（IrotohaWidgetViews.swift の WidgetStore が書く）
}

/// 時計のうしろの帯の色。映している画面のいちばん上の2ポイントを写しに取り、その色に合わせる（色は端末の中で使うだけ）。
/// 見るのは、Web の側から知らせが来たとき（IrotohaPlugin の bar）と、読みこみの間・終わり（CapacitorView.swift）。
/// 暗い色のときは、時計・電池の字を白くする。読みこめないときは、はじめの色（#F8F7F2）
final class IrotohaBar: ObservableObject {
    struct Tone: Equatable {
        var red: Double, green: Double, blue: Double
        static let base = Tone(red: 0xF8 / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0)
    }
    static let shared = IrotohaBar()
    @Published private(set) var tone = Tone.base
    private var busy = false
    private var again = false

    var color: Color { Color(red: tone.red, green: tone.green, blue: tone.blue) }

    /// 白い字と黒い字の、読みやすいほうを選ぶ（WCAG の明るさ。0.179 で白と黒の差が同じになる）
    var isDark: Bool {
        func lin(_ value: Double) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(tone.red) + 0.7152 * lin(tone.green) + 0.0722 * lin(tone.blue) < 0.179
    }

    func reset() { if tone != .base { tone = .base } }

    /// 画面のいちばん上の色を見る（main で呼ぶ）。写しを取っている間に来た分は、終わってから1回にまとめる
    func look(_ webView: WKWebView?) {
        guard let webView = webView, webView.window != nil, webView.bounds.width > 0 else { return }
        if busy { again = true; return }
        busy = true
        let setting = WKSnapshotConfiguration()
        setting.rect = CGRect(x: 0, y: 0, width: webView.bounds.width, height: 2)
        setting.afterScreenUpdates = false
        webView.takeSnapshot(with: setting) { [weak self, weak webView] image, _ in
            guard let self = self else { return }
            if let next = image?.cgImage.flatMap(Self.middle), next != self.tone { self.tone = next }
            self.busy = false
            if self.again { self.again = false; self.look(webView) }
        }
    }

    /// 横に32か所の色を取り、まん中の値にする（字や小さな飾りが上に重なっていても、地の色になる）
    static func middle(_ image: CGImage) -> Tone? {
        let count = 32
        var data = [UInt8](repeating: 0, count: count * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: count, height: 1, bitsPerComponent: 8, bytesPerRow: count * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: count, height: 1))
            return true
        }
        guard drawn else { return nil }
        let solid = (0..<count).filter { data[$0 * 4 + 3] > 250 }
        guard solid.count > count / 2 else { return nil }   // まだ何も描かれていない
        func mid(_ channel: Int) -> Double { Double(solid.map { data[$0 * 4 + channel] }.sorted()[solid.count / 2]) / 255.0 }
        return Tone(red: mid(0), green: mid(1), blue: mid(2))
    }
}

/// 色と葉占いのアプリだけの機能。
/// ・ウィジェットに出す「この先の日々の文」を、端末の中の置き場に書く（widget）
/// ・ロック画面のカレンダーに付ける印の日を書く（cal）
/// ・アプリの画面でないページ（読みもの・LP など）は、アプリの中の Safari の画面でひらく（shouldOverrideLoad・openWeb）
/// ・ウィジェット・アイコン長押しのメニューからの行き先を、Web の側へ渡す（route）
/// ・札や待ち受けの画像を、共有の画面を出さずに写真へ入れる（savePhoto）
/// ・Apple の評価の窓をお願いする（review）
/// ・時計のうしろの帯を、画面の上の色に合わせる（bar）
/// ・曲を聞いている間だけ、画面を消しても音が流れるようにする（listen）
/// ・精霊ごとの振動・誕生シーンの鼓動（haptic・hapticStop）
/// ・ウィジェットとお知らせの絵をそろえる（art・noticeArt）、ウィジェットでめくった札を Web の側へ渡す（drawn）
@objc(IrotohaPlugin)
public class IrotohaPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "IrotohaPlugin"
    public let jsName = "Irotoha"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "widget", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openWeb", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "route", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "savePhoto", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "review", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "listen", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "player", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "haptic", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "hapticStop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "art", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "noticeArt", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "drawn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cal", returnType: CAPPluginReturnPromise)
    ]
    private var routeObserver: NSObjectProtocol?

    /// ウィジェット・アイコン長押しのメニューから行き先が届いたら、Web の側へ「届いた」とだけ知らせる（名前は route で受けとる）
    override public func load() {
        IrotohaPlayer.shared.emit = { [weak self] data in self?.notifyListeners("player", data: data) }
        routeObserver = NotificationCenter.default.addObserver(forName: IrotohaRoute.arrived, object: nil, queue: .main) { [weak self] _ in
            self?.notifyListeners("route", data: [:])
        }
    }

    deinit {
        if let routeObserver = routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    /// 覚えている行き先（today・iro・fuda）を1回だけ渡す。無ければ name は ""
    @objc func route(_ call: CAPPluginCall) {
        DispatchQueue.main.async { call.resolve(["name": IrotohaRoute.take()]) }
    }

    /// アプリの画面として、そのまま中でひらく道（色と葉占いの住所の中で）。
    /// 規約・プライバシーポリシー・特定商取引法の表記・確率の表・買った本・ログインの道は、中で読めるままにする
    private static let appHosts: Set<String> = ["irotoha.com", "www.irotoha.com"]
    private static let keepPrefixes = ["/terms", "/privacy", "/tokusho", "/odds", "/paid/", "/api/", "/__/"]

    static func staysInApp(path: String) -> Bool {
        if path.isEmpty || path == "/" || path == "/index.html" { return true }
        return keepPrefixes.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }

    /// ウィジェットに出す文を書く。days は [{ d: "2026-12-25", name, color, hex, word, line, … }] を14日ぶんまで。
    /// 今日の札：ci＝札の番号・cd＝向き・ct＝札の名前・cr＝読み・ck＝絵の名前（art の k）・op＝"1" はアプリでもうひいた日
    @objc func widget(_ call: CAPPluginCall) {
        guard let store = UserDefaults(suiteName: IrotohaShared.group) else {
            call.resolve(["ok": false])
            return
        }
        let raw = call.getArray("days", JSObject.self) ?? []
        var days: [[String: String]] = []
        for item in raw.prefix(31) {
            guard let day = item["d"] as? String, day.count == 10 else { continue }
            var row: [String: String] = ["d": day]
            for key in ["name", "color", "hex", "word", "line", "ci", "cd", "ct", "ck", "op"] {
                if let text = item[key] as? String { row[key] = String(text.prefix(120)) }
            }
            if let text = item["cr"] as? String { row["cr"] = String(text.prefix(300)) }
            days.append(row)
        }
        if days.isEmpty {
            store.removeObject(forKey: IrotohaShared.daysKey)
            store.removeObject(forKey: IrotohaShared.drawnKey)   // 記録を消した人の、めくった控えも残さない
        } else if let data = try? JSONSerialization.data(withJSONObject: days) {
            store.set(data, forKey: IrotohaShared.daysKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve(["ok": true])
    }

    /// ロック画面のカレンダーの印。good・bad は "2027-01-02" の並び、birth は誕生日の "01-05" の並び（名前は受けとらない）。
    /// 3つとも空なら、置き場から消す
    @objc func cal(_ call: CAPPluginCall) {
        guard let store = UserDefaults(suiteName: IrotohaShared.group) else {
            call.resolve(["ok": false])
            return
        }
        func list(_ key: String, _ form: String, _ most: Int) -> [String] {
            Array((call.getArray(key, String.self) ?? []).filter { $0.range(of: form, options: .regularExpression) != nil }.prefix(most))
        }
        let day = "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"
        let marks = ["good": list("good", day, 400), "bad": list("bad", day, 400), "birth": list("birth", "^[0-9]{2}-[0-9]{2}$", 120)]
        if marks.values.allSatisfy({ $0.isEmpty }) {
            store.removeObject(forKey: CalendarMarks.key)
        } else if let data = try? JSONSerialization.data(withJSONObject: marks) {
            store.set(data, forKey: CalendarMarks.key)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "IrotohaCalendar")
        WidgetCenter.shared.reloadTimelines(ofKind: "IrotohaColorCalendar")
        call.resolve(["ok": true])
    }

    /// 画像（PNG・JPEG を base64 にした字）を、写真に入れる。写真を読む許可は求めない（追加だけ）。
    /// 返すのは ok と、だめだったわけ（denied＝許可されていない・failed＝入れられなかった）
    @objc func savePhoto(_ call: CAPPluginCall) {
        guard let text = call.getString("data"), text.count <= 40_000_000,
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              UIImage(data: data) != nil else {
            call.reject("data")
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                call.resolve(["ok": false, "why": "denied"])
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }, completionHandler: { done, _ in
                call.resolve(["ok": done, "why": done ? "" : "failed"])
            })
        }
    }

    /// Apple の評価の窓をお願いする。出すかどうかは Apple が決める（1人に年3回まで）。出たか・評価されたかは、アプリからは分からない。
    /// 返す ok は「お願いした」という意味だけ
    @objc func review(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard UIApplication.shared.applicationState == .active,
                  let scene = self.bridge?.viewController?.view.window?.windowScene else {
                call.resolve(["ok": false])
                return
            }
            AppStore.requestReview(in: scene)
            call.resolve(["ok": true])
        }
    }

    /// 画面が変わったので、時計のうしろの帯の色を見直す
    @objc func bar(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            IrotohaBar.shared.look(self.bridge?.webView)
            call.resolve(["ok": true])
        }
    }

    /// 曲を聞きはじめた・やめた。聞いている間は playback（画面を消しても流れる）、やめたら元の ambient（マナーモードに従い、ほかの曲と混ざる）
    @objc func listen(_ call: CAPPluginCall) {
        let on = call.getBool("on") ?? false
        DispatchQueue.main.async {
            let session = AVAudioSession.sharedInstance()
            do {
                if on {
                    try session.setCategory(.playback, mode: .default, options: [])
                    try session.setActive(true)
                } else {
                    try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                }
                call.resolve(["ok": true])
            } catch {
                call.resolve(["ok": false])
            }
        }
    }

    /// 曲を聞く（アプリの側で鳴らす。IrotohaPlayer.swift）。返すのは、いまの様子
    @objc func player(_ call: CAPPluginCall) {
        let options = (call.options as? [String: Any]) ?? [:]
        DispatchQueue.main.async { call.resolve(JSTypes.coerceDictionaryToJSObject(IrotohaPlayer.shared.handle(options)) ?? [:]) }
    }

    /// 形のある振動を鳴らす。p は [{ t, i, s, d, i2 }]（IrotohaHaptics.swift）。鳴らせない端末では ok が false
    @objc func haptic(_ call: CAPPluginCall) {
        let points = (call.getArray("p", JSObject.self) ?? []).map { $0 as [String: Any] }
        DispatchQueue.main.async { call.resolve(["ok": IrotohaHaptics.shared.play(points)]) }
    }

    @objc func hapticStop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            IrotohaHaptics.shared.stop()
            call.resolve(["ok": true])
        }
    }

    /// 絵をそろえる。items は [{ k: 名前, u: "/art/…webp", m: "trim"・"face"・"plain", w: 大きさ, bg: 地の色 }]。返す have は、そろった名前
    @objc func art(_ call: CAPPluginCall) {
        let items = (call.getArray("items", JSObject.self) ?? []).map { $0 as [String: Any] }
        IrotohaArt.sync(items) { map in
            WidgetCenter.shared.reloadAllTimelines()
            call.resolve(["have": Array(map.keys)])
        }
    }

    /// お知らせに付ける絵の写しを作る。want は { "71000": "sp_face" }。返す files は { "71000": "file://…" }
    @objc func noticeArt(_ call: CAPPluginCall) {
        var want: [String: String] = [:]
        for (id, key) in call.getObject("want") ?? [:] { if let key = key as? String { want[id] = key } }
        IrotohaArt.copies(want) { files in call.resolve(["files": files]) }
    }

    /// ウィジェットでめくった札の控え。[{ d: 日, i: 札の番号, r: 向き, at: 時刻（ミリ秒の字） }]。何度聞いても同じ控えを返す（2回記録しないのは Web の側で見る）
    @objc func drawn(_ call: CAPPluginCall) {
        let data = UserDefaults(suiteName: IrotohaShared.group)?.data(forKey: IrotohaShared.drawnKey)
        let rows = data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [[String: String]] } ?? []
        call.resolve(["list": rows])
    }

    /// アプリの中の Safari の画面でひらく（http・https だけ）
    @objc func openWeb(_ call: CAPPluginCall) {
        guard let text = call.getString("url"), let url = URL(string: text), Self.isWeb(url) else {
            call.reject("url")
            return
        }
        DispatchQueue.main.async { self.present(url) }
        call.resolve()
    }

    private static func isWeb(_ url: URL) -> Bool {
        let scheme = (url.scheme ?? "").lowercased()
        return scheme == "http" || scheme == "https"
    }

    private func present(_ url: URL) {
        guard let host = bridge?.viewController else { return }
        let safari = SFSafariViewController(url: url)
        safari.dismissButtonStyle = .close
        (host.presentedViewController ?? host).present(safari, animated: true)
    }

    /// 色と葉占いの住所の中でも、アプリの画面でないページへ移ろうとしたら、中の Safari の画面でひらく。
    /// ほかの会社の住所は、ここでは決めない（Capacitor が Safari でひらく）
    @objc override public func shouldOverrideLoad(_ navigationAction: WKNavigationAction) -> NSNumber? {
        guard let url = navigationAction.request.url, Self.isWeb(url) else { return nil }
        let top = navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true
        guard top, let host = url.host?.lowercased(), Self.appHosts.contains(host) else { return nil }
        if Self.staysInApp(path: url.path) { return nil }
        DispatchQueue.main.async { self.present(url) }
        return NSNumber(value: true)
    }
}
