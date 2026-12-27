import Foundation
import Security

/// 用哪个模型。key 不在这里:只存在 macOS 钥匙串,按网址主机名存,换了网址旧 key 不会跟过去
struct Source: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case mac, ollama, openai, claude }
    var id: String, name: String, kind: Kind, base: String, model: String
    var pixel = false           // 坐标约定:true = 图上的像素,false = 0–1000
    var tested = false

    /// 「另一台 Mac」只有设过它的地址才出现:defaults write com.micleah.ruyi macHost 用户名@地址
    static var presets: [Source] { (Prefs.macHost == nil ? [] : [
        .init(id: "mac", name: L("本地 Qwen4(另一台 Mac)", "Local Qwen4 (other Mac)"), kind: .mac, base: "http://127.0.0.1:11435", model: ProcessInfo.processInfo.environment["RUYI_MODEL"] ?? "qwen4:35b-a3b-nvfp4", tested: true),
    ]) + [
        .init(id: "ollama", name: L("这台 Mac 的 Ollama", "Ollama on this Mac"), kind: .ollama, base: "http://127.0.0.1:11434", model: ""),
        .init(id: "claude", name: "Claude", kind: .claude, base: "https://api.anthropic.com/v1", model: "claude-opus-5-6", pixel: true),
        .init(id: "openai", name: "OpenAI", kind: .openai, base: "https://api.openai.com/v1", model: "", pixel: true),
        .init(id: "gemini", name: "Gemini", kind: .openai, base: "https://generativelanguage.googleapis.com/v1beta/openai", model: ""),
        .init(id: "dashscope", name: L("通义千问（阿里云百炼）", "Qwen (Alibaba Cloud)"), kind: .openai, base: Bailian.api, model: Bailian.model),
        .init(id: "deepseek", name: "DeepSeek", kind: .openai, base: "https://api.deepseek.com", model: "deepseek-flash"),      // v4-pro 不能看图
        .init(id: "hunyuan", name: L("腾讯混元", "Tencent Hunyuan"), kind: .openai, base: "https://tokenhub.tencentmaas.com/v1", model: "hy4-flash"),
        .init(id: "zhipu", name: L("智谱 GLM", "Zhipu GLM"), kind: .openai, base: "https://open.bigmodel.cn/api/paas/v4", model: "glm-5.3-flash"),
        .init(id: "openrouter", name: "OpenRouter", kind: .openai, base: "https://openrouter.ai/api/v1", model: ""),
        .init(id: "custom", name: L("自定义（OpenAI 接口）", "Custom (OpenAI API)"), kind: .openai, base: "", model: ""),
        .init(id: "custom2", name: L("自定义（Claude 接口）", "Custom (Claude API)"), kind: .claude, base: "", model: "", pixel: true),
    ] }
    var picks: [(name: String, model: String)] { id == "dashscope" ? Bailian.picks : [] }
    var host: String { URL(string: base)?.host?.lowercased() ?? "" }
    /// 家里的机器(本机、局域网、Tailscale);其余都算云端
    static func home(_ h: String) -> Bool {
        if h == "localhost" || h == "::1" { return true }
        let o = h.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard o.count == 4, !o.contains(where: { $0 == nil || !(0...255).contains($0!) }) else { return false }
        let a = o[0]!, b = o[1]!
        return a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) || (a == 100 && (64...127).contains(b))
    }
    var cloud: Bool { !Source.home(host) }
    var problem: String? {
        guard let u = URL(string: base), !host.isEmpty else { return L("网址没填对", "The URL isn’t right") }
        if u.scheme != "https" && (u.scheme != "http" || cloud) { return L("外网的网址必须是 https", "Addresses outside your network must use https") }
        if model.trimmingCharacters(in: .whitespaces).isEmpty { return L("还没选模型", "No model chosen yet") }
        return nil
    }
    private var slot: String { "\(URL(string: base)?.scheme ?? "")://\(host):\(URL(string: base)?.port ?? 0)" }
    private var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.micleah.ruyi.api", kSecAttrAccount as String: slot] }
    var key: String? {
        if id == "cli", let k = ProcessInfo.processInfo.environment["RUYI_KEY"] { return k }      // 测试用:配合 --source,不碰钥匙串
        var q = query, r: CFTypeRef?; q[kSecReturnData as String] = true
        return SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess ? (r as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
    }
    func save(key: String) throws {
        SecItemDelete(query as CFDictionary); if key.isEmpty { return }
        var q = query; q[kSecValueData as String] = Data(key.utf8); q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let rc = SecItemAdd(q as CFDictionary, nil); guard rc == errSecSuccess else { throw Failure(L("钥匙串存不进去(\(rc))", "Couldn’t save to Keychain (\(rc))")) }
    }
}

/// 设置:选了谁、各家填的网址和模型、不给云端看的 App
enum Prefs {
    static let d = UserDefaults.standard
    /// ssh 要用的地址;以「-」开头的会被 ssh 当成参数,不认
    static var macHost: String? { d.string(forKey: "macHost").flatMap { $0.range(of: "^[A-Za-z0-9_][A-Za-z0-9_.-]*(@[A-Za-z0-9][A-Za-z0-9.-]*)?$", options: .regularExpression) == nil ? nil : $0 } }
    static var chosen: Bool { override != nil || macHost != nil || d.string(forKey: "source") != nil }
    static var voice: Mouth.Kind { get { let k = d.string(forKey: "voice").flatMap(Mouth.Kind.init) ?? (macHost == nil ? .system : .mac); return k == .mac && macHost == nil ? .system : k } set { d.set(newValue.rawValue, forKey: "voice") } }
    static var voiceSource: Source {
        get { d.data(forKey: "voiceSource").flatMap { try? JSONDecoder().decode(Source.self, from: $0) } ?? Source(id: "voice", name: L("语音接口", "Speech API"), kind: .openai, base: "https://api.openai.com/v1", model: "") }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "voiceSource") }
    }
    static var voiceName: String { get { d.string(forKey: "voiceName") ?? "" } set { d.set(newValue, forKey: "voiceName") } }
    /// 他告诉它的背景,比如住在哪。「今天天气」就不用反问哪个城市
    static var about: String { get { d.string(forKey: "about") ?? "" } set { d.set(newValue, forKey: "about") } }
    /// 出错时记一条骨架(见 Troubles),默认开,设置里能关
    static var troubles: Bool { get { d.object(forKey: "troubles") as? Bool ?? true } set { d.set(newValue, forKey: "troubles") } }
    /// 要不要把骨架发给作者:nil = 还没问过,默认不发
    static var share: Bool? { get { d.object(forKey: "shareTroubles") as? Bool } set { d.set(newValue, forKey: "shareTroubles") } }
    static var tongue: String { get { d.string(forKey: "tongue") ?? (Lang.chinese ? "zh-CN" : "en-AU") } set { d.set(newValue, forKey: "tongue") } }
    static var sources: [Source] {
        get { let s = d.data(forKey: "sources").flatMap { try? JSONDecoder().decode([Source].self, from: $0) } ?? []; return Source.presets.map { p in p.kind == .mac ? p : s.first { $0.id == p.id }.map { var x = $0; x.name = p.name; return x } ?? p } }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "sources") }
    }
    /// 命令行试跑可指定:--source openai,http://127.0.0.1:11435/v1,模型名[,pixel]
    static let override: Source? = {
        let a = CommandLine.arguments; guard let i = a.firstIndex(of: "--source"), i + 1 < a.count else { return nil }
        let p = a[i + 1].components(separatedBy: ","); guard p.count >= 3, let k = Source.Kind(rawValue: p[0]) else { return nil }
        return Source(id: "cli", name: p[2], kind: k, base: p[1], model: p[2], pixel: p.count > 3)
    }()
    static var current: Source {
        get { override ?? sources.first { $0.id == d.string(forKey: "source") } ?? sources[0] }
        set { d.set(newValue.id, forKey: "source") }
    }
    static var hidden: String {
        get { d.string(forKey: "hidden") ?? L("微信, 信息, 密码, 钥匙串访问, 1Password", "WeChat, Messages, Passwords, Keychain Access, 1Password") }
        set { d.set(newValue, forKey: "hidden") }
    }
    /// 这个 App 不许给云端看
    static func hides(name: String, bundle: String, url: URL?) -> Bool {
        if ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password"].contains(bundle) { return true }
        // 中英文名都认:英文系统里微信报的是 WeChat
        let all = Set([name.lowercased(), bundle.lowercased()] + (url.map(aliases) ?? []))
        return hidden.split { ",,、;;\n".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.contains { !$0.isEmpty && all.contains($0) }
    }
    private static let lock = NSLock(); private static var cache: [URL: [String]] = [:]
    private static func aliases(_ u: URL) -> [String] { lock.withLock { if let c = cache[u] { return c }; let n = Apps.names(u); cache[u] = n; return n } }
}
