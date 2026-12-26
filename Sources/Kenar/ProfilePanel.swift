import AppKit
import EdgeCore
import SwiftUI
import UniformTypeIdentifiers

extension AppProfile {
    // Older starter profiles persisted the localized label. Keep the saved data intact.
    var displayName: String {
        bundleID == "com.apple.Preview" && name == "Önizleme" ? "Preview" : name
    }
}

@MainActor enum ProfileCatalog {
    // Limit discovery at first launch to four explicit starter applications.
    // No directory scan or application history is needed.
    static var starters: [(String, String)] {
        let known = [
            ("com.google.Chrome", "Google Chrome", "/Applications/Google Chrome.app"),
            ("com.spotify.client", "Spotify", "/Applications/Spotify.app"),
            ("com.microsoft.VSCode", "Visual Studio Code", "/Applications/Visual Studio Code.app"),
            ("com.apple.Preview", "Preview", "/System/Applications/Preview.app")
        ]
        return known.compactMap { id, name, path in
            let local = URL(fileURLWithPath: path, isDirectory: true)
            if Bundle(url: local)?.bundleIdentifier == id { return (id, name) }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  Bundle(url: url)?.bundleIdentifier == id else { return nil }
            return (id, name)
        }
    }

    static var running: [(String, String)] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app -> (String, String)? in
            guard app.activationPolicy == .regular, app.processIdentifier != getpid(),
                  !app.isTerminated, let name = app.localizedName, let id = app.bundleIdentifier,
                  !id.isEmpty, id != Bundle.main.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return (id, name)
        }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }
}

private struct ProfileIcon: View {
    let id: String?
    var size: CGFloat = 26
    @State private var icon: NSImage?
    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else {
                Image(systemName: id == nil ? "square.grid.2x2.fill" : "app")
                    .font(.system(size: size * 0.53, weight: .semibold)).foregroundStyle(Color.wave)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.wave.opacity(0.12)))
            }
        }.frame(width: size, height: size)
            .accessibilityHidden(true)
            .task(id: id) {
                guard let id, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
                    icon = nil
                    return
                }
                icon = NSWorkspace.shared.icon(forFile: url.path)
            }
    }
}

struct ProfileBar: View {
    @ObservedObject var model: Session
    let manage: () -> Void
    private var item: AppProfile? { model.displayProfile }
    private var preview: Bool { model.mode == .practice && model.previewPinned && !model.editing }
    private var context: String {
        if model.editing { return "Editing profile" }
        if preview { return "Profile preview" }
        if !model.automatic { return "Automatic switching off" }
        if item?.enabled == false { return "Disabled for this app" }
        return "Automatic switching"
    }

    var body: some View {
        HStack(spacing: 10) {
            ProfileIcon(id: item?.bundleID, size: 29)
            VStack(alignment: .leading, spacing: 2) {
                Text(context).font(.italicRoman(15)).foregroundStyle(Color.soft)
                Text(item?.displayName ?? "Shared layout")
                    .font(.boldRoman(18)).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if preview {
                Button { model.followFrontmost() } label: { Image(systemName: "arrow.uturn.backward") }
                    .accessibilityLabel("Follow the active app").help("Follow the active app")
                    .buttonStyle(.plain).foregroundStyle(Color.soft)
            }
            Button(action: manage) {
                HStack(spacing: 5) {
                    Text("Profiles")
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }.font(.boldRoman(15.5)).foregroundStyle(Color.wave)
                    .padding(.horizontal, 10).frame(height: 32)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.wave.opacity(0.7)))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Profiles")
        }
        .frame(height: 47)
    }
}

struct ProfilePanel: View {
    @ObservedObject var model: Session
    let edit: (String?) -> Void
    let done: () -> Void
    @State private var removing: AppProfile?
    @State private var adding: (id: String, name: String)?
    @State private var template: ProfileTemplate = .inherit
    @State private var error: String?
    @State private var running: [(String, String)] = []
    @State private var available: [(String, String)] = []
    private var missing: [(String, String)] { available.filter { model.profiles[$0.0] == nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(adding == nil ? "Application profiles" : "New profile")
                    .font(.boldRoman(23))
                Spacer()
                Button(adding == nil ? "Done" : "Cancel") {
                    if adding == nil { done() } else { adding = nil }
                }.buttonStyle(.plain).foregroundStyle(Color.wave).keyboardShortcut(.cancelAction)
            }
            Rule(color: .ink)
            if let adding { newProfile(adding.id, adding.name) }
            else { list }
        }.padding(22).frame(width: 472)
            .foregroundStyle(Color.ink).font(.roman(16))
            .background(Color.paper).tint(.wave).preferredColorScheme(.light)
            .onAppear {
                running = ProfileCatalog.running
                available = ProfileCatalog.starters
            }
            .alert("Remove this profile?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), presenting: removing) { profile in
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { model.removeProfile(profile.bundleID) }
            } message: { profile in
                Text("\(profile.displayName) will use the shared layout. Its custom assignments will be deleted.")
            }
            .alert("Could not add profile", isPresented: Binding(get: { error != nil },
                set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Automatic switching", isOn: Binding(get: { model.automatic }, set: { model.setAutomatic($0) }))
                .toggleStyle(.switch).controlSize(.small)
            Text(model.automatic ?
                "Kenar follows the active app. Apps without a profile use the shared layout." :
                "All apps use the shared layout. Your profiles and exclusions are saved.")
                .font(.roman(15)).lineSpacing(2).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                row(nil)
                Divider()
                if model.profiles.isEmpty {
                    Text(missing.isEmpty ? "Add an application to get started." :
                         "Starter profiles · " + missing.map { $0.1 }.joined(separator: ", "))
                        .font(.roman(15)).lineSpacing(2).foregroundStyle(Color.soft).padding(15)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(model.profilesByName, id: \.bundleID) { profile in
                                row(profile)
                            }
                        }
                    }.frame(height: min(232, CGFloat(model.profiles.count) * 58))
                }
            }.overlay(alignment: .top) { Rule() }.overlay(alignment: .bottom) { Rule() }
            if !missing.isEmpty {
                Menu {
                    ForEach(Session.Placement.allCases, id: \.self) { placement in
                        Button(placement.rawValue) { model.addStarters(missing, at: placement) }
                    }
                } label: {
                    Label("Add starter profiles (\(missing.count))", systemImage: "square.stack.3d.up")
                }.controlSize(.regular).help("Add missing profiles and keep your current layouts.")
            }
            Menu {
                Button("Choose from Mac…") { chooseApp() }
                let candidates = running.filter { model.profiles[$0.0] == nil }
                if !candidates.isEmpty {
                    Divider()
                    ForEach(candidates, id: \.0) { item in
                        Button(item.1) { prepare(item.0, item.1) }
                    }
                }
            } label: {
                Label("Add application", systemImage: "plus.circle.fill")
                    .font(.boldRoman(18)).foregroundStyle(Color.wave)
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.wave.opacity(0.07)))
                    .contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            Text("Select a name to edit its layout. Turn off a switch to disable all gestures in that app.")
                .font(.roman(15)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ profile: AppProfile?) -> some View {
        let name = profile?.displayName ?? "Shared layout"
        let top = (profile?.gestures ?? model.baseGestures).edges[.top].target
        let live = model.activeProfile?.bundleID == profile?.bundleID
        let sub = profile?.enabled == false ? "Gestures disabled" :
            (top.map { "Top edge · " + $0.fullName } ?? "Top edge unassigned")
        return HStack(spacing: 10) {
            Button {
                edit(profile?.bundleID)
            } label: {
                HStack(spacing: 9) {
                    ProfileIcon(id: profile?.bundleID, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(name).font(.boldRoman(17)).lineLimit(1).truncationMode(.middle)
                            if live { Circle().fill(Color.good).frame(width: 6, height: 6) }
                        }
                        Text(sub).font(.roman(15)).foregroundStyle(Color.soft).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Color.soft)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(name).accessibilityValue(sub)
                .help(profile?.bundleID ?? "Layout for apps without a profile")
            if let profile {
                Toggle(name, isOn: Binding(get: { profile.enabled },
                    set: { model.setProfileEnabled(profile.bundleID, enabled: $0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .accessibilityLabel(name + " gestures")
                Button { removing = profile } label: {
                    Image(systemName: "trash").frame(width: 19, height: 25)
                }.buttonStyle(.plain).foregroundStyle(Color.soft)
                    .accessibilityLabel("Remove profile for " + name).help("Remove profile")
            }
        }.frame(height: 58).padding(.horizontal, 10).background(live ? Color.good.opacity(0.055) : .clear)
    }

    private func newProfile(_ id: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                ProfileIcon(id: id, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.boldRoman(18)).lineLimit(1)
                    Text(id).font(.italicRoman(15)).foregroundStyle(Color.soft).lineLimit(1)
                }
            }
            Divider()
            Picker("Starting layout", selection: $template) {
                ForEach(ProfileTemplate.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Text(template == .inherit ? "Start with an independent copy of the shared layout." : template.detail)
                .foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            Text("Edges, corners and sensitivity apply to this profile. Protection and device settings apply to all apps.")
                .font(.roman(15)).lineSpacing(2).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Create profile") {
                    if model.addProfile(id: id, name: name, template: template) { edit(id) }
                    else { error = "The app identifier is invalid or this profile already exists." }
                }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func prepare(_ id: String, _ name: String) {
        if model.profiles[id] != nil { edit(id); return }
        template = ProfileTemplate.suggested(for: id)
        adding = (id, name)
    }

    private func chooseApp() {
        guard let parent = model.panelWindow?.attachedSheet ?? NSApp.keyWindow else { return }
        let dialog = NSOpenPanel()
        dialog.prompt = "Choose"
        dialog.message = "Choose an application to customize its edges and corners."
        dialog.allowedContentTypes = [.applicationBundle]
        dialog.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        dialog.canChooseFiles = true
        dialog.canChooseDirectories = false
        dialog.canCreateDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.beginSheetModal(for: parent) { response in
            guard response == .OK else { return }
            guard let url = dialog.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, bundle.executableURL != nil else {
                error = "Choose a valid Mac application."
                return
            }
            prepare(id, url.deletingPathExtension().lastPathComponent)
        }
    }
}
