import Testing
@testable import MaosCore

@Test func freshNeedsToBeAfterTheLastAction() {
    #expect(FrameFreshness.isFresh(capturedAt: 10.05, lastActionEnd: 10.0, now: 10.1, size: (1280, 800), expected: (1280, 800)))
    #expect(!FrameFreshness.isFresh(capturedAt: 9.99, lastActionEnd: 10.0, now: 10.1, size: (1280, 800), expected: (1280, 800)))
}

@Test func freshExpiresAfter150ms() {
    #expect(!FrameFreshness.isFresh(capturedAt: 10.0, lastActionEnd: 0, now: 10.16, size: (1280, 800), expected: (1280, 800)))
    #expect(FrameFreshness.isFresh(capturedAt: 10.0, lastActionEnd: 0, now: 10.14, size: (1280, 800), expected: (1280, 800)))
}

@Test func freshRejectsSizeMismatch() {
    #expect(!FrameFreshness.isFresh(capturedAt: 10.0, lastActionEnd: 0, now: 10.01, size: (1280, 800), expected: (1280, 720)))
}
