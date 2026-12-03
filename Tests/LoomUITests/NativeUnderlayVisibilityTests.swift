import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

private class VisibilityNative: LoomNativeControl {
    let view = NSView()
    func update(_ element: Element, theme: LoomTheme, animated: Bool) {}
}

private final class VisibilityUnderlay: VisibilityNative, LoomNativeUnderlayControl {
    var states: [Bool] = []
    func underlayAvailabilityChanged(_ available: Bool) { states.append(available) }
}

final class NativeUnderlayVisibilityTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.close()
        window = nil
        super.tearDown()
    }

    private func makeView(_ source: String, background: NSColor = .clear) throws -> (LoomView, VisibilityUnderlay) {
        let document = try Document(data: LoomCompiler.compile(source).encoded())
        let view = LoomView(document: document, frame: NSRect(x: 0, y: 0, width: 300, height: 400), rendersInitially: false)
        var theme = view.theme
        theme.colors["root-probe"] = background.cgColor
        theme.colors["opaque-probe"] = NSColor.black.cgColor
        view.theme = theme
        view.backgroundToken = "root-probe"
        view.mediaFollowsScroll = true
        view.hostedViewsFollowScroll = true
        let glass = VisibilityUnderlay()
        view.media = { element, _ in element.style.image == "glass" ? glass : VisibilityNative() }
        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        self.window = window
        view.updateNow()
        return (view, glass)
    }

    func testOpaqueRootDisablesGlassAndPreservesOrdinaryMedia() throws {
        let (view, glass) = try makeView(#"""
        ScrollView {
            VStack {
                Media("glass").frame(width: 80, height: 80).id("glass")
                Media("media").frame(width: 80, height: 80).id("media")
            }
        }.fillWidth().fillHeight()
        """#, background: .black)
        XCTAssertEqual(glass.states, [false])
        XCTAssertNil(glass.view.superview)
        let element = try XCTUnwrap(view.element(id: "media"))
        let media = try XCTUnwrap(view.nativeView(for: element))
        let container = try XCTUnwrap(view.mediaContainers.values.first)
        XCTAssertTrue(media.superview === container.document)
    }

    func testBackgroundTokenAndThemeReevaluateScrollUnderlay() throws {
        let (view, glass) = try makeView(#"""
        ScrollView { Media("glass").frame(width: 80, height: 80).id("glass") }.fillWidth().fillHeight()
        """#)
        XCTAssertEqual(glass.states, [true])
        view.backgroundToken = "opaque-probe"
        XCTAssertEqual(glass.states, [true, false])
        XCTAssertNil(glass.view.superview)
        view.backgroundToken = "root-probe"
        XCTAssertEqual(glass.states, [true, false, true])
        var theme = view.theme
        theme.colors["root-probe"] = NSColor.black.cgColor
        view.theme = theme
        view.updateNow()
        XCTAssertEqual(glass.states, [true, false, true, false])
        theme.colors["root-probe"] = NSColor.clear.cgColor
        view.theme = theme
        view.updateNow()
        XCTAssertEqual(glass.states, [true, false, true, false, true])
    }

    func testPaintedAncestorsAndScrollBackgroundDisableGlass() throws {
        let (view, glass) = try makeView(#"""
        state ancestor = false
        state scrollPainted = false
        ScrollView {
            VStack {
                Media("glass").frame(width: 80, height: 80).id("glass")
            }.background(ancestor ? "#000000" : "#00000000")
        }.background(scrollPainted ? "#000000" : "#00000000").fillWidth().fillHeight()
        """#)
        XCTAssertEqual(glass.states, [true])
        for name in ["ancestor", "scrollPainted"] {
            view.runtime.set(name, .bool(true))
            view.updateNow()
            XCTAssertEqual(glass.states.last, false, name)
            XCTAssertNil(glass.view.superview, name)
            view.runtime.set(name, .bool(false))
            view.updateNow()
            XCTAssertEqual(glass.states.last, true, name)
            XCTAssertNotNil(glass.view.superview, name)
        }
    }

    func testGradientAncestorDisablesGlass() throws {
        let (_, glass) = try makeView(#"""
        ScrollView {
            VStack {
                Media("glass").frame(width: 80, height: 80).id("glass")
            }.gradient(colors: ["#ff0000", "#0000ff"])
        }.fillWidth().fillHeight()
        """#)
        XCTAssertEqual(glass.states, [false])
        XCTAssertNil(glass.view.superview)
    }

    func testTransparentScrollListKeepsGlassAvailable() throws {
        let (view, glass) = try makeView(#"""
        state rows = [1]
        ScrollView {
            List(spacing: 0) {
                for row in rows key row {
                    Media("glass").frame(width: 80, height: 80).id("glass")
                }
            }
        }.fillWidth().fillHeight()
        """#)
        XCTAssertEqual(glass.states, [true])
        let container = try XCTUnwrap(view.mediaContainers.values.first)
        XCTAssertTrue(glass.view.superview === container.underlay?.document)
    }
}
