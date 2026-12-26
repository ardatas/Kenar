/// Controls the force-only experiment. A force frame can precede its touch
/// classification, so a display tick must never latch a new candidate at once.
public struct DirectWeighing: Sendable {
    public enum Phase: Sendable, Equatable {
        case clear, place, absent, contact, settling, unstable, excessive, stable
    }
    public private(set) var phase: Phase = .clear
    public private(set) var result: Double?
    private var meter = ObjectMeter()
    private var clearUntil: Double
    private var touched: Bool
    private var lastEvent: Double
    private var lastTouch: Double
    private var firstStable: Double?
    private var lastPositive: Double?

    public init(start: Double = 0, touched: Bool = false) {
        clearUntil = start + 0.85
        self.touched = touched
        lastEvent = start
        lastTouch = start
    }

    /// A touch event is a veto, never an input to the mass estimate.
    public mutating func contact(_ down: Bool, time: Double) {
        guard result == nil, time.isFinite, time >= lastEvent else { return }
        lastEvent = time
        if down || touched {
            lastTouch = time
            clearUntil = time + 0.85
            meter.reset()
            firstStable = nil
            lastPositive = nil
            phase = down ? .contact : .clear
        }
        touched = down
    }

    public mutating func force(_ value: Double, time: Double) {
        guard result == nil, time.isFinite, time >= lastEvent else { return }
        lastEvent = time
        guard !touched, time >= clearUntil else { return }
        // One stream, never a synthetic finger. Zero or silence is not a tare.
        meter.feed(count: 1, path: 1, pressure: value, time: time)
        if value.isFinite && value >= 1 { lastPositive = time }
        if meter.phase == .stable {
            if firstStable == nil { firstStable = time }
        } else {
            firstStable = nil
        }
    }

    public mutating func tick(_ now: Double) {
        guard result == nil, now.isFinite, now >= lastEvent else { return }
        if touched {
            if now - lastTouch >= 0.35 { contact(false, time: now) }
            else { phase = .contact }
            return
        }
        guard now >= clearUntil else { phase = .clear; return }
        meter.expire(at: now)
        if meter.phase != .stable { firstStable = nil }
        switch meter.phase {
        case .stable:
            if let firstStable, now - firstStable >= 0.08, let value = meter.value {
                result = value
                phase = .stable
            } else { phase = .settling }
        case .overload: phase = .excessive
        case .settling: phase = .settling
        case .invalid, .lost, .waiting, .multiple:
            if let lastPositive, now - lastPositive < 1 { phase = .unstable }
            else { phase = now - clearUntil >= 4 ? .absent : .place }
        }
    }
}

/// One reference cannot establish accuracy, linearity or a physical zero.
/// This is a relative estimate for similar objects in the same session.
public struct MassReference: Equatable, Sendable {
    public let units: Double
    public let grams: Double
    public init?(units: Double, grams: Double) {
        guard units.isFinite, (1...200).contains(units),
              grams.isFinite, (1...200).contains(grams) else { return nil }
        self.units = units
        self.grams = grams
    }
    public func estimate(_ reading: Double) -> Int? {
        guard reading.isFinite, (1...200).contains(reading) else { return nil }
        let value = reading * grams / units
        guard value >= 1, value <= 200 else { return nil }
        return Int(value.rounded())
    }
}
