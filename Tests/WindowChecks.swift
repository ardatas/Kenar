import CoreGraphics
import EdgeCore

/// Pure geometry and simulated AX move/resize steps. No NSWorkspace, screen
/// enumeration, AX calls, or permission checks are made by this executable.
@main struct WindowChecks {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ why: String, line: Int = #line) {
            guard condition else { fatalError("Line \(line): \(why)") }
            count += 1
        }
        let primary = WindowScreen(id: 1, cocoaFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                   cocoaVisible: CGRect(x: 0, y: 54, width: 1440, height: 822),
                                   primaryMaxY: 900)!
        let left = WindowScreen(id: 2, cocoaFrame: CGRect(x: -1600, y: -100, width: 1600, height: 900),
                                cocoaVisible: CGRect(x: -1541, y: -100, width: 1541, height: 872),
                                primaryMaxY: 900)!
        let upper = WindowScreen(id: 3, cocoaFrame: CGRect(x: 0, y: 900, width: 1200, height: 800),
                                 cocoaVisible: CGRect(x: 0, y: 900, width: 1200, height: 778),
                                 primaryMaxY: 900)!
        let screens = [primary, left, upper]
        check(primary.visible == CGRect(x: 0, y: 24, width: 1440, height: 822), "menu and Dock")
        check(left.visible == CGRect(x: -1541, y: 128, width: 1541, height: 872), "left Dock and offset")
        check(upper.visible == CGRect(x: 0, y: -778, width: 1200, height: 778), "upper screen")
        let current = CGRect(x: 120, y: 125, width: 550, height: 400)
        check(WindowScreen.owner(of: current, among: screens) == primary, "origin monitor")
        check(WindowScreen.owner(of: CGRect(x: -630, y: 160, width: 800, height: 240), among: screens) == left,
              "largest area, independent of order")
        check(WindowScreen.owner(of: CGRect(x: 40, y: -490, width: 900, height: 700), among: screens) == upper,
              "largest area above")
        let tie = CGRect(x: -300, y: 150, width: 600, height: 220)
        check(WindowScreen.owner(of: tie, among: screens) == nil, "no guessing half on two displays")
        check(WindowScreen.owner(of: current, among: []) == nil, "missing screen")
        check(WindowScreen.owner(of: .zero, among: screens) == nil, "empty window")
        check(WindowScreen.owner(of: .null, among: screens) == nil, "null window")
        check(WindowScreen.owner(of: .infinite, among: screens) == nil, "infinite window")
        check(WindowScreen.owner(of: current.offsetBy(dx: 8000, dy: 0), among: screens) == nil, "detached display")
        check(WindowScreen.owner(of: CGRect(x: 1, y: 5, width: -140, height: 300), among: screens) == nil,
              "malformed negative width")
        check(WindowScreen(id: 7, cocoaFrame: .zero, cocoaVisible: .zero, primaryMaxY: 900) == nil, "bad NSScreen")
        check(WindowScreen(id: 7, cocoaFrame: current, cocoaVisible: current, primaryMaxY: .nan) == nil,
              "bad reference origin")
        for screen in screens {
            let first = WindowLayout.left.target(for: current, on: screen)!
            let second = WindowLayout.right.target(for: current, on: screen)!
            check(first.union(second) == screen.visible && first.maxX == second.minX, "no gap")
            check(abs(first.width - second.width) <= 1, "odd split")
            check(WindowLayout.maximize.target(for: current, on: screen) == screen.visible, "usable area")
            let centered = WindowLayout.center.target(for: current, on: screen)!
            check(centered.size == current.size && abs(centered.midX - screen.visible.midX) <= 0.5 &&
                  abs(centered.midY - screen.visible.midY) <= 0.5, "center preserving size")
            check(WindowLayout.center.target(for: CGRect(x: 0, y: 0, width: 8000, height: 7000),
                                              on: screen) == screen.visible, "fit oversized window")
            check(WindowLayout.restore.target(for: centered, on: screen) == nil, "missing previous placement")
            check(WindowLayout.restore.target(for: centered, on: screen, original: first) == first, "exact restore")
            check(WindowLayout.restore.target(for: first, on: screen, original: .null) == nil, "reject null restore")
            for target in [first, second, centered, screen.visible] {
                var mock = current
                for step in WindowStep.plan(from: current, to: target) {
                    switch step {
                    case .move(let origin): mock.origin = origin
                    case .resize(let size): mock.size = size
                    }
                }
                check(mock == target, "simulated AX plan reaches its target")
            }
        }
        check(WindowLayout.restore.target(for: current, on: primary, original: upper.visible) == nil,
              "restore cannot vanish offscreen")
        check(WindowStep.plan(from: current, to: current).isEmpty, "no redundant calls")
        check(WindowStep.plan(from: current, to: current.offsetBy(dx: 10, dy: 10)).count == 1, "move only")
        let mixed = CGRect(x: 10, y: 15, width: 440, height: 700)
        check(WindowStep.plan(from: current, to: mixed) ==
              [.resize(CGSize(width: 440, height: 400)), .move(mixed.origin), .resize(mixed.size)],
              "shrink, move, expand")
        let odd = WindowScreen(id: 4, cocoaFrame: CGRect(x: 1440, y: -11, width: 1031, height: 751),
                               cocoaVisible: CGRect(x: 1440, y: 1, width: 1031, height: 711),
                               primaryMaxY: 900)!
        let allScreens = [odd, primary, upper, left]
        for screen in allScreens {
            func frame(_ layout: WindowLayout) -> CGRect {
                layout.target(for: current, on: screen)!
            }
            let top = frame(.top), bottom = frame(.bottom)
            let tl = frame(.topLeft), tr = frame(.topRight)
            let bl = frame(.bottomLeft), br = frame(.bottomRight)
            check(top.minY == screen.visible.minY && bottom.maxY == screen.visible.maxY, "AX top to bottom")
            check(top.maxY == bottom.minY && top.union(bottom) == screen.visible, "stack without gaps")
            check(abs(top.height - bottom.height) <= 1, "odd height distribution")
            check(tl.union(tr) == top && bl.union(br) == bottom, "quarter rows")
            check(tl.union(bl) == frame(.left) && tr.union(br) == frame(.right), "quarter columns")
            check(tl.maxX == tr.minX && bl.maxX == br.minX && tl.maxY == bl.minY, "no overlaps")
            for vertical in [true, false] {
                for swap in [true, false] {
                    let (front, next) = WindowLayout.pair(vertical: vertical, swap: swap)
                    check(frame(front).union(frame(next)) == screen.visible, "paired halves fit usable display")
                    let expected: WindowLayout = vertical ? (swap ? .bottom : .top) : (swap ? .right : .left)
                    check(front == expected && front != next, "front assigned to requested half")
                }
            }
        }
        check(left.next(in: allScreens) == upper, "sort by x then y")
        check(upper.next(in: allScreens) == primary, "same x goes top to bottom")
        check(primary.next(in: allScreens) == odd, "next right display")
        check(odd.next(in: allScreens) == left, "wrap after rightmost display")
        check(primary.next(in: [primary]) == nil, "single display")
        check(primary.next(in: [odd, left]) == nil, "source disconnected")
        let mirror = WindowScreen(id: 5, cocoaFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                  cocoaVisible: CGRect(x: 0, y: 54, width: 1440, height: 822),
                                  primaryMaxY: 900)!
        check(primary.next(in: [mirror, primary]) == nil, "ignore identical mirrored frame")
        check(WindowLayout.nextDisplay.target(for: current, on: primary, displays: [primary]) == nil,
              "do not move without a destination")
        check(WindowLayout.nextDisplay.target(for: primary.visible, on: primary, displays: allScreens) == odd.visible,
              "maximized occupies next visible frame")
        let aligned = CGRect(x: primary.visible.maxX - 750, y: primary.visible.minY, width: 750, height: 490)
        let moved = WindowLayout.nextDisplay.target(for: aligned, on: primary, displays: allScreens)!
        check(moved.size == aligned.size && moved.maxX == odd.visible.maxX && moved.minY == odd.visible.minY,
              "top right alignment preserved")
        let large = CGRect(x: -30, y: 4, width: 1220, height: 800)
        check(WindowLayout.nextDisplay.target(for: large, on: primary, displays: allScreens) == odd.visible,
              "fit smaller workspace")
        let offLeft = current.offsetBy(dx: -200, dy: 0)
        check(WindowLayout.nextDisplay.target(for: offLeft, on: primary, displays: allScreens)?.minX ==
              odd.visible.minX, "clamp partly offscreen origin")

        func row(_ number: UInt32, _ pid: Int32, _ bounds: CGRect) -> WindowCandidate {
            WindowCandidate(id: number, pid: pid, frame: bounds, layer: 0, alpha: 1, visible: true)!
        }
        let front = row(10, 11, current)
        let sibling = row(11, 11, current.offsetBy(dx: 120, dy: 20))
        let secondSibling = row(12, 11, current.offsetBy(dx: -10, dy: 30))
        let previous = row(13, 12, current)
        let unrelated = row(14, 14, current)
        let remote = row(15, 11, upper.visible)
        let ambiguous = row(16, 11, sibling.frame.offsetBy(dx: 1, dy: 1))
        func partners(_ entries: [WindowCandidate], previousPID: Int32? = 12) -> [WindowCandidate] {
            WindowCandidate.partners(in: entries, frontPID: front.pid, front: front.frame,
                                      previousPID: previousPID, screens: screens)
        }
        check(partners([front, unrelated, previous, remote, secondSibling, sibling]) ==
              [secondSibling, sibling, previous], "prefer same app and preserve stacking order")
        check(partners([front, unrelated, remote, previous]) == [previous], "prior app on same display")
        check(partners([front, unrelated, remote, previous], previousPID: nil).isEmpty,
              "no guess when previous app unavailable")
        check(partners([front, sibling, ambiguous, previous]) == [previous], "duplicate sibling bounds rejected")
        check(partners([front, row(17, 11, current), previous]).isEmpty, "duplicate focused bounds rejected")
        check(partners([front, row(18, 12, upper.visible), previous]).isEmpty,
              "never move a different previous-app window from behind its front window")
        check(partners([previous, front, sibling]) == [sibling], "ignore windows above focus")
        check(partners([previous, secondSibling]).isEmpty, "missing or changed focus")
        check(partners([front, sibling, secondSibling], previousPID: 11) == [sibling, secondSibling],
              "same previous owner not duplicated")
        check(sibling.uniqueIndex(in: [current, sibling.frame]) == 1, "match AX by bounds")
        check(sibling.uniqueIndex(in: [ambiguous.frame, sibling.frame]) == nil, "ambiguous AX match")
        check(sibling.uniqueIndex(in: [current]) == nil, "missing AX match")
        check(WindowCandidate(id: 1, pid: 7, frame: current, layer: 1, alpha: 1, visible: true) == nil,
              "exclude floating overlays")
        check(WindowCandidate(id: 1, pid: 7, frame: current, layer: 0, alpha: 0, visible: true) == nil,
              "exclude transparent windows")
        check(WindowCandidate(id: 1, pid: 7, frame: current, layer: 0, alpha: 1, visible: false) == nil,
              "exclude off-space windows")
        check(WindowCandidate(id: 1, pid: 0, frame: current, layer: 0, alpha: 1, visible: true) == nil,
              "exclude unknown owner")

        for failing in [-1, 0, 1] {
            var actual = [front.frame, sibling.frame]
            let originals = actual
            let requested = [WindowLayout.left.target(for: front.frame, on: primary)!,
                             WindowLayout.right.target(for: sibling.frame, on: primary)!]
            var attempts: [Int] = [], undos: [Int] = []
            let result = WindowPairResult.run { index in
                attempts.append(index)
                actual[index] = requested[index] // A failed step may still have moved its window.
                return index != failing
            } undo: { index in
                undos.append(index)
                actual[index] = originals[index]
                return true
            }
            check(attempts == (failing == 0 ? [0] : [0, 1]), "stop on first failure")
            check(undos == (failing == -1 ? [] : failing == 0 ? [0] : [1, 0]), "reverse undo sequence")
            check(result == (failing == -1 ? .applied : .reverted), "pair outcome")
            check(actual == (failing == -1 ? requested : originals), "restored exact originals")
        }
        var rollback: [Int] = []
        let partial = WindowPairResult.run(place: { $0 == 0 }, undo: { rollback.append($0); return $0 == 0 })
        check(partial == .incomplete && rollback == [1, 0], "still undo first if second cannot revert")
        print("PASS · \(count) window geometry and simulated placement checks")
    }
}
