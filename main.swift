// CLI to try both sources:  ./usage [oauth|snapshot|auto]
import Foundation

func show(_ s: UsageSnapshot) {
    let df = DateFormatter(); df.dateStyle = .short; df.timeStyle = .short
    print("source: \(s.source.rawValue)   captured: \(df.string(from: s.capturedAt))")
    for w in s.windows {
        var extra = w.resetsAt.map { "resets \(df.string(from: $0))" } ?? ""
        if let pace = w.expectedPercent() { extra += String(format: "  pace %.0f%%", pace) }
        switch w.forecast().state {
        case .full: extra += "  ⚠️ limit reached"
        case let .runsOut(at, _): extra += "  ⚠️ limit ~\(df.string(from: at))"
        case .lasts: extra += "  ok until reset"
        case .noReset, .tooEarly, .noHoursAtFull, .nothingYet: break
        }
        let name = w.key.padding(toLength: max(w.key.count, 18), withPad: " ", startingAt: 0)
        if let sp = w.spend { extra += "  \(sp.used.formatted) of \(sp.limit.formatted)" }
        if let sev = s.severity[w.key] { extra += "  [\(sev)]" }
        print("  \(name) \(String(format: "%5.1f%%", w.percent))  \(extra)")
        print("  \(String(repeating: " ", count: name.count))        → \(w.outlook())")
    }
    for (label, obj) in [("server pace", s.serverPace), ("server indicator", s.serverIndicator)] {
        guard let obj, let d = try? JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed]) else { continue }
        print("  \(label): \(String(decoding: d, as: UTF8.self))")
    }
}

let mode = CommandLine.arguments.dropFirst().first ?? "auto"
let reader = UsageReader()
do {
    switch mode {
    case "oauth":    show(try await reader.fetchOAuth())
    case "raw":      print(String(decoding: try await reader.fetchOAuthRaw(), as: UTF8.self))
    case "snapshot": show(try reader.readSnapshot())
    default:
        switch await reader.fetch() {
        case .success(let s): show(s)
        case .failure(let e): throw e
        }
    }
} catch {
    fputs("error: \(error)\n", stderr)
    exit(1)
}
