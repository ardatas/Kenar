public struct CornerOptions: Sendable, Equatable {
    /// Fraction of each physical axis occupied by a corner.
    public let width: Double
    /// Maximum seconds from the first lift to the second contact.
    public let interval: Double

    public init(width: Double = 0.08, interval: Double = 0.32) {
        self.width = width.isFinite ? min(0.14, max(0.05, width)) : 0.08
        self.interval = interval.isFinite ? min(0.50, max(0.18, interval)) : 0.32
    }
}

public enum Corner: String, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    fileprivate static func containing(_ p: Sample, width: Double) -> Corner? {
        guard (0...1).contains(p.x), (0...1).contains(p.y),
              p.x <= width || p.x >= 1 - width,
              p.y <= width || p.y >= 1 - width else { return nil }
        if p.y >= 1 - width { return p.x <= width ? .topLeft : .topRight }
        return p.x <= width ? .bottomLeft : .bottomRight
    }
}

/// Feed the same samples to the edge recognizer in parallel. A slide leaves
/// tap eligibility before it crosses the edge recognizer's movement threshold.
public struct CornerDetector: Sendable {
    public private(set) var tracking: Corner?
    private var start: Sample?
    private var first: (corner: Corner, released: Double)?
    private var lastTime = 0.0
    private var blocked = false
    private var previousOptions = CornerOptions()

    public init() {}

    public mutating func reset() { self = Self() }

    private mutating func reject(untilLift: Bool) -> Corner? {
        tracking = nil
        start = nil
        first = nil
        blocked = untilLift
        return nil
    }

    /// Returns an action only on the second lift. Idle frames do not count as taps.
    public mutating func feed(_ p: Sample, enabled: Set<Corner>,
                              options: CornerOptions = CornerOptions()) -> Corner? {
        guard p.time.isFinite, p.time >= lastTime, !p.dragging else {
            return reject(untilLift: p.count != 0)
        }
        lastTime = p.time
        // A settings change cannot complete or rearm a partially recognized gesture.
        if options != previousOptions {
            previousOptions = options
            first = nil
            if start != nil { return reject(untilLift: p.count != 0) }
        }
        if let tap = first, !enabled.contains(tap.corner) { first = nil }

        if p.count == 0 {
            blocked = false
            guard let corner = tracking, let down = start else { return nil }
            tracking = nil
            start = nil
            guard enabled.contains(corner), p.time >= down.time + 0.012,
                  p.time <= down.time + 0.22 else {
                first = nil
                return nil
            }
            if let tap = first, tap.corner == corner,
               down.time >= tap.released + 0.03, down.time <= tap.released + options.interval {
                first = nil
                return corner
            }
            first = (corner, p.time)
            return nil
        }

        guard !blocked else { return nil }
        guard p.count == 1, let corner = Corner.containing(p, width: options.width),
              enabled.contains(corner) else {
            return reject(untilLift: true)
        }
        if let down = start {
            let dx = p.x - down.x, dy = p.y - down.y
            guard corner == tracking, down.path == p.path, p.time <= down.time + 0.22,
                  dx * dx + dy * dy < 0.022 * 0.022 else {
                return reject(untilLift: true)
            }
        } else {
            tracking = corner
            start = p
        }
        return nil
    }
}
