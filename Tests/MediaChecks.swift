import AppKit

// Module-local substitutes for AppKit and Quartz. No player, real key event,
// system permission request or event posting API participates in this suite.
@MainActor private enum Bus {
    static var permitted = true
    static var failedPhase: Int?
    static var made = 0
    static var sent: [CGEvent] = []

    static func reset(permitted: Bool = true, failedPhase: Int? = nil) {
        self.permitted = permitted
        self.failedPhase = failedPhase
        made = 0
        sent = []
    }
}

@MainActor func CGPreflightPostEventAccess() -> Bool { Bus.permitted }

struct CGEvent {
    let payload: Int
    let flags: UInt

    @MainActor func post(tap location: CGEventTapLocation) {
        precondition(location == .cghidEventTap && Bus.made == 2)
        Bus.sent.append(self)
    }
}

struct NSEvent {
    let cgEvent: CGEvent?

    @MainActor static func otherEvent(
        with type: AppKit.NSEvent.EventType, location: NSPoint,
        modifierFlags flags: AppKit.NSEvent.ModifierFlags, timestamp: TimeInterval,
        windowNumber: Int, context: NSGraphicsContext?, subtype: Int16, data1: Int, data2: Int
    ) -> NSEvent? {
        Bus.made += 1
        precondition(type == .systemDefined && subtype == 8 && data2 == -1)
        precondition(location == .zero && windowNumber == 0 && context == nil)
        precondition(timestamp.isFinite && timestamp >= 0)
        precondition(flags.intersection(.deviceIndependentFlagsMask).isEmpty)
        if Bus.failedPhase == 1 && Bus.made == 1 { return nil }
        if Bus.failedPhase == 2 && Bus.made == 2 { return NSEvent(cgEvent: nil) }
        return NSEvent(cgEvent: CGEvent(payload: data1, flags: flags.rawValue))
    }
}

@main struct MediaChecks {
    @MainActor static func main() {
        let cases: [(MediaKey, Int)] = [(.playPause, 16), (.next, 17), (.previous, 18)]
        precondition(cases.count == MediaKey.allCases.count)
        for (key, code) in cases {
            Bus.reset()
            precondition(MediaKeys.send(key))
            precondition(Bus.sent.map(\.payload) == [(code << 16) | 0x0A00, (code << 16) | 0x0B00])
            precondition(Bus.sent.map(\.flags) == [0x0A00, 0x0B00])

            Bus.reset(permitted: false)
            precondition(!MediaKeys.send(key) && Bus.made == 0 && Bus.sent.isEmpty)
            for phase in 1...2 {
                Bus.reset(failedPhase: phase)
                precondition(!MediaKeys.send(key) && Bus.made == phase && Bus.sent.isEmpty)
            }
        }
        print("PASS · simulated media keys, down/up order, no modifiers, denied access, no partial presses")
    }
}
