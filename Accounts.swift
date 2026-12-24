import CryptoKit
import Foundation

// MARK: Which account is signed in

/// The Claude account Claude Code is signed in to, from `~/.claude.json` (`oauthAccount`). The usage
/// data has no account in it, so this is how the app tells accounts apart. Only the organisation and
/// account IDs (kept as a hash) and the organisation's name are read; nothing else from the file.
public struct AccountIdentity: Codable, Equatable, Sendable {
    /// The first 16 hex digits of SHA-256 over "organization|account".
    public let id: String
    /// The organisation's name, for labels ("Example Org").
    public let name: String?

    public init(id: String, name: String?) { self.id = id; self.name = name }

    public static var claudeJSON: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    /// nil when Claude Code isn't signed in with a Claude account (or the file can't be read).
    public static func current(from url: URL = claudeJSON) -> AccountIdentity? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return parse(data)
    }

    static func parse(_ data: Data) -> AccountIdentity? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let acc = root["oauthAccount"] as? [String: Any] else { return nil }
        let org = acc["organizationUuid"] as? String ?? ""
        let user = acc["accountUuid"] as? String ?? ""
        guard !org.isEmpty || !user.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data("\(org)|\(user)".utf8))
        let id = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        let name = (acc["organizationName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return AccountIdentity(id: id, name: name)
    }
}

// MARK: Kind of plan

/// What kind of limits an account has, which decides how its history is drawn and which accounts
/// can share a chart.
public enum PlanKind: String, Codable, Sendable {
    /// A $ budget only (Enterprise/Team seats billed by usage).
    case budget
    /// A session (and usually weekly) limit: Pro/Max, or an Enterprise seat with them, with or
    /// without extra usage (money spent only once a limit runs out, never a budget).
    case limits

    /// From the windows present at one moment: any session or week is a limits plan, whatever $
    /// comes with it.
    static func of(keys: Set<String>, hasSpend: Bool) -> PlanKind? {
        if keys.contains("five_hour") || keys.contains(where: { $0.hasPrefix("seven_day") }) { return .limits }
        return hasSpend ? .budget : nil
    }

    /// `accounts.json` written before 2026-12-02 may say "budgetSession": a session with extra usage
    /// read as a budget, which is a limits plan.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let kind = PlanKind(rawValue: raw) ?? (raw == "budgetSession" ? .limits : nil) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown plan kind \(raw)"))
        }
        self = kind
    }
}

extension UsageSnapshot {
    public var planKind: PlanKind? {
        PlanKind.of(keys: Set(windows.map(\.key)), hasSpend: windows.contains { $0.key == "extra_usage" && $0.spend != nil })
    }
}

// MARK: Who was signed in when

/// One stretch of time during which one account was signed in.
public struct AccountPeriod: Codable, Equatable, Sendable {
    /// `AccountIdentity.id`, or `AccountLog.earlier` for history from before the app tracked accounts.
    public let account: String
    public var name: String?
    public let since: Date
    public var kind: PlanKind?

    public init(account: String, name: String?, since: Date, kind: PlanKind?) {
        self.account = account; self.name = name; self.since = since; self.kind = kind
    }
}

/// Which account each part of the history belongs to, as a list of sign-in periods (oldest first);
/// a point belongs to the period it falls in. Kept in its own file next to the history, so
/// `history.json` stays as it was. Carrying an account over joins its periods to another account.
public struct AccountLog: Codable, Equatable, Sendable {
    /// The account of history recorded before the app tracked accounts, when it was clearly another
    /// account's (the kind of plan changed).
    public static let earlier = "earlier"

    public private(set) var periods: [AccountPeriod] = []
    /// account → the account it was carried over to (its history shows as that account's).
    public private(set) var carriedOver: [String: String] = [:]
    /// Each account's limits as last fetched (no usage numbers), to draw it while it isn't signed in.
    public private(set) var limits: [String: [SavedLimit]] = [:]
    /// The account signed in before the last switch, until the note about it is answered
    /// (carried over or kept separate).
    public private(set) var noteAbout: String?

    public init(periods: [AccountPeriod] = [], carriedOver: [String: String] = [:],
                limits: [String: [SavedLimit]] = [:], noteAbout: String? = nil) {
        self.periods = periods.sorted { $0.since < $1.since }; self.carriedOver = carriedOver
        self.limits = limits; self.noteAbout = noteAbout
    }

    private enum CodingKeys: String, CodingKey { case periods, carriedOver, limits, noteAbout }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(periods: try c.decodeIfPresent([AccountPeriod].self, forKey: .periods) ?? [],
                  carriedOver: try c.decodeIfPresent([String: String].self, forKey: .carriedOver) ?? [:],
                  limits: try c.decodeIfPresent([String: [SavedLimit]].self, forKey: .limits) ?? [:],
                  noteAbout: try c.decodeIfPresent(String.self, forKey: .noteAbout))
    }

    /// The account signed in most recently.
    public var current: AccountPeriod? { periods.last }

    /// The first log, for a history recorded before accounts were tracked. If the kind of plan changed
    /// in it (for example a budget-only account, then one with a 5-hour session), it was another
    /// account until the last change, and the current account's from then on. If it never changed,
    /// it's taken as the current account's: a switch between accounts of one kind can't be seen.
    public static func starting(history: UsageHistory, account: AccountIdentity, kind: PlanKind?, now: Date) -> AccountLog {
        let mine = { (since: Date) in AccountPeriod(account: account.id, name: account.name, since: since, kind: kind) }
        guard let first = history.points.first else { return AccountLog(periods: [mine(now)]) }
        guard let change = history.lastKindChange(current: kind, now: now) else { return AccountLog(periods: [mine(first.t)]) }
        return AccountLog(periods: [AccountPeriod(account: earlier, name: nil, since: first.t, kind: change.before),
                                    mine(change.at)], noteAbout: earlier)
    }

    /// Notes the account signed in at `t`. Returns the account signed in before, when it changed.
    @discardableResult
    public mutating func observe(_ account: AccountIdentity, kind: PlanKind?, at t: Date) -> AccountPeriod? {
        guard let last = periods.last else {
            periods = [AccountPeriod(account: account.id, name: account.name, since: t, kind: kind)]
            return nil
        }
        if last.account == account.id {
            // Keep the name and kind up to date (an organisation renamed, a plan changed).
            if last.name != account.name || (kind != nil && last.kind != kind) {
                periods[periods.count - 1].name = account.name
                if let kind { periods[periods.count - 1].kind = kind }
            }
            return nil
        }
        guard t > last.since else { return nil }   // a stale reading
        periods.append(AccountPeriod(account: account.id, name: account.name, since: t, kind: kind))
        // Ask about the account before, unless it's already part of this one.
        noteAbout = owner(last.account) == owner(account.id) ? nil : last.account
        return last
    }

    /// The account whose history `from` shows as, following carry-overs.
    public func owner(_ from: String) -> String {
        var a = from, seen: Set<String> = []
        while let next = carriedOver[a], seen.insert(a).inserted { a = next }
        return a
    }

    /// Joins `account`'s history to `into` for good (a permanent move between accounts).
    public mutating func carryOver(_ account: String, into: String) {
        if noteAbout == account { noteAbout = nil }
        guard account != into, owner(into) != account else { return }
        carriedOver[account] = into
    }

    /// The note about the last switch was answered with "keep separate".
    public mutating func dismissNote() { noteAbout = nil }

    /// Keeps `snap`'s limits (keys, resets, budget size; no usage numbers) as `account`'s latest.
    public mutating func remember(_ snap: UsageSnapshot, for account: String) {
        let saved = snap.windows.map(SavedLimit.init)
        if limits[account] != saved { limits[account] = saved }
    }

    /// Undoes a carry-over: the account's history is its own again.
    public mutating func separate(_ account: String) { carriedOver[account] = nil }

    /// The account signed in at `t`, whatever was carried over; points before the first period count
    /// as the first period's.
    func signedIn(at t: Date) -> String? {
        (periods.last { $0.since.isAtOrBefore(t) } ?? periods.first)?.account
    }

    /// The account (after carry-overs) whose history a point at `t` belongs to.
    public func owner(at t: Date) -> String? { signedIn(at: t).map(owner) }

    /// Every account with history of its own (carried-over ones are part of another), newest first:
    /// the account, its latest name and kind, and when it was last signed in (nil: it still is).
    public var accounts: [(account: String, name: String?, kind: PlanKind?, until: Date?)] {
        var out: [(account: String, name: String?, kind: PlanKind?, until: Date?)] = []
        for (i, p) in periods.enumerated().reversed() {
            let who = owner(p.account)
            guard !out.contains(where: { $0.account == who }) else { continue }
            let until = i + 1 < periods.count ? periods[i + 1].since : nil
            let latest = periods.last { $0.account == who }
            out.append((who, latest?.name ?? p.name, latest?.kind ?? p.kind, until))
        }
        return out
    }

    // MARK: Storage

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("UsageMeter/accounts.json")
    }

    private static func coder() -> (JSONEncoder, JSONDecoder) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; e.outputFormatting = [.sortedKeys]
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return (e, d)
    }

    /// nil when there's no log yet (or it can't be read): then `starting` makes the first one.
    public static func load(from url: URL = defaultURL) -> AccountLog? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? coder().1.decode(AccountLog.self, from: data)
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.coder().0.encode(self).write(to: url, options: .atomic)
    }
}

/// One limit of an account as last fetched: what it takes to draw the account's history while
/// another one is signed in. No usage numbers: those come from the history.
public struct SavedLimit: Codable, Equatable, Sendable {
    public let key: String
    public let resetsAt: Date?
    public var assumed = false
    public var limitMinor: Int64?
    public var exponent: Int?
    public var currency: String?
    public var period: String?

    init(_ w: UsageWindow) {
        key = w.key; resetsAt = w.resetsAt; assumed = w.resetIsAssumed
        limitMinor = w.spend?.limit.minor; exponent = w.spend?.limit.exponent
        currency = w.spend?.limit.currency; period = w.spend?.period
    }
    init(key: String, resetsAt: Date?) { self.key = key; self.resetsAt = resetsAt }
}

extension AccountLog {
    /// An account that isn't signed in, as it was when last seen: its limits (saved, or worked out
    /// from its history for the history from before accounts were tracked) with the last recorded
    /// numbers, captured at its last point. Resets that passed before then are moved on by whole
    /// periods, so the chart shows the period the account was last in. nil without points.
    public func snapshot(for account: String, history: UsageHistory, currency fallback: String = "USD") -> UsageSnapshot? {
        guard let asOf = history.points.last?.t else { return nil }
        let saved = limits[account] ?? Self.derivedLimits(history, currency: fallback)
        var windows: [UsageWindow] = []
        for l in saved {
            guard let last = history.points.last(where: { $0.key == l.key }) else { continue }
            var spend: Spend?
            if let minor = l.limitMinor, minor > 0, let used = last.usedMinor {
                let exp = l.exponent ?? 2, code = l.currency ?? fallback
                spend = Spend(used: Money(minor: used, exponent: exp, currency: code),
                              limit: Money(minor: minor, exponent: exp, currency: code), period: l.period)
            }
            var w = UsageWindow(key: l.key, percent: last.percent, resetsAt: nil, spend: spend)
            let reset: Date?
            if l.key == "extra_usage", spend?.periodLength == nil, l.assumed || l.resetsAt == nil {
                reset = Spend.assumedReset(after: asOf)
            } else if let r = l.resetsAt {
                w = w.withReset(r, assumed: l.assumed)
                var next = r
                if let d = w.duration, d > 0 { while next.isAtOrBefore(asOf) { next = next.addingTimeInterval(d) } }
                reset = next
            } else {
                reset = nil
            }
            windows.append(w.withReset(reset, assumed: l.assumed || (l.key == "extra_usage" && l.resetsAt == nil)))
        }
        guard !windows.isEmpty else { return nil }
        return UsageSnapshot(source: .oauth, capturedAt: asOf, windows: windows.sorted { $0.key < $1.key })
    }

    /// Limits worked out from recorded points alone: the keys seen in the last day, and a budget's
    /// size from amount ÷ share. No reset times (a budget is taken as monthly), no currency.
    static func derivedLimits(_ history: UsageHistory, currency: String) -> [SavedLimit] {
        guard let end = history.points.last?.t else { return [] }
        let recent = history.points.filter { end.timeIntervalSince($0.t) < 86400 }
        return Set(recent.map(\.key)).sorted().map { key in
            var l = SavedLimit(key: key, resetsAt: nil)
            if key == "extra_usage", let p = recent.last(where: { $0.key == key && $0.percent >= 1 && $0.usedMinor != nil }) {
                l.limitMinor = Int64((Double(p.usedMinor!) / p.percent).rounded()) * 100   // whole units
                l.exponent = 2; l.currency = currency; l.assumed = true
            }
            return l
        }
    }
}

extension UsageHistory {
    /// The points of one account (including the accounts carried over to it).
    public func history(for account: String, in log: AccountLog) -> UsageHistory {
        UsageHistory(points: points.filter { log.owner(at: $0.t) == account })
    }

    /// The last time the kind of plan changed in the recorded points, judged from the windows
    /// recorded within each 20 minutes (each window gets a point every 10 minutes), with `current`
    /// (the kind of the fetch now, not recorded yet) as the latest. Stretches whose kind can't be told
    /// count as the later kind's, so the change is where the earlier kind ended.
    func lastKindChange(current: PlanKind? = nil, now: Date = Date()) -> (before: PlanKind, at: Date)? {
        let bucket: TimeInterval = 20 * 60
        var buckets: [(t: Date, kind: PlanKind?)] = []
        var start: Date?, keys: Set<String> = [], spend = false
        func close() { if let start { buckets.append((start, PlanKind.of(keys: keys, hasSpend: spend))) } }
        for p in points {
            let hasSpend = p.key == "extra_usage" && p.usedMinor != nil
            if let s = start, p.t.timeIntervalSince(s) < bucket { keys.insert(p.key); spend = spend || hasSpend; continue }
            close()
            start = p.t; keys = [p.key]; spend = hasSpend
        }
        close()
        guard let latest = current ?? buckets.last(where: { $0.kind != nil })?.kind,
              let j = buckets.lastIndex(where: { $0.kind != nil && $0.kind != latest }) else { return nil }
        return (buckets[j].kind!, j + 1 < buckets.count ? buckets[j + 1].t : now)
    }
}

// MARK: The account reading

/// The signed-in account's latest numbers together with its own history, ready to show. The steps that
/// get them ready depend on each other's order and on the right history, so they're private here.
/// Other accounts have none: they show as when last seen, without a projection.
public struct AccountReading {
    /// The numbers: an assumed reset confirmed once seen, last period's pace, extra usage's forecast.
    public let snapshot: UsageSnapshot?
    /// The account's part of the history, with the accounts carried over to it (all of it before
    /// accounts are known).
    public let history: UsageHistory
    /// The same without the carried-over accounts: their extra usage is another counter.
    private let ownCounter: UsageHistory

    /// `numbers` as fetched or saved, `all` the whole history. `seenReset`: the last monthly budget
    /// reset the app saw happen (`UsageHistory.seenBudgetReset`).
    public init(_ numbers: UsageSnapshot?, history all: UsageHistory, log: AccountLog, seenReset: Date? = nil) {
        if let me = log.current?.account {
            history = all.history(for: log.owner(me), in: log)
            ownCounter = log.carriedOver.isEmpty ? history
                : UsageHistory(points: history.points.filter { log.signedIn(at: $0.t) == me })
        } else {
            (history, ownCounter) = (all, all)
        }
        // In this order: the forecast projects the session and the week, which needs their prior pace,
        // and a window with another reset starts without either.
        snapshot = numbers?.confirmingAssumedReset(seen: seenReset).withPriorPace(from: history)
            .withExtraForecast(from: history, log: log)
    }

    /// For a session or weekly limit at 100%: whether extra usage carries on (nil for any other
    /// window, and when the account has no extra usage and doesn't say it's off). In use once its
    /// amount rose since the limit filled: the start of the latest run of full points in the account's
    /// own history, else this fetch; compared with the last recorded amount at or before then.
    public func extraAtFull(_ w: UsageWindow) -> ExtraAtFull? {
        guard let snapshot, w.spend == nil, !(w.percent < 99.5), w.key == "five_hour" || w.key.hasPrefix("seven_day") else { return nil }
        guard let spend = snapshot.window("extra_usage")?.spend else { return snapshot.extraEnabled == false ? .off : nil }
        if snapshot.extraEnabled == false { return .off }
        if spend.limitReached || spend.remaining.minor <= 0 { return .usedUp(spend) }
        let now = snapshot.capturedAt
        var since = now
        for p in ownCounter.series(w.key, from: now.addingTimeInterval(-(w.duration ?? 7 * 86400)), to: now).reversed() {
            if p.percent < 99.5 { break }
            since = p.t
        }
        let before = ownCounter.series("extra_usage", from: since.addingTimeInterval(-86400), to: since)
            .last { $0.usedMinor != nil }?.usedMinor
        return (before.map { spend.used.minor > $0 } ?? false) ? .using(spend) : .available(spend)
    }
}

private extension UsageSnapshot {
    /// Drops "(assumed)" from the monthly budget's reset once the app has seen one happen at
    /// 00:00 UTC on the 1st (`seen`). A real reset date (status line) already isn't assumed.
    func confirmingAssumedReset(seen: Date?) -> UsageSnapshot {
        guard let seen, let i = windows.firstIndex(where: { $0.key == "extra_usage" && $0.resetIsAssumed }),
              windows[i].spend?.periodLength == nil else { return self }
        var ws = windows
        ws[i] = ws[i].withReset(ws[i].resetsAt, assumed: false)
        ws[i].resetSeen = seen
        return with(windows: ws)
    }

    /// Each window with its previous period's pace from the history, for early projections.
    func withPriorPace(from history: UsageHistory) -> UsageSnapshot {
        with(windows: windows.map { w in
            var w = w
            let prior = history.priorPeriod(for: w)
            w.priorPace = prior?.pace; w.priorPeriodsBack = prior?.back ?? 1
            return w
        })
    }

    /// How far back the rate and the share of time at 100% look.
    static let extraLookback: TimeInterval = 28 * 86400

    /// Pro/Max extra usage with its `ExtraForecast`: spent so far, plus what an hour at 100% has cost
    /// (extra usage's rises while a limit was full, over the hours at 100% since extra usage was first
    /// recorded, within four weeks) times the hours at 100% ahead: the session or the week from when
    /// it's projected to run out (or now, when full) to its reset, then, after the week's reset, the
    /// share of time a limit was at 100% over the last four weeks (irregular resets don't matter).
    /// Projected from the time of the numbers (`capturedAt`). `log`: a step in the amounts at an account
    /// switch isn't spending (a carried-over account's points are in `history` too).
    func withExtraForecast(from history: UsageHistory, log: AccountLog) -> UsageSnapshot {
        guard window("five_hour") != nil || window("seven_day") != nil,
              let i = windows.firstIndex(where: { $0.key == "extra_usage" }),
              let spend = windows[i].spend, let reset = windows[i].resetsAt, spend.limit.minor > 0 else { return self }
        let now = capturedAt
        let since = now.addingTimeInterval(-Self.extraLookback)
        // The rate: extra usage's rises at a full limit, over the hours at 100% it was recorded for.
        let extra = history.series("extra_usage", from: since, to: now).filter { $0.usedMinor != nil }
        var perHour: Double? = nil
        if let first = extra.first?.t {
            let spans = history.fullSpans(from: first, to: now)
            func full(_ t: Date) -> Bool { spans.contains { !(t < $0.0) && !($0.1 < t) } }
            var spent: Int64 = 0
            for (a, b) in zip(extra, extra.dropFirst()) where b.usedMinor! > a.usedMinor! && (full(b.t) || full(a.t))
                && log.signedIn(at: a.t) == log.signedIn(at: b.t) {
                spent += b.usedMinor! - a.usedMinor!
            }
            let hours = UsageHistory.hours(spans)
            if spent > 0, hours >= 0.5 { perHour = Double(spent) / hours }
        }
        // The share of time at 100% over the last four weeks (or what's recorded of them).
        let firstLimit = ["five_hour", "seven_day"].compactMap { history.series($0, from: since, to: now).first?.t }.min()
        let span = firstLimit.map { now.timeIntervalSince($0) / 3600 } ?? 0
        let share = span >= 24 ? min(UsageHistory.hours(history.fullSpans(from: since, to: now)) / span, 1) : 0
        // Hours at 100% ahead: now to the week's reset (or the session's, without a week), as projected.
        var ahead: [(Date, Date)] = []
        for key in ["five_hour", "seven_day"] {
            guard let w = window(key), let r = w.resetsAt, now < r else { continue }
            if let hit = w.isFull ? now : w.forecast(now: now).runsOutAt { ahead.append((max(hit, now), min(r, reset))) }
        }
        ahead = ahead.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
        var merged: [(Date, Date)] = []
        for s in ahead {
            if let last = merged.last, !(last.1 < s.0) { merged[merged.count - 1].1 = max(last.1, s.1) } else { merged.append(s) }
        }
        let later = min((window("seven_day") ?? window("five_hour"))?.resetsAt ?? now, reset)
        let laterHours = max(reset.timeIntervalSince(max(later, now)), 0) / 3600
        let hoursAhead = UsageHistory.hours(merged) + share * laterHours
        var f = ExtraForecast(endPercent: nil, runsOutAt: nil, perHour: perHour, hoursAhead: hoursAhead, fullShare: share)
        if let perHour {
            let limit = Double(spend.limit.minor), used = Double(spend.used.minor)
            f.endPercent = (used + perHour * hoursAhead) / limit * 100
            // When it runs out: through the spans ahead, then evenly at the share after the week.
            var left = limit - used
            for s in merged {
                let cost = perHour * s.1.timeIntervalSince(s.0) / 3600
                if cost >= left { f.runsOutAt = s.0.addingTimeInterval(left / perHour * 3600); break }
                left -= cost
            }
            if f.runsOutAt == nil, share > 0, laterHours > 0, perHour * share * laterHours >= left {
                f.runsOutAt = max(later, now).addingTimeInterval(left / (perHour * share) * 3600)
            }
        }
        var ws = windows
        ws[i].extraForecast = f
        return with(windows: ws)
    }
}
