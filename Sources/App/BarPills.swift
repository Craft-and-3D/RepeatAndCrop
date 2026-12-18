// The floating bar's pills and capsules (spec §11 interface conventions): each pill shows
// its icon and the current value on one line; its name is in the tooltip and for
// VoiceOver. Presets and the selected artwork sit in capsules of their own beside the
// layout capsule.

import SwiftUI

/// One pill: icon, then the value (one line, truncated in the middle when long).
struct BarPill<Icon: View>: View {
    let label: String
    let value: String
    let isOpen: Bool
    /// The left-side bar shows icons only (the value is in the tooltip).
    var showsValue = true
    let action: () -> Void
    let hover: (Bool) -> Void
    @ViewBuilder let icon: () -> Icon

    /// The widest a value gets before it is shortened.
    static var maxValueWidth: CGFloat { 190 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                icon().frame(minWidth: 18, minHeight: 18)
                if showsValue {
                    Text(value)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: Self.maxValueWidth, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, showsValue ? 10 : 0)
            .frame(minWidth: 36, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 10))
        .focusEffectDisabled()
        .foregroundStyle(isOpen ? Color.accentColor : Color.primary)
        .background(isOpen ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .onHover(perform: hover)
        .toolTip(showsValue ? label : "\(label): \(value)")
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? "\(value), open" : value)
    }
}

extension View {
    /// The look of the bar's capsules: the floating surface, border and shadow.
    func barCapsule(padding: CGFloat = 6, accent: Bool = false) -> some View {
        self.padding(padding)
            .background(Color.floatingSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .floatingBorder(16)
            .overlay {
                // The selection capsule's edge takes the accent color, as selected items do.
                if accent {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}

/// The values the layout pills show.
enum BarValues {
    static func sheet(_ project: Project, _ units: Units) -> String {
        let name = project.sheet.size.preset ?? units.format(project.sheet.size.w, project.sheet.size.h)
        return "\(name) \(project.sheet.orientation.rawValue)"
    }

    static func size(_ project: Project, _ units: Units) -> String {
        SizePhrase.describe(project, units: units)
    }

    /// "Bleed 3 mm, gap 4 mm", with "off" for a switch that is off.
    static func spacing(_ project: Project, _ units: Units) -> String {
        let bleed = project.grid.bleed > 0 ? units.format(project.grid.bleed) : "off"
        let (x, y) = (project.spacing.gapX, project.spacing.gapY)
        let gap = x <= 0 && y <= 0 ? "off" : abs(x - y) < 0.0005 ? units.format(x) : "\(units.format(x)) × \(units.format(y))"
        return "Bleed \(bleed), gap \(gap)"
    }

    static func marks(_ project: Project) -> String {
        MarksPreset.of(project.marks).label
    }
}
