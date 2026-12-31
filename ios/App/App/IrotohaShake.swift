import Foundation
import UIKit
import CoreMotion
import Capacitor

/// 端末を振ったのを、おみくじの画面へ知らせる橋（2027-01-01）。
/// 聞くのは、Web の側が start を呼んでから stop を呼ぶまで（src/omikuji.js：ひいていない分がある、おみくじの画面の間だけ）。
/// ここは「振った」と知らせるだけで、買う・ひくは決めない。加速度は、その場で判じて捨てる（残さない・送らない。許可の窓は出ない）。
/// 60秒振られないとき・アプリが前に出ていないときは、自分でやめて stop を知らせる。画面にふれると、Web の側がもう一度 start を呼ぶ
struct IrotohaShakeJudge {
    /// 1回の振りとみる強さ（g）・効くまでの振りの数（向きが変わるごとに1）・振りと振りの間（秒）
    var power = 1.3
    var count = 3
    var gap = 0.6
    private var last: (x: Double, y: Double, z: Double, t: Double)?
    private var swings = 0
    private var restUntil = -Double.infinity

    enum Answer { case none, swing, shake }

    init(power: Double? = nil, count: Int? = nil, gap: Double? = nil) {
        if let power = power, power.isFinite { self.power = min(4, max(0.6, power)) }
        if let count = count { self.count = min(8, max(2, count)) }
        if let gap = gap, gap.isFinite { self.gap = min(1.5, max(0.2, gap)) }
    }

    /// 重力をのぞいた加速度（g）を順に渡す。歩く・机に置くは、向きを変えた強い振りがつづかないので効かない
    mutating func feed(x: Double, y: Double, z: Double, at t: Double) -> Answer {
        guard t >= restUntil else { return .none }
        if let before = last, t - before.t > gap { last = nil; swings = 0 }
        guard (x * x + y * y + z * z).squareRoot() >= power else { return .none }
        if let before = last {
            // 前の振りと逆の向き（内積が負）になったときだけ、次の1回と数える
            guard t - before.t >= 0.05, x * before.x + y * before.y + z * before.z < 0 else { return .none }
        }
        last = (x, y, z, t)
        swings += 1
        guard swings >= count else { return .swing }
        last = nil
        swings = 0
        restUntil = t + 2   // 効いたあと2秒は聞かない（演出の間は Web の側も聞かない）
        return .shake
    }
}

@objc(IrotohaShake)
public class IrotohaShake: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "IrotohaShake"
    public let jsName = "IrotohaShake"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "start", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise)
    ]
    private static let idleSeconds = 60.0
    private let motion = CMMotionManager()
    private let tap = UIImpactFeedbackGenerator(style: .light)
    private var judge = IrotohaShakeJudge()
    private var haptic = false
    private var idle: Timer?
    private var undoWasOn: Bool?

    public override func load() {
        NotificationCenter.default.addObserver(self, selector: #selector(away), name: UIApplication.willResignActiveNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        motion.stopDeviceMotionUpdates()
    }

    /// { haptic: 振っている間の軽い振動, power・count・gap: 効き方（無ければ上の値。実機で合わせるとき、アプリの出し直しが要らないように Web から渡せる） }
    @objc func start(_ call: CAPPluginCall) {
        let judge = IrotohaShakeJudge(power: call.getDouble("power"), count: call.getInt("count"), gap: call.getDouble("gap"))
        let haptic = call.getBool("haptic") ?? false
        DispatchQueue.main.async {
            guard self.motion.isDeviceMotionAvailable, UIApplication.shared.applicationState == .active else {
                call.resolve(["ok": false])
                return
            }
            self.end()
            self.judge = judge
            self.haptic = haptic
            if haptic { self.tap.prepare() }
            // 「振って取り消し」の窓が、おみくじの上に出ないようにする。やめるときに元へもどす
            self.undoWasOn = UIApplication.shared.applicationSupportsShakeToEdit
            UIApplication.shared.applicationSupportsShakeToEdit = false
            self.motion.deviceMotionUpdateInterval = 1.0 / 50.0
            self.motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self = self, let data = data, self.motion.isDeviceMotionActive else { return }
                self.took(data)
            }
            self.wait()
            call.resolve(["ok": true])
        }
    }

    @objc func stop(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            self.end()
            call.resolve()
        }
    }

    private func took(_ data: CMDeviceMotion) {
        let a = data.userAcceleration
        switch judge.feed(x: a.x, y: a.y, z: a.z, at: data.timestamp) {
        case .none:
            return
        case .swing:
            if haptic { tap.impactOccurred(); tap.prepare() }
            notifyListeners("swing", data: [:])
        case .shake:
            if haptic { tap.impactOccurred() }
            notifyListeners("shake", data: [:])
        }
        wait()
    }

    private func wait() {
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: Self.idleSeconds, repeats: false) { [weak self] _ in self?.quit() }
    }

    @objc private func away() {
        DispatchQueue.main.async { self.quit() }
    }

    /// 自分でやめる：Web の側にも知らせる
    private func quit() {
        guard motion.isDeviceMotionActive else { return }
        end()
        notifyListeners("stop", data: [:])
    }

    private func end() {
        idle?.invalidate()
        idle = nil
        motion.stopDeviceMotionUpdates()
        if let was = undoWasOn { UIApplication.shared.applicationSupportsShakeToEdit = was }
        undoWasOn = nil
    }
}
