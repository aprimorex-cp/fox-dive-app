import CoreGraphics
import Testing
@testable import MaosCore

private let shot = ScreenMapping(imageWidth: 1280, imageHeight: 800, screenWidth: 1440, screenHeight: 900)

// Quebra-cabeça: vários arrastes num passo só, cada um em pixels da última foto.
@Test func dragListReadsEveryMoveInOrder() throws {
    let moves = try DragList.parse([["x1": 10, "y1": 20, "x2": 30, "y2": 40], ["x1": 50.5, "y1": 60, "x2": 70, "y2": 80]])
    #expect(moves.count == 2)
    #expect(moves[1].x1 == 50.5 && moves[0].y2 == 40)
}

@Test func dragListRefusesEmptyTooLongOrBrokenLists() {
    #expect(throws: (any Error).self) { try DragList.parse([]) }
    #expect(throws: (any Error).self) { try DragList.parse(Array(repeating: ["x1": 1, "y1": 1, "x2": 2, "y2": 2], count: 13)) }
    #expect(throws: (any Error).self) { try DragList.parse([["x1": 1, "y1": 1, "x2": 2]]) }
    #expect(throws: (any Error).self) { try DragList.parse("não é lista") }
}

// Lupa: um retângulo da última foto vira um retângulo da tela, em pontos.
@Test func zoomRegionMapsPhotoPixelsToScreenPoints() throws {
    let r = try ZoomRegion.screenRect(x: 640, y: 400, width: 320, height: 200, mapping: shot)
    #expect(r == CGRect(x: 720, y: 450, width: 360, height: 225))
}

@Test func zoomRegionIsClampedToThePhotoAndNeverTiny() throws {
    let r = try ZoomRegion.screenRect(x: 1200, y: 760, width: 400, height: 400, mapping: shot)
    #expect(r.maxX == 1440 && r.maxY == 900)
    #expect(throws: (any Error).self) { try ZoomRegion.screenRect(x: 10, y: 10, width: 5, height: 5, mapping: shot) }
}
