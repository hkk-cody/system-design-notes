---
name: chapter-study
description: 참고 사이트(amritanshuj.github.io/system-design-notes)의 챕터를 읽고 이미지를 받아 한국어 정리(notes.md)를 만든다. "Ch2 정리해줘", "3챕터 해줘", "/chapter-study 5" 같은 요청에 사용.
---

# 챕터 정리

인자: 챕터 번호 N (예: `2`, `Ch2`). 없으면 사용자에게 묻는다.
규칙과 URL은 저장소 루트 `AGENTS.md`를 따른다.

## 절차

1. **원문 가져오기**
   `curl -sL https://amritanshuj.github.io/system-design-notes/chapters/chNN.html` 로 HTML을 받아
   본문 섹션 구조와 내용을 파악한다. (본문이 길면 web-fetch로 섹션별 내용을 빠짐없이 확인)

2. **이미지 받기**
   - HTML에서 `<img src="...">` 를 전부 추출한다.
   - `chapters/` 기준 상대경로를 절대 URL로 바꿔 `ChN/images/`에 원래 파일명으로 저장한다.
     (경로의 `//` 같은 중복 슬래시는 정리)
   - 받은 뒤 `file ChN/images/*`로 전부 PNG/JPG인지 확인한다.
   - 각 이미지를 Read로 직접 보고 무엇을 나타내는지 파악해서 정리에 반영한다.

3. **notes.md 작성** — `AGENTS.md`의 "정리 규칙"대로 한국어로 작성.
   이미지는 원문에서 등장한 섹션 위치에 넣는다.

4. **검토**
   - 원문 섹션이 notes.md에 빠짐없이 들어갔는지, 이미지 경로가 모두 실제 파일과 맞는지 확인.
   - 사이트 내용의 사실 오류·부정확한 표현·그림 위치 오류를 찾아 `> ⚠️ 검토:`로 바로잡는다 (AGENTS.md "사실 검토").
   - 확신이 없는 주장은 웹 검색/공식 문서로 확인한 뒤 쓴다.
   (PDF는 사용자가 요청한 경우에만 `scripts/build_pdf.sh ChN`)

5. **보고** — 생성 파일 목록, 섹션 수, 이미지 수, 원문에서 애매했던 부분이 있으면 짧게 알린다.
