import Foundation
// History recording: spacing, resets, stale fallbacks, pruning, file round trip.
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
func at(_ s: String) -> Date { let f = DateFormatter(); f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd HH:mm"; return f.date(from: s)! }
func snap(_ t: String, _ pairs: [(String, Double)]) -> UsageSnapshot {
  UsageSnapshot(source: .oauth, capturedAt: at(t), windows: pairs.map { UsageWindow(key: $0.0, percent: $0.1, resetsAt: nil) })
}
var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }

var h = UsageHistory()
h.record(snap("2026-11-10 10:00", [("five_hour", 10), ("seven_day", 40)]))
h.record(snap("2026-11-10 10:05", [("five_hour", 12), ("seven_day", 40)]))   // 5 min later: skipped
check("first fetch records one point per window", h.series("five_hour", from: .distantPast).count == 1 && h.series("seven_day", from: .distantPast).count == 1)
h.record(snap("2026-11-10 10:10", [("five_hour", 15), ("seven_day", 41)]))   // 10 min: recorded
check("10 minutes later is recorded", h.series("five_hour", from: .distantPast).count == 2)
h.record(snap("2026-11-10 10:12", [("five_hour", 0), ("seven_day", 41)]))    // reset: drop recorded at once
check("a reset (drop) is recorded even within 10 minutes", h.series("five_hour", from: .distantPast).last?.percent == 0)
check("…but the unchanged window is not", h.series("seven_day", from: .distantPast).count == 2)
h.record(snap("2026-11-10 09:00", [("five_hour", 50)]))                       // stale status-line fallback
check("an older snapshot is ignored", h.series("five_hour", from: .distantPast).allSatisfy { $0.percent != 50 })

let spend = Spend(used: Money(minor: 11688, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
var hb = UsageHistory()
hb.record(UsageSnapshot(source: .oauth, capturedAt: at("2026-11-10 17:00"),
                        windows: [UsageWindow(key: "extra_usage", percent: spend.percent, resetsAt: nil, spend: spend)]))
check("budget points keep the money used", hb.points.first?.usedMinor == 11688)

// Old points are kept; past 60 days thinned to the highest point per window per hour.
var hp = UsageHistory(points: [
    HistoryPoint(t: at("2025-06-01 00:00"), key: "seven_day", percent: 5),      // over a year old: kept
    HistoryPoint(t: at("2026-08-01 10:00"), key: "seven_day", percent: 90),     // one hour, three points:
    HistoryPoint(t: at("2026-08-01 10:20"), key: "seven_day", percent: 98),     // the highest stays (the peak
    HistoryPoint(t: at("2026-08-01 10:40"), key: "seven_day", percent: 2),      // before a reset)
    HistoryPoint(t: at("2026-08-01 10:30"), key: "five_hour", percent: 40),     // another window, same hour
    HistoryPoint(t: at("2026-08-01 11:10"), key: "seven_day", percent: 3),      // the next hour: the reset shows
    HistoryPoint(t: at("2026-10-01 10:00"), key: "seven_day", percent: 6),      // under 60 days: full detail
    HistoryPoint(t: at("2026-10-01 10:10"), key: "seven_day", percent: 7)])
hp.record(snap("2026-11-10 12:00", [("seven_day", 8)]))
check("old points are kept, thinned to the hourly peak past 60 days",
      hp.series("seven_day", from: .distantPast).map(\.percent) == [5, 98, 3, 6, 7, 8]
      && hp.series("five_hour", from: .distantPast).map(\.percent) == [40])
var hq = hp; hq.prune(now: at("2026-11-10 12:00"))
check("thinning twice changes nothing", hq == hp)

// Looking back: one summary per reset-to-reset period.
let weekNow = UsageWindow(key: "seven_day", percent: 30, resetsAt: at("2026-11-19 05:00"))
let past = UsageHistory(points: [
    HistoryPoint(t: at("2026-10-30 12:00"), key: "seven_day", percent: 20),    // 29 Oct – 5 Nov: from Thu noon
    HistoryPoint(t: at("2026-11-04 12:00"), key: "seven_day", percent: 70),
    HistoryPoint(t: at("2026-11-06 10:00"), key: "seven_day", percent: 40),    // 5–12 Nov: runs out on the 10th
    HistoryPoint(t: at("2026-11-10 14:00"), key: "seven_day", percent: 100),
    HistoryPoint(t: at("2026-11-11 09:00"), key: "seven_day", percent: 100),
    HistoryPoint(t: at("2026-11-12 06:00"), key: "seven_day", percent: 2),     // 12–19 Nov: this week
    HistoryPoint(t: at("2026-11-15 06:00"), key: "seven_day", percent: 30),
    HistoryPoint(t: at("2026-11-11 09:00"), key: "five_hour", percent: 99)])   // another window: not counted
let ps = past.periods(of: weekNow)
check("periods newest first, one per week with anything recorded",
      ps.map(\.start) == [at("2026-11-12 05:00"), at("2026-11-05 05:00"), at("2026-10-29 05:00")])
check("a week's peak and when it ran out, how early",
      ps[1].peak == 100 && ps[1].ranOutAt == at("2026-11-10 14:00") && ps[1].early == 39 * 3600)
check("a week that didn't run out", ps[2].peak == 70 && ps[2].ranOutAt == nil)
check("how much of a week was recorded", abs(ps[2].covered - 5.0 / 7) < 0.001)
check("no periods without history", UsageHistory().periods(of: weekNow).isEmpty)
let budgetNow = UsageWindow(key: "extra_usage", percent: 10, resetsAt: at("2026-12-01 00:00"),
                            spend: Spend(used: Money(minor: 100, exponent: 2, currency: "USD"),
                                         limit: Money(minor: 1000, exponent: 2, currency: "USD")))
check("budget periods are calendar months",
      UsageHistory.periodStart(of: budgetNow, back: 0) == at("2026-11-01 00:00")
      && UsageHistory.periodStart(of: budgetNow, back: 1) == at("2026-10-01 00:00"))

// Hitting the 5 h limit.
let sessions = UsageHistory(points: [
    HistoryPoint(t: at("2026-11-17 13:00"), key: "five_hour", percent: 60),
    HistoryPoint(t: at("2026-11-17 14:20"), key: "five_hour", percent: 100),    // hit
    HistoryPoint(t: at("2026-11-17 15:50"), key: "five_hour", percent: 100),
    HistoryPoint(t: at("2026-11-17 16:00"), key: "five_hour", percent: 0),      // reset: blocked 1 h 40 min
    HistoryPoint(t: at("2026-11-18 10:00"), key: "five_hour", percent: 99.6),   // hit
    HistoryPoint(t: at("2026-11-18 11:00"), key: "five_hour", percent: 100),
    HistoryPoint(t: at("2026-11-18 19:00"), key: "five_hour", percent: 10),     // asleep: reset time unknown
    HistoryPoint(t: at("2026-11-19 09:00"), key: "seven_day", percent: 100),    // another limit
    HistoryPoint(t: at("2026-11-19 09:30"), key: "five_hour", percent: 100)])   // still at 100%
let hits = sessions.limitHits()
check("each session that reached 100% counts once", hits.map(\.at) == [at("2026-11-17 14:20"), at("2026-11-18 10:00"), at("2026-11-19 09:30")])
check("blocked until the reset", hits[0].resetAt == at("2026-11-17 16:00") && hits[0].blocked == 100 * 60 && !hits[0].atLeast)
check("reset unknown after a gap: at least until the last 100%", hits[1].resetAt == nil && hits[1].atLeast && hits[1].blocked == 3600)
check("still blocked", hits[2].resetSeen == nil)
check("session resets: the first point after each drop",
      sessions.resets() == [at("2026-11-17 16:00"), at("2026-11-18 19:00")]
      && sessions.resets(from: at("2026-11-18 00:00")) == [at("2026-11-18 19:00")])
check("hits within a time span", sessions.limitHits(from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00")).count == 1)

// The budget's Day view: one day, starting at what was already used at its start.
func bp(_ t: String, _ minor: Int64, estimated: Bool? = nil) -> HistoryPoint {
    HistoryPoint(t: at(t), key: "extra_usage", percent: Double(minor) / 2000, usedMinor: minor, estimated: estimated)
}
let budgetPts = [bp("2026-11-17 22:00", 10000), bp("2026-11-18 09:00", 12000), bp("2026-11-18 15:00", 15000), bp("2026-11-19 01:00", 16000)]
let oneDay = UsageHistory.budgetDay(budgetPts, from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00"))
check("budget day: starts at 00:00 with the amount used before",
      oneDay.first?.t == at("2026-11-18 00:00") && oneDay.first?.usedMinor == 10000 && oneDay.count == 3 && oneDay.last?.usedMinor == 15000)
check("budget day: what was spent that day", UsageHistory.spent(oneDay) == 5000)
let resetDay = UsageHistory.budgetDay([bp("2026-11-30 22:00", 90000), bp("2026-12-01 00:30", 500), bp("2026-12-01 10:00", 3000)],
                                      from: at("2026-11-30 23:00"), to: at("2026-12-01 23:00"))
check("budget day across the reset: drops to the new period's amount",
      resetDay.map(\.usedMinor) == [90000, 500, 3000] && UsageHistory.spent(resetDay) == 3000)
let lateDay = UsageHistory.budgetDay([bp("2026-11-18 09:00", 12000), bp("2026-11-18 15:00", 15000)],
                                     from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00"))
check("budget day without an earlier point starts at the first one", lateDay.first?.t == at("2026-11-18 09:00") && lateDay.count == 2)
check("budget day with nothing recorded in it: only the amount at its start, or nothing",
      UsageHistory.budgetDay([bp("2026-11-17 10:00", 100)], from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00")).count == 1
      && UsageHistory.budgetDay([], from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00")).isEmpty)
check("budget day: an estimated amount at the start stays estimated",
      UsageHistory.budgetDay([bp("2026-11-17 23:40", 9000, estimated: true), bp("2026-11-18 01:00", 9500)],
                             from: at("2026-11-18 00:00"), to: at("2026-11-19 00:00")).first?.estimated == true)

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("usagemeter-test-\(getpid())")
let url = dir.appendingPathComponent("history.json")
try! h.save(to: url)
check("save and load round-trip", UsageHistory.load(from: url) == h)
try! Data("not json".utf8).write(to: url)
check("an unreadable file loads as empty", UsageHistory.load(from: url).points.isEmpty)
check("a missing file loads as empty", UsageHistory.load(from: dir.appendingPathComponent("nope.json")).points.isEmpty)
// Filling gaps from Claude Code's logs, and daily totals (UTC days).
func bp(_ t: String, _ minor: Int64) -> HistoryPoint { HistoryPoint(t: at(t), key: "extra_usage", percent: 0, usedMinor: minor) }
let period = at("2026-11-01 00:00")
let recorded = [bp("2026-11-10 18:00", 13000), bp("2026-11-10 18:10", 13100), bp("2026-11-10 22:00", 14000)]
check("the stretch before the first record is a gap, and so is a 4-hour pause",
      UsageHistory.gaps(in: recorded, periodStart: period) == [
        HistoryGap(start: period, end: at("2026-11-10 18:00"), fromMinor: 0, toMinor: 13000),
        HistoryGap(start: at("2026-11-10 18:10"), end: at("2026-11-10 22:00"), fromMinor: 13100, toMinor: 14000)])
let logs = [UsageWeight(t: at("2026-11-02 12:00"), weight: 1), UsageWeight(t: at("2026-11-05 12:00"), weight: 3)]
let filled = UsageHistory.filledBudget(recorded, periodStart: period, weights: logs, limitMinor: 200000)
let est = filled.filter { $0.estimated == true }
check("every filled point is estimated, from the period start at zero",
      filled.allSatisfy { recorded.contains($0) || $0.estimated == true } && est.first?.t == period && est.first?.usedMinor == 0)
check("the estimate is shaped by the logs", filled.first { $0.t == at("2026-11-02 12:00") }?.usedMinor == 3250)
check("…and ends exactly at the first recorded amount", est.filter { $0.t < at("2026-11-10 18:00") }.last?.usedMinor == 13000)
let active = est.filter { $0.idle != true }.map(\.t)
check("only the steps with Claude Code activity are not idle",
      active == [at("2026-11-02 12:00"), at("2026-11-05 12:00")])
let between = filled.first { $0.t == at("2026-11-03 12:00") }
check("quiet time is flat and idle", between?.usedMinor == 3250 && between?.idle == true
      && est.filter { $0.t < at("2026-11-02 12:00") }.allSatisfy { $0.usedMinor == 0 && $0.idle == true })
check("a gap with no log activity stays a gap", filled.allSatisfy { $0.t.isAtOrBefore(at("2026-11-10 18:10")) || recorded.contains($0) })
check("recorded points are kept as they are", recorded.allSatisfy(filled.contains))
check("no logs: nothing is filled", UsageHistory.filledBudget(recorded, periodStart: period, weights: [], limitMinor: 200000) == recorded)

let days = UsageHistory.dailySpend(filled, calendar: cal)
func day(_ d: String) -> DaySpend? { days.first { $0.day == at("\(d) 00:00") } }
check("daily totals follow the estimate", day("2026-11-02")?.usedMinor == 3250 && day("2026-11-05")?.usedMinor == 9750)
check("…and say which part is estimated", day("2026-11-05")?.estimatedMinor == 9750 && day("2026-11-10")?.estimatedMinor == 0)
check("the recorded day adds up", day("2026-11-10")?.usedMinor == 1000)
check("quiet days inside the estimate are known zeros", day("2026-11-03")?.usedMinor == 0)
check("all days add up to the total", days.reduce(0) { $0 + $1.usedMinor } == 14000)

let unfilled = UsageHistory.dailySpend(recorded, calendar: cal)
check("without an estimate, the first day counts only from the first record",
      unfilled.first?.countsFrom == at("2026-11-10 18:00") && unfilled.first?.usedMinor == 1000)
let pause = UsageHistory.dailySpend([bp("2026-11-07 10:00", 1000), bp("2026-11-09 09:00", 2000)], calendar: cal)
check("after days with no data, the next day says what it includes",
      pause.last?.day == at("2026-11-09 00:00") && pause.last?.includesSince == at("2026-11-07 10:00"))
let reset = UsageHistory.dailySpend([bp("2026-11-30 22:00", 5000), bp("2026-11-30 23:00", 5200), bp("2026-12-01 01:00", 300)], calendar: cal)
check("after a reset, the new amount counts as spent since it", reset.last?.usedMinor == 300 && reset.first?.usedMinor == 200)

// Per day in local days, like the Day view.
var zrh = Calendar(identifier: .gregorian); zrh.timeZone = TimeZone(identifier: "Europe/Zurich")!
var nyc = Calendar(identifier: .gregorian); nyc.timeZone = TimeZone(identifier: "America/New_York")!
let localDays = UsageHistory.dailySpend([bp("2026-11-17 21:00", 1000), bp("2026-11-17 22:30", 1200), bp("2026-11-17 23:30", 1500)], calendar: zrh)
check("per day: 23:30 UTC counts on the next local day in Zurich",
      localDays.map(\.day) == [at("2026-11-16 23:00"), at("2026-11-17 23:00")] && localDays.map(\.usedMinor) == [200, 300])
let zrhDays = UsageHistory.periodDays(start: at("2026-11-01 00:00"), end: at("2026-12-01 00:00"), calendar: zrh)
check("a month's local days in Zurich: 1 to 30 Nov (1 Dec 00:00-01:00 belongs to 1 Dec's bar)",
      zrhDays.count == 30 && zrhDays.first == at("2026-10-31 23:00") && zrhDays.last == at("2026-11-29 23:00"))
let nycDays = UsageHistory.periodDays(start: at("2026-11-01 00:00"), end: at("2026-12-01 00:00"), calendar: nyc)
check("a month's local days in New York: 1 to 30 Nov (the reset is at 19:00 on 30 Nov)",
      nycDays.count == 30 && nycDays.first == at("2026-11-01 04:00") && nycDays.last == at("2026-11-30 05:00"))
check("a month's UTC days are its calendar days",
      UsageHistory.periodDays(start: at("2026-11-01 00:00"), end: at("2026-12-01 00:00"), calendar: cal).count == 30)

/// The account reading of `s`, with nothing else known unless given.
func reading(_ s: UsageSnapshot, _ h: UsageHistory = UsageHistory(), log: AccountLog = AccountLog(), seen: Date? = nil) -> AccountReading {
  AccountReading(s, history: h, log: log, seenReset: seen)
}

// Seeing the budget reset: a fall close to 00:00 UTC on the 1st confirms the assumed date.
func seen(_ pts: [HistoryPoint]) -> SeenReset { UsageHistory(points: pts).seenBudgetReset() }
check("a fall at 00:00 UTC on the 1st confirms the reset",
      seen([bp("2026-11-30 23:40", 19000), bp("2026-11-30 23:50", 19050), bp("2026-12-01 00:05", 0)]) == .monthStart(at("2026-12-01 00:00")))
check("the fall may land a little after midnight with some spending",
      seen([bp("2026-11-30 23:55", 19000), bp("2026-12-01 00:15", 400)]) == .monthStart(at("2026-12-01 00:00")))
check("no fall: nothing seen", seen([bp("2026-11-30 23:50", 19000), bp("2026-12-01 00:05", 19100)]) == .unknown)
check("asleep over midnight: too long a gap to tell",
      seen([bp("2026-11-30 22:00", 19000), bp("2026-12-01 07:00", 0)]) == .unknown)
check("a fall in mid-month says the assumption is wrong",
      seen([bp("2026-12-14 09:00", 5000), bp("2026-12-14 09:10", 0)]) == .elsewhere(at("2026-12-14 09:10")))
check("a small correction isn't a reset", seen([bp("2026-12-14 09:00", 5000), bp("2026-12-14 09:10", 4990)]) == .unknown)
check("estimated points never count",
      seen([bp("2026-11-30 23:55", 19000), HistoryPoint(t: at("2026-12-01 00:05"), key: "extra_usage", percent: 0, usedMinor: 0, estimated: true)]) == .unknown)
check("the newest fall wins",
      seen([bp("2026-11-14 09:00", 5000), bp("2026-11-14 09:10", 0), bp("2026-11-30 23:55", 9000), bp("2026-12-01 00:05", 10)]) == .monthStart(at("2026-12-01 00:00")))

let budget = Spend(used: Money(minor: 100, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD"))
let assumed = UsageSnapshot(source: .oauth, capturedAt: at("2026-12-02 10:00"), windows: [
  UsageWindow(key: "extra_usage", percent: 0.05, resetsAt: at("2027-01-01 00:00"), spend: budget, resetIsAssumed: true)])
let confirmed = reading(assumed, seen: at("2026-12-01 00:00")).snapshot?.window("extra_usage")
check("a seen reset drops (assumed) and keeps the date",
      confirmed?.resetIsAssumed == false && confirmed?.resetSeen == at("2026-12-01 00:00") && confirmed?.resetsAt == at("2027-01-01 00:00"))
check("nothing seen: still assumed", reading(assumed, seen: nil).snapshot?.window("extra_usage")?.resetIsAssumed == true)
var withFields = assumed; withFields.sessionDollarFields = "limit_dollars: number"
let fromStatusLine = UsageSnapshot(source: .statusLine, capturedAt: at("2026-12-02 10:00"), windows: [
  UsageWindow(key: "extra_usage", percent: 0.05, resetsAt: at("2027-01-01 00:00"), spend: budget)])
check("a reset from the status line keeps the session's $ fields",
      UsageReader.confirmingBudgetReset(withFields, from: fromStatusLine, now: at("2026-12-02 10:00")).sessionDollarFields == "limit_dollars: number")
var weekly = budget; weekly.period = "weekly"
let weeklySnap = UsageSnapshot(source: .oauth, capturedAt: at("2026-12-02 10:00"), windows: [
  UsageWindow(key: "extra_usage", percent: 0.05, resetsAt: at("2026-12-07 00:00"), spend: weekly, resetIsAssumed: true)])
check("a monthly reset says nothing about a weekly budget",
      reading(weeklySnap, seen: at("2026-12-01 00:00")).snapshot?.window("extra_usage")?.resetIsAssumed == true)

// Last period's pace: early projections start from it instead of "Too early to project".
let dec = UsageWindow(key: "extra_usage", percent: 0.75, resetsAt: at("2027-01-01 00:00"),
                      spend: Spend(used: Money(minor: 1500, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD")))
let nov = UsageHistory(points: [bp("2026-11-10 12:00", 20000), bp("2026-11-30 23:50", 60000), bp("2026-12-01 00:05", 0)])
let novPace = nov.priorPace(for: dec)
check("last month's pace: November's total over the time it covers",
      novPace.map { abs($0 - 30 / at("2026-11-30 23:50").timeIntervalSince(at("2026-11-01 00:00"))) < 1e-12 } ?? false)
check("no pace when the history covers less than a quarter of last month",
      UsageHistory(points: [bp("2026-11-06 12:00", 20000)]).priorPace(for: dec) == nil)
check("a third of last month is enough",
      UsageHistory(points: [bp("2026-11-10 12:00", 20000)]).priorPeriod(for: dec)?.back == 1)
check("no pace for the 5 h session", nov.priorPace(for: UsageWindow(key: "five_hour", percent: 5, resetsAt: at("2026-12-01 05:00"))) == nil)
var early = dec; early.priorPace = novPace
let day1 = at("2026-12-01 03:00")
/// Where a limit lands when it lasts, or when it runs out: nil in any other state.
func lands(_ w: UsageWindow?, _ now: Date, asOf: Date? = nil) -> Double? {
  switch w?.forecast(now: now, asOf: asOf).state { case let .lasts(p): p; case let .runsOut(_, p): p; default: nil }
}
func runsOut(_ w: UsageWindow?, _ now: Date) -> Bool { if case .runsOut = w?.forecast(now: now).state { true } else { false } }
check("3 h into the month: projects instead of 'too early'",
      lands(early, day1) != nil && early.forecast(now: day1).fromEarlierPeriod && dec.forecast(now: day1).state == .tooEarly)
let endPct = lands(early, day1) ?? 0
check("…to about last month's total plus a little for the busy start (\(Int(endPct * 20))$)", (31...40).contains(endPct))
check("…and says so", early.outlook(now: day1, calendar: cal) == "At last month's pace: about $720 by the reset")
let rampEnd = at("2026-12-01 00:00").addingTimeInterval(31 * 86400 * 0.15)
var atRamp = early; atRamp = UsageWindow(key: "extra_usage", percent: 10, resetsAt: early.resetsAt, spend: early.spend, priorPace: novPace)
check("at 15% of the month the pace is this month's own (no jump)",
      abs((lands(atRamp, rampEnd) ?? 0) - 10 / 0.15) < 1e-9 && !atRamp.forecast(now: rampEnd).fromEarlierPeriod)
var heavy = early; heavy.priorPace = 150 / (30 * 86400.0)
check("a heavy last month projects running out, in plain words",
      heavy.outlook(now: day1, calendar: cal).hasPrefix("At last month's pace: runs out") && runsOut(heavy, day1))
var fresh = early; fresh = UsageWindow(key: "extra_usage", percent: 0, resetsAt: early.resetsAt, spend: early.spend, priorPace: novPace)
check("right after the reset, with nothing spent yet, it still projects",
      lands(fresh, at("2026-12-01 00:10")) != nil && fresh.forecast(now: at("2026-12-01 00:10")).fromEarlierPeriod)
let wk = UsageHistory(points: [HistoryPoint(t: at("2026-11-11 04:50"), key: "seven_day", percent: 70)])
var week = UsageWindow(key: "seven_day", percent: 4, resetsAt: at("2026-11-18 05:00"))
week.priorPace = wk.priorPace(for: week)
check("the weekly limit uses last week's final percentage",
      week.outlook(now: at("2026-11-11 09:00"), calendar: cal).hasPrefix("At last week's pace:"))
// Last week barely recorded (Mac off): the week before stands in, and the outlook says so.
let older = UsageHistory(points: [HistoryPoint(t: at("2026-11-03 20:00"), key: "seven_day", percent: 50),
                                  HistoryPoint(t: at("2026-11-04 06:00"), key: "seven_day", percent: 2)])
let olderPrior = older.priorPeriod(for: week)
check("an earlier week stands in when last week has too little (\(olderPrior?.back ?? 0) back)",
      olderPrior?.back == 2 && olderPrior.map { abs($0.pace - 50 / at("2026-11-03 20:00").timeIntervalSince(at("2026-10-28 05:00"))) < 1e-12 } ?? false)
var weekOlder = week; weekOlder.priorPace = olderPrior?.pace; weekOlder.priorPeriodsBack = olderPrior?.back ?? 1
check("…and the outlook names it as an earlier week",
      weekOlder.outlook(now: at("2026-11-11 09:00"), calendar: cal).hasPrefix("At an earlier week's pace:"))
check("no stand-in beyond what the history holds",
      UsageHistory(points: [HistoryPoint(t: at("2026-11-04 06:00"), key: "seven_day", percent: 2)]).priorPeriod(for: week) == nil)

// Saved numbers: the outlook projects from when they were fetched, not from now.
let novBudget = UsageWindow(key: "extra_usage", percent: 14.519, resetsAt: at("2026-12-01 00:00"),
                            spend: Spend(used: Money(minor: 29038, exponent: 2, currency: "USD"), limit: Money(minor: 200000, exponent: 2, currency: "USD")))
let fetched = at("2026-11-13 23:11"), monday = at("2026-11-16 09:00")
check("saved numbers project at the pace up to their fetch time",
      novBudget.outlook(now: monday, asOf: fetched, calendar: cal) == "Lasts until the reset — on track for about $670")
check("…while treating them as current projects lower (no spending since)",
      (lands(novBudget, monday) ?? 0) < (lands(novBudget, monday, asOf: fetched) ?? 0))
let fast = UsageWindow(key: "seven_day", percent: 80, resetsAt: at("2026-11-17 05:00"))
check("saved numbers whose pace ran out since: may be used up by now",
      fast.forecast(now: at("2026-11-16 20:00"), asOf: at("2026-11-14 05:00")).mayBeOutByNow)

// The log reader: dedupes streamed lines, skips unpriced models and times outside the range.
let logDir = dir.appendingPathComponent("projects/p")
try! FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
func line(_ id: String, _ ts: String, _ model: String) -> String {
  #"{"type":"assistant","timestamp":"\#(ts)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"\#(model)","content":[{"type":"text","text":"never read"}],"usage":{"input_tokens":1000,"output_tokens":1000,"cache_read_input_tokens":1000000,"cache_creation_input_tokens":1000,"cache_creation":{"ephemeral_1h_input_tokens":1000,"ephemeral_5m_input_tokens":0}}}}"#
}
let jsonl = [line("1", "2026-11-05T10:00:00.000Z", "claude-opus-5-5"), line("1", "2026-11-05T10:00:00.000Z", "claude-opus-5-5"),
             line("2", "2026-11-05T11:00:00Z", "<synthetic>"), line("3", "2026-10-20T10:00:00.000Z", "claude-sonnet-5-5"),
             #"{"type":"user","message":{"content":"hi"}}"#, "not json"].joined(separator: "\n")
try! Data(jsonl.utf8).write(to: logDir.appendingPathComponent("s.jsonl"))
let w = ClaudeCodeLogs.weights(from: period, to: at("2026-11-11 00:00"), root: dir.appendingPathComponent("projects"))
check("log reader counts each request once, priced models only, in range only", w.count == 1 && w.first?.t == at("2026-11-05 10:00"))
check("list-price cost of an Opus 5.5 request", abs((w.first?.weight ?? 0) - 0.232) < 1e-9)
check("unknown versions are priced by family", ClaudeCodeLogs.cost(model: "claude-opus-9", usage: ["output_tokens": 1_000_000]) == 20)
try? FileManager.default.removeItem(at: dir)

// MARK: Last good response
let lastURL = FileManager.default.temporaryDirectory.appendingPathComponent("usage-meter-last-\(UUID().uuidString).json")
let response = #"{"five_hour":{"utilization":35,"resets_at":"2026-11-12T22:00:00Z"},"seven_day":{"utilization":22,"resets_at":"2026-11-19T04:00:00Z"},"account_note":{"name":"someone"},"spend":{"used":{"amount_minor":1},"limit":{"amount_minor":2},"balance":{"amount_minor":777}},"limits":[]}"#
LastUsage.save(Data(response.utf8), capturedAt: at("2026-11-12 18:00"), to: lastURL)
let savedText = (try? String(contentsOf: lastURL, encoding: .utf8)) ?? ""
check("last response keeps only the usage part", savedText.contains("seven_day") && !savedText.contains("someone") && !savedText.contains("777"))
let soon = LastUsage.load(from: lastURL, now: at("2026-11-12 19:00"))
check("loads both limits before any reset, with the original time",
      soon?.windows.map(\.key) == ["five_hour", "seven_day"] && soon?.capturedAt == at("2026-11-12 18:00"))
let later = LastUsage.load(from: lastURL, now: at("2026-11-13 09:00"))
check("leaves out the session once it has reset", later?.windows.map(\.key) == ["seven_day"] && later?.windows.first?.percent == 22)
check("nothing once every limit has reset", LastUsage.load(from: lastURL, now: at("2026-11-20 09:00")) == nil)
check("nothing without a file", LastUsage.load(from: lastURL.appendingPathExtension("missing")) == nil)
// A session with extra usage sent without utilization and Fable only as a limits row: both kept.
let sessionResponse = #"{"five_hour":{"utilization":20,"resets_at":"2026-11-12T22:00:00Z"},"extra_usage":{"is_enabled":true,"utilization":null,"used_credits":1250,"monthly_limit":5000,"currency":"USD","decimal_places":2},"limits":[{"kind":"weekly_scoped","percent":4,"resets_at":"2026-11-18T05:00:00Z","scope":{"model":{"display_name":"Fable"}}}]}"#
LastUsage.save(Data(sessionResponse.utf8), capturedAt: at("2026-11-12 18:00"), to: lastURL)
let savedSession = LastUsage.load(from: lastURL, now: at("2026-11-12 19:00"))
check("saved numbers keep extra usage without utilization and Fable from its row",
      savedSession?.windows.map(\.key) == ["extra_usage", "five_hour", "seven_day_fable"]
      && savedSession?.window("seven_day_fable")?.percent == 4 && savedSession?.window("extra_usage")?.spend?.used.minor == 1250)
check("the session's $ fields: nothing while null",
      (try? UsageReader.parseOAuth(Data(sessionResponse.replacingOccurrences(of: #""resets_at":"2026-11-12T22:00:00Z"}"#,
          with: #""resets_at":"2026-11-12T22:00:00Z","limit_dollars":null,"used_dollars":null,"remaining_dollars":null}"#).utf8)))?.sessionDollarFields == nil)
check("…their types once one isn't, never the amounts",
      (try? UsageReader.parseOAuth(Data(#"{"five_hour":{"utilization":20,"limit_dollars":150.5,"used_dollars":30,"remaining_dollars":null}}"#.utf8)))?.sessionDollarFields
      == "limit_dollars: number, used_dollars: number, remaining_dollars: null")
let offResponse = sessionResponse.replacingOccurrences(of: #""is_enabled":true"#, with: #""is_enabled":false"#)
LastUsage.save(Data(offResponse.utf8), capturedAt: at("2026-11-12 18:00"), to: lastURL)
check("…and extra usage stays off when it was off", LastUsage.load(from: lastURL, now: at("2026-11-12 19:00"))?.window("extra_usage") == nil)
try? FileManager.default.removeItem(at: lastURL)

// The menu bar's amount: whole units, rounded down (what has been spent, not more), no thousands separator.
check("whole units for the menu bar",
      Money(minor: 41280, exponent: 2, currency: "USD").wholeUnits == "$412"
      && Money(minor: 100099, exponent: 2, currency: "EUR").wholeUnits == "€1000"
      && Money(minor: 99, exponent: 2, currency: "USD").wholeUnits == "$0")

// Accounts: who was signed in when, and whose the history recorded before that is.
let claudeJSON = #"{"oauthAccount":{"organizationUuid":"org-1","accountUuid":"acc-1","organizationName":"Example Org","emailAddress":"x@example.com"}}"#
let me = AccountIdentity.parse(Data(claudeJSON.utf8))
check("account: hashed id and org name, nothing else", me?.id.count == 16 && me?.name == "Example Org" && !(me?.id.contains("org-1") ?? true))
check("account: same IDs, same hash", AccountIdentity.parse(Data(claudeJSON.utf8)) == me)
check("account: none without oauthAccount", AccountIdentity.parse(Data(#"{"numStartups":3}"#.utf8)) == nil)
let other = AccountIdentity(id: "bbbbbbbbbbbbbbbb", name: "Other Org")

// A budget-only account until 23:05; then a 5 h session alone (its extra usage not read yet); then both.
var pts: [HistoryPoint] = []
var tt = at("2026-11-30 20:00")
while tt < at("2026-12-01 23:06") { pts.append(HistoryPoint(t: tt, key: "extra_usage", percent: 40, usedMinor: 80000)); tt += 600 }
tt = at("2026-12-01 23:49")
while tt < at("2026-12-02 01:00") { pts.append(HistoryPoint(t: tt, key: "five_hour", percent: 2)); tt += 600 }
while tt < at("2026-12-02 02:00") {
  pts.append(HistoryPoint(t: tt, key: "five_hour", percent: 3)); pts.append(HistoryPoint(t: tt, key: "extra_usage", percent: 1, usedMinor: 400)); tt += 600
}
let switched = UsageHistory(points: pts)
let log1 = AccountLog.starting(history: switched, account: me!, kind: .limits, now: at("2026-12-02 02:00"))
check("split where the plan kind changed, at the first session point",
      log1.periods.map(\.account) == [AccountLog.earlier, me!.id] && log1.periods.last?.since == at("2026-12-01 23:49")
      && log1.periods.first?.kind == .budget)
check("earlier points are the earlier account's",
      switched.history(for: AccountLog.earlier, in: log1).points.allSatisfy { $0.t < at("2026-12-01 23:10") }
      && switched.history(for: me!.id, in: log1).points.first?.t == at("2026-12-01 23:49"))

// The first fetch of the new kind isn't recorded yet when the log starts: it counts as the latest.
let notYet = UsageHistory(points: pts.filter { $0.t < at("2026-12-02 01:00") })
let log1b = AccountLog.starting(history: notYet, account: me!, kind: .limits, now: at("2026-12-02 01:00"))
check("split before the new kind's first recorded point", log1b.periods.map(\.account) == [AccountLog.earlier, me!.id]
      && log1b.periods.last?.since == at("2026-12-01 23:49"))
let onlyOld = UsageHistory(points: pts.filter { $0.t < at("2026-12-01 23:10") })
check("…or at the fetch now, when nothing after the old kind was recorded",
      AccountLog.starting(history: onlyOld, account: me!, kind: .limits, now: at("2026-12-02 01:00")).periods.last?.since == at("2026-12-02 01:00"))

// Pro/Max all along, a model's weekly limit appearing later: the same account, no split.
var pro: [HistoryPoint] = []
tt = at("2026-11-20 08:00")
while tt < at("2026-11-21 08:00") {
  pro.append(HistoryPoint(t: tt, key: "five_hour", percent: 10)); pro.append(HistoryPoint(t: tt, key: "seven_day", percent: 20))
  if tt > at("2026-11-20 20:00") { pro.append(HistoryPoint(t: tt, key: "seven_day_fable", percent: 5)) }
  tt += 600
}
let twoAccounts = AccountLog.starting(history: UsageHistory(points: pro), account: me!, kind: .limits, now: at("2026-11-21 08:00"))
check("no kind change: the whole history is the current account's",
      twoAccounts.periods.count == 1 && twoAccounts.periods[0].since == at("2026-11-20 08:00"))
check("empty history: starts now", AccountLog.starting(history: UsageHistory(), account: me!, kind: nil, now: at("2026-11-21 08:00")).periods.first?.since == at("2026-11-21 08:00"))

// Switching back and forth, then carrying one over.
var log3 = twoAccounts
check("same account: no switch", log3.observe(me!, kind: .limits, at: at("2026-11-21 09:00")) == nil && log3.periods.count == 1)
check("another account: a switch, naming the one before", log3.observe(other, kind: .budget, at: at("2026-11-22 09:00"))?.account == me!.id)
_ = log3.observe(me!, kind: .limits, at: at("2026-11-23 09:00"))
check("owner by time", log3.owner(at: at("2026-11-22 12:00")) == other.id && log3.owner(at: at("2026-11-23 12:00")) == me!.id
      && log3.owner(at: at("2026-11-01 00:00")) == me!.id)
check("accounts, newest first, with when each was last signed in",
      log3.accounts.map(\.account) == [me!.id, other.id] && log3.accounts[0].until == nil && log3.accounts[1].until == at("2026-11-23 09:00"))
check("a stale reading doesn't switch", log3.observe(other, kind: .budget, at: at("2026-11-22 10:00")) == nil && log3.periods.count == 3)
log3.carryOver(other.id, into: me!.id)
check("carried over: one account, the other's points join it",
      log3.accounts.map(\.account) == [me!.id] && log3.owner(at: at("2026-11-22 12:00")) == me!.id)
log3.carryOver(me!.id, into: other.id)
check("no carry-over in a circle", log3.owner(other.id) == me!.id && log3.carriedOver[me!.id] == nil)
log3.separate(other.id)
check("separate again", log3.owner(at: at("2026-11-22 12:00")) == other.id)

// The switch note, and drawing an account that isn't signed in.
check("a split asks about the earlier history", log1.noteAbout == AccountLog.earlier)
var log4 = AccountLog(periods: [AccountPeriod(account: me!.id, name: "Example Org", since: at("2026-11-01 00:00"), kind: .budget)])
log4.remember(UsageSnapshot(source: .oauth, capturedAt: at("2026-11-20 10:00"), windows: [
  UsageWindow(key: "extra_usage", percent: 20, resetsAt: at("2026-12-01 00:00"),
              spend: Spend(used: Money(minor: 40000, exponent: 2, currency: "EUR"), limit: Money(minor: 200000, exponent: 2, currency: "EUR")),
              resetIsAssumed: true)]), for: me!.id)
check("remembered limits keep no usage numbers", log4.limits[me!.id] == [SavedLimit(UsageWindow(key: "extra_usage", percent: 99, resetsAt: at("2026-12-01 00:00"),
  spend: Spend(used: Money(minor: 1, exponent: 2, currency: "EUR"), limit: Money(minor: 200000, exponent: 2, currency: "EUR")), resetIsAssumed: true))])
_ = log4.observe(other, kind: .limits, at: at("2026-11-25 09:00"))
check("a switch asks about the account before", log4.noteAbout == me!.id)
log4.dismissNote()
check("keep separate: no more note", log4.noteAbout == nil)
let gone = UsageHistory(points: [HistoryPoint(t: at("2026-11-24 18:00"), key: "extra_usage", percent: 30, usedMinor: 60000)])
let frozen = log4.snapshot(for: me!.id, history: gone)
let fw = frozen?.window("extra_usage")
check("an account not signed in: as last seen, in its own currency, with its period",
      frozen?.capturedAt == at("2026-11-24 18:00") && fw?.spend?.used.minor == 60000 && fw?.spend?.limit.currency == "EUR"
      && fw?.resetsAt == at("2026-12-01 00:00"))
let derived = AccountLog(periods: log1.periods).snapshot(for: AccountLog.earlier,
                                                         history: switched.history(for: AccountLog.earlier, in: log1), currency: "USD")
check("history from before accounts: the budget's size from amount ÷ share, a monthly reset",
      derived?.window("extra_usage")?.spend?.limit.minor == 200000 && derived?.window("extra_usage")?.resetsAt == at("2027-01-01 00:00"))
var weeklyLog = AccountLog(periods: [AccountPeriod(account: "p", name: nil, since: at("2026-11-01 00:00"), kind: .limits)])
weeklyLog.remember(UsageSnapshot(source: .oauth, capturedAt: at("2026-11-02 10:00"), windows: [
  UsageWindow(key: "seven_day", percent: 10, resetsAt: at("2026-11-05 08:00"))]), for: "p")
let wkSnap = weeklyLog.snapshot(for: "p", history: UsageHistory(points: [HistoryPoint(t: at("2026-11-20 12:00"), key: "seven_day", percent: 44)]))
check("a weekly reset that passed moves on by whole weeks", wkSnap?.window("seven_day")?.resetsAt == at("2026-11-26 08:00"))
let oldFile = Data(#"{"periods":[{"account":"a","since":1790000000}],"carriedOver":{}}"#.utf8)
let accDec = JSONDecoder(); accDec.dateDecodingStrategy = .secondsSince1970
check("reads a log written before limits and notes", (try? accDec.decode(AccountLog.self, from: oldFile))?.periods.count == 1)

let oldKind = Data(#"{"periods":[{"account":"a","since":1790000000,"kind":"budgetSession"}],"carriedOver":{}}"#.utf8)
check("a log saying budgetSession (a session with extra usage) reads as a limits plan",
      (try? accDec.decode(AccountLog.self, from: oldKind))?.periods.first?.kind == .limits)
check("a session with extra usage is a limits plan, a budget alone a budget",
      PlanKind.of(keys: ["five_hour", "extra_usage"], hasSpend: true) == .limits && PlanKind.of(keys: ["extra_usage"], hasSpend: true) == .budget
      && PlanKind.of(keys: ["five_hour"], hasSpend: false) == .limits)

let accURL = FileManager.default.temporaryDirectory.appendingPathComponent("usage-meter-test-accounts-\(getpid()).json")
try! log3.save(to: accURL)
check("account log round trip", AccountLog.load(from: accURL) == log3)
check("no log without a file", AccountLog.load(from: accURL.appendingPathExtension("missing")) == nil)
try? FileManager.default.removeItem(at: accURL)

// Extra usage under a full limit: in use once its amount rose since the limit filled.
func usd(_ minor: Int64) -> Money { Money(minor: minor, exponent: 2, currency: "USD") }
let extra50 = Spend(used: usd(1240), limit: usd(5000))
let fullWeek = UsageWindow(key: "seven_day", percent: 100, resetsAt: at("2026-12-03 04:00"))
func extraSnap(_ spend: Spend?, enabled: Bool? = true, week: UsageWindow = fullWeek) -> UsageSnapshot {
  var s = UsageSnapshot(source: .oauth, capturedAt: at("2026-12-02 11:00"), windows: [week]
    + (spend.map { [UsageWindow(key: "extra_usage", percent: $0.percent, resetsAt: nil, spend: $0)] } ?? []))
  s.extraEnabled = enabled
  return s
}
let weekFilled = UsageHistory(points: [
  HistoryPoint(t: at("2026-12-02 10:00"), key: "seven_day", percent: 97),
  HistoryPoint(t: at("2026-12-02 10:00"), key: "extra_usage", percent: 6, usedMinor: 300),
  HistoryPoint(t: at("2026-12-02 10:10"), key: "seven_day", percent: 100),
  HistoryPoint(t: at("2026-12-02 10:10"), key: "extra_usage", percent: 6, usedMinor: 300),
  HistoryPoint(t: at("2026-12-02 10:50"), key: "seven_day", percent: 100),
  HistoryPoint(t: at("2026-12-02 10:50"), key: "extra_usage", percent: 24.8, usedMinor: 1240),
])
check("extra usage rose since the week filled: using", reading(extraSnap(extra50), weekFilled).extraAtFull(fullWeek) == .using(extra50))
check("…its line", ExtraAtFull.using(extra50).line == "Now on extra usage · $12.40 of $50.00 used, $37.60 left")
check("nothing spent since it filled: available", reading(extraSnap(Spend(used: usd(300), limit: usd(5000))), weekFilled).extraAtFull(fullWeek)
      == .available(Spend(used: usd(300), limit: usd(5000))))
check("no history: available", reading(extraSnap(extra50), UsageHistory()).extraAtFull(fullWeek) == .available(extra50))
let spentAll = Spend(used: usd(5000), limit: usd(5000), limitReached: true)
check("its limit reached too: used up", reading(extraSnap(spentAll), weekFilled).extraAtFull(fullWeek) == .usedUp(spentAll))
check("turned off: off", reading(extraSnap(nil, enabled: false), weekFilled).extraAtFull(fullWeek) == .off)
check("no extra usage and nothing said: nothing", reading(extraSnap(nil, enabled: nil), weekFilled).extraAtFull(fullWeek) == nil)
let notFull = UsageWindow(key: "seven_day", percent: 80, resetsAt: fullWeek.resetsAt)
check("a limit below 100%: nothing", reading(extraSnap(extra50, week: notFull), weekFilled).extraAtFull(notFull) == nil)
let enabledResponse = #"{"seven_day":{"utilization":100,"resets_at":"2026-12-03T04:00:00Z"},"spend":{"enabled":false,"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":{"amount_minor":2000,"currency":"USD","exponent":2},"balance":{"amount_minor":777}},"limits":[]}"#
LastUsage.save(Data(enabledResponse.utf8), capturedAt: at("2026-12-02 11:00"), to: lastURL)
check("whether extra usage is on is saved and read back", LastUsage.load(from: lastURL, now: at("2026-12-02 11:05"))?.extraEnabled == false)
try? FileManager.default.removeItem(at: lastURL)

// Extra usage projected from the hours at 100%, not an even pace over the month.
func forecastHistory(fullFrom: Date, fullHours: Double, extraRise: Int64) -> UsageHistory {
  var pts: [HistoryPoint] = []
  var t = at("2026-11-06 12:00")
  let end = at("2026-12-04 12:00"), fullTo = fullFrom.addingTimeInterval(fullHours * 3600)
  var used: Int64 = 0
  while t < end {
    let full = !(t < fullFrom) && t < fullTo
    pts.append(HistoryPoint(t: t, key: "seven_day", percent: full ? 100 : 30))
    if !(t < at("2026-12-01 00:00")) {
      if full { used = min(used + extraRise / Int64(fullHours * 6), extraRise) }
      pts.append(HistoryPoint(t: t, key: "extra_usage", percent: 0, usedMinor: used))
    }
    t = t.addingTimeInterval(600)
  }
  return UsageHistory(points: pts)
}
let fh = forecastHistory(fullFrom: at("2026-12-01 00:00"), fullHours: 10, extraRise: 1000)
let spend10 = Spend(used: usd(1000), limit: usd(5000))
func extraNow(week: Double, weekReset: String) -> UsageSnapshot {
  UsageSnapshot(source: .oauth, capturedAt: at("2026-12-04 12:00"), windows: [
    UsageWindow(key: "seven_day", percent: week, resetsAt: at(weekReset)),
    UsageWindow(key: "extra_usage", percent: spend10.percent, resetsAt: at("2027-01-01 00:00"), spend: spend10)])
}
let calmForecast = reading(extraNow(week: 4, weekReset: "2026-12-10 04:00"), fh).snapshot?.window("extra_usage")?.extraForecast
check("forecast: about $1 an hour at 100%", abs((calmForecast?.perHour ?? 0) - 100) < 10)
// 10 h of 672 at 100%; after the 10 Dec reset 524 h → about 7.8 h more: $10 + $7.80 of $50.
check("forecast: a calm week lands near 36%, not an even-pace 160%", abs((calmForecast?.endPercent ?? 0) - 35.6) < 1.5)
check("forecast: calm, no run-out", calmForecast?.runsOutAt == nil)
let busy = reading(extraNow(week: 90, weekReset: "2026-12-05 12:00"), fh).snapshot?.window("extra_usage")
check("forecast: the week running out adds its hours at 100% before its reset", (busy?.extraForecast?.hoursAhead ?? 0) > (calmForecast?.hoursAhead ?? 0) + 7)
let noRise = forecastHistory(fullFrom: at("2026-12-01 00:00"), fullHours: 10, extraRise: 0)
let unknown = reading(extraNow(week: 4, weekReset: "2026-12-10 04:00"), noRise).snapshot?.window("extra_usage")
check("forecast: nothing spent at 100% yet: no projection", unknown?.forecast(now: at("2026-12-04 12:00")).state == .noHoursAtFull)
check("…and the outlook says why", unknown?.outlook(now: at("2026-12-04 12:00")).hasPrefix("Spent only while") == true)

// Another account's amounts are another counter: the step at a switch is never spending.
let switchLog = AccountLog(periods: [AccountPeriod(account: "old", name: nil, since: at("2026-12-01 00:00"), kind: .limits),
                                     AccountPeriod(account: "new", name: nil, since: at("2026-12-02 10:00"), kind: .limits)])
var carriedLog = switchLog; carriedLog.carryOver("old", into: "new")
func atFull(_ t: String, _ minor: Int64) -> [HistoryPoint] {
  [HistoryPoint(t: at("2026-12-02 " + t), key: "seven_day", percent: 100),
   HistoryPoint(t: at("2026-12-02 " + t), key: "extra_usage", percent: 1, usedMinor: minor)]
}
let bothFull = UsageHistory(points: atFull("09:00", 0) + atFull("09:50", 0) + atFull("10:10", 1240) + atFull("10:50", 1240))
check("switched with both accounts full: the other one's amount isn't compared",
      reading(extraSnap(extra50), bothFull, log: switchLog).extraAtFull(fullWeek) == .available(extra50))
check("…nor when it was carried over",
      reading(extraSnap(extra50), bothFull, log: carriedLog).extraAtFull(fullWeek) == .available(extra50))
let roseSince = UsageHistory(points: atFull("09:00", 9000) + atFull("09:50", 9000) + atFull("10:10", 300) + atFull("10:50", 1240))
check("…but its own rise since the switch is: using",
      reading(extraSnap(extra50), roseSince, log: carriedLog).extraAtFull(fullWeek) == .using(extra50))
var stepOnly = extraSnap(extra50)
stepOnly = stepOnly.with(windows: [fullWeek, UsageWindow(key: "extra_usage", percent: extra50.percent, resetsAt: at("2027-01-01 00:00"), spend: extra50)])
check("the forecast doesn't take the step at a switch for spending",
      reading(stepOnly, bothFull, log: carriedLog).snapshot?.window("extra_usage")?.extraForecast?.perHour == nil)

// Carrying an account over brings its pace; separating it takes the pace away again.
let earlierWeek = UsageHistory(points: stride(from: 0, through: 160, by: 4).map {
  HistoryPoint(t: at("2026-11-23 05:00").addingTimeInterval(Double($0) * 3600), key: "seven_day", percent: Double($0) / 4) })
let newWeek = UsageSnapshot(source: .oauth, capturedAt: at("2026-11-30 11:00"),
                            windows: [UsageWindow(key: "seven_day", percent: 1, resetsAt: at("2026-12-07 05:00"))])
var moved = AccountLog(periods: [AccountPeriod(account: "old", name: nil, since: at("2026-11-01 00:00"), kind: .limits),
                                 AccountPeriod(account: "new", name: nil, since: at("2026-11-30 06:00"), kind: .limits)])
func pace(_ log: AccountLog) -> Double? { reading(newWeek, earlierWeek, log: log).snapshot?.window("seven_day")?.priorPace }
check("another account's pace isn't this one's", pace(moved) == nil)
moved.carryOver("old", into: "new")
check("carried over: its last week's pace counts", pace(moved) != nil)
moved.separate("old")
check("separated again: it doesn't", pace(moved) == nil)
check("no numbers yet: the account's own history all the same",
      AccountReading(nil, history: bothFull, log: switchLog).history.points.count == 4)

// Month and the long view draw a point an hour. What counts as unrecorded comes from every point: two
// hours' highest are often more than an hour apart, which cut a line recorded all along into pieces.
let lineStart = at("2026-12-01 00:00")
func every10Min(_ minutes: Range<Int>) -> [(t: Date, value: Double)] {   // highest at :00 in even hours, at :50 in odd ones
  // In steps with types: as one expression, the GitHub runner's compiler gave up type-checking it.
  stride(from: minutes.lowerBound, to: minutes.upperBound, by: 10).map { (m: Int) -> (t: Date, value: Double) in
    let hour: Int = m / 60, minute: Int = m % 60
    let within: Int = hour % 2 == 0 ? 50 - minute : minute
    let value: Double = Double(hour) * 0.1 + Double(within) * 0.05
    return (t: lineStart.addingTimeInterval(Double(m) * 60), value: value)
  }
}
let steady = ChartPoint.hourly(every10Min(0..<2880))
check("a line recorded all along is one run", Set(steady.map(\.run)).count == 1)
check("…without gaps", ChartGap.between(steady).isEmpty)
check("…at one point an hour and its two ends", (48...50).contains(steady.count))
check("…its highest point among them", steady.map(\.value).max() == every10Min(0..<2880).map(\.value).max())
let asleep = every10Min(0..<600) + every10Min(785..<1440)
let twoRuns = ChartPoint.hourly(asleep), slept = ChartGap.between(twoRuns)
check("three hours asleep: two runs, one gap", Set(twoRuns.map(\.run)).count == 2 && slept.count == 1)
check("…from the last point before to the first after",
      slept.first.map { $0.from.t == asleep[59].t && $0.to.t == asleep[60].t && $0.from.value == asleep[59].value && $0.to.value == asleep[60].value } ?? false)
let same = ChartGap.gaps(asleep.map { ($0.t, $0.value) })
check("…the same gap as in all the points", same.count == 1 && same[0].from.t == slept.first?.from.t && same[0].to.t == slept.first?.to.t)
check("nothing recorded: no points", ChartPoint.hourly([]).isEmpty)

// Drawing skips the middle of flat stretches: the line through what's left is the same line.
func flatLine(_ values: [Double], gapAfter: Int? = nil) -> [ChartPoint] {
  ChartPoint.runs(values.enumerated().map { i, v in (lineStart.addingTimeInterval(Double(i) * 600 + (gapAfter.map { i > $0 } ?? false ? 7200 : 0)), v) })
}
check("flat stretches: only their ends are drawn", ChartPoint.corners(flatLine([0, 0, 0, 0, 5, 5, 5, 9])).map(\.value) == [0, 0, 5, 5, 9])
check("…a line that keeps changing stays whole", ChartPoint.corners(flatLine([0, 1, 3, 2, 7])).count == 5)
check("…each run keeps its ends", ChartPoint.corners(flatLine([4, 4, 4, 6, 6, 6], gapAfter: 2)).map(\.run) == [0, 0, 1, 1])
check("…one or no point", ChartPoint.corners(flatLine([3])).count == 1 && ChartPoint.corners([]).isEmpty)

// Extra usage in the limits chart: its % of the limit it had then, however the limit changed since.
func spent(_ minor: Int64?, _ percent: Double) -> HistoryPoint { HistoryPoint(t: lineStart, key: "extra_usage", percent: percent, usedMinor: minor) }
check("$14.35 of $20 stays 71.75%, whatever the limit is now", spent(1435, 71.75).share == 71.75)
check("…never over 100% or under 0%", spent(2600, 1300).share == 100 && spent(0, -1).share == 0)
check("what was left: under the limit it had", spent(1435, 71.75).left(of: 2000) == 565)
check("…not known once the limit is another one", spent(1435, 71.75).left(of: 200) == nil && spent(1435, 71.75).left(of: 5000) == nil)
check("…nothing once used up, also over the limit", spent(2600, 100).left(of: 200) == 0)
check("…with a % the server rounded up", spent(1240, 25).left(of: 5000) == 3760)
check("…not known without an amount or a limit", spent(nil, 50).left(of: 2000) == nil && spent(5, 50).left(of: 0) == nil)

// Marks for holding back before the weekly limit. The week: an early reset on Fri 25 Dec (45% to 0%), 85% on
// Mon 28 Dec 09:00, 98% on Tue 08:00, 99% from Tue afternoon, reset on Thu 31 Dec 05:00.
func week(_ until: String, reset: Bool = true) -> UsageHistory {
  let corners: [(String, Double)] = [("2026-12-24 05:10", 0), ("2026-12-25 08:50", 45), ("2026-12-25 09:00", 0), ("2026-12-28 09:00", 85),
                                     ("2026-12-29 08:00", 98), ("2026-12-29 13:00", 99), ("2026-12-31 04:50", 99)]
  var pts: [HistoryPoint] = []
  for (a, b) in zip(corners, corners.dropFirst()) {
    let from = at(a.0), length = at(b.0).timeIntervalSince(from)
    for s in stride(from: 0, to: length, by: 600) {
      pts.append(HistoryPoint(t: from.addingTimeInterval(s), key: "seven_day", percent: b.1 < a.1 ? a.1 : a.1 + (b.1 - a.1) * s / length))
    }
  }
  pts.append(HistoryPoint(t: at("2026-12-31 04:50"), key: "seven_day", percent: 99))
  if reset { pts.append(HistoryPoint(t: at("2026-12-31 05:00"), key: "seven_day", percent: 0)) }
  return UsageHistory(points: pts.filter { $0.t.isAtOrBefore(at(until)) })
}
func mark(_ kind: HoldKind, _ t: String, _ note: String? = nil) -> Mark { Mark(kind: kind, at: at(t), note: note) }
func text(_ held: HeldBack, _ h: UsageHistory, ranOut: Bool = false, now: String = "2026-12-31 12:00") -> [String] {
  heldBackLines(held, in: h, ranOut: ranOut, now: at(now), timeZone: cal.timeZone)
}
let done = week("2026-12-31 05:00")
let easing = mark(.easingOff, "2026-12-28 09:00", "Sunday already looked tight"), sparing = mark(.onlySparingly, "2026-12-29 08:00")
let both = done.heldBack([easing, sparing])
check("marks: both make one stretch that ends at the recorded reset", both.count == 1 && both.first?.end == at("2026-12-31 05:00"))
check("…easing off until only sparingly, that until the reset", both.first?.parts.map(\.mark) == [easing, sparing]
      && both.first?.parts.map(\.to) == [at("2026-12-29 08:00"), at("2026-12-31 05:00")])
check("…summed up with the history's percentages", both.first.map { text($0, done) }
      == ["eased off Mon at 85%, sparingly from Tue at 98%", "never hit 100% · held back for 2.8 days"])
check("…without \"never hit 100%\" when the period ran out", both.first.map { text($0, done, ranOut: true).last } == "held back for 2.8 days")
let going = week("2026-12-30 09:00"), goingHeld = going.heldBack([easing, sparing])
check("marks: no end before the reset", goingHeld.count == 1 && goingHeld[0].end == nil && goingHeld[0].isRunning(at: at("2026-12-30 09:00"))
      && goingHeld[0].until(at("2026-12-30 09:00")) == at("2026-12-30 09:00"))
check("…and says so far", goingHeld.first.map { text($0, going, now: "2026-12-30 09:00").last } == "not at 100% yet · held back for 2 days so far")
check("marks: only easing off", done.heldBack([easing]).first.map { text($0, done).first } == "eased off Mon at 85%")
check("marks: only sparingly", done.heldBack([sparing]).first.map { text($0, done) }
      == ["only sparingly from Tue at 98%", "never hit 100% · held back for 1.9 days"])
let lighter = done.heldBack([sparing, mark(.easingOff, "2026-12-30 08:00")])
check("marks: easing off after only sparingly is a lighter part of the same stretch", lighter.count == 1
      && lighter[0].parts.map(\.mark.kind) == [.onlySparingly, .easingOff])
check("…told in the order it happened", lighter.first.map { text($0, done).first } == "only sparingly from Tue at 98%, eased off Wed at 99%")
let beforeEarly = mark(.easingOff, "2026-12-24 20:00")
let split = done.heldBack([beforeEarly, easing])
check("marks: an early reset ends them", split.count == 2 && split[0].end == at("2026-12-25 09:00") && split[1].start == easing.at)
let normal = mark(.backToNormal, "2026-12-30 09:00")
let ended = done.heldBack([easing, sparing, normal])
check("marks: back to normal ends them", ended.count == 1 && ended[0].end == normal.at && ended[0].parts.last?.to == normal.at)
check("…and with nothing to end it makes no stretch", done.heldBack([normal]).isEmpty && done.heldBack([easing, sparing, normal, mark(.backToNormal, "2026-12-30 10:00")]) == ended)
check("marks: again after back to normal is a new stretch", done.heldBack([easing, normal, mark(.onlySparingly, "2026-12-30 12:00")]).count == 2)
check("marks: one at the reset itself belongs to the new week", done.heldBack([mark(.easingOff, "2026-12-31 05:00")]).first?.end == nil)
let noReset = week("2026-12-31 04:50", reset: false)
check("marks: the list shows the reset that ended each marked week", done.markResets([easing, beforeEarly, sparing])
      == [at("2026-12-25 09:00"), at("2026-12-31 05:00")])
check("…but not one whose week had no mark", done.markResets([beforeEarly]) == [at("2026-12-25 09:00")])
check("…also after back to normal", done.markResets([easing, normal]) == [at("2026-12-31 05:00")])
check("…one at a mark's own time comes before it", done.markResets([easing, mark(.easingOff, "2026-12-31 05:00")]) == [at("2026-12-31 05:00")])
check("…none before the first mark, without marks, or when none was recorded", done.markResets([mark(.easingOff, "2026-12-31 05:00")]).isEmpty
      && done.markResets([]).isEmpty && noReset.markResets([easing]).isEmpty)
check("marks: without a recorded reset they end after 7 days", noReset.heldBack([easing]).first.map {
  $0.end == nil && $0.until(at("2027-01-20 09:00")) == at("2027-01-04 09:00") && !$0.isRunning(at: at("2027-01-04 09:00")) } == true)
check("…and a later mark is a new stretch", noReset.heldBack([easing, mark(.onlySparingly, "2027-01-10 09:00")]).map(\.start) == [easing.at, at("2027-01-10 09:00")])
check("…the first one ending after its 7 days", noReset.heldBack([easing, mark(.onlySparingly, "2027-01-10 09:00")]).first?.until(at("2027-01-20 09:00")) == at("2027-01-04 09:00"))
check("marks: no percentage without points near it", UsageHistory().heldBack([easing]).first.map { text($0, UsageHistory(), now: "2026-12-29 09:00").first } == "eased off Mon"
      && noReset.weekPercent(at: at("2027-01-02 09:00")) == nil && done.weekPercent(at: at("2026-12-20 09:00")) == nil)
check("…the last point before it when there is one", done.weekPercent(at: at("2026-12-29 13:05")) == 99)

var marksLog = AccountLog(periods: [AccountPeriod(account: "a", name: nil, since: at("2026-12-01 00:00"), kind: .limits),
                                AccountPeriod(account: "b", name: nil, since: at("2026-12-29 00:00"), kind: .limits)])
var marks = Marks()
marks.put(sparing); marks.put(easing)
check("marks: a backdated one sorts into place", marks.all == [easing, sparing] && done.heldBack(marks.all) == both)
check("marks: each belongs to the account signed in at its time", marks.marks(for: "a", in: marksLog) == [easing] && marks.marks(for: "b", in: marksLog) == [sparing])
marksLog.carryOver("a", into: "b")
check("…carried over with the history", marks.marks(for: "b", in: marksLog) == [easing, sparing] && marks.marks(for: "a", in: marksLog).isEmpty)
marksLog.separate("a")
check("…and separated again", marks.marks(for: "a", in: marksLog) == [easing])
check("marks: before accounts are known they're all shown", marks.marks(for: nil, in: AccountLog()) == [easing, sparing])
var edited = easing; edited.kind = .onlySparingly; edited.at = at("2026-12-28 10:00"); edited.note = "  "
marks.put(edited)
check("marks: edited in place, a blank note is none", marks.all.count == 2 && marks.all.first?.kind == .onlySparingly && marks.all.first?.note == nil && marks.all.first?.id == easing.id)
marks.remove(easing.id)
check("marks: deleted", marks.all == [sparing])

let marksDir = FileManager.default.temporaryDirectory.appendingPathComponent("marks-test-\(UUID().uuidString)")
let marksFile = marksDir.appendingPathComponent("marks.json")
check("marks: no file yet is no marks", (try? Marks.load(from: marksFile)) == Marks())
marks.put(easing)
check("marks: saved and loaded", (try? marks.save(to: marksFile)) != nil && (try? Marks.load(from: marksFile)) == marks)
for broken in ["[{\"id\":", "[{\"id\":\"\(UUID().uuidString)\",\"kind\":\"later\",\"at\":1}]", ""] {
  try? Data(broken.utf8).write(to: marksFile)
  check("marks: an unreadable file is an error, not no marks", (try? Marks.load(from: marksFile)) == nil)
  check("…a change is refused and leaves it as it was", (try? Marks.change(at: marksFile) { $0.put(easing) }) == nil && (try? Data(contentsOf: marksFile)) == Data(broken.utf8))
}
try? FileManager.default.removeItem(at: marksFile)
_ = try? Marks.change(at: marksFile) { $0.put(easing) }
check("marks: a change starts from the file, not from what was loaded", (try? Marks.change(at: marksFile) { $0.put(sparing) })?.all == [easing, sparing])
try? FileManager.default.removeItem(at: marksDir)

print(failures == 0 ? "history: all passed" : "history: \(failures) failed")
exit(failures == 0 ? 0 : 1)
