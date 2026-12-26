import Foundation

/// One instance per volume stroke. Only the latest unsent absolute target is
/// retained. The serial worker never calls into the main queue or owns the UI.
final class VolumeWriter: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "dev.egemenbaha.Kenar.volume", qos: .userInitiated)
    private let lock = NSLock()
    private let apply: @Sendable (Double) -> Bool
    private let interval: TimeInterval
    private let now: @Sendable () -> TimeInterval
    // State shared by submit, release and the worker is protected by lock.
    private var pending: (value: Double, time: TimeInterval)?
    private var scheduled = false
    private var closed = false
    private var failed = false
    private var next = 0.0

    init(interval: TimeInterval = 1.0 / 60,
         now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         apply: @escaping @Sendable (Double) -> Bool) {
        self.interval = interval
        self.now = now
        self.apply = apply
    }

    func submit(_ value: Double) -> Bool {
        guard (0...1).contains(value) else { cancel(); return false }
        let time = now()
        lock.lock()
        defer { lock.unlock() }
        guard !closed, !failed else { return false }
        pending = (value, time)
        if !scheduled {
            scheduled = true
            let wait = max(0, next - time)
            Self.queue.asyncAfter(deadline: .now() + wait) { [weak self] in self?.drain() }
        }
        return true
    }

    private func drain() {
        lock.lock()
        scheduled = false
        guard !closed, !failed, let job = pending else { lock.unlock(); return }
        pending = nil
        let time = now()
        next = time + interval
        lock.unlock()
        // Drop queued work if the driver or the run loop stalled past the input lease.
        if time - job.time > 0.10 || !apply(job.value) {
            lock.lock()
            failed = true
            pending = nil
            lock.unlock()
        }
    }

    // Only on a normal lift. Resolve one final target before the next gesture
    // can read its baseline. Cancelled gestures must never flush.
    func finish() -> Bool {
        Self.queue.sync {
            drain()
            lock.lock()
            defer { lock.unlock() }
            let success = !closed && !failed
            closed = true
            pending = nil
            return success
        }
    }

    func cancel() {
        lock.lock()
        closed = true
        pending = nil
        lock.unlock()
    }
}
