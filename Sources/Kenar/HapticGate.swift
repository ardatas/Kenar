import EdgeCore

/// One light tick for the first visible change, then one per five percentage
/// points. A moving reference avoids chatter when a finger rests near a mark.
struct HapticGate {
    private var mark: (edge: PadEdge, percent: Int)?
    private var lastPulse: Double?

    mutating func level(_ edge: PadEdge, from previous: Double, to current: Double,
                        at time: Double) -> Bool {
        guard edge.isLevel, (0...1).contains(previous), (0...1).contains(current),
              time.isFinite else { return false }
        let percent = Int((current * 100).rounded())
        guard percent != Int((previous * 100).rounded()) else { return false }
        if let mark, mark.edge == edge, abs(percent - mark.percent) < 5 { return false }

        // Consume even a skipped mark. Never queue a pulse for later.
        mark = (edge, percent)
        return action(at: time)
    }

    mutating func endLevel() {
        mark = nil
    }

    // Share the cooldown with corner and directional commands across strokes.
    mutating func action(at time: Double) -> Bool {
        guard time.isFinite else { return false }
        if let lastPulse, time < lastPulse + 0.090 { return false }
        lastPulse = time
        return true
    }
}
