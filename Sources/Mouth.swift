import AVFoundation

/// 嘴。三种来源:苹果自带(谁装上都能用)、自家另一台 Mac 上的如意嗓音、任何 OpenAI 语音接口。后两种出不了声就自动换回自带的
@MainActor final class Mouth: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
    enum Kind: String, CaseIterable { case system, mac, api }
    private(set) var saying = ""; private(set) var speaking = false { didSet { if speaking != oldValue { began(speaking) } } }
    var ended: () -> Void = {}, began: (Bool) -> Void = { _ in }
    let engine = AVAudioEngine()          // 和麦克风共用一个引擎,系统才知道哪些声音是它自己发的,好从麦克风里减掉
    private let player = AVAudioPlayerNode(), apple = AVSpeechSynthesizer(), fmt = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var id = 0, job: Task<Void, Never>?

    override init() { super.init(); apple.delegate = self; engine.attach(player) }
    func wire(_ mic: Double = 0) {
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        // 🔴 开着回声消除时,这里的采样率必须和麦克风一样,否则引擎开不了(-10875)
        guard mic > 0 else { return }; engine.connect(engine.mainMixerNode, to: engine.outputNode, format: AVAudioFormat(standardFormatWithSampleRate: mic, channels: 2))
    }

    func say(_ raw: String) {
        let t = Mouth.spoken(raw); guard !t.isEmpty else { return }
        cut(); id += 1; saying = t; player.volume = 1; speaking = true
        let my = id, kind = Prefs.voice; if kind == .system || !engine.isRunning { system(t); return }
        job = Task {
            do { try await stream(t, kind, my) } catch {
                guard my == id, !Task.isCancelled else { return }
                Log.write("⚠️ 嗓音服务没出声，改用系统声音:\(error.localizedDescription)"); player.stop(); system(t)
            }
        }
    }
    /// 设置页的「试听」
    func sample() throws {
        if !engine.isRunning { wire(); engine.prepare(); try engine.start() }
        say(L("你好呀，我是如意！想让我做什么，直接说就行。准备好了吗？", "Hi, I’m Ruyi! Just tell me what you’d like done. Ready?"))
    }
    /// 像是有人开口:先小声,听清是不是在跟它说话。1.5 秒没听出字就恢复
    func duck() {
        guard speaking else { return }; let my = id; player.volume = 0.12; apple.pauseSpeaking(at: .immediate); Log.write("🤫 有人出声，先小声")
        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); guard my == id, speaking else { return }; player.volume = 1; apple.continueSpeaking(); began(true) }
    }
    /// 立刻住嘴
    func hush() { guard speaking else { return }; cut(); speaking = false }
    private func cut() { job?.cancel(); id += 1; player.stop(); apple.stopSpeaking(at: .immediate) }
    private func finish(_ my: Int) { guard my == id, speaking else { return }; speaking = false; ended() }

    private func stream(_ t: String, _ kind: Kind, _ my: Int) async throws {
        let s = kind == .mac ? Mouth.mac : Prefs.voiceSource
        if let p = s.problem { throw Failure(p) }
        var r = URLRequest(url: URL(string: s.base + "/audio/speech")!); r.httpMethod = "POST"; r.timeoutInterval = 8
        r.setValue("application/json", forHTTPHeaderField: "Content-Type"); if kind == .api { Brain.sign(&r, s) }
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": s.model, "input": t, "voice": Prefs.voiceName, "response_format": "pcm", "instructions": Mouth.style])
        let t0 = Date(), (bytes, resp) = try await Brain.web.bytes(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(L("语音接口回了 \((resp as? HTTPURLResponse)?.statusCode ?? 0)", "The speech API answered \((resp as? HTTPURLResponse)?.statusCode ?? 0)")) }
        var d = [UInt8](), n = 0; d.reserveCapacity(4800)
        for try await b in bytes {
            d.append(b); guard d.count == 4800 else { continue }        // 0.1 秒一块
            guard my == id else { return }
            player.scheduleBuffer(buffer(d), completionHandler: nil); d.removeAll(keepingCapacity: true); n += 1
            if n == 2 { player.play(); Log.write(String(format: "🔊 首声 %.2fs", Date().timeIntervalSince(t0))) }
        }
        guard my == id else { return }
        if n == 0, d.count < 480 { throw Failure(L("没收到声音", "No sound came back")) }
        if n < 2 { player.play() }
        d += [UInt8](repeating: 0, count: 2400 + d.count % 2)
        player.scheduleBuffer(buffer(d), completionCallbackType: .dataPlayedBack) { [weak self] _ in Task { @MainActor in self?.finish(my) } }
    }
    private func buffer(_ d: [UInt8]) -> AVAudioPCMBuffer {
        let n = d.count / 2, b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { b.floatChannelData![0][i] = Float(Int16(bitPattern: UInt16(d[2 * i]) | UInt16(d[2 * i + 1]) << 8)) / 32768 }
        return b
    }

    // MARK: 苹果自带:挑装了的里面音质最好的,一句一句给语调
    private var left = 0
    private func system(_ t: String) {
        let zh = t.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }, v = Mouth.best(zh ? "zh-CN" : "en"), l = Mouth.sentences(t); left = l.count
        for s in l {
            let u = AVSpeechUtterance(string: s); u.voice = v; u.postUtteranceDelay = 0.08
            if s.hasSuffix("?") || s.hasSuffix("\u{FF1F}") { u.pitchMultiplier = 1.12 } else if s.hasSuffix("!") || s.hasSuffix("\u{FF01}") { u.pitchMultiplier = 1.08; u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.06 } else { u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.03 }
            apple.speak(u)
        }
    }
    static func best(_ lang: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(lang) && !$0.voiceTraits.contains(.isNoveltyVoice) }.max { $0.quality.rawValue < $1.quality.rawValue }.flatMap { $0.quality == .default ? nil : $0 } ?? AVSpeechSynthesisVoice(language: lang == "en" ? "en-US" : lang)
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { left -= 1; if left <= 0 { finish(id) } }

    // MARK: 自家另一台 Mac 上的嗓音服务(voice/serve.py)
    static var mac: Source { Source(id: "voice-mac", name: L("如意嗓音", "Ruyi voice"), kind: .openai, base: "http://127.0.0.1:8907/v1", model: "ruyi") }
    static func warm() async {
        guard Prefs.voice == .mac, let h = Prefs.macHost else { return }
        if await Brain.get(mac, "/models") != nil { return }
        _ = await Brain.run("/usr/bin/ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=8", h, "sh ~/AI/ruyi/start.sh"])
        if await Brain.get(mac, "/models") != nil { return }
        _ = await Brain.run("/usr/bin/ssh", ["-f", "-N", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ExitOnForwardFailure=yes", "-o", "ServerAliveInterval=30", "-L", "8907:127.0.0.1:8907", h])
        if await Brain.get(mac, "/models") == nil { Log.write("⚠️ 如意嗓音没起来，先用系统声音") }
    }

    // MARK: 说什么
    static var style: String { L("像一位聪明贴心的朋友在旁边说话：自然口语，语调有起伏，高兴时上扬，提问时尾音轻轻挑起，带一点笑意，不要播音腔。", "Speak like a bright, kind friend sitting next to them: natural and conversational, lively intonation, a light lift on questions, a hint of a smile, never like a newsreader.") }
    static var start: [String] { Lang.chinese ? ["好嘞，我来！", "没问题，交给我！", "好，我看看啊。", "收到，马上弄！"] : ["Sure, on it!", "No problem, leave it to me!", "Okay, let me have a look.", "Got it, right away!"] }
    static var change: [String] { Lang.chinese ? ["好，那我改一下。", "明白，换这个！", "行，听你的！"] : ["Okay, changing that.", "Got it, switching!", "Sure, your call!"] }
    static var still: String { L("还在弄呢，再等我一下哈。", "Still working on it, just a moment.") }
    static var tap: String { L("这个得你亲手点一下「允许」，我才敢动哦。", "You’ll need to click Allow yourself before I do this one.") }
    /// 屏幕上的写法 → 嘴里的说法
    nonisolated static func spoken(_ s: String) -> String {
        let zh = s.range(of: "\\p{Han}", options: .regularExpression) != nil || Lang.chinese && s.filter(\.isLetter).count < 4      // 按这句话的语言念,不按界面
        var t = s.replacingOccurrences(of: "https?://\\S+", with: zh ? "那个网址" : "that link", options: .regularExpression)
        for (a, b) in [("(?<=\\d),(?=\\d{3})", ""), ("[*#`_>|「」\"“”]", ""), ("\\s*°\\s*C", zh ? "度" : " degrees"), ("(?<=\\d)\\s*[×x]\\s*(?=\\d)", zh ? "乘" : " times "), ("[(\u{FF08}]", ","), ("[)\u{FF09}]", ""), ("\\s*\\n+\\s*", zh ? "。" : ". ")] { t = t.replacingOccurrences(of: a, with: b, options: .regularExpression) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines); if t.count <= 160 { return t }
        var o = ""; for x in sentences(t) { if o.count + x.count > 140 { break }; o += x }
        return (o.isEmpty ? String(t.prefix(140)) : o) + (zh ? "剩下的我写在面板上了。" : " The rest is on the panel.")
    }
    nonisolated static func sentences(_ t: String) -> [String] {
        var o: [String] = [], c = ""; for ch in t { c.append(ch); if "。!?;\u{FF01}\u{FF1F}\u{FF1B}".contains(ch) || c.hasSuffix(". ") { o.append(c); c = "" } }
        if !c.trimmingCharacters(in: .whitespaces).isEmpty { o.append(c) }; return o
    }
    /// 听到的是不是它自己刚说的:去掉标点后,听到的字大半能按顺序在它说的话里找到
    nonisolated static func echo(_ heard: String, _ said: String) -> Bool {
        func k(_ s: String) -> [Character] { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let h = k(heard), s = k(said); guard !h.isEmpty, !s.isEmpty else { return false }
        var row = [Int](repeating: 0, count: s.count + 1)
        for a in h { var p = 0; for j in 1...s.count { let q = row[j]; row[j] = a == s[j - 1] ? p + 1 : max(row[j], row[j - 1]); p = q } }
        return Double(row[s.count]) >= Double(h.count) * 0.6
    }
}
