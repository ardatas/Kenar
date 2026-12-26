import AppKit
import SwiftUI
import UniformTypeIdentifiers
import EdgeCore

struct CornerMenu: View {
    @ObservedObject var model: Session
    let corner: Corner
    @State private var invalidApp = false
    @State private var name = ""
    @State private var editingShortcut = false

    private var current: CornerAction { model.mappings[corner] ?? .off }
    private var color: Color {
        switch current {
        case .off: .soft
        case .media, .mute, .showVolume: .wave
        case .window, .pair, .navigation: .wave
        case .application, .shortcut, .rewrite: .violet
        default: .sun
        }
    }

    var body: some View {
        Menu {
            option(.off)
            Divider()
            Button {
                chooseApp()
            } label: {
                if case .application = current {
                    Label("Change application…", systemImage: "app.badge")
                } else {
                    Label("Choose application…", systemImage: "app.badge")
                }
            }
            Button {
                if case .shortcut(let old) = current { name = old } else { name = "" }
                model.setChoosingApplication(true)
                editingShortcut = true
            } label: { Label("Apple Shortcut…", systemImage: "square.stack.3d.up.fill") }
            Menu {
                options(CornerAction.mediaChoices)
            } label: { Label("Media", systemImage: "playpause.fill") }
            Menu {
                options(CornerAction.navigationChoices)
            } label: { Label("Navigation", systemImage: "arrow.left.arrow.right") }
            Menu {
                options(CornerAction.windowChoices)
            } label: { Label("Window", systemImage: "macwindow") }
            Menu {
                options(CornerAction.pairs)
            } label: { Label("Two windows", systemImage: "rectangle.split.2x1") }
            Menu {
                options(CornerAction.texts)
            } label: { Label("Text & clipboard", systemImage: "doc.on.doc") }
            Menu {
                options(CornerAction.levels)
            } label: { Label("Kenar & indicators", systemImage: "slider.horizontal.3") }
            Divider()
            options(CornerAction.basic)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: corner.symbol)
                    Text(corner.title)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }
                .font(.italicRoman(15)).foregroundStyle(Color.soft)
                HStack(spacing: 7) {
                    Image(systemName: current.symbol)
                        .font(.system(size: 14, weight: .medium)).frame(width: 21)
                    Text(current.title).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.90)
                }
                .font(.boldRoman(16)).foregroundStyle(color)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 67, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(current == .off ? .white.opacity(0.4) : color.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .strokeBorder(color.opacity(current == .off ? 0.40 : 0.46)))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(corner.title)
            .accessibilityValue(current.title)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(corner.title)
        .accessibilityValue(current.title)
        .help(corner.title + " · " + current.title)
        .sheet(isPresented: $editingShortcut, onDismiss: { model.setChoosingApplication(false) }) {
            VStack(alignment: .leading, spacing: 15) {
                Label("Apple Shortcut", systemImage: "square.stack.3d.up.fill")
                    .font(.boldRoman(22))
                Text("Enter the exact name from Shortcuts. In Active mode, double-tap this corner to run the shortcut.")
                    .foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                TextField("Shortcut name", text: $name)
                    .textFieldStyle(.roundedBorder).controlSize(.regular)
                HStack {
                    Spacer()
                    Button("Cancel") { editingShortcut = false }.keyboardShortcut(.cancelAction)
                    Button("Assign") {
                        model.bind(corner, to: .shortcut(name.trimmingCharacters(in: .whitespaces)))
                        editingShortcut = false
                    }.disabled(!CornerAction.validName(name)).keyboardShortcut(.defaultAction)
                }.controlSize(.regular)
            }.padding(24).frame(width: 410)
                .font(.roman(16)).foregroundStyle(Color.ink)
                .background(Color.paper).preferredColorScheme(.light)
        }
        .alert("Could not select application", isPresented: $invalidApp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose an installed Mac application. For Kenar, select “Open Kenar” in the menu. Your previous shortcut is unchanged.")
        }
    }

    private func options(_ list: [CornerAction]) -> some View {
        ForEach(list.indices, id: \.self) { i in option(list[i]) }
    }

    private func option(_ action: CornerAction) -> some View {
        Button {
            model.bind(corner, to: action)
        } label: {
            Label(action.title, systemImage: action == current ? "checkmark" : action.symbol)
        }
    }

    private func chooseApp() {
        // The menu can temporarily take keyboard focus. Always attach the
        // chooser to the actual dashboard, never to a menu or HUD window.
        guard let parent = model.panelWindow, parent.isVisible else {
            invalidApp = true
            return
        }
        let dialog = NSOpenPanel()
        dialog.title = "Kenar"
        dialog.message = "Choose an app to open when you double-tap the " + corner.title.lowercased() + " corner."
        dialog.prompt = "Choose"
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        dialog.canChooseFiles = true
        dialog.canChooseDirectories = false
        dialog.canCreateDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.treatsFilePackagesAsDirectories = false
        model.setChoosingApplication(true)
        parent.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        dialog.beginSheetModal(for: parent) { response in
            defer { model.setChoosingApplication(false) }
            guard response == .OK, let url = dialog.url else { return }
            guard let target = ApplicationTarget(url: url) else {
                invalidApp = true
                return
            }
            model.bind(corner, to: .application(target))
        }
    }
}
