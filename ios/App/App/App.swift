import SwiftUI
import Capacitor

@main
struct CapacitorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @ObservedObject private var bar = IrotohaBar.shared

    var body: some Scene {
        WindowGroup {
            // 画面は時計の下から始める（Web のヘッダーが時計・電池に重ならないように）。下と左右は端まで使う
            ZStack {
                bar.color.ignoresSafeArea().animation(.easeInOut(duration: 0.25), value: bar.tone)   // 時計のうしろの帯。画面の上の色に合わせる（IrotohaPlugin の bar）
                CapacitorView()
                    .ignoresSafeArea(.keyboard)
                    .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
            }
            .preferredColorScheme(bar.isDark ? .dark : .light)   // 時計・電池の字の色だけのため。画面の中は明るいまま（CapacitorView.swift）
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
