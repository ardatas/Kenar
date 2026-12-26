import Foundation
import Darwin

// socketpair exercises the real socket protocol and peer checks without
// touching a deployed listener, the browser, user defaults or any network.
@main
struct BridgeChecks {
    static func pair(pipeMode: Bool = false) -> (Int32, Int32) {
        var fds: [Int32] = [-1, -1]
        precondition((pipeMode ? pipe(&fds) : socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)) == 0)
        return (fds[0], fds[1])
    }

    static func frame(_ text: String) -> Data {
        let body = Data(text.utf8)
        return withUnsafeBytes(of: UInt32(body.count).littleEndian) { Data($0) } + body
    }

    static func write(_ fd: Int32, _ data: Data) {
        let sent = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        precondition(sent == data.count)
    }

    static func available(_ fd: Int32, ms: Int32 = 0) -> Bool {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&p, 1, ms) == 1
    }

    static func message(_ fd: Int32, ms: Int32 = 1500) -> [String: Any] {
        func read(_ count: Int) -> Data {
            var bytes = Data()
            while bytes.count < count {
                precondition(available(fd, ms: ms), "Missing message")
                var part = [UInt8](repeating: 0, count: count - bytes.count)
                let n = Darwin.read(fd, &part, part.count)
                precondition(n > 0)
                bytes.append(contentsOf: part.prefix(n))
            }
            return bytes
        }
        let count = read(4).withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        precondition((1...256).contains(count))
        return try! JSONSerialization.jsonObject(with: read(count)) as! [String: Any]
    }

    @MainActor static func wait(_ line: Int = #line, until condition: () -> Bool) async {
        for _ in 0..<300 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        fatalError("Bridge condition timed out on line \(line)")
    }

    @MainActor static func main() async {
        let app = TimelineBridge()
        let (source, browser) = pair(pipeMode: true), (output, sink) = pair(pipeMode: true)
        let (fd, helper) = pair(), (replacement, reconnected) = pair()
        let host = Task.detached {
            var pending = [helper, reconnected]
            ChromeHost.serve(input: source, output: sink) { pending.isEmpty ? -1 : pending.removeFirst() }
            close(source)
            close(sink)
        }
        let token = UUID(), other = UUID(), id = UUID()
        let state = frame(#"{"type":"state","target":"\#(token.uuidString)"}"#)
        let empty = frame(#"{"type":"state","target":""}"#)
        let feedback = frame(#"{"type":"feedback","id":"\#(id.uuidString)","result":"ok"}"#)
        var changes = 0, replies: [String] = []
        app.onChange = { changes += 1 }
        app.onFeedback = { ack, value in precondition(ack == id); replies.append(value) }
        precondition(!app.connected && app.target == nil)
        app.attach(fd)
        precondition(message(output)["type"] as? String == "sync")
        write(browser, empty)
        await wait { app.connected && app.target == nil }
        write(browser, state.prefix(2))
        try? await Task.sleep(for: .milliseconds(15))
        precondition(app.target == nil)
        write(browser, state.dropFirst(2) + feedback)
        await wait { app.target == token }
        precondition(replies.isEmpty && changes == 2)

        app.send("seek", target: other, id: id, seconds: 5)
        app.send("seek", target: token, id: id, seconds: 0)
        app.send("seek", target: token, id: id, seconds: Int.min)
        app.send("seek", target: token, id: id, seconds: 121)
        app.send("restore", target: token, id: id, seconds: 1)
        app.send("other", target: token, id: id, seconds: 0)
        let (second, remote) = pair()
        app.attach(second)
        precondition(message(remote)["type"] as? String == "sync")
        write(remote, frame(#"{"type":"state","target":"\#(other.uuidString)"}"#))
        await wait { app.connected && app.target == nil }
        app.send("seek", target: token, id: id, seconds: 2)
        write(remote, empty)
        await wait { app.target == token }
        precondition(!available(output, ms: 40) && !available(remote))
        for (type, seconds) in [("seek", -120), ("seek", 120), ("boost", 0), ("pulse", 0), ("restore", 0)] {
            app.send(type, target: token, id: id, seconds: seconds)
            let json = message(output)
            precondition(json.count == 4 && json["type"] as? String == type && json["seconds"] as? Int == seconds)
            precondition(json["target"] as? String == token.uuidString.lowercased())
            precondition(json["id"] as? String == id.uuidString.lowercased() && !available(remote))
        }
        write(remote, feedback)
        write(browser, feedback + feedback + feedback + feedback)
        await wait { replies.count == 3 }
        precondition(replies == ["ok", "ok", "ok"])
        close(remote)

        // A restart purges old request IDs and asks the browser to refresh.
        app.stop()
        precondition(!app.connected && app.target == nil)
        app.attach(replacement)
        await wait { available(output) }
        precondition(message(output)["type"] as? String == "sync")
        write(browser, state + feedback)
        await wait { app.target == token }
        let prior = changes
        await wait { available(output) }
        precondition(message(output)["type"] as? String == "sync")
        write(browser, state)
        try? await Task.sleep(for: .milliseconds(30))
        precondition(changes == prior && replies.count == 3)
        app.send("seek", target: token, id: id, seconds: 5)
        precondition(message(output)["type"] as? String == "seek")
        write(browser, empty + feedback)
        await wait { app.target == nil }
        precondition(replies.count == 3)
        close(browser)
        await wait { !app.connected && app.target == nil }
        await host.value
        close(output)
        app.stop()

        for invalid in [Data([0, 0, 0, 0]), Data([1, 1, 0, 0]), frame("{"),
                        frame(#"{"type":"state","target":"invalid"}"#),
                        frame(#"{"type":"state","target":"","url":"extra"}"#),
                        frame(#"{"type":"state","target":"","target":""}"#),
                        frame(#"{"type":"feedback","id":"\#(id)","result":"unknown"}"#),
                        frame(#"{"type":"sync"}"#)] {
            let (input, writer) = pair(pipeMode: true), (reader, out) = pair(pipeMode: true)
            let (peer, native) = pair()
            write(writer, invalid)
            close(writer)
            ChromeHost.serve(input: input, output: out) { native }
            precondition(!available(reader))
            var byte: UInt8 = 0
            precondition(Darwin.read(peer, &byte, 1) == 0)
            for descriptor in [input, reader, out, peer] { close(descriptor) }
        }
        print("PASS · native framing, isolated profiles, command bounds, feedback, reconnect and EOF")
    }
}
