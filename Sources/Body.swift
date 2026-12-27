import AppKit

let MAGIC: Int64 = 0x52555949   // 我们自己发的鼠标键盘事件都打这个记号,好跟真人动作分开

struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

/// 看控件:点击处 / 焦点处是什么,给安全规则用
enum Feel {
    static func attr(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    /// 键盘焦点所在的窗口。🔴 别按叠放顺序猜:两个 Chrome 窗口分在两块屏时会猜错,字打进另一个网页(12/25)
    struct Win: Equatable { let frame: CGRect; let title: String; let host: String; var page = false }
    /// 桌面上图标的名字,直接问系统。小图标光看图会漏(12/25:9 个图标它说「没有文件」)
    static func icons() -> [String] {
        guard let f = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return [] }
        func kids(_ e: AXUIElement) -> [AXUIElement] { attr(e, "AXChildren") as? [AXUIElement] ?? [] }
        let area = kids(AXUIElementCreateApplication(f.processIdentifier)).filter { attr($0, "AXRole") as? String == "AXScrollArea" }
        return area.flatMap(kids).flatMap(kids).compactMap { e in
            guard let n = ["AXTitle", "AXFilename", "AXValue"].lazy.compactMap({ attr(e, $0) as? String }).first(where: { !$0.isEmpty }) else { return nil }
            // 种类只看网址的写法,不去碰文件本身(碰了系统会弹「想访问桌面」)
            guard let u = (attr(e, "AXURL") as? URL)?.absoluteString else { return n }
            let kind = !u.hasSuffix("/") ? "file or shortcut" : u == "file:///" || u.hasPrefix("file:///Volumes/") ? "disk" : u.hasSuffix(".app/") ? "app" : "folder"
            return "\(n) (\(kind))"
        }
    }
    static func window() -> Win? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 0.5)
        guard let w = attr(a, kAXFocusedWindowAttribute) ?? attr(a, kAXMainWindowAttribute) else { return nil }
        let e = w as! AXUIElement; AXUIElementSetMessagingTimeout(e, 0.5); var o = CGPoint.zero, z = CGSize.zero
        guard let pv = attr(e, kAXPositionAttribute), let sv = attr(e, kAXSizeAttribute), AXValueGetValue(pv as! AXValue, .cgPoint, &o), AXValueGetValue(sv as! AXValue, .cgSize, &z) else { return nil }
        return Win(frame: CGRect(origin: o, size: z), title: attr(e, kAXTitleAttribute) as? String ?? "", host: (attr(e, kAXDocumentAttribute) as? String).flatMap { URL(string: $0)?.host } ?? "", page: attr(e, kAXDocumentAttribute) != nil)
    }
    /// 前台窗口里能点、能填的东西,系统给的名字和准确位置。模型报号码就行,不用猜坐标(12/25 看了 cua、mac-cua、skydiver,都这么做)
    struct Item { let role: String, name: String, value: String, frame: CGRect; var row = ""; var label: String { row.isEmpty ? name : "\(name) — \(row)" } }
    private static let kinds = ["AXButton": "button", "AXLink": "link", "AXCheckBox": "checkbox", "AXRadioButton": "radio", "AXTextField": "field", "AXTextArea": "text area", "AXPopUpButton": "drop-down", "AXMenuButton": "menu", "AXMenuItem": "menu item", "AXComboBox": "combo box", "AXSearchField": "field", "AXSwitch": "switch", "AXTab": "tab", "AXSlider": "slider", "AXDateField": "date field", "AXDateTimeArea": "date field"]
    /// 刚用 open_folder 打开的文件夹。分栏视图左边几栏是它的上级,里面的文件不是要动的,不列(12/25:整理文件夹时老去点上一级的文件)
    static var opened: URL?
    /// 点的那个东西名字里带钟点:一分钟后还是同一个
    static func stable(_ tool: String, _ s: String) -> String { tool == "click" ? plain(s) : s }
    /// 窗口里所有控件和字的指纹。背景自己会动的窗口(天气)靠它看点了有没有用;钟点会跳,不算
    static var scene = ""
    static func plain(_ s: String) -> String { s.replacingOccurrences(of: "\\d{1,2}:\\d{2}(:\\d{2})?(\\s?[ap]m)?", with: "", options: [.regularExpression, .caseInsensitive]) }
    static func items(in area: CGRect, limit: Int = 80, cap: Double = 0.35) -> [Item] {
        scene = ""
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return [] }
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.2)
        guard let w = attr(app, kAXFocusedWindowAttribute) ?? attr(app, kAXMainWindowAttribute) else { return [] }
        let keys = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXSubroleAttribute, "AXPlaceholderValue"]
        let finder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        let here = finder && attr(w as! AXUIElement, kAXTitleAttribute) as? String == opened?.lastPathComponent ? opened?.path : nil
        var line = [w as! AXUIElement], next = 0, out: [Item] = [], words: [(String, CGRect)] = [], menu = false, t0 = Date()
        while next < line.count, out.count < limit, next < 4000, Date().timeIntervalSince(t0) < cap {
            let e = line[next]; next += 1; var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(e, keys as CFArray, [], &raw) == .success, let v = raw as? [AnyObject], v.count == keys.count else { continue }
            var o = CGPoint.zero, z = CGSize.zero
            let placed = CFGetTypeID(v[4]) == AXValueGetTypeID() && AXValueGetValue(v[4] as! AXValue, .cgPoint, &o) && CFGetTypeID(v[5]) == AXValueGetTypeID() && AXValueGetValue(v[5] as! AXValue, .cgSize, &z)
            let f = CGRect(origin: o, size: z)
            if placed, z.width > 1, z.height > 1, !f.intersects(area) { continue }        // 整块在外面,里面的也不用看
            // 弹出的菜单开着:后面的点不到,只看菜单
            if placed, !menu, v[0] as? String == "AXMenu", z.width > 20, z.height > 20 { menu = true; out = []; words = []; line = Array(line[..<next]) }
            if let k = kids(v[6]) { line += k }
            // 菜单里叠着按住 ⌥ 才出现的那一项,位置一样;露在外面的是前一个
            if menu, v[0] as? String == "AXMenuItem", out.contains(where: { $0.role == "menu item" && $0.frame == f }) { continue }
            if placed, v[0] as? String == "AXStaticText", let t = (v[3] as? String) ?? (v[1] as? String), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { words.append((t.trimmingCharacters(in: .whitespacesAndNewlines), f)) }
            guard placed, var kind = kinds[v[0] as? String ?? ""] ?? (finder && v[0] as? String == "AXImage" ? "file" : nil), z.width > 4, z.height > 4, area.contains(CGPoint(x: f.midX, y: f.midY)) else { continue }
            let secret = v[7] as? String == (kAXSecureTextFieldSubrole as String)
            var name = [v[1], v[2], v[8]].lazy.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
            if name.isEmpty { name = inside(e) }
            if name.isEmpty, kind == "field", !finder || attr(e, kAXTitleUIElementAttribute) != nil, let t = attr(e, kAXTitleUIElementAttribute) { let u = t as! AXUIElement; name = ((attr(u, kAXValueAttribute) as? String) ?? (attr(u, kAXTitleAttribute) as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }      // 旁边的标签字就是它的名字
            var val = secret ? "" : (v[3] as? String) ?? (["checkbox", "radio", "switch"].contains(kind) ? (v[3] as? NSNumber).map { $0.intValue == 0 ? "off" : "on" } : nil) ?? ""
            // 访达的文件名也报成输入格;没在改名的就是文件
            if finder, kind == "field", name.isEmpty, !val.isEmpty, !(attr(e, kAXFocusedAttribute) as? Bool ?? false) { kind = "file"; name = val; val = "" }
            if kind == "file" {
                if name.isEmpty { continue }; var above = false
                var up: AXUIElement? = e; for _ in 0..<3 { guard let u = up else { break }; if let l = attr(u, "AXURL") as? URL ?? (attr(u, "AXURL") as? String).flatMap(URL.init(string:)) { let dad = l.standardizedFileURL.deletingLastPathComponent().path; above = here.map { $0 != dad && ($0 + "/").hasPrefix(dad == "/" ? "/" : dad + "/") } ?? false; val = "in \(l.deletingLastPathComponent().lastPathComponent)" + (l.hasDirectoryPath ? ", folder" : ""); break }; up = attr(u, kAXParentAttribute).map { $0 as! AXUIElement } }
                if above { continue }
                var q: AXUIElement? = e; for _ in 0..<4 { guard let u = q else { break }; if attr(u, kAXSelectedAttribute) as? Bool == true { val += val.isEmpty ? "selected" : ", selected"; break }; q = attr(u, kAXParentAttribute).map { $0 as! AXUIElement } }
            }
            if kind == "slider" { let n = [v[3] as? NSNumber, attr(e, kAXMinValueAttribute) as? NSNumber, attr(e, kAXMaxValueAttribute) as? NSNumber].compactMap { $0?.doubleValue }; if n.count == 3 { val = String(format: "%g of %g to %g", n[0], n[1], n[2]) } }
            if name.isEmpty, val.isEmpty, !kind.hasPrefix("field"), kind != "text area", kind != "date field" { continue }
            func cut(_ s: String) -> String { String(s.replacingOccurrences(of: "\n", with: " ").prefix(50)) }
            out.append(Item(role: secret ? "password field" : kind, name: cut(name), value: cut(val), frame: f))
        }
        if finder {     // 图标和它下面的名字是同一个文件,只留一个
            var kept: [Item] = []; for i in out { if i.role != "file" || !kept.contains(where: { $0.role == "file" && $0.name == i.name && hypot($0.frame.midX - i.frame.midX, $0.frame.midY - i.frame.midY) < 140 }) { kept.append(i) } }; out = kept
        }
        scene = plain((out.map { "\($0.role) \($0.name) \($0.value) \(Int($0.frame.minX / 8)),\(Int($0.frame.minY / 8))" } + words.map(\.0)).joined(separator: "|"))
        // 一排同名的「Open」:带上同一行左边(没有就右边)的字,才分得清是谁的
        let n = Dictionary(grouping: out) { $0.name.lowercased() }
        for i in out.indices where !out[i].name.isEmpty && n[out[i].name.lowercased()]!.count > 1 {
            let f = out[i].frame, line = words.filter { abs($0.1.midY - f.midY) < max(f.height, $0.1.height) / 2 && !f.contains(CGPoint(x: $0.1.midX, y: $0.1.midY)) }.sorted { $0.1.minX < $1.1.minX }
            let left = line.filter { $0.1.midX < f.minX }.suffix(5)
            out[i].row = String((left.isEmpty ? line.prefix(5) : left).map(\.0).joined(separator: " ").replacingOccurrences(of: "\n", with: " ").prefix(48))
        }
        return out.sorted { ($0.frame.minY / 12).rounded() != ($1.frame.minY / 12).rounded() ? $0.frame.minY < $1.frame.minY : $0.frame.minX < $1.frame.minX }
    }
    /// 光标在单行输入框里就给出它现在的内容;多行的(文稿、备注)给 nil,免得全选把人家的文章盖掉
    static func line() -> String? {
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.3)
        guard let e = attr(sys, kAXFocusedUIElementAttribute), ["AXTextField", "AXComboBox", "AXSearchField"].contains(attr(e as! AXUIElement, kAXRoleAttribute) as? String ?? "") else { return nil }
        return attr(e as! AXUIElement, kAXValueAttribute) as? String
    }
    /// 那个位置现在是什么(连同外面两层的名字)
    static func names(at p: CGPoint) -> [String] {
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.3); var hit: AXUIElement?, out: [String] = []
        AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit)
        for _ in 0..<3 { guard let e = hit else { break }; for k in [kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue", kAXValueAttribute] { if let s = attr(e, k) as? String { out.append(String(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(50))) } }; hit = attr(e, kAXParentAttribute).map { $0 as! AXUIElement } }
        return out
    }
    private static func kids(_ v: AnyObject?) -> [AXUIElement]? { v as? [AXUIElement] }
    /// 按钮、链接自己没名字时,用里面的字
    private static func inside(_ e: AXUIElement) -> String {
        for c in (attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(4) { for k in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] { if let s = attr(c, k) as? String, !s.isEmpty { return s } } }
        return ""
    }
    /// 「5 button」→「5」。只管一两个字的数字字母键;别的名字写法太多,不插手
    static func keycap(_ t: String) -> String? {
        let w = t.lowercased().replacingOccurrences(of: "button|key|按钮|按键|键|「|」|\"", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return (1...2).contains(w.count) && w.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isLetter) }) && w != "x" ? w : nil
    }
    /// 模型报的位置常偏一格(12/25:要点 5,次次点在 6 上)。系统说那里是另一个键,就挪到真正的键上;找不到返回那里实际是什么
    static func snap(_ p: CGPoint, _ target: String) -> (CGPoint, wrong: String?) {
        guard let want = keycap(target) else { return (p, nil) }
        func names(_ e: AXUIElement) -> [String] { [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { (attr(e, $0) as? String)?.lowercased() }.filter { !$0.isEmpty } }
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.4); var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit)
        guard let hit else { return (p, nil) }
        let here = names(hit); guard !here.contains(want), let got = here.first(where: { keycap($0) != nil }) else { return (p, nil) }
        var top = hit, budget = 300
        for _ in 0..<3 {
            guard let u = attr(top, kAXParentAttribute) else { break }; top = u as! AXUIElement
            var line = [top]
            while !line.isEmpty, budget > 0 {
                let e = line.removeFirst(); budget -= 1
                if names(e).contains(want), let pv = attr(e, kAXPositionAttribute), let sv = attr(e, kAXSizeAttribute) {
                    var o = CGPoint.zero, z = CGSize.zero
                    if AXValueGetValue(pv as! AXValue, .cgPoint, &o), AXValueGetValue(sv as! AXValue, .cgSize, &z), z.width > 4 { return (CGPoint(x: o.x + z.width / 2, y: o.y + z.height / 2), nil) }
                }
                line += attr(e, "AXChildren") as? [AXUIElement] ?? []
            }
        }
        return (p, got)
    }
    static func scene(at p: CGPoint?) -> Scene {
        var s = Scene(app: NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""); let browser = Guard.browsers.contains(s.app); var page = false; if browser { let w = window(); s.host = w?.host ?? ""; page = w?.page ?? false }
        let sys = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(sys, 0.6)
        var el: AXUIElement?
        if let p { AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &el) }
        else if let f = attr(sys, kAXFocusedUIElementAttribute) { el = (f as! AXUIElement) }
        guard let el else { s.blind = browser && !page; return s }
        AXUIElementSetMessagingTimeout(el, 0.6)
        if p != nil { var pid: pid_t = 0; AXUIElementGetPid(el, &pid); if let b = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier { s.app = b } }
        let role = attr(el, kAXRoleAttribute) as? String ?? "", sub = attr(el, kAXSubroleAttribute) as? String ?? ""
        s.role = role + " " + sub; s.secure = sub == (kAXSecureTextFieldSubrole as String)
        // 点中按钮里的文字或图标时,按钮的名字在上一层
        var cur: AXUIElement? = el, words: [String] = []
        for _ in 0..<3 {
            guard let c = cur else { break }
            let r = attr(c, kAXRoleAttribute) as? String ?? ""
            if ["AXWindow", "AXWebArea", "AXScrollArea", "AXApplication"].contains(r) { break }
            words += [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap { attr(c, $0) as? String }
            if r == "AXStaticText", let v = attr(c, kAXValueAttribute) as? String { words.append(String(v.prefix(60))) }
            if r == "AXButton" || p == nil { break }
            cur = attr(c, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        // 窗口没报网址(别的浏览器、App 里嵌的网页):往上找到网页那一层再问一次
        if s.host.isEmpty {
            var up: AXUIElement? = el, web = false
            for _ in 0..<60 {
                guard let c = up else { break }
                if attr(c, kAXRoleAttribute) as? String == "AXWebArea" { web = true; page = page || attr(c, kAXURLAttribute) != nil; if let h = (attr(c, kAXURLAttribute) as? URL)?.host { s.host = h } }
                up = attr(c, kAXParentAttribute).map { $0 as! AXUIElement }
            }
            s.blind = browser && Guard.unseen(s.app, page: page, web: web, role: role)
        }
        s.label = String(words.filter { !$0.isEmpty }.joined(separator: " ").prefix(160))
        return s
    }
}

/// 手:鼠标键盘
enum Hands {
    static let src = CGEventSource(stateID: .privateState)
    static func send(_ e: CGEvent?) { e?.setIntegerValueField(.eventSourceUserData, value: MAGIC); e?.post(tap: .cghidEventTap) }
    static func nap(_ s: Double) async throws { try await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func mouse(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left, n: Int64 = 1, flags: CGEventFlags = []) {
        let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b); e?.setIntegerValueField(.mouseEventClickState, value: n); if !flags.isEmpty { e?.flags = flags }; send(e)
    }
    static func glide(to p: CGPoint, _ t: CGEventType = .mouseMoved) async throws {
        let a = CGEvent(source: nil)?.location ?? p
        for i in 1...12 { let k = Double(i) / 12, e = k * k * (3 - 2 * k); mouse(t, CGPoint(x: a.x + (p.x - a.x) * e, y: a.y + (p.y - a.y) * e)); try await nap(0.012) }
    }
    static func click(_ p: CGPoint, right: Bool, count: Int, flags: CGEventFlags = []) async throws {
        try await glide(to: p); try await nap(0.05)
        for i in 1...max(1, min(count, 3)) {
            mouse(right ? .rightMouseDown : .leftMouseDown, p, right ? .right : .left, n: Int64(i), flags: flags); usleep(30_000)
            mouse(right ? .rightMouseUp : .leftMouseUp, p, right ? .right : .left, n: Int64(i), flags: flags); usleep(50_000)
        }
    }
    static func drag(_ a: CGPoint, _ b: CGPoint) async throws {
        try await glide(to: a); mouse(.leftMouseDown, a); defer { mouse(.leftMouseUp, b) }
        try await nap(0.15); try await glide(to: b, .leftMouseDragged); try await nap(0.15)
    }
    static func scroll(_ p: CGPoint, dx: Int32, dy: Int32) async throws {
        try await glide(to: p)
        for _ in 0..<5 { send(CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)); try await nap(0.03) }
    }
    static func type(_ s: String) async throws {
        for ch in s {
            if ch.isNewline { try key("return") } else {
                let u = Array(String(ch).utf16)
                for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down); e?.flags = []; e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); send(e) }
            }
            try await nap(0.008)
        }
    }
    static let codes: [String: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50, "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121]
    static let mods: [String: CGEventFlags] = ["cmd": .maskCommand, "command": .maskCommand, "shift": .maskShift, "option": .maskAlternate, "alt": .maskAlternate, "ctrl": .maskControl, "control": .maskControl]
    static func key(_ combo: String) throws {
        let parts = combo.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init)
        guard let last = parts.last, let code = codes[last] else { throw Failure(L("不认识的按键 \(combo)", "Unknown key \(combo)")) }
        var f: CGEventFlags = []
        for m in parts.dropLast() { guard let x = mods[m] else { throw Failure(L("不认识的按键 \(combo)", "Unknown key \(combo)")) }; f.insert(x) }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down); e?.flags = f; send(e); usleep(15_000) }
    }
}
