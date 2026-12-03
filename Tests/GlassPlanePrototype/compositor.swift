import AppKit
import CoreGraphics
import Foundation
import QuartzCore

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1).cgColor
}

func settle(_ seconds: TimeInterval = 0.8) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    CATransaction.flush()
}

func capture(_ window: NSWindow, label: String) throws -> NSBitmapImageRep {
    let destination = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("loom-glass-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: destination) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-l", String(window.windowNumber), destination.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0, let data = try? Data(contentsOf: destination), let bitmap = NSBitmapImageRep(data: data) else {
        throw NSError(domain: "LoomGlassCapture", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "Window capture failed: \(label)"])
    }
    return bitmap
}

func pixel(_ image: NSBitmapImageRep, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSColor? {
    let px = min(image.pixelsWide - 1, max(0, Int(x / width * CGFloat(image.pixelsWide))))
    let py = min(image.pixelsHigh - 1, max(0, Int(y / height * CGFloat(image.pixelsHigh))))
    return image.colorAt(x: px, y: py)?.usingColorSpace(.sRGB)
}

func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw NSError(domain: "LoomGlassCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

func matches(_ value: NSColor?, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Bool {
    guard let value else { return false }
    return abs(value.redComponent - r) < 0.12 && abs(value.greenComponent - g) < 0.12 && abs(value.blueComponent - b) < 0.12
}

func close(_ lhs: NSColor?, _ rhs: NSColor?) -> Bool {
    guard let lhs, let rhs else { return false }
    return abs(lhs.redComponent - rhs.redComponent) < 0.03 && abs(lhs.greenComponent - rhs.greenComponent) < 0.03 && abs(lhs.blueComponent - rhs.blueComponent) < 0.03
}

func run() throws {
    guard #available(macOS 26.0, *) else { print("SKIP: NSGlassEffectView requires macOS 26"); return }
    guard CGPreflightScreenCaptureAccess() else { print("SKIP: screen recording permission is unavailable"); return }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 240, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = .black
    window.isOpaque = true
    let root = FlippedView(frame: NSRect(x: 0, y: 0, width: 240, height: 200))
    root.wantsLayer = true
    window.contentView = root
    let checker = FlippedView(frame: root.bounds)
    checker.wantsLayer = true
    checker.layer?.zPosition = -1000
    for i in 0..<30 {
        let stripe = CALayer()
        stripe.frame = CGRect(x: i * 8, y: 0, width: 8, height: 200)
        stripe.backgroundColor = i.isMultiple(of: 2) ? color(0.9, 0.9, 0.9) : color(0.12, 0.12, 0.12)
        checker.layer?.addSublayer(stripe)
    }
    root.addSubview(checker)
    let glassPlane = FlippedView(frame: root.bounds)
    glassPlane.wantsLayer = true
    glassPlane.layer?.zPosition = -999
    glassPlane.layer?.masksToBounds = true
    let glass = NSGlassEffectView(frame: CGRect(x: 20, y: 20, width: 160, height: 160))
    glass.style = .clear
    glass.cornerRadius = 16
    glassPlane.addSubview(glass)
    root.addSubview(glassPlane)
    let render = CALayer()
    render.frame = root.bounds
    root.layer!.addSublayer(render)
    let rich = CALayer()
    rich.frame = CGRect(x: 60, y: 50, width: 100, height: 100)
    rich.backgroundColor = color(0, 1, 0)
    render.addSublayer(rich)
    let fallback = CALayer()
    fallback.frame = CGRect(x: 20, y: 50, width: 30, height: 100)
    fallback.backgroundColor = color(0.4, 0.4, 0.4)
    fallback.isHidden = true
    render.addSublayer(fallback)
    let media = FlippedView(frame: root.bounds)
    media.wantsLayer = true
    let blue = CALayer()
    blue.frame = CGRect(x: 100, y: 60, width: 60, height: 80)
    blue.backgroundColor = color(0, 0, 1)
    media.layer?.addSublayer(blue)
    root.addSubview(media)
    let text = FlippedView(frame: root.bounds)
    text.wantsLayer = true
    let yellow = CALayer()
    yellow.frame = CGRect(x: 140, y: 70, width: 20, height: 60)
    yellow.backgroundColor = color(1, 1, 0)
    text.layer?.addSublayer(yellow)
    root.addSubview(text)
    window.orderFrontRegardless()
    app.activate(ignoringOtherApps: true)
    defer { window.orderOut(nil); window.close() }
    root.layoutSubtreeIfNeeded()
    settle()
    let withGlass = try capture(window, label: "glass")
    print("Captured \(withGlass.pixelsWide)x\(withGlass.pixelsHigh), samples: \(String(describing: pixel(withGlass, x: 70, y: 100, width: 240, height: 200))), \(String(describing: pixel(withGlass, x: 110, y: 100, width: 240, height: 200))), \(String(describing: pixel(withGlass, x: 150, y: 100, width: 240, height: 200)))")
    glass.isHidden = true
    settle()
    let withoutGlass = try capture(window, label: "without glass")
    print("Without glass samples: \(String(describing: pixel(withoutGlass, x: 70, y: 100, width: 240, height: 200))), \(String(describing: pixel(withoutGlass, x: 110, y: 100, width: 240, height: 200))), \(String(describing: pixel(withoutGlass, x: 150, y: 100, width: 240, height: 200)))")
    for x: CGFloat in [70, 110, 150] {
        try check(close(pixel(withGlass, x: x, y: 100, width: 240, height: 200), pixel(withoutGlass, x: x, y: 100, width: 240, height: 200)), "glass occludes content at x=\(x)")
    }
    let richSample = pixel(withGlass, x: 70, y: 100, width: 240, height: 200)!
    let mediaSample = pixel(withGlass, x: 110, y: 100, width: 240, height: 200)!
    let textSample = pixel(withGlass, x: 150, y: 100, width: 240, height: 200)!
    try check(richSample.greenComponent > richSample.redComponent + 0.2 && richSample.greenComponent > richSample.blueComponent + 0.2, "rich plane not visible")
    try check(mediaSample.blueComponent > mediaSample.greenComponent + 0.2 && mediaSample.blueComponent > mediaSample.redComponent + 0.2, "media plane not visible above rich")
    try check(textSample.redComponent > textSample.blueComponent + 0.2 && textSample.greenComponent > textSample.blueComponent + 0.2, "text plane not visible above media")
    var difference: CGFloat = 0
    var samples = 0
    for x in stride(from: 24, through: 48, by: 2) {
        for y in stride(from: 55, through: 145, by: 5) {
            guard let a = pixel(withGlass, x: CGFloat(x), y: CGFloat(y), width: 240, height: 200), let b = pixel(withoutGlass, x: CGFloat(x), y: CGFloat(y), width: 240, height: 200) else { continue }
            difference += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
            samples += 1
        }
    }
    try check(samples > 0 && difference / CGFloat(samples) > 0.02, "no measurable compositor glass effect")
    fallback.isHidden = false
    settle()
    let fallbackImage = try capture(window, label: "fallback")
    try check(matches(pixel(fallbackImage, x: 35, y: 100, width: 240, height: 200), 0.4, 0.4, 0.4), "fallback is not visible")
    window.setContentSize(CGSize(width: 280, height: 220))
    glassPlane.frame = root.bounds
    checker.frame = root.bounds
    render.frame = root.bounds
    media.frame = root.bounds
    text.frame = root.bounds
    root.layoutSubtreeIfNeeded()
    settle()
    let resized = try capture(window, label: "resized")
    try check(matches(pixel(resized, x: 35, y: 110, width: 280, height: 220), 0.4, 0.4, 0.4), "fallback disappeared after resize")
    fallback.isHidden = true
    glass.isHidden = false
    settle()
    let resizedGlass = try capture(window, label: "resized glass")
    let resizedRich = pixel(resizedGlass, x: 70, y: 110, width: 280, height: 220)
    try check(close(resizedRich, pixel(withGlass, x: 70, y: 100, width: 240, height: 200)), "rich plane moved below glass after resize")
    glass.isHidden = true
    settle()
    let resizedNoGlass = try capture(window, label: "resized without glass")
    var resizedDifference: CGFloat = 0
    var resizedSamples = 0
    for x in stride(from: 24, through: 48, by: 2) {
        for y in stride(from: 65, through: 145, by: 5) {
            guard let a = pixel(resizedGlass, x: CGFloat(x), y: CGFloat(y), width: 280, height: 220), let b = pixel(resizedNoGlass, x: CGFloat(x), y: CGFloat(y), width: 280, height: 220) else { continue }
            resizedDifference += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
            resizedSamples += 1
        }
    }
    try check(resizedSamples > 0 && resizedDifference / CGFloat(resizedSamples) > 0.02, "glass is not visible after resize")
    print("PASS: compositor z-order, glass effect, fallback, resize; glass difference \(difference / CGFloat(samples))")
}

do { try run() } catch { fputs("FAIL: \(error.localizedDescription)\n", stderr); exit(1) }
