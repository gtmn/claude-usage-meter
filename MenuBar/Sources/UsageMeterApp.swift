import SwiftUI

@main
struct UsageMeterApp: App {
    @StateObject private var model = CommandLine.arguments.contains("--sample") && CommandLine.arguments.contains("marks")
        ? .sampleHeldBack() : UsageModel(
        preview: CommandLine.arguments.contains("--sample")
            ? (CommandLine.arguments.contains("enterprise") ? .sampleEnterprise
               : (CommandLine.arguments.contains("extra") ? UsageSnapshot.sampleWithExtra : UsageSnapshot.sample)
                    .withFableIf(CommandLine.arguments.contains("fable"))) : nil
    )

    init() {
        // `UsageMeter --render-preview out.png [live] [offline] [enterprise] [hover] [light] [daily] [seen] [saved] [compact|dots|icon|text] [mono] [amount] [extra] [fable] [only5h|only7d] [beside|projected] [update] [updatefailed] [signedout] [panel|settings|scene] [nolabels] [nopercent] [nopace] [noahead] [left|early] [overview|day|month] [back=N] [accounts|accounts=same] [account=N] [carried] [extrashow=off|used|always] [extracounts=left] [charts=together|separate] [shows=used|left] [unit=percent|money] [hidelines=five_hour,seven_day,model,extra_usage] [longline=model] [full|burst] [stale] [over] [sheet=pro-max|enterprise] [marks] [markslist] [markedit]` (`hover=0.85`: pointer at 85% of the times): render the panel rows (`panel`: the whole popup; `settings`: its menu bar settings; `scene`: the whole popup opened under the item on a plain menu bar) to a PNG and exit.
        let args = CommandLine.arguments
        if args.contains("--check-update") { Updater.checkFromCommandLine() }
        if args.contains("--test-notification") { SignInNotifier.testFromCommandLine() }
        if let i = args.firstIndex(of: "--render-preview"), i + 1 < args.count {
            PreviewRenderer.run(output: args[i + 1], live: args.contains("live"), offline: args.contains("offline"),
                                enterprise: args.contains("enterprise"))
        }
        MenuBarImage.migrate(.standard)
    }

    var body: some Scene {
        MenuBarExtra {
            UsagePanel(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

extension UsageModel {
    /// The made-up week held back from (`UsageHistory.sampleHeldBack`).
    static func sampleHeldBack() -> UsageModel {
        let (snap, history, marks) = UsageHistory.sampleHeldBack()
        return UsageModel(preview: snap, history: history, logWeights: [], marks: marks)
    }
}

/// Renders the data rows to an image for checking the layout without clicking the menu bar.
@MainActor
enum PreviewRenderer {
    static func run(output: String, live: Bool, offline: Bool, enterprise: Bool = false) -> Never {
        if let sheet = CommandLine.arguments.first(where: { $0.hasPrefix("sheet=") })?.dropFirst(6) {
            MenuBarSheet.write(String(sheet), output: output)
        }
        let snap: UsageSnapshot
        if live {
            let sem = DispatchSemaphore(value: 0)
            var result: UsageSnapshot?
            Task.detached {
                result = try? await UsageReader().fetchOAuth()
                sem.signal()
            }
            sem.wait()
            // Rate-limited or offline: the numbers the app saved last (see LastUsage).
            if result == nil, let saved = LastUsage.load() {
                fputs("live fetch failed, using the saved numbers\n", stderr); result = saved
            }
            guard let r = result else { fputs("live fetch failed\n", stderr); exit(1) }
            snap = r
        } else {
            snap = enterprise ? .sampleEnterprise
                : (CommandLine.arguments.contains("extra") ? UsageSnapshot.sampleWithExtra : UsageSnapshot.sample).withFableIf(CommandLine.arguments.contains("fable"))
        }
        // `update`: as if a newer release were out.
        if CommandLine.arguments.contains("update") { Updater.shared.preview(available: "0.2.0") }
        if CommandLine.arguments.contains("updatefailed") { Updater.shared.previewFailure() }
        // Live numbers get the real recorded history; samples get a made-up one.
        let light = CommandLine.arguments.contains("light")
        var logs: [UsageWeight]?
        if live, let period = UsageModel.budgetPeriod(snap) { logs = ClaudeCodeLogs.weights(from: period.start, to: Date()) }
        // `saved`: as if rate-limited, showing numbers saved earlier. `signedout`: saved numbers while
        // signed out of Claude Code (the Sign in… row needs `panel`; the menu bar item fades).
        let signedOut = CommandLine.arguments.contains("signedout")
        let saved = signedOut || CommandLine.arguments.contains("saved")
        // `accounts`: two made-up accounts. Live renders use the real account log, or work one out
        // in memory (never saved) when the app hasn't written one yet.
        var previewHistory: UsageHistory? = live ? UsageHistory.load() : nil
        var accounts: AccountLog?
        if live, let h = previewHistory {
            accounts = AccountLog.load() ?? AccountIdentity.current().map { .starting(history: h, account: $0, kind: snap.planKind, now: Date()) }
        } else if CommandLine.arguments.contains("accounts") || CommandLine.arguments.contains("accounts=same") {
            var (h, log) = UsageHistory.sampleAccounts(for: snap, sameKind: CommandLine.arguments.contains("accounts=same"))
            // `carried`: the earlier account already carried over (the settings offer Separate).
            if CommandLine.arguments.contains("carried") { log.carryOver("sample-other", into: "sample-me") }
            previewHistory = h; accounts = log; logs = []
        }
        // `seen` (live): as if the app had watched the budget reset at the start of this month.
        let seen = live && CommandLine.arguments.contains("seen")
            ? Spend.utc.date(from: Spend.utc.dateComponents([.year, .month], from: Date())) : nil
        // `marks`: a week held back from, with its marks. `markslist`: their popover's content alone, `markedit`: editing one, `markadd`: adding one.
        let a = CommandLine.arguments
        let heldBack = ["marks", "markslist", "markedit", "markadd"].contains(where: a.contains)
        let model = heldBack ? .sampleHeldBack() : UsageModel(preview: snap,
                               problem: signedOut ? UsageModel.signedOutMessage : saved ? "Too many requests, will retry"
                                   : offline ? "Offline" : nil,
                               saved: saved, signedOut: signedOut,
                               history: previewHistory, logWeights: logs, accounts: accounts, seenReset: seen)
        writeLabelPreview(model: model, output: output)
        if ["panel", "settings", "scene", "markslist", "markedit", "markadd"].contains(where: CommandLine.arguments.contains) {
            writePanel(model: model, light: light, output: output)
        }
        let view = UsageRows(model: model)
            .padding(UsagePanel.padding)
            .frame(width: UsagePanel.width)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, light ? .light : .dark)
            .environment(\.previewHover, previewHoverArg)
            .environment(\.previewBudgetMode, CommandLine.arguments.contains("daily") ? "daily" : nil)
            .environment(\.previewChartScale, CommandLine.arguments.contains("overview") ? "overview" : CommandLine.arguments.contains("day") ? "day"
                         : CommandLine.arguments.contains("month") ? "month" : nil)
            .environment(\.previewBack, previewBackArg)
            .environment(\.previewAccount, CommandLine.arguments.first { $0.hasPrefix("account=") }.flatMap { Int($0.dropFirst(8)) })
            .environment(\.previewExtraUsage, previewExtraArg)
            .environment(\.previewStaticMenu, true)
            .defaultAppStorage(previewStore)
        // AppKit colours (window background, label colours) follow the drawing appearance.
        NSApplication.shared.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cg = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            fputs("render failed\n", stderr); exit(1)
        }
        try? png.write(to: URL(fileURLWithPath: output))
        previewStore.removePersistentDomain(forName: previewSuite)
        print("wrote \(output)")
        exit(0)
    }

    /// The settings previews use: from the arguments, in a throwaway store, so an image never shows
    /// (or changes) the ones saved on this Mac, such as the graph's Total / Per day choice.
    private static let previewSuite = "local.usagemeter.preview"
    private static let previewStore: UserDefaults = {
        let a = CommandLine.arguments
        let store = UserDefaults(suiteName: previewSuite)!
        store.removePersistentDomain(forName: previewSuite)
        typealias Key = MenuBarImage.Options.Key
        let settings: [String: Any] = [
            MenuBarImage.Style.key: a.contains("compact") ? "compact" : a.contains("dots") ? "dots" : a.contains("text") ? "text" : a.contains("icon") ? "icon" : "bars",
            Key.labels: !a.contains("nolabels"), Key.percent: !a.contains("nopercent") && !a.contains("projected"),
            Key.pace: !a.contains("nopace"), Key.ahead: !a.contains("noahead"),
            Key.aheadAs: a.contains("left") ? "left" : a.contains("early") ? "early" : "points",
            Key.palette: a.contains("mono") ? "mono" : a.contains("alerts") ? "alerts" : "colour",
            Key.budgetAs: a.contains("amount") ? "amount" : "percent",
            "budgetChartMode": a.contains("daily") ? "daily" : a.contains("day") ? "day" : "total",
            MenuBarImage.ExtraShow.key: a.first { $0.hasPrefix("extrashow=") }.map { String($0.dropFirst(10)) } ?? (a.contains("extra") ? "always" : "off"),
            MenuBarImage.ExtraShow.countsKey: a.contains("extracounts=left") ? "left" : "used",
            MenuBarImage.ExtraLook.styleKey: previewArg("extrastyle=", a) ?? "same",
            MenuBarImage.ExtraLook.numberKey: previewArg("extranumber=", a)
                ?? (a.contains("nopercent") || a.contains("projected") ? "off" : a.contains("amount") ? "amount" : "percent"),
            MenuBarImage.ExtraLook.projectionKey: previewArg("extraprojection=", a)
                ?? (a.contains("projected") || a.contains("beside") ? "on" : "off"),
            MenuBarImage.ExtraLook.aheadKey: previewArg("extraahead=", a)
                ?? (a.contains("noahead") ? "off" : a.contains("left") ? "left" : a.contains("early") ? "early" : "points"),
            MenuBarImage.ExtraLook.paceKey: previewArg("extrapace=", a).map { $0 != "off" } ?? !a.contains("nopace"),
            UsagePanel.settingsShownKey: a.contains("panel") || a.contains("scene"),   // the whole popup shows its settings open
            Updater.enabledKey: a.contains("update"),
            WindowRow.timeUsedKey: !a.contains("notimeused"),   // on by default, as in the app
            MenuBarImage.ModelWeekShow.key: previewArg("fableshow=", a) ?? "used",
            MenuBarImage.GraphLine.key: previewArg("hidelines=", a) ?? "",
            MenuBarImage.GraphLine.longKey: previewArg("longline=", a) ?? "",
            UsagePanel.closedSectionsKey: previewArg("closed=", a) ?? "",
            MenuBarSettings.customiseKey: previewArg("customise=", a) ?? "",
            MenuBarImage.ExtraValue.projectionKey: a.contains("extraprojon"),
            MenuBarImage.ExtraLook.labelsKey: previewArg("extralabels=", a) ?? (a.contains("nolabels") ? "off" : "words"),
            MenuBarImage.ExtraLook.usedUpKey: previewArg("extrausedup=", a) ?? "out",
            ExtraUsageView.placeKey: previewArg("charts=", a) ?? "separate",
            ExtraUsageView.showsKey: previewArg("shows=", a) ?? "used",
            ExtraUsageView.unitKey: previewArg("unit=", a) ?? "auto",
            Key.limits: a.contains("only5h") ? "session" : a.contains("only7d") ? "week" : "both",
            // `beside`: Projection on; `projected`: on, with Number off (the projection in its place).
            Key.projection: a.contains("projected") || a.contains("beside") ? "on" : "off",
        ]
        for (k, v) in settings { store.set(v, forKey: k) }
        return store
    }()

    /// `panel`: the whole popup, settings included (`settings`: those alone). AppKit draws it in an offscreen window, since
    /// ImageRenderer can't draw AppKit controls (checkboxes). Settings: see `previewStore`.
    private static func writePanel(model: UsageModel, light: Bool, output: String) -> Never {
        let a = CommandLine.arguments
        let appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        NSApplication.shared.appearance = appearance
        // `settings`: only the menu bar settings, as in the popup.
        let mark = a.contains("markedit") ? model.marks.all.last { $0.note != nil }
            : a.contains("markadd") ? Mark(kind: .easingOff, at: Date()) : nil
        let content = mark != nil || a.contains("markslist")
            ? AnyView(MarksEditor(model: model, editing: mark))
            : a.contains("settings")
            ? AnyView(MenuBarSettings(model: model).padding(UsagePanel.padding)
                .frame(width: UsagePanel.width, alignment: .leading))
            : AnyView(UsagePanel(model: model))
        let host = NSHostingView(rootView: content
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, light ? .light : .dark)
            .environment(\.previewHover, previewHoverArg)
            .environment(\.previewBudgetMode, a.contains("daily") ? "daily" : nil)
            .environment(\.previewChartScale, a.contains("overview") ? "overview" : a.contains("day") ? "day" : a.contains("month") ? "month" : nil)
            .environment(\.previewBack, previewBackArg)
            .environment(\.previewAccount, CommandLine.arguments.first { $0.hasPrefix("account=") }.flatMap { Int($0.dropFirst(8)) })
            .environment(\.previewExtraUsage, previewExtraArg)
            .defaultAppStorage(previewStore))
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))   // let SwiftUI and Charts settle
        // Always at 2x, like a Retina screen: the view's own caching rep would take the main
        // screen's scale, and an external non-Retina screen gave half-resolution screenshots.
        let bounds = host.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            fputs("render failed\n", stderr); exit(1)
        }
        rep.size = bounds.size
        host.cacheDisplay(in: bounds, to: rep)
        let image = a.contains("scene") ? scene(panel: rep, model: model, light: light) : rep
        guard let png = image?.representation(using: .png, properties: [:]) else { fputs("render failed\n", stderr); exit(1) }
        try? png.write(to: URL(fileURLWithPath: output))
        previewStore.removePersistentDomain(forName: previewSuite)
        print("wrote \(output)")
        exit(0)
    }

    /// `scene`: the popup as it opens under the menu bar item, on a plain menu bar with only the
    /// item and a clock (the sample's fetch time), over a plain backdrop. For the README's first
    /// image: no other apps' icons, nothing from this Mac.
    private static func scene(panel: NSBitmapImageRep, model: UsageModel, light: Bool) -> NSBitmapImageRep? {
        guard let item = labelImage(model: model) else { return nil }
        let (margin, barHeight, gap, radius): (CGFloat, CGFloat, CGFloat, CGFloat) = (28, 24, 6, 10)
        let ink = light ? NSColor.black : NSColor.white
        let clockFormat = DateFormatter()
        clockFormat.locale = HumanTime.en; clockFormat.dateFormat = "EEE d MMM  HH:mm"
        let clock = clockFormat.string(from: model.snapshot?.capturedAt ?? Date()) as NSString
        let clockAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink]
        let clockSize = clock.size(withAttributes: clockAttrs)
        // macOS centres the popup under the item.
        let itemX = margin + panel.size.width / 2 - item.size.width / 2
        let clockX = itemX + item.size.width + 16
        let size = NSSize(width: max(margin * 2 + panel.size.width, clockX + clockSize.width + 14),
                          height: barHeight + gap + panel.size.height + margin)
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        out.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSAppearance(named: light ? .aqua : .darkAqua)!.performAsCurrentDrawingAppearance {
            let backdrop = light ? NSGradient(starting: NSColor(calibratedRed: 0.80, green: 0.84, blue: 0.90, alpha: 1),
                                              ending: NSColor(calibratedRed: 0.66, green: 0.71, blue: 0.80, alpha: 1))
                                 : NSGradient(starting: NSColor(calibratedRed: 0.20, green: 0.23, blue: 0.30, alpha: 1),
                                              ending: NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.11, alpha: 1))
            backdrop?.draw(in: NSRect(origin: .zero, size: size), angle: -90)
            let bar = NSRect(x: 0, y: size.height - barHeight, width: size.width, height: barHeight)
            (light ? NSColor(white: 0.96, alpha: 0.8) : NSColor(white: 0.08, alpha: 0.8)).setFill()
            bar.fill()
            // The item as it looks while its popup is open: on a rounded highlight.
            let itemRect = NSRect(x: itemX, y: bar.midY - item.size.height / 2, width: item.size.width, height: item.size.height)
            ink.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: itemRect.insetBy(dx: -5, dy: -1), xRadius: 5, yRadius: 5).fill()
            item.draw(in: itemRect)
            clock.draw(at: NSPoint(x: clockX, y: bar.midY - clockSize.height / 2), withAttributes: clockAttrs)
            // The popup: rounded, with a shadow and a hairline edge.
            let frame = NSRect(x: margin, y: margin, width: panel.size.width, height: panel.size.height)
            let outline = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.45); shadow.shadowBlurRadius = 18
            shadow.shadowOffset = NSSize(width: 0, height: -6)
            shadow.set()
            NSColor.windowBackgroundColor.setFill(); outline.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            panel.draw(in: frame)
            NSGraphicsContext.restoreGraphicsState()
            ink.withAlphaComponent(0.15).setStroke(); outline.lineWidth = 0.5; outline.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        return out
    }

    /// The menu bar item as the arguments set it up.
    static func labelImage(model: UsageModel, args: [String] = CommandLine.arguments) -> NSImage? {
        let options = MenuBarImage.Options(labels: !args.contains("nolabels") && model.snapshot?.isBudgetOnly != true,
                                           percent: !args.contains("nopercent") && !args.contains("projected"),
                                           pace: !args.contains("nopace"), ahead: !args.contains("noahead"),
                                           aheadAs: args.contains("left") ? .left : args.contains("early") ? .early : .points,
                                           palette: args.contains("mono") ? .mono : args.contains("alerts") ? .alerts : .colour,
                                           budgetAs: args.contains("amount") ? .amount : .percent,
                                           extra: MenuBarImage.ExtraShow(saved: args.first { $0.hasPrefix("extrashow=") }.map { String($0.dropFirst(10)) }
                                               ?? (args.contains("extra") ? "always" : "off")).shows(model.snapshot?.extraUsage, asOf: model.savedAt),
                                           limits: args.contains("only5h") ? .session : args.contains("only7d") ? .week : .both,
                                           projection: args.contains("projected") || args.contains("beside") ? .on : .off,
                                           stale: args.contains("stale") || model.signedOut)
        let style: MenuBarImage.Style = args.contains("compact") ? .compact : args.contains("dots") ? .dots : args.contains("text") ? .text : args.contains("icon") ? .icon : .bars
        // `extrastyle=`, `extranumber=`, `extraprojection=`, `extraahead=`, `extrapace=off`: the extra
        // item's own; by default as the limits'.
        let extraOptions = MenuBarImage.ExtraLook.options(options,
            number: previewArg("extranumber=", args) ?? (options.percent ? options.budgetAs.rawValue : "off"),
            projection: previewArg("extraprojection=", args) ?? options.projection.rawValue,
            ahead: previewArg("extraahead=", args) ?? (options.ahead ? options.aheadAs.rawValue : "off"),
            pace: previewArg("extrapace=", args).map { $0 != "off" } ?? options.pace,
            labels: previewArg("extralabels=", args) ?? (options.labels ? "words" : "off"),
            projectionOn: args.contains("extraprojon"), usedUp: previewArg("extrausedup=", args) ?? "out")
        guard let item = MenuBarImage.item(style: style, rows: model.menuBarRows(),
                                           rings: model.compactRings(), extra: model.extraRow(left: args.contains("extracounts=left"), also: previewArg("extraprojection=", args) ?? "off",
                                                                 projectionOn: args.contains("extraprojon")), options: options,
                                           extraStyle: MenuBarImage.ExtraLook.style(saved: previewArg("extrastyle=", args) ?? "same", main: style),
                                           extraOptions: extraOptions)
        else { return nil }
        return item   // `stale` (and `signedout`): old numbers, as in the menu bar
    }

    /// The menu bar item, enlarged 6x, on a light and a dark menu bar (two stacked strips).
    private static func writeLabelPreview(model: UsageModel, output: String) {
        guard let label = labelImage(model: model) else { return }
        let strip = NSSize(width: label.size.width * 6 + 24, height: label.size.height * 6 + 24)
        let canvas = NSImage(size: NSSize(width: strip.width, height: strip.height * 2))
        canvas.lockFocus()
        for (i, (name, white)) in [(NSAppearance.Name.aqua, 0.9), (.darkAqua, 0.15)].enumerated() {
            let y = CGFloat(i) * strip.height
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                NSColor(white: white, alpha: 1).setFill()
                NSRect(x: 0, y: y, width: strip.width, height: strip.height).fill()
                label.draw(in: NSRect(x: 12, y: y + 12, width: strip.width - 24, height: strip.height - 24))
            }
        }
        canvas.unlockFocus()
        if let tiff = canvas.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: output + ".label.png"))
        }
    }
}

/// `back=2`: the chart two periods (or overview pages) back.
private var previewBackArg: Int? {
    CommandLine.arguments.first { $0.hasPrefix("back=") }.flatMap { Int($0.dropFirst(5)) }
}

/// The value of a `name=value` render argument (`prefix` with its "=").
private func previewArg(_ prefix: String, _ args: [String] = CommandLine.arguments) -> String? {
    args.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
}

/// `charts=together`, `shows=left`, `unit=percent`: how extra usage shows (the View menu's choices).
private var previewExtraArg: PreviewExtraUsage? {
    func arg(_ name: String) -> String? {
        CommandLine.arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
    }
    let p = PreviewExtraUsage(place: arg("charts"), shows: arg("shows"), unit: arg("unit"))
    return p.place == nil && p.shows == nil && p.unit == nil ? nil : p
}

/// `hover` puts the preview's pointer at 40% of the recorded times; `hover=0.85` at 85%;
/// `hover=1.5` halfway along the dashed projection.
private var previewHoverArg: Double? {
    for a in CommandLine.arguments {
        if a == "hover" { return 0.4 }
        if a.hasPrefix("hover="), let f = Double(a.dropFirst(6)) { return min(max(f, 0), 2) }
    }
    return nil
}
