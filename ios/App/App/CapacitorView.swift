import SwiftUI
import WebKit
import Capacitor
import AVFoundation

/// メールのリンクのログインを、アプリの中で終えるための呼びもどし。
/// アプリの中から送ったメールのリンクは Safari で開く。その画面（irotoha.com/?app=1&…）が irotoha://open?apiKey=…&oobCode=…&mode=signIn&lang=… を呼ぶ。
/// ここで、決まった4つの印だけを写して https://irotoha.com/?source=ios&… をアプリの中の画面で開き直す（開く先はいつも irotoha.com）。
enum IrotohaLink {
    static let opened = Notification.Name("IrotohaLinkOpened")
    /// 画面ができる前に届いた分（アプリが止まっていたとき）
    static var pending: URL?
    private static let allow: Set<String> = ["apiKey", "oobCode", "mode", "lang"]

    static func webURL(from url: URL) -> URL? {
        guard url.scheme?.lowercased() == "irotoha", url.host?.lowercased() == "open",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return webURL(items: parts.queryItems ?? [])
    }

    private static func webURL(items source: [URLQueryItem]) -> URL? {
        var items = [URLQueryItem(name: "source", value: "ios")]
        for item in source where allow.contains(item.name) {
            guard let value = item.value, !value.isEmpty, value.count <= 400,
                  value.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { continue }
            items.append(URLQueryItem(name: item.name, value: value))
        }
        guard items.contains(where: { $0.name == "oobCode" }) else { return nil }
        var out = URLComponents()
        out.scheme = "https"
        out.host = "irotoha.com"
        out.path = "/"
        out.queryItems = items
        return out.url
    }

    /// メールのログインのリンク（https://irotoha.com/__/auth/action?mode=signIn&…）を、Safari を通さずにアプリで受ける。
    /// アプリの中から送ったリンク（戻り先に app=1）だけ、アプリの中の画面で開き直す。ブラウザから送ったリンクは Safari にまかせる。
    /// 受けとる道は、irotoha.com の apple-app-site-association と App.entitlements（applinks:irotoha.com）で決まる
    static func handleWeb(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "irotoha.com", url.path == "/__/auth/action",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let items = parts.queryItems ?? []
        let back = items.first(where: { $0.name == "continueUrl" })?.value ?? ""
        let fromApp = URLComponents(string: back)?.queryItems?.contains(where: { $0.name == "app" && $0.value == "1" }) ?? false
        if fromApp, URLComponents(string: back)?.host?.lowercased() == "irotoha.com", let web = webURL(items: items) {
            pending = web
            NotificationCenter.default.post(name: opened, object: nil)
        } else {
            UIApplication.shared.open(url)   // 自分のアプリのリンクを自分で開くと、Safari で開く
        }
        return true
    }

    /// irotoha:// で始まる住所なら true（ほかのプラグインには渡さない）。決まった行き先（today・iro）と、メールのログインの呼びもどしのほかは捨てる
    static func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "irotoha" else { return false }
        if let name = IrotohaRoute.name(from: url) {
            IrotohaRoute.set(name)   // ウィジェットを押した（irotoha://today）など
        } else if let web = webURL(from: url) {
            pending = web
            NotificationCenter.default.post(name: opened, object: nil)
        }
        return true
    }
}

/// ウィジェット・アイコン長押しのメニューから、決まった画面をひらくための行き先。
/// 受けるのは、決まった名前（today＝今日の運勢・iro＝色の葉・fuda＝今日の札）だけ。住所の道・問い合わせの印が付いたものは受けない。
/// 名前は Web の側が1回だけ受けとる（IrotohaPlugin の route）。どの画面をひらくかは Web の側が決める
enum IrotohaRoute {
    static let arrived = Notification.Name("IrotohaRouteArrived")
    static let names: Set<String> = ["today", "iro", "fuda"]
    private static var pending: String?
    private static var pendingAt = Date.distantPast

    /// irotoha://today・irotoha://iro のときだけ、その名前
    static func name(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "irotoha", let host = url.host?.lowercased(), names.contains(host),
              url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil,
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        return host
    }

    @discardableResult
    static func set(_ name: String) -> Bool {
        guard names.contains(name) else { return false }
        pending = name
        pendingAt = Date()
        NotificationCenter.default.post(name: arrived, object: nil)
        return true
    }

    /// 覚えている行き先を1回だけ渡す（5分より前のものは捨てる）。無ければ ""
    static func take() -> String {
        let name = pending ?? ""
        pending = nil
        return Date().timeIntervalSince(pendingAt) <= 300 ? name : ""
    }
}

/// 色と葉占いの画面。Capacitor の画面に、音の扱い・アプリだけの機能・メールのリンクからの呼びもどしを足す
class IrotohaViewController: CAPBridgeViewController {
    private var linkObserver: NSObjectProtocol?
    private var loadObserver: NSKeyValueObservation?
    private var offlineHost: UIHostingController<TodayCardView>?
    private let offlineState = TodayCardState()
    private static let home = URL(string: "https://irotoha.com/?source=ios")

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        // アプリだけの機能（ウィジェットの文・アプリの画面でないページを Safari の画面でひらく）を足す
        bridge?.registerPluginInstance(IrotohaPlugin())
        linkObserver = NotificationCenter.default.addObserver(forName: IrotohaLink.opened, object: nil, queue: .main) { [weak self] _ in
            self?.openPendingLink()
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-bgmTest") { BgmProbe.shared.run(webView) }
        // GitHub の Mac での確かめだけ：評価の窓を出してみる（.github/workflows/check.yml。実機・ストアの build には入らない）
        if ProcessInfo.processInfo.arguments.contains("-tryReview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                self?.webView?.evaluateJavaScript("window.Capacitor.nativePromise('Irotoha','review',{});1")
            }
        }
        #endif
        // アプリが止まっていたときは、はじめの読みこみが始まったあとで開き直す
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openPendingLink() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light   // 帯が暗い色のとき（App.swift）も、画面の中は暗い見た目にしない
        offlineState.onReload = { [weak self] in self?.reloadHome() }
        // 読みこみが終わるたびに、色と葉占いの画面が出ているかを見る。出ていなければ（電波が無い・届かない）、端末の中の「今日の色」の札を出す
        loadObserver = webView?.observe(\.isLoading, options: [.new]) { [weak self] _, change in
            guard change.newValue == false else {
                DispatchQueue.main.async { self?.watchBar() }
                return
            }
            DispatchQueue.main.async { self?.loadSettled() }
        }
    }

    /// 読みこみの間（ロード画面・入り口の絵が出るまで）は、0.4秒ごとに時計のうしろの帯の色を合わせる
    private var barTimer: Timer?
    private func watchBar() {
        guard barTimer == nil else { return }
        barTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] timer in
            guard let self = self, self.webView?.isLoading == true else { timer.invalidate(); self?.barTimer = nil; return }
            if self.offlineHost == nil { IrotohaBar.shared.look(self.webView) }
        }
    }

    private func loadSettled() {
        guard let webView = webView, !webView.isLoading else { return }
        let host = webView.url?.host?.lowercased() ?? ""
        let onSite = webView.url?.scheme?.lowercased() == "https" && (host == "irotoha.com" || host == "www.irotoha.com")
        if onSite { hideOffline(); IrotohaBar.shared.look(webView) } else { showOffline() }
    }

    private func showOffline() {
        IrotohaBar.shared.reset()
        offlineState.failed = offlineHost != nil && offlineState.loading
        offlineState.loading = false
        offlineState.refresh()
        guard offlineHost == nil else { return }
        let host = UIHostingController(rootView: TodayCardView(state: offlineState))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        offlineHost = host
    }

    private func hideOffline() {
        offlineState.loading = false
        offlineState.failed = false
        guard let host = offlineHost else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        offlineHost = nil
    }

    private func reloadHome() {
        guard let webView = webView, let home = Self.home, !offlineState.loading else { return }
        offlineState.loading = true
        offlineState.failed = false
        webView.load(URLRequest(url: home))
    }

    private func openPendingLink() {
        guard let url = IrotohaLink.pending, let webView = webView else { return }
        IrotohaLink.pending = nil
        webView.load(URLRequest(url: url))
    }

    deinit {
        if let linkObserver = linkObserver { NotificationCenter.default.removeObserver(linkObserver) }
        loadObserver?.invalidate()
    }

    /// 音をマナーモード（消音スイッチ）に従わせる。ほかのアプリの曲とも混ぜる（ふつうのゲームアプリと同じ）。
    /// Web の側は BGM が入のとき playback（消音でも鳴る）を選ぶので、アプリの中ではふだん ambient になるようにする。
    /// 「曲を聞く」の間だけは playback（画面を消しても流れる・ほかのアプリの曲は止まる）。src/sound.js の listen が irotohaAudioListen(true/false) で知らせる
    private static let ambientScript = """
    (function(){try{
      var s = navigator.audioSession, want = 'ambient';
      var d = s && Object.getOwnPropertyDescriptor(Object.getPrototypeOf(s), 'type');
      var put = function(){ try { if (d && d.set) d.set.call(s, want); else if (s) s.type = want; } catch(e){} };
      put();
      if (d && d.set) Object.defineProperty(s, 'type', { configurable: true, get: function(){ return want; }, set: put });
      window.irotohaAudioListen = function(on){
        var next = on ? 'playback' : 'ambient'; if (next === want) return;
        want = next; put();
        try { window.Capacitor.nativePromise('Irotoha', 'listen', { on: !!on }).catch(function(){}); } catch(e){}
      };
    }catch(e){}})();
    """

    /// 仕込みは、画面を作る直前に入れる。webViewConfiguration(for:) で入れると、そのあと Capacitor が userContentController を取りかえるので捨てられる（2027-01-01 に見つけた）
    override func webView(with frame: CGRect, configuration: WKWebViewConfiguration) -> WKWebView {
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.ambientScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        return super.webView(with: frame, configuration: configuration)
    }
}

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        IrotohaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

#if targetEnvironment(simulator)
/// 試験だけの枝：ずかんの BGM を流し、10秒ごとに様子を Documents/bgm.log に書く
final class BgmProbe {
    static let shared = BgmProbe()
    private weak var web: WKWebView?
    private var timer: Timer?
    private var url: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("bgm.log") }
    private func put(_ line: String) {
        let text = "\(Int(Date().timeIntervalSince1970)) \(line)\n"
        if let file = try? FileHandle(forWritingTo: url) { file.seekToEndOfFile(); file.write(Data(text.utf8)); try? file.close() } else { try? text.write(to: url, atomically: true, encoding: .utf8) }
    }
    private func js(_ name: String) -> String {
        guard let path = Bundle.main.path(forResource: name, ofType: "js", inDirectory: "public") else { put("NOJS " + name); return "" }
        return (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    }
    func run(_ webView: WKWebView?) {
        web = webView
        put("BOOT")
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { n in
            self.put("ROUTE reason=\(n.userInfo?[AVAudioSessionRouteChangeReasonKey] ?? "-") cat=\(AVAudioSession.sharedInstance().category.rawValue)")
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in self.put("BACKGROUND") }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            self.put("ACTIVE")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                self.log("BACK_APP", IrotohaPlayer.shared.handle(["a": "state"]))
                self.web?.evaluateJavaScript("(function(){var L=window.irotohaSound.listen,f=(JSON.parse(localStorage.getItem('irotoha.single.v1'))||{}).fruit||{};return 'BACK_WEB '+JSON.stringify({now:L.now(),p:L.paused(),t:L.time(),nat:!!L.native(),mini:(document.querySelector('.v1207-mini-open strong')||{}).textContent||'',fruitDay:f.bgmDay||'',np:!!document.querySelector('.bm-np')})+'\\n'+(window.__ev||[]).join('\\n')})()") { r, _ in
                    try? "\(r ?? "-")".write(to: self.url.deletingLastPathComponent().appendingPathComponent("ev.log"), atomically: true, encoding: .utf8)
                }
            }
        }
        }
        // 本番の画面のずかんを、本物のボタンで動かす
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.web?.evaluateJavaScript(self.js("bgm_seed")) { r, e in self.put("SEED \(r ?? "-") \(e?.localizedDescription ?? "")") } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) {
            let player = IrotohaPlayer.shared, before = player.emit
            player.emit = { data in self.log("E", data); before?(data) }
            self.web?.callAsyncJavaScript(self.js("bgm_start"), arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let v): self.put("START \(v)")
                case .failure(let e): self.put("START_ERR \(e)")
                }
                self.timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
                    self.log("N cat=\(AVAudioSession.sharedInstance().category.rawValue) app=\(UIApplication.shared.applicationState.rawValue)", player.handle(["a": "state"]))
                }
            }
        }
    }
    private func log(_ head: String, _ data: [String: Any]) {
        var short = data; short["o"] = nil
        let json = (try? JSONSerialization.data(withJSONObject: short, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "-"
        put(head + " " + json)
    }
}
#endif
