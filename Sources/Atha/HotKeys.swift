import AppKit
import Carbon.HIToolbox

/// System-wide hotkeys through Carbon's RegisterEventHotKey. Needs no permission and sees no other keys.
@MainActor
final class HotKeys {
    struct Binding {
        let keyCode: UInt32
        let modifiers: UInt32
        let display: String
        let action: () -> Void
    }

    static let shared = HotKeys()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    /// ⌃⌥⌘ is unlikely to collide with app shortcuts.
    static let modifiers = UInt32(controlKey | optionKey | cmdKey)
    static let pauseDisplay = "⌃⌥⌘P"
    static let releaseDisplay = "⌃⌥⌘R"
    static let wrongDisplay = "⌃⌥⌘W"

    func register(_ bindings: [Binding]) {
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &id)
                let key = id.id
                DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.shared.actions[key]?() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        for (i, b) in bindings.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4154_4841), id: UInt32(i + 1)) // 'ATHA'
            let status = RegisterEventHotKey(b.keyCode, b.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actions[UInt32(i + 1)] = b.action
            } else {
                AthaLogBridge.debug("hotkeys: could not register \(b.display) (status \(status)); another app may own it")
            }
        }
    }
}

import AthaCore
enum AthaLogBridge { static func debug(_ s: String) { AthaLog.shared.debug(s) } }
