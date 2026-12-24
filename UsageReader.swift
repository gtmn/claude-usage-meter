// UsageReader.swift
// Reads Claude subscription usage without a browser cookie.
//
// Source 1 (primary):  Claude Code's OAuth token from the macOS Keychain (read via /usr/bin/security)
//                      -> GET https://api.anthropic.com/api/oauth/usage (undocumented)
// Source 2 (fallback): snapshot file written by a Claude Code status-line script
//                      (~/.claude/usage-snapshot.json, from the documented `rate_limits` field)
//
// The token is read on every fetch, never stored, never logged, never refreshed here.
// Refreshing would rotate Claude Code's refresh token and could sign Claude Code out.

import Foundation
import Security

/// An amount of money in minor units (cents), as the usage endpoint reports it.
public struct Money: Equatable {
    public let minor: Int64
    public let exponent: Int        // 2 → minor units are cents
    public let currency: String     // ISO code, e.g. "USD"

    public var amount: Double { Double(minor) / pow(10, Double(exponent)) }

    /// "$116.88", "€1,000.00", "CHF 50.00" (en_US grouping, the currency's own symbol).
    public var formatted: String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .currency
        f.currencyCode = currency
        f.minimumFractionDigits = exponent
        f.maximumFractionDigits = exponent
        return f.string(from: NSNumber(value: amount)) ?? String(format: "%.\(exponent)f \(currency)", amount)
    }

    /// The popup's amounts: whole units with grouping once the limit is $1,000 or more ("$0 of
    /// $4,000 · $4,000 left"), where cents are noise; cents below that ("$12.40 of $50.00").
    /// Rounded to the nearest unit, so used and left add up to the limit ($413 + $1,587).
    public func formatted(whole: Bool) -> String {
        guard whole else { return formatted }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .currency
        f.currencyCode = currency
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: amount.rounded())) ?? "\(Int(amount.rounded())) \(currency)"
    }

    /// Whole units, for tight spaces like the menu bar: "$306", "€1000", "CHF 50". No thousands
    /// separator: it only takes room, and a budget stays in four digits.
    public var wholeUnits: String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .currency
        f.currencyCode = currency
        f.maximumFractionDigits = 0
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: amount.rounded(.down))) ?? "\(Int(amount)) \(currency)"
    }
}

/// A monthly spend budget: the main limit on Enterprise/Team seats, "extra usage" on Pro/Max.
public struct Spend: Equatable {
    public let used: Money
    public let limit: Money
    public var limitReached = false
    /// "monthly", "weekly" or "daily" when Claude Code reports it (status line); nil means monthly.
    public var period: String? = nil

    public var periodLength: TimeInterval? {
        switch period { case "daily": return 86400; case "weekly": return 7 * 86400; default: return nil }
    }

    /// The usage endpoint gives no reset time for the budget. Unless the status line or a
    /// `limits` row confirms one, the app assumes the calendar month in UTC: 00:00 UTC on the 1st.
    public static func assumedReset(after now: Date) -> Date {
        let start = utc.date(from: utc.dateComponents([.year, .month], from: now))!
        return utc.date(byAdding: .month, value: 1, to: start)!
    }

    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }()

    /// A share of the limit as an estimate, rounded to a whole 10 above 100 units: "about $490".
    /// `grouping: false` for the menu bar: "$1990", not "$1,990".
    func approx(percent p: Double, grouping: Bool = true) -> String { whole(approxUnits(percent: p), grouping: grouping) }
    func approxUnits(percent p: Double) -> Double {
        let units = limit.amount * p / 100
        return units >= 100 ? (units / 10).rounded() * 10 : units.rounded()
    }
    private func whole(_ rounded: Double, grouping: Bool) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US"); f.numberStyle = .currency; f.currencyCode = limit.currency
        f.maximumFractionDigits = 0
        f.usesGroupingSeparator = grouping
        return f.string(from: NSNumber(value: rounded)) ?? "\(Int(rounded)) \(limit.currency)"
    }
    /// `approx`, never below what's used (to the nearest unit, as the popup shows it).
    func approxFromUsed(percent p: Double) -> String { whole(max(approxUnits(percent: p), used.amount.rounded()), grouping: true) }
    public var remaining: Money {
        Money(minor: max(limit.minor - used.minor, 0), exponent: limit.exponent, currency: limit.currency)
    }
    public var percent: Double { limit.minor > 0 ? Double(used.minor) / Double(limit.minor) * 100 : 0 }
}

/// Pro/Max extra usage's projection: it's only spent while the 5 h session or the week is at 100%,
/// so it's projected from the hours those limits are expected to spend there before its reset,
/// at what an hour at 100% has cost so far. `endPercent` nil: no hour at 100% with extra usage
/// spent is recorded yet, so there's nothing to project from.
public struct ExtraForecast: Equatable {
    /// Where it lands at its reset, in % of its limit.
    public var endPercent: Double?
    /// When it runs out at that rate, if before its reset.
    public var runsOutAt: Date?
    /// What an hour at 100% cost so far (minor units), and the hours at 100% expected from now.
    public var perHour: Double?
    public var hoursAhead: Double
    /// The share of time a limit was at 100% over the last four weeks: the weeks after this one.
    public var fullShare: Double
}

/// Where a limit is heading: the one answer the popup, the menu bar item, the charts, the colours and
/// the CLI all show (`UsageWindow.forecast`). They format it and decide nothing themselves.
public struct Forecast: Equatable {
    public enum State: Equatable {
        /// No reset time, so no end to project to.
        case noReset
        /// Reached (`UsageWindow.isFull`): nothing to project any more.
        case full
        /// Still in the first 15% with no earlier period to go by, and not yet past 15% used.
        case tooEarly
        /// Extra usage only: none was spent at 100% yet, so there's no rate to go by.
        case noHoursAtFull
        /// Nothing used and no earlier period to go by, or a limit whose length isn't known.
        case nothingYet
        /// Runs out before the reset; `lands`: the % it would reach by then.
        case runsOut(at: Date, lands: Double)
        /// Lasts until the reset, at `lands` % by then.
        case lasts(lands: Double)
    }
    public let state: State
    /// In the first 15%, leaning on an earlier period's pace (`UsageWindow.priorPeriodName`).
    public var fromEarlierPeriod = false
    /// Saved numbers whose pace ran out between their fetch and now.
    public var mayBeOutByNow = false
    /// Too little to judge the pace by, so not whether it's ahead either. Extra usage without a rate
    /// (`noHoursAtFull`) stays so once it's full.
    public var paceUnknown = false
    /// What's used now, in %.
    let used: Double

    /// When it runs out, if before the reset; nil once it's full.
    public var runsOutAt: Date? { if case let .runsOut(at, _) = state { at } else { nil } }
    /// Where it lands at the reset, in % of the limit (can exceed 100); nil without a projection.
    public var lands: Double? {
        switch state { case let .runsOut(_, p), let .lasts(p): p; default: nil }
    }
    /// `lands` as it's shown: rounded to 5%, never below the % used ("41% →40%" late in a window).
    public var landsShown: Double? { lands.map { max(($0 / 5).rounded() * 5, used.rounded()) } }
    /// The colour in the menu bar and the popup's bars: red once it's reached (from 99.5%, where it
    /// shows as 100%), and otherwise from where it lands at the reset, as shown: orange from 90%
    /// (running out before the reset included), yellow from 80%, green below. Plain without a
    /// projection. Claude's own warning (`severity`) isn't used: it comes at a fixed share of the
    /// limit, also with the period nearly over.
    public var colour: LimitColour {
        if state == .full || !(used < 99.5) { return .red }
        guard let landsShown else { return .plain }
        return landsShown >= 90 ? .orange : landsShown >= 80 ? .yellow : .green
    }
}

public struct UsageWindow: Equatable {
    public let key: String          // e.g. "five_hour", "seven_day", "seven_day_opus", "extra_usage"
    public let percent: Double      // 0...100
    public let resetsAt: Date?
    /// Money amounts for a spend budget (the "extra_usage" window); nil for 5 h / 7 d windows.
    public var spend: Spend? = nil
    /// True when `resetsAt` is the app's guess (the monthly budget), not the server's.
    public var resetIsAssumed = false
    /// When the app saw the assumed reset (00:00 UTC on the 1st) actually happen, which is
    /// what lets it drop "(assumed)" (see `UsageHistory.seenBudgetReset`).
    public var resetSeen: Date? = nil
    /// The previous period's average pace in percent of the limit per second, from the app's
    /// history (see `UsageHistory.priorPace`). Lets the projection start right after a reset.
    public var priorPace: Double? = nil
    /// How many periods back `priorPace` comes from: 1 is the last one; more when the history
    /// didn't cover enough of it and an earlier period stood in.
    public var priorPeriodsBack = 1
    /// Pro/Max extra usage: its projection from the hours the 5h and weekly limits are expected to
    /// spend at 100% (worked out in `AccountReading`), instead of an even pace over the month.
    public var extraForecast: ExtraForecast? = nil

    /// Window length, inferred from the key ("five_hour" → 5h, "seven_day*" → 7d,
    /// "extra_usage" → the budget period, by default the calendar month that ends at `resetsAt`).
    public var duration: TimeInterval? {
        if key.hasPrefix("five_hour") { return 5 * 3600 }
        if key.hasPrefix("seven_day") { return 7 * 86400 }
        if key == "extra_usage", let reset = resetsAt {
            if let length = spend?.periodLength { return length }
            if let start = Spend.utc.date(byAdding: .month, value: -1, to: reset) { return reset.timeIntervalSince(start) }
        }
        return nil
    }

    /// The same window with a different reset (and assumed-flag).
    func withReset(_ reset: Date?, assumed: Bool, period: String? = nil) -> UsageWindow {
        var s = spend
        if let period { s?.period = period }
        return UsageWindow(key: key, percent: percent, resetsAt: reset, spend: s, resetIsAssumed: assumed)
    }

    /// Share of the window that has elapsed, as a percentage (the "pace" line).
    public func expectedPercent(now: Date = Date()) -> Double? {
        guard let reset = resetsAt, let d = duration else { return nil }
        let elapsed = d - reset.timeIntervalSince(now)
        return min(max(elapsed / d * 100, 0), 100)
    }

    /// The limit is reached. A session or week shows 100% from 99.5%, so it counts as full from there; a $
    /// limit once the money is gone or Claude says so ($1,992 of $2,000 isn't used up).
    public var isFull: Bool {
        guard let spend else { return !(percent < 99.5) }
        return !(percent < 100) || spend.limitReached || spend.remaining.minor <= 0
    }

    /// The first 15% of a window (45 min of 5 h, about a day of 7, 4½ days of a month) is too
    /// little history on its own: a few percent in the first hours would project to running out.
    static let rampShare = 0.15

    /// Where this limit is heading. `asOf`: when the numbers were fetched, if earlier than `now` (saved
    /// numbers): the projection runs from then, at the pace up to then.
    public func forecast(now: Date = Date(), asOf: Date? = nil) -> Forecast {
        let at = min(asOf ?? now, now)
        func heading(_ hit: Date?, _ lands: Double, _ reset: Date, fromEarlier: Bool = false) -> Forecast {
            guard let hit, hit < reset else { return Forecast(state: .lasts(lands: lands), fromEarlierPeriod: fromEarlier, used: percent) }
            return Forecast(state: .runsOut(at: hit, lands: lands), fromEarlierPeriod: fromEarlier,
                            mayBeOutByNow: hit.isAtOrBefore(now), used: percent)
        }
        let noRate = extraForecast.map { $0.endPercent == nil } ?? false
        if isFull { return Forecast(state: .full, paceUnknown: noRate, used: percent) }
        guard let reset = resetsAt else { return Forecast(state: .noReset, used: percent) }
        if let extraForecast {
            guard let lands = extraForecast.endPercent else { return Forecast(state: .noHoursAtFull, paceUnknown: true, used: percent) }
            return heading(extraForecast.runsOutAt, lands, reset)
        }
        guard let length = duration else { return Forecast(state: .nothingYet, used: percent) }
        // The pace, in percent per second. After the first 15% of the window: the average so far.
        // Before that, as if the previous period's pace filled the rest of the first 15%, so the
        // projection starts at last period's pace and moves smoothly to this period's own. With no
        // earlier period: too early, until usage is past 15%. By then it's ahead of an even pace for the
        // whole first 15%, no longer noise, so it projects as if that usage took the whole first 15%: the
        // slowest it can be going, so an early burst (58% twenty minutes into a session) warns without
        // overstating it.
        let elapsed = at.timeIntervalSince(reset.addingTimeInterval(-length)), ramp = length * Self.rampShare
        let early = elapsed < ramp
        let pace: Double
        if early, let priorPace {
            pace = (percent + priorPace * (ramp - max(elapsed, 0))) / ramp
        } else if !(percent > 0) {
            return Forecast(state: .nothingYet, used: percent)
        } else if early, !(percent > Self.rampShare * 100) {
            return Forecast(state: .tooEarly, paceUnknown: true, used: percent)
        } else {
            pace = percent / max(elapsed, ramp)
        }
        return heading(pace > 0 ? at.addingTimeInterval((100 - percent) / pace) : nil,
                       percent + pace * max(reset.timeIntervalSince(at), 0), reset, fromEarlier: early && priorPace != nil)
    }

    /// The menu bar's Projection setting: where usage lands at the reset, not capped ("→35%",
    /// "→140%" when it runs out first), or with `amount` on a $ limit, the rounded amount ("→$530").
    /// nil without a projection.
    public func menuBarProjection(_ forecast: Forecast, amount: Bool = false) -> String? {
        guard let lands = forecast.lands, let shown = forecast.landsShown else { return nil }
        if amount, let spend {
            // Never less than the amount used, as the item shows it (rounded down).
            let rounded = spend.approxUnits(percent: lands)
            return "→" + (rounded < spend.used.amount.rounded(.down) ? spend.used.wholeUnits : spend.approx(percent: lands, grouping: false))
        }
        return String(format: "→%.0f%%", shown)
    }

    /// "last month's", "last week's", "yesterday's" (or "an earlier week's", …): the period the
    /// prior pace comes from.
    var priorPeriodName: String {
        let unit = key.hasPrefix("seven_day") ? "week" : spend?.period == "daily" ? "day"
            : spend?.period == "weekly" ? "week" : "month"
        if priorPeriodsBack > 1 { return "an earlier \(unit)'s" }
        return unit == "day" ? "yesterday's" : "last \(unit)'s"
    }

    /// "Tuesday night, a day before Thursday's reset", "around 01:52, 1 h before the reset at 03:20"; and
    /// whether it ends by naming the reset (where the popup marks an assumed one).
    private func runout(_ hit: Date, reset: Date, now: Date, calendar: Calendar) -> (text: String, namesResetLast: Bool) {
        let early = HumanTime.span(reset.timeIntervalSince(hit))
        if reset.timeIntervalSince(now) < 12 * 3600 {
            return ("around \(HumanTime.clock(hit, calendar.timeZone)), \(early) before the reset at \(HumanTime.clock(reset, calendar.timeZone))", false)
        }
        return ("\(HumanTime.moment(hit, now: now, calendar: calendar)), \(early) before "
                + "\(HumanTime.dayName(reset, now: now, calendar: calendar, possessive: true)) reset", true)
    }

    /// Where it lands in words: "45%", or on a $ limit "$490".
    private func figure(_ forecast: Forecast, _ lands: Double) -> String {
        spend?.approxFromUsed(percent: lands) ?? String(format: "%.0f%%", forecast.landsShown ?? lands)
    }

    /// Plain-language outlook, e.g. "Runs out Tuesday night, a day before Thursday's reset"
    /// or "Lasts until the reset — on track for about 45%". Where it only restates the reset, it
    /// leaves the date out: the CLI shows the reset time on its own line.
    /// `asOf`: as for `forecast`; the wording ("tonight", "Thursday's reset") is from now.
    public func outlook(now: Date = Date(), asOf: Date? = nil, calendar: Calendar = .current) -> String {
        guard let reset = resetsAt else { return String(format: "%.0f%% used", percent) }
        // A monthly reset falls around midnight, which `moment` would call "the night before"
        // ("resets on 30 Nov" for 00:00 on 1 Dec), so it's named by its date instead.
        let resetMoment = spend == nil
            ? HumanTime.moment(reset, now: now, calendar: calendar)
            : HumanTime.onDay(reset, now: now, calendar: calendar)
        let f = forecast(now: now, asOf: asOf)
        switch f.state {
        case .full:
            // Nothing to estimate any more: the exact reset ("at 13:50, in 1 h 10 min",
            // "tomorrow at 05:00"). A budget keeps its day ("on 1 Dec").
            guard spend == nil else { return "Budget used up — resets \(resetMoment)" }
            let clock = HumanTime.clock(reset, calendar.timeZone)
            let day = HumanTime.dayName(reset, now: now, calendar: calendar)
            let when = day == "today" ? "at \(clock), in \(HumanTime.exactSpan(reset.timeIntervalSince(now)))"
                                      : "\(day) at \(clock)"
            return "Limit reached — resets \(when)"
        case .runsOut where f.mayBeOutByNow:
            return "At that pace it may be used up by now — resets \(resetMoment)"
        case let .runsOut(hit, _) where f.fromEarlierPeriod:
            // Early on it's last period's pace, said so; the exact margin would be false precision.
            return "At \(priorPeriodName) pace: runs out \(HumanTime.moment(hit, now: now, calendar: calendar))"
        case let .runsOut(hit, _):
            return "Runs out " + runout(hit, reset: reset, now: now, calendar: calendar).text
        case let .lasts(lands) where f.fromEarlierPeriod:
            return "At \(priorPeriodName) pace: about \(figure(f, lands)) by the reset"
        case let .lasts(lands):
            return "Lasts until the reset — on track for about \(figure(f, lands))"
        case .noHoursAtFull:
            return "Spent only while a 5h or weekly limit is full: projects once that has happened"
        case .tooEarly: return "Too early to project"
        case .nothingYet, .noReset: return "Lasts until the reset"
        }
    }

    /// The popup's one line under a bar (2026-12-02): the forecast where it says something, and the
    /// reset once ("Limit reached · resets tomorrow 04:59", "On track for about 45% · resets
    /// 20:09", "Resets 20:09"). A runout already names its reset ("8 h before Saturday's reset"), so
    /// it's left as it is. `sameResetAs`: the row above resets at the same time ("the week"), said
    /// instead of the time again. The CLI has `outlook` and its own reset line.
    public func popupLine(now: Date = Date(), asOf: Date? = nil, calendar: Calendar = .current,
                          sameResetAs: String? = nil, resetShown: Bool = true) -> String {
        guard let reset = resetsAt else { return "" }
        let assumed = resetIsAssumed ? "*" : ""
        let resets = sameResetAs.map { "resets with \($0)" }
            ?? "resets \(Self.shortReset(reset, now: now, calendar: calendar, monthly: spend != nil))\(assumed)"
        func joined(_ s: String) -> String { resetShown ? s + " · " + resets : s }
        let f = forecast(now: now, asOf: asOf)
        switch f.state {
        case .full:
            guard spend == nil else { return joined("Budget used up") }
            if sameResetAs == nil, resetShown, HumanTime.dayName(reset, now: now, calendar: calendar) == "today" {
                return "Limit reached · resets \(HumanTime.clock(reset, calendar.timeZone)), in \(HumanTime.exactSpan(reset.timeIntervalSince(now)))"
            }
            return joined("Limit reached")
        case .runsOut where f.mayBeOutByNow: return joined("At that pace it may be used up by now")
        case let .runsOut(hit, _) where f.fromEarlierPeriod:
            return "At \(priorPeriodName) pace: runs out \(HumanTime.moment(hit, now: now, calendar: calendar))"
        case let .runsOut(hit, _):
            // It names its reset ("the 1 Jan reset"): marked there when it's assumed.
            let (text, namesResetLast) = runout(hit, reset: reset, now: now, calendar: calendar)
            return "Runs out " + text + (namesResetLast ? assumed : "")
        case let .lasts(lands) where f.fromEarlierPeriod: return joined("At \(priorPeriodName) pace: about \(figure(f, lands))")
        case let .lasts(lands): return joined("On track for about \(figure(f, lands))")
        case .tooEarly: return joined("Too early to project")
        // Nothing to say but the reset; why extra usage has no projection is in its hover.
        case .noHoursAtFull, .nothingYet, .noReset:
            return resetShown ? resets.prefix(1).uppercased() + resets.dropFirst() : ""
        }
    }

    /// "resets 1 Jan*" for the amounts line ("*": assumed, see the footnote).
    public func popupReset(now: Date = Date(), calendar: Calendar = .current) -> String? {
        resetsAt.map { "resets " + Self.shortReset($0, now: now, calendar: calendar, monthly: spend != nil) + (resetIsAssumed ? "*" : "") }
    }

    /// "20:09" today, "tomorrow 04:59", "Sat 17:23" within the week, "5 Dec 17:23" after that; a
    /// monthly limit by its day ("1 Jan"), as its reset falls around midnight.
    static func shortReset(_ d: Date, now: Date, calendar: Calendar, monthly: Bool) -> String {
        let f = DateFormatter(); f.locale = HumanTime.en; f.timeZone = calendar.timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        if monthly { f.dateFormat = days < 7 ? "EEE d MMM" : "d MMM"; return f.string(from: d) }
        let clock = HumanTime.clock(d, calendar.timeZone)
        switch days {
        case 0: return clock
        case 1: return "tomorrow \(clock)"
        case 2...6: f.dateFormat = "EEE"; return "\(f.string(from: d)) \(clock)"
        default: f.dateFormat = "d MMM"; return "\(f.string(from: d)) \(clock)"
        }
    }
}

/// Small helpers for "Tuesday night", "tomorrow morning", "1 day 3 h".
enum HumanTime {
    static let en = Locale(identifier: "en_GB")

    static func clock(_ d: Date, _ tz: TimeZone = .current) -> String {
        let f = DateFormatter(); f.locale = en; f.timeZone = tz; f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    /// Exact to the minute, for a known time: "40 min", "1 h 10 min", "3 h".
    static func exactSpan(_ s: TimeInterval) -> String {
        let mins = max(Int((s / 60).rounded(.up)), 1)
        if mins < 60 { return "\(mins) min" }
        return mins % 60 == 0 ? "\(mins / 60) h" : "\(mins / 60) h \(mins % 60) min"
    }

    /// Rounded to one unit, since these are estimates: "40 min", "5 h", "a day", "3 days".
    static func span(_ s: TimeInterval) -> String {
        let mins = Int((s / 60).rounded())
        if mins < 60 { return "\(max(mins, 1)) min" }
        let hours = Int((Double(mins) / 60).rounded())
        if hours < 24 { return "\(hours) h" }
        let days = Int((Double(hours) / 24).rounded())
        return days == 1 ? "a day" : "\(days) days"
    }

    /// Times after midnight and before 05:00 count as the previous day's night.
    static func partOfDay(_ d: Date, calendar: Calendar) -> (day: Date, part: String) {
        let h = calendar.component(.hour, from: d)
        switch h {
        case 0..<5:  return (calendar.date(byAdding: .day, value: -1, to: d)!, "night")
        case 5..<12: return (d, "morning")
        case 12..<17: return (d, "afternoon")
        case 17..<21: return (d, "evening")
        default:     return (d, "night")
        }
    }

    /// "Thursday", "tomorrow", "today" (+ "'s" when possessive), or "14 Nov" beyond 6 days.
    static func dayName(_ d: Date, now: Date, calendar: Calendar, possessive: Bool = false) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: d)).day ?? 0
        let f = DateFormatter(); f.locale = en; f.timeZone = calendar.timeZone
        let name: String
        switch days {
        case 0: name = "today"
        case 1: name = "tomorrow"
        case 2...6: f.dateFormat = "EEEE"; name = f.string(from: d)
        default: f.dateFormat = "d MMM"; name = f.string(from: d)
        }
        guard possessive else { return name }
        return (0...6).contains(days) ? "\(name)'s" : "the \(name)"   // "the 15 Nov reset"
    }

    /// Pace marker tooltip: "41% used, 24% of the time gone: ahead of pace", with the same
    /// ahead / well ahead rule as the menu bar (`PaceLead`).
    static func paceSummary(used: Double, expected: Double) -> String {
        let lead = PaceLead.points(used: used, expected: expected)
        // The tick is how much of the window has gone by, not an expected usage: said as such.
        let status = PaceLead.wellAhead <= lead ? "well ahead of pace"
            : 0 < lead ? "ahead of pace" : lead == 0 ? "on pace" : "under pace"
        return "\(Int(used.rounded()))% used, \(Int(expected.rounded()))% of the time gone: \(status)"
    }

    /// "today", "tomorrow", "on Tuesday", "on 1 Dec": the day only, no part of day.
    static func onDay(_ d: Date, now: Date, calendar: Calendar) -> String {
        let name = dayName(d, now: now, calendar: calendar)
        return name == "today" || name == "tomorrow" ? name : "on \(name)"
    }

    /// "tonight", "this afternoon", "tomorrow morning", "Tuesday night", "on 14 Nov".
    static func moment(_ d: Date, now: Date, calendar: Calendar) -> String {
        // Only the target is shifted (02:00 Wed → "Tuesday night"); "now" stays on its
        // calendar day, so at 00:49 Sunday, Sunday 19:00 is "this evening", not "tomorrow".
        let (day, part) = partOfDay(d, calendar: calendar)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: day)).day ?? 0
        switch days {
        case ...0: return part == "night" ? "tonight" : "this \(part)"
        case 1: return "tomorrow \(part)"
        case 2...6: return "\(dayName(day, now: now, calendar: calendar)) \(part)"
        default: return "on \(dayName(day, now: now, calendar: calendar))"
        }
    }
}

public struct UsageSnapshot {
    public enum Source: String { case oauth, statusLine = "status-line" }
    public let source: Source
    public let capturedAt: Date
    public private(set) var windows: [UsageWindow]
    /// Server-side `pace` / `indicator` objects (OAuth only). Observed as null so far;
    /// kept raw so the app can show them once Anthropic fills them in.
    public var serverPace: Any? = nil
    public var serverIndicator: Any? = nil
    /// `limits[].severity` keyed by window ("five_hour", "seven_day"), e.g. "normal".
    public var severity: [String: String] = [:]
    /// `five_hour`'s `limit_dollars`, `used_dollars` and `remaining_dollars` as their JSON types
    /// ("limit_dollars: number, used_dollars: number, remaining_dollars: null"), once any of them
    /// isn't null: null so far, so their unit isn't known. Types only, never the amounts (the app
    /// logs this line once, to learn the format).
    public var sessionDollarFields: String? = nil
    /// Whether extra usage is turned on (`spend.enabled`, else `extra_usage.is_enabled`); nil when
    /// the response doesn't say (status line, older saved numbers).
    public var extraEnabled: Bool? = nil

    public func window(_ key: String) -> UsageWindow? { windows.first { $0.key == key } }

    /// The same snapshot with other windows. Copied, not rebuilt, so no field gets lost on the way.
    func with(windows: [UsageWindow]) -> UsageSnapshot { var s = self; s.windows = windows; return s }
}

public enum UsageError: Error, CustomStringConvertible {
    case noCredentials
    case tokenExpired(Date)
    case http(Int)
    case badResponse(String)
    case noSnapshot
    case staleSnapshot(Date)

    public var description: String {
        switch self {
        case .noCredentials:           return "No Claude Code credentials in Keychain (run `claude` and sign in)"
        case .tokenExpired(let d):     return "Claude Code token expired at \(d); it refreshes the next time Claude Code runs"
        case .http(let code):          return "Usage endpoint returned HTTP \(code)"
        case .badResponse(let why):    return "Unexpected usage response: \(why)"
        case .noSnapshot:              return "No status-line snapshot yet"
        case .staleSnapshot(let d):    return "Status-line snapshot is stale (from \(d))"
        }
    }
}

extension UsageError {
    /// One short line for the UI, for any error a fetch can throw.
    public static func shortMessage(for error: Error) -> String {
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return "Offline"
            case .timedOut:
                return "Request timed out"
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Can't reach Claude's servers"
            default:
                return "Network error"
            }
        }
        guard let e = error as? UsageError else { return "Couldn't fetch usage" }
        switch e {
        case .noCredentials:             return "Not signed in: sign in to Claude Code"
        case .tokenExpired:              return "Login expired: open Claude Code"
        case .http(401), .http(403):     return "Login expired: open Claude Code"
        case .http(429):                 return "Too many requests, will retry"
        case .http(let c) where c >= 500: return "Claude's usage service is down"
        case .http(let c):               return "Usage request failed (HTTP \(c))"
        case .badResponse:               return "Usage data format changed"
        case .noSnapshot, .staleSnapshot: return "No usage data yet"
        }
    }
}

public final class UsageReader {
    public static let keychainService = "Claude Code-credentials"
    public static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    /// claude.ai's Settings > Usage, where extra usage ("usage credits") is turned on or off and its
    /// monthly limit set. Only opened in the browser, never fetched.
    public static let extraSettingsURL = URL(string: "https://claude.ai/settings/usage")!
    /// The same page in the Claude desktop app (`claudeDesktopBundleID`), which takes `claude://claude.ai/<path>`
    /// links. Undocumented: read from the app (18.35363) and tried on 2026-12-12.
    public static let extraSettingsAppURL = URL(string: "claude://claude.ai/settings/usage")!
    public static let claudeDesktopBundleID = "com.anthropic.claudefordesktop"
    public static let snapshotURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/usage-snapshot.json")

    /// Snapshots older than this are ignored by `fetch()` when falling back.
    public var maxSnapshotAge: TimeInterval = 6 * 3600

    public init() {}

    // MARK: Combined

    /// Tries the OAuth endpoint first, then the status-line snapshot.
    public func fetch() async -> Result<UsageSnapshot, UsageError> {
        do {
            return .success(try await fetchOAuth())
        } catch let oauthError as UsageError {
            if let snap = try? readSnapshot(maxAge: maxSnapshotAge) { return .success(snap) }
            return .failure(oauthError)
        } catch {
            if let snap = try? readSnapshot(maxAge: maxSnapshotAge) { return .success(snap) }
            return .failure(.badResponse(error.localizedDescription))
        }
    }

    // MARK: Source 1 — OAuth

    struct Credentials { let accessToken: String; let expiresAt: Date? }

    /// Reads Claude Code's credentials the way Claude Code itself does: through Apple's `security`
    /// tool, which the item trusts because Claude Code writes it with that tool. Asking the Keychain
    /// directly would show a password dialog after every rebuild of this app and every token refresh
    /// (each rewrite of the item resets its list of allowed apps). Falls back to the direct read
    /// only if the tool itself can't run.
    func readCredentials() throws -> Credentials {
        let data: Data
        switch Self.readWithSecurityTool() {
        case .found(let d): data = d
        case .notFound: throw UsageError.noCredentials
        case .toolFailed: data = try Self.readWithKeychainAPI()
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { throw UsageError.noCredentials }

        var expires: Date?
        if let ms = oauth["expiresAt"] as? Double { expires = Date(timeIntervalSince1970: ms / 1000) }
        return Credentials(accessToken: token, expiresAt: expires)
    }

    enum ToolRead { case found(Data), notFound, toolFailed }

    /// `security find-generic-password -s <service> -w`: prints the secret on stdout (exit 44: no such item).
    /// The output goes straight from the pipe into memory; it is never written anywhere.
    static func readWithSecurityTool(timeout: TimeInterval = 60) -> ToolRead {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", keychainService, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        // A locked keychain makes the tool ask to unlock it; don't wait forever.
        // (The output is a few KB, well within the pipe's buffer, so it's read after the exit.)
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { return .toolFailed }
        if done.wait(timeout: .now() + timeout) == .timedOut { p.terminate(); return .toolFailed }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        switch p.terminationStatus {
        case 0: break
        case 44: return .notFound
        default: return .toolFailed
        }
        var text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // Secrets that aren't plain text are printed as hex.
        if !text.hasPrefix("{"), text.count % 2 == 0, text.allSatisfy(\.isHexDigit) {
            var bytes = [UInt8](); bytes.reserveCapacity(text.count / 2)
            var i = text.startIndex
            while i < text.endIndex {
                let j = text.index(i, offsetBy: 2)
                bytes.append(UInt8(text[i..<j], radix: 16)!); i = j
            }
            text = String(decoding: bytes, as: UTF8.self)
        }
        return text.isEmpty ? .notFound : .found(Data(text.utf8))
    }

    static func readWithKeychainAPI() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data
        else { throw UsageError.noCredentials }
        return data
    }

    /// `saveResponseTo`: also keep the response's usage part there (see `LastUsage`).
    public func fetchOAuth(saveResponseTo url: URL? = nil) async throws -> UsageSnapshot {
        let data = try await fetchOAuthRaw()
        let snap = try Self.parseOAuth(data)
        if let url { LastUsage.save(data, capturedAt: snap.capturedAt, to: url) }
        // The status-line file may be old for usage numbers, but a reset still in the future is valid.
        return Self.confirmingBudgetReset(snap, from: try? readSnapshot())
    }

    /// Replaces an assumed budget reset with the one Claude Code passed to the status line
    /// (`rate_limits.spend_limit.resets_at`, from the server's overage-reset header),
    /// as long as that reset hasn't passed yet.
    static func confirmingBudgetReset(_ snap: UsageSnapshot, from statusLine: UsageSnapshot?,
                                      now: Date = Date()) -> UsageSnapshot {
        guard let i = snap.windows.firstIndex(where: { $0.key == "extra_usage" && $0.resetIsAssumed }),
              let seen = statusLine?.window("extra_usage"), let reset = seen.resetsAt, reset > now
        else { return snap }
        var windows = snap.windows
        windows[i] = windows[i].withReset(reset, assumed: false, period: seen.spend?.period)
        return snap.with(windows: windows)
    }

    /// Raw response body (usage data only; contains no credentials).
    public func fetchOAuthRaw() async throws -> Data {
        let creds = try readCredentials()
        if let exp = creds.expiresAt, exp < Date() { throw UsageError.tokenExpired(exp) }

        var req = URLRequest(url: Self.usageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("Bearer \(creds.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw UsageError.http(code) }
        return data
    }

    /// Every top-level object that has a numeric `utilization` becomes a window,
    /// so new buckets show up without code changes.
    static func parseOAuth(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.badResponse("not a JSON object")
        }
        var windows: [UsageWindow] = []
        for (key, value) in root {
            guard let obj = value as? [String: Any],
                  let util = (obj["utilization"] as? NSNumber)?.doubleValue else { continue }
            windows.append(UsageWindow(key: key, percent: util,
                                       resetsAt: (obj["resets_at"] as? String).flatMap(parseISO)))
        }
        // Extra usage on a plan with a session can come with `utilization: null` (the $ amounts
        // only, in `extra_usage` or `spend`): it becomes the same "extra_usage" window, its share
        // worked out from the amounts, so its history goes on. Not while it's switched off.
        let extraOff = (root["extra_usage"] as? [String: Any])?["is_enabled"] as? Bool == false
        if !windows.contains(where: { $0.key == "extra_usage" }), !extraOff, let spend = parseSpend(root) {
            let pct = Double(spend.used.minor) / Double(spend.limit.minor) * 100
            windows.append(UsageWindow(key: "extra_usage", percent: pct, resetsAt: nil))
        }
        if let i = windows.firstIndex(where: { $0.key == "extra_usage" }), let spend = parseSpend(root) {
            let w = windows[i]
            // A `limits` row of kind "spend" carries the real reset and period (gateway spec);
            // prefer the active one when there are several.
            let rows = (root["limits"] as? [[String: Any]] ?? []).filter { $0["kind"] as? String == "spend" }
            let row = rows.first { $0["is_active"] as? Bool == true } ?? rows.first
            let rowReset = (row?["resets_at"] as? String).flatMap(parseISO)
            var s = spend
            if let group = row?["group"] as? String { s.period = group }
            let real = w.resetsAt ?? rowReset
            windows[i] = UsageWindow(key: w.key, percent: w.percent, resetsAt: real ?? Spend.assumedReset(after: now),
                                     spend: s, resetIsAssumed: real == nil)
        }
        // A model's own weekly limit sent only as a `limits` row ("weekly_scoped" with a model scope,
        // e.g. Fable): the same "seven_day_<model>" window a top-level object would give.
        for limit in root["limits"] as? [[String: Any]] ?? [] {
            guard let key = Self.scopedKey(limit), !windows.contains(where: { $0.key == key }),
                  let pct = (limit["percent"] as? NSNumber)?.doubleValue else { continue }
            windows.append(UsageWindow(key: key, percent: pct, resetsAt: (limit["resets_at"] as? String).flatMap(parseISO)))
        }
        guard !windows.isEmpty else {
            throw UsageError.badResponse("no utilization fields (keys: \(root.keys.sorted()))")
        }
        var snap = UsageSnapshot(source: .oauth, capturedAt: now, windows: windows.sorted { $0.key < $1.key })
        if let sev = (root["spend"] as? [String: Any])?["severity"] as? String { snap.severity["extra_usage"] = sev }
        snap.sessionDollarFields = Self.sessionDollarFields(root)
        snap.extraEnabled = ((root["spend"] as? [String: Any])?["enabled"] as? Bool)
            ?? ((root["extra_usage"] as? [String: Any])?["is_enabled"] as? Bool)
        snap.serverPace = root["pace"].flatMap { $0 is NSNull ? nil : $0 }
        snap.serverIndicator = root["indicator"].flatMap { $0 is NSNull ? nil : $0 }
        // "weekly_opus" → "seven_day_opus", and so on for any model's weekly limit.
        let kindToKey = ["session": "five_hour", "weekly_all": "seven_day", "spend": "extra_usage"]
        for limit in root["limits"] as? [[String: Any]] ?? [] {
            if let kind = limit["kind"] as? String, let sev = limit["severity"] as? String {
                let key = Self.scopedKey(limit) ?? kindToKey[kind]
                    ?? (kind.hasPrefix("weekly_") ? "seven_day_" + kind.dropFirst("weekly_".count) : kind)
                snap.severity[key] = sev
            }
        }
        return snap
    }

    /// See `UsageSnapshot.sessionDollarFields`.
    static func sessionDollarFields(_ root: [String: Any]) -> String? {
        guard let fh = root["five_hour"] as? [String: Any] else { return nil }
        let keys = ["limit_dollars", "used_dollars", "remaining_dollars"]
        func type(_ v: Any?) -> String {
            switch v {
            case nil: return "missing"
            case is NSNull: return "null"
            case let n as NSNumber: return CFGetTypeID(n) == CFBooleanGetTypeID() ? "bool" : "number"
            case is String: return "string"
            case is [String: Any]: return "object (" + ((v as? [String: Any])?.keys.sorted().joined(separator: ", ") ?? "") + ")"
            case is [Any]: return "array"
            default: return "other"
            }
        }
        guard keys.contains(where: { k in fh[k].map { !($0 is NSNull) } ?? false }) else { return nil }
        return keys.map { "\($0): \(type(fh[$0]))" }.joined(separator: ", ")
    }

    /// "seven_day_fable" for a `limits` row of kind "weekly_scoped" scoped to a model ("Fable").
    static func scopedKey(_ limit: [String: Any]) -> String? {
        guard limit["kind"] as? String == "weekly_scoped",
              let model = ((limit["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String,
              !model.isEmpty else { return nil }
        return "seven_day_" + model.lowercased().replacingOccurrences(of: " ", with: "_")
    }

    /// Reads `spend.used` / `spend.limit` ({amount_minor, currency, exponent}); falls back to
    /// `extra_usage.used_credits` / `monthly_limit` (minor units, `decimal_places`, `currency`).
    static func parseSpend(_ root: [String: Any]) -> Spend? {
        func money(_ any: Any?, currency fallback: String?) -> Money? {
            guard let o = any as? [String: Any],
                  let minor = (o["amount_minor"] as? NSNumber)?.int64Value,
                  let currency = (o["currency"] as? String) ?? fallback else { return nil }
            return Money(minor: minor, exponent: (o["exponent"] as? NSNumber)?.intValue ?? 2, currency: currency)
        }
        let extra = root["extra_usage"] as? [String: Any]
        let reached = (extra?["spend_limit_reached"] as? Bool) ?? false
        if let s = root["spend"] as? [String: Any],
           let used = money(s["used"], currency: nil),
           let limit = money(s["limit"], currency: used.currency), limit.minor > 0 {
            return Spend(used: used, limit: limit, limitReached: reached)
        }
        guard let extra,
              let used = (extra["used_credits"] as? NSNumber)?.doubleValue,
              let limit = (extra["monthly_limit"] as? NSNumber)?.doubleValue, limit > 0,
              let currency = extra["currency"] as? String else { return nil }
        let exp = (extra["decimal_places"] as? NSNumber)?.intValue ?? 2
        return Spend(used: Money(minor: Int64(used.rounded()), exponent: exp, currency: currency),
                     limit: Money(minor: Int64(limit.rounded()), exponent: exp, currency: currency),
                     limitReached: reached)
    }

    // MARK: Source 2 — status-line snapshot

    public func readSnapshot(maxAge: TimeInterval? = nil) throws -> UsageSnapshot {
        guard let data = try? Data(contentsOf: Self.snapshotURL) else { throw UsageError.noSnapshot }
        let snap = try Self.parseSnapshot(data)
        if let maxAge, Date().timeIntervalSince(snap.capturedAt) > maxAge {
            throw UsageError.staleSnapshot(snap.capturedAt)
        }
        return snap
    }

    /// Expects `{ "captured_at": <epoch s>, "rate_limits": { "five_hour": {"used_percentage", "resets_at"}, ... } }`.
    static func parseSnapshot(_ data: Data) throws -> UsageSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else {
            throw UsageError.badResponse("snapshot has no rate_limits")
        }
        let captured = (root["captured_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? .distantPast
        var windows: [UsageWindow] = []
        for (key, value) in limits {
            guard let obj = value as? [String: Any],
                  let pct = (obj["used_percentage"] as? NSNumber)?.doubleValue else { continue }
            let reset = ((obj["resets_at"] ?? obj["reset_at"]) as? NSNumber)
                .map { Date(timeIntervalSince1970: $0.doubleValue) }
            if key == "spend_limit" {
                // {used_percentage, resets_at, used_usd?, limit_usd?, period?}; amounts are USD only.
                var spend: Spend?
                if let used = (obj["used_usd"] as? NSNumber)?.doubleValue,
                   let limit = (obj["limit_usd"] as? NSNumber)?.doubleValue, limit > 0 {
                    spend = Spend(used: Money(minor: Int64((used * 100).rounded()), exponent: 2, currency: "USD"),
                                  limit: Money(minor: Int64((limit * 100).rounded()), exponent: 2, currency: "USD"),
                                  limitReached: pct >= 100, period: obj["period"] as? String)
                }
                windows.append(UsageWindow(key: "extra_usage", percent: pct, resetsAt: reset, spend: spend))
                continue
            }
            windows.append(UsageWindow(key: key, percent: pct, resetsAt: reset))
        }
        guard !windows.isEmpty else { throw UsageError.badResponse("snapshot rate_limits empty") }
        return UsageSnapshot(source: .statusLine, capturedAt: captured, windows: windows.sorted { $0.key < $1.key })
    }

    private static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

/// The last good usage response, so the app can show numbers right away at launch, before its
/// first fetch succeeds (offline, rate-limited, login expired). Only the fields the app reads
/// are kept: the limits with their numbers and reset times, and the budget's used and limit.
/// Stored next to the history in ~/Library/Application Support/UsageMeter/last-usage.json.
public enum LastUsage {
    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("UsageMeter/last-usage.json")
    }

    /// Exactly the fields `parseOAuth` reads, so nothing else from the response (balances,
    /// billing settings) ends up on disk.
    private static let windowFields: Set<String> = ["utilization", "resets_at", "spend_limit_reached", "is_enabled",
                                                    "used_credits", "monthly_limit", "currency", "decimal_places", "is_enabled"]
    private static let spendFields: Set<String> = ["used", "limit", "severity", "enabled"]
    /// `scope` and `percent`: a model's weekly limit sent only as a row (Fable) is read from them.
    private static let limitFields: Set<String> = ["kind", "is_active", "group", "resets_at", "severity", "scope", "percent"]

    static func save(_ data: Data, capturedAt: Date, to url: URL) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func keep(_ o: Any?, _ fields: Set<String>) -> [String: Any]? {
            (o as? [String: Any])?.filter { fields.contains($0.key) }
        }
        var usage: [String: Any] = [:]
        // Extra usage too when its utilization is null (read from its amounts, see `parseOAuth`).
        for (key, value) in root where (value as? [String: Any])?["utilization"] is NSNumber || key == "extra_usage" {
            usage[key] = keep(value, windowFields)
        }
        usage["spend"] = keep(root["spend"], spendFields)
        usage["limits"] = (root["limits"] as? [Any])?.compactMap { keep($0, limitFields) }
        for key in ["pace", "indicator"] { usage[key] = root[key] }
        let file: [String: Any] = ["captured_at": capturedAt.timeIntervalSince1970, "response": usage]
        guard let out = try? JSONSerialization.data(withJSONObject: file, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? out.write(to: url, options: .atomic)
    }

    /// The saved numbers, without the limits that have reset since (their numbers would be
    /// wrong now). nil when nothing is saved or nothing is left.
    public static func load(from url: URL = defaultURL, now: Date = Date()) -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = (file["captured_at"] as? NSNumber)?.doubleValue,
              let response = file["response"],
              let raw = try? JSONSerialization.data(withJSONObject: response),
              let snap = try? UsageReader.parseOAuth(raw, now: Date(timeIntervalSince1970: t)) else { return nil }
        let current = snap.windows.filter { w in w.resetsAt.map { now < $0 } ?? true }
        guard !current.isEmpty else { return nil }
        return snap.with(windows: current)
    }
}

/// A limit's colour, from least to most urgent (see `Forecast.colour`).
public enum LimitColour: Int, Comparable, Sendable {
    case plain, green, yellow, orange, red
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// How far usage is ahead of the pace marker, in whole percentage points, as ClaudeUsageBar's
/// pace icon counts it: ahead from 1 point, well ahead from 15. A week burns 100 / 7 ≈ 14.3
/// points a day, so 15 points ahead is about a day early: at that rate the limit runs out
/// roughly a day before the reset.
public enum PaceLead {
    public static let wellAhead = 15
    public static func points(used: Double, expected: Double) -> Int { Int((used - expected).rounded()) }
}

extension Date {
    // Use these instead of `>=` / `<=` on dates. Some Xcode SDKs (seen with Xcode 27.2 on
    // macOS 27.2) compile those two operators to Foundation symbols that macOS doesn't export,
    // so the binary crashes (or won't launch) the first time one runs. `<` is unaffected.
    // MenuBar/build.sh and test.sh refuse to produce binaries that reference them.
    public func isAtOrAfter(_ other: Date) -> Bool { !(self < other) }
    public func isAtOrBefore(_ other: Date) -> Bool { !(other < self) }
}
