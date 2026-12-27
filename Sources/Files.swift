import Foundation

/// 访达里的固定活:搬、拷、压缩、解压、打标签。小模型在屏幕上一步步点老出错,这里一次做完,做完去硬盘核对。
/// 三条底线:不覆盖已有的,不碰隐藏文件,放到哪里先过 Guard.place。
enum Files {
    struct Stop: Error { let why: String; init(_ w: String) { why = w } }
    private static let fm = FileManager.default

    static func url(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath).standardizedFileURL }
    static func parts(_ s: String) -> [String] { s.split(whereSeparator: { "|\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    /// 点名的文件逐个核实在不在;"all" = 看得见的文件;压缩、拷贝时连里面的文件夹一起(12/25:压缩整个文件夹漏了子文件夹)
    static func pick(_ names: String, in dir: URL, folders: Bool = false) throws -> [URL] {
        guard Agent.dir(dir.path) != nil else { throw Stop("error: there is no folder at \(dir.path)") }
        let here = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        if names.trimmingCharacters(in: .whitespaces).lowercased() == "all" {
            let f = here.map { dir.appendingPathComponent($0) }.filter { folders || Agent.dir($0.path) == nil }
            if f.isEmpty { throw Stop("error: there are no files directly in \(dir.lastPathComponent). It has: \(here.prefix(30).joined(separator: " | "))") }
            return f
        }
        func plain(_ s: String) -> String { String(s.precomposedStringWithCanonicalMapping.map { $0.isWhitespace ? " " : $0 }) }      // 系统截图的名字里有一种特殊空格,模型抄成普通空格就对不上
        let want = parts(names).map { ($0 as NSString).lastPathComponent }.map { n in here.contains(n) ? n : { $0.count == 1 ? $0[0] : n }(here.filter { plain($0) == plain(n) }) }, miss = want.filter { !here.contains($0) }
        guard !want.isEmpty, miss.isEmpty else { throw Stop("not done: \(miss.isEmpty ? "no file names given" : "not in \(dir.lastPathComponent): \(miss.joined(separator: " | "))"). What is there: \(here.prefix(40).joined(separator: " | "))") }
        return want.map { dir.appendingPathComponent($0) }
    }
    /// 每一层里的文件(「把所有子文件夹里的文件都拿出来」)。隐藏的、程序包里面的、目的地里已有的都不算
    static func deep(in dir: URL, but dest: URL) throws -> [URL] {
        guard Agent.dir(dir.path) != nil else { throw Stop("error: there is no folder at \(dir.path)") }
        let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isPackageKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]); var out: [URL] = []
        while let u = e?.nextObject() as? URL {
            if u.standardizedFileURL.path == dest.path { e?.skipDescendants(); continue }
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isPackageKey]); if v?.isRegularFile == true || v?.isPackage == true { out.append(u.standardizedFileURL) }
            if out.count > 500 { throw Stop("not done: more than 500 files in there. Do one subfolder at a time") }
        }
        if out.isEmpty { throw Stop("error: there are no files at any depth in \(dir.lastPathComponent)") }
        return out.sorted { $0.path < $1.path }
    }
    /// 撞名就加 _1、_2,谁也不盖
    private static func spread(_ f: [URL], _ dir: URL) -> [URL] {
        var used = Set<String>()
        return f.map { u in
            let ext = u.pathExtension, stem = u.deletingPathExtension().lastPathComponent; var n = u.lastPathComponent, k = 1
            while used.contains(n.lowercased()) || fm.fileExists(atPath: dir.appendingPathComponent(n).path) { n = "\(stem)_\(k)" + (ext.isEmpty ? "" : ".\(ext)"); k += 1 }
            used.insert(n.lowercased()); return dir.appendingPathComponent(n)
        }
    }
    private static func run(_ tool: String, _ a: [String], in dir: URL? = nil) async -> Int32 {
        await withCheckedContinuation { c in
            let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a; p.currentDirectoryURL = dir
            p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(returning: -1) }
        }
    }
    private static func free(_ to: [URL]) throws {
        if Set(to.map { $0.lastPathComponent.lowercased() }).count != to.count { throw Stop("not done: two of them would get the same name") }
        if let u = to.first(where: { fm.fileExists(atPath: $0.path) }) { throw Stop("not done: \(u.lastPathComponent) already exists there. Do not replace it; tell the user") }
    }

    static func move(_ f: [URL], to dir: URL, copy: Bool, name: String, number: Bool = false) throws -> String {
        guard Agent.dir(dir.path) != nil else { throw Stop("error: there is no folder at \(dir.path). Make it with new_folder first") }
        if !name.isEmpty, f.count != 1 || name.contains("/") || name.hasPrefix(".") || (name as NSString).pathExtension.lowercased() != f[0].pathExtension.lowercased() { throw Stop("not done: new_name works for one file and keeps its extension") }
        let to = number ? spread(f, dir) : f.map { dir.appendingPathComponent(name.isEmpty ? $0.lastPathComponent : name) }
        if f.contains(where: { (dir.path + "/").hasPrefix($0.path + "/") }) { throw Stop("not done: a folder cannot go into itself") }
        try free(to)
        for (a, b) in Swift.zip(f, to) { if copy { try fm.copyItem(at: a, to: b) } else { try fm.moveItem(at: a, to: b) }; Ledger.add(copy ? .copied : .moved, a, b) }
        guard to.allSatisfy({ fm.fileExists(atPath: $0.path) }), copy || !f.contains(where: { fm.fileExists(atPath: $0.path) }) else { throw Stop("error: checked the disk, not everything arrived") }
        return "ok, checked on disk. \(copy ? "Copied" : "Moved") into \(dir.lastPathComponent): \(to.map(\.lastPathComponent).joined(separator: " | "))"
    }
    /// 一次改一批名字,一一对应。先查清楚再动手,中途出错就全部改回去
    static func rename(_ f: [URL], _ names: [String]) throws -> String {
        guard f.count == names.count else { throw Stop("not done: \(f.count) files but \(names.count) new names. Give one new name per file, in the same order, separated by |") }
        if let n = names.first(where: { $0.hasPrefix(".") || $0.contains("/") || $0.contains(":") }) { throw Stop("not done: \"\(n)\" cannot be a file name here") }
        let bare = Swift.zip(f, names).first { !$0.0.pathExtension.isEmpty && ($0.1 as NSString).pathExtension.isEmpty && Agent.dir($0.0.path) == nil }
        if let bare { throw Stop("not done: \"\(bare.1)\" has no extension; the old name is \(bare.0.lastPathComponent). Give the whole new name") }
        let to = Swift.zip(f, names).map { $0.0.deletingLastPathComponent().appendingPathComponent($0.1) }; try free(to)
        var done: [(URL, URL)] = []
        do { for (a, b) in Swift.zip(f, to) { try fm.moveItem(at: a, to: b); done.append((a, b)) } } catch { for (a, b) in done.reversed() { try? fm.moveItem(at: b, to: a) }; throw Stop("error: renaming failed, everything was put back: \(error.localizedDescription)") }
        guard to.allSatisfy({ fm.fileExists(atPath: $0.path) }) else { throw Stop("error: checked the disk, not every new name is there") }
        for (a, b) in done { Ledger.add(.moved, a, b) }
        return "ok, checked on disk. Renamed: \(Swift.zip(f, to).map { "\($0.0.lastPathComponent) → \($0.1.lastPathComponent)" }.joined(separator: " | "))"
    }
    static func zip(_ f: [URL], from dir: URL, to: URL) async throws -> String {
        guard to.pathExtension.lowercased() == "zip", !to.lastPathComponent.hasPrefix("."), Agent.dir(to.deletingLastPathComponent().path) != nil else { throw Stop("not done: to must be the full path of the new archive, ending in .zip, in a folder that exists") }
        try free([to])
        guard await run("/usr/bin/zip", ["-q", "-r", "-y", "-X", to.path] + f.map { "./" + $0.lastPathComponent }, in: dir) == 0, fm.fileExists(atPath: to.path), await run("/usr/bin/unzip", ["-tqq", to.path]) == 0 else { throw Stop("error: the archive was not made") }
        Ledger.add(.zipped, nil, to)
        return "ok, checked on disk. Made \(to.path) with: \(f.map(\.lastPathComponent).joined(separator: " | "))"
    }
    static func extract(_ z: URL, to dir: URL) async throws -> String {
        guard z.pathExtension.lowercased() == "zip" else { throw Stop("not done: only .zip files") }
        guard Agent.dir(dir.path) != nil else { throw Stop("error: there is no folder at \(dir.path). Make it with new_folder first") }
        // 先解到临时夹,核对没重名再搬过去;解一半出错不会留一地
        let tmp = fm.temporaryDirectory.appendingPathComponent("ruyi-\(UUID().uuidString)"); try fm.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? fm.removeItem(at: tmp) }
        guard await run("/usr/bin/ditto", ["-x", "-k", z.path, tmp.path]) == 0 else { throw Stop("error: could not extract it. It may be damaged or need a password") }
        // 网上下载的标记要传下去,不然解出来的程序会绕过系统的安全提示
        var b = [UInt8](repeating: 0, count: 512); let n = getxattr(z.path, "com.apple.quarantine", &b, b.count, 0, 0)
        if n > 0, let q = String(bytes: b[..<n], encoding: .utf8) { guard await run("/usr/bin/xattr", ["-r", "-w", "com.apple.quarantine", q, tmp.path]) == 0 else { throw Stop("error: could not keep the download mark, so nothing was extracted") } }
        let got = try fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil).filter { $0.lastPathComponent != "__MACOSX" && $0.lastPathComponent != ".DS_Store" }
        guard !got.isEmpty else { throw Stop("error: the archive is empty") }
        if let h = got.first(where: { $0.lastPathComponent.hasPrefix(".") }) { throw Stop("not done: the archive holds a hidden file (\(h.lastPathComponent)), so nothing was extracted. Tell the user") }
        let to = got.map { dir.appendingPathComponent($0.lastPathComponent) }; try free(to)
        for (a, b) in Swift.zip(got, to) { try fm.moveItem(at: a, to: b); Ledger.add(.extracted, nil, b) }
        return "ok, checked on disk. Extracted into \(dir.lastPathComponent): \(to.map(\.lastPathComponent).sorted().joined(separator: " | "))"
    }
    /// 家目录第一层的主文件夹(文稿、桌面、下载这些)
    static func main(_ u: URL, home: String) -> Bool { u.standardizedFileURL.deletingLastPathComponent().path == home && ["desktop", "documents", "downloads", "library", "movies", "music", "pictures", "public", "applications"].contains(u.lastPathComponent.lowercased()) }
    /// 只扔进废纸篓,从不直接删;那个盘没有废纸篓就停手。真扔只在虚拟机里试,自测不碰
    static func trash(_ f: [URL]) throws -> String {
        var gone: [String] = []
        for u in f {
            var there: NSURL?
            do { try fm.trashItem(at: u, resultingItemURL: &there) } catch { throw Stop("error: \(u.lastPathComponent) could not go to the Trash: \(error.localizedDescription). \(gone.isEmpty ? "Nothing was trashed" : "Already in the Trash: \(gone.joined(separator: " | "))")") }
            guard !fm.fileExists(atPath: u.path) else { throw Stop("error: checked the disk, \(u.lastPathComponent) is still there") }
            if let t = there as URL? { Ledger.add(.trashed, u, t) }
            gone.append(u.lastPathComponent)
        }
        return "ok, checked on disk. Now in the Trash, no longer in the folder: \(gone.joined(separator: " | "))"
    }
    static func tag(_ f: [URL], _ names: [String]) throws -> String {
        let clear = names.isEmpty || names.contains { ["none", "remove", "clear"].contains($0.lowercased()) }
        for u in f {
            var now: AnyObject?; try (u as NSURL).getResourceValue(&now, forKey: .tagNamesKey)
            let old = now as? [String] ?? [], new = clear ? [] : old + names.filter { n in !old.contains { $0.lowercased() == n.lowercased() } }
            try (u as NSURL).setResourceValue(new, forKey: .tagNamesKey)
            let fresh = NSURL(fileURLWithPath: u.path); var after: AnyObject?; try fresh.getResourceValue(&after, forKey: .tagNamesKey)
            guard Set(after as? [String] ?? []) == Set(new) else { throw Stop("error: the tag did not stay on \(u.lastPathComponent)") }
            if Set(old) != Set(new) { Ledger.add(.tagged, nil, u, old: old, new: new) }
        }
        return "ok, checked on disk. \(clear ? "Tags removed from" : "Tagged \(names.joined(separator: ", ")):") \(f.map(\.lastPathComponent).joined(separator: " | "))"
    }

    /// 自测:在临时夹里真做一遍
    static func test() async -> [String] {
        let d = fm.temporaryDirectory.appendingPathComponent("ruyi-test-\(UUID().uuidString)").standardizedFileURL, s = d.appendingPathComponent("s"), t = d.appendingPathComponent("t"); defer { try? fm.removeItem(at: d) }
        var bad: [String] = []
        func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        func stops(_ n: String, _ f: () async throws -> String) async { do { _ = try await f(); bad.append(n) } catch {} }
        do {
            for u in [s, t] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
            for n in ["a.txt", "-b.txt", "c d.txt"] { try Data(n.utf8).write(to: s.appendingPathComponent(n)) }
            let all = try pick("all", in: s), z = d.appendingPathComponent("o.zip"); want("全选", all.count == 3)
            _ = try await zip(all, from: s, to: z); await stops("压缩盖掉旧的") { try await zip(all, from: s, to: z) }
            _ = try await extract(z, to: t); want("解压", ["a.txt", "-b.txt", "c d.txt"].allSatisfy { fm.fileExists(atPath: t.appendingPathComponent($0).path) })
            let h = d.appendingPathComponent("h"), hz = d.appendingPathComponent("h.zip"), ht = d.appendingPathComponent("ht"); for u in [h, ht] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
            try Data("x".utf8).write(to: h.appendingPathComponent(".zshenv")); try Data("x".utf8).write(to: h.appendingPathComponent("ok.txt")); _ = await run("/usr/bin/zip", ["-q", "-r", hz.path, "."], in: h)
            await stops("压缩包里藏着隐藏文件") { try await extract(hz, to: ht) }; want("藏了隐藏文件就一个都不解", try fm.contentsOfDirectory(atPath: ht.path).isEmpty)
            await stops("解压盖掉旧的") { try await extract(z, to: t) }
            await stops("移动盖掉旧的") { try move([all[0]], to: t, copy: false, name: "") }
            _ = try move([s.appendingPathComponent("a.txt")], to: t, copy: false, name: "z.txt"); want("移动改名", fm.fileExists(atPath: t.appendingPathComponent("z.txt").path) && !fm.fileExists(atPath: s.appendingPathComponent("a.txt").path))
            _ = try tag([t.appendingPathComponent("z.txt")], ["Red"]); _ = try tag([t.appendingPathComponent("z.txt")], ["none"])
            _ = try rename([s.appendingPathComponent("-b.txt"), s.appendingPathComponent("c d.txt")], ["b2.txt", "c2.md"]); want("批量改名", fm.fileExists(atPath: s.appendingPathComponent("b2.txt").path) && fm.fileExists(atPath: s.appendingPathComponent("c2.md").path))
            await stops("改名撞上旧的") { try rename([s.appendingPathComponent("b2.txt")], ["c2.md"]) }
            await stops("改成隐藏文件") { try rename([s.appendingPathComponent("b2.txt")], [".b2.txt"]) }
            await stops("改名个数不对") { try rename([s.appendingPathComponent("b2.txt")], ["x.txt", "y.txt"]) }
            try fm.createDirectory(at: s.appendingPathComponent("sub"), withIntermediateDirectories: true)
            want("全选带文件夹", try pick("all", in: s, folders: true).count == 3 && pick("all", in: s).count == 2)
            let tree = d.appendingPathComponent("tree"), flat = tree.appendingPathComponent("flat")
            for p in ["a/aa", "b", "flat"] { try fm.createDirectory(at: tree.appendingPathComponent(p), withIntermediateDirectories: true) }
            for p in ["top.txt", "a/x.txt", "a/aa/x.txt", "b/.hid", "flat/top.txt"] { try Data(p.utf8).write(to: tree.appendingPathComponent(p)) }
            let deepest = try deep(in: tree, but: flat); _ = try move(deepest, to: flat, copy: false, name: "", number: true)
            want("各层取出", try deepest.count == 3 && (fm.contentsOfDirectory(atPath: flat.path)).sorted() == ["top.txt", "top_1.txt", "x.txt", "x_1.txt"] && String(contentsOf: flat.appendingPathComponent("top.txt"), encoding: .utf8) == "flat/top.txt")
            let shot = "Screenshot 10.15\u{202F}am.png"; try Data().write(to: t.appendingPathComponent(shot))
            want("特殊空格", try pick("Screenshot 10.15 am.png", in: t).map(\.lastPathComponent) == [shot])
            await stops("没有的文件") { _ = try pick("nope.txt", in: s); return "" }
        } catch { bad.append("文件活出错 \((error as? Stop)?.why ?? error.localizedDescription)") }
        return bad
    }
}
