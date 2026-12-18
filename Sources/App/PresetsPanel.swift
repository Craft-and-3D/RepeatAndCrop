// The Presets capsule's panel (spec §11): the layouts, with a check mark on each one the
// project matches and a dot on the one applied last once the project has changed since.
// Click one to apply it; Save as Preset… and Edit Presets… below.

import SwiftUI

struct PresetsPanel: View {
    let project: Project
    /// The layout applied last in this window, if any.
    let applied: String?
    let apply: (String) -> Void
    let save: () -> Void
    @Environment(\.openSettings) private var openSettings
    @State private var presets = PresetsStore.loadSeeded()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Click one to apply it to this project.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(presets.listLayouts(), id: \.preset.name) { row in
                        presetRow(row.preset, isDefault: row.isDefault)
                    }
                }
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 4)
            HStack(spacing: 14) {
                Button("Save as Preset…", action: save)
                Button("Edit Presets…") {
                    UserDefaults.standard.set(SettingsView.Tab.layouts.rawValue, forKey: SettingsView.tabKey)
                    openSettings()
                }
            }
            .buttonStyle(.link)
            .padding(.horizontal, 8).padding(.bottom, 2)
        }
        .padding(8)
        // Layouts saved or edited elsewhere (Settings, sync, another window).
        .onReceive(NotificationCenter.default.publisher(for: .settingsChanged)) { _ in presets = PresetsStore.loadSeeded() }
    }

    private func presetRow(_ p: LayoutPreset, isDefault: Bool) -> some View {
        let matches = PresetMatch.matches(project, p)
        let changed = !matches && applied.map { Presets.same($0, p.name) } == true
        return Button { apply(p.name) } label: {
            HStack(spacing: 8) {
                Group {
                    if matches {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                    } else if changed {
                        Circle().fill(Color.orange).frame(width: 6, height: 6)
                    } else {
                        Color.clear
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 14)
                Text(p.name).lineLimit(1)
                if isDefault { Text("Default").font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 8))
        .help(changed ? "Changed since you applied it. Click to apply it again." : "Apply \(p.name)")
        .accessibilityLabel(p.name)
        .accessibilityValue(matches ? "matches this project" : changed ? "changed since applied" : "")
        .accessibilityHint("Applies this preset")
    }
}

/// Whether the project has a layout's settings (spec §11 item 9): only the preset's
/// parts are compared.
enum PresetMatch {
    static func matches(_ project: Project, _ preset: LayoutPreset) -> Bool {
        Presets.matches(project, preset.layout, parts: preset.effectiveParts)
    }
}
