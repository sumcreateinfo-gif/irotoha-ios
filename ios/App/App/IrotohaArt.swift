import Foundation
import UIKit
import CryptoKit

/// ウィジェットとお知らせに出す絵を、irotoha.com から取り、小さくして端末の置き場（App Group の art/）に入れる。
/// 取りに行くのは irotoha.com の決まった道（精霊・タロット・葉の子・オルビナ・メルム）だけ。何も送らない。
/// 名前（k）→ ファイルの表は、置き場の "art"（UserDefaults）に書き、ウィジェットはその表だけを見る。
enum IrotohaArt {
    static let mapKey = "art"
    private static let queue = DispatchQueue(label: "com.irotoha.app.art", qos: .utility)
    private static let folders = "art|tarot|hanoko|orbina|melm"
    private static let maxItems = 24
    private static let maxBytes = 4_000_000

    struct Item {
        var key: String
        var url: URL
        var mode: String   // trim＝まわりの透明を切る・face＝顔のあたりを四角に切って地の色を敷く・plain＝そのまま
        var side: CGFloat  // 長いほうの大きさ（ピクセル）
        var back: String   // face の地の色 #RRGGBB
        var crop: CGFloat  // face で切る四角の大きさ（体の高さに対して）

        init?(_ raw: [String: Any]) {
            guard let key = raw["k"] as? String, key.range(of: "^[a-z0-9_]{1,24}$", options: .regularExpression) != nil,
                  let path = raw["u"] as? String, let url = IrotohaArt.address(path) else { return nil }
            self.key = key
            self.url = url
            let mode = raw["m"] as? String ?? "plain"
            self.mode = ["trim", "face"].contains(mode) ? mode : "plain"
            let side = (raw["w"] as? NSNumber)?.doubleValue ?? 512
            self.side = CGFloat(min(900, max(64, side)))
            self.crop = CGFloat(min(1, max(0.4, (raw["r"] as? NSNumber)?.doubleValue ?? 0.56)))
            let back = raw["bg"] as? String ?? ""
            self.back = back.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil ? back : "#F1F3E4"
        }

        var file: String {
            let text = "2|\(url.absoluteString)|\(mode)|\(Int(side))|\(back)|\(crop)"
            let hash = SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
            return hash + (mode == "face" ? ".jpg" : ".png")
        }
    }

    /// "/art/1-g-l.….webp?av=…" の形だけを受けて、https://irotoha.com の住所にする
    static func address(_ path: String) -> URL? {
        guard path.count <= 200, !path.contains(".."),
              path.range(of: "^/(\(folders))/[A-Za-z0-9._/-]+\\.(webp|png|jpg)(\\?a?v=[A-Za-z0-9._-]+)?$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://irotoha.com" + path)
    }

    static var folder: URL? {
        var base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: IrotohaShared.group)
        #if targetEnvironment(simulator)
        if base == nil { base = FileManager.default.temporaryDirectory }   // 署名の無いシミュレーターの build には、App Group が無い
        #endif
        guard let folder = base?.appendingPathComponent("art", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// 並びのとおりに絵をそろえ、名前 → ファイルの表を返す。もうある絵は取りに行かない。並びに無い絵は消す。
    /// 届かなかった絵は表に入れない（出す側は、絵なしの形にする）
    static func sync(_ raw: [[String: Any]], done: @escaping ([String: String]) -> Void) {
        let items = raw.prefix(maxItems).compactMap { Item($0) }
        queue.async {
            guard let folder = folder else { done([:]); return }
            var map: [String: String] = [:]
            for item in items {
                let place = folder.appendingPathComponent(item.file)
                if !FileManager.default.fileExists(atPath: place.path) {
                    guard let data = autoreleasepool(invoking: { fetch(item.url).flatMap { shape($0, item) } }) else { continue }
                    do { try data.write(to: place, options: .atomic) } catch { continue }
                }
                map[item.key] = item.file
            }
            // 1枚も届かなかったとき（電波が無いなど）は、前の絵を残す
            if map.isEmpty && !items.isEmpty { done(UserDefaults(suiteName: IrotohaShared.group)?.dictionary(forKey: mapKey) as? [String: String] ?? [:]); return }
            UserDefaults(suiteName: IrotohaShared.group)?.set(map, forKey: mapKey)
            let keep = Set(map.values)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
            done(map)
        }
    }

    /// お知らせに付ける写し。iPhone は付けた絵を自分の場所へ移すので、1通ごとに写しを作る。want は [お知らせの番号: 絵の名前]。返すのは [番号: file:// の住所]
    static func copies(_ want: [String: String], done: @escaping ([String: String]) -> Void) {
        queue.async {
            let files = FileManager.default
            let map = UserDefaults(suiteName: IrotohaShared.group)?.dictionary(forKey: mapKey) as? [String: String] ?? [:]
            let out = files.temporaryDirectory.appendingPathComponent("notice", isDirectory: true)
            try? files.removeItem(at: out)
            guard let folder = folder, (try? files.createDirectory(at: out, withIntermediateDirectories: true)) != nil else { done([:]); return }
            var made: [String: String] = [:]
            for (id, key) in want.prefix(40) {
                guard id.range(of: "^[0-9]{1,8}$", options: .regularExpression) != nil, let name = map[key] else { continue }
                let from = folder.appendingPathComponent(name)
                let to = out.appendingPathComponent(id + "." + from.pathExtension)
                if (try? files.copyItem(at: from, to: to)) != nil { made[id] = to.absoluteString }
            }
            done(made)
        }
    }

    private static func fetch(_ url: URL) -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let wait = DispatchSemaphore(value: 0)
        var got: Data?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200, let data = data, data.count <= maxBytes { got = data }
            wait.signal()
        }
        task.resume()
        if wait.wait(timeout: .now() + 20) == .timedOut { task.cancel(); return nil }
        return got
    }

    private static func shape(_ data: Data, _ item: Item) -> Data? {
        guard let source = UIImage(data: data)?.cgImage else { return nil }
        let full = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        var part = full
        if item.mode != "plain", let box = bodyBox(source) {
            if item.mode == "trim" {
                part = box.body
            } else {
                let side = min(box.body.height * item.crop, full.width, full.height)
                let left = min(max(0, box.headX - side / 2), full.width - side)
                let top = min(max(0, box.body.minY - side * 0.05), full.height - side)
                part = CGRect(x: left, y: top, width: side, height: side)
            }
        }
        guard let cut = source.cropping(to: part.integral) else { return nil }
        let rate = min(1, item.side / CGFloat(max(cut.width, cut.height)))
        let size = CGSize(width: max(1, (CGFloat(cut.width) * rate).rounded()), height: max(1, (CGFloat(cut.height) * rate).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = item.mode == "face"
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let draw: (UIGraphicsImageRendererContext) -> Void = { context in
            if item.mode == "face" {
                color(item.back).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            UIImage(cgImage: cut).draw(in: CGRect(origin: .zero, size: size))
        }
        return item.mode == "face" ? renderer.jpegData(withCompressionQuality: 0.88, actions: draw) : renderer.pngData(actions: draw)
    }

    /// 絵の、透明でない所の四角と、上のほう（頭）のまん中の横の位置
    private static func bodyBox(_ image: CGImage) -> (body: CGRect, headX: CGFloat)? {
        let count = 96
        var data = [UInt8](repeating: 0, count: count * count * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: count, height: count, bitsPerComponent: 8, bytesPerRow: count * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: count, height: count))
            return true
        }
        guard drawn else { return nil }
        var left = count, right = -1, top = count, bottom = -1
        func solid(_ x: Int, _ y: Int) -> Bool { data[(y * count + x) * 4 + 3] > 24 }
        for y in 0..<count { for x in 0..<count where solid(x, y) {
            left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
        } }
        guard right >= left, bottom >= top else { return nil }
        var sum = 0, hits = 0
        for y in top...min(bottom, top + (bottom - top) * 2 / 5) { for x in left...right where solid(x, y) { sum += x; hits += 1 } }
        let wide = CGFloat(image.width) / CGFloat(count), tall = CGFloat(image.height) / CGFloat(count)
        let body = CGRect(x: CGFloat(left) * wide, y: CGFloat(top) * tall, width: CGFloat(right - left + 1) * wide, height: CGFloat(bottom - top + 1) * tall)
        let headX = hits > 0 ? (CGFloat(sum) / CGFloat(hits) + 0.5) * wide : body.midX
        return (body, headX)
    }

    private static func color(_ hex: String) -> UIColor {
        var value: UInt64 = 0
        Scanner(string: String(hex.dropFirst())).scanHexInt64(&value)
        return UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
