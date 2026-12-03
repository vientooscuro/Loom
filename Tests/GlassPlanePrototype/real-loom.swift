import AppKit
import CoreGraphics
import Foundation
import LoomCompiler
import LoomCore
import LoomUI

final class SyntheticBackdrop: NSView {
    override var isFlipped: Bool { true }
}
@available(macOS 26.0, *)
final class GlassControl: LoomNativeUnderlayControl {
    let view: NSView
    let glass: NSGlassEffectView
    var states: [Bool] = []
    var onAvailability: ((Bool) -> Void)?
    var followsAncestorMotion: Bool { true }
    var followsAncestorOpacity: Bool { true }
    init() {
        let glass = NSGlassEffectView(frame: .zero)
        glass.style = .clear
        glass.cornerRadius = 16
        self.glass = glass
        self.view = glass
    }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
    func underlayAvailabilityChanged(_ available: Bool) {
        states.append(available)
        onAvailability?(available)
    }
}
final class BlueControl: LoomNativeControl {
    let view = NSView()
    init() {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).cgColor
    }
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
}
func settle() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.8)); CATransaction.flush() }
func capture(_ window: NSWindow) throws -> NSBitmapImageRep {
    let path = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("loom-real-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: path) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-l", String(window.windowNumber), path.path]
    process.standardOutput = FileHandle.nullDevice
    let errors = Pipe()
    process.standardError = errors
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0, let data = try? Data(contentsOf: path), let bitmap = NSBitmapImageRep(data: data) else {
        let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "unknown"
        throw NSError(domain: "Capture", code: 1, userInfo: [NSLocalizedDescriptionKey: "capture failed: \(message)"])
    }
    return bitmap
}
func pixel(_ bitmap: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSColor? {
    let px = min(bitmap.pixelsWide - 1, max(0, Int(x / w * CGFloat(bitmap.pixelsWide))))
    let py = min(bitmap.pixelsHigh - 1, max(0, Int(y / h * CGFloat(bitmap.pixelsHigh))))
    return bitmap.colorAt(x: px, y: py)?.usingColorSpace(.sRGB)
}
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw NSError(domain: "RealLoom", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
func close(_ a: NSColor?, _ b: NSColor?) -> Bool {
    guard let a, let b else { return false }
    return abs(a.redComponent - b.redComponent) < 0.03 && abs(a.greenComponent - b.greenComponent) < 0.03 && abs(a.blueComponent - b.blueComponent) < 0.03
}
func run() throws {
    guard #available(macOS 26.0, *) else { print("SKIP: NSGlassEffectView requires macOS 26"); return }
    guard CGPreflightScreenCaptureAccess() else { print("SKIP: screen capture permission unavailable"); return }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let source = #"""
    state fallback = true
    ZStack(alignment: .topLeading) {
        Media("glass").frame(width: 160, height: 160).offset(x: 20, y: 20).id("glass")
        Rect().background("#00ff00").frame(width: 100, height: 100).offset(x: 60, y: 50).id("rich")
        if fallback { Rect().background("#666666").frame(width: 30, height: 100).offset(x: 20, y: 50).id("fallback") }
        Media("blue").frame(width: 60, height: 80).offset(x: 100, y: 60).id("blue")
        Rect().background("#ffff00").frame(width: 20, height: 60).offset(x: 140, y: 70).aboveNatives().id("text")
    }.frame(width: 240, height: 200)
    """#
    let document = try Document(data: LoomCompiler.compile(source).encoded())
    let glass = GlassControl()
    let loom = LoomView(document: document, frame: NSRect(x: 0, y: 0, width: 240, height: 200), rendersInitially: false)
    loom.backgroundToken = "clear"
    loom.media = { element, _ in
        if element.style.image == "glass" { return glass }
        return BlueControl()
    }
    glass.onAvailability = { [weak loom] available in
        DispatchQueue.main.async { [weak loom] in
            loom?.runtime.set("fallback", .bool(!available))
            loom?.updateNow()
        }
    }
    let root = SyntheticBackdrop(frame: NSRect(x: 0, y: 0, width: 240, height: 200))
    root.wantsLayer = true
    for i in 0..<30 {
        let stripe = CALayer()
        stripe.frame = CGRect(x: i * 8, y: 0, width: 8, height: 220)
        stripe.backgroundColor = (i.isMultiple(of: 2) ? NSColor.white : NSColor.black).cgColor
        root.layer?.addSublayer(stripe)
    }
    root.addSubview(loom)
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 240, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = root
    window.center()
    window.orderFrontRegardless()
    app.activate(ignoringOtherApps: true)
    defer { window.orderOut(nil); window.close() }
    loom.updateNow()
    settle()
    try require(glass.states.last == false, "unsupported root was not reported")
    loom.allowsRootNativeUnderlays = true
    settle()
    try require(glass.states.last == true, "transparent root underlay was not reported available")
    window.setContentSize(CGSize(width: 280, height: 220))
    loom.frame = root.bounds
    loom.updateNow()
    settle()
    try require(glass.view.superview?.frame.size == loom.bounds.size, "root underlay did not follow resize")
    loom.allowsRootNativeUnderlays = false
    settle()
    try require(glass.states.last == false && loom.runtime.value(of: "fallback") == .bool(true), "fallback not restored")
    loom.allowsRootNativeUnderlays = true
    window.setContentSize(CGSize(width: 240, height: 200))
    loom.frame = root.bounds
    loom.updateNow()
    settle()
    try require(glass.states.last == true && loom.runtime.value(of: "fallback") == .bool(false), "root underlay did not recover")
    print("PASS: real LoomView availability, fallback state, and resize geometry")
    print("Window \(window.windowNumber), visible=\(window.isVisible), sharing=\(window.sharingType.rawValue), frame=\(window.frame)")
    let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    if let info = windowList.first(where: { ($0[kCGWindowNumber as String] as? Int) == window.windowNumber }) {
        print("WindowServer target: alpha=\(info[kCGWindowAlpha as String] ?? "unknown"), layer=\(info[kCGWindowLayer as String] ?? "unknown"), bounds=\(info[kCGWindowBounds as String] ?? "unknown")")
    }
    let withGlass = try capture(window)
    glass.glass.isHidden = true
    settle()
    let withoutGlass = try capture(window)
    for x: CGFloat in [70, 110, 150] {
        try require(close(pixel(withGlass, x, 100, 240, 200), pixel(withoutGlass, x, 100, 240, 200)), "glass occludes content at x=\(x)")
    }
    guard let rich = pixel(withGlass, 70, 100, 240, 200), let media = pixel(withGlass, 110, 100, 240, 200),
          let text = pixel(withGlass, 150, 100, 240, 200) else { throw NSError(domain: "Capture", code: 4) }
    print("Plane samples: rich=\(rich), media=\(media), text=\(text)")
    try require(rich.greenComponent > rich.redComponent + 0.2 && rich.greenComponent > rich.blueComponent + 0.2, "rich plane not visible")
    try require(media.blueComponent > media.greenComponent + 0.2 && media.blueComponent > media.redComponent + 0.2, "media plane not above rich")
    try require(text.redComponent > text.blueComponent + 0.2 && text.greenComponent > text.blueComponent + 0.2, "text plane not above media")
    var diff: CGFloat = 0
    for x in stride(from: 24, through: 48, by: 2) {
        for y in stride(from: 55, through: 145, by: 5) {
            guard let a = pixel(withGlass, CGFloat(x), CGFloat(y), 240, 200), let b = pixel(withoutGlass, CGFloat(x), CGFloat(y), 240, 200) else { continue }
            diff += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
        }
    }
    try require(diff > 1, "glass does not visibly change compositor output")
    glass.glass.isHidden = false
    loom.allowsRootNativeUnderlays = false
    settle()
    try require(glass.states.last == false && loom.runtime.value(of: "fallback") == .bool(true), "fallback not restored")
    let fallback = try capture(window)
    guard let fallbackPixel = pixel(fallback, 35, 100, 240, 200) else { throw NSError(domain: "Capture", code: 2) }
    try require(abs(fallbackPixel.redComponent - fallbackPixel.greenComponent) < 0.1 && abs(fallbackPixel.greenComponent - fallbackPixel.blueComponent) < 0.1, "fallback not visible")
    loom.allowsRootNativeUnderlays = true
    window.setContentSize(CGSize(width: 280, height: 220))
    loom.frame = root.bounds
    loom.updateNow()
    settle()
    try require(glass.states.last == true, "underlay did not recover after resize")
    let resizedGlass = try capture(window)
    glass.glass.isHidden = true
    settle()
    let resizedNoGlass = try capture(window)
    var resizedDiff: CGFloat = 0
    for x in stride(from: 24, through: 48, by: 2) {
        for y in stride(from: 65, through: 145, by: 5) {
            guard let a = pixel(resizedGlass, CGFloat(x), CGFloat(y), 280, 220), let b = pixel(resizedNoGlass, CGFloat(x), CGFloat(y), 280, 220) else { continue }
            resizedDiff += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
        }
    }
    try require(resizedDiff > 1, "glass not visible after resize")
    print("PASS: real LoomView availability, z-order, glass, fallback, resize; differences \(diff), \(resizedDiff)")
}
do { try run() } catch { fputs("FAIL: \(error.localizedDescription)\n", stderr); exit(1) }
