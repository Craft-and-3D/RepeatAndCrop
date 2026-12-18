// Movable bar panels. A panel opens by its bar button; when it covers something, drag it
// by its header to move it out of the way without closing it. Each panel remembers where
// it was put (UserDefaults `panelPositions`, on this Mac only, like `barPosition`).
//
// Following the window's green button (macOS HIG): resting the pointer on the header's
// grip, or pressing Return or Space on it, opens a small Move menu: the four corners of
// the canvas and Return to Bar. Window ▸ Move Panel does the same from the menu bar, and
// Settings ▸ General ▸ Project window ▸ Reset Panel Positions puts every panel back.

import AppKit
import Observation
import SwiftUI

/// A corner of the canvas a panel can go to.
enum PanelCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }

    var label: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }

    /// The window-tiling look of the green button's menu.
    var symbol: String {
        switch self {
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        }
    }
}

/// Where a moved panel sits. No spot means by its bar button, with the pointer.
enum PanelSpot: Equatable {
    case corner(PanelCorner)
    /// The panel's top-left corner in the canvas, in points.
    case point(CGPoint)

    /// Stored as `topLeft`… or `x,y`.
    var stored: String {
        switch self {
        case .corner(let c): return c.rawValue
        case .point(let p): return "\(Double(p.x)),\(Double(p.y))"
        }
    }

    init?(stored: String) {
        if let c = PanelCorner(rawValue: stored) { self = .corner(c); return }
        let parts = stored.split(separator: ",")
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]),
              x.isFinite, y.isFinite, abs(x) < 100_000, abs(y) < 100_000 else { return nil }
        self = .point(CGPoint(x: x, y: y))
    }
}

/// Every panel's remembered spot, shared by all project windows.
@MainActor
@Observable
final class PanelPositions {
    static let shared = PanelPositions()
    static let storageKey = "panelPositions"

    private(set) var spots: [String: PanelSpot] = [:]

    init() {
        let raw = UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        spots = raw.compactMapValues { PanelSpot(stored: $0) }
    }

    var isEmpty: Bool { spots.isEmpty }

    func spot(for key: String) -> PanelSpot? { spots[key] }

    /// Nil returns the panel to the bar.
    func set(_ spot: PanelSpot?, for key: String) {
        guard spots[key] != spot else { return }
        spots[key] = spot
        save()
    }

    /// Settings ▸ General ▸ Reset Panel Positions.
    func resetAll() {
        spots = [:]
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    private func save() {
        if spots.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else {
            UserDefaults.standard.set(spots.mapValues(\.stored), forKey: Self.storageKey)
        }
    }
}

/// Where a moved panel goes in a canvas of `canvas` size. `reserved` is the room the bar
/// takes along its edge, which the corners keep clear of (a dragged panel may go anywhere).
struct PanelGeometry {
    var canvas: CGSize
    var reserved: EdgeInsets
    static let margin: CGFloat = 8

    /// The panel's top-left corner for `spot`, kept inside the canvas.
    func origin(_ spot: PanelSpot, size: CGSize) -> CGPoint {
        let m = Self.margin
        switch spot {
        case .point(let p):
            return clamp(p, size: size)
        case .corner(let c):
            let left = reserved.leading + m
            let right = canvas.width - reserved.trailing - size.width - m
            let top = reserved.top + m
            let bottom = canvas.height - reserved.bottom - size.height - m
            let p: CGPoint
            switch c {
            case .topLeft: p = CGPoint(x: left, y: top)
            case .topRight: p = CGPoint(x: right, y: top)
            case .bottomLeft: p = CGPoint(x: left, y: bottom)
            case .bottomRight: p = CGPoint(x: right, y: bottom)
            }
            return clamp(p, size: size)
        }
    }

    func clamp(_ p: CGPoint, size: CGSize) -> CGPoint {
        let m = Self.margin
        func one(_ v: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat { max(m, min(v, room - length - m)) }
        return CGPoint(x: one(p.x, size.width, canvas.width), y: one(p.y, size.height, canvas.height))
    }
}

/// One bar's drag in progress and what it needs to know about the open panel.
@MainActor
@Observable
final class PanelMover {
    /// The coordinate space the panel is measured and dragged in: the bar's canvas.
    nonisolated static let space = "barPanelCanvas"

    var geometry = PanelGeometry(canvas: .zero, reserved: EdgeInsets())
    /// The open panel's frame in the canvas (measured).
    var frame: CGRect = .zero
    /// The panel's top-left corner while it is being dragged.
    private(set) var live: CGPoint?
    @ObservationIgnored private var dragOrigin: CGPoint?

    var isDragging: Bool { live != nil }

    /// The spot to show the panel at: the drag in progress, else the remembered one.
    func spot(for key: String, in positions: PanelPositions) -> PanelSpot? {
        if let live { return .point(live) }
        return positions.spot(for: key)
    }

    func drag(by translation: CGSize) {
        if dragOrigin == nil { dragOrigin = frame.origin }
        guard let o = dragOrigin else { return }
        live = geometry.clamp(CGPoint(x: o.x + translation.width, y: o.y + translation.height), size: frame.size)
    }

    func endDrag(key: String) {
        if let p = live { PanelPositions.shared.set(.point(p), for: key) }
        live = nil
        dragOrigin = nil
    }

    func cancelDrag() {
        live = nil
        dragOrigin = nil
    }

    /// Arrow keys on the grip: from where the panel is now (by the bar too).
    func nudge(dx: CGFloat, dy: CGFloat, key: String) {
        let p = geometry.clamp(CGPoint(x: frame.minX + dx, y: frame.minY + dy), size: frame.size)
        PanelPositions.shared.set(.point(p), for: key)
    }
}

/// The open panel's frame in the canvas.
struct PanelFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

extension View {
    /// Reports this panel's frame in the bar's canvas (see `PanelMover.space`).
    func measuredPanelFrame() -> some View {
        background {
            GeometryReader { p in
                Color.clear.preference(key: PanelFrameKey.self, value: p.frame(in: .named(PanelMover.space)))
            }
        }
    }
}

// MARK: - The header

/// A panel's header: its name and a grip. Drag anywhere on it to move the panel; rest on
/// the grip (or press Return or Space on it) for the Move menu; arrow keys on the focused
/// grip nudge the panel (Shift for bigger steps).
struct PanelHeader: View {
    let key: String
    let title: String
    let mover: PanelMover
    @State private var positions = PanelPositions.shared
    @State private var showMove = false
    @State private var hoverTask: Task<Void, Never>?
    @State private var handCursor = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long the pointer rests on the grip before the Move menu opens (as on the
    /// window's green button).
    static let longHover: Duration = .milliseconds(700)

    var body: some View {
        HStack(spacing: 6) {
            grip
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { inside in setHandCursor(inside) }
        .onDisappear { setHandCursor(false); hoverTask?.cancel() }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named(PanelMover.space))
                .onChanged { value in
                    hoverTask?.cancel()
                    showMove = false
                    mover.drag(by: value.translation)
                }
                .onEnded { _ in mover.endDrag(key: key) }
        )
    }

    private var grip: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 18)
            .background(showMove ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
            .overlay(SubtleFocusRing(cornerRadius: 5))
            .focusable()
            .onHover { inside in restOnGrip(inside) }
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .space]) { press in
                keyPressed(press)
            }
            .popover(isPresented: $showMove, arrowEdge: .bottom) {
                MovePanelMenu(at: positions.spot(for: key)) { spot in move(to: spot) }
            }
            .toolTip("Drag to move. Rest here for positions.")
            .accessibilityElement()
            .accessibilityLabel("Move \(title) panel")
            .accessibilityValue(placeDescription)
            .accessibilityHint("Arrow keys move it. Return shows positions.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showMove = true }
            .accessibilityActions {
                ForEach(PanelCorner.allCases) { c in
                    Button("Move to \(c.label)") { move(to: .corner(c)) }
                }
                if positions.spot(for: key) != nil {
                    Button("Return to Bar") { move(to: nil) }
                }
            }
    }

    private var placeDescription: String {
        switch positions.spot(for: key) {
        case nil: return "By the bar"
        case .corner(let c)?: return c.label
        case .point?: return "Moved"
        }
    }

    private func restOnGrip(_ inside: Bool) {
        hoverTask?.cancel()
        hoverTask = nil
        guard inside, !showMove else { return }
        hoverTask = Task { @MainActor in
            try? await Task.sleep(for: Self.longHover)
            guard !Task.isCancelled, !mover.isDragging else { return }
            showMove = true
        }
    }

    private func keyPressed(_ press: KeyPress) -> KeyPress.Result {
        let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
        switch press.key {
        case .upArrow: mover.nudge(dx: 0, dy: -step, key: key)
        case .downArrow: mover.nudge(dx: 0, dy: step, key: key)
        case .leftArrow: mover.nudge(dx: -step, dy: 0, key: key)
        case .rightArrow: mover.nudge(dx: step, dy: 0, key: key)
        case .return, .space: showMove = true
        default: return .ignored
        }
        return .handled
    }

    private func move(to spot: PanelSpot?) {
        showMove = false
        if reduceMotion {
            positions.set(spot, for: key)
        } else {
            withAnimation(.snappy(duration: 0.25)) { positions.set(spot, for: key) }
        }
    }

    private func setHandCursor(_ on: Bool) {
        guard on != handCursor else { return }
        handCursor = on
        if on { NSCursor.openHand.push() } else { NSCursor.pop() }
    }
}

/// The Move menu: the four corners as tiling icons, then Return to Bar.
struct MovePanelMenu: View {
    let at: PanelSpot?
    let move: (PanelSpot?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Move Panel")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(PanelCorner.allCases) { c in
                    let here = at == .corner(c)
                    Button { move(.corner(c)) } label: {
                        Image(systemName: c.symbol)
                            .font(.system(size: 20))
                            .frame(width: 36, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RingedPlainButtonStyle(cornerRadius: 6))
                    .foregroundStyle(here ? Color.accentColor : Color.primary)
                    .background(here ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .help(c.label)
                    .accessibilityLabel(c.label)
                    .accessibilityAddTraits(here ? .isSelected : [])
                }
            }
            Divider()
            Button { move(nil) } label: {
                Label("Return to Bar", systemImage: "dock.arrow.down.rectangle")
            }
            .buttonStyle(.borderless)
            .disabled(at == nil)
        }
        .padding(10)
        .fixedSize()
    }
}

// MARK: - Window ▸ Move Panel

/// The open bar panel in the key window, for the Window menu.
struct OpenBarPanel: Equatable {
    var key: String?
}

struct OpenBarPanelKey: FocusedValueKey { typealias Value = OpenBarPanel }
extension FocusedValues {
    var openBarPanel: OpenBarPanel? {
        get { self[OpenBarPanelKey.self] }
        set { self[OpenBarPanelKey.self] = newValue }
    }
}

/// Window ▸ Move Panel: the Move menu for the open panel, after Minimize and Zoom.
struct MovePanelCommands: Commands {
    @FocusedValue(\.openBarPanel) private var open

    var body: some Commands {
        CommandGroup(after: .windowSize) {
            Menu("Move Panel") {
                ForEach(PanelCorner.allCases) { c in
                    Button(c.label) { set(.corner(c)) }
                }
                Divider()
                Button("Return to Bar") { set(nil) }
                    .disabled(open?.key.flatMap { PanelPositions.shared.spot(for: $0) } == nil)
            }
            .disabled(open?.key == nil)
        }
    }

    @MainActor private func set(_ spot: PanelSpot?) {
        guard let key = open?.key else { return }
        withAnimation(.snappy(duration: 0.25)) { PanelPositions.shared.set(spot, for: key) }
    }
}
