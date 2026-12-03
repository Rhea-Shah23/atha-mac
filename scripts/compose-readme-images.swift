import AppKit
let src = CommandLine.arguments[1], out = CommandLine.arguments[2]
func load(_ n: String) -> NSImage { let r = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(src)/\(n).png")))!; let i = NSImage(size: NSSize(width: r.pixelsWide, height: r.pixelsHigh)); i.addRepresentation(r); return i }
func crop(_ img: NSImage, top: CGFloat = 0, bottom: CGFloat = 0) -> NSImage {
    let s = img.size; let r = NSImage(size: NSSize(width: s.width, height: s.height - top - bottom))
    r.lockFocus(); img.draw(at: NSPoint(x: 0, y: -bottom), from: .zero, operation: .copy, fraction: 1); r.unlockFocus(); return r
}
let purple = NSColor(red: 0.42, green: 0.36, blue: 0.95, alpha: 1), blue = NSColor(red: 0.18, green: 0.55, blue: 0.98, alpha: 1)
func canvas(_ w: CGFloat, _ h: CGFloat, _ draw: (NSRect) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)
    ctx.cgContext.translateBy(x: 0, y: h); ctx.cgContext.scaleBy(x: 1, y: -1)
    draw(NSRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState(); return rep
}
func background(_ r: NSRect) {
    NSGradient(colors: [purple, blue, NSColor(red: 0.10, green: 0.75, blue: 0.85, alpha: 1)])!.draw(in: r, angle: -30)
    // soft glows
    for (x, y, rad, a) in [(0.15, 0.2, 0.5, 0.18), (0.85, 0.85, 0.45, 0.14)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let c = NSPoint(x: r.width * x, y: r.height * y)
        NSGradient(starting: NSColor.white.withAlphaComponent(a), ending: NSColor.white.withAlphaComponent(0))!
            .draw(fromCenter: c, radius: 0, toCenter: c, radius: r.width * rad, options: [])
    }
}
/// A macOS-style window: rounded, title bar with traffic lights, drop shadow.
func window(_ img: NSImage, title: String, at o: NSPoint, width: CGFloat) {
    let scale = width / img.size.width, bar: CGFloat = 56, rad: CGFloat = 22
    let h = img.size.height * scale + bar
    let frame = NSRect(x: o.x, y: o.y, width: width, height: h)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.45); sh.shadowBlurRadius = 60; sh.shadowOffset = NSSize(width: 0, height: -24); sh.set()
    NSColor(calibratedWhite: 0.14, alpha: 1).setFill(); NSBezierPath(roundedRect: frame, xRadius: rad, yRadius: rad).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: frame, xRadius: rad, yRadius: rad).addClip()
    NSColor(calibratedWhite: 0.19, alpha: 1).setFill(); NSRect(x: o.x, y: o.y, width: width, height: bar).fill()
    for (i, c) in [NSColor(red: 1, green: 0.37, blue: 0.34, alpha: 1), NSColor(red: 1, green: 0.74, blue: 0.18, alpha: 1), NSColor(red: 0.16, green: 0.78, blue: 0.25, alpha: 1)].enumerated() {
        c.setFill(); NSBezierPath(ovalIn: NSRect(x: o.x + 24 + CGFloat(i) * 38, y: o.y + bar / 2 - 12, width: 24, height: 24)).fill()
    }
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 26, weight: .semibold), .foregroundColor: NSColor(calibratedWhite: 0.75, alpha: 1)]
    let t = NSAttributedString(string: title, attributes: attrs); let ts = t.size()
    t.draw(at: NSPoint(x: o.x + (width - ts.width) / 2, y: o.y + (bar - ts.height) / 2))
    img.draw(in: NSRect(x: o.x, y: o.y + bar, width: width, height: img.size.height * scale), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSColor.white.withAlphaComponent(0.08).setStroke(); let p = NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: rad, yRadius: rad); p.lineWidth = 2; p.stroke()
    NSGraphicsContext.restoreGraphicsState()
}
/// The menu bar panel as a popover.
func popover(_ img: NSImage, at o: NSPoint, width: CGFloat) {
    let scale = width / img.size.width, rad: CGFloat = 26
    let frame = NSRect(x: o.x, y: o.y, width: width, height: img.size.height * scale)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.5); sh.shadowBlurRadius = 50; sh.shadowOffset = NSSize(width: 0, height: -20); sh.set()
    NSColor(calibratedWhite: 0.14, alpha: 1).setFill(); NSBezierPath(roundedRect: frame, xRadius: rad, yRadius: rad).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: frame, xRadius: rad, yRadius: rad).addClip()
    img.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.12).setStroke(); let p = NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: rad, yRadius: rad); p.lineWidth = 2; p.stroke()
}
func symbol(_ name: String, _ size: CGFloat, at p: NSPoint, color: NSColor = .white) -> CGFloat {
    let s = NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: size, weight: .medium))!
    let t = NSImage(size: s.size, flipped: false) { r in s.draw(in: r); color.set(); r.fill(using: .sourceAtop); return true }
    t.draw(in: NSRect(x: p.x, y: p.y - s.size.height / 2, width: s.size.width, height: s.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    return s.size.width
}
func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, at p: NSPoint, color: NSColor = .white, centerY: Bool = false) -> NSSize {
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    let sz = a.size(); a.draw(at: NSPoint(x: p.x, y: centerY ? p.y - sz.height / 2 : p.y)); return sz
}
func save(_ rep: NSBitmapImageRep, _ name: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}

let panel = load("menu-panel"), digest = crop(load("digest"), top: 70), review = load("review"), signals = load("signals"),
    stats = load("stats"), thresholds = load("thresholds")

// Hero: menu bar, tagline, digest window, open panel.
save(canvas(2400, 1560) { r in
    background(r)
    NSColor.black.withAlphaComponent(0.35).setFill(); NSRect(x: 0, y: 0, width: r.width, height: 52).fill()
    _ = symbol("applelogo", 26, at: NSPoint(x: 36, y: 26))
    var x: CGFloat = 92
    for m in ["Code", "File", "Edit", "Selection", "View"] { x += text(m, 25, m == "Code" ? .bold : .regular, at: NSPoint(x: x, y: 26), centerY: true).width + 36 }
    // Atha item, highlighted as if clicked
    let athaX: CGFloat = 1640
    NSColor.white.withAlphaComponent(0.22).setFill(); NSBezierPath(roundedRect: NSRect(x: athaX - 14, y: 7, width: 260, height: 38), xRadius: 10, yRadius: 10).fill()
    let w = symbol("tray.full.fill", 24, at: NSPoint(x: athaX, y: 26))
    _ = text("Focus .9 · 8", 25, .medium, at: NSPoint(x: athaX + w + 10, y: 26), centerY: true)
    var rx: CGFloat = 1940
    for s in ["wifi", "battery.75percent", "magnifyingglass", "switch.2"] { rx += symbol(s, 24, at: NSPoint(x: rx, y: 26)) + 30 }
    _ = text("Thu 4:58 PM", 25, .medium, at: NSPoint(x: rx, y: 26), centerY: true)
    _ = text("Notifications that wait", 76, .bold, at: NSPoint(x: 130, y: 150))
    _ = text("for the right moment.", 76, .bold, at: NSPoint(x: 130, y: 240))
    _ = text("Atha reads what you're doing, shows what matters now, and holds the rest for later.", 32, .regular,
             at: NSPoint(x: 134, y: 352), color: NSColor.white.withAlphaComponent(0.88))
    window(digest, title: "Atha Digest", at: NSPoint(x: 130, y: 450), width: 1300)
    popover(panel, at: NSPoint(x: athaX - 200, y: 66), width: 660)
}, "hero")

func framed(_ img: NSImage, _ title: String, _ name: String, width: CGFloat) {
    let scale = width / img.size.width, pad: CGFloat = 110
    let h = img.size.height * scale + 56 + pad * 2
    save(canvas(width + pad * 2, h) { r in background(r); window(img, title: title, at: NSPoint(x: pad, y: pad - 20), width: width) }, name)
}
framed(review, "Atha Review", "review", width: 1800)
framed(signals, "Atha Signals", "signals", width: 1500)
framed(stats, "Atha Stats", "stats", width: 1500)
framed(crop(digest, bottom: 300), "Atha Digest", "digest", width: 1300)
framed(thresholds, "Atha Settings — Thresholds", "thresholds", width: 1100)
save(canvas(980, panel.size.height + 220) { r in background(r); popover(panel, at: NSPoint(x: 130, y: 100), width: 720) }, "menu-panel")
print("ok")
