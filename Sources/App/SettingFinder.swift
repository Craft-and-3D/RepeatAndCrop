// Find a Setting (⌘K): a small search palette over the project window. Type part of a
// setting's name, or another word for it ("trim" finds Bleed, "guillotine" finds the
// page edge lines), then Return: its bar panel opens with the setting highlighted and
// focused. Saved layouts are listed too (Return applies one, one undo step), and so are
// sheet sizes (Return sets the sheet to it).
//
// The index below is plain data and `SettingFinder.search` is a pure function, tested
// in Tests/main.swift. A control in a panel takes part with `.findable(id)`.

import AppKit
import Observation
import SwiftUI

/// One setting the finder can take you to.
struct FindableSetting: Equatable, Sendable {
    /// Unique in the index.
    let id: String
    /// As the panel says it, or close to it.
    let title: String
    let panel: BarItem
    /// Where it lives, shown under the title ("Bleed and spacing ▸ Bleed").
    let place: String
    /// Other words people use for it. Matched like the title's words.
    let keywords: [String]
    /// The `.findable` id of the control to highlight and focus (several entries can
    /// share one, e.g. the marks choices all point at the Marks picker).
    let control: String
    /// The switch or picker that shows this control when it is hidden (the bleed amount
    /// only shows with Bleed on): highlighted instead when the control isn't there.
    let gate: String?

    init(_ id: String, _ title: String, _ panel: BarItem, _ place: String, _ keywords: [String] = [],
         control: String? = nil, gate: String? = nil) {
        self.id = id
        self.title = title
        self.panel = panel
        self.place = place
        self.keywords = keywords
        self.control = control ?? id
        self.gate = gate
    }
}

/// A row in the palette.
enum FinderResult: Equatable, Sendable {
    case setting(FindableSetting)
    /// A saved layout, by name: choosing it applies it.
    case layout(String)
    /// A sheet size, by name: choosing it sets the sheet to it.
    case sheetSize(String)

    var title: String {
        switch self {
        case .setting(let s): return s.title
        case .layout(let name): return name
        case .sheetSize(let name): return name
        }
    }

    var place: String {
        switch self {
        case .setting(let s): return s.place
        case .layout: return "Apply layout"
        case .sheetSize: return "Sheet size"
        }
    }

    var id: String {
        switch self {
        case .setting(let s): return "setting:" + s.id
        case .layout(let name): return "layout:" + name
        case .sheetSize(let name): return "sheet:" + name
        }
    }
}

enum SettingFinder {
    /// Every setting in the bar's panels, in panel order (the order shown with nothing typed).
    static let settings: [FindableSetting] = [
        // Sheet
        .init("sheet.size", "Sheet size", .sheet, "Sheet", ["paper", "page", "a4", "a3", "letter", "legal", "tabloid", "format"]),
        .init("sheet.orientation", "Orientation", .sheet, "Sheet", ["portrait", "landscape", "rotate", "turn", "page"]),
        .init("sheet.custom", "Custom sheet size", .sheet, "Sheet", ["paper", "page", "width", "height", "dimensions", "own size"]),
        .init("sheet.pages", "Pages", .sheet, "Sheet", ["page groups", "another size", "each artwork", "own pages", "mixed sizes"]),
        // Size and count
        .init("size.by", "Size by", .size, "Size and count ▸ Size", ["fixed size", "number per sheet", "fit", "how many", "n-up", "imposition"]),
        .init("size.preset", "Size preset", .size, "Size and count ▸ Size",
              ["business card", "card size", "postcard", "sticker", "photo", "artwork size"], gate: "size.by"),
        .init("size.wh", "Width and height", .size, "Size and count ▸ Size",
              ["dimensions", "card size", "artwork size", "item size", "w", "h"], gate: "size.by"),
        .init("size.perSheet", "On each sheet", .size, "Size and count ▸ Size",
              ["per sheet", "per page", "number per sheet", "how many", "n-up", "up"], gate: "size.by"),
        .init("size.max", "Never larger than a size", .size, "Size and count ▸ Size",
              ["largest size", "maximum", "max", "limit", "cap"], gate: "size.by"),
        .init("copies.mode", "Copies", .size, "Size and count ▸ Copies", ["quantity", "count", "how many", "fill the sheet", "auto", "exact number", "amount"]),
        .init("copies.n", "Copies of each", .size, "Size and count ▸ Copies", ["quantity", "count", "how many", "exact number", "amount"], gate: "copies.mode"),
        .init("fit", "Fit", .size, "Size and count", ["cover", "contain", "crop", "whole artwork", "scale", "fill", "letterbox"]),
        .init("rotate", "Turn 90° when more fit", .size, "Size and count", ["rotate", "turn", "orientation", "more per sheet", "90"]),
        .init("autoTurn", "Match artwork orientation", .size, "Size and count", ["rotate", "turn", "auto turn", "portrait", "landscape", "orientation"]),
        // Bleed and spacing
        .init("bleed.on", "Bleed", .spacing, "Bleed and spacing ▸ Bleed", ["trim", "bleed", "edge", "overprint", "extend"]),
        .init("bleed.amount", "Bleed amount", .spacing, "Bleed and spacing ▸ Bleed", ["trim", "bleed size", "how much bleed"], gate: "bleed.on"),
        .init("bleed.inside", "Size includes bleed", .spacing, "Bleed and spacing ▸ Bleed",
              ["inside", "around", "trim size", "final size", "cut size"], gate: "bleed.on"),
        .init("bleed.proportional", "Keep proportions", .spacing, "Bleed and spacing ▸ Bleed",
              ["aspect ratio", "proportional bleed", "bleed per side", "shape"], gate: "bleed.on"),
        .init("gaps.on", "Gaps", .spacing, "Bleed and spacing ▸ Gaps", ["spacing", "gutter", "space between", "gap", "distance between"]),
        .init("gaps.across", "Gap across", .spacing, "Bleed and spacing ▸ Gaps",
              ["spacing", "gutter", "horizontal", "space between", "columns"], gate: "gaps.on"),
        .init("gaps.down", "Gap down", .spacing, "Bleed and spacing ▸ Gaps",
              ["spacing", "gutter", "vertical", "space between", "rows"], gate: "gaps.on"),
        .init("margin", "Page margin", .spacing, "Bleed and spacing ▸ Sheet", ["margin", "border", "printable area", "unprintable", "edge"]),
        .init("center", "Center on the sheet", .spacing, "Bleed and spacing ▸ Sheet", ["centre", "align", "middle", "centered"]),
        .init("background", "Background color", .spacing, "Bleed and spacing ▸ Sheet", ["colour", "fill", "paper color", "backdrop"]),
        // Crop marks
        .init("marks.preset", "Crop marks", .marks, "Crop marks", ["cut marks", "trim marks", "registration", "marks", "none", "guides"]),
        .init("marks.edge", "Page edge lines", .marks, "Crop marks", ["guillotine", "cut lines", "edge marks", "trim marks"], control: "marks.preset"),
        .init("marks.item", "Lines around each item", .marks, "Crop marks", ["every card", "each card", "corner marks", "trim marks"], control: "marks.preset"),
        .init("marks.crosses", "Crosses over the items", .marks, "Crop marks", ["cross", "plus", "inner marks", "registration"], control: "marks.preset"),
        .init("marks.offset", "Line distance from the cut", .marks, "Crop marks", ["offset", "gap", "mark distance"], gate: "marks.preset"),
        .init("marks.length", "Line length", .marks, "Crop marks", ["mark length", "how long"], gate: "marks.preset"),
        .init("marks.cross", "Cross size", .marks, "Crop marks ▸ Crosses over the items", ["cross length", "plus size"], gate: "marks.preset"),
        .init("marks.weight", "Mark weight", .marks, "Crop marks ▸ Look", ["thickness", "stroke", "line width", "pt", "thin", "thick"], gate: "marks.preset"),
        .init("marks.autoColor", "Automatic mark color", .marks, "Crop marks ▸ Look",
              ["black or white", "contrast", "auto color", "colour"], gate: "marks.preset"),
        .init("marks.color", "Mark color", .marks, "Crop marks ▸ Look", ["colour", "ink", "black", "white"], gate: "marks.autoColor"),
        .init("marks.outline", "White outline", .marks, "Crop marks ▸ Look", ["halo", "stroke", "visible on dark", "outline"], gate: "marks.preset"),
    ]

    /// Lower case, without accents, words split on anything that isn't a letter or digit
    /// ("90°" is "90"; "Bleed and spacing ▸ Bleed" is five words).
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    /// How well `query`'s words match `title` and `keywords`; nil when a query word
    /// matches nothing. Each query word must start a word of the title or of a keyword
    /// (or, from three letters on, appear inside a title word). The title counts more
    /// than keywords, a whole word more than its start, and a title that starts with the
    /// query most.
    static func score(_ query: [String], title: String, keywords: [String]) -> Int? {
        guard !query.isEmpty else { return 0 }
        let titleWords = words(title)
        let keywordWords = keywords.flatMap(words)
        var total = 0
        for q in query {
            var best = 0
            for w in titleWords {
                if w == q { best = max(best, 6) } else if w.hasPrefix(q) { best = max(best, 4) } else if q.count >= 3 && w.contains(q) { best = max(best, 1) }
            }
            for w in keywordWords {
                if w == q { best = max(best, 3) } else if w.hasPrefix(q) { best = max(best, 2) }
            }
            guard best > 0 else { return nil }
            total += best
        }
        // "bleed a" → "Bleed amount" before "Size includes bleed".
        if titleWords.starts(with: query.dropLast()), let last = query.last,
           titleWords.count >= query.count, titleWords[query.count - 1].hasPrefix(last) {
            total += 5
        }
        return total
    }

    /// The palette's rows for `query`, best first (ties keep the order given: settings,
    /// then layouts, then sheet sizes). With nothing typed: every setting, then the
    /// layouts; sheet sizes only once something is typed (there are many).
    static func search(_ query: String, settings: [FindableSetting] = SettingFinder.settings,
                       layouts: [String] = [], sheetSizes: [String] = []) -> [FinderResult] {
        let q = words(query)
        var scored: [(score: Int, order: Int, result: FinderResult)] = []
        var order = 0
        func add(_ result: FinderResult, _ s: Int?) {
            if let s { scored.append((s, order, result)) }
            order += 1
        }
        for s in settings { add(.setting(s), score(q, title: s.title, keywords: s.keywords)) }
        for name in layouts { add(.layout(name), score(q, title: name, keywords: ["layout", "preset"])) }
        if !q.isEmpty {
            for name in sheetSizes { add(.sheetSize(name), score(q, title: name, keywords: ["sheet", "paper"])) }
        }
        return scored.sorted { ($0.score, -$0.order) > ($1.score, -$1.order) }.map(\.result)
    }
}

// MARK: - Highlighting the chosen control

/// The control the finder just chose, for `.findable` to light up and focus once its
/// panel shows it. A request is honored for two seconds, so a panel opened later
/// doesn't light up again.
@MainActor
@Observable
final class FindHighlight {
    static let shared = FindHighlight()

    struct Request: Equatable {
        /// The control to focus, then the one to light up if it isn't shown.
        var control: String
        var gate: String?
        var at: Date
        var token: Int
    }

    private(set) var request: Request?
    private var count = 0

    func show(_ setting: FindableSetting) {
        count += 1
        request = Request(control: setting.control, gate: setting.gate, at: Date(), token: count)
    }

    func isFresh(_ r: Request) -> Bool { Date().timeIntervalSince(r.at) < 2 }
}

extension View {
    /// Lets Find a Setting point at this control: it lights up for a moment and takes
    /// keyboard focus when chosen (its gate lights up instead when it is hidden).
    func findable(_ id: String) -> some View { modifier(Findable(id: id)) }
}

private struct Findable: ViewModifier {
    let id: String
    @State private var highlight = FindHighlight.shared
    @State private var lit = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(lit ? 0.2 : 0))
                    .padding(-4)
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: lit)
            .onAppear { check() }
            .onChange(of: highlight.request?.token) { check() }
    }

    private func check() {
        guard let r = highlight.request, highlight.isFresh(r) else { return }
        // The gate lights up too: with the control shown, it says what turns it off.
        guard r.control == id || r.gate == id else { return }
        let token = r.token
        let focus = r.control == id
        Task { @MainActor in
            // After the panel's own appearance settles.
            try? await Task.sleep(for: .milliseconds(150))
            guard highlight.request?.token == token else { return }
            lit = true
            if focus { focused = true }
            try? await Task.sleep(for: .milliseconds(1600))
            if highlight.request?.token == token { lit = false }
        }
    }
}

// MARK: - The palette

/// The search field and its list, at the top of the window.
struct FinderPalette: View {
    /// Layouts and sheet sizes, read once when the palette opens.
    let layouts: [String]
    let sheetSizes: [String]
    /// Called with the chosen row; the window does the rest and closes the palette.
    let choose: (FinderResult) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var selected = 0
    @State private var monitor: Any?
    @FocusState private var fieldFocused: Bool

    private var results: [FinderResult] {
        SettingFinder.search(query, layouts: layouts, sheetSizes: sheetSizes)
    }

    var body: some View {
        let rows = results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find a setting", text: $query, prompt: Text("Find a setting, layout or sheet size"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($fieldFocused)
                    .onSubmit { pick(rows) }
                    .accessibilityLabel("Find a setting")
                    .accessibilityHint("Type, then use the up and down arrows and Return")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider()
            if rows.isEmpty {
                Text("Nothing matches “\(query)”.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                                row(r, selected: i == selected) { selected = i; pick(rows) }
                                    .id(i)
                            }
                        }
                        .padding(5)
                    }
                    .frame(maxHeight: 320)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: selected) { _, i in proxy.scrollTo(i) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Results")
            }
        }
        .frame(width: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .floatingBorder(12)
        .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
        .onChange(of: query) {
            selected = 0
            let n = results.count
            AccessibilityNotification.Announcement(n == 0 ? "No results" : "\(n) \(n == 1 ? "result" : "results")").post()
        }
        .onAppear {
            fieldFocused = true
            startKeys()
        }
        .onDisappear(perform: stopKeys)
    }

    private func row(_ r: FinderResult, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon(r)
                    .frame(width: 18, height: 18)
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.title).foregroundStyle(selected ? Color.white : Color.primary)
                    Text(r.place).font(.caption).foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(r.title), \(r.place)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func icon(_ r: FinderResult) -> some View {
        switch r {
        case .setting(let s): BarIcon(item: s.panel)
        case .layout: Image(systemName: "square.stack")
        case .sheetSize: Image(systemName: "doc")
        }
    }

    private func pick(_ rows: [FinderResult]) {
        guard rows.indices.contains(selected) else { return }
        choose(rows[selected])
    }

    private func move(_ by: Int) {
        let rows = results
        guard !rows.isEmpty else { return }
        selected = max(0, min(rows.count - 1, selected + by))
        AccessibilityNotification.Announcement("\(rows[selected].title), \(rows[selected].place)").post()
    }

    /// Up and Down move through the list while typing (the text field would take them
    /// otherwise); Escape closes. Return is the field's own submit.
    private func startKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 125: move(1); return nil        // down
            case 126: move(-1); return nil       // up
            case 121: move(8); return nil        // page down
            case 116: move(-8); return nil       // page up
            case 53: close(); return nil         // escape
            default: return event
            }
        }
    }

    private func stopKeys() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
