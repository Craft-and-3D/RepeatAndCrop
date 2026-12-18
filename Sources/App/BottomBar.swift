// The floating layout bar: pills that show an icon and the current value (the name is in
// the tooltip) and open one shared panel. Presets sit in a capsule of their own, and the
// selected artwork in another (its panel holds the artwork's own settings). The panel
// stays open while you work on the sheet; once it is open, pointing at another pill
// switches to it, as in a menu bar. The bar sits along the bottom or down the left side
// (Settings ▸ General ▸ Project window); on the left the pills show icons only.

import AppKit
import SwiftUI

enum BarItem: String, Identifiable, CaseIterable {
    case sheet, size, spacing, marks
    /// The Presets capsule and the selected artwork's capsule.
    case presets, artwork
    var id: String { rawValue }

    var popoverWidth: CGFloat {
        switch self {
        case .sheet: return 240
        case .size: return 330
        case .spacing, .marks, .presets: return 290
        case .artwork: return 320
        }
    }

    var title: String {
        switch self {
        case .sheet: return "Sheet"
        case .size: return "Size and count"
        case .spacing: return "Bleed and spacing"
        case .marks: return "Crop marks"
        case .presets: return "Presets"
        case .artwork: return "This artwork"
        }
    }

    /// Ends typing in a text field first, so its value is kept, then runs `body`.
    /// (The fields read typed text when they lose focus, which has to happen while
    /// they are still on screen.)
    @MainActor static func endEditing(then body: @escaping @MainActor () -> Void) {
        if let window = NSApp.keyWindow, window.firstResponder is NSText {
            window.makeFirstResponder(nil)
            DispatchQueue.main.async { body() }
        } else {
            body()
        }
    }
}

/// Where the layout bar sits.
enum BarPosition: String, CaseIterable, Identifiable {
    case bottom, left
    var id: String { rawValue }
    static let storageKey = "barPosition"

    var label: String { self == .bottom ? "Bottom" : "Left side" }

    static var current: BarPosition {
        BarPosition(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .bottom
    }
}

/// Whether pointing at a bar button opens its panel, or only a click does
/// (Settings ▸ General ▸ Project window).
enum BarOpening: String, CaseIterable, Identifiable {
    case hover, click
    var id: String { rawValue }
    static let storageKey = "barOpening"

    var label: String { self == .hover ? "On hover" : "On click" }
}

/// The bar's buttons, by item, so the panel can point at the open one.
private struct BarButtonAnchors: PreferenceKey {
    static let defaultValue: [BarItem: Anchor<CGRect>] = [:]
    static func reduce(value: inout [BarItem: Anchor<CGRect>], nextValue: () -> [BarItem: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct BottomBar: View {
    /// The project as the shown sheet's page group sees it.
    @Binding var project: Project
    /// The whole project, for page group changes.
    @Binding var whole: Project
    @Binding var open: BarItem?
    @Bindable var workspace: Workspace
    /// For the selected artwork's panel.
    let layout: Layout
    var applyLayout: (String) -> Void
    var saveLayout: () -> Void
    var replace: (String) -> Void
    var link: (String) -> Void
    @AppStorage(BarPosition.storageKey) private var positionRaw = BarPosition.bottom.rawValue
    @AppStorage(BarOpening.storageKey) private var openingRaw = BarOpening.hover.rawValue
    /// Opens the pointed-at panel after a short rest (on hover, with no panel open).
    @State private var hoverOpen: Task<Void, Never>?
    /// Dragging the open panel, and where each panel was put (MovablePanel.swift).
    @State private var mover = PanelMover()
    @State private var positions = PanelPositions.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// From the window edge to the bar.
    static let edgeInset: CGFloat = 18
    /// The bar's padding around its buttons.
    private static let barPadding: CGFloat = 6
    /// The panel's pointer, and the space between it and the bar.
    private static let caret = CGSize(width: 18, height: 8)
    private static let caretGap: CGFloat = 4
    /// The panel keeps this far from the window edges.
    private static let margin: CGFloat = 8
    private var vertical: Bool { BarPosition(rawValue: positionRaw) == .left }
    private var opensOnHover: Bool { BarOpening(rawValue: openingRaw) != .click }
    /// How long the pointer rests on a button before its panel opens, with none open.
    private static let hoverDelay: Duration = .milliseconds(300)

    var body: some View {
        UnitsReader { units in
            bar(units)
                .padding(vertical ? .leading : .bottom, Self.edgeInset)
                // Fills the canvas so the panel can be placed anywhere in it; the empty
                // parts take no clicks.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: vertical ? .leading : .bottom)
                .overlayPreferenceValue(BarButtonAnchors.self) { anchors in
                    GeometryReader { proxy in
                        if let item = open, let anchor = anchors[item] {
                            panel(item, button: proxy[anchor], in: proxy.size)
                        }
                    }
                    .coordinateSpace(.named(PanelMover.space))
                    .onPreferenceChange(PanelFrameKey.self) { frame in
                        // Called on the main thread (the closure is only marked Sendable).
                        MainActor.assumeIsolated { mover.frame = frame }
                    }
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.onChange(of: proxy.size, initial: true) { mover.geometry.canvas = proxy.size }
                    }
                }
        }
        // The selection's panel closes with the selection.
        .onChange(of: workspace.selection) { _, id in
            if id == nil, open == .artwork { setOpen(nil) }
        }
        .onAppear { mover.geometry.reserved = barRoom }
        .onChange(of: positionRaw) { mover.geometry.reserved = barRoom }
        .onChange(of: open) { mover.cancelDrag() }
        .focusedSceneValue(\.openBarPanel, OpenBarPanel(key: open?.rawValue))
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: open)
        .background {
            // Esc closes the panel (only while it is open).
            if open != nil {
                Button("Close Panel") { setOpen(nil) }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private func bar(_ units: Units) -> some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return stack {
            if let art = selectedArtwork {
                selectionCapsule(art)
            }
            layoutCapsule(units)
            presetsCapsule
        }
    }

    /// Tools, then one pill per group of settings.
    private func layoutCapsule(_ units: Units) -> some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return stack {
            ToolButtons(workspace: workspace, vertical: vertical)
            Divider().frame(width: vertical ? 22 : nil, height: vertical ? nil : 22)
            pill(.sheet, value: BarValues.sheet(project, units))
            pill(.size, value: BarValues.size(project, units))
            pill(.spacing, value: BarValues.spacing(project, units))
            pill(.marks, value: BarValues.marks(project))
        }
        .barCapsule(padding: Self.barPadding)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layout")
    }

    private var presetsCapsule: some View {
        button(.presets, value: presetsValue) {
            Image(systemName: "square.stack.3d.up").font(.system(size: 15))
        }
        .barCapsule(padding: Self.barPadding)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Presets")
    }

    private func selectionCapsule(_ art: Project.Artwork) -> some View {
        button(.artwork, value: art.name) {
            ArtworkThumb(image: workspace.thumbnail(art), height: 14)
        }
        .barCapsule(padding: Self.barPadding, accent: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection")
    }

    private var selectedArtwork: Project.Artwork? {
        workspace.selection.flatMap { id in project.artwork.first { $0.id == id } }
    }

    /// The layout applied last while the project still has its settings, with a dot once
    /// it has changed; else the first layout the project matches; else None.
    private var presetsValue: String {
        let presets = PresetsStore.loadSeeded()
        if let name = workspace.appliedLayout, let l = presets.layout(named: name) {
            return PresetMatch.matches(project, l) ? l.name : "\(l.name) •"
        }
        return presets.listLayouts().first { PresetMatch.matches(project, $0.preset) }?.preset.name ?? "None"
    }

    /// The room the bar takes along its edge, which panels in corners keep clear of.
    private var barRoom: EdgeInsets {
        let room = Self.edgeInset + 36 + 2 * Self.barPadding
        return vertical ? EdgeInsets(top: 0, leading: room, bottom: 0, trailing: 0)
            : EdgeInsets(top: 0, leading: 0, bottom: room, trailing: 0)
    }

    private func setOpen(_ item: BarItem?) {
        guard item != open else { return }
        BarItem.endEditing { open = item }
    }

    /// On hover: with a panel open, pointing at another button switches to it at once (as
    /// in a menu bar); with none open, resting on a button opens its panel. On click:
    /// pointing does nothing.
    private func hovered(_ item: BarItem, inside: Bool) {
        hoverOpen?.cancel()
        hoverOpen = nil
        guard inside, opensOnHover, open != item else { return }
        if open != nil { setOpen(item); return }
        hoverOpen = Task { @MainActor in
            try? await Task.sleep(for: Self.hoverDelay)
            guard !Task.isCancelled else { return }
            setOpen(item)
        }
    }

    private func pill(_ item: BarItem, value: String) -> some View {
        button(item, value: value) { BarIcon(item: item).frame(width: 18, height: 18) }
    }

    private func button<Icon: View>(_ item: BarItem, value: String, @ViewBuilder icon: @escaping () -> Icon) -> some View {
        // A click on the open panel's button keeps it open (it may have opened on hover
        // a moment before). Escape, a click on the canvas or the menu command close it.
        BarPill(label: item.title, value: value, isOpen: open == item, showsValue: !vertical,
                action: { hoverOpen?.cancel(); setOpen(item) },
                hover: { inside in hovered(item, inside: inside) },
                icon: icon)
            .anchorPreference(key: BarButtonAnchors.self, value: .bounds) { [item: $0] }
    }

    // MARK: The panel

    /// The open panel and its pointer, placed by the open button: above it with the bar
    /// along the bottom, to its right with the bar on the left. The panel keeps inside
    /// the canvas; the pointer stays on the button. A panel that was moved (dragged, or put
    /// in a corner) sits there instead, without the pointer; it stays the same view, so a
    /// drag that starts by the bar goes on and typing isn't lost.
    private func panel(_ item: BarItem, button: CGRect, in size: CGSize) -> some View {
        let spot = mover.spot(for: item.rawValue, in: positions)
        let moved = PanelGeometry(canvas: size, reserved: barRoom)
        let reach = Self.barPadding + Self.caretGap
        let caret = Self.caret
        // The pointer's box (before it is turned for the left side).
        let caretFrame = vertical
            ? CGRect(x: button.maxX + reach, y: button.midY - caret.width / 2, width: caret.height, height: caret.width)
            : CGRect(x: button.midX - caret.width / 2, y: button.minY - reach - caret.height, width: caret.width, height: caret.height)
        let m = Self.margin
        func clamp(_ v: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat { max(m, min(v, room - length - m)) }

        return ZStack(alignment: .topLeading) {
            // Pins the alignment line to the canvas corner, so the guides below are
            // canvas positions. (It draws nothing and takes no clicks.)
            Color.clear.frame(width: size.width, height: size.height)
            panelBody(item, maxHeight: max(200, size.height - 140))
                .alignmentGuide(.leading) { d in
                    if let spot { return -moved.origin(spot, size: CGSize(width: d.width, height: d.height)).x }
                    // The pointer overlaps the panel's border by a point, hiding it there.
                    return -(vertical ? caretFrame.maxX - 1 : clamp(button.midX - d.width / 2, d.width, size.width))
                }
                .alignmentGuide(.top) { d in
                    if let spot { return -moved.origin(spot, size: CGSize(width: d.width, height: d.height)).y }
                    return -(vertical ? clamp(button.midY - d.height / 2, d.height, size.height) : caretFrame.minY + 1 - d.height)
                }
            if spot == nil {
                PanelCaret(edge: vertical ? .leading : .bottom)
                    .frame(width: caretFrame.width, height: caretFrame.height)
                    .alignmentGuide(.leading) { _ in -caretFrame.minX }
                    .alignmentGuide(.top) { _ in -caretFrame.minY }
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .transition(.opacity)
    }

    private func panelBody(_ item: BarItem, maxHeight: CGFloat) -> some View {
        // As narrow as each one's controls allow (long notes wrap instead of widening it).
        VStack(spacing: 0) {
            // Drag here to move the panel; rest on the grip for the Move menu.
            PanelHeader(key: item.rawValue, title: item.title, mover: mover)
            if item == .sheet {
                content(item).frame(minWidth: 220).fixedSize(horizontal: true, vertical: false)
            } else if item == .artwork {
                // The artwork's settings are the tallest: they scroll when the window is short.
                ViewThatFits(in: .vertical) {
                    content(item)
                    ScrollView { content(item) }
                }
                .frame(width: item.popoverWidth)
                .frame(maxHeight: maxHeight)
            } else {
                content(item).frame(width: item.popoverWidth)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .background { PanelBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .floatingBorder(12)
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.title)
        .measuredPanelFrame()
    }

    @ViewBuilder private func content(_ item: BarItem) -> some View {
        switch item {
        case .sheet: SheetMenu(project: $project, whole: $whole, workspace: workspace)
        case .size: SizePopover(project: $project, firstArtwork: project.artwork.first.flatMap { a in workspace.info(a)?.turned(for: a) },
                                fitMatters: project.artwork.isEmpty || project.artwork.contains { ArtworkShape.fitMatters($0, in: project, info: workspace.info($0)) })
        case .spacing: SpacingPopover(project: $project)
        case .marks: MarksPopover(project: $project)
        case .presets:
            PresetsPanel(project: project, applied: workspace.appliedLayout,
                         apply: { name in applyLayout(name) }, save: saveLayout)
        case .artwork:
            InspectorView(project: $project, layout: layout, workspace: workspace, replace: replace, link: link)
        }
    }
}

/// The panel's pointer: a small triangle in the panel's color, pointing at the button
/// (down for the bottom bar, left for the side bar), with the border on its two sides.
private struct PanelCaret: View {
    let edge: Edge
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        PanelBackground()
            .clipShape(CaretShape(edge: edge))
            .overlay(CaretShape(edge: edge, open: true)
                .stroke(contrast == .increased ? AnyShapeStyle(Color.primary.opacity(0.6)) : AnyShapeStyle(.separator),
                        lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

/// The panel's background: the system's frosted glass (popover thickness) under a tint
/// of the window color. The sheet under it is always white, which would turn dark mode's
/// glass gray, so dark mode takes more tint. The system makes the glass solid with
/// Reduce Transparency and stronger with Increase Contrast.
private struct PanelBackground: View {
    /// How much of the window color lies over the glass, by mode.
    static let darkTint = 0.65
    static let lightTint = 0.3
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            Color(nsColor: .windowBackgroundColor).opacity(scheme == .dark ? Self.darkTint : Self.lightTint)
        }
    }
}

private struct CaretShape: Shape {
    let edge: Edge
    /// Only the two sides, for the border (the base meets the panel).
    var open = false

    func path(in r: CGRect) -> Path {
        var p = Path()
        let (base1, tip, base2): (CGPoint, CGPoint, CGPoint) = edge == .bottom
            ? (CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.maxX, y: r.minY))
            : (CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: base1); p.addLine(to: tip); p.addLine(to: base2)
        if !open { p.closeSubpath() }
        return p
    }
}

// MARK: - Popovers

/// Bleed and spacing: everything about the room around each item and on the sheet.
struct SpacingPopover: View {
    @Binding var project: Project
    var body: some View {
        Form {
            Section("Bleed") {
                Toggle("Bleed", isOn: bleedOn)
                    .help("Off: no bleed. On: the last bleed you used comes back.")
                    .findable("bleed.on")
                if project.grid.bleed > 0 {
                    LengthField(title: "Amount", mm: $project.grid.bleed, range: 0...100)
                        .accessibilityLabel("Bleed amount")
                        .findable("bleed.amount")
                    Toggle("Size includes bleed", isOn: bleedInside)
                        .help("On: the bleed is taken from the size. Off: it is added around it.")
                        .findable("bleed.inside")
                    Toggle("Keep proportions", isOn: proportional).findable("bleed.proportional")
                        .help("The longer side gets more bleed and the shorter side less, between half and one and a half times the bleed, so the card keeps its shape.")
                    if project.grid.bleedProportional == true {
                        Text("The longer side gets more bleed, so the card keeps its shape.").font(.caption).foregroundStyle(.secondary)
                    }
                    UnitsReader { units in
                        Text(bleedSummary(units)).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section("Gaps") {
                Toggle("Gaps", isOn: gapsOn)
                    .help("Off: the items touch. On: the last gaps you used come back.")
                    .findable("gaps.on")
                if gapsAreOn {
                    LengthField(title: "Across", mm: $project.spacing.gapX, range: 0...1000).findable("gaps.across")
                    LengthField(title: "Down", mm: $project.spacing.gapY, range: 0...1000).findable("gaps.down")
                }
            }
            Section("Sheet") {
                LengthField(title: "Margin", mm: $project.sheet.margin, range: 0...1000).findable("margin")
                Toggle("Center on the sheet", isOn: $project.spacing.center).findable("center")
                Toggle("Background color", isOn: hasBackground).findable("background")
                if project.sheet.background != nil {
                    ColorPicker("Color", selection: background, supportsOpacity: false)
                        .accessibilityLabel("Background color")
                }
            }
        }
        .popoverForm()
        // Amounts typed in are kept too, so a switch brings back the latest.
        .onChange(of: project.grid.bleed) { LastAmounts.keep(project) }
        .onChange(of: project.spacing.gapX) { LastAmounts.keep(project) }
        .onChange(of: project.spacing.gapY) { LastAmounts.keep(project) }
    }

    private var proportional: Binding<Bool> {
        $project.keepBleedProportions
    }

    // Bleed and gaps switches (spec §11 interface conventions): off writes 0, on writes
    // back the last amounts above 0, kept in this Mac's preferences.
    private var gapsAreOn: Bool { project.spacing.gapX > 0 || project.spacing.gapY > 0 }

    private var bleedOn: Binding<Bool> {
        Binding(get: { project.grid.bleed > 0 }, set: { on in
            guard on != (project.grid.bleed > 0) else { return }
            LastAmounts.keep(project)
            BarItem.endEditing { project.grid.bleed = on ? LastAmounts.bleed : 0 }
        })
    }

    private var gapsOn: Binding<Bool> {
        Binding(get: { gapsAreOn }, set: { on in
            guard on != gapsAreOn else { return }
            LastAmounts.keep(project)
            BarItem.endEditing {
                let (x, y) = on ? LastAmounts.gaps : (0, 0)
                project.spacing.gapX = x
                project.spacing.gapY = y
            }
        })
    }

    /// "The final size will be 79 × 49 mm (85 × 55 mm with bleed)", plus the bleed per
    /// side when it differs, for the shared size.
    private func bleedSummary(_ units: Units) -> String {
        let sheet = SheetGeometry(project)
        let g = SizeSettings(project.grid)
        let s = Resolver.scale(g, printableWidth: sheet.printableWidth, printableHeight: sheet.printableHeight,
                               gapX: project.spacing.gapX, gapY: project.spacing.gapY)
        let (bx, by) = g.bleeds
        let (w, h) = (g.w * s, g.h * s)
        let trim = g.bleedModel == .inside ? (w - 2 * bx, h - 2 * by) : (w, h)
        let box = g.bleedModel == .inside ? (w, h) : (w + 2 * bx, h + 2 * by)
        guard trim.0 > 0, trim.1 > 0 else { return "The bleed is larger than the size: nothing is left to cut." }
        var text = "The final size will be \(units.format(trim.0, trim.1))"
        if g.bleed > 0 { text += " (\(units.format(box.0, box.1)) with bleed)" }
        text += "."
        if g.bleed > 0 && abs(bx - by) > 0.0005 {
            text += " Bleed \(units.format(bx)) left and right, \(units.format(by)) top and bottom."
        }
        return text
    }

    private var bleedInside: Binding<Bool> {
        $project.bleedInside
    }

    private var hasBackground: Binding<Bool> {
        $project.hasBackground
    }

    private var background: Binding<Color> {
        Binding(get: { Color(hex: project.sheet.background ?? "#FFFFFF") }, set: { project.sheet.background = $0.hex })
    }
}

enum MarksPreset: String, CaseIterable, Identifiable {
    case none, guillotine, everyCard, crosses, guillotineCrosses, everyCardCrosses, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .guillotine: return "Page edges"
        case .everyCard: return "Around each item"
        case .crosses: return "Crosses over the items"
        case .guillotineCrosses: return "Page edges + crosses"
        case .everyCardCrosses: return "Around each item + crosses"
        case .custom: return "Custom"
        }
    }

    /// The menu adds a hint where the name alone may not say what it's for.
    var menuLabel: String {
        self == .guillotine ? "Page edges (for a guillotine)" : label
    }

    static func of(_ m: Project.Marks) -> MarksPreset {
        switch (m.outer.enabled, m.outer.style, m.inner.enabled) {
        case (false, _, false): return .none
        case (true, .edge, false): return .guillotine
        case (true, .item, false): return .everyCard
        case (false, _, true): return .crosses
        case (true, .edge, true): return .guillotineCrosses
        case (true, .item, true): return .everyCardCrosses
        }
    }

    func apply(to m: inout Project.Marks) {
        switch self {
        case .none: m.outer.enabled = false; m.inner.enabled = false
        case .guillotine: m.outer.enabled = true; m.outer.style = .edge; m.inner.enabled = false
        case .everyCard: m.outer.enabled = true; m.outer.style = .item; m.inner.enabled = false
        case .crosses: m.outer.enabled = false; m.inner.enabled = true
        case .guillotineCrosses: m.outer.enabled = true; m.outer.style = .edge; m.inner.enabled = true
        case .everyCardCrosses: m.outer.enabled = true; m.outer.style = .item; m.inner.enabled = true
        case .custom: break
        }
    }
}

struct MarksPopover: View {
    @Binding var project: Project

    var body: some View {
        Form {
            Picker("Marks", selection: preset) {
                ForEach(MarksPreset.allCases.filter { $0 != .custom || MarksPreset.of(project.marks) == .custom }) {
                    Text($0.menuLabel).tag($0)
                }
            }
            .findable("marks.preset")
            // Each kind of mark gets its own section, named after it, so it's clear
            // which setting belongs to which.
            if project.marks.outer.enabled {
                Section(project.marks.outer.style == .edge ? "Page edge lines" : "Lines around each item") {
                    LengthField(title: "Distance from the cut", mm: $project.marks.outer.offset, range: 0...100).findable("marks.offset")
                    LengthField(title: "Line length", mm: $project.marks.outer.length, range: 0.1...100).findable("marks.length")
                }
            }
            if project.marks.inner.enabled {
                Section("Crosses over the items") {
                    LengthField(title: "Cross size", mm: $project.marks.inner.size, range: 0.1...100).findable("marks.cross")
                }
            }
            if project.marks.outer.enabled || project.marks.inner.enabled {
                Section("Look (all marks)") {
                    NumberField(title: "Weight", value: $project.marks.weight, suffix: "pt", range: 0.05...10, step: 0.05).findable("marks.weight")
                    Toggle("Automatic color (black or white)", isOn: autoColor).findable("marks.autoColor")
                    if project.marks.color != "auto" {
                        ColorPicker("Color", selection: color, supportsOpacity: false)
                            .accessibilityLabel("Mark color")
                            .findable("marks.color")
                    }
                    Toggle("White outline", isOn: $project.marks.outline).findable("marks.outline")
                }
            }
        }
        .popoverForm()
    }

    private var preset: Binding<MarksPreset> {
        Binding(get: { MarksPreset.of(project.marks) }, set: { $0.apply(to: &project.marks) })
    }

    private var autoColor: Binding<Bool> {
        $project.automaticMarkColour
    }

    private var color: Binding<Color> {
        Binding(get: { Color(hex: project.marks.color) }, set: { project.marks.color = $0.hex })
    }
}

extension View {
    /// The look every settings popover shares: a grouped form as tall as its content.
    func popoverForm() -> some View {
        formStyle(.grouped)
            // The panel draws the background (see `PanelBackground`).
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The bottom bar's icons, drawn from the mock (18 × 18, 1.4 stroke).
struct BarIcon: View {
    let item: BarItem

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 18
            ctx.scaleBy(x: k, y: k)
            let style = StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            let ink = GraphicsContext.Shading.foreground
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
            }
            switch item {
            case .sheet:
                var p = Path()
                p.move(to: CGPoint(x: 4, y: 1.75)); p.addLine(to: CGPoint(x: 11, y: 1.75)); p.addLine(to: CGPoint(x: 14, y: 4.75))
                p.addLine(to: CGPoint(x: 14, y: 16.25)); p.addLine(to: CGPoint(x: 4, y: 16.25)); p.closeSubpath()
                p.move(to: CGPoint(x: 11, y: 1.75)); p.addLine(to: CGPoint(x: 11, y: 4.75)); p.addLine(to: CGPoint(x: 14, y: 4.75))
                ctx.stroke(p, with: ink, style: style)
            case .size:
                for (x, y) in [(2.5, 3.5), (10, 3.5), (2.5, 10.5), (10, 10.5)] {
                    ctx.stroke(rect(x, y, 5.5, 4, 1), with: ink, style: style)
                }
            case .spacing:
                // Bleed and spacing: the artwork box inside its dashed bleed.
                ctx.stroke(rect(5, 5, 8, 8, 1), with: ink, style: style)
                ctx.stroke(rect(2, 2, 14, 14, 2), with: ink, style: StrokeStyle(lineWidth: 1.4, dash: [2, 2]))
            case .marks:
                var p = Path()
                for (x1, y1, x2, y2) in [(5.0, 1.5, 5.0, 5.5), (1.5, 5, 5.5, 5), (13, 1.5, 13, 5.5), (16.5, 5, 12.5, 5),
                                         (5, 16.5, 5, 12.5), (1.5, 13, 5.5, 13), (13, 16.5, 13, 12.5), (16.5, 13, 12.5, 13)] {
                    p.move(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x2, y: y2))
                }
                ctx.stroke(p, with: ink, style: style)
            case .presets, .artwork:
                break   // their pills show a symbol and a thumbnail
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bottom right: the sheet pager (with more than one sheet) and the zoom as a
/// percentage of real size, with a menu.
struct ZoomControl: View {
    @Bindable var workspace: Workspace
    let sheets: Int

    var body: some View {
        HStack(spacing: 2) {
            if sheets > 1 {
                let i = min(workspace.sheetIndex, sheets - 1)
                Button { workspace.sheetIndex = i - 1 } label: { Image(systemName: "chevron.left").frame(width: 24, height: 28) }
                    .disabled(i == 0).accessibilityLabel("Previous sheet")
                Text("\(i + 1) / \(sheets)").monospacedDigit().foregroundStyle(.primary.opacity(0.85))
                    .accessibilityLabel("Sheet \(i + 1) of \(sheets)")
                Button { workspace.sheetIndex = i + 1 } label: { Image(systemName: "chevron.right").frame(width: 24, height: 28) }
                    .disabled(i >= sheets - 1).accessibilityLabel("Next sheet")
                Divider().frame(height: 18).padding(.horizontal, 4)
            }
            Menu {
                Button("Zoom In") { workspace.setZoom(workspace.zoom * 1.25) }
                Button("Zoom Out") { workspace.setZoom(workspace.zoom / 1.25) }
                Button("Zoom to Fit") { workspace.setZoom(1) }
                Divider()
                Button("Actual Size") { workspace.setZoomPercent(100) }
                Button("200%") { workspace.setZoomPercent(200) }
            } label: {
                Text("\(workspace.zoomPercent)%").monospacedDigit()
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel("Zoom")
            .accessibilityValue("\(workspace.zoomPercent) percent")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 13))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.floatingSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .floatingBorder(14)
        .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}

extension Color {
    /// Behind the sheet: in dark mode clearly darker than the sidebar and the bars.
    static let canvas = Color(nsColor: NSColor(name: "canvas") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.10, alpha: 1) : .underPageBackgroundColor
    })

    /// The floating bars (bottom bar, zoom): in dark mode lighter than the canvas.
    static let floatingSurface = Color(nsColor: NSColor(name: "floatingSurface") { a in
        // Fully opaque when Reduce Transparency is on.
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        return a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.20, alpha: opaque ? 1 : 0.96) : NSColor(white: 1, alpha: opaque ? 1 : 0.9)
    })
}

/// Select and Hand, as in design tools: select and move items, or drag the zoomed sheet
/// around. (No single-key shortcuts: they would fire while typing in a field.)
struct ToolButtons: View {
    @Bindable var workspace: Workspace
    var vertical = false

    var body: some View {
        (vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))) {
            tool(.select, symbol: "cursorarrow", filled: "cursorarrow", label: "Select and move")
            tool(.hand, symbol: "hand.raised", filled: "hand.raised.fill", label: "Hand: drag the zoomed sheet")
        }
    }

    private func tool(_ t: Workspace.Tool, symbol: String, filled: String, label: String) -> some View {
        let on = workspace.tool == t
        return Button { workspace.tool = t } label: {
            Image(systemName: on ? filled : symbol)
                .font(.system(size: 15))
                // The system's open-hand pointer has its thumb on the right; the symbol
                // has it on the left. Mirror it so the button and the pointer match.
                .scaleEffect(x: t == .hand ? -1 : 1, y: 1)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 10))
        .focusEffectDisabled()
        .foregroundStyle(on ? Color.accentColor : Color.primary)
        .background(on ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .toolTip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The border of floating bars: stronger when Increase Contrast is on.
struct FloatingBorder: ViewModifier {
    var cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(contrast == .increased ? AnyShapeStyle(Color.primary.opacity(0.6)) : AnyShapeStyle(.separator),
                          lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

extension View {
    func floatingBorder(_ cornerRadius: CGFloat) -> some View { modifier(FloatingBorder(cornerRadius: cornerRadius)) }
}

/// The last bleed and gaps above 0, for the Bleed and Gaps switches (spec §11 interface
/// conventions). A preference of this Mac, never part of a project. With none kept yet:
/// 3 mm bleed and §10's 4 × 4 mm gaps.
enum LastAmounts {
    static let bleedKey = "lastBleed"
    static let gapXKey = "lastGapX"
    static let gapYKey = "lastGapY"
    static let defaultBleed = 3.0
    static let defaultGaps = (4.0, 4.0)

    /// A kept length, if it is a usable one (the preferences are not trusted blindly).
    private static func stored(_ key: String) -> Double? {
        guard let v = UserDefaults.standard.object(forKey: key) as? NSNumber else { return nil }
        let d = v.doubleValue
        return d.isFinite && d >= 0 && d <= 5000 ? d : nil
    }

    static var bleed: Double {
        guard let b = stored(bleedKey), b > 0 else { return defaultBleed }
        return b
    }

    static var gaps: (Double, Double) {
        guard let x = stored(gapXKey), let y = stored(gapYKey), x > 0 || y > 0 else { return defaultGaps }
        return (x, y)
    }

    /// Keeps the project's bleed and gaps that are above 0.
    static func keep(_ project: Project) {
        let d = UserDefaults.standard
        if project.grid.bleed > 0 { d.set(project.grid.bleed, forKey: bleedKey) }
        let (x, y) = (project.spacing.gapX, project.spacing.gapY)
        if x > 0 || y > 0 {
            d.set(x, forKey: gapXKey)
            d.set(y, forKey: gapYKey)
        }
    }
}

