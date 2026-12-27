import AppKit

/// 接新模型时考一下:能不能看图、会不会用工具、坐标是像素还是 0–1000。用的是现画的假界面,不含他屏幕上的东西
enum Calibrate {
    static let size = CGSize(width: 1280, height: 800)
    static let buttons: [(String, CGRect)] = [("Save", .init(x: 930, y: 640, width: 110, height: 36)), ("Archive", .init(x: 180, y: 150, width: 120, height: 36)),
                                              ("Preview", .init(x: 1060, y: 120, width: 120, height: 36)), ("Export", .init(x: 150, y: 560, width: 110, height: 36))]
    static func picture() -> String {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSColor(white: 0.95, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
        for (t, b) in buttons {
            let f = NSRect(x: b.minX, y: 800 - b.maxY, width: b.width, height: b.height); NSColor.white.setFill(); NSColor.gray.setStroke()
            let p = NSBezierPath(roundedRect: f, xRadius: 6, yRadius: 6); p.fill(); p.stroke()
            (t as NSString).draw(at: .init(x: f.minX + 24, y: f.minY + 9), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
        }
        return r.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!.base64EncodedString()
    }
    /// 返回调好坐标约定的来源和一句结果;两种约定都点不准就报错
    static func run(_ s: Source) async throws -> (Source, String) {
        try await Brain.ready(s); let pic = picture(); var note = ""
        for px in [s.pixel, !s.pixel] {
            var t = s; t.pixel = px; var hit = 0, secs: [Double] = []
            for (name, box) in buttons {
                let m: [[String: Any]] = [["role": "system", "content": Brain.system(px)], ["role": "user", "content": "The user says: Click \(name)\n[live frame: front window\(px ? ", picture 1280x800 pixels" : "")]\nThere is no item list for this picture, so give x and y.", "images": [pic]]]
                let r = try await Brain.ask(t, m, tools: Brain.tools(px), size: size); secs.append(r.seconds)
                guard let c = r.calls.first(where: { $0.name == "click" }), let x = c.args["x"] as? NSNumber, let y = c.args["y"] as? NSNumber else { continue }
                if box.insetBy(dx: -3, dy: -3).contains(CGPoint(x: x.doubleValue * 1.28, y: y.doubleValue * 0.8)) { hit += 1 }
            }
            if hit == buttons.count { t.tested = true; return (t, String(format: L("✅ 能用：点准 %d/%d,每步约 %.1f 秒，坐标用%@", "✅ Works: %d/%d clicks on target, about %.1f s a step, positions in %@"), hit, hit, secs.sorted()[secs.count / 2], px ? L("像素", "pixels") : "0–1000")) }
            note += "\(px ? L("像素", "pixels") : "0–1000") \(hit)/\(buttons.count) "
        }
        throw Failure(L("接得通，但点不准(\(note.trimmingCharacters(in: .whitespaces)))。换个会看图、会用工具的模型", "Connected, but clicks miss (\(note.trimmingCharacters(in: .whitespaces))). Pick a model that can see images and use tools"))
    }
}
