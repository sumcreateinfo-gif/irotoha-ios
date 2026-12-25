import SwiftUI
import Capacitor

@main
struct CapacitorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            // 画面は時計の下から始める（Web のヘッダーが時計・電池に重ならないように）。下と左右は端まで使う
            ZStack {
                Color(red: 0xF8 / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0).ignoresSafeArea()
                CapacitorView()
                    .ignoresSafeArea(.keyboard)
                    .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
            }
            .onOpenURL { url in
                // irotoha://open?… は、メールのリンクのログインをアプリの中で終えるための呼びもどし（CapacitorView.swift の IrotohaLink）
                if IrotohaLink.handle(url) { return }
                SceneDelegateProxy.shared.handle(openURL: url)
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                // メールのログインのリンクは、Safari を通さずにここで受ける（CapacitorView.swift の IrotohaLink.handleWeb）
                if let url = activity.webpageURL, IrotohaLink.handleWeb(url) { return }
                SceneDelegateProxy.shared.handle(userActivity: activity)
            }
        }
    }
}
