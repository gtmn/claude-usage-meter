// Marks.swift
// Marks set by hand for when the weekly limit started to hold you back, and the stretches of holding back
// they make with the recorded history. They can't be recorded again, so they have a file of their own:
// ~/Library/Application Support/UsageMeter/marks.json. Shared by the menu bar app and the tests.

import Foundation

public enum HoldKind: String, Codable, Sendable, CaseIterable {
    case easingOff, onlySparingly, backToNormal

    public var name: String {
        switch self {
        case .easingOff: return "Easing off"
        case .onlySparingly: return "Only sparingly"
        case .backToNormal: return "Back to normal"
        }
    }
}

/// One mark: from `at` on, until the next mark or the weekly reset.
public struct Mark: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var kind: HoldKind
    public var at: Date
    public var note: String?

    public init(id: UUID = UUID(), kind: HoldKind, at: Date, note: String? = nil) {
        self.id = id; self.kind = kind; self.at = at; self.note = note
    }
}

public struct Marks: Equatable, Sendable {
    /// Oldest first.
    public private(set) var all: [Mark] = []

    public init(_ marks: [Mark] = []) { all = marks.sorted { $0.at < $1.at } }

    /// Adds a mark, or replaces the one with its id. A blank note is none.
    public mutating func put(_ mark: Mark) {
        var m = mark
        let note = m.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        m.note = note.isEmpty ? nil : note
        self = Marks(all.filter { $0.id != m.id } + [m])
    }

    public mutating func remove(_ id: UUID) { all.removeAll { $0.id == id } }

    /// The marks set for the time `account` was signed in, like the history's points (`AccountLog.owner(at:)`), so
    /// Carry over and Separate work for them too. nil (accounts not known yet): all of them.
    public func marks(for account: String?, in log: AccountLog) -> [Mark] {
        guard let account else { return all }
        return all.filter { log.owner(at: $0.at) == account }
    }

    // MARK: Storage

    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("UsageMeter/marks.json")
    }

    /// No file is no marks; one that can't be read throws, so it's never taken for empty and written over.
    public static func load(from url: URL = defaultURL) throws -> Marks {
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return Marks() }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return Marks(try d.decode([Mark].self, from: data))
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; e.outputFormatting = [.sortedKeys, .prettyPrinted]
        try e.encode(all).write(to: url, options: .atomic)
    }

    /// Changes the marks in the file as it is now, and returns them once saved.
    public static func change(at url: URL = defaultURL, _ body: (inout Marks) -> Void) throws -> Marks {
        var marks = try load(from: url)
        body(&marks)
        try marks.save(to: url)
        return marks
    }
}

// MARK: Stretches of holding back

/// One stretch of holding back: from its first mark to Back to normal or the weekly reset.
public struct HeldBack: Equatable, Sendable {
    /// A mark and when the next one, or the stretch's end, took over (nil: the last one of a stretch without an end).
    public struct Part: Equatable, Sendable {
        public let mark: Mark
        public let to: Date?
    }
    /// Oldest first; at least one, none of them empty.
    public let parts: [Part]
    /// Back to normal or the recorded reset; nil while neither is recorded.
    public let end: Date?

    public var start: Date { parts[0].mark.at }
    /// A week resets within 7 days. Without a recorded reset (the Mac was off, another account signed in)
    /// a stretch ends then at the latest.
    static let longest: TimeInterval = 7 * 86400

    /// Where it ended, or how far it has come by `now`.
    public func until(_ now: Date) -> Date { min(end ?? start.addingTimeInterval(Self.longest), now) }
    public func isRunning(at now: Date) -> Bool { end == nil && now < start.addingTimeInterval(Self.longest) }

    /// The part `t` falls in, as of `now`.
    public func part(at t: Date, now: Date) -> Part? {
        guard t.isAtOrBefore(until(now)) else { return nil }
        return parts.last { $0.mark.at.isAtOrBefore(t) }
    }
}

extension UsageHistory {
    /// The recorded weekly resets that ended a week with one of `marks` in it, oldest first. A mark at a reset's own
    /// time belongs to the new week.
    public func markResets(_ marks: [Mark]) -> [Date] {
        guard !marks.isEmpty else { return [] }
        var before = Date.distantPast
        return resets("seven_day").filter { r in
            defer { before = r }
            return marks.contains { $0.at.isAtOrAfter(before) && $0.at < r }
        }
    }

    /// The stretches of holding back that `marks` make, oldest first. Each mark holds until the next one; Back to
    /// normal or the next recorded weekly reset (an early one too) ends the stretch.
    public func heldBack(_ marks: [Mark]) -> [HeldBack] {
        guard !marks.isEmpty else { return [] }
        let resets = self.resets("seven_day")
        var out: [HeldBack] = [], open: [Mark] = []
        /// When the open stretch's week ended, if that was recorded, and when it's over in any case.
        func reset() -> Date? {
            resets.first { $0 > open[0].at }.flatMap { $0.timeIntervalSince(open[0].at) > HeldBack.longest ? nil : $0 }
        }
        func close(_ end: Date?) {
            guard !open.isEmpty else { return }
            out.append(HeldBack(parts: open.enumerated().map { i, m in
                HeldBack.Part(mark: m, to: i + 1 < open.count ? open[i + 1].at : end)
            }, end: end))
            open = []
        }
        for m in marks.sorted(by: { $0.at < $1.at }) {
            if !open.isEmpty {
                let r = reset()
                if (r ?? open[0].at.addingTimeInterval(HeldBack.longest)).isAtOrBefore(m.at) { close(r) }
            }
            // Two at one time: the later one counts.
            if open.last?.at == m.at { open.removeLast() }
            if m.kind == .backToNormal { close(m.at) } else { open.append(m) }
        }
        if !open.isEmpty { close(reset()) }
        return out
    }

    /// The weekly % at `t`: the last recorded point before it, at most 2 hours old (after 60 days there's one an hour).
    public func weekPercent(at t: Date) -> Double? {
        points.last { $0.key == "seven_day" && $0.estimated != true && $0.t.isAtOrBefore(t) }
            .flatMap { t.timeIntervalSince($0.t) <= 2 * 3600 ? $0.percent : nil }
    }
}

/// A stretch summed up for a week's hover: "eased off Mon at 85%, sparingly from Tue at 98%", "never hit 100% ·
/// held back for 2.8 days". `ranOut`: the week did reach 100%, which has a line of its own.
public func heldBackLines(_ held: HeldBack, in history: UsageHistory, ranOut: Bool, now: Date,
                          timeZone: TimeZone = .current) -> [String] {
    let day = DateFormatter(); day.locale = HumanTime.en; day.timeZone = timeZone; day.dateFormat = "EEE"
    var said: [String] = [], last: HoldKind?
    for m in held.parts.map(\.mark) where m.kind != last {
        let at = history.weekPercent(at: m.at).map { " at \(Int($0.rounded()))%" } ?? ""
        let what = m.kind == .easingOff ? "eased off" : last == nil ? "only sparingly from" : "sparingly from"
        said.append("\(what) \(day.string(from: m.at))\(at)")
        last = m.kind
    }
    // Two to a line: more don't fit in the popup.
    var lines = stride(from: 0, to: said.count, by: 2).map { said[$0..<min($0 + 2, said.count)].joined(separator: ", ") }
    let running = held.isRunning(at: now)
    lines.append((ranOut ? "" : running ? "not at 100% yet · " : "never hit 100% · ")
                 + "held back for \(heldText(held.until(now).timeIntervalSince(held.start)))" + (running ? " so far" : ""))
    return lines
}

/// "2.8 days", "14 hours", "under an hour".
func heldText(_ time: TimeInterval) -> String {
    let hours = Int((time / 3600).rounded())
    if hours < 1 { return "under an hour" }
    if hours < 24 { return hours == 1 ? "1 hour" : "\(hours) hours" }
    let days = (time / 86400 * 10).rounded() / 10
    return days == 1 ? "1 day" : (days == days.rounded() ? "\(Int(days))" : String(format: "%.1f", days)) + " days"
}
