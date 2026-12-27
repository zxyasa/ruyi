// 图标:玉如意(Codex 出的底图 assets/icon.jpg)裁成圆角;小尺寸只留云头,不然糊。用法:swift icon.swift 输出.iconset
import AppKit
let out = CommandLine.arguments[1]; try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let art = NSImage(contentsOfFile: "assets/icon.jpg")!, W = art.size.width
for (n, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let s = CGFloat(px), r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    let box = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    NSBezierPath(roundedRect: box, xRadius: s * 0.18, yRadius: s * 0.18).addClip()
    let from = px <= 32 ? NSRect(x: W * 0.03, y: W * 0.50, width: W * 0.5, height: W * 0.5) : NSRect(x: W * 0.02, y: W * 0.02, width: W * 0.96, height: W * 0.96)
    art.draw(in: box, from: from, operation: .copy, fraction: 1)
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
