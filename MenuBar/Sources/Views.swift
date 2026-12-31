import ServiceManagement
import SwiftUI

// MARK: Menu bar label — two stacked mini bars (see MenuBarImage).

struct MenuBarLabel: View {
    @ObservedObject var model: UsageModel
    @AppStorage(MenuBarImage.Style.key) private var style = MenuBarImage.Style.bars.rawValue
    @AppStorage(MenuBarImage.Options.Key.labels) private var showLabels = true
    @AppStorage(MenuBarImage.Options.Key.percent) private var showPercent = true
    @AppStorage(MenuBarImage.Options.Key.pace) private var showPace = true
    @AppStorage(MenuBarImage.Options.Key.ahead) private var showAhead = true
    @AppStorage(MenuBarImage.Options.Key.aheadAs) private var aheadAs = MenuBarImage.AheadAs.points.rawValue
    @AppStorage(MenuBarImage.Options.Key.palette) private var palette = MenuBarImage.Palette.colour.rawValue
    @AppStorage(MenuBarImage.Options.Key.budgetAs) private var budgetAs = MenuBarImage.BudgetAs.percent.rawValue
    @AppStorage(MenuBarImage.ExtraShow.key) private var extraShow = MenuBarImage.ExtraShow.used.rawValue
    @AppStorage(MenuBarImage.ExtraShow.countsKey) private var extraCounts = "used"
    @AppStorage(MenuBarImage.ExtraLook.styleKey) private var extraStyle = "same"
    @AppStorage(MenuBarImage.ExtraLook.numberKey) private var extraNumber = MenuBarImage.BudgetAs.percent.rawValue
    @AppStorage(MenuBarImage.ExtraLook.projectionKey) private var extraProjection = MenuBarImage.Projection.off.rawValue
    @AppStorage(MenuBarImage.ExtraLook.aheadKey) private var extraAhead = MenuBarImage.AheadAs.points.rawValue
    @AppStorage(MenuBarImage.ExtraLook.paceKey) private var extraPace = true
    @AppStorage(MenuBarImage.ExtraLook.labelsKey) private var extraLabels = "words"
    @AppStorage(MenuBarImage.ExtraLook.usedUpKey) private var extraUsedUp = "out"
    @AppStorage(MenuBarImage.ExtraValue.projectionKey) private var extraProjectionOn = false
    @AppStorage(MenuBarImage.Options.Key.limits) private var limits = MenuBarImage.Limits.both.rawValue
    @AppStorage(MenuBarImage.Options.Key.projection) private var projection = MenuBarImage.Projection.off.rawValue

    var body: some View {
        // On a budget there's no Labels setting and no "$" label: a single bar needs none, and the amount ("$412") has its own "$".
        let options = MenuBarImage.Options(labels: showLabels && model.snapshot?.isBudgetOnly != true, percent: showPercent, pace: showPace,
                                           ahead: showAhead, aheadAs: MenuBarImage.AheadAs(saved: aheadAs),
                                           palette: MenuBarImage.Palette(saved: palette),
                                           budgetAs: MenuBarImage.BudgetAs(saved: budgetAs),
                                           extra: MenuBarImage.ExtraShow(saved: extraShow).shows(model.snapshot?.extraUsage, asOf: model.savedAt),
                                           limits: MenuBarImage.Limits(saved: limits),
                                           projection: MenuBarImage.Projection(saved: projection),
                                           stale: model.isStale())
        let mainStyle = MenuBarImage.Style(saved: style)
        Group {
            if let image = MenuBarImage.item(style: mainStyle, rows: model.menuBarRows(),
                                             rings: model.compactRings(), extra: model.extraRow(left: extraCounts == "left", also: extraProjection, projectionOn: extraProjectionOn), options: options,
                                             extraStyle: MenuBarImage.ExtraLook.style(saved: extraStyle, main: mainStyle),
                                             extraOptions: MenuBarImage.ExtraLook.options(options, number: extraNumber, projection: extraProjection,
                                                                                          ahead: extraAhead, pace: extraPace, labels: extraLabels,
                                                                                          projectionOn: extraProjectionOn, usedUp: extraUsedUp)) {
                // Old numbers (signed out, or no fetch working) are faded inside `item`.
                Image(nsImage: image)
            } else {
                Image(systemName: model.error == nil ? "gauge.with.dots.needle.0percent" : "exclamationmark.circle")
            }
        }
        .onAppear { Updater.shared.start() }
    }
}

/// The popup's menu bar settings: style, palette and what the item shows. Its own view, so the
/// preview renderer can draw it alone (`settings`).
struct MenuBarSettings: View {
    @ObservedObject var model: UsageModel
    @AppStorage(MenuBarImage.Style.key) private var menuBarStyle = MenuBarImage.Style.bars.rawValue
    @AppStorage(MenuBarImage.Options.Key.labels) private var showLabels = true
    @AppStorage(MenuBarImage.Options.Key.percent) private var showPercent = true
    @AppStorage(MenuBarImage.Options.Key.pace) private var showPace = true
    @AppStorage(MenuBarImage.Options.Key.ahead) private var showAhead = true
    @AppStorage(MenuBarImage.Options.Key.aheadAs) private var aheadAs = MenuBarImage.AheadAs.points.rawValue
    @AppStorage(MenuBarImage.Options.Key.palette) private var palette = MenuBarImage.Palette.colour.rawValue
    @AppStorage(MenuBarImage.Options.Key.budgetAs) private var budgetAs = MenuBarImage.BudgetAs.percent.rawValue
    @AppStorage(MenuBarImage.ExtraShow.key) private var extraShow = MenuBarImage.ExtraShow.used.rawValue
    @AppStorage(MenuBarImage.ExtraShow.countsKey) private var extraCounts = "used"
    @AppStorage(MenuBarImage.ExtraLook.styleKey) private var extraStyle = "same"
    @AppStorage(MenuBarImage.ExtraLook.numberKey) private var extraNumber = MenuBarImage.BudgetAs.percent.rawValue
    @AppStorage(MenuBarImage.ExtraLook.projectionKey) private var extraProjection = MenuBarImage.Projection.off.rawValue
    @AppStorage(MenuBarImage.ExtraLook.aheadKey) private var extraAhead = MenuBarImage.AheadAs.points.rawValue
    @AppStorage(MenuBarImage.ExtraLook.paceKey) private var extraPace = true
    @AppStorage(MenuBarImage.ExtraLook.labelsKey) private var extraLabels = "words"
    @AppStorage(MenuBarImage.ExtraLook.usedUpKey) private var extraUsedUp = "out"
    @AppStorage(MenuBarImage.ExtraValue.projectionKey) private var extraProjectionOn = false
    @AppStorage(MenuBarImage.Options.Key.limits) private var limits = MenuBarImage.Limits.both.rawValue
    @AppStorage(MenuBarImage.Options.Key.projection) private var projection = MenuBarImage.Projection.off.rawValue
    @AppStorage(WindowRow.timeUsedKey) private var showTimeUsed = true
    @AppStorage(MenuBarImage.ModelWeekShow.key) private var modelShow = MenuBarImage.ModelWeekShow.used.rawValue
    @AppStorage(UsagePanel.closedSectionsKey) private var closedSections = ""
    @AppStorage(ExtraUsageView.placeKey) private var extraPlace = "separate"
    @AppStorage(ExtraUsageView.showsKey) private var extraChartShows = "used"
    @AppStorage(ExtraUsageView.unitKey) private var extraUnit = "auto"
    @AppStorage(MenuBarImage.GraphLine.key) private var hiddenLines = ""
    /// The groups whose Customise switches are open ("menubar", "extra"); closed by default.
    static let customiseKey = "settingsCustomiseOpen"
    @AppStorage(MenuBarSettings.customiseKey) private var customiseOpen = ""

    var body: some View {
        let snapshot = model.snapshot
        let budget = snapshot?.isBudgetOnly == true
        let style = MenuBarImage.Style(saved: menuBarStyle)
        let projectionOn = MenuBarImage.Projection(saved: projection) == .on
        VStack(alignment: .leading, spacing: 5) {
            header("menubar", "Usage in menu bar", summary: menuBarSummary(snapshot, style: style, budget: budget, projectionOn: projectionOn))
            if isOpen("menubar") {
            usageLooks(snapshot, style: style, budget: budget, projectionOn: projectionOn)
            if Self.inlineCustomise && customising("menubar") { usageSwitches(snapshot, style: style, budget: budget, projectionOn: projectionOn) }
            }
            if snapshot?.extraUsage != nil {
                header("extra", "Extra usage", summary: extraSummary(main: style))
                if isOpen("extra") { extraUsageItem(main: style) }
            }
            header("graphs", "Bars and graphs in popup", summary: graphsSummary(snapshot))
            if isOpen("graphs") { graphs(snapshot) }
        }
    }

    // MARK: Groups: open by default, each folds on its own (remembered), a closed one summed up on its heading line.

    private var closed: Set<String> { Set(closedSections.split(separator: ",").map(String.init)) }
    /// The groups no longer fold (each is a row or two); kept for older saved values.
    private func isOpen(_ id: String) -> Bool { true }

    private func header(_ id: String, _ title: String, summary: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold))
            .padding(.top, id == "menubar" ? 0 : 8)
    }

    /// "Bars · Colour · 5h · % · →": what the closed group is set to.
    private func menuBarSummary(_ s: UsageSnapshot?, style: MenuBarImage.Style, budget: Bool, projectionOn: Bool) -> String {
        var parts = [style.name(single: budget)]
        if style != .text { parts.append(MenuBarImage.Palette(saved: palette).name) }
        if s?.window("five_hour") != nil && s?.window("seven_day") != nil, MenuBarImage.Limits(saved: limits) != .both {
            parts.append(MenuBarImage.Limits(saved: limits).name)
        }
        if showPercent { parts.append(budget ? MenuBarImage.BudgetAs(saved: budgetAs).name : "%") }
        if projectionOn { parts.append("projection") }
        return parts.joined(separator: " · ")
    }

    private func extraSummary(main: MenuBarImage.Style) -> String {
        let show = MenuBarImage.ExtraShow(saved: extraShow)
        guard show != .off else { return show.name }
        let number = MenuBarImage.ExtraLook.number(saved: extraNumber)
        return [show.name, extraStyle == "same" ? "Same" : MenuBarImage.ExtraLook.style(saved: extraStyle, main: main).name(single: true),
                number == "off" ? nil : MenuBarImage.BudgetAs(saved: number).name, extraCounts == "left" ? "Left" : nil,
                [("other", extraCounts == "left" ? "+ used" : "+ left"), ("on", "projection")].first { $0.0 == MenuBarImage.ExtraLook.also(saved: extraProjection) }?.1]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func graphsSummary(_ s: UsageSnapshot?) -> String {
        var parts: [String] = []
        if let name = modelWeekName(s) { parts.append("\(name) \(MenuBarImage.ModelWeekShow(saved: modelShow).name.lowercased())") }
        if s?.extraUsage != nil {
            let v = ExtraUsageView(place: extraPlace, shows: extraChartShows, unit: extraUnit)
            parts.append("extra " + (v.together ? "in the limits chart" : "own chart"))
            if v.left { parts.append("left") }
        }
        let off = MenuBarImage.GraphLine.hidden(saved: hiddenLines)
        let names = graphLines(s).filter { off.contains($0.line) }.map(\.name)
        if !names.isEmpty { parts.append("no line for " + names.joined(separator: ", ")) }
        if showTimeUsed { parts.append("time used") }
        return parts.joined(separator: " · ")
    }

    /// "Fable": the first model's own week, when the plan has one.
    private func modelWeekName(_ s: UsageSnapshot?) -> String? {
        guard let s, let key = s.windows.map(\.key).filter({ $0.hasPrefix("seven_day_") }).sorted().first else { return nil }
        return key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// The lines this plan's graphs have, to switch on and off. None on a $ budget: its graph is one line.
    private func graphLines(_ s: UsageSnapshot?) -> [(line: MenuBarImage.GraphLine, name: String)] {
        guard let s, s.window("five_hour") != nil || s.window("seven_day") != nil else { return [] }
        return (s.window("five_hour") != nil ? [(.session, "5h")] : []) + (s.window("seven_day") != nil ? [(.week, "7d")] : [])
            + (modelWeekName(s).map { [(.model, $0)] } ?? []) + (s.extraUsage?.spend != nil ? [(.extra, "Extra")] : [])
    }

    /// Settings → Bars and graphs: what the popup's bars and charts show.
    @ViewBuilder private func graphs(_ snapshot: UsageSnapshot?) -> some View {
        // A model's own week (Fable): its bar and its line, with or without a 7 d week beside it.
        if let name = modelWeekName(snapshot) {
            row(name, help: "\(name)'s own weekly limit: its bar above the charts and its line in the 5h/7d chart. "
                + "When used: only once it's above 0% this week (the line: where it was used in the period shown). Off: neither.") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.ModelWeekShow(saved: modelShow).rawValue }, set: { modelShow = $0 }),
                           options: MenuBarImage.ModelWeekShow.allCases.map { ($0.rawValue, $0.name) })
            }
        }
        // Extra usage's chart (Pro/Max with extra usage): where it shows, used or left, % or money.
        if snapshot?.extraUsage?.spend != nil {
            let v = ExtraUsageView(place: extraPlace, shows: extraChartShows, unit: extraUnit)
            row("Extra usage", help: "Own chart: a $ chart of its own under the 5h/7d one. In limits: a neutral line in the "
                + "5h/7d chart, in % of its monthly limit, so work going on while the session or week is at 100% shows as money spent.") {
                ModeSwitch(mode: Binding(get: { v.together ? "together" : "separate" }, set: { extraPlace = $0 }),
                           options: [("separate", "Own chart"), ("together", "In limits")])
            }
        }
        let lines = graphLines(snapshot)
        if !lines.isEmpty {
            row("Lines", help: "Which lines the graphs draw, with their projections. The bars above them stay. "
                + "Extra off: also without its own chart. All off: no graph.") {
                HStack(spacing: 10) {
                    ForEach(lines, id: \.line) { l in
                        // Off for its bar and its line (above) leaves nothing to switch here.
                        let gone = l.line == .model && MenuBarImage.ModelWeekShow(saved: modelShow) == .off
                        Toggle(l.name, isOn: Binding(get: { !gone && !MenuBarImage.GraphLine.hidden(saved: hiddenLines).contains(l.line) },
                                                     set: { hiddenLines = MenuBarImage.GraphLine.saved(hiddenLines, l.line, on: $0) }))
                            .disabled(gone)
                    }
                }
                .toggleStyle(.checkbox).controlSize(.small).font(.system(size: 11))
            }
        }
        Toggle("Time used under each bar", isOn: $showTimeUsed)
            .help("How much of each limit's window has gone by (· 62% of time), where the pace tick is. "
                  + "Off: only in the tick's hover.")
            .toggleStyle(.checkbox).controlSize(.small).font(.system(size: 11))
            .padding(.top, 1)
    }

    /// The extra usage item's own settings (Pro/Max with extra usage turned on). Colours and Labels
    /// are the limits' item's.
    @ViewBuilder private func extraUsageItem(main: MenuBarImage.Style) -> some View {
        let show = MenuBarImage.ExtraShow(saved: extraShow)
        extraLooks(main: main)
        if show != .off { extraCountsAndUnit() }
        if Self.inlineCustomise && customising("extra") { extraSwitches(main: main) }
    }

    /// Usage in menu bar's switches (in the Customise popover).
    @ViewBuilder private func usageSwitches(_ snapshot: UsageSnapshot?, style: MenuBarImage.Style, budget: Bool, projectionOn: Bool) -> some View {
            // Combinations that would leave the menu bar item empty (nothing to click) are greyed out.
            let empty = "Nothing would show in the menu bar: turn on Number or Projection first"
            row("Indicator") {
                ModeSwitch(mode: Binding(get: { style.rawValue }, set: { menuBarStyle = $0 }),
                           options: MenuBarImage.Style.allCases.map { ($0.rawValue, $0.name(single: budget)) },
                           disabled: !showPercent && !projectionOn ? ["dots": empty, "text": empty] : [:])
                    .help("Bars: the session and weekly bars. Circle: rings, the week outside and the session inside "
                          + "(one budget ring on Enterprise). Dots: the numbers, each after a dot in its pace colour. "
                          + "Gauge: a gauge in the pace colour, its needle at the highest use. "
                          + "Off: the numbers alone.")
            }
            // Text has nothing to colour.
            if style != .text {
                row("Colours") {
                    ModeSwitch(mode: Binding(get: { MenuBarImage.Palette(saved: palette).rawValue }, set: { palette = $0 }),
                               options: MenuBarImage.Palette.allCases.map { ($0.rawValue, $0.name) })
                        .help("Colour: green on or under pace, yellow ahead, orange 15+ points ahead. "
                              + "Alerts: in the text colour while on or under pace, yellow or orange once ahead or nearly full. "
                              + "Mono: always in the menu bar's text colour, like the numbers.")
                }
            }
            if snapshot?.window("five_hour") != nil && snapshot?.window("seven_day") != nil {
                row("Limits", help: "Which limits the menu bar shows: the 5 h session and the week, or one of them. "
                    + "The popup and the graph always show both.") {
                    ModeSwitch(mode: Binding(get: { MenuBarImage.Limits(saved: limits).rawValue }, set: { limits = $0 }),
                               options: MenuBarImage.Limits.allCases.map { ($0.rawValue, $0.name) })
                }
            }
            row("Number", help: budget
                ? "%: the share of the budget used (21%). Amount: the money spent so far, in whole units ($306). Off: the bar alone."
                : "How much of each limit is used (60%). Off: the bars alone.") {
                ModeSwitch(mode: Binding(get: { !showPercent ? "off" : budget ? MenuBarImage.BudgetAs(saved: budgetAs).rawValue : "percent" },
                                         set: { showPercent = $0 != "off"; if budget && $0 != "off" { budgetAs = $0 } }),
                           options: (budget ? MenuBarImage.BudgetAs.allCases.map { ($0.rawValue, $0.name) } : [("percent", "%")])
                               + [("off", "Off")],
                           disabled: style.needsText && !projectionOn ? ["off": "Nothing would show in the menu bar: turn on Projection first"] : [:])
            }
            row("Projection", help: "Where each limit is heading at its reset, at the pace so far: →35%, or →140% when it "
                + "runs out first. On: after the number, on a second line for a single limit. With Number off, in the number's place, "
                + "and the number alone until there's a projection (early in a window, or at 100%).") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.Projection(saved: projection).rawValue }, set: { projection = $0 }),
                           options: MenuBarImage.Projection.allCases.map { ($0.rawValue, $0.name) },
                           disabled: style.needsText && !showPercent ? ["off": "Nothing would show in the menu bar: turn on Number first"] : [:])
            }
            row("When ahead", help: "Once a limit is 15+ points ahead of pace (orange). +N: percentage points ahead of pace "
                + "(% used minus % of the time gone, e.g. 52% − 27% = +25). time left: until it runs out at this pace (1.5d left). "
                + "early: how long before the reset it runs out (3d early). Half days, whole hours, and minutes only for the 5 h session.") {
                ModeSwitch(mode: Binding(get: { showAhead ? MenuBarImage.AheadAs(saved: aheadAs).rawValue : "off" },
                                         set: { showAhead = $0 != "off"; if $0 != "off" { aheadAs = $0 } }),
                           options: [("off", "Off")] + MenuBarImage.AheadAs.allCases.map { ($0.rawValue, $0.name) })
            }
            HStack(spacing: 12) {
                if !budget {
                    Toggle("Labels", isOn: $showLabels).help("“5h” and “7d” (and “$” for extra usage) beside the bars or numbers")
                }
                if style == .bars || style == .compact {
                    Toggle("Pace tick", isOn: $showPace).help("A tick where usage would be by now if spread evenly over the window")
                }
            }
            .toggleStyle(.checkbox).controlSize(.small).font(.system(size: 11))
            .padding(.top, 1)
    }

    /// Extra usage's switches (in the Customise popover): what it shows (Value), with what (Indicator),
    /// plus its projection; every combination works.
    @ViewBuilder private func extraSwitches(main: MenuBarImage.Style) -> some View {
        let show = MenuBarImage.ExtraShow(saved: extraShow)
        let look = MenuBarImage.ExtraLook.style(saved: extraStyle, main: main)
        row("Show", help: "Your extra usage as its own $ item next to the 5h and 7d one. When at risk: only while it's "
            + "projected to run out before the monthly reset, or once it has (then it says \"out\" until the reset). "
            + "When used: from the first cent this month until the monthly reset (it stays at $0 until a limit runs out). "
            + "Always: also at $0.") {
            ModeSwitch(mode: Binding(get: { show.rawValue }, set: { extraShow = $0 }),
                       options: MenuBarImage.ExtraShow.allCases.map { ($0.rawValue, $0.name) })
        }
        if show != .off {
            // Combinations that would show nothing, or two things in one place, are greyed out with why.
            // Dot can stand alone: beside the 5h and 7d item, an extra dot that shows nothing hides nothing.
            let textOnly = Set(["text"] + (main == .text ? ["same"] : []))
            let nothing = "Nothing would show: pick a Value or turn on Projection first"
            let pairOrFraction = [.usedLeft, .leftUsed, .fraction].contains(extraValue)
            row("Indicator", help: "Same: as the 5h and 7d item. Or its own: Bar, Circle, Dot, Gauge or Off (the text alone).") {
                ModeSwitch(mode: Binding(get: { extraStyle == "same" ? "same" : look.rawValue }, set: { extraStyle = $0 }),
                           options: MenuBarImage.ExtraLook.styles,
                           disabled: extraValue == .none && !extraProjectionOn
                               ? Dictionary(uniqueKeysWithValues: textOnly.map { ($0, nothing) }) : [:])
            }
            row("Value", help: "What its text shows, in the Unit: what's spent ($12), what's left ($38 left), both in either order, "
                + "the Fraction (spent over its limit, $12 over $50), or None (the indicator alone; with Dot and no projection "
                + "just the dot, red once it's spent, and with Alerts only from yellow up). The chart counts the same way.") {
                ModeSwitch(mode: Binding(get: { extraValue.rawValue }, set: { setExtraValue(MenuBarImage.ExtraValue(rawValue: $0) ?? .used) }),
                           options: MenuBarImage.ExtraValue.allCases.map { ($0.rawValue, $0.name) },
                           disabled: look == .text && !extraProjectionOn ? ["none": "Nothing would show with this indicator: turn on Projection first"] : [:])
            }
            row("Projection", help: "What's spent by the monthly reset (→$45), or when it runs out (out 16 Dec), beside the value.") {
                ModeSwitch(mode: Binding(get: { extraProjectionOn ? "on" : "off" }, set: { extraProjectionOn = $0 == "on" }),
                           options: [("off", "Off"), ("on", "On")])
            }
            row("Labels", help: "Words: the $ label, and \"used\" and \"left\" when two amounts show. Off: the amounts alone. "
                + "Its own, apart from the 5h and 7d item's Labels.") {
                ModeSwitch(mode: Binding(get: { extraLabels == "off" ? "off" : "words" }, set: { extraLabels = $0 }),
                           options: [("words", "Words"), ("off", "Off")])
            }
            let symbol = currencySymbol(model.snapshot?.extraUsage?.spend?.limit.currency ?? "USD")
            row("Used up", help: "What it shows once its monthly limit is spent, until the reset: the word out, "
                + "or \(symbol)0 or \(symbol)– (nothing left). In % the number itself shows instead of \(symbol)0 or \(symbol)–.") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.ExtraLook.usedUp(saved: extraUsedUp) }, set: { extraUsedUp = $0 }),
                           options: [("out", "out"), ("zero", symbol + "0"), ("dash", symbol + "–")])
            }
            row("When ahead", help: "Once it's 15+ points ahead of spending its monthly limit evenly over the month. "
                + "Extra usage only grows once a session or weekly limit runs out, so it's mostly far below that pace, then jumps.") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.ExtraLook.ahead(saved: extraAhead) }, set: { extraAhead = $0 }),
                           options: [("off", "Off")] + MenuBarImage.AheadAs.allCases.map { ($0.rawValue, $0.name) },
                           disabled: pairOrFraction && extraProjectionOn
                               ? Dictionary(uniqueKeysWithValues: MenuBarImage.AheadAs.allCases.map {
                                   ($0.rawValue, "Beside two values or a fraction, the projection takes this place: turn Projection off first") })
                               : [:])
            }
            if look == .bars || look == .compact {
                Toggle("Pace tick", isOn: $extraPace)
                    .help("A tick where it would be by now if its monthly limit were spent evenly over the month")
                    .toggleStyle(.checkbox).controlSize(.small).font(.system(size: 11))
                    .padding(.top, 1)
            }
        }
    }

    // MARK: Looks: ready-made settings as live previews; the switches under Customise.

    private func customising(_ id: String) -> Bool { customiseOpen.split(separator: ",").contains { $0 == id } }

    /// Renders can't draw a popover: there the switches show in place (`customise=`).
    static let inlineCustomise = CommandLine.arguments.contains("--render-preview")
    /// The group whose Customise popover is open.
    @ViewState private var popover: String? = nil

    /// "Customise…" with what's set, opening that group's switches in a popover beside the popup.
    private func customiseLine<Content: View>(_ id: String, summary: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Button("Customise…") { popover = popover == id ? nil : id }
                .controlSize(.small)
                .help("Every switch behind the looks, for a combination of your own")
                .popover(isPresented: Binding(get: { popover == id }, set: { if !$0, popover == id { popover = nil } }),
                         arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 5) { content() }
                        .padding(12)
                        .frame(width: id == "extra" ? 420 : 340)   // room for all of Value's choices, None included
                }
        }
        .padding(.vertical, 2)
    }

    /// The options the menu bar item is drawn with now (as `MenuBarLabel` builds them).
    private func currentOptions(_ s: UsageSnapshot?) -> MenuBarImage.Options {
        MenuBarImage.Options(labels: showLabels && s?.isBudgetOnly != true, percent: showPercent, pace: showPace,
                             ahead: showAhead, aheadAs: MenuBarImage.AheadAs(saved: aheadAs),
                             palette: MenuBarImage.Palette(saved: palette), budgetAs: MenuBarImage.BudgetAs(saved: budgetAs),
                             extra: false, limits: MenuBarImage.Limits(saved: limits),
                             projection: MenuBarImage.Projection(saved: projection))
    }

    private func tile(_ image: NSImage?, _ name: String, selected: Bool, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            VStack(spacing: 3) {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    } else {
                        Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 20)
                .padding(.vertical, 5).padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                Text(name).font(.system(size: 10)).foregroundStyle(selected ? .primary : .secondary).lineLimit(1)
            }
            .padding(4)
            .overlay(RoundedRectangle(cornerRadius: 7)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }

    private static let tileColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    /// One row per item: how it looks now (drawn with your numbers), a Look menu of presets (each
    /// drawn too), and Customise… for every switch, in a popover.
    private func lookRow<Content: View>(_ id: String, now: NSImage?, look: String, menuWidth: CGFloat? = nil,
                                        presets: [LookPreset],
                                        @ViewBuilder switches: @escaping () -> Content) -> some View {
        HStack(spacing: 8) {
            Group {
                if let now {
                    Image(nsImage: now).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                } else {
                    Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 20)
            .padding(.vertical, 5).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
            Button { popover = popover == id + "-look" ? nil : id + "-look" } label: {
                HStack(spacing: 3) {
                    Text(look).font(.system(size: 11))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                }
            }
            .buttonStyle(.plain)
            .fixedSize()
            // One column for both rows' menus, so the previews beside them are equally wide.
            .frame(width: menuWidth, alignment: .leading)
            .help("Ready-made looks, each drawn with your numbers")
            .popover(isPresented: Binding(get: { popover == id + "-look" }, set: { if !$0, popover == id + "-look" { popover = nil } }),
                     arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(presets.enumerated()), id: \.offset) { _, p in
                        Button { p.apply(); popover = nil } label: {
                            HStack(spacing: 8) {
                                Group {
                                    if let image = p.image {
                                        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                                    } else {
                                        Text("Hidden").font(.system(size: 10)).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 120, height: 20)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                                Text(p.name).font(.system(size: 11))
                                Spacer(minLength: 8)
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).opacity(p.selected ? 1 : 0)
                            }
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6).fill(p.selected ? Color.accentColor.opacity(0.15) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !presets.contains(where: \.selected) {
                        Text("Now: Custom (set with Customise…)").font(.system(size: 10)).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.top, 4)
                    }
                }
                .padding(8)
                .frame(width: 300)
            }
            Button("Customise…") { popover = popover == id ? nil : id }
                .buttonStyle(.link).font(.system(size: 11))
                .help("Every switch behind the looks, for a combination of your own")
        }
        // Below the whole row, so the preview stays in sight while the switches change it (beside the
        // button, macOS put it over the preview when the popup sits at the screen's right edge).
        .popover(isPresented: Binding(get: { popover == id }, set: { if !$0, popover == id { popover = nil } }),
                 arrowEdge: .bottom) {
            // As wide as its widest row (Value has six choices), so nothing is cut off.
            VStack(alignment: .leading, spacing: 5) { switches() }
                .padding(12)
                .frame(minWidth: 340)
                .fixedSize()
        }
    }

    /// The usage item's look: a preset's name, or Custom.
    private func usageLookName(style: MenuBarImage.Style, budget: Bool, projectionOn: Bool) -> String {
        MenuBarImage.UsageLook.matching(style: style, percent: showPercent, projection: projectionOn, labels: showLabels,
                                        budget: budget, palette: MenuBarImage.Palette(saved: palette))?.name ?? "Custom"
    }

    /// The extra usage item's look: a preset's name, or what it's set to ("Used · Dot").
    private func extraLookName(main: MenuBarImage.Style) -> String {
        let show = MenuBarImage.ExtraShow(saved: extraShow)
        return MenuBarImage.ExtraPreset.matching(show: show, style: extraStyle, value: extraValue, projectionOn: extraProjectionOn)?.name
            ?? MenuBarImage.ExtraPreset.describe(show: show, style: extraStyle, main: main, value: extraValue, projectionOn: extraProjectionOn)
    }

    /// The look menus' shared width where both rows show: the wider name's (with its chevron), so
    /// the two previews end, and the menus start, at the same place. Capped, so a long name of one
    /// row (it truncates nowhere: the preview gives way) doesn't squeeze the other's preview away.
    private func lookMenuWidth(main: MenuBarImage.Style, budget: Bool, projectionOn: Bool) -> CGFloat? {
        guard model.snapshot?.extraUsage != nil else { return nil }
        let font = NSFont.systemFont(ofSize: 11)
        let widths = [usageLookName(style: main, budget: budget, projectionOn: projectionOn), extraLookName(main: main)]
            .map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) + 14 }   // + gap and chevron
        guard let widest = widths.max(), widest <= 140 else { return nil }
        return widest
    }

    private func usageLooks(_ s: UsageSnapshot?, style: MenuBarImage.Style, budget: Bool, projectionOn: Bool) -> some View {
        let base = currentOptions(s)
        let rows = model.menuBarRows(), rings = model.compactRings()
        let current = MenuBarImage.UsageLook.matching(style: style, percent: showPercent, projection: projectionOn,
                                                      labels: showLabels, budget: budget, palette: MenuBarImage.Palette(saved: palette))
        var presets: [LookPreset] = []
        for look in MenuBarImage.UsageLook.allCases {
            var o: MenuBarImage.Options = base
            o.percent = look.percent
            o.projection = look.projection ? .on : .off
            o.labels = look.labels && !budget
            if let p = look.palette { o.palette = p }
            let image: NSImage? = MenuBarImage.item(style: look.style, rows: rows, rings: rings, extra: nil, options: o)
            let apply: () -> Void = {
                menuBarStyle = look.style.rawValue; showPercent = look.percent
                if let p = look.palette { palette = p.rawValue }
                projection = look.projection ? "on" : "off"
                if !budget { showLabels = look.labels }
            }
            presets.append(LookPreset(name: look.name, image: image, selected: current == look, apply: apply))
        }
        return lookRow("menubar", now: MenuBarImage.item(style: style, rows: rows, rings: rings, extra: nil, options: base),
                       look: usageLookName(style: style, budget: budget, projectionOn: projectionOn), menuWidth: lookMenuWidth(main: style, budget: budget, projectionOn: projectionOn), presets: presets) {
            usageSwitches(s, style: style, budget: budget, projectionOn: projectionOn)
        }
    }

    /// The menu bar Number's value for the shared Unit: "amount" for money, else "percent".
    private var unitNumber: String {
        // Never set (nobody chose a unit, and in renders): the menu bar's number decides.
        if extraUnit == "auto", extraNumber == "percent" || extraNumber == "amount" { return extraNumber }
        return ExtraUsageView(place: extraPlace, shows: extraChartShows, unit: extraUnit).percent ? "percent" : "amount"
    }

    /// The Value now, from Counts, Number and Also show.
    private var extraValue: MenuBarImage.ExtraValue {
        .from(counts: extraCounts == "left" ? "left" : "used", numberOn: MenuBarImage.ExtraLook.number(saved: extraNumber) != "off",
              also: MenuBarImage.ExtraLook.also(saved: extraProjection))
    }

    private func setExtraValue(_ v: MenuBarImage.ExtraValue) {
        extraCounts = v.counts; extraChartShows = v.counts
        extraNumber = v.numberOn ? unitNumber : "off"
        extraProjection = v.also
    }

    private func extraLooks(main: MenuBarImage.Style) -> some View {
        let base = currentOptions(model.snapshot)
        let show = MenuBarImage.ExtraShow(saved: extraShow)
        let current = MenuBarImage.ExtraPreset.matching(show: show, style: extraStyle, value: extraValue, projectionOn: extraProjectionOn)
        var presets: [LookPreset] = []
        for p in MenuBarImage.ExtraPreset.allCases {
            let image: NSImage? = p == .off ? nil
                : extraImage(base, main: main, style: p.style, value: p.value, projectionOn: p.projectionOn)
            let apply: () -> Void = {
                extraShow = p.show.rawValue
                if p != .off { extraStyle = p.style; setExtraValue(p.value); extraProjectionOn = p.projectionOn }
            }
            presets.append(LookPreset(name: p.name, image: image, selected: current == p, apply: apply))
        }
        let budget = model.snapshot?.isBudgetOnly == true
        return lookRow("extra", now: show == .off ? nil : extraImage(base, main: main, style: extraStyle, value: extraValue, projectionOn: extraProjectionOn),
                       look: extraLookName(main: main),
                       menuWidth: lookMenuWidth(main: main, budget: budget, projectionOn: MenuBarImage.Projection(saved: projection) == .on),
                       presets: presets) {
            extraSwitches(main: main)
        }
    }

    private func extraImage(_ base: MenuBarImage.Options, main: MenuBarImage.Style, style: String,
                            value: MenuBarImage.ExtraValue, projectionOn: Bool) -> NSImage? {
        guard let row = model.extraRow(left: value.counts == "left", also: value.also, projectionOn: projectionOn) else { return nil }
        let o = MenuBarImage.ExtraLook.options(base, number: value.numberOn ? unitNumber : "off", projection: value.also,
                                               ahead: extraAhead, pace: extraPace, labels: extraLabels, projectionOn: projectionOn, usedUp: extraUsedUp)
        let st = MenuBarImage.ExtraLook.style(saved: style, main: main)
        return MenuBarImage.item(style: st, rows: [row], rings: [row], extra: nil, options: o)
    }

    /// Counts and Unit: one setting for the extra usage item and its chart.
    @ViewBuilder private func extraCountsAndUnit() -> some View {
        let symbol = currencySymbol(model.snapshot?.extraUsage?.spend?.limit.currency ?? "USD")
        row("Unit", help: "% of its monthly limit, or money. In the menu bar and the chart alike.") {
            ModeSwitch(mode: Binding(get: { unitNumber == "percent" ? "percent" : "money" }, set: { v in
                           extraUnit = v
                           if MenuBarImage.ExtraLook.number(saved: extraNumber) != "off" { extraNumber = v == "money" ? "amount" : "percent" }
                       }),
                       options: [("percent", "%"), ("money", symbol)])
        }
    }

    private static let nameWidth: CGFloat = 74

    /// One setting: its name in a fixed column, so the names line up, and its controls beside it.
    private func row<Control: View>(_ name: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 11)).frame(width: Self.nameWidth, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }

    private func row<Control: View>(_ name: String, help: String, @ViewBuilder control: () -> Control) -> some View {
        row(name, control: control).help(help)
    }
}

// MARK: Popover panel

/// No control has focus when the popup opens. With Keyboard navigation on (System Settings), AppKit
/// gives the first checkbox or button focus, or the one clicked last time, and draws its focus ring
/// at once. Tab still moves through the controls from there.
struct FocusReset: NSViewRepresentable {
    final class Watcher: NSView {
        private var token: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            token.map(NotificationCenter.default.removeObserver)
            token = nil
            guard let window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak window] _ in
                // After AppKit has picked its first responder for this opening.
                DispatchQueue.main.async { window?.makeFirstResponder(nil) }
            }
            DispatchQueue.main.async { [weak window] in window?.makeFirstResponder(nil) }
        }
        deinit { token.map(NotificationCenter.default.removeObserver) }
    }
    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ nsView: Watcher, context: Context) {}
}

/// Refresh now, or a spinner while fetching. A view of its own, always the button's size: the fetch that starts
/// as the popup opens then draws and lays out nothing else.
private struct RefreshButton: View {
    @ObservedObject var activity: FetchActivity
    let refresh: () -> Void

    var body: some View {
        Button(action: refresh) { Image(systemName: "arrow.clockwise") }
            .buttonStyle(.borderless)
            .help("Refresh now")
            .disabled(activity.isLoading)
            .opacity(activity.isLoading ? 0 : 1)
            .overlay { if activity.isLoading { ProgressView().controlSize(.mini) } }
    }
}

struct UsagePanel: View {
    static let width: CGFloat = 356
    static let padding: CGFloat = 12

    @ObservedObject var model: UsageModel
    @ViewState private var openAtLogin = SMAppService.mainApp.status == .enabled
    /// The menu bar settings, shown or hidden with the gear button (open on first start, so they're
    /// found; closing them is remembered).
    @AppStorage(UsagePanel.settingsShownKey) private var settingsShown = true
    static let settingsShownKey = "settingsShown"
    /// The settings groups folded by hand ("menubar", "extra", "graphs", comma-separated); all open by default.
    static let closedSectionsKey = "settingsClosedSections"
    /// The settings' own height and the rest of the popup's, measured, so the settings scroll only
    /// when the whole popup would be taller than the screen (`settingsHeight`).
    @ViewState private var settingsNatural: CGFloat = 0
    @ViewState private var panelHeight: CGFloat = 0
    @ViewState private var settingsFrame: CGFloat = 0
    @AppStorage(Updater.enabledKey) private var checkForUpdates = false
    @AppStorage(SignInNotifier.enabledKey) private var notifySignedOut = true
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Claude usage").font(.system(size: 12, weight: .semibold))
                Spacer()
                appMenu
                Button { settingsShown.toggle() } label: { Image(systemName: settingsShown ? "gearshape.fill" : "gearshape") }
                    .buttonStyle(.borderless)
                    .help(settingsShown ? "Hide the menu bar settings" : "Menu bar settings")
                RefreshButton(activity: model.activity) { model.refresh() }
            }

            if let release = updater.available {
                UpdateRow(updater: updater, release: release)
            }

            if model.signedOut {
                SignInRow(model: model)
            }

            if let note = model.accountNote {
                AccountSwitchRow(model: model, account: note.account, name: note.name, until: note.until)
            }

            UsageRows(model: model)

            if settingsShown {
                Divider()
                ScrollView(.vertical) {
                    MenuBarSettings(model: model)
                        .background(GeometryReader { g in Color.clear.preference(key: SettingsHeightKey.self, value: g.size.height) })
                }
                .scrollIndicators(.automatic)
                .frame(height: settingsHeight)
                .background(GeometryReader { g in Color.clear.preference(key: SettingsFrameKey.self, value: g.size.height) })
                .onPreferenceChange(SettingsHeightKey.self) { settingsNatural = $0 }
                .onPreferenceChange(SettingsFrameKey.self) { settingsFrame = $0 }
                if !model.carriedAccounts.isEmpty {
                    Divider()
                    CarriedAccountsRow(model: model)
                }
                Divider()
                appRow
            }
        }
        // ⌘Q quits while the popup is open, also with the settings (and their Quit button) closed.
        .background { Button("") { NSApp.terminate(nil) }.keyboardShortcut("q").hidden() }
        .background(FocusReset())
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(GeometryReader { g in Color.clear.preference(key: PanelHeightKey.self, value: g.size.height) })
        .onPreferenceChange(PanelHeightKey.self) { panelHeight = $0 }
        .onAppear { model.refreshIfStale() }
    }

    /// The version, updates, the signed-out notice and opening at login: set once, so in a menu, not in
    /// the settings.
    private var appMenu: some View {
        Menu {
            Text("Usage Meter \(updater.versionLine)")
            Toggle("Check for updates daily", isOn: $checkForUpdates)
            Button("Check for updates now") { Task { await updater.checkNow() } }.disabled(updater.checking)
            Divider()
            Toggle("Notify when signed out", isOn: $notifySignedOut)
            if let note = Install.loginNote {
                Text(note)
            } else if !Install.byHomebrew {
                Toggle("Open at login", isOn: $openAtLogin)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onChange(of: checkForUpdates) { _, _ in Task { await updater.check() } }
        .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
        .help("Version, updates, the signed-out notice and opening at login")
    }

    /// The settings' last row: the version with what the update check found, and Quit. The app's own
    /// switches are in the header's ⋯ menu (`appMenu`).
    private var appRow: some View {
        HStack(spacing: 8) {
            Text("Version \(updater.versionLine)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            if updater.checking { ProgressView().controlSize(.mini) }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.help("Quit Usage Meter (⌘Q)")
        }
        .font(.system(size: 11))
        .controlSize(.small)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("UsageMeter: login item error: \(error.localizedDescription)")
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// The data part of the panel (no AppKit-backed controls, so it can also be rendered to an image).
struct UsageRows: View {
    @AppStorage(MenuBarImage.ModelWeekShow.key) private var modelShow = MenuBarImage.ModelWeekShow.used.rawValue
    @ObservedObject var model: UsageModel
    /// When the rows first showed: the minutes count from here.
    @ViewState private var started = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.showingSaved, let s = model.snapshot {
                // Saved numbers (rate-limited, offline, login expired, or still fetching at launch):
                // say so up front, with how old they are and why.
                Label("Saved numbers from \(stamp(s.capturedAt)) · \(model.oauthProblem ?? model.error ?? "updating…")",
                      systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 11)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("The latest numbers couldn't be fetched, so these are the last ones the app got. "
                          + "Limits that have reset since are left out. It keeps retrying every 5 minutes.")
            }
            if model.snapshot != nil {
                // Re-render every minute so outlooks ("in 40 min") stay current between fetches.
                // From a fixed start: from `.now`, every change in the model made it another time, and with it
                // every chart another chart.
                TimelineView(.periodic(from: started, by: 60)) { ctx in
                    // Numbers fetched since the last minute's turn are never from the future.
                    let now = max(ctx.date, model.snapshot?.capturedAt ?? ctx.date)
                    VStack(alignment: .leading, spacing: 10) {
                        let windows = model.orderedWindows.filter { w in
                            MenuBarImage.ModelWeekShow(saved: modelShow).shows(w)
                        }
                        ForEach(Array(windows.enumerated()), id: \.element.id) { i, w in
                            WindowRow(window: w,
                                      budgetOnly: model.snapshot?.hasOwnBudget ?? false, now: now,
                                      asOf: model.showingSaved ? model.snapshot?.capturedAt : nil,
                                      sameResetAs: i > 0 ? WindowRow.sameReset(w, above: windows[i - 1]) : nil,
                                      extra: model.reading.extraAtFull(w),
                                      marks: w.key == "seven_day" ? model : nil)
                        }
                        HistoryChart(model: model, now: now)
                            .padding(.top, 2)
                    }
                }
                if let pace = model.snapshot?.serverPace {
                    Label("Claude's own estimate: \(describe(pace))", systemImage: "sparkles")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Loading…").foregroundStyle(.secondary)
            }

            if let s = model.snapshot, !model.showingSaved {
                Text(footer(s))
                    .font(.system(size: 10))
                    .foregroundStyle(model.oauthProblem == nil ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // The * on an assumed reset ("resets 1 Jan*"), at the bottom with the other small print;
            // why and until when in its hover. Gone once the reset is confirmed.
            if model.snapshot?.windows.contains(where: { $0.resetIsAssumed && $0.resetsAt != nil }) == true {
                Text("* Reset assumed: not in the usage data")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .help(WindowRow.assumedHelp)
            }
        }
    }

    /// "01:36" today, "Fri 01:36" before (numbers kept from an earlier run).
    private func stamp(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return HumanTime.clock(d) }
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE HH:mm"; return f.string(from: d)
    }

    private func footer(_ s: UsageSnapshot) -> String {
        let time = stamp(s.capturedAt)
        if let problem = model.oauthProblem { return "\(problem) · numbers from \(time)" }
        return "Updated \(time) via Claude Code login"
    }

    private func describe(_ obj: Any) -> String {
        if let s = obj as? String { return s }
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed]) else { return "\(obj)" }
        return String(decoding: d, as: UTF8.self)
    }
}

struct WindowRow: View {
    let window: UsageWindow
    var budgetOnly = false
    let now: Date
    /// When saved numbers were fetched: the outlook projects from then (see `UsageWindow.forecast`).
    var asOf: Date? = nil
    /// The row above resets at the same time: "the week" (see `UsageWindow.popupLine`).
    var sameResetAs: String? = nil
    /// At 100%: whether extra usage carries on (see `AccountReading.extraAtFull`), on a line of its own.
    var extra: ExtraAtFull? = nil
    /// The all-models week: its flag for marks (`MarksFlag`) and the one running now.
    var marks: UsageModel? = nil
    /// "· 62% of time" after the line (a setting, on by default; the pace tick shows it too).
    static let timeUsedKey = "popupShowsTimeUsed"
    @AppStorage(WindowRow.timeUsedKey) private var showTimeUsed = true

    /// "the week" (or "the session") when `w` resets within two minutes of the row above it, which is
    /// that window: Fable's week resets with the all-models week (04:59 and 05:00).
    static func sameReset(_ w: UsageWindow, above: UsageWindow) -> String? {
        guard let a = w.resetsAt, let b = above.resetsAt, abs(a.timeIntervalSince(b)) < 120 else { return nil }
        return above.key == "seven_day" ? "the week" : above.key == "five_hour" ? "the session" : nil
    }

    private var forecast: Forecast { window.forecast(now: now, asOf: asOf) }
    /// Used up or running out before the reset: the line under the bar is orange.
    private var warns: Bool { forecast.state == .full || forecast.runsOutAt != nil }

    /// The same colour as the menu bar (`Forecast.colour`): green, yellow from a projection of
    /// 80%, orange from 90%, red once reached, grey while it's too early to project.
    private var tint: Color {
        let colour = forecast.colour
        return colour == .plain ? Color.secondary : Color(nsColor: MenuBarImage.color(colour))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.title(budgetOnly: budgetOnly)).font(.system(size: 11, weight: .semibold))
                if let marks { MarksFlag(model: marks) }
                Spacer()
                Text("\(Int(window.percent.rounded()))%")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            PaceBar(percent: window.percent, pace: window.expectedPercent(now: now), tint: tint)
                .padding(.vertical, 2)
            // Time used (a setting): grey also after an orange warning, which it isn't part of.
            let time = showTimeUsed ? window.expectedPercent(now: now).map { "\(Int($0.rounded()))% of time" } : nil
            if let spend = window.spend {
                // The reset on the amounts' line where it fits ("$0 used of $4,000 · resets 1 Jan*"),
                // the outlook (and time used) below; else as before, the reset on the line below.
                // Between the amounts: the reset and time used, else time used alone, else the reset
                // alone; what's left out goes below. SwiftUI picks the first whose amounts' line fits
                // (the line below has no width of its own here: it wraps).
                let reset = window.popupReset(now: now)
                let below = window.popupLine(now: now, asOf: asOf, sameResetAs: sameResetAs, resetShown: false)
                let full = window.popupLine(now: now, asOf: asOf, sameResetAs: sameResetAs)
                ViewThatFits(in: .horizontal) {
                    if let reset, let time { row(spend, between: [reset, time], below: below, time: nil) }
                    if let time { row(spend, between: [time], below: full, time: nil) }
                    if let reset { row(spend, between: [reset], below: below, time: time) }
                    row(spend, between: [], below: full, time: time)
                }
            } else {
                outlookLine(window.popupLine(now: now, asOf: asOf, sameResetAs: sameResetAs), time: time)
            }
            if let extra {
                // The Manage link here only while extra usage is off: it has no row of its own then to carry
                // the link. Otherwise the row below has it, and the longer lines here would wrap.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Label(extra.line, systemImage: extra.blocks ? "exclamationmark.circle" : "dollarsign.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(extra.blocks ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(extra.blocks ? "Work stops until the limit resets."
                              : "Past a plan limit, Claude goes on at API prices, paid from extra usage up to its monthly limit.")
                    if extra == .off { ManageExtraLink() }
                }
            }
            if let marks { MarksLine(model: marks) }
        }
    }

    /// The amounts' line and the line below it, for one choice of what goes between the amounts.
    private func row(_ spend: Spend, between: [String], below: String, time: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            amounts(spend, between: between)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                outlookLine(below, time: time).frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                // Pro/Max extra usage only: a seat's budget is set by its admin.
                if window.key == "extra_usage", !budgetOnly {
                    Spacer(minLength: 0)
                    ManageExtraLink()
                }
            }
        }
    }

    /// "$12.40 used of $50.00 · resets 1 Jan* … $37.60 left"; no cents once the limit is $1,000 or more.
    private func amounts(_ spend: Spend, between: [String]) -> some View {
        let whole = spend.limit.amount >= 1000
        let extras = between.map { " · " + $0 }.joined()
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(spend.used.formatted(whole: whole)).font(.system(size: 13, weight: .semibold))
            Text("used of \(spend.limit.formatted(whole: whole))" + extras).font(.system(size: 11)).foregroundStyle(.secondary)
                .helpIfAny(between.isEmpty ? "" : window.resetsAt.map { ([caption($0)] + (resetHelp.isEmpty ? [] : [resetHelp])).joined(separator: "\n") } ?? "")
            Spacer(minLength: 8)
            Text("\(spend.remaining.formatted(whole: whole)) left").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .monospacedDigit()
    }

    /// One line: the outlook where it says something, and the reset once; the full date and why a
    /// reset is assumed in its hover.
    @ViewBuilder private func outlookLine(_ line: String, time: String?) -> some View {
        if !line.isEmpty || time != nil {
            (Text(line).foregroundStyle(warns ? Color.orange : Color.secondary)
             + Text(time.map { line.isEmpty ? $0 : " · " + $0 } ?? "").foregroundStyle(Color.secondary))
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .helpIfAny(window.resetsAt.map { ([caption($0)] + (resetHelp.isEmpty ? [] : [resetHelp])).joined(separator: "\n") } ?? "")
        }
    }

    static let assumedHelp = "Claude's usage data doesn't say when this budget resets, so 00:00 UTC on the 1st is assumed "
        + "until the app sees a reset happen then. Or set up statusline-snapshot.sh (see README) "
        + "and use Claude Code in Terminal once to get the real date."

    private var resetHelp: String {
        [forecastHelp, resetOnlyHelp].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What extra usage's projection rests on (`ExtraForecast`).
    private var forecastHelp: String {
        guard let f = window.extraForecast, let spend = window.spend else { return "" }
        guard let perHour = f.perHour else {
            return "Extra usage is only spent while the 5h session or the week is at 100%. None was spent at 100% "
                + "in the last 4 weeks yet, so there's nothing to project from."
        }
        let rate = Money(minor: Int64(perHour.rounded()), exponent: spend.limit.exponent, currency: spend.limit.currency).formatted
        return "Projected from the time at 100% ahead: about \(Int(f.hoursAhead.rounded())) h at \(rate) an hour "
            + "(what an hour at 100% has cost in the last 4 weeks). After this week: a limit at 100% "
            + "\(Int((f.fullShare * 100).rounded()))% of the time, as in the last 4 weeks."
    }

    private var resetOnlyHelp: String {
        if window.resetIsAssumed { return Self.assumedHelp }
        if let seen = window.resetSeen {
            let f = DateFormatter(); f.locale = HumanTime.en; f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "d MMM"
            return "Claude's usage data doesn't say when this budget resets. The app saw it reset at "
                + "00:00 UTC on \(f.string(from: seen)), so the next reset is expected at the same time."
        }
        return ""
    }

    private func caption(_ reset: Date) -> String {
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE d MMM, HH:mm"
        var s = "Resets \(f.string(from: reset))"
        if window.resetIsAssumed { s += " (assumed)" }
        return s
    }
}

/// Opens Claude's usage settings, where extra usage is switched on or off and its monthly limit set:
/// "Manage in Claude…" in the Claude desktop app when it's installed, else "Manage on web…" in the
/// browser. The app only links there: nothing documented lets it change them (docs/DECISIONS.md,
/// "Extra usage is managed on claude.ai").
struct ManageExtraLink: View {
    /// The Claude desktop app, when installed. Never in renders, so they're the same on every Mac.
    private static var desktopApp: URL? {
        guard !CommandLine.arguments.contains("--render-preview") else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: UsageReader.claudeDesktopBundleID)
    }

    var body: some View {
        let app = Self.desktopApp
        // A plain button drawn as a link: `Link` and `.buttonStyle(.link)` come out as a placeholder
        // in renders (ImageRenderer).
        Button {
            // The popup is in the way of what opens, and stays open by itself: its panel never made
            // this app active, so nothing tells it another app came to the front. The click made it key.
            NSApp.keyWindow?.close()
            // To that app by name, not to whatever else has taken the claude: scheme.
            if let app {
                NSWorkspace.shared.open([UsageReader.extraSettingsAppURL], withApplicationAt: app,
                                        configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(UsageReader.extraSettingsURL)
            }
        } label: {
            Text(app != nil ? "Manage in Claude…" : "Manage on web…").font(.system(size: 11)).foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Opens Claude's usage settings "
              + (app != nil ? "in the Claude app (it leaves the chat or session open there)" : "in your browser")
              + ": turn extra usage on or off, change its monthly limit.")
    }
}

/// Usage bar with a tick where usage "should" be if spread evenly over the window.
struct PaceBar: View {
    let percent: Double
    let pace: Double?
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(tint).frame(width: max(5, w * min(percent, 100) / 100))
                if let pace {
                    Rectangle()
                        .fill(Color.primary.opacity(0.75))
                        .frame(width: 1.5, height: 9)
                        .offset(x: min(max(w * pace / 100 - 0.75, 0), w - 1.5))
                }
            }
        }
        .frame(height: 5)
        .helpIfAny(pace.map { HumanTime.paceSummary(used: percent, expected: $0) } ?? "")
    }
}

extension View {
    /// A hover tooltip only when there's something to say: `.help("")` shows an empty box on macOS
    /// (it did on the session and week rows, whose reset needs no explanation).
    @ViewBuilder func helpIfAny(_ text: String) -> some View {
        if text.isEmpty { self } else { help(text) }
    }
}

/// SwiftUI's `@State` property wrapper, spelled so the compiler doesn't pick the `@State` macro.
/// The macOS 27 SDK declares `@State` as a macro whose plugin ships only with Xcode, so with just
/// the Command Line Tools (as Homebrew builds) `@State` fails with "plugin for module
/// 'SwiftUIMacros' not found". The typealias always means the property wrapper.
typealias ViewState<Value> = SwiftUI.State<Value>

/// How this copy was installed. A Homebrew copy hides "Open at login": that switch would remember
/// this version's Cellar folder, which goes away on the next upgrade; `brew services` does it instead.
/// A newer release, under the popup's title: what's new, and Update when this copy can install it.
struct UpdateRow: View {
    @ObservedObject var updater: Updater
    let release: UpdateCheck.Release

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
                Text("Version \(release.version) available")
                Link("What's new", destination: release.page)
                Spacer(minLength: 0)
                if updater.busy {
                    ProgressView().controlSize(.mini)
                } else if updater.canInstall {
                    Button("Update") { updater.install() }
                        .help(Install.byHomebrew ? "brew upgrade claude-usage-meter, then restart"
                              : "Download, check and install it, then restart")
                }
            }
            if let status = updater.status {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(status).foregroundStyle(updater.failed ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let command = updater.fallbackCommand {
                        Spacer(minLength: 0)
                        Button("Copy command") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                        }
                        .help("Copy “\(command)” to run in Terminal")
                    }
                }
            } else if !updater.canInstall {
                Text("A dev build (\(updater.current)) doesn't update itself.").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11))
        .controlSize(.small)
    }
}

/// Signed out of Claude Code (see docs/SIGN-IN-AGAIN.md): Sign in… opens Claude Code's own sign-in
/// in Terminal. Under the popup's title, like the Update row; not in UsageRows, since a button there
/// wouldn't render to an image.
/// After a switch to another account: whose the history before was, and whether to carry it over
/// (a permanent move) or keep it as that account's.
struct AccountSwitchRow: View {
    @ObservedObject var model: UsageModel
    let account: String
    let name: String?
    let until: Date

    var body: some View {
        let before = name ?? "an earlier account"
        let now = model.accountName.map { "Signed in to \($0). " } ?? "Signed in to another account. "
        VStack(alignment: .leading, spacing: 6) {
            Label(now + "The history until \(Self.time.string(from: until)) is from \(before), shown below on its own.",
                  systemImage: "person.2")
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if model.canCarryOver(account) {
                    Button("Carry it over") { model.carryOverAccount(account) }
                        .help("Moved to this account for good: show the earlier history as this account's")
                }
                Button("Keep separate") { model.keepAccountSeparate() }
                    .help("Switching between accounts: keep each one's history apart")
            }
            .controlSize(.small)
        }
    }

    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "d MMM, HH:mm"; return f
    }()
}

/// Accounts carried over to another one, each with a button to make its history its own again.
struct CarriedAccountsRow: View {
    @ObservedObject var model: UsageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Accounts").font(.system(size: 12, weight: .semibold))
            ForEach(model.carriedAccounts, id: \.account) { a in
                HStack {
                    Text("\(a.name): part of \(a.into)").font(.system(size: 11))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Separate") { model.separateAccount(a.account) }
                        .controlSize(.small)
                        .help("Show \(a.name)'s history on its own again, apart from \(a.into)'s")
                }
            }
        }
    }
}

struct SignInRow: View {
    @ObservedObject var model: UsageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.badge.exclamationmark").foregroundStyle(.orange)
                Text("Sign in to Claude Code to get new numbers")
                Spacer(minLength: 0)
                if model.signInProgress == .waiting { ProgressView().controlSize(.mini) }
                Button("Sign in…") { model.startSignIn() }
                    .help("Opens Terminal with claude auth login, Claude Code's own sign-in (in your browser). "
                          + "The app doesn't see the sign-in; it fetches again as soon as the new login is there.")
            }
            switch model.signInProgress {
            case .waiting:
                Text("Finish signing in in Terminal and your browser. The numbers update as soon as it's done.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .couldNotOpen:
                HStack(spacing: 6) {
                    Text("Couldn't open Terminal. Run claude auth login there.").foregroundStyle(.orange)
                    Spacer(minLength: 0)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("claude auth login", forType: .string)
                    }
                    .help("Copy “claude auth login”")
                }
            case nil:
                EmptyView()
            }
        }
        .font(.system(size: 11))
        .controlSize(.small)
    }
}

enum Install {
    static let byHomebrew = Bundle.main.bundleURL.resolvingSymlinksInPath().path.contains("/Cellar/")
    /// launchd names the job in XPC_SERVICE_NAME; `brew services` jobs are "sh.brew.<formula>".
    static let byBrewServices = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"]?.hasPrefix("sh.brew.") ?? false
    static var loginNote: String? { byBrewServices ? "Opens at login (brew)" : nil }
}

/// The settings' natural height, measured inside their scroll view.
private struct SettingsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The settings' scroll view's height as laid out.
private struct SettingsFrameKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The whole popup's height.
private struct PanelHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension UsagePanel {
    /// The usable height of the screen the popup opens on (without the menu bar and Dock), less a
    /// margin. `screen=700` in renders pretends a smaller one.
    static var screenHeight: CGFloat {
        if let arg = CommandLine.arguments.first(where: { $0.hasPrefix("screen=") }), let h = Double(arg.dropFirst(7)) { return h }
        return (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
    }

    /// The settings at their full height while the popup fits on the screen; else as much as fits
    /// (at least 160 pt), the rest scrolling. The rest of the popup is the measured height less the
    /// settings' current height, so one step settles it.
    var settingsHeight: CGFloat {
        let rest = max(panelHeight - settingsFrame, 0)
        let room = Self.screenHeight - 24 - rest
        return settingsNatural == 0 ? 0 : max(min(settingsNatural, room), min(settingsNatural, 160))
    }
}

/// One ready-made look in a Look menu: its name, its preview drawn with your numbers, and what picking it sets.
struct LookPreset {
    let name: String
    let image: NSImage?
    let selected: Bool
    let apply: () -> Void
}
