import ServiceManagement
import SwiftUI

@main enum Main {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        // 명령이 붙으면 화면을 띄우지 않는다. 모르는 명령으로 창이 뜨면 부른 쪽이 멈춘다.
        if let first = args.first, !first.hasPrefix("-") { exit(CLI.run(args)) }
        BoardApp.main()
    }
}

@MainActor final class Model: ObservableObject {
    @Published var board = Board()
    @Published var sessions: [Session] = []
    @Published var error: String?
    @Published var notice: String?
    @Published var today = Day.today
    @Published var clock = Day.clock
    @Published var loaded = false
    @Published var syncNote: String?
    @Published var syncError: String?
    private var syncTask: Task<Void, Never>?
    private var syncedOnce = false
    private let reader = SessionReader()
    let nag = Nag()

    init() { Task { await poll() } }

    private func poll() async {
        while true {
            let reader = reader
            let result = await Task.detached { (Result { try reader.read() }, Result { try BoardFile.load() }) }.value
            var problem: String?
            switch result.0 {
            case .success(let s): if s != sessions { withAnimation(spring) { sessions = s } }
            case .failure(let e): problem = e.localizedDescription
            }
            // 읽는 사이 화면에서 고친 내용을 옛 값으로 되돌리지 않게 지금 파일을 다시 읽는다.
            switch result.1 {
            case .success: if let b = try? BoardFile.load(), b != board { withAnimation(spring) { board = b }; scheduleSync() }
            case .failure: problem = "업무 파일을 읽지 못했습니다. \(BoardFile.url.path)"
            }
            if error != problem { error = problem }
            if today != Day.today { today = Day.today }
            if clock != Day.clock { clock = Day.clock }
            loaded = true
            if !syncedOnce { syncedOnce = true; scheduleSync() }
            nag.refresh(self)
            try? await Task.sleep(for: .seconds(3))
        }
    }

    /// 바뀐 뒤 잠깐 기다렸다가 노션에 반영한다. 연달아 옮기면 마지막 한 번만 보낸다.
    func scheduleSync() {
        guard Notion.enabled else { return }
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if Task.isCancelled { return }
            let result = await Task.detached { Result { try Notion.sync(dry: false) } }.value
            switch result {
            case .success(let log):
                syncError = nil
                if !log.isEmpty { syncNote = "노션 반영 \(Day.clock)" }
            case .failure(let e): syncError = e.localizedDescription
            }
        }
    }
    func update(_ change: (inout Board) throws -> Void) {
        do { let b = try BoardFile.update(change); withAnimation(spring) { board = b }; nag.refresh(self); scheduleSync() } catch { notice = "저장하지 못했습니다. \(error.localizedDescription)" }
    }
    func edit(_ id: String, _ change: (inout BoardTask) -> Void) {
        update { b in if let i = b.tasks.firstIndex(where: { $0.id == id }) { change(&b.tasks[i]) } }
    }
    /// 시각이 지났는데 아직 안 한 오늘의 일.
    var dueDailies: [Daily] {
        board.sortedDailies().filter { ($0.time ?? "99") <= clock && board.applies($0, on: today) && !$0.isDone(on: today) }
    }
    var dueTasks: [BoardTask] { board.scheduled(on: today).filter { ($0.time ?? "99") <= clock && $0.doneOn == nil } }
    var suggestions: [Suggestion] { board.allSuggestions(sessions) }
    func toggle(_ dailyId: String, _ day: String) {
        update { b in
            guard let i = b.dailies.firstIndex(where: { $0.id == dailyId }) else { return }
            if b.dailies[i].isDone(on: day) { b.dailies[i].doneDates.removeAll { $0 == day } } else { b.dailies[i].doneDates.append(day) }
        }
    }
    /// 달력에 끌어 놓은 업무나 세션의 날짜를 정한다. nil 이면 날짜를 뺀다.
    func schedule(_ payload: String, on day: String?) {
        let title = session(payload)?.title
        update { b in
            if let i = b.tasks.firstIndex(where: { $0.id == payload || ($0.sessionId == payload && $0.doneOn == nil) }) {
                b.tasks[i].due = day
                if day == nil { b.tasks[i].time = nil }
            } else if let title { b.tasks.append(BoardTask(title: title, due: day, sessionId: payload)) }
        }
    }
    /// 업무를 끝낸다. 딸린 하위 작업도 같이 끝난다.
    func complete(_ id: String) {
        update { b in for i in b.tasks.indices where (b.tasks[i].id == id || b.tasks[i].parent == id) && b.tasks[i].doneOn == nil { b.tasks[i].doneOn = Day.today } }
    }
    /// 끌어 놓은 업무나 세션을 다른 업무의 하위 작업으로 넣는다. 하위의 하위는 두지 않는다.
    func nest(_ payload: String, under parentId: String) {
        let title = session(payload)?.title
        update { b in
            guard let p = b.tasks.first(where: { $0.id == parentId }) else { return }
            let root = p.parent ?? p.id
            guard root != payload, let top = b.tasks.first(where: { $0.id == root }) else { return }
            if let i = b.tasks.firstIndex(where: { $0.id == payload }) {
                b.tasks[i].parent = root
                b.tasks[i].priority = top.priority
                for j in b.tasks.indices where b.tasks[j].parent == payload { b.tasks[j].parent = root; b.tasks[j].priority = top.priority }
            } else if let title {
                b.tasks.append(BoardTask(title: title, priority: top.priority, sessionId: payload, parent: root))
            }
        }
    }
    func session(_ id: String?) -> Session? { sessions.first { $0.id == id } }

    func importReport() {
        do {
            let r = try Report.latest()
            var n = 0
            update { n = Report.add(r.items, to: &$0) }
            notice = n == 0 ? "새로 가져올 업무가 없습니다" : "업무 \(n)개를 가져왔습니다"
        } catch { notice = error.localizedDescription }
    }

    /// 끌어 놓은 값은 업무 id 이거나 세션 id(local_)다.
    func drop(_ payload: String, to priority: Priority, before target: String? = nil) {
        guard payload != target else { return }
        let title = session(payload)?.title
        update { b in
            var item: BoardTask
            if let i = b.tasks.firstIndex(where: { $0.id == payload }) {
                item = b.tasks.remove(at: i)
            } else if let title {
                guard !b.tasks.contains(where: { $0.sessionId == payload && $0.doneOn == nil }) else { return }
                item = BoardTask(title: title, sessionId: payload)
            } else { return }
            item.priority = priority
            item.parent = nil
            for i in b.tasks.indices where b.tasks[i].parent == item.id { b.tasks[i].priority = priority }
            let at = target.flatMap { t in b.tasks.firstIndex { $0.id == t } } ?? b.tasks.endIndex
            b.tasks.insert(item, at: at)
        }
    }
}

struct BoardApp: App {
    @StateObject private var model = Model()
    var body: some Scene {
        Window("Tidy", id: "main") {
            RootView().environmentObject(model).frame(minWidth: 980, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        MenuBarExtra {
            MenuContent().environmentObject(model)
        } label: {
            Image(systemName: "checklist")
            if model.board.openDailyCount > 0 { Text("\(model.board.openDailyCount)") }
        }
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: Model
    @Environment(\.openWindow) var openWindow
    var body: some View {
        Section("매일 할 일") {
            ForEach(model.board.sortedDailies().filter { model.board.applies($0, on: model.today) && !$0.isDone(on: model.today) }) { Text($0.title) }
        }
        Section("답 필요") {
            ForEach(model.sessions.filter { !$0.archived && $0.state == .waiting }) { s in
                Button(s.title) { if let l = s.link { NSWorkspace.shared.open(l) } }
            }
        }
        Divider()
        Toggle("로그인할 때 켜기", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
                model.notice = "바꾸지 못했습니다. \(error.localizedDescription)"
            }
        }))
        Button("Tidy 열기") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button("끝내기") { NSApp.terminate(nil) }
    }
}

/// 할 시각이 지난 일을 다른 창들 위에 띄워 둔다. 끝내거나 미루기 전에는 닫히지 않는다.
@MainActor final class Nag {
    private var panel: NSPanel?
    private var snoozedUntil = Date.distantPast
    private var showing = false

    func refresh(_ model: Model) {
        let show = !(model.dueDailies.isEmpty && model.dueTasks.isEmpty) && Date() >= snoozedUntil
        if show && !showing {
            if panel == nil { panel = build(model) }
            panel?.orderFrontRegardless()
            NSSound(named: "Glass")?.play()
        } else if !show && showing { panel?.orderOut(nil) }
        showing = show
    }
    func snooze() {
        snoozedUntil = Date().addingTimeInterval(600)
        panel?.orderOut(nil)
        showing = false
    }
    private func build(_ model: Model) -> NSPanel {
        let host = NSHostingController(rootView: NagView().environmentObject(model))
        host.sizingOptions = .preferredContentSize
        let p = NSPanel(contentViewController: host)
        p.styleMask = [.titled, .nonactivatingPanel, .utilityWindow]
        p.title = "지금 할 일"
        p.level = .floating
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let f = NSScreen.main?.visibleFrame { p.setFrameTopLeftPoint(NSPoint(x: f.maxX - 380, y: f.maxY - 16)) }
        return p
    }
}

struct NagView: View {
    @EnvironmentObject var model: Model
    @State private var ring = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Header(symbol: "bell.fill", color: pink, title: "지금 할 일", count: model.dueDailies.count + model.dueTasks.count)
                .rotationEffect(.degrees(ring ? 4 : -4), anchor: .leading)
                .animation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true), value: ring).onAppear { ring = true }
            ForEach(model.dueDailies) { d in
                HStack {
                    Check(on: false, label: d.title) { model.toggle(d.id, model.today) }
                    Text(d.time ?? "").monospacedDigit().foregroundStyle(.red)
                    Text(d.title)
                    Spacer()
                    if let url = d.link.flatMap(URL.init) { Button("열기") { NSWorkspace.shared.open(url) }.controlSize(.small) }
                }
            }
            ForEach(model.dueTasks) { t in
                HStack {
                    Check(on: false, label: t.title) { model.edit(t.id) { $0.doneOn = Day.today } }
                    Text(t.time ?? "").monospacedDigit().foregroundStyle(.red)
                    Text(t.title)
                    Spacer()
                }
            }
            HStack { Spacer(); Button("10분 뒤에") { model.nag.snooze() }.controlSize(.small) }
        }
        .padding(14).frame(width: 340).tint(accent)
    }
}
