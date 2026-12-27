import AppKit
import Vision

/// 认字:系统清单里没有、画面上却写着的东西(网页自己画的菜单、候选列表),在画面上找到那几个字,给出准确位置。
/// 只在本机认;画面上只有一处才算,有两处就不猜
enum Sight {
    private static func bare(_ s: String) -> String {
        var w = s.components(separatedBy: .whitespaces).filter { !$0.isEmpty }; let filler = Brain.vague.union(["option", "suggestion", "result", "entry"])
        while w.count > 1, filler.contains(w[0].lowercased()) { w.removeFirst() }
        while w.count > 1, filler.contains(w.last!.lowercased()) { w.removeLast() }
        return w.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”「」"))
    }
    private static func key(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
    /// 图里的字,一行一条(读候选列表用)
    static func lines(_ img: CGImage) -> [String] {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.recognitionLanguages = ["zh-Hans", "en-US"]
        try? VNImageRequestHandler(cgImage: img).perform([r])
        return (r.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }.compactMap { $0.topCandidates(1).first?.string }.filter { $0.count > 1 }
    }
    static func offer(_ l: [String]) -> String { "ok, but a list opened under this field" + (l.isEmpty ? "" : ". Under it now: " + l.prefix(8).map { "\"\($0)\"" }.joined(separator: ", ")) + ". If one of these is the suggestion you want, click it first, with that exact text as target and no number; typed text alone may not count" }
    /// 返回 0–1000 的位置;avoid 是格子所在的地方(0–1),里面的字是他填的,不算
    static func all(_ said: String, in pic: Data, avoid: [CGRect] = []) -> [CGPoint] {
        let t = bare(said), k = key(t); guard k.count > 1, let src = CGImageSourceCreateWithData(pic as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.recognitionLanguages = ["zh-Hans", "en-US"]
        try? VNImageRequestHandler(cgImage: img).perform([r])
        var whole: [CGPoint] = [], part: [CGPoint] = []
        func add(_ b: CGRect, _ to: inout [CGPoint]) { let c = CGPoint(x: b.midX, y: 1 - b.midY); if !avoid.contains(where: { $0.contains(c) }) { to.append(CGPoint(x: c.x * 1000, y: c.y * 1000)) } }
        for o in r.results ?? [] {
            guard let top = o.topCandidates(1).first else { continue }; let s = top.string
            if key(s) == k { add(o.boundingBox, &whole); continue }
            var from = s.startIndex
            while let m = s.range(of: t, options: .caseInsensitive, range: from..<s.endIndex) {
                let glued = { (c: Character?) in c.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false }     // 「port」不能认成「portal」的一半
                if !glued(m.lowerBound > s.startIndex ? s[s.index(before: m.lowerBound)] : nil), !glued(m.upperBound < s.endIndex ? s[m.upperBound] : nil), let b = try? top.boundingBox(for: m) { add(b.boundingBox, &part) }
                from = m.upperBound
            }
        }
        return whole.isEmpty ? part : whole
    }
    /// 有几处时:模型给了大概位置,就对准明显最近的那处;没给就不猜
    static func pick(_ l: [CGPoint], near: CGPoint?) -> CGPoint? {
        if l.count < 2 { return l.first }
        guard let near else { return nil }
        let d = l.map { ($0, hypot($0.x - near.x, $0.y - near.y)) }.sorted { $0.1 < $1.1 }
        return d[0].1 < 120 && d[1].1 > d[0].1 * 2 ? d[0].0 : nil
    }
    static func several(_ t: String, _ l: [CGPoint]) -> String { "error: not done, \"\(t)\" is written in \(l.count) places: " + l.prefix(6).map { "x=\(Int($0.x)) y=\(Int($0.y))" }.joined(separator: "; ") + ". Send the right x and y, without a number" }
}
