import Foundation
import ObjectiveC

// These objects implement only the selectors exercised by the adapter. No
// system clients are instantiated and the machine's lighting is never changed.
private final class FakeKeyboard: NSObject {
    let internalID: UInt64 = 0x1_0000_0007
    var externalOnly = false
    var level: Float = 0.375
    var writable = true
    var writes = 0

    @objc func copyKeyboardBacklightIDs() -> NSArray {
        externalOnly ? [1] : [1, NSNumber(value: internalID)]
    }
    @objc(isKeyboardBuiltIn:) func builtIn(_ id: UInt64) -> Bool { id == internalID }
    @objc(brightnessForKeyboard:) func read(_ id: UInt64) -> Float {
        precondition(id == internalID)
        return level
    }
    @objc(setBrightness:forKeyboard:) func write(_ value: Float, _ id: UInt64) -> Bool {
        precondition(id == internalID)
        writes += 1
        guard writable else { return false }
        level = value
        return true
    }
}

private final class FakeNight: NSObject {
    var enabled = false
    var available = true
    var readable = true
    var writable = true
    var writes = 0

    // Supply the same type encoding as the private status structure without
    // importing a private header or referencing a real CoreBrightness client.
    static func registerReader() {
        let read: @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool = { obj, _, p in
            let fake = obj as! FakeNight
            precondition(Int(bitPattern: p) % 8 == 0)
            p.storeBytes(of: UInt8(fake.enabled ? 0 : 1), as: UInt8.self)
            p.storeBytes(of: UInt8(fake.enabled ? 1 : 0), toByteOffset: 1, as: UInt8.self)
            p.storeBytes(of: UInt8(fake.available ? 1 : 0), toByteOffset: 32, as: UInt8.self)
            return fake.readable
        }
        let selector = NSSelectorFromString("getBlueLightStatus:")
        precondition(class_addMethod(FakeNight.self, selector, unsafeBitCast(read, to: IMP.self),
                                     "B24@0:8^{?=BBBi{?={?=ii}{?=ii}}QB}16"))
    }

    @objc(setEnabled:) func write(_ value: Bool) -> Bool {
        writes += 1
        guard writable else { return false }
        enabled = value
        return true
    }
}

private final class WrongABI: NSObject {
    @objc(getBlueLightStatus:) func read(_ data: UnsafeMutableRawPointer) -> Bool {
        fatalError("Unexpected status buffer layout must be rejected")
    }
    @objc func copyKeyboardBacklightIDs() -> Int {
        fatalError("Incompatible keyboard ID method must be rejected")
    }
}

@main struct LightingChecks {
    static func main() {
        let absent = Lighting.Driver()
        precondition(absent.keyboard() == nil && !absent.setKeyboard(0.5))
        precondition(absent.nightShift() == nil && absent.toggleNightShift() == nil)
        let incompatible = Lighting.Driver(keyboard: WrongABI(), night: WrongABI())
        precondition(incompatible.keyboard() == nil && incompatible.nightShift() == nil)
        FakeNight.registerReader()
        let keyboard = FakeKeyboard(), shift = FakeNight()
        let driver = Lighting.Driver(keyboard: keyboard, night: shift)
        precondition(driver.keyboard() == 0.375)
        for level in [-1, Double.nan, Double.infinity, 1.01] {
            precondition(!driver.setKeyboard(level))
        }
        precondition(keyboard.writes == 0)
        for level in [0.0, 0.25, 1.0] {
            precondition(driver.setKeyboard(level) && driver.keyboard() == level)
        }
        keyboard.writable = false
        precondition(!driver.setKeyboard(0.5) && keyboard.writes == 4)
        keyboard.level = .nan
        precondition(driver.keyboard() == nil)
        keyboard.externalOnly = true
        keyboard.writable = true
        precondition(driver.keyboard() == nil && !driver.setKeyboard(0.5) && keyboard.writes == 4)
        precondition(driver.nightShift() == false && driver.toggleNightShift() == true)
        precondition(driver.nightShift() == true && driver.toggleNightShift() == false)
        shift.available = false
        precondition(driver.toggleNightShift() == nil && shift.writes == 2)
        shift.available = true
        shift.readable = false
        precondition(driver.toggleNightShift() == nil && shift.writes == 2)
        shift.readable = true
        shift.writable = false
        precondition(driver.toggleNightShift() == nil && !shift.enabled && shift.writes == 3)
        print("PASS · simulated keyboard, Night Shift, ABI guards and unavailable devices")
    }
}
