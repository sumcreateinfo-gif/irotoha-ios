import Foundation
import UIKit
import WebKit
import SafariServices
import WidgetKit
import Photos
import StoreKit
import SwiftUI
import Capacitor

/// アプリとウィジェットで分け合う置き場（App Group）。端末の中だけにあり、どこにも送らない
enum IrotohaShared {
    static let group = "group.com.irotoha.app"
    static let daysKey = "days"
}

/// 時計のうしろの帯の色。Web の側が、いま映している画面の上の色を知らせる（IrotohaPlugin の bar）。
/// 暗い色のときは、時計・電池の字を白くする。知らせが無いときと、読みこめないときは、はじめの色（#F8F7F2）
final class IrotohaBar: ObservableObject {
    static let shared = IrotohaBar()
    private static let base = (red: 0xF8 / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0)
    @Published private(set) var rgb = IrotohaBar.base

    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }

    /// 白い字と黒い字の、読みやすいほうを選ぶ（WCAG の明るさ。0.179 で白と黒の差が同じになる）
    var isDark: Bool {
        func lin(_ value: Double) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(rgb.red) + 0.7152 * lin(rgb.green) + 0.0722 * lin(rgb.blue) < 0.179
    }

    /// "#RRGGBB" だけを受ける。ほかの形なら false
    func set(hex: String) -> Bool {
        guard hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil,
              let value = Int(hex.dropFirst(), radix: 16) else { return false }
        rgb = (red: Double((value >> 16) & 0xFF) / 255.0, green: Double((value >> 8) & 0xFF) / 255.0, blue: Double(value & 0xFF) / 255.0)
        return true
    }

    func reset() { rgb = Self.base }
}

/// 色と葉占いのアプリだけの機能。
/// ・ウィジェットに出す「この先の日々の文」を、端末の中の置き場に書く（widget）
/// ・アプリの画面でないページ（読みもの・LP など）は、アプリの中の Safari の画面でひらく（shouldOverrideLoad・openWeb）
/// ・ウィジェット・アイコン長押しのメニューからの行き先を、Web の側へ渡す（route）
/// ・札や待ち受けの画像を、共有の画面を出さずに写真へ入れる（savePhoto）
/// ・Apple の評価の窓をお願いする（review）
/// ・時計のうしろの帯を、画面の上の色に合わせる（bar）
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
        CAPPluginMethod(name: "bar", returnType: CAPPluginReturnPromise)
    ]
    private var routeObserver: NSObjectProtocol?

    /// ウィジェット・アイコン長押しのメニューから行き先が届いたら、Web の側へ「届いた」とだけ知らせる（名前は route で受けとる）
    override public func load() {
        routeObserver = NotificationCenter.default.addObserver(forName: IrotohaRoute.arrived, object: nil, queue: .main) { [weak self] _ in
            self?.notifyListeners("route", data: [:])
        }
    }

    deinit {
        if let routeObserver = routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    /// 覚えている行き先（today・iro）を1回だけ渡す。無ければ name は ""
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

    /// ウィジェットに出す文を書く。days は [{ d: "2026-12-25", name, color, hex, word, line }] を14日ぶんまで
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
            for key in ["name", "color", "hex", "word", "line"] {
                if let text = item[key] as? String { row[key] = String(text.prefix(120)) }
            }
            days.append(row)
        }
        if days.isEmpty {
            store.removeObject(forKey: IrotohaShared.daysKey)
        } else if let data = try? JSONSerialization.data(withJSONObject: days) {
            store.set(data, forKey: IrotohaShared.daysKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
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

    /// 時計のうしろの帯の色を変える。hex は "#RRGGBB"
    @objc func bar(_ call: CAPPluginCall) {
        let hex = call.getString("hex") ?? ""
        DispatchQueue.main.async { call.resolve(["ok": IrotohaBar.shared.set(hex: hex)]) }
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
