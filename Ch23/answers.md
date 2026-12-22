# Chapter 23 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 이메일 인증·대량 발신자 요건: [10장 답변 11번](../Ch10/answers.md#11-이메일이-스팸함에-가지-않게-하려면-무엇이-필요한가요-spf-dkim-dmarc-대량-발신자-요건) · 객체 저장소: [24장 정리](../Ch24/notes.md)

---

## 1. 메일 한 통이 다른 회사 메일 서버로 갈 때 SMTP 대화는 실제로 어떻게 오가나요? MX 레코드가 없으면 어떻게 되나요?

"Outlook 서버가 MX 레코드로 Gmail 서버를 찾아 SMTP로 넘긴다"는 큰 흐름과 MX 우선순위는 notes에 있어요. (→ [notes.md 「DNS의 MX 레코드」](notes.md#dns의-mx-레코드), [「전통적인 메일 서버」](notes.md#전통적인-메일-서버-traditional-mail-servers))

여기서는 **연결 하나 안에서 실제로 오가는 명령**을 보여요. SMTP는 사람이 읽을 수 있는 텍스트 명령과 3자리 응답 코드로 이루어져요. (`S:` = 받는 서버, `C:` = 보내는 서버)

```
S: 220 mx.gmail.example ESMTP ready
C: EHLO mail.outlook.example
S: 250-mx.gmail.example
S: 250-SIZE 36700160
S: 250 STARTTLS                     ← 확장 기능 목록 (2번)
C: STARTTLS
S: 220 2.0.0 Ready to start TLS     ← 여기서 TLS 핸드셰이크 후 EHLO부터 다시
C: MAIL FROM:<alice@outlook.example>
S: 250 2.1.0 OK
C: RCPT TO:<bob@gmail.example>
S: 250 2.1.5 OK                     ← 수신자마다 RCPT TO 한 번씩
C: DATA
S: 354 Go ahead
C: From: Alice <alice@outlook.example>
C: To: Bob <bob@gmail.example>
C: Subject: hello
C:
C: 본문...
C: .                                ← 점 하나만 있는 줄 = 메일 끝
S: 250 2.0.0 OK queued as 7F3A2
C: QUIT
S: 221 2.0.0 Bye
```

**알아둘 점**

| 개념 | 설명 |
|---|---|
| **봉투(envelope) vs 헤더** | `MAIL FROM`/`RCPT TO`는 **배달용 봉투**예요. 사용자가 보는 `From:`/`To:` **헤더**와 달라도 돼요. Bcc가 동작하는 이유이고, 위조가 쉬운 이유이기도 해요(→ 6번) |
| **"250 queued"의 의미** | 받는 서버가 **책임을 넘겨받았다**는 뜻이에요. 이 응답 전에 연결이 끊기면 보내는 쪽이 계속 책임지고 재시도해요(→ 8번) |
| **응답 코드 첫 자리** | 2xx 성공, 3xx 더 보내라(354), **4xx 일시 실패(나중에 다시)**, **5xx 영구 실패** |

**MX 레코드 찾기 순서 (RFC 5321 5.1절)**
1. 수신 도메인의 MX 레코드를 조회해 **우선순위 값이 작은 것부터** 시도해요.
2. **MX가 하나도 없으면**, 도메인 자체의 A/AAAA 레코드를 **우선순위 0인 MX가 있는 것처럼**(implicit MX) 취급해서 그 주소로 보내요.
3. 메일을 **아예 받지 않는 도메인**은 이 동작을 막으려고 `example.com. MX 0 .`처럼 점 하나짜리 **Null MX**(RFC 7505)를 걸어요. 보내는 쪽은 이걸 보면 재시도 없이 바로 반송해요.

(출처: [RFC 5321 (SMTP)](https://www.rfc-editor.org/rfc/rfc5321.html), [RFC 7505 (Null MX)](https://www.rfc-editor.org/rfc/rfc7505.html))

---

## 2. 포트 25, 587, 465는 어떻게 다른가요? STARTTLS와 암묵적 TLS(implicit TLS)는 무엇이 다른가요?

notes는 "SMTP로 보낸다"까지만 다뤄요. 실제로는 **누가 누구에게 보내느냐**에 따라 포트가 나뉘어요.

| 포트 | 용도 | 암호화 | 인증 |
|---|---|---|---|
| **25** | **서버 → 서버** 전달(relay, MX로 가는 것) | STARTTLS (선택적, 3번) | 없음. 받는 서버는 "자기 도메인 앞으로 온 메일"만 받아요 |
| **587** | **클라이언트 → 내 메일 서버** 제출(submission, RFC 6409) | STARTTLS | **필수**(아이디·비밀번호, OAuth) |
| **465** | 클라이언트 → 내 메일 서버 제출(`submissions`) | **암묵적 TLS**: 연결하자마자 TLS | 필수 |

**STARTTLS vs 암묵적 TLS**

| | STARTTLS | 암묵적 TLS |
|---|---|---|
| 시작 | **평문**으로 연결 → `STARTTLS` 명령 → TLS로 업그레이드 | TCP 연결 직후 **바로 TLS 핸드셰이크** |
| 약점 | 중간자가 서버의 `STARTTLS` 광고를 지우면 평문으로 떨어질 수 있어요(**다운그레이드**). 구현 버그도 이 전환 지점에서 많이 나왔어요 | 처음부터 암호화라 이런 문제가 없어요 |

- **RFC 8314(2018)**는 메일 클라이언트가 장기적으로 **암묵적 TLS**(제출 465, IMAP 993, POP3 995)로 옮기는 게 바람직하다고 하면서, 전환 기간에는 **587 STARTTLS와 465 암묵적 TLS를 둘 다 구현하라(SHOULD)**고 했어요. 또 "TLS를 반드시 요구하도록 설정되어 있으면 두 방식의 보안 차이는 크지 않다"고 덧붙였어요.
- 465는 한때 `smtps`로 잠깐 등록됐다가 회수되는 바람에 오랫동안 "비표준"이었는데, RFC 8314가 제출용으로 다시 정식 등록했어요.
- **클라우드에서 포트 25 차단:** Google Compute Engine은 남용 위험 때문에 VPC 밖으로 나가는 **TCP 25를 기본 차단**하고, SendGrid 같은 중계 서비스나 다른 포트를 쓰라고 안내해요. 직접 메일 서버를 운영하려면 이 제약부터 확인해야 해요.

(출처: [RFC 8314 3.3절](https://www.rfc-editor.org/rfc/rfc8314.html#section-3.3), [RFC 6409 (Message Submission)](https://www.rfc-editor.org/rfc/rfc6409.html), [Google Cloud: Sending email from an instance](https://cloud.google.com/compute/docs/tutorials/sending-mail))

---

## 3. 서버 간 SMTP 암호화는 왜 쉽게 벗겨질 수 있나요? MTA-STS와 DANE은 이를 어떻게 막나요?

서버 간(포트 25) STARTTLS는 **기회적(opportunistic)** 암호화예요. "상대가 STARTTLS를 광고하면 쓰고, 아니면 평문으로 보낸다"는 뜻이에요. 그래서 두 가지 공격이 가능해요.

1. **STARTTLS 제거(stripping):** 중간자가 `250 STARTTLS` 줄을 지우면 보내는 서버는 평문으로 보내요. EFF는 2014년에 실제로 일부 통신사가 이렇게 하고 있다고 보고했어요.
2. **인증서 미검증:** 서버 간에는 인증서가 엉터리여도 그냥 보내는 경우가 많았어요. 공격자가 DNS를 속여 **가짜 MX**로 유도하면 막을 수 없어요.

두 표준이 이를 막는 방식이 달라요.

| | **MTA-STS** (RFC 8461) | **DANE for SMTP** (RFC 7672) |
|---|---|---|
| 신뢰의 근거 | **웹 PKI**(HTTPS 인증서) | **DNSSEC** |
| 선언 방법 | `_mta-sts.example.com` TXT로 "정책 있음"을 알리고, 정책 파일은 `https://mta-sts.example.com/.well-known/mta-sts.txt`에 둬요 | MX 호스트에 `TLSA` 레코드(`_25._tcp.mx.example.com`)로 **인증서/공개키 지문**을 게시해요 |
| 정책 내용 | 허용 MX 이름 목록, `mode`(`enforce`/`testing`/`none`), `max_age`(캐시 기간) | 이 서버는 TLS를 지원하고, 이 키여야 한다 |
| 첫 연결 | 정책을 캐시하기 **전 첫 연결**은 보호되지 않아요(TOFU) | DNSSEC 응답 자체가 보호되므로 첫 연결도 보호돼요 |
| 전제 | 수신 도메인이 HTTPS 서버를 운영 | 수신 도메인과 **보내는 쪽 리졸버 모두 DNSSEC** |

- `enforce` 모드에서는 TLS 협상이나 인증서 검증이 실패하면 **보내지 않고** 큐에 남겨 재시도해요(8번). 평문으로 떨어지지 않는 게 핵심이에요.
- 처음에는 `testing` 모드로 켜고, **TLS-RPT**(RFC 8460, `_smtp._tls` TXT)로 다른 서버들이 보내는 실패 보고를 받아 문제를 고친 다음 `enforce`로 바꾸는 게 일반적이에요.
- 우리 서비스는 **양쪽 역할**을 다 해요. 수신 도메인으로서 정책을 게시하고, 발송 워커(SMTP 아웃바운드)로서 상대의 정책을 **조회하고 지켜야** 해요.

(출처: [RFC 8461 (MTA-STS)](https://www.rfc-editor.org/rfc/rfc8461.html), [RFC 7672 (DANE for SMTP)](https://www.rfc-editor.org/rfc/rfc7672.html), [RFC 8460 (TLS-RPT)](https://www.rfc-editor.org/rfc/rfc8460.html), [EFF: ISPs Removing Their Customers' Email Encryption (2014)](https://www.eff.org/deeplinks/2014/11/starttls-downgrade-attacks))

---

## 4. IMAP, POP3, JMAP은 어떻게 다른가요? 사이트가 HTTP API를 고른 것과 JMAP은 어떤 관계인가요?

POP과 IMAP의 기본 차이, POP의 삭제 동작에 대한 정정은 notes에 있어요. (→ [notes.md 「이메일 프로토콜」](notes.md#이메일-프로토콜)) 사이트는 "IMAP은 기능이 제한적이라 HTTP API를 쓴다"고 했는데, 바로 그 문제를 풀려고 표준화된 HTTP 기반 프로토콜이 **JMAP**이에요.

| | **POP3** (RFC 1939) | **IMAP** (IMAP4rev2, RFC 9051) | **JMAP** (RFC 8620 + 8621) |
|---|---|---|---|
| 모델 | 받은편지함 하나를 **내려받기** | 서버 메일함을 **동기화**(폴더, 플래그, 부분 가져오기) | 서버 메일함 동기화 + **JSON over HTTPS** |
| 연결 | 짧게 접속 | **긴 TCP 연결**, 폴더마다 상태(SELECT) | 상태 없는 HTTP 요청 |
| 변경 동기화 | 없음 | UID·MODSEQ 같은 확장으로 가능하지만 복잡 | 객체마다 **state 문자열**. `Email/changes`로 "이 state 이후 바뀐 것"만 받아요 |
| 왕복 횟수 | - | 명령마다 왕복 | **한 요청에 여러 메서드 호출**, 앞 결과를 뒤 호출이 참조(back-reference) |
| 실시간 알림 | 없음 | IDLE(15번) | EventSource 또는 웹 푸시(15번) |
| 발송 | 따로 SMTP | 따로 SMTP | `EmailSubmission` 객체로 **같은 API에서 발송** |

**사이트 API와 비교하면**
- 사이트의 `GET /v1/folders`, `GET /v1/folders/{id}/messages`는 JMAP의 `Mailbox/get`, `Email/query` + `Email/get`에 해당해요.
- JMAP은 사이트 설계에 없는 **증분 동기화**(`/changes`)를 표준으로 갖고 있어요. 모바일 앱이 다시 접속할 때 "전체 목록"이 아니라 "바뀐 것만" 받으려면 이런 커서가 꼭 필요해요. 같은 아이디어가 15장(→ [15장 답변 9번](../Ch15/answers.md#9-알림을-받은-클라이언트는-무엇이-바뀌었는지-어떻게-알아내나요-커서cursor와-변경-저널은-무엇인가요))과 12장(→ [12장 답변 10번](../Ch12/answers.md#10-오프라인이었던-기기는-무엇을-기준으로-밀린-메시지를-가져오나요-기기가-여러-대면-커서를-어떻게-관리하나요))에도 나와요.
- 사이트의 "HTTP API로 바꾸면 확장이 쉽다"는 판단은 맞지만, 서드파티 메일 앱까지 지원하려면 결국 **IMAP/SMTP 게이트웨이**를 같이 둬야 해요(notes 「분산 메일 서버」도 그렇게 말해요).

(출처: [RFC 9051 (IMAP4rev2)](https://www.rfc-editor.org/rfc/rfc9051.html), [RFC 8620 (JMAP Core)](https://www.rfc-editor.org/rfc/rfc8620.html), [RFC 8621 (JMAP for Mail)](https://www.rfc-editor.org/rfc/rfc8621.html), [RFC 1939 (POP3)](https://www.rfc-editor.org/rfc/rfc1939.html))

---

## 5. 메일 헤더와 MIME 구조는 실제로 어떻게 생겼나요? 첨부 파일은 원문 안에 어떻게 들어가 있나요?

"첨부는 Base64로 인코딩돼 약 33% 커진다"는 내용은 notes에 있어요. (→ [notes.md 「첨부 파일」](notes.md#첨부-파일))

메일 원문은 **헤더 + 빈 줄 + 본문**인 텍스트예요. 첨부가 있으면 본문이 `multipart/mixed`가 되고, **경계 문자열(boundary)**로 여러 부분을 나눠요.

```
From: Alice <alice@outlook.example>
Subject: =?utf-8?b?7ZqM7J2YIOyekOujjA==?=      ← 한글 제목은 인코딩된 단어(RFC 2047)
Message-ID: <m1@outlook.example>
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary="BOUNDARY"

--BOUNDARY
Content-Type: text/plain; charset="utf-8"
Content-Transfer-Encoding: 8bit

자료 첨부합니다.
--BOUNDARY
Content-Type: application/pdf
Content-Transfer-Encoding: base64
Content-Disposition: attachment; filename="report.pdf"

AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDEyMzQ1Njc4
...
--BOUNDARY--
```

파이썬 표준 라이브러리 `email`로 이런 메일을 만들고 다시 파싱해 볼게요.

```python
from email.message import EmailMessage
from email import message_from_bytes, policy

msg = EmailMessage()
msg["From"] = "Alice <alice@outlook.example>"
msg["To"] = "Bob <bob@gmail.example>"
msg["Subject"] = "회의 자료"
msg["Date"] = "Tue, 22 Dec 2026 10:00:00 +0900"
msg["Message-ID"] = "<m1@outlook.example>"
msg.set_content("자료 첨부합니다.")
data = bytes(range(256)) * 300                     # 76,800바이트짜리 가짜 PDF
msg.add_attachment(data, maintype="application", subtype="pdf", filename="report.pdf")
msg.set_boundary("BOUNDARY")                       # 실행할 때마다 같게 고정

raw = msg.as_bytes()
print("Subject 원문:", [l for l in raw.split(b"\n") if l.startswith(b"Subject")][0].decode())

parsed = message_from_bytes(raw, policy=policy.default)
print("디코딩한 Subject:", parsed["Subject"])
for part in parsed.walk():
    print(f"  {part.get_content_type():<17} {part.get('Content-Transfer-Encoding', '-'):<7} "
          f"{part.get_filename() or ''}")

att = next(parsed.iter_attachments())
encoded = att.get_payload()                         # 원문 속 Base64 문자열
print(f"첨부 원본 {len(att.get_content()):,}B → 원문 속 Base64 {len(encoded):,}B "
      f"(줄바꿈 포함 {len(encoded)/len(data):.3f}배), 메일 전체 {len(raw):,}B")
```

실행 결과:
```
Subject 원문: Subject: =?utf-8?b?7ZqM7J2YIOyekOujjA==?=
디코딩한 Subject: 회의 자료
  multipart/mixed   -       
  text/plain        8bit    
  application/pdf   base64  report.pdf
첨부 원본 76,800B → 원문 속 Base64 103,748B (줄바꿈 포함 1.351배), 메일 전체 104,269B
```

**읽는 법**
- Base64 자체는 4/3배(1.333)인데, 76글자마다 줄바꿈이 들어가서 **약 1.35배**가 돼요. 25MB 제한은 보통 이 **인코딩된 크기**에 걸려요.
- 수신 흐름에서 "큰 첨부는 객체 저장소에 바로 저장"(notes 수신 흐름 ③)한다는 건, SMTP 서버가 이 MIME 부분을 **디코딩해서 원본 바이트로** 저장하고 메타데이터에는 참조만 남긴다는 뜻이에요. 그래야 저장 공간이 약 26% 줄고(1 − 1/1.351), 11번의 해시 기반 중복 제거도 가능해요.
- 원문(RFC 5322 형식) 전체를 따로 보관하는 서비스도 많아요. DKIM 검증(6번)과 "원본 보기", 법적 보존에 원문이 필요하기 때문이에요.

(출처: [RFC 2045 (MIME)](https://www.rfc-editor.org/rfc/rfc2045.html), [RFC 2047 (헤더의 비ASCII 문자)](https://www.rfc-editor.org/rfc/rfc2047.html), [Python 문서: email 패키지](https://docs.python.org/3/library/email.html))

---

## 6. 받는 쪽 서버는 SPF, DKIM, DMARC를 어떻게 검사하나요? 전달(forwarding)이나 메일링 리스트에서 인증이 깨지는 문제와 ARC는 무엇인가요?

세 기술이 무엇을 증명하는지, 대형 메일 업체의 대량 발신자 요건은 10장 답변에 정리돼 있어요. (→ [10장 답변 11번](../Ch10/answers.md#11-이메일이-스팸함에-가지-않게-하려면-무엇이-필요한가요-spf-dkim-dmarc-대량-발신자-요건), [notes.md 「이메일 전달 가능성」](notes.md#이메일-전달-가능성-email-deliverability)) 여기서는 이 장의 **수신 흐름**(SMTP 서버 → 메일 처리 워커) 안에서 검사가 어떻게 일어나는지 봐요.

**수신 서버의 검사 순서**

| 단계 | 언제 | 무엇을 보나요 |
|---|---|---|
| **SPF** | `MAIL FROM` 직후 가능 | 봉투 발신자(`MAIL FROM`) 도메인의 SPF 레코드에 **접속한 IP**가 있나 |
| **DKIM** | `DATA` 받은 뒤 | `DKIM-Signature` 헤더의 `d=` 도메인 DNS에서 공개 키를 가져와 서명 검증 |
| **DMARC** | 둘 다 끝난 뒤 | 헤더 `From:` 도메인과 **정렬(aligned)**된 SPF 또는 DKIM **통과가 하나라도** 있나. 없으면 `_dmarc` 정책(`none`/`quarantine`/`reject`)대로 처리 |
| **기록** | 저장 전 | 결과를 `Authentication-Results` 헤더(RFC 8601)로 메일 맨 위에 붙여요. 이후 스팸 필터(7번)와 UI(경고 배너)가 이 헤더를 써요 |

`reject` 정책이면 SMTP 단계에서 `550 5.7.x`로 거부할 수 있고, `quarantine`이면 받아서 스팸함에 넣어요.

**전달·메일링 리스트에서 깨지는 이유**

| 상황 | SPF | DKIM |
|---|---|---|
| **단순 전달**(밥이 회사 메일을 Gmail로 자동 전달) | **실패**: 이제 회사 서버 IP가 접속하는데, 원래 발신 도메인의 SPF에는 없어요 | 본문을 안 건드리면 **통과** |
| **메일링 리스트**(제목에 `[list]` 붙이기, 꼬리말 추가) | 실패 | 서명 범위가 바뀌어 **실패** |

둘 다 실패하면 DMARC도 실패해서, 원래 발신자가 `p=reject`인 메일은 정상인데도 거부돼요.

**ARC (Authenticated Received Chain, RFC 8617)**
- 중간 서버(전달자, 리스트 서버)가 **"내가 받았을 때는 인증이 이랬다"**는 결과를 `ARC-Authentication-Results`에 적고, `ARC-Message-Signature`, `ARC-Seal`로 **서명해서** 붙여요. 여러 번 거치면 체인이 쌓여요.
- 최종 수신 서버는 **그 중간 서버를 신뢰한다면** DMARC가 실패해도 ARC 기록을 보고 받아줄 수 있어요. 신뢰 여부는 수신 서버가 정해요(ARC 자체가 통과를 강제하지 않아요).
- RFC 8617은 **실험적(Experimental)** 문서예요. 그래도 Google 발신자 가이드는 메일을 정기적으로 전달하는 쪽에 ARC 헤더를 붙이라고 권해요.

**DMARC 표준이 바뀌었어요 (2026년 5월)**
- 기존 DMARC 문서 RFC 7489는 정보성(Informational) 문서였는데, 2026년 5월 **RFC 9989**(본체)·**RFC 9990**(집계 보고)·**RFC 9991**(실패 보고)이 표준 트랙으로 나오면서 대체됐어요.
- 주요 변화: `pct`, `rf`, `ri` 태그 폐기, 존재하지 않는 하위 도메인용 `np` 태그 추가, "조직 도메인"을 찾을 때 Public Suffix List 대신 **DNS 트리 워크** 사용, SPF 정렬은 `MAIL FROM`만 보고 HELO로 대체하지 않음.
- 실무 영향은 크지 않아요. 기존 `v=DMARC1; p=...` 레코드는 그대로 동작해요.

(출처: [RFC 8617 (ARC)](https://www.rfc-editor.org/rfc/rfc8617.html), [RFC 8601 (Authentication-Results)](https://www.rfc-editor.org/rfc/rfc8601.html), [RFC 9989 (DMARC)](https://www.rfc-editor.org/rfc/rfc9989.html), [DMARC.org: IETF Publishes Updated DMARC Specification (2026-05)](https://dmarc.org/2026/05/ietf-publishes-updated-dmarc-specification/), [Google: Email sender guidelines](https://support.google.com/a/answer/81126))

---

## 7. 받는 쪽 스팸 필터는 어떤 단계로 동작하나요? DNSBL, 그레이리스팅, 콘텐츠·평판 기반 분류는 각각 무엇인가요?

notes의 수신 흐름에는 "SMTP 서버가 수신 정책 적용 → 메일 처리 워커가 스팸·바이러스 검사"라고만 있어요. (→ [notes.md 「이메일 수신 흐름」](notes.md#이메일-수신-흐름)) 실제로는 **싼 검사부터 먼저** 해서, 비싼 검사(본문 분석)까지 가는 메일 수를 줄여요.

| 단계 | 어디서 | 검사 | 비용 |
|---|---|---|---|
| ① 연결 | SMTP 서버, `EHLO` 전후 | 접속 IP를 **DNSBL**에 조회, 역방향 DNS(PTR) 유무, IP별 **처리율 제한** | 아주 쌈 (DNS 조회 1번) |
| ② 봉투 | `MAIL FROM`/`RCPT TO` | 없는 수신자면 즉시 `550 5.1.1`, SPF, **그레이리스팅** | 쌈 |
| ③ 본문 수신 직후 | SMTP 서버 | 크기 제한, DKIM/DMARC(6번), 바이러스 검사 | 보통 |
| ④ 분류 | 메일 처리 워커 | **콘텐츠 + 평판 기반 분류기**(머신러닝), URL·첨부 검사 | 비쌈 |
| ⑤ 사후 | 사용자 | "스팸 신고"/"스팸 아님" → 학습 데이터 + 발신자 평판 반영 | - |

**DNSBL (DNS 기반 차단 목록, RFC 5782)**
- IP `192.0.2.99`를 확인하려면 순서를 뒤집어 `99.2.0.192.<목록도메인>`의 A 레코드를 조회해요. 응답이 있으면(보통 `127.0.0.x`) 목록에 있는 거예요.
- DNS라서 **캐시가 되고 빠르다**는 게 장점이에요. 목록 운영자마다 기준이 달라 하나만 맹신하지 않고 점수로 합쳐요.

**그레이리스팅 (RFC 6647)**
- 처음 보는 (IP, 발신자, 수신자) 조합이면 일부러 `451 4.7.1`(일시 실패)로 거절해요.
- 정상 메일 서버는 8번처럼 **나중에 재시도**하므로 몇 분 늦게 들어와요. 재시도를 안 하는 단순 스팸 발송기는 걸러져요.
- 대가는 **첫 메일 지연**이에요. OTP 메일이 늦어지는 원인이 되기도 해서, 대형 서비스는 평판이 좋은 발송자에게는 적용하지 않는 식으로 조절해요.

**콘텐츠·평판 기반 분류**
- 고전적인 방법은 Paul Graham이 2002년 「A Plan for Spam」에서 대중화한 **베이지안 필터**예요. 단어별로 "스팸에 나올 확률"을 학습해 메일의 스팸 확률을 계산해요.
- 지금 대형 서비스는 본문뿐 아니라 **발신 IP·도메인 평판, 인증 결과, 사용자 신고율, 링크 도메인의 나이** 같은 신호를 함께 쓰는 머신러닝 모델을 써요. Google은 2019년 TensorFlow 기반 분류기를 추가해 **하루 1억 통의 스팸을 더** 막게 됐다고 발표했어요(이미지 스팸, 숨겨진 콘텐츠, 새로 만든 도메인 등).
- 이 장의 설계에서는 ④가 **메일 처리 워커** 자리예요. 수신 큐 덕분에 분류기가 느려져도 SMTP 서버는 계속 메일을 받을 수 있어요.

**우리 서비스가 발신자일 때(같은 서비스 사용자끼리)도** notes 발송 흐름 ③처럼 스팸 검사를 해요. 내부 계정이 탈취돼 스팸을 뿌리면 우리 IP 평판(9번)이 떨어지기 때문이에요.

(출처: [RFC 5782 (DNSBL)](https://www.rfc-editor.org/rfc/rfc5782.html), [RFC 6647 (Greylisting)](https://www.rfc-editor.org/rfc/rfc6647.html), [Paul Graham, A Plan for Spam (2002)](https://www.paulgraham.com/spam.html), [Google Workspace 블로그: ridding Gmail of 100 million more spam messages with TensorFlow (2019)](https://workspace.google.com/blog/product-announcements/ridding-gmail-of-100-million-more-spam-messages-with-tensorflow))

---

## 8. 발송이 실패하면 어떻게 하나요? 4xx와 5xx, 반송(bounce)과 지연(deferral)은 어떻게 다르고, 얼마나 오래 재시도하나요?

notes는 "수신 서버가 다운되면 지수적 백오프로 재시도하고, 발송 큐 크기를 모니터링한다"고 했어요. (→ [notes.md 「이메일 발송 흐름」](notes.md#이메일-발송-흐름)) 재시도 큐와 DLQ의 일반 구조는 10장 답변에 있어요. (→ [10장 답변 6번](../Ch10/answers.md#6-제3자-서비스가-실패하면-어떤-오류는-재시도하고-어떤-오류는-버리나요-재시도-큐와-dlq는-어떻게-구성하나요)) 여기서는 **SMTP 고유의 규칙**을 정리해요.

| | **지연 (deferral)** | **반송 (bounce)** |
|---|---|---|
| 원인 | **4xx** 응답, 연결 실패, 타임아웃 | **5xx** 응답, 또는 재시도 기간 초과 |
| 처리 | 발송 큐에 남겨두고 **나중에 재시도** | 재시도 안 함. 원래 발신자에게 **전달 실패 알림(DSN, RFC 3464)**을 보내요 |
| 예 | `451 4.7.1` 그레이리스팅(7번), `421` 처리율 제한, `452 4.2.2` 메일함 꽉 참 | `550 5.1.1` 없는 주소, `550 5.7.1` 정책 거부 |

**향상된 상태 코드 (RFC 3463)** `클래스.주제.세부` 형식이에요. 첫 숫자가 2/4/5로 성공/일시/영구를 나타내고, `X.1.1`(없는 수신자), `X.2.2`(메일함 꽉 참), `X.4.7`(전달 시간 초과), `X.7.1`(전달 거부)처럼 원인을 알려줘요. 같은 "메일함 꽉 참"이어도 서버에 따라 4.2.2나 5.2.2로 와요.

**얼마나 재시도하나요? (RFC 5321 4.5.4.1절)**
- 재시도 간격은 **일반적으로 30분 이상**이 좋지만, 실패 원인을 알 수 있으면 더 정교한 전략이 낫다고 해요.
- 포기하기까지는 **보통 4~5일 이상** 기다려야 한다고 해요.
- 참고로 Postfix 기본값은 최소 백오프 300초, 최대 백오프 4,000초, 큐 보관 **5일**이에요.

```python
from datetime import timedelta

def classify(reply):
    code, rest = reply.split(" ", 1)
    enhanced = rest.split(" ", 1)[0] if rest[:2] in ("4.", "5.") else ""
    if code[0] == "2":
        return "성공 → 보낸 편지함 상태 '전달됨'"
    if code[0] == "4":
        return f"일시 실패({enhanced or code}) → 큐에 남기고 재시도"
    if enhanced == "5.1.1":
        return "영구 실패(없는 주소) → 반송 + 억제 목록"
    if enhanced.startswith("5.7"):
        return "영구 실패(정책·평판 거부) → 반송 + 발송 쪽 점검"
    return f"영구 실패({enhanced or code}) → 반송"

for r in ["250 2.0.0 OK",
          "451 4.7.1 Greylisted, try again later",
          "452 4.2.2 Mailbox full",
          "550 5.1.1 User unknown",
          "550 5.7.1 Message rejected by policy",
          "554 Transaction failed"]:
    print(f"{r:<40} {classify(r)}")

# 재시도 일정: 첫 재시도 5분, 이후 2배, 간격 상한 4시간, 5일 넘으면 포기 (RFC 5321: 4~5일 이상)
waits, t, w = [], timedelta(), timedelta(minutes=5)
while t + w <= timedelta(days=5):
    t += w
    waits.append(t)
    w = min(w * 2, timedelta(hours=4))
fmt = lambda d: f"{d.days}일 {d.seconds // 3600}시간 {d.seconds % 3600 // 60}분"
print(f"재시도 {len(waits)}회, 처음 7회:", ", ".join(fmt(x) for x in waits[:7]))
print("마지막 재시도:", fmt(waits[-1]), "→ 이후 '전달 실패' 반송(DSN, X.4.7 Delivery time expired)")
```

실행 결과:
```
250 2.0.0 OK                             성공 → 보낸 편지함 상태 '전달됨'
451 4.7.1 Greylisted, try again later    일시 실패(4.7.1) → 큐에 남기고 재시도
452 4.2.2 Mailbox full                   일시 실패(4.2.2) → 큐에 남기고 재시도
550 5.1.1 User unknown                   영구 실패(없는 주소) → 반송 + 억제 목록
550 5.7.1 Message rejected by policy     영구 실패(정책·평판 거부) → 반송 + 발송 쪽 점검
554 Transaction failed                   영구 실패(554) → 반송
재시도 34회, 처음 7회: 0일 0시간 5분, 0일 0시간 15분, 0일 0시간 35분, 0일 1시간 15분, 0일 2시간 35분, 0일 5시간 15분, 0일 9시간 15분
마지막 재시도: 4일 21시간 15분 → 이후 '전달 실패' 반송(DSN, X.4.7 Delivery time expired)
```

**설계 포인트**
- 첫 재시도를 짧게(5분) 잡은 건 **그레이리스팅** 때문이에요. 처음 몇 분 안에 다시 오면 대부분 통과해요. 이후에는 간격을 늘려 수신 서버를 괴롭히지 않아요.
- **재시도 대기 메일은 발송 큐를 막으면 안 돼요.** 5일 동안 큐 맨 앞에 남아 있으면 새 메일이 밀려요. 그래서 실제 MTA는 "활성 큐"와 "지연 큐"를 나누고, 지연 메일은 다음 시도 시각이 되면 다시 꺼내요. 10장 16번의 **지연 큐/예약 저장소**와 같은 구조예요.
- **같은 수신 도메인 단위로 묶어서** 제어해요. gmail.com이 `421`로 속도를 줄이라고 하면 그 도메인 앞 메일 전체의 속도를 낮춰야지, 메일마다 따로 재시도하면 더 심하게 막혀요.
- **반송 메일 자체**는 봉투 발신자를 비운 `MAIL FROM:<>`(null reverse-path)로 보내요. 반송에 대한 반송이 무한히 오가는 걸 막기 위해서예요(RFC 5321 4.5.5절).
- **백스캐터(backscatter) 주의:** 일단 받고 나서 나중에 거부하면, 위조된 발신 주소(엉뚱한 사람)에게 반송이 가요. 그래서 거부할 메일은 가능한 한 **SMTP 대화 중에(5xx로)** 거부해요. 7번에서 싼 검사를 앞에 두는 이유이기도 해요.
- `5.1.1` 하드 바운스는 **억제 목록**에 넣어 다시 보내지 않아요. 없는 주소로 계속 보내면 평판이 떨어져요(9번).

(출처: [RFC 5321 4.5.4.1절·4.5.5절](https://www.rfc-editor.org/rfc/rfc5321.html#section-4.5.4.1), [RFC 3463 (Enhanced Status Codes)](https://www.rfc-editor.org/rfc/rfc3463.html), [RFC 3464 (DSN)](https://www.rfc-editor.org/rfc/rfc3464.html), [Postfix postconf(5)](https://www.postfix.org/postconf.5.html#maximal_queue_lifetime))

---

## 9. IP 평판은 어떻게 쌓이고, 워밍업은 실제로 어떻게 하나요? 평판은 어디서 확인하나요?

전용 IP, 메일 분류, 워밍업(2~6주), 피드백 루프는 notes에 있어요. (→ [notes.md 「이메일 전달 가능성」](notes.md#이메일-전달-가능성-email-deliverability))

**평판은 무엇으로 정해지나요?** 메일 업체가 계산식을 공개하지는 않지만, 공개된 가이드에서 공통으로 보는 신호는 이래요.

| 신호 | 나쁘게 보이는 경우 |
|---|---|
| **스팸 신고율** | Gmail·Yahoo 기준 0.3% 이상(→ [10장 답변 11번](../Ch10/answers.md#11-이메일이-스팸함에-가지-않게-하려면-무엇이-필요한가요-spf-dkim-dmarc-대량-발신자-요건)) |
| **없는 주소 비율(하드 바운스)** | 오래된·구매한 주소 목록으로 보낼 때 |
| **스팸 트랩** 적중 | 아무도 쓰지 않는 함정 주소에 보냈다 = 목록 관리가 안 됨 |
| **인증·인프라** | SPF/DKIM/DMARC 실패, PTR(역방향 DNS) 없음, TLS 미사용 |
| **발송량의 급변** | 이력 없는 IP에서 갑자기 대량 발송 |
| **사용자 반응** | 열지 않고 삭제, "스팸 아님" 표시(좋은 신호) |

평판은 **IP와 도메인 둘 다**에 쌓여요. 요즘은 IP를 바꿔도 도메인 평판이 따라오기 때문에, 마케팅 메일을 다른 **서브도메인**으로 분리하는 것(notes의 "메일 분류")도 함께 해요.

**워밍업은 어떻게 하나요? (Amazon SES 문서 기준)**
- 새 IP에서는 발송량을 **점진적으로** 늘려요. 메일 업체에 따라 **2주면 되기도 하고 6주까지 걸리기도** 한다고 해요. notes의 "2~6주"와 같아요.
- 워밍업 중에는 **가장 활발한 사용자**에게 먼저 보내서 신고율을 낮게 유지하고, 차단·속도 제한 응답(8번의 4xx)이 늘면 **양을 줄여요.**
- SES의 자동 워밍업은 새 전용 IP와 기존 IP(또는 공유 IP)에 트래픽을 나눠 보내면서 전용 IP 비율을 **45일에 걸쳐** 시간 기준으로 올려요.
- 워밍업이 끝난 뒤에도 평판을 유지하려면 메일 업체별로 **하루 1,000통 정도는 꾸준히** 보내라고 권해요. 오래 쉬면 다시 "이력 없는 IP"가 돼요.

**이 장의 설계로 옮기면** SMTP 발송 워커가 **IP 풀**(거래 메일용, 마케팅용, 워밍업 중)을 알고, 수신 도메인별·IP별로 **시간당 발송 한도**를 지키며 보내야 해요. 한도를 넘는 메일은 지연 큐(8번)로 돌려요.

**평판은 어디서 확인하나요?**
- **Google Postmaster Tools:** 우리 도메인을 인증하면 Gmail 기준 스팸 신고율, 인증 통과율, 전달 오류 등을 보여줘요.
- **Microsoft SNDS:** Outlook.com 기준으로 우리 IP의 발송량, 필터 결과, 스팸 트랩 적중을 보여줘요.
- 직접 보는 지표: 업체별 **4xx/5xx 비율**, 반송률, 피드백 루프 신고 수. 이 값이 갑자기 오르면 발송을 늦추는 자동 장치를 둬요.

(출처: [Amazon SES: Warming up dedicated IP addresses](https://docs.aws.amazon.com/ses/latest/dg/dedicated-ip-warming.html), [Google: Email sender guidelines](https://support.google.com/a/answer/81126), [Google Postmaster Tools](https://postmaster.google.com/), [Microsoft SNDS](https://sendersupport.olc.protection.outlook.com/snds/))

---

## 10. 대화 스레드는 Message-ID, In-Reply-To, References로 어떻게 만드나요? JWZ 알고리즘과 Gmail은 어떻게 묶나요?

세 헤더의 뜻과, 사이트 예시의 `References`에 자기 자신 ID가 들어간 오류는 notes에 있어요. (→ [notes.md 「데이터 모델」의 대화 스레드](notes.md#데이터-모델))

**답장할 때 헤더를 만드는 규칙 (RFC 5322 3.6.4절)**
- `In-Reply-To` = 부모의 `Message-ID`
- `References` = 부모의 `References` + 부모의 `Message-ID` (부모에 `References`가 없으면 부모의 `In-Reply-To` + `Message-ID`)

그래서 `References`의 **마지막 ID가 직접 부모**, 첫 ID가 스레드의 **루트**예요.

**JWZ 알고리즘** Netscape 메일 개발자 Jamie Zawinski가 정리한 방법으로, IMAP의 `THREAD=REFERENCES`(RFC 5256)도 이걸 바탕으로 해요. 핵심 단계만 뽑으면 이래요.
1. 모든 Message-ID에 대해 **컨테이너**를 만들어요. 우리 메일함에 없는 메일(다른 사람에게만 간 중간 답장)도 **빈 컨테이너**로 자리를 만들어요.
2. 각 메일의 `References`를 따라 조상끼리 부모-자식으로 연결하고, 메일 자신을 마지막 ID 밑에 붙여요. `References`가 없으면 `In-Reply-To`를 써요.
3. 부모가 없는 컨테이너가 루트예요. 필요 없는 빈 컨테이너는 정리해요.
4. 마지막으로(원문의 5단계) `Re:`, `Fwd:`를 뗀 **제목이 같은 루트끼리 합쳐요.** 답장 헤더를 지우는 클라이언트를 위한 보완이에요.

```python
import re

# (Message-ID, In-Reply-To, References, Subject) — m2는 우리 메일함에 없는 메일
mails = [
    ("<m1@a>", None,     "",                   "점심 메뉴"),
    ("<m3@c>", "<m2@b>", "<m1@a> <m2@b>",      "Re: Re: 점심 메뉴"),
    ("<m4@a>", "<m1@a>", "<m1@a>",             "Re: 점심 메뉴"),
    ("<m5@d>", None,     "",                   "Re: 점심 메뉴"),   # 답장 헤더를 지운 클라이언트
    ("<m6@e>", None,     "",                   "주간 보고"),
]

ids = lambda s: re.findall(r"<[^>]+>", s or "")
parent, subject = {}, {}
for mid, irt, refs, subj in mails:
    chain = ids(refs) or ids(irt)              # References 우선, 없으면 In-Reply-To
    for a, b in zip(chain, chain[1:]):         # 조상끼리도 연결 (JWZ 1단계)
        parent.setdefault(b, a)
    if chain:
        parent[mid] = chain[-1]                # 마지막 ID가 직접 부모
    subject[mid] = subj

def root(m):
    while m in parent:
        m = parent[m]
    return m

base = lambda s: re.sub(r"^((re|fwd?)\s*:\s*)+", "", s, flags=re.I)   # JWZ 5단계용
threads = {}
for mid, *_ in mails:
    threads.setdefault(root(mid), []).append(mid)

by_subject = {}
for r, members in threads.items():
    key = base(subject.get(r) or subject[members[0]])
    by_subject.setdefault(key, []).extend(members)

def show(m, depth=0):
    label = subject.get(m, "(없는 메일: 빈 자리)")
    print("  " * depth + f"{m} {label}")
    for c in sorted(k for k, p in parent.items() if p == m):
        show(c, depth + 1)

print("1) 헤더로만 묶은 스레드:", len(threads))
for r in threads:
    show(r)
print("2) 제목까지 합친 스레드:", {k: len(v) for k, v in by_subject.items()})
```

실행 결과:
```
1) 헤더로만 묶은 스레드: 3
<m1@a> 점심 메뉴
  <m2@b> (없는 메일: 빈 자리)
    <m3@c> Re: Re: 점심 메뉴
  <m4@a> Re: 점심 메뉴
<m5@d> Re: 점심 메뉴
<m6@e> 주간 보고
2) 제목까지 합친 스레드: {'점심 메뉴': 4, '주간 보고': 1}
```

**읽는 법**
- `m3`는 부모 `m2`를 받은 적이 없어도 `References`에 루트 `m1`이 있어서 **같은 스레드**로 들어가요. `In-Reply-To`만 봤다면 따로 떨어졌을 거예요. 사이트 예시처럼 `References`를 잘못 채우면 이 장점이 사라져요.
- `m5`는 헤더가 없어서 제목 병합으로만 합쳐져요. 하지만 제목만으로 합치면 "Re: 안녕하세요"처럼 흔한 제목의 **남남 메일이 섞이는** 문제가 생겨요.

**Gmail은 어떻게 하나요?**
- 2019년 Google은 규칙을 강화해서, 들어온 메일에 `References` 헤더가 **있으면** 그것이 이전 메일 ID를 가리켜야 스레드로 묶는다고 발표했어요. 같은 발신자가 같은 제목으로 보낸 알림 메일이 명시적 참조 없이 묶이던 문제를 줄이려는 거예요.
- Gmail API로 기존 스레드에 메일을 넣을 때도 `threadId` 지정, RFC 형식의 `References`/`In-Reply-To`, **제목 일치**를 요구해요.
- Gmail 도움말 기준으로 **제목이 바뀌거나 대화가 100통을 넘으면** 새 대화로 나뉘어요.

**저장소 설계로 옮기면** 수신 시 메일 처리 워커가 `References`로 `thread_id`를 정해 저장하면(루트 ID → `thread_id` 조회 테이블 하나), 조회할 때는 `PRIMARY KEY ((user_id, thread_id), email_id)` 같은 테이블에서 한 번에 읽을 수 있어요. 부모보다 자식이 먼저 도착하면 나중에 스레드를 **합치는** 처리가 필요해요.

(출처: [RFC 5322 3.6.4절](https://www.rfc-editor.org/rfc/rfc5322#section-3.6.4), [Jamie Zawinski, Message Threading](https://www.jwz.org/doc/threading.html), [RFC 5256 (IMAP SORT and THREAD)](https://www.rfc-editor.org/rfc/rfc5256.html), [Google Workspace Updates: Threading changes in Gmail conversation view (2019)](https://workspaceupdates.googleblog.com/2019/03/threading-changes-in-gmail-conversation-view.html), [Gmail API: Manage threads](https://developers.google.com/workspace/gmail/api/guides/threads), [Gmail 도움말: 대화로 묶기](https://support.google.com/mail/answer/5900?hl=en))

---

## 11. 첨부 파일을 객체 저장소에 둘 때 중복 제거는 어떻게 하나요? 원본 파일은 언제 지워도 안전한가요?

"내용 해시를 키로 한 번만 저장하고 참조 카운트를 관리한다"는 기본 아이디어는 notes에 있어요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-step-4-wrap-up)) 해시 충돌 걱정과 사용자 간 중복 제거의 프라이버시 문제는 15장 답변에 자세히 있어요. (→ [15장 답변 4번](../Ch15/answers.md#4-해시로-중복을-제거하면-해시-충돌은-걱정하지-않아도-되나요-어떤-해시-함수를-써야-하나요), [5번](../Ch15/answers.md#5-사용자-간-중복-제거는-왜-보안프라이버시-문제가-되나요-어떻게-막나요))

메일은 **같은 첨부가 한꺼번에 여러 사람에게** 가는 경우가 많아서(전사 공지에 PDF 하나, 수신자 1,000명) 효과가 커요. 사이트 데이터 모델은 `user_id`로 파티션을 나눠 수신자마다 메일을 따로 저장하므로, 첨부까지 복사하면 1,000배가 돼요.

```python
import hashlib

class AttachmentStore:
    """객체 저장소(블롭) + 메타데이터 DB(참조 카운트)를 흉내 내요."""
    def __init__(self):
        self.blobs, self.refs = {}, {}            # 해시 → 바이트, 해시 → 참조하는 메일 집합

    def put(self, email_id, data):
        key = "sha256/" + hashlib.sha256(data).hexdigest()
        if key not in self.blobs:                 # 처음 보는 내용만 실제로 업로드
            self.blobs[key] = data
        self.refs.setdefault(key, set()).add(email_id)   # 집합이라 재시도해도 두 번 세지 않음
        return key

    def delete_email(self, email_id, key):
        self.refs[key].discard(email_id)
        if not self.refs[key]:                    # 마지막 참조가 사라졌을 때만
            del self.refs[key]                    # 실제로는 유예 기간 뒤 GC가 지워요
            del self.blobs[key]

store = AttachmentStore()
deck = b"%PDF quarterly deck" * 50_000           # 약 950KB
keys = [store.put(f"email-{i}", deck) for i in range(1000)]   # 전사 메일로 1,000명에게
store.put("email-0", deck)                        # 같은 메일의 재시도 → 영향 없음

logical = 1000 * len(deck)
physical = sum(map(len, store.blobs.values()))
print(f"키: {keys[0][:23]}...  같은 키 개수: {len(set(keys))}")
print(f"논리 용량 {logical/1e6:,.0f}MB → 실제 저장 {physical/1e6:,.2f}MB, 참조 {len(store.refs[keys[0]])}개")

for i in range(999):
    store.delete_email(f"email-{i}", keys[0])
print("999명 삭제 후 블롭 남아 있음:", keys[0] in store.blobs)
store.delete_email("email-999", keys[0])
print("마지막 1명 삭제 후 블롭 남아 있음:", keys[0] in store.blobs)
```

실행 결과:
```
키: sha256/8709adae6c1f46ec...  같은 키 개수: 1
논리 용량 950MB → 실제 저장 0.95MB, 참조 1000개
999명 삭제 후 블롭 남아 있음: True
마지막 1명 삭제 후 블롭 남아 있음: False
```

**실제로 어려운 부분**

| 문제 | 왜 생기나요 | 대응 |
|---|---|---|
| **경쟁 조건** | A가 "참조 0 → 삭제"를 하는 순간 B가 같은 해시를 "이미 있음"으로 보고 참조만 추가하면, B의 메일이 **사라진 파일**을 가리켜요 | 즉시 지우지 않고 **삭제 표시 + 유예 기간** 뒤 쓰레기 수집(GC). 24장의 GC와 같은 방식이에요(→ [24장 「쓰레기 수집」](../Ch24/notes.md#쓰레기-수집-garbage-collection)) |
| **카운터 불일치** | 메일 저장과 참조 증가가 다른 저장소라 중간에 죽으면 어긋나요 | 카운터 대신 **(해시, email_id) 참조 행**을 두고, GC가 주기적으로 "참조 행이 없는 블롭"을 찾아요(위 코드의 집합과 같은 생각). 재시도해도 두 번 세지 않아요 |
| **완전 삭제 요구** | 사용자가 휴지통을 비우면 메일은 사라지지만, 다른 사람이 참조 중인 블롭은 남아요 | 사용자 관점에선 정상이에요. GDPR 삭제 요청은 "내 참조"를 지우는 것으로 처리하고, 블롭은 마지막 참조가 사라지면 지워요 |
| **사용자 간 정보 유출** | "이 파일이 이미 있음"이 응답 속도·업로드 생략으로 드러나면, 다른 사람이 가진 파일인지 추측할 수 있어요 | 15장 5번처럼 클라이언트에 중복 여부를 알리지 않고, 업로드는 항상 받은 뒤 **서버 안에서만** 중복 제거 |

- 해시는 **디코딩한 원본 바이트**로 계산해요(5번). Base64 줄바꿈 방식이 다른 메일도 같은 파일로 인식돼요.
- 같은 파일이어도 **암호화 키가 사용자마다 다르면** 중복 제거가 안 돼요. 저장 시 암호화(17번)와 중복 제거는 서로 당기는 관계예요.

(출처: [Python 문서: hashlib](https://docs.python.org/3/library/hashlib.html), 경쟁 조건·GC 방식은 [24장 「쓰레기 수집」](../Ch24/notes.md#쓰레기-수집-garbage-collection) 참고)

---

## 12. Cassandra 메일함 모델에서 메일이 아주 많은 사용자는 파티션이 너무 커지지 않나요? 어떻게 나누나요?

사이트의 테이블들(`emails_by_folder`, `emails_by_user` 등)과 키 설계 정정은 notes에 있어요. (→ [notes.md 「데이터 모델」](notes.md#데이터-모델)) 그런데 사이트 테이블은 파티션 키가 `user_id`나 `(user_id, folder_id)`뿐이라 **한 사용자의 모든 메일이 한 파티션에 영원히 쌓여요.**

**Cassandra의 한계는 무엇인가요?**
- Apache Cassandra 공식 문서가 밝히는 **하드 한도는 파티션당 셀(값) 20억 개**이고, "그 전에 성능 문제를 겪을 가능성이 높다"고 해요.
- 흔히 쓰는 "파티션 100MB 이하"는 공식 하드 한도가 아니라 **업계 경험칙**이에요(Azure Cosmos DB 문서 등이 이 기준을 언급해요). 큰 파티션은 컴팩션·복구·읽기에서 한 노드에 부하를 몰아요.

```python
KB, MB = 1_000, 1_000_000
LIMIT = 100 * MB                    # 커뮤니티 경험칙: 파티션 100MB 안팎 이하

def size(mails_per_day, days, row_bytes):
    return mails_per_day * days * row_bytes

cases = [  # (설명, 하루 수신, 행 크기)
    ("emails_by_folder 목록 행(약 0.5KB)", 40, 0.5 * KB),
    ("emails_by_user 본문 포함(50KB)",     40, 50 * KB),
    ("emails_by_user 본문 포함, 헤비 유저", 400, 50 * KB),
]
print("    1년 통째      월 버킷      일 버킷  테이블/사용자")
for name, n, row in cases:
    y, m, d = (size(n, days, row) for days in (365, 30, 1))
    mark = lambda s: f"{s/MB:,.1f}MB" + ("!" if s > LIMIT else " ")
    print(f"{mark(y):>12}{mark(m):>12}{mark(d):>12}  {name}")

# 월 버킷 키 예: PRIMARY KEY ((user_id, folder_id, bucket), email_id)
from datetime import datetime, timezone
def bucket(ts):                     # TIMEUUID의 시각에서 버킷을 계산
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y%m")
print("버킷 키:", bucket(1_797_300_000), "/ 최근 메일함 화면은 최신 버킷부터 거꾸로 읽어요")
```

실행 결과:
```
    1년 통째      월 버킷      일 버킷  테이블/사용자
      7.3MB       0.6MB       0.0MB   emails_by_folder 목록 행(약 0.5KB)
    730.0MB!     60.0MB       2.0MB   emails_by_user 본문 포함(50KB)
  7,300.0MB!    600.0MB!     20.0MB   emails_by_user 본문 포함, 헤비 유저
버킷 키: 202612 / 최근 메일함 화면은 최신 버킷부터 거꾸로 읽어요
```

(`!`는 100MB 경험칙을 넘는 칸이에요. 하루 40통, 메일당 50KB는 notes 규모 추정의 가정이에요.)

**읽는 법과 대응**
- **목록 테이블**(`emails_by_folder`)은 행이 작아서 10년을 쌓아도 수십 MB예요. 문제는 **본문을 행에 넣는 테이블**(`emails_by_user`)이에요. 평균 사용자도 1년이면 730MB가 돼요.
- **대응 1: 본문을 파티션 밖으로.** 큰 본문은 객체 저장소(또는 별도 블롭 테이블)에 두고 행에는 참조만 둬요. notes의 "본문은 보통 한 번만 읽힌다"는 특성과도 맞아요.
- **대응 2: 시간 버킷.** 파티션 키에 `bucket`(예: `YYYYMM`)을 넣어 `((user_id, folder_id, bucket), email_id)`로 만들어요. 메일함 첫 화면은 **최신 버킷**만 읽으면 되고, 스크롤하면 이전 버킷으로 넘어가요. 버킷 크기는 헤비 유저 기준으로 정하거나, 사용자별로 다르게(예: 메일이 많은 사용자는 일 단위) 둘 수도 있어요.
- **대가:** "이 폴더의 메일 수"나 "안 읽은 메일 전체" 같은 질의는 여러 버킷을 봐야 해요. 그래서 폴더별 **카운터**를 따로 관리해요.
- `read_emails`/`unread_emails`처럼 상태로 나눈 테이블은 메일을 옮길 때마다 삭제가 생겨 **툼스톤**이 쌓여요. 툼스톤이 많은 파티션을 읽으면 느려지므로, 6장의 컴팩션·툼스톤 설명도 함께 봐 두면 좋아요. (→ [6장 답변 15번](../Ch6/answers.md#15-컴팩션은-왜-필요하고-어떤-전략이-있나요-삭제는-어떻게-처리하나요))

(출처: [Apache Cassandra: Refining the data model (partition size)](https://cassandra.apache.org/doc/4.0/cassandra/data_modeling/data_modeling_refining.html), [Microsoft: Partitioning in Azure Cosmos DB for Apache Cassandra](https://learn.microsoft.com/en-us/azure/cosmos-db/cassandra/partitioning))

---

## 13. "메일함마다 리더(주 서버) 하나"는 어떻게 구현하나요? 장애 조치 중 두 서버가 동시에 쓰는 문제(split brain)는 어떻게 막나요?

사이트는 "일관성이 필수라 CAP에서 가용성을 희생하고, 장애 조치 중에는 영향받는 사용자의 동기화·갱신이 잠시 안 된다"고 했어요. 원서는 이를 **메일함마다 주 서버(primary) 하나**를 두는 방식으로 설명해요. (→ [notes.md 「일관성 트레이드오프」](notes.md#일관성-트레이드오프)) CAP와 일관성 모델의 개념은 6장 답변에 있어요. (→ [6장 답변 7번](../Ch6/answers.md#7-강한-일관성-약한-일관성-결과적-일관성은-어떻게-다른가요-내가-쓴-건-내가-읽는다read-your-writes는-어떻게-보장하나요))

**왜 메일함 단위인가요?** 메일 작업은 거의 다 **한 사용자 안에서** 일어나요(notes 「이메일 메타데이터의 특성」). 그래서 전역 합의 없이 **메일함마다 쓰기 담당 하나**만 정하면 그 안에서는 단일 서버처럼 순서가 정해져요. 사용자 10억 명이 10억 개의 독립된 작은 DB인 셈이에요.

**구현 방법**

| 단계 | 방법 |
|---|---|
| **배정** | `user_id` → 샤드 → 그 샤드의 **리더 노드**. 배정 정보는 ZooKeeper/etcd 같은 합의 기반 저장소에 둬요 |
| **리스(lease)** | 리더는 "N초 동안 내가 리더"라는 **임대**를 받고 계속 갱신해요. 갱신이 끊기면 리스가 만료되고 다른 노드가 넘겨받아요 |
| **복제** | 리더가 쓰기를 팔로워에 복제하고, **과반이 확인**하면 커밋해요. 그래야 리더가 죽어도 커밋된 메일이 남아요 |
| **장애 조치** | 이전 리스가 **확실히 만료된 뒤** 새 리더를 세워요. 이 사이가 사이트가 말한 "잠시 사용할 수 없음"이에요 |

같은 생각은 **Bigtable**에도 있어요. Bigtable 논문에 따르면 각 태블릿(tablet, 행 범위)은 **한 번에 한 태블릿 서버에만** 배정되고, 마스터와 Chubby 잠금 서비스가 이 배정을 관리해요. Gmail이 Bigtable을 쓴다는 notes 내용과 연결돼요.

**split brain은 어떻게 막나요?**
- 문제 상황: 이전 리더가 **GC 멈춤이나 네트워크 단절**로 리스가 끝난 줄 모르고 계속 쓰는데, 새 리더도 이미 쓰고 있어요. 같은 메일함에 두 서버가 써서 "지운 메일이 되살아나는" 일이 생겨요.
- **펜싱 토큰(fencing token):** 리더가 바뀔 때마다 1씩 커지는 **세대 번호**(epoch)를 발급하고, 저장소는 **자기가 본 것보다 작은 번호의 쓰기를 거부**해요. 이전 리더가 깨어나 써도 번호가 낮아서 막혀요. Martin Kleppmann이 분산 잠금의 핵심으로 설명한 방법이에요.
- 리스 시간은 시계에 의존하므로 **시계 차이만큼 여유**를 둬요. 새 리더는 이전 리스 만료 후 조금 더 기다렸다가 시작해요.
- Cassandra를 그대로 쓴다면 메일함 단위 직렬화를 위해 **경량 트랜잭션(LWT, Paxos 기반 `IF` 조건부 쓰기)**으로 버전 번호를 비교하며 쓰는 방법도 있지만, 일반 쓰기보다 왕복이 많아 느려요.

**다중 데이터센터에서는** notes 그림처럼 사용자마다 **홈 DC**가 리더를 갖고 다른 DC는 복제본만 가져요. DC 장애 시 다른 DC로 리더를 옮기는데, 비동기 복제라면 **마지막 몇 초의 쓰기가 유실될 수 있어** 동기 복제와의 트레이드오프가 생겨요. (→ [1장 답변 21번](../Ch1/answers.md#21-다중-데이터센터-환경에서-장애-조치와-데이터-일관성은-어떻게-다루나요), [6장 답변 12번](../Ch6/answers.md#12-데이터센터-전체가-죽으면-어떻게-하나요-여러-데이터센터에-복제할-때-일관성은-어떻게-맞추나요))

(출처: [원서 요약 블로그: Design Distributed Email Service (메일함별 단일 primary 설명)](https://suchismita-deb.github.io/post/systemdesign/AlexXuBook2/DesignDistributedEmailService), [Bigtable 논문 (OSDI 2006)](https://research.google/pubs/bigtable-a-distributed-storage-system-for-structured-data/), [Martin Kleppmann, How to do distributed locking (2016)](https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html), [Apache Cassandra: Lightweight transactions (CQL DML)](https://cassandra.apache.org/doc/latest/cassandra/developing/cql/dml.html))

---

## 14. 메일 검색 색인은 사용자별로 어떻게 나누나요? 사용자마다 색인을 따로 만들면 안 되나요?

Elasticsearch + `user_id` 라우팅, Kafka 비동기 색인, LSM 트리 기반 맞춤 엔진은 notes에 있어요. (→ [notes.md 「검색」](notes.md#검색-search)) 채팅 메시지 검색과 E2EE 시 검색 문제는 12장 답변에 있어요. (→ [12장 답변 17번](../Ch12/answers.md#17-메시지-검색은-어떻게-구현하나요-종단-간-암호화를-쓰면-검색은-어떻게-되나요))

**세 가지 나누는 방법**

| 방법 | 장점 | 단점 |
|---|---|---|
| **사용자마다 색인(index) 하나** | 삭제·이전이 쉬움(색인 통째로) | 10억 개의 색인은 불가능해요. Elastic 문서는 노드당 샤드 1,000개 상한, 마스터 노드에 색인 3,000개당 힙 약 1GB를 잡으라고 해요. 작은 샤드가 많으면(**과다 샤딩**) 클러스터가 불안정해져요 |
| **공유 색인 + `user_id` 라우팅** (notes 방식) | 샤드 수는 적게 유지하면서, 검색은 **한 샤드만** 조회 | 한 샤드에 많은 사용자가 섞여요. 모든 질의에 `user_id` 필터를 **반드시** 붙여야 해요(빠뜨리면 남의 메일이 검색돼요) |
| **맞춤 엔진: 사용자별 작은 역색인 파일** | 메일함 저장소와 같은 곳에 두고 사용자 단위로 다룰 수 있음 | 직접 만들어야 해요(notes 「방법 2」) |

**공유 색인을 쓸 때 크기 계획:** Elastic은 샤드를 **10~50GB**, 문서 **2억 개 미만**으로 유지하라고 권해요. 메일이 많은 사용자 한 명이 한 샤드를 차지하면 기울어지므로, 라우팅 값이 여러 샤드로 퍼지게 하는 `routing_partition_size` 같은 옵션을 함께 써요.

**검색이 "사용자 범위·최신순"이라는 게 무슨 뜻인지** 작은 역색인으로 보면 이래요.

```python
import re
from collections import defaultdict

class UserIndex:
    """사용자 한 명의 역색인. 실제로는 user_id로 라우팅된 샤드 안에 있어요."""
    def __init__(self):
        self.postings = defaultdict(set)   # 단어 → email_id 집합
        self.meta = {}                      # email_id → (날짜, 보낸 사람, 읽음)

    def add(self, eid, date, sender, is_read, text):
        self.meta[eid] = (date, sender, is_read)
        for w in set(re.findall(r"\w+", text.lower())):
            self.postings[w].add(eid)

    def delete(self, eid):                  # 삭제도 색인 쓰기예요
        self.meta.pop(eid, None)
        for s in self.postings.values():
            s.discard(eid)

    def search(self, query, sender=None, unread=False):
        ids = set.intersection(*(self.postings[w] for w in query.lower().split()))
        hits = [e for e in ids if e in self.meta
                and (sender is None or self.meta[e][1] == sender)
                and (not unread or not self.meta[e][2])]
        return sorted(hits, key=lambda e: self.meta[e][0], reverse=True)   # 관련도 대신 최신순

indexes = defaultdict(UserIndex)           # user_id → 색인 (검색은 항상 한 사용자 안에서)
indexes["bob"].add("e1", "2026-12-01", "alice", True,  "Q4 budget draft attached")
indexes["bob"].add("e2", "2026-12-15", "carol", False, "Re: Q4 budget numbers")
indexes["bob"].add("e3", "2026-12-20", "alice", False, "budget meeting moved")
indexes["eve"].add("e9", "2026-12-21", "alice", False, "budget leak")      # 남의 메일

print("bob 'budget'            :", indexes["bob"].search("budget"))
print("bob 'q4 budget'         :", indexes["bob"].search("q4 budget"))
print("bob 'budget' from:alice :", indexes["bob"].search("budget", sender="alice"))
print("bob 'budget' is:unread  :", indexes["bob"].search("budget", unread=True))
indexes["bob"].delete("e3")
print("e3 삭제 후 'budget'     :", indexes["bob"].search("budget"))
```

실행 결과:
```
bob 'budget'            : ['e3', 'e2', 'e1']
bob 'q4 budget'         : ['e2', 'e1']
bob 'budget' from:alice : ['e3', 'e1']
bob 'budget' is:unread  : ['e3', 'e2']
e3 삭제 후 'budget'     : ['e2', 'e1']
```

**읽는 법**
- `eve`의 메일 `e9`는 절대 나오지 않아요. 색인 자체가 사용자별이라 필터를 빠뜨릴 수 없는 구조예요. 공유 색인이라면 이 보장을 **코드 규칙**으로 지켜야 해요.
- 결과는 관련도가 아니라 **날짜순**이에요. notes 비교표의 "이메일 검색은 속성 순 정렬" 그대로예요.
- 읽음 표시, 폴더 이동, 삭제가 모두 **색인 갱신**이에요. notes가 "쓰기가 읽기보다 많다"고 한 이유예요. 실제 Elasticsearch에서는 삭제가 바로 지워지지 않고 표시만 했다가 세그먼트 병합 때 정리돼요. LSM 트리 컴팩션과 같은 원리예요.
- **색인 지연:** Kafka 비동기 색인이라 방금 받은 메일이 1~2초 동안 검색에 안 나올 수 있어요. 최근 메일은 메타데이터 DB에서 직접 찾아 합치는 식으로 보완하기도 해요.

(출처: [Elastic: Size your shards](https://www.elastic.co/docs/deploy-manage/production-guidance/optimize-performance/size-shards), [Elastic: _routing field](https://www.elastic.co/docs/reference/elasticsearch/mapping-reference/mapping-routing-field))

---

## 15. 새 메일이 오면 클라이언트는 어떻게 바로 알 수 있나요? IMAP IDLE, JMAP 푸시, Gmail API는 어떻게 다른가요?

사이트 설계는 **실시간 서버(웹소켓, 안 되면 롱 폴링)**로 온라인 사용자에게 푸시하고, 오프라인 사용자는 다시 접속할 때 HTTP로 가져가요. (→ [notes.md 「개략적 설계」](notes.md#개략적-설계), [「이메일 수신 흐름」](notes.md#이메일-수신-흐름)) 웹소켓·롱 폴링·SSE 비교와 수백만 연결 관리는 12장·15장 답변에 있어요. (→ [12장 답변 1번](../Ch12/answers.md#1-폴링-롱-폴링-sse-웹소켓은-각각-언제-쓰나요-채팅에-웹소켓이-꼭-필요한가요), [15장 답변 10번](../Ch15/answers.md#10-알림-서비스에-롱-폴링-웹소켓-sse-중-무엇을-쓰나요-수백만-개-연결은-어떻게-관리하나요))

표준 프로토콜과 실제 서비스는 이렇게 해요.

| 방식 | 연결 | 알림 내용 | 특징 |
|---|---|---|---|
| **IMAP IDLE** (RFC 2177) | 클라이언트가 `IDLE` 명령을 보내고 **TCP 연결을 열어둠** | `* 23 EXISTS` 같은 "메일 수 바뀜" | 서버가 30분 비활동이면 끊을 수 있어서 클라이언트는 **최소 29분마다 다시 IDLE**해야 해요. **폴더 하나만** 감시해요 |
| **JMAP 푸시** (RFC 8620 7절) | ① 열린 앱: **EventSource**(SSE) ② 닫힌 앱: **PushSubscription**으로 등록한 URL(웹 푸시)에 서버가 POST | 객체 종류별 **새 state 문자열**만 | 알림을 받으면 `Email/changes`로 바뀐 것만 가져와요(4번) |
| **Gmail API** | 서버가 **Cloud Pub/Sub** 토픽에 게시 → 우리 백엔드로 전달 | `emailAddress` + 새 `historyId`만 | `history.list`로 바뀐 내용을 가져와요. `watch`는 **최소 7일마다** 갱신(매일 권장), 사용자당 **초당 1건**까지만 알림 |
| **모바일 앱** | APNs/FCM(10장) | "새 메일" 신호(+미리보기) | 앱이 꺼져 있어도 깨울 수 있어요 |

**공통 패턴: "알림은 가볍게, 내용은 따로"**
- 세 방식 모두 알림에는 **"바뀌었다"는 신호와 커서**만 담고, 실제 메일은 클라이언트가 **동기화 API로** 가져가요.
- 이유: 알림은 유실·중복·순서 뒤바뀜이 생길 수 있어요(Gmail도 초당 1건을 넘는 알림은 버린다고 해요). 커서 기반 동기화는 알림을 몇 개 놓쳐도 **다음 동기화에서 따라잡아요.**
- 사이트 설계의 실시간 서버도 이렇게 하면 단순해져요. 메일 본문을 웹소켓으로 밀어 넣는 대신 "새 메일 있음, state=123"만 보내고, 클라이언트가 `GET /v1/...changes?since=122`로 가져가면 실시간 서버가 상태를 덜 가져도 돼요.

**사용자가 여러 기기**를 쓰면 기기마다 연결과 커서가 따로 있어요. 수신 처리 워커는 "이 사용자의 모든 연결"에 신호를 보내야 하므로, 사용자 → 연결된 실시간 서버 목록을 찾는 구조가 필요해요. 12장의 "사용자가 어느 서버에 붙어 있는지 찾기"와 같은 문제예요. (→ [12장 답변 6번](../Ch12/answers.md#6-메시지를-받을-사용자가-어느-채팅-서버에-붙어-있는지-어떻게-찾나요))

(출처: [RFC 2177 (IMAP IDLE)](https://www.rfc-editor.org/rfc/rfc2177.html), [RFC 8620 7절 (JMAP Push)](https://www.rfc-editor.org/rfc/rfc8620.html#section-7), [Gmail API: Push notifications](https://developers.google.com/workspace/gmail/api/guides/push))

---

## 16. 규모 추정을 더 해보면 어떻게 되나요? 수신 QPS, 피크, 복제까지 넣으면 실제 저장 용량은 얼마인가요?

사이트의 계산(발송 약 10만 QPS, 메타데이터 연 730PB, 첨부 연 1,460PB)과 검증은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation)) 사이트는 **발송 QPS**와 **논리 용량**만 계산했는데, 설계에 더 중요한 숫자를 몇 개 더 뽑아 볼게요.

```python
USERS, DAY = 1_000_000_000, 10**5          # 사이트처럼 하루 ≈ 10^5초로 근사
send_per_day, recv_per_day = 10, 40
meta_kb, att_ratio, att_kb = 50, 0.2, 500
PB = 10**12                                 # 1PB = 10^12KB

send_qps = USERS * send_per_day / DAY
recv_qps = USERS * recv_per_day / DAY
print(f"발송 평균 {send_qps:,.0f} QPS, 피크(×3 가정) {send_qps*3:,.0f} QPS")
print(f"수신 평균 {recv_qps:,.0f} QPS → 메타 DB 쓰기·검색 색인·실시간 푸시가 모두 이 속도")

mails = USERS * recv_per_day * 365
meta = mails * meta_kb / PB
att = mails * att_ratio * att_kb / PB
print(f"연간 논리 용량: 메타데이터 {meta:,.0f}PB + 첨부 {att:,.0f}PB = {meta+att:,.0f}PB")

meta_phys = meta * 3                        # 메타 DB: 3중 복제
att_ec = att * 12 / 8                       # 첨부: 8+4 소거 코드(24장)
for dedup in (0.0, 0.3):                    # 첨부 중복 제거 비율 가정
    att_phys = att_ec * (1 - dedup)
    print(f"중복 제거 {dedup:.0%}: 메타 {meta_phys:,.0f}PB + 첨부 {att_phys:,.0f}PB "
          f"= 실제 {(meta_phys+att_phys)/1000:,.2f}EB/년")
```

실행 결과:
```
발송 평균 100,000 QPS, 피크(×3 가정) 300,000 QPS
수신 평균 400,000 QPS → 메타 DB 쓰기·검색 색인·실시간 푸시가 모두 이 속도
연간 논리 용량: 메타데이터 730PB + 첨부 1,460PB = 2,190PB
중복 제거 0%: 메타 2,190PB + 첨부 2,190PB = 실제 4.38EB/년
중복 제거 30%: 메타 2,190PB + 첨부 1,533PB = 실제 3.72EB/년
```

**읽는 법**
- **쓰기 부하는 수신 쪽이 4배 커요.** 메일 한 통을 받을 때마다 메타 DB 쓰기, 캐시 갱신, 검색 색인, 실시간 알림이 함께 일어나요. 시스템 용량은 발송 10만 QPS가 아니라 **수신 40만 QPS(피크면 그 몇 배)** 기준으로 잡아야 해요.
- 하루 발송 10통인데 수신 40통인 건, 외부(다른 메일 서비스, 마케팅 발송자)에서 오는 메일과 **여러 수신자 메일**이 많다는 가정이에요.
- 피크 배수(×3)는 가정이에요. 사이트에는 피크 계산이 없어요.
- **복제·소거 코드를 넣으면 논리 용량의 약 2배**, 연 4EB 안팎이 돼요. 첨부를 메타 DB처럼 3중 복제했다면 6.57EB였을 거예요. 첨부를 객체 저장소(소거 코드)로 분리하는 게 왜 중요한지 숫자로 드러나요. (→ [24장 「내구성」](../Ch24/notes.md#내구성-durability))
- 중복 제거 30%는 예시 가정이에요(11번). 실제 비율은 서비스마다 달라서 공개된 값을 찾지 못했어요.
- 여기에 **검색 색인**(원문 크기의 일부, 역시 복제), **캐시**, **백업**이 더해져요. 반대로 본문 **압축**과 오래된 메일의 **콜드 스토리지 이동**(→ [15장 답변 14번](../Ch15/answers.md#14-콜드-스토리지는-어떻게-운영하나요-복제와-삭제-코딩erasure-coding은-어떻게-다른가요))으로 비용을 줄여요.

---

## 17. 메일은 저장할 때 암호화되나요? 종단 간 암호화(S/MIME, PGP)는 왜 널리 쓰이지 않나요?

사이트는 마무리에서 "메일 암호화"를 보안 주제로 언급만 해요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-step-4-wrap-up)) 채팅의 E2EE와 파일 저장소의 E2EE 트레이드오프는 12장·15장 답변에 있어요. (→ [12장 답변 16번](../Ch12/answers.md#16-종단-간-암호화e2ee는-어떻게-동작하나요-그룹-채팅과-여러-기기에서는-무엇이-어려워지나요), [15장 답변 15번](../Ch15/answers.md#15-파일-암호화는-어디서-어떻게-하나요-종단-간-암호화e2ee를-하면-무엇을-포기해야-하나요))

**암호화의 세 층**

| 층 | 무엇을 막나요 | 서비스가 내용을 볼 수 있나요 |
|---|---|---|
| **전송 중** (TLS, 2·3번) | 네트워크 도청 | 볼 수 있어요 |
| **저장 시**(at rest) | 디스크 도난, 저장 장치 폐기 | 볼 수 있어요(키를 서비스가 관리) |
| **종단 간**(E2EE, 클라이언트 측 암호화) | 서비스 운영자, 서버 침해 | **못 봐요** |

- **저장 시 암호화는 대형 서비스의 기본이에요.** Google Workspace 도움말은 서비스별로 저장 시 암호화되는 데이터를 나열하는데, Gmail은 **메시지와 첨부 파일**이 대상이에요. Google Cloud 문서는 자사 인프라의 저장 데이터를 **조각(chunk)으로 나눠 조각마다 다른 데이터 암호화 키(DEK, 기본 AES-256)**로 암호화한다고 설명해요(이 문서는 Gmail을 따로 언급하지는 않아요). 사용자는 아무것도 할 필요가 없지만, 서비스는 여전히 내용을 읽을 수 있어서 검색·스팸 필터가 동작해요.

**S/MIME과 OpenPGP**

| | **S/MIME** (4.0: RFC 8551) | **OpenPGP** (RFC 9580, 2024) |
|---|---|---|
| 신뢰 모델 | **인증서(X.509)**, CA가 신원을 보증 | 사용자 간 **키 서명**(신뢰의 웹) 또는 직접 지문 확인 |
| 주 사용처 | 기업·정부(사내 CA 운영) | 개발자, 보안 커뮤니티, Proton Mail 등 |
| 암호화 범위 | **본문과 첨부**. `From`, `To`, `Subject` 등 헤더는 기본적으로 평문 | 같음 |

**왜 널리 쓰이지 않나요?**
1. **키 배포:** 보내기 전에 **받는 사람의 공개 키**를 알아야 해요. 처음 연락하는 사람에게는 보낼 수 없어요.
2. **사용성:** 1999년 USENIX 논문 「Why Johnny Can't Encrypt」는 암호 초보자에게 90분 동안 PGP 5.0으로 메시지를 서명·암호화하게 했더니 **대부분이 끝내 성공하지 못했다**고 보고했어요. 키 분실 = 과거 메일 영구 상실이라는 부담도 있어요.
3. **서버 기능과 충돌:** 서버가 본문을 못 보면 **서버 측 검색(14번), 스팸·악성코드 검사(7번), 첨부 중복 제거(11번)**가 모두 안 돼요. 이 장 설계의 상당 부분이 사라지는 셈이에요.
4. **메타데이터는 여전히 노출:** 누가 누구에게 언제 보냈는지, 기본적으로는 제목까지 보여요.

**실제 서비스의 절충**
- **Gmail 클라이언트 측 암호화(CSE):** Google Workspace 일부 상위 요금제에서, 브라우저가 Google에 보내기 **전에** S/MIME으로 암호화하고 키는 **조직이 운영하는 외부 키 서비스**가 관리해요. 개인 Gmail 계정은 쓸 수 없어요.
- **Proton Mail:** 본문을 서버에서 검색할 수 없어서, 브라우저나 앱이 메일을 내려받아 **기기 안에 암호화된 로컬 색인**을 만들어 검색해요. 브라우저마다 색인을 따로 만들어야 하고, 메일함이 크면 저장 공간이 부족할 수 있다고 안내해요. 12장 17번의 "E2EE면 검색은 클라이언트에서"와 같은 결론이에요.

(출처: [Google Workspace 도움말: 암호화 범위](https://support.google.com/work/answer/6056693), [Google Cloud: Default encryption at rest](https://docs.cloud.google.com/docs/security/encryption/default-encryption), [RFC 8551 (S/MIME 4.0)](https://www.rfc-editor.org/rfc/rfc8551.html), [RFC 9580 (OpenPGP)](https://www.rfc-editor.org/rfc/rfc9580.html), [Whitten & Tygar, Why Johnny Can't Encrypt (USENIX Security 1999)](https://www.usenix.org/conference/8th-usenix-security-symposium/why-johnny-cant-encrypt-usability-evaluation-pgp-50), [Gmail 도움말: Learn about Gmail Client-side encryption](https://support.google.com/mail/answer/13317990?hl=en), [Proton: How to search your Proton Mail messages](https://proton.me/support/search-message-content))
