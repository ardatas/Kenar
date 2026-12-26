import AppKit
import Carbon.HIToolbox
import EdgeCore

/// Fixed shortcuts only. Never read or save pasteboard contents.
@MainActor enum SystemKeys {
    enum Key { case copy, paste, screenshot }

    static func send(_ key: Key) -> Bool {
        if key == .screenshot {
            return post(kVK_ANSI_5, flags: [.maskCommand, .maskShift], to: .system)
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        return post(key == .copy ? kVK_ANSI_C : kVK_ANSI_V, flags: .maskCommand,
                    to: .application(app.processIdentifier))
    }

    /// The caller records the intended process when the physical gesture starts.
    /// No invalid or stale target may fall back to a global key press.
    static func navigate(_ edge: PadEdge, positive: Bool, pid: pid_t) -> Bool {
        let target = Destination.application(pid)
        switch edge {
        case .tabs:
            return post(kVK_Tab, flags: positive ? .maskControl : [.maskControl, .maskShift], to: target)
        case .pages:
            return post(positive ? kVK_PageDown : kVK_PageUp, flags: [], to: target)
        case .editor:
            return post(positive ? kVK_RightArrow : kVK_LeftArrow, flags: [.maskCommand, .maskAlternate], to: target)
        case .zoom:
            return post(positive ? kVK_ANSI_Equal : kVK_ANSI_Minus, flags: .maskCommand, to: target)
        default:
            return false
        }
    }

    private enum Destination { case system, application(pid_t) }

    private static func post(_ key: Int, flags: CGEventFlags, to destination: Destination) -> Bool {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { return false }
        let app: NSRunningApplication?
        switch destination {
        case .system:
            app = nil
        case .application(let pid):
            guard pid > 0, pid != getpid(), let front = NSWorkspace.shared.frontmostApplication,
                  front.processIdentifier == pid, front.isActive, !front.isHidden, !front.isTerminated
            else { return false }
            app = front
        }
        let code = CGKeyCode(key)
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        switch destination {
        case .application(let pid):
            // Recheck identity after constructing both events. Always deliver
            // key-up to the original recipient, even if key-down changes focus.
            guard let app, NSWorkspace.shared.frontmostApplication == app,
                  app.processIdentifier == pid, app.isActive, !app.isHidden, !app.isTerminated
            else { return false }
            down.postToPid(pid)
            up.postToPid(pid)
        case .system:
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return true
    }
}
