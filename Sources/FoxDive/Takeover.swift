import AppKit

/// Detecta Esc e movimento real do mouse enquanto o Claude age, e chama onStop.
final class Takeover {
    let onStop: () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var armed = false
    private var moved: CGFloat = 0
    private var last: CGPoint?

    init(onStop: @escaping () -> Void) { self.onStop = onStop }

    func arm() {
        moved = 0
        last = nil
        armed = true
        if tap == nil { install() }
    }

    func disarm() { armed = false }

    private func install() {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: { _, type, event, info in
            let t = Unmanaged<Takeover>.fromOpaque(info!).takeUnretainedValue()
            t.handle(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: me) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard armed, e.getIntegerValueField(.eventSourceUserData) != syntheticMarker else { return }
        switch type {
        case .keyDown:
            if e.getIntegerValueField(.keyboardEventKeycode) == 53 { fire() }
        case .leftMouseDown, .rightMouseDown:
            fire()
        default:
            let p = e.location
            if let l = last { moved += hypot(p.x - l.x, p.y - l.y) }
            last = p
            if moved > 12 { fire() }
        }
    }

    private func fire() {
        armed = false
        DispatchQueue.main.async { self.onStop() }
    }
}
