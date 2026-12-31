import Foundation

enum Priority: String, Codable, CaseIterable, Identifiable {
    case now, next, later
    var id: String { rawValue }
    var label: String { switch self { case .now: "급함"; case .next: "보통"; case .later: "나중" } }
}

struct BoardTask: Codable, Identifiable, Equatable {
    var id = newID()
    var title: String
    var priority: Priority = .next
    var due: String?
    var time: String?
    var note = ""
    var sessionId: String?
    /// 이 업무가 딸린 위 업무의 id. 한 단계만 둔다.
    var parent: String?
    /// 업무가 아니라 해 두면 내가 편한 정리. 일일 보고에서 빠진다.
    var personal: Bool?
    var doneOn: String?
    var createdOn = Day.today
}

enum DayKind: String, Codable, CaseIterable, Identifiable {
    case off, holiday, am, pm, late, early
    var id: String { rawValue }
    var label: String {
        switch self { case .off: "쉬는 날"; case .holiday: "빨간날"; case .am: "오전 반차"; case .pm: "오후 반차"; case .late: "늦은 출근"; case .early: "조퇴" }
    }
    /// 출근하거나 퇴근하는 시각의 기본값. 하루를 다 쉬는 종류는 없다.
    var defaultTime: String? {
        switch self { case .off, .holiday: nil; case .am: "14:00"; case .pm: "13:00"; case .late: "10:00"; case .early: "15:00" }
    }
    /// 시각이 출근 시각인지. 아니면 퇴근 시각이다.
    var startsLate: Bool { self == .am || self == .late }
}

struct DayOff: Codable, Identifiable, Equatable {
    var date: String
    var kind: DayKind
    var name = ""
    var time: String?
    var id: String { date }
    var short: String { name.isEmpty ? kind.label : name }
    var label: String {
        ([kind.label] + (time.map { [$0 + (kind.startsLate ? " 출근" : " 퇴근")] } ?? []) + (name.isEmpty ? [] : [name])).joined(separator: " ")
    }
}

struct Brief: Codable, Equatable { var date: String; var text: String }

struct EventRun: Codable, Identifiable, Equatable {
    var id = newID()
    var title: String
    var start: String
    var end: String
    func covers(_ day: String) -> Bool { start <= day && day <= end }
}

/// 매일 할 일. 완료는 날짜로 남기므로 자정이 지나면 저절로 다시 뜬다.
struct Daily: Codable, Identifiable, Equatable {
    var id = newID()
    var title: String
    /// 시작 시각 HH:mm. 없으면 하루 중 아무 때나.
    var time: String?
    var weekdaysOnly = true
    var eventOnly = false
    var link: String?
    var createdOn = Day.today
    var doneDates: [String] = []

    func isDone(on day: String) -> Bool { doneDates.contains(day) }
}

/// 제안. id 가 같으면 한 번 넘긴 뒤 다시 뜨지 않는다.
struct Suggestion: Codable, Identifiable, Equatable {
    var id = newID()
    var title: String
    var reason: String
    var sessionId: String?
}

struct Board: Codable, Equatable {
    var tasks: [BoardTask] = []
    var dailies: [Daily] = []
    var days: [DayOff] = []
    var events: [EventRun] = []
    /// 클로드가 이유와 함께 넣은 제안.
    var suggestions: [Suggestion] = []
    /// 넘긴 제안의 id.
    var dismissed: [String] = []
    /// 클로드가 올린 수치와 어제 변화 요약.
    var brief: Brief?

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = try c.decodeIfPresent([BoardTask].self, forKey: .tasks) ?? []
        dailies = try c.decodeIfPresent([Daily].self, forKey: .dailies) ?? []
        days = try c.decodeIfPresent([DayOff].self, forKey: .days) ?? []
        events = try c.decodeIfPresent([EventRun].self, forKey: .events) ?? []
        suggestions = try c.decodeIfPresent([Suggestion].self, forKey: .suggestions) ?? []
        dismissed = try c.decodeIfPresent([String].self, forKey: .dismissed) ?? []
        brief = try c.decodeIfPresent(Brief.self, forKey: .brief)
    }

    func children(of id: String) -> [BoardTask] { tasks.filter { $0.parent == id && $0.doneOn == nil } }
    /// 칸에 바로 보이는 업무인지. 위 업무가 지워졌으면 다시 바로 보인다.
    func isTop(_ t: BoardTask) -> Bool { t.parent == nil || !tasks.contains { $0.id == t.parent && $0.doneOn == nil } }
    func scheduled(on day: String) -> [BoardTask] {
        tasks.filter { $0.due == day }.sorted { ($0.time ?? "99") < ($1.time ?? "99") }
    }

    /// 넣어 둔 제안에, 답을 기다리는 세션과 열린 PR 에서 나온 제안을 더한다. 이미 업무에 있으면 빼고, 질문이 바뀌면 다시 낸다.
    func allSuggestions(_ sessions: [Session]) -> [Suggestion] {
        var out = suggestions
        for s in sessions where !s.archived && !tasks.contains(where: { $0.sessionId == s.id }) {
            if s.state == .waiting {
                out.append(Suggestion(id: "wait:\(s.id):\(s.detail)", title: "답하기: \(s.title)", reason: s.detail.isEmpty ? "답을 기다리는 세션" : s.detail, sessionId: s.id))
            } else if s.state == .openPR {
                for pr in s.pullRequests where !tasks.contains(where: { $0.title.contains("#\(pr.number)") }) {
                    out.append(Suggestion(id: "pr:\(pr.number)", title: "#\(pr.number) PR 마무리", reason: "\(s.title) 세션의 PR 이 열려 있습니다", sessionId: s.id))
                }
            }
        }
        return out.filter { !dismissed.contains($0.id) }
    }
    mutating func settle(_ s: Suggestion, accept: Bool) {
        suggestions.removeAll { $0.id == s.id }
        if accept { tasks.append(BoardTask(title: s.title, note: s.reason, sessionId: s.sessionId)) } else { dismissed.append(s.id) }
    }

    /// 쉬는 날과 빨간날에는 모두 쉰다. 반차, 늦은 출근, 조퇴에는 자리에 없는 시간의 일만 쉰다.
    func applies(_ d: Daily, on day: String) -> Bool {
        if day < d.createdOn { return false }
        if d.weekdaysOnly && Day.isWeekend(day) { return false }
        if d.eventOnly && !events.contains(where: { $0.covers(day) }) { return false }
        guard let off = days.first(where: { $0.date == day }) else { return true }
        guard let cut = off.time ?? off.kind.defaultTime else { return false }
        guard let time = d.time else { return true }
        return off.kind.startsLate ? time >= cut : time < cut
    }
    /// 오늘 전에 하지 않고 지나간 날들.
    func missed(_ d: Daily, today: String = Day.today) -> [String] {
        var out: [String] = [], day = d.createdOn
        while day < today {
            if applies(d, on: day) && !d.isDone(on: day) { out.append(day) }
            guard let next = Day.next(day) else { break }
            day = next
        }
        return out
    }
    func sortedDailies() -> [Daily] {
        dailies.enumerated().sorted { ($0.element.time ?? "99", $0.offset) < ($1.element.time ?? "99", $1.offset) }.map(\.element)
    }
    /// 오늘이 어떤 날인지. 쉬는 날 이름과 진행 중인 이벤트.
    func dayLabels(_ day: String) -> [String] {
        days.filter { $0.date == day }.map(\.label) + events.filter { $0.covers(day) }.map(\.title)
    }
    mutating func setDay(_ d: DayOff) {
        days.removeAll { $0.date == d.date }
        days.append(d)
        days.sort { $0.date < $1.date }
    }
    var openDailyCount: Int {
        dailies.reduce(0) { $0 + missed($1).count + (applies($1, on: Day.today) && !$1.isDone(on: Day.today) ? 1 : 0) }
    }
}

func newID() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

enum Day {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static var today: String { formatter.string(from: Date()) }
    static func next(_ d: String) -> String? {
        formatter.date(from: d).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }.map(formatter.string)
    }
    static func isWeekend(_ d: String) -> Bool { formatter.date(from: d).map(Calendar.current.isDateInWeekend) ?? false }
    /// 자릿수까지 맞는 실제 날짜만 통과시킨다. 날짜를 글자로 견주기 때문이다.
    static func checked(_ d: String) throws -> String {
        guard let date = formatter.date(from: d), formatter.string(from: date) == d else { throw Failure("날짜는 YYYY-MM-DD 로 적습니다: \(d)") }
        return d
    }
    static var clock: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func short(_ d: String) -> String {
        let p = d.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? "\(p[1])/\(p[2])" : d
    }
}

struct Failure: LocalizedError { let errorDescription: String?; init(_ m: String) { errorDescription = m } }

/// 화면과 명령줄이 같은 파일을 쓴다. 고칠 때마다 잠그고 다시 읽어 서로의 변경을 덮지 않는다.
enum BoardFile {
    static let dir = ProcessInfo.processInfo.environment["SESSION_BOARD_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SessionBoard")
    static let url = dir.appendingPathComponent("board.json")

    static func load() throws -> Board {
        guard FileManager.default.fileExists(atPath: url.path) else { return Board() }
        return try JSONDecoder().decode(Board.self, from: Data(contentsOf: url))
    }

    @discardableResult
    static func update(_ change: (inout Board) throws -> Void) throws -> Board {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0, flock(fd, LOCK_EX) == 0 else { throw Failure("저장 파일을 잠그지 못했습니다") }
        defer { close(fd) }
        var board = try load()
        try change(&board)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(board).write(to: url, options: .atomic)
        return board
    }
}

/// 업무마감보고의 「내일 확인할 업무」 목록.
enum Report {
    static func latest() throws -> (name: String, items: [String]) {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let names = try FileManager.default.contentsOfDirectory(atPath: desktop.path)
            .map(\.precomposedStringWithCanonicalMapping)
            .filter { $0.hasPrefix("업무마감보고-") && $0.hasSuffix(".md") }.sorted()
        guard let name = names.last else { throw Failure("데스크탑에 업무마감보고 파일이 없습니다") }
        let text = try String(contentsOf: desktop.appendingPathComponent(name), encoding: .utf8)
        return (name, parse(text))
    }
    static func parse(_ text: String) -> [String] {
        var inside = false, out: [String] = []
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("## ") { inside = line.contains("내일") } else if inside,
                let r = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                out.append(String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces))
            }
        }
        return out
    }
    /// 이미 있는 제목(완료 포함)은 건너뛴다. 넣은 개수를 돌려준다.
    static func add(_ items: [String], to board: inout Board) -> Int {
        var added = 0
        for item in items where !board.tasks.contains(where: { $0.title == item }) {
            board.tasks.append(BoardTask(title: item))
            added += 1
        }
        return added
    }
}
