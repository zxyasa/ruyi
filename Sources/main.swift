import AppKit
import Carbon.HIToolbox
import SwiftUI

final class Panel: NSPanel { override var canBecomeKey: Bool { true } }

@MainActor final class App: NSObject, NSApplicationDelegate {
    let agent = Agent(), ears = Ears()
    var panel: Panel!, item: NSStatusItem!, halo: NSWindow!, lastEsc = Date.distantPast, lastMouse = CGPoint.zero, hot: EventHotKeyRef?, prefs: NSWindow?, hello: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        // 菜单栏小程序没有「编辑」菜单,输入框里 ⌘V 就不灵,贴 key 会卡住:补一份看不见的
        let bar = NSMenu(), edit = NSMenu(title: "Edit"), slot = NSMenuItem(); bar.addItem(NSMenuItem()); bar.addItem(slot); slot.submenu = edit
        for (t, a, k) in [("Undo", Selector(("undo:")), "z"), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] { edit.addItem(withTitle: t, action: a, keyEquivalent: k) }
        NSApp.mainMenu = bar
        panel = Panel(contentRect: .init(x: 0, y: 0, width: 400, height: 120), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.hidesOnDeactivate = false
        let h = NSHostingController(rootView: PanelView(agent: agent, ears: ears)); h.sizingOptions = [.preferredContentSize]; panel.contentViewController = h
        if let s = NSScreen.main?.visibleFrame { panel.setFrameTopLeftPoint(.init(x: s.maxX - 420, y: s.maxY - 20)) }
        halo = NSWindow(contentRect: .init(x: 0, y: 0, width: 56, height: 56), styleMask: .borderless, backing: .buffered, defer: false)
        halo.isOpaque = false; halo.backgroundColor = .clear; halo.level = .screenSaver; halo.ignoresMouseEvents = true
        halo.contentView = NSHostingView(rootView: Circle().stroke(Color.orange, lineWidth: 5).padding(4))
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = { let i = NSImage(size: .init(width: 18, height: 18), flipped: false) { Orb.art.draw(in: $0); return true }; i.isTemplate = true; i.accessibilityDescription = "如意"; return i }(); item.button?.target = self; item.button?.action = #selector(menu)

        // 它自己点击时面板不接鼠标:模型永远点不到「允许」
        agent.releaseFocus = { [unowned self] in panel.ignoresMouseEvents = true; if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() } }
        agent.ring = { [unowned self] p in flash(p) }
        agent.speak = { [unowned self] in ears.speak($0) }
        ears.heard = { [unowned self] in hear($0) }; ears.stopWord = { [unowned self] in agent.stop() }
        watchHuman(); hotkey()
        NotificationCenter.default.addObserver(forName: .language, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.relabel() } }
        let args = CommandLine.arguments, quiet = Boot.byLogin
        if args.count == 1 { News.shared.start() }
        if let i = args.firstIndex(of: "--task"), i + 1 < args.count {
            agent.autoDeny = !args.contains("--live"); agent.submit(args[i + 1])     // --live:有人在旁边,照常弹出来问
            if let j = args.firstIndex(of: "--then"), j + 1 < args.count { Task { try? await Task.sleep(nanoseconds: 7_000_000_000); agent.submit(args[j + 1]) } }
            Task {
                while agent.running { try? await Task.sleep(nanoseconds: 200_000_000) }
                if let j = args.firstIndex(of: "--after"), j + 1 < args.count { agent.submit(args[j + 1]); while agent.running { try? await Task.sleep(nanoseconds: 200_000_000) } }     // 测试用:等做完再说第二句
                NSApp.terminate(nil)
            }
        } else if let i = args.firstIndex(of: "--hear") {   // 测试用：不出声，让识别听录音文件
ears.heard = { Log.write("👂 听成:\($0)") }; ears.stopWord = { Log.write("👂 听到「停」") }
            Task { for f in args[(i + 1)...] { Log.write("(放给它听)\((f as NSString).lastPathComponent)"); await ears.pretend(f) }; NSApp.terminate(nil) }
        } else if let i = args.firstIndex(of: "--voicetest"), i + 2 < args.count {
            // 测试用:它说长句,中途用另一个喇叭说一句装成真人(同一个喇叭会被回声消除一起减掉);只听不做事
            var got: [String] = []; ears.heard = { got.append($0); Log.write("👂 听成:\($0)") }; ears.stopWord = { got.append("停"); Log.write("👂 听到「停」") }
            Task {
                await ears.start(); if let p = ears.problem { Log.write("❌ \(p)"); NSApp.terminate(nil); return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                Log.write("(测试)它自己说，没人插话"); ears.speak("好嘞，我先看看屏幕上有什么。咦，这里有两个按钮，一个是保存，一个是取消。"); while ears.mouth.speaking { try? await Task.sleep(nanoseconds: 100_000_000) }
                try? await Task.sleep(nanoseconds: 2_500_000_000); Log.write(got.isEmpty ? "✅ 没听到自己" : "❌ 把自己当成你了:\(got)"); got = []
                for f in args[(i + 2)...] {
                    Log.write("(测试)它在说长句,1.5 秒后放 「\(f)」"); ears.speak("今天纽卡斯尔最高二十一度，会下雨，还有大风警报，海边浪也很大。出门记得带伞，开车慢一点，晚上可能会打雷，记得把阳台上的东西收进来。")
                    try? await Task.sleep(nanoseconds: 1_500_000_000); _ = await Brain.run("/usr/bin/say", ["-a", args[i + 1], "-v", "Reed (Chinese (China mainland))", f]); let still = ears.mouth.speaking
                    try? await Task.sleep(nanoseconds: 3_000_000_000); Log.write("\(still ? "❌ 没停嘴" : "✅ 停嘴了"),听到:\(got)"); ears.hush(); got = []; try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                NSApp.terminate(nil)
            }
        } else { if Permissions.missing.isEmpty, Prefs.chosen, !args.contains("--welcome") { if quiet { Log.write("开机带起来的,待在菜单栏") } else { show() } } else { welcome() }; if args.contains("--settings") { openSettings(args.firstIndex(of: "--tab").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 0) }; if args.contains("--about") { about() }
            if let i = args.firstIndex(of: "--demo"), i + 1 < args.count {      // 测试用：摆出一个状态给界面截图，不干活
                agent.steps = [.init(icon: "🗣", text: L("把桌面上的旧截图删掉", "Delete the old screenshots on my desktop")), .init(icon: "🚀", text: L("打开 Finder", "Open Finder")), .init(icon: "👆", text: L("点「桌面」", "Click “Desktop”"))]
                switch args[i + 1] { case "ask": agent.running = true; agent.question = L("点「移到废纸篓」（含「删除」）", "click “Move to Trash” (contains “trash”)"); agent.status = L("等你点头", "Waiting for your OK")
                case "news": News.shared.newer = "9.9.9"; agent.steps = []
                case "receipt": let d = URL(fileURLWithPath: "/demo/Downloads"), t = d.appendingPathComponent(L("图片", "Pictures"))
                    agent.receipt = [Change(kind: .folder, from: nil, to: t)] + ["IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg", "IMG_4.jpg"].map { Change(kind: .moved, from: d.appendingPathComponent($0), to: t.appendingPathComponent($0)) }
                    agent.status = L("下载里的 4 张照片都放进「图片」了。", "All 4 photos from Downloads are in Pictures now."); agent.canReport = true; agent.made = Routine(name: L("整理下载", "Tidy Downloads"), said: "", steps: [])
                case "work": agent.running = true; agent.status = L("在看…", "Looking…")
                default: agent.status = L("纽卡斯尔今天最高 21 度，有大风警报，出门记得带伞。", "Newcastle gets to 21 degrees today with a wind warning. Take an umbrella."); agent.canReport = true }
            }
            if let i = args.firstIndex(of: "--shoot"), i + 1 < args.count {      // 测试用:把自己开着的窗口存成图就退出,不用录屏权限
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if args.contains("--switch") { let own = Prefs.d.persistentDomain(forName: "com.micleah.ruyi") ?? [:], was = own["language"], t = own["tongue"]; Prefs.d.setVolatileDomain([:], forName: UserDefaults.argumentDomain); Lang.pick = Lang.chinese ? .en : .zh; NotificationCenter.default.post(name: .language, object: nil); try? await Task.sleep(nanoseconds: 800_000_000); defer { Prefs.d.set(was, forKey: "language"); Prefs.d.set(t, forKey: "tongue") }; save(args[i + 1]) } else { save(args[i + 1]) }
                    NSApp.terminate(nil)
                }
            } }
    }
    private func save(_ dir: String) {
        for (n, w) in [("panel", panel as NSWindow?), ("settings", prefs), ("welcome", hello)] {
            guard let w, w.isVisible, let v = w.contentView, let m = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: m); try? m.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)-\(n).png"))
        }
    }
    /// 听到一句:先应一声,别让人对着空气等
    func hear(_ t: String) {
        if ["哦", "噢", "呃", "额", "啊", "哎", "嗯哼", "um", "uh", "hmm", "oh"].contains(t.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))) { return }     // 随口一声,不是在吩咐
        if agent.question == nil, !agent.asking { ears.speak((agent.running ? Mouth.change : Mouth.start).randomElement()!) }
        let fresh = !agent.running; agent.submit(t); guard fresh else { return }
        Task { try? await Task.sleep(nanoseconds: 15_000_000_000); if agent.running, agent.question == nil, !agent.asking, !ears.mouth.speaking { ears.speak(Mouth.still) } }
    }
    @objc func menu() {
        let m = NSMenu(); m.addItem(withTitle: L("打开面板（⌥空格）", "Open Panel (⌥Space)"), action: #selector(show), keyEquivalent: "").target = self
        m.addItem(withTitle: L("设置…", "Settings…"), action: #selector(settings), keyEquivalent: "").target = self
        m.addItem(withTitle: L("关于如意", "About Ruyi"), action: #selector(about), keyEquivalent: "").target = self
        m.addItem(withTitle: L("导出问题记录…", "Export Problem Log…"), action: #selector(troubles), keyEquivalent: "").target = self; m.addItem(.separator())
        m.addItem(withTitle: L("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""); item.menu = m; item.button?.performClick(nil); item.menu = nil
    }
    @objc func settings() { openSettings(0) }
    func openSettings(_ tab: Int) {
        if agent.running { return }
        if prefs == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(tab: tab, mouth: ears.mouth, changed: { [unowned self] in agent.source = Prefs.current })))
            w.title = L("如意 · 设置", "Ruyi Settings"); w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.center(); prefs = w
        }
        NSApp.activate(); prefs?.makeKeyAndOrderFront(nil)
    }
    /// 换了界面语言:开着的窗口标题和面板上那句话跟着换
    func relabel() {
        prefs?.title = L("如意 · 设置", "Ruyi Settings"); hello?.title = L("欢迎", "Welcome")
        agent.source = Prefs.current; if !agent.running { agent.status = Agent.greeting; agent.steps = [] }; ears.renew()
    }
    func welcome() {
        let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView(settings: { [unowned self] in settings() }, done: { [unowned self] in hello?.close(); agent.source = Prefs.current; show() })))
        w.title = L("欢迎", "Welcome"); w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.center(); hello = w; NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
    @objc func troubles() { Troubles.export() }
    @objc func tuck() { panel.orderOut(nil) }
    @objc func about() {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        let t = NSAttributedString(string: L("作者 zxyasa\n看着屏幕，替你动手操作 Mac\n\n现在用的模型:\(Prefs.current.name) · \(Prefs.current.model)\n⌥空格 打开 · 说「停」或双击 Esc 停下", "By zxyasa\nWatches your screen and works your Mac for you\n\nModel in use: \(Prefs.current.name) · \(Prefs.current.model)\n⌥Space to open · say “stop” or press Esc twice to stop"), attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: p])
        NSApp.activate(); NSApp.orderFrontStandardAboutPanel(options: [.credits: t, .applicationName: L("如意", "Ruyi")])
    }
    @objc func show() { panel.ignoresMouseEvents = false; panel.makeKeyAndOrderFront(nil); NotificationCenter.default.post(name: .init("focusInput"), object: nil) }
    @objc func toggle() { if panel.isVisible, panel.isKeyWindow, !agent.running { panel.orderOut(nil) } else { show() } }
    func flash(_ p: CGPoint) {
        halo.setFrameOrigin(.init(x: p.x - 28, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y - 28)); halo.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.halo.orderOut(nil) }
    }
    func esc() { if Date().timeIntervalSince(lastEsc) < 1 { agent.stop(); ears.hush() }; lastEsc = Date() }
    /// 真人的鼠标键盘:让开。自己发的事件带记号,不算
    func watchHuman() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
        NSEvent.addGlobalMonitorForEvents(matching: mask) { e in
            if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == MAGIC { return }
            let p = NSEvent.mouseLocation, moved = e.type == .mouseMoved, key = e.type == .keyDown ? e.keyCode : 0
            MainActor.assumeIsolated {
                self.panel.ignoresMouseEvents = false
                if moved { let d = hypot(p.x - self.lastMouse.x, p.y - self.lastMouse.y); self.lastMouse = p; if d < 3 { return } }
                self.agent.human(); if key == 53 { self.esc() }
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { e in if e.keyCode == 53 { MainActor.assumeIsolated { self.esc() } }; return e }
        Task { for await q in agent.$question.values where q != nil { panel.ignoresMouseEvents = false; panel.orderFrontRegardless() } }
    }
    func hotkey() {
        var t = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in DispatchQueue.main.async { (NSApp.delegate as? App)?.toggle() }; return noErr }, 1, &t, nil, nil)
        let rc = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), EventHotKeyID(signature: 0x52555949, id: 1), GetApplicationEventTarget(), 0, &hot)
        if rc != noErr { agent.log("⚠️", L("⌥空格 被别的程序占了，从菜单栏的如意图标打开", "⌥Space is taken by another app. Open Ruyi from the menu bar icon")) }
    }
}

if CommandLine.arguments.contains("--selftest") {
    let leak = Troubles.test(), door = Login.test() + Bailian.test() + News.test() + Routines.test() + (Feel.plain("Hong Kong, 7:03\u{202F}am, 7°") == "Hong Kong, , 7°" ? [] : ["钟点"]), ok = selftest() && leak.isEmpty && door.isEmpty; print(door.isEmpty ? "✅ 登录、再做一次、新版" : "❌ 登录、再做一次、新版:\(door.joined(separator: "、"))"); print(leak.isEmpty ? "✅ 问题记录不带私人内容" : "❌ \(leak.joined(separator: "、"))")
    Task.detached { let bad = await Files.test() + Ledger.test(); print(bad.isEmpty ? "✅ 文件活、账单、撤回" : "❌ 文件活:\(bad.joined(separator: "、"))"); exit(ok && bad.isEmpty ? 0 : 1) }
    dispatchMain()
}
if let i = CommandLine.arguments.firstIndex(of: "--news-test"), i + 1 < CommandLine.arguments.count, let u = URL(string: CommandLine.arguments[i + 1]) {   // 测试用:查一次新版并打印,查完把记录恢复原样
    Task { @MainActor in
        let old = ["newsAt", "newsSeen", "newsSkip"].map { ($0, Prefs.d.object(forKey: $0)) }; defer { for (k, v) in old { Prefs.d.set(v, forKey: k) }; Prefs.d.synchronize(); exit(0) }
        do { print("第一次", try await News.shared.check(u) ?? "没有新的"); if News.shared.newer != nil { News.shared.skip(); print("说了以后再说", try await News.shared.check(u) ?? "不再提", "手动查", try await News.shared.check(u, asked: true) ?? "没有新的") } } catch { print("❌ \(error.localizedDescription)") }
    }
    dispatchMain()
}
if CommandLine.arguments.contains("--undo-trash-test") {   // 测试用:临时夹里的文件扔进废纸篓再撤回,看系统让不让拿;要用 open 启动才是如意自己的权限
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("ruyi-bin-\(UUID().uuidString)"), f = d.appendingPathComponent("如意撤回测试.txt")
    do { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try Data("x".utf8).write(to: f); _ = try Files.trash([f]); let gone = !FileManager.default.fileExists(atPath: f.path), r = Ledger.undo(Ledger.now)
        Log.write("(测试)扔废纸篓再撤回:扔了 \(gone),撤回 \(r.done),没动 \(r.left),回来了 \(FileManager.default.fileExists(atPath: f.path))") } catch { Log.write("(测试)废纸篓:\(error)") }
    try? FileManager.default.removeItem(at: d); exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--find"), i + 1 < CommandLine.arguments.count { print(Apps.find(CommandLine.arguments[i + 1])?.path ?? "没有"); exit(0) }
if CommandLine.arguments.contains("--poke") {   // 测试用：装成真人（不打记号）晃鼠标 3 秒，再过 5 秒双击 Esc
    let p0 = CGEvent(source: nil)?.location ?? .zero
    for i in 0..<30 { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .init(x: p0.x + Double(i % 2) * 30, y: p0.y), mouseButton: .left)?.post(tap: .cghidEventTap); usleep(100_000) }
    Log.write("(测试)假真人停手"); sleep(5); Log.write("(测试)双击 Esc")
    for _ in 0..<2 { for d in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: d)?.post(tap: .cghidEventTap); usleep(40_000) }; usleep(150_000) }
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--send-test"), i + 1 < CommandLine.arguments.count, let u = URL(string: CommandLine.arguments[i + 1]), ["127.0.0.1", "localhost"].contains(u.host() ?? "") || u == Troubles.inbox {   // 测试用:往收件后台发几条假记录(版本写 0.0.0,测完从库里删)
    Task { @MainActor in
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ruyi-send-\(UUID().uuidString).jsonl"), s = [Troubles.line("click", ["kind": "button"], "not done: the thing at that spot is 张三", app: "com.apple.finder") + " (no change)", Troubles.line("type", ["value": "x"], "ok, but a list opened under", app: "org.x"), "done → rejected by the check"] + Troubles.known.map { Troubles.line("file_job", ["job": "zip"], $0 + " 张三", app: nil) }
        let v = ProcessInfo.processInfo.operatingSystemVersionString
        Troubles.write((0..<12).map { _ in Trouble(day: Date().formatted(.iso8601.year().month().day()), version: "0.0.0 build 99", system: v, model: "ollama qwen4:35b-a3b-nvfp4", tongue: "zh-CN", why: "error: NSCocoaErrorDomain 4", local: true, steps: s) }, f)
        await Troubles.send(to: u, f, agreed: false); let kept = Troubles.all(f).filter { $0.sent != true }.count
        await Troubles.send(to: u, f, agreed: true); print("没同意时留着 \(kept) 条;同意后还剩 \(Troubles.all(f).filter { $0.sent != true }.count) 条"); try? FileManager.default.removeItem(at: f); exit(0)
    }
    dispatchMain()
}
if CommandLine.arguments.contains("--hotkey") {   // 测试用：真的按一次 ⌥空格
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 49, keyDown: d); e?.flags = .maskAlternate; e?.post(tap: .cghidEventTap); usleep(40_000) }; exit(0)
}
if CommandLine.arguments.contains("--calibrate") {
    Task { do { print(try await Calibrate.run(Prefs.current).1); exit(0) } catch { print("❌ \(error.localizedDescription)"); exit(1) } }; dispatchMain()
}
if let i = CommandLine.arguments.firstIndex(of: "--login-test"), i + 2 < CommandLine.arguments.count, let s = Double(CommandLine.arguments[i + 2]), CommandLine.arguments[i + 1].hasPrefix("http://127.0.0.1:") {   // 测试用:对着假 OpenRouter 走一遍,不开浏览器、不存 key
    setvbuf(stdout, nil, _IOLBF, 0)
    Task { do { let k = try await Login.key(CommandLine.arguments[i + 1], within: s) { print("网址 \($0.absoluteString)") }; print("✅ key \(k)"); exit(0) } catch { print("❌ \(error.localizedDescription)"); exit(1) } }; dispatchMain()
}
if let i = CommandLine.arguments.firstIndex(of: "--bailian-test"), i + 1 < CommandLine.arguments.count {   // 测试用:in = 拿环境变量 RUYI_KEY 真接一次;out = 拿掉这把 key,换回原来用的那个
    let v = CommandLine.arguments[i + 1]
    Task { @MainActor in
        if v == "in" { do { print(try await Bailian.connect(ProcessInfo.processInfo.environment["RUYI_KEY"] ?? "")) } catch { print("❌ \(error.localizedDescription)") } }
        else { var all = Prefs.sources; if let j = all.firstIndex(where: { $0.id == "dashscope" }), let p = Source.presets.first(where: { $0.id == "dashscope" }) { try? all[j].save(key: ""); all[j] = p; Prefs.sources = all }; if let o = all.first(where: { $0.id == v }) { Prefs.current = o } }
        print("现在用 \(Prefs.current.id),百炼\(Prefs.sources.first { $0.id == "dashscope" }?.key == nil ? "没 key" : "有 key")"); exit(0)
    }; dispatchMain()
}
if CommandLine.arguments.contains("--check") { let m = Permissions.missing; Log.write("权限:" + (m.isEmpty ? "都开了" : "缺 " + m)); print(m.isEmpty ? "✅ 权限都开了" : "❌ 缺:\(m)"); exit(m.isEmpty ? 0 : 1) }
if let i = CommandLine.arguments.firstIndex(of: "--sight"), CommandLine.arguments.count > i + 3 {   // 给 test/headless.py 用:图 字 格子位置
    let v = CommandLine.arguments, box = (try? JSONSerialization.jsonObject(with: Data(v[i + 3].utf8)) as? [[Double]]) ?? []
    if let d = FileManager.default.contents(atPath: v[i + 1]) {
        let l = Sight.all(v[i + 2], in: d, avoid: box.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }), n = v.count > i + 5 ? Double(v[i + 4]).flatMap { x in Double(v[i + 5]).map { CGPoint(x: x, y: $0) } } : nil
        if let p = Sight.pick(l, near: n) { print(p.x, p.y) } else if l.count > 1 { print(Sight.several(v[i + 2], l)) }
    }; exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--offer"), i + 1 < CommandLine.arguments.count, let d = FileManager.default.contents(atPath: CommandLine.arguments[i + 1]), let m = NSBitmapImageRep(data: d)?.cgImage { print(Sight.offer(Sight.lines(m))); exit(0) }
if CommandLine.arguments.contains("--spec") {   // 给 test/headless.py 用：同一套提示词和工具
    print(String(decoding: try! JSONSerialization.data(withJSONObject: ["system": Brain.system(false), "tools": Brain.tools(false), "model": Source.presets[0].model, "checker": Brain.checker, "verdict": Brain.verdict, "strict": Brain.strict, "strictVerdict": Brain.strictVerdict]), as: UTF8.self)); exit(0)
}
if !Single.claim() {
    Log.write("已经有一个如意开着，这个不开了"); print("已经有一个如意开着")
    let me = ProcessInfo.processInfo.processIdentifier
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.micleah.ruyi").first { $0.processIdentifier != me }?.activate()
    exit(3)
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
