import Foundation

enum SessionState: Int, CaseIterable {
    case waiting, working, openPR, rest
    var label: String { switch self { case .waiting: "답 필요"; case .working: "작업 중"; case .openPR: "PR 열림"; case .rest: "그 밖" } }
}

struct PullRequest: Equatable { let number: Int; let url: URL? }

struct Session: Identifiable, Equatable {
    let id: String
    let title: String
    let archived: Bool
    let state: SessionState
    let detail: String
    let lastActivity: Date
    let pullRequests: [PullRequest]
    var link: URL? { URL(string: "claude://claude.ai/epitaxy/\(id)") }

    init?(json d: [String: Any]) {
        guard let id = d["sessionId"] as? String else { return nil }
        self.id = id
        title = d["title"] as? String ?? "제목 없음"
        archived = d["isArchived"] as? Bool ?? false
        let ms = (d["lastActivityAt"] ?? d["createdAt"]) as? Double ?? 0
        lastActivity = Date(timeIntervalSince1970: ms / 1000)
        let prs = d["prs"] as? [[String: Any]] ?? []
        pullRequests = prs.filter { $0["state"] as? String == "OPEN" && $0["onlySeen"] as? Bool != true }.compactMap {
            guard let n = $0["prNumber"] as? Int else { return nil }
            return PullRequest(number: n, url: ($0["url"] as? String).flatMap(URL.init))
        }
        let summary = d["postTurnSummary"] as? [String: Any] ?? [:]
        let ask = summary["needs_action"] as? String ?? ""
        // 앱이 스스로 이어 간 턴에는 turnOpenAt 이 비어 있어, 턴이 끝난 뒤에도 활동이 이어졌고 그게 10분 안이면 작업 중으로 본다.
        let edge = d["lastTurnEdgeAt"] as? Double ?? ms
        let busy = d["turnOpenAt"] is Double || (ms - edge > 1000 && Date().timeIntervalSince1970 * 1000 - ms < 600_000)
        if busy {
            state = .working; detail = ""
        } else if summary["status_category"] as? String == "blocked" {
            state = .waiting; detail = ask.isEmpty ? summary["status_detail"] as? String ?? "" : ask
        } else {
            state = pullRequests.isEmpty ? .rest : .openPR
            detail = summary["status_detail"] as? String ?? ""
        }
    }
}

/// 클로드 앱의 세션 기록을 읽기만 한다. 바뀐 파일만 다시 읽는다.
final class SessionReader {
    /// SESSION_BOARD_SESSIONS 로 다른 폴더를 읽게 할 수 있다(예시 화면을 찍을 때).
    static let root = ProcessInfo.processInfo.environment["SESSION_BOARD_SESSIONS"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
    private var cache: [String: (stamp: Date, session: Session?)] = [:]

    func read() throws -> [Session] {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: Self.root.path) else { throw Failure("클로드 세션 기록을 찾지 못했습니다") }
        var fresh: [String: (stamp: Date, session: Session?)] = [:]
        let files = fm.enumerator(at: Self.root, includingPropertiesForKeys: [.contentModificationDateKey])
        while let url = files?.nextObject() as? URL {
            guard url.lastPathComponent.hasPrefix("local_"), url.pathExtension == "json" else { continue }
            let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            // 작업 중은 시간이 지나면 풀리므로 매번 다시 읽는다.
            if let hit = cache[url.path], hit.stamp == stamp, hit.session?.state != .working { fresh[url.path] = hit; continue }
            autoreleasepool {
                if let data = try? Data(contentsOf: url),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    fresh[url.path] = (stamp, Session(json: json))
                } else {
                    // 쓰는 중에 읽혔을 수 있어 앞의 값을 두고 다음에 다시 읽는다.
                    fresh[url.path] = (.distantPast, cache[url.path]?.session)
                }
            }
        }
        cache = fresh
        return fresh.values.compactMap(\.session).sorted { $0.lastActivity > $1.lastActivity }
    }
}
