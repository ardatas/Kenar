import AppKit
import IOKit.hidsystem

enum MediaKey: CaseIterable, Sendable {
    case playPause, next, previous

    fileprivate var code: Int {
        switch self {
        case .playPause: Int(NX_KEYTYPE_PLAY)
        case .next: Int(NX_KEYTYPE_NEXT)
        case .previous: Int(NX_KEYTYPE_PREVIOUS)
        }
    }
}

@MainActor enum MediaKeys {
    /// Quartz reports no player acknowledgement. Success means both key phases
    /// were submitted after the system's non-prompting permission check.
    static func send(_ key: MediaKey) -> Bool {
        guard CGPreflightPostEventAccess(),
              let down = event(key, phase: Int(NX_KEYDOWN)),
              let up = event(key, phase: Int(NX_KEYUP)) else { return false }
        // Build both events before posting either to avoid an unmatched key-down.
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private static func event(_ key: MediaKey, phase: Int) -> CGEvent? {
        // Only the device-specific phase bits are set. No keyboard modifiers
        // or auto-repeat flag are inherited from the current input event.
        let flags = phase << 8
        return NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(flags)),
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
            data1: (key.code << 16) | flags, data2: -1
        )?.cgEvent
    }
}
