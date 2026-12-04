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
    @AppStorage(MenuBarImage.Options.Key.limits) private var limits = MenuBarImage.Limits.both.rawValue
    @AppStorage(MenuBarImage.Options.Key.projection) private var projection = MenuBarImage.Projection.off.rawValue

    var body: some View {
        // On a budget there's no Labels setting and no "$" label: a single bar needs none, and the amount ("$412") has its own "$".
        let options = MenuBarImage.Options(labels: showLabels && model.snapshot?.isBudgetOnly != true, percent: showPercent, pace: showPace,
                                           ahead: showAhead, aheadAs: MenuBarImage.AheadAs(saved: aheadAs),
                                           palette: MenuBarImage.Palette(saved: palette),
                                           budgetAs: MenuBarImage.BudgetAs(saved: budgetAs),
                                           extra: MenuBarImage.ExtraShow(saved: extraShow).shows(model.snapshot?.extraUsage),
                                           limits: MenuBarImage.Limits(saved: limits),
                                           projection: MenuBarImage.Projection(saved: projection),
                                           stale: model.isStale())
        let mainStyle = MenuBarImage.Style(saved: style)
        Group {
            if let image = MenuBarImage.item(style: mainStyle, rows: model.menuBarRows(),
                                             rings: model.compactRings(), extra: model.extraRow(left: extraCounts == "left"), options: options,
                                             extraStyle: MenuBarImage.ExtraLook.style(saved: extraStyle, main: mainStyle),
                                             extraOptions: MenuBarImage.ExtraLook.options(options, number: extraNumber, projection: extraProjection,
                                                                                          ahead: extraAhead, pace: extraPace)) {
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
    @AppStorage(MenuBarImage.Options.Key.limits) private var limits = MenuBarImage.Limits.both.rawValue
    @AppStorage(MenuBarImage.Options.Key.projection) private var projection = MenuBarImage.Projection.off.rawValue
    @AppStorage(WindowRow.timeUsedKey) private var showTimeUsed = false
    @AppStorage(MenuBarImage.ModelWeekShow.key) private var modelShow = MenuBarImage.ModelWeekShow.used.rawValue
    @AppStorage(UsagePanel.closedSectionsKey) private var closedSections = ""
    @AppStorage(ExtraUsageView.placeKey) private var extraPlace = "separate"
    @AppStorage(ExtraUsageView.showsKey) private var extraChartShows = "used"
    @AppStorage(ExtraUsageView.unitKey) private var extraUnit = "auto"

    var body: some View {
        let snapshot = model.snapshot
        let budget = snapshot?.isBudgetOnly == true
        let style = MenuBarImage.Style(saved: menuBarStyle)
        let projectionOn = MenuBarImage.Projection(saved: projection) == .on
        VStack(alignment: .leading, spacing: 5) {
            header("menubar", "Usage in menu bar", summary: menuBarSummary(snapshot, style: style, budget: budget, projectionOn: projectionOn))
            if isOpen("menubar") {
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
            if snapshot?.extraUsage != nil {
                header("extra", "Extra usage in menu bar", summary: extraSummary(main: style))
                if isOpen("extra") { extraUsageItem(main: style) }
            }
            header("graphs", "Bars and graphs in popup", summary: graphsSummary(snapshot))
            if isOpen("graphs") { graphs(snapshot) }
        }
    }

    // MARK: Groups: open by default, each folds on its own (remembered), a closed one summed up on its heading line.

    private var closed: Set<String> { Set(closedSections.split(separator: ",").map(String.init)) }
    private func isOpen(_ id: String) -> Bool { !closed.contains(id) }

    private func header(_ id: String, _ title: String, summary: String) -> some View {
        Button {
            var c = closed
            if isOpen(id) { c.insert(id) } else { c.remove(id) }
            withAnimation(.easeInOut(duration: 0.15)) { closedSections = c.sorted().joined(separator: ",") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isOpen(id) ? 90 : 0))
                    .frame(width: 10)
                Text(title).font(.system(size: 11, weight: .semibold))
                if !isOpen(id) {
                    Text(summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, id == "menubar" ? 0 : 6)
        .help(isOpen(id) ? "Fold these settings" : "Show these settings")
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
                number == "off" ? nil : MenuBarImage.BudgetAs(saved: number).name, extraCounts == "left" ? "Left" : nil]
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
        if showTimeUsed { parts.append("time used") }
        return parts.joined(separator: " · ")
    }

    /// "Fable": the first model's own week, when there's a 7 d week beside it.
    private func modelWeekName(_ s: UsageSnapshot?) -> String? {
        guard let s, s.window("seven_day") != nil,
              let key = s.windows.map(\.key).filter({ $0.hasPrefix("seven_day_") }).sorted().first else { return nil }
        return key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// Settings → Bars and graphs: what the popup's bars and charts show.
    @ViewBuilder private func graphs(_ snapshot: UsageSnapshot?) -> some View {
        // A model's own week (Fable): its bar and its line, beside the 7 d week; without a 7 d week it is the week.
        if let name = modelWeekName(snapshot) {
            row(name, help: "\(name)'s own weekly limit: its bar above the charts and its line in the 5h/7d chart. "
                + "When used: only once it's above 0% this week (the line: where it was used in the period shown). Off: neither.") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.ModelWeekShow(saved: modelShow).rawValue }, set: { modelShow = $0 }),
                           options: MenuBarImage.ModelWeekShow.allCases.map { ($0.rawValue, $0.name) })
            }
        }
        // Extra usage's chart (Pro/Max with extra usage): where it shows, used or left, % or money.
        if let spend = snapshot?.extraUsage?.spend {
            let v = ExtraUsageView(place: extraPlace, shows: extraChartShows, unit: extraUnit)
            row("Extra usage", help: "Own chart: a $ chart of its own under the 5h/7d one. In limits: a neutral line in the "
                + "5h/7d chart, in % of its monthly limit, so work going on while the session or week is at 100% shows as money spent.") {
                ModeSwitch(mode: Binding(get: { v.together ? "together" : "separate" }, set: { extraPlace = $0 }),
                           options: [("separate", "Own chart"), ("together", "In limits")])
            }
            row("Counts", help: "Used: up from $0. Left: down from its monthly limit (labels \"$38 left · $12 used\"). "
                + "Per day and the long view stay what was spent.") {
                ModeSwitch(mode: Binding(get: { v.left ? "left" : "used" }, set: { extraChartShows = $0 }),
                           options: [("used", "Used"), ("left", "Left")])
            }
            row("Unit", help: "% of its monthly limit or money. By default money in its own chart and % in the limits chart.") {
                ModeSwitch(mode: Binding(get: { v.percent ? "percent" : "money" }, set: { extraUnit = $0 }),
                           options: [("percent", "%"), ("money", currencySymbol(spend.limit.currency))])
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
        let look = MenuBarImage.ExtraLook.style(saved: extraStyle, main: main)
        let number = MenuBarImage.ExtraLook.number(saved: extraNumber)
        let projectionOn = MenuBarImage.Projection(saved: extraProjection) == .on
        row("Show", help: "Your extra usage as its own $ item next to the 5h and 7d one. When at risk: only while it's "
            + "projected to run out before the monthly reset, or once it has (then it says \"out\" until the reset). "
            + "When used: from the first cent this month until the monthly reset (it stays at $0 until a limit runs out). "
            + "Always: also at $0.") {
            ModeSwitch(mode: Binding(get: { show.rawValue }, set: { extraShow = $0 }),
                       options: MenuBarImage.ExtraShow.allCases.map { ($0.rawValue, $0.name) })
        }
        if show != .off {
            let empty = "Nothing would show for extra usage: turn on Number or Projection first"
            row("Indicator", help: "Same: as the 5h and 7d item. Or its own: Bar, Circle, Dot, Gauge or Off (the number alone).") {
                ModeSwitch(mode: Binding(get: { extraStyle == "same" ? "same" : look.rawValue }, set: { extraStyle = $0 }),
                           options: MenuBarImage.ExtraLook.styles,
                           disabled: number == "off" && !projectionOn
                               ? Dictionary(uniqueKeysWithValues: (["dots", "text"] + (main.needsText ? ["same"] : [])).map { ($0, empty) }) : [:])
            }
            row("Number", help: "The share of its monthly limit (25%), the money ($12), or off (the bar or ring alone).") {
                ModeSwitch(mode: Binding(get: { number }, set: { extraNumber = $0 }),
                           options: MenuBarImage.ExtraLook.numbers,
                           disabled: look.needsText && !projectionOn ? ["off": "Nothing would show for extra usage: turn on Projection first"] : [:])
            }
            row("Counts", help: "Used: what's been spent ($60, 2%). Left: what's left of the monthly limit "
                + "($37 left, 75% left), the bar filling with what's left; its colour still follows what's used.") {
                ModeSwitch(mode: Binding(get: { extraCounts == "left" ? "left" : "used" }, set: { extraCounts = $0 }),
                           options: [("used", "Used"), ("left", "Left")])
            }
            row("Projection", help: "Where it's heading at the monthly reset, at the pace so far (→$16, →32%). "
                + "With Number off, in the number's place.") {
                ModeSwitch(mode: Binding(get: { projectionOn ? "on" : "off" }, set: { extraProjection = $0 }),
                           options: MenuBarImage.Projection.allCases.map { ($0.rawValue, $0.name) },
                           disabled: look.needsText && number == "off" ? ["off": "Nothing would show for extra usage: turn on Number first"] : [:])
            }
            row("When ahead", help: "Once it's 15+ points ahead of spending its monthly limit evenly over the month. "
                + "Extra usage only grows once a session or weekly limit runs out, so it's mostly far below that pace, then jumps. "
                + "+N: points ahead. time left: until the limit runs out at this pace. early: how long before the monthly reset that is.") {
                ModeSwitch(mode: Binding(get: { MenuBarImage.ExtraLook.ahead(saved: extraAhead) }, set: { extraAhead = $0 }),
                           options: [("off", "Off")] + MenuBarImage.AheadAs.allCases.map { ($0.rawValue, $0.name) })
            }
            if look == .bars || look == .compact {
                Toggle("Pace tick", isOn: $extraPace)
                    .help("A tick where it would be by now if its monthly limit were spent evenly over the month")
                    .toggleStyle(.checkbox).controlSize(.small).font(.system(size: 11))
                    .padding(.top, 1)
            }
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
                Button { settingsShown.toggle() } label: { Image(systemName: settingsShown ? "gearshape.fill" : "gearshape") }
                    .buttonStyle(.borderless)
                    .help(settingsShown ? "Hide the menu bar settings" : "Menu bar settings")
                if model.isLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .help("Refresh now")
                }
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
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(GeometryReader { g in Color.clear.preference(key: PanelHeightKey.self, value: g.size.height) })
        .onPreferenceChange(PanelHeightKey.self) { panelHeight = $0 }
        .onAppear { model.refreshIfStale() }
    }

    /// The settings' last row: open at login (or how it's opened) and Quit.
    private var appRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("Check for updates", isOn: $checkForUpdates)
                    .toggleStyle(.checkbox)
                    .onChange(of: checkForUpdates) { _, _ in Task { await updater.check() } }
                    .help("Once a day, ask GitHub for the latest version (nothing about you or your usage is sent). "
                          + "Off: the app talks only to api.anthropic.com.")
                Button("Check now") { Task { await updater.checkNow() } }
                    .disabled(updater.checking)
                    .help("Ask GitHub once for the latest version, now (also with the daily check off)")
                if updater.checking {
                    ProgressView().controlSize(.mini)
                } else if let result = updater.checkResult {
                    Text(result).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Toggle("Notify when signed out", isOn: $notifySignedOut)
                    .toggleStyle(.checkbox)
                    .help("A notification when Claude Code's login can't be renewed and you need to sign in again, "
                          + "with a Sign in… button. Once per sign-out.")
                if let note = Install.loginNote {
                    Text(note).foregroundStyle(.secondary)
                } else if !Install.byHomebrew {
                    Toggle("Open at login", isOn: $openAtLogin)
                        .toggleStyle(.checkbox)
                        .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.help("Quit Usage Meter (⌘Q)")
            }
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
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    VStack(alignment: .leading, spacing: 10) {
                        let windows = model.orderedWindows.filter { w in
                            model.snapshot.map { MenuBarImage.ModelWeekShow(saved: modelShow).shows(w, in: $0) } ?? true
                        }
                        ForEach(Array(windows.enumerated()), id: \.element.id) { i, w in
                            WindowRow(window: w,
                                      budgetOnly: model.snapshot?.hasOwnBudget ?? false, now: ctx.date,
                                      asOf: model.showingSaved ? model.snapshot?.capturedAt : nil,
                                      sameResetAs: i > 0 ? WindowRow.sameReset(w, above: windows[i - 1]) : nil,
                                      extra: model.snapshot?.extraAtFull(w, history: model.history))
                        }
                        HistoryChart(model: model, now: ctx.date)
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
    /// When saved numbers were fetched: the outlook projects from then (see `UsageWindow.outlook`).
    var asOf: Date? = nil
    /// The row above resets at the same time: "the week" (see `UsageWindow.popupLine`).
    var sameResetAs: String? = nil
    /// At 100%: whether extra usage carries on (see `UsageSnapshot.extraAtFull`), on a line of its own.
    var extra: ExtraAtFull? = nil
    /// "· 62% of time" after the line (a setting, off by default: the pace tick shows it).
    static let timeUsedKey = "popupShowsTimeUsed"
    @AppStorage(WindowRow.timeUsedKey) private var showTimeUsed = false

    /// "the week" (or "the session") when `w` resets within two minutes of the row above it, which is
    /// that window: Fable's week resets with the all-models week (04:59 and 05:00).
    static func sameReset(_ w: UsageWindow, above: UsageWindow) -> String? {
        guard let a = w.resetsAt, let b = above.resetsAt, abs(a.timeIntervalSince(b)) < 120 else { return nil }
        return above.key == "seven_day" ? "the week" : above.key == "five_hour" ? "the session" : nil
    }

    private var runsOut: Bool { window.projectedLimitAt(now: min(asOf ?? now, now)) != nil }

    /// The same colour as the menu bar (`UsageWindow.colour`): green, yellow from a projection of
    /// 80%, orange from 90%, red once reached, grey while it's too early to project.
    private var tint: Color {
        let colour = window.colour(now: now, asOf: asOf)
        return colour == .plain ? Color.secondary : Color(nsColor: MenuBarImage.color(colour))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(window.title(budgetOnly: budgetOnly)).font(.system(size: 11, weight: .semibold))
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
                Label(extra.line, systemImage: extra.blocks ? "exclamationmark.circle" : "dollarsign.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(extra.blocks ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(extra.blocks ? "Work stops until the limit resets."
                          : "Past a plan limit, Claude goes on at API prices, paid from extra usage up to its monthly limit.")
            }
        }
    }

    /// The amounts' line and the line below it, for one choice of what goes between the amounts.
    private func row(_ spend: Spend, between: [String], below: String, time: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            amounts(spend, between: between)
            outlookLine(below, time: time).frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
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
            (Text(line).foregroundStyle(runsOut ? Color.orange : Color.secondary)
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
        guard let f = window.forecast, let spend = window.spend else { return "" }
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
