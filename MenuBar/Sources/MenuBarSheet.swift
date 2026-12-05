import AppKit

/// `--render-preview out.png sheet=pro-max|enterprise`: the README's overview of the menu bar
/// settings in one image. Each row names its settings as the popup does and shows the item at its
/// real size on a dark menu bar (like the popups' screenshots), from the sample numbers. Drawn at 2x.
@MainActor
enum MenuBarSheet {
    struct Row {
        let caption: String
        let args: [String]
        var note: String? = nil
    }

    static let proMax: [Row] = [
        Row(caption: "Indicator: Bar · Colours: Colour · Number: %", args: []),
        Row(caption: "Indicator: Circle", args: ["compact"]),
        Row(caption: "Indicator: Dot", args: ["dots"]),
        Row(caption: "Indicator: Gauge", args: ["icon"]),
        Row(caption: "Indicator: Off", args: ["text"], note: "The numbers alone."),
        Row(caption: "Labels: Off", args: ["nolabels"], note: "Without 5h / 7d: the session on top, the week below."),
        Row(caption: "Labels: Off · Indicator: Dot", args: ["dots", "nolabels"]),
        Row(caption: "Colours: Alerts", args: ["alerts"],
            note: "Colour only from yellow up (heading for 80% or more): 7d here."),
        Row(caption: "Colours: Mono", args: ["mono"]),
        Row(caption: "Projection: On", args: ["beside"], note: "Where each limit is headed at its reset."),
        Row(caption: "Projection: On · Number: Off", args: ["projected"]),
        Row(caption: "Limits: 5h", args: ["only5h"]),
        Row(caption: "Extra usage item · Number: Amount", args: ["extra", "extranumber=amount"],
            note: "Its own item, When used (the default: once this month's is above $0) or Always."),
        Row(caption: "Extra usage item · Also show: Left", args: ["extra", "extranumber=amount", "extraprojection=other"],
            note: "A second value after the number: what's left (or, counting what's left, what's used), both labelled, or the projection."),
        Row(caption: "The same in %", args: ["extra", "extranumber=percent", "extraprojection=other"],
            note: "Both values say what they are, so no \"$\" label."),
        Row(caption: "Extra usage item · Also show: Limit", args: ["extra", "extranumber=amount", "extraprojection=limit"],
            note: "What's spent over its monthly limit, a real fraction."),
        Row(caption: "Fraction · Bar · projection", args: ["extra", "extranumber=amount", "extraprojection=limit", "extrastyle=bars", "extraprojon"],
            note: "Any indicator and the projection combine with any value."),
        Row(caption: "Projection + alert dot", args: ["dots", "alerts", "projected", "nolabels"],
            note: "Only where each limit is heading, a dot once it's ahead of pace."),
        Row(caption: "Extra usage item · Counts: Left", args: ["extra", "extranumber=amount", "extracounts=left"],
            note: "What's left of its monthly limit; the bar fills with what's left."),
        Row(caption: "Indicator: Dot · Extra usage item: Bar, Amount", args: ["extra", "dots", "extrastyle=bars", "extranumber=amount"],
            note: "Its own settings: here the limits as dots, extra usage as a bar."),
        Row(caption: "Extra usage item · used up", args: ["extra", "extraout", "extrashow=risk"],
            note: "Its monthly limit reached: \"out\" until the reset. Show: When at risk keeps the item away until "
                + "it's projected to run out, or has."),
        Row(caption: "Indicator: Dot · Colours: Alerts · Projection: On", args: ["dots", "alerts", "beside"],
            note: "A dot only beside a limit heading for 80% or more: 7d, not the session."),
        Row(caption: "The same, the session projected to run out", args: ["dots", "alerts", "beside", "runout"],
            note: "5h at 70% with 2 h left heads past 100%, so only it gets a dot: 7d at 40% lasts."),
        Row(caption: "A limit reached: the session at 100%", args: ["full"],
            note: "Red once a limit is reached: the bar is full and the number says 100%."),
        Row(caption: "Old numbers: offline, rate-limited or signed out", args: ["stale"],
            note: "No new numbers for 15 minutes, or signed out: faded and grey."),
        Row(caption: "Old numbers · Indicator: Dot", args: ["dots", "stale"],
            note: "Dot: one red dot instead of the colours."),
    ]

    static let enterprise: [Row] = [
        Row(caption: "Indicator: Bar · Number: %", args: ["enterprise"]),
        Row(caption: "Number: Amount", args: ["enterprise", "amount"]),
        Row(caption: "Number: Amount · Projection: On", args: ["enterprise", "amount", "beside"],
            note: "The amount used, and where it's headed at the reset."),
        Row(caption: "Indicator: Dot · Colours: Colour · Amount · Projection: On",
            args: ["enterprise", "dots", "amount", "beside"], note: "Green: heading for less than 80% of the budget."),
        Row(caption: "Indicator: Dot · Colours: Alerts · Amount · Projection: On",
            args: ["enterprise", "dots", "alerts", "amount", "beside"],
            note: "Green, so no dot: with Alerts it only shows once the budget heads for 80% or more."),
        Row(caption: "The same, spending faster",
            args: ["enterprise", "dots", "alerts", "amount", "beside", "over"],
            note: "Heading for 90% of the budget or more: an orange dot."),
        Row(caption: "Old numbers: offline, rate-limited or signed out",
            args: ["enterprise", "amount", "beside", "stale"],
            note: "No new numbers for 15 minutes, or signed out: faded and grey."),
        Row(caption: "Old numbers · Indicator: Dot", args: ["enterprise", "dots", "amount", "beside", "stale"],
            note: "Dot: a red dot instead of the colour."),
    ]

    static func write(_ name: String, output: String) -> Never {
        guard let rows = ["pro-max": proMax, "enterprise": enterprise][name] else {
            fputs("unknown sheet \(name): pro-max or enterprise\n", stderr); exit(1)
        }
        let title = name == "pro-max" ? "Menu bar item · Pro / Max" : "Menu bar item · Enterprise / Team budget"
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        let items: [NSImage?] = rows.map { row in
            PreviewRenderer.labelImage(model: UsageModel(preview: snapshot(row.args)), args: row.args)
        }

        let captionFont = NSFont.systemFont(ofSize: 12, weight: .medium)
        let noteFont = NSFont.systemFont(ofSize: 11)
        let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let ink = NSColor(white: 0.9, alpha: 1), muted = NSColor(white: 0.6, alpha: 1)
        func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }

        let (pad, gap, rowHeight, headHeight): (CGFloat, CGFloat, CGFloat, CGFloat) = (16, 24, 26, 20)
        // Notes wrap under their caption, within its column (two lines at most at this width).
        let captionWidth = max(rows.map { width($0.caption, captionFont) }.max() ?? 0, 300)
        func noteHeight(_ s: String?) -> CGFloat {
            guard let s else { return 0 }
            return ceil((s as NSString).boundingRect(with: NSSize(width: captionWidth, height: 1000),
                                                     options: .usesLineFragmentOrigin, attributes: [.font: noteFont]).height)
        }
        let (captionLine, inset): (CGFloat, CGFloat) = (17, 6)
        func blockHeight(_ row: Row) -> CGFloat { row.note == nil ? rowHeight : inset + captionLine + noteHeight(row.note) + inset }
        let col1 = items.compactMap { $0?.size.width }.max() ?? 0
        let columns = pad + captionWidth + gap + col1 + pad
        let size = NSSize(width: max(columns, pad + width(title, titleFont) + pad),
                          height: pad + headHeight
                              + rows.reduce(0) { $0 + blockHeight($1) } + pad)

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
            NSColor(white: 0.13, alpha: 1).setFill()
            NSRect(origin: .zero, size: size).fill()
            // Top-down layout in a bottom-up context: `y` is the top of what's drawn next.
            var y = size.height - pad
            func text(_ s: String, _ f: NSFont, _ color: NSColor, x: CGFloat, top: CGFloat, height: CGFloat) {
                let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
                let h = (s as NSString).size(withAttributes: attrs).height
                (s as NSString).draw(at: NSPoint(x: x, y: top - height + (height - h) / 2), withAttributes: attrs)
            }
            text(title, titleFont, ink, x: pad, top: y, height: headHeight)
            y -= headHeight
            let x1 = pad + captionWidth + gap
            for (row, image) in zip(rows, items) {
                // A faint line between rows.
                NSColor(white: 1, alpha: 0.08).setFill()
                NSRect(x: pad, y: y - 0.5, width: size.width - 2 * pad, height: 0.5).fill()
                let block = blockHeight(row)
                if let note = row.note {
                    text(row.caption, captionFont, ink, x: pad, top: y - inset, height: captionLine)
                    let h = noteHeight(note)
                    (note as NSString).draw(with: NSRect(x: pad, y: y - inset - captionLine - h, width: captionWidth, height: h),
                                            options: .usesLineFragmentOrigin,
                                            attributes: [.font: noteFont, .foregroundColor: muted])
                } else {
                    text(row.caption, captionFont, ink, x: pad, top: y, height: rowHeight)
                }
                // The items sit level with the middle of the row, caption and note together.
                if let image {
                    image.draw(in: NSRect(x: x1, y: y - block + (block - image.size.height) / 2,
                                          width: image.size.width, height: image.size.height))
                }
                y -= block
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]),
              (try? png.write(to: URL(fileURLWithPath: output))) != nil else { fputs("render failed\n", stderr); exit(1) }
        print("wrote \(output)")
        exit(0)
    }

    /// The sample numbers a row's arguments ask for, as `--render-preview` picks them.
    private static func snapshot(_ args: [String]) -> UsageSnapshot {
        args.contains("enterprise") ? .sampleEnterprise(over: args.contains("over"))
            : args.contains("extra") ? .sampleWithExtra(args) : .sample(args)
    }
}
