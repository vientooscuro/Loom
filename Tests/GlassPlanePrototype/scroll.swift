import AppKit
import QuartzCore

final class Element {}
final class ScrollLayer: CALayer {
    let content = CALayer()
    weak var underlayDocument: LoomMediaScrollContainer.Document?
}
final class LoomView: NSView { static let belowPlaneZ: CGFloat = -1000 }
final class LoomRaisedView: NSView {}
final class LoomScrollRaisedView: NSView {
    weak var owner: LoomView?
    var scroll: Element?
    let content = CALayer()
    func fit(_ bounds: CGRect) { frame = bounds }
}
