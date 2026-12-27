import SwiftUI

extension Color { static let jade = Color(red: 0.16, green: 0.55, blue: 0.36) }

/// 玉如意:外圈说明它在干什么。听 = 随你的声音胀缩;想 = 转圈;说 = 一圈圈荡开;等你点头 = 橙色
struct Orb: View {
    enum Mood { case idle, listen, work, ask, wait }
    let mood: Mood; let level: () -> Float, talking: () -> Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: mood == .idle || still)) { c in
            ZStack { ring(c.date.timeIntervalSinceReferenceDate, CGFloat(min(level() * 9, 1))); stamp }
        }.frame(width: 56, height: 56).accessibilityHidden(true)
    }
    static let art = Bundle.main.image(forResource: "ruyi") ?? NSImage(), head = Bundle.main.image(forResource: "head") ?? NSImage()
    private var stamp: some View { Image(nsImage: Orb.head).resizable().interpolation(.high).frame(width: 44, height: 44).clipShape(Circle()).overlay(Circle().stroke(Color(red: 0.83, green: 0.66, blue: 0.30), lineWidth: 1)) }
    @ViewBuilder private func ring(_ t: Double, _ v: CGFloat) -> some View {
        if talking() { wave(t); wave(t + 0.55) }
        else {
            switch mood {
            case .idle: Color.clear
            case .listen: Circle().fill(Color.jade.opacity(0.22)).scaleEffect(0.82 + v * 0.35)
            case .work: Circle().trim(from: 0, to: 0.7).stroke(AngularGradient(colors: [Color.jade.opacity(0), Color.jade], center: .center, startAngle: .zero, endAngle: .degrees(252)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.radians(t * 4))
            case .ask: Circle().stroke(Color.orange, lineWidth: 3).opacity(0.55 + 0.45 * sin(t * 4))
            case .wait: Circle().stroke(Color.yellow, style: StrokeStyle(lineWidth: 2.5, dash: [4, 4]))
            }
        }
    }
    private func wave(_ t: Double) -> some View {
        let p = (t * 0.9).truncatingRemainder(dividingBy: 1); return Circle().stroke(Color.jade.opacity(0.7 * (1 - p)), lineWidth: 2).scaleEffect(0.8 + p * 0.45)
    }
}

struct PanelView: View {
    @ObservedObject var news = News.shared; @ObservedObject var agent: Agent; @ObservedObject var ears: Ears
    @AppStorage("language") private var language = ""      // 换了语言就重画
    @State private var text = ""; @State private var open = false; @State private var naming = false; @State private var name = ""; @FocusState private var focus: Bool
    private var mood: Orb.Mood { agent.question != nil ? .ask : agent.paused ? .wait : agent.running ? .work : ears.on ? .listen : .idle }
    private static var tries: [String] { Lang.chinese ? ["看看桌面上都有什么", "用计算器算 128 乘 47", "打开天气，告诉我明天热不热"] : ["What’s on my desktop?", "Work out 128 × 47 in Calculator", "Open Weather. Is tomorrow hot?"] }
    private func go(_ s: String) { agent.submit(s); text = ""; open = false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Orb(mood: mood, level: ears.level, talking: { ears.mouth.speaking })
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.system(size: 15, weight: .semibold)).lineLimit(8).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if let s = sub { Text(s).font(.callout).foregroundStyle(.secondary).lineLimit(2).contentTransition(.opacity) }
                }.frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                Menu {
                    let kept = Routines.load()
                    if !kept.isEmpty { Menu(L("再做一次", "Do Again")) { ForEach(kept, id: \.name) { k in Button(k.name) { go(k.name) } }; Divider(); Menu(L("删掉", "Remove")) { ForEach(kept, id: \.name) { k in Button(k.name) { try? Routines.drop(k.name) } } } }.disabled(agent.running) }
                    Button(L("设置…", "Settings…")) { NSApp.sendAction(#selector(App.settings), to: NSApp.delegate, from: nil) }.disabled(agent.running)
                    Button(L("关于如意", "About Ruyi")) { NSApp.sendAction(#selector(App.about), to: NSApp.delegate, from: nil) }
                    Button(L("导出问题记录…", "Export Problem Log…")) { NSApp.sendAction(#selector(App.troubles), to: NSApp.delegate, from: nil) }.disabled(agent.running)
                    Divider(); Button(L("收起面板", "Hide Panel")) { NSApp.sendAction(#selector(App.tuck), to: NSApp.delegate, from: nil) }; Button(L("退出如意", "Quit Ruyi")) { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(.secondary).accessibilityLabel(L("更多", "More"))
            }
            if let q = agent.question {
                VStack(alignment: .leading, spacing: 10) {
                    Label(L("我想\(q)", "I’d like to \(q)"), systemImage: "hand.raised.fill").font(.callout.weight(.medium)).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                    HStack { Button(L("不要", "Don’t")) { agent.decide(false) }.controlSize(.large); Button { agent.decide(true) } label: { Text(L("允许", "Allow")).fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 30).background(Color.jade, in: Capsule()) }.buttonStyle(.plain) }
                }.padding(12).background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
            }
            if let p = ears.problem { Label(p, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange) }
            if !agent.steps.isEmpty { trail }
            else if !agent.running { FlowRow { ForEach(Self.tries, id: \.self) { s in Button(s) { go(s) }.buttonStyle(.plain).font(.callout).padding(.horizontal, 11).padding(.vertical, 6).background(.primary.opacity(0.07), in: Capsule()) } } }
            if !agent.running, !agent.receipt.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(L("动了 \(agent.receipt.count) 处", "\(agent.receipt.count) \(agent.receipt.count == 1 ? "change" : "changes")")).font(.callout.weight(.medium)); Spacer(); Button(L("撤回", "Undo")) { agent.undo() }.controlSize(.small) }
                    ForEach(Array(Ledger.lines(agent.receipt).prefix(6).enumerated()), id: \.offset) { Text($0.element).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).fixedSize(horizontal: false, vertical: true) }
                    if Ledger.lines(agent.receipt).count > 6 { Text(L("…其余在「过程」里", "…the rest is under Steps")).font(.caption).foregroundStyle(.secondary) }
                }.padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }
            if naming, agent.made != nil {
                HStack { TextField(L("起个名字，下次说它就行", "Name it. Next time just say the name"), text: $name).textFieldStyle(.roundedBorder).onSubmit { agent.keep(name); naming = false }; Button(L("存", "Save")) { agent.keep(name); naming = false }; Button(L("算了", "Cancel")) { naming = false } }.controlSize(.small)
            }
            HStack(spacing: 8) {
                Button { ears.toggle() } label: { Image(systemName: ears.on ? "mic.fill" : "mic").font(.system(size: 15, weight: .medium)).frame(width: 32, height: 32).foregroundStyle(ears.on ? .white : .primary).background(ears.on ? AnyShapeStyle(Color.jade) : AnyShapeStyle(.primary.opacity(0.08)), in: Circle()) }
                    .buttonStyle(.plain).help(ears.on ? L("关麦克风", "Turn mic off") : L("开麦克风，用说的", "Turn mic on and just talk")).accessibilityLabel(ears.on ? L("关麦克风", "Turn mic off") : L("开麦克风", "Turn mic on"))
                TextField(agent.running ? L("随时改口…", "Change your mind any time…") : L("要我做什么？", "What should I do?"), text: $text).textFieldStyle(.plain).font(.system(size: 14)).focused($focus).onSubmit { go(text) }
                if agent.running { round("stop.fill", L("停止", "Stop"), .red) { agent.stop() } }
                else if !text.isEmpty { round("arrow.up", L("开始", "Go"), .jade) { go(text) } }
            }.padding(5).background(.primary.opacity(0.06), in: Capsule())
            if agent.offer, !agent.running {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("以后没做成时，把问题记录发给作者帮忙改进？只有动作和结果，没有你说的话、文件名和截图。", "When something fails, send the problem log to the author to help improve Ruyi? Only actions and results. Never your words, file names or screenshots.")).font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack { Button(L("先看看内容", "See what’s in it")) { Troubles.preview() }; Spacer(); Button(L("不发", "Don’t send")) { Troubles.allow(false); agent.offer = false }; Button(L("允许", "Allow")) { Troubles.allow(true); agent.offer = false } }.controlSize(.small)
                }.padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }
            if let v = news.newer, !agent.running {
                HStack { Label(L("有新版 \(v)", "Version \(v) is out"), systemImage: "arrow.down.circle.fill").font(.callout); Spacer(); Button(L("以后再说", "Later")) { news.skip() }; Button(L("去下载", "Download")) { news.open() } }.controlSize(.small).padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 5) {
                Button { NSApp.sendAction(#selector(App.settings), to: NSApp.delegate, from: nil) } label: { Label(agent.source.cloud ? L("画面会发给 \(agent.source.name)", "Screen goes to \(agent.source.name)") : agent.source.name, systemImage: agent.source.cloud ? "cloud.fill" : "house.fill").lineLimit(1) }.buttonStyle(.plain).disabled(agent.running).help(L("换模型", "Change model"))
                Spacer()
                if !agent.running, !naming, let m = agent.made { Button { name = m.name; naming = true } label: { Label(L("存下来再做", "Save to redo"), systemImage: "arrow.clockwise") }.buttonStyle(.plain).help(L("给这件事起个名字，下次说名字我就照着做。只存在这台 Mac", "Give this a name and say it next time. Stays on this Mac")) }
                if agent.canReport { Button { agent.report() } label: { Label(L("没做对", "Got it wrong"), systemImage: "hand.thumbsdown") }.buttonStyle(.plain).help(L("记下这次的过程，留着改进。你的原话只存在这台 Mac", "Keep a record of this run for improvement. Your words stay on this Mac")) }
            }.font(.caption).foregroundStyle(agent.source.cloud ? .orange : .secondary).padding(.horizontal, 6)
        }
        .padding(14).frame(width: 400).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
        .animation(.snappy(duration: 0.25), value: agent.question).animation(.snappy(duration: 0.25), value: open)
        .onReceive(NotificationCenter.default.publisher(for: .init("focusInput"))) { _ in focus = true }
    }
    private var headline: String { ears.on && !agent.running && !ears.partial.isEmpty ? ears.partial : agent.status }
    private var sub: String? {
        if agent.running, ears.on, !ears.partial.isEmpty { return L("你:\(ears.partial)", "You: \(ears.partial)") }
        if agent.running { return agent.steps.last.map { "\($0.icon) \($0.text)" } }
        return ears.on ? (ears.partial.isEmpty ? L("在听，直接说", "Listening, just talk") : nil) : nil
    }
    private func round(_ icon: String, _ name: String, _ c: Color, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: icon).font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32).foregroundStyle(.white).background(c, in: Circle()) }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
    /// 过程默认收着,想看再展开
    private var trail: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: { Label(L("过程 \(agent.steps.count) 步", "\(agent.steps.count) steps"), systemImage: open ? "chevron.down" : "chevron.right").font(.caption.weight(.medium)).foregroundStyle(.secondary).contentShape(Rectangle()) }.buttonStyle(.plain)
            if open {
                ScrollViewReader { v in
                    ScrollView { VStack(alignment: .leading, spacing: 5) { ForEach(agent.steps) { s in HStack(alignment: .firstTextBaseline, spacing: 6) { Text(s.icon).frame(width: 18); Text(s.text).textSelection(.enabled) }.font(.callout).foregroundStyle(.secondary).id(s.id) } }.frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(height: 150).onAppear { v.scrollTo(agent.steps.last?.id, anchor: .bottom) }.onChange(of: agent.steps.count) { v.scrollTo(agent.steps.last?.id, anchor: .bottom) }
                }
            }
        }
    }
}
/// 一行放不下就换行
struct FlowRow: Layout {
    var gap: CGFloat = 7
    private func place(_ w: CGFloat, _ v: Subviews) -> ([CGPoint], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, o: [CGPoint] = []
        for s in v { let z = s.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + gap; h = 0 }; o.append(.init(x: x, y: y)); x += z.width + gap; h = max(h, z.height) }
        return (o, .init(width: w, height: y + h))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 370, subviews).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (p, s) in zip(place(b.width, subviews).0, subviews) { s.place(at: .init(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
}

/// 第一次打开:三件事打勾就能用
struct WelcomeView: View {
    var settings: () -> Void, done: () -> Void
    @AppStorage("language") private var language = ""
    @State private var screen = Permissions.screen; @State private var control = Permissions.control; @State private var brain = Prefs.chosen && !CommandLine.arguments.contains("--fresh"); @State private var guide = CommandLine.arguments.contains("--guide"); @State private var pasting = false; @State private var busy = false; @State private var note = ""
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64); VStack(alignment: .leading, spacing: 3) { Text(L("你好，我是如意", "Hi, I’m Ruyi")).font(.title2.bold()); Text(L("你说一句，我看着屏幕替你动手。先准备三样东西:", "Tell me what you want. I watch the screen and do it for you. Three things first:")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }; Spacer(minLength: 0); LanguagePicker().labelsHidden().fixedSize() }
            VStack(spacing: 0) {
                row(1, L("让我看见屏幕", "Let me see the screen"), L("系统设置里打开「屏幕录制」。开完要重新打开如意才生效。", "In System Settings, turn on Screen & System Audio Recording. Reopen Ruyi afterwards."), screen, L("去打开", "Open")) { Permissions.seen(); pane("ScreenCapture") }
                Divider().padding(.leading, 48)
                row(2, L("让我动鼠标键盘", "Let me use the mouse and keyboard"), L("系统设置里打开「辅助功能」。你一动鼠标，我就让开。", "In System Settings, turn on Accessibility. When you move the mouse, I step aside."), control, L("去打开", "Open")) { Permissions.request(); pane("Accessibility") }
                Divider().padding(.leading, 48)
                if Lang.chinese, !brain {
                    row(3, L("给我接一个 AI", "Connect an AI"), L("在国内用阿里云百炼，三步接好。按用量付费，干活时屏幕画面会发过去。", "Alibaba Cloud works in China. You pay for what you use, and your screen is sent there while I work."), false, guide ? L("收起", "Hide") : L("接上", "Connect")) { guide.toggle() }
                    if guide { BailianGuide(busy: $pasting) { _ in brain = Prefs.chosen }.padding(.leading, 48).padding([.trailing, .bottom], 12) }
                    HStack(spacing: 6) { Text(note.isEmpty ? L("人在国外？", "Outside China?") : note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Button(busy ? L("再打开网页", "Open page again") : L("登录 OpenRouter", "Sign in to OpenRouter")) { login() }.buttonStyle(.link).font(.callout); Spacer() }.padding(.leading, 48).padding([.trailing, .bottom], 12)
                } else {
                    row(3, L("给我接一个 AI", "Connect an AI"), note.isEmpty ? L("最省事：点「登录」，在浏览器里登录 OpenRouter，按用量付费，干活时屏幕画面会发过去。", "Easiest: click Sign in and approve OpenRouter in your browser. You pay for what you use, and your screen is sent there while I work.") : note, brain, busy ? L("再打开网页", "Open page again") : L("登录", "Sign in")) { login() }
                }
                HStack { Spacer(); Button(L("已有 key，或想用自己 Mac 上的 AI…", "I have a key, or want AI on my own Mac…")) { settings() }.buttonStyle(.link).font(.callout) }.padding([.horizontal, .bottom], 12)
            }.background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            if !(screen && control) { HStack(spacing: 6) { Text(L("列表里没有如意？把它的图标拖进列表就行。", "Ruyi (如意) not in the list? Drag its icon in.")).font(.callout); Button(L("找到如意图标", "Show the icon")) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }.buttonStyle(.link) } }
            Text(L("删除、发送、付款、下载、安装这类动作，我一定先停下来等你点「允许」。密码框我不碰。", "Before deleting, sending, paying, downloading or installing, I always stop and wait for you to click Allow. I never touch password fields.")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { if !screen { Button(L("重新打开如意", "Reopen Ruyi")) { relaunch() } }; Spacer(); Button(L("开始用（⌥空格）", "Start (⌥Space)")) { done() }.buttonStyle(.borderedProminent).tint(.jade).controlSize(.large).disabled(!(screen && control && brain)) }
        }.padding(24).frame(width: 500).fixedSize(horizontal: false, vertical: true)
        .onAppear { if !screen { Permissions.seen() } }      // 先登记,他点进去时列表里才有
        .onReceive(tick) { _ in screen = Permissions.screen; control = Permissions.control; if !CommandLine.arguments.contains("--fresh") { brain = Prefs.chosen } }
    }
    private func row(_ n: Int, _ t: String, _ d: String, _ ok: Bool, _ b: String, _ f: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "\(n).circle").font(.title2).foregroundStyle(ok ? .green : .jade).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.headline); Text(d).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8); if !ok { Button(b, action: f) }
        }.padding(12)
    }
    private func login() {
        if let p = Login.page { NSWorkspace.shared.open(p); return }; guard !busy else { return }; busy = true; note = L("在浏览器里登录，点同意。注册完没跳回来？再点一次「再打开网页」", "Sign in and approve in your browser. Signed up but didn’t come back here? Click Open page again")
        Task { @MainActor in do { note = try await Login.connect() } catch { note = "❌ \(error.localizedDescription)" }; busy = false; brain = Prefs.chosen }
    }
    private func pane(_ p: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(p)")!) }
    private func relaunch() { let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true; NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, _ in DispatchQueue.main.async { NSApp.terminate(nil) } } }
}
