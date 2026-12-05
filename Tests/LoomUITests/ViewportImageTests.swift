import AppKit
import CoreText
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ViewportImageTests: XCTestCase {
    func testViewportImagesFollowProgrammaticScrollInsideRealizedRows() throws {
        try checkProgrammaticScroll(coalesced: true)
    }

    func testViewportImagesFollowCoveredListMove() throws {
        try checkProgrammaticScroll(coalesced: false)
    }

    private func checkProgrammaticScroll(coalesced: Bool) throws {
        let source = """
        state rows = []
        ScrollView {
            List(spacing: 0) {
                for row in rows key row {
                    ZStack(alignment: .topLeading) {
                        Image("grad").contentMode("viewport 0 -30 200 460").frame(width: 100, height: 44)
                            .mask(image: "grad", slice: "slice 0 0 0 0", assetScale: 1, flipOwner: true)
                    }.frame(height: 44).fillWidth().id("row\\(row)")
                }
            }
        }.frame(width: 200, height: 400)
        """
        var theme = LoomTheme.light
        let image = try gradient()
        theme.images = { _ in image }
        let rows: [Value] = (0..<100).map { .int($0) }
        let view = LoomView(document: try LoomCompiler.compile(source), theme: theme,
                            frame: NSRect(x: 0, y: 0, width: 200, height: 400), trust: .app)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.hostedViewsFollowScroll = true
        view.updatesNativeContentOnScroll = false
        view.coalescesListScrollUpdates = coalesced
        view.renderer.flattenRows = false
        view.runtime.set("rows", .list(rows))
        view.updateNow()
        XCTAssertFalse(view.renderer.viewportImages.isEmpty, "viewport image registered on opening")
        let scroll = try XCTUnwrap(view.firstScroll())
        view.scroll(scroll, toOffset: 50, animated: false)
        let renders = view.renderer.renders
        if coalesced {
            view.scroll(scroll, toOffset: 51, animated: false)
            XCTAssertEqual(view.renderer.renders, renders)
        } else {
            scroll.scrollOffset.y += 1
            scroll.touched = false
            view.renderer.createMargin = 0
            let moved = view.renderer.moveCoveredList(scroll, padding: 0, margin: 0, keep: 0, refill: 0, layerOnly: false)
            XCTAssertNotNil(moved)
        }
        let layer = try XCTUnwrap(view.renderer.viewportImages.values.compactMap(\.layer).first {
            guard let parent = Renderer.viewport(of: $0) else { return false }
            return parent.bounds.intersects(parent.convert($0.bounds, from: $0))
        })
        let parent = try XCTUnwrap(Renderer.viewport(of: layer))
        XCTAssertTrue(layer.isGeometryFlipped)
        let expected = Renderer.viewportContentsRect(layerRect: parent.convert(layer.bounds, from: layer),
                                                      attached: CGRect(x: 0, y: -30, width: 200, height: 460),
                                                      contentsFlipped: layer.contentsAreFlipped())
        XCTAssertEqual(layer.contentsRect, expected)
    }
    private final class ClosureLink: NSObject {
        let action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }
    }

    private func gradient() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for row in 0 ..< 32 {
            context.setFillColor(CGColor(srgbRed: CGFloat(row) / 31, green: 0.2, blue: 1 - CGFloat(row) / 31, alpha: 1))
            context.fill(CGRect(x: 0, y: row, width: 1, height: 1))
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func view(mode: String, attached: Bool = true, masked: Bool = false) throws -> (LoomView, CGImage) {
        let image = try gradient()
        var theme = LoomTheme.light
        theme.images = { name in name == "grad" ? image : nil }
        let mask = masked ? #".mask(image: "grad", slice: "slice 0 0 0 0", assetScale: 1, flipOwner: true)"# : ""
        let source = """
        state attached = true
        state imageOffset = 0
        ScrollView {
            VStack(spacing: 0) {
                Rect().frame(width: 200, height: 300)
                if attached {
                    Image("grad").contentMode("\(mode)").frame(width: 100, height: 40).offset(y: imageOffset).id("v")\(mask)
                }
                Rect().frame(width: 200, height: 900)
            }
        }.frame(width: 200, height: 400)
        """
        let view = LoomView(document: try LoomCompiler.compile(source), theme: theme, initialState: ["attached": .bool(attached)],
                            frame: NSRect(x: 0, y: 0, width: 200, height: 400), trust: .app, rendersInitially: false)
        view.updateNow()
        return (view, image)
    }

    private func layers(_ view: LoomView) throws -> (image: ImageLayer, scroll: ScrollLayer) {
        let element = try XCTUnwrap(view.element(id: "v"))
        let image = try XCTUnwrap(element.renderObject as? ImageLayer)
        let scroll = try XCTUnwrap(Renderer.viewport(of: image))
        return (image, scroll)
    }

    func testViewportModeParsesFourFiniteNumbersAndRejectsEverythingElse() {
        XCTAssertEqual(Renderer.viewportRect("viewport 0 -30 600 860"), CGRect(x: 0, y: -30, width: 600, height: 860))
        XCTAssertEqual(Renderer.viewportRect("viewport 0.5,-30.25, 600.0, 860"), CGRect(x: 0.5, y: -30.25, width: 600, height: 860))
        XCTAssertNil(Renderer.viewportRect("viewport 0 -30 600"))
        XCTAssertNil(Renderer.viewportRect("viewport 0 -30 0 860"))
        XCTAssertNil(Renderer.viewportRect("viewport 0 -30 600 -1"))
        XCTAssertNil(Renderer.viewportRect("viewport a b c d"))
        XCTAssertNil(Renderer.viewportRect("stretch"))
        XCTAssertEqual(ImageLayer.gravity("viewport 0 -30 600 860"), .resize)
    }

    func testContentsRectFollowsTheContentOrientation() {
        let attached = CGRect(x: 0, y: -30, width: 400, height: 1000)
        let layer = CGRect(x: 40, y: 220, width: 100, height: 50)
        let top = Renderer.viewportContentsRect(layerRect: layer, attached: attached, contentsFlipped: true)
        XCTAssertEqual(top.minX, 0.1, accuracy: 1e-9)
        XCTAssertEqual(top.width, 0.25, accuracy: 1e-9)
        XCTAssertEqual(top.minY, 0.25, accuracy: 1e-9)
        XCTAssertEqual(top.height, 0.05, accuracy: 1e-9)
        let bottom = Renderer.viewportContentsRect(layerRect: layer, attached: attached, contentsFlipped: false)
        XCTAssertEqual(bottom.minY, 1 - 0.25 - 0.05, accuracy: 1e-9)
        XCTAssertEqual(bottom.height, top.height, accuracy: 1e-9)
    }

    func testAnAttachedImageKeepsItsGradientSliceFixedToTheViewportWhileScrolling() throws {
        let attached = CGRect(x: 0, y: -30, width: 200, height: 460)
        let (view, _) = try view(mode: "viewport 0 -30 200 460")
        XCTAssertEqual(view.renderer.viewportImages.count, 1)
        var (image, scroll) = try layers(view)
        XCTAssertEqual(image.contentsGravity, .resize)

        func expected() -> CGRect {
            Renderer.viewportContentsRect(layerRect: scroll.convert(image.bounds, from: image), attached: attached,
                                          contentsFlipped: image.contentsAreFlipped())
        }

        let opening = scroll.convert(image.bounds, from: image)
        XCTAssertEqual(opening.minY, 300, accuracy: 0.01)
        XCTAssertEqual(image.contentsRect, expected())
        let scrollElement = try XCTUnwrap(view.firstScroll())
        view.scroll(scrollElement, by: 120)
        view.updateNow()
        (image, scroll) = try layers(view)
        let moved = scroll.convert(image.bounds, from: image)
        XCTAssertEqual(moved.minY, opening.minY - 120, accuracy: 0.5)
        XCTAssertEqual(image.contentsRect, expected())
        XCTAssertEqual(image.contentsRect.height, 40 / attached.height, accuracy: 1e-6)
        let visualTop = image.contentsAreFlipped() ? image.contentsRect.minY : 1 - image.contentsRect.maxY
        XCTAssertEqual(visualTop, (moved.minY - attached.minY) / attached.height, accuracy: 1e-6)
    }

    func testOrdinaryImagesAreNotTrackedAndARemovedImageLeavesTheRegistry() throws {
        let (plain, _) = try view(mode: "stretch")
        XCTAssertTrue(plain.renderer.viewportImages.isEmpty)
        XCTAssertEqual(try layers(plain).image.contentsRect, CGRect(x: 0, y: 0, width: 1, height: 1))

        let (attachedView, _) = try view(mode: "viewport 0 -30 200 460")
        let image = try layers(attachedView).image
        XCTAssertEqual(attachedView.renderer.viewportImages.count, 1)
        attachedView.runtime.set("attached", .bool(false))
        attachedView.updateNow()
        XCTAssertTrue(attachedView.renderer.viewportImages.isEmpty)
        XCTAssertEqual(image.contentsRect, CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertFalse((image.animationKeys() ?? []).contains { $0.hasPrefix(Renderer.viewportPrefix) })
    }

    func testViewportImageResamplesWhenOnlyItsOffsetChanges() throws {
        let attached = CGRect(x: 0, y: -30, width: 200, height: 460)
        let (view, _) = try view(mode: "viewport 0 -30 200 460")
        let (image, scroll) = try layers(view)
        let opening = scroll.convert(image.bounds, from: image)
        let renders = view.renderer.renders

        view.runtime.set("imageOffset", .int(-8))
        view.updateNow()

        let moved = scroll.convert(image.bounds, from: image)
        XCTAssertEqual(view.renderer.renders, renders)
        XCTAssertEqual(moved.minY, opening.minY - 8)
        XCTAssertEqual(image.contentsRect, Renderer.viewportContentsRect(layerRect: moved, attached: attached,
                                                                       contentsFlipped: image.contentsAreFlipped()))
    }

    func testRevealedViewportImageResamplesAfterItsBackingOrientationChanges() throws {
        let attached = CGRect(x: 0, y: -30, width: 200, height: 460)
        let (view, _) = try view(mode: "viewport 0 -30 200 460", masked: true)
        let host = NSView(frame: view.frame)
        host.wantsLayer = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.addSubview(view)
        window.orderFront(nil)
        window.displayIfNeeded()
        CATransaction.flush()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

        let (image, scroll) = try layers(view)
        let hostLayer = try XCTUnwrap(host.layer)
        let initialOrientation = image.contentsAreFlipped()
        let initialPosition = scroll.convert(image.bounds, from: image)
        let renders = view.renderer.renders

        view.isHidden = true
        hostLayer.isGeometryFlipped.toggle()
        view.isHidden = false
        CATransaction.flush()

        XCTAssertNotEqual(image.contentsAreFlipped(), initialOrientation)
        XCTAssertEqual(scroll.convert(image.bounds, from: image), initialPosition)
        XCTAssertEqual(view.renderer.renders, renders)
        let expected = Renderer.viewportContentsRect(layerRect: initialPosition, attached: attached,
                                                     contentsFlipped: image.contentsAreFlipped())
        XCTAssertEqual(image.contentsRect, expected)
    }

    func testFirstMountResamplesWhenTheParentBackingFlips() throws {
        try checkFirstMount(imageLoadedBeforeMount: true)
    }

    func testFirstMountResamplesAnImageLoadedWhileMounting() throws {
        try checkFirstMount(imageLoadedBeforeMount: false)
    }

    private func checkFirstMount(imageLoadedBeforeMount: Bool) throws {
        let attached = CGRect(x: 0, y: -30, width: 200, height: 460)
        let (view, _) = try view(mode: "viewport 0 -30 200 460", attached: imageLoadedBeforeMount, masked: true)
        let host = FlippedHost(frame: view.frame)
        host.wantsLayer = true
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = NSView(frame: view.frame)
        content.wantsLayer = true
        window.contentView = content
        content.addSubview(host)
        window.orderFront(nil)
        window.displayIfNeeded()
        CATransaction.flush()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

        host.addSubview(view)
        if !imageLoadedBeforeMount {
            view.runtime.set("attached", .bool(true))
            view.updateNow()
        }
        let (image, scroll) = try layers(view)
        let initialOrientation = image.contentsAreFlipped()
        let hostLayer = try XCTUnwrap(host.layer)
        hostLayer.isGeometryFlipped.toggle()
        CATransaction.flush()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

        XCTAssertNotEqual(image.contentsAreFlipped(), initialOrientation)
        let expected = Renderer.viewportContentsRect(layerRect: scroll.convert(image.bounds, from: image),
                                                     attached: attached, contentsFlipped: image.contentsAreFlipped())
        XCTAssertEqual(image.contentsRect, expected)
    }

    private final class FlippedHost: NSView {
        override var isFlipped: Bool { true }
    }

    func testContentResidualsAreCounteredOnTheAttachedImage() throws {
        let (view, _) = try view(mode: "viewport 0 -30 200 460")
        var (image, scroll) = try layers(view)
        scroll.addResidual(y: 24, curve: Renderer.compensationCurve, offset: 0)
        view.renderer.placeViewportImages()
        let keys = (image.animationKeys() ?? []).filter { $0.hasPrefix(Renderer.viewportPrefix) }
        XCTAssertEqual(keys.count, 1)
        let counter = try XCTUnwrap(image.animation(forKey: keys[0]) as? CABasicAnimation)
        XCTAssertEqual(counter.keyPath, "contentsRect")
        XCTAssertTrue(counter.isAdditive)
        let from = try XCTUnwrap((counter.fromValue as? NSValue)?.rectValue)
        XCTAssertEqual(abs(from.minY), 24 / 460, accuracy: 1e-6)
        XCTAssertEqual(from.minY > 0, image.contentsAreFlipped())
        scroll.dropResiduals()
        view.renderer.placeViewportImages()
        (image, scroll) = try layers(view)
        XCTAssertFalse((image.animationKeys() ?? []).contains { $0.hasPrefix(Renderer.viewportPrefix) })
    }

    func testVouchedKeysAdmitHostValuesThatPlainHostTextRejects() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let string = NSAttributedString(string: "Vouched link", attributes: [.font: font, .link: ClosureLink(action: {})])
        let line = CTLineCreateWithAttributedString(string)
        let size = CGSize(width: 120, height: 17)
        XCTAssertNil(LoomHostTextLayout(lines: [line], origins: [CGPoint(x: 0, y: 13)], size: size, lineHeight: 17,
                                        string: string, paletteIdentity: 1, supported: true))
        XCTAssertNil(LoomHostTextLayout(lines: [line], origins: [CGPoint(x: 0, y: 13)], size: size, lineHeight: 17,
                                        string: string, paletteIdentity: 1, supported: true, vouchedKeys: ["Attribute__Other"]))
        let vouched = try XCTUnwrap(LoomHostTextLayout(lines: [line], origins: [CGPoint(x: 0, y: 13)], size: size, lineHeight: 17,
                                                       string: string, paletteIdentity: 1, supported: true,
                                                       links: [(NSRange(location: 0, length: 7), "chat#0")],
                                                       vouchedKeys: [NSAttributedString.Key.link.rawValue]))
        XCTAssertEqual(vouched.links.map(\.target), ["chat#0"])
        XCTAssertEqual(vouched.string as String, "Vouched link")
    }
}
