import AppKit
import XCTest
@testable import LoomUI

final class RevealUnderlayCancellationTests: XCTestCase {
    func testCancelRemovesRevealFromBothNativePlanes() throws {
        let scroll = ScrollLayer()
        let media = LoomMediaScrollContainer.Document()
        let underlay = LoomMediaScrollContainer.Document()
        media.wantsLayer = true
        underlay.wantsLayer = true
        scroll.mirrorDocument = media
        scroll.underlayDocument = underlay
        scroll.revealFrom = .zero

        let reveal = CABasicAnimation(keyPath: "position")
        reveal.duration = 30
        scroll.addContentAnimation(reveal, forKey: "reveal.test")
        let other = CABasicAnimation(keyPath: "opacity")
        other.duration = 30
        scroll.addContentAnimation(other, forKey: "other")
        XCTAssertNotNil(underlay.layer?.animation(forKey: "reveal.test"))
        XCTAssertNotNil(media.layer?.animation(forKey: "reveal.test"))

        scroll.cancelReveal()

        XCTAssertNil(scroll.content.animation(forKey: "reveal.test"))
        XCTAssertNil(media.layer?.animation(forKey: "reveal.test"))
        XCTAssertNil(underlay.layer?.animation(forKey: "reveal.test"))
        XCTAssertNotNil(underlay.layer?.animation(forKey: "other"))
    }
}
