import Foundation

enum CLI {
    static let usage = """
    board list                          매일 할 일, 업무, 답이 필요한 세션을 본다
    board sessions                      보관하지 않은 세션을 모두 본다
    board add <제목> [now|next|later]     업무를 넣는다 (기본 next)
    board move <id> <now|next|later>    우선순위를 바꾼다
    board done <id> [YYYY-MM-DD]        업무나 매일 할 일을 끝낸다 (날짜는 매일 할 일의 밀린 날)
    board undo <id>                     완료를 되돌린다
    board daily <제목> [HH:MM]            매일 할 일을 넣는다 (평일)
    board off <날짜> <종류> [HH:MM] [이름]   off 쉬는 날, holiday 빨간날, am 오전 반차, pm 오후 반차, late 늦은 출근, early 조퇴, none 지우기
    board brief <파일>                    오늘 브리핑(수치, 어제 변화)을 올린다
    board event <제목> <시작> <끝>         이벤트 기간을 등록한다
    board sub <위 업무 id> <제목>          하위 작업을 넣는다
    board link <매일 할 일 id> <주소나 파일 경로>   매일 할 일의 「열기」가 열 곳을 정한다
    board tag <id> <personal|work>      내 정리(업무 아님, 보고에서 빠짐)인지 업무인지 표시한다
    board notion [dry]                  업무를 노션 이슈 트래커에 반영한다 (dry 는 쓰지 않고 할 일만 보여 준다)
    board report <파일> [dry]            일일 보고를 노션 달력의 오늘 칸에 올린다
    board plan <id> <날짜> [HH:MM]        업무의 날짜와 시각을 정한다
    board suggest <제목> <이유> [세션 id]   근거가 있는 업무를 제안한다. 받을지는 사람이 고른다
    board import                        최근 업무마감보고의 내일 할 일을 가져온다
    """
    static let commands: Set<String> = ["list", "sessions", "add", "move", "done", "undo", "daily", "off", "event", "plan", "notion", "report", "tag", "link", "sub", "suggest", "brief", "import", "help"]

    static func run(_ a: [String]) -> Int32 {
        do {
            switch a[0] {
            case "list": try list()
            case "sessions":
                for s in try SessionReader().read() where !s.archived {
                    print("[\(s.state.label)] \(s.title) \(s.pullRequests.map { "#\($0.number)" }.joined(separator: " ")) \(s.id)")
                }
            case "add":
                let t = BoardTask(title: try arg(a, 1), priority: a.count > 2 ? try priority(a[2]) : .next)
                try BoardFile.update { $0.tasks.append(t) }
                print("넣음 \(t.id) \(t.title)")
            case "move":
                let id = try arg(a, 1), p = try priority(arg(a, 2))
                try BoardFile.update { b in
                    guard let i = b.tasks.firstIndex(where: { $0.id == id }) else { throw Failure("없는 id: \(id)") }
                    b.tasks[i].priority = p
                }
                print("옮김 \(id) \(p.label)")
            case "done", "undo":
                let id = try arg(a, 1), day = a.count > 2 ? try Day.checked(a[2]) : Day.today
                try BoardFile.update { b in
                    if let i = b.tasks.firstIndex(where: { $0.id == id }) {
                        b.tasks[i].doneOn = a[0] == "done" ? day : nil
                    } else if let i = b.dailies.firstIndex(where: { $0.id == id }) {
                        b.dailies[i].doneDates.removeAll { $0 == day }
                        if a[0] == "done" { b.dailies[i].doneDates.append(day) }
                    } else { throw Failure("없는 id: \(id)") }
                }
                print(a[0] == "done" ? "완료 \(id)" : "되돌림 \(id)")
            case "daily":
                var d = Daily(title: try arg(a, 1))
                if a.count > 2 {
                    d.time = try clock(a[2])
                }
                try BoardFile.update { $0.dailies.append(d) }
                print("넣음 \(d.id) \(d.title)")
            case "off":
                let date = try Day.checked(arg(a, 1)), kind = try arg(a, 2)
                if kind == "none" { try BoardFile.update { $0.days.removeAll { $0.date == date } } } else {
                    guard let k = DayKind(rawValue: kind) else { throw Failure("off, holiday, am, pm, late, early, none 중 하나입니다: \(kind)") }
                    var rest = Array(a.dropFirst(3)), time = k.defaultTime
                    if k.defaultTime != nil, let first = rest.first, let t = try? clock(first) { time = t; rest.removeFirst() }
                    try BoardFile.update { $0.setDay(DayOff(date: date, kind: k, name: rest.first ?? "", time: time)) }
                }
                print("등록 \(date) \(kind)")
            case "event":
                let e = EventRun(title: try arg(a, 1), start: try Day.checked(arg(a, 2)), end: try Day.checked(arg(a, 3)))
                guard e.start <= e.end else { throw Failure("끝나는 날이 시작하는 날보다 빠릅니다") }
                try BoardFile.update { $0.events.append(e) }
                print("등록 \(e.title)")
            case "brief":
                let text = try String(contentsOfFile: arg(a, 1), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw Failure("빈 브리핑입니다") }
                try BoardFile.update { $0.brief = Brief(date: Day.today, text: text) }
                print("브리핑 올림 \(Day.today)")
            case "notion":
                let dry = a.count > 1 && a[1] == "dry"
                let log = try Notion.sync(dry: dry)
                print(log.isEmpty ? "바뀐 것이 없습니다" : (dry ? "쓰지 않고 본 결과\n" : "") + log.joined(separator: "\n"))
            case "report":
                let text = try String(contentsOfFile: arg(a, 1), encoding: .utf8)
                print(try Notion.uploadReport(text, dry: a.count > 2 && a[2] == "dry"))
            case "tag":
                let id = try arg(a, 1), kind = try arg(a, 2)
                guard ["personal", "work"].contains(kind) else { throw Failure("personal 이나 work 를 적습니다: \(kind)") }
                try BoardFile.update { b in
                    guard let i = b.tasks.firstIndex(where: { $0.id == id }) else { throw Failure("없는 id: \(id)") }
                    b.tasks[i].personal = kind == "personal" ? true : nil
                }
                print("표시 \(id) \(kind)")
            case "link":
                let id = try arg(a, 1), raw = try arg(a, 2)
                let link = raw.hasPrefix("/") ? URL(fileURLWithPath: raw).absoluteString : raw
                guard let scheme = URL(string: link)?.scheme, ["http", "https", "file"].contains(scheme) else { throw Failure("https 주소나 / 로 시작하는 파일 경로를 적습니다") }
                try BoardFile.update { b in
                    guard let i = b.dailies.firstIndex(where: { $0.id == id }) else { throw Failure("없는 매일 할 일 id: \(id)") }
                    b.dailies[i].link = link
                }
                print("연결 \(id) \(link)")
            case "sub":
                let pid = try arg(a, 1), title = try arg(a, 2)
                var made = ""
                try BoardFile.update { b in
                    guard let p = b.tasks.first(where: { $0.id == pid }) else { throw Failure("없는 id: \(pid)") }
                    let t = BoardTask(title: title, priority: p.priority, parent: p.parent ?? p.id)
                    made = t.id
                    b.tasks.append(t)
                }
                print("넣음 \(made) \(title)")
            case "plan":
                let id = try arg(a, 1), day = try Day.checked(arg(a, 2)), time = a.count > 3 ? try clock(a[3]) : nil
                try BoardFile.update { b in
                    guard let i = b.tasks.firstIndex(where: { $0.id == id }) else { throw Failure("없는 id: \(id)") }
                    b.tasks[i].due = day; b.tasks[i].time = time
                }
                print("정함 \(id) \(day)")
            case "suggest":
                let s = Suggestion(title: try arg(a, 1), reason: try arg(a, 2), sessionId: a.count > 3 ? a[3] : nil)
                try BoardFile.update { b in
                    guard !b.suggestions.contains(where: { $0.title == s.title }), !b.tasks.contains(where: { $0.title == s.title }) else { throw Failure("이미 있는 제안이나 업무입니다") }
                    b.suggestions.append(s)
                }
                print("제안 \(s.title)")
            case "import":
                let r = try Report.latest()
                var n = 0
                try BoardFile.update { n = Report.add(r.items, to: &$0) }
                print("\(r.name) 에서 \(n)개 넣음, 전체 \(r.items.count)개")
            case "help": print(usage)
            default: throw Failure("모르는 명령: \(a[0])\n" + usage)
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }

    static func arg(_ a: [String], _ i: Int) throws -> String {
        guard a.count > i, !a[i].trimmingCharacters(in: .whitespaces).isEmpty else { throw Failure(usage) }
        return a[i]
    }
    static func clock(_ s: String) throws -> String {
        guard s.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil else { throw Failure("시각은 09:00 처럼 적습니다: \(s)") }
        return s
    }
    static func priority(_ s: String) throws -> Priority {
        guard let p = Priority(rawValue: s) else { throw Failure("우선순위는 now, next, later 중 하나입니다: \(s)") }
        return p
    }
    static func list() throws {
        let b = try BoardFile.load()
        print("매일 할 일 (\(([Day.today] + b.dayLabels(Day.today)).joined(separator: ", ")))")
        for d in b.sortedDailies() {
            let mark = !b.applies(d, on: Day.today) ? "쉼" : d.isDone(on: Day.today) ? "완료" : "안 함"
            let missed = b.missed(d)
            print("  [\(mark)] \(d.id) \(d.time ?? "     ") \(d.title)" + (missed.isEmpty ? "" : "  밀린 날: " + missed.joined(separator: ", ")))
        }
        for p in Priority.allCases {
            print("\(p.label)")
            for t in b.tasks where t.priority == p && t.doneOn == nil && b.isTop(t) {
                print("  \(t.id) \(t.personal == true ? "[내 정리] " : "")\(t.title)" + (t.due.map { "  날짜 \($0)" } ?? "") + (t.time.map { " \($0)" } ?? "") + (t.note.isEmpty ? "" : "  메모: \(t.note)") + (t.sessionId.map { "  세션 \($0)" } ?? ""))
                for c in b.children(of: t.id) { print("      ㄴ \(c.id) \(c.personal == true ? "[내 정리] " : "")\(c.title)") }
            }
        }
        let sessions = try SessionReader().read()
        print("제안")
        for s in b.allSuggestions(sessions) where !s.id.hasPrefix("wait:") { print("  \(s.title): \(s.reason)") }
        print("답 필요한 세션")
        for s in sessions where !s.archived && s.state == .waiting { print("  \(s.title): \(s.detail)  \(s.id)") }
    }
}
