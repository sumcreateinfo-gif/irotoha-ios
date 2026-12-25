import SwiftUI
import WebKit
import Capacitor

/// 色と葉占いの画面。Capacitor の画面に、音の扱いだけ足す
class IrotohaViewController: CAPBridgeViewController {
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

    /// アプリだけの機能（ウィジェットの文・アプリの画面でないページを Safari の画面でひらく）を足す
    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(IrotohaPlugin())
    }
}

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        IrotohaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
