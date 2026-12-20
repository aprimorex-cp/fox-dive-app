import Foundation
import Testing
@testable import MaosCore

@Test func motorRunsOnlyWhileFoxIsAwake() {
    #expect(MotorSwitch.shouldRun(awake: true, sleeping: false, stopped: false, idleSeconds: 5))
    #expect(!MotorSwitch.shouldRun(awake: false, sleeping: false, stopped: false, idleSeconds: 5))
    #expect(!MotorSwitch.shouldRun(awake: true, sleeping: true, stopped: false, idleSeconds: 5))
    #expect(!MotorSwitch.shouldRun(awake: true, sleeping: false, stopped: true, idleSeconds: 5))
}

@Test func motorStopsAfterTwoIdleMinutes() {
    #expect(MotorSwitch.shouldRun(awake: true, sleeping: false, stopped: false, idleSeconds: 119))
    #expect(!MotorSwitch.shouldRun(awake: true, sleeping: false, stopped: false, idleSeconds: 120))
}

@Test func forbiddenAppDropsFrames() {
    let no: Set<String> = ["com.apple.Terminal"]
    #expect(!MotorSwitch.keepsFrames(frontmostBundleId: "com.apple.Terminal", forbidden: no))
    #expect(MotorSwitch.keepsFrames(frontmostBundleId: "com.google.Chrome", forbidden: no))
    #expect(MotorSwitch.keepsFrames(frontmostBundleId: nil, forbidden: no))
}

@Test func meterCountsFramesOfTheLastSecond() {
    let t = (0..<30).map { Double($0) * 0.1 }           // até 2,9 s
    #expect(MotorMeter.framesPerSecond(timestamps: t, now: 2.9) == 10)
    #expect(MotorMeter.framesPerSecond(timestamps: [], now: 5) == 0)
}

@Test func meterMenuLines() {
    let r = MotorReading(bytes: 84 * 1024 * 1024, framesPerSecond: 12.4, cpuPercent: 3.2)
    #expect(MotorMeter.menuLines(r) == ["Motor de visão: ligado", "  Memória: 84 MB · 12 quadros/s · Processador: 3%"])
    #expect(MotorMeter.menuLines(nil) == ["Motor de visão: parado (Fox inativo)"])
}

@Test func meterLogLine() {
    let r = MotorReading(bytes: 84 * 1024 * 1024, framesPerSecond: 12.4, cpuPercent: 3.2)
    #expect(MotorMeter.logLine(r, at: Date(timeIntervalSince1970: 0)).hasSuffix("\t84 MB\t12 q/s\t3%\n"))
}
