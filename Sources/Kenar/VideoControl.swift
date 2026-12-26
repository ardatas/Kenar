import AppKit
import Combine
import EdgeCore

/// A route is bound to the front process and the specific active video.
struct VideoRoute: Equatable {
    let pid: pid_t
    let safari: Bool
    let target: UUID
}

@MainActor final class VideoControl: ObservableObject {
    static let chromeID = "com.google.Chrome"
    private let defaults: UserDefaults
    private let bridge = TimelineBridge()
    @Published private(set) var side: Side
    @Published private(set) var safari: Bool
    @Published private(set) var chrome: Bool
    @Published private(set) var safariStatus: String
    @Published private(set) var chromeStatus = "Not connected"
    @Published private(set) var pending = false
    @Published private(set) var route: VideoRoute?
    @Published private(set) var lastCommand: String?
    var onRoute: (() -> Void)?
    var onFeedback: ((String, String, Bool) -> Void)?
    var allowed: (() -> Bool)?
    private var running = false
    private var monitor: Task<Void, Never>?
    private var probing = false
    private var nextProbe = 0.0
    private var generation = 0
    private var lastID: UUID?
    private var activeID: UUID?
    private var speedRoute: VideoRoute?
    private var heartbeat: Task<Void, Never>?
    private var offset = 0
    private var pendingSeek = 0
    private var seekFlush: Task<Void, Never>?
    private var nextSeek = 0.0
    private var lastHoldFrame = 0.0

    init(defaults: UserDefaults) {
        self.defaults = defaults
        side = defaults.string(forKey: "timeline.edge") == "top" ? .top : .bottom
        let safariEnabled = defaults.bool(forKey: "timeline.safari")
        safari = safariEnabled
        chrome = defaults.bool(forKey: "timeline.chrome")
        safariStatus = safariEnabled ? "Ready · bring Safari forward" : "Not connected"
    }

    func start() {
        guard !running else { return }
        running = true
        bridge.onChange = { [weak self] in
            guard let self, self.chrome else { return }
            self.chromeStatus = self.bridge.connected ? "Chrome connected" : "Waiting for a video"
            self.poll()
        }
        bridge.onFeedback = { [weak self] id, status in self?.feedback(id, status) }
        if chrome { bridge.start(); chromeStatus = "Waiting for a video" }
        updateMonitor()
    }

    func stop() {
        running = false
        finishGesture()
        monitor?.cancel()
        monitor = nil
        generation &+= 1
        bridge.stop()
        setRoute(nil)
    }

    func choose(_ side: Side) {
        guard self.side != side, side == .top || side == .bottom else { return }
        finishGesture()
        self.side = side
        defaults.set(side.rawValue, forKey: "timeline.edge")
        onRoute?()
    }

    func connectSafari() {
        guard !pending else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: SafariVideo.bundleID)
            .first(where: { !$0.isTerminated && $0.isFinishedLaunching }) else {
            safariStatus = "Open Safari, then try again."
            return
        }
        pending = true
        safariStatus = "Waiting for macOS…"
        SafariVideo.authorize(app.processIdentifier) { [weak self] code in
            guard let self else { return }
            self.pending = false
            self.safari = code == 0
            self.defaults.set(self.safari, forKey: "timeline.safari")
            self.safariStatus = self.safari ? "Ready · bring Safari forward" :
                (code == -1743 ? "Allow Kenar in Privacy & Security → Automation." : "Safari unavailable. Try again.")
            self.updateMonitor()
        }
    }

    func disconnectSafari() {
        safari = false
        defaults.set(false, forKey: "timeline.safari")
        safariStatus = "Not connected"
        updateMonitor()
    }

    func prepareChrome() {
        do {
            try VideoSetup.prepareChrome()
            chrome = true
            defaults.set(true, forKey: "timeline.chrome")
            bridge.start()
            chromeStatus = "Waiting for a video"
            updateMonitor()
            NSWorkspace.shared.activateFileViewerSelecting([VideoSetup.extensionFolder])
        } catch { chromeStatus = "Could not prepare the Chrome extension." }
    }

    func disconnectChrome() {
        chrome = false
        defaults.set(false, forKey: "timeline.chrome")
        updateMonitor()
        bridge.stop()
        chromeStatus = "Not connected"
    }

    private func updateMonitor() {
        generation &+= 1
        nextProbe = 0
        setRoute(nil)
        monitor?.cancel()
        monitor = nil
        guard running, safari || chrome else { return }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                do { try await Task.sleep(for: .milliseconds(520)) } catch { return }
            }
        }
    }

    private func setRoute(_ value: VideoRoute?) {
        guard route != value else { return }
        finishGesture()
        route = value
        onRoute?()
    }

    func focusChanged() {
        generation &+= 1
        nextProbe = 0
        setRoute(nil)
        if running && (safari || chrome) { poll() }
    }

    private func poll() {
        guard running, allowed?() == true,
              let app = NSWorkspace.shared.frontmostApplication, app.isActive, !app.isTerminated else {
            setRoute(nil)
            return
        }
        let pid = app.processIdentifier
        if chrome && app.bundleIdentifier == Self.chromeID {
            setRoute(bridge.target.map { VideoRoute(pid: pid, safari: false, target: $0) })
            return
        }
        guard safari && app.bundleIdentifier == SafariVideo.bundleID else { setRoute(nil); return }
        guard !probing, ProcessInfo.processInfo.systemUptime >= nextProbe else { return }
        let stamp = generation
        probing = true
        SafariVideo.run("probe", pid: pid) { [weak self] reply in
            guard let self else { return }
            self.probing = false
            guard stamp == self.generation, self.running, self.safari, self.allowed?() == true,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            if let target = UUID(uuidString: reply) {
                if self.safariStatus != "Video detected" { self.safariStatus = "Video detected" }
                self.setRoute(VideoRoute(pid: pid, safari: true, target: target))
            } else {
                let message: String
                switch reply {
                case "denied": message = "Allow Kenar in Privacy & Security → Automation."
                case "blocked": message = "Check Safari’s Apple Events setting."
                case "unavailable": message = "Safari controls unavailable"
                default: message = "Waiting for a video"
                }
                if self.safariStatus != message { self.safariStatus = message }
                self.setRoute(nil)
                if reply == "blocked" || reply == "denied" {
                    self.nextProbe = ProcessInfo.processInfo.systemUptime + 4
                }
            }
        }
    }

    func begin() {
        finishGesture()
        let id = UUID()
        activeID = id
        lastID = id
        offset = 0
        nextSeek = 0
    }

    func keepAlive(at time: Double) { lastHoldFrame = time }

    func handle(_ action: Timeline.Event) {
        if action == .restore { finishGesture(); return }
        guard let id = activeID, let route, allowed?() == true,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == route.pid else { return }
        switch action {
        case .idle, .restore: break
        case .seek(let seconds):
            offset += seconds
            pendingSeek += seconds
            if ProcessInfo.processInfo.systemUptime >= nextSeek { flush() }
            else if seekFlush == nil {
                seekFlush = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
                    if self?.activeID == id { self?.flush() }
                }
            }
        case .boost:
            speedRoute = route
            send("boost", to: route, id: id)
            heartbeat = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                    guard let self, self.activeID == id, self.speedRoute == route else { return }
                    let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
                    guard now - self.lastHoldFrame <= 0.24, self.allowed?() == true,
                          NSWorkspace.shared.frontmostApplication?.processIdentifier == route.pid else {
                        self.finishGesture()
                        return
                    }
                    self.send("pulse", to: route, id: id)
                }
            }
        }
    }

    private func flush() {
        seekFlush?.cancel()
        seekFlush = nil
        let delta = pendingSeek
        pendingSeek = 0
        guard delta != 0, let id = activeID, let route, allowed?() == true,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == route.pid else { return }
        nextSeek = ProcessInfo.processInfo.systemUptime + 0.045
        send("seek", to: route, id: id, seconds: max(-120, min(120, delta)))
    }

    func finishGesture(lifted: Bool = false) {
        if lifted { flush() }
        seekFlush?.cancel()
        seekFlush = nil
        pendingSeek = 0
        heartbeat?.cancel()
        heartbeat = nil
        if let speedRoute, let id = activeID { send("restore", to: speedRoute, id: id) }
        speedRoute = nil
        activeID = nil
    }

    private func send(_ type: String, to destination: VideoRoute, id: UUID, seconds: Int = 0) {
        if destination.safari {
            SafariVideo.run(type, pid: destination.pid, target: destination.target,
                            id: id, seconds: seconds) { [weak self] status in
                if type == "restore" {
                    if status == "ok" && self?.lastID == id { self?.lastCommand = "2× ended" }
                } else if type != "pulse" { self?.feedback(id, status) }
            }
        } else {
            bridge.send(type, target: destination.target, id: id, seconds: seconds)
        }
    }

    private func feedback(_ id: UUID, _ status: String) {
        guard lastID == id, let route, NSWorkspace.shared.frontmostApplication?.processIdentifier == route.pid else { return }
        if status == "ok" {
            let text = speedRoute != nil ? "2× speed" : (offset > 0 ? "+" : "") + String(offset) + " s"
            let symbol = speedRoute != nil ? "speedometer" : (offset < 0 ? "gobackward" : "goforward")
            if offset == 0 && speedRoute == nil { return }
            lastCommand = text
            onFeedback?(symbol, text, false)
        } else {
            let text = status == "paused" ? "Play the video first" :
                (status == "live" ? "Live stream" : "Video unavailable")
            lastCommand = text
            onFeedback?("exclamationmark.triangle", text, true)
            lastID = nil
            finishGesture()
        }
    }
}
