import SwiftUI
import EdgeCore

struct ScaleReading: Equatable {
    var phase: ScaleMeter.Phase = .waiting
    var grams: Int?
}

struct ScalePanel: View {
    @ObservedObject var model: Session

    @State private var knownMass = ""

    private var estimate: Int? {
        guard model.objectMode else { return model.scaleReading.grams }
        guard let raw = model.objectResult else { return nil }
        return model.reference?.estimate(raw)
    }
    private var rawUnits: Bool { model.objectMode && model.reference == nil }
    private var number: String {
        if rawUnits { return model.objectResult.map { String(Int($0.rounded())) } ?? "—" }
        return estimate.map(String.init) ?? "—"
    }
    private var enteredMass: Double? {
        let input = knownMass.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let mass = Double(input), (1...200).contains(mass) else { return nil }
        return mass
    }
    private var status: (String, Color) {
        if model.objectMode {
            if model.objectResult != nil {
                if rawUnits { return ("Stable signal · Remove the item", .good) }
                if estimate == nil { return ("Outside the estimate range", .sun) }
                return ("Estimated weight · Remove the item", .good)
            }
            if model.scaleUnavailable != nil { return ("Unavailable", .sun) }
            if !model.weighing { return (rawUnits ? "Direct force" : "Estimated weight", .soft) }
            switch model.objectPhase {
            case .clear: return ("Clear the trackpad", .wave)
            case .place: return ("Place the item", .wave)
            case .absent: return ("No signal", .sun)
            case .contact: return ("Touch detected · Clear the pad", .sun)
            case .settling: return ("Checking stability", .wave)
            case .unstable: return ("Signal lost or unstable", .sun)
            case .excessive: return ("Remove the item", .sun)
            case .stable: return ("Stable", .good)
            }
        }
        if !model.weighing {
            if model.scaleReading.grams != nil { return ("Last stable reading", .good) }
            if model.scaleUnavailable != nil { return ("Unavailable", .sun) }
            return ("Estimated weight", .soft)
        }
        switch model.scaleReading.phase {
        case .waiting: return ("Waiting for a fingertip", .wave)
        case .zeroing: return ("Zeroing · Keep a light touch", .wave)
        case .ready: return ("Ready · Add the item", .good)
        case .settling: return ("Measuring · Hold still", .wave)
        case .stable: return ("Stable · Remove the item", .good)
        case .multiple: return ("Use only one fingertip", .sun)
        case .invalid: return ("No reliable pressure signal", .sun)
        case .overload: return ("Too much pressure · Remove the item", .sun)
        }
    }

    private func step(_ number: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number).font(.boldRoman(16)).foregroundStyle(Color.wave).frame(width: 19)
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hint: String {
        if let message = model.scaleUnavailable ?? model.scaleNotice { return message }
        if model.objectMode {
            if model.weighing {
                if model.objectPhase == .absent { return "No sustained force detected. Try Fingertip. Esc to stop." }
                return "Hands off the pad. Press Esc to stop."
            }
            if model.objectResult != nil && rawUnits { return "Use a known mass only. Set a reference for estimates in g." }
            return rawUnits ? "A known reference is needed to estimate grams." : "Estimate only. The reference clears when you close Scale."
        }
        return model.weighing ? "Press T to zero or Esc to stop. Gestures are paused." :
            "Gestures pause here. Each measurement lasts up to 60 s."
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "scalemass").font(.system(size: 23)).foregroundStyle(Color.wave)
                Text("Scale").font(.boldRoman(28))
                Spacer()
                Text("Experimental").font(.italicRoman(17)).foregroundStyle(Color.sun)
            }.padding(.bottom, 10)
            Rule(color: .ink, weight: 1.15)
            Rule(color: .ink, weight: 0.5).padding(.top, 3)
            TypeTabs(labels: ["Object", "Fingertip"], selected: model.objectMode ? 0 : 1) { index in
                knownMass = ""
                model.chooseObject(index == 0)
            }.disabled(model.weighing).padding(.top, 14)
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(number).font(.roman(56))
                Text(rawUnits ? "raw" : "g").font(.italicRoman(rawUnits ? 22 : 30)).foregroundStyle(Color.soft)
            }
            .foregroundStyle(Color.ink)
            .frame(height: 72)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(number == "—" ? "No reading" :
                (rawUnits ? number + " sensor units" : "Approximately " + number + " grams"))
            Text(status.0).font(.boldRoman(17)).foregroundStyle(status.1)
                .lineLimit(1).minimumScaleFactor(0.9).padding(.bottom, 17)
            Rule()
            VStack(alignment: .leading, spacing: 9) {
                if model.objectMode {
                    step("1.", "Start with a clear pad. Wait for “Place the item”.")
                    step("2.", "Set a small, clean, dry item in the centre. Keep your hands off the surface.")
                    step("3.", "Wait for 1.5 s of steady force. Some items produce no signal.")
                    if let reference = model.reference {
                        HStack {
                            Text("Reference · " + reference.grams.formatted() + " g")
                                .font(.boldRoman(16)).foregroundStyle(Color.wave)
                            Spacer()
                            Button("Reset") { model.setReference(nil); knownMass = "" }
                                .disabled(model.weighing)
                        }
                    } else if model.objectResult != nil {
                        HStack(spacing: 8) {
                            Text("Known mass")
                            TextField("grams", text: $knownMass)
                                .frame(width: 76).accessibilityLabel("Known mass in grams")
                            Text("g")
                            Spacer()
                            Button("Set reference") {
                                if let mass = enteredMass { model.setReference(mass); knownMass = "" }
                            }.disabled(enteredMass == nil)
                        }
                    }
                } else {
                    step("1.", "Start with an empty pad. Rest one fingertip lightly on it until the display reads Ready.")
                    step("2.", "Place a small, light, dry item beside your finger. Keep your finger pressure steady.")
                    step("3.", "Once stable, remove the item, then lift your finger.")
                }
            }.padding(.vertical, 13)
            Text(model.objectMode ? "For rough comparisons only. Keep lab samples, liquids and sharp or heavy items off the trackpad." :
                 "Approximate only. Finger pressure affects the result. Avoid heavy or sharp objects.")
                .font(.italicRoman(16)).foregroundStyle(Color.soft)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 15)
            Rule(color: .ink, weight: 0.85)
            Text(hint).font(.roman(15.5))
                .foregroundStyle(model.scaleUnavailable == nil ? Color.soft : Color.sun)
                .multilineTextAlignment(.center).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 52)
            HStack(spacing: 18) {
                if model.weighing {
                    if !model.objectMode {
                        Button("Tare") { model.tareScale() }
                            .keyboardShortcut("t", modifiers: [])
                            .disabled(model.scaleReading.phase == .waiting)
                    } else {
                        Text("Gestures paused").font(.italicRoman(16)).foregroundStyle(Color.soft)
                    }
                    Spacer()
                    Button("Stop") { model.stopWeighing() }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Done") { model.closeScale() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Start") { knownMass = ""; model.startWeighing() }
                        .keyboardShortcut(model.objectResult == nil ? .defaultAction : nil)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.scaleUnavailable != nil)
                }
            }.controlSize(.large).font(.roman(17))
        }
        .font(.roman(16)).foregroundStyle(Color.ink).tint(.wave)
        .padding(24).frame(width: 466)
        .background(Color.paper)
        .environment(\.colorScheme, .light)
        .interactiveDismissDisabled(model.weighing)
    }
}
