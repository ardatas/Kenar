import Darwin
import Foundation

// The two links use the same small, closed protocol. Never forward a raw
// browser packet, page title, URL or unrecognised key to another process.
private enum Packet {
    case sync, state(UUID?), feedback(UUID, String), command(String, UUID, UUID, Int)
    static let limit = 256
    static var now: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
    static let lifetime = 6.0

    static func allowed(_ type: String, _ seconds: Int) -> Bool {
        if type == "seek" { return seconds != 0 && (-120...120).contains(seconds) }
        return ["boost", "pulse", "restore"].contains(type) && seconds == 0
    }

    init?(_ bytes: Data) {
        // This vocabulary needs neither escaped strings nor nested values.
        // Counting separators also rejects duplicate keys lost by JSONSerialization.
        guard bytes.count <= Self.limit, !bytes.contains(92), !bytes.contains(0),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              bytes.filter({ $0 == 58 }).count == json.count,
              bytes.filter({ $0 == 44 }).count + 1 == json.count,
              let type = json["type"] as? String else { return nil }
        let id = (json["id"] as? String).flatMap(UUID.init(uuidString:))
        let target = json["target"] as? String
        switch type {
        case "sync" where json.count == 1: self = .sync
        case "state" where json.count == 2:
            guard let target else { return nil }
            if target.isEmpty { self = .state(nil) }
            else if let token = UUID(uuidString: target) { self = .state(token) }
            else { return nil }
        case "feedback" where json.count == 3:
            guard let id, let result = json["result"] as? String,
                  ["ok", "paused", "unavailable", "changed", "live"].contains(result) else { return nil }
            self = .feedback(id, result)
        default:
            guard json.count == 4, let id, let target, let token = UUID(uuidString: target),
                  let number = json["seconds"] as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID(),
                  let seconds = Int(number.stringValue), Self.allowed(type, seconds) else { return nil }
            self = .command(type, token, id, seconds)
        }
    }

    func write(to fd: Int32) -> Bool {
        let json: [String: Any]
        switch self {
        case .sync: json = ["type": "sync"]
        case .state(let token): json = ["type": "state", "target": token?.uuidString.lowercased() ?? ""]
        case .feedback(let id, let result):
            json = ["type": "feedback", "id": id.uuidString.lowercased(), "result": result]
        case let .command(type, target, id, seconds):
            guard Self.allowed(type, seconds) else { return false }
            json = ["type": type, "target": target.uuidString.lowercased(),
                    "id": id.uuidString.lowercased(), "seconds": seconds]
        }
        guard let body = try? JSONSerialization.data(withJSONObject: json), body.count <= Self.limit else { return false }
        let size = UInt32(body.count).littleEndian
        var frame = withUnsafeBytes(of: size) { Data($0) }
        frame.append(body)
        // Each frame fits in PIPE_BUF. Drop the connection on backpressure
        // or a short write instead of ever delaying the input event tap.
        return frame.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) == $0.count }
    }
}

private struct Frames {
    private var bytes = Data()

    // nil means EOF, invalid input or a broken transport. Partial reads are normal.
    mutating func receive(_ fd: Int32) -> [Packet]? {
        var buffer = [UInt8](repeating: 0, count: 1024)
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count < 0 && (errno == EAGAIN || errno == EINTR) { return [] }
        guard count > 0 else { return nil }
        bytes.append(contentsOf: buffer.prefix(count))
        var packets: [Packet] = []
        while bytes.count >= 4 {
            let length = bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
            guard (1...Packet.limit).contains(length) else { return nil }
            guard bytes.count >= length + 4 else { break }
            guard let packet = Packet(Data(bytes.dropFirst(4).prefix(length))) else { return nil }
            packets.append(packet)
            bytes.removeFirst(4 + length)
        }
        return packets
    }
}

private enum LocalChannel {
    // Use Darwin's per-user temporary directory, independent of Chrome's TMPDIR.
    static var path: String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard count > 1, count <= buffer.count else { return nil }
        return String(decoding: buffer.prefix(count - 1).map(UInt8.init(bitPattern:)), as: UTF8.self)
            + "kenar-timeline/socket"
    }

    static func nonblocking(_ fd: Int32) -> Bool {
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) == 0
    }

    static func trusted(_ fd: Int32) -> Bool {
        var uid = uid_t(), gid = gid_t(), token = audit_token_t()
        var size = socklen_t(MemoryLayout.size(ofValue: token))
        var peer = [CChar](repeating: 0, count: 4096), own = peer
        // Verify the audit token, not just a reusable PID or a claimed name.
        guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid(),
              getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0,
              proc_pidpath_audittoken(&token, &peer, UInt32(peer.count)) > 0,
              proc_pidpath(getpid(), &own, UInt32(own.count)) > 0, own == peer else { return false }
        return nonblocking(fd) && fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 && fcntl(fd, F_SETNOSIGPIPE, 1) == 0
    }

    static func endpoint(_ path: String, server: Bool) -> Int32 {
        var address = sockaddr_un()
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return -1 }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        let ok = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                let length = socklen_t(addr.pointee.sa_len)
                if server {
                    return fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 && Darwin.bind(fd, addr, length) == 0 &&
                        nonblocking(fd) && listen(fd, 8) == 0
                }
                return nonblocking(fd) && Darwin.connect(fd, addr, length) == 0 && trusted(fd)
            }
        }
        guard ok else { close(fd); return -1 }
        return fd
    }
}

@MainActor final class TimelineBridge {
    private final class Peer {
        var frames = Frames()
        var target: UUID?
        var ready = false
        var seen = Packet.now
        // A gesture reuses its ID for several seek packets. Only seek and
        // boost have success replies, while pulse/restore can report errors.
        var pending: [UUID: (sent: Double, acknowledgements: Int)] = [:]
        let source: DispatchSourceRead
        init(_ source: DispatchSourceRead) { self.source = source }
    }

    private var listener: DispatchSourceRead?
    private var lockFD: Int32 = -1
    private var timer: DispatchSourceTimer?
    private var peers: [Int32: Peer] = [:]
    private(set) var target: UUID?
    private(set) var connected = false
    var onChange: (() -> Void)?
    var onFeedback: ((UUID, String) -> Void)?

    func start() {
        guard listener == nil, let path = LocalChannel.path else { return }
        let directory = (path as NSString).deletingLastPathComponent
        var info = stat()
        guard mkdir(directory, 0o700) == 0 || errno == EEXIST,
              lstat(directory, &info) == 0, info.st_uid == geteuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else { return }
        // Only the lock holder may clear a stale socket after an app crash.
        let lock = open(directory + "/lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { return }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { close(lock); return }
        if lstat(path, &info) == 0 {
            guard info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFSOCK, unlink(path) == 0
            else { close(lock); return }
        }
        let fd = LocalChannel.endpoint(path, server: true)
        guard fd >= 0 else { close(lock); return }
        lockFD = lock
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, self.listener?.handle == UInt(fd) else { return }
            let client = Darwin.accept(fd, nil, nil)
            if client >= 0 { self.attach(client) }
        }
        source.setCancelHandler { close(fd) }
        listener = source
        source.resume()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        if lockFD >= 0 {
            if let path = LocalChannel.path { unlink(path) }
            close(lockFD)
            lockFD = -1
        }
        timer?.cancel()
        timer = nil
        for peer in peers.values { peer.source.cancel() }
        peers.removeAll()
        publish()
    }

    // Takes ownership of an accepted socket. Each Chrome profile has its own host.
    func attach(_ fd: Int32) {
        guard peers.count < 12, LocalChannel.trusted(fd), Packet.sync.write(to: fd) else {
            close(fd)
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        peers[fd] = Peer(source)
        source.setEventHandler { [weak self] in self?.receive(fd) }
        source.setCancelHandler { close(fd) }
        source.resume()
        if timer == nil {
            let clock = DispatchSource.makeTimerSource(queue: .main)
            clock.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(150))
            clock.setEventHandler { [weak self] in self?.heartbeat() }
            timer = clock
            clock.resume()
        }
    }

    private func receive(_ fd: Int32) {
        guard let peer = peers[fd] else { return }
        guard let packets = peer.frames.receive(fd) else { drop(fd); publish(); return }
        for packet in packets {
            guard peers[fd] === peer else { return }
            switch packet {
            case .state(let token):
                peer.ready = true
                peer.seen = Packet.now
                if token != peer.target { peer.pending.removeAll() }
                peer.target = token
            case let .feedback(id, result):
                guard var request = peer.pending[id], Packet.now - request.sent < Packet.lifetime,
                      peer.target != nil, peer.target == target else { continue }
                if result == "ok" {
                    guard request.acknowledgements > 0 else { continue }
                    request.acknowledgements -= 1
                }
                if result != "ok" || request.acknowledgements == 0 { peer.pending[id] = nil }
                else { peer.pending[id] = request }
                onFeedback?(id, result)
            default: drop(fd); publish(); return
            }
        }
        publish()
    }

    private func drop(_ fd: Int32) {
        peers.removeValue(forKey: fd)?.source.cancel()
        if peers.isEmpty { timer?.cancel(); timer = nil }
    }

    private func heartbeat() {
        let now = Packet.now
        for (fd, peer) in peers {
            peer.pending = peer.pending.filter { now - $0.value.sent < Packet.lifetime }
            if now - peer.seen >= Packet.lifetime || !Packet.sync.write(to: fd) { drop(fd) }
        }
        publish()
    }

    private func publish() {
        let ready = peers.values.filter { $0.ready && Packet.now - $0.seen < Packet.lifetime }
        let targets = ready.compactMap(\.target)
        let next = targets.count == 1 ? targets.first : nil
        guard target != next || connected != !ready.isEmpty else { return }
        connected = !ready.isEmpty
        target = next
        onChange?()
    }

    func send(_ type: String, target: UUID, id: UUID, seconds: Int) {
        guard Packet.allowed(type, seconds), target == self.target,
              let (fd, peer) = peers.first(where: { $0.value.target == target }),
              Packet.now - peer.seen < Packet.lifetime else { return }
        guard Packet.command(type, target, id, seconds).write(to: fd) else { drop(fd); publish(); return }
        if peer.pending.count >= 128 { peer.pending.removeAll(keepingCapacity: true) }
        let expected = type == "seek" || type == "boost" ? 1 : 0
        peer.pending[id] = (Packet.now, (peer.pending[id]?.acknowledgements ?? 0) + expected)
    }
}

// Runs only in the Chrome-launched helper. poll() keeps browser input live
// during app restarts and exits promptly on stdin EOF, even without Kenar.
enum ChromeHost {
    static func run() {
        guard let path = LocalChannel.path else { return }
        serve(input: STDIN_FILENO, output: STDOUT_FILENO) {
            LocalChannel.endpoint(path, server: false)
        }
    }

    static func serve(input: Int32, output: Int32, connect: () -> Int32) {
        guard LocalChannel.nonblocking(output), fcntl(output, F_SETNOSIGPIPE, 1) == 0 else { return }
        var browser = Frames(), app = Frames()
        var socket: Int32 = -1, retry = 0.0, lastState = -Double.infinity
        var active: UUID?
        defer { if socket >= 0 { close(socket) } }
        while true {
            let now = Packet.now
            if socket < 0 && now >= retry {
                retry = now + 1
                socket = connect()
                app = Frames()
                if socket >= 0, now - lastState < 2, !Packet.state(active).write(to: socket) {
                    close(socket)
                    socket = -1
                }
            }
            var pollSet = [pollfd(fd: input, events: Int16(POLLIN), revents: 0),
                           pollfd(fd: socket, events: Int16(POLLIN), revents: 0)]
            let count = poll(&pollSet, 2, socket < 0 ? 1000 : -1)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return }
            if pollSet[0].revents != 0 {
                guard let packets = browser.receive(input) else { return }
                for packet in packets {
                    switch packet {
                    case .state(let target): active = target; lastState = Packet.now
                    case .feedback: break
                    default: return
                    }
                    if socket >= 0 && !packet.write(to: socket) { close(socket); socket = -1 }
                }
            }
            guard socket >= 0, pollSet[1].revents != 0 else { continue }
            guard let packets = app.receive(socket) else { close(socket); socket = -1; continue }
            for packet in packets {
                switch packet {
                case .sync: break
                case let .command(_, target, _, _):
                    guard target == active, Packet.now - lastState < Packet.lifetime else { continue }
                default: return
                }
                guard packet.write(to: output) else { return }
            }
        }
    }
}
