public enum Mode: Int, Sendable, CaseIterable {
    case paused, practice, live
}

/// A starting value is sampled once per gesture. Remember its device ID to
/// avoid transferring an old level to newly connected headphones mid-swipe.
public struct Reading: Sendable, Equatable {
    public let device: UInt32
    public var value: Double
    public var muted: Bool
    public init(device: UInt32, value: Double, muted: Bool = false) {
        self.device = device
        self.value = value
        self.muted = muted
    }
}

public protocol Controls {
    func read(_ edge: PadEdge) -> Reading?
    func apply(_ value: Double, edge: PadEdge, device: UInt32) -> Bool
}

public enum Update: Equatable, Sendable {
    case idle
    case command(PadEdge, EdgeDirection)
    case display(PadEdge, Reading, previous: Double)
    case unavailable(PadEdge)
    case finished
}

public struct Adjustment: Sendable {
    private var recognizer = Recognizer()
    private var level: Level?
    private var device: Reading?
    private var activeMode: Mode?
    public private(set) var tracking: PadEdge?
    public private(set) var adjusting = false
    public private(set) var holdingAfterFailure = false

    public init() {}

    public mutating func retainVerticalLevel() -> Bool {
        tracking != nil && recognizer.retainVerticalLevel()
    }

    public mutating func stop() {
        _ = recognizer.cancel()
        clear()
    }

    private mutating func clear() {
        tracking = nil
        device = nil
        level = nil
        activeMode = nil
        adjusting = false
        holdingAfterFailure = false
    }

    private mutating func unavailable(_ edge: PadEdge) -> Update {
        // A failed volume operation must not drop the pointer or let the next
        // sample adjust new headphones. Continue recognizing only the end.
        if edge == .right {
            level = nil
            device = nil
            adjusting = false
            holdingAfterFailure = true
        } else {
            stop()
        }
        return .unavailable(edge)
    }

    public mutating func feed(_ sample: Sample, options: Options, mode: Mode,
                              practice: [PadEdge: Double], controls: any Controls) -> Update {
        if mode == .paused || (activeMode != nil && activeMode != mode) {
            stop()
            return .idle
        }
        let edge: PadEdge, delta: Double
        switch recognizer.feed(sample, options: options) {
        case .none:
            return .idle
        case .end:
            clear()
            return .finished
        case .armed(let e):
            tracking = e
            activeMode = mode
            return .idle
        case .command(let channel, let direction):
            tracking = channel
            adjusting = true
            return .command(channel, direction)
        case .begin(let e, let d):
            // A corner can resolve to a different target than the initial candidate.
            tracking = e
            edge = e
            delta = d
            if mode == .practice {
                device = Reading(device: 0, value: practice[e] ?? 0.5)
            } else {
                device = controls.read(e)
            }
            level = device.flatMap { Level(edge: e, value: $0.value) }
            adjusting = true
        case .step(let e, let d):
            guard !holdingAfterFailure else { return .idle }
            edge = e
            delta = d
        }
        guard var level, var device else {
            return unavailable(edge)
        }
        level.move(by: delta)
        self.level = level
        if mode == .live && level.value != device.value {
            guard controls.apply(level.value, edge: edge, device: device.device) else {
                return unavailable(edge)
            }
        }
        let previous = device.value
        device.value = level.value
        self.device = device
        return .display(edge, device, previous: previous)
    }
}
