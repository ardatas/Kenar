/// Direct force experiment. Both current and held readings use uncalibrated
/// sensor units. The first steady signal is reported without a tare.
public struct ObjectMeter: Sendable {
    public enum Phase: Equatable, Sendable {
        case waiting, settling, stable, multiple, invalid, overload, lost
    }

    public private(set) var phase: Phase = .waiting
    public private(set) var value: Double?
    public private(set) var held: Double?

    private typealias Reading = (time: Double, pressure: Double)
    private var samples: [Reading] = []
    private var candidate: Reading?
    private var path: Int?
    private var lastTime: Double?

    public init() {}

    public mutating func reset() { self = Self() }

    public mutating func expire(at time: Double) {
        guard let lastTime else { return }
        if !time.isFinite || time < lastTime || time >= lastTime + 0.30 {
            reset()
            phase = .lost
        }
    }

    public mutating func feed(count: Int, path: Int, pressure: Double, time: Double) {
        guard count >= 0, time.isFinite, time >= 0, time >= (lastTime ?? 0) else {
            reset()
            phase = .invalid
            return
        }
        expire(at: time)
        if count == 0 {
            guard phase != .waiting && phase != .lost else { return }
            let result = candidate.flatMap { time - $0.time < 0.25 - 1e-8 ? $0.pressure : nil }
            reset()
            held = result
            if result == nil { phase = .lost }
            return
        }

        held = nil
        lastTime = time
        // A second signal or a path change requires a fresh measurement.
        if count > 1 || phase == .multiple || (self.path != nil && self.path != path) {
            reject(.multiple)
            return
        }
        self.path = path
        guard pressure.isFinite, pressure >= 1 else {
            reject(.invalid)
            return
        }
        // Diagnostic ceiling in raw sensor units.
        guard pressure <= 200 else {
            reject(.overload)
            return
        }

        // Repeated timestamps add no evidence. Bound memory even on a bursty source.
        if samples.last?.time == time {
            if samples.last?.pressure == pressure { return }
            reject(.invalid)
            return
        }
        samples.append((time, pressure))
        let cutoff = time - 1.5 + 1e-8
        while samples.count > 512 || (samples.count > 1 && samples[1].time <= cutoff) {
            samples.removeFirst()
        }
        value = estimate(cutoff: cutoff)
        if let value {
            phase = .stable
            candidate = (time, value)
        } else {
            phase = .settling
            // Only a brief drop in pressure immediately before lift can keep a result.
            if let candidate, time >= candidate.time + 0.25 || pressure >= candidate.pressure {
                self.candidate = nil
            }
        }
    }

    private mutating func reject(_ reason: Phase) {
        samples.removeAll(keepingCapacity: true)
        value = nil
        candidate = nil
        phase = reason
    }

    private func estimate(cutoff: Double) -> Double? {
        guard samples.count >= 16, let first = samples.first, first.time <= cutoff else { return nil }
        func mean(_ slice: ArraySlice<Reading>) -> Double {
            first.pressure + slice.reduce(0) { $0 + ($1.pressure - first.pressure) } / Double(slice.count)
        }
        let value = mean(samples[...])
        // Even a very slow, uninterrupted decay can fit inside the noise band.
        var previous = first.pressure
        var rises = 0, falls = 0
        for sample in samples {
            guard abs(sample.pressure - value) <= 1.05 else { return nil }
            if sample.pressure > previous { rises += 1 }
            if sample.pressure < previous { falls += 1 }
            previous = sample.pressure
        }
        if min(rises, falls) == 0 && max(rises, falls) >= 4 { return nil }
        // Compare both ends to reject a trend even with superimposed noise.
        let quarter = samples.count / 4
        let drift = mean(samples.suffix(quarter)) - mean(samples.prefix(quarter))
        return abs(drift) <= 0.30 ? value : nil
    }
}
