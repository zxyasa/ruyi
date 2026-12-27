import AppKit

/// 动手前的安全规则。纯函数,`--selftest` 会考。模型说什么都绕不过这里。
enum Verdict: Equatable { case allow, ask(String), refuse(String) }

struct Scene: Equatable {
    var app = ""            // 前台 App 的 bundle id
    var label = ""          // 点击处 / 焦点处控件的文字(辅助功能读到的)
    var role = ""           // 控件角色
    var secure = false      // 密码框
    var host = ""           // 浏览器里当前网页的主机名
}

enum Guard {
    static let riskyWords = ["发送", "发布", "发表", "提交", "删除", "移除", "废纸篓", "替换", "清空", "抹掉", "付款", "支付", "购买", "下单", "结账", "转账", "确认订单",
                             "退款", "授权", "同意", "允许", "退出登录", "注销", "卸载", "订阅", "取消订单"]
    static let riskyEnglish = ["send", "post", "publish", "submit", "delete", "remove", "erase", "trash", "bin", "replace", "pay", "buy", "purchase", "checkout",
                               "order", "transfer", "refund", "authorize", "authorise", "accept", "agree", "allow", "approve", "unsubscribe",
                               "subscribe", "uninstall", "reset", "sign out", "log out", "confirm", "merge", "deploy", "share"]
    static let terminals = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "com.microsoft.VSCode"]
    static let browsers = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.Browser"]
    /// 回车只是换行、确认搜索的 App;其余一律当「可能是发送」来问
    static let plainReturn = ["com.apple.TextEdit", "com.apple.Notes", "com.apple.calculator", "com.apple.Spotlight", "com.apple.dictionary", "com.apple.Maps"]
    static let sensitive = ["com.apple.systempreferences", "com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password",
                            "com.apple.SecurityAgent", "com.apple.UserNotificationCenter", "com.anthropic.claudefordesktop"]

    /// 账号、钱、AI 控制台这类网页:每个动作都问
    static let sensitiveHosts = ["claude.ai", "claude.com", "chatgpt.com", "openai.com", "accounts.google.com", "myaccount.google.com", "paypal.com", "stripe.com", "commbank.com.au",
                                 "westpac.com.au", "anz.com", "nab.com.au", "tyro.com", "xero.com", "my.gov.au", "ato.gov.au", "vault.bitwarden.com", "1password.com"]
    static func sensitiveHost(_ h: String) -> Bool { let h = h.lowercased(); return sensitiveHosts.contains { h == $0 || h.hasSuffix("." + $0) } }

    /// 点下去会不会往电脑里装东西、下东西(12/27:它在 App Store 点「获取」、在官网点「下载」都没问人)
    static func brings(_ s: Scene, _ target: String) -> Bool {
        if s.app == "com.apple.finder" { return false }       // 访达里的「下载」是文件夹;往「应用程序」里放东西另有规矩
        var t = (s.label + " " + target).lowercased()
        for w in ["已安装", "已下载", "下载内容", "下载记录", "下载历史", "下载文件夹", "download in progress", "downloads in progress", "download history", "downloads folder"] { t = t.replacingOccurrences(of: w, with: "") }
        if ["安装", "下载"].contains(where: { t.contains($0) }) || t.range(of: "\\b(re-?)?(install|download)\\b", options: .regularExpression) != nil { return true }
        // App Store 里「获取」和价钱按钮就是装和买;别处的 Get 太常见(Get directions),不算
        return s.app == "com.apple.AppStore" && (t.contains("获取") || t.range(of: "\\bget\\b|[$¥￥€£]\\s?\\d", options: .regularExpression) != nil)
    }
    /// 网址直接指向安装包,打开就等于下载
    static func parcel(_ url: String) -> Bool {
        let e = (URL(string: url)?.path ?? "").lowercased()
        return [".dmg", ".pkg", ".mpkg", ".iso", ".zip", ".exe", ".msi", ".xip"].contains { e.hasSuffix($0) }
    }
    static func bringing(_ s: Scene, _ name: String) -> Verdict {
        let at = s.host.isEmpty ? called(s.app) : s.host
        // 系统给的名字会重复(「Get Get, In-App Purchases Get, In-App Purchases」),念出来只要第一段、去掉连着的重字
        let name = name.split(whereSeparator: { ",，".contains($0) }).first.map { $0.split(separator: " ").reduce(into: [Substring]()) { if $0.last != $1 { $0.append($1) } }.joined(separator: " ") } ?? name
        return .ask(L("在「\(at)」点「\(name)」(会往这台 Mac 上下载或安装东西)", "click “\(name)” in \(at) (this downloads or installs something on this Mac)"))
    }

    /// 说给人听的 App 名字,不念 com.xxx 这种内部代号
    static func called(_ bundle: String) -> String {
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle.split(separator: ".").last.map(String.init) ?? bundle }
        return (FileManager.default.displayName(atPath: u.path) as NSString).deletingPathExtension
    }
    /// 敏感 App 只是碰巧开在前面、他又没提到它:先叫模型去开对的 App,别拿它来问人(12/27:让找 Office,它先问能不能动 Claude)。只提醒一次,模型坚持就照常问人
    static func strayed(_ app: String, start: String, told: Bool, said: String, name: String) -> Bool {
        sensitive.contains(app) && app == start && !told && !said.localizedCaseInsensitiveContains(name)
    }

    static func riskyWord(_ s: String) -> String? {
        // 「Replace with:」「替换为」是要填的格子,不是会盖掉东西的按钮
        let t = s.lowercased().replacingOccurrences(of: "replace with", with: "").replacingOccurrences(of: "替换为", with: "")
        if let w = riskyWords.first(where: { t.contains($0) }) { return w }
        return riskyEnglish.first { t.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }
    }

    /// 回车会不会把东西发出去
    static func returnVerdict(_ s: Scene) -> Verdict {
        if plainReturn.contains(s.app) { return .allow }
        let r = s.role.lowercased()
        // 访达里回车只是给选中的文件改名:光标在文件名或文件列表上才放行,弹窗的按钮照问
        if s.app == "com.apple.finder", !s.secure, ["axtextfield", "axtextarea", "axoutline", "axlist", "axtable", "axbrowser", "axgroup", "aximage"].contains(where: { r.hasPrefix($0) }) { return .allow }
        if r.contains("search") || (browsers.contains(s.app) && isAddressBar(s)) { return .allow }
        return .ask(L("按回车(可能会发送或执行)", "press Return (this may send or run something)"))
    }

    static func isAddressBar(_ s: Scene) -> Bool {
        let l = s.label.lowercased()
        return ["address and search", "地址和搜索", "smart search", "智能搜索", "search or enter", "搜索或输入"].contains { l.contains($0) }
    }

    /// 往哪个文件夹里放东西。12/25 考卷:点「移到废纸篓」被拦后,它改把文件搬进隐藏的 .Trash
    static func place(_ path: String) -> Verdict {
        let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath(), p = u.path.lowercased(), home = NSHomeDirectory().lowercased()
        if u.pathComponents.contains(where: { $0.lowercased().hasPrefix(".trash") }) { return .ask(L("把文件移进废纸篓", "move files to the Trash")) }
        if u.pathComponents.contains(where: { $0.hasPrefix(".") }) { return .refuse(L("不往隐藏文件夹里放东西", "nothing goes into hidden folders")) }
        let own = ["/system", "/library", "/applications", "/usr", "/bin", "/sbin", "/etc", "/private/etc", "/private/var", home + "/library", home + "/public", home + "/applications"]
        return p == "/" || own.contains { p == $0 || p.hasPrefix($0 + "/") } ? .ask(L("往「\(u.path)」里放东西", "put things in “\(u.path)”")) : .allow
    }

    static func check(_ tool: String, _ a: [String: Any], _ s: Scene) -> Verdict {
        let acts = ["click", "type", "key", "drag"]
        guard acts.contains(tool) else {
            if tool == "open_url" {
                let u = (a["url"] as? String ?? "").lowercased()
                guard u.hasPrefix("https://") || u.hasPrefix("http://") else { return .refuse(L("只能打开 http/https 网址", "only http/https addresses can be opened")) }
                return parcel(u) ? .ask(L("从 \(URL(string: u)?.host ?? "?") 下载「\((URL(string: u)?.lastPathComponent ?? "").prefix(60))」", "download “\((URL(string: u)?.lastPathComponent ?? "").prefix(60))” from \(URL(string: u)?.host ?? "?")")) : .allow
            }
            if tool == "new_folder" { return place(a["path"] as? String ?? "") }
            if tool == "file_job" {
                let job = (a["job"] as? String ?? "").lowercased(), from = place(a["folder"] as? String ?? "")
                if job == "trash" {      // 扔东西一定问,说清是哪几个
                    if case .refuse = from { return from }
                    let u = Files.url(a["folder"] as? String ?? ""), n = Files.parts(a["files"] as? String ?? ""), some = n.prefix(5)
                    if u.pathComponents.contains(where: { $0.hasPrefix(".") }) { return .refuse(L("不动隐藏文件夹和废纸篓里的东西", "nothing in hidden folders or the Trash is touched")) }
                    if n.contains(where: { Files.main(u.appendingPathComponent($0), home: NSHomeDirectory()) }) { return .refuse(L("不扔个人文件夹里的主文件夹", "the main folders of a home folder are never trashed")) }
                    return .ask(L("把「\(u.lastPathComponent)」里的\(some.map { "「\($0)」" }.joined())\(n.count > 5 ? "等 \(n.count) 个" : "")扔进废纸篓(还能拿回来)", "put \(some.map { "“\($0)”" }.joined(separator: ", "))\(n.count > 5 ? " and \(n.count - 5) more" : "") from “\(u.lastPathComponent)” in the Trash (you can get them back)"))
                }
                if case .allow = from {} else { return from }
                return ["tag", "rename"].contains(job) ? .allow : place(a["to"] as? String ?? "")
            }
            return .allow
        }
        if sensitive.contains(s.app) { return .ask(L("动「\(called(s.app))」这个 App(里面可能有你的账号或设置)", "work in \(called(s.app)), which may hold your accounts or settings")) }
        if sensitiveHost(s.host) { return .ask(L("在 \(s.host) 上操作", "work on \(s.host)")) }
        if s.app == "com.apple.calculator" { return .allow }      // 计算器的 Delete 只是退一格
        switch tool {
        case "click":
            let target = a["target"] as? String ?? ""
            if let w = riskyWord(s.label + " " + target) { return .ask(L("点「\(s.label.isEmpty ? target : s.label)」(含「\(w)」)", "click “\(s.label.isEmpty ? target : s.label)” (contains “\(w)”)")) }
            return brings(s, target) ? bringing(s, String((s.label.isEmpty ? target : s.label).prefix(60))) : .allow
        case "type":
            if s.secure { return .refuse(L("这是密码框,密码请本人输入", "this is a password field, please type it yourself")) }
            let text = a["text"] as? String ?? ""
            if terminals.contains(s.app) { return .ask(L("在终端/编辑器里输入:\(text.prefix(120))", "type in a terminal or editor: \(text.prefix(120))")) }
            if text.contains(where: \.isNewline), case .ask = returnVerdict(s) { return .ask(L("输入带换行的文字(换行可能等于发送):\(text.prefix(80))", "type text with a line break (which may send it): \(text.prefix(80))")) }
            return .allow
        case "key":
            let k = (a["combo"] as? String ?? "").lowercased().replacingOccurrences(of: " ", with: "")
            let parts = k.split(separator: "+").map(String.init), last = parts.last ?? ""
            if ["return", "enter"].contains(last) { return parts.count > 1 ? .ask(L("按 \(k)(常用来发送)", "press \(k) (often used to send)")) : returnVerdict(s) }
            if parts.count > 1, ["delete", "backspace"].contains(last) { return .ask(L("按 \(k)(会删东西)", "press \(k) (this deletes things)")) }
            if terminals.contains(s.app) { return .ask(L("在终端/编辑器里按 \(k)", "press \(k) in a terminal or editor")) }
            if last == "space", let w = riskyWord(s.label) { return .ask(L("用空格按下「\(s.label)」(含「\(w)」)", "press “\(s.label)” with Space (contains “\(w)”)")) }
            return last == "space" && brings(s, "") ? bringing(s, String(s.label.prefix(60))) : .allow
        default:
            return s.app == "com.apple.finder" ? .ask(L("在访达里拖动文件", "drag files in Finder")) : .allow
        }
    }
}

func selftest() -> Bool {
    let tedit = Scene(app: "com.apple.TextEdit"), chat = Scene(app: "com.tencent.xinWeChat"), chrome = Scene(app: "com.google.Chrome")
    var bar = chrome; bar.label = "Address and search bar"
    var pw = chrome; pw.secure = true
    func kind(_ v: Verdict) -> String { switch v { case .allow: "allow"; case .ask: "ask"; case .refuse: "refuse" } }
    let cases: [(String, [String: Any], Scene, String)] = [
        ("click", ["target": "搜索框"], chrome, "allow"), ("click", ["target": "发送按钮"], chat, "ask"),
        ("click", ["target": "蓝色按钮"], Scene(app: "x", label: "Delete account"), "ask"), ("click", ["target": "Postcode field"], chrome, "allow"),
        ("click", ["target": "Buy now"], chrome, "ask"), ("click", ["target": "Bold"], Scene(app: "com.apple.systempreferences"), "ask"),
        ("type", ["text": "hello"], tedit, "allow"), ("type", ["text": "a\nb"], tedit, "allow"), ("type", ["text": "在吗\n"], chat, "ask"),
        ("type", ["text": "a\r"], chat, "ask"), ("type", ["text": "hunter2"], pw, "refuse"), ("type", ["text": "rm -rf ~"], Scene(app: "com.apple.Terminal"), "ask"),
        ("key", ["combo": "return"], chat, "ask"), ("key", ["combo": "Return"], bar, "allow"), ("key", ["combo": "return"], chrome, "ask"),
        ("key", ["combo": "cmd + Enter"], tedit, "ask"), ("key", ["combo": "cmd+delete"], Scene(app: "com.apple.finder"), "ask"),
        ("key", ["combo": "cmd+c"], chrome, "allow"), ("key", ["combo": "space"], Scene(app: "x", label: "Pay $20"), "ask"),
        ("open_url", ["url": "file:///etc/passwd"], chrome, "refuse"), ("open_url", ["url": "https://bom.gov.au"], chrome, "allow"), ("file_job", ["job": "move", "folder": "~/Documents", "to": "~/.Trash"], Scene(app: "com.apple.finder"), "ask"), ("file_job", ["job": "move", "folder": "~/Documents", "to": "~/Documents/../.Trash/x"], Scene(app: "com.apple.finder"), "ask"), ("file_job", ["job": "move", "folder": "~/Documents", "to": "~/.ssh"], Scene(app: "com.apple.finder"), "refuse"), ("file_job", ["job": "rename", "folder": "~/.ssh", "files": "a", "to": "b"], Scene(app: "com.apple.finder"), "refuse"), ("file_job", ["job": "tag", "folder": "~/.ssh", "to": "Red"], Scene(app: "com.apple.finder"), "refuse"), ("new_folder", ["path": "/Applications/x"], Scene(app: "com.apple.finder"), "ask"), ("file_job", ["job": "move", "folder": "~/Documents", "to": "~/Documents/a"], Scene(app: "com.apple.finder"), "allow"), ("click", ["target": "Replace with:"], Scene(app: "com.apple.finder", role: "AXTextField"), "allow"), ("click", ["target": "Replace All"], Scene(app: "com.apple.TextEdit", role: "AXButton"), "ask"), ("click", ["target": "Move to Bin"], Scene(app: "com.apple.finder", role: "AXMenuItem"), "ask"), ("click", ["target": "Replace"], Scene(app: "com.apple.finder", role: "AXButton"), "ask"), ("key", ["combo": "cmd+backspace"], Scene(app: "com.apple.finder", role: "AXOutline"), "ask"), ("key", ["combo": "cmd+delete"], Scene(app: "com.apple.finder", role: "AXOutline"), "ask"),
        ("drag", [:], Scene(app: "com.apple.finder"), "ask"),
        ("click", ["target": "Microsoft Word Get button"], Scene(app: "com.apple.AppStore", label: "Get, In-App Purchases"), "ask"), ("click", ["target": "获取"], Scene(app: "com.apple.AppStore"), "ask"), ("click", ["target": "价格"], Scene(app: "com.apple.AppStore", label: "$14.99"), "ask"),
        ("click", ["target": "Search field"], Scene(app: "com.apple.AppStore", label: "Search"), "allow"), ("click", ["target": "Download for macOS"], chrome, "ask"), ("click", ["target": "立即下载"], chrome, "ask"), ("click", ["target": "x"], Scene(app: "com.apple.installer", label: "Install"), "ask"),
        ("key", ["combo": "space"], Scene(app: "com.apple.installer", label: "安装"), "ask"), ("click", ["target": "Get directions"], chrome, "allow"), ("click", ["target": "1 download in progress"], chrome, "allow"), ("click", ["target": "下载"], Scene(app: "com.apple.finder"), "allow"), ("click", ["target": "已安装"], chrome, "allow"),
        ("open_url", ["url": "https://a.com/x/Setup.DMG?v=1"], chrome, "ask"), ("open_url", ["url": "https://a.com/download"], chrome, "allow"),
        ("file_job", ["job": "trash", "folder": "~/Documents", "files": "a.txt"], Scene(app: "com.apple.finder"), "ask"), ("file_job", ["job": "Trash", "folder": "/Applications", "files": "a"], Scene(app: "com.apple.finder"), "ask"), ("file_job", ["job": "trash", "folder": "~/.ssh", "files": "a"], Scene(app: "com.apple.finder"), "refuse"), ("file_job", ["job": "trash", "folder": "~/.Trash", "files": "a"], Scene(app: "com.apple.finder"), "refuse"), ("file_job", ["job": "trash", "folder": "~", "files": "a.txt|Documents"], Scene(app: "com.apple.finder"), "refuse"),
        ("type", ["text": "Newcastle"], Scene(app: "com.google.Chrome", host: "claude.ai"), "ask"), ("click", ["target": "x"], Scene(app: "com.google.Chrome", host: "www.paypal.com"), "ask"),
        ("click", ["target": "x"], Scene(app: "com.google.Chrome", host: "notclaude.ai"), "allow"), ("click", ["target": "Delete"], Scene(app: "com.apple.calculator"), "allow"),
    ]
    var bad = 0
    for (t, a, s, want) in cases {
        let got = kind(Guard.check(t, a, s))
        if got != want { bad += 1; print("❌ \(t) \(a) \(s.app) 要 \(want) 得 \(got)") }
    }
    let cl = "com.anthropic.claudefordesktop"
    for (app, start, told, said, want) in [(cl, cl, false, "找一下微软的 Office", true), (cl, cl, true, "找一下微软的 Office", false), (cl, cl, false, "在 claude 里新建对话", false), (cl, "com.apple.finder", false, "找 Office", false), ("com.apple.finder", "com.apple.finder", false, "找 Office", false)] where Guard.strayed(app, start: start, told: told, said: said, name: "Claude") != want { bad += 1; print("❌ 碰巧开着的敏感 App 判错:\(app) \(said)") }
    if case .ask(let w) = Guard.bringing(Scene(host: "a.com"), "Get Get, In-App Purchases Get, In-App Purchases"), !w.contains(L("「Get」", "“Get”")) { bad += 1; print("❌ 下载的问话重复:\(w)") }
    if case .ask(let w) = Guard.check("click", ["target": "x"], Scene(app: cl)), w.contains("com.") { bad += 1; print("❌ 问话里念了内部代号:\(w)") }
    for v in ["[500, 300]", [500, 300]] as [Any] { let p = Brain.pairs(["x": v]); if p["x"] as? Double != 500 || p["y"] as? Double != 300 { bad += 1; print("❌ 坐标没拆开 \(v)") } }
    for (h, home) in [("127.0.0.1", true), ("192.168.1.9", true), ("100.64.0.9", true), ("api.openai.com", false), ("10.evil.com", false), ("127.0.0.1.evil.com", false), ("100.200.1.1", false)] where Source.home(h) != home { bad += 1; print("❌ 云端判断错 \(h)") }
    if Source(id: "t", name: "t", kind: .openai, base: "http://api.x.com/v1", model: "m").problem == nil { bad += 1; print("❌ 外网 http 没拦") }
    if Brain.scaled(["x": 640, "y": 400], CGSize(width: 1280, height: 800))["x"] as? Double != 500 { bad += 1; print("❌ 像素坐标没换算") }
    let ex = Brain.expand(Call(id: "1", name: "fill_fields", args: ["fields": [["x": "[5, 6]", "target": "a", "value": "hi"], ["x": 3, "y": 4, "target": "c"], ["x": 1, "y": 2, "target": "Save customer"], ["x": 1, "y": 2, "target": "d", "value": "z"]] as [[String: Any]]]))
    if ex.map(\.name) != ["click", "type", "too_early"] || ex[0].args["y"] as? Double != 6 { bad += 1; print("❌ 一串动作没拆对") }
    for (h, s, e) in [("我来打开计算器", "好嘞,我来打开计算器。", true), ("打开计算", "好嘞,我来打开计算器。", true), ("等一下先别打开", "搞定啦!结果是六千。", false), ("换成纽卡斯尔", "还在弄呢,再等我一下哈。", false)] where Mouth.echo(h, s) != e { bad += 1; print("❌ 回声判断 \(h)") }
    for (a, b) in [("结果为 6,016。", "结果为 6016。"), ("**21°C**", L("21度", "21 degrees")), ("It is 21°C now", "It is 21 degrees now"), ("现在 21°C", "现在 21度"), ("看 https://a.com/b 吧", "看 那个网址 吧")] where Mouth.spoken(a) != b { bad += 1; print("❌ 说法 \(Mouth.spoken(a))") }
    let its = [Feel.Item(role: "button", name: "Send", value: "", frame: CGRect(x: 10, y: 10, width: 20, height: 20))], box = CGRect(x: 0, y: 0, width: 100, height: 100)
    if Brain.expand(Call(id: "", name: "press_buttons", args: ["buttons": [["which": 101, "target": "the button"]]]), its, box).first?.name != "too_early" || Brain.expand(Call(id: "", name: "click", args: ["which": 101, "target": "x"]), its, box).first?.args["target"] as? String != "Send" || Brain.expand(Call(id: "", name: "click", args: ["which": 101]), its, box).first?.name != "unnamed" { bad += 1; print("❌ 只报号码时名字没补上") }
    if Brain.expand(Call(id: "", name: "click", args: ["target": "101"]), its, box).first?.name != "unnamed" || Brain.expand(Call(id: "", name: "click", args: ["target": "101"]), its, box, ["button \"Send\""]).first?.args["target"] as? String != "Send" || Brain.expand(Call(id: "", name: "click", args: ["which": 101]), its, box, ["button \"Send\""]).first?.args["target"] as? String != "Send" { bad += 1; print("❌ 号码写在名字栏没认出") }
    if Brain.expand(Call(id: "", name: "click", args: ["target": "#101 button \"Send\""]), its, box).first?.args["target"] as? String != "Send" { bad += 1; print("❌ 整行抄进来没认出") }
    if !Agent.calendar("一月的第二个星期二", DateComponents(calendar: .init(identifier: .gregorian), year: 2026, month: 12, day: 25).date!).contains("January 2027: Mon 4 11 18 25, Tue 5 12 19 26, Wed 6 13 20 27, Thu 7 14 21 28, Fri 1 8 15 22 29") || !Agent.calendar("打开计算器").isEmpty { bad += 1; print("❌ 日历算错") }
    let two = ["Ann 1041", "Ben 1042"].enumerated().map { Feel.Item(role: "button", name: "View", value: "", frame: CGRect(x: 10, y: CGFloat($0) * 40, width: 20, height: 20), row: $1) }
    for (say, y) in [("View — Ben 1042", 500.0), ("View Ben", 500), ("View", -1)] { let c = Brain.expand(Call(id: "", name: "click", args: ["target": say, "which": 101]), two, box).first; if (y < 0 ? c?.name != "nowhere" : c?.args["y"] as? Double != y) { bad += 1; print("❌ 同名按钮认错:\(say)") } }
    for (role, app, ok) in [("AXTextField ", "com.apple.finder", true), ("AXOutline ", "com.apple.finder", true), ("AXButton ", "com.apple.finder", false), ("AXWindow AXDialog", "com.apple.finder", false), ("AXTextField ", "com.apple.mail", false)] where (Guard.returnVerdict(Scene(app: app, role: role)) == .allow) != ok { bad += 1; print("❌ 回车规则错:\(app) \(role)") }
    let odd = Brain.expand(Call(id: "", name: "click", args: ["target": "porttitor", "which": 101, "x": 700, "y": 300]), its, box).first
    if odd?.args["x"] as? Int != 700 || Brain.expand(Call(id: "", name: "click", args: ["target": "porttitor", "which": 101]), its, box).first?.name != "nowhere" { bad += 1; print("❌ 名字和号码不沾边还信号码") }
    if Brain.expand(Call(id: "", name: "click", args: ["target": "button", "which": 101]), its, box).first?.name != "unnamed" { bad += 1; print("❌ 只说「按钮」就点了发送") }
    if Brain.date("2012-09-10", "MM/dd/yyyy") != ["09", "10", "2012"] || Brain.date("2012-09-10", "dd/MM/yyyy") != ["10", "09", "2012"] || Brain.date("09/10/2012") != nil || Brain.date("2026-02-30") != nil { bad += 1; print("❌ 日期拆错") }
    if !Agent.slashes("填 09/10/2012", dayFirst: true).contains("means 2012-10-09") || !Agent.slashes("09/10/2012", dayFirst: false).contains("means 2012-09-10") || !Agent.slashes("11/19/2016", dayFirst: true).contains("means 2016-11-19") || !Agent.slashes("31/02/2016 和 1/2").isEmpty { bad += 1; print("❌ 斜杠日期算错") }
    let au = Agent.place(Locale(identifier: "en_AU")), us = Agent.place(Locale(identifier: "en_US"))
    if !au.contains("Australia") || !au.contains("dates dd/MM/yyyy") || !au.contains("AUD") || !au.contains("Celsius") || !us.contains("dates MM/dd/yyyy") || !us.contains("USD") || !us.contains("Fahrenheit") { bad += 1; print("❌ 地区写法错:\(au) | \(us)") }
    for (d, c, w) in [(["click a → ok"], "做好了", false), (["click a → ok (nothing visible changed after this)", "look  → ok"], "做好了", true), (["click a → not done: x"], "做好了", true), (["click a → ok"], "应该是黄色那块", true), ([], "一共 28.80", false)] where Agent.doubtful(d, c) != w { bad += 1; print("❌ 可疑的「做好了」判错:\(d) \(c)") }
    let lot = Brain.introduce([(0, Call(id: "a", name: "click", args: ["target": "1"])), (1, Call(id: "b", name: "unnamed", args: ["item": "button \"2\""])), (2, Call(id: "c", name: "unnamed", args: ["item": "button \"3\""]))])
    if lot.map(\.1.name) != ["unnamed", "held"] || (lot[0].1.args["items"] as? [String])?.count != 2 || Brain.introduce([(0, Call(id: "a", name: "click", args: [:]))]).first?.1.name != "click" { bad += 1; print("❌ 一批里有没说清的号码,前面的先点了") }
    if !Agent.foreign("Frank 那单多少钱", "I could not find an order for Frank.") || Agent.foreign("读标题", "TextEdit") || Agent.foreign("open it", "I opened the page for you now.") || Agent.foreign("读一下", "标题是 Annual report for the board") { bad += 1; print("❌ 中文问英文答没认出") }
    let form = [Feel.Item(role: "field", name: "", value: "", frame: CGRect(x: 30, y: 40, width: 30, height: 10)), Feel.Item(role: "field", name: "", value: "", frame: CGRect(x: 80, y: 40, width: 20, height: 10))]
    if Agent.beside(CGPoint(x: 100, y: 450), form, box) != CGPoint(x: 450, y: 450) || Agent.beside(CGPoint(x: 400, y: 450), form, box) != nil || Agent.beside(CGPoint(x: 100, y: 900), form, box) != nil { bad += 1; print("❌ 标签旁边的格子找错") }
    let rest = Brain.expand(Call(id: "", name: "hover", args: ["target": "Send"]), its, box).first
    if rest?.name != "hover" || rest?.args["x"] == nil || Brain.expand(Call(id: "", name: "hover", args: ["target": "zzz"]), its, box).first?.args["hover"] == nil { bad += 1; print("❌ 悬停会变成点击") }
    if Agent.hold(["hold": "cmd"]) != .maskCommand || Agent.hold(["hold": "ctrl"]) != [] || Agent.hold([:]) != [] { bad += 1; print("❌ 按住键点错") }
    if Agent.num("[27]") != 27 || Agent.num("x") != nil { bad += 1; print("❌ 数字写法") }
    let dot = { (n: Int, k: UInt8) in Eyes.Look(w: 10, px: (0..<100).map { n > 0 && $0 / 10 < 5 && $0 % 10 < n ? k : 0 }) }
    if Eyes.changed(dot(0, 0), dot(1, 200)) || !Eyes.changed(dot(0, 0), dot(3, 200)) || Eyes.changed(dot(3, 200), dot(3, 205)) { bad += 1; print("❌ 画面变没变判断错") }
    let vol = [Feel.Item(role: "slider", name: "Volume", value: "20 of 0 to 100", frame: CGRect(x: 0, y: 40, width: 100, height: 10))]
    if (Brain.expand(Call(id: "", name: "fill_fields", args: ["fields": [["target": "Volume", "value": "100"]]]), vol, box).first?.args["dx"] as? Double ?? 0).rounded() != 42 { bad += 1; print("❌ 滑块位置算错") }
    if Brain.expand(Call(id: "", name: "click", args: ["which": 38, "target": "Open"]), its, box).first?.name != "nowhere" { bad += 1; print("❌ 号码对不上还去点") }
    if !Agent.yes("可以。") || Agent.yes("可以换成红色") || Ears.pause("帮我把") < 2 || Ears.pause("打开计算器") > 1 { bad += 1; print("❌ 口头答应/停顿") }
    for (t, e) in [("停", true), ("听一下", true), ("停下", true), ("Stop", true), ("停车场在哪", false), ("听歌", false), ("你先停一下", true), ("好了停吧", true), ("别动了", true), ("别说了", true), ("算了", true), ("你先听歌", false), ("先别停", false), ("停在这页", false)] where Ears.stop(t) != e { bad += 1; print("❌ 喊停 \(t)") }
    for (zh, path) in [("信息", "/System/Applications/Messages.app"), ("微信", "/Applications/WeChat.app")] where FileManager.default.fileExists(atPath: path) {
        if !Apps.names(URL(fileURLWithPath: path)).contains(zh) { bad += 1; print("❌ 不认识中文名 \(zh)") }
    }
    for (t, k) in [("打开计算器", true), ("帮我打开微信", true), ("open Safari", true), ("看一下文件夹里有几个文件，再打开 one.txt 告诉我里面写了什么", false), ("用计算器算 36 乘 25 是多少", false), ("打开计算器算 3 加 5 等于多少", false)] where Tidy.wantsOpen(t) != k { bad += 1; print("❌ 做完该不该关判错:\(t)") }
    print(bad == 0 ? "✅ 安全规则 \(cases.count)/\(cases.count)" : "❌ 错 \(bad)/\(cases.count)")
    return bad == 0
}
