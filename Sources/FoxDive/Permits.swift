import AppKit
import ApplicationServices

/// Permissões do macOS que o app precisa.
enum Permits {
    static func accessibility(prompt: Bool) -> Bool {
        let opts = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func screenRecording() -> Bool { CGPreflightScreenCaptureAccess() }

    static func openScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        open("Privacy_ScreenCapture")
    }

    static func openAccessibility() { open("Privacy_Accessibility") }

    static func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
    }
}
