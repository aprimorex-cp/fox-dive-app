import CoreGraphics
import Testing
@testable import MaosCore

@Test func mapsRetina() throws {
    let m = ScreenMapping(imageWidth: 1280, imageHeight: 800, screenWidth: 1512, screenHeight: 945)
    #expect(try m.toScreen(x: 640, y: 400) == CGPoint(x: 756, y: 472.5))
    #expect(throws: (any Error).self) { try m.toScreen(x: 1281, y: 0) }
    #expect(throws: (any Error).self) { try m.toScreen(x: -1, y: 10) }
}

@Test func imageSizeKeepsAspect() {
    #expect(ScreenMapping.imageSize(screenPixels: (3024, 1890)) == (1280, 800))
    #expect(ScreenMapping.imageSize(screenPixels: (1000, 500)) == (1000, 500))
    #expect(ScreenMapping.imageSize(screenPixels: (1890, 3024)) == (800, 1280))
}
