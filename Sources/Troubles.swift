import AppKit
import UniformTypeIdentifiers

/// 出错自动记一条「骨架」,方便改进(12/25:别人用也会出错,要能记录)。
/// 只收名单里认识的词:说过的话、文件名、网址、输入的字、画面一概不进来。只存在这台 Mac,用户自己导出、看过再发
struct Trouble: Codable {
    var day, version, system, model, tongue, why: String, local: Bool, steps: [String], sent: Bool? = nil
}
enum Troubles {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Ruyi/troubles.jsonl")
    static let most = 200
    static let tools: Set<String> = ["click", "hover", "type", "key", "drag", "scroll", "look", "watch", "ask", "done", "open_app", "open_url", "open_folder", "new_folder", "file_job", "point_out", "list_apps", "unnamed", "held", "empty", "nowhere", "too_early"]
    static let kinds: Set<String> = ["button", "link", "checkbox", "radio", "field", "date field", "text area", "combo box", "drop-down", "slider", "tab", "menu item", "file", "text", "image"]
    static let jobs: Set<String> = ["move", "copy", "rename", "zip", "extract", "tag", "trash"]
    /// 结果只认这些开头,认不出就只写「其它」:后半句常带着文件名
    static let known = ["ok, but a list opened", "ok", "skipped", "refused", "The user refused", "The user is not available",
        "not done yet", "not done: you already clicked", "not done: these are already selected", "not done: it is already selected", "not done: the screen changed", "not done: the keyboard focus moved", "not done: the thing at that spot", "not done: you keep turning back", "not done: check the filled values", "not done: filling", "not done: the user did not ask for Terminal", "not done",
        "error: not done, it is not clear which", "error: not done, target was missing", "error: not done, there is no item", "error: not done, drag needs", "error: not done, give the date", "error: there is no folder", "error: there are no files", "error: no app called", "error: no option called", "error: the page did not come to the front", "error: the name did not become editable", "error: unknown tool", "error: checked the disk", "error"]
    static func outcome(_ s: String) -> String { known.first { s.hasPrefix($0) } ?? "other" }
    /// 只写苹果自带的和常见浏览器,别的程序不写名字
    static func app(_ id: String?) -> String { id.map { $0.hasPrefix("com.apple.") || ["com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac"].contains($0) ? $0 : "third-party app" } ?? "?" }
    static func line(_ tool: String, _ a: [String: Any], _ out: String, app id: String?) -> String {
        let k = (a["kind"] as? String).flatMap { kinds.contains($0) ? $0 : nil } ?? (a["job"] as? String).flatMap { jobs.contains($0) ? $0 : nil }
        return "\(app(id)) | \(tools.contains(tool) ? tool : "other")\(k.map { " (\($0))" } ?? "")\(a["value"] != nil ? " +text" : "") → \(outcome(out))"
    }
    /// 错误只留类型和编号,原话里可能有路径、网址
    static func code(_ e: Error) -> String { e is Failure ? "Ruyi" : { "\($0.domain) \($0.code)" }(e as NSError) }

    static func add(_ why: String, _ steps: [String], _ s: Source) {
        guard Prefs.troubles else { return }
        // 自己起的模型名也算私人的:只写常见几家的名字
        let m = s.model.range(of: "^(qwen|gpt|claude|glm|deepseek|kimi|moonshot|gemini|gemma|llama|mistral|doubao|minimax|ernie|hunyuan|step)[a-z0-9.:-]*$", options: [.regularExpression, .caseInsensitive]) != nil ? s.model : "custom"
        let t = Trouble(day: Date().formatted(.iso8601.year().month().day()), version: ["CFBundleShortVersionString", "CFBundleVersion"].map { Bundle.main.infoDictionary?[$0] as? String ?? "?" }.joined(separator: " build "), system: ProcessInfo.processInfo.operatingSystemVersionString, model: "\(s.kind.rawValue) \(m)", tongue: Prefs.tongue, why: why, local: !s.cloud, steps: Array(steps.suffix(60)))
        write(all() + [t])
    }
    static func all(_ u: URL = url) -> [Trouble] { ((try? String(contentsOf: u, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONDecoder().decode(Trouble.self, from: Data($0.utf8)) } }
    static func write(_ l: [Trouble], _ u: URL = url) {
        do {
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try l.suffix(most).map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) + "\n" }.joined().write(to: u, atomically: true, encoding: .utf8)
        } catch { Log.write("⚠️ 问题没记成:\(error.localizedDescription)") }
    }
    static func text(_ l: [Trouble]) -> String {
        let n = Dictionary(grouping: l, by: \.why).map { L("\($0.value.count) 次　\($0.key)", "\($0.value.count) ×  \($0.key)") }.sorted().reversed().joined(separator: "\n")
        return L("如意 问题记录（\(l.count) 条）\n里面只有：日期、版本、系统、模型、每一步的动作种类和结果。\n没有：你说过的话、文件名、网址、输入的字、截图。发出去之前可以自己看一遍，也可以补一句当时想做什么。", "Ruyi problem log (\(l.count))\nContains only: date, version, system, model, and the type and result of each step.\nNever: your words, file names, web addresses, typed text or screenshots. Read it before you send it, and add a line about what you were trying to do if you like.") + "\n\n\(n)\n\n" + l.reversed().map { "—— \($0.day)　\($0.why)\n\(L("版本", "Version")) \($0.version)　\($0.system)　\($0.model)\($0.local ? L("（本机）", " (local)") : L("（云端）", " (cloud)"))　\($0.tongue)\n" + $0.steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
    }
    /// 收件网址写在 Info.plist 里;没填就是没有上传这回事,界面上也不出现
    static let inbox: URL? = (Bundle.main.infoDictionary?["RuyiReportURL"] as? String).flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil }
    static func allow(_ yes: Bool) { Prefs.share = yes; if yes { Task { await send() } } }
    @MainActor private static var sending = false
    /// 只有用户点过「允许」才发;发不出去就留着,下次出错时再一起发
    @MainActor static func send(to box: URL? = inbox, _ u: URL = url, agreed: Bool? = nil) async {
        guard agreed ?? (Prefs.share == true && Prefs.troubles), let box, !sending else { return }
        sending = true; defer { sending = false }
        while case let l = all(u).filter({ $0.sent != true }).prefix(10), !l.isEmpty {
            var q = URLRequest(url: box, timeoutInterval: 15); q.httpMethod = "POST"; q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.setValue("Ruyi", forHTTPHeaderField: "User-Agent")
            q.httpBody = try? JSONEncoder().encode(Array(l))
            guard let (_, r) = try? await URLSession(configuration: .ephemeral).data(for: q), let c = (r as? HTTPURLResponse)?.statusCode, c == 204 || c == 400 else { Log.write("问题记录没发出去，下次再试"); return }
            var left = l.count; write(all(u).map { var t = $0; if t.sent != true, left > 0 { t.sent = true; left -= 1 }; return t }, u); Log.write(c == 204 ? "📮 问题记录发出 \(l.count) 条" : "⚠️ 收件那头不认这 \(l.count) 条，不再发")
        }
    }
    /// 点「允许」之前先看会发什么
    @MainActor static func preview() {
        let v = NSTextView(frame: CGRect(x: 0, y: 0, width: 460, height: 260)), s = NSScrollView(frame: v.frame), a = NSAlert()
        v.isEditable = false; v.string = text(all().filter { $0.sent != true }); v.autoresizingMask = [.width]; s.documentView = v; s.hasVerticalScroller = true
        a.messageText = L("会发的就是这些", "This is all that would be sent"); a.accessoryView = s; NSApp.activate(); a.runModal()
    }
    /// 存成一个文字文件,用户自己决定发不发
    @MainActor static func export() {
        let l = all(), a = NSAlert(); NSApp.activate()
        guard !l.isEmpty else { a.messageText = L("还没有问题记录", "No problems logged yet"); a.informativeText = L("如意没做成、或你点了「没做对」时会记一条。", "Ruyi adds one when something fails or when you click “Got it wrong”."); a.runModal(); return }
        let p = NSSavePanel(); p.nameFieldStringValue = L("如意问题记录.txt", "Ruyi problem log.txt"); p.allowedContentTypes = [.plainText]; p.message = L("只存成文件，不会自动发给任何人", "Saved as a file only. It is not sent to anyone")
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try text(l).write(to: u, atomically: true, encoding: .utf8); NSWorkspace.shared.open(u) } catch { a.messageText = L("没存成", "Couldn’t save"); a.informativeText = error.localizedDescription; a.runModal() }
    }
    /// 塞进一堆私人内容,看有没有漏出来
    static func test() -> [String] {
        let bad = "张三 secret.txt https://bank.example 0412345678"
        let l = [line("click", ["target": bad, "kind": bad, "value": bad], "not done: the thing at that spot is \(bad)", app: "com.zhangsan.secret"), line("file_job", ["job": "move", "folder": bad, "to": bad], "error: there is no folder at \(bad)", app: "com.apple.finder"), line(bad, [:], bad, app: nil), code(NSError(domain: NSCocoaErrorDomain, code: 4, userInfo: [NSFilePathErrorKey: bad, NSLocalizedDescriptionKey: bad])), code(Failure(bad))]
        var out: [String] = []
        if ["张三", "secret", "bank", "0412", "zhangsan"].contains(where: l.joined().contains) { out.append("问题记录漏了私人内容:\(l)") }
        if l[0] != "third-party app | click +text → not done: the thing at that spot" || l[1] != "com.apple.finder | file_job (move) → error: there is no folder" { out.append("问题记录写错:\(l)") }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ruyi-\(UUID().uuidString).jsonl"); defer { try? FileManager.default.removeItem(at: u) }
        let t = Trouble(day: "2026-12-25", version: "1", system: "26", model: "m", tongue: "zh", why: "x", local: true, steps: l)
        write(Array(repeating: t, count: most + 5), u); if all(u).count != most { out.append("问题记录没封顶:\(all(u).count)") }
        return out
    }
}
