import SwiftUI
import EdgeCore

extension EdgePreset {
    var title: String {
        switch self {
        case .standard: "Standard"
        case .mirrored: "Left-handed"
        case .fine: "Fine"
        case .horizontal: "Horizontal"
        }
    }

    var detail: String {
        switch self {
        case .standard: "Brightness on left, volume on right"
        case .mirrored: "Volume on left, brightness on right"
        case .fine: "Narrow edges, 0.6× speed"
        case .horizontal: "Volume on top, brightness on bottom"
        }
    }
}

struct Preferences: View {
    @ObservedObject var model: Session
    @Binding var page: Int
    @State private var side = Side.right
    @State private var confirmReset = false
    @State private var starter = false
    @State private var replaceSaved = false
    private var selected: EdgeSetting { model.options[side] }
    private var tint: Color { selected.target?.tint ?? .soft }
    private var matchesSaved: Bool { model.savedEdges == model.options }
    private var layoutTitle: String {
        if model.options == Options(width: 0.03, top: .keyboard, bottom: .rewrite) { return "Four edges" }
        return EdgePreset.allCases.first { $0.options == model.options }?.title ??
            (matchesSaved ? "My saved layout" : "Custom")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TypeTabs(labels: ["General", "Edges", "Corners", "Gestures", "Devices"], selected: page) {
                page = $0
            }
            ScrollView(.vertical) {
                Group {
                    if page == 0 { general }
                    else if page == 1 { edges }
                    else if page == 2 { corners }
                    else if page == 3 { FeelPanel(model: model) }
                    else { DevicePanel(model: model) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 2).padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(page)
            HStack {
                Button(model.displayProfile == nil ? "Restore defaults" : "Copy shared layout") { confirmReset = true }
                    .buttonStyle(.plain)
                    .alert(model.displayProfile == nil ? "Restore default settings?" : "Copy the shared layout?", isPresented: $confirmReset) {
                        Button("Cancel", role: .cancel) {}
                        Button(model.displayProfile == nil ? "Reset" : "Copy", role: .destructive) { model.resetOptions() }
                    } message: {
                        if let profile = model.displayProfile {
                            Text("Replace the edges and corners in \(profile.displayName) with the shared layout. Other profiles will stay the same.")
                        } else {
                            Text("Reset the shared layout, gestures and devices. Protection and indicators will turn on. Your profiles and saved layout will stay the same.")
                        }
                    }
                Spacer()
                if page == 2 {
                    Button("Set up all corners") { starter = true }
                        .buttonStyle(.plain).foregroundStyle(Color.wave)
                        .alert("Replace all four corner actions?", isPresented: $starter) {
                            Button("Cancel", role: .cancel) {}
                            Button("Apply") {
                                model.bind(.topLeft, to: .screenshot)
                                model.bind(.topRight, to: .media(.playPause))
                                model.bind(.bottomLeft, to: .lastApp)
                                model.bind(.bottomRight, to: .mute)
                            }
                        } message: {
                            Text("The top corners take a screenshot and toggle playback. The bottom corners switch to the previous app and mute audio.")
                        }
                }
            }
            .font(.roman(15.5)).foregroundStyle(Color.wave)
            .padding(.horizontal, 2).padding(.bottom, 11)
        }
        .font(.roman(16))
        .controlSize(.small).toggleStyle(.switch).tint(.wave)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { model.wantsPointer }, set: { model.togglePointer($0) })) {
                Text("Pointer and click protection").font(.boldRoman(16))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(model.wantsPointer ?
                 "Kenar holds the pointer still and blocks clicks during edge gestures. This can also affect a connected mouse." :
                 "The pointer can move and clicks reach apps during swipes. Edge commands and corner actions are disabled.")
                .foregroundStyle(model.wantsPointer ? Color.soft : Color.sun)
                .font(.roman(15.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            ProtectionStatus(model: model)
            Divider()
            Toggle(isOn: Binding(get: { model.showsHUD }, set: { model.toggleHUD($0) })) {
                Text("Show on-screen indicators").frame(maxWidth: .infinity, alignment: .leading)
            }
            setting("Edge width", decimal(model.options.width * 100) + "%") {
                Slider(value: Binding(get: { model.options.width },
                    set: { model.changeWidth($0) }), in: 0.02...0.10, step: 0.005)
                    .accessibilityLabel("Edge width").tint(.wave)
            }
            Divider()
            HStack {
                Label("Edge layout", systemImage: "rectangle.split.3x1")
                Spacer()
                Menu(layoutTitle) {
                    ForEach(EdgePreset.allCases, id: \.self) { preset in
                        Button(preset.title + "  ·  " + preset.detail) { model.applyOptions(preset.options) }
                    }
                    Button("Four edges  ·  Keyboard light and rewriting") {
                        model.applyOptions(Options(width: 0.03, top: .keyboard, bottom: .rewrite))
                    }
                    if let saved = model.savedEdges {
                        Divider()
                        Button("My saved layout") { model.applyOptions(saved) }
                    }
                }.controlSize(.regular).fixedSize()
            }
            HStack {
                Button {
                    if model.savedEdges == nil { model.saveEdges() }
                    else { replaceSaved = true }
                } label: {
                    Label(matchesSaved ? "Layout saved" : "Save my layout",
                          systemImage: matchesSaved ? "checkmark.circle.fill" : "bookmark")
                }
                .disabled(matchesSaved)
                .alert("Replace your saved layout?", isPresented: $replaceSaved) {
                    Button("Cancel", role: .cancel) {}
                    Button("Replace") { model.saveEdges() }
                } message: {
                    Text("Save the current actions, directions, sensitivity and width for all four edges over the previous layout.")
                }
                Spacer()
                if let saved = model.savedEdges, !matchesSaved {
                    Button("Restore saved layout") { model.applyOptions(saved) }
                }
            }.foregroundStyle(Color.wave).buttonStyle(.plain).font(.roman(15.5))
        }
    }

    private func sideButton(_ item: Side) -> some View {
        let target = model.options[item].target
        let color = target?.tint ?? .soft
        let current = side == item
        return Button {
            side = item
        } label: {
            VStack(spacing: 5) {
                Text(item.title).font(.boldRoman(16))
                Image(systemName: target?.icon(0.6) ?? "minus")
                    .foregroundStyle(color).font(.system(size: 16, weight: .medium)).frame(height: 20)
                Text(target?.name ?? "Off").font(.roman(15)).lineLimit(1).minimumScaleFactor(0.90).foregroundStyle(color)
            }
            .frame(maxWidth: .infinity, minHeight: 86)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(current ? color.opacity(0.075) : .white.opacity(0.42)))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(current ? color : Color.rule, lineWidth: current ? 1.4 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title + " edge")
        .accessibilityValue(target?.name ?? "Off")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private var edges: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 8) {
                ForEach(Side.allCases, id: \.self) { item in sideButton(item) }
            }
            HStack {
                Text(side.title + " edge action")
                Spacer()
                Picker(side.title + " edge action", selection: Binding<PadEdge?>(
                    get: { selected.target },
                    set: { target in model.editEdge(side) { $0.target = target } })) {
                        Text("Off").tag(nil as PadEdge?)
                        ForEach(PadEdge.allCases, id: \.self) { edge in
                            Text(edge.fullName).tag(Optional(edge))
                        }
                    }.labelsHidden().controlSize(.regular).fixedSize()
            }
            if let target = selected.target, !target.isLevel {
                HStack(spacing: 12) {
                    let pos = selected.inverted ? EdgeDirection.negative : .positive
                    let neg = selected.inverted ? EdgeDirection.positive : .negative
                    Label(CornerAction.forEdge(target, pos).title, systemImage: side.horizontal ? "arrow.right" : "arrow.up")
                    Spacer(minLength: 0)
                    Label(CornerAction.forEdge(target, neg).title, systemImage: side.horizontal ? "arrow.left" : "arrow.down")
                }.font(.roman(15.5)).foregroundStyle(tint)
                    .frame(height: 18).lineLimit(1).minimumScaleFactor(0.84)
            } else {
                setting("Sensitivity", decimal(selected.gain) + "×") {
                    Slider(value: Binding(get: { selected.gain }, set: { gain in
                        model.editEdge(side) { $0.gain = (gain * 10).rounded() / 10 }
                    }), in: 0.4...2, step: 0.1)
                    .accessibilityLabel(side.title + " edge sensitivity").tint(tint)
                }.disabled(selected.target == nil)
            }
            HStack {
                Toggle("Reverse direction", isOn: Binding(get: { selected.inverted },
                    set: { reversed in model.editEdge(side) { $0.inverted = reversed } }))
                    .disabled(selected.target == nil).tint(tint)
                Spacer()
                Button("Reset this edge") {
                    model.editEdge(side) { $0 = EdgeSetting(target: side.defaultTarget) }
                }.buttonStyle(.plain).foregroundStyle(Color.soft).font(.roman(15.5))
            }
            Divider()
            Text(edgeTip)
                .foregroundStyle(Color.soft).font(.roman(15.5)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var edgeTip: String {
        guard let target = selected.target else { return "The \(side.title.lowercased()) edge is off. Choose an action to enable it." }
        if let title = model.previewAction { return "Practice · " + title }
        if side == .right && target == .right {
            let width = decimal(model.options.rightVolumeWidth * 100)
            let direction = side.direction(inverted: selected.inverted)
            return "Start within the rightmost \(width)% and slide \(direction) to raise the volume. A slight inward drift is fine. Hold Shift and Option for quarter speed."
        }
        if target.isLevel {
            return "Slide \(side.direction(inverted: selected.inverted)) to raise the level. Hold Shift and Option for quarter speed."
        }
        if !model.wantsPointer { return "Turn on pointer protection in General to use commands." }
        if target == .tabs { return "Slide at least 10% along the edge to switch tabs. Kenar uses Control + Tab and Control + Shift + Tab." }
        if target == .pages { return "Kenar uses Page Down and Page Up. Continuous view may scroll one screen at a time." }
        if target == .editor { return "Kenar uses ⌘⌥→ and ⌘⌥← to switch between open editors in VS Code." }
        if target == .zoom { return "Kenar uses ⌘= to zoom in and ⌘− to zoom out in apps that support these shortcuts." }
        if target == .rewrite { return "Select up to 2,000 characters. Apple Intelligence rewrites the text on this Mac and replaces your selection." }
        return target.locksDirection ? "Slide at least 10% along the edge. Lift your finger before choosing another direction." :
            "Slide at least 10% along the edge. Slide back the same distance to run the opposite command."
    }

    private var corners: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    CornerMenu(model: model, corner: .topLeft)
                    CornerMenu(model: model, corner: .topRight)
                }
                HStack(spacing: 8) {
                    CornerMenu(model: model, corner: .bottomLeft)
                    CornerMenu(model: model, corner: .bottomRight)
                }
            }
            Divider()
            setting("Corner size", "\(Int((model.effectiveCorners.width * 100).rounded()))%") {
                Slider(value: Binding(get: { model.effectiveCorners.width },
                    set: { model.tuneCorners(width: ($0 * 100).rounded() / 100) }),
                    in: 0.05...0.14, step: 0.01).accessibilityLabel("Corner size").disabled(model.feel.linkedCorners)
            }
            setting("Double-tap interval", "\(Int((model.cornerOptions.interval * 1000).rounded())) ms") {
                Slider(value: Binding(get: { model.cornerOptions.interval },
                    set: { model.tuneCorners(interval: ($0 * 1000).rounded() / 1000) }),
                    in: 0.18...0.50, step: 0.02).accessibilityLabel("Double-tap interval")
            }
            Group {
                if let title = model.previewAction {
                    Label("Practice · " + title, systemImage: "hand.tap.fill").foregroundStyle(Color.wave)
                } else if !model.wantsPointer {
                    Text("Turn on pointer and click protection in General to use corners.").foregroundStyle(Color.sun)
                } else if model.needsProtection {
                    Text("Grant Accessibility access in General to use corners.").foregroundStyle(Color.sun)
                } else {
                    Text(model.mode == .practice ?
                         "Double-tap a corner to preview the action. Practice shows the command without running it." :
                         "Double-tap a corner without pressing down. For window actions, select the target window first.")
                        .foregroundStyle(Color.soft)
                }
            }.font(.roman(15.5)).lineSpacing(2).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func decimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    private func setting<V: View>(_ name: String, _ reading: String,
                                  @ViewBuilder control: () -> V) -> some View {
        HStack(spacing: 10) {
            Text(name).frame(width: 145, alignment: .leading)
            control()
            Text(reading).monospacedDigit().foregroundStyle(Color.soft)
                .frame(width: 70, alignment: .trailing)
        }
    }
}
