# Chapter 26 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 2PC·사가: [22장 notes](../Ch22/notes.md#서비스-간-데이터-일관성-data-consistency-among-services) · TC/C·이벤트 소싱: [27장 notes](../Ch27/notes.md#tcc-방식의-분산-트랜잭션-try-confirmcancel) · 재시도와 DLQ: [10장 답변 6번](../Ch10/answers.md#6-제3자-서비스가-실패하면-어떤-오류는-재시도하고-어떤-오류는-버리나요-재시도-큐와-dlq는-어떻게-구성하나요)

---

## 1. 멱등 키는 서버에서 실제로 어떻게 구현하나요? Stripe는 키를 얼마나 보관하고, 같은 키로 다른 요청이 오면 어떻게 하나요?

"멱등 키를 유니크 키로 INSERT하고, 충돌하면 이전 결과를 돌려준다"는 기본 원리와 동시 요청(409), 24시간 보관 요약은 notes에 있어요. (→ [notes.md 「최대 한 번 보장: 멱등성」](notes.md#최대-한-번-보장-멱등성-idempotency)) 호텔 예약에서 같은 원리를 쓴 예는 22장에 있어요. (→ [22장 notes 「상황 1」](../Ch22/notes.md#상황-1-같은-사용자가-두-번-클릭))

여기서는 **서버가 지켜야 할 세부 규칙**을 Stripe 문서 기준으로 정리하고, 코드로 직접 돌려 봐요.

**Stripe API v1의 멱등 키 규칙**

| 항목 | 규칙 |
|---|---|
| **키 형식** | 클라이언트가 만들어요. UUID v4처럼 충분히 무작위인 값을 권장하고, 최대 **255자**예요. 이메일 같은 개인정보는 키로 쓰지 말라고 해요 |
| **키 만드는 방법 두 가지** | ① 무작위 값(UUID v4) ② 장바구니 ID처럼 **사용자 객체에서 파생**. ②는 "결제 버튼 두 번 누르기"를 막기 쉬워요. notes 설계의 `payment_order_id`가 ②에 해당해요 |
| **보관 기간** | **최소 24시간** 보관 뒤 지울 수 있어요. 지워진 뒤 같은 키를 쓰면 **새 요청**으로 처리돼요 |
| **파라미터 비교** | 같은 키에 **다른 파라미터**가 오면 오류를 내요(실수로 키를 재사용하는 것을 막으려고) |
| **무엇을 저장하나** | 엔드포인트 **실행이 시작된 뒤**의 첫 결과(상태 코드 + 본문)를 저장해요. **500 오류도 저장**돼서 재시도해도 같은 500이 와요 |
| **저장하지 않는 경우** | 파라미터 검증 실패, 잘못된 API 키, 처리율 제한, **같은 키 요청이 동시에 실행 중(409)** → 실행이 시작되지 않았으니 저장 안 해요. 원인을 고친 뒤 재시도하면 돼요 |
| **재생 표시** | 저장된 응답을 돌려줄 때 `Idempotent-Replayed: true` 헤더를 붙여요 |
| **GET/DELETE** | 원래 멱등이라 키를 보내도 효과가 없어요 |

> 💡 보충: Stripe **API v2**는 규칙이 달라요. 성공한 작업은 반복하지 않되, 실패했거나 일부만 된 작업은 가능하면 **끝까지 다시 실행**해서 갱신된 응답을 돌려주고, 재생 기간도 **30일**이에요. 같은 회사 API라도 버전마다 다를 수 있으니 문서를 꼭 확인해요.

**표준화 상황:** IETF 초안(draft-ietf-httpapi-idempotency-key-header)은 2026년 11월 기준 **09판**이 최신이고 아직 RFC가 아니에요. 초안이 권하는 응답 코드는 이래요.

| 상황 | 초안의 응답 |
|---|---|
| 키가 필요한데 없음 | `400 Bad Request` |
| 같은 키에 **다른 본문** | `422 Unprocessable Content` |
| 같은 키의 첫 요청이 **아직 처리 중** | `409 Conflict` |

아래 코드는 sqlite3로 멱등 키 저장소를 만든 거예요. 요청 본문의 해시를 같이 저장해서 "같은 키, 다른 본문"을 잡아내요.

```python
# 멱등 키 저장소: 같은 키 + 같은 요청이면 저장된 응답을 그대로 돌려주고, PSP는 한 번만 호출해요.
import sqlite3, json, hashlib

db = sqlite3.connect(":memory:")
db.execute("""CREATE TABLE idempotency_keys (
    key          TEXT PRIMARY KEY,          -- 유니크 제약이 핵심
    request_hash TEXT NOT NULL,             -- 같은 키에 다른 요청이 오는지 검사
    status       TEXT NOT NULL,             -- in_progress / done
    response     TEXT)""")

psp_calls = []                              # PSP가 실제로 청구한 횟수

def charge(key, body, crash_before_save=False):
    h = hashlib.sha256(json.dumps(body, sort_keys=True).encode()).hexdigest()
    try:
        with db:                            # ① 키 선점: INSERT가 성공한 요청만 진행
            db.execute("INSERT INTO idempotency_keys VALUES (?,?,?,NULL)",
                       (key, h, "in_progress"))
    except sqlite3.IntegrityError:          # ② 이미 본 키
        req_hash, status, resp = db.execute(
            "SELECT request_hash, status, response FROM idempotency_keys WHERE key=?",
            (key,)).fetchone()
        if req_hash != h:
            return 422, "같은 키에 다른 요청 본문"
        if status == "in_progress":
            return 409, "같은 키의 요청이 아직 처리 중"
        return 200, json.loads(resp) | {"replayed": True}
    psp_calls.append(body["amount"])        # ③ 외부 호출 (실제로는 PSP에도 같은 키를 넘겨요)
    if crash_before_save:
        return 500, "응답 저장 전에 서버가 죽음"
    resp = {"charge_id": f"ch_{len(psp_calls)}", "amount": body["amount"]}
    with db:                                # ④ 결과 저장
        db.execute("UPDATE idempotency_keys SET status='done', response=? WHERE key=?",
                   (json.dumps(resp), key))
    return 200, resp

body = {"amount": 315, "currency": "usd"}
print("첫 요청      :", charge("k-1", body))
print("재시도       :", charge("k-1", body))
print("본문 바뀜    :", charge("k-1", {"amount": 999, "currency": "usd"}))
print("저장 전 죽음 :", charge("k-2", body, crash_before_save=True))
print("그 뒤 재시도 :", charge("k-2", body))
print("PSP 청구 횟수:", len(psp_calls), "(k-1 한 번, k-2 한 번)")
```

실행 결과:
```
첫 요청      : (200, {'charge_id': 'ch_1', 'amount': 315})
재시도       : (200, {'charge_id': 'ch_1', 'amount': 315, 'replayed': True})
본문 바뀜    : (422, '같은 키에 다른 요청 본문')
저장 전 죽음 : (500, '응답 저장 전에 서버가 죽음')
그 뒤 재시도 : (409, '같은 키의 요청이 아직 처리 중')
PSP 청구 횟수: 2 (k-1 한 번, k-2 한 번)
```

**읽는 법**
- 재시도는 PSP를 다시 부르지 않고 **저장된 응답**을 돌려줘요(`replayed`).
- 마지막 두 줄이 중요해요. `k-2`는 PSP 청구는 됐는데 응답을 저장하기 전에 서버가 죽었어요. 키가 `in_progress`로 **영원히 묶여서** 재시도가 계속 409를 받아요. 그래서 실무에서는 두 가지를 더 해요.
  1. **잠금 만료:** `locked_at` 같은 시각을 같이 저장하고, 일정 시간이 지나면 다른 요청이 다시 가져갈 수 있게 해요. Brandur Leach(전 Stripe 엔지니어)의 Postgres 구현 글도 `locked_at`과 잠금 제한 시간을 둬요.
  2. **PSP에 같은 키를 넘기기:** 다시 가져간 요청이 PSP를 또 불러도, PSP 쪽에서 같은 키(notes의 nonce)로 중복을 막아 줘요. 이게 "우리 멱등성 + PSP 멱등성"을 **둘 다** 두는 이유예요. (→ 2번, 3번)

> 💡 보충: 위 글은 키 보관을 "24시간 정도"로 시작하지만, 정리 작업(reaper) 부분에서는 **72시간 정도**를 권해요. 금요일 밤에 생긴 버그를 월요일에 고치고 재시도할 수 있게 하려는 거예요. 보관 기간은 "클라이언트가 재시도를 멈추는 시점"보다 길어야 해요.

(출처: [Stripe: Idempotent requests](https://docs.stripe.com/api/idempotent_requests), [Stripe: Advanced error handling](https://docs.stripe.com/error-low-level), [IETF draft-ietf-httpapi-idempotency-key-header](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/), [Brandur Leach: Implementing Stripe-like Idempotency Keys in Postgres](https://brandur.org/idempotency-keys))

---

## 2. PSP 호출이 타임아웃 나서 결제가 됐는지 안 됐는지 모르면 어떻게 하나요?

**"모른다"를 하나의 정식 상태로 다뤄요.** 타임아웃은 실패가 아니에요. PSP가 요청을 못 받았을 수도, 받아서 청구까지 끝냈을 수도 있어요. Stripe 문서도 연결이 끊기면 "원래 요청이 성공했는지 알 수 없다"고 해요.

notes의 `payment_order_status`는 `EXECUTING`에서 멈춘 주문을 백그라운드 작업이 찾아 경보를 보낸다고 했어요. (→ [notes.md 「결제 서비스 데이터 모델」](notes.md#결제-서비스-데이터-모델-payment-service-data-model)) 그 백그라운드 작업이 실제로 할 일을 정리하면 이래요.

**응답 종류별 대응 (Stripe 문서 기준)**

| 받은 것 | 뜻 | 할 일 |
|---|---|---|
| **응답 없음 (타임아웃, 연결 끊김)** | 결과 모름 | **같은 키, 같은 파라미터**로 재시도. Stripe는 원래 요청 후 **24시간 안**에만 이렇게 재시도하라고 해요 |
| **500번대** | 결과 모름 (부작용이 생겼을 수 있음) | **새 키로 재시도 금지.** 객체를 조회하고 웹훅을 보며 실제 결과를 먼저 확인해요. v1은 500도 키에 저장돼서 같은 키 재시도는 같은 500을 돌려줘요 |
| **409** (같은 키 실행 중) | 아직 처리 중 | 기다렸다가 **같은 키**로 재시도. 새 키를 쓰면 두 번째 결제가 시작될 수 있어요 |
| **429** (처리율 제한) | 실행 안 됨 | 지수 백오프로 재시도 (→ [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터)) |
| **400번대** (검증 실패 등) | 실행 안 됐거나 확정 실패 | 재시도해도 같은 결과. 파라미터를 바꿔야 한다면 **원래 작업이 성공하지 않았고 실행 중도 아님을 확인한 뒤** 새 키로 |
| **402** (카드 거절 등) | 확정 실패 | 재시도하지 않고 사용자에게 다른 결제 수단을 요청해요 |

Stripe는 `Stripe-Should-Retry` 응답 헤더(`true`/`false`)로 재시도 여부를 직접 알려 주기도 해요. 헤더가 없으면 상태 코드로 판단해요.

**"모름" 상태를 푸는 순서**

1. **같은 키로 재시도** (재시도 큐, 지수 백오프 + 지터). PSP 쪽 멱등성 덕분에 이미 청구됐어도 두 번 청구되지 않아요.
2. **조회 API로 확인:** 결제 주문 ID로 PSP에 상태를 물어봐요. 이걸 하려면 **결제를 만들 때 우리 ID를 PSP 객체에 넣어 둬야** 해요. Stripe는 `metadata`에 로컬 식별자를 넣어 두라고 권해요. 그래야 장애 복구 중에 Stripe가 만든 객체를 웹훅으로 받았을 때도 우리 기록과 맞출 수 있어요.
3. **웹훅 기다리기:** 비동기로 최종 결과가 와요. (→ 11번)
4. **재시도 기간이 끝나도 모르면 멈추고 대사:** Stripe는 24시간이 지나도 결과를 모르면 **옛 키로도 새 키로도 재시도하지 말고** 조회·대시보드·웹훅으로 결과를 맞추라고 해요. 그래도 모르면 고객지원에 문의한 뒤에 다시 시도하라고 해요. 마지막 안전망은 다음 날 정산 파일 대사예요. (→ 12번)

**사용자 화면:** 결과를 모르는 동안에는 "결제 처리 중"을 보여 줘요. 이 상황에서 사용자에게 "다시 결제하기" 버튼을 주면 새 결제 주문(새 키)이 만들어져 **이중 결제**가 돼요. notes의 "지연 결제는 pending 상태로 보여 준다"와 같은 원칙이에요. (→ [notes.md 「결제 처리 지연 대응」](notes.md#결제-처리-지연-대응-handling-payment-processing-delays))

> ⚠️ 흔한 실수: 타임아웃을 `FAILED`로 기록하고 장바구니를 되돌리는 것. 나중에 PSP 정산 파일에 "성공"으로 나타나면 **돈은 받았는데 주문은 없는** 상태가 돼요. 확정되기 전까지는 `FAILED`가 아니라 `EXECUTING`(또는 `UNKNOWN`)으로 둬요.

(출처: [Stripe: Advanced error handling](https://docs.stripe.com/error-low-level))

---

## 3. 결제 주문 상태(DB)와 PSP 호출은 한 트랜잭션으로 묶을 수 없는데, 중간에 서버가 죽으면 어떻게 복구하나요?

**PSP 호출을 기준으로 작업을 여러 로컬 트랜잭션으로 쪼개고, "어디까지 했는지"를 DB에 남겨요.** PSP는 우리 DB 트랜잭션에 참여하지 않아요(→ 14번). 그래서 "PSP 청구 + DB 기록"을 원자적으로 묶을 수 없고, 죽는 순간에 따라 둘 중 하나만 된 상태가 생겨요.

Brandur Leach의 글은 이것을 **원자적 단계(atomic phase)**와 **복구 지점(recovery point)**으로 정리해요.

| 용어 | 뜻 |
|---|---|
| **외부 상태 변경 (foreign state mutation)** | 우리 DB 밖에서 일어나는 변경. PSP 청구, 이메일 발송 등. 되돌릴 수 없어요 |
| **원자적 단계** | 외부 호출과 외부 호출 사이의 로컬 작업을 **한 DB 트랜잭션**으로 묶은 것. 외부 호출 **전에** 커밋해요 |
| **복구 지점** | 마지막으로 끝난 단계 이름. 단계와 **같은 트랜잭션**에서 갱신해요. 재시도는 여기서부터 이어서 해요 |

**notes의 결제 주문에 적용하면**

```
[단계 1: 트랜잭션]  payment_order INSERT (NOT_STARTED) + 멱등 키 기록
        ↓ 커밋
[단계 2: 트랜잭션]  status = EXECUTING, recovery_point = 'psp_called'
        ↓ 커밋
[외부 호출]         PSP 결제 요청 (멱등 키 = payment_order_id)
        ↓
[단계 3: 트랜잭션]  status = SUCCESS/FAILED + PSP 응답 저장 + 아웃박스 이벤트(→ 4번)
        ↓ 커밋
```

**죽는 지점별 복구**

| 죽은 지점 | DB에 남은 상태 | 복구 |
|---|---|---|
| 단계 1·2 도중 | 트랜잭션이 롤백돼서 이전 상태 | 그냥 처음부터 다시 |
| PSP 호출 직전/직후, 단계 3 전 | `EXECUTING` | **같은 키로 PSP 재호출** 또는 조회. PSP가 중복을 막아 줘요 |
| 단계 3 이후 | `SUCCESS` + 아웃박스 | 아웃박스 릴레이가 이어서 처리 |

**누가 복구를 시작하나요?** 클라이언트가 같은 멱등 키로 재시도하면 그 요청이 이어서 처리해요. 클라이언트가 사라지면, 위 글의 **완료자(completer)** 같은 백그라운드 작업이 오래된 `EXECUTING` 주문을 찾아 끝까지 밀어붙여요. notes의 "상태를 주기적으로 확인하는 백그라운드 작업"이 바로 이 역할이에요.

> 💡 보충: 단계를 나누는 원칙은 "**외부 호출 하나 = 경계 하나**"예요. 외부 호출을 DB 트랜잭션 **안에서** 하면 안 돼요. PSP가 몇 초씩 걸리는 동안 DB 잠금을 쥐고 있게 되고, 트랜잭션이 롤백돼도 PSP 청구는 되돌려지지 않아요.

(출처: [Brandur Leach: Implementing Stripe-like Idempotency Keys in Postgres](https://brandur.org/idempotency-keys))

---

## 4. 결제 성공 뒤 지갑·원장 갱신을 "정확히 한 번" 하려면 어떻게 하나요? 아웃박스와 멱등 소비자는 무엇인가요?

"정확히 한 번 = 재시도(최소 한 번) + 멱등성(최대 한 번)"이라는 공식과 `wallet_updated`·`ledger_updated` 플래그는 notes에 있어요. (→ [notes.md 「정확히 한 번 전달」](notes.md#정확히-한-번-전달-exactly-once-delivery)) 메시지 큐의 세 가지 전달 보장과 아웃박스 패턴 소개는 1장 답변에, Kafka 안에서의 정확히 한 번은 19장에 있어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요), [19장 notes 「정확히 한 번」](../Ch19/notes.md#정확히-한-번-exactly-once))

결제 경로에서는 두 장치를 **양쪽 끝에** 하나씩 둬요.

| 장치 | 어디에 | 막는 것 |
|---|---|---|
| **트랜잭셔널 아웃박스** | 보내는 쪽 (결제 서비스) | "상태는 SUCCESS로 바꿨는데 이벤트 발행 전에 죽음" → **유실** |
| **멱등 소비자** | 받는 쪽 (지갑, 원장) | 릴레이·큐가 같은 이벤트를 두 번 줌 → **이중 반영** |

- **아웃박스:** 상태 변경과 "보낼 이벤트" 행을 **같은 DB 트랜잭션**에 넣어요. 별도 릴레이가 아웃박스를 읽어 큐로 보내요. 커밋되면 이벤트는 언젠가 반드시 나가요(최소 한 번). 대신 릴레이가 보낸 뒤 "보냄" 표시 전에 죽으면 **두 번** 나가요.
- **멱등 소비자:** 처리한 이벤트 ID를 기록하는 테이블을 두고, **"이벤트 ID 기록 + 잔액 변경"을 한 트랜잭션**으로 해요. 이미 있는 ID면 유니크 제약 위반으로 전체가 롤백돼서 건너뛰어요.

```python
# 아웃박스 + 멱등 소비자: 상태 변경과 "보낼 이벤트"를 한 트랜잭션에 넣고, 소비자는 이벤트 ID로 중복을 걸러요.
import sqlite3
pay = sqlite3.connect(":memory:")       # 결제 서비스 DB
pay.executescript("""
CREATE TABLE payment_orders (id TEXT PRIMARY KEY, status TEXT);
CREATE TABLE outbox (event_id TEXT PRIMARY KEY, payload TEXT, published INTEGER DEFAULT 0);
INSERT INTO payment_orders VALUES ('po-1', 'EXECUTING');
""")
wallet = sqlite3.connect(":memory:")    # 지갑 서비스 DB
wallet.executescript("""
CREATE TABLE balances (seller TEXT PRIMARY KEY, amount INTEGER);
CREATE TABLE processed_events (event_id TEXT PRIMARY KEY);
INSERT INTO balances VALUES ('A', 0);
""")

# 1) PSP 성공 응답을 받으면: 상태 변경 + 아웃박스 기록을 "한 트랜잭션"으로
with pay:
    pay.execute("UPDATE payment_orders SET status='SUCCESS' WHERE id='po-1'")
    pay.execute("INSERT INTO outbox(event_id, payload) VALUES ('evt-po-1-success', 'A:9700')")

queue = []
def relay(crash_before_mark=False):     # 2) 릴레이: 미발행 이벤트를 큐로 보내고 표시
    for eid, payload in pay.execute("SELECT event_id, payload FROM outbox WHERE published=0").fetchall():
        queue.append((eid, payload))
        if crash_before_mark:
            return                      # 보낸 뒤 표시 전에 죽음 → 다음 실행 때 또 보냄
        with pay:
            pay.execute("UPDATE outbox SET published=1 WHERE event_id=?", (eid,))

def consume(eid, payload):              # 3) 멱등 소비자: 처리 기록과 잔액 변경을 한 트랜잭션으로
    seller, amt = payload.split(":")
    try:
        with wallet:
            wallet.execute("INSERT INTO processed_events VALUES (?)", (eid,))
            wallet.execute("UPDATE balances SET amount = amount + ? WHERE seller=?", (int(amt), seller))
        return "반영"
    except sqlite3.IntegrityError:
        return "중복이라 건너뜀"

relay(crash_before_mark=True)
relay()
print("큐에 들어간 메시지:", [e for e, _ in queue])
for eid, payload in queue:
    print(f"{eid}: {consume(eid, payload)}")
print("판매자 A 잔액:", wallet.execute("SELECT amount FROM balances WHERE seller='A'").fetchone()[0])
```

실행 결과:
```
큐에 들어간 메시지: ['evt-po-1-success', 'evt-po-1-success']
evt-po-1-success: 반영
evt-po-1-success: 중복이라 건너뜀
판매자 A 잔액: 9700
```

**읽는 법:** 릴레이가 같은 이벤트를 두 번 보냈지만(최소 한 번), 지갑은 이벤트 ID로 걸러서 **9700이 한 번만** 들어갔어요(최대 한 번). 둘을 합쳐 지갑 입장에서 "정확히 한 번"이 돼요.

> 💡 보충: 이벤트 ID는 **비즈니스 의미로** 만들어요(`evt-po-1-success`처럼 "주문 + 사건"). 릴레이가 보낼 때마다 새 UUID를 붙이면 중복을 못 걸러요. 또 처리 기록(`processed_events`)은 **소비자 자신의 DB**에 잔액과 같이 있어야 해요. Redis 같은 다른 저장소에 따로 두면 "기록은 됐는데 잔액 반영 전에 죽음"이 다시 생겨요.

(출처: [microservices.io: Transactional outbox](https://microservices.io/patterns/data/transactional-outbox.html), [microservices.io: Idempotent consumer](https://microservices.io/patterns/communication-style/idempotent-consumer.html))

---

## 5. 금액을 float로 다루면 정확히 어떤 문제가 생기나요? 정수(최소 단위)와 Decimal 중 무엇을 쓰고, 반올림과 나눗셈은 어떻게 하나요?

`0.1 + 0.2` 오차와 "전송은 문자열/최소 단위 정수, 저장은 DECIMAL/BIGINT, 코드는 BigDecimal/Decimal"이라는 실무 패턴은 notes에 있어요. (→ [notes.md 「결제 서비스 API」](notes.md#결제-서비스-api-apis-for-payment-service))

**왜 생기나요?** float(IEEE 754 배정밀도)는 2진 소수라서 0.1 같은 10진 소수를 **정확히 담지 못하고 가장 가까운 2진 값**을 담아요. 한 번은 티가 안 나도 **더하고, 비교하고, 반올림할 때** 드러나요.

```python
# 금액을 float, Decimal, 정수(최소 단위)로 다룰 때의 차이
from decimal import Decimal, ROUND_HALF_UP, ROUND_HALF_EVEN

print("float 합계   :", 0.1 + 0.2)
print("float 비교   :", 0.1 + 0.2 == 0.3)
print("float 누적   :", sum([0.1] * 10))                 # 0.1달러를 10번 더하기
print("Decimal 합계 :", Decimal("0.1") + Decimal("0.2"))
print("Decimal(0.1) :", Decimal(0.1))                    # float에서 만들면 오차까지 복사돼요
print("정수(센트)   :", 10 + 20, "센트")

# 반올림 규칙
print("round(2.675, 2)              :", round(2.675, 2))        # float라서 2.67
q = Decimal("0.01")
print("2.665 HALF_UP  (사사오입)    :", Decimal("2.665").quantize(q, ROUND_HALF_UP))
print("2.665 HALF_EVEN(은행가 반올림):", Decimal("2.665").quantize(q, ROUND_HALF_EVEN))

# 10.00달러를 3명에게 나누기: 나머지 1센트를 누군가에게 줘야 합계가 맞아요
def allocate(total_minor, n):
    base, rest = divmod(total_minor, n)
    return [base + 1 if i < rest else base for i in range(n)]

shares = allocate(1000, 3)
print("단순 나눗셈 :", [round(10.00 / 3, 2)] * 3, "합계", round(10.00 / 3, 2) * 3)
print("나머지 배분 :", shares, "합계", sum(shares))
```

실행 결과:
```
float 합계   : 0.30000000000000004
float 비교   : False
float 누적   : 0.9999999999999999
Decimal 합계 : 0.3
Decimal(0.1) : 0.1000000000000000055511151231257827021181583404541015625
정수(센트)   : 30 센트
round(2.675, 2)              : 2.67
2.665 HALF_UP  (사사오입)    : 2.67
2.665 HALF_EVEN(은행가 반올림): 2.66
단순 나눗셈 : [3.33, 3.33, 3.33] 합계 9.99
나머지 배분 : [334, 333, 333] 합계 1000
```

**결과에서 볼 것**

| 줄 | 교훈 |
|---|---|
| `float 비교: False` | 금액 비교(`==`)가 깨져요. 대사에서 "같은 금액"을 못 맞춰요 |
| `float 누적` | 작은 오차가 쌓여요. 정산처럼 수백만 건을 더하면 커져요 |
| `Decimal(0.1)` | **float에서 Decimal을 만들면 오차까지 그대로 복사**돼요. 반드시 문자열(`Decimal("0.1")`)이나 정수에서 만들어요 |
| `round(2.675, 2) = 2.67` | 2.675가 실제로는 2.67499...로 저장돼서 생각과 다르게 내려가요. Python 문서도 이 예를 들어요 |
| `HALF_UP` vs `HALF_EVEN` | 반올림 규칙은 **사업 규칙**이에요. 정확히 반(0.5)일 때 HALF_UP은 항상 올리고, HALF_EVEN(은행가 반올림)은 짝수 쪽으로 보내 많이 더해도 위쪽 편향이 덜해요. 어느 쪽을 쓸지 정해서 **한 곳에서만** 반올림해요 |
| 나머지 배분 | 10.00달러를 셋으로 나누면 3.33 × 3 = 9.99로 **1센트가 사라져요.** 최소 단위 정수로 나누고 나머지를 앞에서부터 1씩 배분하면 합계가 정확히 맞아요. 수수료 분배, 분할 결제, 부분 환불에서 꼭 필요해요 |

**그래서 무엇을 쓰나요?**

| 위치 | 권장 | 이유 |
|---|---|---|
| **저장·계산의 기본값** | **최소 단위 정수** (BIGINT) | 더하기·빼기가 정확하고 빨라요. 원장 합계 검증(→ 7번)이 단순해져요 |
| **비율 계산** (수수료율, 환율, 세금) | **Decimal** → 정해진 규칙으로 반올림 → 정수로 | 곱셈·나눗셈에서 생기는 소수를 다룰 곳이 필요해요 |
| **API** | 최소 단위 정수(Stripe 방식) 또는 문자열(notes의 `"3.15"`) | JSON 숫자를 float로 파싱하는 클라이언트가 많아요 |

> 💡 보충 (JavaScript 주의): JavaScript의 `Number`는 float라서 정수도 **2^53 − 1(9,007,199,254,740,991)**까지만 정확해요. 최소 단위 정수라도 이보다 큰 값(예: 자릿수가 많은 통화로 아주 큰 금액)이 오갈 수 있다면 문자열로 보내요.

(출처: [Python 문서: Floating-Point Arithmetic](https://docs.python.org/3/tutorial/floatingpoint.html), [Python 문서: decimal](https://docs.python.org/3/library/decimal.html), [MDN: Number.MAX_SAFE_INTEGER](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Number/MAX_SAFE_INTEGER))

---

## 6. 통화마다 소수 자릿수가 다르다는데, 원화(KRW)와 엔화(JPY)는 어떻게 표현하나요? ISO 4217과 PSP 규칙이 다를 수도 있나요?

**원화와 엔화는 소수 자릿수가 0이라서 "15000원"을 그대로 `15000`으로 보내요.** 달러처럼 ×100을 하면 100배 청구가 돼요. notes의 설계는 통화 하나만 가정했지만(→ [notes.md 「1단계」](notes.md#1단계-문제-이해-및-설계-범위-확정-understand-the-problem-and-establish-design-scope)), 실무에서는 이 실수가 흔해요.

**ISO 4217의 최소 단위(minor unit) 자릿수**

ISO 4217 유지 기관(SIX)이 공개하는 목록(2026-09-17 발행본)에서 확인한 값이에요.

| 자릿수 | 통화 예 | 1단위 = 최소 단위 몇 개 |
|---|---|---|
| **0** | KRW(원), JPY(엔), VND, CLP, ISK, UGX 등 | 1 |
| **2** | USD, EUR, GBP, HUF, TWD 등 대부분 | 100 |
| **3** | BHD, IQD, JOD, KWD, LYD, OMR, TND | 1,000 |
| **4** | CLF, UYW (회계 단위) | 10,000 |

**PSP 규칙이 ISO와 다른 경우 (Stripe)**

| 통화 | ISO 4217 | Stripe API |
|---|---|---|
| JPY, KRW | 0자리 | 0자리 (zero-decimal). 500엔 → `500` |
| ISK, UGX | 0자리 | 하위 호환 때문에 **2자리로 표현**하고 소수부는 항상 `00`. 5 ISK → `500` |
| HUF, TWD | 2자리 | 결제는 2자리로 되지만, **지급(payout)은 0자리처럼** 다뤄서 금액이 100으로 나누어떨어져야 해요 |

그 밖에 Stripe는 최소 결제 금액(예: 50 KRW, 50 JPY, 0.50 USD)과 자릿수 한도(대부분의 카드 결제는 최소 단위로 12자리까지)도 정해 둬요.

```python
# 표시 금액(문자열) <-> 최소 단위 정수 변환. 자릿수는 통화마다 달라요.
from decimal import Decimal

ISO_EXPONENT = {"USD": 2, "EUR": 2, "KRW": 0, "JPY": 0, "BHD": 3, "KWD": 3, "CLF": 4,
                "ISK": 0, "UGX": 0}
# PSP가 ISO와 다르게 쓰는 예외 (Stripe: ISK, UGX는 ISO상 0자리지만 API에서는 2자리로 표현)
PSP_OVERRIDE = {"ISK": 2, "UGX": 2}

def to_minor(amount: str, ccy: str, for_psp=False) -> int:
    exp = PSP_OVERRIDE[ccy] if for_psp and ccy in PSP_OVERRIDE else ISO_EXPONENT[ccy]
    d = Decimal(amount)
    scaled = d.scaleb(exp)                    # 10**exp 배
    if scaled != scaled.to_integral_value():
        raise ValueError(f"{amount} {ccy}: 최소 단위({exp}자리)보다 잘게 쪼갤 수 없어요")
    return int(scaled)

def to_display(minor: int, ccy: str) -> str:
    exp = ISO_EXPONENT[ccy]
    return f"{Decimal(minor).scaleb(-exp):f} {ccy}"

for amt, ccy in [("3.15", "USD"), ("15000", "KRW"), ("500", "JPY"), ("1.234", "BHD")]:
    m = to_minor(amt, ccy)
    print(f"{amt:>6} {ccy} -> {m:>6} -> {to_display(m, ccy)}")

print("ISK 5 (ISO)    ->", to_minor("5", "ISK"))
print("ISK 5 (Stripe) ->", to_minor("5", "ISK", for_psp=True))
try:
    to_minor("1000.5", "KRW")
except ValueError as e:
    print("오류:", e)
```

실행 결과:
```
  3.15 USD ->    315 -> 3.15 USD
 15000 KRW ->  15000 -> 15000 KRW
   500 JPY ->    500 -> 500 JPY
 1.234 BHD ->   1234 -> 1.234 BHD
ISK 5 (ISO)    -> 5
ISK 5 (Stripe) -> 500
오류: 1000.5 KRW: 최소 단위(0자리)보다 잘게 쪼갤 수 없어요
```

**설계 원칙**
- 금액은 **항상 통화 코드와 한 쌍**으로 저장해요(`amount`, `currency`). notes의 `payment_orders`도 그렇게 돼 있어요.
- 자릿수 표는 **코드 상수가 아니라 설정**으로 두고, **PSP별 예외 표**를 따로 둬요. 내부 원장은 ISO 기준으로 쓰고, PSP에 보낼 때만 변환해요.
- 최소 단위보다 잘게 쪼개진 값(예: `1000.5원`)은 조용히 반올림하지 말고 **오류**로 막아요. 반올림이 필요하면 5번의 규칙을 명시적으로 적용해요.

(출처: [SIX: ISO 4217 Currency codes](https://www.six-group.com/en/products-services/financial-information/data-standards.html), [Stripe: Supported currencies](https://docs.stripe.com/currencies))

---

## 7. 복식부기 원장은 테이블을 어떻게 설계하나요? 왜 수정 대신 정정 분개를 쓰고, 지갑 잔액과는 어떤 관계인가요?

차변/대변의 뜻, "합계 = 0" 규칙, append-only와 정정 항목이라는 원칙은 notes에 있어요. (→ [notes.md 「복식부기 원장 시스템」](notes.md#복식부기-원장-시스템-double-entry-ledger-system)) 여기서는 **테이블 모양**과 **실제 회사들의 방식**을 정리해요.

**최소 구성**

| 테이블 | 내용 | 변경 |
|---|---|---|
| `journal_entries` (거래) | 거래 ID, 종류(결제·환불·지급), 원인 객체(결제 주문 ID), 시각 | 추가만 |
| `postings` (분개) | 거래 ID, 계정, **부호 있는 금액(최소 단위 정수)**, 통화 | 추가만 |
| `accounts` (계정) | 계정 ID, 종류(자산·부채·수익), 통화 | 거의 안 바뀜 |
| `balances` (잔액, 선택) | 계정별 현재 잔액 | 분개와 **같은 트랜잭션**에서 갱신하는 캐시 |

**지켜야 할 규칙**
1. **거래 하나의 분개 합 = 0** (통화별로). 이걸 못 지키면 거래 전체를 거부해요.
2. **분개는 고치지도 지우지도 않아요.** 잘못되면 반대 부호의 정정 거래를 추가해요. 그래야 "그때 무엇을 알았고 언제 고쳤는지"가 남아서 감사(audit)와 대사가 가능해요.
3. **잔액은 분개에서 다시 계산할 수 있어야 해요.** 잔액 테이블은 빠른 조회용 캐시일 뿐이에요.

```python
# 복식부기 원장: 거래마다 분개(posting) 합이 0이어야 하고, 고칠 때는 지우지 않고 반대 분개를 추가해요.
import sqlite3
db = sqlite3.connect(":memory:")
db.executescript("""
CREATE TABLE postings (
  id      INTEGER PRIMARY KEY,
  tx_id   TEXT    NOT NULL,
  account TEXT    NOT NULL,
  amount  INTEGER NOT NULL          -- 최소 단위 정수. 차변 +, 대변 - (Square Books와 같은 부호 규칙)
);
CREATE TRIGGER no_update BEFORE UPDATE ON postings BEGIN SELECT RAISE(ABORT, 'append-only'); END;
CREATE TRIGGER no_delete BEFORE DELETE ON postings BEGIN SELECT RAISE(ABORT, 'append-only'); END;
""")

def post(tx_id, entries):
    if sum(a for _, a in entries) != 0:
        raise ValueError(f"{tx_id}: 차변 합 != 대변 합 → 거부")
    with db:
        db.executemany("INSERT INTO postings(tx_id, account, amount) VALUES (?,?,?)",
                       [(tx_id, acc, amt) for acc, amt in entries])

# 1) 구매자가 100.00달러 결제: PSP에서 받을 돈(자산) 증가, 판매자에게 줄 돈(부채) 증가, 수수료 수익
post("pay-1", [("psp_receivable", +10000), ("seller_payable:A", -9700), ("fee_revenue", -300)])
# 2) 잘못된 분개 시도
try:
    post("pay-2", [("psp_receivable", +5000), ("seller_payable:A", -4000)])
except ValueError as e:
    print(e)
# 3) 수정·삭제 시도
try:
    with db: db.execute("UPDATE postings SET amount=0 WHERE tx_id='pay-1'")
except sqlite3.DatabaseError as e:
    print("UPDATE 거부:", e)
# 4) 전액 환불은 반대 분개로
post("refund-1", [("psp_receivable", -10000), ("seller_payable:A", +9700), ("fee_revenue", +300)])

print("거래별 합계:", db.execute("SELECT tx_id, SUM(amount) FROM postings GROUP BY tx_id ORDER BY MIN(id)").fetchall())
print("계정 잔액  :", db.execute("SELECT account, SUM(amount) FROM postings GROUP BY account ORDER BY account").fetchall())
print("전체 합계  :", db.execute("SELECT SUM(amount) FROM postings").fetchone()[0])

# 지갑(잔액 캐시)과 원장 대조: 지갑은 원장에서 다시 계산할 수 있어야 해요
wallet = {"A": 9700}          # 환불 이벤트를 지갑이 놓쳤다고 가정
ledger_A = -db.execute("SELECT SUM(amount) FROM postings WHERE account='seller_payable:A'").fetchone()[0]
print(f"판매자 A  : 지갑 {wallet['A']} vs 원장 {ledger_A} →", "일치" if wallet["A"] == ledger_A else "불일치! 대사 대상")
```

실행 결과:
```
pay-2: 차변 합 != 대변 합 → 거부
UPDATE 거부: append-only
거래별 합계: [('pay-1', 0), ('refund-1', 0)]
계정 잔액  : [('fee_revenue', 0), ('psp_receivable', 0), ('seller_payable:A', 0)]
전체 합계  : 0
판매자 A  : 지갑 9700 vs 원장 0 → 불일치! 대사 대상
```

**읽는 법:** 합이 맞지 않는 거래와 UPDATE는 DB 수준에서 거부됐어요. 환불은 원래 분개를 지우지 않고 반대 분개로 상쇄해서, 잔액은 0이지만 **결제와 환불 기록이 둘 다** 남아요.

**지갑과 원장의 관계:** notes 설계에서 지갑은 "판매자별 잔액", 원장은 "모든 돈의 이동 기록"이에요. 원장 관점에서 지갑 잔액은 `seller_payable:<판매자>` 계정의 합계를 **미리 계산해 둔 값**이에요. 마지막 줄처럼 지갑이 환불 이벤트를 놓치면 둘이 어긋나고, 이걸 찾는 게 내부 대사예요(→ 12번). 어긋나면 **원장을 기준(source of truth)**으로 지갑을 고쳐요.

> 💡 보충: 코드의 환불은 플랫폼 수수료(`fee_revenue`)까지 돌려주는 정책으로 적었어요. 이건 사업 결정이에요. 참고로 Stripe는 환불해도 **원래 결제의 Stripe 처리 수수료는 돌려주지 않아요.** 그래서 실제 원장에는 "PSP 수수료 비용" 계정이 따로 있고, 환불 때 이 계정은 그대로 남아요.

**실제 사례**

| 회사 | 시스템 | 특징 |
|---|---|---|
| **Square** | Books (2019년 글) | 분개는 추가만 하고, 잔액 테이블만 갱신해요. 거래의 분개는 합이 0이어야 해요. 표준 회계의 계정별 부호 규칙 대신 **차변을 항상 +**로 둬서 모델을 단순하게 했어요(위 코드와 같은 방식). 실수는 기존 행을 고치지 않고 새 분개로 정정해요 |
| **Stripe** | Ledger (2024년 글) | 하루 **50억 건** 이벤트를 처리하는 불변 로그예요. 중간 단계 계정(clearing account)은 정상이면 **잔액이 0**이어야 해서, 0이 아닌 계정을 찾는 단순한 쿼리로 누락·지연·오류를 잡아요. 달러 기준 99.99%를 4일 안에 수집·검증한다고 밝혔어요 |

(출처: [Square: Books, an immutable double-entry accounting database service](https://developer.squareup.com/blog/books-an-immutable-double-entry-accounting-database-service/), [Stripe: Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement), [Stripe: Refund and cancel payments](https://docs.stripe.com/refunds))

---

## 8. 카드 결제는 실제로 어떤 단계를 거치나요? 승인(authorization), 매입(capture), 정산(settlement)은 어떻게 다른가요?

notes 그림은 "결제 실행자 → PSP → 카드사"로 단순하게 그렸어요. (→ [notes.md 「결제 흐름」](notes.md#결제-흐름-pay-in-flow)) 실제로는 참여자가 더 많고, **"결제 성공"이 한 번에 일어나지 않아요.**

**참여자**

| 참여자 | 역할 |
|---|---|
| **카드 소지자** | 구매자 |
| **가맹점** | 우리 전자상거래 사이트 |
| **PSP / 매입사(acquirer)** | 가맹점 대신 카드 거래를 받아 네트워크로 보내고, 돈을 받아 가맹점에 지급해요. Stripe 같은 PSP가 매입 역할을 겸하거나 매입사와 연결해 줘요 |
| **카드 네트워크** | Visa, Mastercard. 매입사와 발급사 사이에서 메시지를 전달하고 규칙을 정해요 |
| **발급사(issuer)** | 카드를 발급한 은행. 승인 여부를 결정하고, 3DS 인증을 요구할 수 있어요 |

**단계**

| 단계 | 무슨 일이 | 돈은? |
|---|---|---|
| **승인 (authorization)** | 발급사가 잔액·한도·사기 여부를 확인하고 금액을 **홀드(hold)**해요 | 아직 안 움직여요. 구매자 한도만 묶여요 |
| **매입 (capture)** | 가맹점이 "이 승인 건을 실제로 청구하겠다"고 확정해요 | Stripe 문서 표현으로 "발급사에서 가맹점 계정으로 돈이 움직이는" 단계예요 |
| **청산·정산 (clearing·settlement)** | 매입 건들이 네트워크를 통해 묶음 처리되고, 발급사 → 매입사로 실제 자금이 이동해요 | PSP가 받은 뒤 수수료를 떼고 지급(payout) 주기에 맞춰 가맹점 계좌로 보내요 |

PSP가 매일 보내는 **정산 파일**(→ [notes.md 「대사」](notes.md#대사-reconciliation))이 바로 이 마지막 단계의 결과예요. 그래서 "API 응답은 성공"과 "돈이 들어옴" 사이에 시차가 있어요.

**승인과 매입을 나누는 이유와 제약 (Stripe 문서)**
- **언제 쓰나:** 호텔이 체크인 전에 승인만 받고 체크아웃 때 매입하는 경우, 재고 확인·배송 후 청구하는 경우, 사기 검토 후 청구하는 경우(→ 9번).
- **승인 유효 기간:** 온라인 카드 결제는 보통 **7일**이에요. 카드사·거래 유형별로 달라서 Visa의 가맹점 주도 거래(MIT)는 약 5일(정확히 4일 18시간)이에요. 일본 계정의 JPY 거래는 최대 30일까지 홀드할 수 있어요. 기간 안에 매입하지 않으면 홀드가 풀리고 결제는 `canceled`가 돼요.
- **부분 매입:** 승인 금액보다 적게 매입하면 나머지는 자동으로 풀려요. 대부분의 결제는 **매입을 한 번만** 할 수 있어서, 부분 매입 뒤 차액을 다시 매입할 수 없어요.
- **취소 vs 환불:** 매입 전이면 **승인 취소(cancel)**로 끝나요. 비용이 없어요. 매입 후에는 **환불**이 필요해요(→ 13번). 그래서 Stripe는 매입 직후 환불이 많은 사업이라면 승인·매입을 나눠 쓰라고 권해요.

> 💡 보충: notes의 `payment_order_status`(`NOT_STARTED → EXECUTING → SUCCESS/FAILED`)는 이 단계를 하나로 뭉쳐 놓은 거예요. 승인·매입을 나눈다면 `AUTHORIZED`, `CAPTURED`, `CANCELED` 같은 상태가 더 필요하고, 승인 만료 시각(Stripe의 `capture_before`)을 저장해서 만료 전에 매입하는 작업을 둬야 해요.

(출처: [Stripe: How cards work](https://docs.stripe.com/payments/cards/overview), [Stripe: Place a hold on a payment method](https://docs.stripe.com/payments/place-a-hold-on-a-payment-method), [Stripe: Refund and cancel payments](https://docs.stripe.com/refunds))

---

## 9. 3-D Secure 2와 사기 탐지(위험 점검)는 결제 흐름의 어디에 들어가나요?

3DS가 결제를 몇 시간까지 지연시킬 수 있다는 점, 결제 서비스가 외부 업체로 위험 점검(AML 등)을 한다는 점, AVS·CVV·행동 분석이라는 사기 대응 목록은 notes에 있어요. (→ [notes.md 「결제 처리 지연 대응」](notes.md#결제-처리-지연-대응-handling-payment-processing-delays), [notes.md 「결제 보안」](notes.md#결제-보안-payment-security))

**위험 점검이 들어가는 네 지점**

| 지점 | 누가 | 무엇을 |
|---|---|---|
| ① 결제 요청 전 | 우리 결제 서비스 | 자금 세탁 방지(AML)·제재 목록, 계정 나이, 주문 패턴 같은 자체 규칙 |
| ② PSP 안에서 | PSP의 사기 탐지 (예: Stripe Radar) | 결제마다 위험 점수를 매겨 차단·허용·검토·3DS 요청을 결정 |
| ③ 발급사 인증 | 발급사 (3DS) | 카드 소지자 본인이 맞는지 확인 |
| ④ 승인 후 매입 전 | 사람 또는 규칙 | 승인·매입을 나눠 두고(→ 8번) 고위험 건을 검토한 뒤 매입하거나 취소 |

**Stripe Radar 예**
- 위험 점수는 **0–99**이고, 기본값으로 **65 이상은 높아진 위험(elevated)**, **75 이상은 고위험(high)**이에요.
- 고위험은 **기본 차단**, 높아진 위험은 **기본 허용**이에요(요금제에 따라 수동 검토 대기열로 보낼 수 있음).
- 규칙의 행동은 네 가지예요: **3DS 요청, 허용, 차단, 검토.**
- 사기 결제를 `fraudulent` 사유로 환불하면 그 이메일과 카드 지문이 차단 목록에 추가돼요. 판단 결과를 다시 모델에 알려 주는 셈이에요.

**3-D Secure 2의 두 흐름**

| 흐름 | 사용자 경험 | 언제 |
|---|---|---|
| **프릭션리스 (frictionless)** | 추가 입력 없이 끝나요. 기기 정보 등을 보고 발급사가 바로 인증 | 저위험으로 판단될 때 |
| **챌린지 (challenge)** | OTP, 앱 승인, 생체 인증 등을 요구 | 발급사가 추가 확인이 필요하다고 볼 때 |

- 어느 흐름이 될지는 **발급사가 정해요.** 가맹점은 선호(Stripe의 `request_three_d_secure`: `any`는 프릭션리스 선호, `challenge`는 챌린지 선호)만 낼 수 있어요.
- 3DS가 필요하면 결제 상태가 `requires_action`이 되고, 사용자가 인증을 끝내야 진행돼요. Stripe 모바일 SDK는 인증 제한 시간을 **최소 5분**으로 두게 해요. 이 시간 동안 우리 시스템은 결제를 "대기 중"으로 둬야 해요.
- 유럽 경제 지역(EEA)에서는 PSD2의 **강력한 고객 인증(SCA)**이 2019년 9월 14일부터 시행돼서 많은 온라인 카드 결제에 3DS 같은 2단계 인증이 필요해요.

**책임 전가 (liability shift)**

3DS 인증에 성공한 결제가 나중에 **사기 이의 제기**를 받으면, 보통 그 손실 책임이 가맹점에서 **발급사로 넘어가요.** 단, Stripe 문서는 이게 **보장은 아니라고** 분명히 적어요. 사기 비율이 높아 카드사 모니터링 프로그램에 들어간 경우, 일부 업종(송금 등)처럼 예외가 있고, "상품 미수령" 같은 사기 외 사유의 이의 제기에는 적용되지 않아요. 또 3DS 결제에 대한 **문의(inquiry)에 답하지 않으면** 책임 전가가 무효가 될 수 있어요.

> 💡 보충: 3DS는 사기를 줄이는 대신 **이탈**을 늘려요(챌린지 화면에서 포기). 그래서 모든 결제에 강제하기보다 규제상 필요할 때와 위험 점수가 높을 때만 요청하는 **동적 3DS**가 일반적이에요.

(출처: [Stripe: 3D Secure authentication](https://docs.stripe.com/payments/3d-secure), [Stripe: Authenticate with 3D Secure](https://docs.stripe.com/payments/3d-secure/authentication-flow), [Stripe: Transaction risk prevention (Radar)](https://docs.stripe.com/radar/risk-evaluation))

---

## 10. 호스팅 결제 페이지를 쓰면 PCI DSS 부담이 얼마나 줄어드나요? SAQ A, A-EP, D와 토큰화는 무엇인가요?

"카드 정보를 우리 서버가 만지지 않으면 SAQ A 대상이 될 수 있고, 그래도 ASV 스캔 같은 의무는 남는다"는 요약과 `credit_card_info` 컬럼 모순 지적은 notes에 있어요. (→ [notes.md 「PSP 호스팅 결제 페이지」](notes.md#psp-호스팅-결제-페이지-hosted-payment-page), [notes.md 「결제 서비스 데이터 모델」](notes.md#결제-서비스-데이터-모델-payment-service-data-model))

**PCI DSS 버전과 날짜**

| 날짜 | 내용 |
|---|---|
| 2024-06-11 | **PCI DSS v4.0.1** 발행 (요구사항 추가·삭제 없는 제한적 개정) |
| 2024-12-31 | **v4.0 폐기.** 이후 v4.0.1이 유일한 유효 버전 |
| 2025-03-31 | v4.x의 **미래 시행(future-dated) 요구사항**이 의무화 |

**전자상거래 가맹점의 자체 평가 양식(SAQ) 비교**

| SAQ | 대상 | 부담 |
|---|---|---|
| **SAQ A** | 결제 처리를 **전부 외부에 맡긴** 가맹점. 리다이렉트나 PSP iframe으로 카드 정보를 PSP 페이지에서만 입력 | 가장 가벼워요. 그래도 리다이렉트/iframe을 띄우는 **자기 웹페이지**를 지키는 요구사항(요구사항 2·6·8 일부, ASV 외부 취약점 스캔)은 남아요 |
| **SAQ A-EP** | 카드 데이터를 직접 받지는 않지만, **결제 페이지를 자기 웹사이트가 제공**해서 카드 데이터 전송의 보안에 영향을 주는 가맹점 (예: 자기 페이지의 폼/스크립트가 PSP로 직접 전송) | 중간. 웹사이트 자체에 대한 요구사항이 SAQ A보다 많아요 |
| **SAQ D** | 위에 해당하지 않는 경우. 예: **API 연동으로 카드 번호를 우리 서버가 받는** 경우 | 가장 무거워요. Stripe 문서는 카드 데이터를 직접 다루면 **300개가 넘는 보안 통제**를 충족해야 할 수 있다고 해요 |

**2025년 1월 SAQ A 개정:** PCI SSC는 SAQ A에서 결제 페이지 스크립트 관련 요구사항 **6.4.3, 11.6.1**과 이를 뒷받침하는 **12.3.1**을 뺐어요. 대신 "가맹점은 **자기 사이트가 전자상거래 시스템에 영향을 줄 수 있는 스크립트 공격에 취약하지 않음을 확인**해야 한다"는 **자격 조건**을 추가했어요. 2025년 3월 31일부터 적용됐어요. 요구사항 자체가 PCI DSS에서 없어진 건 아니고, SAQ A-EP·SAQ D 대상에게는 그대로 적용돼요.

> ⚠️ 흔한 오해: "호스팅 페이지를 쓰면 PCI DSS와 무관하다"는 틀려요. 범위가 **크게 줄어들** 뿐이고, 매년 SAQ A로 준수를 증명해야 해요. Stripe도 PCI 준수는 Stripe와 가맹점의 **공동 책임**이라고 해요.

**토큰화 (tokenization)**

| 종류 | 누가 발급 | 특징 |
|---|---|---|
| **PSP 토큰** | PSP (Stripe의 PaymentMethod ID 등) | 해당 PSP 안에서만 의미가 있어요. 우리 DB에 저장해도 PCI 범위 밖이에요. 대신 PSP를 바꾸면 카드 정보를 옮기기 어려워요 |
| **네트워크 토큰** | 카드 네트워크 (Visa, Mastercard, Amex) | 카드 번호(PAN)를 대신하는 네트워크 수준 토큰이에요. 카드를 재발급해도 **토큰이 계속 유효하게 갱신**돼서, 오래된 카드 정보로 인한 거절이 줄고 승인율이 올라가요. 결제마다 일회용 암호값(cryptogram)을 받아야 해서 **지연이 늘 수 있어요** |

**우리 DB에 저장해도 되는 것:** Stripe 문서는 결제 응답에 오는 **카드 종류, 끝 4자리, 유효기간**은 PCI 대상이 아니라 저장해도 된다고 해요. 그래서 notes의 `credit_card_info` 자리에는 PSP 토큰 + 이 정보만 두는 게 맞아요.

(출처: [PCI SSC: Just Published PCI DSS v4.0.1](https://blog.pcisecuritystandards.org/just-published-pci-dss-v4-0-1), [PCI SSC: Important Updates Announced for Merchants Validating to SAQ A](https://blog.pcisecuritystandards.org/important-updates-announced-for-merchants-validating-to-self-assessment-questionnaire-a), [PCI SSC FAQ 1439: SAQ A와 요구사항 2·6·8](https://www.pcisecuritystandards.org/faqs/1439/), [PCI SSC: SAQ A-EP (v4.0)](https://listings.pcisecuritystandards.org/documents/PCI-DSS-v4-0-SAQ-A-EP.pdf), [Stripe: Integration security guide](https://docs.stripe.com/security/guide), [Stripe: Understanding the benefits of network tokens](https://stripe.com/guides/understanding-benefits-of-network-tokens))

---

## 11. PSP 웹훅은 어떻게 안전하고 확실하게 처리하나요? 서명 검증, 중복, 순서 문제는?

"리다이렉트 결과는 조작될 수 있으니 웹훅이나 서버 조회로 확정하고, 서명 검증과 멱등 처리를 하라"는 원칙은 notes에 있어요. (→ [notes.md 「PSP 연동」](notes.md#psp-연동-psp-integration)) 여기서는 Stripe 문서 기준으로 **구체적인 규칙**과 서명 검증 코드를 보여 줘요.

**서명 검증 방법 (Stripe)**
1. `Stripe-Signature` 헤더를 `,`로 나눠 `t`(타임스탬프)와 `v1`(서명)만 꺼내요. 다른 항목(`v0`, 디버그용 항목 등)은 무시해요. 다운그레이드 공격을 막으려는 거예요.
2. 서명 대상 문자열 = `타임스탬프` + `.` + **수정하지 않은 원본 본문**
3. 엔드포인트 비밀 키로 **HMAC-SHA256**을 계산해요.
4. **상수 시간 비교**로 `v1` 값들 중 하나라도 맞는지 확인하고, 타임스탬프가 **허용 오차(공식 라이브러리 기본 5분)** 안인지 봐요. 허용 오차를 0으로 두면 검사가 꺼지니 쓰지 말라고 해요.

```python
# 웹훅 서명 검증 (Stripe 방식: HMAC-SHA256("{t}.{원본 본문}"), 허용 오차 5분)
import hmac, hashlib, json

SECRET = b"whsec_test_secret"
TOLERANCE = 300                                   # 초

def sign(payload: bytes, t: int) -> str:          # PSP 쪽이 하는 일
    mac = hmac.new(SECRET, f"{t}.".encode() + payload, hashlib.sha256).hexdigest()
    return f"t={t},v1={mac}"

def verify(payload: bytes, header: str, now: int) -> str:
    parts = [p.split("=", 1) for p in header.split(",")]
    t = next((int(v) for k, v in parts if k == "t"), None)
    sigs = [v for k, v in parts if k == "v1"]     # v1 말고 다른 항목은 무시
    if t is None or not sigs:
        return "거부: 헤더 형식 오류"
    expected = hmac.new(SECRET, f"{t}.".encode() + payload, hashlib.sha256).hexdigest()
    if not any(hmac.compare_digest(expected, s) for s in sigs):   # 상수 시간 비교
        return "거부: 서명 불일치"
    if abs(now - t) > TOLERANCE:
        return "거부: 너무 오래된 요청(재전송 공격 의심)"
    return "통과"

body = b'{"id":"evt_1","type":"payment_intent.succeeded","amount":315}'
t0 = 1_800_000_000
hdr = sign(body, t0)

print("정상          :", verify(body, hdr, now=t0 + 3))
print("본문 1글자 변조:", verify(body.replace(b"315", b"316"), hdr, now=t0 + 3))
reparsed = json.dumps(json.loads(body)).encode()  # 프레임워크가 JSON을 다시 직렬화한 경우
print("JSON 재직렬화  :", verify(reparsed, hdr, now=t0 + 3))
print("10분 뒤 재전송 :", verify(body, hdr, now=t0 + 600))
```

실행 결과:
```
정상          : 통과
본문 1글자 변조: 거부: 서명 불일치
JSON 재직렬화  : 거부: 서명 불일치
10분 뒤 재전송 : 거부: 너무 오래된 요청(재전송 공격 의심)
```

**읽는 법:** 세 번째 줄이 실무에서 가장 흔한 실패예요. 프레임워크가 JSON을 파싱했다가 다시 직렬화하면 공백·키 순서가 바뀌어 서명이 맞지 않아요. 그래서 **원본 바이트**로 검증해요. 네 번째 줄은 가로챈 정상 요청을 나중에 다시 보내는 **재전송 공격**을 타임스탬프로 막는 모습이에요. 타임스탬프가 서명에 포함돼서 공격자가 바꿀 수 없어요.

**신뢰성 규칙**

| 문제 | Stripe 동작 | 우리 쪽 대응 |
|---|---|---|
| **우리 서버가 죽음** | 라이브 모드에서 **최대 3일** 동안 지수 백오프로 재시도 (샌드박스는 몇 시간 동안 3번) | 복구 후 이벤트 목록 API(최근 30일)로 놓친 이벤트를 가져와요 |
| **중복** | 같은 이벤트가 여러 번 올 수 있어요. 드물게 **이벤트 객체가 두 개** 만들어지기도 해요 | 처리한 **이벤트 ID**를 기록해 걸러요. 두 객체인 경우는 `data.object`의 ID + 이벤트 종류로 걸러요 (→ 4번의 멱등 소비자) |
| **순서** | 생성 순서대로 온다는 **보장이 없어요.** `created`는 초 단위라 여러 이벤트가 같을 수 있어요 | 상태를 **앞으로만** 움직여요(`SUCCESS` 뒤에 온 `processing`은 무시). 필요하면 API로 객체의 현재 상태를 다시 조회해요 |
| **처리 시간** | 오래 걸리면 타임아웃으로 실패 처리 | 검증 + 기록만 하고 **바로 2xx**를 돌려준 뒤, 실제 처리는 큐로 비동기 처리 |
| **위조** | — | 서명 검증 + Stripe 웹훅 **IP 허용 목록** 둘 다 써요 |

> 💡 보충: Stripe는 재시도할 때마다 **새 타임스탬프로 다시 서명**해요. 그래서 재시도가 3일에 걸쳐도 5분 허용 오차와 충돌하지 않아요. 또 비밀 키를 교체할 때 이전 키를 최대 7일까지 함께 유지할 수 있고, 그동안 헤더에 `v1`이 여러 개 오니 "하나라도 맞으면 통과"로 구현해야 해요.

(출처: [Stripe: Receive Stripe events in your webhook endpoint](https://docs.stripe.com/webhooks), [Stripe: Manage webhook endpoints](https://docs.stripe.com/webhooks/signature))

---

## 12. 대사(reconciliation)는 실제로 어떤 순서로 하나요? 불일치에는 어떤 종류가 있나요?

매일 밤 PSP 정산 파일과 원장을 비교한다는 점, 불일치를 "자동 조정 / 수동 조정 / 수동 조사" 세 유형으로 처리한다는 점, 대사가 "최후의 방어선"이라는 점은 notes에 있어요. (→ [notes.md 「대사」](notes.md#대사-reconciliation))

**일반적인 순서**

1. **수집:** PSP 정산 파일(SFTP·API), 은행 입금 내역, 내부 원장·결제 주문 테이블을 가져와요.
2. **정규화:** 시간대(PSP는 보통 UTC 기준 마감), 금액 단위(→ 6번), 상태 이름을 맞춰요.
3. **매칭:** 결제 주문 ID처럼 **양쪽에 다 있는 키**로 짝을 지어요. 그래서 PSP에 결제를 만들 때 우리 ID를 메타데이터에 넣어 둬야 해요(→ 2번). 수수료는 따로 떼서 비교해요.
4. **비교·분류:** 금액·통화·상태가 다른 건을 유형별로 나눠요.
5. **조정:** 원인을 아는 유형은 자동으로, 나머지는 재무팀 대기열로 보내요.
6. **보고:** 미해결 건 수와 금액, 오래된 건을 추적해요.

```python
# 대사: PSP 정산 파일과 내부 원장을 결제 주문 ID로 맞춰 보고 불일치를 분류해요.
import csv, io

settlement_csv = """payment_order_id,amount,currency,status
po-1,10000,USD,SUCCESS
po-2,2500,USD,SUCCESS
po-3,4000,USD,SUCCESS
po-5,1200,USD,REFUNDED
po-6,900,USD,SUCCESS
"""
internal = {   # 우리 원장/결제 주문 테이블
    "po-1": {"amount": 10000, "currency": "USD", "status": "SUCCESS"},
    "po-2": {"amount": 2000,  "currency": "USD", "status": "SUCCESS"},
    "po-3": {"amount": 4000,  "currency": "USD", "status": "EXECUTING"},
    "po-4": {"amount": 700,   "currency": "USD", "status": "SUCCESS"},
    "po-5": {"amount": 1200,  "currency": "USD", "status": "SUCCESS"},
}
external = {r["payment_order_id"]: {"amount": int(r["amount"]), "currency": r["currency"],
                                    "status": r["status"]}
            for r in csv.DictReader(io.StringIO(settlement_csv))}

# 원인을 아는 패턴 → 자동 조정 가능 여부
AUTO_FIX = {("EXECUTING", "SUCCESS"): "내부 상태를 SUCCESS로 갱신 + 지갑/원장 반영"}

for oid in sorted(internal.keys() | external.keys()):
    i, e = internal.get(oid), external.get(oid)
    if i and e and i == e:
        continue                                   # 일치
    if e is None:
        kind, action = "PSP에 없음", "다음 날 파일에 오는지 확인(시차) → 계속 없으면 수동 조사"
    elif i is None:
        kind, action = "내부에 없음", "수동 조사 (우리가 기록을 잃었거나 모르는 결제)"
    elif i["amount"] != e["amount"] or i["currency"] != e["currency"]:
        kind, action = f"금액 불일치 {i['amount']} vs {e['amount']}", "재무팀 수동 조정"
    else:
        key = (i["status"], e["status"])
        kind = f"상태 불일치 {key[0]} vs {key[1]}"
        action = "자동: " + AUTO_FIX[key] if key in AUTO_FIX else "수동 조정 (예: 환불 기록 누락)"
    print(f"{oid}: {kind} → {action}")
```

실행 결과:
```
po-2: 금액 불일치 2000 vs 2500 → 재무팀 수동 조정
po-3: 상태 불일치 EXECUTING vs SUCCESS → 자동: 내부 상태를 SUCCESS로 갱신 + 지갑/원장 반영
po-4: PSP에 없음 → 다음 날 파일에 오는지 확인(시차) → 계속 없으면 수동 조사
po-5: 상태 불일치 SUCCESS vs REFUNDED → 수동 조정 (예: 환불 기록 누락)
po-6: 내부에 없음 → 수동 조사 (우리가 기록을 잃었거나 모르는 결제)
```

**불일치 유형**

| 유형 | 흔한 원인 | notes의 분류 |
|---|---|---|
| **상태 불일치** (내부 `EXECUTING`, PSP `SUCCESS`) | 응답을 받기 전에 죽음, 웹훅 유실 (→ 2번, 3번) | 분류 가능 + 자동화 가능 |
| **시차** (내부에만 있음) | 마감 시각 차이로 다음 날 파일에 들어감 | 하루 이틀 기다렸다가 다시 비교. 계속 없으면 조사 |
| **금액 불일치** | 부분 매입, 환율, 수수료 처리 오류 | 분류 가능 + 수동 조정인 경우가 많음 |
| **환불·차지백 누락** | 대시보드에서 직접 한 환불, 차지백 웹훅 처리 실패 (→ 13번) | 분류 가능 |
| **PSP에만 있음** | 우리가 기록을 잃음, 모르는 경로로 생긴 결제 | 분류 불가 → 조사 |

**대사는 세 겹이에요**

| 비교 | 잡는 것 |
|---|---|
| 내부 원장 ↔ PSP 정산 파일 | 결제 단위 불일치 |
| PSP 지급(payout) 보고서 ↔ 은행 입금 내역 | PSP가 보낸 돈이 실제로 들어왔는지 |
| 원장 ↔ 지갑 (내부) | 서비스 간 불일치 (→ 7번 코드 마지막 줄) |

> 💡 보충: Stripe는 사내 Ledger에서 대사를 "따로 하는 야간 작업"이 아니라 **원장 구조 자체**로 풀었어요. 돈이 거쳐 가는 중간 계정(clearing account)은 흐름이 끝나면 잔액이 0이어야 하니, **0이 아닌 계정 = 불일치**로 바로 찾아요. 그리고 각 흐름을 정산 완료·적시성·완전성으로 점수화해요. (→ 7번)

(출처: [Stripe: Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement))

---

## 13. 환불과 차지백(chargeback)은 어떻게 다르고, 시스템에는 어떻게 반영하나요?

notes의 "실패한 결제 처리"는 재시도·환불 결정을 언급하지만 환불과 차지백 자체는 다루지 않아요. (→ [notes.md 「실패한 결제 처리」](notes.md#실패한-결제-처리-handling-failed-payments))

**세 가지 "돈 돌려주기"**

| | 승인 취소 (cancel) | 환불 (refund) | 차지백 (chargeback) |
|---|---|---|---|
| **누가 시작** | 가맹점 | 가맹점 | **카드 소지자 → 발급사** |
| **언제** | 매입 전 | 매입 후 | 결제 후 보통 **120일 안** (서비스·행사는 그 날짜부터) |
| **비용** | 없음 | Stripe 기준 원래 처리 수수료는 **돌려받지 못함** | 이의 제기 금액 + **이의 제기 수수료**가 바로 차감 |
| **결과** | 홀드 해제 | 원래 결제 수단으로만 돌려줌. 고객에게 보이기까지 약 **5–10 영업일** | 가맹점이 증거를 내고 발급사가 결정 |

**환불에서 챙길 점 (Stripe)**
- 결제 직후 환불은 **역처리(reversal)**로 처리돼 원래 청구가 명세서에서 사라지기도 해요.
- 가용 잔액이 부족하면 카드 환불은 대기(pending)로 남고, **45일** 뒤에도 부족하면 `insufficient_funds`로 **실패**해요.
- 카드 해지 등으로 환불이 실패할 수 있고(`refund.failed`), 돈이 돌아오기까지 최대 30일이 걸릴 수 있어요. 그러면 다른 방법으로 돌려줘야 해요.
- 원래 결제 금액보다 많이 환불할 수 없고, 여러 번 부분 환불은 돼요.

**차지백(이의 제기) 흐름 (Stripe)**

```
(선택) 조기 사기 경고(EFW) 또는 문의(inquiry)
  → 이의 제기 열림: 금액 + 수수료 차감, 이 동안 별도 환불 불가
  → 가맹점 응답: 보통 7–21일 안에 증거 제출 (또는 수용)
  → 발급사 검토: 증거 제출 후 보통 60–75일
  → 승소(금액 복원) / 패소
```

- **조기 사기 경고**는 발급사가 사기를 의심한다는 신호예요. 그대로 두면 상당수가 사기 이의 제기로 이어져서, 금액이 이의 제기 수수료보다 작으면 **먼저 환불**하는 게 낫다고 Stripe는 분석해요.
- 이의 제기가 진행 중일 때 환불도 하면 고객이 **두 번** 돌려받을 수 있어요. Stripe는 이때 환불 대신 이의 제기를 수용하거나 다투라고 권해요.

**원장 반영 (→ 7번의 방식)**

| 사건 | 분개 예 |
|---|---|
| 환불 | 원래 결제 분개의 반대 분개. PSP 수수료 비용은 그대로 둠 |
| 이의 제기 열림 | `psp_receivable` 감소 + `dispute_hold`(보류) 증가, 수수료는 비용 계정으로 |
| 승소 | `dispute_hold` → `psp_receivable`로 되돌림 |
| 패소 | `dispute_hold` → 손실 계정(또는 판매자에게 청구) |

> 💡 보충: 마켓플레이스라면 "환불·차지백 손실을 누가 지나"가 pay-out에 영향을 줘요. 판매자에게 이미 지급했다면 다음 지급에서 빼거나 판매자 잔액을 음수로 둬야 해요. 그래서 많은 플랫폼이 지급 전에 **보류 기간**을 둬요. (→ 14번)

(출처: [Stripe: Refund and cancel payments](https://docs.stripe.com/refunds), [Stripe: How disputes work](https://docs.stripe.com/disputes/how-disputes-work))

---

## 14. 결제(pay-in)와 정산(pay-out)에 걸친 분산 트랜잭션은 2PC로 하나요, 사가(Saga)로 하나요?

**사가로 해요. 2PC는 사실상 선택지가 아니에요.** 2PC와 사가의 기본 개념은 22장에, 2PC·TC/C·사가 비교는 27장에 있어요. (→ [22장 notes 「서비스 간 데이터 일관성」](../Ch22/notes.md#서비스-간-데이터-일관성-data-consistency-among-services), [27장 notes 「2PC」](../Ch27/notes.md#2단계-커밋-2pc), [27장 notes 「TC/C vs Saga 비교」](../Ch27/notes.md#tcc-vs-saga-비교))

**2PC가 안 되는 이유**
- 2PC는 모든 참여자가 **준비(prepare) 단계**를 지원해야 해요. 즉 "커밋할 수 있다고 약속하고 잠금을 쥔 채 기다리기"가 가능해야 해요. PSP, 카드 네트워크, 은행은 **HTTP API**일 뿐 우리 코디네이터의 준비 요청에 참여하지 않아요.
- 참여할 수 있다 해도, 3DS처럼 **몇 분~몇 시간** 걸리는 단계 동안 잠금을 쥐고 있을 수 없어요.

**사가로 보면 이 장의 흐름은 이래요 (오케스트레이션: 결제 서비스가 조정자)**

| 단계 | 로컬 트랜잭션 | 실패 시 |
|---|---|---|
| 1 | 결제 주문 생성 | 끝 |
| 2 | PSP 청구 | 확정 실패면 주문을 `FAILED`로. 결과 모름이면 2번 질문 방식으로 해결 |
| 3 | 지갑 갱신 | **앞으로 복구(재시도)** |
| 4 | 원장 기록 | **앞으로 복구(재시도)** |
| (예외) | 재고 확보 실패 등 사업상 되돌려야 할 때 | **보상: 환불 또는 승인 취소** |

**핵심 포인트: 보상보다 재시도가 기본이에요.** 3·4단계는 우리 내부 서비스라서, 실패해도 결국 성공할 때까지 재시도하면 돼요(→ 4번의 아웃박스 + 멱등 소비자). 고객 돈을 이미 받은 뒤 "지갑 갱신 실패"를 이유로 환불하는 건 이상하죠. 보상(환불)은 **사업적으로 거래를 무를 때만** 써요. 보상도 실패할 수 있으니(→ 13번 환불 실패) 멱등해야 하고 재시도 가능해야 해요.

**승인·매입은 TC/C와 닮았어요**

| TC/C (27장) | 카드 결제 (→ 8번) |
|---|---|
| Try: 자원 예약 | **승인:** 고객 한도에 홀드 |
| Confirm: 확정 | **매입:** 실제 청구 |
| Cancel: 예약 취소 | **승인 취소:** 홀드 해제 (비용 없음) |

그래서 "재고 확인이 늦게 끝나는" 주문은 승인만 먼저 받고, 재고가 확보되면 매입, 실패하면 승인 취소로 처리하면 환불(보상)보다 깔끔해요.

**pay-in과 pay-out은 별개의 사가예요.** pay-out은 배송 완료·보류 기간·정산 주기(notes의 "매달")에 맞춰 나중에 시작돼요. 둘을 하나의 트랜잭션으로 묶을 이유가 없고, 원장(판매자에게 줄 돈 계정)이 둘을 이어 줘요. pay-out도 은행·지급 대행사(notes의 Tipalti) 호출이라 같은 원칙(멱등 키, 상태 기록, 대사)을 그대로 적용해요. (→ [notes.md 「정산 흐름」](notes.md#정산-흐름-pay-out-flow))

(출처: [microservices.io: Saga](https://microservices.io/patterns/data/saga.html), [Stripe: Place a hold on a payment method](https://docs.stripe.com/payments/place-a-hold-on-a-payment-method))

---

## 15. 여러 통화를 지원하면 환율과 환전은 어떻게 처리하나요?

notes는 환전을 마무리 주제로만 언급해요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-wrap-up))

**먼저 용어 (Stripe 기준)**

| 통화 | 뜻 |
|---|---|
| **고객 결제 수단 통화** | 고객 카드·계좌의 통화 |
| **제시 통화 (presentment)** | 결제를 청구하는 통화 (고객이 보는 가격) |
| **정산 통화 (settlement)** | 가맹점 은행 계좌로 받는 통화 |

- 제시 통화 ≠ 고객 카드 통화면 **발급사가 고객에게** 해외 수수료를 물릴 수 있어요.
- 제시 통화 ≠ 정산 통화면 **PSP가 환전**해서 정산 통화로 넣어 줘요.

**환율 변동 위험 다루기:** 가격을 보여 준 시점과 결제 시점 사이에 환율이 움직여요. Stripe의 FX Quotes API(프리뷰)는 환율을 **5분, 1시간, 24시간** 동안 고정한 견적을 줘요. 고정에는 수수료가 붙고(예: USD-KRW 1시간 고정은 0.15%), 결제용 견적은 환율이 **3.5% 넘게** 움직이면 무효가 돼요. 이걸 쓰면 "고객이 본 가격 = 실제 청구 = 예상 정산액"을 맞출 수 있어요.

**원장 설계 원칙**
1. **통화마다 계정을 따로** 둬요. `psp_receivable:USD`, `psp_receivable:KRW`처럼요. 분개 합 = 0 검사도 통화별로 해요.
2. **서로 다른 통화의 금액을 절대 그냥 더하지 않아요.** 보고용 합계가 필요하면 기준 통화로 환산한 값을 **따로** 계산해요.
3. 환전은 **두 통화에 걸친 거래 하나**로 기록하고, 적용 환율과 출처(견적 ID)를 같이 저장해요. 예: `psp_receivable:EUR -100.00` / `fx_clearing:EUR +100.00`, `fx_clearing:USD -106.05` / `psp_receivable:USD +106.05`.
4. 환산 후 반올림은 대상 통화의 자릿수(→ 6번)와 정해진 규칙(→ 5번)으로 **한 번만** 해요.

> ⚠️ 함정: Stripe는 이의 제기나 환불된 결제를 **원래 환율이 아니라 그때의 환율**로 제시 통화로 되돌려요. 그래서 100유로 결제를 전액 환불해도 정산 통화 기준으로는 금액이 달라질 수 있어요. 이 차이는 **환차손익 계정**으로 기록해야 원장이 맞아요.

(출처: [Stripe: Supported currencies](https://docs.stripe.com/currencies), [Stripe: The FX Quotes API](https://docs.stripe.com/payments/currencies/localize-prices/fx-quotes-api))

---

## 16. 한국 PG(예: 토스페이먼츠) 연동은 이 장의 설계와 어떻게 대응되나요?

**구조는 거의 같아요.** 이름만 다를 뿐 "PSP가 카드 입력을 받고, 결과는 리다이렉트로 알려 주되, 최종 확정은 서버가 한다"는 notes의 호스팅 결제 페이지 흐름이에요. (→ [notes.md 「PSP 연동」](notes.md#psp-연동-psp-integration))

**토스페이먼츠의 세 단계**

| 단계 | 누가 | 내용 | notes 흐름과 대응 |
|---|---|---|---|
| **결제 요청** | 구매자 + 가맹점 클라이언트 | 결제창에서 수단을 고르고 정보를 제출 | ①, ⑤, ⑥ (PSP 페이지에서 입력) |
| **인증** | 카드사 등 | 카드 정보와 금액을 확인. 성공하면 성공 리다이렉트 URL로 `paymentKey`, `orderId`, `amount` 전달 | ⑦, ⑧ (리다이렉트) |
| **승인** | 가맹점 서버 | `POST /v1/payments/confirm`에 `paymentKey`, `orderId`, `amount`를 보내요. **승인이 성공해야 결제가 최종 완료**돼요 | 서버 측 확정 |

**리다이렉트 값을 믿지 않는 이유가 그대로 나와요.** 토스페이먼츠는 승인 전에, 결제 요청 **전에 서버에 저장해 둔 주문 금액**과 리다이렉트로 돌아온 `amount`가 같은지 확인하라고 해요. 클라이언트가 금액을 바꿔 승인받는 것을 막기 위해서예요. notes의 "리다이렉트 결과는 조작될 수 있다" 보충과 같은 원칙이에요.

> 💡 보충: Stripe의 호스팅 흐름과 달리, 토스페이먼츠는 인증 뒤 **가맹점 서버가 승인 API를 직접 호출해야** 결제가 끝나요. 그래서 "인증은 됐는데 우리 서버가 승인 호출 전에 죽음"이라는 상태가 생길 수 있고, 이때 승인을 같은 멱등 키로 재시도하는 게 중요해요.

**멱등 키 비교**

| | 토스페이먼츠 | Stripe (API v1) |
|---|---|---|
| **헤더** | `Idempotency-Key` | `Idempotency-Key` |
| **적용 API** | 모든 **POST** API (승인, 취소 등). GET은 무시 | 모든 POST |
| **최대 길이** | **300자** (넘으면 `400 INVALID_IDEMPOTENCY_KEY`) | 255자 |
| **유효 기간** | 처음 요청한 날부터 **15일** | 최소 24시간 |
| **같은 요청 판단** | 멱등 키 + API 키 + API 주소 + HTTP 메서드 조합 | 키 + 파라미터 비교 (다르면 오류) |
| **처리 중 재요청** | `409 IDEMPOTENT_REQUEST_PROCESSING` | 409 |
| **오류가 났을 때** | 키를 바꿔 재시도하는 건 **위험**. 원인을 확인한 뒤 재요청 | 500은 결과 미확정. 새 키 재시도 금지 (→ 2번) |

> 확인 필요: 토스페이먼츠 문서는 **같은 키 조합에 요청 본문만 다를 때**의 동작을 설명하지 않아요(2026년 12월 확인). Stripe처럼 오류를 내는지, 첫 응답을 그대로 돌려주는지 문서만으로는 알 수 없으니, 키를 결제 주문마다 새로 만들어 이 상황 자체를 피하는 게 안전해요.

**취소(환불):** `POST /v1/payments/{paymentKey}/cancel`에 `cancelReason`(필수)을 보내요. `cancelAmount`를 비우면 전액, 넣으면 부분 취소예요. 이것도 POST라서 멱등 키를 붙일 수 있고, 붙여야 해요. (→ 13번)

(출처: [토스페이먼츠 블로그: 결제 요청, 인증, 승인 차이는?](https://www.tosspayments.com/blog/articles/54253), [토스페이먼츠 개발자센터: 멱등키](https://docs.tosspayments.com/reference/using-api/idempotency-key), [토스페이먼츠 개발자센터: API 레퍼런스](https://docs.tosspayments.com/reference))

---

## 17. 하루 100만 건이면 규모 추정은 어떻게 하나요? 처리량은 정말 문제가 안 되나요?

"하루 100만 건 ≈ 10 TPS라서 처리량은 초점이 아니고 정확성이 핵심"이라는 결론은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation)) 정확히는 1,000,000 ÷ 86,400 ≈ **11.6**이고, "약 10"은 자릿수만 보는 추정이에요.

평균만 보면 오해하기 쉬워서, 피크와 쓰기 증폭, 외부 지연까지 계산해 봐요. (가정 값은 주석에 적었어요.)

```python
# 하루 100만 건 결제의 규모 추정
daily = 1_000_000
avg_tps = daily / 86_400
peak_factor = 10                         # 가정: 쇼핑 행사 등 최대치는 평균의 10배
print(f"평균 TPS : {avg_tps:.1f}")
print(f"피크 TPS : {avg_tps * peak_factor:.0f} (평균의 {peak_factor}배 가정)")

# 결제 1건이 만드는 DB 쓰기 (가정)
writes = {"payment_event": 1, "payment_order": 1, "상태 이력(append-only)": 4,
          "원장 분개(posting)": 3, "지갑 갱신": 1, "멱등 키": 1, "아웃박스": 2}
per_payment = sum(writes.values())
print(f"결제당 쓰기: {per_payment}건 → 피크 시 초당 {avg_tps * peak_factor * per_payment:.0f}건")

# 저장 용량 (가정: 행 하나 평균 300바이트, 5년 보관. 실제 기간은 법규로 정해져요)
row_bytes, years = 300, 5
per_day_gb = daily * per_payment * row_bytes / 1e9
print(f"하루 {per_day_gb:.1f} GB, {years}년 {per_day_gb * 365 * years / 1e3:.1f} TB (복제·인덱스 제외)")

# 리틀의 법칙: 동시에 처리 중인 요청 수 = 도착률 × 체류 시간
psp_latency_s = 3                        # 가정: PSP 왕복(3DS 제외) 평균 3초
print(f"피크 시 PSP 응답을 기다리는 요청: 약 {avg_tps * peak_factor * psp_latency_s:.0f}개")
```

실행 결과:
```
평균 TPS : 11.6
피크 TPS : 116 (평균의 10배 가정)
결제당 쓰기: 13건 → 피크 시 초당 1505건
하루 3.9 GB, 5년 7.1 TB (복제·인덱스 제외)
피크 시 PSP 응답을 기다리는 요청: 약 347개
```

**해석**

| 숫자 | 의미 |
|---|---|
| 피크 116 TPS | 여전히 관계형 DB 한 대로 감당할 수준이에요. notes의 결론이 맞아요 |
| 결제당 쓰기 13건, 피크 초당 약 1,500건 | 상태 이력·원장 분개·멱등 키·아웃박스 때문에 **쓰기가 결제 수의 열 배 이상**이 돼요. 그래도 단일 DB의 쓰기 한계 안쪽이지만, 인덱스와 트랜잭션 크기를 신경 써야 해요 |
| 5년 약 7 TB | 원장은 지우지 않으니 계속 쌓여요(→ 7번). 오래된 파티션을 분리 보관하는 계획이 필요해요 |
| PSP 대기 요청 약 350개 | **진짜 병목은 TPS가 아니라 외부 지연**이에요. PSP 호출을 동기 스레드로 하면 스레드·DB 커넥션 수백 개가 PSP 응답을 기다리며 묶여요. 그래서 PSP 호출 중에는 **DB 트랜잭션을 열어 두지 않고**(→ 3번), 비동기 처리와 타임아웃·서킷 브레이커를 둬요 |

**처리량 말고 실제로 문제 되는 것**
- **몰림(burst):** 월초 구독 갱신이나 행사 시작에 웹훅이 한꺼번에 와요. Stripe도 웹훅을 큐로 비동기 처리하라고 하는 이유예요. (→ 11번)
- **PSP 처리율 제한:** 우리 DB가 아니라 PSP가 먼저 429를 돌려줄 수 있어요. (→ 2번)
- **야간 대사:** 100만 행 비교는 가볍지만, 정산 파일이 늦게 오거나 형식이 바뀌는 게 더 흔한 문제예요. (→ 12번)

> 💡 보충: 리틀의 법칙(L = λW)은 "동시에 시스템 안에 머무는 요청 수 = 도착률 × 머무는 시간"이에요. 3DS 챌린지처럼 사용자가 몇 분씩 머무는 흐름은 W가 커져서, 그 상태를 **메모리(스레드)가 아니라 DB의 상태 값**으로 들고 있어야 하는 이유가 돼요.
