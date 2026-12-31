import Foundation

/// Tidy의 업무를 노션 이슈 트래커에 한쪽으로 반영하고, 일일 보고를 달력에 올린다.
/// 앱이 만든 줄만 고치고 지운다. 설정 파일(notion-config.json)이 있을 때만 켜진다.
enum Notion {
    struct Config: Codable { var issuesDB: String; var reportDB: String; var person: String; var name: String }
    /// 앱이 노션에 만든 줄. hash 가 달라지면 고친다.
    struct Synced: Codable { var page: String; var hash: String; var done: Bool; var title: String }

    static let configURL = BoardFile.dir.appendingPathComponent("notion-config.json")
    static let stateURL = BoardFile.dir.appendingPathComponent("notion-state.json")
    static var enabled: Bool { FileManager.default.fileExists(atPath: configURL.path) }

    static func config() throws -> Config {
        guard enabled else { throw Failure("노션 설정이 없습니다: \(configURL.path)") }
        return try JSONDecoder().decode(Config.self, from: Data(contentsOf: configURL))
    }
    /// 키는 맥 키체인에서만 읽고 어디에도 적지 않는다.
    static func token() throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "session-board-notion", "-a", "notion", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard p.terminationStatus == 0, !key.isEmpty else { throw Failure("키체인에 노션 키가 없습니다") }
        return key
    }

    static func call(_ method: String, _ path: String, _ body: [String: Any]?, token: String) throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.notion.com/v1/" + path)!)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("2022-06-28", forHTTPHeaderField: "Notion-Version")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let done = DispatchSemaphore(value: 0)
        var result: Result<[String: Any], Error> = .failure(Failure("노션이 답하지 않았습니다"))
        URLSession.shared.dataTask(with: req) { data, response, error in
            defer { done.signal() }
            if let error { result = .failure(error); return }
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            result = (200..<300).contains(code) ? .success(json) : .failure(Failure("노션 \(code): \(json["message"] as? String ?? "")"))
        }.resume()
        done.wait()
        return try result.get()
    }

    static func properties(_ t: BoardTask, parentPage: String?, _ c: Config) -> [String: Any] {
        [
            "제목": ["title": [["text": ["content": t.title]]]],
            "담당자": ["people": [["id": c.person]]],
            "상태": ["status": ["name": t.doneOn == nil ? "할 일" : "완료"]],
            "우선순위": ["select": ["name": t.priority == .now ? "높음" : t.priority == .next ? "보통" : "낮음"]],
            "상위 항목": ["relation": parentPage.map { [["id": $0]] } ?? []],
            "마감일": ["date": t.due.map { ["start": $0] as Any } ?? NSNull()],
        ]
    }

    /// Tidy을 노션에 맞춘다. dry 면 쓰지 않고 할 일만 돌려준다.
    @discardableResult
    static func sync(dry: Bool) throws -> [String] {
        let c = try config()
        let lock = open(BoardFile.dir.appendingPathComponent("notion.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else { throw Failure("노션 반영을 잠그지 못했습니다") }
        defer { close(lock) }
        let board = try BoardFile.load()
        var state = (try? JSONDecoder().decode([String: Synced].self, from: Data(contentsOf: stateURL))) ?? [:]
        func save() throws { try JSONEncoder().encode(state).write(to: stateURL, options: .atomic) }
        let key = dry ? "" : try token()
        var log: [String] = []

        // 「내 정리」는 올리지 않는다. 위 업무를 먼저 만들어야 하위 작업을 연결할 수 있다.
        let wanted = board.tasks.filter { $0.personal != true }
        let gone = state.filter { id, _ in !wanted.contains { $0.id == id } }
        guard gone.count <= 5 || gone.count * 2 <= state.count else { throw Failure("한꺼번에 \(gone.count)줄을 지우려 해서 멈췄습니다. Tidy 파일을 확인해 주세요") }

        for t in wanted.filter({ $0.parent == nil }) + wanted.filter({ $0.parent != nil }) {
            let parentPage = t.parent.flatMap { state[$0]?.page }
            let isDone = t.doneOn != nil
            let hash = [t.title, isDone ? "1" : "0", t.priority.rawValue, t.due ?? "", parentPage ?? ""].joined(separator: "|")
            var props = properties(t, parentPage: parentPage, c)
            if let old = state[t.id] {
                guard old.hash != hash else { continue }
                log.append("고침: \(t.title)" + (isDone && !old.done ? " (완료)" : ""))
                guard !dry else { continue }
                // 열려 있는 동안의 상태(진행 중, 보류)는 노션에서 직접 바꾸므로 덮어쓰지 않는다.
                if old.done == isDone { props["상태"] = nil }
                _ = try call("PATCH", "pages/\(old.page)", ["properties": props], token: key)
                state[t.id] = Synced(page: old.page, hash: hash, done: isDone, title: t.title)
            } else {
                guard !isDone else { continue }
                log.append("새로: " + (t.parent == nil ? "" : "ㄴ ") + t.title)
                guard !dry else { continue }
                let made = try call("POST", "pages", ["parent": ["database_id": c.issuesDB], "properties": props], token: key)
                guard let page = made["id"] as? String else { throw Failure("노션이 새 줄의 id 를 주지 않았습니다") }
                state[t.id] = Synced(page: page, hash: hash, done: isDone, title: t.title)
            }
            try save()
        }
        for (id, old) in gone {
            log.append("지움: \(old.title)")
            guard !dry else { continue }
            _ = try call("PATCH", "pages/\(old.page)", ["archived": true], token: key)
            state[id] = nil
            try save()
        }
        return log
    }

    static func text(_ s: String) -> [[String: Any]] { [["type": "text", "text": ["content": s]]] }

    /// 보고 글(## 제목, 번호 목록, 표)을 노션 블록으로 바꾼다.
    static func blocks(_ markdown: String) -> [[String: Any]] {
        var out: [[String: Any]] = [], table: [[String]] = []
        func flush() {
            guard let width = table.first?.count, width > 0 else { table = []; return }
            let rows = table.map { r in ["type": "table_row", "table_row": ["cells": (0..<width).map { text($0 < r.count ? r[$0] : "") }]] as [String: Any] }
            out.append(["type": "table", "table": ["table_width": width, "has_column_header": true, "has_row_header": false, "children": rows]])
            table = []
        }
        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("|") {
                let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { table.append(cells) }
                continue
            }
            flush()
            if line.isEmpty { continue }
            if line.hasPrefix("## ") {
                out.append(["type": "heading_2", "heading_2": ["rich_text": text(String(line.dropFirst(3)))]])
            } else if let r = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                out.append(["type": "numbered_list_item", "numbered_list_item": ["rich_text": text(String(line[r.upperBound...]))]])
            } else if line.hasPrefix("- ") {
                out.append(["type": "bulleted_list_item", "bulleted_list_item": ["rich_text": text(String(line.dropFirst(2)))]])
            } else if !line.hasPrefix("# ") {
                out.append(["type": "paragraph", "paragraph": ["rich_text": text(line)]])
            }
        }
        flush()
        return out
    }

    /// 일일 보고를 달력의 오늘 칸에 내 이름 페이지로 올린다. 오늘 것이 이미 있으면 올리지 않는다.
    static func uploadReport(_ markdown: String, dry: Bool) throws -> String {
        let c = try config(), today = Day.today, body = blocks(markdown)
        guard !body.isEmpty else { throw Failure("빈 보고입니다") }
        guard body.count <= 100 else { throw Failure("보고가 너무 깁니다(\(body.count)줄). 100줄 안으로 줄여 주세요") }
        if dry { return "\(today) 「\(c.name)」 로 \(body.count)줄을 올립니다" }
        let key = try token()
        let found = try call("POST", "databases/\(c.reportDB)/query", ["filter": ["and": [
            ["property": "날짜", "date": ["equals": today]], ["property": "이름", "title": ["equals": c.name]],
        ]]], token: key)
        guard (found["results"] as? [Any])?.isEmpty == true else { throw Failure("오늘(\(today)) 「\(c.name)」 보고가 이미 있습니다. 노션에서 직접 고쳐 주세요") }
        let made = try call("POST", "pages", [
            "parent": ["database_id": c.reportDB],
            "properties": ["이름": ["title": text(c.name)], "날짜": ["date": ["start": today]]],
            "children": body,
        ], token: key)
        return made["url"] as? String ?? "올렸습니다"
    }
}
