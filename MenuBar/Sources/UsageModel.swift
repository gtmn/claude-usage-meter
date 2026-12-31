import AppKit
import Foundation
import Network

extension UsageSnapshot {
    /// Fixed numbers for layout checks (`--sample`, `--render-preview`); needs no Keychain access.
    static var sample: UsageSnapshot { sample(CommandLine.arguments) }

    /// `full`: the session at its limit, resetting in 1 h 10 min. `burst`: 58% twenty minutes in.
    /// `runout`: the session at 70% with 2 h left, projected to run out, and the week on track (40%).
    static func sample(_ args: [String]) -> UsageSnapshot {
        let now = Date()
        var session: (percent: Double, left: TimeInterval) = (20, 2 * 3600)
        if args.contains("full") { session = (100, 70 * 60) }
        if args.contains("burst") { session = (58, 280 * 60) }
        if args.contains("runout") { session = (70, 2 * 3600) }
        let week: Double = args.contains("runout") ? 40 : 60
        return UsageSnapshot(source: .oauth, capturedAt: now, windows: [
            UsageWindow(key: "five_hour", percent: session.percent, resetsAt: now.addingTimeInterval(session.left)),
            UsageWindow(key: "seven_day", percent: week, resetsAt: now.addingTimeInterval(3 * 86400)),
        ])
    }

    /// An Enterprise seat: only a monthly $ budget, no 5 h / 7 d windows (`--sample enterprise`).
    static var sampleEnterprise: UsageSnapshot { sampleEnterprise(over: CommandLine.arguments.contains("over")) }

    /// `over`: spending at 1.3 times an even pace, so the budget is projected to run out before the
    /// reset whatever the date (at least 20% used, so it's never too early to project).
    static func sampleEnterprise(over: Bool) -> UsageSnapshot {
        let now = Date(), reset = Spend.assumedReset(after: now)
        let start = Spend.utc.date(byAdding: .month, value: -1, to: reset)!
        let elapsed = now.timeIntervalSince(start) / reset.timeIntervalSince(start)
        let used: Int64 = CommandLine.arguments.first { $0.hasPrefix("used=") }.flatMap { Int64($0.dropFirst(5)) }
            ?? (over ? Int64(200000 * min(max(elapsed * 1.3, 0.2), 0.95)) : 41280)
        let spend = Spend(used: Money(minor: used, exponent: 2, currency: "USD"),
                          limit: Money(minor: 200000, exponent: 2, currency: "USD"))
        return UsageSnapshot(source: .oauth, capturedAt: Date(), windows: [
            UsageWindow(key: "extra_usage", percent: spend.percent, resetsAt: Spend.assumedReset(after: Date()),
                        spend: spend, resetIsAssumed: CommandLine.arguments.contains("assumed")),
        ])
    }

    /// Pro/Max with extra usage turned on: the sample plus a monthly $ limit (`--sample extra`).
    /// `extraout`: its monthly limit used up.
    static var sampleWithExtra: UsageSnapshot { sampleWithExtra(CommandLine.arguments) }
    static func sampleWithExtra(_ args: [String]) -> UsageSnapshot {
        let out = args.contains("extraout")
        let spend = Spend(used: Money(minor: out ? 5000 : 1240, exponent: 2, currency: "USD"),
                          limit: Money(minor: 5000, exponent: 2, currency: "USD"), limitReached: out)
        let s = sample
        return UsageSnapshot(source: s.source, capturedAt: s.capturedAt, windows: s.windows + [
            UsageWindow(key: "extra_usage", percent: spend.percent, resetsAt: Spend.assumedReset(after: Date()),
                        spend: spend, resetIsAssumed: CommandLine.arguments.contains("assumed")),
        ])
    }

    /// With a model's own weekly limit added (`fable`): Fable at 35%, resetting with the week.
    var withSampleFable: UsageSnapshot {
        guard let week = window("seven_day") else { return self }
        return UsageSnapshot(source: source, capturedAt: capturedAt, windows: windows + [
            UsageWindow(key: "seven_day_fable", percent: 35, resetsAt: week.resetsAt),
        ])
    }

    func withFableIf(_ on: Bool) -> UsageSnapshot { on ? withSampleFable : self }

    /// Extra usage on a Pro/Max account: a $ limit next to the session and week windows.
    var extraUsage: UsageWindow? {
        guard !isBudgetOnly, let w = window("extra_usage"), w.spend != nil else { return nil }
        return w
    }

    /// True when the account has no session/week windows, so the $ budget is the only limit.
    var isBudgetOnly: Bool { window("five_hour") == nil && window("seven_day") == nil && window("extra_usage")?.spend != nil }

    /// The $ window is the account's own budget (Enterprise/Team, budget only), not extra usage on
    /// top of a session or weekly limit (Pro/Max, or an Enterprise seat with limits), which is only
    /// spent once a limit runs out.
    var hasOwnBudget: Bool { isBudgetOnly }
}

extension UsageHistory {
    /// A plausible made-up history ending at the snapshot's numbers, for `--sample` and screenshots:
    /// work happens on weekdays between 08:00 and 19:00, with a fixed pseudo-random wobble.
    static func sample(for snap: UsageSnapshot, now: Date = Date()) -> UsageHistory {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        var seed: UInt64 = 42
        func wobble() -> Double {   // 0.4 ... 1.6, deterministic
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return 0.4 + Double(seed >> 33) / Double(1 << 31) * 1.2
        }
        func working(_ t: Date) -> Bool {
            let h = cal.component(.hour, from: t), wd = cal.component(.weekday, from: t)
            return (2...6).contains(wd) && (8..<19).contains(h)
        }
        let step: TimeInterval = 20 * 60
        var pts: [HistoryPoint] = []

        if let w = snap.window("extra_usage"), let spend = w.spend, let reset = w.resetsAt, let d = w.duration {
            let start = reset.addingTimeInterval(-d)
            let times = stride(from: start, through: now, by: step).map { $0 }
            let rates = times.map { working($0) ? wobble() : 0 }
            let total = max(rates.reduce(0, +), 1)
            var acc = 0.0
            for (t, r) in zip(times, rates) {
                acc += r
                let used = Double(spend.used.minor) * acc / total
                pts.append(HistoryPoint(t: t, key: w.key, percent: used / Double(spend.limit.minor) * 100,
                                        usedMinor: Int64(used.rounded())))
            }
        }
        if let week = snap.window("seven_day"), let weekReset = week.resetsAt {
            let start = now.addingTimeInterval(-7 * 86400)
            let weekStart = weekReset.addingTimeInterval(-7 * 86400)
            let times = stride(from: start, through: now, by: step).map { $0 }
            let rates = times.map { working($0) ? wobble() : 0 }
            let inWindow = zip(times, rates).filter { $0.0.isAtOrAfter(weekStart) }.map(\.1).reduce(0, +)
            let perUnit = week.percent / max(inWindow, 1)
            let before = zip(times, rates).filter { $0.0 < weekStart }.map(\.1).reduce(0, +)
            let perUnitBefore = 30 / max(before, 1)   // previous week: 55% → 85% by its reset
            let fable = snap.window("seven_day_fable")   // follows the week's curve, scaled to its own number
            // Before this week's window began, the previous week was already at 55% and rising.
            var weekAcc = 55.0, session = 0.0, sessionEnd = Date.distantPast, inThisWeek = false
            for (t, r) in zip(times, rates) {
                if t.isAtOrAfter(weekStart) && !inThisWeek { inThisWeek = true; weekAcc = 0 }   // weekly reset
                weekAcc += r * (inThisWeek ? perUnit : perUnitBefore)
                if t.isAtOrAfter(sessionEnd) { session = 0; if r > 0 { sessionEnd = t.addingTimeInterval(5 * 3600) } }
                session += r * 2.2
                pts.append(HistoryPoint(t: t, key: "seven_day", percent: min(weekAcc, 100)))
                pts.append(HistoryPoint(t: t, key: "five_hour", percent: min(session, 100)))
                if let f = fable { pts.append(HistoryPoint(t: t, key: f.key, percent: min(weekAcc * f.percent / max(week.percent, 1), 100))) }
            }
            // End exactly on the snapshot's numbers.
            pts.append(HistoryPoint(t: now, key: "seven_day", percent: week.percent))
            if let s = snap.window("five_hour") { pts.append(HistoryPoint(t: now, key: "five_hour", percent: s.percent)) }
            if let f = fable { pts.append(HistoryPoint(t: now, key: f.key, percent: f.percent)) }
        }
        return UsageHistory(points: samplePast(for: snap, now: now) + pts)
    }

    /// Earlier weeks and months for the sample, so the overview and the ‹ › steps have something to
    /// show: hourly points on weekday working hours, each period rising to a fixed peak (some run out).
    private static func samplePast(for snap: UsageSnapshot, now: Date) -> [HistoryPoint] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        func working(_ t: Date) -> Bool {
            let h = cal.component(.hour, from: t), wd = cal.component(.weekday, from: t)
            return (2...6).contains(wd) && (8..<19).contains(h)
        }
        /// Rises over `times` to `peak` at their end (or to 100 by `runsOutAt` of the way), then holds.
        func rise(_ times: [Date], key: String, from: Double = 0, peak: Double, runsOutAt: Double? = nil,
                  limitMinor: Int64? = nil) -> [HistoryPoint] {
            let busy = times.map { working($0) ? 1.0 : 0.0 }
            let cut = runsOutAt.map { Int(Double(times.count) * $0) } ?? times.count
            let total = max(busy.prefix(cut).reduce(0, +), 1)
            var acc = 0.0
            return times.enumerated().map { i, t in
                if i < cut { acc += busy[i] }
                let p = from + (peak - from) * min(acc / total, 1)
                return HistoryPoint(t: t, key: key, percent: p, usedMinor: limitMinor.map { Int64(Double($0) * p / 100) })
            }
        }
        var pts: [HistoryPoint] = []
        if let week = snap.window("seven_day"), let reset = week.resetsAt {
            let weekStart = reset.addingTimeInterval(-7 * 86400), sampleStart = now.addingTimeInterval(-7 * 86400)
            // Peaks of the 11 weeks before last week, oldest first; 100 runs out before the reset.
            let peaks: [Double] = [62, 100, 78, 45, 91, 100, 70, 52, 83, 100, 66]
            // How often the 5 h session hit its limit in each of those weeks: the busy weeks, mostly.
            let sessionHits = [0, 3, 1, 0, 2, 4, 0, 0, 1, 3, 0]
            for (i, peak) in peaks.enumerated() {
                let start = weekStart.addingTimeInterval(-Double(peaks.count + 1 - i) * 7 * 86400)
                let times = stride(from: start, to: start.addingTimeInterval(7 * 86400), by: 3600).map { $0 }
                pts += rise(times, key: "seven_day", peak: peak, runsOutAt: peak == 100 ? 0.75 : nil)
                // Afternoon sessions on the first weekdays: 13:00 at 45%, full by 14:40, reset at 18:00.
                let weekdays = (0..<7).map { start.addingTimeInterval(Double($0) * 86400) }
                    .filter { (2...6).contains(cal.component(.weekday, from: $0)) }
                for day in weekdays.prefix(sessionHits[i]) {
                    let noon = cal.date(bySettingHour: 13, minute: 0, second: 0, of: day) ?? day
                    for (h, v) in [(0.0, 45.0), (1.0, 85), (1.67, 100), (3, 100), (4.5, 100), (5, 0)] {
                        pts.append(HistoryPoint(t: noon.addingTimeInterval(h * 3600), key: "five_hour", percent: v))
                    }
                }
            }
            // Last week up to where the detailed sample starts (at 55%).
            let lastWeek = weekStart.addingTimeInterval(-7 * 86400)
            pts += rise(stride(from: lastWeek, to: sampleStart, by: 3600).map { $0 }, key: "seven_day", peak: 55)
        }
        if let w = snap.window("extra_usage"), let spend = w.spend, w.spend?.periodLength == nil,
           let current = UsageHistory.periodStart(of: w, back: 0) {
            // The 5 months before this one, oldest first, as shares of the budget.
            let shares: [Double] = [48, 71, 100, 62, 55]
            for (i, share) in shares.enumerated() {
                guard let start = Spend.utc.date(byAdding: .month, value: -(shares.count - i), to: current),
                      let end = Spend.utc.date(byAdding: .month, value: 1, to: start) else { continue }
                let times = stride(from: start, to: end, by: 3600).map { $0 }
                pts += rise(times, key: w.key, peak: share, runsOutAt: share == 100 ? 0.78 : nil,
                            limitMinor: spend.limit.minor)
            }
        }
        return pts
    }

    /// A week held back from for previews (`marks`), its numbers, history and marks: an early reset on its second
    /// day, 85% three days later (easing off), 98% a day on (only sparingly), then 99% and never 100%. Two earlier
    /// weeks have marks too.
    static func sampleHeldBack(now: Date = Date()) -> (UsageSnapshot, UsageHistory, Marks) {
        let day: TimeInterval = 86400
        let base = UsageSnapshot.sample([])
        let reset = now.addingTimeInterval(day * 0.8), start = reset.addingTimeInterval(-7 * day)
        let snap = UsageSnapshot(source: .oauth, capturedAt: now, windows: base.windows.map {
            $0.key == "seven_day" ? UsageWindow(key: $0.key, percent: 99, resetsAt: reset) : $0
        })
        let corners: [(Double, Double)] = [(0, 0), (1.2, 45), (1.21, 0), (4.17, 85), (5.12, 98), (5.4, 99), (6.2, 99)]
        var week: [HistoryPoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            for d in stride(from: a.0, to: b.0, by: 1.0 / 72) {
                week.append(HistoryPoint(t: start.addingTimeInterval(d * day), key: "seven_day",
                                         percent: (a.1 + (b.1 - a.1) * (d - a.0) / (b.0 - a.0)).rounded()))
            }
        }
        week.append(HistoryPoint(t: now, key: "seven_day", percent: 99))
        let rest = sample(for: snap, now: now).points.filter { $0.key != "seven_day" || $0.t < start }
        func mark(_ kind: HoldKind, _ days: Double, _ note: String? = nil) -> Mark {
            Mark(kind: kind, at: start.addingTimeInterval(days * day), note: note)
        }
        return (snap, UsageHistory(points: rest + week), Marks([
            mark(.easingOff, 4.17, "The day before already looked tight"), mark(.onlySparingly, 5.12),
            mark(.easingOff, -17), mark(.backToNormal, -15.5), mark(.onlySparingly, -51.5),
        ]))
    }

    /// Two made-up accounts for previews (`accounts`): "Example Org" of another kind until two days
    /// ago, then "Sample Co", the snapshot's. The switch note asks about the earlier one.
    /// `sameKind`: both of the snapshot's kind (their lines share the charts).
    static func sampleAccounts(for snap: UsageSnapshot, now: Date = Date(), sameKind: Bool = false) -> (UsageHistory, AccountLog) {
        let switchAt = now.addingTimeInterval(-2 * 86400)
        let base = sameKind ? snap : snap.isBudgetOnly ? UsageSnapshot.sample([]) : UsageSnapshot.sampleEnterprise(over: false)
        // As fetched when it was last signed in: its budget's month is the one of the switch.
        let otherSnap = UsageSnapshot(source: .oauth, capturedAt: switchAt, windows: base.windows.map { w in
            w.key == "extra_usage" ? w.withReset(Spend.assumedReset(after: switchAt), assumed: true)
                : w.withReset(w.resetsAt?.addingTimeInterval(-2 * 86400), assumed: w.resetIsAssumed)
        })
        // Its last point before the switch: one at that very moment would count as the new account's.
        let other = sample(for: otherSnap, now: switchAt).points.filter { $0.t < switchAt }
        let mine = sample(for: snap, now: now).points.filter { $0.t.isAtOrAfter(switchAt) }
        var log = AccountLog(periods: [
            AccountPeriod(account: "sample-other", name: "Example Org", since: other.first?.t ?? switchAt, kind: otherSnap.planKind),
            AccountPeriod(account: "sample-me", name: "Sample Co", since: switchAt, kind: snap.planKind),
        ], noteAbout: "sample-other")
        log.remember(otherSnap, for: "sample-other")
        log.remember(snap, for: "sample-me")
        return (UsageHistory(points: other + mine), log)
    }

    /// The sample, but recorded only for the last `recordedDays`: the budget before that becomes
    /// Claude Code log weights instead, so previews show the estimated part of the curve too.
    static func sampleWithLogs(for snap: UsageSnapshot, now: Date = Date(),
                               recordedDays: Double = 2.6) -> (UsageHistory, [UsageWeight]) {
        let full = sample(for: snap, now: now).points
        let cutoff = now.addingTimeInterval(-recordedDays * 86400)
        // Earlier periods stay recorded; only the current one's start becomes log weights.
        let periodStart = snap.window("extra_usage").flatMap { UsageHistory.periodStart(of: $0, back: 0) } ?? .distantPast
        func early(_ p: HistoryPoint) -> Bool { p.key == "extra_usage" && p.t < cutoff && p.t.isAtOrAfter(periodStart) }
        var weights: [UsageWeight] = [], last: Int64 = 0
        for p in full where early(p) {
            if let u = p.usedMinor { if u > last { weights.append(UsageWeight(t: p.t, weight: Double(u - last))) }; last = u }
        }
        return (UsageHistory(points: full.filter { !early($0) }), weights)
    }
}

/// Whether a fetch is running, apart from the model: only the popup's refresh button shows it (`RefreshButton`).
@MainActor
final class FetchActivity: ObservableObject {
    @Published fileprivate(set) var isLoading = false
}

/// Polls usage every 5 minutes (and on wake / when the panel opens).
/// Keeps the last good snapshot when a fetch fails, so the bar never goes blank.
@MainActor
final class UsageModel: ObservableObject {
    /// The last good numbers as fetched or saved. Everything shown uses `reading` (or `snapshot`).
    @Published private var numbers: UsageSnapshot? { didSet { derived = nil } }
    /// The signed-in account's numbers, ready to show.
    var snapshot: UsageSnapshot? { reading.snapshot }
    /// Why the OAuth source didn't work (set when we fell back to the status-line file or failed).
    @Published private(set) var oauthProblem: String?
    /// The numbers on show weren't fetched by the last attempt: saved from an earlier run
    /// (`LastUsage`) or kept after a failed fetch. The popup says so.
    @Published private(set) var showingSaved = false
    /// Set when no source produced data on the last attempt.
    @Published private(set) var error: String?
    /// A fetch is running. Not `@Published` here: every view of the model would be drawn again, chart included.
    private(set) var isLoading: Bool {
        get { activity.isLoading }
        set { activity.isLoading = newValue }
    }
    let activity = FetchActivity()
    @Published private(set) var lastAttempt: Date?
    /// Claude Code's login can't come back without signing in again (see `LoginNudge.signInNeeded`):
    /// the popup offers Sign in… and the menu bar item fades. Cleared by the next successful fetch.
    @Published private(set) var signedOut = false
    static let signedOutMessage = "Signed out of Claude Code"

    /// The numbers on show are old: signed out of Claude Code, or more than `staleAfter` old and the
    /// latest fetch since then failed (offline, rate-limited, …). Right after waking from sleep the
    /// numbers are old too, but no fetch has failed yet: the wake fetch replaces them first.
    func isStale(now: Date = Date()) -> Bool {
        if signedOut { return true }
        guard let s = snapshot, now.timeIntervalSince(s.capturedAt) > Self.staleAfter else { return false }
        return !isLoading && (lastAttempt.map { s.capturedAt < $0.addingTimeInterval(-60) } ?? false)
    }
    /// Three missed 5-minute fetches.
    static let staleAfter: TimeInterval = 15 * 60
    /// After Sign in…: waiting for the new login, or Terminal couldn't be opened.
    enum SignInProgress: Equatable { case waiting, couldNotOpen }
    @Published private(set) var signInProgress: SignInProgress?
    private var signInPoll: Timer?
    /// Usage over time, recorded from each fetch (the endpoint has no history of its own).
    @Published private var history = UsageHistory() { didSet { derived = nil } }
    private var persistsHistory = false
    /// Which account was signed in when (from `~/.claude.json`), so each account's history stays its own.
    @Published private(set) var accountLog = AccountLog() { didSet { derived = nil } }
    /// The signed-in account's numbers and its own part of the history: what the popup, the menu bar,
    /// the estimates and the main charts use.
    var reading: AccountReading { accountViews.reading }
    /// The other accounts with history of their own, newest first, as they were when last seen.
    var otherAccounts: [OtherAccount] { accountViews.others }

    struct OtherAccount: Identifiable {
        let id: String
        let name: String?
        let kind: PlanKind?
        let lastSeen: Date
        let history: UsageHistory
        let snapshot: UsageSnapshot
        /// When the weekly limit held this account back (`Marks`).
        let heldBack: [HeldBack]
    }

    /// Marks for holding back before the weekly limit, set by hand (every account's).
    @Published private(set) var marks = Marks() { didSet { derived = nil } }
    /// Why the marks couldn't be read or saved, for the popover.
    @Published private(set) var marksProblem: String?
    /// marks.json is there but can't be read: nothing may change it.
    @Published private(set) var marksUnreadable = false
    /// The signed-in account's stretches of holding back.
    var heldBack: [HeldBack] { accountViews.heldBack }

    /// Claude Code activity while the signed-in account was signed in (the logs don't say whose it was).
    var accountLogWeights: [UsageWeight] {
        guard let me = accountLog.current.map({ accountLog.owner($0.account) }) else { return logWeights }
        return logWeights.filter { accountLog.owner(at: $0.t) == me }
    }

    /// The signed-in account's name, when there's more than one account to tell apart.
    var accountName: String? { accountLog.current.flatMap { $0.name } }

    /// The account the switch note asks about, when it has history to carry over.
    var accountNote: (account: String, name: String?, until: Date)? {
        guard let a = accountLog.noteAbout, let other = otherAccounts.first(where: { $0.id == accountLog.owner(a) }) else { return nil }
        return (other.id, other.name, other.lastSeen)
    }

    /// Whether `account`'s history can join the signed-in one's: only with the same kind of limit
    /// (both a $ budget, or both session and weekly limits). Otherwise its history would be there
    /// but not drawn: the signed-in account's charts only show the limits it has.
    func canCarryOver(_ account: String) -> Bool {
        guard let s = snapshot, let other = otherAccounts.first(where: { $0.id == account })?.snapshot else { return false }
        func limits(_ x: UsageSnapshot) -> Bool { x.window("five_hour") != nil || x.window("seven_day") != nil }
        return (s.hasOwnBudget && other.hasOwnBudget) || (!s.hasOwnBudget && !other.hasOwnBudget && limits(s) && limits(other))
    }

    func carryOverAccount(_ account: String) {
        guard canCarryOver(account), let me = accountLog.current?.account else { return }
        accountLog.carryOver(account, into: me)
        accountsChanged()
    }

    /// Accounts carried over to another one, with both names, for undoing it.
    var carriedAccounts: [(account: String, name: String, into: String)] {
        accountLog.carriedOver.keys.sorted().map { a in
            let name = accountLog.periods.last { $0.account == a }?.name
                ?? (a == AccountLog.earlier ? "Earlier account" : "Another account")
            let owner = accountLog.owner(a)
            let into = accountLog.periods.last { $0.account == owner }?.name ?? "this account"
            return (a, name, into)
        }
    }

    /// Undoes a carry-over: the account's history is its own again.
    func separateAccount(_ account: String) {
        accountLog.separate(account)
        accountsChanged()
    }

    func keepAccountSeparate() {
        accountLog.dismissNote()
        accountsChanged()
    }

    private func accountsChanged() {
        guard persistsHistory else { return }
        let copy = accountLog
        Self.saveQueue.async {
            do { try copy.save() } catch { NSLog("UsageMeter: account log save failed: \(error.localizedDescription)") }
        }
    }

    /// The history split by account and the numbers made ready, kept until one of the things they come
    /// from changes (each clears `derived`), so they never lag behind and a fetch works them out once.
    private var derived: (reading: AccountReading, others: [OtherAccount], heldBack: [HeldBack])?
    private var accountViews: (reading: AccountReading, others: [OtherAccount], heldBack: [HeldBack]) {
        if let derived { return derived }
        let reading = AccountReading(numbers, history: history, log: accountLog, seenReset: seenReset)
        var others: [OtherAccount] = []
        if let me = accountLog.current.map({ accountLog.owner($0.account) }) {
            let currency = numbers?.window("extra_usage")?.spend?.limit.currency ?? "USD"
            others = accountLog.accounts.filter { $0.account != me }.compactMap { a in
                let h = history.history(for: a.account, in: accountLog)
                guard let snap = accountLog.snapshot(for: a.account, history: h, currency: currency) else { return nil }
                return OtherAccount(id: a.account, name: a.name, kind: a.kind, lastSeen: snap.capturedAt, history: h, snapshot: snap,
                                    heldBack: h.heldBack(marks.marks(for: a.account, in: accountLog)))
            }
        }
        let me = accountLog.current.map { accountLog.owner($0.account) }
        let views = (reading: reading, others: others, heldBack: reading.history.heldBack(marks.marks(for: me, in: accountLog)))
        derived = views
        return views
    }
    /// Claude Code activity on this Mac, for estimating stretches of the budget with no recorded history.
    @Published private(set) var logWeights: [UsageWeight] = []
    private var logsCovered: [ClosedRange<Date>] = []
    private var readingLogs = false
    /// The last month start at which the app saw the budget reset (kept apart from the history).
    private var seenReset: Date? { didSet { derived = nil } }
    private static let seenResetKey = "budgetResetSeen"

    static let interval: TimeInterval = 5 * 60
    private let reader = UsageReader()
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private let pathMonitor = NWPathMonitor()
    private var networkWasDown = false

    init(preview: UsageSnapshot? = nil, problem: String? = nil, saved: Bool = false, signedOut previewSignedOut: Bool = false,
         history previewHistory: UsageHistory? = nil, logWeights previewLogs: [UsageWeight]? = nil,
         accounts previewAccounts: AccountLog? = nil, seenReset previewSeenReset: Date? = nil,
         marks previewMarks: Marks = Marks()) {
        if let preview {
            marks = previewMarks
            numbers = preview; seenReset = previewSeenReset; oauthProblem = problem; showingSaved = saved; signedOut = previewSignedOut
            if let previewHistory {
                history = previewHistory; logWeights = previewLogs ?? []
            } else if preview.isBudgetOnly {
                (history, logWeights) = UsageHistory.sampleWithLogs(for: preview)
            } else {
                history = UsageHistory.sample(for: preview)   // Pro/Max: no log estimates (see HistoryChart)
            }
            if let previewAccounts { accountLog = previewAccounts }
            return
        }
        history = UsageHistory.load()
        accountLog = AccountLog.load() ?? AccountLog()
        persistsHistory = true
        reloadMarks()
        SignInNotifier.shared.start(model: self)
        seenReset = UserDefaults.standard.object(forKey: Self.seenResetKey) as? Date
        // The last good numbers, until the first fetch succeeds; the footer says how old they are.
        if let saved = LastUsage.load() {
            numbers = saved
            showingSaved = true
        }
        refresh()
        // Fetch as soon as the network returns (a fetch right after wake often finds none yet).
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(up: up) }
        }
        pathMonitor.start(queue: .global(qos: .utility))
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func networkChanged(up: Bool) {
        if up && networkWasDown { refresh() }
        networkWasDown = !up
    }

    func refreshIfStale(olderThan age: TimeInterval = 60) {
        if let last = lastAttempt, Date().timeIntervalSince(last) < age { return }
        refresh()
    }

    static let sessionDollarsLoggedKey = "loggedSessionDollarFields"

    func refresh() {
        // Sample numbers (previews, `--sample`) never fetch: that would replace them with the real
        // ones and overwrite the saved numbers. `persistsHistory` is only set for the real model.
        guard persistsHistory, !isLoading else { return }
        isLoading = true
        let reader = self.reader
        let mayNudge = persistsHistory && lastNudge.map { Date().timeIntervalSince($0) > Self.nudgeSpacing } ?? true
        Task {
            // Keychain access can block on a permission prompt, so keep it off the main actor.
            let (snap, oauthWhy, nudged, needsSignIn) = await Task.detached { () -> (UsageSnapshot?, String?, Bool, Bool) in
                do {
                    return (try await reader.fetchOAuth(saveResponseTo: LastUsage.defaultURL), nil, false, false)
                } catch {
                    var nudge: LoginNudge.Outcome?, renewed = false, last: Error = error
                    if mayNudge && LoginNudge.isExpiredLogin(error) {
                        let r = await Self.nudgeAndRetry(reader)
                        if let s = r.snapshot { return (s, nil, true, false) }
                        (nudge, renewed, last) = (r.outcome, r.renewed, r.retryError ?? error)
                    }
                    let signIn = LoginNudge.signInNeeded(after: last, nudge: nudge, renewed: renewed,
                                                         hasCLI: LoginNudge.claudePath() != nil)
                    let why = UsageError.shortMessage(for: error)
                    return ((try? reader.readSnapshot(maxAge: reader.maxSnapshotAge)), why, nudge != nil, signIn)
                }
            }.value

            if nudged { lastNudge = Date() }
            lastAttempt = Date()
            // Signed out stays until the login works again: between nudges a fetch can't tell.
            if oauthWhy == nil { signedOut = false; endSignIn(); signInProgress = nil } else if needsSignIn { signedOut = true }
            oauthProblem = oauthWhy.map { signedOut ? Self.signedOutMessage : $0 }
            if let snap {
                // The session's $ fields have come as null so far: note their format once they don't.
                if let f = snap.sessionDollarFields, !UserDefaults.standard.bool(forKey: Self.sessionDollarsLoggedKey) {
                    AppLog.write("five_hour $ fields now sent: \(f)")
                    UserDefaults.standard.set(true, forKey: Self.sessionDollarsLoggedKey)
                }
                numbers = snap
                recordHistory(snap)
                updateSeenReset()
                showingSaved = false
                error = nil
            } else {
                showingSaved = numbers != nil
                error = oauthProblem ?? "No usage data"
            }
            SignInNotifier.shared.update(signedOut: signedOut, savedAt: snapshot?.capturedAt)
            isLoading = false
        }
    }

    /// Sign in…: opens Claude Code's own sign-in (`claude auth login`) in Terminal, then watches the
    /// Keychain item's expiry and fetches as soon as there's a new login. The app starts the sign-in
    /// and nothing more: it never sees the command's input or output, and logs only times and outcomes.
    func startSignIn() {
        guard persistsHistory else { return }   // previews never start anything
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UsageMeter")
        let url = dir.appendingPathComponent("sign-in.command")
        // A file the app writes itself isn't quarantined, so it opens without a Gatekeeper prompt;
        // `open` needs no Automation permission (Terminal's `do script` would).
        guard let path = LoginNudge.claudePath(),
              (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              (try? Data(LoginNudge.signInScript(claudePath: path).utf8).write(to: url, options: .atomic)) != nil,
              (try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)) != nil,
              NSWorkspace.shared.open(url)
        else {
            AppLog.write("sign-in: couldn't open Terminal")
            signInProgress = .couldNotOpen
            return
        }
        AppLog.write("sign-in: opened claude auth login in Terminal")
        signInProgress = .waiting
        let deadline = Date().addingTimeInterval(Self.signInWait)
        signInPoll?.invalidate()
        signInPoll = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkSignIn(deadline: deadline) }
        }
    }

    /// How long Sign in… keeps watching for the new login.
    static let signInWait: TimeInterval = 10 * 60
    private var checkingSignIn = false

    /// One look at the Keychain item's expiry (the same `security` read as a fetch; the token stays in memory).
    private func checkSignIn(deadline: Date) {
        guard !checkingSignIn else { return }
        checkingSignIn = true
        let reader = self.reader
        Task {
            let validUntil = await Task.detached { () -> Date?? in
                guard let c = try? reader.readCredentials() else { return nil }
                return .some(c.expiresAt)
            }.value
            checkingSignIn = false
            guard signInProgress == .waiting else { return }
            // A login with no expiry counts as valid; the fetch will tell.
            if let validUntil, validUntil.map({ $0 > Date() }) ?? true {
                let f = ISO8601DateFormatter(); f.timeZone = .current
                AppLog.write("sign-in: login valid until \(validUntil.map { f.string(from: $0) } ?? "unknown")")
                endSignIn()
                refresh()
            } else if Date() > deadline {
                AppLog.write("sign-in: no new login after \(Int(Self.signInWait / 60)) min")
                endSignIn()
            }
        }
    }

    private func endSignIn() {
        signInPoll?.invalidate(); signInPoll = nil
        if signInProgress == .waiting { signInProgress = nil }
    }

    /// When the app last asked Claude Code to check its expired login, and how often it may.
    private var lastNudge: Date?
    static let nudgeSpacing: TimeInterval = 30 * 60

    /// What a nudge did: the numbers if it worked; otherwise what the Sign in… check needs.
    struct NudgeResult {
        var snapshot: UsageSnapshot?
        var outcome: LoginNudge.Outcome
        var renewed: Bool
        /// The fetch after a renewal failed (a 401 there means the login was revoked).
        var retryError: Error?
    }

    /// Claude Code's login has expired: runs `claude mcp list` (see LoginNudge.swift) and, if that
    /// renewed the login, fetches again. Logs what happened to ~/Library/Logs/UsageMeter.log
    /// (times only, no account data).
    nonisolated static func nudgeAndRetry(_ reader: UsageReader) async -> NudgeResult {
        let before = (try? reader.readCredentials())?.expiresAt
        let started = Date()
        let outcome = LoginNudge.run()
        let after = (try? reader.readCredentials())?.expiresAt
        let renewed = after.map { $0 > Date() && $0 != before } ?? false
        let f = ISO8601DateFormatter(); f.timeZone = .current
        let line = String(format: "login expired (valid until %@); %@ after %.1f s; login renewed: %@",
                          before.map { f.string(from: $0) } ?? "unknown", outcome.description,
                          Date().timeIntervalSince(started),
                          renewed ? "yes, now valid until \(f.string(from: after!))" : "no")
        AppLog.write(line)
        NSLog("UsageMeter: %@", line)
        guard renewed else { return NudgeResult(outcome: outcome, renewed: false) }
        do {
            return NudgeResult(snapshot: try await reader.fetchOAuth(saveResponseTo: LastUsage.defaultURL), outcome: outcome, renewed: true)
        } catch {
            return NudgeResult(outcome: outcome, renewed: true, retryError: error)
        }
    }

    private func recordHistory(_ snap: UsageSnapshot) {
        noteAccount(snap)
        let before = history.points.count
        history.record(snap)
        readLogsForGaps(snap)
        guard persistsHistory, history.points.count != before || before == 0 else { return }
        let copy = history
        // One serial queue, so saves land in order and a newer history is never overwritten by an older one.
        Self.saveQueue.async {
            do { try copy.save() } catch { NSLog("UsageMeter: history save failed: \(error.localizedDescription)") }
        }
    }

    /// Notes which account the fetch was for. The first time, it works out whose the history so far is.
    private func noteAccount(_ snap: UsageSnapshot) {
        guard persistsHistory, let me = AccountIdentity.current() else { return }
        let before = accountLog
        if accountLog.periods.isEmpty {
            accountLog = .starting(history: history, account: me, kind: snap.planKind, now: snap.capturedAt)
        } else if let previous = accountLog.observe(me, kind: snap.planKind, at: snap.capturedAt) {
            AppLog.write("account: signed in to another account (was \(previous.account == AccountLog.earlier ? "earlier history" : "another"))")
        }
        accountLog.remember(snap, for: me.id)
        guard accountLog != before else { return }
        accountsChanged()
    }

    /// Remembers a reset seen at 00:00 UTC on the 1st; forgets it when one is seen at another time.
    private func updateSeenReset() {
        guard persistsHistory else { return }
        switch reading.history.seenBudgetReset() {
        case .monthStart(let t) where seenReset.map({ t > $0 }) ?? true:
            seenReset = t
            UserDefaults.standard.set(t, forKey: Self.seenResetKey)
        case .elsewhere(let t) where seenReset.map({ t > $0 }) ?? false:
            seenReset = nil
            UserDefaults.standard.removeObject(forKey: Self.seenResetKey)
        default: break
        }
    }

    /// Reads the marks again (at launch and when their popover opens).
    func reloadMarks() {
        guard persistsHistory else { return }
        do {
            let read = try Marks.load()
            if read != marks { marks = read }
            (marksUnreadable, marksProblem) = (false, nil)
        } catch { noteUnreadableMarks(error) }
    }

    /// Changes the marks in their file, and shows them once saved. Samples only change them in memory.
    private func changeMarks(_ body: (inout Marks) -> Void) -> Bool {
        guard persistsHistory else { body(&marks); return true }
        do {
            marks = try Marks.change(body)
            (marksUnreadable, marksProblem) = (false, nil)
            return true
        } catch is DecodingError {
            reloadMarks()
        } catch {
            NSLog("UsageMeter: marks save failed: \(error.localizedDescription)")
            marksProblem = "Couldn't save the mark: \(error.localizedDescription)"
        }
        return false
    }

    private func noteUnreadableMarks(_ error: Error) {
        NSLog("UsageMeter: marks can't be read: \(error.localizedDescription)")
        marksUnreadable = true
        marksProblem = "marks.json (in Application Support/UsageMeter) can't be read, so marks can't be changed. "
            + "Repair it or move it away, then open this again."
    }

    private static let saveQueue = DispatchQueue(label: "UsageMeter.history", qos: .utility)

    /// The budget period a snapshot's $ window covers, if it has one.
    static func budgetPeriod(_ snap: UsageSnapshot) -> (key: String, start: Date)? {
        guard snap.isBudgetOnly, let w = snap.window("extra_usage"), w.spend != nil,
              let reset = w.resetsAt, let d = w.duration else { return nil }
        return (w.key, reset.addingTimeInterval(-d))
    }

    /// Reads Claude Code's logs for stretches of the budget period the app didn't record
    /// (before it first ran, while the Mac was off). Each stretch is read once, off the main actor.
    private func readLogsForGaps(_ snap: UsageSnapshot) {
        guard persistsHistory, !readingLogs, let period = Self.budgetPeriod(snap) else { return }
        let pts = reading.history.budgetSeries(period.key, periodStart: period.start)
        let missing = UsageHistory.gaps(in: pts, periodStart: period.start).filter { g in
            !logsCovered.contains { $0.contains(g.start) && $0.contains(g.end) }
        }
        guard let from = missing.map(\.start).min(), let to = missing.map(\.end).max() else { return }
        readingLogs = true
        Task {
            let found = await Task.detached(priority: .utility) { ClaudeCodeLogs.weights(from: from, to: to) }.value
            let covered = logsCovered
            let new = found.filter { w in !covered.contains { $0.contains(w.t) } }
            logWeights = (logWeights + new).filter { $0.t.isAtOrAfter(period.start) }.sorted { $0.t < $1.t }
            logsCovered.append(from...to)
            readingLogs = false
        }
    }

    // MARK: Derived

    /// Windows in display order: session, week, then model-specific weeks (Opus, Sonnet, Fable, …),
    /// then extra usage.
    var orderedWindows: [UsageWindow] {
        guard let s = snapshot else { return [] }
        func rank(_ key: String) -> Int {
            switch key {
            case "five_hour": return 0
            case "seven_day": return 1
            case "extra_usage": return s.hasOwnBudget ? -1 : 3   // a seat's own budget comes first
            default: return key.hasPrefix("seven_day_") ? 2 : 4
            }
        }
        return s.windows.sorted { (rank($0.key), $0.key) < (rank($1.key), $1.key) }
    }

    /// The rows shown in the menu bar item, with their colours.
    func menuBarRows(now: Date = Date()) -> [MenuBarImage.Row] {
        guard let s = snapshot else { return [] }
        if s.isBudgetOnly, let w = s.window("extra_usage") {
            return [MenuBarImage.Row(w, label: "$", now: now, asOf: savedAt)]
        }
        return [("five_hour", "5h"), ("seven_day", "7d")].compactMap { key, label in
            s.window(key).map { MenuBarImage.Row($0, label: label, now: now, asOf: savedAt) }
        }
    }
}

extension UsageModel {
    /// When the numbers shown were fetched, while they're saved ones (rate-limited, offline):
    /// projections run from then, as in the popup.
    var savedAt: Date? { showingSaved ? snapshot?.capturedAt : nil }

    /// The menu bar's extra-usage item on a Pro/Max account, when it has extra usage turned on.
    /// `also`: the extra item's Also show (`ExtraLook.also`); "other" puts the other count (what's
    /// left, or with `left` what's used) where the projection would go: "$12 · $38 left".
    func extraRow(now: Date = Date(), left: Bool = false, also: String = "off", projectionOn: Bool = false) -> MenuBarImage.Row? {
        guard let s = snapshot, let w = s.extraUsage else { return nil }
        var row = MenuBarImage.Row(w, label: "$", now: now, asOf: savedAt, left: left)
        // A pair or a fraction keeps the projection for beside it (`trailing…`).
        if projectionOn, ["other", "limit"].contains(MenuBarImage.ExtraLook.also(saved: also)) {
            row.trailingAmount = row.projectedAmount; row.trailingPercent = row.projectedPercent
        }
        // Limit: the amount over its limit, a real fraction ("$12" over "$50"); in % the share alone.
        if MenuBarImage.ExtraLook.also(saved: also) == "limit", let spend = w.spend {
            // With Labels on: "$12 used" over "$50 limit"; Labels off drops the words (`MenuBarImage.marked`).
            row.projectedAmount = MenuBarImage.overLine + spend.limit.wholeUnits + " limit"
            row.projectedPercent = nil
            row.usedWord = true
        }
        if MenuBarImage.ExtraLook.also(saved: also) == "other", let spend = w.spend {
            row.usedWord = !left
            row.pairWords = true
            row.projectedAmount = left ? spend.used.wholeUnits + " used" : spend.remaining.wholeUnits + " left"
            row.projectedPercent = left ? String(format: "%.0f%% used", w.percent) : String(format: "%.0f%% left", max(100 - w.percent, 0))
        }
        return row
    }

    /// The Compact style's rings, outer first: the budget alone on an Enterprise/Team seat;
    /// otherwise the week, then the 5 h session. The week is the weekly limit (all models, Opus,
    /// Sonnet, …) with the most urgent colour (then furthest ahead of pace), so a model-specific week that's about to run out isn't
    /// hidden behind a quiet all-models week.
    func compactRings(now: Date = Date()) -> [MenuBarImage.Row] {
        guard let s = snapshot else { return [] }
        if s.isBudgetOnly { return menuBarRows(now: now) }
        let session = menuBarRows(now: now).filter { $0.label == "5h" }
        return (worstWeek(s, now: now).map { [$0] } ?? []) + session
    }

    private func worstWeek(_ s: UsageSnapshot, now: Date) -> MenuBarImage.Row? {
        let weeks = s.windows.filter { $0.key.hasPrefix("seven_day") && $0.resetsAt != nil }.map { w in
            MenuBarImage.Row(w, label: "7d", now: now, asOf: savedAt)
        }
        func gap(_ r: MenuBarImage.Row) -> Double { r.expected.map { r.percent - $0 } ?? 0 }
        let worst = weeks.max { a, b in
            let (sa, sb) = (a.colour, b.colour)
            return sa != sb ? sa < sb : gap(a) < gap(b)
        }
        return worst
    }
}

// MARK: Marks for holding back

extension UsageModel {
    /// The mark running now, for the signed-in account.
    func runningMark(now: Date = Date()) -> Mark? {
        heldBack.last.flatMap { $0.isRunning(at: now) ? $0.parts.last?.mark : nil }
    }

    /// For the list: the week's % at a mark, whether a Back to normal has nothing to end, and the account it
    /// belongs to when that isn't the signed-in one.
    func markInfo(_ m: Mark) -> (percent: Double?, endsNothing: Bool, account: String?) {
        let owner = accountLog.owner(at: m.at)
        let other = otherAccounts.first { $0.id == owner }
        let held = other?.heldBack ?? heldBack
        return ((other?.history ?? reading.history).weekPercent(at: m.at),
                m.kind == .backToNormal && !held.contains { $0.end == m.at }, other.map(HistoryChart.name))
    }

    /// The marks and the resets that ended their weeks, newest first.
    func markRows() -> [MarkRow] {
        let me = accountLog.current.map { accountLog.owner($0.account) }
        var rows = marks.all.map(MarkRow.mark)
        rows += reading.history.markResets(marks.marks(for: me, in: accountLog)).map { .reset($0, account: nil) }
        for other in otherAccounts {
            rows += other.history.markResets(marks.marks(for: other.id, in: accountLog)).map { .reset($0, account: HistoryChart.name(other)) }
        }
        // At the same time the mark is the newer one: it belongs to the new week.
        return rows.sorted { $0.at == $1.at ? $0.isMark && !$1.isMark : $0.at > $1.at }
    }

    @discardableResult func markNow(_ kind: HoldKind) -> Bool { putMark(Mark(kind: kind, at: Date())) }

    /// Adds or replaces a mark, never in the future. False when it couldn't be saved.
    func putMark(_ mark: Mark) -> Bool {
        var m = mark
        m.at = min(m.at, Date())
        return changeMarks { $0.put(m) }
    }

    func removeMark(_ id: UUID) -> Bool { changeMarks { $0.remove(id) } }
}

extension UsageWindow: Identifiable {
    public var id: String { key }

    /// `budgetOnly`: the account's only limit is the $ budget (Enterprise/Team seat).
    func title(budgetOnly: Bool) -> String {
        if key == "extra_usage" {
            let (adj, unit) = switch spend?.period {
                case "daily": ("Daily", "day")
                case "weekly": ("Weekly", "week")
                default: ("Monthly", "month")
            }
            return budgetOnly ? "\(adj) budget" : "Extra usage · \(unit)"
        }
        return title
    }

    var title: String {
        switch key {
        case "five_hour":        return "Session · 5 h"
        case "seven_day":        return "Week · all models"
        default:
            // A model's own weekly limit: "seven_day_opus" → "Week · Opus", "seven_day_fable" → "Week · Fable".
            if key.hasPrefix("seven_day_") {
                return "Week · " + key.dropFirst("seven_day_".count).replacingOccurrences(of: "_", with: " ").capitalized
            }
            return key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
