import SwiftUI
import CoreText

enum Typesetting {
    static let width: CGFloat = 520
    static let height: CGFloat = 656
    static let faces = [
        ("regular", "LMRoman10-Regular"),
        ("bold", "LMRoman10-Bold"),
        ("italic", "LMRoman10-Italic")
    ]

    // Only the current process sees these fonts. There is no system installation.
    @discardableResult
    static func register(in directory: URL) -> Bool {
        var complete = true
        for (face, name) in faces {
            let url = directory.appendingPathComponent("lmroman10-\(face).otf")
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            let font = CTFontCreateWithName(name as CFString, 16, nil)
            if CTFontCopyPostScriptName(font) as String != name { complete = false }
        }
        return complete
    }

    static let ready: Bool = {
        guard let resources = Bundle.main.resourceURL else { return false }
        return register(in: resources.appendingPathComponent("Fonts"))
    }()
}

extension Font {
    static func roman(_ size: CGFloat) -> Font {
        Typesetting.ready ? .custom("LMRoman10-Regular", fixedSize: size) : .system(size: size, design: .serif)
    }
    static func boldRoman(_ size: CGFloat) -> Font {
        Typesetting.ready ? .custom("LMRoman10-Bold", fixedSize: size) :
            .system(size: size, weight: .bold, design: .serif)
    }
    static func italicRoman(_ size: CGFloat) -> Font {
        Typesetting.ready ? .custom("LMRoman10-Italic", fixedSize: size) : .system(size: size, design: .serif).italic()
    }
}

extension Color {
    static let paper = Color(red: 0.988, green: 0.982, blue: 0.960)
    static let ink = Color(red: 0.085, green: 0.110, blue: 0.145)
    static let soft = Color(red: 0.265, green: 0.300, blue: 0.340)
    static let rule = Color(red: 0.70, green: 0.705, blue: 0.69)
    static let wave = Color(red: 0.075, green: 0.270, blue: 0.45)
    static let sun = Color(red: 0.555, green: 0.236, blue: 0.067)
    static let good = Color(red: 0.047, green: 0.361, blue: 0.25)
    static let violet = Color(red: 0.325, green: 0.230, blue: 0.49)
}

struct Rule: View {
    var color: Color = .rule
    var weight: CGFloat = 0.8
    var body: some View {
        Rectangle().fill(color).frame(height: weight).accessibilityHidden(true)
    }
}

struct TypeTabs: View {
    let labels: [String]
    let selected: Int?
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { i in
                let current = selected == i
                Button {
                    pick(i)
                } label: {
                    Text(labels[i])
                        .font(current ? .boldRoman(16) : .roman(17))
                        .lineLimit(1)
                        .foregroundStyle(current ? Color.paper : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(current ? Color.wave : Color.clear)
                        .contentShape(Rectangle())
                        .overlay(alignment: .leading) {
                            if i > 0 && !current && selected != i - 1 {
                                Rectangle().fill(Color.rule).frame(width: 0.75, height: 18)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
        .background(Color.white.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.ink.opacity(0.40), lineWidth: 0.8)
            .allowsHitTesting(false))
    }
}
