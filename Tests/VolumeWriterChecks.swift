import Foundation

private final class SimulatedDevice: @unchecked Sendable {
    private let lock = NSLock()
    private var levels = [Double]()
    private var time = 10.0
    var clock: Double { lock.withLock { time } }
    var received: [Double] { lock.withLock { levels } }
    func advance(_ dt: Double) { lock.withLock { time += dt } }
    func write(_ value: Double) { lock.withLock { levels.append(value) } }
}

@main
struct VolumeWriterChecks {
    static func main() {
        let entered = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let device = SimulatedDevice()
        let writer = VolumeWriter(interval: 1, now: { device.clock }) { value in
            device.write(value)
            if device.received.count == 1 {
                entered.signal()
                precondition(resume.wait(timeout: .now()+2) == .success)
            }
            return true
        }
        precondition(writer.submit(0.25))
        precondition(entered.wait(timeout: .now()+2) == .success)
        for i in 1...400 { precondition(writer.submit(Double(i)/500)) }
        precondition(writer.submit(0.321))
        precondition(device.received == [0.25])
        resume.signal()
        precondition(writer.finish())
        precondition(!writer.submit(0.88) && device.received == [0.25, 0.321])

        for cancel in [true, false] {
            let device = SimulatedDevice()
            let writer = VolumeWriter(interval: 1, now: { device.clock }) { value in
                device.write(value)
                entered.signal()
                return true
            }
            precondition(writer.submit(0.50))
            precondition(entered.wait(timeout: .now()+2) == .success)
            precondition(writer.submit(0.62))
            if cancel { writer.cancel() } else { device.advance(0.12) }
            precondition(!writer.finish() && !writer.submit(0.70))
            precondition(device.received == [0.5])
        }
        let reject = VolumeWriter { _ in false }
        precondition(reject.submit(0.3) && !reject.finish() && !reject.submit(0.5))
        for bad in [Double.nan, .infinity, -0.01, 1.01] {
            let invalid = VolumeWriter { _ in fatalError("Invalid level reached output") }
            precondition(!invalid.submit(bad) && !invalid.finish())
        }
        let mute = VolumeWriter { x in x == 0 }
        precondition(mute.submit(0) && mute.finish())
        print("PASS · slow simulated output, latest target, reversal, clean lift, stale writes and failed devices")
    }
}
