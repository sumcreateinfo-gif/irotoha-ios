import UIKit

// SwiftUI owns the window, and a scene delegate that implements
// scene(_:openURLContexts:) would take URL delivery away from App.swift's .onOpenURL.
// ここでは、アイコン長押しのメニュー（Info.plist の UIApplicationShortcutItems）だけを受ける。
// 「今日の運勢」＝today・「幸せを書く」＝iro。決まった名前だけを覚えて、Web の側に渡す（CapacitorView.swift の IrotohaRoute）
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    private static let prefix = "com.irotoha.app."

    private static func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type.hasPrefix(prefix) else { return false }
        return IrotohaRoute.set(String(item.type.dropFirst(prefix.count)))
    }

    // アプリが止まっていたときに、メニューからひらいた
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem { _ = Self.open(item) }
    }

    // アプリが裏にいたときに、メニューからひらいた
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(Self.open(shortcutItem))
    }
}
