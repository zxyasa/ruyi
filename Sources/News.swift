import AppKit
import ServiceManagement

/// 每天看一眼有没有新版。只读官网上一个小文件,不带任何个人信息;只提醒,不自动下载安装。
/// 要打开的网址写死在这里:那个文件里写什么网址都不听
@MainActor final class News: ObservableObject {
    static let shared = News(), page = URL(string: "https://micleah.com/ruyi/")!
    @Published var newer: String?
    static var on: Bool { get { Prefs.d.object(forKey: "news") as? Bool ?? true } set { Prefs.d.set(newValue, forKey: "news") } }
    static var mine: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    private var timer: Timer?

    nonisolated static func numbers(_ v: String) -> [Int]? { let p = v.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }; return (1...4).contains(p.count) && p.allSatisfy { $0 != nil && (0..<10_000).contains($0!) } ? p.map { $0! } : nil }
    nonisolated static func later(_ a: String, than b: String) -> Bool {
        guard var x = numbers(a), var y = numbers(b) else { return false }
        while x.count < 4 { x.append(0) }; while y.count < 4 { y.append(0) }; return y.lexicographicallyPrecedes(x)
    }
    nonisolated static func version(_ d: Data) -> String? { guard d.count < 4096, let v = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["version"] as? String, numbers(v) != nil else { return nil }; return v }

    func start() { look(); timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in Task { @MainActor in News.shared.look() } } }
    /// 一天一次;没网就等下个钟头。上次查到的先摆出来,不用等网
    private func look() {
        guard News.on else { return }
        if let v = Prefs.d.string(forKey: "newsSeen") { found(v, asked: false) }
        if Date().timeIntervalSince1970 - Prefs.d.double(forKey: "newsAt") > 72_000 { Task { _ = try? await check() } }
    }
    private func found(_ v: String, asked: Bool) { newer = News.later(v, than: News.mine) && (asked || Prefs.d.string(forKey: "newsSkip") != v) ? v : nil }
    /// 手动查时不管他点没点过「以后再说」
    func check(_ u: URL = URL(string: "https://micleah.com/ruyi/version.json")!, asked: Bool = false) async throws -> String? {
        var r = URLRequest(url: u); r.timeoutInterval = 15; r.cachePolicy = .reloadIgnoringLocalCacheData; r.setValue("Ruyi", forHTTPHeaderField: "User-Agent")
        let (d, resp) = try await Brain.web.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let v = News.version(d) else { throw Failure(L("没查到，晚点再试", "Couldn’t check. Try again later")) }
        Prefs.d.set(Date().timeIntervalSince1970, forKey: "newsAt"); Prefs.d.set(v, forKey: "newsSeen")
        found(v, asked: asked); return newer
    }
    func skip() { Prefs.d.set(newer, forKey: "newsSkip"); newer = nil }
    func open() { NSWorkspace.shared.open(News.page) }

    nonisolated static func test() -> [String] {
        var bad: [String] = []; func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        want("比大小", later("0.4.0", than: "0.3.2") && later("0.10.0", than: "0.9.9") && later("1.0", than: "0.9.9") && !later("0.4", than: "0.4.0") && !later("0.3.2", than: "0.4.0"))
        want("乱写的不认", ["", "0.4.x", "-1.0", "9.9.9.9.9", "https://x"].allSatisfy { version(Data("{\"version\":\"\($0)\"}".utf8)) == nil } && version(Data("<html>".utf8)) == nil)
        want("认得出", version(Data(#"{"version":"0.4.0"}"#.utf8)) == "0.4.0"); return bad
    }
}

/// 开机自动打开:交给系统的「登录项」管,他在系统设置里也能关
enum Boot {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ v: Bool) throws -> String {
        if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        if v, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return L("还差一步：在打开的「登录项」里把如意打开", "One more step: turn on Ruyi under Login Items") }
        return ""
    }
    /// 是系统开机带起来的,不是他点的:安静待在菜单栏,不弹面板
    static var byLogin: Bool { let e = NSAppleEventManager.shared().currentAppleEvent; return e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem }
}
