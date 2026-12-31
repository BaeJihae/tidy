import SwiftUI

let accent = Color(red: 0.19, green: 0.51, blue: 0.96)
let pink = Color(red: 1.0, green: 0.36, blue: 0.56)
let spring = Animation.spring(response: 0.35, dampingFraction: 0.82)

/// 색 바탕의 둥근 아이콘과 제목.
struct Header: View {
    let symbol: String, color: Color, title: String
    var count: Int?
    var body: some View {
        HStack(spacing: 8) {
            Icon(symbol: symbol, color: color)
            Text(title).font(.headline)
            if let count { Text("\(count)").foregroundStyle(.secondary).contentTransition(.numericText()) }
        }
    }
}

/// Codex 로 그린 그림 아이콘. 그림이 없으면 기본 기호를 색 바탕에 얹는다. 나타날 때 튀어나오고 마우스를 올리면 흔들린다.
struct Icon: View {
    let symbol: String, color: Color
    var size: CGFloat = 32
    @State private var hover = false
    @State private var shown = false
    static let files = [
        "sun.max.fill": "sun", "chart.bar.fill": "chart", "flame.fill": "flame", "bolt.fill": "bolt", "moon.fill": "moon",
        "hand.raised.fill": "hand", "gearshape.fill": "gear", "arrow.triangle.pull": "rocket", "tray.fill": "tray",
        "archivebox.fill": "archive", "lightbulb.fill": "bulb", "calendar": "calendar", "bell.fill": "bell",
    ]
    static var cache: [String: NSImage] = [:]
    static func image(_ symbol: String) -> NSImage? {
        guard let name = files[symbol] else { return nil }
        if let hit = cache[name] { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "icons"), let image = NSImage(contentsOf: url) else { return nil }
        cache[name] = image
        return image
    }
    var body: some View {
        Group {
            if let image = Self.image(symbol) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(color)
                    .frame(width: size, height: size).background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            }
        }
        .scaleEffect(shown ? (hover ? 1.2 : 1) : 0.4).rotationEffect(.degrees(hover ? -10 : 0))
        .animation(.spring(response: 0.3, dampingFraction: 0.45), value: hover)
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: shown)
        .onHover { hover = $0 }.onAppear { shown = true }
    }
}

/// 누르면 쏙 들어갔다 튀어나온다.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.45), value: configuration.isPressed)
    }
}

/// 오늘 매일 할 일을 얼마나 했는지. 다 하면 축하한다.
struct DailyProgress: View {
    @EnvironmentObject var model: Model
    var body: some View {
        let todays: [Daily] = model.board.dailies.filter { model.board.applies($0, on: model.today) }
        let done: Int = todays.filter { $0.isDone(on: model.today) }.count
        let part: CGFloat = todays.isEmpty ? 0 : CGFloat(done) / CGFloat(todays.count)
        if !todays.isEmpty {
            HStack(spacing: 8) {
                Capsule().fill(Color.primary.opacity(0.08)).frame(width: 140, height: 8).overlay(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [pink, accent], startPoint: .leading, endPoint: .trailing)).frame(width: 140 * part)
                }
                Text("\(done)/\(todays.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary).contentTransition(.numericText())
                if done == todays.count {
                    Label("오늘 할 일 끝", systemImage: "sparkles").font(.caption.bold()).foregroundStyle(pink)
                        .symbolEffect(.bounce, options: .repeat(3), value: done).transition(.scale.combined(with: .opacity))
                }
            }
        }
    }
}

/// 마우스를 올리면 살짝 떠오른다.
struct Lift: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content.scaleEffect(hover ? 1.015 : 1).shadow(color: .black.opacity(hover ? 0.10 : 0), radius: 10, y: 4)
            .animation(spring, value: hover).onHover { hover = $0 }
    }
}
extension Priority {
    var symbol: String { switch self { case .now: "flame.fill"; case .next: "bolt.fill"; case .later: "moon.fill" } }
    var color: Color { switch self { case .now: pink; case .next: accent; case .later: .gray } }
}
extension SessionState {
    var symbol: String { switch self { case .waiting: "hand.raised.fill"; case .working: "gearshape.fill"; case .openPR: "arrow.triangle.pull"; case .rest: "tray.fill" } }
}
extension View {
    /// 팝오버의 비치는 바탕 대신 불투명한 창 색을 쓴다.
    func popoverPanel() -> some View { background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea()) }
    func lift() -> some View { modifier(Lift()) }
    func card() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }
}
extension SessionState {
    var color: Color { switch self { case .waiting: pink; case .working: .green; case .openPR: .blue; case .rest: .secondary } }
}

struct RootView: View {
    @EnvironmentObject var model: Model
    @State private var editingDays = false
    @AppStorage("calendar") private var calendar = false
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Icon(symbol: "calendar", color: accent, size: 36)
                    Text(Date(), format: .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR")))
                        .font(.title2.bold()).id(model.today)
                    Text(model.board.dayLabels(model.today).joined(separator: ", ")).fontWeight(.semibold).foregroundStyle(pink)
                    if let e = model.syncError {
                        Text("노션 반영 실패: \(e)").font(.caption).foregroundStyle(.red).lineLimit(1).help(e)
                    } else if let n = model.syncNote { Text(n).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Picker("화면", selection: $calendar) { Text("오늘").tag(false); Text("달력").tag(true) }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Button("쉬는 날, 이벤트") { editingDays = true }
                        .popover(isPresented: $editingDays) { DaysEditor() }
                    Button("마감 보고에서 가져오기") { model.importReport() }
                }
                if let e = model.error { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                if calendar { CalendarView().transition(.move(edge: .trailing).combined(with: .opacity)) } else {
                    BriefCard()
                    DailySection()
                    HStack(alignment: .top, spacing: 14) { ForEach(Priority.allCases) { Column(priority: $0) } }
                    DoneSection()
                }
            }
            .padding(24).animation(spring, value: calendar)
            Divider()
            SessionPane().frame(width: 360)
        }
        .tint(accent).fontDesign(.rounded).background(Color.primary.opacity(0.035))
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("확인") {}
        }
    }
}

struct AddField: View {
    let prompt: String
    let add: (String) -> Void
    @State private var text = ""
    var body: some View {
        TextField(prompt, text: $text).textFieldStyle(.roundedBorder).onSubmit {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { add(t); text = "" }
        }
    }
}

struct Check: View {
    let on: Bool, label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? accent : .secondary)
                .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on)
        }.buttonStyle(Press()).accessibilityLabel(label + (on ? " 완료 취소" : " 완료"))
    }
}

struct DailySection: View {
    @EnvironmentObject var model: Model
    @State private var showAll = false
    var body: some View {
        let rows = model.board.sortedDailies().filter {
            showAll || model.board.applies($0, on: model.today) || !model.board.missed($0, today: model.today).isEmpty
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Header(symbol: "sun.max.fill", color: pink, title: "매일 할 일")
                DailyProgress()
                Spacer()
                Toggle("오늘 쉬는 일도 보기", isOn: $showAll).toggleStyle(.checkbox).font(.caption)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 28)], alignment: .leading, spacing: 8) {
                ForEach(rows) { DailyRow(daily: $0) }
            }
            AddField(prompt: "매일 할 일 추가") { t in model.update { $0.dailies.append(Daily(title: t)) } }
        }
        .card()
    }
}

struct DailyRow: View {
    @EnvironmentObject var model: Model
    let daily: Daily
    @State private var editing = false
    var body: some View {
        let done = daily.isDone(on: model.today)
        let applies = model.board.applies(daily, on: model.today)
        let missed = model.board.missed(daily, today: model.today)
        HStack(spacing: 8) {
            if applies { Check(on: done, label: daily.title) { toggle(model.today) } } else {
                Text("쉼").font(.caption).foregroundStyle(.secondary)
            }
            if let time = daily.time {
                Text(time).monospacedDigit().foregroundStyle(applies && !done && time <= model.clock ? .red : .secondary)
            }
            Text(daily.title).strikethrough(done).foregroundStyle(done || !applies ? .secondary : .primary).lineLimit(1).help(daily.title)
            Spacer(minLength: 4)
            if !missed.isEmpty {
                Menu("밀린 날 \(missed.count)") {
                    ForEach(missed.reversed(), id: \.self) { day in Button("\(Day.short(day)) 완료로 표시") { toggle(day) } }
                }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(.red).font(.caption)
            }
            if let url = daily.link.flatMap(URL.init) {
                Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square").frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel(daily.title + " 열기")
            }
            Button { editing = true } label: { Image(systemName: "ellipsis").frame(width: 26, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(daily.title + " 수정")
                .popover(isPresented: $editing) { DailyEditor(draft: daily, close: { editing = false }) }
        }
        .contentShape(Rectangle()).onTapGesture(count: 2) { editing = true }
    }
    func toggle(_ day: String) { model.toggle(daily.id, day) }
}

struct DailyEditor: View {
    @EnvironmentObject var model: Model
    @State var draft: Daily
    let close: () -> Void
    @State private var confirming = false
    static let clock: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f
    }()
    var body: some View {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = (draft.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let badLink = !link.isEmpty && !["http", "https", "file"].contains(URL(string: link)?.scheme ?? "")
        Form {
            TextField("할 일", text: $draft.title)
            Toggle("시각", isOn: Binding(get: { draft.time != nil }, set: { draft.time = $0 ? "09:00" : nil }))
            if let time = draft.time {
                DatePicker("시작", selection: Binding(get: { Self.clock.date(from: time) ?? Date() }, set: { draft.time = Self.clock.string(from: $0) }), displayedComponents: .hourAndMinute)
            }
            Toggle("평일만", isOn: $draft.weekdaysOnly)
            Toggle("이벤트 있는 날만", isOn: $draft.eventOnly)
            TextField("열 주소", text: Binding(get: { draft.link ?? "" }, set: { draft.link = $0.isEmpty ? nil : $0 }))
            if badLink { Text("https:// 나 file:// 로 시작하는 주소를 넣어 주세요").font(.caption).foregroundStyle(.red) }
            HStack {
                Button("삭제", role: .destructive) { confirming = true }
                Spacer()
                Button("취소", action: close).keyboardShortcut(.cancelAction)
                Button("저장") {
                    draft.title = title
                    draft.link = link.isEmpty ? nil : link
                    model.update { b in
                        guard let i = b.dailies.firstIndex(where: { $0.id == draft.id }) else { return }
                        let dates = b.dailies[i].doneDates
                        b.dailies[i] = draft
                        b.dailies[i].doneDates = dates
                    }
                    close()
                }.keyboardShortcut(.defaultAction).disabled(title.isEmpty || badLink)
            }
        }
        .padding(18).frame(width: 360).popoverPanel()
        .confirmationDialog("이 할 일을 지울까요?", isPresented: $confirming) {
            Button("지우기", role: .destructive) { model.update { b in b.dailies.removeAll { $0.id == draft.id } }; close() }
            Button("취소", role: .cancel) {}
        }
    }
}

struct DaysEditor: View {
    @EnvironmentObject var model: Model
    @State private var date = Date()
    @State private var event = ""
    @State private var start = Date()
    @State private var end = Date()
    var body: some View {
        let eventTitle = event.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 14) {
            Text("쉬는 날").font(.headline)
            HStack {
                DatePicker("날짜", selection: $date, displayedComponents: .date).labelsHidden().fixedSize()
                WorkdayPicker(day: Day.formatter.string(from: date))
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.board.days.filter { $0.date >= model.today }) { d in
                        row(d.date, d.label) { model.update { b in b.days.removeAll { $0.date == d.date } } }
                    }
                }
            }.frame(height: 170)
            Divider()
            Text("이벤트").font(.headline)
            TextField("이벤트 이름", text: $event).textFieldStyle(.roundedBorder)
            HStack {
                DatePicker("시작", selection: $start, displayedComponents: .date).fixedSize()
                DatePicker("끝", selection: $end, in: start..., displayedComponents: .date).fixedSize()
                Button("등록") {
                    model.update { $0.events.append(EventRun(title: eventTitle, start: Day.formatter.string(from: start), end: Day.formatter.string(from: max(start, end)))) }
                    event = ""
                }.disabled(eventTitle.isEmpty)
            }
            ForEach(model.board.events.filter { $0.end >= model.today }) { e in
                row("\(Day.short(e.start)) ~ \(Day.short(e.end))", e.title) { model.update { b in b.events.removeAll { $0.id == e.id } } }
            }
        }
        .padding(18).frame(width: 440).popoverPanel()
    }
    func row(_ when: String, _ label: String, delete: @escaping () -> Void) -> some View {
        HStack {
            Text(when).monospacedDigit().foregroundStyle(.secondary)
            Text(label)
            Spacer()
            Button("삭제", action: delete).controlSize(.small).accessibilityLabel("\(when) \(label) 삭제")
        }
    }
}

struct Column: View {
    @EnvironmentObject var model: Model
    let priority: Priority
    @State private var over = false
    var body: some View {
        let tasks = model.board.tasks.filter { $0.priority == priority && $0.doneOn == nil && model.board.isTop($0) }
        VStack(alignment: .leading, spacing: 10) {
            Header(symbol: priority.symbol, color: priority.color, title: priority.label, count: tasks.count)
            AddField(prompt: "업무 추가") { t in model.update { $0.tasks.append(BoardTask(title: t, priority: priority)) } }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(tasks) { t in
                        DropGap(priority: priority, before: t.id)
                        TaskCard(task: t)
                    }
                    DropGap(priority: priority, before: nil)
                }.padding(.horizontal, 3)
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(over ? accent.opacity(0.12) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .dropDestination(for: String.self) { items, _ in
            items.forEach { model.drop($0, to: priority) }
            return !items.isEmpty
        } isTargeted: { over = $0 }
    }
}

/// 카드 사이의 틈. 여기에 끌어 놓으면 그 자리로 순서가 바뀐다.
struct DropGap: View {
    @EnvironmentObject var model: Model
    let priority: Priority, before: String?
    @State private var over = false
    var body: some View {
        Capsule().fill(over ? accent : Color.clear).frame(height: over ? 5 : 3).frame(maxWidth: .infinity).padding(.vertical, over ? 6 : 3)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in
                items.forEach { model.drop($0, to: priority, before: before) }
                return !items.isEmpty
            } isTargeted: { v in withAnimation(spring) { over = v } }
    }
}

struct TaskMeta: View {
    @EnvironmentObject var model: Model
    let task: BoardTask
    var body: some View {
        if task.personal == true {
            Text("내 정리").font(.caption2.bold()).foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2).background(Color.primary.opacity(0.07), in: Capsule())
        }
        if !task.note.isEmpty { Text(task.note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        if let due = task.due {
            Text(([Day.short(due)] + (task.time.map { [$0] } ?? [])).joined(separator: " ")).font(.caption)
                .foregroundStyle(due <= model.today ? Color.red : Color.secondary)
        }
        if task.sessionId != nil {
            if let s = model.session(task.sessionId) {
                Button { if let l = s.link { NSWorkspace.shared.open(l) } } label: {
                    Label(s.archived ? "보관한 세션" : s.state == .rest ? "세션 열기" : s.state.label, systemImage: "bubble.left")
                }.buttonStyle(.plain).font(.caption).foregroundStyle(s.state.color).help(s.title)
            } else if model.loaded { Text("세션 없음").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct ToolButton: View {
    let symbol: String, label: String
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.caption.bold()).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(Press()).foregroundStyle(disabled ? Color.secondary.opacity(0.35) : accent).disabled(disabled)
            .help(label).accessibilityLabel(label)
    }
}

struct TaskCard: View {
    @EnvironmentObject var model: Model
    let task: BoardTask
    @State private var hover = false
    @State private var nesting = false
    @State private var adding = false
    @State private var editing = false
    var body: some View {
        let kids: [BoardTask] = model.board.children(of: task.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Check(on: false, label: task.title) { model.complete(task.id) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(task.title).fixedSize(horizontal: false, vertical: true)
                    TaskMeta(task: task)
                }
                Spacer(minLength: 0)
                EditButton(task: task)
            }
            ForEach(kids) { ChildRow(task: $0).transition(.move(edge: .top).combined(with: .opacity)) }
            if adding {
                AddField(prompt: "하위 작업 추가") { t in
                    model.update { $0.tasks.append(BoardTask(title: t, priority: task.priority, parent: task.id)) }
                }.padding(.leading, 26)
            }
        }
        .card()
        .overlay {
            if nesting {
                RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(pink, lineWidth: 2.5).overlay(alignment: .bottomTrailing) {
                    Text("하위 작업으로 넣기").font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4).background(pink, in: Capsule()).padding(8)
                }
            }
        }
        // 마우스를 올리면 뜨는 옮기기 버튼. 카드 크기는 그대로 둔다.
        .overlay(alignment: .topTrailing) {
            if hover && !nesting {
                HStack(spacing: 0) {
                    ToolButton(symbol: "plus", label: task.title + " 하위 작업 추가") { withAnimation(spring) { adding.toggle() } }
                }
                .padding(.horizontal, 5).background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                .padding(.trailing, 40).padding(.top, 9)
                .transition(.scale(scale: 0.7, anchor: .trailing).combined(with: .opacity))
            }
        }
        .scaleEffect(nesting ? 1.03 : 1)
        .contextMenu {
            Button(task.personal == true ? "업무로 표시" : "내 정리로 표시 (보고에서 빠짐)") { model.edit(task.id) { $0.personal = task.personal == true ? nil : true } }
        }
        // 두 번 누르면 수정 창이 열린다.
        .onTapGesture(count: 2) { editing = true }
        .popover(isPresented: $editing) { TaskEditor(draft: task, close: { editing = false }) }
        .onHover { v in withAnimation(spring) { hover = v } }
        .transition(.scale(scale: 0.85).combined(with: .opacity))
        .draggable(task.id)
        .dropDestination(for: String.self) { items, _ in
            items.forEach { model.nest($0, under: task.id) }
            return !items.isEmpty
        } isTargeted: { v in withAnimation(spring) { nesting = v } }
    }
}

/// 카드 안의 하위 작업 한 줄. 끌어서 밖으로 꺼내거나 다른 카드로 옮긴다.
struct ChildRow: View {
    @EnvironmentObject var model: Model
    let task: BoardTask
    @State private var hover = false
    @State private var editing = false
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "arrow.turn.down.right").font(.caption.bold()).foregroundStyle(.tertiary).padding(.top, 4)
            Check(on: false, label: task.title) { model.complete(task.id) }
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).font(.callout).fixedSize(horizontal: false, vertical: true)
                TaskMeta(task: task)
            }
            Spacer(minLength: 0)
            if hover { ToolButton(symbol: "arrow.up.left", label: task.title + " 밖으로 꺼내기") { model.edit(task.id) { $0.parent = nil } } }
            EditButton(task: task)
        }
        .padding(.leading, 2).padding(.vertical, 2).contentShape(Rectangle())
        .contextMenu {
            Button(task.personal == true ? "업무로 표시" : "내 정리로 표시 (보고에서 빠짐)") { model.edit(task.id) { $0.personal = task.personal == true ? nil : true } }
        }
        .onTapGesture(count: 2) { editing = true }
        .popover(isPresented: $editing) { TaskEditor(draft: task, close: { editing = false }) }
        .onHover { v in withAnimation(spring) { hover = v } }
        .draggable(task.id)
    }
}

struct EditButton: View {
    let task: BoardTask
    @State private var editing = false
    var body: some View {
        Button { editing = true } label: { Image(systemName: "ellipsis").frame(width: 26, height: 22).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(task.title + " 수정")
            .popover(isPresented: $editing) { TaskEditor(draft: task, close: { editing = false }) }
    }
}

struct TaskEditor: View {
    @EnvironmentObject var model: Model
    @State var draft: BoardTask
    let close: () -> Void
    @State private var confirming = false
    var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        Form {
            TextField("업무", text: $draft.title, axis: .vertical)
            Picker("우선순위", selection: $draft.priority) { ForEach(Priority.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
            Toggle("내 정리 (업무 아님, 일일 보고에서 빠짐)", isOn: Binding(get: { draft.personal == true }, set: { draft.personal = $0 ? true : nil }))
            Toggle("날짜", isOn: Binding(get: { draft.due != nil }, set: { draft.due = $0 ? Day.today : nil; if !$0 { draft.time = nil } }))
            if let due = draft.due {
                DatePicker("언제", selection: Binding(get: { Day.formatter.date(from: due) ?? Date() }, set: { draft.due = Day.formatter.string(from: $0) }), displayedComponents: .date)
                Toggle("시각", isOn: Binding(get: { draft.time != nil }, set: { draft.time = $0 ? "10:00" : nil }))
                if let time = draft.time {
                    DatePicker("몇 시", selection: Binding(get: { DailyEditor.clock.date(from: time) ?? Date() }, set: { draft.time = DailyEditor.clock.string(from: $0) }), displayedComponents: .hourAndMinute)
                }
            }
            Picker("세션", selection: $draft.sessionId) {
                Text("없음").tag(String?.none)
                ForEach(model.sessions.filter { !$0.archived || $0.id == draft.sessionId }) { Text($0.title).tag(String?.some($0.id)) }
            }
            TextField("메모", text: $draft.note, axis: .vertical).lineLimit(3...6)
            HStack {
                Button("삭제", role: .destructive) { confirming = true }
                Spacer()
                Button("취소", action: close).keyboardShortcut(.cancelAction)
                Button("저장") {
                    draft.title = title
                    model.edit(draft.id) { t in let done = t.doneOn; t = draft; t.doneOn = done }
                    close()
                }.keyboardShortcut(.defaultAction).disabled(title.isEmpty)
            }
        }
        .padding(18).frame(width: 380).popoverPanel()
        .confirmationDialog("이 업무를 지울까요?", isPresented: $confirming) {
            Button("지우기", role: .destructive) { model.update { b in b.tasks.removeAll { $0.id == draft.id } }; close() }
            Button("취소", role: .cancel) {}
        }
    }
}

struct DoneSection: View {
    @EnvironmentObject var model: Model
    @State private var open = false
    var body: some View {
        let done = model.board.tasks.filter { $0.doneOn != nil }.sorted { $0.doneOn! > $1.doneOn! }
        if !done.isEmpty {
            DisclosureGroup("오늘 완료 \(done.filter { $0.doneOn == model.today }.count), 전체 \(done.count)", isExpanded: $open) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(done) { t in
                            HStack {
                                Check(on: true, label: t.title) { model.edit(t.id) { $0.doneOn = nil } }
                                Text(t.title).foregroundStyle(.secondary)
                                Spacer()
                                Text(Day.short(t.doneOn!)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.padding(.top, 8)
                }.frame(maxHeight: 150)
            }
        }
    }
}

struct SessionPane: View {
    @EnvironmentObject var model: Model
    @State private var query = ""
    @State private var archived = false
    @State private var suggesting = false
    @State private var only: SessionState?
    @AppStorage("foldedGroups") private var folded = ""
    var body: some View {
        let shown = model.sessions.filter {
            (archived || !$0.archived) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.pullRequests.contains { "#\($0.number)".contains(query) })
        }
        VStack(alignment: .leading, spacing: 14) {
            Picker("목록", selection: $suggesting) {
                Text("세션").tag(false)
                Text("제안 \(model.suggestions.count)").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if suggesting { SuggestionPane() } else {
            TextField("세션 찾기", text: $query).textFieldStyle(.roundedBorder)
            Toggle("보관한 세션도 보기", isOn: $archived).toggleStyle(.checkbox)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    tab("전체", nil, shown.filter { !$0.archived }.count, accent)
                    ForEach(SessionState.allCases, id: \.self) { s in
                        tab(s.label, s, shown.filter { $0.state == s && !$0.archived }.count, s == .rest ? .gray : s.color)
                    }
                }
            }
            if !model.loaded { ProgressView().frame(maxWidth: .infinity) } else if shown.isEmpty { Text("세션이 없습니다").foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(SessionState.allCases.filter { only == nil || only == $0 }, id: \.self) { state in
                        let rows = shown.filter { $0.state == state && !$0.archived }
                        if !rows.isEmpty { group(state.label, state.symbol, state.color, rows) }
                    }
                    let old = shown.filter(\.archived)
                    if !old.isEmpty && only == nil { group("보관", "archivebox.fill", .gray, old) }
                }
            }
            }
        }
        .padding(20).frame(maxHeight: .infinity, alignment: .top)
    }
    func tab(_ label: String, _ state: SessionState?, _ count: Int, _ color: Color) -> some View {
        let on: Bool = only == state
        return Button { withAnimation(spring) { only = state } } label: {
            HStack(spacing: 4) {
                Text(label)
                Text("\(count)").monospacedDigit().opacity(0.75).contentTransition(.numericText())
            }
            .font(.callout.weight(.semibold)).foregroundStyle(on ? Color.white : color)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(on ? color : color.opacity(0.13), in: Capsule())
        }.buttonStyle(Press()).accessibilityLabel("\(label) \(count)개만 보기")
    }
    @ViewBuilder func group(_ label: String, _ symbol: String, _ color: Color, _ rows: [Session]) -> some View {
        let closed: Bool = folded.split(separator: ",").contains(Substring(label))
        Button {
            withAnimation(spring) {
                var set = folded.split(separator: ",").map(String.init)
                if closed { set.removeAll { $0 == label } } else { set.append(label) }
                folded = set.joined(separator: ",")
            }
        } label: {
            HStack {
                Header(symbol: symbol, color: color, title: label, count: rows.count)
                Spacer()
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary).rotationEffect(.degrees(closed ? -90 : 0))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.top, 8).accessibilityLabel(label + (closed ? " 펼치기" : " 접기"))
        if !closed { ForEach(rows) { SessionRow(session: $0) } }
    }
}

struct SessionRow: View {
    @EnvironmentObject var model: Model
    let session: Session
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "ko_KR"); return f
    }()
    var body: some View {
        let linked = model.board.tasks.contains { $0.sessionId == session.id && $0.doneOn == nil }
        VStack(alignment: .leading, spacing: 6) {
            Text(session.title).fontWeight(.medium).lineLimit(2)
            if !session.detail.isEmpty {
                Text(session.detail).font(.caption).lineLimit(3).foregroundStyle(session.state == .waiting && !session.archived ? .primary : .secondary)
            }
            HStack(spacing: 10) {
                Text(Self.relative.localizedString(for: session.lastActivity, relativeTo: Date())).foregroundStyle(.secondary)
                ForEach(session.pullRequests, id: \.number) { pr in
                    if let url = pr.url { Link("#" + String(pr.number), destination: url) }
                }
                Spacer()
                if linked { Text("업무에 있음").foregroundStyle(.secondary) } else {
                    Button("업무로") { model.drop(session.id, to: .next) }.accessibilityLabel(session.title + " 업무로")
                }
                Button("열기") { if let l = session.link { NSWorkspace.shared.open(l) } }.accessibilityLabel(session.title + " 열기")
            }.font(.caption).controlSize(.small)
        }
        .card().lift().transition(.scale(scale: 0.9).combined(with: .opacity))
        .draggable(session.id)
    }
}
