import Charts
import SwiftUI

// Usage history as a line over time, like a temperature curve.
// - Budget-only accounts (Enterprise/Team): money spent across the budget period,
//   with a dashed projection to the reset, or per local day as bars. Stretches the app didn't
//   record are estimated from Claude Code's logs and drawn in grey (an unrecorded stretch
//   with the same amount on both sides stays solid: nothing was spent in it).
// - Pro/Max: the 5 h and 7 d percentages over this week (last reset to next), with a dashed
//   projection of the weekly limit to the reset or to 100%, whichever comes first.
//
// Chart rules (dataviz skill): 2 px lines with round caps, hairline solid gridlines,
// value at the line's end, text in text colours (never the line colour), one series
// colour per entity (see ChartInk for why the second one is magenta).

struct HistoryChart: View {
    @ObservedObject var model: UsageModel
    let now: Date
    /// Which accounts' charts show: "all", or one account. Only the popup; the menu bar and the
    /// numbers above are always the signed-in account's.
    @ViewState private var shown = "all"
    @Environment(\.previewAccount) private var previewAccount
    @AppStorage(ExtraUsageView.placeKey) private var savedPlace = "separate"
    @AppStorage(ExtraUsageView.showsKey) private var savedShows = "used"
    @AppStorage(ExtraUsageView.unitKey) private var savedUnit = "auto"
    @AppStorage(MenuBarImage.GraphLine.key) private var hiddenLines = ""
    @AppStorage(MenuBarImage.ModelWeekShow.key) private var modelShow = MenuBarImage.ModelWeekShow.used.rawValue
    @Environment(\.previewExtraUsage) private var previewExtra
    @AppStorage(ChartRange.budgetKey) private var budgetMode = "total"
    @AppStorage(ChartRange.limitsKey) private var limitsScale = "week"
    @Environment(\.previewChartScale) private var previewScale
    @Environment(\.previewBudgetMode) private var previewMode

    var body: some View {
        if let s = model.snapshot {
            // Saved numbers end the curve (and start the projection) when they were fetched, not now.
            let asOf = model.showingSaved ? min(s.capturedAt, now) : now
            let me = model.accountLog.current.map { model.accountLog.owner($0.account) } ?? ""
            let myName = model.accountName ?? "This account"
            let myKind = s.planKind
            // Accounts of the signed-in one's kind first, then the most recently signed in.
            let others = model.otherAccounts.enumerated().sorted {
                ($0.element.kind == myKind ? 0 : 1, $0.offset) < ($1.element.kind == myKind ? 0 : 1, $1.offset)
            }.map(\.element)
            let ids = ["all", me] + others.map(\.id)
            let wanted = previewAccount.flatMap { ids.indices.contains($0) ? ids[$0] : nil } ?? shown
            // An account no longer there falls back to All.
            let pick = others.isEmpty || !ids.dropFirst().contains(wanted) ? "all" : wanted
            let picked = others.first { $0.id == pick }
            let view = ExtraUsageView(place: previewExtra?.place ?? savedPlace, shows: previewExtra?.shows ?? savedShows,
                                      unit: previewExtra?.unit ?? savedUnit)
            let plan = ChartPlan(model: model, snapshot: s, now: asOf, others: others, extra: view,
                                 hidden: MenuBarImage.GraphLine.hidden(saved: hiddenLines).union(modelShow == "off" ? [.model] : []))
            let blocks = picked.map { a in
                [ChartBlock(id: a.id, heading: (Self.name(a), "last seen " + Self.seen.string(from: a.lastSeen)), charts: plan.charts(of: a))]
            } ?? (pick == "all" && !others.isEmpty ? plan.shared() : [ChartBlock(id: "me", charts: plan.own())])
            // The extra usage choices are in the settings (Bars and graphs in popup); the menu is only
            // for picking an account.
            let menu = !others.isEmpty
            // One switch for all charts when they offer the same ranges (not Pro/Max beside a budget).
            let row = menu ? Self.sharedRange(blocks.flatMap(\.charts)) : nil
            VStack(alignment: .leading, spacing: 12) {
                if menu {
                    HStack(spacing: 8) {
                        // Only what differs from the default (All, extra usage in a chart of its own, used, the
                        // chart's own unit): "View", "View: Left"; the menu spells the choices out.
                        ViewMenu(label: pick == "all" ? "" : Self.short(picked.map(Self.name) ?? myName),
                                 accounts: others.isEmpty ? [] : [("all", "All"), (me, "\(myName) (signed in)")]
                                     + others.map { ($0.id, "\(Self.name($0)) (last seen \(Self.seenDay.string(from: $0.lastSeen)))") },
                                 pick: Binding(get: { pick }, set: { shown = $0 }),
                                 sections: [],
                                 carry: others.filter { model.canCarryOver($0.id) }.map { ($0.id, Self.name($0)) },
                                 into: myName, carryOver: { model.carryOverAccount($0) })
                        Spacer(minLength: 4)
                        if let row {
                            let current = ChartRange.chosen(row.key == ChartRange.budgetKey ? budgetMode : limitsScale, row.options,
                                                            key: row.key, previewScale: previewScale, previewMode: previewMode)
                            // The switch keeps its size; a long account name in the menu's label gives way.
                            ModeSwitch(mode: Binding(get: { current }, set: {
                                if row.key == ChartRange.budgetKey { budgetMode = $0 } else { limitsScale = $0 }
                            }), options: row.options)
                            .fixedSize()
                        }
                    }
                }
                ForEach(blocks) { b in
                    VStack(alignment: .leading, spacing: 6) {
                        if let h = b.heading { AccountHeading(name: h.name, detail: h.detail) }
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(b.charts) { $0 }
                        }
                    }
                }
            }
            .environment(\.chartRangeInRow, row != nil)
        }
    }

    /// The ranges every chart shown offers, when they're all the same (and there's a choice).
    static func sharedRange(_ charts: [ChartItem]) -> (options: [(String, String)], key: String)? {
        guard let first = charts.first, first.options.count > 1 else { return nil }
        let same = charts.allSatisfy { c in
            c.key == first.key && c.options.map(\.0) == first.options.map(\.0) && c.options.map(\.1) == first.options.map(\.1)
        }
        return same ? (first.options, first.key) : nil
    }

    static func name(_ a: UsageModel.OtherAccount) -> String {
        a.name ?? (a.id == AccountLog.earlier ? "Earlier account" : "Another account")
    }

    /// The menu's label: long organisation names would push the range switch past the popup's width.
    static func short(_ name: String) -> String { name.count > 16 ? String(name.prefix(15)) + "…" : name }

    static let seen: DateFormatter = {
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "d MMM, HH:mm"; return f
    }()
    static let seenDay: DateFormatter = {
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "d MMM"; return f
    }()
}

/// One section of choices in the View menu: its options, the chosen one, and what picking one does.
struct MenuChoices {
    let title: String
    let options: [(String, String)]
    let chosen: String
    let pick: (String) -> Void
}

/// `View ▾` (or `View: Left ▾`, what differs from the default): which accounts the charts show, how extra usage shows, and carrying an
/// account over. The range switch sits on the other side of the row.
private struct ViewMenu: View {
    let label: String
    /// All and each account, when there's more than one.
    let accounts: [(String, String)]
    @Binding var pick: String
    /// Extra usage: in the limits chart or its own, used or left, in % or money.
    let sections: [MenuChoices]
    /// Accounts that can be carried over to the signed-in one.
    let carry: [(String, String)]
    let into: String
    let carryOver: (String) -> Void
    @Environment(\.previewStaticMenu) private var staticMenu

    var body: some View {
        if staticMenu {
            HStack(spacing: 3) {
                title.font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 6)
        } else {
            menu
        }
    }

    /// "View", or "View: Left" with what differs from the default.
    private var title: Text {
        label.isEmpty ? Text("View") : Text("View: ").foregroundStyle(.secondary) + Text(label)
    }

    private var menu: some View {
        Menu {
            if !accounts.isEmpty {
                Section("Accounts") {
                    ForEach(accounts, id: \.0) { a in
                        Toggle(a.1, isOn: Binding(get: { pick == a.0 }, set: { if $0 { pick = a.0 } }))
                    }
                }
            }
            ForEach(sections, id: \.title) { c in
                Section(c.title) {
                    ForEach(c.options, id: \.0) { o in
                        Toggle(o.1, isOn: Binding(get: { c.chosen == o.0 }, set: { if $0 { c.pick(o.0) } }))
                    }
                }
            }
            if !carry.isEmpty {
                Section {
                    Menu("Carry over into \(into)") {
                        Text("Shows its history as \(into)'s for good. Separate in the settings undoes it.")
                        ForEach(carry, id: \.0) { a in
                            Button(a.1) { carryOver(a.0) }
                        }
                    }
                }
            }
        } label: {
            title.font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .help("Which accounts the charts show" + (sections.isEmpty ? "" : ", and how extra usage shows"))
    }
}

/// Charts under one heading (or none: the signed-in account's).
struct ChartBlock: Identifiable {
    let id: String
    var heading: (name: String, detail: String)? = nil
    let charts: [ChartItem]
}

/// One chart, with the ranges it offers (so charts with the same ones can share a switch).
struct ChartItem: View, Identifiable {
    let id: String
    let kind: Kind
    enum Kind { case budget(BudgetHistoryChart), limits(LimitsHistoryChart) }

    var options: [(String, String)] {
        switch kind {
        case .budget(let c): return ChartRange.budget(c.window)
        case .limits(let c): return c.rangeOptions
        }
    }
    var key: String {
        switch kind {
        case .budget: return ChartRange.budgetKey
        case .limits(let c): return c.rangeKey
        }
    }
    var showsExtra: Bool {
        switch kind {
        case .budget(let c): return c.extra
        case .limits(let c): return c.extra != nil
        }
    }
    /// Extra usage that follows the View menu's choices: its own chart (not a shared one), or its
    /// line in the limits chart.
    var followsExtraView: Bool {
        switch kind {
        case .budget(let c): return c.extra && c.others.isEmpty
        case .limits(let c): return c.extra != nil
        }
    }
    var body: some View {
        // Drawn again only when what a chart shows changed: any change in the model (a fetch starting, its
        // time, an error) runs the popup's views again, and the charts are by far the most work in it.
        switch kind {
        case .budget(let c): c.equatable()
        case .limits(let c): c.equatable()
        }
    }
}

/// Which charts show. All accounts at once: those with a $ budget share one $ chart, Pro/Max
/// accounts one % chart, a line each (never added up). The signed-in account's extra usage (on its
/// own) joins the $ chart beside other accounts' budgets in its currency, named as extra usage. The
/// signed-in account leads each chart; a chart without it is led by the most recent other account,
/// as when last seen.
@MainActor
private struct ChartPlan {
    let model: UsageModel
    let snapshot: UsageSnapshot
    let now: Date
    let others: [UsageModel.OtherAccount]
    /// How extra usage shows (Pro/Max, or a session with extra usage).
    let extra: ExtraUsageView
    /// Lines switched off (Settings → Bars and graphs → Lines, and a model's own week when it's Off).
    let hidden: Set<MenuBarImage.GraphLine>
    private var myName: String { model.accountName ?? "This account" }

    static func hasLimits(_ s: UsageSnapshot) -> Bool { s.window("five_hour") != nil || s.window("seven_day") != nil }
    static func currency(_ s: UsageSnapshot) -> String? { s.hasOwnBudget ? s.window("extra_usage")?.spend?.limit.currency : nil }
    /// A model's own weekly limits ("seven_day_fable"), and the first one's window.
    static func models(_ s: UsageSnapshot) -> [String] { s.windows.map(\.key).filter { $0.hasPrefix("seven_day_") }.sorted() }
    static func modelWeek(_ s: UsageSnapshot) -> UsageWindow? { models(s).first.flatMap { s.window($0) } }
    /// Pro/Max (or a session alone): Day · Week · Weeks.
    static func weekly(_ s: UsageSnapshot) -> Bool { !s.hasOwnBudget && hasLimits(s) }

    /// Extra usage where the graphs show it: not while its line is off.
    private func shownExtra(_ s: UsageSnapshot) -> UsageWindow? { hidden.contains(.extra) ? nil : s.extraUsage }
    /// Whether an account's limits chart has any line left to draw (with its extra usage, `extra`, in it).
    private func drawsLimits(_ s: UsageSnapshot, extra: UsageWindow?) -> Bool {
        extra != nil || (s.window("five_hour") != nil && !hidden.contains(.session))
            || (s.window("seven_day") != nil && !hidden.contains(.week)) || (!Self.models(s).isEmpty && !hidden.contains(.model))
    }

    /// The signed-in account's own charts.
    func own() -> [ChartItem] {
        charts(snapshot, history: model.reading.history, held: model.heldBack, logWeights: model.accountLogWeights, now: now, frozen: false, id: "me")
    }

    /// Another account's, as when last seen: no projection, no log estimates.
    func charts(of a: UsageModel.OtherAccount) -> [ChartItem] {
        charts(a.snapshot, history: a.history, held: a.heldBack, logWeights: [], now: a.lastSeen, frozen: true, id: a.id)
    }

    private func charts(_ s: UsageSnapshot, history: UsageHistory, held: [HeldBack], logWeights: [UsageWeight], now: Date, frozen: Bool,
                        id: String) -> [ChartItem] {
        if s.isBudgetOnly, let w = s.window("extra_usage"), w.spend != nil {
            return [ChartItem(id: id + "-money", kind: .budget(BudgetHistoryChart(window: w, history: history, logWeights: logWeights, now: now, frozen: frozen)))]
        }
        guard Self.hasLimits(s) else { return [] }
        // Extra usage, Together: a line in the limits chart, in % of its monthly limit.
        let extraLine = extra.together ? shownExtra(s) : nil
        var out = !drawsLimits(s, extra: extraLine) ? [] : [ChartItem(id: id + "-limits", kind: .limits(LimitsHistoryChart(
            history: history, week: s.window("seven_day"), session: s.window("five_hour"), extra: extraLine,
            extraOff: extra.together && extraLine == nil ? s.extraUsage : nil, extraView: extra, now: now,
            models: Self.models(s), modelWeek: Self.modelWeek(s), held: held, frozen: frozen)))]
        // Separate: its own $ chart. No log estimates: most Claude Code activity is covered by the
        // plan, and the logs can't tell which part was paid extra.
        if extraLine == nil, let w = shownExtra(s) {
            out.append(ChartItem(id: id + "-extra", kind: .budget(BudgetHistoryChart(
                window: w, history: history, logWeights: [], now: now, extra: true, extraView: extra, frozen: frozen))))
        }
        return out
    }

    /// All accounts: the charts the signed-in account leads first, then those another one leads.
    func shared() -> [ChartBlock] {
        let s = snapshot
        var mine: [ChartItem] = []
        var led: [ChartBlock] = []
        func lead(_ a: UsageModel.OtherAccount, _ id: String, _ kind: ChartItem.Kind) {
            led.append(ChartBlock(id: "led-" + id, heading: (HistoryChart.name(a), "last seen " + HistoryChart.seen.string(from: a.lastSeen)),
                                  charts: [ChartItem(id: "led-" + id, kind: kind)]))
        }
        // The signed-in account's extra usage in a chart of its own (Separate).
        let myExtra = Self.weekly(s) && !extra.together ? shownExtra(s) : nil
        // $: every budget account in the leader's currency (amounts in two currencies can't share a
        // scale), and the signed-in account's extra usage when it's in that currency.
        let code = Self.currency(s) ?? myExtra?.spend?.limit.currency ?? others.compactMap { Self.currency($0.snapshot) }.first
        let money = others.filter { Self.currency($0.snapshot) == code && code != nil }
        // Together: the extra usage is in the limits chart, so other accounts' budgets join it there,
        // each as % of its own (any currency), rather than a $ chart of their own.
        let budgetsInLimits = extra.together && s.extraUsage != nil && Self.weekly(s)
        let budgetOverlays = budgetsInLimits ? others.filter { $0.snapshot.hasOwnBudget }.map {
            LimitsOverlay(id: $0.id, name: HistoryChart.name($0), history: $0.history, budget: $0.snapshot.window("extra_usage"))
        } : []
        if s.hasOwnBudget, let w = s.window("extra_usage") {
            mine.append(ChartItem(id: "me-money", kind: .budget(BudgetHistoryChart(
                window: w, history: model.reading.history, logWeights: s.isBudgetOnly ? model.accountLogWeights : [], now: now,
                others: money.map(Self.overlay), name: myName))))
        } else if !budgetsInLimits, let first = money.first, myExtra == nil, let w = first.snapshot.window("extra_usage") {
            lead(first, "money", .budget(BudgetHistoryChart(window: w, history: first.history, logWeights: [], now: first.lastSeen, frozen: true,
                                                            others: money.dropFirst().map(Self.overlay), name: HistoryChart.name(first))))
        }
        // %, Pro/Max: session and week lines (extra usage too, Together), with ranges of their own.
        let weekly = others.filter { Self.weekly($0.snapshot) }
        let weeklyOverlays = weekly.map { LimitsOverlay(id: $0.id, name: HistoryChart.name($0), history: $0.history) }
        let myLine = extra.together ? shownExtra(s) : nil
        if Self.weekly(s) {
            // Other accounts' lines go by the same switches; their budgets keep the chart on their own.
            if drawsLimits(s, extra: myLine) || !budgetOverlays.isEmpty || weekly.contains(where: { drawsLimits($0.snapshot, extra: nil) }) {
                mine.append(ChartItem(id: "me-limits", kind: .limits(LimitsHistoryChart(
                    history: model.reading.history, week: s.window("seven_day"), session: s.window("five_hour"),
                    extra: myLine, extraOff: extra.together && myLine == nil ? s.extraUsage : nil, extraView: extra, now: now,
                    models: Self.models(s), modelWeek: Self.modelWeek(s), held: model.heldBack, others: weeklyOverlays + budgetOverlays,
                    name: myName))))
            }
        } else if let first = weekly.first, weekly.contains(where: { drawsLimits($0.snapshot, extra: nil) }) {
            lead(first, "limits", .limits(LimitsHistoryChart(
                history: first.history, week: first.snapshot.window("seven_day"), session: first.snapshot.window("five_hour"),
                now: first.lastSeen, modelWeek: Self.modelWeek(first.snapshot), held: first.heldBack, frozen: true, others: Array(weeklyOverlays.dropFirst()), name: HistoryChart.name(first))))
        }
        // The signed-in account's extra usage, after its limits: with the budgets in its currency
        // when there are any (each its own line, named as extra usage or budget), else on its own.
        // Other accounts' extra usage stays in their own view: money on top of a plan isn't a budget.
        if let w = myExtra {
            mine.append(ChartItem(id: "me-extra", kind: .budget(BudgetHistoryChart(
                window: w, history: model.reading.history, logWeights: [], now: now, extra: true, extraView: extra,
                others: money.map(Self.overlay), name: myName))))
        }
        // A budget in another currency: its own charts.
        let alone = others.filter { a in !budgetsInLimits && a.snapshot.hasOwnBudget && !money.contains { $0.id == a.id } }.map { a in
            ChartBlock(id: "alone-" + a.id, heading: (HistoryChart.name(a), "last seen " + HistoryChart.seen.string(from: a.lastSeen)),
                       charts: charts(of: a))
        }
        return (mine.isEmpty ? [] : [ChartBlock(id: "me", charts: mine)]) + led + alone
    }

    static func overlay(_ a: UsageModel.OtherAccount) -> BudgetOverlay {
        BudgetOverlay(id: a.id, name: HistoryChart.name(a), window: a.snapshot.window("extra_usage")!, history: a.history)
    }
}

/// An account's name above its charts, when there's more than one account.
private struct AccountHeading: View {
    let name: String
    let detail: String
    var body: some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 11, weight: .semibold))
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

/// How extra usage (Pro/Max, or a session with extra usage) shows, from the View menu: in the
/// limits chart (Together, in % of its monthly limit) or a chart of its own (Separate, in money);
/// what's used or what's left of the limit; and in % or money, each place's own by default.
struct ExtraUsageView: Equatable {
    static let placeKey = "extraUsageCharts", showsKey = "extraUsageShows", unitKey = "extraUsageUnit"
    var place = "separate"
    var shows = "used"
    /// "auto": % in the limits chart, money in a chart of its own.
    var unit = "auto"
    var together: Bool { place == "together" }
    var left: Bool { shows == "left" }
    var percent: Bool { unit == "auto" ? together : unit == "percent" }

    /// The menu label's part, only what differs from the default: "Together", "Left", "%" (or "$"
    /// where its own unit would be the other).
    func label(styles: Bool, code: String) -> [String] {
        (together ? ["Together"] : []) + (left && styles ? ["Left"] : [])
            + (styles && percent != together ? [percent ? "%" : currencySymbol(code)] : [])
    }

    /// `styles`: also used or left and the unit (not while extra usage shares a chart with budgets).
    func sections(code: String, styles: Bool, set: @escaping (String, String) -> Void) -> [MenuChoices] {
        let symbol = currencySymbol(code)
        let where_ = MenuChoices(title: "Extra usage", options: [("together", "In the limits chart"), ("separate", "In a chart of its own")],
                                 chosen: place, pick: { set(Self.placeKey, $0) })
        guard styles else { return [where_] }
        return [
            where_,
            MenuChoices(title: "Extra usage shows", options: [("used", "Used"), ("left", "Left of the limit")],
                        chosen: shows, pick: { set(Self.showsKey, $0) }),
            MenuChoices(title: "Extra usage in", options: [("percent", "% of the limit"), ("money", symbol)],
                        chosen: percent ? "percent" : "money", pick: { set(Self.unitKey, $0) }),
        ]
    }
}

/// Another account's budget in a shared $ chart: its own line, not added to the signed-in one's.
struct BudgetOverlay: Identifiable, Equatable {
    let id: String
    let name: String
    /// Its budget as last seen (size and currency; the reset only matters for its own periods).
    let window: UsageWindow
    let history: UsageHistory
    var limit: Double { window.spend?.limit.amount ?? 0 }
    private var scale: Double { pow(10, Double(window.spend?.limit.exponent ?? 2)) }
    func values(_ pts: [HistoryPoint]) -> [(t: Date, value: Double)] {
        pts.compactMap { p in p.usedMinor.map { (t: p.t, value: Double($0) / scale) } }
    }
}

/// Another account's limits in a shared % chart: thinner, lighter lines in the same colours.
struct LimitsOverlay: Identifiable, Equatable {
    let id: String
    let name: String
    let history: UsageHistory
    /// A budget account's budget, drawn as % of its own (Together, beside extra usage).
    var budget: UsageWindow? = nil
}

/// One line of another account in a chart, in the chart's units.
struct OverlayLine {
    let name: String
    let points: [(t: Date, value: Double)]
    /// Its budget, drawn as a faint reference line when it fits the scale.
    var limit: Double? = nil
}

/// Which line is which account, above a shared $ chart: the signed-in account blue, others ochre.
struct AccountLegend: View {
    let main: String?
    let others: [String]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.legendInfo) private var info
    var body: some View {
        HStack(spacing: 10) {
            if let main { entry(main, ChartInk.series1(scheme)) }
            ForEach(others, id: \.self) { entry($0, ChartInk.series3(scheme)) }
            if let info { InfoMark(text: info) }
        }
    }
    private func entry(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: 10, height: 2)
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// A small ⓘ at the end of a legend, its explanation on hover: the note under the chart took two
/// lines for something read once.
struct InfoMark: View {
    let text: String
    var body: some View {
        Image(systemName: "info.circle").font(.system(size: 10)).foregroundStyle(.secondary).help(text)
            .accessibilityLabel(text)
    }
}

/// The value of a line at `t`: its last point at or before it, while the line runs (nothing before
/// its first point or after its last).
func value(at t: Date, in pts: [(t: Date, value: Double)]) -> Double? {
    guard let first = pts.first, let last = pts.last, first.t.isAtOrBefore(t), t.isAtOrBefore(last.t) else { return nil }
    return pts.last { $0.t.isAtOrBefore(t) }?.value
}

/// Other accounts' lines in a shared $ chart: ochre, solid (dashed means a projection here), each
/// named at its end, and its budget as a faint line when it fits.
@ChartContentBuilder
func overlayMarks(_ others: [OverlayLine], color: Color, top: Double, code: String, labels: Bool,
                  decimals: Int = 0) -> some ChartContent {
    ForEach(Array(others.enumerated()), id: \.offset) { i, o in
        if let limit = o.limit, limit > 0, limit <= top {
            RuleMark(y: .value("Budget", limit))
                .foregroundStyle(ChartInk.muted.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text("\(currency(limit, code)) · \(o.name)").font(.system(size: 9)).foregroundStyle(ChartInk.label)
                }
        }
        // Unrecorded stretches faint, as on the signed-in account's line (never broken up: that would read as dashed).
        ForEach(ChartGap.gaps(o.points.map { ($0.t, $0.value) })) { g in
            LineMark(x: .value("Time", g.from.t), y: .value("Spent", g.from.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                .foregroundStyle(color.opacity(gapOpacity)).lineStyle(ChartInk.line)
            LineMark(x: .value("Time", g.to.t), y: .value("Spent", g.to.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                .foregroundStyle(color.opacity(gapOpacity)).lineStyle(ChartInk.line)
        }
        recordedLine(ChartPoint.runs(o.points.map { ($0.t, $0.value) }), y: "Spent", id: "other-\(i)", color: color, style: ChartInk.line)
        if let last = o.points.last {
            PointMark(x: .value("Time", last.t), y: .value("Spent", last.value))
                .foregroundStyle(color).symbolSize(22)
                .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if labels {
                        Text(currency(last.value, code, decimals: decimals)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary).monospacedDigit()
                    }
                }
        }
    }
}

enum ChartInk {
    static func series1(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0x39 / 255, green: 0x87 / 255, blue: 0xe5 / 255)
                        : Color(red: 0x2a / 255, green: 0x78 / 255, blue: 0xd6 / 255)
    }
    /// Second series: palette slot 5 (magenta). Slot 2 orange is the app's warning colour and
    /// slot 3 aqua sits next to the green "ok" bar, so both are skipped. Validated with the
    /// dataviz validator: passes in dark; in light it is under 3:1, so the lines keep their
    /// legend and end labels (the required relief).
    static func series2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0xd5 / 255, green: 0x51 / 255, blue: 0x81 / 255)
                        : Color(red: 0xe8 / 255, green: 0x7b / 255, blue: 0xa4 / 255)
    }
    /// Third series, a model's own weekly limit (Fable): ochre. Violet would merge with the blue
    /// week line for colour-blind readers (OKLab ΔE under 2 with deuteranopia simulated); ochre keeps
    /// ΔE 15+ from blue and magenta in dark mode and 10+ in light. Darker than the bars' bright
    /// "ahead" yellow, and the line keeps its legend entry and end label.
    static func series3(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0xc9 / 255, green: 0xa2 / 255, blue: 0x27 / 255)
                        : Color(red: 0xb0 / 255, green: 0x8a / 255, blue: 0x10 / 255)
    }
    /// Extra usage's line in the % chart: a neutral mid grey. No fourth hue stays apart from blue,
    /// magenta and ochre, but a neutral does. Near-white and near-black (ΔE 20+ from each) were too
    /// stark beside the coloured lines; the mid grey is softer, at OKLab ΔE 13 to 20 from them and
    /// 3.5:1 or more against the background (see DECISIONS). A solid 2 pt line, unlike the 1 pt muted
    /// reference rules.
    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0xa6 / 255, green: 0xa6 / 255, blue: 0xa6 / 255)
                        : Color(red: 0x8a / 255, green: 0x8a / 255, blue: 0x8a / 255)
    }
    /// The grey, estimated part of the budget curve (and of the per-day bars). Opaque, not the
    /// series colour at 45%: on the dark background that came out darker, not lighter (#2a4d78,
    /// 1.93:1 against #1e1e1e), and on white too faint (#9fc2ed, 1.84:1). A washed-out slate in both
    /// modes, the same hue and chroma (OKLCH 0.037 at 254°), at 3.1:1 against the background (WCAG's
    /// 3:1 for graphics) and still OKLab ΔE 15-16 from the solid blue, so recorded and estimated
    /// stay apart: dark #5c6c80 on #1e1e1e, light #8394a9 on white (paler than the solid #2a78d6).
    static func estimated(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0x5c / 255, green: 0x6c / 255, blue: 0x80 / 255)
                        : Color(red: 0x83 / 255, green: 0x94 / 255, blue: 0xa9 / 255)
    }
    /// Behind the lines while the weekly limit held you back (`HeldBack`): neutral, so the lines and the
    /// orange hits keep their colours. As strong as the week's blue line allows at 3:1 against it.
    static func held(_ kind: HoldKind, _ scheme: ColorScheme) -> Color {
        let strong = scheme == .dark ? 0.14 : 0.15
        return Color.primary.opacity(kind == .easingOff ? strong * 0.4 : strong)
    }
    /// Reference marks (budget line, hover rule): neutral, not a series.
    static let muted = Color.primary.opacity(0.42)
    static let grid = Color.primary.opacity(0.12)
    /// Axis text: the system secondary label colour (a plain `.secondary` picks up the series tint in Charts).
    static let label = Color(nsColor: .secondaryLabelColor)
    static let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
    static let dashed = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [3, 4])
}

/// A recorded line, each of its runs unconnected to the next: only its corners, and as one plot from
/// macOS 15 on, since every point drawn is work each time the popup opens. (Type-erased by hand: the
/// chart builder can't check for macOS 15 itself when built for 14.)
func recordedLine(_ pts: [ChartPoint], y: String, id: String, color: Color, style: StrokeStyle) -> AnyChartContent {
    let pts = ChartPoint.corners(pts)
    if #available(macOS 15, *) {
        return AnyChartContent(
            LinePlot(PlotPoint.points(pts, id: id), x: .value("Time", \.t), y: .value(y, \.value), series: .value("Run", \.series))
                .foregroundStyle(color).lineStyle(style))
    }
    return AnyChartContent(ForEach(pts) { p in
        LineMark(x: .value("Time", p.t), y: .value(y, p.value), series: .value("Run", "\(id)-\(p.run)"))
            .foregroundStyle(color).lineStyle(style)
    })
}

/// A point as `LinePlot` reads it: with its line's name in it, made once per run.
private struct PlotPoint {
    let t: Date, value: Double, series: String

    static func points(_ pts: [ChartPoint], id: String) -> [PlotPoint] {
        var run = Int.min, name = ""
        return pts.map { p in
            if p.run != run { run = p.run; name = "\(id)-\(run)" }
            return PlotPoint(t: p.t, value: p.value, series: name)
        }
    }
}


/// Faint enough to read as "not recorded", next to the solid line.
private let gapOpacity = 0.25

private func currency(_ amount: Double, _ code: String, decimals: Int = 0) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_US"); f.numberStyle = .currency; f.currencyCode = code
    f.minimumFractionDigits = decimals; f.maximumFractionDigits = decimals
    return f.string(from: NSNumber(value: amount)) ?? "\(Int(amount)) \(code)"
}

/// The currency's symbol ("$", "€", "CHF"), as the amounts show it.
func currencySymbol(_ code: String) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_US"); f.numberStyle = .currency; f.currencyCode = code
    return f.currencySymbol ?? code
}

/// A round number at or above `x`: 1, 2, 2.5, 5 × 10ⁿ.
func niceCeil(_ x: Double) -> Double {
    guard x > 0 else { return 1 }
    let p = pow(10, floor(log10(x)))
    for m in [1, 2, 2.5, 5, 10] where m * p >= x { return m * p }
    return 10 * p
}

private struct ChartHeader: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 11, weight: .semibold))
    }
}

private struct EmptyHistory: View {
    var body: some View {
        Text("The curve fills in as the app runs. History starts with the first update.")
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The ranges a chart offers (Day · Month · Per day · Long view, or Day · Week · Long view), and the saved
/// choice they share: charts with the same ranges follow one switch.
enum ChartRange {
    static let budgetKey = "budgetChartMode", limitsKey = "limitsChartScale"

    /// A budget's (and a budget account's % chart): Day · Month · Per day · Months; Week and Weeks
    /// for a weekly budget; a daily one has no Day or Per day (its period is the day).
    static func budget(_ w: UsageWindow) -> [(String, String)] {
        let period = w.spend?.period
        let unit = period == "weekly" ? "Week" : period == "daily" ? "Day" : "Month"
        let perDay = period != "daily"
        return (perDay ? [("day", "Day")] : []) + [("total", unit)] + (perDay ? [("daily", "Per day")] : [])
            + (w.resetsAt != nil ? [("overview", "Long view")] : [])
    }

    /// Pro/Max: Day · Week · Month · Long view (that one only with a known weekly reset).
    static func limits(weekReset: Bool) -> [(String, String)] {
        [("day", "Day"), ("week", "Week"), ("month", "Month")] + (weekReset ? [("overview", "Long view")] : [])
    }

    /// The saved choice if it's offered (renders: from the arguments), else the running total.
    static func chosen(_ saved: String, _ options: [(String, String)], key: String,
                       previewScale: String?, previewMode: String?) -> String {
        let wanted = previewScale == "overview" || previewScale == "day" ? previewScale!
            : key == budgetKey ? previewMode ?? saved : previewScale ?? saved
        return options.contains { $0.0 == wanted } ? wanted : key == budgetKey ? "total" : "week"
    }
}

/// Set when one range switch above the charts drives them all: the charts leave out their own.
struct ChartRangeInRowKey: EnvironmentKey { static let defaultValue = false }
/// Renders without a window (ImageRenderer) can't draw a Menu (AppKit): the View menu's label is
/// drawn as text there.
struct PreviewStaticMenuKey: EnvironmentKey { static let defaultValue = false }

/// For `--render-preview … hover`: pretend the pointer is at this fraction of the recorded times.
struct PreviewHoverKey: EnvironmentKey { static let defaultValue: Double? = nil }
/// For `--render-preview … daily`: show the per-day bars without touching the saved choice.
struct PreviewBudgetModeKey: EnvironmentKey { static let defaultValue: String? = nil }
/// For `--render-preview … overview` and `back=N`: the overview bars, or a period N back.
struct PreviewChartScaleKey: EnvironmentKey { static let defaultValue: String? = nil }
struct PreviewBackKey: EnvironmentKey { static let defaultValue: Int? = nil }
/// Renders: how extra usage shows (`charts=together|separate`, `shows=used|left`, `unit=percent|money`).
struct PreviewExtraUsage { var place, shows, unit: String? }
struct PreviewExtraUsageKey: EnvironmentKey { static let defaultValue: PreviewExtraUsage? = nil }
/// Renders: which account the View menu has picked (0 is All, 1 the signed-in account, 2 the next…).
struct PreviewAccountKey: EnvironmentKey { static let defaultValue: Int? = nil }
/// What the legend's ⓘ says on hover (a budget beside extra usage), or nil for no ⓘ.
struct LegendInfoKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var legendInfo: String? {
        get { self[LegendInfoKey.self] }
        set { self[LegendInfoKey.self] = newValue }
    }
    var previewStaticMenu: Bool {
        get { self[PreviewStaticMenuKey.self] }
        set { self[PreviewStaticMenuKey.self] = newValue }
    }
    var chartRangeInRow: Bool {
        get { self[ChartRangeInRowKey.self] }
        set { self[ChartRangeInRowKey.self] = newValue }
    }
    var previewExtraUsage: PreviewExtraUsage? {
        get { self[PreviewExtraUsageKey.self] }
        set { self[PreviewExtraUsageKey.self] = newValue }
    }
    var previewAccount: Int? {
        get { self[PreviewAccountKey.self] }
        set { self[PreviewAccountKey.self] = newValue }
    }
    var previewChartScale: String? {
        get { self[PreviewChartScaleKey.self] }
        set { self[PreviewChartScaleKey.self] = newValue }
    }
    var previewBack: Int? {
        get { self[PreviewBackKey.self] }
        set { self[PreviewBackKey.self] = newValue }
    }
    var previewHover: Double? {
        get { self[PreviewHoverKey.self] }
        set { self[PreviewHoverKey.self] = newValue }
    }
    var previewBudgetMode: String? {
        get { self[PreviewBudgetModeKey.self] }
        set { self[PreviewBudgetModeKey.self] = newValue }
    }
}

private func activeHover(_ hovered: Date?, preview: Double?, times: [Date],
                         future: (from: Date, to: Date)? = nil) -> Date? {
    if let hovered { return hovered }
    guard let f = preview, !times.isEmpty else { return nil }
    // Previews: 0…1 across the recorded times, 1…2 along the projection.
    if 1 < f, let future { return future.from.addingTimeInterval(future.to.timeIntervalSince(future.from) * min(f - 1, 1)) }
    return times[Int(Double(times.count - 1) * min(f, 1))]
}

// MARK: Projection (shared by both charts)

/// A dashed line from the latest number to where it's headed: the weekly limit to 100% or its
/// reset, the budget to its reset. Both charts draw it, label its end and follow it on hover
/// the same way.
struct ChartProjection {
    let now: Date, from: Double          // the latest number
    let end: Date, to: Double            // where the dashed line ends
    let endLabel: String                 // "100% Mon 17:39", "≈ $950"
    let hoverText: (Double) -> String    // "7d ≈ 80% projected", "≈ $735 projected"

    /// The stretch the hover follows the pointer along.
    var span: (from: Date, to: Date) { (now, end) }

    /// Cut off at `limit` (the chart's edge), labelled with its value there: the week's projection in
    /// a day view would otherwise be drawn days past the chart.
    func clipped(to limit: Date) -> ChartProjection {
        guard limit < end else { return self }
        let v = value(at: limit)
        return ChartProjection(now: now, from: from, end: limit, to: v, endLabel: "≈ \(Int(max((v / 5).rounded() * 5, from.rounded())))%", hoverText: hoverText)
    }

    /// The value on the dashed line at `t`.
    func value(at t: Date) -> Double {
        let length = end.timeIntervalSince(now)
        guard length > 0 else { return to }
        return from + (to - from) * min(max(t.timeIntervalSince(now) / length, 0), 1)
    }

    /// The dashed line and the label above its end (right-aligned near the chart's right edge,
    /// so it stays inside; at the top of the chart it sits in the extra top padding).
    @ChartContentBuilder
    /// `id`: the dashed line's own series, so two projections in one chart stay two lines.
    func marks(color: Color, domain: (start: Date, end: Date), id: String = "projection") -> some ChartContent {
        let nearRightEdge = domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) * 0.79) < end
        LineMark(x: .value("Time", now), y: .value("Value", from), series: .value("Run", id))
            .foregroundStyle(color.opacity(0.7)).lineStyle(ChartInk.dashed)
        LineMark(x: .value("Time", end), y: .value("Value", to), series: .value("Run", id))
            .foregroundStyle(color.opacity(0.7)).lineStyle(ChartInk.dashed)
        PointMark(x: .value("Time", end), y: .value("Value", to))
            .foregroundStyle(color.opacity(0.7)).symbolSize(16)
            .annotation(position: .top, alignment: nearRightEdge ? .trailing : .center,
                        spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Text(endLabel).font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
    }

    /// Hovering the dashed line: a rule, the point on the line, and the tooltip beside the rule
    /// on the side with more room.
    @ChartContentBuilder
    func hoverMarks(at h: Date, color: Color, domain: (start: Date, end: Date)) -> some ChartContent {
        let v = value(at: h)
        let leftHalf = h < domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) / 2)
        RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                        overflowResolution: .init(x: .disabled, y: .fit(to: .chart))) {
                Tooltip(lines: [tooltipTime.string(from: h), hoverText(v)])
            }
        PointMark(x: .value("Time", h), y: .value("Value", v))
            .foregroundStyle(color.opacity(0.7)).symbolSize(36)
    }
}

/// The tooltip box drawn above a hovered point.
/// The menu bar popup is a translucent window: `.background` would be its see-through material,
/// and `.primary`/`.secondary` text is drawn vibrant, blending with what's behind the window,
/// so over an opaque box it all but vanishes. Hence fixed AppKit colours, flattened into one layer.
private struct Tooltip: View {
    let lines: [String]
    /// A line's colour (by its index in `lines`): a short stroke before it, as in the legend, so each
    /// row names its line in the chart. Rows without one line up with those that have one.
    var swatches: [Int: Color] = [:]
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 4) {
                    if !swatches.isEmpty && i > 0 {
                        Capsule().fill(swatches[i] ?? .clear).frame(width: 10, height: 3)
                    }
                    Text(s).font(.system(size: i == 0 ? 10 : 11, weight: i == 0 ? .regular : .semibold))
                        .foregroundStyle(Color(nsColor: i == 0 ? .secondaryLabelColor : .labelColor))
                }
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: .windowBackgroundColor).shadow(.drop(color: .black.opacity(0.25), radius: 3)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        )
        .compositingGroup()
    }
}

private let tooltipTime: DateFormatter = {
    let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE d MMM, HH:mm"; return f
}()

/// Hover layer: maps the pointer to the nearest recorded time, or, past the last one and over
/// a projection (`future`: from now to where the dashed line ends), to the time under the pointer.
private struct HoverLayer: ViewModifier {
    let times: [Date]
    var future: (from: Date, to: Date)? = nil
    @Binding var hovered: Date?

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let loc) = phase, let frame = proxy.plotFrame else { hovered = nil; return }
                        let x = loc.x - geo[frame].origin.x
                        guard let t: Date = proxy.value(atX: x), !times.isEmpty else { hovered = nil; return }
                        if let f = future, f.from < t {
                            hovered = t < f.to ? t : f.to
                            return
                        }
                        hovered = times.min { abs($0.timeIntervalSince(t)) < abs($1.timeIntervalSince(t)) }
                    }
            }
        }
    }
}

// MARK: Looking back (shared)

/// "‹ This week ›": steps back through earlier periods (or pages of the overview). The title
/// returns to now when clicked.
private struct PeriodStepper: View {
    let title: String
    let canGoBack: Bool
    @Binding var back: Int

    var body: some View {
        HStack(spacing: 2) {
            arrow("chevron.left", enabled: canGoBack, help: "Earlier") { back += 1 }
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .onTapGesture { back = 0 }
                .help(back > 0 ? "Back to now" : "")
            arrow("chevron.right", enabled: back > 0, help: "Later") { back -= 1 }
        }
    }

    private func arrow(_ name: String, enabled: Bool, help: String, _ action: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.system(size: 9, weight: .semibold))
            .frame(width: 14, height: 14).contentShape(Rectangle())
            .foregroundStyle(enabled ? Color.primary : Color.primary.opacity(0.2))
            .onTapGesture { if enabled { action() } }
            .help(enabled ? help : "")
            .accessibilityLabel(help).accessibilityAddTraits(.isButton)
    }
}

/// The long view: one line across several periods (the weekly % or the money spent), with a dashed
/// rule at each reset and, just before it, what the period reached. A period that ran out gets an
/// orange point there. Drawn from at most one point per hour (the highest, so each climb and each
/// drop at a reset stay sharp).
private struct PeriodLine: View {
    /// Oldest first; the last may be the current one (its line ends at the latest point).
    let periods: [PeriodSummary]
    /// The periods the chart spans when they aren't all `periods` (with other accounts: theirs too);
    /// `periods` are then the ones labelled.
    var span: [PeriodSummary]? = nil
    let points: [(t: Date, value: Double)]
    let top: Double
    /// A reference line (the budget), labelled.
    var limit: (value: Double, label: String)? = nil
    /// The value of a period's end label and tooltips: "85%", "$1,240".
    let format: (Double) -> String
    /// What a period reached, in the line's units (the weekly % or the money).
    let reached: (PeriodSummary) -> Double
    let accessibility: String
    /// Times the 5 h session hit its limit: orange ticks along the bottom, counted per period.
    var hits: [LimitHit] = []
    /// When the weekly limit held you back, shaded, up to `now`; summed up in its week's hover from `history`.
    var held: [HeldBack] = []
    var history = UsageHistory()
    var now = Date()
    /// Other accounts over the same periods: an ochre line each, with what each of their periods
    /// reached labelled at its peak.
    var others: [(name: String, points: [(t: Date, value: Double)], peaks: [(t: Date, value: Double)])] = []
    var name: String? = nil
    /// The line's colour: the week's blue, or a model's week's ochre (Fable, without a 7 d week).
    var color: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let tint = color ?? ChartInk.series1(scheme)
        let full = Color(nsColor: MenuBarImage.color(.orange))
        let line = ChartPoint.hourly(points)
        let frame = span ?? periods
        let domainStart = frame.first?.start ?? Date(), domainEnd = frame.last?.end ?? Date()
        let resets = frame.dropFirst().map(\.start)
        // An unrecorded stretch across a reset isn't drawn: the value dropped at the reset, not along it.
        let gaps = ChartGap.between(line).filter { g in !resets.contains { g.from.t < $0 && $0 < g.to.t } }
        let otherLines = others.map { o in
            let line = ChartPoint.hourly(o.points)
            return (name: o.name, line: line, peaks: o.peaks,
                    gaps: ChartGap.between(line).filter { g in !resets.contains { g.from.t < $0 && $0 < g.to.t } })
        }
        let times = Array(Set(line.map(\.t) + otherLines.flatMap { $0.line.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times)
        let otherTint = ChartInk.series3(scheme)
        // Reset dates on the axis; every second one when there are many.
        let every = resets.count > 6 ? 2 : 1
        let axisDates = resets.enumerated().filter { (resets.count - 1 - $0.offset) % every == 0 }.map(\.element)
        let hover = active.flatMap { hoverText(at: $0, line: line, others: otherLines.map { (name: $0.name, line: $0.line) }, frame: frame) }

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name)) }
        Chart {
            heldShading(held, from: domainStart, to: min(domainEnd, now), now: now, top: top, scheme: scheme)
            ForEach(Array(otherLines.enumerated()), id: \.offset) { i, o in
                ForEach(o.gaps) { g in
                    LineMark(x: .value("Time", g.from.t), y: .value("Used", g.from.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                        .foregroundStyle(otherTint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                    LineMark(x: .value("Time", g.to.t), y: .value("Used", g.to.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                        .foregroundStyle(otherTint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                }
                recordedLine(o.line, y: "Used", id: "other-\(i)", color: otherTint,
                             style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                ForEach(Array(o.peaks.enumerated()), id: \.offset) { _, pk in
                    PointMark(x: .value("Time", pk.t), y: .value("Used", pk.value)).foregroundStyle(otherTint).symbolSize(14)
                        .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            if active == nil {
                                Text(format(pk.value)).font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary).monospacedDigit()
                            }
                        }
                }
            }
            if let limit {
                RuleMark(y: .value("Limit", limit.value)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text(limit.label).font(.system(size: 9)).foregroundStyle(ChartInk.label)
                    }
            }
            ForEach(resets, id: \.self) { r in
                RuleMark(x: .value("Reset", r)).foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            ForEach(gaps) { g in
                LineMark(x: .value("Time", g.from.t), y: .value("Used", g.from.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                LineMark(x: .value("Time", g.to.t), y: .value("Used", g.to.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
            }
            recordedLine(line, y: "Used", id: "line", color: tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            ForEach(Array(hits.enumerated()), id: \.offset) { _, h in
                RuleMark(x: .value("Time", h.at), yStart: .value("Used", 0), yEnd: .value("Used", top * Self.tickHeight(h)))
                    .foregroundStyle(full).lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            // What each period reached, at its last recorded point (the line's top before the reset),
            // and how often the 5 h session hit its limit in it.
            ForEach(periods, id: \.start) { p in
                let count = Self.hits(hits, in: p).count
                PointMark(x: .value("Time", p.lastRecorded), y: .value("Used", reached(p)))
                    .foregroundStyle(p.ranOutAt != nil ? full : tint).symbolSize(p.ranOutAt != nil ? 22 : 14)
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if active == nil {
                            VStack(spacing: 0) {
                                if count > 0 {
                                    Text("5h ×\(count)").font(.system(size: 8)).foregroundStyle(ChartInk.label)
                                }
                                Text(format(reached(p))).font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.primary)
                            }
                            .monospacedDigit()
                        }
                    }
            }
            if let h = active, let hover {
                hoverMarks(at: h, hover, leftHalf: h < domainStart.addingTimeInterval(domainEnd.timeIntervalSince(domainStart) / 2), tint: tint)
            }
        }
        .chartXScale(domain: domainStart...domainEnd)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: axisDates) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, top / 2, top]) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
                AxisValueLabel { if let d = v.as(Double.self) { Text(format(d)) } }
                    .font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
        }
        .modifier(HoverLayer(times: times, hovered: $hovered))
        .padding(.top, hits.isEmpty ? 14 : 24)   // room for the end labels (and hit counts) at the top
        .frame(height: hits.isEmpty ? 124 : 134)
        .accessibilityLabel(accessibility + (others.isEmpty ? "" : ", a line per account")
                            + (held.contains { domainStart < $0.until(now) && $0.start < domainEnd } ? ", shaded while held back" : ""))
        }
    }

    // The hover is put together outside the chart, a list at a time: as sums of lists inside the chart, it took
    // GitHub's older compiler too long to type-check.

    /// The tooltip's lines at `h`, and the value to put a dot on (none with several accounts' lines).
    private func hoverText(at h: Date, line: [ChartPoint], others: [(name: String, line: [ChartPoint])],
                           frame: [PeriodSummary]) -> (lines: [String], dot: Double?)? {
        var lines: [String] = [tooltipTime.string(from: h)]
        let hit: [String] = Self.nearHit(hits, at: h).map(hitLines) ?? []
        if others.isEmpty {
            guard let p = line.last(where: { $0.t == h }) else { return nil }
            lines.append(format(p.value))
            lines += hit
            lines += Self.periodNote(periods, hits: hits, at: h)
            lines += heldNote(periods, at: h)
            return (lines, p.value)
        }
        let accounts: [(name: String, line: [ChartPoint])] = [(name: name ?? "This account", line: line)] + others
        for a in accounts {
            if let v = value(at: h, in: a.line.map { (t: $0.t, value: $0.value) }) { lines.append("\(a.name): \(format(v))") }
        }
        lines += hit
        if let period = Self.periodNote(frame, hits: hits, at: h).first { lines.append(period) }
        lines += heldNote(frame, at: h)
        return (lines, nil)
    }

    @ChartContentBuilder
    private func hoverMarks(at h: Date, _ hover: (lines: [String], dot: Double?), leftHalf: Bool, tint: Color) -> some ChartContent {
        RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Tooltip(lines: hover.lines)
            }
        if let dot = hover.dot {
            PointMark(x: .value("Time", h), y: .value("Used", dot)).foregroundStyle(tint).symbolSize(36)
        }
    }

    /// The stretches of holding back that began in the hovered week, summed up.
    private func heldNote(_ frame: [PeriodSummary], at t: Date) -> [String] {
        guard let p = frame.first(where: { $0.start.isAtOrBefore(t) && t < $0.end }) else { return [] }
        let ranOut = (periods.first { $0.start == p.start } ?? p).ranOutAt != nil
        return held.filter { p.start.isAtOrBefore($0.start) && $0.start < p.end }
            .flatMap { heldBackLines($0, in: history, ranOut: ranOut, now: now) }
    }

    /// A hit's tick, as a share of the chart's height: taller the longer it blocked the session, from
    /// a few minutes (3%, still visible) to a whole 5-hour session (20%, clear of most of the line).
    static func tickHeight(_ hit: LimitHit) -> Double {
        0.03 + 0.17 * min(hit.blocked / (5 * 3600), 1)
    }

    /// The hit nearest a hovered time, within 3 hours (the long view hovers hourly points).
    static func nearHit(_ hits: [LimitHit], at t: Date) -> LimitHit? {
        hits.filter { abs($0.at.timeIntervalSince(t)) < 3 * 3600 }.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) }
    }

    static func hits(_ hits: [LimitHit], in p: PeriodSummary) -> [LimitHit] {
        hits.filter { p.start.isAtOrBefore($0.at) && $0.at < p.end }
    }

    /// For the hover: the period's dates, when it ran out, and the 5 h limit hits in it.
    static func periodNote(_ periods: [PeriodSummary], hits all: [LimitHit], at t: Date) -> [String] {
        guard let p = periods.first(where: { $0.start.isAtOrBefore(t) && t < $0.end }) else { return [] }
        var lines = [periodRange(p.start, p.end)]
        if let out = p.ranOutAt {
            let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE d MMM, HH:mm"
            lines.append("ran out \(f.string(from: out))")
        }
        let hits = Self.hits(all, in: p)
        if !hits.isEmpty {
            // The blocked times added up, as one span for the wording ("at least" if any reset is unknown).
            let total = hits.reduce(0) { $0 + $1.blocked }
            let zero = Date(timeIntervalSince1970: 0), end = Date(timeIntervalSince1970: total)
            let sum = LimitHit(at: zero, lastFull: end, resetSeen: hits.contains(where: \.atLeast) ? nil : end)
            lines.append("5h limit hit \(hits.count)× · blocked \(blockedText(sum)) in all")
        }
        return lines
    }
}

/// The time held back from the weekly limit, behind the lines: light from Easing off, stronger from Only sparingly.
@ChartContentBuilder
private func heldShading(_ held: [HeldBack], from: Date, to: Date, now: Date, top: Double, scheme: ColorScheme) -> some ChartContent {
    let spans = held.flatMap { h in
        h.parts.map { (kind: $0.mark.kind, from: max($0.mark.at, from), to: min($0.to ?? h.until(now), to)) }
    }.filter { $0.from < $0.to }
    ForEach(Array(spans.enumerated()), id: \.offset) { _, s in
        RectangleMark(xStart: .value("Time", s.from), xEnd: .value("Time", s.to), yStart: .value("Used", 0), yEnd: .value("Used", top))
            .foregroundStyle(ChartInk.held(s.kind, scheme))
    }
}

/// "5–12 Nov", "29 Oct – 5 Nov": a period's days, its end being the reset (so the day before).
func periodRange(_ start: Date, _ end: Date, timeZone: TimeZone = .current) -> String {
    let last = end.addingTimeInterval(-1)
    var cal = Calendar(identifier: .gregorian); cal.timeZone = timeZone
    let f = DateFormatter(); f.locale = HumanTime.en; f.timeZone = timeZone
    if cal.component(.month, from: start) == cal.component(.month, from: last) {
        f.dateFormat = "d"; let a = f.string(from: start)
        f.dateFormat = "d MMM"; return "\(a)–\(f.string(from: last))"
    }
    f.dateFormat = "d MMM"
    return "\(f.string(from: start)) – \(f.string(from: last))"
}

/// "1h 40m", "45m": how long a session was blocked, to 5 minutes.
func blockedText(_ hit: LimitHit) -> String {
    let minutes = max(5, Int((hit.blocked / 300).rounded()) * 5)
    let text = minutes < 60 ? "\(minutes)m" : minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    return (hit.atLeast ? "at least " : "") + text
}

/// "5h limit hit Tue 14:20", "blocked 1h 40m": a hit for the hover.
func hitLines(_ hit: LimitHit) -> [String] {
    let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE HH:mm"
    return ["5h limit hit \(f.string(from: hit.at))",
            hit.resetSeen == nil ? "blocked until the session resets" : "blocked \(blockedText(hit))"]
}

/// Periods per page of the long view: few enough that each one's end label has room.
private let weeksPage = 8, monthsPage = 6

// MARK: Budget

private let utc: TimeZone = TimeZone(identifier: "UTC")!
private func utcFormatter(_ format: String) -> DateFormatter {
    let f = DateFormatter(); f.locale = HumanTime.en; f.timeZone = utc; f.dateFormat = format; return f
}
private func localFormatter(_ format: String) -> DateFormatter {
    let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = format; return f
}
private let localDay = localFormatter("EEE d MMM")
private let localAxisDay = localFormatter("d MMM")
private let localWeekday = localFormatter("EEE")
private let localDayTime: DateFormatter = {
    let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "d MMM, HH:mm"; return f
}()

/// A two-option switch drawn in SwiftUI (renders in previews, unlike the AppKit segmented control).
/// Small two-or-more-way switch (the chart mode, the menu bar style).
struct ModeSwitch: View {
    @Binding var mode: String
    let options: [(String, String)]
    /// Options that can't be picked right now, with why (shown on hover), greyed out.
    var disabled: [String: String] = [:]
    var body: some View {
        // Each option is its own small view: as one expression, the GitHub runner's compiler gave up
        // type-checking it (0.1.15).
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                ModeSegment(label: option.1, selected: mode == option.0, reason: disabled[option.0]) { mode = option.0 }
            }
        }
        .padding(1)
        .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
        // Never squeezed into two lines ("Mont h"): what's beside it gives way.
        .fixedSize()
    }
}

/// A line's name in the legend, which hides or shows the line with a click (the long view: switches to it). Off: dimmed, its stroke
/// grey and broken, so it isn't told by colour alone.
private struct LegendSwitch: View {
    let name: String
    let color: Color
    /// More about the line, on hover.
    let detail: String?
    let on: Bool
    /// What a click does, on hover.
    let action: String
    /// Nil for the last line showing, which stays.
    let click: (() -> Void)?
    @ViewState private var hovered = false

    private var help: String { [detail, click == nil ? nil : action].compactMap { $0 }.joined(separator: "\n") }

    var body: some View {
        Button { click?() } label: {
            HStack(spacing: 4) {
                stroke.frame(width: 10, height: 2)
                Text(name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).opacity(on ? 1 : 0.55)
            }
            // A bigger target than the 10 pt text, without moving anything.
            .padding(.horizontal, 4).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(hovered && click != nil ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -4).padding(.vertical, -3)
        .onHover { hovered = $0 }
        .helpIfAny(help)
        .accessibilityLabel(name + " line")
        .accessibilityValue(on ? "Shown" : "Hidden")
    }

    @ViewBuilder private var stroke: some View {
        if on {
            Capsule().fill(color)
        } else {
            HStack(spacing: 2) { Capsule(); Capsule() }.foregroundStyle(ChartInk.muted)
        }
    }
}

/// One option of a ModeSwitch.
private struct ModeSegment: View {
    let label: String
    let selected: Bool
    /// Why it can't be picked right now (shown on hover); nil when it can.
    let reason: String?
    let pick: () -> Void

    private var ink: Color { selected ? Color.primary : reason == nil ? Color.secondary : Color.secondary.opacity(0.4) }
    private var fill: Color { selected ? Color.primary.opacity(0.12) : Color.clear }

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: selected ? .semibold : .regular))
            .foregroundStyle(ink)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(fill))
            .contentShape(Rectangle())
            .onTapGesture { if reason == nil { pick() } }
            .help(reason ?? "")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct BudgetHistoryChart: View, Equatable {
    /// Everything passed in (a new one belongs here too, or its changes won't show); the settings and
    /// the hover below redraw the chart by themselves.
    static func == (a: Self, b: Self) -> Bool {
        a.now == b.now && a.window == b.window && a.extra == b.extra && a.extraView == b.extraView && a.frozen == b.frozen
            && a.name == b.name && a.logWeights == b.logWeights && a.others == b.others && a.history == b.history
    }

    let window: UsageWindow
    let history: UsageHistory
    let logWeights: [UsageWeight]
    let now: Date
    /// Pro/Max extra usage rather than an Enterprise/Team budget: titled so, and never estimated.
    var extra = false
    /// Extra usage on its own chart: used or left, in money or %, as the View menu says.
    var extraView = ExtraUsageView()
    /// An account that isn't signed in, as when last seen: no projection, no log estimates.
    var frozen = false
    /// Other accounts' budgets in the same currency, drawn as their own lines in every view.
    var others: [BudgetOverlay] = []
    /// This chart's account, named in the legend and the hover when there are others.
    var name: String? = nil
    @AppStorage(ChartRange.budgetKey) private var savedMode = "total"
    @Environment(\.chartRangeInRow) private var rangeInRow
    @Environment(\.previewBudgetMode) private var previewMode
    @Environment(\.previewChartScale) private var previewScale
    @Environment(\.previewBack) private var previewBack
    /// How many periods back (Total, Per day), days back (Day), or pages of periods back (the overview).
    @ViewState private var stepBack = 0

    /// Used or left, in money or %: the View menu's choice only on extra usage's own chart; beside
    /// other accounts' budgets, money used (a line counting down wouldn't compare).
    private var amounts: Amounts { Amounts(window.spend!, extra: extra, view: others.isEmpty ? extraView : nil) }
    /// Extra usage beside budgets: each line says which it is, as they count different things.
    private var mixed: Bool { extra && !others.isEmpty }
    private var legendName: String? { mixed ? "\(name ?? "This account") · extra usage" : name }
    private func otherName(_ o: BudgetOverlay) -> String { mixed ? "\(o.name) · budget" : o.name }

    var body: some View {
        let spend = window.spend!
        let reset = window.resetsAt ?? now
        let back = previewBack ?? stepBack
        let currentStart = reset.addingTimeInterval(-(window.duration ?? 30 * 86400))
        let period = spend.period
        let mode = ChartRange.chosen(savedMode, ChartRange.budget(window), key: ChartRange.budgetKey,
                                     previewScale: previewScale, previewMode: previewMode)
        let day = mode == "day"
        let (start, end) = day ? LimitsHistoryChart.dayRange(now: now, back: back)
            : (back == 0 ? currentStart : UsageHistory.periodStart(of: window, back: back) ?? currentStart,
               back == 0 ? reset : UsageHistory.periodStart(of: window, back: back - 1) ?? reset)
        let filled = day ? dayPoints(start: start, end: end, currentStart: currentStart, spend: spend)
            : points(back: back, start: start, end: end, spend: spend)
        let unit = period == "weekly" ? "week" : period == "daily" ? "day" : "month"
        let units = period == "weekly" ? "weeks" : period == "daily" ? "days" : "months"
        let oldest = ([history.series(window.key, from: .distantPast).first { $0.estimated != true }?.t]
                      + others.map { $0.history.series($0.window.key, from: .distantPast).first?.t }).compactMap { $0 }.min()
        let own = mode == "overview" ? history.periods(of: window) : []
        // With other accounts, the periods span all of them (an account may be the only one in a
        // month); what each reached is labelled from its own periods.
        let periods = mode == "overview" && !others.isEmpty
            ? UsageHistory(points: history.points.filter { $0.key == window.key && $0.estimated != true }
                           + others.flatMap { o in o.history.points.filter { $0.key == o.window.key } }).periods(of: window)
            : own
        let what = extra ? "Extra usage" : "Spent"
        let title = mode == "overview" ? (back == 0 ? "Recent \(units)" : "Earlier \(units)")
            : day ? LimitsHistoryChart.dayTitle(start, back: back)
            : back > 0 ? Self.periodName(start, end, period: period)   // the switch says Month (or Week) or Per day
            // Extra usage's switch has four ranges: "Extra usage this month" didn't fit beside it.
            : extra ? what : mode == "daily" ? "\(what) per day" : "\(what) this \(unit)"

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                PeriodStepper(title: title,
                              canGoBack: mode == "overview" ? periods.count > (back + 1) * Self.page(period)
                                                            : oldest.map { $0 < start } ?? false,
                              back: $stepBack)
                if day, filled.count >= 2 {
                    let scale = pow(10, Double(spend.limit.exponent))
                    Text("+" + currency(Double(UsageHistory.spent(filled)) / scale, spend.limit.currency,
                                        decimals: spend.limit.exponent))
                        .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                // The running total is named by its period ("Month", like the limits graph's "Week"):
                // "Total" didn't say of what, and "This month" would be wrong after stepping back.
                let options = ChartRange.budget(window)
                if options.count > 1 && !rangeInRow {
                    ModeSwitch(mode: Binding(get: { mode }, set: { savedMode = $0; stepBack = 0 }), options: options)
                }
            }
            if mode == "overview" {
                if periods.isEmpty {
                    EmptyHistory()
                } else {
                    let page = Array(periods.dropFirst(back * Self.page(period)).prefix(Self.page(period)).reversed())
                    let code = spend.limit.currency, scale = pow(10, Double(spend.limit.exponent))
                    // Extra usage in %: each month's share of the limit (never Left: a month's line
                    // runs from its reset, so what's left is the same line upside down).
                    let pct = amounts.percent
                    let toY: (Double) -> Double = { pct ? $0 / spend.limit.amount * 100 : $0 }
                    let reached: (PeriodSummary) -> Double = { toY(Double($0.peakUsedMinor ?? 0) / scale) }
                    let from = page.first?.start ?? start, to = min(page.last?.end ?? now, now)
                    let mine = own.filter { p in page.contains { $0.start == p.start } }.reversed()
                    let lines = others.map { o in
                        (name: otherName(o), points: o.values(o.history.series(o.window.key, from: from, to: to)),
                         peaks: o.history.periods(of: o.window).filter { from.isAtOrBefore($0.start) && $0.start < to }
                             .map { (t: $0.lastRecorded, value: o.values([HistoryPoint(t: $0.lastRecorded, key: o.window.key,
                                                                                      percent: $0.peak, usedMinor: $0.peakUsedMinor)]).first?.value ?? 0) })
                    }.filter { !$0.points.isEmpty }
                    let otherTop = lines.flatMap { $0.points.map(\.value) }.max() ?? 0
                    let peak = page.map(reached).max() ?? 0
                    let top = pct ? amounts.axisTop(peak, moneyTop: 100) : niceCeil(max(peak, spend.limit.amount, otherTop) * 1.05)
                    PeriodLine(periods: others.isEmpty ? page : Array(mine), span: others.isEmpty ? nil : page,
                               points: history.series(window.key, from: from, to: to)
                                   .filter { $0.estimated != true && $0.usedMinor != nil }
                                   .map { (t: $0.t, value: toY(Double($0.usedMinor ?? 0) / scale)) },
                               top: top, limit: (toY(spend.limit.amount), "\(extra ? "Limit" : "Budget") \(currency(spend.limit.amount, code))"),
                               format: { pct ? "\(Int($0.rounded()))%" : currency($0, code) }, reached: reached,
                               accessibility: "\(extra ? "Extra usage" : "Money spent") over the last \(page.count) \(units), with each reset marked",
                               others: lines, name: legendName)
                }
            } else if extra, others.isEmpty, !filled.isEmpty, filled.allSatisfy({ ($0.usedMinor ?? 0) == 0 }) {
                // Extra usage is only spent once a limit runs out: a chart flat at $0 says nothing.
                Text("Extra usage: none \(back > 0 ? (day ? "that day" : "that \(unit)") : day ? "today" : "this \(unit)")"
                     + " (\(currency(spend.limit.amount, spend.limit.currency)) limit).")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if filled.count < 2 && overlays(mode: mode, start: start, end: end).allSatisfy({ $0.points.count < 2 }) {
                EmptyHistory()
            } else if day {
                BudgetDayLine(window: window, points: filled, start: start, end: end, now: back == 0 ? now : end,
                              resets: dayResets(start: start, end: end, currentStart: currentStart),
                              limitName: extra ? "Limit" : "Budget", title: title,
                              others: overlays(mode: mode, start: start, end: end), name: legendName, amounts: amounts)
            } else if mode == "daily" {
                // Local days, like Day: those the period covers for at least half the day, each
                // counted in full (also across a reset), so a bar is the Day view's "+$…".
                let dayStarts = UsageHistory.periodDays(start: start, end: end)
                let from = dayStarts.first ?? start
                let to = dayStarts.last.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? end
                DailySpendBars(window: window,
                               days: UsageHistory.dailySpend(dayPoints(start: from, end: to, currentStart: currentStart, spend: spend)),
                               dayStarts: dayStarts, start: from, end: to,
                               now: back == 0 ? now : end,
                               others: others.compactMap { o in
                                   let pts = o.history.series(o.window.key, from: .distantPast, to: to).filter { $0.usedMinor != nil }
                                   guard pts.contains(where: { from.isAtOrBefore($0.t) }) else { return nil }
                                   let days = UsageHistory.dailySpend(UsageHistory.budgetDay(pts, from: from, to: to)).filter { $0.usedMinor > 0 }
                                   return (name: otherName(o), days: days, scale: pow(10, Double(o.window.spend?.limit.exponent ?? 2)))
                               }, name: legendName)
            } else {
                BudgetLine(window: window, points: filled, start: start, reset: end, now: back == 0 ? now : end,
                           limitName: extra ? "Limit" : "Budget", past: back > 0 || frozen,
                           others: overlays(mode: mode, start: start, end: end), name: legendName, amounts: amounts)
            }
            if mode != "overview", let note = Self.footnote(filled, start: start,
                                                            usesLogs: !extra && !frozen && (day ? end > currentStart : back == 0)) {
                Text(note).font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Beside a budget: the ⓘ at the end of the legend (drawn only while a budget is).
        .environment(\.legendInfo, mixed ? "Extra usage is only what went past the plan's limits; a budget is all usage. Never added up." : nil)
        // The switch above the charts changes the range too: start again from now.
        .onChange(of: savedMode) { stepBack = 0 }
    }

    /// The current period: recorded, with the unrecorded start estimated from Claude Code's logs.
    /// A past one: what was recorded, as it was (the logs are only read for the current period).
    /// Other accounts' lines over `start`…`end`: in Day from what each had at 00:00, otherwise each
    /// account's own amounts in the period. Only accounts with points in it.
    private func overlays(mode: String, start: Date, end: Date) -> [OverlayLine] {
        others.compactMap { o in
            let key = o.window.key
            let pts = mode == "day"
                ? UsageHistory.budgetDay(o.history.series(key, from: .distantPast, to: end).filter { $0.usedMinor != nil }, from: start, to: end)
                : o.history.budgetSeries(key, periodStart: start, to: end)
            // Only an account that recorded something in it (Day starts from what it had at 00:00,
            // which an account long gone would carry along).
            guard o.history.series(key, from: start, to: end)
                .contains(where: { $0.t < end && $0.usedMinor != nil && $0.estimated != true }) else { return nil }
            return OverlayLine(name: otherName(o), points: o.values(pts), limit: mode == "day" ? nil : o.limit)
        }
    }

    private func points(back: Int, start: Date, end: Date, spend: Spend) -> [HistoryPoint] {
        guard back == 0 else { return history.budgetSeries(window.key, periodStart: start, to: end) }
        let current = HistoryPoint(t: now, key: window.key, percent: window.percent, usedMinor: spend.used.minor)
        let recorded = history.budgetSeries(window.key, periodStart: start, current: current)
        return UsageHistory.filledBudget(recorded, periodStart: start, weights: logWeights, limitMinor: spend.limit.minor)
    }

    /// One local day: what was used at its start, then the day's points. The current period's part
    /// comes with its estimates (as in the Month view), the part before it as recorded.
    private func dayPoints(start: Date, end: Date, currentStart: Date, spend: Spend) -> [HistoryPoint] {
        let earlier = history.series(window.key, from: .distantPast, to: min(end, currentStart))
            .filter { $0.usedMinor != nil && $0.t < currentStart }
        let current = end > currentStart ? points(back: 0, start: currentStart, end: window.resetsAt ?? now, spend: spend) : []
        return UsageHistory.budgetDay(earlier + current, from: start, to: end)
    }

    /// Where the budget reset within the day: a recorded drop, or the current period's start.
    private func dayResets(start: Date, end: Date, currentStart: Date) -> [Date] {
        var out = history.resets(window.key, from: start, to: end)
        if currentStart.isAtOrAfter(start), currentStart < end,
           !out.contains(where: { abs($0.timeIntervalSince(currentStart)) < 1200 }) { out.append(currentStart) }
        return out.sorted()
    }

    /// Periods per page of the long view.
    static func page(_ period: String?) -> Int { period == "weekly" ? weeksPage : period == "daily" ? 14 : monthsPage }

    /// "Oct 2026" for a calendar month, else its days ("5–12 Nov").
    static func periodName(_ start: Date, _ end: Date, period: String?) -> String {
        period == "monthly" || period == nil ? utcFormatter("MMM yyyy").string(from: start)
                                             : periodRange(start, end, timeZone: utc)
    }


    /// Says where the curve isn't recorded: estimated from the logs, or not known at all.
    /// `usesLogs`: false for Pro/Max extra usage, which is never estimated from the logs.
    static func footnote(_ pts: [HistoryPoint], start: Date, usesLogs: Bool = true) -> String? {
        var notes: [String] = []
        if pts.contains(where: { $0.estimated == true }) {
            notes.append("Grey: not recorded; estimated from Claude Code's logs on this Mac, scaled to the real totals.")
        } else if let first = pts.first, first.t.timeIntervalSince(start) > UsageHistory.fillableGap {
            notes.append("Recorded since \(localDayTime.string(from: first.t))"
                         + (usesLogs ? "; no Claude Code logs cover the time before." : "."))
        }
        if hasFaintGap(pts, start: start) {
            notes.append(usesLogs ? "Faint: not recorded, and no Claude Code activity to place the spending."
                                  : "Faint: not recorded.")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    /// The same gaps `BudgetLine` draws faint: unrecorded for over an hour while the amount rose.
    static func hasFaintGap(_ pts: [HistoryPoint], start: Date) -> Bool {
        let values = pts.map { ($0.t, Double($0.usedMinor ?? 0)) }
        let startsLate = pts.first.map { $0.t.timeIntervalSince(start) > UsageHistory.fillableGap } ?? false
        return !ChartGap.gaps((startsLate ? [(start, 0)] : []) + values).isEmpty
    }
}

/// Money spent so far as a line, with a dashed projection to the reset.
private struct BudgetLine: View {
    let window: UsageWindow
    let points: [HistoryPoint]
    let start: Date, reset: Date, now: Date
    /// What the limit line says: "Budget" (Enterprise/Team) or "Limit" (Pro/Max extra usage).
    var limitName = "Budget"
    /// A past period: no projection, and the line ends at its last recorded amount.
    var past = false
    /// Other accounts' budgets in this period (same currency), each its own line.
    var others: [OverlayLine] = []
    /// The signed-in account's name, for the legend and the hover when there are others.
    var name: String? = nil
    /// Used or left, in money or %: see `Amounts`.
    let amounts: Amounts
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let spend = window.spend!
        let code = spend.limit.currency
        let scale = pow(10, Double(spend.limit.exponent))
        let a = amounts
        let line = ChartPoint.runs(points.map { ($0.t, a.y(Double($0.usedMinor ?? 0) / scale), $0.estimated == true) })
        // Before the first recorded point the period started at zero, so that stretch is a gap too.
        let startsLate = points.first.map { $0.t.timeIntervalSince(start) > UsageHistory.fillableGap } ?? false
        let gaps = ChartGap.gaps((startsLate ? [(start, a.y(0))] : []) + points.map { ($0.t, a.y(Double($0.usedMinor ?? 0) / scale)) })
        let endPoint = past ? (t: line.last?.t ?? start, amount: line.last?.value ?? a.y(0)) : (t: now, amount: a.y(spend.used.amount))
        let projected = past ? nil : window.forecast(now: now).lands.map { spend.limit.amount * $0 / 100 }
        let projection = projected.map { to in
            // End label rounded like the outlook line ("on track for about $950"); left: what would be left.
            ChartProjection(now: now, from: a.y(spend.used.amount), end: reset, to: a.y(to),
                            endLabel: "≈ " + (a.left || a.percent ? a.text(a.y(to)) + (a.left ? " left" : "")
                                              : spend.approxFromUsed(percent: to / spend.limit.amount * 100)),
                            hoverText: { "≈ \(a.text($0))\(a.left ? " left" : "") projected" })
        }
        let otherPeak = others.flatMap { $0.points.map(\.value) }.max() ?? 0
        let peak = max(endPoint.amount, projection?.to ?? 0, otherPeak, a.left ? a.limitY : 0)
        // Show the whole budget only when the curve gets near it; otherwise the line would hug the
        // floor. Left starts at the limit.
        let showLimit = a.left || a.limitY <= niceCeil(peak * 1.15) * 1.5
        // The projection's end too: past the budget it ran off the top, its label over the range switch.
        let top = a.axisTop(peak, moneyTop: showLimit ? niceCeil(max(a.limitY, peak) * 1.05) : niceCeil(peak * 1.15))
        // In %: room above 100% for the limit's label.
        let domainTop = a.percent ? top * 1.08 : top
        let tint = ChartInk.series1(scheme)
        let times = Array(Set(line.map(\.t) + others.flatMap { $0.points.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times, future: projection?.span)

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name)) }
        Chart {
            overlayMarks(others, color: ChartInk.series3(scheme), top: top, code: code, labels: active == nil)
            if showLimit {
                RuleMark(y: .value("Budget", a.limitY))
                    .foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    // Left starts at the limit, labelled there: the limit's name goes to the other end.
                    .annotation(position: .top, alignment: a.left ? .trailing : .leading, spacing: 2) {
                        Text("\(limitName) \(currency(spend.limit.amount, code))")
                            .font(.system(size: 9)).foregroundStyle(ChartInk.label)
                    }
            }
            ForEach(gaps) { g in
                LineMark(x: .value("Time", g.from.t), y: .value("Spent", g.from.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                LineMark(x: .value("Time", g.to.t), y: .value("Spent", g.to.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
            }
            recordedLine(line.filter(\.estimated), y: "Spent", id: "spent", color: ChartInk.estimated(scheme), style: ChartInk.line)
            recordedLine(line.filter { !$0.estimated }, y: "Spent", id: "spent", color: tint, style: ChartInk.line)
            if let projection {
                projection.marks(color: tint, domain: (start, reset))
            }
            // Value at the line's end (extra usage: with what's left). Left: below it, as the line
            // starts at the limit's rule.
            PointMark(x: .value("Time", endPoint.t), y: .value("Spent", endPoint.amount))
                .foregroundStyle(tint).symbolSize(28)
                .annotation(position: a.left ? .bottom : .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if active == nil {
                        Text(a.label(endPoint.amount)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary).monospacedDigit()
                    }
                }
            if let h = active, now < h, let projection {
                projection.hoverMarks(at: h, color: tint, domain: (start, reset))
            } else if let h = active, !others.isEmpty {
                // Each account's amount at that time, named.
                let mine = value(at: h, in: line.map { (t: $0.t, value: $0.value) })
                let rows = [(name ?? "This account", mine)] + others.map { ($0.name, value(at: h, in: $0.points)) }
                RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: h < start.addingTimeInterval(reset.timeIntervalSince(start) / 2) ? .trailing : .leading,
                                alignment: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: [tooltipTime.string(from: h)] + rows.compactMap { n, v in
                            v.map { "\(n): \(currency($0, code, decimals: spend.limit.exponent))" }
                        })
                    }
                if let mine { PointMark(x: .value("Time", h), y: .value("Spent", mine)).foregroundStyle(tint).symbolSize(36) }
                ForEach(Array(others.enumerated()), id: \.offset) { _, o in
                    if let v = value(at: h, in: o.points) {
                        PointMark(x: .value("Time", h), y: .value("Spent", v)).foregroundStyle(ChartInk.series3(scheme)).symbolSize(36)
                    }
                }
            } else if let h = active, let p = line.last(where: { $0.t == h }) {
                RuleMark(x: .value("Time", p.t)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", p.t), y: .value("Spent", p.value))
                    .foregroundStyle(tint).symbolSize(40)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        let amount = currency(p.value, code, decimals: spend.limit.exponent)
                        // From the data, not the drawn point: a run's first point repeats the
                        // previous run's last one, which may be recorded.
                        let src = points.last { $0.t == p.t }
                        Tooltip(lines: [tooltipTime.string(from: p.t)]
                                + (src?.estimated != true ? a.hover(p.value)
                                   : [src?.idle == true ? "about \(amount) · no activity" : amount + " (estimated)"]))
                    }
            }
        }
        .chartXScale(domain: start...reset)
        .chartYScale(domain: 0...domainTop)
        .chartXAxis { dayAxis(period: spend.period, start: start, end: reset) }
        .chartYAxis {
            if a.percent { amountAxis(values: [0, top / 2, top]) { a.text($0) } } else { moneyAxis(top: top, code: code) }
        }
        .modifier(HoverLayer(times: times, future: projection?.span, hovered: $hovered))
        .padding(.top, 6)
        .frame(height: 110)
        .accessibilityLabel((a.tellsLeft ? "Extra usage over time this month" + (a.left ? ", as what's left of the limit" : "")
                             : "Money spent over time this budget period") + (others.isEmpty ? "" : ", a line per account"))
        }
    }
}

/// One day of the budget: the amount used, from what it was at 00:00 to 24:00, on a scale that
/// fits the day (so the day's spending isn't a sliver at the top of the month's). A dashed line
/// where the budget reset. No projection: the budget's runs to its reset, not to midnight.
private struct BudgetDayLine: View {
    let window: UsageWindow
    let points: [HistoryPoint]
    let start: Date, end: Date, now: Date
    let resets: [Date]
    var limitName = "Budget"
    let title: String
    /// Other accounts' amounts over the same day (same currency), each its own line.
    var others: [OverlayLine] = []
    var name: String? = nil
    /// Used or left, in money or %: see `Amounts`.
    let amounts: Amounts
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let spend = window.spend!
        let code = spend.limit.currency
        let scale = pow(10, Double(spend.limit.exponent))
        let a = amounts
        let values = points.map { a.y(Double($0.usedMinor ?? 0) / scale) } + others.flatMap { $0.points.map(\.value) }
        let line = ChartPoint.runs(points.map { ($0.t, a.y(Double($0.usedMinor ?? 0) / scale), $0.estimated == true) })
        let startsLate = points.first.map { $0.t.timeIntervalSince(start) > UsageHistory.fillableGap } ?? false
        let gaps = ChartGap.gaps(points.map { ($0.t, a.y(Double($0.usedMinor ?? 0) / scale)) })
        let (low, high, step) = Self.scale(values)
        let showLimit = a.limitY <= high && a.limitY >= low
        // Cents (or tenths of a %) where whole amounts would read the same ($11.91 → $12.40, not $12 → $12).
        let axisDecimals = step < 1 ? (a.percent ? 1 : spend.limit.exponent) : 0
        let labelDecimals = high - low < (a.percent ? 3 : 10) ? (a.percent ? 1 : spend.limit.exponent) : 0
        let tint = ChartInk.series1(scheme)
        let times = Array(Set(line.map(\.t) + others.flatMap { $0.points.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times)

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name)) }
        Chart {
            overlayMarks(others.map { OverlayLine(name: $0.name, points: $0.points) }, color: ChartInk.series3(scheme),
                         top: high, code: code, labels: active == nil, decimals: labelDecimals)
            ForEach(resets, id: \.self) { r in
                RuleMark(x: .value("Reset", r)).foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            if showLimit {
                RuleMark(y: .value("Budget", a.limitY))
                    .foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    // Left starts at the limit, labelled there: the limit's name goes to the other end.
                    .annotation(position: .top, alignment: a.left ? .trailing : .leading, spacing: 2) {
                        Text("\(limitName) \(currency(spend.limit.amount, code))")
                            .font(.system(size: 9)).foregroundStyle(ChartInk.label)
                    }
            }
            ForEach(gaps) { g in
                LineMark(x: .value("Time", g.from.t), y: .value("Spent", g.from.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                LineMark(x: .value("Time", g.to.t), y: .value("Spent", g.to.value), series: .value("Run", "gap-\(g.id)"))
                    .foregroundStyle(tint.opacity(gapOpacity)).lineStyle(ChartInk.line)
            }
            recordedLine(line.filter(\.estimated), y: "Spent", id: "spent", color: ChartInk.estimated(scheme), style: ChartInk.line)
            recordedLine(line.filter { !$0.estimated }, y: "Spent", id: "spent", color: tint, style: ChartInk.line)
            // The amount at the day's start (when known) and at the line's end.
            if active == nil, !startsLate, let first = line.first, line.count > 1 {
                PointMark(x: .value("Time", first.t), y: .value("Spent", first.value))
                    .foregroundStyle(tint).symbolSize(16)
                    .annotation(position: .bottom, alignment: .leading, spacing: 3) {
                        Text(a.text(first.value, decimals: labelDecimals))
                            .font(.system(size: 9)).foregroundStyle(ChartInk.label).monospacedDigit()
                            .padding(.leading, 4)
                    }
            }
            if let last = line.last {
                PointMark(x: .value("Time", last.t), y: .value("Spent", last.value))
                    .foregroundStyle(tint).symbolSize(28)
                    .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if active == nil {
                            Text(a.label(last.value, decimals: labelDecimals)).font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.primary).monospacedDigit()
                        }
                    }
            }
            if let h = active, !others.isEmpty {
                let mine = value(at: h, in: line.map { (t: $0.t, value: $0.value) })
                let rows = [(name ?? "This account", mine)] + others.map { ($0.name, value(at: h, in: $0.points)) }
                RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: h < start.addingTimeInterval(end.timeIntervalSince(start) / 2) ? .trailing : .leading,
                                alignment: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: [tooltipTime.string(from: h)] + rows.compactMap { n, v in
                            v.map { "\(n): \(currency($0, code, decimals: spend.limit.exponent))" }
                        })
                    }
            } else if let h = active, let p = line.last(where: { $0.t == h }) {
                RuleMark(x: .value("Time", p.t)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", p.t), y: .value("Spent", p.value))
                    .foregroundStyle(tint).symbolSize(40)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        let amount = currency(p.value, code, decimals: spend.limit.exponent)
                        let src = points.last { $0.t == p.t }
                        Tooltip(lines: [tooltipTime.string(from: p.t)]
                                + (src?.estimated != true ? a.hover(p.value)
                                   : [src?.idle == true ? "about \(amount) · no activity" : amount + " (estimated)"]))
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: low...high)
        .chartXAxis { dayAxis(period: "hours", start: start, end: end) }
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: low, through: high, by: step))) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
                AxisValueLabel { if let d = v.as(Double.self) { Text(a.text(d, decimals: axisDecimals)) } }
                    .font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
        }
        .modifier(HoverLayer(times: times, future: nil, hovered: $hovered))
        .padding(.top, 6)
        .frame(height: 110)
        .accessibilityLabel("\(a.tellsLeft ? "Extra usage" : "Money used") over the day, \(title.lowercased())")
        }
    }

    /// A scale around the day's amounts on round steps, with room below the lowest (for the 00:00
    /// label under the line) and above the highest (for the end label): about a third of the day's
    /// range each way, then out to the next round step.
    static func scale(_ values: [Double]) -> (low: Double, high: Double, step: Double) {
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        let span = max(hi - lo, hi * 0.02, 1)
        let padLow = lo - span * 0.35, padHigh = hi + span * 0.3
        let step = niceCeil((padHigh - padLow) / 3)
        let low = max(0, (padLow / step).rounded(.down) * step)
        let high = (padHigh / step).rounded(.up) * step
        return (low, max(high, low + step), step)
    }
}

/// Money spent per local day as bars; the estimated part of a day is the grey segment at the bottom.
private struct DailySpendBars: View {
    let window: UsageWindow
    let days: [DaySpend]
    /// The days the period shows (`UsageHistory.periodDays`); `start`…`end` spans them.
    let dayStarts: [Date]
    let start: Date, end: Date, now: Date
    /// Other accounts' days (same currency): a bar each beside the signed-in account's, not on top.
    var others: [(name: String, days: [DaySpend], scale: Double)] = []
    var name: String? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let spend = window.spend!
        let code = spend.limit.currency
        let scale = pow(10, Double(spend.limit.exponent))
        let shown = days.filter { dayStarts.contains($0.day) }
        let otherMax = others.flatMap { o in o.days.filter { dayStarts.contains($0.day) }.map { Double($0.usedMinor) / o.scale } }.max() ?? 0
        let top = niceCeil(max(shown.map { Double($0.usedMinor) / scale }.max() ?? 0, otherMax) * 1.15)
        let slots = Double(others.count + 1)
        let tint = ChartInk.series1(scheme)
        let mids = Array(Set((shown.map(\.day) + others.flatMap { o in o.days.map(\.day) })
            .filter { dayStarts.contains($0) }.map { $0.addingTimeInterval(43200) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: mids)
        let today = shown.last { $0.day.isAtOrBefore(now) }

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name)) }
        Chart {
            ForEach(shown, id: \.day) { d in
                bars(d, scale: scale, tint: tint, estimated: ChartInk.estimated(scheme),
                     dim: active != nil && active != d.day.addingTimeInterval(43200), slot: 0, of: slots)
            }
            ForEach(Array(others.enumerated()), id: \.offset) { i, o in
                ForEach(o.days.filter { dayStarts.contains($0.day) }, id: \.day) { d in
                    bars(d, scale: o.scale, tint: ChartInk.series3(scheme), estimated: ChartInk.estimated(scheme),
                         dim: active != nil && active != d.day.addingTimeInterval(43200), slot: Double(i + 1), of: slots)
                }
            }
            // Selective label: today's amount at the top of its bar.
            if active == nil, others.isEmpty, let d = today, d.usedMinor > 0 {
                PointMark(x: .value("Day", d.day.addingTimeInterval(43200)), y: .value("Spent", Double(d.usedMinor) / scale))
                    .symbolSize(0)
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text(currency(Double(d.usedMinor) / scale, code)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.primary).monospacedDigit()
                    }
            }
            if let h = active, others.isEmpty, let d = shown.first(where: { $0.day.addingTimeInterval(43200) == h }) {
                PointMark(x: .value("Day", h), y: .value("Spent", Double(d.usedMinor) / scale))
                    .symbolSize(0)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: Self.tooltip(d, scale: scale, code: code, decimals: spend.limit.exponent, now: now))
                    }
            } else if let h = active, !others.isEmpty {
                // Each account's day, named (no account: nothing spent that day).
                let day = h.addingTimeInterval(-43200)
                let rows = [(name ?? "This account", shown.first { $0.day == day }.map { Double($0.usedMinor) / scale })]
                    + others.map { o in (o.name, o.days.first { $0.day == day }.map { Double($0.usedMinor) / o.scale }) }
                PointMark(x: .value("Day", h), y: .value("Spent", rows.compactMap(\.1).max() ?? 0))
                    .symbolSize(0)
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: [localDay.string(from: day)] + rows.compactMap { n, v in
                            v.map { "\(n): \(currency($0, code, decimals: spend.limit.exponent))" }
                        })
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            // Labels under the day they name, every day for a week, every 7 days for a month.
            let every = spend.period == "weekly" ? 1 : 7
            // For a month, leave out the last few days so the final label isn't clipped at the edge.
            AxisMarks(values: stride(from: 0, to: every == 1 ? dayStarts.count : dayStarts.count - 3, by: every)
                .map { dayStarts[$0].addingTimeInterval(43200) }) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text((every == 1 ? localWeekday : localAxisDay).string(from: d))
                    }
                }
                .font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
        }
        .chartYAxis { moneyAxis(top: top, code: code) }
        .modifier(HoverLayer(times: mids, hovered: $hovered))
        .padding(.top, 6)
        .frame(height: 110)
        .accessibilityLabel("Money spent per day this budget period" + (others.isEmpty ? "" : ", a bar per account"))
        }
    }

    @ChartContentBuilder
    private func bars(_ d: DaySpend, scale: Double, tint: Color, estimated: Color, dim: Bool,
                      slot: Double = 0, of slots: Double = 1) -> some ChartContent {
        // The day's 72% wide band, split between the accounts shown.
        let w = 0.72 / slots
        let x0 = d.day.addingTimeInterval(86400 * (0.14 + w * slot)), x1 = d.day.addingTimeInterval(86400 * (0.14 + w * (slot + 1)))
        let est = Double(d.estimatedMinor) / scale, total = Double(d.usedMinor) / scale
        if est > 0 {
            RectangleMark(xStart: .value("Day", x0), xEnd: .value("Day", x1),
                    yStart: .value("Spent", 0), yEnd: .value("Spent", est))
                .foregroundStyle(estimated.opacity(dim ? 0.45 : 1))
        }
        if total > est {
            RectangleMark(xStart: .value("Day", x0), xEnd: .value("Day", x1),
                    yStart: .value("Spent", est), yEnd: .value("Spent", total))
                .foregroundStyle(tint.opacity(dim ? 0.4 : 1))
        }
    }

    static func tooltip(_ d: DaySpend, scale: Double, code: String, decimals: Int, now: Date) -> [String] {
        var lines = [localDay.string(from: d.day), currency(Double(d.usedMinor) / scale, code, decimals: decimals)]
        if d.estimatedMinor > 0 {
            lines.append(d.estimatedMinor == d.usedMinor ? "estimated"
                         : "\(currency(Double(d.estimatedMinor) / scale, code, decimals: decimals)) of it estimated")
        }
        if let from = d.countsFrom { lines.append("from \(HumanTime.clock(from)) on") }
        if let since = d.includesSince { lines.append("includes spending since \(localDay.string(from: since))") }
        if now.timeIntervalSince(d.day) < 86400 { lines.append("so far today") }
        return lines
    }
}

/// A $ axis at 0, half and the top; cents when half the top isn't a whole amount (a $1 axis would
/// read $0, $0, $1).
@AxisContentBuilder
private func moneyAxis(top: Double, code: String) -> some AxisContent {
    let decimals = (top / 2).truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
    amountAxis(values: [0, top / 2, top]) { currency($0, code, decimals: decimals) }
}

@AxisContentBuilder
private func amountAxis(values: [Double], text: @escaping (Double) -> String) -> some AxisContent {
    AxisMarks(position: .leading, values: values) { v in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
        AxisValueLabel { if let d = v.as(Double.self) { Text(text(d)) } }
            .font(.system(size: 9)).foregroundStyle(ChartInk.label)
    }
}

/// How a $ chart's amounts read. A budget: money used. Extra usage, which has a known limit: its
/// labels say what's left too, and on its own chart the View menu can count it down from the limit
/// (Left) or put it in % of the limit. `y` is where an amount used is drawn.
struct Amounts {
    let limit: Double, code: String, exponent: Int
    var left = false, percent = false
    var tellsLeft = false

    init(_ spend: Spend, extra: Bool = false, view: ExtraUsageView? = nil) {
        limit = spend.limit.amount; code = spend.limit.currency; exponent = spend.limit.exponent
        tellsLeft = extra && limit > 0
        left = tellsLeft && view?.left == true
        percent = tellsLeft && view?.percent == true
    }

    func y(_ used: Double) -> Double {
        let v = left ? max(limit - used, 0) : used
        return percent ? v / limit * 100 : v
    }
    /// The limit's line: 100% in %, and where Left starts.
    var limitY: Double { percent ? 100 : limit }
    /// Money used at a drawn value.
    func used(_ y: Double) -> Double {
        let v = percent ? y * limit / 100 : y
        return left ? limit - v : v
    }
    /// A drawn value as text: "$60", "3%" ("2.5%" with decimals).
    func text(_ y: Double, decimals: Int = 0) -> String {
        percent ? (decimals > 0 ? String(format: "%.1f%%", y) : "\(Int(y.rounded()))%") : currency(y, code, decimals: decimals)
    }
    private func both(_ y: Double, decimals: Int) -> (used: String, left: String) {
        let u = used(y), l = max(limit - u, 0)
        return percent ? (text(u / limit * 100, decimals: decimals), text(l / limit * 100, decimals: decimals))
                       : (text(u, decimals: decimals), text(l, decimals: decimals))
    }
    /// The end label: "$60 · $1,940 left" (Left: "$1,940 left · $60 used"); a budget's "$60".
    func label(_ y: Double, decimals: Int = 0) -> String {
        guard tellsLeft else { return text(y, decimals: decimals) }
        let b = both(y, decimals: decimals)
        return left ? "\(b.left) left · \(b.used) used" : "\(b.used) · \(b.left) left"
    }
    /// The hover: "used $60.00 · $1,940.00 left" (in %: "used 3% · 97% left", then the money).
    func hover(_ y: Double) -> [String] {
        guard tellsLeft else { return [text(y, decimals: exponent)] }
        let b = both(y, decimals: percent ? 0 : exponent)
        return ["used \(b.used) · \(b.left) left"]
            + (percent ? ["\(currency(used(y), code, decimals: exponent)) of \(currency(limit, code))"] : [])
    }
    /// The axis: in % 0, 50 and 100 (or more past the limit), in money as before.
    func axisTop(_ peak: Double, moneyTop: Double) -> Double {
        percent ? (peak <= 100 ? 100 : niceCeil(peak)) : moneyTop
    }
}

// MARK: Pro / Max

struct LimitsHistoryChart: View, Equatable {
    /// Everything passed in (a new one belongs here too, or its changes won't show); the settings and
    /// the hover below redraw the chart by themselves.
    static func == (a: Self, b: Self) -> Bool {
        a.now == b.now && a.week == b.week && a.session == b.session && a.extra == b.extra && a.extraView == b.extraView
            && a.models == b.models && a.modelWeek == b.modelWeek && a.frozen == b.frozen && a.name == b.name
            && a.others == b.others && a.history == b.history && a.extraOff == b.extraOff && a.held == b.held
    }

    let history: UsageHistory
    /// The weekly limit (with last week's pace when known): sets the chart's span and the projection.
    var week: UsageWindow? = nil
    /// The 5 h session: its projection in the Day view.
    var session: UsageWindow? = nil
    /// Pro/Max extra usage (Together): a line in % of its monthly limit, so work going on while the
    /// session or the week is flat at 100% shows as money being spent.
    var extra: UsageWindow? = nil
    /// The same with its line switched off: only for its dimmed legend entry.
    var extraOff: UsageWindow? = nil
    /// Its line counts down what's left (Left), labelled in % or money, as the View menu says.
    var extraView = ExtraUsageView()
    let now: Date
    /// A model's own weekly limits ("seven_day_fable"): a line each, as far as there are colours (one today).
    var models: [String] = []
    /// Settings → Bars and graphs → Fable (`ModelWeekShow`): When used draws a model's line only where
    /// it was used in the period shown; Off never. Without a 7 d week too: its reset still sets the week (`clock`).
    @AppStorage(MenuBarImage.ModelWeekShow.key) private var modelShow = MenuBarImage.ModelWeekShow.used.rawValue
    /// Settings → Bars and graphs → Lines: the lines switched off, with their projections, hits and hover.
    /// The week still runs from the 7 d reset without its line.
    @AppStorage(MenuBarImage.GraphLine.key) private var hiddenLines = ""
    /// The weekly line the long view draws, chosen in its legend.
    @AppStorage(MenuBarImage.GraphLine.longKey) private var longLine = ""
    private func draws(_ line: MenuBarImage.GraphLine) -> Bool { !MenuBarImage.GraphLine.hidden(saved: hiddenLines).contains(line) }
    private func shownModels(start: Date = .distantPast, end: Date = .distantFuture) -> [String] {
        draws(.model) ? namedModels(start: start, end: end) : []
    }
    /// The models the legend names: also with their line switched off.
    private func namedModels(start: Date, end: Date) -> [String] {
        switch MenuBarImage.ModelWeekShow(saved: modelShow) {
        case .always: return models
        case .off: return []
        case .used: return models.filter { k in history.series(k, from: start, to: end).contains { $0.percent > 0 } }
        }
    }
    /// The first of them, whose reset sets the week without a 7 d one (an Enterprise seat with Fable).
    var modelWeek: UsageWindow? = nil
    /// When the weekly limit held this account back: shaded behind the 7 d line, and gone with it.
    var held: [HeldBack] = []
    /// An account that isn't signed in, as when last seen: no projection.
    var frozen = false
    /// Other accounts' lines: thinner and lighter, named in the legend and hover.
    var others: [LimitsOverlay] = []
    /// This chart's account, named in the long view's hover when there are others.
    var name: String? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @Environment(\.previewChartScale) private var previewScale
    @Environment(\.previewBudgetMode) private var previewMode
    @Environment(\.previewBack) private var previewBack
    @Environment(\.chartRangeInRow) private var rangeInRow
    @AppStorage(ChartRange.limitsKey) private var savedScale = "week"
    @ViewState private var hovered: Date?
    /// How many days back (Day), weeks back (Week), months back (Month), or pages of weeks back (Weeks).
    @ViewState private var stepBack = 0

    private struct Line {
        let key, name, short: String; let color: Color
        /// The legend's name when it's crowded ("Week" for "Week (7 d)"; the end labels say 7d).
        var brief: String? = nil
        /// More on hover over its legend entry ("Example Org budget, in % of $2,000").
        var detail: String? = nil
        /// Another account's line: its history, drawn thinner and lighter.
        var source: UsageHistory? = nil
        var dataKey: String? = nil
        /// Another account's budget, in % of its own: its size for the hover's amount.
        var budget: Spend? = nil
        var faint: Bool { source != nil }
    }

    /// Days with two or more 5 h limit hits: their count, above the day's tallest tick.
    static func busyDays(_ hits: [LimitHit]) -> [(at: Date, top: Double, count: Int)] {
        Dictionary(grouping: hits) { Calendar.current.startOfDay(for: $0.at) }.values
            .filter { $0.count > 1 }
            .compactMap { day in
                guard let tallest = day.max(by: { PeriodLine.tickHeight($0) < PeriodLine.tickHeight($1) }) else { return nil }
                return (at: tallest.at, top: 100 * PeriodLine.tickHeight(tallest), count: day.count)
            }
            .sorted { $0.at < $1.at }
    }

    /// The week the ranges follow: the 7 d one, else a model's own (Fable): "This week" reset to reset.
    private var clock: UsageWindow? { week ?? modelWeek }
    /// The weekly limits the long view can draw, one at a time and whether or not the other views hide
    /// their lines: the 7 d week and a model's own (by its setting; always when it's the only one).
    private var longLines: [MenuBarImage.GraphLine] {
        guard week != nil else { return modelWeek != nil ? [.model] : [] }
        return modelWeek != nil && !namedModels(start: .distantPast, end: .distantFuture).isEmpty ? [.week, .model] : [.week]
    }
    /// The one it draws.
    private var longWeek: UsageWindow? {
        MenuBarImage.GraphLine.long(saved: longLine, offered: longLines).flatMap { $0 == .week ? week : modelWeek }
    }
    private var weekReset: Date? { clock?.resetsAt.flatMap { $0.isAtOrAfter(now) ? $0 : nil } }
    /// Month always; the long view with a weekly limit, also while its line is hidden in the others.
    var rangeOptions: [(String, String)] { ChartRange.limits(weekReset: weekReset != nil) }
    var rangeKey: String { ChartRange.limitsKey }
    private var mode: String {
        ChartRange.chosen(savedScale, rangeOptions, key: rangeKey, previewScale: previewScale, previewMode: previewMode)
    }

    var body: some View {
        let back = previewBack ?? stepBack
        let mode = self.mode
        let (start, end) = range(mode, back: back)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                PeriodStepper(title: title(mode, back: back, start: start, end: end),
                              canGoBack: mode == "overview" ? framePeriods.count > (back + 1) * weeksPage
                                                            : oldest.map { $0 < start } ?? false,
                              back: $stepBack)
                Spacer()
                if !rangeInRow {
                    ModeSwitch(mode: Binding(get: { mode }, set: { savedScale = $0; stepBack = 0 }), options: rangeOptions)
                }
            }
            if mode == "overview" {
                overview(back: back)
            } else {
                lines(mode, back: back, start: start, end: end)
            }
        }
        // The switch above the charts changes the range too: start again from now.
        .onChange(of: savedScale) { stepBack = 0 }
    }

    // MARK: Ranges and titles

    /// Day: one calendar day. Week: last reset to next (or the last 7 days). Month: extra usage's
    /// month with it in the chart, else the calendar's, `back` months before the current one.
    private func range(_ mode: String, back: Int) -> (Date, Date) {
        if mode == "month" {
            // Without extra usage in the chart: the calendar month, in UTC as extra usage's own.
            guard let x = extra, let reset = x.resetsAt else {
                let next = Spend.assumedReset(after: now)
                func first(_ back: Int) -> Date { Spend.utc.date(byAdding: .month, value: -back, to: next) ?? next }
                return (first(back + 1), first(back))
            }
            let current = reset.addingTimeInterval(-(x.duration ?? 30 * 86400))
            return (back == 0 ? current : UsageHistory.periodStart(of: x, back: back) ?? current,
                    back == 0 ? reset : UsageHistory.periodStart(of: x, back: back - 1) ?? reset)
        }
        return mode == "day" ? Self.dayRange(now: now, back: back) : Self.weekRange(weekReset ?? now, back: back)
    }

    private func title(_ mode: String, back: Int, start: Date, end: Date) -> String {
        switch mode {
        case "overview": return back == 0 ? "Recent weeks" : "Earlier weeks"
        case "day": return Self.dayTitle(start, back: back)
        case "month": return back > 0 ? BudgetHistoryChart.periodName(start, end, period: extra?.spend?.period) : "This month"
        default: return back > 0 ? periodRange(start, end) : weekReset == nil ? "Last 7 days" : "This week"
        }
    }

    /// The first recorded point of any account in the chart.
    private var oldest: Date? {
        ([history] + others.map(\.history)).compactMap { h in
            (["seven_day", "five_hour", "extra_usage"] + models).compactMap { h.series($0, from: .distantPast).first?.t }.min()
        }.min()
    }

    /// The weeks the long view pages through, newest first: every account's (an account may be
    /// the only one in a week); each one's line and labels are its own.
    private var framePeriods: [PeriodSummary] {
        guard let w = longWeek else { return [] }
        return others.isEmpty ? history.periods(of: w)
            : UsageHistory(points: ([history] + others.map(\.history)).flatMap { $0.points.filter { $0.key == w.key } }).periods(of: w)
    }

    // MARK: Day, Week and Month: lines

    @ViewBuilder
    private func lines(_ mode: String, back: Int, start: Date, end: Date) -> some View {
        let day = mode == "day", month = mode == "month"
        let seriesEnd = back == 0 ? now : end
        // Projections: the view's own one (Day the session's, Week the week's, Month extra usage's;
        // Left has none, its line runs the other way), which the hover follows, and the others beside
        // it: the week's in Day and Month, the session's in Week.
        let live = !(back > 0 || frozen)
        let weekProjection: ChartProjection? = live && draws(.week) ? weekReset.flatMap { r in week.flatMap { Self.projection($0, reset: r, now: now) } } : nil
        let sessionProjection: ChartProjection? = live && draws(.session) ? session.flatMap { Self.sessionProjection($0, now: now, dayEnd: end) } : nil
        let extraProjection: ChartProjection? = live && month && !extraView.left
            ? extra.flatMap { x in x.resetsAt.flatMap { Self.projection(x, reset: $0, now: now, short: "Extra") } } : nil
        let projection = (day ? sessionProjection : month ? (extraProjection ?? weekProjection) : weekProjection)?.clipped(to: end)
        // Day: where each session reset (a dashed line), and the current session's start.
        let resets = day && draws(.session) ? Self.sessionStarts(history, session: session, from: start, to: seriesEnd) : []
        let weekColor = ChartInk.series1(scheme), sessionColor = ChartInk.series2(scheme)
        // The legend also names this account's lines that are switched off (dimmed, to click back on).
        let named = lineSeries(start: start, end: seriesEnd, hourly: month)
        let series = named.filter { isOn($0.0) }
        // Times the 5 h session hit its limit (only when the plan has a 5 h limit).
        let hits = series.contains { $0.0.key == "five_hour" } ? history.limitHits(from: start, to: seriesEnd) : []
        let times = Array(Set(series.flatMap { $0.1.map(\.t) })).sorted()
        let projectionColor = day ? sessionColor : month && extraProjection != nil ? ChartInk.ink(scheme) : weekColor
        let besides: [(ChartProjection, Color)] = day ? weekProjection.map { [($0.clipped(to: end), weekColor)] } ?? []
            : month ? (extraProjection != nil ? weekProjection.map { [($0.clipped(to: end), weekColor)] } ?? [] : [])
            : []   // Week: the session's projection is minutes long there; its end label says it instead
        // The session's end label with where it's heading at its reset: "5h 57% → 65%".
        let sessionAhead = sessionProjection.map { " → \(Int(max(($0.to / 5).rounded() * 5, $0.from.rounded())))%" } ?? ""   // to 5, as its "≈ 35%"
        // The hover over the future follows every projection drawn, to the furthest one's end.
        let future: (from: Date, to: Date)? = { () -> (from: Date, to: Date)? in
            let spans = ([projection].compactMap { $0 } + besides.map { $0.0 }).map { $0.span }
            guard let from = spans.map { $0.from }.min(), let to = spans.map { $0.to }.max() else { return nil }
            return (from, to)
        }()
        let active = activeHover(hovered, preview: previewHover, times: times, future: future)
        // Legend: a short line key beside each name (identity is never colour alone;
        // the line ends are labelled too).
        // One line where it fits: short names once it's crowded ("Week" for "Week (7 d)"), other
        // accounts' lines after these, then the ⓘ; else two lines. Extra usage with none in the range
        // is simply left out: its row above says $0, as 5h and 7d's numbers are only in their rows.
        // A click on one of this account's names hides or shows its line (`GraphLine.clicked`).
        let mine = named.map(\.0).filter { !$0.faint }, theirs = series.map(\.0).filter(\.faint)
        let info = theirs.contains(where: { $0.budget != nil })
            ? "A budget is all usage; extra usage only what went past the plan's limits. Each in % of its own limit, never added up." : nil
        let crowded = mine.count + theirs.count > 3
        ViewThatFits(in: .horizontal) {
            legendRow(mine + theirs, info: info, brief: crowded)
            legendRow(mine + theirs, info: info, brief: true)
            VStack(alignment: .leading, spacing: 3) {
                legendRow(mine, info: nil, brief: true)
                legendRow(theirs, info: info, brief: true)
            }
        }
        if series.allSatisfy({ $0.1.count < 2 }) {
            EmptyHistory()
        } else {
            // End labels near each other are spread apart, so "Extra 25%" doesn't sit on "5h 20%".
            let nudges = Self.labelNudges(series.filter { !$0.0.faint }.compactMap { l, pts in pts.last.map { (l.key, $0.value) } })
            let label = "\(what) usage, " + (day ? Self.dayTitle(start, back: back).lowercased()
                : back > 0 ? periodRange(start, end) : month ? "this month"
                : weekReset == nil ? "over the last 7 days" : "this week")
            // End labels ("7d 60%") only while the lines end mid-way, where they sit inside the plot:
            // near the right edge they'd need a margin or land on the lines. The rows above and the
            // hover give the same numbers.
            let endsNearEdge = Self.endsNearEdge(series.map(\.1), start: start, end: end)
            let held = week != nil && draws(.week) ? self.held : []
            Chart {
                heldShading(held, from: start, to: seriesEnd, now: now, top: 100, scheme: scheme)
                ForEach(resets, id: \.self) { r in
                    RuleMark(x: .value("Reset", r)).foregroundStyle(ChartInk.muted)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                ForEach(series, id: \.0.key) { l, pts in
                    lineMarks(l, pts, labelled: active == nil && !endsNearEdge, nudge: nudges[l.key] ?? 0, suffix: l.key == "five_hour" ? sessionAhead : "")
                }
                // 5 h limit hits: ticks along the bottom as tall as each blocked the session, as in the
                // long view (dots at 100% crowded the week's line there), with a count on busy days.
                ForEach(Array(hits.enumerated()), id: \.offset) { _, h in
                    RuleMark(x: .value("Time", h.at), yStart: .value("Used", 0), yEnd: .value("Used", 100 * PeriodLine.tickHeight(h)))
                        .foregroundStyle(Color(nsColor: MenuBarImage.color(.orange))).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                if !day {
                    ForEach(Self.busyDays(hits), id: \.at) { d in
                        PointMark(x: .value("Time", d.at), y: .value("Used", d.top)).opacity(0)
                            .annotation(position: .top, spacing: 1) {
                                Text("\(d.count)").font(.system(size: 8)).foregroundStyle(.secondary)
                            }
                    }
                }
                ForEach(Array(besides.enumerated()), id: \.offset) { i, p in
                    p.0.marks(color: p.1, domain: (start, end), id: "projection-\(i)")
                }
                if let projection {
                    projection.marks(color: projectionColor, domain: (start, end))
                }
                if let h = active, now < h, projection != nil || !besides.isEmpty {
                    // Along the dashed lines: each projection's number there, with its colour.
                    projectionHover(at: h, (projection.map { [($0, projectionColor)] } ?? []) + besides, domain: (start, end))
                } else if let h = active {
                    hoverMarks(at: h, series: series, hits: hits, held: held, domain: (start, end))
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...100)
            .chartXAxis { dayAxis(period: day ? "hours" : month ? extra?.spend?.period ?? "monthly" : "weekly", start: start, end: end) }
            .chartYAxis { percentAxis() }
            // The plot always runs to the right edge: room kept there for the end labels made the
            // chart look cut short (and was an empty margin whenever the labels were hidden).
            .chartPlotStyle { $0.padding(.trailing, 8) }
            .modifier(HoverLayer(times: times, future: future, hovered: $hovered))
            .padding(.top, projection == nil ? 6 : 14)   // room for the projection label above 100%
            .frame(height: projection == nil ? 110 : 118)
            .accessibilityLabel(label + (projection.map { ", projected \($0.endLabel)" } ?? "")
                                + (held.contains { start < $0.until(now) && $0.start < seriesEnd } ? ", shaded while held back" : ""))
        }
    }

    private func legendRow(_ lines: [Line], info: String?, brief: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(lines, id: \.key) { legendEntry($0, among: lines, brief: brief) }
            if let info { InfoMark(text: info) }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func legendEntry(_ l: Line, among: [Line], brief: Bool) -> some View {
        let name = brief ? l.brief ?? l.name : l.name
        if !l.faint, !frozen, let line = MenuBarImage.GraphLine.of(l.key) {
            let saved = MenuBarImage.GraphLine.clicked(hiddenLines, line, among: among.compactMap { .of($0.key) })
            LegendSwitch(name: name, color: l.color, detail: l.detail, on: draws(line), action: draws(line) ? "Hide line" : "Show line",
                         click: saved.map { s in { hiddenLines = s } })
        } else {
            HStack(spacing: 4) {
                Capsule().fill(l.color).frame(width: 10, height: l.faint ? 1.25 : 2)
                Text(name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            .helpIfAny(l.detail ?? "")
        }
    }

    /// Whether a line is drawn: by its switch, for another account's too; a budget always is.
    private func isOn(_ l: Line) -> Bool {
        guard l.budget == nil, let line = MenuBarImage.GraphLine.of(l.dataKey ?? l.key) else { return true }
        return draws(line)
    }

    /// A line: faint where unrecorded, its value at the end (not for other accounts' lines: they'd
    /// land on this account's; the legend names them and the hover gives their numbers).
    @ChartContentBuilder
    private func lineMarks(_ l: Line, _ pts: [ChartPoint], labelled: Bool, nudge: CGFloat, suffix: String = "") -> some ChartContent {
        ForEach(ChartGap.between(pts)) { g in
            LineMark(x: .value("Time", g.from.t), y: .value("Used", g.from.value),
                     series: .value("Run", "\(l.key)-gap-\(g.id)"))
                .foregroundStyle(l.color.opacity(gapOpacity)).lineStyle(ChartInk.line)
            LineMark(x: .value("Time", g.to.t), y: .value("Used", g.to.value),
                     series: .value("Run", "\(l.key)-gap-\(g.id)"))
                .foregroundStyle(l.color.opacity(gapOpacity)).lineStyle(ChartInk.line)
        }
        recordedLine(pts, y: "Used", id: l.key, color: l.color,
                     style: l.faint ? StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round) : ChartInk.line)
        if let last = pts.last, labelled, !l.faint {
            PointMark(x: .value("Time", last.t), y: .value("Used", last.value))
                .foregroundStyle(l.color).symbolSize(24)
                .annotation(position: .trailing, spacing: 3) {
                    Text(endText(l, last) + suffix)
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary)
                        .offset(y: nudge)
                }
        }
    }

    /// The hover over the future: a rule, each projection's point there, and one tooltip with every
    /// projection's number, each marked with its line's colour.
    @ChartContentBuilder
    private func projectionHover(at h: Date, _ ps: [(ChartProjection, Color)], domain: (start: Date, end: Date)) -> some ChartContent {
        let leftHalf = h < domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) / 2)
        let on = ps.filter { !(h < $0.0.now) && !($0.0.end < h) }
        RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                        overflowResolution: .init(x: .disabled, y: .fit(to: .chart))) {
                Tooltip(lines: [tooltipTime.string(from: h)] + on.map { $0.0.hoverText($0.0.value(at: h)) },
                        swatches: Dictionary(uniqueKeysWithValues: on.enumerated().map { ($0.offset + 1, $0.element.1) }))
            }
        ForEach(Array(on.enumerated()), id: \.offset) { _, p in
            PointMark(x: .value("Time", h), y: .value("Value", p.0.value(at: h))).foregroundStyle(p.1.opacity(0.7)).symbolSize(36)
        }
    }

    /// Whether a line's last point (where its end label goes) falls in the last 20% of the range.
    static func endsNearEdge(_ lines: [[ChartPoint]], start: Date, end: Date) -> Bool {
        let edge = end.addingTimeInterval(-end.timeIntervalSince(start) * 0.2)
        return lines.contains { $0.last.map { !($0.t < edge) } ?? false }
    }

    /// How far (in points, down is positive) to move each end label so labels at least `gap` % apart
    /// don't overlap: highest first, each one pushed below the one above it, and all moved up again
    /// if that runs them under 0%. About 0.86 pt per % in a 110 pt chart.
    static func labelNudges(_ ends: [(key: String, value: Double)], gap: Double = 12, pointsPerPercent: Double = 0.86) -> [String: CGFloat] {
        var placed: [(key: String, value: Double, at: Double)] = []
        for e in ends.sorted(by: { $0.value > $1.value }) {
            let at = placed.last.map { min(e.value, $0.at - gap) } ?? e.value
            placed.append((e.key, e.value, at))
        }
        let lift = max(0, -(placed.last?.at ?? 0))
        return Dictionary(placed.map { ($0.key, CGFloat(($0.value - $0.at - lift) * pointsPerPercent)) }, uniquingKeysWith: { a, _ in a })
    }

    /// Beside the rule, on the side with more room, so it never covers the hovered points (above them
    /// there's no room: the lines reach the top of the chart).
    @ChartContentBuilder
    private func hoverMarks(at h: Date, series: [(Line, [ChartPoint])], hits: [LimitHit], held: [HeldBack], domain: (start: Date, end: Date)) -> some ChartContent {
        let leftHalf = h < domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) / 2)
        // Extra usage on two rows: its value, then the money used and left. Each line's first row
        // gets its colour as a swatch.
        let rowsAndInk: [(String, Color?)] = series.flatMap { l, pts -> [(String, Color?)] in
            guard let p = nearest(pts, to: h) else { return [] }
            if let b = l.budget {
                let percent = "\(l.short) \(Int(p.value.rounded()))%"
                guard let then = recorded(l, at: p.t), let used = then.usedMinor else { return [(percent, l.color)] }
                // "of $2,000" only where that was its budget then.
                let of = then.left(of: b.limit.minor) == nil ? "" : " of \(currency(b.limit.amount, b.limit.currency))"
                return [("\(percent) (\(money(used, b.limit, decimals: b.limit.exponent))\(of))", l.color)]
            }
            return l.key == "extra_usage" ? [(endText(l, p), l.color)] + (extraAmount(l, at: p.t).map { [($0, nil)] } ?? [])
                                          : [("\(l.short) \(Int(p.value.rounded()))%", l.color)]
        }
        let rows = rowsAndInk.map(\.0)
        let swatches = Dictionary(uniqueKeysWithValues: rowsAndInk.enumerated().compactMap { i, r in r.1.map { (i + 1, $0) } })
        RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                        overflowResolution: .init(x: .disabled, y: .fit(to: .chart))) {
                Tooltip(lines: [tooltipTime.string(from: h)] + rows + (Self.hit(hits, at: h).map(hitLines) ?? []) + heldLines(held, at: h), swatches: swatches)
            }
        ForEach(series, id: \.0.key) { l, pts in
            if let p = nearest(pts, to: h) {
                // A ring in the window's colour around each point, so it stands out where lines cross.
                PointMark(x: .value("Time", p.t), y: .value("Used", p.value))
                    .symbol { Circle().fill(l.color).frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)) }
            }
        }
    }

    /// The mark a hover time falls under, and its note.
    private func heldLines(_ held: [HeldBack], at t: Date) -> [String] {
        guard let m = held.lazy.compactMap({ $0.part(at: t, now: now) }).last?.mark else { return [] }
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE HH:mm"
        // One line, as wide as the tooltip has room for; the whole note is in the marks' list.
        let note = m.note.map { $0.count > 36 ? String($0.prefix(35)) + "…" : $0 }
        return ["\(m.kind.name) since \(f.string(from: m.at))"] + (note.map { [$0] } ?? [])
    }

    /// What the chart shows, for its accessibility label.
    private var what: String {
        // In steps: as one expression it was slow to type-check, and the GitHub runner's compiler gives up on those.
        var parts: [String] = []
        if draws(.session) { parts.append("session") }
        if week != nil && draws(.week) { parts.append("weekly") }
        if !shownModels().isEmpty { parts.append("model") }
        if extra != nil { parts.append("extra") }
        var text: String = parts.popLast() ?? "other accounts'"
        if !parts.isEmpty { text = parts.joined(separator: ", ") + " and " + text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The lines over `start`…`end`: the week, the session, a model's own week, extra usage
    /// (Together), then other accounts'.
    /// `hourly`: at most one point per hour (Month), each hour's highest.
    /// With this account's switched-off lines (see `isOn`), which only the legend names.
    private func lineSeries(start: Date, end: Date, hourly: Bool = false) -> [(Line, [ChartPoint])] {
        let weekColor = ChartInk.series1(scheme), sessionColor = ChartInk.series2(scheme)
        let otherKeys: [(String, String, Color)] = [("seven_day", "7d", weekColor), ("five_hour", "5h", sessionColor)]
        let left = extraView.left
        let extra = self.extra ?? extraOff
        let models = namedModels(start: start, end: end)
        let limitText = extra?.spend.map { currency($0.limit.amount, $0.limit.currency) } ?? ""
        let extraLine = extra != nil
            // Shorter beside a model's line: four names don't fit in one legend row.
            // No amount in the name, as for 5h and 7d: its scale ($50 = 100%) is in the entry's hover.
            ? [Line(key: "extra_usage", name: !models.isEmpty ? (left ? "Extra left" : "Extra usage")
                                                : (left ? "Extra usage left" : "Extra usage") + " (month)",
                    short: left ? "Left" : "Extra", color: ChartInk.ink(scheme), brief: left ? "Extra left" : "Extra usage",
                    detail: "In % of its \(limitText) monthly limit" + (extraView.percent ? "" : ": \(limitText) = 100%"))] : []
        let lines = [
            Line(key: "seven_day", name: "Week (7 d)", short: "7d", color: weekColor, brief: "Week"),
            Line(key: "five_hour", name: "Session (5 h)", short: "5h", color: sessionColor, brief: "Session"),
        ] + zip(models, [ChartInk.series3(scheme)]).map { key, color in
            let model = Self.modelName(key)
            return Line(key: key, name: "\(model) (7 d)", short: model, color: color, brief: model)
        } + extraLine + others.flatMap { o -> [Line] in
            // A budget account: its budget, in the extra usage's neutral ink (both money), named as a budget.
            if let b = o.budget, let spend = b.spend {
                // "Earlier budget" with one; named by account with several. Its size on hover.
                let budgets = others.filter { $0.budget?.spend != nil }.count
                return [Line(key: "\(o.id)|budget", name: budgets > 1 ? "\(Self.short(o.name)) budget" : "Earlier budget",
                             short: "\(Self.short(o.name)) budget", color: ChartInk.ink(scheme).opacity(0.8),
                             detail: "\(o.name)'s budget, in % of \(currency(spend.limit.amount, spend.limit.currency))",
                             source: o.history, dataKey: b.key, budget: spend)]
            }
            return otherKeys.map { key, short, color in
                Line(key: "\(o.id)|\(key)", name: "\(Self.short(o.name)) \(short)", short: "\(Self.short(o.name)) \(short)",
                     color: color.opacity(0.8), source: o.history, dataKey: key)
            }
        }
        return lines.filter { isOn($0) || (!$0.faint && !frozen) }.map { l in
            // A past period ends before its reset: the next one's first point isn't part of it.
            let raw = (l.source ?? history).series(l.dataKey ?? l.key, from: start, to: end)
                .filter { $0.estimated != true && ($0.t < end || end == now) }
            // Extra usage in % of the limit it had then (`HistoryPoint.share`), counted down for Left.
            // Only where some was used: none in the range leaves the line out (the legend says so),
            // and it starts at the last 0% before the spending, not flat along the bottom for days.
            if l.key == "extra_usage" {
                let used = raw.map { (t: $0.t, value: $0.share) }
                guard let first = used.firstIndex(where: { $0.value > 0 }) else { return (l, []) }
                let shown = used[max(first - 1, 0)...].map { (t: $0.t, value: left ? max(100 - $0.value, 0) : $0.value) }
                return (l, hourly ? ChartPoint.hourly(Array(shown)) : ChartPoint.runs(shown.map { ($0.t, $0.value) }))
            }
            // A budget the same way.
            if l.budget != nil {
                let pts = raw.map { (t: $0.t, value: $0.share) }
                return (l, hourly ? ChartPoint.hourly(pts) : ChartPoint.runs(pts.map { ($0.t, $0.value) }))
            }
            let pts = raw.map { (t: $0.t, value: $0.percent) }
            return (l, hourly ? ChartPoint.hourly(pts) : ChartPoint.runs(pts.map { ($0.t, $0.value) }))
        }.filter { $0.1.count >= 1 }
    }

    // MARK: Weeks and Months: the long view

    @ViewBuilder
    private func overview(back: Int) -> some View {
        let periods = framePeriods
        longLegend
        if periods.isEmpty {
            EmptyHistory()
        } else {
            let page = Array(periods.dropFirst(back * weeksPage).prefix(weeksPage).reversed())
            let from = page.first?.start ?? now, to = min(page.last?.end ?? now, now)
            // The 7 d week, else a model's own (Fable) in its colour.
            if let w = longWeek {
                let mine = history.periods(of: w).filter { p in page.contains { $0.start == p.start } }.reversed()
                let lines = others.map { o in
                    (name: o.name, points: o.history.series(w.key, from: from, to: to).map { (t: $0.t, value: $0.percent) },
                     peaks: [(t: Date, value: Double)]())
                }.filter { !$0.points.isEmpty }
                PeriodLine(periods: others.isEmpty ? page : Array(mine), span: others.isEmpty ? nil : page,
                           points: history.series(w.key, from: from, to: to).map { (t: $0.t, value: $0.percent) },
                           top: 100, format: { "\(Int($0.rounded()))%" }, reached: { $0.peak },
                           accessibility: "\(w.key != "seven_day" ? "The model's weekly limit" : "The weekly limit") over the last \(page.count) weeks, with each reset marked",
                           hits: draws(.session) ? history.limitHits(from: from, to: to) : [],
                           held: w.key == "seven_day" ? held : [], history: history, now: now,
                           others: lines, name: name ?? "This account", color: w.key != "seven_day" ? ChartInk.series3(scheme) : nil)
            }
        }
    }

    /// The long view's legend, with more than one line to choose from: a click switches to that one.
    @ViewBuilder private var longLegend: some View {
        let offered = longLines, drawn = MenuBarImage.GraphLine.long(saved: longLine, offered: offered)
        if offered.count > 1 {
            HStack(spacing: 10) {
                ForEach(offered, id: \.self) { line in
                    LegendSwitch(name: line == .week ? "Week (7 d)" : "\(Self.modelName(modelWeek?.key ?? "")) (7 d)",
                                 color: line == .week ? ChartInk.series1(scheme) : ChartInk.series3(scheme), detail: nil,
                                 on: line == drawn, action: "Show this line instead",
                                 click: line == drawn ? nil : { longLine = line.rawValue; stepBack = 0 })
                }
            }
            .fixedSize()
        }
    }

    /// "seven_day_fable": "Fable".
    private static func modelName(_ key: String) -> String {
        key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// A line's end label: "5h 20%"; extra usage in % ("Extra 3%", "Left 97%") or money ("Extra $60").
    private func endText(_ l: Line, _ p: ChartPoint) -> String {
        guard l.key == "extra_usage", !extraView.percent, let limit = extra?.spend?.limit, let then = recorded(l, at: p.t),
              let amount = extraView.left ? then.left(of: limit.minor) : then.usedMinor else {
            return "\(l.short) \(Int(p.value.rounded()))%"
        }
        return "\(l.short) \(money(amount, limit))"
    }

    /// Extra usage's money at a time, for the hover: "used $60 · $1,940 left", or only what was used
    /// when it had another limit then.
    private func extraAmount(_ l: Line, at t: Date) -> String? {
        guard let limit = extra?.spend?.limit, let then = recorded(l, at: t), let used = then.usedMinor else { return nil }
        return "used " + money(used, limit, decimals: limit.exponent)
            + (then.left(of: limit.minor).map { " · \(money($0, limit, decimals: limit.exponent)) left" } ?? "")
    }

    /// The recorded point a drawn one stands for: the amounts come from it, as the line is only in %.
    private func recorded(_ l: Line, at t: Date) -> HistoryPoint? {
        let key = l.dataKey ?? l.key
        return (l.source ?? history).points.last { $0.key == key && $0.estimated != true && $0.t.isAtOrBefore(t) }
    }

    /// A recorded amount in its limit's currency.
    private func money(_ minor: Int64, _ limit: Money, decimals: Int = 0) -> String {
        currency(Double(minor) / pow(10, Double(limit.exponent)), limit.currency, decimals: decimals)
    }

    /// An account's name, short enough for a line's end label: its first word, at most 8 letters.
    static func short(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return first.count > 8 ? String(first.prefix(7)) + "…" : first
    }

    /// Where the weekly line is headed: 100% at the moment it runs out, or the share at the reset.
    /// The same forecast as the text's, so they agree; nothing without a projection.
    static func projection(_ w: UsageWindow, reset: Date, now: Date, short: String = "7d") -> ChartProjection? {
        let forecast = w.forecast(now: now)
        guard let lands = forecast.lands, let shown = forecast.landsShown else { return nil }
        let hover: (Double) -> String = { "\(short) ≈ \(Int($0.rounded()))% projected" }
        if let hit = forecast.runsOutAt {
            // A week names the day and time; a budget's month the date.
            let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = short == "7d" ? "EEE HH:mm" : "d MMM"
            return ChartProjection(now: now, from: w.percent, end: hit, to: 100,
                                   endLabel: "100% \(f.string(from: hit))", hoverText: hover)
        }
        return ChartProjection(now: now, from: w.percent, end: reset, to: min(lands, 100),
                               endLabel: String(format: "≈ %.0f%%", shown), hoverText: hover)
    }

    /// A week from the last reset to the next, `back` weeks before the current one.
    static func weekRange(_ currentEnd: Date, back: Int) -> (Date, Date) {
        let start = currentEnd.addingTimeInterval(-7 * 86400 * Double(back + 1))
        return (start, back == 0 ? currentEnd : start.addingTimeInterval(7 * 86400))
    }

    /// A calendar day (local), `back` days before today.
    static func dayRange(now: Date, back: Int) -> (Date, Date) {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now)) ?? now
        return (start, cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400))
    }

    /// "Today", "Yesterday", "Mon 23 Nov".
    static func dayTitle(_ start: Date, back: Int) -> String {
        if back == 0 { return "Today" }
        if back == 1 { return "Yesterday" }
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE d MMM"; return f.string(from: start)
    }

    /// Where sessions reset within a day: the recorded drops, plus the current session's start (its
    /// reset minus 5 h) when it falls in, unless a drop already marks it (within 20 minutes).
    static func sessionStarts(_ history: UsageHistory, session: UsageWindow?, from: Date, to: Date) -> [Date] {
        var out = history.resets(from: from, to: to)
        if let reset = session?.resetsAt, let d = session?.duration {
            let begin = reset.addingTimeInterval(-d)
            if begin.isAtOrAfter(from), begin < to, !out.contains(where: { abs($0.timeIntervalSince(begin)) < 1200 }) {
                out.append(begin)
            }
        }
        return out.sorted()
    }

    /// Where the session is headed, as the outlook says: 100% when it runs out, or the share at its
    /// reset. Only within the day shown (a session ending after midnight shows from tomorrow on).
    static func sessionProjection(_ w: UsageWindow, now: Date, dayEnd: Date) -> ChartProjection? {
        let forecast = w.forecast(now: now)
        guard let reset = w.resetsAt, let lands = forecast.lands, let shown = forecast.landsShown else { return nil }
        let hover: (Double) -> String = { "5h ≈ \(Int($0.rounded()))% projected" }
        if let hit = forecast.runsOutAt {
            guard hit < dayEnd else { return nil }
            return ChartProjection(now: now, from: w.percent, end: hit, to: 100,
                                   endLabel: "100% \(HumanTime.clock(hit))", hoverText: hover)
        }
        guard reset < dayEnd else { return nil }
        return ChartProjection(now: now, from: w.percent, end: reset, to: min(lands, 100),
                               endLabel: String(format: "≈ %.0f%%", shown), hoverText: hover)
    }

    /// The hit a hover time falls in: from reaching 100% until the reset (or the last 100% seen).
    static func hit(_ hits: [LimitHit], at t: Date) -> LimitHit? {
        hits.last { $0.at.addingTimeInterval(-600) < t && t.isAtOrBefore(($0.resetAt ?? $0.lastFull).addingTimeInterval(600)) }
    }

    private func nearest(_ pts: [ChartPoint], to t: Date) -> ChartPoint? {
        // The newest of equally near points: a value recorded twice at one time (a reset) shows its later one.
        let p = pts.reversed().min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }
        guard let p, abs(p.t.timeIntervalSince(t)) < 3600 else { return nil }
        return p
    }
}

private func percentAxis(top: Double = 100) -> some AxisContent {
    AxisMarks(position: .leading, values: [0, top / 2, top]) { v in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
        AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%") } }
            .font(.system(size: 9)).foregroundStyle(ChartInk.label)
    }
}

// MARK: Axes

/// Day ticks: every day for a week, every 7 days for a month, every 6 hours for a day.
@AxisContentBuilder
private func dayAxis(period: String?, start: Date, end: Date) -> some AxisContent {
    switch period {
    case "daily":
        AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
            AxisValueLabel(format: .dateTime.hour()).font(.system(size: 9)).foregroundStyle(ChartInk.label)
        }
    case "hours":
        // A day: every 3 hours.
        AxisMarks(values: .stride(by: .hour, count: 3)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
            AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.system(size: 9)).foregroundStyle(ChartInk.label)
        }
    case "weekly":
        AxisMarks(values: .stride(by: .day, count: 1)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
            AxisValueLabel(format: .dateTime.weekday(.abbreviated)).font(.system(size: 9)).foregroundStyle(ChartInk.label)
        }
    default:
        // Every 7 days from the period start, leaving out both ends so no label is clipped.
        AxisMarks(values: stride(from: start.addingTimeInterval(7 * 86400), to: end.addingTimeInterval(-3 * 86400),
                                 by: 7 * 86400).map { $0 }) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
            AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.system(size: 9)).foregroundStyle(ChartInk.label)
        }
    }
}
