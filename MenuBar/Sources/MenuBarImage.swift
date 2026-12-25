import AppKit

/// Draws the menu bar item with one of these indicators, with the same colour coding (none with Off):
/// - Bars: stacked "5h ▬▬ 8%" / "7d ▬▬ 60%" rows (one "$" row on an Enterprise/Team seat).
/// - Circle (saved as "compact"): rings with their numbers beside them. Pro/Max: the week outside (the weekly limit
///   with the most urgent colour, see UsageModel.compactRings) and the session inside;
///   Enterprise/Team: one ring for the budget.
/// - Dots: the text alone, with a small coloured dot before each row.
/// - Gauge (saved as "icon"): a gauge in the most urgent colour, its needle at the highest use, then the text.
/// - Off (saved as "text"): the text alone.
///
/// Colour coding (`UsageWindow.colour`), from where each limit lands at the reset: green below 80%,
/// yellow from 80%, orange from 90% (running out before the reset included), red once reached, and
/// plain (text colour) while it's too early to project. Text always stays in the text colour:
/// coloured 9 pt text is hard to read in the menu bar.
///
/// Options (checkboxes in the popup): the "5h"/"7d" labels, the % (or, for a budget, the amount
/// used), the pace tick (where usage
/// would be if spread evenly over the window), and, once well ahead, the points ahead ("+24"),
/// the time left until it runs out at that pace ("1.5d left"), or how long before the reset
/// that is ("3d early"). The projection at the reset ("→35%", "→140%") follows the number (under
/// it, beside a single bar or ring), or with Number off stands in its place. At 100% the time to the
/// reset takes the projection's column ("↻3h 5m"). Text sits in aligned columns (see Columns).
///
/// It can't be a template image, because those are single-colour. Instead it uses a
/// drawing handler with dynamic colours, which AppKit re-runs for the menu bar's
/// current appearance (light or dark, depending on the wallpaper).
enum MenuBarImage {
    struct Row {
        let label: String
        var percent: Double
        /// Where usage would be by now if spread evenly (the pace marker), when known.
        var expected: Double? = nil
        /// Its colour: from where it lands at the reset, red once reached (`Forecast.colour`).
        var colour: LimitColour = .plain
        /// Too early in the window to judge the pace (as the outlook says "Too early to project").
        var tooEarly = false
        /// The window's length, to allow minutes only for the 5 h session.
        var duration: TimeInterval? = nil
        /// How long until it runs out at the projected pace, when it runs out before the reset.
        var runsOutIn: TimeInterval? = nil
        /// How long before the reset it runs out at that pace (same condition).
        var runsOutEarly: TimeInterval? = nil
        /// How long until it resets, once it's at 100% (then "left" and "early" say this instead:
        /// "3h 5m to reset", or "↻3h 5m" in the projection's column).
        var resetsInWhenFull: TimeInterval? = nil
        /// The budget's amount used, in whole units ("$306"), shown instead of the % when chosen.
        var amount: String? = nil
        /// Where it's heading at the reset ("→35%", "→140%"), and on a $ limit as an amount ("→$530"),
        /// when there's a projection (see UsageWindow.menuBarProjection).
        var projectedPercent: String? = nil
        var projectedAmount: String? = nil
        /// Extra usage counted down from its limit (Left): `percent`, `expected`, the amount and the
        /// projections are what's left ("98% left", "$37 left", "→70% left"); the fill shows what's
        /// left, like a battery, and the colour still follows what's used.
        var countsDown = false
        /// A $ limit used up: "out" in the number's place (in red, as at 100%).
        var out = false
        /// The number says "used" too ("$12 used"), when "left" follows it (Also show: Left).
        var usedWord = false
        /// The projection after a pair or a fraction (Value + Projection), on the first line's right.
        var trailingAmount: String? = nil, trailingPercent: String? = nil
        /// Two amounts, each with its word ("29% used" over "71% left"): they say what they are, so no "$" label.
        var pairWords = false

        /// One limit's row: everything its colour and text need. Shared by the menu bar and the
        /// popup's bars, so both always show the same colour. `asOf`: when saved numbers were
        /// fetched, so the projection runs at the pace up to then, as the popup's outlook does.
        /// `left`: a $ limit counted down from its limit.
        init(_ w: UsageWindow, label: String, now: Date, asOf: Date? = nil, left: Bool = false) {
            self.label = label
            percent = w.percent
            expected = w.expectedPercent(now: now)
            let forecast = w.forecast(now: now, asOf: asOf)
            colour = forecast.colour
            tooEarly = forecast.paceUnknown
            duration = w.duration
            amount = w.spend?.used.wholeUnits
            out = w.spend != nil && w.isFull
            projectedPercent = w.menuBarProjection(forecast)
            projectedAmount = w.spend == nil ? nil : w.menuBarProjection(forecast, amount: true)
            if left, let spend = w.spend {
                countsDown = true
                percent = max(100 - w.percent, 0)
                expected = expected.map { 100 - $0 }
                amount = Money(minor: max(spend.limit.minor - spend.used.minor, 0), exponent: spend.limit.exponent,
                               currency: spend.limit.currency).wholeUnits + " left"
            }
            // A $ limit heading past its limit: when it runs out ("out 16 Dec"), not "→140%". The
            // projection is always what's spent by the reset, also when counting what's left.
            if w.spend != nil, let hit = forecast.runsOutAt {
                let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMM"
                projectedPercent = "out " + f.string(from: hit); projectedAmount = projectedPercent
            }
            if forecast.state == .full {
                resetsInWhenFull = w.resetsAt.map { max($0.timeIntervalSince(now), 0) }
            } else if let hit = forecast.runsOutAt {
                runsOutIn = max(hit.timeIntervalSince(now), 0)
                runsOutEarly = w.resetsAt.map { max($0.timeIntervalSince(hit), 0) }
            }
        }

        /// Points ahead of the pace marker, when the pace can be judged.
        var lead: Int? {
            guard !tooEarly, let expected else { return nil }
            return countsDown ? PaceLead.points(used: 100 - percent, expected: 100 - expected)
                              : PaceLead.points(used: percent, expected: expected)
        }
    }

    /// Settings saved by earlier versions, brought up to date at every start, in this order.
    static func migrate(_ d: UserDefaults) {
        // Read first: `ExtraLook.migrate` saves the default Number, which nobody chose.
        let numberChosen = [ExtraLook.numberKey, Options.Key.budgetAs].contains { d.object(forKey: $0) != nil }
        ExtraShow.migrate(d)
        ExtraLook.migrate(d)
        ExtraPreset.migrate(d, numberChosen: numberChosen)
        ExtraValue.migrate(d)
    }

    /// The Indicator setting: Bars, Circle (rings; saved as "compact", its earlier name), Dots (text
    /// with a pace dot), Gauge (saved as "icon"; a gauge in the pace colour) or Off (the text alone;
    /// saved as "text").
    enum Style: String, CaseIterable {
        case bars, compact, dots, icon, text
        static let key = "menuBarStyle"
        var name: String { name(single: false) }
        /// `single`: one limit (an Enterprise/Team budget), so "Bar" and "Dot".
        func name(single: Bool) -> String {
            switch self {
            case .bars: return single ? "Bar" : "Bars"
            case .compact: return "Circle"
            case .dots: return single ? "Dot" : "Dots"
            case .icon: return "Gauge"
            case .text: return "Off"
            }
        }
        /// Text only: the item needs a number or projection, or it would be empty.
        var needsText: Bool { self == .dots || self == .text }
        /// A saved style that no longer exists reads as the closest one: the removed Sparkle ("splash",
        /// a glyph in the pace colour) as Gauge, the short-lived "pace" as Bars.
        init(saved: String) { self = saved == "splash" ? .icon : Style(rawValue: saved) ?? .bars }
    }

    /// Colour: the bars and rings show each limit's colour (green, yellow, orange, red). Mono: they're
    /// drawn in the menu bar's text colour, like the numbers, so the item looks like the system's own.
    /// Alerts: Mono while green, the colour from yellow up.
    enum Palette: String, CaseIterable {
        case colour, alerts, mono
        var name: String {
            switch self {
            case .colour: return "Colour"
            case .alerts: return "Alerts"
            case .mono: return "Mono"
            }
        }
        init(saved: String) { self = Palette(rawValue: saved) ?? .colour }
    }

    /// For a $ budget: its number as the % of the budget used, or the amount used ("$306").
    enum BudgetAs: String, CaseIterable {
        case percent, amount
        var name: String { self == .percent ? "%" : "Amount" }
        init(saved: String) { self = BudgetAs(rawValue: saved) ?? .percent }
    }

    /// Settings → Usage in menu bar: ready-made looks, each one click for Indicator, Number, Projection
    /// and Labels (Colours, Limits, When ahead and the pace tick stay as set). Shown as live previews.
    enum UsageLook: String, CaseIterable {
        case minimal, bars, rings, gauge, numbers, projectionDot
        var name: String {
            switch self {
            case .minimal: "Minimal"; case .bars: "Bars"; case .rings: "Rings + projection"; case .gauge: "Gauge"
            case .numbers: "Numbers"; case .projectionDot: "Projection + alert dot"
            }
        }
        var style: Style {
            switch self { case .minimal, .projectionDot: .dots; case .bars: .bars; case .rings: .compact; case .gauge: .icon; case .numbers: .text }
        }
        /// The number; off only for Projection + alert dot, where the projection takes its place.
        var percent: Bool { self != .projectionDot }
        var projection: Bool { self == .rings || self == .projectionDot }
        var labels: Bool { self != .minimal && self != .projectionDot }
        /// Colours a look needs: a dot only when ahead is Alerts. nil: leaves Colours as set.
        var palette: Palette? { self == .projectionDot ? .alerts : nil }
        /// The look these settings make, or nil (Custom). `budget`: no labels to compare.
        static func matching(style: Style, percent: Bool, projection: Bool, labels: Bool, budget: Bool, palette: Palette = .colour) -> UsageLook? {
            allCases.first { $0.style == style && $0.percent == percent && $0.projection == projection
                && (budget || $0.labels == labels) && ($0.palette == nil || $0.palette == palette) }
        }
    }

    /// Settings → Extra usage → Value: what its item's text shows. Saved as before, in Counts (which
    /// comes first), Number (on or off) and Also show ("other": the second count, "limit": the fraction).
    enum ExtraValue: String, CaseIterable {
        case used, left, usedLeft, leftUsed, fraction, none
        var name: String {
            switch self {
            case .used: "Used"; case .left: "Left"; case .usedLeft: "Used · left"; case .leftUsed: "Left · used"
            case .fraction: "Fraction"; case .none: "None"
            }
        }
        var counts: String { self == .left || self == .leftUsed ? "left" : "used" }
        var also: String { self == .usedLeft || self == .leftUsed ? "other" : self == .fraction ? "limit" : "off" }
        var numberOn: Bool { self != .none }
        static func from(counts: String, numberOn: Bool, also: String) -> ExtraValue {
            guard numberOn else { return .none }
            switch also {
            case "other": return counts == "left" ? .leftUsed : .usedLeft
            case "limit": return .fraction
            default: return counts == "left" ? .left : .used
            }
        }
        /// Projection On, its own switch since 0.2.5 (before, one of Also show's choices).
        static let projectionKey = "menuBarExtraProjectionOn"
        static func migrate(_ d: UserDefaults) {
            guard d.object(forKey: projectionKey) == nil else { return }
            let on = d.string(forKey: ExtraLook.projectionKey) == "on"
            d.set(on, forKey: projectionKey)
            if on { d.set("off", forKey: ExtraLook.projectionKey) }
        }
    }

    /// Settings → Extra usage: ready-made looks for its item: Show, Indicator, Number on and Also show.
    enum ExtraPreset: String, CaseIterable {
        case amount, usedLeft, leftUsed, fraction, ring, projection, atRisk, off
        var name: String {
            switch self {
            case .amount: "Number"; case .usedLeft: "Used · left"; case .leftUsed: "Left · used"; case .fraction: "Fraction"; case .ring: "Ring"
            case .projection: "With projection"; case .atRisk: "When at risk"; case .off: "Off"
            }
        }
        var value: ExtraValue {
            switch self {
            case .usedLeft: .usedLeft; case .leftUsed: .leftUsed; case .fraction: .fraction; default: .used
            }
        }
        var show: ExtraShow { self == .off ? .off : self == .atRisk ? .risk : .used }
        var style: String { self == .ring ? Style.compact.rawValue : Style.text.rawValue }
        var projectionOn: Bool { self == .projection }
        static func matching(show: ExtraShow, style: String, value: ExtraValue, projectionOn: Bool) -> ExtraPreset? {
            if show == .off { return .off }
            return allCases.first { $0 != .off && ($0.show == .risk) == (show == .risk) && $0.style == style
                && $0.value == value && $0.projectionOn == projectionOn }
        }
        /// The name for settings no look makes: what it shows, then its extras ("Fraction · Bar · projection").
        static func describe(show: ExtraShow, style: String, main: Style, value: ExtraValue, projectionOn: Bool) -> String {
            if show == .off { return "Off" }
            let indicator = ExtraLook.style(saved: style, main: main)
            return ([value.name] + (indicator == .text ? [] : [indicator.name(single: true)])
                    + (projectionOn ? ["projection"] : []) + (show == .risk ? ["at risk"] : [])).joined(separator: " · ")
        }
        /// Counts and Unit are one setting for the menu bar item and the chart since 0.2.5: before, the
        /// chart had its own. The menu bar's win (a Number set to Amount makes the chart $ too), but a
        /// Number never chosen leaves the chart's unit as it is: unset, $ on its own chart.
        static let sharedKey = "extraSharedChoices"
        static func migrate(_ d: UserDefaults, numberChosen: Bool = true) {
            guard !d.bool(forKey: sharedKey) else { return }
            d.set(true, forKey: sharedKey)
            if let counts = d.string(forKey: ExtraShow.countsKey) { d.set(counts, forKey: "extraUsageShows") }
            if numberChosen, let number = d.string(forKey: ExtraLook.numberKey), number != "off" {
                d.set(number == "amount" ? "money" : "percent", forKey: "extraUsageUnit")
            }
        }
    }

    /// Settings → Bars and graphs → Fable (a model's own weekly limit): its bar in the popup and its
    /// line in the 5h/7d chart, Always, When used (above 0%; the line: used in the period shown) or Off.
    /// Also without a 7 d week (a session and Fable): its reset still sets the chart's week there.
    enum ModelWeekShow: String, CaseIterable {
        case always, used, off
        static let key = "modelWeeksShow"
        var name: String { self == .always ? "Always" : self == .used ? "When used" : "Off" }
        init(saved: String) { self = ModelWeekShow(rawValue: saved) ?? .used }
        /// Whether `w` gets its popup bar; every window but a model's week always does.
        func shows(_ w: UsageWindow) -> Bool {
            guard w.key.hasPrefix("seven_day_") else { return true }
            return self == .always || (self == .used && w.percent > 0)
        }
    }

    /// Settings → Bars and graphs → Lines: which lines the popup's graphs draw, all by default. Saved as
    /// the hidden ones, so a line added later shows. The bars above the graphs don't change.
    enum GraphLine: String, CaseIterable {
        case session = "five_hour", week = "seven_day", model, extra = "extra_usage"
        static let key = "chartHiddenLines"
        /// The line a recorded limit draws ("seven_day_fable": a model's own week).
        static func of(_ limit: String) -> GraphLine? {
            GraphLine(rawValue: limit) ?? (limit.hasPrefix("seven_day_") ? .model : nil)
        }
        static func hidden(saved: String) -> Set<GraphLine> {
            Set(saved.split(separator: ",").compactMap { GraphLine(rawValue: String($0)) })
        }
        /// What to save once `line` is switched on or off.
        static func saved(_ old: String, _ line: GraphLine, on: Bool) -> String {
            var h = hidden(saved: old)
            if on { h.remove(line) } else { h.insert(line) }
            return allCases.filter(h.contains).map(\.rawValue).joined(separator: ",")
        }
        /// What to save after a click on `line` in a legend naming `among`. Nil for the last one showing
        /// there: without it the graph would go, and its legend with it.
        static func clicked(_ old: String, _ line: GraphLine, among: [GraphLine]) -> String? {
            let off = hidden(saved: old)
            if off.contains(line) { return saved(old, line, on: true) }
            return among.contains { $0 != line && !off.contains($0) } ? saved(old, line, on: false) : nil
        }
        /// The long view draws one weekly line, whichever of those offered was chosen there; the switches
        /// above are the other views'.
        static let longKey = "chartLongLine"
        static func long(saved: String, offered: [GraphLine]) -> GraphLine? {
            offered.first { $0.rawValue == saved } ?? offered.first
        }
    }

    /// Extra usage in the menu bar: Off, When at risk (projected to run out before the monthly
    /// reset, or run out), When used (from the first cent this month until the monthly reset; it's
    /// $0 until a limit runs out) or Always.
    enum ExtraShow: String, CaseIterable {
        case off, risk, used, always
        static let key = "menuBarExtraShow", countsKey = "menuBarExtraCounts"
        var name: String {
            switch self { case .off: "Off"; case .risk: "When at risk"; case .used: "When used"; case .always: "Always" }
        }
        init(saved: String) { self = ExtraShow(rawValue: saved) ?? .used }
        /// `asOf`: when saved numbers were fetched; at risk at the pace up to then, as in the popup.
        func shows(_ w: UsageWindow?, now: Date = Date(), asOf: Date? = nil) -> Bool {
            guard let w else { return false }
            switch self {
            case .off: return false
            case .always: return true
            case .used: return (w.spend?.used.minor ?? 0) > 0
            case .risk: return w.isFull || w.forecast(now: now, asOf: asOf).runsOutAt != nil
            }
        }
        /// Before 0.2 it was on or off (`menuBarShowExtra`): on becomes Always, a chosen Off stays
        /// Off, and never set gets When used.
        static func migrate(_ d: UserDefaults) {
            guard d.object(forKey: key) == nil, let old = d.object(forKey: Options.Key.extra) as? Bool else { return }
            d.set(old ? ExtraShow.always.rawValue : ExtraShow.off.rawValue, forKey: key)
        }
    }

    /// The extra usage item's own look (Pro/Max), set apart from the limits' item: its Indicator
    /// ("same" follows the limits'), its number (%, the amount or off), Projection, When ahead and
    /// pace tick. Colours and Labels stay shared, so the two items still read as one.
    enum ExtraLook {
        static let styleKey = "menuBarExtraStyle", numberKey = "menuBarExtraNumber", projectionKey = "menuBarExtraProjection"
        /// When ahead: "off" or an `AheadAs`; the pace tick: on or off.
        static let aheadKey = "menuBarExtraAhead", paceKey = "menuBarExtraPace"
        /// The Indicator choices: Same, then the limits' own.
        static var styles: [(String, String)] { [("same", "Same")] + Style.allCases.map { ($0.rawValue, $0.name(single: true)) } }
        static var numbers: [(String, String)] { BudgetAs.allCases.map { ($0.rawValue, $0.name) } + [("off", "Off")] }
        static func style(saved: String, main: Style) -> Style { saved == "same" || saved.isEmpty ? main : Style(saved: saved) }
        static func number(saved: String) -> String { saved == "off" ? "off" : BudgetAs(saved: saved).rawValue }
        static func ahead(saved: String) -> String { saved == "off" ? "off" : AheadAs(saved: saved).rawValue }
        /// The limits' options with the extra item's number, projection, When ahead and pace tick.
        /// Also show, after the number (saved under the projection's key): "off", "on" (the projection)
        /// or "other" (Left with Counts Used, Used with Counts Left), in the projection's place.
        static func also(saved: String) -> String { saved == "other" || saved == "limit" ? saved : Projection(saved: saved).rawValue }
        /// The extra item's own Labels: "words" ("$" and "used" / "left") or "off" (amounts alone).
        static let labelsKey = "menuBarExtraLabels"
        /// Used up: what the item shows once its monthly limit is spent: "out", "zero" ("$0") or "dash" ("$–").
        static let usedUpKey = "menuBarExtraUsedUp"
        static func usedUp(saved: String) -> String { saved == "zero" || saved == "dash" ? saved : "out" }
        static func options(_ main: Options, number: String, projection: String, ahead: String, pace: Bool, labels: String? = nil,
                            projectionOn: Bool = false, usedUp: String = "out") -> Options {
            var o = main
            if let labels { o.labels = labels != "off" }
            o.usedUp = Self.usedUp(saved: usedUp)
            defer { if projectionOn { o.projection = .on } }
            o.percent = Self.number(saved: number) != "off"
            o.budgetAs = BudgetAs(saved: number)
            o.projection = Self.also(saved: projection) == "off" ? .off : .on
            o.ahead = Self.ahead(saved: ahead) != "off"
            o.aheadAs = AheadAs(saved: ahead)
            o.pace = pace
            return o
        }
        /// Before it had them, the extra usage item followed the limits' Number (Off hid its number too),
        /// took "Extra as" from the budget's `menuBarBudgetAs`, and followed their Projection (until 0.2.1),
        /// When ahead and pace tick (until 0.2.2): each copied once, so nothing changes on the update.
        static func migrate(_ d: UserDefaults) {
            func bool(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
            if d.object(forKey: numberKey) == nil {
                d.set(bool(Options.Key.percent) ? BudgetAs(saved: d.string(forKey: Options.Key.budgetAs) ?? "").rawValue : "off",
                      forKey: numberKey)
            }
            if d.object(forKey: projectionKey) == nil {
                d.set(Projection(saved: d.string(forKey: Options.Key.projection) ?? "").rawValue, forKey: projectionKey)
            }
            if d.object(forKey: aheadKey) == nil {
                d.set(bool(Options.Key.ahead) ? AheadAs(saved: d.string(forKey: Options.Key.aheadAs) ?? "").rawValue : "off",
                      forKey: aheadKey)
            }
            if d.object(forKey: paceKey) == nil { d.set(bool(Options.Key.pace), forKey: paceKey) }
        }
    }

    /// Pro/Max: which limits the menu bar shows (the popup and graph always show all of them).
    /// A chosen limit the account doesn't have falls back to what it has.
    enum Limits: String, CaseIterable {
        case both, session, week
        var name: String {
            switch self {
            case .both: return "Both"
            case .session: return "5h"
            case .week: return "7d"
            }
        }
        init(saved: String) { self = Limits(rawValue: saved) ?? .both }

        /// The rows (or rings) to draw: the chosen one alone, or all when it isn't there.
        func pick(_ rows: [Row]) -> [Row] {
            let label: String? = self == .session ? "5h" : self == .week ? "7d" : nil
            guard let label, rows.contains(where: { $0.label == label }) else { return rows }
            return rows.filter { $0.label == label }
        }
    }

    /// What to show besides the bars or rings. Each is a checkbox in the popup.
    struct Options {
        var labels = true, percent = true, pace = true, ahead = true
        var aheadAs = AheadAs.points
        var palette = Palette.colour
        var budgetAs = BudgetAs.percent
        /// Pro/Max: the extra usage as its own $ item beside the 5h/7d one (now: ExtraShow says when).
        var extra = false
        var limits = Limits.both
        var projection = Projection.off
        /// The numbers are old (signed out of Claude Code, or no fetch has worked for a while): no pace
        /// colours, the item faded, and in Dots a red dot in place of the pace dots (see `item`).
        var stale = false
        /// What a used-up $ limit shows in the number's place: "out", "zero" ("$0") or "dash" ("$–").
        /// The extra usage item's Used up setting; any other item says "out".
        var usedUp = "out"
        enum Key {
            static let labels = "menuBarShowLabels", percent = "menuBarShowPercent"
            static let pace = "menuBarShowPace", ahead = "menuBarShowAhead", aheadAs = "menuBarAheadAs"
            static let palette = "menuBarPalette", budgetAs = "menuBarBudgetAs", extra = "menuBarShowExtra"
            static let limits = "menuBarLimits", projection = "menuBarProjection"
        }
    }

    /// Where each limit is heading at its reset. On: after the number (under it, beside a single
    /// bar or ring); with Number off, in its place, and the plain number until there is a projection.
    enum Projection: String, CaseIterable {
        case off, on
        var name: String { rawValue.capitalized }
        /// 0.1.14 saved "instead" or "beside": both read as On.
        init(saved: String) { self = saved == "off" || saved.isEmpty ? .off : .on }
    }

    /// How "well ahead" is shown: points ahead of pace ("+24"), the time until it runs out at
    /// this pace ("1.5d left"), or how long before the reset that is ("3d early").
    enum AheadAs: String, CaseIterable {
        case points, left, early
        var name: String {
            switch self {
            case .points: return "+N"
            case .left: return "time left"
            case .early: return "early"
            }
        }
        /// A saved choice that no longer exists (the short-lived "+time") reads as points.
        init(saved: String) { self = AheadAs(rawValue: saved) ?? .points }
    }

    /// The bar's or ring's fill: its colour, the text colour in Mono, and in Alerts its colour only
    /// from yellow up (heading for 80% or more, or reached).
    static func fillColor(_ row: Row, _ o: Options) -> NSColor {
        if o.stale { return .secondaryLabelColor }   // old numbers have no pace worth colouring
        switch o.palette {
        case .colour: return color(row.colour)
        case .mono: return .labelColor
        case .alerts: return alerts(row) ? color(row.colour) : .labelColor
        }
    }

    /// Alerts colours a limit only from yellow up.
    static func alerts(_ row: Row) -> Bool { row.colour >= .yellow }

    static func color(_ colour: LimitColour) -> NSColor {
        switch colour {
        case .plain: return .labelColor
        case .green: return .systemGreen
        case .yellow: return .systemYellow
        case .orange: return brightOrange
        // Red only once a limit is reached; the bar is full and the number says 100% too.
        case .red: return brightRed
        }
    }

    /// Orange and red as dark mode draws them (the orange "Runs out …" uses in the popup), on any menu
    /// bar: the menu bar may draw the icon with the light variants, which are deeper and get lost on
    /// a dark or tinted menu bar. The bright ones stay at 3:1 or more on white and on black.
    private static let brightOrange = darkVariant(.systemOrange)
    private static let brightRed = darkVariant(.systemRed)
    private static func darkVariant(_ color: NSColor) -> NSColor {
        var c = color
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            c = color.usingColorSpace(.sRGB) ?? c
        }
        return c
    }

    /// Clears what's under `draw` (the bar or ring and its fill), so the pace tick drawn after
    /// it has a transparent gap on each side and shows on any fill, even one in the tick's colour.
    private static func knockOut(_ draw: () -> Void) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.saveGraphicsState()
        ctx.compositingOperation = .clear
        draw()
        ctx.restoreGraphicsState()
    }

    /// The text beside a bar or ring, as cells: the label, the %, the projection ("→35%"), and how
    /// far ahead once well ahead ("+24", "1.5d left", or "3d early"). Empty when not shown.
    /// A budget's amount instead of its %, when chosen.
    private static func showsAmount(_ row: Row, _ o: Options) -> Bool { o.budgetAs == .amount && row.amount != nil }

    /// The amount carries its currency, so the "$" label beside it would only repeat it.
    private static func showsLabel(_ row: Row, _ o: Options) -> Bool {
        o.labels && !row.pairWords && !((o.percent || o.projection == .on) && showsAmount(row, o))
    }

    /// The projection as shown, in the number's unit; empty when off or there's none.
    private static func projection(_ row: Row, _ o: Options) -> String {
        guard o.projection != .off else { return "" }
        return (showsAmount(row, o) ? row.projectedAmount : row.projectedPercent) ?? ""
    }

    static func cells(_ row: Row, _ o: Options, label: Bool) -> [String] {
        var ahead = "", reset = ""
        let minutes = (row.duration ?? 0) <= 5 * 3600     // minutes only for the 5 h session
        if row.out {
            // Used up: "out" says it all; nothing is ahead of anything any more.
        } else if o.projection != .off, let t = showsAmount(row, o) ? row.trailingAmount : row.trailingPercent {
            ahead = t   // a projection beside a pair or a fraction takes When ahead's place
        } else if o.ahead, o.aheadAs != .points, let wait = row.resetsInWhenFull {
            // At 100% there's no time left to count down: how long until it resets instead. The
            // reset time is known, so the session gets hours and minutes ("1h 10m"), not a rounded hour.
            let time = minutes ? hoursMinutes(wait) : span(wait)
            // A full limit has no projection: beside the number, its column would stay empty while the
            // other limit's holds it open, so the time goes there ("↻3h 5m" over "→70%").
            if o.projection == .on, o.percent { reset = resetMark + time } else { ahead = time + " to reset" }
        } else if o.ahead, let lead = row.lead, PaceLead.wellAhead <= lead {
            switch o.aheadAs {
            case .points: ahead = "+\(lead)"    // percentage points ahead; no unit, to keep it short
            case .left: ahead = row.runsOutIn.map { span($0, minutes: minutes) + " left" } ?? ""
            case .early: ahead = row.runsOutEarly.map { span($0, minutes: minutes) + " early" } ?? ""
            }
        }
        // Used up, by the Used up setting: "out", or "$0" / "$–" for an amount; a % says it already
        // ("100%", or "0%" left).
        let wordless = row.out && o.usedUp != "out"
        let raw = wordless && showsAmount(row, o) ? row.amount!.prefix { !$0.isNumber } + (o.usedUp == "zero" ? "0" : "–")
            : row.out && !wordless ? "out" : showsAmount(row, o) ? row.amount! + (row.usedWord ? " used" : "")
            : "\(Int(row.percent.rounded()))%" + (row.countsDown ? " left" : row.usedWord ? " used" : "")
        let number = marked(raw, labels: o.labels)
        let labelCell = label && showsLabel(row, o) ? row.label : ""
        let projected = marked(projection(row, o), labels: o.labels)
        // Number off: the projection in the number's own column, and the plain number until there
        // is one, so rows line up and the item never goes without text early in a window.
        if o.projection == .on, !o.percent { return [labelCell, projected.isEmpty ? number : projected, "", ahead] }
        return [labelCell, o.percent ? number : "", reset.isEmpty ? projected : reset, ahead]
    }

    /// Without labels, "used" and "left" go too: the amounts alone ("$12 used" → "$12").
    static func marked(_ s: String, labels: Bool) -> String {
        guard !labels else { return s }
        if s.hasSuffix(" used") || s.hasSuffix(" left") { return String(s.dropLast(5)) }
        if s.hasSuffix(" limit") { return String(s.dropLast(6)) }
        return s
    }

    /// Two amounts stacked in the number's column ("$14 used" over "$35 left"): aligned on the left,
    /// so the "$" signs line up, not the ends of the words. A fraction ("$12" over "$50", the limit
    /// under its hairline) is right-aligned instead, like the % column of the 5h/7d item.
    static func stackedMoney(_ rows: [[String]]) -> Bool {
        rows.count == 2 && rows[1].first == "" && !rows[1][1].hasPrefix(overLine) && rows.allSatisfy { r in
            r.count > 1 && (r[1].contains("$") || r[1].hasSuffix(" used") || r[1].hasSuffix(" left") || r[1].hasSuffix(" limit"))
        }
    }

    /// Marks the time until a full limit resets, in the projection's column.
    static let resetMark = "↻"

    /// Which columns are left-aligned: the labels, two stacked amounts, and the projections while one
    /// is a time to the reset, so "→" sits under "↻" right after the numbers.
    static func leftAligned(_ rows: [[String]]) -> [Bool] {
        [true, stackedMoney(rows), rows.contains { $0[2].hasPrefix(resetMark) }, false]
    }

    /// Marks a cell drawn with a hairline above it: the limit under the amount, a real fraction.
    static let overLine = "\u{2063}"

    /// One bar or ring with its number and the projection beside it: the projection on a second line
    /// under the number, stacked like two rows, since one row has no room for both (a ring's single
    /// line is larger). Anything else keeps one line per bar or ring.
    private static func lines(_ cells: [[String]], _ o: Options) -> [[String]] {
        guard cells.count == 1, o.projection == .on, let c = cells.first, !c[1].isEmpty, !c[2].isEmpty else { return cells }
        return [[c[0], c[1], "", c[3]], ["", c[2], "", ""]]
    }

    /// Rounded, since it's an estimate: half days from a day on ("1d", "1.5d", "3d"), whole hours
    /// under a day ("5h"), and, only for the 5 h session (`minutes`), 5 minutes under an hour ("45m").
    /// "40m", "1h 10m", "3h": to 5 minutes, for a known time.
    static func hoursMinutes(_ s: TimeInterval) -> String {
        let m = max(5, Int((s / 300).rounded()) * 5)
        return m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    static func span(_ s: TimeInterval, minutes allowMinutes: Bool = false) -> String {
        let minutes = s / 60
        if minutes < 57.5 {
            return allowMinutes ? "\(max(5, Int((minutes / 5).rounded()) * 5))m" : "1h"
        }
        let hours = minutes / 60
        if hours < 23.5 { return "\(Int(hours.rounded()))h" }
        let halves = max(2, Int((hours / 12).rounded()))
        return halves % 2 == 0 ? "\(halves / 2)d" : "\(halves / 2).5d"
    }

    /// Text beside the bars or rings in aligned columns: labels left-aligned, numbers
    /// right-aligned, so "22%" sits under "50%" even when only one row also has "+24".
    /// Columns empty in every row take no space.
    ///
    /// The % column uses fixed-width digits, so it doesn't wiggle as numbers change; the last
    /// column ("+24", "1.5d left") uses ordinary ones, where a fixed-width "1" would sit far from
    /// the "." and, with its foot, look bigger than the digits around it.
    private struct Columns {
        let rows: [[NSString]]
        let widths: [CGFloat]
        let leftAligned: [Bool]
        let fonts: [NSFont]
        static let gap: CGFloat = 3

        init(_ cells: [[String]], leftAligned: [Bool], fonts: [NSFont]) {
            let used = (0..<(cells.first?.count ?? 0)).filter { c in cells.contains { !$0[c].isEmpty } }
            rows = cells.map { r in used.map { r[$0] as NSString } }
            widths = used.map { c in
                ceil(cells.map { ($0[c] as NSString).size(withAttributes: [.font: fonts[c]]).width }.max() ?? 0)
            }
            self.leftAligned = used.map { leftAligned[$0] }
            self.fonts = used.map { fonts[$0] }
        }

        /// Fonts for the label, %, projection and ahead columns at `size`.
        static func fonts(size: CGFloat, weight: NSFont.Weight = .semibold) -> [NSFont] {
            let fixed = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            return [fixed, fixed, fixed, NSFont.systemFont(ofSize: size, weight: weight)]
        }

        var width: CGFloat { widths.isEmpty ? 0 : widths.reduce(0, +) + Self.gap * CGFloat(widths.count - 1) }

        func draw(row i: Int, x: CGFloat, y: CGFloat, color: NSColor) {
            var left = x
            for (c, text) in rows[i].enumerated() {
                let attrs: [NSAttributedString.Key: Any] = [.font: fonts[c], .foregroundColor: color]
                let w = text.size(withAttributes: attrs).width
                let x0 = leftAligned[c] ? left : left + widths[c] - w
                if (text as String).hasPrefix(MenuBarImage.overLine) {
                    let shown = String((text as String).dropFirst()) as NSString
                    let sw = shown.size(withAttributes: attrs).width
                    shown.draw(at: NSPoint(x: leftAligned[c] ? left : left + widths[c] - sw, y: y), withAttributes: attrs)
                    color.withAlphaComponent(0.7).setFill()
                    NSRect(x: leftAligned[c] ? left : left + widths[c] - sw, y: y + fonts[c].ascender - fonts[c].descender - 0.5,
                           width: sw, height: 1).fill()
                } else {
                    text.draw(at: NSPoint(x: x0, y: y), withAttributes: attrs)
                }
                left += widths[c] + Self.gap
            }
        }
    }

    /// The unfilled part of a bar or ring: faint, so the coloured fill stands out against the
    /// menu bar instead of a light grey track (orange on light grey has little contrast).
    /// Looked up at draw time: the alpha copy follows the appearance being drawn (light or dark
    /// menu bar) only when made inside the drawing handler.
    private static var trackColor: NSColor { NSColor.labelColor.withAlphaComponent(0.15) }

    private static let height: CGFloat = 18
    private static let rowHeight: CGFloat = 9
    private static let barWidth: CGFloat = 26
    private static let barHeight: CGFloat = 4

    static func make(rows: [Row], options o: Options = Options()) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
        let measure: [NSAttributedString.Key: Any] = [.font: font]
        let labelled = rows.filter { showsLabel($0, o) }
        let labelWidth = ceil(labelled.map { ($0.label as NSString).size(withAttributes: measure).width }.max() ?? 0)
        let barX = labelled.isEmpty ? 0 : labelWidth + 3
        let textRows = lines(rows.map { cells($0, o, label: false) }, o)
        let columns = Columns(textRows, leftAligned: Self.leftAligned(textRows), fonts: Columns.fonts(size: font.pointSize))
        let textX = barX + barWidth + 3
        let size = NSSize(width: columns.width > 0 ? textX + columns.width : barX + barWidth, height: height)
        let firstRowBottom = (height + rowHeight * CGFloat(rows.count)) / 2 - rowHeight
        let firstTextBottom = (height + rowHeight * CGFloat(textRows.count)) / 2 - rowHeight

        return NSImage(size: size, flipped: false) { _ in
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            let textHeight = ("0" as NSString).size(withAttributes: attrs).height
            for (i, row) in rows.enumerated() {
                let y = firstRowBottom - CGFloat(i) * rowHeight
                let textY = y + (rowHeight - textHeight) / 2
                if showsLabel(row, o) { (row.label as NSString).draw(at: NSPoint(x: 0, y: textY), withAttributes: attrs) }

                let track = NSRect(x: barX, y: y + (rowHeight - barHeight) / 2, width: barWidth, height: barHeight)
                trackColor.setFill()
                NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()

                if row.percent > 0 {
                    var fill = track
                    fill.size.width = max(barHeight, barWidth * min(row.percent, 100) / 100)
                    fillColor(row, o).setFill()
                    NSBezierPath(roundedRect: fill, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
                }
                if o.pace, let expected = row.expected {
                    let x = barX + barWidth * min(max(expected, 0), 100) / 100
                    let tickX = min(max(x - 0.5, barX), barX + barWidth - 1)
                    knockOut { NSRect(x: tickX - 1, y: track.minY, width: 3, height: track.height).fill() }
                    NSColor.labelColor.setFill()
                    NSRect(x: tickX, y: y + 1, width: 1, height: rowHeight - 2).fill()
                }
            }
            // Usually one line per bar; a single bar with the projection beside it has two.
            for i in textRows.indices {
                let y = firstTextBottom - CGFloat(i) * rowHeight + (rowHeight - textHeight) / 2
                columns.draw(row: i, x: textX, y: y, color: .labelColor)
            }
            return true
        }
    }

    /// The item for the chosen style, with Pro/Max extra usage (`extra`) as a second item beside
    /// it: there's no room for a third row in the menu bar's height. The extra item has its own
    /// `extraStyle` and `extraOptions` (see ExtraLook), the limits' by default.
    static func item(style: Style, rows: [Row], rings: [Row], extra: Row?, options o: Options,
                     extraStyle: Style? = nil, extraOptions: Options? = nil) -> NSImage? {
        let (rows, rings) = (o.limits.pick(rows), o.limits.pick(rings))
        let paceDots = style == .dots && !o.stale   // stale: one red dot instead (below)
        let main = style == .compact && !rings.isEmpty ? makeCompact(rings: rings, options: o)
            : (style == .dots || style == .text) && !rows.isEmpty ? makeDots(rows: rows, options: o, dots: paceDots)
            : style == .icon && !rows.isEmpty ? makeDots(rows: rows, options: o, dots: false, gauge: true)
            : !rows.isEmpty ? make(rows: rows, options: o) : nil
        guard let main else { return nil }
        let whole: NSImage
        let (es, eo) = (extraStyle ?? style, extraOptions ?? o)
        // No number and no projection: Dot is the dot alone (nothing while it has no colour to show),
        // and Off would be an empty item, so it's left out.
        let noText = es.needsText && !eo.percent && eo.projection == .off
        if o.extra, let extra, noText {
            whole = es == .dots ? loneDotColor(extra, eo).map { beside(main, loneDot($0)) } ?? main : main
        } else if o.extra, let extra {
            let extraItem = es == .compact ? makeCompact(rings: [extra], options: eo)
                : es == .dots || es == .text || es == .icon
                    ? makeDots(rows: [extra], options: eo, dots: es == .dots && !o.stale, gauge: es == .icon)
                : make(rows: [extra], options: eo)
            whole = beside(main, extraItem)
        } else {
            whole = main
        }
        // Old numbers: faded (with grey fills, see `fillColor`). Dots, whose dots would otherwise just
        // vanish, gets a red dot in their place, the one thing in the item at full strength. Off has
        // no graphic at all, so it's only greyed out.
        guard o.stale else { return whole }
        return style == .dots ? warningDot(before: faded(whole)) : faded(whole)
    }

    /// The dot alone's colour: as the Dots style's, but in Mono the text colour (without a number it's all
    /// there is), and grey for old numbers. nil in Alerts until it's yellow or more: nothing shows then.
    static func loneDotColor(_ row: Row, _ o: Options) -> NSColor? {
        if o.palette == .alerts, !alerts(row) { return nil }
        return fillColor(row, o)
    }

    /// Extra usage as a dot with no text; a little larger than the dots before text.
    static func loneDot(_ color: NSColor, diameter: CGFloat = 6) -> NSImage {
        NSImage(size: NSSize(width: diameter, height: height), flipped: false) { _ in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 0, y: (height - diameter) / 2, width: diameter, height: diameter)).fill()
            return true
        }
    }

    /// A small red dot before `image`, centred on its height: the stale warning in Dots.
    static func warningDot(before image: NSImage, dot: CGFloat = 5, gap: CGFloat = 3) -> NSImage {
        let size = NSSize(width: dot + gap + image.size.width, height: max(image.size.height, dot))
        return NSImage(size: size, flipped: false) { _ in
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: NSRect(x: 0, y: (size.height - dot) / 2, width: dot, height: dot)).fill()
            image.draw(in: NSRect(x: dot + gap, y: (size.height - image.size.height) / 2,
                                  width: image.size.width, height: image.size.height))
            return true
        }
    }

    /// The item with old numbers (signed out of Claude Code, or no fetch working): the same drawing, fainter, since its numbers are
    /// getting old. Keeps the item's drawing handler, so its colours still follow the menu bar's appearance.
    static func faded(_ image: NSImage, alpha: CGFloat = 0.45) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
            return true
        }
    }

    /// Two items side by side. Both keep their drawing handlers, so their colours still follow
    /// the menu bar's appearance.
    static func beside(_ a: NSImage, _ b: NSImage, gap: CGFloat = 6) -> NSImage {
        let size = NSSize(width: a.size.width + gap + b.size.width, height: max(a.size.height, b.size.height))
        return NSImage(size: size, flipped: false) { _ in
            a.draw(in: NSRect(x: 0, y: (size.height - a.size.height) / 2, width: a.size.width, height: a.size.height))
            b.draw(in: NSRect(x: a.size.width + gap, y: (size.height - b.size.height) / 2,
                              width: b.size.width, height: b.size.height))
            return true
        }
    }

    /// Dots: the text alone, with a small dot before each row in its pace colour, since the text
    /// stays in the text colour. Mono has no dots; Alerts shows one only once ahead or nearly full,
    /// and takes no room without one. One row is a single 11 pt line, like the system's own
    /// labels; more rows (or one with the projection under it) stack at 9 pt. `dots: false` is the
    /// Off indicator: the same text, no dots. `gauge`: a gauge before the text instead.
    static func makeDots(rows: [Row], options o: Options = Options(), dots: Bool = true, gauge showsGauge: Bool = false) -> NSImage {
        var textRows = lines(rows.map { cells($0, o, label: o.labels) }, o)
        // Never an empty item (nothing to click to open the popup): settings saved before the
        // popup blocked such combinations show the plain number.
        let hasDot = dots && rows.contains { dotColor($0, o) != nil }
        let noValues = textRows.allSatisfy { $0[1].isEmpty && $0[2].isEmpty }
        if !showsGauge, !hasDot, noValues {
            var shown = o; shown.percent = true
            textRows = lines(rows.map { cells($0, shown, label: o.labels) }, shown)
        }
        // A gauge with no number beside it stands alone: labels ("5h", "7d") with no value say nothing
        // next to a single glyph.
        if showsGauge, noValues { textRows = textRows.map { _ in ["", "", "", ""] } }
        let small = textRows.count > 1
        let fonts = Columns.fonts(size: small ? 9 : 11, weight: compactWeight(stacked: small))
        let columns = Columns(textRows, leftAligned: Self.leftAligned(textRows), fonts: fonts)
        let dot: CGFloat = small ? 4 : 5
        // Alone (no text beside it) at the single-line size: the full menu bar height looked too big.
        let glyphSize: CGFloat = columns.width == 0 ? 14 : small ? 15 : 14
        let gauge = showsGauge ? gaugeImage(rows, o, pointSize: glyphSize) : nil
        // Apple's symbols carry their own side margin, so 1 pt is enough between glyph and text.
        let dotSpace = gauge.map { $0.size.width + (columns.width > 0 ? 1 : 0) } ?? (hasDot ? dot + 2 : 0)
        let size = NSSize(width: max(dotSpace + columns.width, dot), height: height)
        let rowHeight = small ? Self.rowHeight : height
        return NSImage(size: size, flipped: false) { _ in
            let attrs: [NSAttributedString.Key: Any] = [.font: fonts[1], .foregroundColor: NSColor.labelColor]
            let textHeight = ("0" as NSString).size(withAttributes: attrs).height
            if let gauge {
                gauge.draw(in: NSRect(x: 0, y: (height - gauge.size.height) / 2, width: gauge.size.width, height: gauge.size.height))
            }
            // A dot per limit, centred on its line; one limit over two lines gets it centred on both.
            let barRowsBottom = (height + rowHeight * CGFloat(rows.count)) / 2 - rowHeight
            for (i, row) in rows.enumerated() where dots {
                guard let color = dotColor(row, o) else { continue }
                let y = rows.count == 1 ? height / 2 : barRowsBottom - CGFloat(i) * rowHeight + rowHeight / 2
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: 0, y: y - dot / 2, width: dot, height: dot)).fill()
            }
            let firstBottom = (height + rowHeight * CGFloat(textRows.count)) / 2 - rowHeight
            for i in textRows.indices {
                let y = firstBottom - CGFloat(i) * rowHeight + (rowHeight - textHeight) / 2
                columns.draw(row: i, x: dotSpace, y: y, color: .labelColor)
            }
            return true
        }
    }

    /// The Gauge indicator (saved as "icon"): Apple's gauge symbol, its needle at the highest use
    /// shown, in the most urgent limit's colour (the text colour in Mono, and in Alerts until one is
    /// yellow or more). Tinted at draw time, so the text colour follows the menu bar's
    /// appearance.
    private static func gaugeImage(_ rows: [Row], _ o: Options, pointSize: CGFloat) -> NSImage? {
        let top = rows.map(\.percent).max() ?? 0
        let needle = [0, 33, 50, 67, 100].min { abs(Double($0) - top) < abs(Double($1) - top) } ?? 0
        let name = "gauge.with.dots.needle.\(needle)percent"
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        else { return nil }
        let worst = rows.max { $0.colour < $1.colour }
        let tint: NSColor = o.stale ? .secondaryLabelColor : worst.map { row in
            switch o.palette {
            case .colour: return color(row.colour)
            case .mono: return .labelColor
            case .alerts: return alerts(row) ? color(row.colour) : .labelColor
            }
        } ?? .labelColor
        return NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            tint.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    /// The Dots style's dot: the limit's colour, none in Mono, and in Alerts only from yellow up.
    private static func dotColor(_ row: Row, _ o: Options) -> NSColor? {
        switch o.palette {
        case .mono: return nil
        case .alerts: return alerts(row) ? color(row.colour) : nil
        case .colour: return color(row.colour)
        }
    }

    /// Compact: concentric pace rings (outer first) and their numbers beside them. One ring shows
    /// its number at full size; two (Pro/Max: week outside, session inside) stack theirs like the
    /// Bars rows, session on top.
    /// One ring: regular, like the system's own menu bar labels (the battery's percentage is the same
    /// size and regular). Two rings stack 9 pt numbers, which are too thin to read in regular.
    private static func compactWeight(stacked: Bool) -> NSFont.Weight { stacked ? .semibold : .regular }

    static func makeCompact(rings: [Row], options o: Options = Options()) -> NSImage {
        let rings = Array(rings.prefix(2))
        let stacked = rings.count > 1
        let textRows = lines((stacked ? Array(rings.reversed()) : rings).map { cells($0, o, label: o.labels) }, o)
        let small = textRows.count > 1
        let fonts = Columns.fonts(size: small ? 9 : 11, weight: compactWeight(stacked: small))
        let numberFont = fonts[1]
        let columns = Columns(textRows, leftAligned: Self.leftAligned(textRows), fonts: fonts)
        let diameter: CGFloat = stacked ? 17 : 15, line: CGFloat = stacked ? 2.3 : 2.7
        let ringGap: CGFloat = 1
        let textGap: CGFloat = columns.width > 0 ? 3 : 0
        let size = NSSize(width: diameter + textGap + columns.width, height: height)
        return NSImage(size: size, flipped: false) { _ in
            let center = NSPoint(x: diameter / 2, y: height / 2)
            for (i, row) in rings.enumerated() {
                let radius = (diameter - line) / 2 - CGFloat(i) * (line + ringGap)
                let track = NSBezierPath(); track.lineWidth = line
                track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
                trackColor.setStroke()
                track.stroke()

                if row.percent > 0 {
                    // Clockwise from 12 o'clock; at least a dot's worth so a small % is still visible.
                    let sweep = max(min(row.percent, 100) / 100 * 360, 12)
                    let arc = NSBezierPath(); arc.lineWidth = line; arc.lineCapStyle = .round
                    arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - sweep, clockwise: true)
                    fillColor(row, o).setStroke()
                    arc.stroke()
                }
                if o.pace, let expected = row.expected {
                    // The pace marker: a short radial tick across this ring's band only (beyond it,
                    // the ring reads as a "Q", or the tick runs into the other ring).
                    let share: Double = min(max(expected, 0), 100) / 100   // typed in steps: slow to type-check as one
                    let a = CGFloat((90 - share * 360) * Double.pi / 180)
                    let (inner, outer) = (radius - line / 2 - 0.5, radius + line / 2)
                    let tick = NSBezierPath(); tick.lineWidth = 1.2; tick.lineCapStyle = .butt
                    tick.move(to: NSPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
                    tick.line(to: NSPoint(x: center.x + cos(a) * outer, y: center.y + sin(a) * outer))
                    knockOut {
                        let gap = tick.copy() as! NSBezierPath
                        gap.lineWidth = tick.lineWidth + 2
                        gap.stroke()
                    }
                    NSColor.labelColor.setStroke()
                    tick.stroke()
                }
            }

            let attrs: [NSAttributedString.Key: Any] = [.font: numberFont, .foregroundColor: NSColor.labelColor]
            let rowHeight = small ? Self.rowHeight : height
            let firstBottom = (height + rowHeight * CGFloat(textRows.count)) / 2 - rowHeight
            let textHeight = ("0" as NSString).size(withAttributes: attrs).height
            for i in textRows.indices {
                let y = firstBottom - CGFloat(i) * rowHeight + (rowHeight - textHeight) / 2
                columns.draw(row: i, x: diameter + textGap, y: y, color: .labelColor)
            }
            return true
        }
    }
}
