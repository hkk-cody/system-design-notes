# System Design 학습 노트

시스템 설계 공부용 저장소. 챕터별로 참고 사이트 내용을 한국어 마크다운(`notes.md`)으로 정리한다.

## 참고 사이트 (기본 자료)

- 목차: https://amritanshuj.github.io/system-design-notes/index.html
- 챕터 URL 규칙: `https://amritanshuj.github.io/system-design-notes/chapters/chNN.html`
  - NN은 두 자리 (Ch1 → `ch01.html`, Ch12 → `ch12.html`), 총 28챕터
- 이미지는 챕터 HTML의 `<img src="../NN.%20Topic/images/xxx.png">` 형태 상대경로.
  `chapters/` 기준으로 풀어서 받는다 (예: `https://amritanshuj.github.io/system-design-notes/01.%20Scaling/images/cdn.png`).

사용자가 "ChN"이라고만 해도 위 사이트의 해당 챕터를 뜻한다. 링크를 다시 묻지 말 것.

## 폴더 구조

```
ChN/
  question.md   # 사용자가 직접 쓴 질문 (수정 금지)
  notes.md      # 사이트 내용 한국어 정리 (Claude가 작성)
  images/       # 사이트에서 받은 다이어그램
scripts/build_pdf.sh   # (선택) notes.md -> PDF 변환
```

## 정리 규칙 (notes.md)

- **한국어**로 작성. 핵심 용어는 처음 나올 때 영문 병기: 수평적 확장(Horizontal Scaling)
- 사이트의 섹션 순서와 제목 구조를 그대로 따른다. 내용을 빼먹지 않는다 (요약하되 누락 X).
- 단순 직역이 아니라 이해하기 쉽게 풀어서 정리. 비교가 나오면 표로 정리.
- 다이어그램은 해당 섹션 위치에 `![설명](images/파일명.png)`으로 넣고, 그림 아래에 한두 줄 설명.
- 문서 맨 위: `# Chapter N. 한글 제목 (영문 제목)` + 출처 링크.
- 문서 맨 끝: `## 핵심 정리` (불릿 5~10개).
- 사이트에 없는 내용을 보충할 땐 `> 💡 보충:` 인용 블록으로 구분하고 출처를 적는다.
  학습에 도움이 되면 적극적으로 보충한다 (원서 내용 중 사이트가 생략한 부분, 실무 용어, 흔한 오해 등).

## 사실 검토 (필수)

- 사이트 내용이 틀렸거나, 부정확하거나, 오해 소지가 있으면 `> ⚠️ 검토:` 블록으로 바로잡는다.
  원문이 뭐라고 했는지 → 실제로는 어떤지 → 근거 순서로 쓴다.
- 다른 챕터 내용이 잘못 섞여 들어가는 등 해당 챕터와 무관한 오류 내용은 검토 블록으로 남기지 말고 정리에서 뺀다.
- 이미지가 본문 내용과 맞지 않는 위치에 있으면 맞는 섹션으로 옮기고 그 사실을 적는다.
- 확신이 없는 내용은 단정하지 말고 "확인 필요"로 표시한다.

## question.md

- `ChN/question.md`의 질문 답변은 사용자가 요청할 때만 한다.
- 사용자가 쓴 질문은 수정하지 않는다. 질문 보충을 요청받으면 파일 끝 `## 추가 질문` 섹션에 번호를 이어서 덧붙인다.
- 답변은 `ChN/answers.md`에 `## N. 질문` 형식으로 작성한다. notes.md에 이미 있는 내용은 반복하지 말고 해당 절을 링크한다.
- 답변 시 사이트 내용을 우선 근거로 하고, 사이트에 없는 내용은 외부 자료를 찾아 출처를 표기한다.

## PDF (선택)

- 기본 결과물은 `notes.md`. PDF는 사용자가 요청할 때만 만든다.
- `scripts/build_pdf.sh ChN` → `ChN/ChN.pdf` (marked + Chrome headless).
  생성 후 `qlmanage -t -s 800 -o /tmp ChN/ChN.pdf`로 렌더해 깨짐 확인.

## 작업 절차

챕터 정리 요청 시 `chapter-study` 스킬(`.claude/skills/chapter-study/SKILL.md`)의 절차를 따른다.
