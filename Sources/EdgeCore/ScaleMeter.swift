/// Experimental force estimate for one continuous contact. Values are approximate grams.
public struct ScaleMeter: Sendable {
    public enum Phase: Equatable, Sendable {
        case waiting, zeroing, ready, settling, stable, multiple, invalid, overload
    }

    public private(set) var phase: Phase = .waiting
    public private(set) var grams: Double?
    public private(set) var held: Double?
    public private(set) var zero: Double?

    private var path: Int?
    private var lastTime: Double?
    private var missingSince: Double?
    private var lastStable: Double?
    private var samples: [(time: Double, pressure: Double)] = []

    public init() {}

    public mutating func reset() { self = Self() }

    public mutating func tare() {
        samples.removeAll(keepingCapacity: true)
        zero = nil
        grams = nil
        held = nil
        lastStable = nil
        missingSince = nil
        phase = path == nil ? .waiting : .zeroing
    }

    public mutating func expire(at time: Double) {
        guard let lastTime else { return }
        if !time.isFinite || time < lastTime || time >= lastTime + 0.30 { reset() }
    }

    public mutating func feed(count: Int, path: Int, pressure: Double, time: Double) {
        guard time.isFinite, time >= 0, time >= (lastTime ?? 0), count >= 0 else {
            reset()
            phase = .invalid
            return
        }
        expire(at: time)
        if count == 0 {
            let result = lastStable ?? held
            reset()
            held = result
            return
        }
        if count > 1 {
            reset()
            lastTime = time
            phase = .multiple
            return
        }
        if self.path != path {
            self.path = path
            tare()
        }
        lastTime = time
        guard pressure.isFinite, pressure >= 0 else {
            tare()
            phase = .invalid
            return
        }

        // Hide a bad frame immediately. A brief dropout need not lose the tare.
        let expired = missingSince.map { time >= $0 + 0.20 } ?? false
        if expired, !samples.isEmpty {
            let since = missingSince
            tare()
            missingSince = since
        }
        if pressure == 0 || pressure > 200 {
            grams = nil
            if missingSince == nil { missingSince = time }
            if pressure > 200 {
                phase = .overload
            } else if expired {
                phase = .invalid
            } else {
                phase = zero == nil ? .zeroing : .settling
            }
            return
        }
        missingSince = nil

        // A bad frame between two sparse valid ones cannot bridge a stale window.
        if let last = samples.last, time >= last.time + 0.30 { tare() }

        // Keep a bounded window even if the source repeats timestamps.
        if let last = samples.last, time - last.time < 0.003 { return }
        let cutoff = time - (zero == nil ? 0.60 : 0.50) + 1e-8
        samples.append((time, pressure))
        while samples.count > 1 && samples[1].time <= cutoff { samples.removeFirst() }

        // A short median tracks load changes. Check the longer window separately
        // so an isolated spike cannot move a settled reading or spoil the tare.
        let recent = samples.suffix(5).map(\.pressure).sorted()
        let live = recent[recent.count / 2]
        let stable = stablePressure(cutoff: cutoff, live: live)
        guard let zero else {
            phase = .zeroing
            if let stable, stable < 40, live < 40 {
                self.zero = stable
                grams = 0
                phase = .ready
            }
            return
        }
        let net = (stable ?? live) - zero
        if net < 1 {
            grams = 0
            phase = .ready
        } else {
            grams = net
            phase = stable == nil ? .settling : .stable
            if stable != nil { lastStable = net }
        }
    }

    private func stablePressure(cutoff: Double, live: Double) -> Double? {
        guard samples.count >= 8, samples[0].time <= cutoff else { return nil }
        let values = samples.map(\.pressure).sorted()
        let trim = max(1, values.count / 10)
        let center = values[values.count / 2]
        guard values[values.count - 1 - trim] - values[trim] <= 2,
              abs(live - center) <= 1.5 else { return nil }
        return center
    }
}
