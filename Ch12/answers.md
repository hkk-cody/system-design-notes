# Chapter 12 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 유일 ID 생성기: [7장 답변](../Ch7/answers.md) · 알림 시스템: [10장 notes](../Ch10/notes.md) · 뉴스 피드 팬아웃: [11장 notes](../Ch11/notes.md)

---

## 1. 폴링, 롱 폴링, SSE, 웹소켓은 각각 언제 쓰나요? 채팅에 웹소켓이 꼭 필요한가요?

폴링·롱 폴링·웹소켓의 동작과 롱 폴링의 단점 세 가지는 notes에 있어요. (→ [notes.md 「통신 프로토콜」](notes.md#통신-프로토콜-communication-protocols))

notes 비교표에 없는 **SSE(Server-Sent Events)**를 넣어서 다시 비교해 봐요. SSE는 서버가 HTTP 응답을 끊지 않고 `text/event-stream` 형식으로 이벤트를 계속 흘려보내는 방식이에요. 브라우저에서는 `EventSource` API로 써요.

| | 폴링 | 롱 폴링 | SSE | 웹소켓 |
|---|---|---|---|---|
| **방향** | 클라이언트 → 서버 (묻기) | 클라이언트 → 서버 (묻고 대기) | **서버 → 클라이언트 단방향** | **양방향** |
| **연결** | 매번 새 요청 | 응답마다 다시 요청 | HTTP 응답 하나를 계속 유지 | HTTP에서 업그레이드한 별도 프로토콜 |
| **데이터** | 자유 | 자유 | **텍스트(UTF-8)만** | 텍스트 + 바이너리 |
| **끊기면** | 다음 주기에 다시 물음 | 다시 요청 | **브라우저가 자동 재접속**, `Last-Event-ID` 헤더로 마지막 이벤트 ID를 알려 줌 | 재접속·누락 복구를 **직접 구현** |
| **프록시·방화벽** | 문제 없음 | 문제 없음 | 평범한 HTTP라 대체로 잘 통과 | `Upgrade`를 지원해야 함 (→ 4번) |
| **잘 맞는 곳** | 변화가 드문 상태 확인 | 웹소켓을 못 쓸 때의 대안 | 알림, 주가, LLM 응답 스트리밍 | 채팅, 게임, 협업 편집 |

**SSE의 함정:** HTTP/1.1에서는 브라우저가 **도메인당 연결을 6개**까지만 열어요. 탭을 여러 개 열면 SSE 연결이 이 한도를 다 써 버려요. HTTP/2에서는 연결 하나에 스트림을 여러 개 싣기 때문에(기본 100개) 이 문제가 거의 사라져요.

**채팅에 웹소켓이 꼭 필요한가요?** 아니요. **"받기는 SSE, 보내기는 일반 HTTP POST"** 조합으로도 채팅을 만들 수 있어요. 원서도 송신은 HTTP로 해도 된다고 했으니(→ notes의 송신 측), 수신만 서버 푸시로 바꾼 셈이에요. 다만 채팅은 메시지 외에도 입력 중 표시, 읽음 확인, 하트비트처럼 **작은 신호가 양쪽에서 자주** 오가요. 이걸 요청마다 HTTP 헤더를 붙여 보내면 낭비가 커서, 실무에서는 웹소켓(또는 모바일 앱이라면 MQTT 같은 자체 프로토콜)을 많이 써요. Facebook Messenger는 2014년 글에서 앱이 MQTT로 변경분을 받는다고 밝혔어요. (→ 10번)

> 💡 보충: 웹소켓은 원래 HTTP/1.1의 `Upgrade` 위에서 정의됐어요. HTTP/2 위에서는 **RFC 8441**(확장 CONNECT), HTTP/3 위에서는 **RFC 9220**으로 웹소켓을 띄우는 방법이 따로 정해져 있어요.

(출처: [MDN EventSource](https://developer.mozilla.org/en-US/docs/Web/API/EventSource), [WHATWG HTML 「Server-sent events」](https://html.spec.whatwg.org/multipage/server-sent-events.html), [RFC 8441](https://www.rfc-editor.org/rfc/rfc8441.html), [RFC 9220](https://www.rfc-editor.org/rfc/rfc9220.html), [Meta Engineering, "Building Mobile-First Infrastructure for Messenger" (2014)](https://engineering.fb.com/2014/10/09/production-engineering/building-mobile-first-infrastructure-for-messenger/))

---

## 2. 웹소켓 핸드셰이크는 RFC 6455에서 정확히 어떻게 이루어지나요? `Sec-WebSocket-Accept`는 왜 필요한가요?

notes에는 "`Upgrade: websocket` 요청 → `101 Switching Protocols` 응답"까지만 있어요. (→ [notes.md 「통신 프로토콜」의 웹소켓 보충](notes.md#수신-측-receiver-side))

**요청과 응답 (RFC 6455 1.2~1.3절의 예시)**

```
GET /chat HTTP/1.1
Host: server.example.com
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==
Origin: http://example.com
Sec-WebSocket-Version: 13

HTTP/1.1 101 Switching Protocols
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
```

**`Sec-WebSocket-Accept` 계산법:** 서버는 클라이언트가 보낸 `Sec-WebSocket-Key`에 RFC에 고정된 GUID `258EAFA5-E914-47DA-95CA-C5AB0DC85B11`을 이어 붙이고, SHA-1 해시를 Base64로 인코딩해서 돌려줘요.

**왜 필요한가요?** 보안 비밀을 지키려는 장치가 **아니에요.** 목적은 **"이 서버가 정말 웹소켓을 이해하고 수락했다"**는 증거를 받는 거예요. 웹소켓을 모르는 HTTP 서버나 캐시 프록시가 엉뚱한 응답을 돌려줬을 때, 클라이언트가 그걸 웹소켓 연결로 착각하지 않게 해 줘요. 인증은 핸드셰이크 때 쿠키·토큰으로 따로 해야 하고, 서버는 **`Origin` 헤더를 검사**해서 다른 사이트의 페이지가 사용자 쿠키로 연결을 여는 공격(교차 사이트 웹소켓 하이재킹)을 막아야 해요.

**핸드셰이크 이후의 프레임**
- 프레임마다 **opcode**가 있어요. 텍스트 `0x1`, 바이너리 `0x2`, 닫기 `0x8`, **ping `0x9`, pong `0xA`**.
- **클라이언트 → 서버 프레임은 반드시 마스킹**해야 하고, 서버는 마스킹 안 된 프레임을 받으면 연결을 닫아야 해요. 마스킹 키는 클라이언트가 무작위로 고른 32비트 값이에요. 중간 프록시가 프레임 내용을 HTTP 요청으로 잘못 읽어 캐시를 오염시키는 공격을 막으려는 장치예요.
- **서버 → 클라이언트 프레임은 마스킹하지 않아요.**
- ping/pong 같은 **제어 프레임은 페이로드가 125바이트 이하**이고 쪼갤 수 없어요.

아래 코드는 RFC 예시 값을 그대로 재현하고, 짧은 프레임이 실제로 어떤 바이트가 되는지 보여줘요.

```python
import base64
import hashlib

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"  # RFC 6455에 고정된 값

def accept_for(key: str) -> str:
    digest = hashlib.sha1((key + GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")

# RFC 6455 1.3절의 예시 키
print("RFC 예시:", accept_for("dGhlIHNhbXBsZSBub25jZQ=="))

# 클라이언트는 매번 무작위 16바이트를 Base64로 보내요
key = base64.b64encode(bytes(range(16))).decode()
print("키:", key, "→ 응답:", accept_for(key))

# 핸드셰이크 뒤 프레임: 서버→클라이언트 텍스트 "hi" (마스킹 없음)
text = "hi".encode()
server_frame = bytes([0x80 | 0x1, len(text)]) + text      # FIN=1, opcode=0x1(text)
print("서버 텍스트 프레임:", server_frame.hex(" "))

# 클라이언트→서버는 반드시 마스킹 (마스크 키 4바이트, 여기선 고정값으로 예시)
mask = bytes([0x37, 0xFA, 0x21, 0x3D])
masked = bytes(b ^ mask[i % 4] for i, b in enumerate(text))
client_frame = bytes([0x80 | 0x1, 0x80 | len(text)]) + mask + masked
print("클라이언트 텍스트 프레임:", client_frame.hex(" "))

# ping(0x9) / pong(0xA) 제어 프레임: 페이로드 125바이트 이하
print("서버 ping:", bytes([0x80 | 0x9, 0]).hex(" "), "/ 클라이언트 pong 첫 바이트:", hex(0x80 | 0xA))
```

실행 결과:
```
RFC 예시: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
키: AAECAwQFBgcICQoLDA0ODw== → 응답: Bz3qJYTGdOe8gUSpLosEdiLKDrk=
서버 텍스트 프레임: 81 02 68 69
클라이언트 텍스트 프레임: 81 82 37 fa 21 3d 5f 93
서버 ping: 89 00 / 클라이언트 pong 첫 바이트: 0x8a
```

**읽는 법**
- 첫 줄이 RFC 6455 1.3절의 값과 똑같아요.
- 서버 프레임 `81 02 68 69`: `81` = FIN 1 + 텍스트, `02` = 길이 2, `68 69` = "hi". 프레임 헤더가 **2바이트**뿐이라, 매 요청마다 수백 바이트 헤더가 붙는 HTTP보다 훨씬 가벼워요.
- 클라이언트 프레임은 두 번째 바이트의 최상위 비트(마스크 비트)가 켜져서 `82`가 되고, 마스크 키 4바이트가 붙어요. 그래서 같은 "hi"라도 바이트가 달라져요.

(출처: [RFC 6455 1.3절, 5.1~5.5절](https://www.rfc-editor.org/rfc/rfc6455.html))

---

## 3. 웹소켓 연결이 살아 있는지 어떻게 아나요? TCP keepalive, ping/pong, 애플리케이션 하트비트는 어떻게 다른가요?

notes의 하트비트는 **접속 상태(presence)**를 판단하는 용도예요. (→ [notes.md 「하트비트 방식」](notes.md#하트비트-방식-heartbeat-mechanism)) 여기서는 **연결 자체가 살아 있는지** 확인하는 세 층을 나눠 봐요. 문제는 TCP 연결이 상대 몰래 죽을 수 있다는 거예요. 휴대폰이 터널에 들어가거나 중간 NAT 장비가 연결 기록을 지워도, 서버의 소켓은 한동안 "열림" 상태로 남아요(반쯤 열린 연결, half-open).

| 층 | 누가 보내나 | 확인하는 것 | 한계 |
|---|---|---|---|
| **TCP keepalive** | 운영체제 | TCP 연결이 살아 있나 | 리눅스 기본값은 **2시간**에 한 번이라 채팅엔 너무 느려요. 앱 프로세스가 멈춰도 OS가 대신 응답해요 |
| **웹소켓 ping/pong** | 웹소켓 라이브러리 | 상대 웹소켓 구현이 응답하나 | **브라우저 JS API에는 ping을 보내는 메서드가 없어요.** 서버가 ping을 보내면 브라우저가 자동으로 pong을 돌려줘요 |
| **애플리케이션 하트비트** | 앱 코드 | 앱이 정상 동작하나 + 부가 정보 | 직접 구현해야 해요. 대신 **마지막으로 받은 순번** 같은 정보를 실어 보낼 수 있어요 |

**RFC 6455의 규칙:** ping을 받으면 (이미 close를 받은 게 아니라면) **반드시 pong으로 응답**해야 하고, "가능한 한 빨리" 응답해야 해요. pong은 요청 없이 보내도 되고, ping은 **keepalive 용도로도** 쓸 수 있다고 적혀 있어요.

**실제 예: Discord 게이트웨이**
1. 연결하면 서버가 `Hello`(opcode 10)로 `heartbeat_interval`(문서 예시 45,000ms)을 알려 줘요.
2. 클라이언트는 첫 하트비트를 `heartbeat_interval × jitter`(0~1 사이 난수)만큼 기다렸다 보내요. **모든 클라이언트가 같은 순간에 보내지 않게** 흩어 놓는 거예요. (→ 7번)
3. 하트비트(opcode 1)에는 **마지막으로 받은 이벤트 순번**을 넣고, 서버는 `Heartbeat ACK`(opcode 11)로 답해요.
4. ACK가 안 오면 **"좀비 연결"**로 보고, 1000·1001이 아닌 코드로 닫은 뒤 재접속해서 **이어 받기(resume)**를 시도해요.

**중간 장비의 유휴 타임아웃도 고려해야 해요.** 데이터가 한동안 안 흐르면 중간 장비가 연결을 끊어요.

| 장비 | 기본 유휴 타임아웃 |
|---|---|
| nginx 리버스 프록시 | 백엔드가 **60초** 동안 아무것도 안 보내면 닫음 (`proxy_read_timeout`). 문서는 백엔드가 주기적으로 ping을 보내라고 권해요 |
| AWS ALB | **60초** (`idle_timeout.timeout_seconds`) |
| AWS NLB (TCP) | **350초** (60~6000초로 변경 가능) |

그래서 ping이나 하트비트 간격은 **경로상 가장 짧은 유휴 타임아웃보다 짧게** 잡아요. 예를 들어 60초 타임아웃이 있다면 20~30초 간격이 보통이에요.

(출처: [RFC 6455 5.5.2~5.5.3절](https://www.rfc-editor.org/rfc/rfc6455.html#section-5.5.2), [WHATWG WebSockets Standard 5절](https://websockets.spec.whatwg.org/), [리눅스 커널 문서 ip-sysctl (tcp_keepalive_time)](https://docs.kernel.org/networking/ip-sysctl.html), [Discord 개발자 문서 「Gateway」](https://docs.discord.com/developers/events/gateway), [nginx 「WebSocket proxying」](https://nginx.org/en/docs/http/websocket.html), [AWS ALB 문서](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html), [AWS NLB 문서](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/network-load-balancers.html))

---

## 4. 웹소켓 연결은 로드밸런서에서 어떻게 분산하나요? L4와 L7 중 무엇을 쓰고, 스티키 세션이 필요한가요?

notes는 상태 유지 서비스라 "같은 서버에 계속 붙어 있어야 한다"고 보충했어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components)) 로드밸런서 기본은 1장에 있어요. (→ [1장 notes 「로드밸런서」](../Ch1/notes.md#4-로드밸런서-load-balancer))

**먼저 오해 하나: 웹소켓에는 스티키 세션이 필요 없어요.** 스티키 세션은 **요청이 여러 번** 올 때 같은 서버로 보내는 기능이에요. 웹소켓은 핸드셰이크 이후 **TCP 연결 하나가 계속 유지**되고, 그 연결은 처음 붙은 서버에 고정돼 있어요. 로드밸런서는 연결이 처음 생길 때 한 번만 서버를 고르면 돼요.

스티키가 필요한 경우는 따로 있어요.
- **연결 전에 여러 HTTP 요청이 오가는 라이브러리.** 예를 들어 Socket.IO는 HTTP 롱 폴링으로 먼저 연결했다가 웹소켓으로 올리는데, 그 사이 요청들이 같은 서버로 가야 해요.
- **재접속 시 같은 서버로 돌아가면 이득인 경우.** 서버 메모리에 남은 세션으로 빠르게 이어 받으려는 경우예요. 하지만 그 서버가 죽었으면 소용없으니, 이어 받기 정보는 공유 저장소에 두는 게 안전해요. (→ 7번)

**L4 vs L7**

| | L4 (예: AWS NLB, TCP 모드) | L7 (예: AWS ALB, nginx, Envoy) |
|---|---|---|
| **보는 것** | IP·포트만 | HTTP 헤더, 경로, 쿠키 |
| **웹소켓 처리** | 그냥 TCP 바이트를 넘겨요. 웹소켓인지 몰라요 | `Upgrade` 헤더를 이해하고 백엔드로 넘겨야 해요. nginx는 `Upgrade`/`Connection`이 **홉 간(hop-by-hop) 헤더**라서 **직접 설정해서 전달**해야 해요 |
| **TLS 종료** | 백엔드에서 (또는 TLS 리스너) | 로드밸런서에서 |
| **라우팅** | 없음 | `/ws`는 채팅 서버, 나머지는 API 서버처럼 나눌 수 있어요 |
| **연결 수** | 클라이언트 연결이 백엔드까지 그대로 | 클라이언트↔LB, LB↔백엔드 **두 개**로 나뉘어요 |

**연결 수 함정 (L7):** L7 프록시는 백엔드 쪽에 자기가 새 TCP 연결을 열어요. TCP 연결은 (출발 IP, 출발 포트, 목적 IP, 목적 포트)로 구분되니, **프록시 IP 하나에서 백엔드 IP:포트 하나로** 열 수 있는 연결은 출발 포트 수만큼이에요. 리눅스 기본 `ip_local_port_range`는 32768~60999, 즉 **28,232개**예요. 백엔드 한 대가 수십만 연결을 받으려면 프록시 IP를 여러 개 쓰거나, 백엔드가 포트를 여러 개 열거나, 포트 범위를 넓혀야 해요.

**알고리즘:** 웹소켓은 연결이 오래 가니 **라운드 로빈보다 "연결 수가 가장 적은 서버"**가 고르게 퍼져요. 라운드 로빈은 새 서버를 추가해도 **기존 연결은 옛 서버에 남아서** 불균형이 오래가요. 그래서 원서처럼 **서비스 탐색이 서버를 골라 주는** 방식이 이 점에서 유리해요. 로드밸런서를 아예 거치지 않고 클라이언트가 추천받은 서버 주소로 바로 붙을 수도 있어요. (→ [notes.md 「서비스 탐색」](notes.md#서비스-탐색-service-discovery))

> 💡 보충: AWS ALB 문서는 "ALB는 웹소켓을 기본 지원하며, HTTP/1.1 연결을 업그레이드하면 클라이언트↔LB↔대상의 TCP 연결이 지속적인 웹소켓 연결이 된다"고 설명해요.

(출처: [nginx 「WebSocket proxying」](https://nginx.org/en/docs/http/websocket.html), [AWS ALB 리스너 문서 「WebSockets」](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-listeners.html), [리눅스 커널 문서 ip-sysctl (ip_local_port_range)](https://docs.kernel.org/networking/ip-sysctl.html), [Socket.IO 「Using multiple nodes」](https://socket.io/docs/v4/using-multiple-nodes/))

---

## 5. 채팅 서버 한 대가 웹소켓 연결을 몇 개나 감당할 수 있나요? 원서의 "100만 연결 × 10KB = 10GB" 추정은 현실적인가요?

원서 추정은 notes에 있어요. (→ [notes.md 「확장성」](notes.md#확장성-scalability))

**실제 사례:** WhatsApp은 2012년 1월 블로그에서 FreeBSD 서버 **한 대에 TCP 연결 200만 개 이상**(열린 소켓 2,277,845개)을 유지했다고 밝혔어요. 그 서버 메모리는 약 103GB였어요. 나눠 보면 **연결당 약 45KB**를 쓸 수 있는 여유였다는 뜻이에요. 원서의 "100만 연결 = 10GB"는 연결당 10KB라서 그보다 빡빡하지만, **자릿수로는 말이 되는 추정**이에요.

**연결당 메모리를 결정하는 것**

| 항목 | 설명 |
|---|---|
| 커널 소켓 버퍼 | 송수신 버퍼. 리눅스는 자동 조절이라 유휴 연결은 작게 유지돼요 |
| TLS 상태 | `wss://`면 연결마다 암호화 상태를 들고 있어요 |
| 앱 상태 | 사용자 ID, 구독 채널 목록, 보내지 못한 메시지 큐 |
| 런타임 | 연결마다 스레드를 쓰면 스레드 스택만 수백 KB~MB라서 불가능해요. **이벤트 루프(epoll/kqueue)**나 Erlang·Go처럼 가벼운 프로세스를 써야 해요 |

**메모리보다 먼저 막히는 것들**
- **파일 디스크립터 한도.** 연결 하나가 fd 하나예요. `ulimit -n` 기본값(보통 1024 근처)을 올려야 해요.
- **CPU.** 유휴 연결은 싸지만, 하트비트·TLS·메시지 전송은 CPU를 써요. 5초마다 하트비트를 받으면 100만 연결 = **초당 20만 건**이에요. (→ 12번)
- **장애 반경.** 서버 한 대에 100만 명이면, 그 서버가 죽을 때 **100만 명이 동시에 재접속**해요. 그래서 기술적으로 가능해도 **일부러 서버당 연결 수를 낮게** 잡는 경우가 많아요. (→ 7번)

**면접 답변 요약:** "이벤트 기반 서버면 한 대에 수십만~수백만 연결도 가능해요(WhatsApp 200만 사례). 하지만 장애 시 재접속 폭주와 배포 시간을 생각해서 서버당 연결 수를 정하고, 동시 접속자 수 ÷ 서버당 목표 연결 수로 서버 대수를 잡아요."

(출처: [WhatsApp 블로그, "1 million is so 2011" (2012)](https://blog.whatsapp.com/1-million-is-so-2011))

---

## 6. 메시지를 받을 사용자가 어느 채팅 서버에 붙어 있는지 어떻게 찾나요?

notes는 "사용자 ↔ 채팅 서버 매핑(예: Redis)을 조회하거나 메시지 큐의 라우팅으로 해결한다"고 한 줄 보충했어요. (→ [notes.md 「1:1 채팅」](notes.md#11-채팅-one-on-one-chat)) 세 가지 방식을 비교해 봐요.

**방식 1. 세션 레지스트리 (사용자 → 서버 매핑)**
```
접속 시:   SET  session:{user_id}:{device_id}  "chat-server-2"  EX 60
하트비트:  EXPIRE 로 TTL 연장
전송 시:   보내는 서버가 레지스트리 조회 → chat-server-2에 내부 RPC로 전달
```
- 여러 기기를 지원하려면 사용자 하나에 **기기별 항목이 여러 개** 있어야 해요. (`user_id → {device_id: server}` 해시)
- **TTL을 꼭 걸어요.** 서버가 갑자기 죽으면 "삭제"를 못 하니, 하트비트가 끊기면 자동으로 사라지게 해야 해요.
- 조회 결과가 낡을 수 있어요(방금 다른 서버로 옮겨 감). 전달이 실패하면 저장소에 이미 저장돼 있으니 **다음 동기화 때 받게** 하면 돼요. (→ 10번)

**방식 2. 발행-구독 (사용자별 토픽)**
- 채팅 서버는 연결된 사용자마다 `user:{id}` 토픽을 구독해요. 보내는 쪽은 서버 위치를 몰라도 그 토픽에 발행만 하면 돼요.
- Redis Pub/Sub, NATS 같은 브로커를 써요. 매핑 관리가 브로커 안으로 숨어요.
- Redis Pub/Sub은 공식 문서상 **최대 한 번(at-most-once)** 전달이에요. 구독자가 오류나 연결 끊김으로 처리하지 못하면 메시지는 **영원히 사라져요.** 그래서 원본은 반드시 저장소에 따로 있어야 하고, 놓친 건 동기화로 받아요. (→ 10번)

**방식 3. 채널 단위 라우팅 (Slack 방식)**
Slack의 2023년 글에 따르면:
- **채널 서버**가 채널 ID를 **안정 해시**로 나눠 맡아요. 피크 때 호스트 하나가 채널 약 1,600만 개를 맡아요.
- **게이트웨이 서버**는 사용자 웹소켓 연결과 "이 사용자가 구독 중인 채널" 정보를 들고 있고, 여러 지역에 배치돼요.
- 메시지가 오면 채널 서버가 **그 채널을 구독한 게이트웨이 서버들**에 보내고, 각 게이트웨이가 자기에게 붙은 클라이언트에 전달해요.
- 사용자 → 서버 매핑 대신 **채널 → 게이트웨이 구독**을 관리하는 셈이에요. 그룹 채팅에서 특히 효율적이에요. (→ 13번)

| | 세션 레지스트리 | 사용자 토픽 pub/sub | 채널 서버 + 게이트웨이 |
|---|---|---|---|
| 구현 난이도 | 쉬움 | 쉬움 (브로커 운영 필요) | 어려움 |
| 1:1 채팅 | 잘 맞음 | 잘 맞음 | 맞음 |
| 큰 그룹 | 멤버마다 조회·전송 | 멤버마다 발행 | **게이트웨이 단위로 한 번씩** |

(출처: [Slack Engineering, "Real-time Messaging" (2023)](https://slack.engineering/real-time-messaging/), [Redis Pub/Sub 문서](https://redis.io/docs/latest/develop/pubsub/), [5장 notes 「안정 해시」](../Ch5/notes.md#2-안정-해시-consistent-hashing))

---

## 7. 채팅 서버가 죽거나 배포로 재시작하면 연결된 클라이언트는 어떻게 되나요? 재접속 폭주는 어떻게 막나요?

notes에는 "서비스 탐색이 새 서버를 배정해서 다시 연결하게 한다"까지 있어요. (→ [notes.md 「오류 처리」](notes.md#오류-처리-error-handling))

**서버가 갑자기 죽으면**
1. 클라이언트는 연결이 끊긴 걸 알아채요. TCP RST를 받으면 바로, 아니면 하트비트 ACK가 안 와서 알아요. (→ 3번)
2. 서비스 탐색에 다시 물어 **새 채팅 서버**에 붙어요.
3. 끊겨 있던 동안의 메시지는 **커서 기반 동기화**로 받아요. 메시지는 저장소에 먼저 저장되니 서버가 죽어도 사라지지 않아요. (→ 10번)
4. 세션 레지스트리의 옛 항목은 TTL로 사라져요. (→ 6번)

**재접속 폭주(thundering herd):** 서버 한 대에 연결 10만 개가 있었다면, 그 10만 클라이언트가 **같은 순간에** 다시 접속하려 해요. 인증, 서비스 탐색, 동기화 조회가 한꺼번에 몰려서 **멀쩡한 서버까지 넘어지는** 연쇄 장애가 나요. 대책은 **지수 백오프 + 지터(jitter)**예요. AWS의 Marc Brooker는 2015년 글에서 지터 없는 지수 백오프가 "확실한 패자"이고, 대기 시간을 `0 ~ min(상한, 기본값 × 2^시도횟수)` 사이에서 무작위로 고르는 **Full Jitter**가 서버 부하를 가장 적게 만든다고 비교했어요.

```python
import random
from collections import Counter

random.seed(12)
CLIENTS = 100_000          # 죽은 채팅 서버에 붙어 있던 연결 수
BASE, CAP = 1.0, 60.0      # 초 단위: 첫 대기 1초, 최대 60초

def peak_per_second(times):
    per_sec = Counter(int(t) for t in times)
    return max(per_sec.values())

def first_attempts(strategy):
    if strategy == "즉시 재접속":
        return [random.uniform(0, 0.05) for _ in range(CLIENTS)]   # 모두 거의 동시에
    if strategy == "고정 1초 대기":
        return [BASE + random.uniform(0, 0.05) for _ in range(CLIENTS)]
    if strategy == "전체 지터(0~10초)":
        return [random.uniform(0, 10) for _ in range(CLIENTS)]

for s in ["즉시 재접속", "고정 1초 대기", "전체 지터(0~10초)"]:
    print(f"{s}: 초당 최대 재접속 {peak_per_second(first_attempts(s)):,}건")

# 실패가 이어질 때 시도 간격: 지수 백오프 + 전체 지터 (AWS 블로그의 Full Jitter)
def full_jitter(attempt):
    return random.uniform(0, min(CAP, BASE * 2 ** attempt))

print("한 클라이언트의 대기 시간(초):",
      [round(full_jitter(a), 1) for a in range(8)])
```

실행 결과:
```
즉시 재접속: 초당 최대 재접속 100,000건
고정 1초 대기: 초당 최대 재접속 100,000건
전체 지터(0~10초): 초당 최대 재접속 10,128건
한 클라이언트의 대기 시간(초): [0.4, 1.8, 2.0, 2.4, 10.4, 4.3, 44.8, 12.8]
```

**읽는 법**
- "고정 1초 대기"는 폭주를 **1초 뒤로 미룰 뿐**이에요. 모두 똑같이 기다리니까 같은 순간에 몰려요.
- 0~10초에 흩뿌리면 초당 피크가 약 **10분의 1**로 줄어요. 흩뿌리는 구간을 넓힐수록 피크는 낮아지고, 대신 마지막 사용자가 늦게 붙어요.
- 지수 백오프 + 지터는 대기 시간이 **들쭉날쭉하지만 상한은 점점 커져요.** 서버가 오래 아프면 클라이언트들이 알아서 덜 두드려요.

**배포처럼 계획된 재시작이면 더 부드럽게 할 수 있어요**
- **연결 드레이닝(draining):** 내릴 서버를 서비스 탐색에서 먼저 빼서 새 연결을 안 받게 해요. 기존 연결에는 close 코드 **1001(Going Away)**을 보내 **조금씩 나눠서** 다른 서버로 옮기게 해요.
- **이어 받기(resume):** Discord 게이트웨이는 재접속할 때 `Resume`(opcode 6)에 `session_id`와 **마지막 순번**을 보내면, 놓친 이벤트를 다시 보내 주고 `Resumed`로 끝을 알려 줘요. 처음부터 다시 로그인·전체 동기화하는 것보다 훨씬 싸요.
- **용량 여유:** 서버 N대 중 1대가 빠져도 나머지가 그 연결을 받을 수 있게 여유를 둬요. 그래서 5번의 "서버당 연결 수를 낮게"가 중요해요.

(출처: [AWS Architecture Blog, "Exponential Backoff And Jitter" (2015)](https://aws.amazon.com/blogs/architecture/exponential-backoff-and-jitter/), [Discord 개발자 문서 「Gateway」](https://docs.discord.com/developers/events/gateway), [RFC 6455 7.4.1절 (상태 코드)](https://www.rfc-editor.org/rfc/rfc6455.html#section-7.4.1))

---

## 8. 메시지 순서는 어떻게 보장하나요? 채널별 순번은 어떻게 만들고, 순서가 뒤바뀌어 도착하면 어떻게 하나요?

`created_at` 대신 메시지 ID로 정렬하는 이유와 지역 순번 생성기는 notes에 있어요. (→ [notes.md 「메시지 ID 만들기」](notes.md#메시지-id-만들기)) 스노플레이크가 시간순을 어디까지 보장하는지는 7장 답변에 있어요. (→ [7장 답변 5번](../Ch7/answers.md#5-스노플레이크의-시간순-정렬은-정확히-어디까지-보장되나요))

**먼저 "어떤 순서"인지 정해요.** 분산 환경에서 "보낸 순서"는 하나로 정해지지 않아요. A와 B가 거의 동시에 보내면 누구 것이 먼저인지 두 사람 화면에서 다르게 보일 수 있어요. 그래서 채팅 시스템은 보통 **"서버가 저장한 순서"를 정답**으로 삼고, 모든 기기가 그 순서를 따르게 해요.

**채널별 순번을 만드는 방법**

| 방법 | 설명 | 장단점 |
|---|---|---|
| **원자적 카운터** | 채널마다 Redis `INCR channel_seq:{id}` 또는 DB 행 하나를 증가 | 간단하고 1, 2, 3… 빈틈이 거의 없어요. 카운터가 있는 곳이 SPOF·병목이 되니 복제와 장애 조치가 필요해요 |
| **채널 단일 담당자** | 채널마다 담당 서버를 하나 정해(안정 해시) 그 서버만 순번을 매김 | Slack의 채널 서버처럼 순서가 자연스럽게 정해져요. 담당 서버가 바뀌는 순간을 조심해야 해요 |
| **시간 기반 ID (스노플레이크)** | 전역 고유 + 대략적 시간순 | Discord가 메시지에 써요. 서버마다 시계가 조금씩 달라서 같은 채널 안에서도 **밀리초 단위 역전**이 생길 수 있어요 |

원자적 카운터를 쓸 때 "번호에 빈틈이 생기면 안 되나?"라는 질문은 7장 답변 16번과 같은 문제예요. 채팅에서는 **빈틈이 있어도 순서만 맞으면 되니** 엄격한 무결번까지는 필요 없어요. 다만 빈틈이 없으면 클라이언트가 **누락을 감지하기 쉬워요.** (→ [7장 답변 16번](../Ch7/answers.md#16-주문번호나-송장번호처럼-빈틈없이-1씩-증가하는-번호가-꼭-필요하면-어떻게-하나요))

**순서가 뒤바뀌어 도착하면**
- 웹소켓 연결 하나 안에서는 TCP가 순서를 지켜 줘요. 하지만 **재접속, 서버 간 전달 경로 차이, 동기화 응답과 실시간 푸시가 겹칠 때** 순서가 섞여요.
- 수신 측은 **순번 기준으로 정렬**해서 보여주고, 빈 순번이 있으면 **잠깐 기다리거나 서버에서 그 구간을 다시 받아 와요.** 9번의 코드에 이 동작이 들어 있어요.
- 보내는 사람 화면에는 서버 순번을 받기 전까지 **"전송 중"**으로 임시 위치에 두었다가, ACK로 순번을 받으면 제자리로 옮겨요.

(출처: [Redis INCR 문서](https://redis.io/docs/latest/commands/incr/), [Discord, "How Discord Stores Billions of Messages" (2017)](https://discord.com/blog/how-discord-stores-billions-of-messages), [Slack Engineering, "Real-time Messaging" (2023)](https://slack.engineering/real-time-messaging/))

---

## 9. 메시지가 "정확히 한 번" 전달되게 할 수 있나요? ACK와 중복 제거는 어떻게 하나요?

notes에는 재시도와 `client message id`로 중복을 거르는 멱등성 보충이 있어요. (→ [notes.md 「오류 처리」](notes.md#오류-처리-error-handling)) 알림 시스템에서 "정확히 한 번은 보장할 수 없다"는 검토는 10장 notes에 있어요. (→ [10장 notes 「중복 전송 방지」](../Ch10/notes.md#중복-전송-방지-deduplication))

**네트워크 전송만으로는 "정확히 한 번"이 불가능해요.** 보낸 쪽은 ACK를 못 받았을 때 "메시지가 안 갔는지"와 "갔는데 ACK만 사라졌는지"를 구분할 수 없어요. 그래서 실무 해법은 이 조합이에요.

> **최소 한 번 전달(at-least-once) + 받는 쪽 중복 제거(멱등성) = 사용자 눈에는 정확히 한 번**

**ACK가 두 구간에 있어요**

```
① 송신자 → 서버:  {client_msg_id: "a-1", text}  →  서버 저장 후  ACK {client_msg_id: "a-1", seq: 1}
                     (ACK 안 오면 같은 client_msg_id로 재전송)
② 서버 → 수신 기기:  {seq: 1, text}  →  기기가 저장 후  ACK {seq: 1}  (또는 커서 전진)
                     (ACK 안 오면 재접속 후 동기화에서 다시 받음)
```

- WhatsApp을 예로 들면, 회색 체크 하나는 **"전송 성공"**(내 기기를 떠남, 전달은 아직 미확인), 회색 체크 둘은 **"상대 휴대폰이나 연결된 기기 중 하나에 전달됨"**이에요. ①의 ACK가 앞의 것, ②의 ACK가 뒤의 것에 해당한다고 보면 돼요. (→ 11번)
- ①의 중복은 **서버가** `(channel, sender, client_msg_id)`로 걸러요. 처음 보는 ID면 저장하고 순번을 매기고, 이미 본 ID면 **저장하지 않고 예전에 준 순번을 그대로** 돌려줘요.
- ②의 중복은 **수신 기기가** 순번으로 걸러요. 이미 받은 순번은 버려요.
- `client_msg_id`는 클라이언트가 만들어요. UUID처럼 충돌 걱정 없는 값을 써요. (→ [7장 답변 8번](../Ch7/answers.md#8-uuid-v4-uuid-v7-ulid는-어떻게-다른가요))

```python
class ChatServer:
    """채널별 순번 + client_msg_id로 중복 제거하는 서버(메모리 버전)"""
    def __init__(self):
        self.seq = {}            # channel_id -> 마지막 순번
        self.seen = {}           # (channel_id, sender, client_msg_id) -> 부여한 순번
        self.log = {}            # channel_id -> [(seq, sender, text)]

    def send(self, channel, sender, client_msg_id, text):
        key = (channel, sender, client_msg_id)
        if key in self.seen:                     # 재시도로 온 중복
            return {"ack": client_msg_id, "seq": self.seen[key], "dup": True}
        seq = self.seq.get(channel, 0) + 1       # 실제로는 원자적 증가 (DB/Redis)
        self.seq[channel] = seq
        self.seen[key] = seq
        self.log.setdefault(channel, []).append((seq, sender, text))
        return {"ack": client_msg_id, "seq": seq, "dup": False}

srv = ChatServer()
print(srv.send("room1", "A", "a-1", "안녕"))
print(srv.send("room1", "B", "b-1", "반가워"))
# A의 ACK가 유실돼서 A가 같은 client_msg_id로 다시 보냄
print(srv.send("room1", "A", "a-1", "안녕"))
print(srv.send("room1", "A", "a-2", "점심 뭐 먹지?"))
print("저장된 메시지:", srv.log["room1"])

class Receiver:
    """순번으로 정렬하고, 빈 순번이 있으면 서버에서 다시 받아 오는 수신 측"""
    def __init__(self):
        self.last = 0
        self.buffer = {}

    def on_message(self, seq, text):
        if seq <= self.last or seq in self.buffer:
            return f"seq {seq}: 이미 받음 → 버림"
        self.buffer[seq] = text
        shown = []
        while self.last + 1 in self.buffer:      # 빈틈 없이 이어지는 것만 화면에 표시
            self.last += 1
            shown.append(self.buffer.pop(self.last))
        gap = sorted(self.buffer)
        note = f", 대기 중 {gap} (빈 순번 {self.last + 1} 요청)" if gap else ""
        return f"seq {seq}: 화면 표시 {shown}{note}"

r = Receiver()
for seq, text in [(1, "안녕"), (3, "점심 뭐 먹지?"), (3, "점심 뭐 먹지?"), (2, "반가워")]:
    print(r.on_message(seq, text))
```

실행 결과:
```
{'ack': 'a-1', 'seq': 1, 'dup': False}
{'ack': 'b-1', 'seq': 2, 'dup': False}
{'ack': 'a-1', 'seq': 1, 'dup': True}
{'ack': 'a-2', 'seq': 3, 'dup': False}
저장된 메시지: [(1, 'A', '안녕'), (2, 'B', '반가워'), (3, 'A', '점심 뭐 먹지?')]
seq 1: 화면 표시 ['안녕']
seq 3: 화면 표시 [], 대기 중 [3] (빈 순번 2 요청)
seq 3: 이미 받음 → 버림
seq 2: 화면 표시 ['반가워', '점심 뭐 먹지?']
```

**읽는 법**
- A가 재전송한 `a-1`은 `dup: True`로 **같은 순번 1**을 돌려받고, 저장된 메시지는 3개뿐이에요.
- 수신 측은 3번이 먼저 와도 2번이 올 때까지 **화면에 안 띄우고 기다려요.** 2번이 오면 2, 3을 한 번에 보여줘요. 중복으로 온 3번은 버려요.

**운영 시 주의**
- 중복 확인용 기록(`seen`)을 영원히 들고 있을 수는 없어요. 재시도가 일어날 수 있는 기간(예: 며칠)만 TTL로 보관하거나, 메시지 테이블에 `client_msg_id` 유일 인덱스를 둬요.
- "저장"과 "순번 증가"는 **한 트랜잭션**이거나, 순번을 먼저 받고 저장 실패 시 빈틈을 허용해야 해요. (→ 8번)

(출처: [WhatsApp 고객센터 「읽음 확인 확인 방법」](https://faq.whatsapp.com/665923838265756/). ACK·중복 제거 구조 자체는 특정 회사 문서가 아니라 일반적인 설계 원칙이에요.)

---

## 10. 오프라인이었던 기기는 무엇을 기준으로 밀린 메시지를 가져오나요? 기기가 여러 대면 커서를 어떻게 관리하나요?

기기별 `cur_max_message_id` 방식과, **지역 ID를 쓰면 기기당 커서 하나로는 비교가 안 된다**는 검토는 notes에 있어요. (→ [notes.md 「여러 기기 간 메시지 동기화」](notes.md#여러-기기-간-메시지-동기화-message-synchronization))

여기서는 그 검토를 코드로 확인하고, 대안 두 가지를 비교해요.

```python
# 사용자 A가 속한 두 채널. 메시지 ID는 "채널 안에서만" 증가하는 지역 순번
channels = {
    "A-B": [(1, "B: 안녕"), (2, "B: 내일 봐"), (3, "B: 몇 시?")],
    "A-C": [(1, "C: 회의 자료"), (2, "C: 확인 부탁")],
}

# 폰이 실제로 받은 위치: A-B는 1번까지, A-C는 아직 하나도 못 받음
phone = {"A-B": 1, "A-C": 0}

# 방법 1) 기기당 cur_max_message_id 하나 (원서 방식 그대로)
cur_max = max(phone.values())   # = 1
got = [t for msgs in channels.values() for i, t in msgs if i > cur_max]
print(f"기기당 커서 1개(>{cur_max}):", got, "← 'C: 회의 자료' 누락")

# 방법 2) 기기 × 채널별 커서
for ch, msgs in channels.items():
    print(f"채널 커서 {ch}(>{phone[ch]}):", [t for i, t in msgs if i > phone[ch]])

# 방법 3) 사용자 받은편지함 순번(inbox seq): 사용자 단위로 1씩 증가하는 동기화 로그
inbox = []
for ch, i, text in [("A-B", 1, "B: 안녕"), ("A-C", 1, "C: 회의 자료"), ("A-B", 2, "B: 내일 봐"),
                    ("A-C", 2, "C: 확인 부탁"), ("A-B", 3, "B: 몇 시?")]:
    inbox.append((len(inbox) + 1, ch, i, text))

devices = {"폰": 2, "노트북": 4}          # 기기마다 '어디까지 동기화했나' 숫자 하나
for name, cursor in devices.items():
    delta = [(s, ch, t) for s, ch, i, t in inbox if s > cursor]
    print(f"{name}(inbox seq > {cursor}):", delta)
    devices[name] = inbox[-1][0]           # 받은 뒤 커서 전진 (ACK 후)
print("동기화 후 커서:", devices)
```

실행 결과:
```
기기당 커서 1개(>1): ['B: 내일 봐', 'B: 몇 시?', 'C: 확인 부탁'] ← 'C: 회의 자료' 누락
채널 커서 A-B(>1): ['B: 내일 봐', 'B: 몇 시?']
채널 커서 A-C(>0): ['C: 회의 자료', 'C: 확인 부탁']
폰(inbox seq > 2): [(3, 'A-B', 'B: 내일 봐'), (4, 'A-C', 'C: 확인 부탁'), (5, 'A-B', 'B: 몇 시?')]
노트북(inbox seq > 4): [(5, 'A-B', 'B: 몇 시?')]
동기화 후 커서: {'폰': 5, '노트북': 5}
```

**읽는 법**
- **기기당 커서 1개 + 지역 ID:** 폰은 A-C 채널을 하나도 못 받았는데, A-B의 1번 때문에 커서가 1이 되어 A-C의 1번 "회의 자료"를 **영영 못 받아요.**
- **채널별 커서:** 정확하지만 재접속할 때 **"내 채널 전부에 대해 각각 묻기"**가 필요해요. 채널이 수백 개면 무거워요. 그래서 보통 "채널별 최신 순번 목록"을 먼저 받아 **바뀐 채널만** 다시 묻는 2단계로 해요.
- **사용자 받은편지함 순번:** 사용자마다 "나에게 온 모든 변경(새 메시지, 읽음 상태, 삭제…)"을 1씩 증가하는 로그로 쌓으면, 기기는 **숫자 하나**만 기억하면 돼요. notes의 `cur_max_message_id`가 원래 의도한 모양에 가까워요. 대신 그룹 메시지는 **멤버 수만큼 로그에 써야** 해서 쓰기 팬아웃 비용이 들어요. (→ 13번)

**실제 사례: Facebook Messenger의 Iris (2014)**
- Iris는 **"메시지 업데이트의 완전히 순서가 정해진 큐(totally ordered queue)"**예요. 새 메시지뿐 아니라 읽음 상태 변경 같은 업데이트도 들어가요.
- 사용자마다 큐 안에 **포인터**가 있어서 "앱에 마지막으로 보낸 위치"와 "디스크 저장소에 마지막으로 쓴 위치"를 따로 기억해요. 포인터는 **전달이 성공해야** 앞으로 가요. 폰이 오프라인이면 포인터가 멈춰 있다가 다시 접속하면 거기서부터 받아요.
- 앱은 처음에 HTTPS로 스냅샷을 받고, 그 뒤엔 **MQTT로 변경분(delta)만** 받아요. 이 구조로 데이터 사용량이 약 40% 줄었다고 해요.
- 큐는 플래시 위 MySQL에 **약 1주일 치**를 두고, 그보다 오래 오프라인이었던 기기는 디스크 저장소에서 받아요.

**설계 포인트 정리**
- 커서는 **기기가 받았다고 확인(ACK)한 뒤에만** 전진시켜요. 먼저 올리면 받다가 끊겼을 때 메시지를 잃어요.
- 너무 오래 오프라인이었던 기기(로그 보관 기간 초과)는 **변경분이 아니라 전체 스냅샷**으로 다시 시작하게 해요.
- 새 기기를 추가하면 커서 0부터 전부 받는 대신 **최근 N개 + 필요할 때 더 불러오기**로 시작해요.

(출처: [Meta Engineering, "Building Mobile-First Infrastructure for Messenger" (2014)](https://engineering.fb.com/2014/10/09/production-engineering/building-mobile-first-infrastructure-for-messenger/))

---

## 11. 읽음 확인과 "입력 중..." 표시는 어떻게 구현하나요? 일반 메시지와 무엇이 다른가요?

사이트와 원서는 두 기능을 다루지 않아요. 성격이 정반대라서 같이 보면 좋아요.

| | 읽음 확인 (Read Receipt) | 입력 중 표시 (Typing Indicator) |
|---|---|---|
| **저장** | **저장해요.** 다른 기기에서 열어도, 나중에 봐도 맞아야 해요 | **저장 안 해요.** 휘발성(ephemeral) 신호예요 |
| **유실되면** | 다음 동기화로 맞춰져야 해요 | 그냥 잃어도 괜찮아요 |
| **데이터 모양** | 메시지마다가 아니라 **(사용자, 채널) → 마지막으로 읽은 순번** 하나 | (사용자, 채널, 만료 시각) |
| **전달** | 일반 메시지처럼 동기화 로그에 넣어요 (→ 10번) | 연결된 상대에게만 실시간으로, 실패하면 버려요 |

**읽음 확인: "메시지마다 읽음 여부"가 아니라 "어디까지 읽었나"**
- 메시지 하나하나에 읽음 플래그를 저장하면 쓰기가 폭발해요. 대신 순번이 있으니 **"채널 X에서 순번 42까지 읽음"** 하나만 저장하면 42 이하가 전부 읽음이에요.
- 내 다른 기기도 이 값을 동기화 받아서 **안 읽은 개수 배지**를 맞춰요.
- **그룹 채팅**에서는 멤버마다 이 값이 있어요. WhatsApp 고객센터에 따르면 그룹에서 두 번째 체크는 **모두가 받았을 때**, 파란 체크 두 개는 **모두가 읽었을 때** 나타나고, 메시지 정보 화면에서 누가 읽었는지 볼 수 있어요. 멤버가 많으면 "읽은 사람 수"만 보여주거나 아예 끄는 앱도 있어요.
- 개인정보 설정으로 읽음 확인을 끌 수 있어야 해요.

**입력 중 표시: 보내는 빈도를 줄이고, 스스로 사라지게**
- 키를 누를 때마다 보내면 안 돼요. 입력을 시작할 때 한 번 보내고, 계속 입력 중이면 **몇 초마다 한 번만 다시** 보내요(스로틀링).
- 수신 측은 일정 시간 안에 갱신이 없으면 **스스로 지워요.** 그래서 "입력 멈춤" 신호가 유실돼도 표시가 영원히 남지 않아요. Discord API 문서는 입력 중 표시가 **10초 뒤 만료**된다고 적고 있어요.
- 큰 그룹에서는 "여러 명이 입력 중..."처럼 묶거나 보내지 않아요. 접속 상태와 같은 팬아웃 문제가 있어요. (→ 12번)

(출처: [WhatsApp 고객센터 「읽음 확인 확인 방법」](https://faq.whatsapp.com/665923838265756/), [Discord 개발자 문서 「Channel」의 Trigger Typing Indicator](https://docs.discord.com/developers/resources/channel))

---

## 12. 접속 상태(presence)를 DAU 5,000만 규모로 운영하면 비용이 얼마나 드나요? 어떻게 줄이나요?

하트비트 방식과 친구 쌍 채널 팬아웃, 큰 그룹에서는 필요할 때만 가져온다는 내용은 notes에 있어요. (→ [notes.md 「하트비트 방식」](notes.md#하트비트-방식-heartbeat-mechanism), [「상태 정보 전송」](notes.md#상태-정보-전송-fanout-model))

숫자로 비용을 계산해 봐요. 동시 접속 비율, 친구 수, 상태 전환 횟수는 **설명을 위한 가정**이에요.

```python
DAY = 24 * 3600
dau = 50_000_000
online_ratio = 0.2          # 가정: 피크에 DAU의 20%가 동시 접속
friends = 200               # 가정: 1인당 친구(구독자) 수
changes_per_day = 20        # 가정: 1인당 하루 온라인↔오프라인 전환 횟수

online = int(dau * online_ratio)
for interval in (5, 30):
    print(f"하트비트 {interval}초 간격: 동시 접속 {online:,}명 → 초당 {online // interval:,}건")

events = dau * changes_per_day * friends
print(f"친구 전원에게 팬아웃: 하루 {events:,}건 ≈ 초당 {events // DAY:,}건 (평균)")

# 개선 1: 상대가 온라인일 때만 보냄 (오프라인 친구에게 보낼 필요 없음)
print(f"온라인 친구에게만: 초당 {int(events * online_ratio) // DAY:,}건")

# 개선 2: 화면에 보이는 사람만 구독 (예: 채팅 목록에 보이는 20명)
visible = 20
print(f"화면에 보이는 {visible}명만 구독: 초당 {int(dau * changes_per_day * visible * online_ratio) // DAY:,}건")

# 큰 그룹: 멤버 10만 명인 방에서 한 명의 상태 변화
print(f"10만 명 그룹에서 1명 상태 변화 → 이벤트 {100_000:,}건, 1만 명이 동시에 바뀌면 {100_000 * 10_000:,}건")
```

실행 결과:
```
하트비트 5초 간격: 동시 접속 10,000,000명 → 초당 2,000,000건
하트비트 30초 간격: 동시 접속 10,000,000명 → 초당 333,333건
친구 전원에게 팬아웃: 하루 200,000,000,000건 ≈ 초당 2,314,814건 (평균)
온라인 친구에게만: 초당 462,962건
화면에 보이는 20명만 구독: 초당 46,296건
10만 명 그룹에서 1명 상태 변화 → 이벤트 100,000건, 1만 명이 동시에 바뀌면 1,000,000,000건
```

**읽는 법**
- notes 그림처럼 **5초마다 하트비트**를 보내면 동시 접속 1,000만 명에서 **초당 200만 건**이에요. 간격을 30초로 늘리면 6분의 1이 돼요. 대신 오프라인 판정이 늦어져요.
- 친구 전원에게 상태를 뿌리면 평균 **초당 230만 건**이에요. 피크는 이보다 몇 배 높아요.
- **온라인인 상대에게만**, 더 나아가 **화면에 보이는 사람만** 구독하게 하면 수십 배 줄어요.
- 10만 명 그룹에서는 한 명의 변화가 10만 이벤트예요. 아침 출근 시간처럼 많은 사람이 동시에 접속하면 **수십억 건**이 돼요. 그래서 큰 그룹에서는 팬아웃을 하지 않아요.

**줄이는 방법**
1. **하트비트를 따로 보내지 않아요.** 이미 웹소켓 연결이 있으니 연결 자체의 ping/pong(→ 3번)이나 연결 종료 이벤트로 판단하고, 별도 presence 하트비트는 줄여요.
2. **보이는 것만 구독해요.** Slack은 클라이언트가 **화면에 보이는 사용자**의 상태 변경만 받고, 게이트웨이 서버가 그 구독을 중계한다고 설명해요.
3. **디바운스해요.** 오프라인 판정은 조금 미뤄서(notes의 30초) 터널·엘리베이터에서 깜빡이지 않게 하고, 짧은 시간에 여러 번 바뀌면 마지막 상태만 보내요.
4. **정확도를 낮춰요.** "온라인" 대신 "최근 접속: 5분 전"처럼 보여주면 실시간으로 뿌릴 필요가 없어요. 요청할 때 `last_active_at`만 읽으면 돼요.
5. **상태는 메모리에만 둬요.** Slack의 presence 서버도 메모리 기반이고 사용자를 해시로 나눠 맡아요. 서버가 죽으면 상태는 하트비트로 금방 다시 채워져요.

(출처: [Slack Engineering, "Real-time Messaging" (2023)](https://slack.engineering/real-time-messaging/))

---

## 13. 그룹이 수천~수십만 명이면 메시지 팬아웃을 어떻게 하나요?

수신자별 받은편지함에 복사하는 방식과 "큰 그룹은 채널 단위로 한 번만 저장하고 읽어 가게" 한다는 보충은 notes에 있어요. (→ [notes.md 「그룹 채팅」](notes.md#그룹-채팅-group-chat)) 뉴스 피드의 쓰기/읽기 시점 팬아웃은 11장 notes에 있어요. (→ [11장 notes 「팬아웃 서비스」](../Ch11/notes.md#팬아웃-서비스-fanout-service))

**팬아웃에는 두 단계가 있어요.** 섞어 생각하면 헷갈려요.

| 단계 | 질문 | 선택지 |
|---|---|---|
| **저장 팬아웃** | 메시지를 몇 번 저장하나? | 멤버별 받은편지함에 복사(쓰기 시점) vs 채널 로그에 한 번(읽기 시점) |
| **전달 팬아웃** | 지금 접속해 있는 사람에게 어떻게 보내나? | 멤버마다 전송 vs **서버 단위로 묶어** 전송 |

**저장: 큰 그룹은 채널 로그 + 멤버별 커서**
- 메시지는 `(channel_id, seq)`로 **한 번만** 저장해요.
- 멤버마다 저장하는 건 **"어디까지 읽었나"** 숫자 하나예요. (→ 11번)
- 기기가 동기화할 때는 "내 채널 목록 × 채널별 최신 순번"을 비교해서 바뀐 채널만 가져와요. (→ 10번)
- 소규모 그룹·1:1은 받은편지함 복사가 더 단순하니, **그룹 크기에 따라 섞어 쓰는 혼합 방식**도 흔해요. 뉴스 피드에서 유명인만 읽기 시점으로 처리하는 것과 같은 생각이에요.

**전달: 사용자가 아니라 서버에 뿌려요**
- 10만 명 그룹이라도 그 사람들이 붙어 있는 **게이트웨이 서버는 수백 대**뿐이에요. 채널 담당 서버가 **구독 중인 게이트웨이 서버마다 한 번씩** 보내면, 각 게이트웨이가 자기 연결들에게 나눠 줘요. Slack의 채널 서버 → 게이트웨이 서버 구조가 이 방식이에요. (→ 6번)
- 오프라인 멤버에게는 실시간 전송을 안 하고, **푸시 알림도 조건부로**(멘션, 알림 설정) 보내요. 10만 명 모두에게 푸시를 보내지 않아요. (→ 15번)

**그룹 크기 제한도 설계의 일부예요**
- 원서는 WeChat이 그룹을 500명으로 제한한다고 소개해요.
- WhatsApp은 2022년 11월 커뮤니티 기능을 내놓으면서 그룹 최대 인원을 **512명에서 1,024명**으로 늘렸어요. E2EE 그룹은 보내는 기기가 암호화 작업을 해야 해서(→ 16번) 크기 제한이 더 중요해요.
- 수십만 명 규모는 사실상 **방송(broadcast) 채널**이에요. 쓰기 권한을 관리자에게만 주고, 읽기는 채널 로그에서 당겨 가게 하는 식으로 기능 자체를 바꿔요.

(출처: [Slack Engineering, "Real-time Messaging" (2023)](https://slack.engineering/real-time-messaging/), [GSMArena, "WhatsApp unveils Communities feature, raises group limit to 1,024 participants" (2022)](https://www.gsmarena.com/whatsapp_unveils_communities_feature_raises_group_limit_to_1024_participants-news-56392.php))

---

## 14. 채팅 기록 저장소는 실제로 어떻게 설계하나요? Discord와 Messenger 사례에서 무엇을 배울 수 있나요?

키-값 저장소를 쓰는 이유, Discord(Cassandra → ScyllaDB)와 Messenger(HBase → MyRocks)의 저장소 변경 검토는 notes에 있어요. (→ [notes.md 「왜 채팅 기록에 키-값 저장소를 쓰나?」](notes.md#왜-채팅-기록에-키-값-저장소를-쓰나), [「데이터 모델」](notes.md#데이터-모델-data-models)) LSM 트리 구조는 6장 답변에 있어요. (→ [6장 답변 16번](../Ch6/answers.md#16-lsm-트리와-b-트리는-어떻게-다르고-언제-무엇을-쓰나요))

**Discord 2017: 파티션 키에 "시간 버킷"을 넣었어요**
- 처음 기본 키는 `(channel_id, message_id)`였는데, 오래되고 활발한 채널은 **파티션 하나가 너무 커졌어요.**
- 그래서 기본 키를 **`((channel_id, bucket), message_id)`**로 바꿨어요. 버킷은 **약 10일** 단위 시간 창이고, 파티션을 100MB 아래로 유지하려는 계산이었어요.
- 정렬은 `created_at`이 아니라 **스노플레이크 메시지 ID**로 해요. 이유는 원서와 같아요. "두 메시지가 같은 생성 시각을 가질 수 있다." (→ [7장 notes 「트위터 스노플레이크」](../Ch7/notes.md#24-트위터-스노플레이크-twitter-snowflake))
- 최근 메시지를 읽을 땐 현재 버킷부터 거꾸로 훑어서, 필요한 개수를 채울 때까지 이전 버킷을 읽어요.

**Discord 2022~2023: 핫 파티션 문제와 ScyllaDB 이전**
- 2022년 초 Cassandra 노드가 **177대**였고, 유지보수 부담과 지연 문제가 컸어요.
- 큰 서버의 인기 채널처럼 **한 파티션에 트래픽이 몰리면**(핫 파티션) 그 노드 전체가 느려졌어요. 정족수 읽기·쓰기를 쓰니 그 지연이 다른 요청까지 번졌어요. (→ [6장 답변 5번](../Ch6/answers.md#5-정족수-n-w-r은-어떻게-동작하나요-w--r--n이-보장하는-것과-보장하지-않는-것은))
- 대책 1: API와 DB 사이에 **Rust로 만든 데이터 서비스**를 두고 **요청 병합(request coalescing)**을 했어요. 같은 행을 여러 사용자가 동시에 요청하면 DB는 **한 번만** 조회해요.
- 대책 2: 2022년 5월 **ScyllaDB로 전환**해서 노드가 **72대**가 됐고, 과거 메시지 조회 p99가 **40~125ms → 약 15ms**, 삽입 p99가 **5~70ms → 5ms**로 줄었어요.

**Messenger: 최근 메시지는 큐, 오래된 건 디스크**
- 2014년 구조에서 최근 업데이트는 Iris 큐(플래시 위 MySQL, 약 1주일 치)가 들고 있고, 그보다 오래된 기록은 별도 디스크 저장소에서 읽어요. (→ 10번)
- 즉 **뜨거운 데이터와 차가운 데이터를 다른 계층에** 둬요.

**설계 교훈**

| 교훈 | 이유 |
|---|---|
| 파티션 키는 **(채널, 시간 버킷)** | 채널만으로는 파티션 크기에 상한이 없어요 |
| 정렬 키는 **시간순 정렬 가능한 ID** | 채널 안에서 범위 조회(`seq < X` 최근 50개)가 한 번에 돼요 |
| 핫 파티션 대책을 **DB 앞에** | 캐시, 요청 병합, 처리율 제한으로 같은 키 폭주를 흡수해요 |
| 최근/과거 데이터를 **계층으로** | 대부분의 읽기는 최근 메시지예요 (notes의 롱테일 설명) |
| 저장소는 **바뀔 수 있다** | 두 회사 모두 옮겼어요. 데이터 접근을 서비스 계층 뒤로 숨겨 두면 이전이 쉬워요 |

(출처: [Discord, "How Discord Stores Billions of Messages" (2017)](https://discord.com/blog/how-discord-stores-billions-of-messages), [Discord, "How Discord Stores Trillions of Messages" (2023)](https://discord.com/blog/how-discord-stores-trillions-of-messages), [Meta Engineering, "Building Mobile-First Infrastructure for Messenger" (2014)](https://engineering.fb.com/2014/10/09/production-engineering/building-mobile-first-infrastructure-for-messenger/))

---

## 15. 오프라인 사용자에게 푸시 알림은 어떻게 보내나요? APNs·FCM에는 어떤 제약이 있나요?

APNs·FCM의 역할과 알림 시스템 전체 구조는 10장 notes에 있어요. (→ [10장 notes 「구성요소」](../Ch10/notes.md#구성요소-components)) 여기서는 **채팅에 특화된** 부분만 봐요.

**흐름**
```
메시지 저장 → 수신자의 기기별 연결 상태 확인 (세션 레지스트리, 6번)
   ├─ 연결된 기기: 웹소켓으로 바로 전달
   └─ 연결 없는 기기: 알림 설정 확인(음소거? 멘션만?) → 알림 서버 → APNs / FCM
```

**채팅 푸시는 "깨우기 신호"로 생각해요**
- 푸시는 **유실·지연·합쳐짐**이 있을 수 있어요. 그래서 메시지 원본을 푸시에 의존하면 안 돼요.
- 앱은 푸시를 받거나 열리면 **커서 기반 동기화**로 진짜 메시지를 가져와요. (→ 10번) 푸시는 "새 메시지가 있다"는 신호와 미리보기 정도만 맡아요.

**플랫폼 제약 (공식 문서 기준)**

| | APNs | FCM |
|---|---|---|
| **페이로드 크기** | 최대 **4KB(4,096바이트)**, VoIP 알림은 5KB | 최대 **4,096바이트** (Firebase 콘솔에서 보낼 땐 1,000자) |
| **합치기** | `apns-collapse-id`(최대 64바이트)가 같으면 여러 알림을 하나로 합쳐요 | `collapse_key`. 기기당 동시에 **최대 4개** 키만 유지해요 |
| **오프라인 동안 쌓이는 수** | — | Android는 합쳐지지 않는 메시지를 **100개**까지 저장하고, 넘으면 **전부 버린 뒤** "한도 도달" 신호를 보내요. 앱은 서버에서 **전체 동기화**를 해야 해요 |

- 긴 메시지는 4KB에 안 들어가니 **앞부분만 미리보기**로 넣어요.
- FCM의 100개 제한은 "푸시는 깨우기 신호, 진짜 데이터는 동기화"라는 원칙이 왜 필요한지 보여줘요.

**채팅에서 신경 쓸 점**
- **다른 기기에서 이미 읽었으면** 알림을 지워야 해요. 읽음 상태를 동기화하면서 조용한 푸시(백그라운드 알림)로 배지와 알림을 정리해요. (→ 11번)
- **큰 그룹은 조건부로**: 멘션이나 답장만 알리고, 짧은 시간에 여러 개 오면 "새 메시지 12개"로 합쳐요.
- **E2EE 앱**은 서버가 본문을 모르니 푸시에 암호문을 넣어 기기에서 풀거나, 내용 없이 신호만 보내고 앱이 가져오게 해요. (→ 16번)
- 기기 토큰이 무효가 되면(앱 삭제 등) APNs·FCM이 오류로 알려 주니 **토큰을 정리**해요.

(출처: [Apple Developer 「Sending notification requests to APNs」](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns), [Firebase 「Firebase Cloud Messaging message types」](https://firebase.google.com/docs/cloud-messaging/customize-messages/set-message-type), [Firebase 「Non-collapsible and collapsible messages」](https://firebase.google.com/docs/cloud-messaging/customize-messages/collapsible-message-types))

---

## 16. 종단 간 암호화(E2EE)는 어떻게 동작하나요? 그룹 채팅과 여러 기기에서는 무엇이 어려워지나요?

notes에는 원서가 E2EE를 범위에서 뺐고 WhatsApp이 Signal Protocol 기반이라는 보충만 있어요. (→ [notes.md 「향후 확장」](notes.md#향후-확장-future-extensions))

**전송 구간 암호화(TLS)와 무엇이 다른가요?** `wss://`(TLS)는 클라이언트↔서버 구간만 암호화해요. 서버에서는 평문이 보여요. E2EE는 **보낸 기기에서 암호화해서 받는 기기에서만** 풀 수 있어요. 서버는 암호문만 저장·중계해요.

**1:1: Signal Protocol의 두 단계**

| 단계 | 하는 일 |
|---|---|
| **키 합의 (X3DH → PQXDH)** | 받는 사람(Bob)이 **신원 키, 서명된 사전 키(prekey), 일회용 사전 키**를 미리 서버에 올려 둬요. Alice는 Bob이 **오프라인이어도** 서버에서 이 묶음(prekey bundle)을 받아 공유 비밀을 만들고 첫 메시지를 보낼 수 있어요. PQXDH는 X3DH를 확장해 양자 내성 키 캡슐화(KEM)를 더한 버전이에요. 명세의 예시는 CRYSTALS-Kyber-1024예요 |
| **메시지 암호화 (Double Ratchet)** | 메시지마다 키를 바꿔요(래칫). 지금 키가 털려도 **과거 메시지를 못 풀고(전방 비밀성)**, 대화가 이어지면 **미래 메시지도 다시 안전해져요(침해 후 보안)** |

채팅 서버 입장에서는 **"사전 키 묶음 저장소"**와 **"암호문 보관함"** 역할이 추가돼요. 서버 설계 자체는 이 장과 거의 같아요.

**여러 기기: 기기마다 따로 암호화해요**
- WhatsApp은 2021년 다중 기기 지원에서 **기기마다 고유한 신원 키**를 두고, 보내는 앱이 **상대의 모든 기기 + 내 다른 기기마다 따로 암호화**하는 **클라이언트 팬아웃** 방식을 택했어요. 휴대폰 1대 + 휴대폰이 아닌 동반 기기 최대 4대까지예요.
- 새 기기를 연결하면 **주 기기가 최근 대화를 암호화해서** 넘겨줘요. 서버가 기록을 줄 수 없으니까요.
- 그래서 notes의 "서버에서 `cur_max_message_id`보다 큰 메시지를 가져오는" 동기화(→ 10번)는 E2EE에서는 **기기별 암호문 사본**이 있어야 성립해요.

**그룹: Sender Keys**
- 멤버마다 1:1로 암호화하면 보내는 비용이 멤버 수에 비례해요. 그래서 WhatsApp·Signal 등은 **Sender Keys**를 써요. 각 멤버가 자기 "보내기 키"를 다른 멤버들에게 1:1 암호화 채널로 **한 번 나눠 주고**, 그 뒤엔 메시지를 **한 번만 암호화**해서 서버가 팬아웃해요.
- **멤버가 나갈 때가 비싸요.** 나간 사람이 모두의 보내기 키를 알고 있으니, WhatsApp 백서는 멤버가 나가면 **모든 참여자가 Sender Key를 지우고 새로 시작**한다고 설명해요. 큰 그룹에서 멤버 변경이 잦으면 키 재배포 비용이 커요.
- IETF의 **MLS(RFC 9420, 2023년 7월)**는 트리 구조로 그룹 키 갱신 비용을 **그룹 크기의 로그**에 비례하게 줄였어요. 큰 그룹 E2EE를 위해 나온 표준이에요.

**E2EE를 켜면 서버가 못 하게 되는 일**

| 기능 | 영향 |
|---|---|
| 서버 측 검색 | 서버가 내용을 모르니 **기기에서만** 검색할 수 있어요 (→ 17번) |
| 새 기기 기록 동기화 | 기기 간 전송이나 별도 암호화 백업이 필요해요 |
| 스팸·악성 링크 탐지 | 내용 기반 필터를 못 해요. 신고, 메타데이터 기반으로 해야 해요 |
| 푸시 미리보기 | 서버가 본문을 못 넣어요 (→ 15번) |

Meta는 2023년 12월 Messenger 1:1 대화를 기본 E2EE로 바꾸면서, 서버 기록에 기대던 기능을 다시 만들어야 했다고 밝혔어요. 예를 들어 암호문을 서버에 두고 필요할 때 불러오는 **Labyrinth**라는 암호화 저장소를 만들었어요.

(출처: [Signal 「PQXDH 명세」](https://signal.org/docs/specifications/pqxdh/), [Signal 「Double Ratchet 명세」](https://signal.org/docs/specifications/doubleratchet/), [Meta Engineering, "How WhatsApp enables multi-device capability" (2021)](https://engineering.fb.com/2021/07/14/security/whatsapp-multi-device/), [WhatsApp 암호화 백서](https://www.whatsapp.com/security/WhatsApp-Security-Whitepaper.pdf), [Wikipedia 「Sender Keys」](https://en.wikipedia.org/wiki/Sender_Keys), [RFC 9420 (MLS)](https://www.rfc-editor.org/rfc/rfc9420.html), [Meta Engineering, "Building end-to-end security for Messenger" (2023)](https://engineering.fb.com/2023/12/06/security/building-end-to-end-security-for-messenger/))

---

## 17. 메시지 검색은 어떻게 구현하나요? 종단 간 암호화를 쓰면 검색은 어떻게 되나요?

사이트와 원서는 검색을 다루지 않아요. notes의 "롱테일" 설명에 검색이 오래된 메시지에 무작위로 접근하는 예로만 나와요. (→ [notes.md 「왜 채팅 기록에 키-값 저장소를 쓰나?」](notes.md#왜-채팅-기록에-키-값-저장소를-쓰나))

**왜 키-값 저장소만으로는 안 되나요?** 메시지 저장소는 `(채널, 순번)`으로 찾도록 설계돼 있어요. "회의 자료"라는 단어가 들어간 메시지를 찾으려면 **단어 → 메시지 목록**인 **역색인(inverted index)**이 따로 필요해요. 그래서 보통 Elasticsearch 같은 검색 엔진을 **별도로** 두고, 메시지 저장 이벤트를 큐로 받아 비동기로 색인해요. (→ [1장 notes 「메시지 큐」](../Ch1/notes.md#10-메시지-큐-message-queue))

**실제 사례: Discord**

| | 기존 설계 (2017년 글) | 2025년 글에서 밝힌 개선 |
|---|---|---|
| 엔진 | Elasticsearch 클러스터 2개 | Elasticsearch 클러스터 **40개**, Kubernetes 위에서 운영 |
| 나누는 기준 | 서버(guild) 또는 DM 단위 | 작은 클러스터 묶음(cell). 인덱스 하나는 메시지 약 2억 개·50GB를 목표 |
| 색인 큐 | Redis 기반 큐, **게으른 색인**(검색하는 서버만) | Redis 큐는 밀리면 메시지를 잃어서 **PubSub**으로 교체 |
| 큰 서버 | 한 인덱스에 몰림. Lucene 인덱스 하나는 문서 약 20억 개가 한계 | 큰 서버는 전용 cell + 여러 샤드로 다시 색인 |
| DM 검색 | 채널 단위라 여러 DM을 한꺼번에 검색하기 비쌌음 | **사용자 ID로** 나누고, DM 하나를 **두 참여자 쪽에 각각** 색인 (저장 2배) |
| 성능 | 중앙값 500ms, p99 1초 | 중앙값 100ms 미만, p99 500ms 미만 |

**설계 포인트**
- **권한 필터가 핵심이에요.** 검색 결과에 내가 **볼 수 없는 채널**의 메시지가 나오면 안 돼요. 색인 단위를 "서버", "사용자"처럼 **권한 경계에 맞추면** 검색 범위가 자연스럽게 좁혀져요.
- **삭제·수정도 색인에 반영**해야 해요. 지운 메시지가 검색되면 개인정보 문제가 돼요.
- 검색은 몇 초 늦게 반영돼도 괜찮아요. 실시간 전달 경로와 **분리**해서, 검색 장애가 채팅을 멈추지 않게 해요.

**E2EE에서는?**
- 서버는 암호문만 가지고 있으니 **서버 측 검색은 불가능**해요.
- 그래서 **기기 안에서** 복호화된 메시지로 로컬 색인(예: SQLite 전문 검색)을 만들어 검색해요. 기기에 없는 오래된 메시지는 검색되지 않고, 새 기기에서는 기록을 넘겨받은 만큼만 검색돼요. (→ 16번)
- 암호화된 채로 검색하는 연구(검색 가능한 암호화)도 있지만, 대형 메신저가 이를 메시지 검색에 쓴다고 공개한 사례는 찾지 못했어요.

(출처: [Discord, "How Discord Indexes Billions of Messages" (2017)](https://discord.com/blog/how-discord-indexes-billions-of-messages), [Discord, "How Discord Indexes Trillions of Messages" (2025)](https://discord.com/blog/how-discord-indexes-trillions-of-messages))
