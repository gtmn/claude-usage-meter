import SwiftUI

// Marks for holding back before the weekly limit (Marks.swift): set, edited and deleted in a popover from the
// flag beside the week's title; the one running now is named under the week's bar.

/// "Tue 08:00" within the last week, "Tue 29 Dec, 08:00" before.
func markTime(_ t: Date, now: Date = Date()) -> String {
    let f = DateFormatter(); f.locale = HumanTime.en
    f.dateFormat = now.timeIntervalSince(t) < 6 * 86400 ? "EEE HH:mm" : "EEE d MMM, HH:mm"
    return f.string(from: t)
}

/// The flag beside the week's title: filled while a mark is running, and faint otherwise.
struct MarksFlag: View {
    @ObservedObject var model: UsageModel
    @ViewState private var open = false

    var body: some View {
        let running = model.runningMark() != nil
        Button { model.reloadMarks(); open.toggle() } label: {
            Image(systemName: running ? "flag.fill" : "flag").font(.system(size: 9))
                .foregroundStyle(running ? Color.primary : Color.secondary)
                .frame(width: 16, height: 14).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Holding back from the weekly limit: mark when you started to use Claude less")
        .accessibilityLabel("Holding back from the weekly limit")
        .popover(isPresented: $open, arrowEdge: .bottom) { MarksEditor(model: model) }
    }
}

/// "Only sparingly since Tue 08:00 · Back to normal", under the week's bar while a mark is running.
struct MarksLine: View {
    @ObservedObject var model: UsageModel

    var body: some View {
        if let m = model.runningMark() {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(m.kind.name) since \(markTime(m.at)) ·").foregroundStyle(.secondary).helpIfAny(m.note ?? "")
                Button { model.markNow(.backToNormal) } label: { Text("Back to normal").foregroundStyle(Color.accentColor) }
                    .buttonStyle(.plain)
                    .help("Ends it now. Otherwise the weekly reset does.")
            }
            .font(.system(size: 11))
        }
    }
}

/// A row of the popover's list: a mark, or the reset that ended a week with marks.
enum MarkRow: Identifiable {
    case mark(Mark)
    /// `account`: its name, for another account's reset.
    case reset(Date, account: String?)

    var at: Date { switch self { case .mark(let m): return m.at; case .reset(let at, _): return at } }
    var isMark: Bool { if case .mark = self { return true } else { return false } }
    var id: String {
        switch self {
        case .mark(let m): return m.id.uuidString
        case .reset(let at, let account): return "reset \(at.timeIntervalSince1970) \(account ?? "")"
        }
    }
}

/// The popover: the three marks for now, and every mark so far to edit or delete.
struct MarksEditor: View {
    @ObservedObject var model: UsageModel
    /// The mark being edited, or a new one (not in the list yet).
    @ViewState private var draft: Mark?
    @ViewState private var listHeight: CGFloat = 0

    init(model: UsageModel, editing: Mark? = nil) {
        self.model = model
        _draft = ViewState(initialValue: editing)
    }

    var body: some View {
        let running = model.runningMark()
        let marks = model.marks.all
        VStack(alignment: .leading, spacing: 8) {
            Text("Holding back from the weekly limit").font(.system(size: 12, weight: .semibold))
            HStack(spacing: 6) {
                ForEach(HoldKind.allCases, id: \.self) { kind in
                    Button(kind.name) { model.markNow(kind) }
                        .disabled(kind == .backToNormal ? running == nil : running?.kind == kind)
                        .help(Self.help(kind))
                }
            }
            if let problem = model.marksProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let d = draft, !marks.contains(where: { $0.id == d.id }) {
                form
            } else {
                Button("Add an earlier one…") { draft = Mark(kind: .easingOff, at: Date()) }.buttonStyle(.link)
            }
            if !marks.isEmpty {
                Divider()
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(model.markRows()) { r in
                            switch r {
                            case .mark(let m): if draft?.id == m.id { form } else { row(m) }
                            case .reset(let at, let account): resetRow(at, account: account)
                            }
                        }
                    }
                    .background(GeometryReader { g in Color.clear.preference(key: MarksHeightKey.self, value: g.size.height) })
                }
                .frame(height: min(listHeight, 260))
                .onPreferenceChange(MarksHeightKey.self) { listHeight = $0 }
            }
        }
        .font(.system(size: 11))
        .controlSize(.small)
        .disabled(model.marksUnreadable)
        // Without it the first button has focus on opening, and a stray Space would set a mark.
        .background(FocusReset())
        .padding(12)
        .frame(width: 320)
    }

    private static func help(_ kind: HoldKind) -> String {
        switch kind {
        case .easingOff: return "From now on you use Claude less, to stay under the weekly limit"
        case .onlySparingly: return "From now on you hardly use Claude, to stay under the weekly limit"
        case .backToNormal: return "Ends it now. Otherwise the weekly reset does."
        }
    }

    /// "Sat 7 Nov, 09:00  Weekly reset" and a line: what ended the week of the marks below it.
    private func resetRow(_ at: Date, account: String?) -> some View {
        HStack(spacing: 6) {
            Text(Self.time.string(from: at)).monospacedDigit().frame(width: 108, alignment: .leading)
            Text(["Weekly reset", account].compactMap { $0 }.joined(separator: " · ")).lineLimit(1).truncationMode(.tail).layoutPriority(1)
            Rectangle().fill(Color.primary.opacity(0.2)).frame(height: 1).accessibilityHidden(true)
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func row(_ m: Mark) -> some View {
        let info = model.markInfo(m)
        let details = [info.percent.map { "\(Int($0.rounded()))%" }, info.endsNothing ? "ends nothing" : nil, info.account].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.time.string(from: m.at)).foregroundStyle(.secondary).monospacedDigit().frame(width: 108, alignment: .leading)
                Text(m.kind.name)
                Text(details.joined(separator: " · ")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Button("Edit") { draft = m }.buttonStyle(.link)
                    .accessibilityLabel("Edit \(m.kind.name), \(Self.time.string(from: m.at))")
            }
            if let note = m.note {
                Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.leading, 114)
            }
        }
    }

    /// The mark being edited: what, when, a note.
    @ViewBuilder private var form: some View {
        if let d = draft {
            let saved = model.marks.all.contains { $0.id == d.id }
            VStack(alignment: .leading, spacing: 6) {
                ModeSwitch(mode: Binding(get: { d.kind.rawValue }, set: { draft?.kind = HoldKind(rawValue: $0) ?? d.kind }),
                           options: HoldKind.allCases.map { ($0.rawValue, $0.name) })
                DatePicker("Time", selection: Binding(get: { d.at }, set: { draft?.at = $0 }), in: ...Date())
                    .datePickerStyle(.stepperField)
                    .environment(\.locale, Locale(identifier: "en_GB"))
                TextField("Note", text: Binding(get: { d.note ?? "" }, set: { draft?.note = $0 }), prompt: Text("Note (optional)"))
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 6) {
                    if saved {
                        Button("Delete", role: .destructive) { if model.removeMark(d.id) { draft = nil } }
                    }
                    Spacer()
                    Button("Cancel") { draft = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") { if model.putMark(d) { draft = nil } }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
        }
    }

    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = HumanTime.en; f.dateFormat = "EEE d MMM, HH:mm"; return f
    }()
}

private struct MarksHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
