/// Prevent a contact from crossing an application activation. Both the
/// activation and the samples must use the bridge's monotonic clock.
public struct FocusGuard: Sendable {
    private enum Contact { case idle, active, awaitingLift }
    private var contact = Contact.idle
    private var activation = -Double.infinity
    private var lastFrame = -Double.infinity

    public init() {}

    public mutating func switched(at time: Double) {
        guard time.isFinite, time >= 0, time >= activation, time >= lastFrame else { return }
        activation = time
        if contact == .active { contact = .awaitingLift }
    }

    /// Call for every frame, including queued frames and ordinary center
    /// touches. A stale release clears the hold without reaching the new app.
    public mutating func accepts(_ sample: Sample) -> Bool {
        let time = sample.time
        guard time.isFinite, time >= 0, time >= lastFrame, sample.count >= 0 else { return false }
        let stale = time <= activation
        if sample.count == 0 {
            contact = .idle
        } else if stale {
            contact = .awaitingLift
        } else if contact != .awaitingLift || time > lastFrame + 0.35 {
            // Match the native router's lost-release timeout. Measure silence
            // since the last frame, never total duration of a continuous hold.
            contact = .active
        }
        // Equal timestamps are valid for the bridge's device handoff sequence.
        lastFrame = time
        return !stale && contact != .awaitingLift
    }

    public mutating func reset() { self = Self() }
}
