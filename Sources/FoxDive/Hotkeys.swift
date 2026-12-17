import Carbon

/// Atalhos globais: Option+Espaço (voz) e Control+Espaço (texto).
final class Hotkeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef?] = []

    init(voice: @escaping () -> Void, text: @escaping () -> Void) {
        Self.actions = [1: voice, 2: text]
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            Hotkeys.actions[id.id]?()
            return noErr
        }, 1, &spec, nil, nil)
        register(id: 1, key: UInt32(kVK_Space), mods: UInt32(optionKey))
        register(id: 2, key: UInt32(kVK_Space), mods: UInt32(controlKey))
    }

    private func register(id: UInt32, key: UInt32, mods: UInt32) {
        var ref: EventHotKeyRef?
        RegisterEventHotKey(key, mods, EventHotKeyID(signature: OSType(0x4D414F53), id: id), GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}
