import AppKit
import CoreText
import SwiftUI

@main
struct TypeChecks {
    @MainActor static func main() {
        let directory = URL(fileURLWithPath: "Resources/Fonts", isDirectory: true)
        precondition(Typesetting.register(in: directory), "All three font faces must load")
        let letters = Array("Kenar 0123456789%.,!?/()–—‘’“”ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyzÇĞİÖŞÜçğıöşü".utf16)
        for (face, name) in Typesetting.faces {
            let f = CTFontCreateWithName(name as CFString, 16, nil)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            precondition(CTFontGetGlyphsForCharacters(f, letters, &glyphs, letters.count), face)
        }
        func luminance(_ color: Color) -> Double {
            let value = NSColor(color).usingColorSpace(.sRGB)!
            func linear(_ x: CGFloat) -> Double { x <= 0.04045 ? x/12.92 : pow((x+0.055)/1.055, 2.4) }
            return 0.2126 * linear(value.redComponent) + 0.7152 * linear(value.greenComponent) +
                0.0722 * linear(value.blueComponent)
        }
        let background = luminance(.paper)
        for color in [Color.ink, .soft, .wave, .sun, .violet, .good] {
            precondition((background + 0.05) / (luminance(color) + 0.05) >= 4.5)
        }
        let contrast = (background + 0.05) / (luminance(.ink) + 0.05)
        print(String(format: "PASS · 3 Latin Modern faces, English and Turkish glyphs, 6 color pairs, body contrast %.1f:1", contrast))
    }
}
