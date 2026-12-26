import Foundation
import CoreGraphics

/// Short, renewable cursor hold. Quartz can move the displayed cursor even
/// when a session tap discards the corresponding event. Keep the initial
/// point fixed independently of event delivery and of SwiftUI rendering.
final class CursorPin: @unchecked Sendable {
    struct Result: Sendable {
        let peak: Double
        let observations: Int
        let preventedClicks: Int
        let failed: Bool
    }

    // All state is guarded by lock, including the independent watchdog.
    private let lock = NSLock()
    private var point: CGPoint?
    private var expires = 0.0
    private var detached = false
    private var maxDistance = 0.0
    private var samples = 0
    private var clicks = 0
    private var failed = false
    private var timer: DispatchSourceTimer?
    private var clock: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    func hold(frameTime: Double) {
        lock.lock()
        defer { lock.unlock() }
        if frameTime + 0.125 <= clock { releaseLocked(); return }
        if point == nil {
            guard let start = CGEvent(source: nil)?.location else { return }
            point = start
            maxDistance = 0
            samples = 0
            clicks = 0
            failed = false
            // Some macOS sessions only allow disassociation in foreground.
            // Every touch frame still pins the pointer if that call fails.
            detached = CGAssociateMouseAndMouseCursorPosition(0) == .success
            let watchdog = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
            watchdog.setEventHandler { [weak self] in self?.tick() }
            watchdog.schedule(deadline: .now() + .milliseconds(4), repeating: .milliseconds(4),
                               leeway: .milliseconds(1))
            timer = watchdog
            watchdog.resume()
        }
        expires = frameTime + 0.125
        observeLocked(force: true)
    }

    private func tick() {
        lock.lock()
        defer { lock.unlock() }
        guard point != nil else { return }
        if clock >= expires { releaseLocked() }
        else { observeLocked(force: false) }
    }

    private func observeLocked(force: Bool) {
        guard let point else { return }
        var displaced = false
        if let position = CGEvent(source: nil)?.location {
            samples += 1
            let delta = hypot(position.x - point.x, position.y - point.y)
            maxDistance = max(maxDistance, delta)
            displaced = delta > 0.01
        }
        if force || displaced {
            if CGWarpMouseCursorPosition(point) != .success { failed = true }
        }
    }

    func suppressed(press: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if press { clicks += 1 }
        if clock < expires { observeLocked(force: true) }
    }

    @discardableResult func release() -> Result? {
        lock.lock()
        defer { lock.unlock() }
        guard point != nil else { return nil }
        releaseLocked()
        return Result(peak: maxDistance, observations: samples, preventedClicks: clicks, failed: failed)
    }

    private func releaseLocked() {
        timer?.cancel()
        timer = nil
        guard let point else { return }
        observeLocked(force: true)
        if detached {
            if CGAssociateMouseAndMouseCursorPosition(1) != .success {
                failed = true
                CGAssociateMouseAndMouseCursorPosition(1)
            }
            detached = false
        }
        CGWarpMouseCursorPosition(point)
        self.point = nil
        expires = 0
    }

    deinit { release() }
}
