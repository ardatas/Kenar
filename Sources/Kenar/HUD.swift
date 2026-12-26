import AppKit
import SwiftUI
import EdgeCore

private struct HUDContent: View {
    let symbol: String
    let tint: Color
    let text: String
    var level: Double?
    var failed = false

    var body: some View {
        let paper = RoundedRectangle(cornerRadius: 5, style: .continuous)
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(tint).frame(width: 24)
            if let level {
                Rectangle().fill(Color.rule)
                    .frame(width: 128, height: 5)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(tint).frame(width: 128 * level)
                    }
                Text(text).font(.boldRoman(18)).monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            } else {
                Text(text)
                    .font(failed ? .roman(17) : .boldRoman(18))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 16).padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(paper.fill(Color.paper))
        .overlay(paper.strokeBorder(Color.ink.opacity(0.8), lineWidth: 1))
    }
}

@MainActor final class LevelHUD {
    private var window: NSPanel?
    private var dismissal: Task<Void, Never>?
    private var host: NSHostingController<HUDContent>?

    func display(_ edge: PadEdge, _ reading: Reading?) {
        let text = reading.map { "\(Int(($0.value * 100).rounded()))%" } ?? edge.name + " can’t be adjusted"
        let view = HUDContent(symbol: edge.icon(reading?.value, muted: reading?.muted == true),
                              tint: edge.tint, text: text, level: reading?.value, failed: reading == nil)
        present(view, delay: 850)
    }

    func shortcut(_ symbol: String, text: String, failed: Bool) {
        let view = HUDContent(symbol: symbol, tint: failed ? .sun : .wave, text: text, failed: failed)
        present(view, delay: failed ? 2600 : 1100)
    }

    private func present(_ view: HUDContent, delay: Int) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let content = host ?? NSHostingController(rootView: view)
        if host != nil { content.rootView = view }
        // Keep level updates constant-sized. Let SwiftUI measure each wrapped
        // message at its actual width, including any extra lines.
        var size = NSSize(width: view.failed ? 340 : 256, height: 52)
        if view.level == nil {
            let proposal = NSSize(width: size.width, height: area.height)
            size.height = ceil(content.sizeThatFits(in: proposal).height)
        }
        if window == nil {
            let frame = NSRect(origin: .zero, size: size)
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .statusBar
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
            content.sizingOptions = []
            panel.contentViewController = content
            host = content
            window = panel
        }
        guard let window else { return }
        let origin = NSPoint(x: round(area.midX - size.width / 2), y: round(area.minY + 68))
        let frame = NSRect(origin: origin, size: size)
        if window.frame != frame { window.setFrame(frame, display: true) }
        if !window.isVisible { window.orderFrontRegardless() }
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            self?.window?.orderOut(nil)
        }
    }

    func hide() {
        dismissal?.cancel()
        if window?.isVisible == true { window?.orderOut(nil) }
    }
}
