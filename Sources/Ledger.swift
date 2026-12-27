import Foundation

/// 账本:文件活动了哪几个,一个一个当场记;做到一半出错,已经动的也在账上。
/// 撤回只做两件事:搬回原处,或把它新做的东西扔进废纸篓。从不直接删,从不盖掉别的文件,后来被人改过的不动
struct Change: Equatable {
    enum Kind { case moved, copied, folder, zipped, extracted, trashed, tagged }
    let kind: Kind, from: URL?, to: URL
    var id: UInt64 = 0, time = Date.distantPast      // 当时是哪个文件、最后改动时间,撤回前对一遍
    var old: [String] = [], new: [String] = []       // 标签
}
enum Ledger {
    static var now: [Change] = []
    private static let fm = FileManager.default
    static func add(_ k: Change.Kind, _ from: URL?, _ to: URL, old: [String] = [], new: [String] = []) { let s = stamp(to, deep: [.copied, .zipped, .extracted].contains(k)); now.append(Change(kind: k, from: from, to: to, id: s.0, time: s.1, old: old, new: new)) }

    /// 文件夹要看到最里面:里面任何一个改过、多出来,都算改过
    private static func stamp(_ u: URL, deep: Bool = true) -> (UInt64, Date) {
        guard let a = try? fm.attributesOfItem(atPath: u.path) else { return (0, .distantPast) }
        var t = a[.modificationDate] as? Date ?? .distantPast
        if deep, a[.type] as? FileAttributeType == .typeDirectory, let e = fm.enumerator(at: u, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) { for case let f as URL in e { if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d > t { t = d } } }
        return ((a[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0, t)
    }
    private static func peek(_ u: URL) -> Int32 { var s = stat(); return lstat(u.path, &s) == 0 ? 0 : errno }
    static func tags(_ u: URL) -> [String] { var v: AnyObject?; try? (NSURL(fileURLWithPath: u.path)).getResourceValue(&v, forKey: .tagNamesKey); return v as? [String] ?? [] }

    /// 给人看的账单,同一类同一处的合成一行
    static func lines(_ l: [Change]) -> [String] {
        func name(_ u: URL) -> String { L("「\(u.lastPathComponent)」", "“\(u.lastPathComponent)”") }
        var out: [String] = [], i = 0
        while i < l.count {
            let c = l[i], dir = c.to.deletingLastPathComponent(), renamed = c.kind == .moved && c.from?.deletingLastPathComponent().path == dir.path
            func like(_ d: Change) -> Bool { d.kind == c.kind && (c.kind == .trashed ? d.from?.deletingLastPathComponent().path == c.from?.deletingLastPathComponent().path : d.to.deletingLastPathComponent().path == dir.path) && d.new == c.new && (d.kind != .moved || (d.from?.deletingLastPathComponent().path == dir.path) == renamed) }
            var j = i; while j < l.count, like(l[j]) { j += 1 }
            let g = l[i..<j], n = g.count, what = g.prefix(3).map { name(c.kind == .trashed ? $0.from ?? $0.to : $0.to) }.joined(separator: L("、", ", ")) + (n > 3 ? L(" 等 \(n) 个", " and \(n - 3) more") : "")
            switch c.kind {
            case .moved where renamed: out += g.prefix(3).map { L("改名：\($0.from!.lastPathComponent) → \($0.to.lastPathComponent)", "Renamed: \($0.from!.lastPathComponent) → \($0.to.lastPathComponent)") }; if n > 3 { out.append(L("…一共改了 \(n) 个名字", "…\(n) renamed in all")) }
            case .moved: out.append(L("移到\(name(dir))：\(what)", "Moved to \(name(dir)): \(what)"))
            case .copied: out.append(L("拷贝到\(name(dir))：\(what)", "Copied to \(name(dir)): \(what)"))
            case .folder: out.append(L("新建文件夹：\(what)", "New folder: \(what)"))
            case .zipped: out.append(L("压缩出：\(what)", "Made archive: \(what)"))
            case .extracted: out.append(L("解压出：\(what)", "Extracted: \(what)"))
            case .trashed: out.append(L("扔进废纸篓：\(what)", "Moved to Trash: \(what)"))
            case .tagged: out.append(c.new.isEmpty ? L("去掉标签：\(what)", "Tags removed: \(what)") : L("打标签\(c.new.joined(separator: "、"))：\(what)", "Tagged \(c.new.joined(separator: ", ")): \(what)"))
            }
            i = j
        }
        return out
    }
    /// 倒着一件件撤。返回撤成几件、哪些没动和为什么
    static func undo(_ l: [Change]) -> (done: Int, left: [String]) {
        var n = 0, left: [String] = []
        func skip(_ u: URL, _ why: String) { left.append(L("「\(u.lastPathComponent)」\(why)", "“\(u.lastPathComponent)” \(why)")) }
        for c in l.reversed() {
            let s = stamp(c.to, deep: [.copied, .zipped, .extracted].contains(c.kind))
            if s.0 == 0, c.kind == .trashed, [EPERM, EACCES].contains(peek(c.to)) { skip(c.from ?? c.to, L("macOS 不让我从废纸篓里拿。打开废纸篓，右键它，选「放回原处」", "macOS won’t let me take it from the Trash. Open the Trash, right-click it and choose Put Back")); continue }
            guard s.0 != 0, s.0 == c.id else { skip(c.kind == .trashed ? c.from ?? c.to : c.to, L("已经不在那儿了", "is no longer there")); continue }
            do {
                switch c.kind {
                case .moved, .trashed:
                    guard let home = c.from else { continue }
                    if fm.fileExists(atPath: home.path) { skip(home, L("原处已有同名的，没动", "was left alone: that name is taken at the old place")); continue }
                    guard Agent.dir(home.deletingLastPathComponent().path) != nil else { skip(home, L("原来的文件夹没了", "has no old folder to go back to")); continue }
                    try fm.moveItem(at: c.to, to: home); guard stamp(home).0 == c.id else { skip(home, L("没搬回去", "did not go back")); continue }
                case .folder:
                    guard (try fm.contentsOfDirectory(atPath: c.to.path)).allSatisfy({ $0.hasPrefix(".") }) else { skip(c.to, L("里面有东西，留着", "is not empty, so it stays")); continue }
                    try fm.trashItem(at: c.to, resultingItemURL: nil)
                case .copied, .zipped, .extracted:
                    if s.1 > c.time { skip(c.to, L("后来改过，留着", "was changed later, so it stays")); continue }
                    try fm.trashItem(at: c.to, resultingItemURL: nil)
                case .tagged:
                    guard Set(tags(c.to)) == Set(c.new) else { skip(c.to, L("标签后来改过，没动", "was left alone: its tags changed later")); continue }
                    try (c.to as NSURL).setResourceValue(c.old, forKey: .tagNamesKey)
                }
                n += 1
            } catch { skip(c.to, error.localizedDescription) }
        }
        return (n, left)
    }
    /// 自测:临时夹里真做一遍再撤。会用到废纸篓的几种不在这里试(每次编译都会往他的废纸篓里扔东西),另有 --undo-trash-test
    static func test() async -> [String] {
        let d = fm.temporaryDirectory.appendingPathComponent("ruyi-undo-\(UUID().uuidString)").standardizedFileURL, s = d.appendingPathComponent("s"), t = d.appendingPathComponent("t"); defer { try? fm.removeItem(at: d); now = [] }
        var bad: [String] = []; func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        func here(_ u: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: u.path)) ?? []).sorted() }
        do {
            for u in [s, t] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
            for n in ["a.txt", "b.txt", "c.txt"] { try Data(n.utf8).write(to: s.appendingPathComponent(n)) }
            now = []; _ = try Files.rename([s.appendingPathComponent("a.txt")], ["a2.txt"]); _ = try Files.move(Files.pick("all", in: s), to: t, copy: false, name: ""); _ = try Files.tag([t.appendingPathComponent("a2.txt")], ["Red"])
            want("记账", now.count == 5 && lines(now).count == 3); let r = undo(now)
            want("撤回", r.done == 5 && r.left.isEmpty && here(s) == ["a.txt", "b.txt", "c.txt"] && here(t).isEmpty && tags(s.appendingPathComponent("a.txt")).isEmpty)
            now = []; _ = try Files.move([s.appendingPathComponent("a.txt"), s.appendingPathComponent("b.txt")], to: t, copy: false, name: ""); try Data("新的".utf8).write(to: s.appendingPathComponent("a.txt"))
            let q = undo(now); want("原处有同名的不盖", try q.done == 1 && q.left.count == 1 && String(contentsOf: s.appendingPathComponent("a.txt"), encoding: .utf8) == "新的" && here(t) == ["a.txt"])
            now = []; _ = try Files.move([s.appendingPathComponent("c.txt")], to: t, copy: false, name: ""); let c = t.appendingPathComponent("c.txt"), other = t.appendingPathComponent("other"); try Data("别的".utf8).write(to: other); try fm.removeItem(at: c); try fm.moveItem(at: other, to: c)
            want("换成了别的文件不动", undo(now).done == 0 && here(t).contains("c.txt"))
            now = []; _ = try Files.move([s.appendingPathComponent("b.txt")], to: t, copy: true, name: ""); try fm.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: t.appendingPathComponent("b.txt").path)
            let k = undo(now); want("拷贝后来改过就留着", k.done == 0 && k.left.count == 1 && here(t).contains("b.txt"))
            let f = d.appendingPathComponent("f"); try fm.createDirectory(at: f, withIntermediateDirectories: false); now = []; add(.folder, nil, f); try Data().write(to: f.appendingPathComponent("x")); want("新文件夹里有东西就留着", undo(now).done == 0 && fm.fileExists(atPath: f.path))
        } catch { bad.append("撤回出错 \((error as? Files.Stop)?.why ?? error.localizedDescription)") }
        return bad
    }
}
