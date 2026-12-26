import Foundation
import ObjectiveC

/// Optional CoreBrightness features. Never change auto-brightness, dimming,
/// the Night Shift schedule or the selected colour temperature.
enum Lighting {
    private static let driver: Driver = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",
                     RTLD_LOCAL | RTLD_LAZY) != nil else { return Driver() }
        func client(_ name: String) -> NSObject? {
            guard let cls = NSClassFromString(name) as? NSObject.Type else { return nil }
            return cls.init()
        }
        return Driver(keyboard: client("KeyboardBrightnessClient"), night: client("CBBlueLightClient"))
    }()

    static func keyboard() -> Double? { driver.keyboard() }
    static func setKeyboard(_ level: Double) -> Bool { driver.setKeyboard(level) }
    static func nightShift() -> Bool? { driver.nightShift() }
    static func toggleNightShift() -> Bool? { driver.toggleNightShift() }

    // All access to the private clients and cached keyboard ID is serialized.
    final class Driver: @unchecked Sendable {
        private let lock = NSLock()
        private let keys: NSObject?
        private let night: NSObject?
        private var keyboardID: UInt64?

        init(keyboard: NSObject? = nil, night: NSObject? = nil) {
            keys = keyboard
            self.night = night
        }

        // Match the complete 64-bit Objective-C signature before casting any IMP.
        // Unsupported OS layouts must fail closed, especially for the status buffer.
        private func resolve<T>(_ object: NSObject, _ selector: Selector, _ signature: String,
                                _: T.Type) -> T? {
            guard let method = class_getInstanceMethod(type(of: object), selector),
                  let encoding = method_getTypeEncoding(method),
                  String(cString: encoding) == signature else { return nil }
            return unsafeBitCast(method_getImplementation(method), to: T.self)
        }

        private func builtInID(_ client: NSObject) -> UInt64? {
            typealias CopyIDs = @convention(c) (NSObject, Selector) -> Unmanaged<AnyObject>?
            typealias IsBuiltIn = @convention(c) (NSObject, Selector, UInt64) -> Bool
            let list = NSSelectorFromString("copyKeyboardBacklightIDs")
            let test = NSSelectorFromString("isKeyboardBuiltIn:")
            guard let copy = resolve(client, list, "@16@0:8", CopyIDs.self),
                  let check = resolve(client, test, "B24@0:8Q16", IsBuiltIn.self),
                  let ids = copy(client, list)?.takeRetainedValue() as? [NSNumber] else { return nil }
            return ids.lazy.map(\.uint64Value).first { check(client, test, $0) }
        }

        func keyboard() -> Double? {
            lock.withLock {
                // A fresh lookup at the start of each slide handles wake/reconnect.
                keyboardID = nil
                typealias Read = @convention(c) (NSObject, Selector, UInt64) -> Float
                let selector = NSSelectorFromString("brightnessForKeyboard:")
                guard let keys, let id = builtInID(keys),
                      let read = resolve(keys, selector, "f24@0:8Q16", Read.self) else { return nil }
                let value = read(keys, selector, id)
                guard (0...1).contains(value) else { return nil }
                keyboardID = id
                return Double(value)
            }
        }

        func setKeyboard(_ level: Double) -> Bool {
            lock.withLock {
                typealias Write = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool
                let selector = NSSelectorFromString("setBrightness:forKeyboard:")
                guard (0...1).contains(level), let keys, let id = keyboardID ?? builtInID(keys),
                      let write = resolve(keys, selector, "B28@0:8f16Q20", Write.self) else { return false }
                let ok = write(keys, selector, Float(level), id)
                keyboardID = ok ? id : nil
                return ok
            }
        }

        private func enabled() -> Bool? {
            typealias Read = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
            let selector = NSSelectorFromString("getBlueLightStatus:")
            guard let night, let read = resolve(night, selector,
                "B24@0:8^{?=BBBi{?={?=ii}{?=ii}}QB}16", Read.self) else { return nil }
            // Three flags, mode, two time pairs, disable flags, availability.
            // 'enabled' is byte 1 (not 'active' at byte 0), 'available' is byte 32.
            return withUnsafeTemporaryAllocation(byteCount: 40, alignment: 8) { bytes in
                bytes.initializeMemory(as: UInt8.self, repeating: 0)
                guard let base = bytes.baseAddress, read(night, selector, base),
                      bytes[32] == 1, bytes[1] <= 1 else { return nil }
                return bytes[1] == 1
            }
        }

        func nightShift() -> Bool? { lock.withLock { enabled() } }

        func toggleNightShift() -> Bool? {
            lock.withLock {
                typealias Write = @convention(c) (NSObject, Selector, Bool) -> Bool
                let selector = NSSelectorFromString("setEnabled:")
                guard let night, let current = enabled(),
                      let write = resolve(night, selector, "B20@0:8B16", Write.self),
                      write(night, selector, !current) else { return nil }
                return !current
            }
        }
    }
}
