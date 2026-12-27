import AppKit
import ApplicationServices

/// 做完一件就收拾:只关如意自己这次打开的,他原来开着的一个不碰。
/// 关程序用普通退出,有没存的东西系统会照常问,绝不强关。
@MainActor final class Tidy {
    private struct Opened { let app: NSRunningApplication; let at: Date }
    private struct Window { let e: AXUIElement; let at: Date }
    private var apps: [Opened] = [], windows: [Window] = [], knownPids: Set<pid_t> = [], knownWindows: [AXUIElement] = []
    private var earlier: (apps: [Opened], windows: [Window]) = ([], [])

    private static func finder() -> [AXUIElement] {
        guard let f = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return [] }
        let a = AXUIElementCreateApplication(f.processIdentifier); AXUIElementSetMessagingTimeout(a, 0.5)
        return (Feel.attr(a, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { Feel.attr($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
    }
    private static func pids() -> Set<pid_t> { Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier)) }
    private static func has(_ l: [AXUIElement], _ e: AXUIElement) -> Bool { l.contains { CFEqual($0, e) } }

    /// 开工:上一件留给他看的先记着,这件做完再关
    func begin() { earlier.apps += apps; earlier.windows += windows; apps = []; windows = []; mark() }
    /// 每个动作前:这时候已经在的都不算我的
    func mark() { knownPids = Tidy.pids(); knownWindows = Tidy.finder() }
    /// 动作后:新冒出来的算我开的。真人刚动过就不算,宁可少关
    func note(_ launching: Bool, human: Bool) {
        guard !human else { return }
        for w in Tidy.finder() where !Tidy.has(knownWindows, w) && !Tidy.has(windows.map(\.e), w) { windows.append(Window(e: w, at: Date())) }
        if launching, let f = NSWorkspace.shared.frontmostApplication, !knownPids.contains(f.processIdentifier), f.activationPolicy == .regular, !apps.contains(where: { $0.app == f }) { apps.append(Opened(app: f, at: Date())) }
    }
    /// 收工。keep = 他就是要打开给他看的,这次先留着
    func finish(keep: Bool, human: Date) -> String {
        let a = earlier.apps + (keep ? [] : apps), w = earlier.windows + (keep ? [] : windows); earlier = ([], [])
        if !keep { apps = []; windows = [] }
        var shut: [String] = [], n = 0; let open = Tidy.finder()
        // 我打开以后他自己动过键盘鼠标,可能正用着,留给他
        for o in a where !o.app.isTerminated && human < o.at && o.app.terminate() { shut.append(o.app.localizedName ?? L("一个程序", "an app")) }
        for x in w where human < x.at && Tidy.has(open, x.e) { if let b = Feel.attr(x.e, kAXCloseButtonAttribute), AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) == .success { n += 1 } }
        if n > 0 { shut.append(L("\(n) 个访达窗口", "\(n) Finder window\(n == 1 ? "" : "s")")) }
        return shut.joined(separator: L("、", ", "))
    }
    /// 整句话就是「打开某某」才算要留着;「打开 a.txt 告诉我写了什么」是要答案,看完照样关
    nonisolated static func wantsOpen(_ said: String) -> Bool {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: "^(请|帮我|给我|麻烦|please |can you )*(打开|开一下|播放|放一|显示|open |show |play |launch )", options: [.regularExpression, .caseInsensitive]) != nil
            && t.range(of: "[，,；;。\\n].|然后|再|并|告诉|多少|几个|什么| and | then | tell ", options: [.regularExpression, .caseInsensitive]) == nil
    }
}

/// 同一时间只许开一个如意:两个一起动鼠标会互相抢(12/25 他看见好几个)。锁随进程走,退出或崩溃系统自动放开
enum Single {
    private static var fd: Int32 = -1
    static func claim(wait: Double = 4) -> Bool {
        let p = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.micleah.ruyi.lock").path
        fd = Darwin.open(p, O_CREAT | O_RDWR | O_CLOEXEC, 0o600); guard fd >= 0 else { return true }
        let end = Date().addingTimeInterval(wait)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 { if Date() > end { return false }; usleep(200_000) }
        return true
    }
}
