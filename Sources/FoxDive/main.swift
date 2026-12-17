import AppKit

// Um cano fechado (Claude Code que saiu, cliente que desistiu) vira erro de escrita, nunca queda do app.
signal(SIGPIPE, SIG_IGN)

if CommandLine.arguments.contains("--mcp") {
    MCPMode.run()
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
