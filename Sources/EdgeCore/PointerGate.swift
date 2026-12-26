/// Pure event policy. A lease is refreshed by actual touch samples. No
/// process-wide cursor disassociation, even if a lift frame never arrives.
public struct PointerGate: Sendable {
    public enum Event: Sendable {
        case move, down(Int), drag(Int), up(Int)
    }

    private var last: Double?
    private var committed = false
    private var clickTail = -Double.infinity
    private var swallowed: Set<Int> = []
    private let lifetime = 0.125

    public init() {}

    public func holding(at now: Double) -> Bool {
        guard let last else { return false }
        return now >= last && now - last < lifetime
    }

    /// The first eligible touch arms the gate before the adjustment threshold.
    /// Empty frames after the first lift must not extend the click tail.
    public mutating func update(protect: Bool, confirmed: Bool, lifted: Bool, at now: Double) {
        guard now.isFinite else { cancel(); return }
        if protect {
            if !holding(at: now) { committed = false }
            committed = committed || confirmed
            last = now
            clickTail = -.infinity
        } else if lifted {
            if holding(at: now) && committed { clickTail = now + 0.060 }
            last = nil
            committed = false
        } else {
            // Centre touches, swipes that turn inwards or multi-touch gestures.
            cancel()
        }
    }

    public mutating func cancel() {
        last = nil
        committed = false
        clickTail = -.infinity
        // Still consume the matching up for any down we already swallowed.
    }

    public mutating func suppress(_ event: Event, at now: Double) -> Bool {
        switch event {
        case .move:
            return holding(at: now)
        case .down(let button):
            // A new physical press also recovers from a lost mouse-up.
            swallowed.remove(button)
            guard holding(at: now) || now < clickTail else { return false }
            swallowed.insert(button)
            return true
        case .drag(let button):
            return swallowed.contains(button)
        case .up(let button):
            return swallowed.remove(button) != nil
        }
    }
}
