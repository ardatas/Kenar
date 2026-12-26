import AppKit
import Carbon

/// Only a fixed, bundled video controller and typed, bounded messages are
/// passed to Safari. Never send text from an edit field, a URL or the clipboard.
enum SafariVideo {
    static let bundleID = "com.apple.Safari"
    static let suite: AEEventClass = 0x73667269 // sfri
    static let command: AEEventID = 0x646f6a73 // dojs
    static let source: String? = {
        guard let url = Bundle.main.url(forResource: "SafariVideo", withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }()
    private static let work = DispatchQueue(label: "dev.egemenbaha.Kenar.safari", qos: .userInitiated)

    static func authorize(_ pid: pid_t, completion: @escaping @MainActor @Sendable (OSStatus) -> Void) {
        work.async {
            let address = NSAppleEventDescriptor(processIdentifier: pid)
            let result = AEDeterminePermissionToAutomateTarget(address.aeDesc, suite, command, true)
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func payload(_ kind: String, target: UUID?, id: UUID?, seconds: Int) -> String? {
        guard ["seek", "boost", "pulse", "restore", "probe"].contains(kind),
              (-120...120).contains(seconds), (kind == "seek") == (seconds != 0),
              kind == "probe" ? (target == nil && id == nil) : (target != nil && id != nil) else { return nil }
        let message: [String:Any] = ["type": kind, "target": target?.uuidString.lowercased() ?? "",
                                     "id": id?.uuidString.lowercased() ?? "", "seconds": seconds]
        guard let bytes = try? JSONSerialization.data(withJSONObject: message) else { return nil }
        return String(data: bytes, encoding: .utf8)
    }

    @MainActor static func run(_ kind: String, pid: pid_t, target: UUID? = nil, id: UUID? = nil, seconds: Int = 0,
                    completion: @escaping @MainActor @Sendable (String) -> Void) {
        guard let script = source, let input = payload(kind, target: target, id: id, seconds: seconds)
        else { completion("unavailable"); return }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.24
        work.async {
            let result: String = autoreleasepool {
                guard ProcessInfo.processInfo.systemUptime <= deadline,
                      let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                      app.bundleIdentifier == bundleID, app.isActive, !app.isHidden else { return "changed" }
                let destination = NSAppleEventDescriptor(processIdentifier: pid)
                let event = NSAppleEventDescriptor(eventClass: suite, eventID: command,
                    targetDescriptor: destination, returnID: AEReturnID(kAutoGenerateReturnID),
                    transactionID: AETransactionID(kAnyTransactionID))
                // Document 1 identifies the active tab of Safari's front window.
                let spec = NSAppleEventDescriptor.record()
                spec.setDescriptor(NSAppleEventDescriptor(typeCode: 0x646f6375), forKeyword: AEKeyword(keyAEDesiredClass))
                spec.setDescriptor(.null(), forKeyword: AEKeyword(keyAEContainer))
                spec.setDescriptor(NSAppleEventDescriptor(enumCode: 0x696e6478), forKeyword: AEKeyword(keyAEKeyForm))
                spec.setDescriptor(NSAppleEventDescriptor(int32: 1), forKeyword: AEKeyword(keyAEKeyData))
                guard let doc = spec.coerce(toDescriptorType: DescType(typeObjectSpecifier)) else { return "unavailable" }
                event.setParam(doc, forKeyword: 0x64636e6d)
                event.setParam(NSAppleEventDescriptor(string: "(" + script + ")(" + input + ")"),
                               forKeyword: AEKeyword(keyDirectObject))
                do {
                    let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.35)
                    let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
                    if code == -1743 || code == -1744 { return "denied" }
                    if code == -1728 || code == -1719 { return "none" }
                    if code != 0 { return "blocked" }
                    guard let result = reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
                          result.utf8.count <= 36 else { return "blocked" }
                    if UUID(uuidString: result) != nil { return result }
                    return ["none","ok","paused","unavailable","changed","live"].contains(result) ? result : "blocked"
                } catch {
                    return (error as NSError).code == -1743 ? "denied" : "blocked"
                }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
