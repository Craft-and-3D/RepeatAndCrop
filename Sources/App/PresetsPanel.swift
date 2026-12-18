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

/// Whether the project has a layout's settings (spec §11): lengths within 0.001 mm,
/// size preset labels ignored, an absent `autoTurn` counts as on and an absent
/// `bleedProportional` as off.
// PR1: partial presets add `parts` and `Presets.matches(project, layout, parts)`; switch
// to that once both are merged, so a partial preset matches on its parts only.
enum PresetMatch {
    static func matches(_ project: Project, _ preset: LayoutPreset) -> Bool {
        guard let a = normalized(LayoutSettings(project)), let b = normalized(preset.layout) else { return false }
        return same(a, b)
    }

    private static func normalized(_ l: LayoutSettings) -> Any? {
        guard let data = try? JSONEncoder().encode(l),
              var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if var grid = json["grid"] as? [String: Any] {
            if grid["autoTurn"] == nil { grid["autoTurn"] = true }
            if grid["bleedProportional"] == nil { grid["bleedProportional"] = false }
            json["grid"] = grid
        }
        return json
    }

    private static func same(_ a: Any, _ b: Any, key: String? = nil) -> Bool {
        switch (a, b) {
        case let (x as [String: Any], y as [String: Any]):
            let keys = Set(x.keys).union(y.keys).subtracting(["preset"])
            return keys.allSatisfy { k in
                guard let xv = x[k], let yv = y[k] else { return false }
                return same(xv, yv, key: k)
            }
        case let (x as [Any], y as [Any]):
            return x.count == y.count && zip(x, y).allSatisfy { same($0, $1) }
        case let (x as NSNumber, y as NSNumber):
            // Booleans come through as numbers too; 0.0005 covers the 0.001 mm rounding.
            return abs(x.doubleValue - y.doubleValue) < 0.0005
        case let (x as String, y as String):
            return x == y
        default:
            return a is NSNull && b is NSNull
        }
    }
}
