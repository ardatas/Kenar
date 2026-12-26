import Foundation
import CoreGraphics

// Local Quartz substitutes. This target never controls the user's cursor.
// The build also verifies that no real cursor APIs are linked into this suite.
final class SimulatedMouse: @unchecked Sendable {
    private let lock = NSLock()
    private var point = CGPoint(x: -310, y: 170)
    private var connected = true
    private var supported = true
    private var connects = 0

    func read() -> (location: CGPoint, connected: Bool, reconnects: Int) {
        lock.lock(); defer { lock.unlock() }
        return (point, connected, connects)
    }

    func position(_ p: CGPoint) {
        lock.lock(); defer { lock.unlock() }
        point = p
    }

    func setSupport(_ canDetach: Bool) {
        lock.lock(); defer { lock.unlock() }
        supported = canDetach
    }

    func associate(_ state: Bool) -> CGError {
        lock.lock(); defer { lock.unlock() }
        if !supported { return .failure }
        connected = state
        if state { connects += 1 }
        return .success
    }
}
let mouse = SimulatedMouse()
struct CGEvent {
    let location: CGPoint
    init?(source: Int?) { location = mouse.read().location }
}
@discardableResult func CGWarpMouseCursorPosition(_ point: CGPoint) -> CGError {
    mouse.position(point)
    return .success
}
@discardableResult func CGAssociateMouseAndMouseCursorPosition(_ connected: Int) -> CGError {
    mouse.associate(connected != 0)
}
@main struct CursorPinChecks {
    static func main() {
        func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
        let controller = CursorPin()
        let origin = mouse.read().location
        controller.hold(frameTime: now())
        precondition(!mouse.read().connected)
        mouse.position(CGPoint(x: origin.x + 3, y: origin.y + 4))
        controller.hold(frameTime: now())
        precondition(mouse.read().location == origin)
        controller.suppressed(press: true)
        let result = controller.release()!
        precondition(result.peak == 5 && result.preventedClicks == 1 && !result.failed)
        precondition(mouse.read().connected && mouse.read().reconnects == 1)
        precondition(controller.release() == nil && mouse.read().reconnects == 1)

        controller.hold(frameTime: now() - 0.3)
        precondition(mouse.read().connected)
        controller.hold(frameTime: now())
        precondition(!mouse.read().connected)
        Thread.sleep(forTimeInterval: 0.28)
        precondition(mouse.read().connected && mouse.read().reconnects == 2, "lost lift")
        precondition(controller.release() == nil)

        mouse.setSupport(false)
        controller.hold(frameTime: now())
        mouse.position(.zero)
        Thread.sleep(forTimeInterval: 0.04)
        precondition(mouse.read().location == origin, "background drift")
        precondition((controller.release()?.peak ?? 0) > 300)
        precondition(mouse.read().reconnects == 2)
        print("PASS · cursor correction, fallback, balanced reconnect, lost-lift recovery")
    }
}
