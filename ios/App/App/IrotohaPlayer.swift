import AVFoundation
import MediaPlayer
import UIKit

/// 「曲を聞く」（ずかんの BGM）を、アプリの側で鳴らす。画面の側（JavaScript）は裏で何分も止まることがあるので、
/// 曲の並び・次の曲・くり返し・重ねる音・眠るタイマー・ロック画面のボタンは、すべてここで受け持つ（2027-01-01）。
/// 画面の側は src/sound.js の listen。頼みは橋 player（a＝play・set・pause・resume・stop・seek・state）、知らせは player の出来事。
/// 鳴らせるのは https://irotoha.com の /bgm/ と /bgm_kasane/ だけ。
/// 曲は端末に保存してから鳴らす（IrotohaSongFile）。流しながらだと曲の長さが分からず、終わっても次へ移らないことがあった（2027-01-01 に測った）
final class IrotohaPlayer: NSObject {
    static let shared = IrotohaPlayer()

    private struct Song { let name: String; let url: URL; let title: String; let art: URL? }
    private struct Slot { var item: AVPlayerItem?; let index: Int; let order: [Song]? }   // item：保存が済むまで nil・order：混ぜ直した並び（その曲に移ったときに入れかえる）

    /// 画面の側へ知らせる
    var emit: (([String: Any]) -> Void)?

    private let player = AVQueuePlayer()
    private var songs: [Song] = []
    private var current: Slot?
    private var next: Slot?
    private var repeatMode = "one"        // one＝この曲・all＝並びを順に・off＝並びの終わりで止まる
    private var shuffle = false
    private var background = true         // false＝裏にまわったら一時停止
    private var wantsPlay = false
    private var ended = false
    private var pausedByBackground = false
    private var pausedByInterruption = false
    private var volume: Float = 0.75
    private var gain: Float = 1
    private var layers: [String: (player: AVQueuePlayer, looper: AVPlayerLooper, level: Float)] = [:]
    private var layerWanted: [String: Float] = [:]
    private var ticket = 0                // 鳴らし始めるたびに増える（前の頼みの保存が後から済んでも使わない）
    private var nextTicket = 0
    private var loading = false
    private var startSeconds: Double = 0
    private var timerKind = ""
    private var timerEnd: Date?
    private var ticker: Timer?
    private var heard: TimeInterval = 0
    private var heardFrom: Date?
    private var command = 0               // 画面の側の頼みの番号（古い知らせを見分ける）
    private var sequence = 0
    private var retries = 0
    private var observers: [NSKeyValueObservation] = []
    private var statusObserver: NSKeyValueObservation?
    private var artwork: (url: URL, image: MPMediaItemArtwork)?
    private var ready = false

    // MARK: - 頼みを受ける（いつもメインで呼ぶ）

    func handle(_ options: [String: Any]) -> [String: Any] {
        setUp()
        if let number = (options["c"] as? NSNumber)?.intValue { command = max(command, number) }
        let action = options["a"] as? String ?? "state"
        apply(options)
        switch action {
        case "play":
            guard let index = (options["i"] as? NSNumber)?.intValue, songs.indices.contains(index) else { break }
            background = (options["bg"] as? NSNumber)?.boolValue ?? true
            begin()
            start(at: index)
        case "set":
            if current != nil { prepareNext() }
        case "pause": pause()
        case "resume": resume()
        case "stop": stop()
        case "seek": seek((options["t"] as? NSNumber)?.doubleValue ?? 0)
        default: break
        }
        return state("state")
    }

    /// 並び・くり返し・大きさ・重ねる音・タイマー（書いてあるものだけ替える）
    private func apply(_ options: [String: Any]) {
        if let list = options["q"] as? [[String: Any]] {
            let made = list.prefix(400).compactMap(Self.song)
            if made.count == min(list.count, 400), !made.isEmpty {
                let playing = current.map { songs[$0.index].name }
                songs = made
                if let slot = current, let playing = playing {
                    // いまの曲は止めずに、並びだけ入れかえる
                    current = Slot(item: slot.item, index: made.firstIndex { $0.name == playing } ?? 0, order: nil)
                }
            }
        }
        if let mode = options["rep"] as? String, ["one", "all", "off"].contains(mode) { repeatMode = mode }
        if let value = (options["shuf"] as? NSNumber)?.boolValue { shuffle = value }
        if let value = (options["vol"] as? NSNumber)?.floatValue { volume = max(0, min(1, value)) }
        if let map = options["ks"] as? [String: Any] { setLayers(map) }
        if let timer = options["tm"] as? [String: Any] { setTimer(timer) }
        applyVolume()
    }

    private static func url(_ value: Any?, under roots: [String]) -> URL? {
        guard let text = value as? String, let url = URL(string: text), url.scheme == "https", url.host == "irotoha.com",
              url.user == nil, url.port == nil, !url.path.contains(".."), roots.contains(where: { url.path.hasPrefix($0) }) else { return nil }
        return url
    }

    private static func song(_ row: [String: Any]) -> Song? {
        guard let name = row["n"] as? String, !name.isEmpty, let url = url(row["u"], under: ["/bgm/"]) else { return nil }
        return Song(name: name, url: url, title: String((row["t"] as? String ?? name).prefix(80)), art: Self.url(row["art"], under: ["/"]))
    }

    // MARK: - 鳴らす

    private func setUp() {
        guard !ready else { return }
        ready = true
        player.actionAtItemEnd = .advance
        observers.append(player.observe(\.timeControlStatus) { [weak self] _, _ in
            DispatchQueue.main.async { self?.statusChanged() }
        })
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(itemEnded(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        center.addObserver(self, selector: #selector(itemFailed(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
        center.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(toBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(toForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        setUpRemote()
    }

    private func begin() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        setRemote(true)
    }

    private func makeItem(_ file: URL) -> AVPlayerItem {
        AVPlayerItem(asset: AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
    }

    private func start(at index: Int, from seconds: Double = 0) {
        ended = false
        pausedByBackground = false
        pausedByInterruption = false
        player.removeAllItems()
        dropNext()
        statusObserver = nil
        current = Slot(item: nil, index: index, order: nil)
        startSeconds = seconds
        heard = 0
        heardFrom = Date()
        wantsPlay = true
        load()
        updateNowPlaying()
    }

    /// いまの曲を端末に用意して、鳴らす
    private func load() {
        guard let slot = current else { return }
        ticket += 1
        loading = true
        let mine = ticket
        let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        IrotohaSongFile.get(songs[slot.index].url) { [weak self] file in
            defer { UIApplication.shared.endBackgroundTask(task) }
            guard let self = self, self.ticket == mine, self.current != nil else { return }
            self.loading = false
            guard let file = file else { self.recover(); return }
            let item = self.makeItem(file)
            self.current?.item = item
            self.player.removeAllItems()
            self.player.insert(item, after: nil)
            if self.startSeconds > 0 { item.seek(to: CMTime(seconds: self.startSeconds, preferredTimescale: 600), completionHandler: nil) }
            self.watch(item)
            self.applyVolume()
            if self.wantsPlay {
                self.player.play()
                self.playLayers()
            }
            self.prepareNext()
            self.updateNowPlaying()
        }
    }

    private func dropNext() {
        nextTicket += 1
        if let item = next?.item { player.remove(item) }
        next = nil
    }

    /// 次の曲を先に用意しておく（切れ目を作らない・画面の側が止まっていても進む）
    private func prepareNext() {
        dropNext()
        guard let slot = current, let item = slot.item, let (index, order) = following(slot.index) else { return }
        let mine = nextTicket
        IrotohaSongFile.get((order ?? songs)[index].url) { [weak self] file in
            guard let self = self, self.nextTicket == mine, self.current?.item === item, let file = file else { return }
            let made = self.makeItem(file)
            guard self.player.canInsert(made, after: item) else { return }
            self.player.insert(made, after: item)
            self.next = Slot(item: made, index: index, order: order)
        }
    }

    private func following(_ index: Int) -> (Int, [Song]?)? {
        if repeatMode == "one" { return (index, nil) }
        if index + 1 < songs.count { return (index + 1, nil) }
        if repeatMode == "off", timerKind.isEmpty { return nil }   // 眠るタイマーのあいだは、並びの終わりでも頭へ
        if shuffle, songs.count > 2 {
            var order = songs.shuffled()
            if order[0].name == songs[index].name { order.swapAt(0, order.count - 1) }
            return (0, order)
        }
        return (0, nil)
    }

    private func step(_ delta: Int) {
        guard let slot = current, !songs.isEmpty else { return }
        if delta < 0, position() > 3 { seek(0); if !wantsPlay { resume() }; return }
        if delta > 0, repeatMode != "one", let slotNext = next {
            if let order = slotNext.order { songs = order }
            start(at: slotNext.index)
        } else {
            start(at: ((slot.index + delta) % songs.count + songs.count) % songs.count)
        }
        send("track")
    }

    private func pause() {
        guard current != nil else { return }
        markHeard()
        wantsPlay = false
        player.pause()
        layers.values.forEach { $0.player.pause() }
        updateNowPlaying()
    }

    private func resume() {
        guard let slot = current else { return }
        begin()
        if ended { start(at: slot.index); return }
        if slot.item == nil ? !loading : slot.item?.status == .failed { start(at: slot.index, from: position()); return }
        pausedByBackground = false
        pausedByInterruption = false
        if heardFrom == nil { heardFrom = Date() }
        wantsPlay = true
        player.play()
        playLayers()
        updateNowPlaying()
    }

    private func stop() {
        let was = current != nil
        wantsPlay = false
        ended = false
        player.pause()
        player.removeAllItems()
        statusObserver = nil
        current = nil
        dropNext()
        ticket += 1
        loading = false
        heardFrom = nil
        layerWanted = [:]
        layers.values.forEach { $0.looper.disableLooping(); $0.player.removeAllItems() }
        layers = [:]
        clearTimer()
        setRemote(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        guard was else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }

    private func seek(_ seconds: Double) {
        guard let slot = current else { return }
        if ended { start(at: slot.index, from: max(0, seconds)); return }
        if slot.item == nil { startSeconds = max(0, seconds); return }
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async { self?.updateNowPlaying(); self?.send("info") }
        }
    }

    private func applyVolume() {
        player.volume = volume * gain
        for layer in layers.values { layer.player.volume = volume * gain * layer.level }
    }

    // MARK: - 曲の終わり・失敗

    @objc private func itemEnded(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let slot = self.current, let item = slot.item, (note.object as? AVPlayerItem) === item else { return }
            self.markHeard()
            var done = self.state("done")
            done["h"] = self.heard
            self.emit?(done)
            self.heard = 0
            self.retries = 0
            if self.next == nil, let (index, order) = self.following(slot.index) {   // 次の曲の保存がまだ：済みしだい鳴らす
                if let order = order { self.songs = order }
                self.start(at: index)
                self.send("track")
                return
            }
            guard let following = self.next, let nextItem = following.item else {
                self.wantsPlay = false
                self.ended = true
                self.layers.values.forEach { $0.player.pause() }
                self.updateNowPlaying()
                self.send("end")
                return
            }
            if let order = following.order { self.songs = order }
            self.current = Slot(item: nextItem, index: following.index, order: nil)
            self.next = nil   // もう前へ出たので、player からは外さない
            self.startSeconds = 0
            self.heardFrom = Date()
            self.watch(nextItem)
            self.prepareNext()
            if self.wantsPlay { self.player.play() }
            self.updateNowPlaying()
            self.send("track")
        }
    }

    @objc private func itemFailed(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let item = self.current?.item, (note.object as? AVPlayerItem) === item else { return }
            self.recover()
        }
    }

    private func watch(_ item: AVPlayerItem) {
        statusObserver = item.observe(\.status) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, item === self.current?.item else { return }
                if item.status == .failed { self.recover() }
                if item.status == .readyToPlay { self.updateNowPlaying(); self.send("info") }
            }
        }
    }

    /// 電波が切れたときなど：4秒おいて同じ所から、3回まで。だめなら一時停止
    private func recover() {
        guard let slot = current, wantsPlay else { return }
        let seconds = position()
        guard retries < 3 else { retries = 0; pause(); send("pause"); return }
        retries += 1
        let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            defer { UIApplication.shared.endBackgroundTask(task) }
            guard let self = self, self.wantsPlay, self.current?.item === slot.item, !self.loading else { return }
            self.startSeconds = seconds
            self.current?.item = nil
            self.load()
        }
    }

    private func statusChanged() {
        guard current != nil else { return }
        if player.timeControlStatus == .playing { retries = 0 }
        updateNowPlaying()
        send("info")
    }

    // MARK: - 電話・イヤホン・裏と前

    @objc private func interrupted(_ note: Notification) {
        let info = note.userInfo ?? [:]
        let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
        let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.current != nil else { return }
            if type == .began, self.wantsPlay {
                self.pause()
                self.pausedByInterruption = true
                self.send("pause")
            } else if type == .ended, self.pausedByInterruption {
                self.pausedByInterruption = false
                if options.contains(.shouldResume) { self.resume(); self.send("play") }
            }
        }
    }

    @objc private func routeChanged(_ note: Notification) {
        let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        DispatchQueue.main.async { [weak self] in   // イヤホンを抜いたら止める
            guard let self = self, self.current != nil, self.wantsPlay else { return }
            self.pause()
            self.send("pause")
        }
    }

    @objc private func toBackground() {
        guard !background, wantsPlay else { return }
        pause()
        pausedByBackground = true
        send("pause")
    }

    @objc private func toForeground() {
        guard pausedByBackground else { return }
        resume()
        send("play")
    }

    // MARK: - 重ねる音

    private func setLayers(_ map: [String: Any]) {
        let wanted = map.compactMapValues { value -> (URL, Float)? in
            guard let row = value as? [String: Any], let url = Self.url(row["u"], under: ["/bgm_kasane/"]),
                  let level = (row["v"] as? NSNumber)?.floatValue, level > 0 else { return nil }
            return (url, min(1, level))
        }
        layerWanted = wanted.mapValues { $0.1 }
        for (name, layer) in layers where wanted[name] == nil {
            layer.looper.disableLooping()
            layer.player.removeAllItems()
            layers[name] = nil
        }
        for (name, value) in wanted {
            if layers[name] != nil { layers[name]?.level = value.1; continue }
            IrotohaSongFile.get(value.0) { [weak self] file in
                guard let self = self, let file = file, let level = self.layerWanted[name], self.layers[name] == nil, self.current != nil else { return }
                let queue = AVQueuePlayer()
                self.layers[name] = (queue, AVPlayerLooper(player: queue, templateItem: self.makeItem(file)), level)
                self.applyVolume()
                if self.wantsPlay, !self.loading { self.playLayers() }
            }
        }
        applyVolume()
    }

    private func playLayers() { layers.values.forEach { $0.player.play() } }

    // MARK: - 眠る・集中のタイマー

    private func setTimer(_ map: [String: Any]) {
        clearTimer()
        guard let kind = map["k"] as? String, ["sleep", "focus"].contains(kind) else { return }
        timerKind = kind
        guard let end = (map["end"] as? NSNumber)?.doubleValue, end > 0 else { return }   // end が無い＝眠るまで
        timerEnd = Date(timeIntervalSince1970: end / 1000)
        let made = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(made, forMode: .common)
        ticker = made
    }

    private func clearTimer() {
        ticker?.invalidate()
        ticker = nil
        timerKind = ""
        timerEnd = nil
        gain = 1
        applyVolume()
    }

    private func tick() {
        guard let end = timerEnd, current != nil else { return }
        let left = end.timeIntervalSinceNow, fade: TimeInterval = timerKind == "sleep" ? 180 : 12
        if left > 0 {
            gain = left < fade ? Float(max(0.03, left / fade)) : 1
            applyVolume()
        } else if timerKind == "sleep" {
            stop()
            send("stop")
        } else {
            clearTimer()
            pause()
            send("pause")
        }
    }

    // MARK: - ロック画面

    private func setUpRemote() {
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ run: @escaping (IrotohaPlayer, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] event in
                guard let self = self, self.current != nil else { return .noActionableNowPlayingItem }
                run(self, event)
                return .success
            }
        }
        add(center.playCommand) { me, _ in me.resume(); me.send("play") }
        add(center.pauseCommand) { me, _ in me.pause(); me.send("pause") }
        add(center.togglePlayPauseCommand) { me, _ in
            if me.wantsPlay { me.pause(); me.send("pause") } else { me.resume(); me.send("play") }
        }
        add(center.nextTrackCommand) { me, _ in me.step(1) }
        add(center.previousTrackCommand) { me, _ in me.step(-1) }
        add(center.changePlaybackPositionCommand) { me, event in
            if let event = event as? MPChangePlaybackPositionCommandEvent { me.seek(event.positionTime) }
        }
        setRemote(false)
    }

    private func setRemote(_ on: Bool) {
        let center = MPRemoteCommandCenter.shared()
        [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand,
         center.previousTrackCommand, center.changePlaybackPositionCommand].forEach { $0.isEnabled = on }
    }

    private func updateNowPlaying() {
        guard let slot = current else { return }
        let song = songs[slot.index]
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title, MPMediaItemPropertyArtist: "色と葉占い", MPMediaItemPropertyAlbumTitle: "色と葉占いの BGM",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position(), MPNowPlayingInfoPropertyPlaybackRate: wantsPlay ? 1.0 : 0.0
        ]
        if duration() > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration() }
        if let art = song.art {
            if let kept = artwork, kept.url == art { info[MPMediaItemPropertyArtwork] = kept.image } else { loadArt(art) }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = wantsPlay ? .playing : .paused
    }

    private var loadingArt: URL?
    private func loadArt(_ url: URL) {
        guard loadingArt != url else { return }
        loadingArt = url
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, data.count < 8_000_000, let image = UIImage(data: data) else { return }
            let made = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            DispatchQueue.main.async {
                self?.artwork = (url, made)
                self?.updateNowPlaying()
            }
        }.resume()
    }

    // MARK: - いまの様子

    private func position() -> Double {
        guard let item = current?.item else { return startSeconds }
        let seconds = item.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : 0
    }

    private func duration() -> Double {
        let seconds = current?.item?.duration.seconds ?? 0
        return seconds.isFinite ? max(0, seconds) : 0
    }

    private func markHeard() {
        if let from = heardFrom { heard += Date().timeIntervalSince(from) }
        heardFrom = nil
    }

    private func send(_ kind: String) { emit?(state(kind)) }

    /// n＝曲の名前（無ければ止まっている）・t と d＝秒・p＝一時停止・r＝本当に音が進んでいる・o＝いまの並び・c＝受けた頼みの番号
    private func state(_ kind: String) -> [String: Any] {
        sequence += 1
        var out: [String: Any] = ["k": kind, "s": sequence, "c": command]
        guard let slot = current else { return out }
        out["n"] = songs[slot.index].name
        out["t"] = position()
        out["d"] = duration()
        out["p"] = !wantsPlay
        out["r"] = player.timeControlStatus == .playing
        out["o"] = songs.map { $0.name }
        out["bg"] = background
        out["l"] = layers.values.filter { $0.player.timeControlStatus == .playing }.count   // いま鳴っている重ねる音の数
        if !timerKind.isEmpty { out["tm"] = ["k": timerKind, "end": (timerEnd?.timeIntervalSince1970 ?? 0) * 1000] }
        return out
    }
}

/// 曲のファイルを端末（Caches/bgm）に保存して使う。住所の版（?v=）が変わったら取り直す。多くて80個まで
enum IrotohaSongFile {
    private static let folder: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("bgm", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// done はメインで呼ぶ。取れなければ nil
    static func get(_ url: URL, done: @escaping (URL?) -> Void) {
        let version = (url.query ?? "").filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(40)
        let kind = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
        let file = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-" + version + "." + kind)
        if FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            DispatchQueue.main.async { done(file) }
            return
        }
        URLSession.shared.downloadTask(with: url) { temporary, response, _ in
            var result: URL?
            if let temporary = temporary, (response as? HTTPURLResponse)?.statusCode == 200, response?.mimeType?.hasPrefix("audio/") == true {
                if !FileManager.default.fileExists(atPath: file.path) { try? FileManager.default.moveItem(at: temporary, to: file) }
                if FileManager.default.fileExists(atPath: file.path) { result = file }
            }
            DispatchQueue.main.async {
                done(result)
                trim()
            }
        }.resume()
    }

    private static func trim() {
        let key = URLResourceKey.contentModificationDateKey
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key]), files.count > 80 else { return }
        let old = files.sorted { ((try? $0.resourceValues(forKeys: [key]))?.contentModificationDate ?? .distantPast) < ((try? $1.resourceValues(forKeys: [key]))?.contentModificationDate ?? .distantPast) }
        old.prefix(files.count - 80).forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
