import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var model: Model
    @State private var month = Date()
    private static let title: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "ko_KR"); f.dateFormat = "yyyy년 M월"; return f
    }()
    /// 일요일부터 시작하는 주 단위 날짜들. 앞뒤 달의 날짜로 주를 채운다.
    private var weeks: [[String]] {
        let cal = Calendar(identifier: .gregorian)
        guard let span = cal.dateInterval(of: .month, for: month),
              let count = cal.range(of: .day, in: .month, for: month)?.count else { return [] }
        let lead = cal.component(.weekday, from: span.start) - 1
        return (0..<((lead + count + 6) / 7)).map { w in
            (0..<7).compactMap { d in cal.date(byAdding: .day, value: w * 7 + d - lead, to: span.start).map(Day.formatter.string) }
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                HStack {
                    Text(Self.title.string(from: month)).font(.headline)
                    Spacer()
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("이전 달")
                    Button("이번 달") { month = Date() }
                    Button { move(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("다음 달")
                }
                HStack(spacing: 6) {
                    ForEach(Array("일월화수목금토"), id: \.self) { d in
                        Text(String(d)).font(.caption).frame(maxWidth: .infinity).foregroundStyle(d == "일" ? .red : .secondary)
                    }
                }
                let inMonth = String(Day.formatter.string(from: month).prefix(7))
                VStack(spacing: 6) {
                    ForEach(weeks, id: \.first) { week in
                        HStack(spacing: 6) { ForEach(week, id: \.self) { DayCell(day: $0, dimmed: !$0.hasPrefix(inMonth)) } }
                    }
                }
            }
            Undated().frame(width: 210)
        }
    }
    func move(_ n: Int) { withAnimation(spring) { month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month } }
}

struct DayCell: View {
    @EnvironmentObject var model: Model
    let day: String, dimmed: Bool
    @State private var open = false
    @State private var over = false
    var body: some View {
        let tasks: [BoardTask] = model.board.scheduled(on: day)
        let fill: Color = over ? accent.opacity(0.15) : Color(nsColor: .controlBackgroundColor)
        VStack(alignment: .leading, spacing: 3) {
            DayHeader(day: day, off: model.board.days.first { $0.date == day })
            ForEach(model.board.events.filter { $0.covers(day) }) { Chip(text: $0.title, color: pink, fill: pink.opacity(0.14)) }
            ForEach(tasks.prefix(3)) { t in
                let color: Color = t.doneOn != nil ? Color.secondary : t.priority == .now ? Color.red : Color.primary
                Chip(text: (t.time.map { $0 + " " } ?? "") + t.title, color: color, fill: Color.primary.opacity(0.06))
                    .strikethrough(t.doneOn != nil).draggable(t.id).help(t.title)
            }
            if tasks.count > 3 { Text("외 \(tasks.count - 3)개").font(.caption2).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .padding(5).frame(maxWidth: .infinity, minHeight: 70, maxHeight: .infinity, alignment: .topLeading).clipped()
        .background(fill, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08)))
        .opacity(dimmed ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture { open = true }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { open = true }
        .popover(isPresented: $open) { DayDetail(day: day) }
        .dropDestination(for: String.self) { items, _ in
            items.forEach { model.schedule($0, on: day) }
            return !items.isEmpty
        } isTargeted: { over = $0 }
    }
}

struct Chip: View {
    let text: String, color: Color, fill: Color
    var body: some View {
        Text(text).font(.caption).lineLimit(1).foregroundStyle(color)
            .padding(.horizontal, 5).padding(.vertical, 1).frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 4))
    }
}

struct DayHeader: View {
    @EnvironmentObject var model: Model
    let day: String, off: DayOff?
    var body: some View {
        let isToday: Bool = day == model.today
        let rest: Bool = off?.kind == .holiday || off?.kind == .off
        let number: Color = isToday ? Color.white : (rest || Day.isWeekend(day)) ? Color.red : Color.primary
        let dailies: [Daily] = model.board.dailies.filter { model.board.applies($0, on: day) && $0.createdOn <= day }
        let done: Int = dailies.filter { $0.isDone(on: day) }.count
        let tally: Color = done == dailies.count ? Color.green : day < model.today ? Color.red : Color.secondary
        HStack(spacing: 4) {
            Text(String(Int(day.suffix(2)) ?? 0)).fontWeight(isToday ? .bold : .regular).foregroundStyle(number)
                .frame(width: 22, height: 22).background(isToday ? pink : Color.clear, in: Circle()).fixedSize()
            if let off { Text(off.short).font(.caption2).foregroundStyle(rest ? Color.red : Color.orange).lineLimit(1) }
            Spacer(minLength: 0)
            if day <= model.today && !dailies.isEmpty {
                Text("\(done)/\(dailies.count)").font(.caption2).foregroundStyle(tally).fixedSize().help("매일 할 일")
            }
        }
    }
}

/// 그날 근무가 어떤지 고른다. 반차, 늦은 출근, 조퇴는 시각도 고친다.
struct WorkdayPicker: View {
    @EnvironmentObject var model: Model
    let day: String
    var body: some View {
        let off: DayOff? = model.board.days.first { $0.date == day }
        HStack {
            Picker("근무", selection: Binding(get: { off?.kind }, set: { kind in
                model.update { b in
                    let name = b.days.first { $0.date == day }?.name ?? ""
                    b.days.removeAll { $0.date == day }
                    if let kind { b.setDay(DayOff(date: day, kind: kind, name: kind == .holiday ? name : "", time: kind.defaultTime)) }
                }
            })) {
                Text("근무").tag(DayKind?.none)
                ForEach(DayKind.allCases) { Text($0.label).tag(DayKind?.some($0)) }
            }.labelsHidden().fixedSize()
            if let off, let time = off.time {
                DatePicker(off.kind.startsLate ? "출근" : "퇴근", selection: Binding(get: { DailyEditor.clock.date(from: time) ?? Date() }, set: { v in
                    model.update { b in if let i = b.days.firstIndex(where: { $0.date == day }) { b.days[i].time = DailyEditor.clock.string(from: v) } }
                }), displayedComponents: .hourAndMinute).fixedSize()
            }
            Spacer()
        }
    }
}

struct DayDetail: View {
    @EnvironmentObject var model: Model
    let day: String
    var body: some View {
        let board = model.board
        let dailies: [Daily] = board.sortedDailies().filter { board.applies($0, on: day) && $0.createdOn <= day }
        VStack(alignment: .leading, spacing: 12) {
            Text(([Day.short(day)] + board.dayLabels(day)).joined(separator: ", ")).font(.headline)
            WorkdayPicker(day: day)
            AddField(prompt: "이날 일정 추가") { t in model.update { $0.tasks.append(BoardTask(title: t, due: day)) } }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(board.scheduled(on: day)) { t in
                        HStack(alignment: .top) {
                            Check(on: t.doneOn != nil, label: t.title) { model.edit(t.id) { $0.doneOn = $0.doneOn == nil ? Day.today : nil } }
                            if let time = t.time { Text(time).monospacedDigit().foregroundStyle(.secondary) }
                            Text(t.title).strikethrough(t.doneOn != nil).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            EditButton(task: t)
                        }
                    }
                    if !dailies.isEmpty {
                        Text("매일 할 일").font(.subheadline.bold()).padding(.top, 4)
                        ForEach(dailies) { d in
                            HStack {
                                if day <= model.today { Check(on: d.isDone(on: day), label: d.title) { model.toggle(d.id, day) } }
                                if let time = d.time { Text(time).monospacedDigit().foregroundStyle(.secondary) }
                                Text(d.title)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 260)
        }
        .padding(18).frame(width: 360).popoverPanel()
    }
}

struct BriefCard: View {
    @EnvironmentObject var model: Model
    @AppStorage("briefOpen") private var open = true
    @State private var shown = false
    static let figure = try! Regex("[0-9][0-9,.]*(명|건|회|%)")
    var body: some View {
        if let b = model.board.brief {
            let stale: Bool = b.date != model.today
            let lines: [String] = b.text.components(separatedBy: "\n")
            DisclosureGroup(isExpanded: Binding(get: { open }, set: { v in withAnimation(spring) { open = v } })) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        // 줄이 위에서부터 차례로 떠오른다.
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            Text(Self.render(line)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 12)
                                .animation(spring.delay(Double(i) * 0.05), value: shown)
                        }
                    }.padding(.top, 6)
                }
                .frame(maxHeight: 210)
                .onAppear { shown = true }.onDisappear { shown = false }
                .onChange(of: b.text) { _, _ in
                    shown = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { shown = true }
                }
            } label: {
                HStack {
                    Header(symbol: "chart.bar.fill", color: accent, title: "브리핑")
                    Text(stale ? "\(Day.short(b.date)) 것입니다" : Day.short(b.date)).foregroundStyle(stale ? Color.red : Color.secondary)
                }
            }.card()
        }
    }
    /// 굵은 글씨를 살리고, 단위가 붙은 숫자를 파랗고 굵게 보인다.
    static func render(_ s: String) -> AttributedString {
        var text = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        let plain = String(text.characters)
        for m in plain.matches(of: figure) {
            guard let lo = AttributedString.Index(m.range.lowerBound, within: text), let hi = AttributedString.Index(m.range.upperBound, within: text) else { continue }
            text[lo..<hi].foregroundColor = accent
            text[lo..<hi].font = .body.bold()
        }
        return text
    }
}

struct Undated: View {
    @EnvironmentObject var model: Model
    @State private var over = false
    var body: some View {
        let tasks = Priority.allCases.flatMap { p in model.board.tasks.filter { $0.priority == p && $0.due == nil && $0.doneOn == nil } }
        VStack(alignment: .leading, spacing: 10) {
            Header(symbol: "tray.fill", color: accent, title: "날짜 없는 업무", count: tasks.count)
            ScrollView { LazyVStack(spacing: 6) {
                ForEach(tasks) { t in
                    HStack(alignment: .top) {
                        Text(t.title).font(.callout).foregroundStyle(t.priority == .now ? .red : .primary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        EditButton(task: t)
                    }.card().draggable(t.id)
                }
            } }
        }
        .padding(12).frame(maxHeight: .infinity, alignment: .top)
        .background(over ? accent.opacity(0.12) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .dropDestination(for: String.self) { items, _ in
            items.forEach { model.schedule($0, on: nil) }
            return !items.isEmpty
        } isTargeted: { over = $0 }
    }
}

struct SuggestionPane: View {
    @EnvironmentObject var model: Model
    var body: some View {
        let items = model.suggestions
        Header(symbol: "lightbulb.fill", color: pink, title: "클로드의 제안", count: items.count)
        if items.isEmpty { Text("제안이 없습니다").foregroundStyle(.secondary) }
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(items) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                        Text(s.reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            if let l = model.session(s.sessionId)?.link { Button("세션 열기") { NSWorkspace.shared.open(l) } }
                            Spacer()
                            Button("넘기기") { model.update { $0.settle(s, accept: false) } }.accessibilityLabel(s.title + " 넘기기")
                            Button("받기") { model.update { $0.settle(s, accept: true) } }.buttonStyle(.borderedProminent).accessibilityLabel(s.title + " 받기")
                        }.controlSize(.small)
                    }.card().lift().transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
        }
    }
}
