import Foundation

/// 「再做一次」:做成过的事存个名字,下次说名字就照着做。不逐点重放:文件名、窗口位置每次都不同,
/// 只把上次走通的步骤告诉模型;要点头的动作照样问
struct Routine: Codable, Equatable { var name: String, said: String, steps: [String], local = true }
enum Routines {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Ruyi/routines.json")
    static func load(_ u: URL = url) -> [Routine] { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode([Routine].self, from: $0) } ?? [] }
    static func save(_ l: [Routine], _ u: URL = url) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(l).write(to: u, options: .atomic)
    }
    /// 同名的换新
    static func put(_ r: Routine, _ u: URL = url) throws { try save(load(u).filter { plain($0.name) != plain(r.name) } + [r], u) }
    static func drop(_ name: String, _ u: URL = url) throws { try save(load(u).filter { $0.name != name }, u) }

    /// 说话会多带「帮我」「一下」和标点,去掉再比
    static func plain(_ s: String) -> String {
        var t = String(s.lowercased().filter { $0.isLetter || $0.isNumber })
        for a in ["请帮我", "帮我", "请", "再"] where t.hasPrefix(a) && t.count > a.count + 1 { t.removeFirst(a.count); break }
        for z in ["一次", "一下", "一遍", "吧"] where t.hasSuffix(z) && t.count > z.count + 1 { t.removeLast(z.count); break }
        return t
    }
    /// 名字对上,或原话一字不差,才算;差一点都当新吩咐
    static func find(_ said: String, _ l: [Routine] = load()) -> Routine? { let p = plain(said); return p.isEmpty ? nil : l.first { plain($0.name) == p || plain($0.said) == p } }
    static func again(_ s: String) -> Bool { ["再做一次", "再来一次", "再做一遍", "再来一遍", "do it again", "again", "one more time"].contains(s.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))) }
    static func name(_ said: String) -> String { let t = said.components(separatedBy: "\n")[0]; return t.count > 16 ? String(t.prefix(16)) : t }
    /// 只留走通了的;没反应的、被退回的不教
    static func good(_ did: [String]) -> [String] { did.filter { $0.contains("→ ok") && !$0.contains(Agent.dead) }.suffix(30).map { String(($0.components(separatedBy: "→ ok")[0] + "→ ok").prefix(200)) } }
    static func hint(_ r: Routine) -> String {
        "\nThe user has had this done before and it worked. The steps that worked last time, as a guide only:\n" + r.steps.map { "- \($0)" }.joined(separator: "\n") + "\nFollow the same way, but look first: files, names, dates and positions may be different now. Work with what is there today, never with file names from last time that are gone. Do the whole request again from the start. If there is nothing left to do this time, change nothing: call done and say there was nothing new."
    }
    static func test() -> [String] {
        var bad: [String] = []; func want(_ n: String, _ ok: Bool) { if !ok { bad.append(n) } }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ruyi-r-\(UUID().uuidString)/r.json"); defer { try? FileManager.default.removeItem(at: u.deletingLastPathComponent()) }
        let a = Routine(name: "整理下载", said: "把下载里的图片放进图片文件夹", steps: ["open_folder → ok"])
        do { try put(a, u); try put(Routine(name: "整理下载", said: "新的", steps: []), u); want("同名换新", load(u).count == 1 && load(u)[0].said == "新的"); try drop("整理下载", u); want("删掉", load(u).isEmpty) } catch { bad.append("存不进去") }
        want("认名字", ["整理下载", "帮我整理下载。", "再整理下载一次", "整理下载吧"].allSatisfy { find($0, [a]) == a }); want("差一点不算", find("整理下载和桌面", [a]) == nil && find("别整理下载", [a]) == nil && find("", [a]) == nil)
        want("只教走通的", good(["click a → ok", "click b → ok" + Agent.dead, "click c → not done: x", "open_folder path=~/x → ok. On disk: 私人.txt"]) == ["click a → ok", "open_folder path=~/x → ok"])
        want("再做一次", again("再做一次！") && !again("再做一次表格"))
        return bad
    }
}
