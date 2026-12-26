import AppKit
import EdgeCore

// Module-local doubles for all live inputs and outputs used by SystemKeys.
// No lookup of real application state or posting of system events is needed.
@MainActor final class NSRunningApplication: Equatable {
    let processIdentifier: pid_t
    var isActive = true
    var isHidden = false
    var isTerminated = false
    init(_ pid: pid_t) { processIdentifier = pid }
    nonisolated static func == (lhs: NSRunningApplication, rhs: NSRunningApplication) -> Bool { lhs === rhs }
}

@MainActor final class NSWorkspace {
    static let shared = NSWorkspace()
    var frontmostApplication: NSRunningApplication?
}

@MainActor private enum Bus {
    static let pid: pid_t = getpid() == 7221 ? 7222 : 7221
    static var trusted = true
    static var permitted = true
    static var failure: Int?
    static var created = 0
    static var sent: [CGEvent] = []
    static var beforePost: (() -> Void)?
    static var afterDown: (() -> Void)?

    @discardableResult static func reset() -> NSRunningApplication {
        let app = NSRunningApplication(pid)
        NSWorkspace.shared.frontmostApplication = app
        trusted = true
        permitted = true
        failure = nil
        created = 0
        sent = []
        beforePost = nil
        afterDown = nil
        return app
    }
}

@MainActor func AXIsProcessTrusted() -> Bool { Bus.trusted }
@MainActor func CGPreflightPostEventAccess() -> Bool { Bus.permitted }

@MainActor struct CGEventSource {
    init?(stateID: CGEventSourceStateID) {
        precondition(stateID == .privateState)
        if Bus.failure == 0 { return nil }
    }
}

@MainActor final class CGEvent {
    let code: CGKeyCode
    let down: Bool
    var flags: CGEventFlags = [.maskAlphaShift, .maskHelp]
    var recipient: pid_t?
    init?(keyboardEventSource: CGEventSource, virtualKey: CGKeyCode, keyDown: Bool) {
        Bus.created += 1
        if Bus.failure == Bus.created { return nil }
        code = virtualKey
        down = keyDown
        if !keyDown { Bus.beforePost?() }
    }

    private func record() {
        precondition(Bus.created == 2, "Unpaired press")
        Bus.sent.append(self)
        if down { Bus.afterDown?() }
    }

    func postToPid(_ pid: pid_t) {
        recipient = pid
        record()
    }

    func post(tap location: CGEventTapLocation) {
        precondition(location == .cghidEventTap)
        record()
    }
}

@main struct KeyChecks {
    @MainActor static func main() {
        var count = 0
        func check(_ ok: Bool, _ line: Int = #line) {
            precondition(ok, "Key check failed at line \(line)")
            count += 1
        }
        func verify(_ code: CGKeyCode, _ modifiers: CGEventFlags, _ pid: pid_t?) {
            check(Bus.sent.map(\.down) == [true, false])
            check(Bus.sent.allSatisfy { $0.code == code && $0.flags == modifiers && $0.recipient == pid })
        }
        let mappings: [(PadEdge, Bool, CGKeyCode, CGEventFlags)] = [
            (.tabs, true, 48, .maskControl), (.tabs, false, 48, [.maskControl, .maskShift]),
            (.pages, true, 121, []), (.pages, false, 116, []),
            (.editor, true, 124, [.maskCommand, .maskAlternate]),
            (.editor, false, 123, [.maskCommand, .maskAlternate]),
            (.zoom, true, 24, .maskCommand), (.zoom, false, 27, .maskCommand)
        ]
        for (edge, positive, code, modifiers) in mappings {
            Bus.reset()
            check(SystemKeys.navigate(edge, positive: positive, pid: Bus.pid))
            verify(code, modifiers, Bus.pid)

            // If focus changes while preparing the pair, neither event may be posted.
            Bus.reset()
            Bus.beforePost = { NSWorkspace.shared.frontmostApplication = NSRunningApplication(Bus.pid + 1) }
            check(!SystemKeys.navigate(edge, positive: positive, pid: Bus.pid) && Bus.sent.isEmpty)

            // A shortcut can itself change focus. Its key-up must still reach the original PID.
            Bus.reset()
            Bus.afterDown = { NSWorkspace.shared.frontmostApplication = NSRunningApplication(Bus.pid + 1) }
            check(SystemKeys.navigate(edge, positive: positive, pid: Bus.pid))
            verify(code, modifiers, Bus.pid)
        }
        for edge in PadEdge.allCases where !mappings.contains(where: { $0.0 == edge }) {
            Bus.reset()
            check(!SystemKeys.navigate(edge, positive: true, pid: Bus.pid))
            check(!SystemKeys.navigate(edge, positive: false, pid: Bus.pid))
            check(Bus.created == 0 && Bus.sent.isEmpty)
        }
        func reject(_ pid: pid_t) {
            check(!SystemKeys.navigate(.tabs, positive: true, pid: pid))
            check(Bus.sent.isEmpty)
        }
        for pid: pid_t in [0, -1, getpid()] {
            Bus.reset()
            NSWorkspace.shared.frontmostApplication = NSRunningApplication(pid)
            reject(pid)
        }
        Bus.reset()
        reject(Bus.pid + 1)
        Bus.reset()
        NSWorkspace.shared.frontmostApplication = nil
        reject(Bus.pid)
        Bus.reset()
        Bus.trusted = false
        reject(Bus.pid)
        Bus.reset()
        Bus.permitted = false
        reject(Bus.pid)
        for failure in 0...2 {
            Bus.reset()
            Bus.failure = failure
            reject(Bus.pid)
            check(Bus.created == failure)
        }
        for invalidate in [\NSRunningApplication.isActive, \.isTerminated, \.isHidden] {
            let before = Bus.reset()
            before[keyPath: invalidate].toggle()
            reject(Bus.pid)
            let after = Bus.reset()
            Bus.beforePost = { after[keyPath: invalidate].toggle() }
            reject(Bus.pid)
        }
        Bus.reset()
        Bus.beforePost = { NSWorkspace.shared.frontmostApplication = NSRunningApplication(Bus.pid) }
        reject(Bus.pid)

        // Legacy shortcuts keep their existing target rules.
        for (key, code) in [(SystemKeys.Key.copy, CGKeyCode(8)), (.paste, 9)] {
            Bus.reset()
            check(SystemKeys.send(key))
            verify(code, .maskCommand, Bus.pid)
            Bus.reset()
            NSWorkspace.shared.frontmostApplication = nil
            check(!SystemKeys.send(key) && Bus.sent.isEmpty)
        }
        Bus.reset()
        NSWorkspace.shared.frontmostApplication = nil
        check(SystemKeys.send(.screenshot))
        verify(23, [.maskCommand, .maskShift], nil)
        print("PASS · \(count) simulated keyboard routing and focus checks")
    }
}
