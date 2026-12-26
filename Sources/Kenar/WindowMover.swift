import AppKit
import ApplicationServices
import EdgeCore

/// Only explicitly requested operations. No app activation, window title
/// matching, screen capture, or persistence across launches.
@MainActor final class WindowMover {
    var previousApp: NSRunningApplication?
    var onCompletion: ((String?) -> Void)?
    private var pending: Task<Void, Never>?

    private struct Saved {
        let app: NSRunningApplication
        let window: AXUIElement
        let screen: WindowScreen
        let original: CGRect
        var last: CGRect
    }
    private var history: [Saved] = []

    private struct Placement {
        let handle: Handle
        let before: CGRect
        let target: CGRect
        let candidate: WindowCandidate?
    }

    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    func apply(_ layout: WindowLayout, exitFullScreen: Bool = false) -> String? {
        cancelPending()
        return execute(layout, other: nil, exitFullScreen: exitFullScreen)
    }

    func arrangePair(vertical: Bool, swap: Bool, exitFullScreen: Bool = false) -> String? {
        cancelPending()
        let (first, second) = WindowLayout.pair(vertical: vertical, swap: swap)
        return execute(first, other: second, exitFullScreen: exitFullScreen)
    }

    private static func displays() -> [WindowScreen] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        return screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return WindowScreen(id: id.uint32Value, cocoaFrame: screen.frame,
                                cocoaVisible: screen.visibleFrame, primaryMaxY: primary.frame.maxY)
        }
    }

    private func execute(_ layout: WindowLayout, other: WindowLayout?, exitFullScreen: Bool,
                         expected: Handle? = nil) -> String? {
        guard AXIsProcessTrusted() else { return "Allow Accessibility access to move windows." }
        guard let app = NSWorkspace.shared.frontmostApplication, app.isActive, Self.eligible(app) else {
            return "Select a window in another app first."
        }
        guard let focus = Handle(app), expected.map({ focus.same(as: $0) }) ?? true,
              let snapshot = focus.inspect() else { return "Kenar can’t move the active window." }
        if snapshot.fullScreen {
            guard exitFullScreen, layout != .restore, layout != .center, layout != .nextDisplay,
                  focus.exitFullScreen() else { return "Exit full screen first." }
            resumeAfterTransition(focus, layout, other: other)
            return nil
        }

        let displays = Self.displays()
        let current = snapshot.frame
        guard let screen = WindowScreen.owner(of: current, among: displays) else {
            return "Kenar couldn’t identify the window’s display."
        }
        history.removeAll { $0.app.isTerminated }
        let saved = savedIndex(focus).map { history[$0] }
        var destination = screen
        if layout == .restore {
            guard let saved else { return "No saved position for this window." }
            guard displays.contains(saved.screen) else { return "The display layout changed. Restore failed." }
            destination = saved.screen
        }
        guard let target = layout.target(for: current, on: destination, original: saved?.original, displays: displays)
        else { return layout == .nextDisplay ? "No second display found." : "The target position is unavailable." }
        guard focus.canPlace(from: current, to: target) else {
            return "This app blocks moving or resizing the window."
        }
        let first = Placement(handle: focus, before: current, target: target, candidate: nil)
        if let other {
            guard let second = partner(for: first, layout: other, screen: screen, displays: displays) else {
                return "No second window is available on this display."
            }
            return arrange([first, second], on: screen)
        }
        if current == target {
            if layout == .restore, let index = savedIndex(focus) { history.remove(at: index) }
            return nil
        }
        guard focus.isFocused else { return "The active window changed." }
        remember(first, on: screen, last: current, restoring: layout == .restore)
        guard let after = focus.place(from: current, to: target, focus: focus) else {
            return "Can’t place window. Check focus and size limits."
        }
        history[0].last = after
        if layout == .restore { history.removeFirst() }
        return nil
    }

    // Only the explicit opt-in path exits full screen. Allow the Space to
    // settle, then re-resolve the exact original window and display geometry.
    private func resumeAfterTransition(_ focus: Handle, _ layout: WindowLayout, other: WindowLayout?) {
        pending = Task { [weak self] in
            var previous: CGRect?
            for attempt in 0..<6 {
                do { try await Task.sleep(for: .milliseconds(attempt == 0 ? 350 : 180)) } catch { return }
                guard !Task.isCancelled, AXIsProcessTrusted(), focus.isFocused else { break }
                guard let state = focus.inspect(), !state.fullScreen else { previous = nil; continue }
                if previous == state.frame {
                    guard let self, !Task.isCancelled else { return }
                    self.pending = nil
                    let error = self.execute(layout, other: other, exitFullScreen: false, expected: focus)
                    self.onCompletion?(error)
                    return
                }
                previous = state.frame
            }
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.onCompletion?("Couldn’t verify the window after leaving full screen.")
        }
    }

    private func savedIndex(_ handle: Handle) -> Int? {
        history.firstIndex { $0.app == handle.app && CFEqual($0.window, handle.window) }
    }

    private func remember(_ item: Placement, on screen: WindowScreen, last: CGRect, restoring: Bool = false) {
        let index = savedIndex(item.handle)
        let saved = index.map { history[$0] }
        let keep = restoring || saved?.last == item.before
        if let index { history.remove(at: index) }
        history.insert(Saved(app: item.handle.app, window: item.handle.window,
                             screen: keep ? saved?.screen ?? screen : screen,
                             original: keep ? saved?.original ?? item.before : item.before,
                             last: last), at: 0)
        if history.count > 16 { history.removeLast() }
    }

    private static func eligible(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated && !app.isHidden && app.activationPolicy == .regular &&
        app.processIdentifier > 0 && app.processIdentifier != getpid() &&
        app.bundleIdentifier != Bundle.main.bundleIdentifier
    }

    /// The public window list supplies ordering, PID and frame, not pixels.
    private static func visibleWindows() -> [WindowCandidate] {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [NSDictionary] else { return [] }
        return rows.compactMap { row in
            guard let id = row[kCGWindowNumber] as? UInt32, let pid = row[kCGWindowOwnerPID] as? Int32,
                  let layer = row[kCGWindowLayer] as? Int, let alpha = row[kCGWindowAlpha] as? Double,
                  let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return WindowCandidate(id: id, pid: pid, frame: frame, layer: layer, alpha: alpha,
                                   visible: row[kCGWindowIsOnscreen] as? Bool == true)
        }
    }

    private func partner(for first: Placement, layout: WindowLayout, screen: WindowScreen,
                         displays: [WindowScreen]) -> Placement? {
        let focus = first.handle
        let prior = previousApp.flatMap { Self.eligible($0) ? $0 : nil }
        let options = WindowCandidate.partners(in: Self.visibleWindows(), frontPID: focus.app.processIdentifier,
                                              front: first.before, previousPID: prior?.processIdentifier,
                                              screens: displays)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.22
        var siblings: [(Handle, CGRect)]?
        for candidate in options {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            let handle: Handle
            let frame: CGRect
            if candidate.pid == focus.app.processIdentifier {
                if siblings == nil { siblings = focus.siblings(until: deadline) }
                guard let siblings, let index = candidate.uniqueIndex(in: siblings.map({ $0.1 })) else { continue }
                (handle, frame) = siblings[index]
            } else {
                guard let prior, prior.processIdentifier == candidate.pid,
                      let other = Handle(prior, allowMain: true), let snapshot = other.inspect(),
                      !snapshot.fullScreen, WindowCandidate.matches(snapshot.frame, candidate.frame) else { continue }
                handle = other
                frame = snapshot.frame
            }
            guard !focus.same(as: handle), WindowScreen.owner(of: frame, among: displays) == screen,
                  let target = layout.target(for: frame, on: screen),
                  handle.canPlace(from: frame, to: target) else { continue }
            return Placement(handle: handle, before: frame, target: target, candidate: candidate)
        }
        return nil
    }

    private func arrange(_ items: [Placement], on screen: WindowScreen) -> String? {
        let focus = items[0].handle
        var touched = [false, false]
        var last = items.map { $0.before }
        let result = WindowPairResult.run { index in
            let item = items[index]
            guard focus.isFocused, let check = item.handle.inspect(), !check.fullScreen,
                  WindowCandidate.matches(check.frame, item.before) else { return false }
            if let candidate = item.candidate {
                guard Self.visibleWindows().contains(candidate) else { return false }
            }
            if item.before == item.target { return true }
            touched[index] = true
            guard let actual = item.handle.place(from: check.frame, to: item.target, focus: focus) else { return false }
            last[index] = actual
            return true
        } undo: { index in
            guard touched[index] else { return true }
            let item = items[index]
            guard let check = item.handle.inspect(), !check.fullScreen, focus.isFocused else { return false }
            last[index] = check.frame
            guard item.handle.place(from: check.frame, to: item.before, focus: focus) != nil else { return false }
            touched[index] = false
            return true
        }
        for i in items.indices where touched[i] { remember(items[i], on: screen, last: last[i]) }
        switch result {
        case .applied: return nil
        case .reverted: return "Tiling failed. Both windows kept their positions."
        case .incomplete: return "Tiling failed. Some positions couldn’t be restored."
        }
    }

    @MainActor private struct Handle {
        let app: NSRunningApplication
        let element: AXUIElement
        let window: AXUIElement

        init?(_ app: NSRunningApplication, specific: AXUIElement? = nil, allowMain: Bool = false) {
            self.app = app
            let pid = app.processIdentifier
            guard pid > 0 else { return nil }
            element = AXUIElementCreateApplication(pid)
            guard AXUIElementSetMessagingTimeout(element, 0.04) == .success else { return nil }
            let source = element
            var owner: pid_t = 0
            guard let selected = specific ?? Self.readWindow(source, kAXFocusedWindowAttribute)
                    ?? (allowMain ? Self.readWindow(source, kAXMainWindowAttribute) : nil),
                  AXUIElementSetMessagingTimeout(selected, 0.04) == .success,
                  AXUIElementGetPid(selected, &owner) == .success, owner == pid else { return nil }
            window = selected
        }

        static func readWindow(_ application: AXUIElement, _ name: String) -> AXUIElement? {
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(application, name as CFString, &raw) == .success,
                  let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            return (raw as! AXUIElement)
        }

        func same(as other: Handle) -> Bool { app == other.app && CFEqual(window, other.window) }

        var isFocused: Bool {
            app.isActive && NSWorkspace.shared.frontmostApplication == app &&
                Self.readWindow(element, kAXFocusedWindowAttribute).map { CFEqual($0, window) } == true
        }

        func siblings(until deadline: TimeInterval) -> [(Handle, CGRect)] {
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &raw) == .success,
                  let windows = raw as? [AnyObject], windows.count <= 64 else { return [] }
            var results: [(Handle, CGRect)] = []
            for entry in windows {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return [] }
                guard CFGetTypeID(entry) == AXUIElementGetTypeID(), !CFEqual(entry, window),
                      let handle = Handle(app, specific: (entry as! AXUIElement)),
                      let state = handle.inspect(), !state.fullScreen else { continue }
                results.append((handle, state.frame))
            }
            return results
        }

        func inspect() -> (frame: CGRect, fullScreen: Bool)? {
            // AXFullScreen has no SDK constant. Never guess from frame size.
            let attributes = [kAXPositionAttribute, kAXSizeAttribute, kAXRoleAttribute, kAXSubroleAttribute,
                              kAXMinimizedAttribute, kAXModalAttribute, "AXFullScreen"]
            var values: CFArray?
            var point = CGPoint.zero
            var size = CGSize.zero
            guard !app.isTerminated, !app.isHidden,
                  AXUIElementCopyMultipleAttributeValues(window, attributes as CFArray, [], &values) == .success,
                  let a = values as? [AnyObject], a.count == attributes.count,
                  a[2] as? String == kAXWindowRole, a[3] as? String == kAXStandardWindowSubrole,
                  a[4] as? Bool == false, a[5] as? Bool == false, let full = a[6] as? Bool,
                  CFGetTypeID(a[0]) == AXValueGetTypeID(), CFGetTypeID(a[1]) == AXValueGetTypeID(),
                  AXValueGetValue(a[0] as! AXValue, .cgPoint, &point),
                  AXValueGetValue(a[1] as! AXValue, .cgSize, &size) else { return nil }
            return (CGRect(origin: point, size: size), full)
        }

        func canSet(_ name: String) -> Bool {
            var allowed = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(window, name as CFString, &allowed) == .success && allowed.boolValue
        }

        func canPlace(from start: CGRect, to end: CGRect) -> Bool {
            (start.origin == end.origin || canSet(kAXPositionAttribute)) &&
                (start.size == end.size || canSet(kAXSizeAttribute))
        }

        func exitFullScreen() -> Bool {
            canSet("AXFullScreen") && isFocused &&
                AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse) == .success
        }

        func place(from start: CGRect, to target: CGRect, focus: Handle) -> CGRect? {
            let deadline = ProcessInfo.processInfo.systemUptime + 0.20
            for step in WindowStep.plan(from: start, to: target) {
                guard ProcessInfo.processInfo.systemUptime < deadline, focus.isFocused,
                      !app.isTerminated, !app.isHidden else { return nil }
                let name: String
                let value: AXValue?
                switch step {
                case .move(var position):
                    name = kAXPositionAttribute
                    value = AXValueCreate(.cgPoint, &position)
                case .resize(var size):
                    name = kAXSizeAttribute
                    value = AXValueCreate(.cgSize, &size)
                }
                guard let value,
                      AXUIElementSetAttributeValue(window, name as CFString, value) == .success else { return nil }
            }
            guard let after = inspect(), !after.fullScreen,
                  WindowCandidate.matches(after.frame, target) else { return nil }
            return after.frame
        }
    }
}
