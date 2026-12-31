<p align="center"><img src="icons/app.png" width="120" alt="Tidy 아이콘"></p>

# Tidy

클로드 데스크톱 앱(Code 탭)의 세션, 내 업무, 매일 할 일을 한 화면에서 보는 맥 앱입니다. Swift 와 SwiftUI 로 만들었고, 서버 없이 내 맥 안에서만 돕니다.

![오늘 화면: 브리핑, 매일 할 일, 우선순위 칸, 세션 목록](docs/today.jpg)

화면의 업무와 숫자는 꾸며 낸 예시입니다.

## 할 수 있는 것
- **세션**: 클로드 세션을 답 필요, 작업 중, PR 열림으로 나눠 보고, 눌러서 그 세션으로 갑니다. 세션 기록은 읽기만 합니다.
- **업무**: 급함, 보통, 나중 칸에 적고 끌어서 옮깁니다. 카드를 다른 카드 위에 놓으면 하위 작업이 됩니다. 두 번 누르면 수정합니다.
- **매일 할 일**: 시각을 넣어 두면 그 시각에 「지금 할 일」 창이 다른 창 위에 뜹니다. 안 한 날은 「밀린 날」로 남습니다.
- **달력**: 업무를 날짜에 끌어 놓고, 쉬는 날, 빨간날, 반차, 늦은 출근, 조퇴를 등록합니다. 자리에 없는 시간의 일은 밀린 것으로 잡지 않습니다.
- **브리핑과 제안**: 클로드가 명령줄로 수치 요약과 근거 있는 제안을 올리면 화면에 뜹니다. 받을지는 사람이 고릅니다.
- **노션 연동(선택)**: 업무를 노션 데이터베이스에 반영하고 일일 보고를 올립니다. 설정 파일과 본인 키가 있을 때만 켜집니다.

![달력과 클로드의 제안](docs/calendar.jpg)

## 아이콘
분홍과 파랑 한 세트로 그린 그림 아이콘을 씁니다. 원본은 [icons](icons) 폴더에 있습니다.

![아이콘 모음](docs/icons.png)

## 설치
애플 실리콘 맥(M1 이후), macOS 14 이상이 필요합니다.

**만들어진 앱 받기**: Releases 에서 `tidy.zip` 을 받아 풀고, `Tidy.app` 을 응용 프로그램 폴더로 옮깁니다. 정식 서명이 없는 앱이라 처음 열 때 막히면 아래 명령을 한 번 실행합니다.

```bash
xattr -dr com.apple.quarantine /Applications/Tidy.app
```

**소스로 만들기**: Xcode 가 있으면 아래 명령으로 `~/Applications/Tidy.app` 이 만들어집니다.

```bash
./build.sh
```

**클로드에게 맡기기**: [클로드에게-붙여넣기.md](클로드에게-붙여넣기.md) 의 글을 본인 Claude Code 세션에 붙여 넣으면 설치부터 매일 할 일, 쉬는 날, 업무 등록까지 하나씩 물어 가며 설정합니다.

## 클로드와 같이 쓰기
앱 안의 명령줄로 클로드가 같은 목록을 읽고 씁니다.

```bash
~/Applications/Tidy.app/Contents/MacOS/board help
```

자주 쓰는 명령은 `list`(전체 보기), `add`, `sub`(하위 작업), `done`, `daily`(매일 할 일), `off`(쉬는 날), `suggest`(제안), `brief`(브리핑)입니다.

## 데이터
- 모든 데이터는 `~/Library/Application Support/SessionBoard/board.json` 한 파일에만 저장됩니다.
- 세션 정보는 따로 쌓지 않고 클로드 앱의 기록(`~/Library/Application Support/Claude/claude-code-sessions`)을 읽기만 합니다.
- 이 저장소에는 누구의 업무 데이터도 들어 있지 않습니다.

## 노션 연동
기본은 꺼져 있습니다. 켜려면 두 가지가 필요합니다.
1. 노션 내부 연결의 키를 맥 키체인에 넣습니다. `security add-generic-password -s session-board-notion -a notion -w`
2. `~/Library/Application Support/SessionBoard/notion-config.json` 에 `issuesDB`(업무를 올릴 데이터베이스 id), `reportDB`(일일 보고 달력 id), `person`(내 노션 사용자 id), `name`(보고 페이지 제목)을 적습니다.

쓰기 전에 `board notion dry` 로 올라갈 목록을 먼저 볼 수 있습니다. 칸 이름(제목, 담당자, 상태, 우선순위, 마감일, 상위 항목)은 [Notion.swift](Notion.swift) 에 적혀 있으니 본인 데이터베이스에 맞게 고쳐 씁니다.

## 파일
| 파일 | 하는 일 |
| --- | --- |
| `Store.swift` | 업무, 매일 할 일, 쉬는 날의 모양과 저장 |
| `Sessions.swift` | 클로드 세션 기록 읽기 |
| `App.swift` | 앱 시작, 화면 상태, 알림 창 |
| `Views.swift`, `Calendar.swift` | 화면 |
| `CLI.swift` | 명령줄 |
| `Notion.swift` | 노션 반영 |
| `icons/` | 아이콘 그림 |
