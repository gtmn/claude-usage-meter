// The menu bar settings' checks that need no drawing: the extra usage item's own look (ExtraLook).
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }

typealias Look = MenuBarImage.ExtraLook
typealias Key = MenuBarImage.Options.Key

/// The extra item's own settings after `migrate`, from settings saved before it had them.
func migratedAll(_ saved: [String: Any]) -> (number: String?, projection: String?, ahead: String?, pace: Bool?) {
    let suite = "local.usagemeter.tests.menubar"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    defer { d.removePersistentDomain(forName: suite) }
    for (k, v) in saved { d.set(v, forKey: k) }
    Look.migrate(d)
    return (d.string(forKey: Look.numberKey), d.string(forKey: Look.projectionKey), d.string(forKey: Look.aheadKey),
            d.object(forKey: Look.paceKey) as? Bool)
}
func migrated(_ saved: [String: Any]) -> (number: String?, projection: String?) {
    let m = migratedAll(saved); return (m.number, m.projection)
}

check("nothing saved: % and no projection", migrated([:]) == ("percent", "off"))
check("Extra as Amount and Projection on are copied",
      migrated([Key.budgetAs: "amount", Key.projection: "on"]) == ("amount", "on"))
check("Number off hid its number, so it stays off", migrated([Key.percent: false, Key.budgetAs: "amount"]).number == "off")
check("its own choice is kept",
      migrated([Look.numberKey: "percent", Key.budgetAs: "amount", Key.percent: false]).number == "percent")

let fresh = migratedAll([:])
check("nothing saved: When ahead +N and the pace tick on", fresh.ahead == "points" && fresh.pace == true)
let chosen = migratedAll([Key.ahead: true, Key.aheadAs: "early", Key.pace: false])
check("When ahead early and no pace tick are copied", chosen.ahead == "early" && chosen.pace == false)
check("When ahead off stays off", migratedAll([Key.ahead: false, Key.aheadAs: "left"]).ahead == "off")
check("0.2.1's copy is kept, the new ones added",
      migratedAll([Look.numberKey: "amount", Look.projectionKey: "on", Key.ahead: false])
      == ("amount", "on", "off", true))

let main = MenuBarImage.Options(pace: true, ahead: true, aheadAs: .points, budgetAs: .percent, projection: .on)
let own = Look.options(main, number: "amount", projection: "off", ahead: "left", pace: false)
check("its own number, projection, When ahead and pace tick, not the limits'",
      own.percent && own.budgetAs == .amount && own.projection == .off && own.ahead && own.aheadAs == .left && !own.pace)
check("Number off and When ahead off",
      { let o = Look.options(main, number: "off", projection: "on", ahead: "off", pace: true); return !o.percent && !o.ahead }())
check("Indicator Same follows the limits', its own doesn't",
      Look.style(saved: "same", main: .dots) == .dots && Look.style(saved: "bars", main: .dots) == .bars)

// Extra usage item: When at risk shows it only while it's projected to run out, or has.
func extraWindow(used: Int64, reset: TimeInterval) -> UsageWindow {
    let spend = Spend(used: Money(minor: used, exponent: 2, currency: "USD"), limit: Money(minor: 5000, exponent: 2, currency: "USD"),
                      limitReached: used >= 5000)
    return UsageWindow(key: "extra_usage", percent: spend.percent, resetsAt: Date().addingTimeInterval(reset), spend: spend)
}
let calm = extraWindow(used: 300, reset: 20 * 86400)      // $3 of $50, 10 days into a 30-day month: on track
let fast = extraWindow(used: 4000, reset: 20 * 86400)     // $40 by a third of the month: runs out
let spent = extraWindow(used: 5000, reset: 20 * 86400)
check("When at risk: hidden while on track", !MenuBarImage.ExtraShow.risk.shows(calm))
check("When at risk: shown when projected to run out", MenuBarImage.ExtraShow.risk.shows(fast))
check("When at risk: shown once used up", MenuBarImage.ExtraShow.risk.shows(spent))
check("When used still shows from the first cent", MenuBarImage.ExtraShow.used.shows(calm))
check("used up: the row says out", MenuBarImage.Row(spent, label: "$", now: Date()).out && !MenuBarImage.Row(fast, label: "$", now: Date()).out)

// Saved numbers: time left and early run at the pace up to the fetch, as the projection does. 60% of a
// week 3 days in, fetched after 2: at 30% a day it runs out 1⅓ days after the fetch, 8 hours from now.
let noon = Date(timeIntervalSince1970: 1_800_000_000)
let savedWeek = UsageWindow(key: "seven_day", percent: 60, resetsAt: noon.addingTimeInterval(4 * 86400))
func aheadText(_ aheadAs: MenuBarImage.AheadAs, fetched hoursAgo: Double?) -> String {
    let row = MenuBarImage.Row(savedWeek, label: "7d", now: noon, asOf: hoursAgo.map { noon.addingTimeInterval(-$0 * 3600) })
    let o = MenuBarImage.Options(pace: true, ahead: true, aheadAs: aheadAs, budgetAs: .percent, projection: .off)
    return MenuBarImage.cells(row, o, label: true).last!
}
check("just fetched: 2d left, 2d early", aheadText(.left, fetched: nil) == "2d left" && aheadText(.early, fetched: nil) == "2d early")
check("saved numbers: time left at the pace up to the fetch", aheadText(.left, fetched: 24) == "8h left")
check("saved numbers: early at the pace up to the fetch", aheadText(.early, fetched: 24) == "3.5d early")
check("saved numbers past their runout: the shortest time left", aheadText(.left, fetched: 36) == "1h left")

// Fable (a model's own week), beside the 7 d week or without one: When used hides it at 0%.
let week7 = UsageWindow(key: "seven_day", percent: 40, resetsAt: Date().addingTimeInterval(86400))
let fable0 = UsageWindow(key: "seven_day_fable", percent: 0, resetsAt: week7.resetsAt)
let fable5 = UsageWindow(key: "seven_day_fable", percent: 5, resetsAt: week7.resetsAt)
typealias Fable = MenuBarImage.ModelWeekShow
check("Fable When used: hidden at 0%", !Fable.used.shows(fable0))
check("Fable When used: shown above 0%", Fable.used.shows(fable5))
check("Fable Off: hidden; Always: shown", !Fable.off.shows(fable5) && Fable.always.shows(fable0))
check("other windows always shown", Fable.off.shows(week7))

// Extra item's Also show: Off, the other count, or the projection (both draw in the projection's place).
check("Also show: other kept, projection values as before", Look.also(saved: "other") == "other" && Look.also(saved: "on") == "on" && Look.also(saved: "") == "off")
check("Also show other turns the projection column on", Look.options(MenuBarImage.Options(), number: "amount", projection: "other", ahead: "off", pace: true).projection == .on)

// Looks: the settings each sets are recognised again; anything else is Custom.
typealias UL = MenuBarImage.UsageLook
check("usage looks round-trip", UL.allCases.allSatisfy { UL.matching(style: $0.style, percent: $0.percent, projection: $0.projection, labels: $0.labels, budget: false, palette: $0.palette ?? .colour) == $0 })
check("projection + alert dot needs Alerts", UL.matching(style: .dots, percent: false, projection: true, labels: false, budget: false, palette: .colour) == nil)
check("number off: Custom", UL.matching(style: .bars, percent: false, projection: false, labels: true, budget: false) == nil)
check("a budget ignores labels", UL.matching(style: .bars, percent: true, projection: false, labels: false, budget: true) == .bars)
typealias EP = MenuBarImage.ExtraPreset
check("extra presets round-trip", EP.allCases.allSatisfy { EP.matching(show: $0.show, style: $0.style, value: $0.value, projectionOn: $0.projectionOn) == $0 })
typealias EV = MenuBarImage.ExtraValue
check("values round-trip through Counts, Number and Also show", EV.allCases.allSatisfy { EV.from(counts: $0.counts, numberOn: $0.numberOn, also: $0.also) == $0 })
check("fraction with a bar and projection: named, not Custom",
      EP.describe(show: .used, style: "bars", main: .bars, value: .fraction, projectionOn: true) == "Fraction · Bar · projection")
let projDefaults = UserDefaults(suiteName: "local.usagemeter.tests.proj")!
projDefaults.removePersistentDomain(forName: "local.usagemeter.tests.proj")
projDefaults.set("on", forKey: Look.projectionKey); EV.migrate(projDefaults)
check("migrate: Also show Projection becomes its own switch", projDefaults.bool(forKey: EV.projectionKey) && projDefaults.string(forKey: Look.projectionKey) == "off")
projDefaults.removePersistentDomain(forName: "local.usagemeter.tests.proj")
// Without labels, used and left become ● and ○; a projection keeps its word.
check("labels off: the amounts alone", MenuBarImage.marked("$12 used", labels: false) == "$12" && MenuBarImage.marked("$38 left", labels: false) == "$38")
check("labels on: words stay", MenuBarImage.marked("$12 used", labels: true) == "$12 used")
check("labels off: the fraction's limit word goes too", MenuBarImage.marked("$50 limit", labels: false) == "$50")
check("Also show Limit kept", Look.also(saved: "limit") == "limit")
check("the extra item's own Labels", !Look.options(MenuBarImage.Options(), number: "amount", projection: "limit", ahead: "off", pace: true, labels: "off").labels)
// A used-up limit, by the Used up setting: "out", "$0" or "$–" for an amount; the % for a %.
func outText(_ usedUp: String, number: String = "amount", labels: String = "words") -> String {
    let o = Look.options(MenuBarImage.Options(), number: number, projection: "off", ahead: "off", pace: true, labels: labels, usedUp: usedUp)
    return MenuBarImage.cells(MenuBarImage.Row(spent, label: "$", now: Date()), o, label: false)[1]
}
check("used up: out by default, also from an unknown saved value", outText("out") == "out" && outText("") == "out")
check("used up, $0", outText("zero") == "$0")
check("used up, $–", outText("dash") == "$–")
check("used up, a %: the % itself", outText("zero", number: "percent") == "100%" && outText("dash", number: "percent") == "100%")
check("used up: Labels off alone keeps out", outText("out", labels: "off") == "out")
check("extra Off whatever else", EP.matching(show: .off, style: "same", value: .none, projectionOn: true) == .off)
// Counts and Unit become shared: the menu bar's choices win.
let shared = UserDefaults(suiteName: "local.usagemeter.tests.shared")!
shared.removePersistentDomain(forName: "local.usagemeter.tests.shared")
shared.set("left", forKey: MenuBarImage.ExtraShow.countsKey); shared.set("amount", forKey: Look.numberKey); shared.set("percent", forKey: "extraUsageUnit")
EP.migrate(shared)
check("migrate: chart counts and unit follow the menu bar", shared.string(forKey: "extraUsageShows") == "left" && shared.string(forKey: "extraUsageUnit") == "money")
shared.set("percent", forKey: Look.numberKey); EP.migrate(shared)
check("migrate: only once", shared.string(forKey: "extraUsageUnit") == "money")
shared.removePersistentDomain(forName: "local.usagemeter.tests.shared")

// All migrations in the app's order: only a chosen Number sets the chart's unit, not the default they save.
/// The chart's unit after `starts` starts of the app, from settings saved before the first.
func unitAfterStart(_ saved: [String: Any], starts: Int = 1) -> String? {
    let suite = "local.usagemeter.tests.start"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    defer { d.removePersistentDomain(forName: suite) }
    for (k, v) in saved { d.set(v, forKey: k) }
    for _ in 0..<starts { MenuBarImage.migrate(d) }
    return d.string(forKey: "extraUsageUnit")
}
check("fresh install: the chart's unit stays unset (its own chart in $)", unitAfterStart([:]) == nil)
check("fresh install: still unset on the second start", unitAfterStart([:], starts: 2) == nil)
check("no Number chosen: the chart's own unit is kept", unitAfterStart(["extraUsageUnit": "money"]) == "money")
check("a Number chosen as % or Amount sets the chart's unit",
      unitAfterStart([Look.numberKey: "percent"]) == "percent" && unitAfterStart([Look.numberKey: "amount", "extraUsageUnit": "percent"]) == "money")
check("so does Extra as from before the item had its own Number",
      unitAfterStart([Key.budgetAs: "amount"]) == "money" && unitAfterStart([Key.budgetAs: "percent"]) == "percent")
check("Number off keeps the chart's own unit", unitAfterStart([Look.numberKey: "off", "extraUsageUnit": "percent"]) == "percent")
check("already migrated: the saved unit is kept",
      unitAfterStart([EP.sharedKey: true, Look.numberKey: "percent", "extraUsageUnit": "percent"]) == "percent"
      && unitAfterStart([EP.sharedKey: true, Look.numberKey: "percent", "extraUsageUnit": "money"]) == "money")

// Stacked amounts: a pair left-aligned (the $ signs line up), a fraction right-aligned.
check("a used/left pair is left-aligned", MenuBarImage.stackedMoney([["$", "$12 used", "", ""], ["", "$37 left", "", ""]]))
check("a fraction is right-aligned", !MenuBarImage.stackedMoney([["$", "$12 used", "", ""], ["", MenuBarImage.overLine + "$50 limit", "", ""]]))

// Full means full in the item too: a $ limit once the money is gone or Claude says so.
let monthEnd = Date(timeIntervalSince1970: 1_796_083_200), weekBefore = monthEnd.addingTimeInterval(-6 * 86400)   // 1 Dec 2026, 00:00 UTC
func budgetRow(_ usedMinor: Int64, reached: Bool = false) -> MenuBarImage.Row {
    let s = Spend(used: Money(minor: usedMinor, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"), limitReached: reached)
    return MenuBarImage.Row(UsageWindow(key: "extra_usage", percent: s.percent, resetsAt: monthEnd, spend: s), label: "$", now: weekBefore)
}
let saidReached = budgetRow(194000, reached: true)
check("Claude says a budget at 97% is reached: out, with no date to run out", saidReached.out && saidReached.projectedPercent == nil && saidReached.runsOutIn == nil)
check("…and it counts to the reset", saidReached.resetsInWhenFull == 6 * 86400)
let nearly = budgetRow(199200)
check("$1,992 of $2,000: still says when it runs out", !nearly.out && nearly.projectedPercent?.hasPrefix("out ") == true && nearly.resetsInWhenFull == nil)

// Used up before any was spent at 100%: no rate to judge the pace by, so no "+85" beside "out".
var usedUpNoRate = UsageWindow(key: "extra_usage", percent: 100, resetsAt: monthEnd,
                               spend: Spend(used: Money(minor: 5000, exponent: 2, currency: "USD"), limit: Money(minor: 5000, exponent: 2, currency: "USD")))
usedUpNoRate.extraForecast = ExtraForecast(endPercent: nil, runsOutAt: nil, perHour: nil, hoursAhead: 5, fullShare: 0)
check("used up with no rate yet: out, without +N", { let r = MenuBarImage.Row(usedUpNoRate, label: "$", now: weekBefore); return r.out && r.lead == nil }())

// When at risk, with saved numbers: the pace up to their fetch time, as the popup's "Runs out …".
let half = Spend(used: Money(minor: 104000, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
let halfway = UsageWindow(key: "extra_usage", percent: half.percent, resetsAt: monthEnd, spend: half)
let fetched = monthEnd.addingTimeInterval(-16 * 86400), twoDaysOn = fetched.addingTimeInterval(2 * 86400)   // 15 Nov, 17 Nov
check("at risk, saved numbers: shown at the pace up to their fetch time", MenuBarImage.ExtraShow.risk.shows(halfway, now: twoDaysOn, asOf: fetched))
check("at risk, the same numbers as current: on track, so hidden", !MenuBarImage.ExtraShow.risk.shows(halfway, now: twoDaysOn))

// A full limit has no projection, so its time to the reset takes that column: beside the number, with no gap.
/// The session and the week as drawn (label, number, projection, ahead), each at its % and hours to its reset.
func limitCells(session: (Double, Double), week: (Double, Double), projection: MenuBarImage.Projection = .on, percent: Bool = true,
                ahead: Bool = true, aheadAs: MenuBarImage.AheadAs = .left) -> [[String]] {
    let o = MenuBarImage.Options(labels: false, percent: percent, ahead: ahead, aheadAs: aheadAs, projection: projection)
    return [("five_hour", session), ("seven_day", week)].map { key, at in
        let w = UsageWindow(key: key, percent: at.0, resetsAt: noon.addingTimeInterval(at.1 * 3600))
        return MenuBarImage.cells(MenuBarImage.Row(w, label: key, now: noon), o, label: false)
    }
}
let resetIn3h5m = 3 + 5.0 / 60
let sessionFull = limitCells(session: (100, resetIn3h5m), week: (67, 8))
check("session full: ↻ and the time to its reset in the projection's column", sessionFull[0] == ["", "100%", "↻3h 5m", ""])
check("…over the week's projection", sessionFull[1] == ["", "67%", "→70%", ""])
check("When ahead early: the same", limitCells(session: (100, resetIn3h5m), week: (67, 8), aheadAs: .early)[0] == ["", "100%", "↻3h 5m", ""])
check("week full: in days", limitCells(session: (40, 1), week: (100, 48))[1] == ["", "100%", "↻2d", ""])
check("both full: both in that column",
      limitCells(session: (100, resetIn3h5m), week: (100, 48)).map { $0[2] } == ["↻3h 5m", "↻2d"])
check("Projection off: no column to fill, so in words", limitCells(session: (100, resetIn3h5m), week: (67, 8), projection: .off)[0] == ["", "100%", "", "3h 5m to reset"])
check("Number off: in words too", limitCells(session: (100, resetIn3h5m), week: (67, 8), percent: false)[0] == ["", "100%", "", "3h 5m to reset"])
check("When ahead off or +N: no time to the reset",
      limitCells(session: (100, resetIn3h5m), week: (67, 8), ahead: false)[0] == ["", "100%", "", ""]
      && !limitCells(session: (100, resetIn3h5m), week: (67, 8), aheadAs: .points)[0].contains { $0.contains("3h") })
check("a time to the reset left-aligns its column, so → sits under ↻", MenuBarImage.leftAligned(sessionFull) == [true, false, true, false])
check("projections alone stay right-aligned", MenuBarImage.leftAligned([["", "8%", "→35%", ""], ["", "60%", "→140%", ""]]) == [true, false, false, false])

/// A row with a label and a %, whatever else the window's forecast would give it.
func plainRow(_ label: String, _ percent: Double) -> MenuBarImage.Row {
    MenuBarImage.Row(UsageWindow(key: "five_hour", percent: percent, resetsAt: nil), label: label, now: noon)
}
// Extra usage as a dot alone: Dot with no Value and no Projection.
func extraItemWidth(_ style: MenuBarImage.Style, colour: LimitColour, palette: MenuBarImage.Palette = .colour, stale: Bool = false) -> CGFloat {
    let main = MenuBarImage.Options(palette: palette, extra: true, stale: stale)
    let o = Look.options(main, number: "off", projection: "off", ahead: "points", pace: true, labels: "words")
    let limits = [plainRow("5h", 40)]
    var extra = plainRow("$", 60)
    (extra.expected, extra.colour, extra.amount) = (10, colour, "$30")
    func width(_ e: MenuBarImage.Row?) -> CGFloat {
        MenuBarImage.item(style: .bars, rows: limits, rings: limits, extra: e, options: main, extraStyle: style, extraOptions: o)!.size.width
    }
    return width(extra) - width(nil)
}
check("Dot without a value: the dot alone, no $ and no +50", extraItemWidth(.dots, colour: .red) == 12)   // 6 pt gap, 6 pt dot
check("…in Mono too", extraItemWidth(.dots, colour: .green, palette: .mono) == 12)
check("…with old numbers too", extraItemWidth(.dots, colour: .red, stale: true) == 12)
check("…in Alerts nothing while on track", extraItemWidth(.dots, colour: .green, palette: .alerts) == 0)
check("…in Alerts the dot from yellow up", extraItemWidth(.dots, colour: .yellow, palette: .alerts) == 12)
check("Off without a value: still nothing", extraItemWidth(.text, colour: .red) == 0)

// The graph's lines.
typealias Line = MenuBarImage.GraphLine
check("nothing saved: every line shows", Line.hidden(saved: "").isEmpty)
check("a line off, then on again", Line.saved("", .extra, on: false) == "extra_usage" && Line.saved("extra_usage", .extra, on: true) == "")
check("two off", Line.hidden(saved: Line.saved("extra_usage", .model, on: false)) == [.extra, .model])
check("a saved line that no longer exists is ignored", Line.hidden(saved: "gone,five_hour") == [.session])
check("which line a limit draws", Line.of("seven_day_fable") == .model && Line.of("seven_day") == .week && Line.of("other") == nil)
// A click on the legend: the same saved choice as the settings, but never the last line showing.
check("legend click: hides a line", Line.clicked("", .session, among: [.week, .session]) == "five_hour")
check("legend click: brings it back", Line.clicked("five_hour", .session, among: [.week, .session]) == "")
check("legend click: not the last one showing", Line.clicked("five_hour", .week, among: [.week, .session]) == nil)
check("legend click: not the only one", Line.clicked("", .week, among: [.week]) == nil)
check("legend click: a line on but not in this legend doesn't count", Line.clicked("five_hour", .week, among: [.week, .session]) == nil
      && Line.clicked("five_hour", .week, among: [.week, .session, .model]) == "five_hour,seven_day")
check("legend click: any line comes back when all are off", Line.clicked("five_hour,seven_day", .week, among: [.week, .session]) == "five_hour")

// The long view draws one weekly line, chosen on its own.
check("long view: the week unless chosen otherwise", Line.long(saved: "", offered: [.week, .model]) == .week)
check("long view: the chosen one", Line.long(saved: "model", offered: [.week, .model]) == .model)
check("long view: a choice no longer offered falls back", Line.long(saved: "model", offered: [.week]) == .week)
check("long view: only Fable's week", Line.long(saved: "seven_day", offered: [.model]) == .model)
check("long view: no weekly limit, no line", Line.long(saved: "", offered: []) == nil)

print(failures == 0 ? "menubar: all passed" : "menubar: \(failures) failed")
exit(failures == 0 ? 0 : 1)
