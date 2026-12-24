import Foundation
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
func at(_ s: String) -> Date { let f = DateFormatter(); f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"; return f.date(from: s)! }
let now = at("2026-11-08 00:49")  // Sunday just after midnight
var failures = 0
func check(_ name: String, _ got: String?, _ want: String?) {
    let ok = got == want; print(ok ? "ok  " : "FAIL", name, got ?? "nil"); if !ok { failures += 1 }
}
/// A forecast's state in short: "runs out 11 Nov 02:17, lands 119%", "lasts, lands 38%", "too early".
func state(_ w: UsageWindow, _ now: Date, asOf: Date? = nil) -> String {
    let f = w.forecast(now: now, asOf: asOf)
    let d = DateFormatter(); d.locale = Locale(identifier: "en_GB"); d.timeZone = cal.timeZone; d.dateFormat = "d MMM HH:mm"
    let text = switch f.state {
        case .noReset: "no reset"
        case .full: "full"
        case .tooEarly: "too early"
        case .noHoursAtFull: "no hours at 100%"
        case .nothingYet: "nothing yet"
        case let .runsOut(at, lands): "runs out \(d.string(from: at)), lands \(Int(lands.rounded()))%"
        case let .lasts(lands): "lasts, lands \(Int(lands.rounded()))%"
    }
    return text + (f.mayBeOutByNow ? ", maybe already" : "") + (f.fromEarlierPeriod ? ", earlier pace" : "")
}
func session(_ percent: Double, reset: String = "2026-11-08 15:00") -> UsageWindow { UsageWindow(key: "five_hour", percent: percent, resetsAt: at(reset)) }
func week(_ percent: Double, reset: String = "2026-11-12 05:00") -> UsageWindow { UsageWindow(key: "seven_day", percent: percent, resetsAt: at(reset)) }

print("--- forecast: the states")
// The week began on 5 Nov at 05:00, so 67 h 49 min of 168 h are gone: 48% lands at 48 × 168 / 67.8.
check("week 48%", state(week(48), now), "runs out 11 Nov 02:17, lands 119%")
check("week 80%", state(week(80), now), "runs out 8 Nov 17:46, lands 198%")
check("week 20%", state(week(20), now), "lasts, lands 50%")
check("week 100%", state(week(100), now), "full")
check("week 99.6%", state(week(99.6), now), "full")
check("nothing used after the first 15%", state(week(0), now), "nothing yet")
check("no reset time", state(UsageWindow(key: "seven_day", percent: 48, resetsAt: nil), now), "no reset")
check("full without a reset time", state(UsageWindow(key: "seven_day", percent: 100, resetsAt: nil), now), "full")
check("a limit whose length isn't known", state(UsageWindow(key: "one_day", percent: 48, resetsAt: at("2026-11-08 20:00")), now), "nothing yet")
check("session 19%, 149 of 300 minutes in", state(session(19, reset: "2026-11-08 03:20"), now), "lasts, lands 38%")
check("session 70%", state(session(70, reset: "2026-11-08 03:20"), now), "runs out 8 Nov 01:52, lands 141%")
print("--- forecast: the first 15% (a session from 10:00: until 10:45)")
check("5% at +10 min", state(session(5), at("2026-11-08 10:10")), "too early")
check("15% at +20 min", state(session(15), at("2026-11-08 10:20")), "too early")
check("58% at +20 min: an early burst, as if over 45 min", state(session(58), at("2026-11-08 10:20")), "runs out 8 Nov 10:52, lands 419%")
check("30% at +44 min", state(session(30), at("2026-11-08 10:44")), "runs out 8 Nov 12:29, lands 201%")
check("30% at +45 min: no jump", state(session(30), at("2026-11-08 10:45")), "runs out 8 Nov 12:30, lands 200%")
check("100% at +20 min", state(session(100), at("2026-11-08 10:20")), "full")
check("week 6% at +12 h", state(week(6, reset: "2026-11-15 05:00"), at("2026-11-08 17:00")), "too early")
check("week 0% at +12 h", state(week(0, reset: "2026-11-15 05:00"), at("2026-11-08 17:00")), "nothing yet")
print("--- forecast: saved numbers, at the pace up to their fetch time")
check("40% two days in, seen two days later", state(week(40), at("2026-11-09 05:00"), asOf: at("2026-11-07 05:00")), "runs out 10 Nov 05:00, lands 140%")
check("…the same as current numbers", state(week(40), at("2026-11-09 05:00")), "lasts, lands 70%")
check("80% four days in, seen past its run-out", state(week(80), at("2026-11-11 05:00"), asOf: at("2026-11-09 05:00")), "runs out 10 Nov 05:00, lands 140%, maybe already")
check("a fetch time ahead of the clock counts as now", state(week(40), at("2026-11-07 05:00"), asOf: at("2026-11-07 06:00")), "runs out 10 Nov 05:00, lands 140%")
print("--- the outlook's wording, one per state")
func says(_ name: String, _ w: UsageWindow, _ n: Date, _ want: String, asOf: Date? = nil) { check(name, w.outlook(now: n, asOf: asOf, calendar: cal), want) }
says("runs out, days away", week(48), now, "Runs out Tuesday night, a day before Thursday's reset")
says("runs out, within 12 h of the reset", session(70, reset: "2026-11-08 03:20"), now, "Runs out around 01:52, 1 h before the reset at 03:20")
says("runs out before 05:00: tonight", week(95, reset: "2026-11-09 12:00"), at("2026-11-07 22:00"), "Runs out tonight, a day before Monday's reset")
says("maybe already", week(80), at("2026-11-11 05:00"), "At that pace it may be used up by now — resets tomorrow morning", asOf: at("2026-11-09 05:00"))
says("lasts", week(20), now, "Lasts until the reset — on track for about 50%")
says("full", week(100), now, "Limit reached — resets Thursday at 05:00")
says("full, resets today", session(100), at("2026-11-08 10:20"), "Limit reached — resets at 15:00, in 4 h 40 min")
says("too early", session(5), at("2026-11-08 10:10"), "Too early to project")
says("nothing yet", week(0), now, "Lasts until the reset")
says("no reset", UsageWindow(key: "seven_day", percent: 48, resetsAt: nil), now, "48% used")
print("--- monthly $ budget (Enterprise seat: no 5h/7d windows)")
func parse(_ json: String) -> UsageSnapshot { try! UsageReader.parseOAuth(Data(json.utf8), now: now) }
func describe(_ s: UsageSnapshot) {
  for w in s.windows {
    let money = w.spend.map { "\($0.used.formatted) of \($0.limit.formatted), \($0.remaining.formatted) left" } ?? "no $"
    print("  \(w.key.padding(toLength: 12, withPad: " ", startingAt: 0)) \(String(format: "%5.1f%%", w.percent))  \(money)  → \(w.outlook(now: now, calendar: cal))")
  }
  if !s.severity.isEmpty { print("  severity:", s.severity.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) }
}
let enterprise = """
{"five_hour":null,"seven_day":null,"limits":[],
 "extra_usage":{"is_enabled":true,"monthly_limit":200000,"used_credits":11688.0,"utilization":5.844,"currency":"USD","decimal_places":2,"spend_limit_reached":false},
 "spend":{"used":{"amount_minor":11688,"currency":"USD","exponent":2},"limit":{"amount_minor":200000,"currency":"USD","exponent":2},"percent":6,"severity":"normal"}}
"""
print("enterprise, spend block:"); describe(parse(enterprise))
print("enterprise, extra_usage only (fallback):")
describe(parse(#"{"extra_usage":{"monthly_limit":200000,"used_credits":11688.0,"utilization":5.844,"currency":"USD","decimal_places":2}}"#))
print("budget used up:")
describe(parse(#"{"extra_usage":{"monthly_limit":50000,"used_credits":50000,"utilization":100,"currency":"USD","decimal_places":2,"spend_limit_reached":true},"spend":{"used":{"amount_minor":50000,"currency":"USD","exponent":2},"limit":{"amount_minor":50000,"currency":"USD","exponent":2},"severity":"critical"}}"#))
print("a session with extra usage sent only as spend (no extra_usage object):")
describe(parse(#"{"five_hour":{"utilization":0,"resets_at":"2026-11-08T03:20:00Z"},"spend":{"used":{"amount_minor":31250,"currency":"USD","exponent":2},"limit":{"amount_minor":250000,"currency":"USD","exponent":2},"severity":"normal"},"limits":[{"kind":"session","group":"session","is_active":true,"resets_at":"2026-11-08T03:20:00Z","severity":"normal"},{"kind":"weekly_scoped","group":"weekly","is_active":false,"resets_at":"2026-11-12T05:00:00Z","severity":"normal"}]}"#))
print("Pro/Max with extra usage on (windows stay, $ added to extra_usage):")
describe(parse(#"{"five_hour":{"utilization":19,"resets_at":"2026-11-08T03:20:00Z"},"seven_day":{"utilization":48,"resets_at":"2026-11-12T05:00:00Z"},"extra_usage":{"monthly_limit":2000,"used_credits":350,"utilization":17.5,"currency":"EUR","decimal_places":2}}"#))
print("session, extra usage with utilization null, Fable only as a limits row:")
let premium = parse(#"{"five_hour":{"utilization":13.0,"utilization_precise":12.1,"resets_at":"2026-11-08T03:20:00Z"},"seven_day":null,"extra_usage":{"is_enabled":true,"monthly_limit":250000,"used_credits":0.0,"utilization":null,"currency":"USD","decimal_places":2,"spend_limit_reached":false},"limits":[{"kind":"session","group":"session","percent":13,"percent_precise":12.1,"is_active":true,"resets_at":"2026-11-08T03:20:00Z","severity":"normal","scope":null},{"kind":"weekly_scoped","group":"weekly","percent":4,"percent_precise":3.6,"is_active":false,"resets_at":"2026-11-12T05:00:00Z","severity":"normal","scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}}]}"#)
describe(premium)
let fableFromRow = premium.window("seven_day_fable")
print("  checks:", premium.window("extra_usage")?.spend?.limit.formatted ?? "no extra usage", "·",
      fableFromRow.map { "Fable \(Int($0.percent))%, resets \($0.resetsAt.map { "\($0.timeIntervalSince1970)" } ?? "?")" } ?? "no Fable",
      "· session", premium.window("five_hour").map { "\($0.percent)" } ?? "?")
print("extra usage switched off:")
describe(parse(#"{"five_hour":{"utilization":13.0,"resets_at":"2026-11-08T03:20:00Z"},"extra_usage":{"is_enabled":false,"monthly_limit":250000,"used_credits":0.0,"utilization":null,"currency":"USD","decimal_places":2}}"#))
print("currencies:", [Money(minor: 123456789, exponent: 2, currency: "USD"), Money(minor: 5000, exponent: 2, currency: "CHF"), Money(minor: 1200, exponent: 0, currency: "JPY")].map(\.formatted).joined(separator: " | "))
print("--- monthly budget projection (reset assumed 00:00 UTC on the 1st)")
func budget(_ usedCents: Int, of limitCents: Int, at when: String, reached: Bool = false) {
  let n = at(when)
  let json = #"{"extra_usage":{"utilization":\#(Double(usedCents) / Double(limitCents) * 100),"spend_limit_reached":\#(reached)},"spend":{"used":{"amount_minor":\#(usedCents),"currency":"USD","exponent":2},"limit":{"amount_minor":\#(limitCents),"currency":"USD","exponent":2}}}"#
  let w = try! UsageReader.parseOAuth(Data(json.utf8), now: n).window("extra_usage")!
  let pace = w.expectedPercent(now: n).map { String(format: "pace %4.1f%%", $0) } ?? "no pace"
  print("  \(when)  \(w.spend!.used.formatted.padding(toLength: 9, withPad: " ", startingAt: 0)) \(pace)  assumed=\(w.resetIsAssumed)  → \(w.outlook(now: n, calendar: cal))")
}
budget(11688, of: 200000, at: "2026-11-10 17:00")   // this laptop today
budget(11688, of: 200000, at: "2026-11-08 00:49")
budget(3000,  of: 200000, at: "2026-11-02 10:00")   // day 2: too early
budget(130000, of: 200000, at: "2026-11-15 12:00")  // heavy: runs out before 1 Dec
budget(190000, of: 200000, at: "2026-11-29 20:00")  // near the end: runs out tomorrow?
budget(200000, of: 200000, at: "2026-11-20 09:00", reached: true)
budget(5000,  of: 200000, at: "2026-12-31 23:30")   // reset rolls into next year
budget(0,     of: 200000, at: "2026-11-10 17:00")
print("--- confirmed budget reset (no \"(assumed)\")")
let nowB = at("2026-11-10 17:00")
let budgetJSON = #"{"extra_usage":{"utilization":5.844},"spend":{"used":{"amount_minor":11688,"currency":"USD","exponent":2},"limit":{"amount_minor":200000,"currency":"USD","exponent":2}}}"#
func show(_ label: String, _ s: UsageSnapshot, _ n: Date = nowB) {
  let w = s.window("extra_usage")!
  let f = DateFormatter(); f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"
  print("  \(label.padding(toLength: 30, withPad: " ", startingAt: 0)) reset \(w.resetsAt.map(f.string) ?? "-") assumed=\(w.resetIsAssumed) period=\(w.spend?.period ?? "-")  → \(w.outlook(now: n, calendar: cal))")
}
let plain = try! UsageReader.parseOAuth(Data(budgetJSON.utf8), now: nowB)
show("usage endpoint only", plain)
let withRow = #"{"extra_usage":{"utilization":5.844},"spend":{"used":{"amount_minor":11688,"currency":"USD","exponent":2},"limit":{"amount_minor":200000,"currency":"USD","exponent":2}},"limits":[{"kind":"spend","group":"monthly","percent":6,"resets_at":"2026-11-25T00:00:00.000Z","severity":"normal","is_active":true}]}"#
show("limits row (spend, monthly)", try! UsageReader.parseOAuth(Data(withRow.utf8), now: nowB))
func statusLine(_ json: String) -> UsageSnapshot { try! UsageReader.parseSnapshot(Data(json.utf8)) }
let slFuture = statusLine(#"{"captured_at":1762000000,"rate_limits":{"spend_limit":{"used_percentage":5,"resets_at":\#(Int(at("2026-12-01 00:00").timeIntervalSince1970)),"used_usd":110.5,"limit_usd":2000,"period":"monthly"}}}"#)
show("status line, reset 1 Dec", UsageReader.confirmingBudgetReset(plain, from: slFuture, now: nowB))
let slPast = statusLine(#"{"captured_at":1759000000,"rate_limits":{"spend_limit":{"used_percentage":90,"resets_at":\#(Int(at("2026-11-01 00:00").timeIntervalSince1970))}}}"#)
show("status line, reset passed", UsageReader.confirmingBudgetReset(plain, from: slPast, now: nowB))
let slWeekly = statusLine(#"{"captured_at":1762780000,"rate_limits":{"spend_limit":{"used_percentage":5,"resets_at":\#(Int(at("2026-11-16 00:00").timeIntervalSince1970)),"used_usd":110,"limit_usd":2000,"period":"weekly"}}}"#)
show("status line, weekly cap", UsageReader.confirmingBudgetReset(plain, from: slWeekly, now: nowB))
show("no status line file", UsageReader.confirmingBudgetReset(plain, from: nil, now: nowB))
let slOnly = slFuture.window("extra_usage")!
print("  status-line fallback window: \(slOnly.spend.map { "\($0.used.formatted) of \($0.limit.formatted)" } ?? "no $"), \(String(format: "%.0f%%", slOnly.percent)), assumed=\(slOnly.resetIsAssumed)")
print("--- pace marker tooltip")
for (u, e) in [(41.0, 24.0), (8.0, 9.0), (20.0, 60.0), (95.0, 93.0), (0.0, 0.4)] { print(HumanTime.paceSummary(used: u, expected: e)) }
print("--- menu bar projection")
extension UsageWindow {
    /// As the menu bar item shows it.
    func projection(_ now: Date, asOf: Date? = nil, amount: Bool = false) -> String? { menuBarProjection(forecast(now: now, asOf: asOf), amount: amount) }
}
let wk = at("2026-11-12 05:00"), r5h = at("2026-11-08 15:00")
check("week 48%: runs out, not capped", UsageWindow(key: "seven_day", percent: 48, resetsAt: wk).projection(now), "→120%")
check("week 20%: rounded to 5", UsageWindow(key: "seven_day", percent: 20, resetsAt: wk).projection(now), "→50%")
check("amount on a % limit falls back to %", UsageWindow(key: "seven_day", percent: 20, resetsAt: wk).projection(now, amount: true), "→50%")
check("5h 58% at +20 min: early burst", UsageWindow(key: "five_hour", percent: 58, resetsAt: r5h).projection(at("2026-11-08 10:20")), "→420%")
check("5h 5% at +10 min: too early", UsageWindow(key: "five_hour", percent: 5, resetsAt: r5h).projection(at("2026-11-08 10:10")), nil)
check("5h at 100%: nothing to project", UsageWindow(key: "five_hour", percent: 100, resetsAt: r5h).projection(at("2026-11-08 10:20")), nil)
check("week 0% at +12 h", UsageWindow(key: "seven_day", percent: 0, resetsAt: at("2026-11-15 05:00")).projection(at("2026-11-08 17:00")), nil)
check("no reset time", UsageWindow(key: "seven_day", percent: 48, resetsAt: nil).projection(now), nil)
let bSpend = Spend(used: Money(minor: 41280, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
let bWin = UsageWindow(key: "extra_usage", percent: bSpend.percent, resetsAt: at("2026-12-01 00:00"), spend: bSpend)
check("budget as amount, like the outlook's about $530", bWin.projection(at("2026-11-24 09:51"), amount: true), "→$530")
check("budget as %", bWin.projection(at("2026-11-24 09:51")), "→25%")
// Saved numbers project at the pace up to their fetch time, as the outlook does: 40% two days into the
// week is 20%/day (→140%); taken as current four days in, it would look like 10%/day (→70%).
check("saved numbers project from their fetch time", UsageWindow(key: "seven_day", percent: 40, resetsAt: wk)
    .projection(at("2026-11-09 05:00"), asOf: at("2026-11-07 05:00")), "→140%")
// Rounding never shows less than is already used: 41% with 2 h left ends near 41.5, which rounds to 40.
check("never below the % used", UsageWindow(key: "seven_day", percent: 41, resetsAt: wk).projection(at("2026-11-12 03:00")), "→41%")
check("never below the amount used", bWin.projection(at("2026-11-30 23:00"), amount: true), "→$412")
// The menu bar leaves out the thousands separator (narrow, and budgets stay in four digits); the
// outlook keeps it ("about $1,580").
let bigSpend = Spend(used: Money(minor: 123400, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
let bigWin = UsageWindow(key: "extra_usage", percent: bigSpend.percent, resetsAt: at("2026-12-01 00:00"), spend: bigSpend)
check("no thousands separator in the menu bar", bigWin.projection(at("2026-11-24 09:51"), amount: true), "→$1580")
check("…but the outlook keeps it", bigWin.outlook(now: at("2026-11-24 09:51"), calendar: cal), "Lasts until the reset — on track for about $1,580")
print("--- colour: where a limit lands at the reset (red once it's reached)")
func colour(_ w: UsageWindow, _ n: Date, asOf: Date? = nil) -> String { "\(w.forecast(now: n, asOf: asOf).colour)" }
let half = at("2026-11-08 17:00")   // halfway through the week that resets on 12 Nov, 05:00
check("budget at 76% with a day left, heading for about 76%: green", colour(UsageWindow(key: "extra_usage",
    percent: 75.54, resetsAt: at("2026-12-01 00:00"), spend: Spend(used: Money(minor: 151083, exponent: 2, currency: "USD"),
    limit: Money(minor: 200000, exponent: 2, currency: "USD"))), at("2026-11-30 22:00")), "green")
check("heading for 75%: green", colour(UsageWindow(key: "seven_day", percent: 38, resetsAt: wk), half), "green")
check("heading for 80%: yellow", colour(UsageWindow(key: "seven_day", percent: 40, resetsAt: wk), half), "yellow")
check("heading for 90%: orange", colour(UsageWindow(key: "seven_day", percent: 45, resetsAt: wk), half), "orange")
check("running out before the reset: orange", colour(UsageWindow(key: "seven_day", percent: 48, resetsAt: wk), now), "orange")
check("92% late in the week, heading for 95%: orange", colour(UsageWindow(key: "seven_day", percent: 92, resetsAt: wk),
    at("2026-11-11 20:36")), "orange")
check("limit reached: red", colour(UsageWindow(key: "seven_day", percent: 100, resetsAt: wk), now), "red")
check("budget's spend limit reached: red", colour(UsageWindow(key: "extra_usage", percent: 99.9, resetsAt: at("2026-12-01 00:00"),
    spend: Spend(used: Money(minor: 199800, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"),
    limitReached: true)), at("2026-11-20 09:00")), "red")
check("too early to project: plain", colour(UsageWindow(key: "five_hour", percent: 5, resetsAt: r5h), at("2026-11-08 10:10")), "plain")
check("no reset time: plain", colour(UsageWindow(key: "seven_day", percent: 48, resetsAt: nil), now), "plain")
check("saved numbers: coloured at the pace up to their fetch time", colour(UsageWindow(key: "seven_day", percent: 40, resetsAt: wk),
    at("2026-11-09 05:00"), asOf: at("2026-11-07 05:00")), "orange")
check("extra usage with utilization null: a window from its amounts", premium.window("extra_usage")?.spend?.limit.formatted, "$2,500.00")
check("Fable from a weekly_scoped limits row", premium.window("seven_day_fable").map { "\(Int($0.percent))%" }, "4%")
check("its severity under the same key", premium.severity["seven_day_fable"], "normal")
check("the session's utilization, not the precise value", premium.window("five_hour").map { "\($0.percent)" }, "13.0")
check("extra usage switched off: no window", parse(#"{"five_hour":{"utilization":13.0},"extra_usage":{"is_enabled":false,"monthly_limit":250000,"used_credits":0.0,"utilization":null,"currency":"USD","decimal_places":2}}"#).window("extra_usage")?.key, nil)
// The popup's one line under a bar (popupLine): Sunday 00:49, UTC.
let thu = at("2026-11-12 05:00")
func line(_ w: UsageWindow, same: String? = nil) -> String { w.popupLine(now: now, calendar: cal, sameResetAs: same) }
check("popup: on track, no \"Lasts until the reset\"", line(UsageWindow(key: "seven_day", percent: 20, resetsAt: thu)), "On track for about 50% · resets Thu 05:00")
check("popup: limit reached, the reset once", line(UsageWindow(key: "seven_day", percent: 100, resetsAt: thu)), "Limit reached · resets Thu 05:00")
check("popup: limit reached today, with the time left",
      line(UsageWindow(key: "five_hour", percent: 100, resetsAt: at("2026-11-08 03:20"))), "Limit reached · resets 03:20, in 2 h 31 min")
check("popup: a runout keeps its own wording", line(UsageWindow(key: "seven_day", percent: 48, resetsAt: thu)).hasPrefix("Runs out") ? "runs out" : "other", "runs out")
check("popup: 0% says only the reset", line(UsageWindow(key: "seven_day", percent: 0, resetsAt: at("2026-11-14 05:00"))), "Resets Sat 05:00")
check("popup: tomorrow", line(UsageWindow(key: "five_hour", percent: 0, resetsAt: at("2026-11-09 04:59"))), "Resets tomorrow 04:59")
check("popup: same reset as the row above", line(UsageWindow(key: "seven_day_fable", percent: 20, resetsAt: thu), same: "the week"),
      "On track for about 50% · resets with the week")
check("popup: no reset, no line", line(UsageWindow(key: "seven_day", percent: 30, resetsAt: nil)), "")
check("popup: reset on the amounts' line, outlook alone below",
      UsageWindow(key: "seven_day", percent: 20, resetsAt: thu).popupLine(now: now, calendar: cal, resetShown: false), "On track for about 50%")
check("popup: nothing below when it only said the reset",
      UsageWindow(key: "seven_day", percent: 0, resetsAt: thu).popupLine(now: now, calendar: cal, resetShown: false), "")
let dec1 = at("2026-12-01 00:00")
func budget(_ used: Int64, assumed: Bool) -> UsageWindow {
    let spend = Spend(used: Money(minor: used, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
    return UsageWindow(key: "extra_usage", percent: spend.percent, resetsAt: dec1, spend: spend, resetIsAssumed: assumed)
}
check("popup: an assumed reset is marked for the footnote", budget(41280, assumed: true).popupReset(now: now, calendar: cal), "resets 1 Dec*")
check("popup: a confirmed one isn't", budget(41280, assumed: false).popupReset(now: now, calendar: cal), "resets 1 Dec")
check("popup: a runout marks its assumed reset", budget(160000, assumed: true).popupLine(now: now, calendar: cal).hasSuffix("reset*") ? "marked" : budget(160000, assumed: true).popupLine(now: now, calendar: cal), "marked")
check("popup: whole units from $1,000", Money(minor: 400000, exponent: 2, currency: "USD").formatted(whole: true), "$4,000")
check("popup: nearest unit, so used and left add up", [Money(minor: 41280, exponent: 2, currency: "USD"), Money(minor: 158720, exponent: 2, currency: "USD")]
      .map { $0.formatted(whole: true) }.joined(separator: " + "), "$413 + $1,587")
check("popup: cents below", Money(minor: 1240, exponent: 2, currency: "USD").formatted(whole: false), "$12.40")
print("--- full: one meaning everywhere")
// A session or week shows 100% from 99.5%, so it's full from there; a $ limit once the money is gone or Claude says so.
let nearlyWeek = UsageWindow(key: "seven_day", percent: 99.6, resetsAt: wk), wed = at("2026-11-11 05:00")
check("week at 99.6%: the popup says it's reached", nearlyWeek.popupLine(now: wed, calendar: cal), "Limit reached · resets tomorrow 05:00")
check("week at 99.6%: so does the CLI", nearlyWeek.outlook(now: wed, calendar: cal), "Limit reached — resets tomorrow at 05:00")
let nearlyBudget = budget(199200, assumed: false), nov24 = at("2026-11-24 09:51")
check("$1,992 of $2,000 isn't used up", nearlyBudget.popupLine(now: nov24, calendar: cal).hasPrefix("Runs out") ? "runs out" : "other", "runs out")
check("…but red, as from 99.5% before", colour(nearlyBudget, nov24), "red")
var saidReached = Spend(used: Money(minor: 194000, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
saidReached.limitReached = true
check("forecast: $1,992 of $2,000 runs out", state(nearlyBudget, nov24).hasPrefix("runs out") ? "runs out" : state(nearlyBudget, nov24), "runs out")
let reachedAt97 = UsageWindow(key: "extra_usage", percent: 97, resetsAt: dec1, spend: saidReached)
check("Claude says a budget at 97% is reached: used up", reachedAt97.popupLine(now: nov24, calendar: cal), "Budget used up · resets 1 Dec")
check("forecast: reached, as Claude says", state(reachedAt97, nov24), "full")
check("…with no projection", reachedAt97.projection(nov24), nil)
print("--- extra usage at $0 with a forecast (early in a month)")
/// Extra usage of a $50 limit, projected from the hours at 100%.
func extraUsage(_ usedMinor: Int64, lands: Double?, runsOut: Date? = nil) -> UsageWindow {
    let s = Spend(used: Money(minor: usedMinor, exponent: 2, currency: "USD"), limit: Money(minor: 5000, exponent: 2, currency: "USD"))
    var w = UsageWindow(key: "extra_usage", percent: s.percent, resetsAt: dec1, spend: s)
    w.extraForecast = ExtraForecast(endPercent: lands, runsOutAt: runsOut, perHour: lands == nil ? nil : 100, hoursAhead: 20, fullShare: 0.1)
    return w
}
let nov2 = at("2026-11-02 09:00")
let quiet = extraUsage(0, lands: 40), heavyExtra = extraUsage(0, lands: 140, runsOut: at("2026-11-20 10:00"))
check("forecast: from the hours at 100%, not the month's pace", state(quiet, nov2), "lasts, lands 40%")
check("forecast: running out", state(heavyExtra, nov2), "runs out 20 Nov 10:00, lands 140%")
check("forecast: no hour at 100% recorded", state(extraUsage(1000, lands: nil), nov2), "no hours at 100%")
check("$0, heading for 40%: the popup says so", quiet.popupLine(now: nov2, calendar: cal), "On track for about $20 · resets 1 Dec")
check("…the menu bar too", quiet.projection(nov2, amount: true), "→$20")
check("…in green", colour(quiet, nov2), "green")
check("$0, running out: orange, like the popup's warning", colour(heavyExtra, nov2), "orange")
check("$0 and nothing to project from: still plain", colour(extraUsage(0, lands: nil), nov2), "plain")
check("a budget at $0 without an earlier period has no projection", budget(0, assumed: false).projection(at("2026-11-10 09:00")), nil)
print("--- a projection is never below what's used")
let late = UsageWindow(key: "seven_day", percent: 41, resetsAt: wk)
check("41% with 2 h left: the popup, as the menu bar's →41%", late.popupLine(now: at("2026-11-12 03:00"), calendar: cal), "On track for about 41% · resets 05:00")
check("41% with 2 h left: the CLI", late.outlook(now: at("2026-11-12 03:00"), calendar: cal), "Lasts until the reset — on track for about 41%")
check("$412.80 used, an hour left: the popup, as its $413 used", bWin.popupLine(now: at("2026-11-30 23:00"), calendar: cal), "On track for about $413 · resets Tue 1 Dec")
if failures > 0 { exit(1) }
