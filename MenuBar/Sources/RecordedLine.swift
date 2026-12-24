import Foundation

// A recorded line, ready to draw: its points in runs, and the unrecorded stretches between them.
// Shared by the charts and the tests (no SwiftUI here).

/// A point on screen, with the index of its unbroken run (gaps over an hour start a new run,
/// so the line isn't drawn across times the Mac was asleep and nothing was recorded).
/// Where recorded and estimated parts meet, the new run repeats the last point so the line stays joined.
struct ChartPoint: Identifiable {
    let t: Date
    let value: Double
    let run: Int
    var estimated = false
    struct ID: Hashable { let run: Int, t: Date }
    var id: ID { ID(run: run, t: t) }

    static func runs(_ raw: [(Date, Double)], gap: TimeInterval = 3600) -> [ChartPoint] {
        runs(raw.map { ($0.0, $0.1, false) }, gap: gap)
    }

    static func runs(_ raw: [(Date, Double, Bool)], gap: TimeInterval = 3600) -> [ChartPoint] {
        var run = 0
        var out: [ChartPoint] = []
        for (i, p) in raw.enumerated() {
            if i > 0 {
                let prev = raw[i - 1]
                // Unrecorded, but unchanged: nothing happened in between (the amounts only rise
                // within a period), so the line carries on as recorded.
                if p.0.timeIntervalSince(prev.0) > gap && p.1 != prev.1 { run += 1 }
                else if p.2 != prev.2 { run += 1; out.append(ChartPoint(t: prev.0, value: prev.1, run: run, estimated: p.2)) }
            }
            out.append(ChartPoint(t: p.0, value: p.1, run: run, estimated: p.2))
        }
        return out
    }

    /// The points a line needs to look the same: without those in the middle of a flat stretch, which most
    /// of a recording is (nights, weekends). Every point drawn is work each time the popup opens.
    static func corners(_ line: [ChartPoint]) -> [ChartPoint] {
        line.enumerated().filter { i, p in
            guard i > 0, i < line.count - 1 else { return true }
            let a = line[i - 1], b = line[i + 1]
            return a.run != p.run || b.run != p.run || a.value != p.value || b.value != p.value
        }.map(\.element)
    }

    /// At most one point per hour and run, the highest of it, and each run's two ends. The runs come from
    /// all the points: two hours' highest are often more than an hour apart, with nothing missing between.
    static func hourly(_ pts: [(t: Date, value: Double)]) -> [ChartPoint] {
        let line = runs(pts.map { ($0.t, $0.value) })
        var out: [ChartPoint] = []
        var hour = Int.min
        var start = 0   // where the current run starts in `out`
        for (i, p) in line.enumerated() {
            let h = Int(floor(p.t.timeIntervalSince1970 / 3600))
            let first = i == 0 || line[i - 1].run != p.run, last = i == line.count - 1 || line[i + 1].run != p.run
            if first { start = out.count }
            if first || last || h != hour { out.append(p); hour = first ? Int.min : h }
            else if out.count - 1 > start, out[out.count - 1].value < p.value { out[out.count - 1] = p }
        }
        return out
    }
}

/// A stretch with nothing recorded between two points (the Mac was off or asleep, or the app
/// couldn't fetch) across which the value changed: drawn as a faint line so the curve doesn't just
/// stop. Both ends are real values; when in between it changed isn't known. (Unchanged across a
/// gap is known: nothing happened, and `ChartPoint.runs` keeps that part of the line solid.)
struct ChartGap: Identifiable {
    let id: Int
    let from: (t: Date, value: Double), to: (t: Date, value: Double)

    /// Gaps longer than `gap`, the same threshold that splits `ChartPoint.runs`.
    static func gaps(_ raw: [(Date, Double)], gap: TimeInterval = 3600) -> [ChartGap] {
        zip(raw, raw.dropFirst()).enumerated().compactMap { i, pair in
            let (a, b) = pair
            return b.0.timeIntervalSince(a.0) > gap && a.1 != b.1 ? ChartGap(id: i, from: (a.0, a.1), to: (b.0, b.1)) : nil
        }
    }

    /// The gaps between a line's runs.
    static func between(_ line: [ChartPoint]) -> [ChartGap] {
        zip(line, line.dropFirst()).enumerated().compactMap { i, pair in
            let (a, b) = pair
            return a.run == b.run ? nil : ChartGap(id: i, from: (a.t, a.value), to: (b.t, b.value))
        }
    }
}
