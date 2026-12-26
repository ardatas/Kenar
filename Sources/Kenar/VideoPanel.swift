import SwiftUI
import EdgeCore

struct VideoPanel: View {
    @ObservedObject var model: Session
    @ObservedObject var video: VideoControl
    @State private var safariTab = true

    private var hint: String {
        if model.mode == .paused || model.suspended { return "Resume gestures to try the demo." }
        if !model.pointerReady || !model.wantsPointer { return "Enable pointer protection first." }
        if model.mode == .practice { return "Select Active for browser control." }
        if let message = video.lastCommand { return "Last video action · " + message }
        return "Try the selected edge here."
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TypeTabs(labels: ["Safari", "Chrome"], selected: safariTab ? 0 : 1) { safariTab = $0 == 0 }
            HStack(spacing: 8) {
                let enabled = safariTab ? video.safari : video.chrome
                Image(systemName: enabled ? "checkmark.circle" : "circle.dotted")
                    .foregroundStyle(enabled ? Color.good : Color.soft)
                Text(safariTab ? video.safariStatus : video.chromeStatus)
                    .font(.boldRoman(15.5)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if enabled {
                    Button("Disconnect") {
                        if safariTab { video.disconnectSafari() } else { video.disconnectChrome() }
                    }
                } else if safariTab {
                    Button("Connect Safari") { video.connectSafari() }
                        .buttonStyle(.borderedProminent).disabled(video.pending)
                } else {
                    Button("Prepare extension") { video.prepareChrome() }
                }
            }.controlSize(.large)
            Group {
                if safariTab {
                    Text("In Safari → Settings → Advanced, show web developer features. Under Developer, allow JavaScript from Apple Events. This also lets other apps with Safari automation access run scripts on pages.")
                } else {
                    Text("Prepare the local host and extension. Under Extensions in Chrome, enable Developer mode and load the Timeline folder unpacked. YouTube works automatically. Click the extension for a lecture tab.")
                }
            }.font(.roman(15.5)).foregroundStyle(Color.soft)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var demo: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Practice").font(.boldRoman(19))
                Text(model.demoBoost ? "2×" : "1×").font(.boldRoman(19))
                    .foregroundStyle(model.demoBoost ? Color.good : Color.soft)
                Spacer()
                Text(String(format: "%02d:%02d", model.demoSeconds / 60, model.demoSeconds % 60))
                    .font(.boldRoman(19)).foregroundStyle(Color.wave)
                Text("/ 03:00").foregroundStyle(Color.soft)
            }
            GeometryReader { geo in
                let length = max(0, geo.size.width - 12) * CGFloat(model.demoSeconds) / 180
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.rule.opacity(0.52)).frame(height: 4)
                    Capsule().fill(Color.wave).frame(width: length + 6, height: 4)
                    Circle().fill(Color.wave).frame(width: 12, height: 12).offset(x: length)
                }.frame(height: 15)
            }.frame(height: 15).accessibilityHidden(true)
            Text("Slide slowly for 1 s steps, faster for 5 or 10 s. Hold a \(video.side == .top ? "top" : "bottom") corner still for 2× while playing. Lift to restore speed.")
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 3) {
                HStack(spacing: 12) {
                    Image(systemName: "play.rectangle").font(.system(size: 24)).foregroundStyle(Color.wave)
                    Text("Smart Timeline").font(.boldRoman(27))
                    Spacer()
                    Text("Video").font(.italicRoman(17)).foregroundStyle(Color.soft)
                }.padding(.bottom, 7)
                Rule(color: .ink, weight: 1.15)
                Rule(color: .ink, weight: 0.5)
            }
            connection
            Rule()
            HStack {
                Text("Video edge").font(.boldRoman(18))
                Spacer()
                TypeTabs(labels: ["Bottom", "Top"], selected: video.side == .bottom ? 0 : 1) { index in
                    video.choose(index == 0 ? .bottom : .top)
                }.frame(width: 203)
            }
            HStack(spacing: 12) {
                Image(systemName: "play.rectangle.fill").foregroundStyle(Color.wave).font(.system(size: 21))
                Text("Wait for this menu bar icon before swiping in the browser. Otherwise your usual edge action runs.")
                    .font(.roman(15.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rule()
            demo
            Rule(color: .ink)
            HStack {
                Text(hint).font(.italicRoman(16)).foregroundStyle(Color.soft)
                Spacer()
                Button("Done") { model.closeVideo() }.keyboardShortcut(.cancelAction).controlSize(.large)
            }
        }
        .font(.roman(16)).foregroundStyle(Color.ink).tint(.wave)
        .padding(24).frame(width: 466)
        .background(Color.paper).environment(\.colorScheme, .light)
    }
}
