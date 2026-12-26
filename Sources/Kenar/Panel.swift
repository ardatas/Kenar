import AppKit
import SwiftUI
import EdgeCore

extension PadEdge {
    var tint: Color {
        switch self {
        case .left: .sun
        case .right, .tracks: .wave
        case .keyboard, .rewrite: .violet
        case .microphone: .sun
        default: .wave
        }
    }
    var name: String {
        switch self {
        case .left: "Brightness"
        case .right: "Volume"
        case .keyboard: "Keyboard"
        case .microphone: "Microphone"
        case .clipboard: "Clipboard"
        case .tracks: "Tracks"
        case .rewrite: "Rewrite"
        case .tileX: "Left / right"
        case .tileY: "Top / bottom"
        case .pairX: "Side by side"
        case .pairY: "Stacked"
        case .tabs: "Tabs"
        case .pages: "Pages"
        case .editor: "Editors"
        case .zoom: "Zoom"
        }
    }
    var fullName: String {
        switch self {
        case .keyboard: "Keyboard light"
        case .clipboard: "Copy / paste"
        case .tracks: "Next / previous track"
        case .rewrite: "Shorten / formalize"
        case .tileX: "Window · left / right"
        case .tileY: "Window · top / bottom"
        case .pairX: "Two windows · side by side"
        case .pairY: "Two windows · stacked"
        case .tabs: "Switch tabs"
        case .pages: "Turn pages"
        case .editor: "Switch editors"
        case .zoom: "Zoom in / out"
        default: name
        }
    }
    func icon(_ value: Double?, muted: Bool = false) -> String {
        switch self {
        case .left: return (value ?? 1) > 0.4 ? "sun.max.fill" : "sun.min.fill"
        case .keyboard: return "light.max"
        case .microphone: return muted ? "mic.slash.fill" : "mic.fill"
        case .clipboard: return "doc.on.clipboard"
        case .tracks: return "forward.end.fill"
        case .rewrite: return "wand.and.stars"
        case .tileX: return "rectangle.lefthalf.filled"
        case .tileY: return "rectangle.tophalf.filled"
        case .pairX: return "rectangle.split.2x1"
        case .pairY: return "rectangle.split.1x2"
        case .tabs: return "square.on.square"
        case .pages: return "book"
        case .editor: return "chevron.left.forwardslash.chevron.right"
        case .zoom: return "plus.magnifyingglass"
        case .right: break
        }
        if muted { return "speaker.slash.fill" }
        let v = value ?? 1
        if v <= 0.001 { return "speaker.fill" }
        return v < 0.33 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}

extension Mode {
    var title: String {
        switch self {
        case .paused: "Off"
        case .practice: "Practice"
        case .live: "Active"
        }
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 5) {
            ForEach([PadEdge.left, .right], id: \.self) { edge in
                Rectangle().fill(edge.tint.opacity(0.24)).frame(width: 4, height: 24)
                    .overlay(alignment: edge == .left ? .top : .bottom) {
                        Rectangle().fill(edge.tint).frame(height: 15)
                    }
            }
        }
        .rotationEffect(.degrees(18))
        .frame(width: 24, height: 32)
        .accessibilityHidden(true)
    }
}

struct ModePicker: View {
    @ObservedObject var model: Session
    var body: some View {
        TypeTabs(labels: Mode.allCases.map(\.title),
                 selected: model.suspended ? nil : model.mode.rawValue) { index in
            if let mode = Mode(rawValue: index) { model.setMode(mode) }
        }
    }
}

extension Side {
    var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .top: "Top"
        case .bottom: "Bottom"
        }
    }

    var horizontal: Bool { self == .top || self == .bottom }

    func direction(inverted: Bool) -> String {
        if horizontal { return inverted ? "left" : "right" }
        return inverted ? "down" : "up"
    }
}

struct Track: View {
    @ObservedObject var model: Session
    let side: Side
    @State private var baseline: Double?
    private var setting: EdgeSetting { model.options[side] }
    private var horizontal: Bool { side.horizontal }
    private var edge: PadEdge? { setting.target }
    private var value: Double? {
        guard let edge else { return nil }
        switch edge {
        case .left: return model.light
        case .right: return model.sound
        case .keyboard: return model.keyboard
        default: return 0.5
        }
    }
    private var active: Bool { edge != nil && model.activeEdge == edge }
    private var available: Bool { model.mode != .paused && value != nil }

    var body: some View {
        GeometryReader { proxy in
            let length = horizontal ? proxy.size.width : proxy.size.height
            let travel = max(1, length - 16)
            let filled = (value ?? 0.5) * travel + 8
            let position = setting.inverted ? length - filled : filled
            let thickness: CGFloat = (horizontal ? 2 : 3.5) + model.options.width * 38
            let tint = edge?.tint ?? .soft
            let start: Alignment = horizontal ? (setting.inverted ? .trailing : .leading) :
                                               (setting.inverted ? .top : .bottom)
            ZStack {
                if let edge, !edge.isLevel, horizontal {
                    let backward = setting.inverted ? EdgeDirection.positive : .negative
                    let forward = setting.inverted ? EdgeDirection.negative : .positive
                    HStack(spacing: 9) {
                        Image(systemName: "arrow.left").font(.system(size: 13, weight: .medium))
                        Text(CornerAction.forEdge(edge, backward).title)
                        Rectangle().fill(tint.opacity(0.6)).frame(width: 0.8, height: 15)
                        Text(CornerAction.forEdge(edge, forward).title)
                        Image(systemName: "arrow.right").font(.system(size: 13, weight: .medium))
                    }
                    .font(.roman(15.5)).foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.88)
                    .padding(.horizontal, 12).frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(active ? 0.16 : 0.055)))
                } else if let edge {
                    Capsule().fill(Color.rule.opacity(0.75))
                        .frame(width: horizontal ? 240 : thickness, height: horizontal ? thickness : nil)
                    if !edge.isLevel {
                        Image(systemName: edge.icon(nil, muted: edge == .microphone && model.mic?.muted == true))
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(tint)
                            .frame(width: 29, height: 29).background(Circle().fill(Color.paper))
                            .overlay(Circle().strokeBorder(tint.opacity(active ? 1 : 0.55)))
                    } else if available {
                        Capsule().fill(tint)
                            .frame(width: horizontal ? filled : thickness, height: horizontal ? thickness : filled)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: start)
                        Circle().fill(tint).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                            .overlay(Circle().stroke(tint, lineWidth: 1).padding(-1.3))
                            .scaleEffect(active ? 1.14 : 1)
                            .position(x: horizontal ? position : proxy.size.width * 0.5,
                                      y: horizontal ? proxy.size.height * 0.5 : length - position)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .local)
                .onChanged { gesture in
                    guard model.mode == .practice, let value else { return }
                    if baseline == nil { baseline = value }
                    let delta = horizontal ? gesture.translation.width : -gesture.translation.height
                    model.simulate(side, from: baseline ?? value, travel: delta / travel,
                                   fine: NSEvent.modifierFlags.contains([.shift, .option]))
                }.onEnded { _ in baseline = nil; model.finishSimulation() })
            .allowsHitTesting(model.mode == .practice && available)
        }
        .frame(width: horizontal ? (edge?.isLevel == true ? 240 : 360) : 38, height: horizontal ? 31 : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(side.title + " edge")
        .accessibilityValue(edge?.fullName ?? "Off")
        .help(side.title + " edge · " + (edge?.fullName ?? "Off"))
    }
}

struct Readout: View {
    let edge: PadEdge
    let value: Double?
    let muted: Bool
    let active: Bool
    var compact = false
    var label: String { muted ? "Muted" : edge.name }

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: edge.icon(value, muted: muted))
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(edge.tint).frame(height: 26)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if let value {
                    Text(String(Int((value * 100).rounded())))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("%").font(.roman(compact ? 21 : 24)).foregroundStyle(Color.soft)
                } else { Text("—") }
            }
            .font(.roman(compact ? 39 : 46))
            .foregroundStyle(active ? edge.tint : Color.ink)
            .lineLimit(1).minimumScaleFactor(0.9).frame(height: 50)
            Text(label).font(.roman(17)).foregroundStyle(Color.ink)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct PadView: View {
    @ObservedObject var model: Session

    // A channel gets one readout even when it is assigned to several sides.
    private var readings: [PadEdge] {
        let left = model.options[.left].target
        let right = model.options[.right].target
        let swap = left == .right || (left == nil && right == .left)
        let order: [PadEdge] = swap ? [.right, .left, .keyboard] : [.left, .right, .keyboard]
        return order.filter { model.uses($0) }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.75))
            Canvas { c, size in
                for side in [Side.left, .right] {
                    guard model.options[side].target?.isLevel == true else { continue }
                    let x = side == .left ? 39.0 : size.width - 39
                    for i in 0...20 {
                        let length: CGFloat = i % 5 == 0 ? 6.5 : 3
                        let y = 40 + CGFloat(i) / 20 * (size.height - 80)
                        let rect = CGRect(x: side == .left ? x : x - length,
                                          y: y, width: length, height: 0.8)
                        c.fill(Path(rect), with: .color(Color.ink.opacity(i % 5 == 0 ? 0.62 : 0.28)))
                    }
                }
            }.accessibilityHidden(true)
            HStack(spacing: 0) {
                Track(model: model, side: .left)
                if readings.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: model.anyEdge ? "hand.tap" : "pause.circle")
                            .font(.system(size: 28))
                        Text(model.anyEdge ? (Side.allCases.contains { model.options[$0].target != nil } ?
                             "Edge commands" : "Corner shortcuts") : "Edges off")
                    }.frame(maxWidth: .infinity).foregroundStyle(Color.soft)
                }
                ForEach(readings, id: \.self) { edge in
                    if edge != readings.first {
                        Rectangle().fill(Color.rule).frame(width: 0.75, height: 95)
                    }
                    Readout(edge: edge, value: edge == .left ? model.light : (edge == .right ? model.sound : model.keyboard),
                            muted: edge == .right && model.muted,
                            active: model.activeEdge == edge, compact: readings.count == 3)
                }
                Track(model: model, side: .right)
            }
            .padding(.horizontal, 5).padding(.vertical, 32)
            ForEach([Side.top, .bottom], id: \.self) { side in
                if model.options[side].target != nil {
                    Track(model: model, side: side)
                        .frame(maxHeight: .infinity, alignment: side == .top ? .top : .bottom)
                        .padding(.vertical, 6)
                }
            }
            ForEach(Corner.allCases, id: \.self) { corner in
                if model.wantsPointer, let action = model.mappings[corner], action != .off {
                    let top = corner == .topLeft || corner == .topRight
                    let left = corner == .topLeft || corner == .bottomLeft
                    Image(systemName: action.symbol).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                            alignment: top ? (left ? .topLeading : .topTrailing) :
                                             (left ? .bottomLeading : .bottomTrailing))
                        .padding(13).allowsHitTesting(false)
                        .accessibilityLabel(corner.title + ", " + action.title)
                        .help(corner.title + " · " + action.title)
                }
            }
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.ink.opacity(0.66), lineWidth: 1)
                .allowsHitTesting(false)
        }.frame(height: 224)
    }
}

extension Corner {
    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    var symbol: String {
        switch self {
        case .topLeft: "arrow.up.left"
        case .topRight: "arrow.up.right"
        case .bottomLeft: "arrow.down.left"
        case .bottomRight: "arrow.down.right"
        }
    }
}

struct ProtectionStatus: View {
    @ObservedObject var model: Session

    private var blocked: Bool { model.needsProtection }
    private var tint: Color { blocked || !model.wantsPointer ? .sun : model.pointerReady ? .good : .soft }
    private var status: String {
        if !model.wantsPointer { return "Pointer protection is off" }
        if model.pointerReady { return "Pointer and click protection is on" }
        if !model.trusted { return "Accessibility access required" }
        if blocked { return "Pointer protection could not start" }
        return "Pointer protection on standby"
    }
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: model.pointerReady ? "checkmark.shield.fill" : "shield")
                .font(.system(size: 17)).foregroundStyle(tint)
            Text(status).font(.roman(16)).foregroundStyle(tint)
            Spacer(minLength: 4)
            if model.wantsPointer && (!model.trusted || blocked) {
                Button(model.trusted ? "Retry" : "Grant access ↗") { model.requestProtection() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.wave)
                    .font(.boldRoman(15))
            }
        }
        .padding(.horizontal, 12).frame(height: 39)
        .background(tint.opacity(0.055))
        .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: 2) }
    }
}

struct Dashboard: View {
    @ObservedObject var model: Session
    @State private var showingProfiles = false
    @State private var page = 0
    private var settings: Bool { model.editing }
    var quit: () -> Void

    private var badge: (String, Color) {
        if model.scaleOpen { return ("Scale", .wave) }
        if model.profileMuted && model.mode != .paused { return ("Profile off", .sun) }
        if model.suspended { return ("Paused", .sun) }
        if model.mode == .paused || !model.anyEdge { return ("Off", .soft) }
        if model.conflict && model.mode == .live { return ("On standby", .sun) }
        if !model.connected { return ("Disconnected", .sun) }
        if model.needsProtection { return ("Access required", .sun) }
        if model.mode == .practice && model.receivedContact { return ("Touch detected", .wave) }
        return model.mode == .live ? ("Active", .good) : ("Trackpad connected", .wave)
    }

    private var guidance: String {
        if model.profileMuted && model.mode != .paused { return "Gestures are off in this app.\nYou can turn them back on in Profiles." }
        if model.suspended { return "Double-tap the same corner or choose Active to resume." }
        if model.rewriting { return "Rewriting the selection on this Mac…" }
        if let action = model.previewAction { return "Practice · " + action }
        if model.mode == .paused { return "Gestures are off. Choose Practice or Active to resume." }
        if !model.anyEdge { return "Choose at least one edge or corner in Settings." }
        if let message = model.problem { return message }
        if model.conflict { return "Quit trackpad.pro to use your trackpad with Kenar." }
        if model.needsProtection {
            return model.trusted ? "Gestures are on hold until pointer protection starts." :
                "Allow Kenar in System Settings → Privacy & Security\n→ Accessibility to use trackpad gestures."
        }
        if let pin = model.lastPin, pin.observations > 0 {
            let distance = String(format: "%.1f", pin.peak)
            let detail = pin.failed ? "Unable to hold the pointer in place." :
                "Maximum pointer drift on the last slide · " + distance + " pt"
            return detail + "\n" + String(pin.observations) + " samples  ·  " + String(pin.preventedClicks) +
                (pin.preventedClicks == 1 ? " click blocked" : " clicks blocked")
        }
        let sides = Side.allCases.filter { model.options[$0].target != nil }
        if sides.isEmpty { return "Double-tap an assigned corner to use its shortcut." }
        if model.mode == .practice {
            return "Slide one finger along an edge or drag a control here.\nPractice leaves your system settings unchanged."
        }
        if model.light == nil && model.uses(.left) { return "Built-in display brightness is unavailable." }
        if model.sound == nil && model.uses(.right) { return "This output has a fixed volume. Try another audio device." }
        if model.keyboard == nil && model.uses(.keyboard) { return "Keyboard lighting is unavailable on this device." }
        if model.feel.gated { return "Hold Fn or Control to start a slide.\nCorner taps work without a key." }
        if sides.contains(where: { model.options[$0].target?.isLevel == false }) {
            return "Slide at least 10% along an edge to run a command." +
                (model.mappings.isEmpty ? "" : "\nDouble-tap a corner to use its shortcut.")
        }
        let directions = sides.map { $0.direction(inverted: model.options[$0].inverted) }
        let hint = Set(directions).count == 1
            ? "Slide " + directions[0] + " to raise the level."
            : "Set slide directions in Settings → Edges."
        return hint + "\nKenar stays active when you close this window."
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Brand()
                Text(settings ? "Settings" : "Kenar")
                    .font(.boldRoman(34))
                Spacer()
                HStack(spacing: 7) {
                    Circle().fill(badge.1).frame(width: 7, height: 7)
                    Text(badge.0).foregroundStyle(badge.1).font(.italicRoman(17))
                }
            }.frame(height: 46).padding(.bottom, 7)
            Rule(color: .ink, weight: 1.4)
            Rule(color: .ink, weight: 0.55).padding(.top, 3)
            ProfileBar(model: model) {
                model.setChoosingApplication(true)
                showingProfiles = true
            }.padding(.vertical, 11)
            Group {
                if settings {
                    Preferences(model: model, page: $page)
                } else {
                    VStack(spacing: 0) {
                        ModePicker(model: model)
                        PadView(model: model)
                            .opacity(model.profileMuted ? 0.62 : 1)
                            .allowsHitTesting(!model.profileMuted)
                            .padding(.top, 20)
                        ProtectionStatus(model: model).padding(.top, 18)
                        Text(guidance)
                            .font(.roman(16))
                            .foregroundStyle(model.conflict || model.problem != nil ? Color.sun : Color.soft)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .lineLimit(3).truncationMode(.tail)
                            .frame(maxWidth: .infinity, minHeight: 55).padding(.top, 11)
                    }
                }
            }.frame(maxHeight: .infinity, alignment: .top)
            Rule(color: .ink, weight: 0.9).padding(.bottom, 12)
            HStack(spacing: 12) {
                Button {
                    if settings { model.endEditing() }
                    else {
                        page = 0
                        model.beginEditing(model.inputProfile?.bundleID)
                    }
                } label: {
                    Label(settings ? "Back" : "Settings", systemImage: settings ? "chevron.left" : "gearshape")
                }.foregroundStyle(Color.wave)
                if !settings {
                    Button { model.openVideo() } label: {
                        Label("Video", systemImage: "play.rectangle")
                    }.foregroundStyle(Color.wave)
                    Button { model.openScale() } label: {
                        Label("Scale", systemImage: "scalemass")
                    }.foregroundStyle(Color.wave)
                }
                Spacer()
                if model.problem != nil || model.conflict {
                    Button("Retry") { model.restart() }.foregroundStyle(Color.wave)
                } else {
                    Text("v" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.8.0"))
                        .font(.italicRoman(15)).foregroundStyle(Color.soft)
                        .padding(.trailing, 4)
                }
                Spacer()
                Button(action: quit) { Label("Quit", systemImage: "power") }
                    .keyboardShortcut("q")
            }.font(.roman(17)).buttonStyle(.plain).frame(height: 26)
        }
        .font(.roman(16)).foregroundStyle(Color.ink).tint(.wave)
        .padding(.horizontal, 28).padding(.top, 33).padding(.bottom, 17)
        .frame(width: Typesetting.width, height: Typesetting.height)
        .background(Color.paper)
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .sheet(isPresented: Binding(get: { model.videoPanelOpen }, set: { if !$0 { model.closeVideo() } })) {
            VideoPanel(model: model, video: model.video)
        }
        .sheet(isPresented: Binding(get: { model.scaleOpen }, set: { if !$0 { model.closeScale() } })) {
            ScalePanel(model: model)
        }
        .sheet(isPresented: $showingProfiles, onDismiss: { model.setChoosingApplication(false) }) {
            ProfilePanel(model: model, edit: { id in
                model.beginEditing(id)
                page = 1
                showingProfiles = false
            }, done: { showingProfiles = false })
        }
    }
}
