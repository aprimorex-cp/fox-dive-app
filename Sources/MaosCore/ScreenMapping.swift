import CoreGraphics

public struct ScreenMapping: Sendable {
    public var imageWidth: Int
    public var imageHeight: Int
    public var screenWidth: Double
    public var screenHeight: Double

    public init(imageWidth: Int, imageHeight: Int, screenWidth: Double, screenHeight: Double) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
    }

    public func toScreen(x: Double, y: Double) throws -> CGPoint {
        guard x >= 0, y >= 0, x <= Double(imageWidth), y <= Double(imageHeight) else {
            throw KeyComboError(description: "Coordenada fora da foto da tela (\(imageWidth)×\(imageHeight))")
        }
        return CGPoint(x: x * screenWidth / Double(imageWidth), y: y * screenHeight / Double(imageHeight))
    }

    public static func imageSize(screenPixels: (Int, Int), maxSide: Int = 1280) -> (Int, Int) {
        let (w, h) = screenPixels
        let longest = max(w, h)
        guard longest > maxSide else { return (w, h) }
        let s = Double(maxSide) / Double(longest)
        return (Int((Double(w) * s).rounded()), Int((Double(h) * s).rounded()))
    }
}
