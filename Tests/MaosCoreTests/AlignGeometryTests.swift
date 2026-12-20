import CoreGraphics
import Foundation
import Testing
@testable import MaosCore

@Test func anchorsNeedOneToFour() throws {
    #expect(throws: RefError("Sem âncora: solte a primeira peça com drag.")) { try AlignInput.anchors(nil) }
    #expect(throws: RefError("Sem âncora: solte a primeira peça com drag.")) { try AlignInput.anchors([[String: Any]]()) }
    let five = (0..<5).map { ["x": $0, "y": 1] as [String: Any] }
    #expect(throws: RefError("No máximo 4 âncoras.")) { try AlignInput.anchors(five) }
    #expect(throws: RefError("Cada âncora precisa de x e y.")) { try AlignInput.anchors([["x": 1]]) }
    let two = try AlignInput.anchors([["x": 10, "y": 20.5], ["x": NSNumber(value: 3), "y": 4]])
    #expect(two.count == 2 && two[0].x == 10 && two[0].y == 20.5 && two[1].x == 3)
}

@Test func boxIsCenteredAndClippedToTheScreen() {
    #expect(AlignGeometry.box(centerX: 100, centerY: 100, side: 90, width: 1280, height: 800)
            == CGRect(x: 55, y: 55, width: 90, height: 90))
    #expect(AlignGeometry.box(centerX: 20, centerY: 790, side: 70, width: 1280, height: 800)
            == CGRect(x: 0, y: 755, width: 55, height: 45))
    #expect(AlignGeometry.box(centerX: -100, centerY: 10, side: 70, width: 1280, height: 800) == nil)
}

@Test func searchWindowGrowsByTheMarginAndStaysOnScreen() {
    let box = CGRect(x: 100, y: 100, width: 70, height: 70)
    #expect(AlignGeometry.window(around: box, margin: 60, width: 1280, height: 800)
            == CGRect(x: 40, y: 40, width: 190, height: 190))
    #expect(AlignGeometry.window(around: box, margin: 150, width: 300, height: 300)
            == CGRect(x: 0, y: 0, width: 300, height: 300))
}

@Test func decimalUsesComma() {
    #expect(AlignGeometry.decimal(0.8449) == "0,84")
    #expect(AlignGeometry.decimal(0.32) == "0,32")
}

@Test func anchorRemeasureReportsMovedOrLost() {
    #expect(AlignGeometry.anchorsMoved([0, 1.5]) == 1.5)
    #expect(AlignGeometry.anchorsMoved([0.5, 4.2]) == 4.2)
    #expect(AlignGeometry.anchorsMoved([0.5, nil]) == nil)
}
