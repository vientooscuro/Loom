import AppKit
import QuartzCore

let application = NSApplication.shared
let root = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
root.wantsLayer = true
let render = CALayer()
render.frame = root.bounds
render.backgroundColor = NSColor.clear.cgColor
root.layer!.addSublayer(render)

func plane(_ name: String, color: NSColor, z: CGFloat) -> NSView {
    let view = NSView(frame: root.bounds)
    view.identifier = NSUserInterfaceItemIdentifier(name)
    view.wantsLayer = true
    view.layer!.backgroundColor = color.cgColor
    view.layer!.zPosition = z
    root.addSubview(view)
    return view
}

let glass = plane("glass", color: .red, z: -1000)
let rich = CALayer()
rich.frame = CGRect(x: 20, y: 20, width: 60, height: 60)
rich.backgroundColor = NSColor.green.cgColor
render.addSublayer(rich)
let media = plane("media", color: .clear, z: 0)
let mediaContent = CALayer()
mediaContent.frame = CGRect(x: 30, y: 30, width: 40, height: 40)
mediaContent.backgroundColor = NSColor.blue.cgColor
media.layer!.addSublayer(mediaContent)
let text = plane("text", color: .clear, z: 0)
let textContent = CALayer()
textContent.frame = CGRect(x: 40, y: 40, width: 20, height: 20)
textContent.backgroundColor = NSColor.yellow.cgColor
text.layer!.addSublayer(textContent)

let window = NSWindow(contentRect: root.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = root
root.layoutSubtreeIfNeeded()
root.displayIfNeeded()
CATransaction.flush()
root.layer!.insertSublayer(glass.layer!, below: render)

let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 400, bitsPerPixel: 32)!
let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
root.layer!.render(in: context)
func pixel(_ x: Int, _ y: Int) -> NSColor { bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)! }
func check(_ color: NSColor, _ expected: NSColor) {
    let target = expected.usingColorSpace(.deviceRGB)!
    precondition(abs(color.redComponent - target.redComponent) < 0.01 && abs(color.greenComponent - target.greenComponent) < 0.01 && abs(color.blueComponent - target.blueComponent) < 0.01)
}
check(pixel(10, 10), .red)
check(pixel(25, 25), .green)
check(pixel(35, 35), .blue)
check(pixel(45, 45), .yellow)
precondition(glass.superview === root && media.superview === root && text.superview === root)
print("Four planes composite in glass, rich, media, text order")
