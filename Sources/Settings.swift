import AppKit
import SwiftUI

/// 选界面语言,选完马上生效。标签两种文字都写:看不懂当前语言的人也找得到
struct LanguagePicker: View {
    @AppStorage("language") private var language = ""
    var body: some View {
        Picker("语言 / Language", selection: Binding(get: { Lang.pick }, set: { l in
            let was = Lang.chinese; Lang.pick = l; language = l.rawValue
            if Lang.chinese != was { Prefs.tongue = Lang.chinese ? "zh-CN" : "en-AU" }
            NotificationCenter.default.post(name: .language, object: nil)
        })) { Text(L("跟随系统", "Same as macOS")).tag(Lang.auto); Text(verbatim: "简体中文").tag(Lang.zh); Text(verbatim: "English").tag(Lang.en) }
    }
}

struct SettingsView: View {
    @AppStorage("language") private var language = ""
    @State private var all = Prefs.sources
    @State private var pick = Prefs.current.id
    @State private var key = ""
    @State private var models: [String] = []
    @State private var note = ""; @State private var guide = CommandLine.arguments.contains("--guide"); @State private var waiting = false; @State private var boot = Boot.on; @State private var news = News.on
    @State private var busy = false
    @State var tab = 0
    @State private var hidden = Prefs.hidden
    @State private var voice = Prefs.voice
    @State private var vs = Prefs.voiceSource
    @State private var vname = Prefs.voiceName
    @State private var vkey = ""
    @State private var tongue = Prefs.tongue
    @State private var about = Prefs.about
    @State private var troubles = Prefs.troubles
    @State private var share = Prefs.share == true
    var mouth: Mouth
    var changed: () -> Void
    private var i: Int { all.firstIndex { $0.id == pick } ?? 0 }
    private var fixed: Bool { all[i].kind == .mac }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { Text("AI").tag(0); Text(L("声音", "Voice")).tag(1); Text(L("隐私", "Privacy")).tag(2); Text(L("通用", "General")).tag(3) }.pickerStyle(.segmented).labelsHidden().controlSize(.large).padding(.horizontal, 20).padding(.top, 14)
            Group { if tab == 0 { brain } else if tab == 1 { sound } else if tab == 2 { privacy } else { words } }.frame(height: 390)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(3); Spacer()
                Button(L("存好", "Save")) { work { try store(); if let p = all[i].problem { throw Failure(p) }; Prefs.current = all[i]; changed(); note = all[i].tested ? L("✅ 已存好，用\(all[i].name)", "✅ Saved. Using \(all[i].name)") : L("已存好。建议到「AI」点一下「测试」", "Saved. Try the test under AI") } }.buttonStyle(.borderedProminent).tint(.jade).controlSize(.large)
            }.disabled(busy).padding(16)
        }.frame(width: 540).onChange(of: pick) { key = ""; models = []; note = "" }
        .onReceive(NotificationCenter.default.publisher(for: .language)) { _ in tongue = Prefs.tongue; note = ""; for s in Prefs.sources { if let j = all.firstIndex(where: { $0.id == s.id }) { all[j].name = s.name } } }
    }
    private var words: some View {
        Form {
            Section { LanguagePicker() } footer: { Text(L("选了马上生效。「我说」哪种话也会跟着换，在「声音」里能单独改。它回答你时，一直用你说的那种语言。", "Takes effect right away. “I speak” changes with it; set it separately under Voice. Ruyi always answers in the language you use.")).foregroundStyle(.secondary) }
            Section { Toggle(L("开机自动打开", "Open at login"), isOn: Binding(get: { boot }, set: { v in do { note = try Boot.set(v) } catch { note = "❌ \(error.localizedDescription)" }; boot = Boot.on })) } footer: { Text(L("开机后安静待在菜单栏，按 ⌥空格 叫它。", "It waits quietly in the menu bar. Press ⌥Space to call it.")).foregroundStyle(.secondary) }
            Section {
                Toggle(L("有新版时告诉我", "Tell me about new versions"), isOn: Binding(get: { news }, set: { news = $0; News.on = $0; if !$0 { News.shared.newer = nil } }))
                HStack { Text(L("现在是 \(News.mine)", "You have \(News.mine)")); Spacer(); Button(L("现在查一下", "Check now")) { work { note = try await News.shared.check(asked: true).map { L("有新版 \($0)，在面板上点「去下载」", "Version \($0) is out. Click Download in the panel") } ?? L("✅ 已经是最新的", "✅ You have the latest version") } } }
            } footer: { Text(L("每天看一眼官网上的版本号，不带你的任何信息。下载和安装都由你来点。", "Looks up the version number on our website once a day and sends nothing about you. You decide when to download.")).foregroundStyle(.secondary) }
        }.formStyle(.grouped)
    }
    private var brain: some View {
        Form {
            if Lang.chinese { bailian; router } else { router }
            Section {
                Picker(L("用哪个", "Use"), selection: $pick) { ForEach(all) { Text($0.name).tag($0.id) } }
                if !fixed {
                    TextField(L("网址", "URL"), text: $all[i].base, prompt: Text("https://…/v1"))
                    HStack {
                        TextField(L("模型", "Model"), text: $all[i].model, prompt: Text(L("模型名", "Model name")))
                        if models.isEmpty, !all[i].picks.isEmpty { Menu(L("推荐", "Suggested")) { ForEach(all[i].picks, id: \.model) { m in Button(m.name) { all[i].model = m.model; all[i].tested = false } } }.fixedSize() }
                        if !models.isEmpty { Menu(L("选", "Pick")) { ForEach(models, id: \.self) { m in Button(m) { all[i].model = m } } }.fixedSize() }
                        Button(L("拉列表", "Load list")) { work { try store(); models = try await Brain.models(all[i]); note = L("有 \(models.count) 个模型，点「选」", "\(models.count) models. Click Pick") } }
                    }
                    SecureField("API key", text: $key, prompt: Text(all[i].key == nil ? L("填在这里，只存进钥匙串", "Paste here. Stored only in Keychain") : L("已存在钥匙串，要换就重填", "Already in Keychain. Paste to replace")))
                } else { LabeledContent(L("模型", "Model"), value: all[i].model) }
            } footer: {
                Text(all[i].cloud && !all[i].host.isEmpty ? L("☁️ 云端：干活时屏幕画面会发到 \(all[i].host),按它的价钱收费。", "☁️ Cloud: while working, your screen is sent to \(all[i].host) and billed at its rates.") : L("🏠 画面只在你自己的机器之间传。", "🏠 Your screen stays on your own machines."))
                    .foregroundStyle(all[i].cloud && !all[i].host.isEmpty ? .orange : .secondary)
            }
            Section { TextField(L("关于我", "About me"), text: $about, prompt: Text(L("比如：我在悉尼", "e.g. I live in Sydney"))) } footer: { Text(L("它干活时会参考。用云端模型时，这句话也会发过去。", "Ruyi keeps this in mind while working. With a cloud model, it is sent along too.")).foregroundStyle(.secondary) }
            HStack { Button(L("测试看图和点击", "Test seeing and clicking")) { work { try store(); let (s, t) = try await Calibrate.run(all[i]); all[i] = s; Prefs.sources = all; note = t } }.disabled(busy); Text(L("用一张假界面问 4 到 8 次，不发你的屏幕", "Asks 4 to 8 times about a fake window. Your screen is not sent")).font(.callout).foregroundStyle(.secondary) }
        }.formStyle(.grouped)
    }
    private var sound: some View {
        Form {
            Section {
                Picker(L("嗓音", "Voice"), selection: $voice) {
                    Text(L("系统自带", "Built into macOS")).tag(Mouth.Kind.system); if Prefs.macHost != nil { Text(L("如意嗓音（另一台 Mac）", "Ruyi voice (other Mac)")).tag(Mouth.Kind.mac) }; Text(L("语音接口（OpenAI 格式）", "Speech API (OpenAI format)")).tag(Mouth.Kind.api)
                }
                if voice == .api {
                    TextField(L("网址", "URL"), text: $vs.base, prompt: Text("https://…/v1")); TextField(L("模型", "Model"), text: $vs.model); TextField(L("声音名", "Voice name"), text: $vname)
                    SecureField("API key", text: $vkey, prompt: Text(vs.key == nil ? L("填在这里，只存进钥匙串", "Paste here. Stored only in Keychain") : L("已存在钥匙串，要换就重填", "Already in Keychain. Paste to replace")))
                }
                Picker(L("我说", "I speak"), selection: $tongue) { Text(L("普通话", "普通话 (Mandarin)")).tag("zh-CN"); Text(L("粤语", "粵語 (Cantonese)")).tag("zh-HK"); Text("English").tag("en-AU") }
                HStack { Button(L("试听", "Listen")) { work { try store(); await Mouth.warm(); try mouth.sample() } }; Spacer() }
            } header: { Text(L("声音", "Voice")) } footer: {
                Text(voice == .api && vs.cloud ? L("☁️ 它要说的话会发到 \(vs.host),按它的价钱收费。你说的话只在本机识别。", "☁️ What Ruyi says is sent to \(vs.host) and billed at its rates. Your own speech is recognised only on this Mac.") : voice == .system ? L("想更自然：系统设置 → 辅助功能 → 朗读内容 → 系统声音，下载「高级」音质，这里会自动用上。", "For a more natural voice: System Settings → Accessibility → Read & Speak → System voice, and download a Premium voice. Ruyi picks it up by itself.") : L("你说的话只在本机识别。", "Your speech is recognised only on this Mac.")).foregroundStyle(voice == .api && vs.cloud ? .orange : .secondary)
            }
        }.formStyle(.grouped)
    }
    private var privacy: some View {
        Form {
            Section { TextField(L("App 名", "App names"), text: $hidden) } header: { Text(L("不给云端模型看的 App", "Apps hidden from cloud models")) } footer: { Text(L("用逗号隔开。这些窗口会从画面里整个去掉；本地模型不受影响。", "Separate with commas. Their windows are removed from the picture. Local models are not affected.")).foregroundStyle(.secondary) }
            Section { Label(L("你说的话只在这台 Mac 上识别，不上传", "Your speech is recognised on this Mac and never uploaded"), systemImage: "mic"); Label(L("API key 只存在钥匙串", "API keys are stored only in Keychain"), systemImage: "key"); Label(L("删除、发送、付款、下载、安装先问你；密码框不碰", "Asks before deleting, sending, paying, downloading or installing. Never touches password fields"), systemImage: "hand.raised") } header: { Text(L("一直这样", "Always")) }
            Section {
                Toggle(L("没做成时记一条", "Keep a log when something fails"), isOn: $troubles)
                if Troubles.inbox != nil { Toggle(L("自动把记录发给作者，帮忙改进", "Send the log to the author to help improve Ruyi"), isOn: $share).disabled(!troubles) }
                Button(L("导出问题记录…", "Export Problem Log…")) { Troubles.export() }
            } header: { Text(L("问题记录", "Problem log")) } footer: { Text(L("只有动作种类、结果、版本和模型名。没有你说的话、文件名、网址、输入的字和截图。", "Only action types, results, version and model name. Never your words, file names, web addresses, typed text or screenshots.")).foregroundStyle(.secondary) }
        }.formStyle(.grouped)
    }
    private var bailian: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(L("在国内：用阿里云百炼", "In China: Alibaba Cloud")).font(.headline); Text(L("三步接好，按用量付费，新用户通常有免费额度。", "Three steps. Pay for what you use; new users usually get a free quota.")).font(.callout).foregroundStyle(.secondary) }
                Spacer(); Button(guide ? L("收起", "Hide") : hasBailian ? L("换 key", "Replace key") : L("接上", "Connect")) { guide.toggle() }
            }
            if guide { BailianGuide(busy: $busy) { n in all = Prefs.sources; pick = Prefs.current.id; changed(); guide = false; DispatchQueue.main.async { note = n } } }
        }
    }
    private var hasBailian: Bool { all.first { $0.id == "dashscope" }?.key != nil }
    private var router: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(L("在国外：登录 OpenRouter", "Easiest: sign in to OpenRouter")).font(.headline); Text(L("在浏览器里登录、点同意就接好，不用找 key。", "Sign in and approve in your browser. No key to find.")).font(.callout).foregroundStyle(.secondary) }
                Spacer(); if joined { Button(L("充值", "Add credit")) { NSWorkspace.shared.open(Login.credits) } }
                Button(waiting ? L("再打开网页", "Open page again") : joined ? L("重新登录", "Sign in again") : L("登录", "Sign in")) { login() }
            }
        } footer: { Text(L("要先在 OpenRouter 充一点钱，按用量扣。登录页会预填 5 美元的花费上限，可以改。", "Add a little credit at OpenRouter first; you pay for what you use. The sign-in page suggests a $5 limit, which you can change.")).foregroundStyle(.secondary) }
    }
    private var joined: Bool { all.first { $0.id == "openrouter" }?.key != nil }
    private func login() {
        if let p = Login.page { NSWorkspace.shared.open(p); return }; guard !busy else { return }
        work { waiting = true; note = L("在浏览器里登录，点同意。注册完没跳回来？再点一次「再打开网页」", "Sign in and approve in your browser. Signed up but didn’t come back here? Click Open page again")
            defer { waiting = false; all = Prefs.sources; pick = Prefs.current.id; changed() }
            let n = try await Login.connect(); DispatchQueue.main.async { note = n } }      // 换了 pick 会清空 note,晚一步再写
    }
    private func store() throws {
        all[i].base = all[i].base.trimmingCharacters(in: .whitespacesAndNewlines); while all[i].base.hasSuffix("/") { all[i].base.removeLast() }
        all[i].model = all[i].model.trimmingCharacters(in: .whitespacesAndNewlines)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines); if !k.isEmpty { try all[i].save(key: k); key = "" }
        Prefs.sources = all; Prefs.hidden = hidden; Prefs.troubles = troubles
        if Troubles.inbox != nil, share || Prefs.share != nil { Troubles.allow(share) }
        vs.base = vs.base.trimmingCharacters(in: .whitespacesAndNewlines); while vs.base.hasSuffix("/") { vs.base.removeLast() }
        let v = vkey.trimmingCharacters(in: .whitespacesAndNewlines); if !v.isEmpty { try vs.save(key: v); vkey = "" }
        Prefs.voice = voice; Prefs.voiceSource = vs; Prefs.voiceName = vname; Prefs.tongue = tongue; Prefs.about = about.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private func work(_ f: @escaping () async throws -> Void) {
        busy = true; note = ""
        Task { @MainActor in do { try await f() } catch { note = "❌ \(error.localizedDescription)" }; busy = false }
    }
}
