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
    @AppStorage(SeatCharts.key) private var savedSeat = SeatCharts.separate.rawValue
    @Environment(\.previewSeatCharts) private var previewSeat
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
            let seat = SeatCharts(rawValue: previewSeat ?? savedSeat) ?? .separate
            // The Charts choice while a seat (a budget and a session) is on show: Together · Separate ·
            // Budget · Session; for Pro/Max extra usage (only ever the account's own), Together · Separate.
            let seatOnShow = picked.map { SeatCharts.isSeat($0.snapshot) }
                ?? (SeatCharts.isSeat(s) || (pick == "all" && others.contains { SeatCharts.isSeat($0.snapshot) }))
            let extraOnShow = SeatCharts.hasExtra(picked?.snapshot ?? s)
            let chartsOptions = seatOnShow ? SeatCharts.options : extraOnShow ? SeatCharts.extraOptions : []
            let plan = ChartPlan(model: model, snapshot: s, now: asOf, others: others,
                                 seat: seatOnShow ? seat : .separate, extraTogether: extraOnShow && seat == .together)
            let blocks = picked.map { a in
                [ChartBlock(id: a.id, heading: (Self.name(a), "last seen " + Self.seen.string(from: a.lastSeen)), charts: plan.charts(of: a))]
            } ?? (pick == "all" && !others.isEmpty ? plan.shared() : [ChartBlock(id: "me", charts: plan.own())])
            let menu = !others.isEmpty || !chartsOptions.isEmpty
            // One switch for all charts when they offer the same ranges (not Pro/Max beside a budget).
            let row = menu ? Self.sharedRange(blocks.flatMap(\.charts)) : nil
            VStack(alignment: .leading, spacing: 12) {
                if menu {
                    HStack(spacing: 8) {
                        ViewMenu(label: ((others.isEmpty ? [] : [pick == "all" ? "All" : Self.short(picked.map(Self.name) ?? myName)])
                                         + (seatOnShow ? [seat.rawValue.capitalized]
                                            : extraOnShow ? [seat == .together ? "Together" : "Separate"] : [])).joined(separator: " · "),
                                 accounts: others.isEmpty ? [] : [("all", "All"), (me, "\(myName) (signed in)")]
                                     + others.map { ($0.id, "\(Self.name($0)) (last seen \(Self.seenDay.string(from: $0.lastSeen)))") },
                                 pick: Binding(get: { pick }, set: { shown = $0 }),
                                 charts: chartsOptions,
                                 seat: Binding(get: { seatOnShow || seat == .together ? seat.rawValue : SeatCharts.separate.rawValue },
                                               set: { savedSeat = $0 }),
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

/// `View: All · Together ▾`: which accounts the charts show, how a seat's budget and session show,
/// and carrying an account over. The range switch sits on the other side of the row.
private struct ViewMenu: View {
    let label: String
    /// All and each account, when there's more than one.
    let accounts: [(String, String)]
    @Binding var pick: String
    /// Together · Separate · Budget · Session while a seat is on show; Together · Separate for Pro/Max
    /// extra usage.
    let charts: [(String, String)]
    @Binding var seat: String
    /// Accounts that can be carried over to the signed-in one.
    let carry: [(String, String)]
    let into: String
    let carryOver: (String) -> Void
    @Environment(\.previewStaticMenu) private var staticMenu

    var body: some View {
        if staticMenu {
            HStack(spacing: 3) {
                (Text("View: ").foregroundStyle(.secondary) + Text(label)).font(.system(size: 10))
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .padding(.horizontal, 6)
        } else {
            menu
        }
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
            if !charts.isEmpty {
                Section("Charts") {
                    ForEach(charts, id: \.0) { o in
                        Toggle(o.1, isOn: Binding(get: { seat == o.0 }, set: { if $0 { seat = o.0 } }))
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
            (Text("View: ").foregroundStyle(.secondary) + Text(label)).font(.system(size: 10))
                .lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .help("Which accounts the charts show" + (charts.isEmpty ? "" : charts.count == 2
            ? ", and whether extra usage shows in the limits chart" : ", and how the budget and the session show"))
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
    var body: some View {
        switch kind {
        case .budget(let c): c
        case .limits(let c): c
        }
    }
}

/// Which charts show. All accounts at once: those with a $ budget share one $ chart, Pro/Max
/// accounts one % chart, a line each (never added up); a seat's choice of Together, Separate, Budget
/// or Session applies to every budget account. The signed-in account leads each chart; a chart
/// without it is led by the most recent other account, as when last seen.
@MainActor
private struct ChartPlan {
    let model: UsageModel
    let snapshot: UsageSnapshot
    let now: Date
    let others: [UsageModel.OtherAccount]
    /// `.separate` when no seat is on show.
    let seat: SeatCharts
    /// Pro/Max extra usage in the limits chart (Together) rather than a $ chart of its own.
    var extraTogether = false
    private var myName: String { model.accountName ?? "This account" }

    static func hasLimits(_ s: UsageSnapshot) -> Bool { s.window("five_hour") != nil || s.window("seven_day") != nil }
    static func currency(_ s: UsageSnapshot) -> String? { s.hasOwnBudget ? s.window("extra_usage")?.spend?.limit.currency : nil }
    /// Pro/Max (or a session alone): Day · Week · Weeks.
    static func weekly(_ s: UsageSnapshot) -> Bool { !s.hasOwnBudget && hasLimits(s) }

    /// The budget accounts that go in the $ chart: the leader's currency only (amounts in two
    /// currencies can't share a scale).
    static func budgetMembers(_ s: UsageSnapshot, _ others: [UsageModel.OtherAccount]) -> [UsageModel.OtherAccount] {
        let code = currency(s) ?? others.compactMap { currency($0.snapshot) }.first
        return others.filter { currency($0.snapshot) == code && code != nil }
    }

    /// The signed-in account's own charts.
    func own() -> [ChartItem] {
        Self.charts(snapshot, history: model.accountHistory, logWeights: model.accountLogWeights, now: now, frozen: false,
                    seat: seat, extraTogether: extraTogether, id: "me")
    }

    /// Another account's, as when last seen: no projection, no log estimates.
    func charts(of a: UsageModel.OtherAccount) -> [ChartItem] {
        Self.charts(a.snapshot, history: a.history, logWeights: [], now: a.lastSeen, frozen: true,
                    seat: seat, extraTogether: extraTogether, id: a.id)
    }

    static func charts(_ s: UsageSnapshot, history: UsageHistory, logWeights: [UsageWeight], now: Date, frozen: Bool,
                       seat: SeatCharts, extraTogether: Bool, id: String) -> [ChartItem] {
        if s.isBudgetOnly, let w = s.window("extra_usage"), w.spend != nil {
            return [ChartItem(id: id + "-money", kind: .budget(BudgetHistoryChart(window: w, history: history, logWeights: logWeights, now: now, frozen: frozen)))]
        }
        guard hasLimits(s) else { return [] }
        let isSeat = SeatCharts.isSeat(s)
        var out: [ChartItem] = []
        // A seat's own budget (with a 5 h session) comes first. No log estimates yet: the gaps are
        // only filled for a budget-only account.
        if s.hasOwnBudget, !isSeat || seat.showsBudgetChart, let w = s.window("extra_usage") {
            out.append(ChartItem(id: id + "-money", kind: .budget(BudgetHistoryChart(window: w, history: history, logWeights: [], now: now, frozen: frozen))))
        }
        // Pro/Max extra usage, Together: a line in the limits chart, in % of its monthly limit.
        let extraLine = extraTogether && !s.hasOwnBudget ? s.extraUsage : nil
        if !isSeat || seat.showsSessionChart {
            out.append(ChartItem(id: id + "-limits", kind: .limits(LimitsHistoryChart(
                history: history, week: s.window("seven_day"), session: s.window("five_hour"),
                budget: isSeat ? s.window("extra_usage") : nil, showsBudget: isSeat && seat.budgetLine, extra: extraLine, now: now,
                models: s.windows.map(\.key).filter { $0.hasPrefix("seven_day_") }.sorted(), frozen: frozen))))
        }
        // Pro/Max extra usage, Separate: its own $ chart. No log estimates: most Claude Code activity
        // is covered by the plan, and the logs can't tell which part was paid extra.
        if !s.hasOwnBudget, extraLine == nil, let w = s.extraUsage {
            out.append(ChartItem(id: id + "-extra", kind: .budget(BudgetHistoryChart(window: w, history: history, logWeights: [], now: now, extra: true, frozen: frozen))))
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
        // $: every budget account in the leader's currency (not in Together, which shows budgets in %,
        // or Session).
        let money = Self.budgetMembers(s, others)
        if seat.showsBudgetChart {
            if s.hasOwnBudget, let w = s.window("extra_usage") {
                mine.append(ChartItem(id: "me-money", kind: .budget(BudgetHistoryChart(
                    window: w, history: model.accountHistory, logWeights: s.isBudgetOnly ? model.accountLogWeights : [], now: now,
                    others: money.map(Self.overlay), name: myName))))
            } else if let first = money.first, let w = first.snapshot.window("extra_usage") {
                lead(first, "money", .budget(BudgetHistoryChart(window: w, history: first.history, logWeights: [], now: first.lastSeen, frozen: true,
                                                                others: money.dropFirst().map(Self.overlay), name: HistoryChart.name(first))))
            }
        }
        // %, a budget account's: Together has every budget account (its budget as % of itself, and
        // the session); Separate and Session the seats' sessions.
        if seat.showsSessionChart {
            let together = seat == .together
            let members = others.filter { together ? $0.snapshot.hasOwnBudget : SeatCharts.isSeat($0.snapshot) }
            let overlays = members.map { LimitsOverlay(id: $0.id, name: HistoryChart.name($0), history: $0.history, budget: $0.snapshot.window("extra_usage")) }
            if together ? s.hasOwnBudget : SeatCharts.isSeat(s), let w = s.window("extra_usage") {
                mine.append(ChartItem(id: "me-budget-limits", kind: .limits(LimitsHistoryChart(
                    history: model.accountHistory, session: s.window("five_hour"), budget: w, showsBudget: together, now: now,
                    others: overlays, name: myName))))
            } else if let first = members.first, let w = first.snapshot.window("extra_usage") {
                lead(first, "budget-limits", .limits(LimitsHistoryChart(
                    history: first.history, session: first.snapshot.window("five_hour"), budget: w, showsBudget: together,
                    now: first.lastSeen, frozen: true, others: Array(overlays.dropFirst()), name: HistoryChart.name(first))))
            }
        }
        // %, Pro/Max: session and week lines, with ranges of their own.
        let weekly = others.filter { Self.weekly($0.snapshot) }
        let weeklyOverlays = weekly.map { LimitsOverlay(id: $0.id, name: HistoryChart.name($0), history: $0.history) }
        let extraLine = extraTogether && !s.hasOwnBudget ? s.extraUsage : nil
        if Self.weekly(s) {
            mine.append(ChartItem(id: "me-limits", kind: .limits(LimitsHistoryChart(
                history: model.accountHistory, week: s.window("seven_day"), session: s.window("five_hour"), extra: extraLine, now: now,
                models: s.windows.map(\.key).filter { $0.hasPrefix("seven_day_") }.sorted(), others: weeklyOverlays, name: myName))))
        } else if let first = weekly.first {
            lead(first, "limits", .limits(LimitsHistoryChart(
                history: first.history, week: first.snapshot.window("seven_day"), session: first.snapshot.window("five_hour"),
                now: first.lastSeen, frozen: true, others: Array(weeklyOverlays.dropFirst()), name: HistoryChart.name(first))))
        }
        // Pro/Max extra usage stays the signed-in account's own: money on top of a plan isn't a budget.
        if !s.hasOwnBudget, extraLine == nil, let w = s.extraUsage {
            mine.append(ChartItem(id: "me-extra", kind: .budget(BudgetHistoryChart(window: w, history: model.accountHistory, logWeights: [], now: now, extra: true))))
        }
        // A budget in another currency, while the $ chart shows: its own charts.
        let alone = others.filter { a in
            seat.showsBudgetChart && a.snapshot.hasOwnBudget && !money.contains { $0.id == a.id }
                && !(SeatCharts.isSeat(a.snapshot) && seat.showsSessionChart)
        }.map { a in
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

/// How an account with both a $ budget and a 5 h session (some Enterprise seats) shows them, each
/// chart in one unit: one % chart with both lines, a $ chart and a % chart, or just one of them.
enum SeatCharts: String, CaseIterable {
    case together, separate, budget, session
    static let key = "seatCharts"
    var showsBudgetChart: Bool { self == .separate || self == .budget }
    var showsSessionChart: Bool { self != .budget }
    /// The budget as a % line in the session chart (only Together: Separate has its own $ chart).
    var budgetLine: Bool { self == .together }
    static func isSeat(_ s: UsageSnapshot) -> Bool { s.hasOwnBudget && s.window("five_hour") != nil }
    static let options = allCases.map { ($0.rawValue, $0.rawValue.capitalized) }
    /// Pro/Max with extra usage: Together draws it in the limits chart (in % of its monthly limit),
    /// Separate in a $ chart of its own. The same saved choice as a seat's (Budget and Session count
    /// as Separate here).
    static func hasExtra(_ s: UsageSnapshot) -> Bool {
        !s.hasOwnBudget && s.extraUsage != nil && (s.window("five_hour") != nil || s.window("seven_day") != nil)
    }
    static let extraOptions = [(SeatCharts.together.rawValue, "Together"), (SeatCharts.separate.rawValue, "Separate")]
}

/// Another account's budget in a shared $ chart: its own line, not added to the signed-in one's.
struct BudgetOverlay: Identifiable {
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
struct LimitsOverlay: Identifiable {
    let id: String
    let name: String
    let history: UsageHistory
    /// Its $ budget, when it has one: drawn as % of it in a budget account's % chart (Together).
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
    /// The line colour in a % chart (others then the same colour, thinner and lighter).
    var color: Color? = nil
    var faint = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let mine = color ?? ChartInk.series1(scheme)
        HStack(spacing: 10) {
            if let main { entry(main, mine) }
            ForEach(others, id: \.self) { entry($0, faint ? mine.opacity(0.8) : ChartInk.series3(scheme), thin: faint) }
        }
    }
    private func entry(_ name: String, _ color: Color, thin: Bool = false) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: 10, height: thin ? 1.25 : 2)
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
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
        ForEach(ChartPoint.runs(o.points.map { ($0.t, $0.value) })) { p in
            LineMark(x: .value("Time", p.t), y: .value("Spent", p.value), series: .value("Run", "other-\(i)-\(p.run)"))
                .foregroundStyle(color).lineStyle(ChartInk.line)
        }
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
    /// Reference marks (budget line, hover rule): neutral, not a series.
    static let muted = Color.primary.opacity(0.42)
    static let grid = Color.primary.opacity(0.12)
    /// Axis text: the system secondary label colour (a plain `.secondary` picks up the series tint in Charts).
    static let label = Color(nsColor: .secondaryLabelColor)
    static let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
    static let dashed = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [3, 4])
}

/// A point on screen, with the index of its unbroken run (gaps over an hour start a new run,
/// so the line isn't drawn across times the Mac was asleep and nothing was recorded).
/// Where recorded and estimated parts meet, the new run repeats the last point so the line stays joined.
struct ChartPoint: Identifiable {
    let t: Date
    let value: Double
    let run: Int
    var estimated = false
    var id: String { "\(run)-\(t.timeIntervalSince1970)" }

    static func runs(_ raw: [(Date, Double)], gap: TimeInterval = 3600) -> [ChartPoint] {
        runs(raw.map { ($0.0, $0.1, false) }, gap: gap)
    }

    static func runs(_ raw: [(Date, Double, Bool)], gap: TimeInterval = 3600) -> [ChartPoint] {
        var run = 0
        var out: [ChartPoint] = []
        for (i, p) in raw.enumerated() {
            if i > 0 {
                let prev = raw[i - 1]
                // Unrecorded, but unchanged: nothing happened in between (the amounts only rise
                // within a period), so the line carries on as recorded.
                if p.0.timeIntervalSince(prev.0) > gap && p.1 != prev.1 { run += 1 }
                else if p.2 != prev.2 { run += 1; out.append(ChartPoint(t: prev.0, value: prev.1, run: run, estimated: p.2)) }
            }
            out.append(ChartPoint(t: p.0, value: p.1, run: run, estimated: p.2))
        }
        return out
    }
}

/// A stretch with nothing recorded between two points (the Mac was off or asleep, or the app
/// couldn't fetch) across which the value changed: drawn as a faint line so the curve doesn't just
/// stop. Both ends are real values; when in between it changed isn't known. (Unchanged across a
/// gap is known: nothing happened, and `ChartPoint.runs` keeps that part of the line solid.)
struct ChartGap: Identifiable {
    let id: Int
    let from: (t: Date, value: Double), to: (t: Date, value: Double)

    /// Gaps longer than `gap`, the same threshold that splits `ChartPoint.runs`.
    static func gaps(_ raw: [(Date, Double)], gap: TimeInterval = 3600) -> [ChartGap] {
        zip(raw, raw.dropFirst()).enumerated().compactMap { i, pair in
            let (a, b) = pair
            return b.0.timeIntervalSince(a.0) > gap && a.1 != b.1 ? ChartGap(id: i, from: (a.0, a.1), to: (b.0, b.1)) : nil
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

/// The ranges a chart offers (Day · Month · Per day · Months, or Day · Week · Weeks), and the saved
/// choice they share: charts with the same ranges follow one switch.
enum ChartRange {
    static let budgetKey = "budgetChartMode", limitsKey = "limitsChartScale"

    /// A budget's (and a budget account's % chart): Day · Month · Per day · Months; Week and Weeks
    /// for a weekly budget; a daily one has no Day or Per day (its period is the day).
    static func budget(_ w: UsageWindow) -> [(String, String)] {
        let period = w.spend?.period
        let unit = period == "weekly" ? "Week" : period == "daily" ? "Day" : "Month"
        let units = period == "weekly" ? "Weeks" : period == "daily" ? "Days" : "Months"
        let perDay = period != "daily"
        return (perDay ? [("day", "Day")] : []) + [("total", unit)] + (perDay ? [("daily", "Per day")] : [])
            + (w.resetsAt != nil ? [("overview", units)] : [])
    }

    /// Pro/Max: Day · Week · Weeks (Weeks only with a known weekly reset).
    static func limits(weekReset: Bool) -> [(String, String)] {
        [("day", "Day"), ("week", "Week")] + (weekReset ? [("overview", "Weeks")] : [])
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
/// Renders: how a seat's budget and session show (`charts=together|separate|budget|session`).
struct PreviewSeatChartsKey: EnvironmentKey { static let defaultValue: String? = nil }
/// Renders: which account the View menu has picked (0 is All, 1 the signed-in account, 2 the next…).
struct PreviewAccountKey: EnvironmentKey { static let defaultValue: Int? = nil }
extension EnvironmentValues {
    var previewStaticMenu: Bool {
        get { self[PreviewStaticMenuKey.self] }
        set { self[PreviewStaticMenuKey.self] = newValue }
    }
    var chartRangeInRow: Bool {
        get { self[ChartRangeInRowKey.self] }
        set { self[ChartRangeInRowKey.self] = newValue }
    }
    var previewSeatCharts: String? {
        get { self[PreviewSeatChartsKey.self] }
        set { self[PreviewSeatChartsKey.self] = newValue }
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

    /// The value on the dashed line at `t`.
    func value(at t: Date) -> Double {
        let length = end.timeIntervalSince(now)
        guard length > 0 else { return to }
        return from + (to - from) * min(max(t.timeIntervalSince(now) / length, 0), 1)
    }

    /// The dashed line and the label above its end (right-aligned near the chart's right edge,
    /// so it stays inside; at the top of the chart it sits in the extra top padding).
    @ChartContentBuilder
    func marks(color: Color, domain: (start: Date, end: Date)) -> some ChartContent {
        let nearRightEdge = domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) * 0.79) < end
        LineMark(x: .value("Time", now), y: .value("Value", from), series: .value("Run", "projection"))
            .foregroundStyle(color.opacity(0.7)).lineStyle(ChartInk.dashed)
        LineMark(x: .value("Time", end), y: .value("Value", to), series: .value("Run", "projection"))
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
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, s in
                Text(s).font(.system(size: i == 0 ? 10 : 11, weight: i == 0 ? .regular : .semibold))
                    .foregroundStyle(Color(nsColor: i == 0 ? .secondaryLabelColor : .labelColor))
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
    /// Other accounts over the same periods: an ochre line each, with what each of their periods
    /// reached labelled at its peak.
    var others: [(name: String, points: [(t: Date, value: Double)], peaks: [(t: Date, value: Double)])] = []
    var name: String? = nil
    /// The line's colour (the budget's blue, a session's magenta).
    var color: Color? = nil
    /// Other accounts in the line's own colour, thinner and lighter (a % chart, where colour means
    /// budget or session), rather than ochre (the $ chart).
    var faintOthers = false
    /// Label what each period reached (off for a seat's session, whose months all reach about 100%:
    /// only the 5 h hit counts are labelled then).
    var labelsReached = true
    /// One thin bar per point instead of a line (a value per day at noon: a seat's session, whose
    /// daily highs would zigzag down to 0% on every quiet day as a line).
    var dailyBars = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let tint = color ?? ChartInk.series1(scheme)
        let full = Color(nsColor: MenuBarImage.color(.orange))
        let hourly = Self.hourly(points)
        let line = ChartPoint.runs(hourly)
        let frame = span ?? periods
        let domainStart = frame.first?.start ?? Date(), domainEnd = frame.last?.end ?? Date()
        let resets = frame.dropFirst().map(\.start)
        // An unrecorded stretch across a reset isn't drawn: the value dropped at the reset, not along it.
        let gaps = dailyBars ? [] : ChartGap.gaps(hourly).filter { g in !resets.contains { g.from.t < $0 && $0 < g.to.t } }
        let otherLines = others.map { o in
            (name: o.name, line: ChartPoint.runs(Self.hourly(o.points)), peaks: o.peaks,
             gaps: dailyBars ? [] : ChartGap.gaps(Self.hourly(o.points)).filter { g in !resets.contains { g.from.t < $0 && $0 < g.to.t } })
        }
        let times = Array(Set(line.map(\.t) + otherLines.flatMap { $0.line.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times)
        let otherTint = faintOthers ? tint.opacity(0.8) : ChartInk.series3(scheme)
        let otherWidth: CGFloat = faintOthers ? 1 : 1.5
        // Reset dates on the axis; every second one when there are many.
        let every = resets.count > 6 ? 2 : 1
        let axisDates = resets.enumerated().filter { (resets.count - 1 - $0.offset) % every == 0 }.map(\.element)

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name), color: color, faint: faintOthers) }
        Chart {
            ForEach(Array(otherLines.enumerated()), id: \.offset) { i, o in
                ForEach(o.gaps) { g in
                    LineMark(x: .value("Time", g.from.t), y: .value("Used", g.from.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                        .foregroundStyle(otherTint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                    LineMark(x: .value("Time", g.to.t), y: .value("Used", g.to.value), series: .value("Run", "other-\(i)-gap-\(g.id)"))
                        .foregroundStyle(otherTint.opacity(gapOpacity)).lineStyle(ChartInk.line)
                }
                if dailyBars {
                    ForEach(o.line) { p in
                        RectangleMark(xStart: .value("Time", p.t.addingTimeInterval(-0.2 * 86400)), xEnd: .value("Time", p.t.addingTimeInterval(0.2 * 86400)),
                                      yStart: .value("Used", 0), yEnd: .value("Used", p.value))
                            .foregroundStyle(otherTint)
                    }
                } else {
                    ForEach(o.line) { p in
                        LineMark(x: .value("Time", p.t), y: .value("Used", p.value), series: .value("Run", "other-\(i)-\(p.run)"))
                            .foregroundStyle(otherTint).lineStyle(StrokeStyle(lineWidth: otherWidth, lineCap: .round, lineJoin: .round))
                    }
                }
                ForEach(Array(o.peaks.enumerated()), id: \.offset) { _, pk in
                    PointMark(x: .value("Time", pk.t), y: .value("Used", pk.value)).foregroundStyle(otherTint).symbolSize(14)
                        .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            if active == nil && labelsReached {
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
            if dailyBars {
                ForEach(line) { p in
                    RectangleMark(xStart: .value("Time", p.t.addingTimeInterval(-0.35 * 86400)), xEnd: .value("Time", p.t.addingTimeInterval(0.35 * 86400)),
                                  yStart: .value("Used", 0), yEnd: .value("Used", p.value))
                        .foregroundStyle(tint.opacity(active == nil || active == p.t ? 1 : 0.4))
                }
            } else {
                ForEach(line) { p in
                    LineMark(x: .value("Time", p.t), y: .value("Used", p.value), series: .value("Run", "line-\(p.run)"))
                        .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
            ForEach(Array(hits.enumerated()), id: \.offset) { _, h in
                RuleMark(x: .value("Time", h.at), yStart: .value("Used", 0), yEnd: .value("Used", top * Self.tickHeight(h)))
                    .foregroundStyle(full).lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            // What each period reached, at its last recorded point (the line's top before the reset),
            // and how often the 5 h session hit its limit in it.
            ForEach(periods, id: \.start) { p in
                let count = Self.hits(hits, in: p).count
                PointMark(x: .value("Time", p.lastRecorded), y: .value("Used", reached(p)))
                    .foregroundStyle(p.ranOutAt != nil ? full : tint).symbolSize(!labelsReached ? 0 : p.ranOutAt != nil ? 22 : 14)
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if active == nil {
                            VStack(spacing: 0) {
                                if count > 0 {
                                    Text("5h ×\(count)").font(.system(size: 8)).foregroundStyle(ChartInk.label)
                                }
                                if labelsReached {
                                    Text(format(reached(p))).font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .monospacedDigit()
                        }
                    }
            }
            if let h = active, !others.isEmpty {
                let leftHalf = h < domainStart.addingTimeInterval(domainEnd.timeIntervalSince(domainStart) / 2)
                let mine = value(at: h, in: line.map { (t: $0.t, value: $0.value) })
                let rows = [(name ?? "This account", mine)]
                    + otherLines.map { o in (o.name, value(at: h, in: o.line.map { (t: $0.t, value: $0.value) })) }
                RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: [tooltipTime.string(from: h)] + rows.compactMap { n, v in v.map { "\(n): \(format($0))" } }
                                + (Self.nearHit(hits, at: h).map(hitLines) ?? [])
                                + [Self.periodNote(frame, hits: hits, at: h, ranOut: labelsReached).first].compactMap { $0 })
                    }
            } else if let h = active, let p = line.last(where: { $0.t == h }) {
                let leftHalf = h < domainStart.addingTimeInterval(domainEnd.timeIntervalSince(domainStart) / 2)
                RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Tooltip(lines: (dailyBars ? [localDay.string(from: h), "highest \(format(p.value))"] : [tooltipTime.string(from: h), format(p.value)])
                                + (Self.nearHit(hits, at: h).map(hitLines) ?? [])
                                + Self.periodNote(periods, hits: hits, at: h, ranOut: labelsReached))
                    }
                PointMark(x: .value("Time", h), y: .value("Used", p.value)).foregroundStyle(tint).symbolSize(dailyBars ? 0 : 36)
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
        .accessibilityLabel(accessibility + (others.isEmpty ? "" : ", a line per account"))
        }
    }

    /// At most one point per hour, the highest of it.
    static func hourly(_ pts: [(t: Date, value: Double)]) -> [(Date, Double)] {
        var out: [(Date, Double)] = []
        var hour = Int.min
        for p in pts {
            let h = Int(floor(p.t.timeIntervalSince1970 / 3600))
            if h == hour, let last = out.last { if last.1 < p.value { out[out.count - 1] = (p.t, p.value) } }
            else { out.append((p.t, p.value)); hour = h }
        }
        return out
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
    /// `ranOut`: false where the periods are another limit's (a seat's session over its budget's months).
    static func periodNote(_ periods: [PeriodSummary], hits all: [LimitHit], at t: Date, ranOut: Bool = true) -> [String] {
        guard let p = periods.first(where: { $0.start.isAtOrBefore(t) && t < $0.end }) else { return [] }
        var lines = [periodRange(p.start, p.end)]
        if ranOut, let out = p.ranOutAt {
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

struct BudgetHistoryChart: View {
    let window: UsageWindow
    let history: UsageHistory
    let logWeights: [UsageWeight]
    let now: Date
    /// Pro/Max extra usage rather than an Enterprise/Team budget: titled so, and never estimated.
    var extra = false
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
            : mode == "daily" ? "\(what) per day" : "\(what) this \(unit)"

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
                    let reached: (PeriodSummary) -> Double = { Double($0.peakUsedMinor ?? 0) / scale }
                    let from = page.first?.start ?? start, to = min(page.last?.end ?? now, now)
                    let mine = own.filter { p in page.contains { $0.start == p.start } }.reversed()
                    let lines = others.map { o in
                        (name: o.name, points: o.values(o.history.series(o.window.key, from: from, to: to)),
                         peaks: o.history.periods(of: o.window).filter { from.isAtOrBefore($0.start) && $0.start < to }
                             .map { (t: $0.lastRecorded, value: o.values([HistoryPoint(t: $0.lastRecorded, key: o.window.key,
                                                                                      percent: $0.peak, usedMinor: $0.peakUsedMinor)]).first?.value ?? 0) })
                    }.filter { !$0.points.isEmpty }
                    let otherTop = lines.flatMap { $0.points.map(\.value) }.max() ?? 0
                    let top = niceCeil(max(page.map(reached).max() ?? 0, spend.limit.amount, otherTop) * 1.05)
                    PeriodLine(periods: others.isEmpty ? page : Array(mine), span: others.isEmpty ? nil : page,
                               points: history.series(window.key, from: from, to: to)
                                   .filter { $0.estimated != true && $0.usedMinor != nil }
                                   .map { (t: $0.t, value: Double($0.usedMinor ?? 0) / scale) },
                               top: top, limit: (spend.limit.amount, "\(extra ? "Limit" : "Budget") \(currency(spend.limit.amount, code))"),
                               format: { currency($0, code) }, reached: reached,
                               accessibility: "Money spent over the last \(page.count) \(units), with each reset marked",
                               others: lines, name: name)
                }
            } else if filled.count < 2 && overlays(mode: mode, start: start, end: end).allSatisfy({ $0.points.count < 2 }) {
                EmptyHistory()
            } else if day {
                BudgetDayLine(window: window, points: filled, start: start, end: end, now: back == 0 ? now : end,
                              resets: dayResets(start: start, end: end, currentStart: currentStart),
                              limitName: extra ? "Limit" : "Budget", title: title,
                              others: overlays(mode: mode, start: start, end: end), name: name)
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
                                   return (name: o.name, days: days, scale: pow(10, Double(o.window.spend?.limit.exponent ?? 2)))
                               }, name: name)
            } else {
                BudgetLine(window: window, points: filled, start: start, reset: end, now: back == 0 ? now : end,
                           limitName: extra ? "Limit" : "Budget", past: back > 0 || frozen,
                           others: overlays(mode: mode, start: start, end: end), name: name)
            }
            if mode != "overview", let note = Self.footnote(filled, start: start,
                                                            usesLogs: !extra && !frozen && (day ? end > currentStart : back == 0)) {
                Text(note).font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
            return OverlayLine(name: o.name, points: o.values(pts), limit: mode == "day" ? nil : o.limit)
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let spend = window.spend!
        let code = spend.limit.currency
        let scale = pow(10, Double(spend.limit.exponent))
        let line = ChartPoint.runs(points.map { ($0.t, Double($0.usedMinor ?? 0) / scale, $0.estimated == true) })
        // Before the first recorded point the period started at zero, so that stretch is a gap too.
        let startsLate = points.first.map { $0.t.timeIntervalSince(start) > UsageHistory.fillableGap } ?? false
        let gaps = ChartGap.gaps((startsLate ? [(start, 0)] : []) + points.map { ($0.t, Double($0.usedMinor ?? 0) / scale) })
        let projectable = !past && !window.isTooEarlyToProject(now: now)
            && (spend.used.minor > 0 || window.projectsFromPriorPace(now: now))
        let endPoint = past ? (t: line.last?.t ?? start, amount: line.last?.value ?? 0) : (t: now, amount: spend.used.amount)
        let projected = projectable ? window.projectedPercentAtReset(now: now).map { spend.limit.amount * $0 / 100 } : nil
        let projection = projected.map { to in
            // End label rounded like the outlook line ("on track for about $950").
            ChartProjection(now: now, from: spend.used.amount, end: reset, to: to,
                            endLabel: "≈ " + spend.approx(percent: to / spend.limit.amount * 100), hoverText: { "≈ \(currency($0, code)) projected" })
        }
        let otherPeak = others.flatMap { $0.points.map(\.value) }.max() ?? 0
        let peak = max(endPoint.amount, projected ?? 0, otherPeak)
        // Show the whole budget only when the curve gets near it; otherwise the line would hug the floor.
        let showLimit = spend.limit.amount <= niceCeil(peak * 1.15) * 1.5
        let top = showLimit ? niceCeil(max(spend.limit.amount, otherPeak) * 1.05) : niceCeil(peak * 1.15)
        let tint = ChartInk.series1(scheme)
        let times = Array(Set(line.map(\.t) + others.flatMap { $0.points.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times, future: projection?.span)

        VStack(alignment: .leading, spacing: 2) {
        if !others.isEmpty { AccountLegend(main: name, others: others.map(\.name)) }
        Chart {
            overlayMarks(others, color: ChartInk.series3(scheme), top: top, code: code, labels: active == nil)
            if showLimit {
                RuleMark(y: .value("Budget", spend.limit.amount))
                    .foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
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
            ForEach(line) { p in
                LineMark(x: .value("Time", p.t), y: .value("Spent", p.value), series: .value("Run", "spent-\(p.run)"))
                    .foregroundStyle(p.estimated ? ChartInk.estimated(scheme) : tint)
                    .lineStyle(ChartInk.line)
            }
            if let projection {
                projection.marks(color: tint, domain: (start, reset))
            }
            // Value at the line's end.
            PointMark(x: .value("Time", endPoint.t), y: .value("Spent", endPoint.amount))
                .foregroundStyle(tint).symbolSize(28)
                .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if active == nil {
                        Text(currency(endPoint.amount, code)).font(.system(size: 10, weight: .semibold))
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
                        Tooltip(lines: [tooltipTime.string(from: p.t),
                                        src?.estimated != true ? amount
                                            : src?.idle == true ? "about \(amount) · no activity" : amount + " (estimated)"])
                    }
            }
        }
        .chartXScale(domain: start...reset)
        .chartYScale(domain: 0...top)
        .chartXAxis { dayAxis(period: spend.period, start: start, end: reset) }
        .chartYAxis { moneyAxis(top: top, code: code) }
        .modifier(HoverLayer(times: times, future: projection?.span, hovered: $hovered))
        .padding(.top, 6)
        .frame(height: 110)
        .accessibilityLabel("Money spent over time this budget period" + (others.isEmpty ? "" : ", a line per account"))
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let spend = window.spend!
        let code = spend.limit.currency
        let scale = pow(10, Double(spend.limit.exponent))
        let values = points.map { Double($0.usedMinor ?? 0) / scale } + others.flatMap { $0.points.map(\.value) }
        let line = ChartPoint.runs(points.map { ($0.t, Double($0.usedMinor ?? 0) / scale, $0.estimated == true) })
        let startsLate = points.first.map { $0.t.timeIntervalSince(start) > UsageHistory.fillableGap } ?? false
        let gaps = ChartGap.gaps(points.map { ($0.t, Double($0.usedMinor ?? 0) / scale) })
        let (low, high, step) = Self.scale(values)
        let showLimit = spend.limit.amount <= high && spend.limit.amount >= low
        // Cents where whole amounts would read the same ($11.91 → $12.40, not $12 → $12).
        let axisDecimals = step < 1 ? spend.limit.exponent : 0
        let labelDecimals = high - low < 10 ? spend.limit.exponent : 0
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
                RuleMark(y: .value("Budget", spend.limit.amount))
                    .foregroundStyle(ChartInk.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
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
            ForEach(line) { p in
                LineMark(x: .value("Time", p.t), y: .value("Spent", p.value), series: .value("Run", "spent-\(p.run)"))
                    .foregroundStyle(p.estimated ? ChartInk.estimated(scheme) : tint)
                    .lineStyle(ChartInk.line)
            }
            // The amount at the day's start (when known) and at the line's end.
            if active == nil, !startsLate, let first = line.first, line.count > 1 {
                PointMark(x: .value("Time", first.t), y: .value("Spent", first.value))
                    .foregroundStyle(tint).symbolSize(16)
                    .annotation(position: .bottom, alignment: .leading, spacing: 3) {
                        Text(currency(first.value, code, decimals: labelDecimals))
                            .font(.system(size: 9)).foregroundStyle(ChartInk.label).monospacedDigit()
                            .padding(.leading, 4)
                    }
            }
            if let last = line.last {
                PointMark(x: .value("Time", last.t), y: .value("Spent", last.value))
                    .foregroundStyle(tint).symbolSize(28)
                    .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if active == nil {
                            Text(currency(last.value, code, decimals: labelDecimals)).font(.system(size: 10, weight: .semibold))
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
                        Tooltip(lines: [tooltipTime.string(from: p.t),
                                        src?.estimated != true ? amount
                                            : src?.idle == true ? "about \(amount) · no activity" : amount + " (estimated)"])
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: low...high)
        .chartXAxis { dayAxis(period: "hours", start: start, end: end) }
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: low, through: high, by: step))) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
                AxisValueLabel { if let d = v.as(Double.self) { Text(currency(d, code, decimals: axisDecimals)) } }
                    .font(.system(size: 9)).foregroundStyle(ChartInk.label)
            }
        }
        .modifier(HoverLayer(times: times, future: nil, hovered: $hovered))
        .padding(.top, 6)
        .frame(height: 110)
        .accessibilityLabel("Money used over the day, \(title.lowercased())")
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

@AxisContentBuilder
private func moneyAxis(top: Double, code: String) -> some AxisContent {
    AxisMarks(position: .leading, values: [0, top / 2, top]) { v in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(ChartInk.grid)
        AxisValueLabel { if let d = v.as(Double.self) { Text(currency(d, code)) } }
            .font(.system(size: 9)).foregroundStyle(ChartInk.label)
    }
}

// MARK: Pro / Max

struct LimitsHistoryChart: View {
    let history: UsageHistory
    /// The weekly limit (with last week's pace when known): sets the chart's span and the projection.
    var week: UsageWindow? = nil
    /// The 5 h session: its projection in the Day view.
    var session: UsageWindow? = nil
    /// A budget account's $ budget (a seat, or a budget-only account in a shared % chart). Without a
    /// week, its ranges replace Day · Week · Weeks: Day · Month · Per day · Months, Month being the
    /// budget's period.
    var budget: UsageWindow? = nil
    /// The budget as a % line (Together), the slow limit beside the fast one as the week is on
    /// Pro/Max. Separate and Session leave the budget to the $ chart.
    var showsBudget = false
    /// Pro/Max extra usage (Together): a line in % of its monthly limit, so work going on while the
    /// session or the week is flat at 100% shows as money being spent. Day and Week only.
    var extra: UsageWindow? = nil
    let now: Date
    /// A model's own weekly limits ("seven_day_fable"): a line each, as far as there are colours (one today).
    var models: [String] = []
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
    @AppStorage(ChartRange.budgetKey) private var savedBudgetMode = "total"
    @ViewState private var hovered: Date?
    /// How many days back (Day), periods back (Week, Month, Per day), or pages of periods back (Weeks, Months).
    @ViewState private var stepBack = 0

    private struct Line {
        let key, name, short: String; let color: Color
        /// Filled below (extra usage): told apart from Fable's line of the same ochre by the fill,
        /// as no fourth colour stays apart from the other three (see DECISIONS).
        var area = false
        /// Another account's line: its history, drawn thinner and lighter.
        var source: UsageHistory? = nil
        var dataKey: String? = nil
        var faint: Bool { source != nil }
    }

    /// The budget's ranges rather than the week's.
    var budgetRanges: Bool { budget != nil && week == nil }
    private var weekReset: Date? { week?.resetsAt.flatMap { $0.isAtOrAfter(now) ? $0 : nil } }
    var rangeOptions: [(String, String)] {
        if let b = budget, budgetRanges { return ChartRange.budget(b) }
        return ChartRange.limits(weekReset: weekReset != nil)
    }
    var rangeKey: String { budgetRanges ? ChartRange.budgetKey : ChartRange.limitsKey }
    private var mode: String {
        ChartRange.chosen(budgetRanges ? savedBudgetMode : savedScale, rangeOptions, key: rangeKey,
                          previewScale: previewScale, previewMode: previewMode)
    }
    private var budgetPeriod: String? { budget?.spend?.period }
    private var unit: String { budgetRanges ? (budgetPeriod == "weekly" ? "week" : budgetPeriod == "daily" ? "day" : "month") : "week" }
    private var units: String { budgetRanges ? (budgetPeriod == "weekly" ? "weeks" : budgetPeriod == "daily" ? "days" : "months") : "weeks" }
    private var pageSize: Int { budgetRanges ? BudgetHistoryChart.page(budgetPeriod) : weeksPage }

    var body: some View {
        let back = previewBack ?? stepBack
        let mode = self.mode
        let (start, end) = range(mode, back: back)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                PeriodStepper(title: title(mode, back: back, start: start, end: end),
                              canGoBack: mode == "overview" ? framePeriods.count > (back + 1) * pageSize
                                                            : oldest.map { $0 < start } ?? false,
                              back: $stepBack)
                Spacer()
                if !rangeInRow {
                    ModeSwitch(mode: Binding(get: { mode }, set: {
                        if budgetRanges { savedBudgetMode = $0 } else { savedScale = $0 }
                        stepBack = 0
                    }), options: rangeOptions)
                }
            }
            if mode == "overview" {
                overview(back: back)
            } else if mode == "daily" {
                daily(start: start, end: end, back: back)
            } else {
                lines(mode, back: back, start: start, end: end)
            }
        }
        // The switch above the charts changes the range too: start again from now.
        .onChange(of: savedScale) { stepBack = 0 }
        .onChange(of: savedBudgetMode) { stepBack = 0 }
    }

    // MARK: Ranges and titles

    /// Day: one calendar day. Week: last reset to next (or the last 7 days). Month and Per day: the
    /// budget's period, `back` periods before the current one.
    private func range(_ mode: String, back: Int) -> (Date, Date) {
        if mode == "day" { return Self.dayRange(now: now, back: back) }
        if let b = budget, budgetRanges {
            let reset = b.resetsAt ?? now
            let current = reset.addingTimeInterval(-(b.duration ?? 30 * 86400))
            return (back == 0 ? current : UsageHistory.periodStart(of: b, back: back) ?? current,
                    back == 0 ? reset : UsageHistory.periodStart(of: b, back: back - 1) ?? reset)
        }
        return Self.weekRange(weekReset ?? now, back: back)
    }

    private func title(_ mode: String, back: Int, start: Date, end: Date) -> String {
        switch mode {
        case "overview": return back == 0 ? "Recent \(units)" : "Earlier \(units)"
        case "day": return Self.dayTitle(start, back: back)
        case "total": return back > 0 ? BudgetHistoryChart.periodName(start, end, period: budgetPeriod) : "This \(unit)"
        case "daily": return back > 0 ? BudgetHistoryChart.periodName(start, end, period: budgetPeriod) : "Per day this \(unit)"
        default: return back > 0 ? periodRange(start, end) : weekReset == nil ? "Last 7 days" : "This week"
        }
    }

    /// The first recorded point of any account in the chart.
    private var oldest: Date? {
        ([history] + others.map(\.history)).compactMap { h in
            ["seven_day", "five_hour", "extra_usage"].compactMap { h.series($0, from: .distantPast).first?.t }.min()
        }.min()
    }

    /// The periods the long view pages through, newest first: every account's (an account may be
    /// the only one in a period); each one's line and labels are its own.
    private var framePeriods: [PeriodSummary] {
        if let b = budget, budgetRanges {
            let all = others.isEmpty ? history : UsageHistory(points: ([history] + others.map(\.history))
                .flatMap { $0.points.filter { $0.key == b.key && $0.estimated != true } })
            return all.periods(of: b)
        }
        guard let week else { return [] }
        return others.isEmpty ? history.periods(of: week)
            : UsageHistory(points: ([history] + others.map(\.history)).flatMap { $0.points.filter { $0.key == "seven_day" } }).periods(of: week)
    }

    // MARK: Day, Week and Month: lines

    @ViewBuilder
    private func lines(_ mode: String, back: Int, start: Date, end: Date) -> some View {
        let day = mode == "day", month = mode == "total"
        let seriesEnd = back == 0 ? now : end
        let projection = back > 0 || frozen ? nil
            : day ? session.flatMap { Self.sessionProjection($0, now: now, dayEnd: end) }
            : month ? (showsBudget ? budget.flatMap { b in b.resetsAt.flatMap { Self.projection(b, reset: $0, now: now, short: "Budget") } } : nil)
            : weekReset.flatMap { r in week.flatMap { Self.projection($0, reset: r, now: now) } }
        // Day: where each session reset (a dashed line), and the current session's start.
        let resets = day ? Self.sessionStarts(history, session: session, from: start, to: seriesEnd) : []
        let weekColor = ChartInk.series1(scheme), sessionColor = ChartInk.series2(scheme)
        let series = lineSeries(start: start, end: seriesEnd, hourly: month)
        // Times the 5 h session hit its limit (only when the plan has a 5 h limit).
        let hits = series.contains { $0.0.key == "five_hour" } ? history.limitHits(from: start, to: seriesEnd) : []
        let times = Array(Set(series.flatMap { $0.1.map(\.t) })).sorted()
        let active = activeHover(hovered, preview: previewHover, times: times, future: projection?.span)
        let projectionColor = day ? sessionColor : weekColor
        // Legend: a short line key beside each name (identity is never colour alone;
        // the line ends are labelled too).
        HStack(spacing: 10) {
            ForEach(series.map(\.0), id: \.key) { l in
                HStack(spacing: 4) {
                    if l.area {
                        Rectangle().fill(l.color.opacity(0.3)).frame(width: 10, height: 6)
                            .overlay(alignment: .top) { Rectangle().fill(l.color).frame(height: 2) }
                    } else {
                        Capsule().fill(l.color).frame(width: 10, height: l.faint ? 1.25 : 2)
                    }
                    Text(l.name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        if series.allSatisfy({ $0.1.count < 2 }) {
            EmptyHistory()
        } else {
            // End labels near each other are spread apart, so "Extra 25%" doesn't sit on "5h 20%".
            let nudges = Self.labelNudges(series.filter { !$0.0.faint }.compactMap { l, pts in pts.last.map { (l.key, $0.value) } })
            let label = "\(what) usage, " + (day ? Self.dayTitle(start, back: back).lowercased()
                : back > 0 ? periodRange(start, end) : month ? "this \(unit)"
                : weekReset == nil ? "over the last 7 days" : "this week")
            Chart {
                ForEach(resets, id: \.self) { r in
                    RuleMark(x: .value("Reset", r)).foregroundStyle(ChartInk.muted)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                ForEach(series, id: \.0.key) { l, pts in
                    lineMarks(l, pts, labelled: active == nil, nudge: nudges[l.key] ?? 0)
                }
                ForEach(Array(hits.enumerated()), id: \.offset) { _, h in
                    PointMark(x: .value("Time", h.at), y: .value("Used", 100))
                        .foregroundStyle(Color(nsColor: MenuBarImage.color(.orange))).symbolSize(month ? 20 : 30)
                }
                if let projection {
                    projection.marks(color: projectionColor, domain: (start, end))
                }
                if let h = active, now < h, let projection {
                    // Along the dashed line: the projected number (the week's or the budget's; in the Day view the session's).
                    projection.hoverMarks(at: h, color: projectionColor, domain: (start, end))
                } else if let h = active {
                    hoverMarks(at: h, series: series, hits: hits, domain: (start, end))
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...100)
            .chartXAxis { dayAxis(period: day ? "hours" : month ? budgetPeriod ?? "monthly" : "weekly", start: start, end: end) }
            .chartYAxis { percentAxis() }
            .chartPlotStyle { $0.padding(.trailing, models.isEmpty && extra == nil && !(showsBudget && budgetRanges) ? 34 : 56) }   // room for the end labels
            .modifier(HoverLayer(times: times, future: projection?.span, hovered: $hovered))
            .padding(.top, projection == nil ? 6 : 14)   // room for the projection label above 100%
            .frame(height: projection == nil ? 110 : 118)
            .accessibilityLabel(label + (projection.map { ", projected \($0.endLabel)" } ?? ""))
        }
    }

    /// A line: faint where unrecorded, its value at the end (not for other accounts' lines: they'd
    /// land on this account's; the legend names them and the hover gives their numbers).
    @ChartContentBuilder
    private func lineMarks(_ l: Line, _ pts: [ChartPoint], labelled: Bool, nudge: CGFloat) -> some ChartContent {
        if l.area {
            ForEach(pts) { p in
                AreaMark(x: .value("Time", p.t), yStart: .value("Used", 0), yEnd: .value("Used", p.value),
                         series: .value("Run", "\(l.key)-area-\(p.run)"))
                    .foregroundStyle(l.color.opacity(0.18))
            }
        }
        ForEach(ChartGap.gaps(pts.map { ($0.t, $0.value) })) { g in
            LineMark(x: .value("Time", g.from.t), y: .value("Used", g.from.value),
                     series: .value("Run", "\(l.key)-gap-\(g.id)"))
                .foregroundStyle(l.color.opacity(gapOpacity)).lineStyle(ChartInk.line)
            LineMark(x: .value("Time", g.to.t), y: .value("Used", g.to.value),
                     series: .value("Run", "\(l.key)-gap-\(g.id)"))
                .foregroundStyle(l.color.opacity(gapOpacity)).lineStyle(ChartInk.line)
        }
        ForEach(pts) { p in
            LineMark(x: .value("Time", p.t), y: .value("Used", p.value),
                     series: .value("Run", "\(l.key)-\(p.run)"))
                .foregroundStyle(l.color)
                .lineStyle(l.faint ? StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round) : ChartInk.line)
        }
        if let last = pts.last, labelled, !l.faint {
            PointMark(x: .value("Time", last.t), y: .value("Used", last.value))
                .foregroundStyle(l.color).symbolSize(24)
                .annotation(position: .trailing, spacing: 3) {
                    Text("\(l.short) \(Int(last.value.rounded()))%")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary)
                        .offset(y: nudge)
                }
        }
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
    private func hoverMarks(at h: Date, series: [(Line, [ChartPoint])], hits: [LimitHit], domain: (start: Date, end: Date)) -> some ChartContent {
        let leftHalf = h < domain.start.addingTimeInterval(domain.end.timeIntervalSince(domain.start) / 2)
        let rows: [String] = series.compactMap { l, pts in
            nearest(pts, to: h).map { p in
                "\(l.short) \(Int(p.value.rounded()))%" + (l.key == "extra_usage" ? budgetAmount(at: p.t) : "")
            }
        }
        RuleMark(x: .value("Time", h)).foregroundStyle(ChartInk.muted).lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(position: leftHalf ? .trailing : .leading, alignment: .top, spacing: 6,
                        overflowResolution: .init(x: .disabled, y: .fit(to: .chart))) {
                Tooltip(lines: [tooltipTime.string(from: h)] + rows + (Self.hit(hits, at: h).map(hitLines) ?? []))
            }
        ForEach(series, id: \.0.key) { l, pts in
            if let p = nearest(pts, to: h) {
                PointMark(x: .value("Time", p.t), y: .value("Used", p.value)).foregroundStyle(l.color).symbolSize(36)
            }
        }
    }

    /// What the chart shows, for its accessibility label.
    private var what: String {
        week != nil ? (extra != nil ? "Session, weekly and extra" : "Session and weekly")
            : session == nil ? "Budget" : showsBudget ? "Session and budget" : "Session"
    }

    /// The lines over `start`…`end`: the week (or the budget, Together), the session, a model's own
    /// week, then other accounts'. `hourly`: at most one point per hour (Month), each hour's highest.
    private func lineSeries(start: Date, end: Date, hourly: Bool) -> [(Line, [ChartPoint])] {
        let weekColor = ChartInk.series1(scheme), sessionColor = ChartInk.series2(scheme)
        // The budget takes the week's colour: it's the slow limit here, and there's no week line.
        let budgetLine = showsBudget && budgetRanges
            ? [Line(key: "extra_usage", name: "Budget (\(budgetPeriod == "weekly" ? "week" : budgetPeriod == "daily" ? "day" : "month"))",
                    short: "Budget", color: weekColor)] : []
        let otherKeys: [(String, String, Color)] = (showsBudget ? [("extra_usage", "budget", weekColor)] : [])
            + [("seven_day", "7d", weekColor), ("five_hour", "5h", sessionColor)]
        let extraLine = extra != nil && !budgetRanges
            ? [Line(key: "extra_usage", name: "Extra (month)", short: "Extra", color: ChartInk.series3(scheme), area: true)] : []
        let lines = [
            Line(key: "seven_day", name: "Week (7 d)", short: "7d", color: weekColor),
        ] + budgetLine + [
            Line(key: "five_hour", name: "Session (5 h)", short: "5h", color: sessionColor),
        ] + zip(models, [ChartInk.series3(scheme)]).map { key, color in
            let model = key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
            return Line(key: key, name: "\(model) (7 d)", short: model, color: color)
        } + extraLine + others.flatMap { o in
            otherKeys.map { key, short, color in
                Line(key: "\(o.id)|\(key)", name: "\(Self.short(o.name)) \(short)", short: "\(Self.short(o.name)) \(short)",
                     color: color.opacity(0.8), source: o.history, dataKey: key)
            }
        }
        return lines.map { l in
            // A past period ends before its reset: the next one's first point isn't part of it.
            let raw = (l.source ?? history).series(l.dataKey ?? l.key, from: start, to: end)
                .filter { $0.estimated != true && ($0.t < end || end == now) }
                .map { (t: $0.t, value: $0.percent) }
            return (l, ChartPoint.runs(hourly ? PeriodLine.hourly(raw) : raw.map { ($0.t, $0.value) }))
        }.filter { $0.1.count >= 1 }
    }

    // MARK: Per day

    /// A budget account's days side by side: how much of the budget was used by the day's end, and
    /// the session's highest point that day, both in %; other accounts' bars thinner and lighter.
    @ViewBuilder
    private func daily(start: Date, end: Date, back: Int) -> some View {
        let dayStarts = UsageHistory.periodDays(start: start, end: end)
        let from = dayStarts.first ?? start
        let to = dayStarts.last.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? end
        let mine = bars(history, budget: budget, days: dayStarts, end: end, to: to, name: nil)
        let theirs = others.flatMap { o in bars(o.history, budget: o.budget, days: dayStarts, end: end, to: to, name: o.name) }
        if (mine + theirs).allSatisfy({ $0.values.isEmpty }) {
            EmptyHistory()
        } else {
            DailyPercentBars(bars: mine + theirs.filter { !$0.values.isEmpty }, dayStarts: dayStarts, start: from, end: to,
                             hits: session != nil ? history.limitHits(from: from, to: to) : [],
                             everyDay: budgetPeriod == "weekly",
                             accessibility: "\(what) per day, \(title("daily", back: back, start: start, end: end).lowercased())")
        }
    }

    private func bars(_ h: UsageHistory, budget b: UsageWindow?, days: [Date], end: Date, to: Date, name: String?) -> [PercentBar] {
        let who = name.map { Self.short($0) + " " }
        var out: [PercentBar] = []
        if showsBudget, let b, let limit = b.spend?.limit {
            // What the day added, in money, for the hover.
            let scale = pow(10, Double(limit.exponent))
            let spent = UsageHistory.dailySpend(UsageHistory.budgetDay(
                h.series(b.key, from: .distantPast, to: to).filter { $0.usedMinor != nil && $0.estimated != true }, from: days.first ?? to, to: to))
            let added = Dictionary(spent.map { ($0.day, "+" + currency(Double($0.usedMinor) / scale, limit.currency, decimals: limit.exponent)) },
                                   uniquingKeysWith: { a, _ in a })
            out.append(PercentBar(name: (who ?? "") + (who == nil ? "Budget used" : "budget"), short: (who ?? "") + "Budget",
                                  color: ChartInk.series1(scheme), faint: name != nil,
                                  values: Dictionary(h.dailyLast(b.key, days: days, end: end).map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a }),
                                  detail: added))
        }
        let peaks = h.dailyPeaks("five_hour", days: days)
        if name == nil ? session != nil : !peaks.isEmpty {
            out.append(PercentBar(name: (who ?? "") + (who == nil ? "Session, highest" : "5h"), short: (who ?? "") + "5h",
                                  color: ChartInk.series2(scheme), faint: name != nil,
                                  values: Dictionary(peaks.map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a })))
        }
        return out
    }

    // MARK: Weeks and Months: the long view

    @ViewBuilder
    private func overview(back: Int) -> some View {
        let periods = framePeriods
        if periods.isEmpty {
            EmptyHistory()
        } else {
            let page = Array(periods.dropFirst(back * pageSize).prefix(pageSize).reversed())
            let from = page.first?.start ?? now, to = min(page.last?.end ?? now, now)
            if let b = budget, budgetRanges {
                if showsBudget {
                    budgetMonths(b, page: page, from: from, to: to)
                } else {
                    sessionMonths(page: page, from: from, to: to)
                }
            } else if let week {
                let mine = history.periods(of: week).filter { p in page.contains { $0.start == p.start } }.reversed()
                let lines = others.map { o in
                    (name: o.name, points: o.history.series("seven_day", from: from, to: to).map { (t: $0.t, value: $0.percent) },
                     peaks: [(t: Date, value: Double)]())
                }.filter { !$0.points.isEmpty }
                PeriodLine(periods: others.isEmpty ? page : Array(mine), span: others.isEmpty ? nil : page,
                           points: history.series("seven_day", from: from, to: to).map { (t: $0.t, value: $0.percent) },
                           top: 100, format: { "\(Int($0.rounded()))%" }, reached: { $0.peak },
                           accessibility: "The weekly limit over the last \(page.count) weeks, with each reset marked",
                           hits: history.limitHits(from: from, to: to),
                           others: lines, name: name ?? "This account")
            }
        }
    }

    /// Months, Together: the budget's share as one line, what each period reached labelled, and the
    /// 5 h limit hits as ticks (counted per period). Other accounts' budgets as faint lines.
    private func budgetMonths(_ b: UsageWindow, page: [PeriodSummary], from: Date, to: Date) -> some View {
        let mine = history.periods(of: b).filter { p in page.contains { $0.start == p.start } }.reversed()
        let lines = others.compactMap { o -> (name: String, points: [(t: Date, value: Double)], peaks: [(t: Date, value: Double)])? in
            guard let ob = o.budget else { return nil }
            let pts = o.history.series(ob.key, from: from, to: to).filter { $0.estimated != true }.map { (t: $0.t, value: $0.percent) }
            let peaks = o.history.periods(of: ob).filter { from.isAtOrBefore($0.start) && $0.start < to }.map { (t: $0.lastRecorded, value: $0.peak) }
            return pts.isEmpty ? nil : (name: o.name, points: pts, peaks: peaks)
        }
        let own = history.series(b.key, from: from, to: to).filter { $0.estimated != true }.map { (t: $0.t, value: $0.percent) }
        let highest = (own.map(\.value) + lines.flatMap { $0.points.map(\.value) }).max() ?? 0
        return PeriodLine(periods: others.isEmpty ? page : Array(mine), span: others.isEmpty ? nil : page,
                          points: own, top: highest > 100 ? niceCeil(highest * 1.05) : 100,
                          format: { "\(Int($0.rounded()))%" }, reached: { $0.peak },
                          accessibility: "The budget's share over the last \(page.count) \(units), with each reset marked",
                          hits: session != nil ? history.limitHits(from: from, to: to) : [],
                          others: lines, name: name ?? "This account", color: ChartInk.series1(scheme), faintOthers: true)
    }

    /// Months, Session: the session's highest point each day as one line, with the 5 h limit hits as
    /// ticks and counted per period (what a period "reached" would be about 100% every time).
    private func sessionMonths(page: [PeriodSummary], from: Date, to: Date) -> some View {
        let days = UsageHistory.periodDays(start: from, end: to)
        func peaks(_ h: UsageHistory) -> [(t: Date, value: Double)] {
            h.dailyPeaks("five_hour", days: days).map { (t: $0.day.addingTimeInterval(43200), value: $0.value) }
        }
        let own = peaks(history)
        let lines = others.compactMap { o -> (name: String, points: [(t: Date, value: Double)], peaks: [(t: Date, value: Double)])? in
            let pts = peaks(o.history)
            return pts.isEmpty ? nil : (name: o.name, points: pts, peaks: [])
        }
        return PeriodLine(periods: page, points: own, top: 100, format: { "\(Int($0.rounded()))%" },
                          reached: { p in own.filter { p.start.isAtOrBefore($0.t) && $0.t < p.end }.map(\.value).max() ?? 0 },
                          accessibility: "The session's highest point per day over the last \(page.count) \(units)",
                          hits: history.limitHits(from: from, to: to),
                          others: lines, name: name ?? "This account", color: ChartInk.series2(scheme), faintOthers: true,
                          labelsReached: false, dailyBars: true)
    }

    /// The budget's amount at a recorded time, for the hover: " ($480)".
    private func budgetAmount(at t: Date) -> String {
        guard let limit = (budget ?? extra)?.spend?.limit,
              let used = history.series("extra_usage", from: t, to: t).first?.usedMinor else { return "" }
        let amount = currency(Double(used) / pow(10, Double(limit.exponent)), limit.currency)
        return budget == nil ? " (\(amount) of \(currency(limit.amount, limit.currency)))" : " (\(amount))"
    }

    /// An account's name, short enough for a line's end label: its first word, at most 8 letters.
    static func short(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        return first.count > 8 ? String(first.prefix(7)) + "…" : first
    }

    /// Where the weekly line is headed: 100% at the moment it runs out, or the share at the reset.
    /// Same numbers as the outlook sentence, so chart and text agree; nothing while it's too early.
    static func projection(_ w: UsageWindow, reset: Date, now: Date, short: String = "7d") -> ChartProjection? {
        guard !w.isTooEarlyToProject(now: now), w.percent > 0 || w.projectsFromPriorPace(now: now),
              w.percent < 100 else { return nil }
        let hover: (Double) -> String = { "\(short) ≈ \(Int($0.rounded()))% projected" }
        if let hit = w.projectedLimitAt(now: now) {
            // A week names the day and time; a budget's month the date.
            let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = short == "7d" ? "EEE HH:mm" : "d MMM"
            return ChartProjection(now: now, from: w.percent, end: hit, to: 100,
                                   endLabel: "100% \(f.string(from: hit))", hoverText: hover)
        }
        guard let p = w.projectedPercentAtReset(now: now) else { return nil }
        return ChartProjection(now: now, from: w.percent, end: reset, to: min(p, 100),
                               endLabel: String(format: "≈ %.0f%%", (p / 5).rounded() * 5), hoverText: hover)   // as the outlook rounds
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
        guard let reset = w.resetsAt, !w.isTooEarlyToProject(now: now), w.percent > 0, w.percent < 100 else { return nil }
        let hover: (Double) -> String = { "5h ≈ \(Int($0.rounded()))% projected" }
        if let hit = w.projectedLimitAt(now: now) {
            guard hit < dayEnd else { return nil }
            return ChartProjection(now: now, from: w.percent, end: hit, to: 100,
                                   endLabel: "100% \(HumanTime.clock(hit))", hoverText: hover)
        }
        guard reset < dayEnd, let p = w.projectedPercentAtReset(now: now) else { return nil }
        return ChartProjection(now: now, from: w.percent, end: reset, to: min(p, 100),
                               endLabel: String(format: "≈ %.0f%%", (p / 5).rounded() * 5), hoverText: hover)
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

/// One account's bars in a budget account's Per day, in %.
struct PercentBar {
    let name: String
    /// For the hover: "Budget", "5h", "Example 5h".
    let short: String
    let color: Color
    /// Another account's: narrower and lighter.
    let faint: Bool
    let values: [Date: Double]
    /// More for the hover, per day ("+$60.20" that day).
    var detail: [Date: String] = [:]
}

/// Per local day, bars side by side in %: a budget account's budget used by the day's end and its
/// session's highest point (never stacked: they're shares of different limits).
private struct DailyPercentBars: View {
    let bars: [PercentBar]
    let dayStarts: [Date]
    let start: Date, end: Date
    /// The 5 h limit hits, counted per day in the hover.
    let hits: [LimitHit]
    /// A weekly budget: a label under every day, not every 7th.
    var everyDay = false
    let accessibility: String
    @Environment(\.previewHover) private var previewHover
    @ViewState private var hovered: Date?

    var body: some View {
        let highest = bars.flatMap { $0.values.values }.max() ?? 0
        let top = highest > 100 ? niceCeil(highest * 1.05) : 100
        let mids = dayStarts.filter { d in bars.contains { $0.values[d] != nil } }.map { $0.addingTimeInterval(43200) }
        let active = activeHover(hovered, preview: previewHover, times: mids)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, b in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).fill(b.color.opacity(b.faint ? 0.8 : 1)).frame(width: b.faint ? 4 : 6, height: 8)
                        Text(b.name).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Chart {
                ForEach(Array(bars.enumerated()), id: \.offset) { i, b in
                    ForEach(dayStarts.filter { b.values[$0] != nil }, id: \.self) { d in
                        bar(d, b, slot: Double(i), dim: active != nil && active != d.addingTimeInterval(43200))
                    }
                }
                if let h = active {
                    let day = h.addingTimeInterval(-43200)
                    let count = hits.filter { day.isAtOrBefore($0.at) && $0.at < day.addingTimeInterval(86400) }.count
                    PointMark(x: .value("Day", h), y: .value("Used", bars.compactMap { $0.values[day] }.max() ?? 0))
                        .symbolSize(0)
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            Tooltip(lines: [localDay.string(from: day)] + bars.compactMap { b in
                                b.values[day].map { "\(b.short) \(Int($0.rounded()))%" + (b.detail[day].map { " · \($0) that day" } ?? "") }
                            } + (count > 0 ? ["5h limit hit \(count)×"] : []))
                        }
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...top)
            .chartXAxis {
                let every = everyDay ? 1 : 7
                AxisMarks(values: stride(from: 0, to: every == 1 ? dayStarts.count : dayStarts.count - 3, by: every)
                    .map { dayStarts[$0].addingTimeInterval(43200) }) { v in
                    AxisValueLabel {
                        if let d = v.as(Date.self) { Text((every == 1 ? localWeekday : localAxisDay).string(from: d)) }
                    }
                    .font(.system(size: 9)).foregroundStyle(ChartInk.label)
                }
            }
            .chartYAxis { percentAxis(top: top) }
            .modifier(HoverLayer(times: mids, hovered: $hovered))
            .padding(.top, 6)
            .frame(height: 110)
            .accessibilityLabel(accessibility)
        }
    }

    /// The day's 72% wide band, split between the bars; another account's narrower, centred in its slot.
    @ChartContentBuilder
    private func bar(_ d: Date, _ b: PercentBar, slot: Double, dim: Bool) -> some ChartContent {
        let w = 0.72 / Double(bars.count)
        let inset = b.faint ? w * 0.2 : 0
        let x0 = d.addingTimeInterval(86400 * (0.14 + w * slot + inset))
        let x1 = d.addingTimeInterval(86400 * (0.14 + w * (slot + 1) - inset))
        RectangleMark(xStart: .value("Day", x0), xEnd: .value("Day", x1),
                      yStart: .value("Used", 0), yEnd: .value("Used", b.values[d] ?? 0))
            .foregroundStyle(b.color.opacity((b.faint ? 0.8 : 1) * (dim ? 0.4 : 1)))
    }
}

@AxisContentBuilder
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
