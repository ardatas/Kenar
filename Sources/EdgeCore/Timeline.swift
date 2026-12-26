/// A horizontal media gesture. Feed every frame, including lifts. The caller
/// supplies the configured side and handles restoration even on cancellation.
public struct Timeline: Sendable {
    public enum Event: Equatable, Sendable {
        case idle, seek(Int), boost, restore
    }

    private static let epsilon = Double(Float.ulpOfOne)

    private struct Configuration: Equatable, Sendable {
        let side: Side
        let width: Double
        let setting: EdgeSetting
        let cornerWidth: Double

        func distance(_ p: Sample) -> Double { side == .top ? 1 - p.y : p.y }
        // A fingertip's centre is usually farther in than its leading edge.
        // Match the full double-tap zone, with exit hysteresis only after landing.
        func inCorner(_ p: Sample, margin: Double = 0) -> Bool {
            cornerWidth > 0 && distance(p) <= cornerWidth + margin + epsilon &&
                min(p.x, 1 - p.x) <= cornerWidth + margin + epsilon
        }
    }

    private struct Stroke: Sendable {
        let configuration: Configuration
        let start: Sample
        var previous: Sample
        let canSeek: Bool
        var canBoost: Bool
        var boosting = false
        var swipe: Swipe?
    }

    private struct Swipe: Sendable {
        var direction: Double
        var peak: Sample
        var anchor: Sample
        var remainder = 0.0
        var offset = 0

        mutating func move(_ p: Sample, setting: EdgeSetting) -> Event {
            let travel = (p.x - peak.x) * direction
            if travel < 0 {
                // Reverse only after moving distinctly away from the furthest point.
                guard travel <= -0.016 else { return .idle }
                direction = -direction
                anchor = peak
                remainder = 0
            }
            peak = p
            remainder += abs(travel) * setting.gain * (p.precise ? 0.25 : 1)
            let steps = Int((remainder + epsilon) / 0.05)
            guard steps > 0 else { return .idle }
            remainder = max(0, remainder - Double(steps) * 0.05)

            // Estimate velocity over a step, independent of gain and frame rate.
            let speed = abs(p.x - anchor.x) / max(0.01, p.time - anchor.time)
            anchor = p
            let seconds = speed < 0.45 ? 1 : (speed < 1.4 ? 5 : 10)
            let sign = (direction > 0) != setting.inverted ? 1 : -1
            // Cap one packet at 30 s and net travel at ±120 s per stroke.
            // Discard any excess so reversing at a limit is immediate.
            let room = min(30, 120 - sign * offset)
            let delta = sign * min(steps, room / seconds) * seconds
            offset += delta
            return delta == 0 ? .idle : .seek(delta)
        }
    }

    private var stroke: Stroke?
    private var blocked = false
    public var tracking: Bool { stroke != nil }
    public var committed: Bool { boosting || stroke?.swipe != nil }
    public var boosting: Bool { stroke?.boosting == true }

    public init() {}

    public mutating func cancel() -> Event {
        let result: Event = boosting ? .restore : .idle
        stroke = nil
        blocked = true
        return result
    }

    public mutating func feed(_ p: Sample, side: Side?, width: Double,
                              setting: EdgeSetting, cornerWidth: Double) -> Event {
        if p.count == 0 {
            let result = cancel()
            blocked = false
            return result
        }
        guard !blocked else { return .idle }
        guard p.count == 1, !p.dragging, p.time.isFinite, p.time >= 0,
              (0...1).contains(p.x), (0...1).contains(p.y),
              let side, side == .top || side == .bottom,
              width > 0, width <= 0.10, (0...0.14).contains(cornerWidth) else { return cancel() }
        let config = Configuration(side: side, width: width, setting: setting, cornerWidth: cornerWidth)
        guard var s = stroke else {
            let edge = config.distance(p) <= width + Self.epsilon
            let corner = config.inCorner(p)
            guard p.allowEdgeStart, edge || corner else { return cancel() }
            stroke = Stroke(configuration: config, start: p, previous: p,
                            canSeek: edge, canBoost: corner)
            return .idle
        }
        let dx = abs(p.x - s.start.x), dy = abs(p.y - s.start.y)
        guard config == s.configuration, p.path == s.start.path,
              p.time >= s.previous.time, p.time < s.previous.time + 0.35,
              abs(p.x - s.previous.x) < 0.24, dy < 0.055 else { return cancel() }
        s.previous = p
        s.canBoost = s.canBoost && s.swipe == nil && config.inCorner(p, margin: 0.018) &&
            dx < 0.022 && dy < 0.027
        // Landing inside a corner but outside the narrow strip can only start a
        // hold. Vertical movement still wins before the level-control threshold.
        let inStrip = s.canSeek && config.distance(p) <= width + 0.035 + Self.epsilon
        guard s.canBoost || (inStrip && !s.boosting) else { return cancel() }

        var event: Event = .idle
        if !s.boosting && s.swipe == nil {
            // Yield shared corners to vertical controls before their 2.8% threshold.
            guard dy < 0.027, s.canBoost || !(dy >= 0.016 && dy > dx) else { return cancel() }
            if inStrip && dx + Self.epsilon >= 0.028 && dx > 1.6 * dy {
                s.swipe = Swipe(direction: p.x > s.start.x ? 1 : -1, peak: s.start, anchor: s.start)
            } else if s.canBoost && p.time >= s.start.time + 0.45 {
                s.boosting = true
                event = .boost
            }
        }
        if let seek = s.swipe?.move(p, setting: setting) { event = seek }
        stroke = s
        return event
    }
}
