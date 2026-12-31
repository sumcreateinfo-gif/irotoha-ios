import Foundation
import CoreHaptics

/// 形のある振動（精霊ごとの振動・誕生シーンの鼓動）。
/// 形は Web の側から渡す（src/ui.js の NV_HAP）。ここは、渡された形を確かめて鳴らすだけなので、感じの調整にアプリの出し直しが要らない。
/// 1つの点は { t: はじまりの秒, i: 強さ 0〜1, s: かたさ 0〜1, d: 長さの秒（無い・0 は「トン」の1回）, i2: 終わりの強さ（長い振動だけ） }
final class IrotohaHaptics {
    static let shared = IrotohaHaptics()
    private static let maxPoints = 64
    private static let maxSeconds = 12.0
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    static var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    /// main で呼ぶ。鳴らせたら true。前の振動が残っていたら、止めてから鳴らす（重ねない）
    func play(_ points: [[String: Any]]) -> Bool {
        guard Self.supported else { return false }
        let events = Self.events(points)
        guard !events.isEmpty else { return false }
        stop()
        do {
            let engine = try ready()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            self.player = player
            return true
        } catch {
            self.engine = nil
            return false
        }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    private func ready() throws -> CHHapticEngine {
        if let engine = engine {
            try engine.start()
            return engine
        }
        let made = try CHHapticEngine()
        made.playsHapticsOnly = true          // 音の種類（マナーモード・BGM）にさわらない
        made.isAutoShutdownEnabled = true     // 使わない間は止まる
        made.resetHandler = { [weak self] in DispatchQueue.main.async { self?.engine = nil; self?.player = nil } }
        try made.start()
        engine = made
        return made
    }

    static func events(_ points: [[String: Any]]) -> [CHHapticEvent] {
        func number(_ value: Any?) -> Double? {
            guard let found = (value as? NSNumber)?.doubleValue, found.isFinite else { return nil }
            return found
        }
        func unit(_ value: Double) -> Float { Float(min(1, max(0, value))) }
        func parameters(_ power: Double, _ sharp: Double) -> [CHHapticEventParameter] {
            [CHHapticEventParameter(parameterID: .hapticIntensity, value: unit(power)),
             CHHapticEventParameter(parameterID: .hapticSharpness, value: unit(sharp))]
        }
        var out: [CHHapticEvent] = []
        for point in points.prefix(maxPoints) {
            guard let time = number(point["t"]), let power = number(point["i"]), time >= 0, time <= maxSeconds else { continue }
            let sharp = number(point["s"]) ?? 0.5
            let length = min(number(point["d"]) ?? 0, maxSeconds - time)
            if length <= 0.02 {
                out.append(CHHapticEvent(eventType: .hapticTransient, parameters: parameters(power, sharp), relativeTime: time))
                continue
            }
            // 強さが変わっていく長い振動は、8つに分けてつなぐ
            let last = number(point["i2"]) ?? power
            let parts = abs(last - power) < 0.02 ? 1 : 8
            let step = length / Double(parts)
            for index in 0..<parts {
                let rate = parts == 1 ? 0 : Double(index) / Double(parts - 1)
                out.append(CHHapticEvent(eventType: .hapticContinuous, parameters: parameters(power + (last - power) * rate, sharp),
                                         relativeTime: time + step * Double(index), duration: step))
            }
        }
        return out
    }
}
