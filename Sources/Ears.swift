import AVFoundation
import Speech

/// 耳朵:苹果本机识别,不上传。优先用 macOS 26 的新引擎(12/25 比过,准得多),语音包装不上才用旧的。它说话时也在听,你一开口它就停
@MainActor final class Ears: ObservableObject {
    @Published var on = false
    @Published var partial = ""
    @Published var problem: String?
    var heard: (String) -> Void = { _ in }, stopWord: () -> Void = {}
    let mouth = Mouth()
    private var fresh: Locale?, live: Task<Void, Never>?, feed: AsyncStream<AnalyzerInput>.Continuation?, brainy: SpeechAnalyzer?
    private var rec: SFSpeechRecognizer?, req: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, timer: Task<Void, Never>?, round = 0, tapped = false
    private let box = ReqBox()
    private var engine: AVAudioEngine { mouth.engine }

    init() {
        box.voice = { [weak self] in Task { @MainActor in self?.mouth.duck() } }
        mouth.began = { [box] in box.watch($0) }
        mouth.ended = { [weak self] in guard let self, self.on, self.partial.isEmpty else { return }; self.begin() }   // 换一段新的听,把自己的尾音丢掉
    }
    func toggle() { if on { off() } else { Task { await start() } } }
    func off() { on = false; mouth.hush(); end(); if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }; engine.stop() }
    /// 换了要听的语言:开着就重新听
    func renew() { if on { off(); Task { await start() } } }
    func speak(_ s: String) { if on { mouth.say(s) } }       // 只有开着麦克风(语音模式)才出声
    func hush() { mouth.hush() }
    var level: () -> Float { { [box] in box.now() } }

    func start() async {
        problem = nil
        guard await AVCaptureDevice.requestAccess(for: .audio) else { problem = L("麦克风权限没开：系统设置 → 隐私与安全性", "Microphone is not allowed: System Settings → Privacy & Security"); return }
        guard await tune() else { return }
        // 回声消除:从麦克风里减掉它自己的声音。麦克风和喇叭是两个设备时可能开不了,那就不用它,靠 Mouth.echo 兜底
        var f: AVAudioFormat?; for clean in [true, false] { f = open(clean); if f != nil { break } }
        guard let f else { return }; problem = nil
        Log.write("🎙 开麦 \(Int(f.sampleRate)) Hz \(f.channelCount) 声道"); on = true; begin(); Task { await Mouth.warm() }
    }
    private static let words = ["停", "停一下", "别动了", "等一下", "如意", "备忘录", "计算器", "Chrome", "Safari", "WooCommerce", "Newcastle"]
    /// 备好识别引擎。新引擎的语音包由系统从苹果下载,只下一次
    private func tune() async -> Bool {
        if let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: Prefs.tongue)) {
            do {
                if let q = try await AssetInventory.assetInstallationRequest(supporting: [Ears.make(l)]) { problem = L("第一次用，正在装苹果的语音包…", "First use: installing Apple’s speech pack…"); try await q.downloadAndInstall() }
                problem = nil; fresh = l; return true
            } catch { Log.write("⚠️ 新识别引擎用不了，改用旧的:\(error.localizedDescription)") }
        }
        fresh = nil; problem = nil
        let ok = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard ok == .authorized else { problem = L("语音识别权限没开：系统设置 → 隐私与安全性", "Speech recognition is not allowed: System Settings → Privacy & Security"); return false }
        rec = SFSpeechRecognizer(locale: Locale(identifier: Prefs.tongue))
        guard let rec, rec.isAvailable, rec.supportsOnDeviceRecognition else { problem = L("本机还没装好这种语言的识别：系统设置 → 键盘 → 听写，加上它", "This Mac can’t recognise this language yet: System Settings → Keyboard → Dictation, and add it"); return false }
        return true
    }
    private static func make(_ l: Locale) -> SpeechTranscriber { SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []) }
    /// 新引擎:一句话一个会话,旧会话晚到的字按 round 丢掉
    private func listen(_ l: Locale, _ id: Int) {
        let t = Ears.make(l), a = SpeechAnalyzer(modules: [t]), (stream, c) = AsyncStream<AnalyzerInput>.makeStream(); feed = c; brainy = a
        live = Task { [box] in
            do {
                guard let to = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Failure(L("没有合适的格式", "No suitable audio format")) }
                let x = AnalysisContext(); x.contextualStrings = [.general: Ears.words]; try await a.setContext(x)
                guard id == round else { return }
                box.set(to: to) { c.yield(AnalyzerInput(buffer: $0)) }
                try await a.start(inputSequence: stream); var sure = ""
                for try await r in t.results { let s = String(r.text.characters); if r.isFinal { sure += s }; got(r.isFinal ? sure : sure + s, false, id) }
            } catch { if !Task.isCancelled, id == round { Log.write("⚠️ 识别断了:\(error.localizedDescription)"); try? await Task.sleep(nanoseconds: 500_000_000); if id == round { begin() } } }
            await a.cancelAndFinishNow()
        }
    }
    /// 测试用:不开麦、不出声,把录音按真实速度喂进整条听话流程
    func pretend(_ path: String) async {
        if !on { guard await tune() else { Log.write("❌ \(problem ?? "")"); return }; on = true; begin(); try? await Task.sleep(nanoseconds: 800_000_000) }
        guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else { return }
        while let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 1024), (try? f.read(into: b, frameCount: 1024)) != nil, b.frameLength > 0 { box.append(b); try? await Task.sleep(nanoseconds: UInt64(Double(b.frameLength) / f.processingFormat.sampleRate * 1e9)) }
        for _ in 0..<60 { let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 1024)!; b.frameLength = 1024; box.append(b); try? await Task.sleep(nanoseconds: 42_000_000) }
    }
    private func open(_ clean: Bool) -> AVAudioFormat? {
        let input = engine.inputNode
        do {
            if input.isVoiceProcessingEnabled != clean { try input.setVoiceProcessingEnabled(clean) }
            if clean { input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min) }
            let f = input.outputFormat(forBus: 0); mouth.wire(f.sampleRate); guard f.sampleRate > 0, f.channelCount > 0 else { problem = L("没有麦克风", "No microphone found"); return nil }
            input.installTap(onBus: 0, bufferSize: 2048, format: f) { [box] b, _ in box.append(b) }; tapped = true
            engine.prepare(); try engine.start(); Log.write("🎙 回声消除\(clean ? "开" : "关")"); return f
        } catch {
            if tapped { input.removeTap(onBus: 0); tapped = false }; engine.stop(); engine.reset()
            problem = L("麦克风打不开:\(error.localizedDescription)", "Couldn’t open the microphone: \(error.localizedDescription)"); Log.write("⚠️ 回声消除\(clean ? "开" : "关")时麦克风打不开:\(error.localizedDescription)"); return nil
        }
    }
    private func begin() {
        guard on else { return }
        end(); round += 1; let id = round
        if let fresh { listen(fresh, id); return }
        let r = SFSpeechAudioBufferRecognitionRequest(); r.requiresOnDeviceRecognition = true; r.shouldReportPartialResults = true; r.addsPunctuation = false
        r.contextualStrings = Ears.words
        req = r; box.set { r.append($0) }
        task = rec?.recognitionTask(with: r) { [weak self] res, err in
            let t = res?.bestTranscription.formattedString, fin = res?.isFinal ?? false
            Task { @MainActor in self?.got(t, fin || err != nil, id) }
        }
    }
    private func end() { timer?.cancel(); box.set(nil); feed?.finish(); feed = nil; brainy = nil; live?.cancel(); live = nil; req?.endAudio(); task?.cancel(); req = nil; task = nil; partial = "" }
    /// 喊停按读音认:识别常把「停一下」写成「听一下」「挺一下」
    nonisolated static func stop(_ t: String) -> Bool {
        // 「你先停一下」「好了停吧」:掐掉前后的虚字再认
        var t = t.filter { !$0.isWhitespace && !$0.isPunctuation }; let soft = Set("你先快就给我请哎诶嗯哦啊好了吧呀那")
        if ["算了", "不用了", "不要了", "别弄了", "别点了", "别做了", "够了"].contains(t) { return true }
        while let f = t.first, soft.contains(f), t.count > 1, !["别动", "别说", "别弄"].contains(where: t.hasPrefix) { t.removeFirst() }
        while let l = t.last, "吧啊呀了哦".contains(l), t.count > 1 { t.removeLast() }
        let p = (t.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? t).lowercased().filter { $0.isLetter }
        return ["ting", "tingting", "tingxia", "tingxialai", "tingzhi", "tingyixia", "biedong", "biedongle", "bieshuole", "bieshuo", "biedianle", "stop", "stopit", "stopnow", "pleasestop", "stopplease", "holdon", "nevermind"].contains(p)
    }
    private func got(_ t: String?, _ over: Bool, _ id: Int) {
        guard id == round, on else { return }
        let t = t?.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if let t, !t.isEmpty, t != partial {
            if mouth.speaking {
                if Mouth.echo(t, mouth.saying) { if over { begin() }; return }
                guard t.count >= 2 || Ears.stop(t) else { return }
                Log.write("✋ 你插话了，它住嘴:\(t)"); mouth.hush()
            }
            partial = t
            if Ears.stop(t) { stopWord(); begin(); return }
            timer?.cancel(); let wait = Ears.pause(t)
            // 看声音停了没有,不看字:识别出字一阵一阵的,只看字会把长句切断。背景一直吵就等 3 秒没新字
            let at = Date()
            timer = Task {
                while true {
                    try? await Task.sleep(nanoseconds: 100_000_000); if Task.isCancelled { return }
                    let idle = Date().timeIntervalSince(at); if (box.quiet() > wait && idle > 0.5) || idle > 3 { break }
                }
                // 催它把最后几个字吐完;有新字会重新计时
                if let brainy { try? await brainy.finalize(through: nil); try? await Task.sleep(nanoseconds: 200_000_000) }
                if !Task.isCancelled { self.flush() }
            }
        }
        if over { if partial.isEmpty { timer?.cancel(); Task { try? await Task.sleep(nanoseconds: 300_000_000); if id == self.round { self.begin() } } } else { flush() } }
    }
    /// 停多久算说完:平常 1 秒;话头明显没完(「然后」「帮我把」)就多等
    nonisolated static func pause(_ t: String) -> Double {
        ["然后", "再", "把", "帮我", "给我", "和", "跟", "还有", "的", "在", "到", "就是", "那个", "嗯", "如果", "因为", "and", "then", "the", "to"].contains { t.lowercased().hasSuffix($0) } ? 2.2 : 1.0
    }
    private func flush() { let t = partial; begin(); if !t.isEmpty { heard(t) } }
}
/// 麦克风线程 → 识别。回声消除开着时有好几个声道,只取第一个
final class ReqBox: @unchecked Sendable {
    private let l = NSLock(); private var sink: ((AVAudioPCMBuffer) -> Void)?, to: AVAudioFormat?, conv: AVAudioConverter?
    func set(to f: AVAudioFormat? = nil, _ x: ((AVAudioPCMBuffer) -> Void)?) { l.lock(); sink = x; to = f; conv = nil; l.unlock() }
    private func fit(_ m: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let to, to != m.format else { return m }
        if conv == nil || conv!.inputFormat != m.format { conv = AVAudioConverter(from: m.format, to: to) }
        guard let conv, let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(m.frameLength) * to.sampleRate / m.format.sampleRate) + 64) else { return nil }
        var used = false; conv.convert(to: o, error: nil) { _, s in if used { s.pointee = .noDataNow; return nil }; used = true; s.pointee = .haveData; return m }
        return o.frameLength > 0 ? o : nil
    }
    private var tape: AVAudioFile?; static let tapeTo = ProcessInfo.processInfo.environment["RUYI_TAPE"]      // 测试用：录下送去识别的声音
    func append(_ b: AVAudioPCMBuffer) {
        l.lock(); defer { l.unlock() }
        guard let m = mono(b) else { return }
        if let p = ReqBox.tapeTo { if tape == nil { tape = try? AVAudioFile(forWriting: URL(fileURLWithPath: p), settings: m.format.settings) }; try? tape?.write(from: m) }
        level(m)
        if let sink, let o = fit(m) { sink(o) }
    }
    // 它说话时盯着麦克风响度(回声已减掉):突然比刚才响很多 = 有人开口
    var voice: () -> Void = {}; private var floor: Float = 0.002, last = Date.distantPast, cur: Float = 0
    func quiet() -> Double { l.withLock { Date().timeIntervalSince(last) } }
    func now() -> Float { l.withLock { cur } }
    private var watching = false, base: Float = 0, seen = 0, loud = 0
    func watch(_ on: Bool) { l.lock(); watching = on; base = 0; seen = 0; loud = 0; l.unlock() }
    private func level(_ m: AVAudioPCMBuffer) {
        guard let p = m.floatChannelData?[0], m.frameLength > 0 else { return }
        var e: Float = 0; for i in 0..<Int(m.frameLength) { e += p[i] * p[i] }; e = (e / Float(m.frameLength)).squareRoot()
        // 底噪:往下跟得快,往上跟得慢;比底噪响 3 倍才算有人在说
        cur = e; floor = e < floor ? floor * 0.7 + e * 0.3 : min(floor * 1.003, 0.02); if e > max(0.004, floor * 3) { last = Date() }
        guard watching else { return }; seen += 1
        if seen > 8, e > max(0.012, base * 3) { loud += 1; if loud == 3 { voice() } } else { loud = 0; base = seen == 1 ? e : base * 0.9 + e * 0.1 }
    }
    private func mono(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard b.format.channelCount > 1, let s = b.floatChannelData, let f = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1), let m = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength) else { return b }
        m.frameLength = b.frameLength; let step = b.stride; for i in 0..<Int(b.frameLength) { m.floatChannelData![0][i] = s[0][i * step] }
        return m
    }
}
