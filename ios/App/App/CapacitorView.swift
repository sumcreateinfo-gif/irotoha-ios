import SwiftUI
import WebKit
import Capacitor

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

    /// irotoha:// で始まる住所なら true（ほかのプラグインには渡さない）
    static func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "irotoha" else { return false }
        if let web = webURL(from: url) {
            pending = web
            NotificationCenter.default.post(name: opened, object: nil)
        }
        return true
    }
}

/// 色と葉占いの画面。Capacitor の画面に、音の扱い・アプリだけの機能・メールのリンクからの呼びもどしを足す
class IrotohaViewController: CAPBridgeViewController {
    private var linkObserver: NSObjectProtocol?

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        // アプリだけの機能（ウィジェットの文・アプリの画面でないページを Safari の画面でひらく）を足す
        bridge?.registerPluginInstance(IrotohaPlugin())
        linkObserver = NotificationCenter.default.addObserver(forName: IrotohaLink.opened, object: nil, queue: .main) { [weak self] _ in
            self?.openPendingLink()
        }
        // アプリが止まっていたときは、はじめの読みこみが始まったあとで開き直す
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openPendingLink() }
    }

    private func openPendingLink() {
        guard let url = IrotohaLink.pending, let webView = webView else { return }
        IrotohaLink.pending = nil
        webView.load(URLRequest(url: url))
    }

    deinit {
        if let linkObserver = linkObserver { NotificationCenter.default.removeObserver(linkObserver) }
    }

    /// 音をマナーモード（消音スイッチ）に従わせる。ほかのアプリの曲とも混ぜる（ふつうのゲームアプリと同じ）。
    /// Web の側は BGM が入のとき playback（消音でも鳴る）を選ぶので、アプリの中ではいつも ambient になるようにする
    private static let ambientScript = """
    (function(){try{
      var s = navigator.audioSession; if (!s) return;
      var d = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(s), 'type');
      if (!d || !d.set) { s.type = 'ambient'; return; }
      d.set.call(s, 'ambient');
      Object.defineProperty(s, 'type', {
        configurable: true,
        get: function(){ return 'ambient'; },
        set: function(){ try { d.set.call(s, 'ambient'); } catch(e){} }
      });
    }catch(e){}})();
    """

    override func webViewConfiguration(for instanceConfiguration: InstanceConfiguration) -> WKWebViewConfiguration {
        let configuration = super.webViewConfiguration(for: instanceConfiguration)
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.ambientScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        return configuration
    }
}

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        IrotohaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
