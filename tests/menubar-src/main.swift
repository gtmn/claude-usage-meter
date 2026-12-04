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

// Fable (a model's own week) beside the 7 d week: When used hides it at 0%.
let week7 = UsageWindow(key: "seven_day", percent: 40, resetsAt: Date().addingTimeInterval(86400))
let fable0 = UsageWindow(key: "seven_day_fable", percent: 0, resetsAt: week7.resetsAt)
let fable5 = UsageWindow(key: "seven_day_fable", percent: 5, resetsAt: week7.resetsAt)
let withWeek = UsageSnapshot(source: .oauth, capturedAt: Date(), windows: [week7, fable0])
let onlyFable = UsageSnapshot(source: .oauth, capturedAt: Date(), windows: [fable0])
typealias Fable = MenuBarImage.ModelWeekShow
check("Fable When used: hidden at 0%", !Fable.used.shows(fable0, in: withWeek))
check("Fable When used: shown above 0%", Fable.used.shows(fable5, in: withWeek))
check("Fable Off: hidden; Always: shown", !Fable.off.shows(fable5, in: withWeek) && Fable.always.shows(fable0, in: withWeek))
check("without a 7 d week Fable is the week: always shown", Fable.off.shows(fable0, in: onlyFable))
check("other windows always shown", Fable.off.shows(week7, in: withWeek))

print(failures == 0 ? "menubar: all passed" : "menubar: \(failures) failed")
exit(failures == 0 ? 0 : 1)
