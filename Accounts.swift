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
    /// A $ budget and a 5-hour session, no weekly limit (some Enterprise seats).
    case budgetSession
    /// Session and weekly limits (Pro/Max), with or without extra usage.
    case limits

    /// From the windows present at one moment.
    static func of(keys: Set<String>, hasSpend: Bool) -> PlanKind? {
        if keys.contains(where: { $0.hasPrefix("seven_day") }) { return .limits }
        // A session without a budget or a week can't be told apart: Pro/Max always has a week,
        // and a budget account's spend may have been missed (as before the app read `spend` alone).
        if keys.contains("five_hour") { return hasSpend ? .budgetSession : nil }
        return hasSpend ? .budget : nil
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

    public init(periods: [AccountPeriod] = [], carriedOver: [String: String] = [:]) {
        self.periods = periods.sorted { $0.since < $1.since }; self.carriedOver = carriedOver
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
                                    mine(change.at)])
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
        guard account != into, owner(into) != account else { return }
        carriedOver[account] = into
    }

    /// Undoes a carry-over: the account's history is its own again.
    public mutating func separate(_ account: String) { carriedOver[account] = nil }

    /// The account (after carry-overs) signed in at `t`; points before the first period count as
    /// the first period's.
    public func owner(at t: Date) -> String? {
        guard let p = periods.last(where: { $0.since.isAtOrBefore(t) }) ?? periods.first else { return nil }
        return owner(p.account)
    }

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
