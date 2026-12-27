# 시스템 설계 학습 노트

Alex Xu의 *System Design Interview* 1·2권 내용을 28개 챕터로 나눠 한국어로 정리한 공부용 저장소예요. 챕터마다 그림이 들어간 정리 노트와 질문·답변이 있어요. (질문 총 470개)

## 보는 방법

1. `notes.md`로 챕터 내용을 읽어요.
2. `question.md`의 질문에 스스로 답해 봐요.
3. `answers.md`에서 답과 출처를 확인해요.

처음이라면 1~3장을 먼저 보는 걸 추천해요. 뒤 챕터에서 계속 쓰는 기본 개념, 규모 추정, 면접 진행 방법을 다뤄요.

## 목차

### 1권 (1~15장)

| 장 | 주제 | 노트 | 질문 | 답변 (개수) |
|---:|---|---|---|---|
| 1 | 사용자 수에 따른 규모 확장성<br><sub>Scale from Zero to Millions of Users</sub> | [정리](Ch1/notes.md) | [질문](Ch1/question.md) | [답변](Ch1/answers.md) (23) |
| 2 | 개략적인 규모 추정<br><sub>Back-of-the-Envelope Estimation</sub> | [정리](Ch2/notes.md) | [질문](Ch2/question.md) | [답변](Ch2/answers.md) (15) |
| 3 | 시스템 설계 면접 공략법<br><sub>A Framework for System Design Interviews</sub> | [정리](Ch3/notes.md) | [질문](Ch3/question.md) | [답변](Ch3/answers.md) (15) |
| 4 | 처리율 제한 장치의 설계<br><sub>Design a Rate Limiter</sub> | [정리](Ch4/notes.md) | [질문](Ch4/question.md) | [답변](Ch4/answers.md) (15) |
| 5 | 안정 해시 설계<br><sub>Design Consistent Hashing</sub> | [정리](Ch5/notes.md) | [질문](Ch5/question.md) | [답변](Ch5/answers.md) (15) |
| 6 | 키-값 저장소 설계<br><sub>Design a Key-Value Store</sub> | [정리](Ch6/notes.md) | [질문](Ch6/question.md) | [답변](Ch6/answers.md) (17) |
| 7 | 분산 시스템을 위한 유일 ID 생성기 설계<br><sub>Design a Unique ID Generator in Distributed Systems</sub> | [정리](Ch7/notes.md) | [질문](Ch7/question.md) | [답변](Ch7/answers.md) (16) |
| 8 | URL 단축기 설계<br><sub>Design a URL Shortener</sub> | [정리](Ch8/notes.md) | [질문](Ch8/question.md) | [답변](Ch8/answers.md) (17) |
| 9 | 웹 크롤러 설계<br><sub>Design a Web Crawler</sub> | [정리](Ch9/notes.md) | [질문](Ch9/question.md) | [답변](Ch9/answers.md) (17) |
| 10 | 알림 시스템 설계<br><sub>Design a Notification System</sub> | [정리](Ch10/notes.md) | [질문](Ch10/question.md) | [답변](Ch10/answers.md) (17) |
| 11 | 뉴스 피드 시스템 설계<br><sub>Design a News Feed System</sub> | [정리](Ch11/notes.md) | [질문](Ch11/question.md) | [답변](Ch11/answers.md) (16) |
| 12 | 채팅 시스템 설계<br><sub>Design a Chat System</sub> | [정리](Ch12/notes.md) | [질문](Ch12/question.md) | [답변](Ch12/answers.md) (17) |
| 13 | 검색어 자동완성 시스템 설계<br><sub>Design a Search Autocomplete System</sub> | [정리](Ch13/notes.md) | [질문](Ch13/question.md) | [답변](Ch13/answers.md) (16) |
| 14 | 유튜브 설계<br><sub>Design YouTube</sub> | [정리](Ch14/notes.md) | [질문](Ch14/question.md) | [답변](Ch14/answers.md) (17) |
| 15 | 구글 드라이브 설계<br><sub>Design Google Drive</sub> | [정리](Ch15/notes.md) | [질문](Ch15/question.md) | [답변](Ch15/answers.md) (17) |

### 2권 (16~28장)

| 장 | 주제 | 노트 | 질문 | 답변 (개수) |
|---:|---|---|---|---|
| 16 | 근접성 서비스<br><sub>Proximity Service</sub> | [정리](Ch16/notes.md) | [질문](Ch16/question.md) | [답변](Ch16/answers.md) (17) |
| 17 | 주변 친구<br><sub>Nearby Friends</sub> | [정리](Ch17/notes.md) | [질문](Ch17/question.md) | [답변](Ch17/answers.md) (17) |
| 18 | 구글 맵<br><sub>Google Maps</sub> | [정리](Ch18/notes.md) | [질문](Ch18/question.md) | [답변](Ch18/answers.md) (17) |
| 19 | 분산 메시지 큐<br><sub>Distributed Message Queue</sub> | [정리](Ch19/notes.md) | [질문](Ch19/question.md) | [답변](Ch19/answers.md) (17) |
| 20 | 지표 모니터링 및 경보 시스템<br><sub>Metrics Monitoring and Alerting System</sub> | [정리](Ch20/notes.md) | [질문](Ch20/question.md) | [답변](Ch20/answers.md) (16) |
| 21 | 광고 클릭 이벤트 집계<br><sub>Ad Click Event Aggregation</sub> | [정리](Ch21/notes.md) | [질문](Ch21/question.md) | [답변](Ch21/answers.md) (17) |
| 22 | 호텔 예약 시스템<br><sub>Hotel Reservation System</sub> | [정리](Ch22/notes.md) | [질문](Ch22/question.md) | [답변](Ch22/answers.md) (17) |
| 23 | 분산 이메일 서비스<br><sub>Distributed Email Service</sub> | [정리](Ch23/notes.md) | [질문](Ch23/question.md) | [답변](Ch23/answers.md) (17) |
| 24 | S3와 유사한 객체 저장소<br><sub>S3-like Object Storage</sub> | [정리](Ch24/notes.md) | [질문](Ch24/question.md) | [답변](Ch24/answers.md) (17) |
| 25 | 실시간 게임 순위표<br><sub>Real-time Gaming Leaderboard</sub> | [정리](Ch25/notes.md) | [질문](Ch25/question.md) | [답변](Ch25/answers.md) (17) |
| 26 | 결제 시스템<br><sub>Payment System</sub> | [정리](Ch26/notes.md) | [질문](Ch26/question.md) | [답변](Ch26/answers.md) (17) |
| 27 | 디지털 지갑<br><sub>Digital Wallet</sub> | [정리](Ch27/notes.md) | [질문](Ch27/question.md) | [답변](Ch27/answers.md) (17) |
| 28 | 증권 거래소<br><sub>Stock Exchange</sub> | [정리](Ch28/notes.md) | [질문](Ch28/question.md) | [답변](Ch28/answers.md) (17) |

## 노트 표기

| 표시 | 뜻 |
|---|---|
| 본문 | 참고 사이트 내용을 정리한 것 |
| 💡 보충 | 참고 사이트에 없어서 추가한 설명 |
| ⚠️ 검토 | 참고 사이트의 부정확한 내용을 바로잡거나 주의할 점을 적은 것 |
| 확인 필요 | 원서나 공식 자료로 아직 확인하지 못한 내용 |

요금, 서비스 한도, 버전 같은 정보는 바뀔 수 있으니, 실제로 쓸 때는 공식 문서를 확인해 주세요.

## 폴더 구조

```
ChN/
  notes.md       # 챕터 정리
  question.md    # 질문
  answers.md     # 답변과 출처
  images/        # 다이어그램
scripts/
  build_pdf.sh   # notes.md를 PDF로 변환
```

## PDF로 만들기 (선택)

macOS에서 Node.js와 Google Chrome이 설치돼 있어야 해요.

```bash
scripts/build_pdf.sh Ch1   # Ch1/Ch1.pdf 생성
```

## 출처

- 참고 사이트: [System Design Notes](https://amritanshuj.github.io/system-design-notes/index.html) (다이어그램 출처)
- 원서: Alex Xu, *System Design Interview – An Insider's Guide* 1권, 2권 (2권은 Sahn Lam 공저)
- 번역서: 『가상 면접 사례로 배우는 대규모 시스템 설계 기초』 1권, 2권

개인 학습용으로 정리한 자료이고, 원서와 그림의 저작권은 원저작자에게 있어요.
