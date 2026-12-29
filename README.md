# Dougle · 더글

**더글은 Claude Code와 Codex에서 쓰는 스킬 모음입니다. 팀의 코드와 문서, Slack 대화를 바탕으로 업무 질문에 답하고 이슈를 조사합니다.**

[설치하기](docs/skills/install.md) · [사용 예시](docs/skills/usage.md) · [브라우저에서 쓰기](skills/dougle-gui/README.md) · [전체 문서](docs/README.md)

<picture>
  <source media="(max-width: 650px)" srcset="docs/diagrams/dougle-mobile.png">
  <img src="docs/diagrams/dougle.png" alt="각자 PC에 코드, 문서, Slack 대화를 연결합니다. 내가 고른 지식을 GitHub 팀 저장소에 올리면 동료가 가져와 자신의 지식과 합칩니다. 각자 질문과 조사, 변경 검토, Slack 답변에 활용합니다.">
</picture>

## 직접 쓰는 명령 11개

Claude Code 플러그인에서는 `/dougle:dougle-ask`, Codex에서는 `$dougle-ask`처럼 명령 뒤에 요청을 적으세요.

### 질문과 자료 관리

- `dougle-connect` · 코드, 문서, 읽기 권한이 있는 Slack 대화에서 업무 규칙과 예외를 찾아 출처와 함께 내 PC에 저장합니다. 연결한 자료와 공유한 저장소도 볼 수 있습니다.
- `dougle-ask` · 새 대화에서도 저장한 지식과 원본을 대조해 질문에 답합니다. 이슈의 원인이나 변경에 따른 영향도 분석합니다. 답을 정정할 때는 내 지식도 함께 고칠지 선택할 수 있습니다.
- `dougle-remove` · 선택한 자료를 내 PC에서 영구 삭제합니다. 업무 원본은 그대로 남습니다. [팀에 공유한 자료를 지우는 방법](docs/skills/sharing.md)

### 팀 지식 공유

- `dougle-publish` · 중복을 뺀 질문 목록에서 공유할 항목을 골라 답변 요지와 근거를 팀 GitHub 저장소에 올립니다. 개인정보나 보안 정보가 의심되면 게시를 멈춥니다.
- `dougle-fetch` · 팀 지식을 가져와 내 지식과 합칩니다. 변경 알림을 받아도 직접 가져오기 전까지는 내 지식이 바뀌지 않습니다. 설명이 서로 다르면 양쪽 근거를 남깁니다.

### 개발 단계별 검토

- `dougle-review-ticket` · 티켓 초안에서 중복된 요구나 업무 규칙에 어긋나는 내용을 찾습니다.
- `dougle-review-plan` · 구현 전에 작업 계획을 과거 결정과 장애 사례에 비춰 보고 빠진 예외를 찾습니다.
- `dougle-review-code` · PR이나 코드 변경분에서 업무 규칙에 어긋나는 구현을 찾습니다.

### Slack과 브라우저

- [`dougle-schedule`](docs/skills/schedule.md) · 지정한 Slack 채널을 주기적으로 확인해 답글 초안을 만듭니다. 내가 문안을 승인해야 게시합니다.
- [`dougle-bot`](dougle-bot/README.md) · Slack 봇을 켜고 끄거나 채널을 추가합니다. 기본 설정에서는 `@dougle`로 질문을 받으면 근거를 확인한 뒤 원래 스레드에 자동으로 답합니다.
- [`dougle-gui`](skills/dougle-gui/README.md) · 내 PC에서 브라우저 화면을 엽니다. 질문하고 자료를 관리하거나 팀과 지식을 주고받을 수 있습니다.

## 더글이 답변을 만드는 과정

Slack 링크와 함께 “조사해 주세요”라고 요청하면 `dougle-ask`가 관련 자료를 확인합니다. Slack·BigQuery용 MCP나 `ego-browser` 같은 외부 도구는 필요할 때만 연결할지 묻습니다.

조사가 끝나면 [더글에 포함된 세 스킬](docs/skills/skill-activation.md)이 답변을 다듬습니다.

<picture>
  <source media="(max-width: 650px)" srcset="docs/diagrams/answer-mobile.png">
  <img src="docs/diagrams/answer.png" alt="dougle-ask가 근거를 확인합니다. i-have-adhd는 결론과 다음 행동을 앞에 배치하고 plain-language는 기술 용어를 업무에 미치는 영향으로 풀어 씁니다. dougle-humanize-korean은 사실과 조건을 유지하면서 한국어 문장을 다듬습니다.">
</picture>

`i-have-adhd`, `plain-language`, `dougle-humanize-korean` 중 하나를 쓸 수 없어도 나머지 스킬로 답변을 완성합니다. 장애 조사와 Slack 답글은 문장을 다듬은 뒤 원문과 다시 대조합니다.

- **이슈 조사** · 경로별 응답 시간이나 재고 변화를 비교할 근거가 있으면 터미널에 그래프와 브라우저 상세 링크를 함께 표시합니다. 단순 조회는 글로 답합니다. “시각화해 주세요”나 “글로만 설명해 주세요”라고 요청해도 됩니다.
- **개인 Slack 답글** · 요청하면 조사 결과를 초안으로 정리합니다. 필요한 경우 공유할 수 있는 수치로 그래프를 넣고 마지막 줄에 **✦ dougle**을 붙입니다.

[트래픽·보안·재고 조사와 Slack 초안 예시](docs/skills/examples/incident-lab.html)를 내려받아 브라우저에서 열어 보세요.
