import Foundation
import Testing
@testable import MaosCore

final class Box: @unchecked Sendable {
    let lock = NSLock()
    var events: [BrainEvent] = []
    var spawns: [String?] = []
    func add(_ e: BrainEvent) { lock.withLock { events.append(e) } }
    func spawned(_ r: String?) { lock.withLock { spawns.append(r) } }
    var snapshot: [BrainEvent] { lock.withLock { events } }
    var spawnList: [String?] { lock.withLock { spawns } }
}

func fakeCLI(_ body: String) throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let path = dir.appendingPathComponent("claude").path
    let script = """
    #!/usr/bin/env python3
    import sys, json, time
    def out(o):
        sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    out({"type":"system","subtype":"init","session_id":"s1","mcp_servers":[{"name":"maos","status":"connected"}]})
    \(body)
    """
    try script.write(toFile: path, atomically: true, encoding: .utf8)
    chmod(path, 0o755)
    return path
}

let echoBody = """
for line in sys.stdin:
    m = json.loads(line)
    if m.get("type") == "user":
        out({"type":"result","subtype":"success","is_error":False,"result":"eco: " + m["message"]["content"]})
"""

func waitUntil(_ seconds: Double = 5, _ cond: () -> Bool) async {
    let end = Date().addingTimeInterval(seconds)
    while !cond() && Date() < end { try? await Task.sleep(nanoseconds: 20_000_000) }
}

func makeBrain(_ exe: String, _ box: Box, idle: Double = 600, watchdog: Double = 120, grace: Double = 2) -> Brain {
    Brain(executable: exe, argumentsFor: { r in box.spawned(r); return [] },
          idleSeconds: idle, watchdogSeconds: watchdog, stopGraceSeconds: grace, onEvent: box.add)
}

@Test func sendsMessageAndParsesReply() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI(echoBody), box)
    defer { brain.shutdown() }
    brain.send("oi")
    await waitUntil { box.snapshot.contains(.finished(text: "eco: oi", isError: false)) }
    #expect(box.snapshot.first { $0 != .turnStarted } == .started(sessionId: "s1", handsConnected: true))
    #expect(box.snapshot.contains(.finished(text: "eco: oi", isError: false)))
    #expect(!brain.busy)
}

@Test func reassemblesSplitLines() async throws {
    let box = Box()
    let body = """
    sys.stdin.readline()
    s = json.dumps({"type":"result","subtype":"success","is_error":False,"result":"junto"})
    sys.stdout.write(s[:20]); sys.stdout.flush(); time.sleep(0.1)
    sys.stdout.write(s[20:] + "\\nlixo\\n"); sys.stdout.flush(); time.sleep(5)
    """
    let brain = makeBrain(try fakeCLI(body), box)
    defer { brain.shutdown() }
    brain.send("x")
    await waitUntil { box.snapshot.contains(.finished(text: "junto", isError: false)) }
    #expect(box.snapshot.filter { if case .finished = $0 { true } else { false } } == [.finished(text: "junto", isError: false)])
}

@Test func watchdogFires() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI("sys.stdin.readline()\ntime.sleep(30)"), box, watchdog: 0.5)
    defer { brain.shutdown() }
    brain.send("x")
    await waitUntil(5) { box.snapshot.contains { if case .finished(let t, true) = $0 { t.contains("não respondeu") } else { false } } }
    #expect(box.snapshot.contains { if case .finished(let t, true) = $0 { t.contains("não respondeu") } else { false } })
    #expect(!brain.busy)
}

@Test func stopKillsAfterGraceAndResumes() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI("time.sleep(30)"), box, grace: 0.3)
    defer { brain.shutdown() }
    brain.send("x")
    await waitUntil { box.snapshot.contains(.started(sessionId: "s1", handsConnected: true)) }
    brain.stop()
    // O "Parado." vem logo depois de recomeçar o processo: espera os dois.
    await waitUntil { box.spawnList.count >= 2 && box.snapshot.contains(.finished(text: "Parado.", isError: false)) }
    #expect(box.spawnList == [nil, "s1"])
    #expect(box.snapshot.contains(.finished(text: "Parado.", isError: false)))
    #expect(!brain.busy)
}

@Test func idleResetStartsFreshWithoutResume() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI(echoBody), box, idle: 0.3)
    defer { brain.shutdown() }
    brain.send("oi")
    await waitUntil { box.snapshot.contains(.finished(text: "eco: oi", isError: false)) }
    await waitUntil(3) { box.spawnList.count >= 2 }
    #expect(box.spawnList == [nil, nil])
}

@Test func missingExecutableReportsError() async {
    let box = Box()
    let brain = makeBrain("/nao/existe/claude", box)
    brain.send("oi")
    await waitUntil { !box.snapshot.isEmpty }
    #expect(box.snapshot == [.finished(text: "Claude Code não encontrado em /nao/existe/claude.", isError: true)])
}

// O app só libera as mãos quando o pedido novo de fato começa (não durante o fim do interrompido).
@Test func sendEmitsTurnStarted() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI("sys.stdin.readline()\ntime.sleep(30)"), box)
    defer { brain.shutdown() }
    brain.send("x")
    await waitUntil { box.snapshot.contains(.turnStarted) }
    #expect(box.snapshot.contains(.turnStarted))
}
