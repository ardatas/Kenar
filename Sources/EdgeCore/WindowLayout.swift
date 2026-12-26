import CoreGraphics

/// A display in AX coordinates. The primary display defines the origin for
/// every screen, including displays above or to the left of the primary.
public struct WindowScreen: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let visible: CGRect

    public init?(id: UInt32, cocoaFrame: CGRect, cocoaVisible: CGRect, primaryMaxY: CGFloat) {
        guard primaryMaxY.isFinite, cocoaFrame.validWindowRect, cocoaVisible.validWindowRect else { return nil }
        func flip(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primaryMaxY - rect.maxY, width: rect.width, height: rect.height)
        }
        let bounds = flip(cocoaFrame)
        let usable = flip(cocoaVisible).intersection(bounds)
        guard bounds.validWindowRect, usable.validWindowRect else { return nil }
        self.id = id
        frame = bounds
        visible = usable
    }

    /// Reject ambiguous ties and windows entirely outside the current desktop.
    public static func owner(of window: CGRect, among screens: [Self]) -> Self? {
        guard window.validWindowRect else { return nil }
        var best: Self?
        var area: CGFloat = 0
        for screen in screens {
            let overlap = screen.frame.intersection(window)
            guard overlap.validWindowRect else { continue }
            let candidate = overlap.width * overlap.height
            if candidate > area {
                best = screen
                area = candidate
            } else if candidate == area { best = nil }
        }
        return best
    }

    public func next(in screens: [Self]) -> Self? {
        let order = screens.sorted { a, b in
            if a.frame.minX != b.frame.minX { return a.frame.minX < b.frame.minX }
            if a.frame.minY != b.frame.minY { return a.frame.minY < b.frame.minY }
            return a.id < b.id
        }
        guard let index = order.firstIndex(of: self) else { return nil }
        for offset in 1..<order.count {
            let candidate = order[(index + offset) % order.count]
            if candidate.id != id && candidate.frame != frame { return candidate }
        }
        return nil
    }
}

public enum WindowLayout: Sendable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight
    case maximize, center, restore, nextDisplay

    public static func pair(vertical: Bool, swap: Bool) -> (Self, Self) {
        let halves: (Self, Self) = vertical ? (.top, .bottom) : (.left, .right)
        return swap ? (halves.1, halves.0) : halves
    }

    public func target(for current: CGRect, on screen: WindowScreen, original: CGRect? = nil,
                       displays: [WindowScreen] = []) -> CGRect? {
        guard current.validWindowRect else { return nil }
        let area = screen.visible
        switch self {
        case .left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight:
            var result = area
            if self != .top && self != .bottom {
                guard area.width >= 2 else { return nil }
                let halves = area.divided(atDistance: (area.width / 2).rounded(.down), from: .minXEdge)
                result = self == .left || self == .topLeft || self == .bottomLeft ? halves.0 : halves.1
            }
            if self != .left && self != .right {
                guard area.height >= 2 else { return nil }
                let halves = result.divided(atDistance: (area.height / 2).rounded(.down), from: .minYEdge)
                result = self == .top || self == .topLeft || self == .topRight ? halves.0 : halves.1
            }
            return result
        case .maximize:
            return area
        case .center:
            let w = min(current.width, area.width)
            let h = min(current.height, area.height)
            return CGRect(x: area.minX + ((area.width - w) / 2).rounded(.down),
                          y: area.minY + ((area.height - h) / 2).rounded(.down), width: w, height: h)
        case .restore:
            guard let original, original.validWindowRect,
                  original.intersection(area).validWindowRect else { return nil }
            return original
        case .nextDisplay:
            guard let next = screen.next(in: displays) else { return nil }
            let destination = next.visible
            if current == area { return destination }
            // Preserve size and relative position within the available travel.
            func ratio(_ offset: CGFloat, _ travel: CGFloat) -> CGFloat {
                travel <= 0 ? 0.5 : min(1, max(0, offset / travel))
            }
            let w = min(current.width, destination.width)
            let h = min(current.height, destination.height)
            let x = ratio(current.minX - area.minX, area.width - current.width)
            let y = ratio(current.minY - area.minY, area.height - current.height)
            return CGRect(x: destination.minX + ((destination.width - w) * x).rounded(.down),
                          y: destination.minY + ((destination.height - h) * y).rounded(.down),
                          width: w, height: h)
        }
    }
}

/// Minimal window-server metadata. Use both process and bounds for AX
/// matching. Window titles and screen pixels are unnecessary.
public struct WindowCandidate: Equatable, Sendable {
    public let id: UInt32
    public let pid: Int32
    public let frame: CGRect

    public init?(id: UInt32, pid: Int32, frame: CGRect, layer: Int, alpha: Double, visible: Bool) {
        guard id > 0, pid > 0, frame.validWindowRect, layer == 0,
              alpha.isFinite, alpha > 0, visible else { return nil }
        self.id = id
        self.pid = pid
        self.frame = frame
    }

    public static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        a.validWindowRect && b.validWindowRect &&
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 &&
        abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    public func uniqueIndex(in frames: [CGRect]) -> Int? {
        let matches = frames.indices.filter { Self.matches(frames[$0], frame) }
        return matches.count == 1 ? matches.first : nil
    }

    /// Ordered front to back. Prefer same-app windows on this display, then
    /// only the front window of the previous app. Never guess at duplicates.
    public static func partners(in ordered: [Self], frontPID: Int32, front: CGRect,
                                previousPID: Int32?, screens: [WindowScreen]) -> [Self] {
        let focused = ordered.indices.filter { ordered[$0].pid == frontPID && matches(ordered[$0].frame, front) }
        guard focused.count == 1, let index = focused.first,
              let screen = WindowScreen.owner(of: front, among: screens) else { return [] }
        func eligible(_ entry: Self) -> Bool {
            guard frameIsVisible(entry.frame, on: screen, screens: screens) else { return false }
            return !ordered.contains { $0.id != entry.id && $0.pid == entry.pid && matches($0.frame, entry.frame) }
        }
        var choices = ordered.dropFirst(index + 1).filter { $0.pid == frontPID && eligible($0) }
        if let previousPID, previousPID != frontPID,
           let previous = ordered.firstIndex(where: { $0.pid == previousPID }),
           previous > index, eligible(ordered[previous]) {
            choices.append(ordered[previous])
        }
        return choices
    }

    private static func frameIsVisible(_ frame: CGRect, on screen: WindowScreen, screens: [WindowScreen]) -> Bool {
        WindowScreen.owner(of: frame, among: screens) == screen && frame.intersection(screen.visible).validWindowRect
    }
}

/// AX changes are not atomic. An unsuccessful write can still have moved or
/// resized its window. Undo all attempted placements in reverse order.
public enum WindowPairResult: Equatable, Sendable {
    case applied, reverted, incomplete

    public static func run(place: (Int) -> Bool, undo: (Int) -> Bool) -> Self {
        for i in 0...1 where !place(i) {
            var restored = true
            for j in (0...i).reversed() where !undo(j) { restored = false }
            return restored ? .reverted : .incomplete
        }
        return .applied
    }
}

/// Shrink before moving and expand after, so the intermediate frame fits
/// even when an app constrains resize requests to the current desktop.
public enum WindowStep: Equatable, Sendable {
    case move(CGPoint)
    case resize(CGSize)

    public static func plan(from start: CGRect, to end: CGRect) -> [Self] {
        guard start.validWindowRect, end.validWindowRect else { return [] }
        if start.origin == end.origin { return start.size == end.size ? [] : [.resize(end.size)] }
        let interim = CGSize(width: min(start.width, end.width), height: min(start.height, end.height))
        var steps: [Self] = []
        if start.size != interim { steps.append(.resize(interim)) }
        steps.append(.move(end.origin))
        if interim != end.size { steps.append(.resize(end.size)) }
        return steps
    }
}

private extension CGRect {
    var validWindowRect: Bool {
        !isNull && !isInfinite && size.width > 0 && size.height > 0 &&
        minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite &&
        (size.width * size.height).isFinite
    }
}
