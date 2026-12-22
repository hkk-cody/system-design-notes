# Chapter 27 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 결제 시스템: [26장 notes](../Ch26/notes.md) · 호텔 예약(잠금·사가): [22장 notes](../Ch22/notes.md)

---

## 1. 인메모리 Redis 방안은 정확히 어디서 무너지나요? MULTI/EXEC, Lua 스크립트, AOF를 쓰면 해결되지 않나요?

notes에는 "여러 노드에 걸친 이체를 원자적으로 처리할 수 없다"와 Redis 영속화(RDB/AOF, `everysec` 1초 유실) 검토가 있어요. (→ [notes.md 「인메모리 샤딩 방안」](notes.md#인메모리-샤딩-방안-in-memory-sharding-solution), [「4단계: 마무리」의 Redis 검토](notes.md#4단계-마무리-wrap-up))

여기서는 **Redis가 가진 도구로 메울 수 있는지**를 하나씩 따져 봐요.

| 도구 | 해 주는 것 | 지갑에 부족한 점 |
|---|---|---|
| **MULTI/EXEC** | 묶은 명령을 다른 클라이언트 요청이 끼어들지 않게 **순서대로 한 번에** 실행해요 | **롤백이 없어요.** EXEC 뒤에 한 명령이 실패해도 나머지는 그대로 실행돼요. 공식 문서도 롤백을 지원하지 않는다고 밝혀요 |
| **WATCH (낙관적 잠금)** | 읽은 키가 EXEC 전에 바뀌면 트랜잭션 전체를 취소해요 | 잔액 확인과 차감 사이의 경쟁은 막지만, **한 노드 안**에서만 동작해요 |
| **Lua 스크립트** | "잔액 확인 → 차감 → 증액"을 한 노드에서 원자적으로 실행 | 마찬가지로 **한 노드(한 해시 슬롯)** 안에서만 원자적이에요 |
| **Redis Cluster 해시 태그** | `{group}` 부분이 같은 키를 같은 슬롯에 모아서 여러 키 명령을 허용 | 모든 계정 사이에 이체가 일어날 수 있으니, 다 같은 슬롯에 모으면 **샤딩을 안 한 것**과 같아요 |
| **AOF `appendfsync always`** | 쓰기마다 fsync | 처리량이 크게 떨어지고, 그래도 아래 **복제 유실** 문제는 남아요 |
| **WAIT** | 쓰기가 복제본 N개에 전달될 때까지 기다려요 | 공식 문서: "WAIT는 Redis를 강한 일관성 저장소로 만들지 않는다." 장애 조치 때 동기 복제된 쓰기도 잃을 수 있어요 |

**복제까지 보면 더 약해져요.** Redis Cluster 명세는 설계 목표를 "**최선의 노력(best-effort)**으로 쓰기를 보존"이라고 적고, 비동기 복제라서 "**확인 응답한 쓰기를 잃는 작은 시간 창**이 보통 있다"고 해요. 돈을 다루는 원장에서 "이체 성공"이라고 응답한 뒤 그 기록이 사라지는 건 허용할 수 없어요.

**정리:** Redis 방안의 문제는 세 겹이에요.
1. **노드를 넘는 원자성 없음** (notes의 핵심 이유)
2. **노드 안에서도 롤백 없음** (검증을 스크립트 안에서 먼저 끝내야 해요)
3. **확인 응답한 쓰기의 유실 가능성** (비동기 복제 + fsync 정책)

그래서 이 장은 ① 원자성은 **분산 트랜잭션(2~6번)**으로, ③ 내구성은 **이벤트 로그 + 합의 복제(11번)**로 따로 풀어요.

(출처: [Redis 「Transactions」](https://redis.io/docs/latest/develop/using-commands/transactions/), [Redis Cluster 명세](https://redis.io/docs/latest/operate/oss_and_stack/reference/cluster-spec/), [Redis `WAIT`](https://redis.io/docs/latest/commands/wait/))

---

## 2. 2PC에서 코디네이터가 죽으면 정확히 무슨 일이 생기나요? 왜 "블로킹 프로토콜"이라고 하나요?

2PC의 4단계 흐름과 "락 경합, 코디네이터 SPOF"라는 단점은 notes에 있어요. (→ [notes.md 「2단계 커밋 (2PC)」](notes.md#2단계-커밋-2pc)) 22장 notes에도 "준비 뒤 코디네이터가 죽으면 무한정 대기"가 짧게 나와요. (→ [22장 notes 「서비스 간 데이터 일관성」](../Ch22/notes.md#서비스-간-데이터-일관성-data-consistency-among-services))

**핵심: "yes"라고 투표한 참여자는 스스로 결정할 권리를 잃어요.**

| 참여자 상태 | 코디네이터가 죽으면 | 이유 |
|---|---|---|
| 아직 투표 전 | 혼자 **중단**해도 돼요 | 코디네이터가 커밋을 결정할 수 없었으니까요 |
| **"yes" 투표 후 (prepared)** | **기다려야 해요.** 락도 계속 쥐고 있어요 | 다른 참여자가 이미 커밋을 받았을 수도, 누군가 "no"를 냈을 수도 있어요. 혼자 커밋하거나 중단하면 원자성이 깨져요 |
| 커밋/중단 받은 뒤 | 상관없어요 | 이미 끝났어요 |

그래서 **"블로킹"**이에요. 위키백과도 "코디네이터가 영구히 죽으면 일부 참여자는 트랜잭션을 영원히 해결하지 못한다"고 하고, 이것을 2PC의 가장 큰 단점으로 꼽아요. 그동안 A 계정의 행 락이 안 풀리니 **A와 관련된 다른 이체도 모두 멈춰요.**

**실무 대책: 결정을 먼저 로그에 쓰기**
- 코디네이터는 커밋 메시지를 보내기 **전에** "commit" 결정을 **안정 저장소(로그)**에 강제 기록해요.
- 재시작하면 로그를 보고 prepared 상태인 참여자들에게 결정을 다시 보내요.
- 로그에 커밋 기록이 없으면 **중단으로 간주(presumed abort)**해요. 커밋 기록을 쓰기 전에 죽었다면 누구도 커밋을 받았을 리 없으니 안전해요.

아래는 "모두 yes를 받았는데 결정을 기록하기 전에 코디네이터가 죽는" 순간을 흉내 낸 코드예요.

```python
# 2PC에서 코디네이터가 "준비 완료(yes)"를 다 받은 뒤 죽으면 참여자가 어떻게 되는지 흉내 내요.
class Participant:
    def __init__(self, name, balance):
        self.name, self.balance = name, balance
        self.state, self.pending, self.locked = "idle", 0, False

    def prepare(self, delta):
        if self.balance + delta < 0:
            return "no"
        self.pending, self.locked, self.state = delta, True, "prepared"  # 준비 기록 + 락 유지
        return "yes"

    def commit(self):
        self.balance += self.pending
        self.state, self.locked = "committed", False

    def abort(self):
        self.state, self.locked = "aborted", False

    def can_decide_alone(self):
        # prepared 상태에선 혼자 결정 불가: 다른 참여자가 이미 커밋했을 수도, 중단했을 수도 있어요.
        return self.state != "prepared"

def run_2pc(parts, deltas, crash_after_prepare, coordinator_log):
    votes = [p.prepare(d) for p, d in zip(parts, deltas)]
    decision = "commit" if all(v == "yes" for v in votes) else "abort"
    if crash_after_prepare:
        return f"votes={votes}, 코디네이터 죽음 (결정 '{decision}'을 로그에 쓰기 전)"
    coordinator_log.append(decision)  # 결정은 먼저 안정 저장소에 기록해요
    for p in parts:
        p.commit() if decision == "commit" else p.abort()
    return f"votes={votes}, 결정={decision}"

log = []
A, C = Participant("A", 5), Participant("C", 0)
print("1)", run_2pc([A, C], [-1, +1], crash_after_prepare=True, coordinator_log=log))
for p in (A, C):
    print(f"   {p.name}: state={p.state}, locked={p.locked}, 혼자 결정 가능={p.can_decide_alone()}")

# 코디네이터 복구: 로그에 commit 기록이 없으면 '추정 중단(presumed abort)'으로 처리해요.
decision = log[-1] if log else "abort"
for p in (A, C):
    p.commit() if decision == "commit" else p.abort()
print("2) 복구 후 결정:", decision, "| A, C 잔액:", A.balance, C.balance,
      "| 락:", A.locked, C.locked)
```

실행 결과:
```
1) votes=['yes', 'yes'], 코디네이터 죽음 (결정 'commit'을 로그에 쓰기 전)
   A: state=prepared, locked=True, 혼자 결정 가능=False
   C: state=prepared, locked=True, 혼자 결정 가능=False
2) 복구 후 결정: abort | A, C 잔액: 5 0 | 락: False False
```

**읽는 법:** 1)에서 A와 C는 prepared 상태로 **락을 쥔 채 멈춰요.** 코디네이터가 돌아와서야 2)처럼 추정 중단으로 풀려요. 코디네이터가 **몇 분 동안 못 돌아오면** 그동안 두 계정은 모두 묶여 있어요. 그래서 실제 시스템은 코디네이터 로그 자체를 **복제(합의)**해서 다른 노드가 바로 이어받게 해요. (→ 17번 Spanner)

(출처: [Wikipedia 「Two-phase commit protocol」](https://en.wikipedia.org/wiki/Two-phase_commit_protocol), [PostgreSQL `PREPARE TRANSACTION`](https://www.postgresql.org/docs/current/sql-prepare-transaction.html))

---

## 3. XA는 무엇이고 실무에서 왜 잘 안 쓰나요? 3단계 커밋(3PC)은 해결책이 되나요?

notes 보충에 "2PC의 표준 규격은 X/Open XA, MySQL `XA` 문, PostgreSQL `PREPARE TRANSACTION`"까지 있어요. (→ [notes.md 「2단계 커밋 (2PC)」](notes.md#2단계-커밋-2pc))

**XA의 구성 (MySQL 문서 기준)**

| 역할 | 하는 일 | 예 |
|---|---|---|
| **자원 관리자 (RM, Resource Manager)** | 자기 자원의 트랜잭션을 커밋·롤백할 수 있어요 | MySQL 서버(InnoDB), PostgreSQL, 일부 메시지 브로커 |
| **트랜잭션 관리자 (TM, Transaction Manager)** | 전역 트랜잭션의 각 **분기(branch)**를 조율해요 = 2PC의 코디네이터 | 애플리케이션 서버의 JTA 구현, 클라이언트 프로그램 |

규격 이름은 The Open Group의 *Distributed Transaction Processing: The XA Specification*이에요. 즉 **XA = 서로 다른 DB 제품끼리 2PC를 하기 위한 공통 인터페이스**예요.

**실무에서 꺼리는 이유**
- **2PC의 약점을 그대로 물려받아요.** prepared 상태 동안 락을 쥐고, TM이 죽으면 기다려요(2번).
- **DB 쪽에서도 위험하다고 경고해요.** PostgreSQL 문서는 `PREPARE TRANSACTION`이 "애플리케이션용이 아니며, 트랜잭션 관리자를 만드는 게 아니라면 쓰지 않는 게 좋다"고 해요. prepared 상태로 오래 두면 VACUUM을 방해하고, 극단적으로는 트랜잭션 ID 고갈을 막으려고 DB가 멈출 수 있다고도 해요. 그래서 기본값도 `max_prepared_transactions = 0`(기능 꺼짐)이에요.
- **격리 수준 함정:** MySQL 문서는 분산 트랜잭션에는 REPEATABLE READ가 충분하지 않을 수 있고, 읽기 이상에 민감하면 SERIALIZABLE이 나을 수 있다고 해요. 락이 더 늘어난다는 뜻이에요.
- **참여할 수 없는 시스템이 많아요.** 마이크로서비스는 서로의 DB에 직접 붙지 않고 API로 통신하니, XA로 묶을 대상 자체가 없어요. 그래서 TC/C·Saga 같은 **애플리케이션 수준** 방식이 나왔어요. (→ 4, 5번)

**3PC는?** 2PC 사이에 "pre-commit" 단계를 하나 더 넣어서, 코디네이터가 죽어도 참여자끼리 결론을 낼 수 있게 한 프로토콜이에요(Dale Skeen이 1980년대 초에 제안). 하지만 **"네트워크 지연과 노드 응답 시간에 상한이 있다"**는 가정이 필요해요. 지연이 무한정 늘 수 있거나 프로세스가 멈출 수 있는 실제 네트워크에서는 원자성을 보장하지 못하고, 왕복도 최소 3번이라 느려요. 그래서 실무에서는 3PC 대신 **"2PC + 코디네이터 상태를 Paxos/Raft로 복제"** 조합을 써요(17번).

(출처: [MySQL 8.4 「XA Transactions」](https://dev.mysql.com/doc/refman/8.4/en/xa.html), [PostgreSQL `PREPARE TRANSACTION`](https://www.postgresql.org/docs/current/sql-prepare-transaction.html), [PostgreSQL 「Resource Consumption」 `max_prepared_transactions`](https://www.postgresql.org/docs/current/runtime-config-resource.html), [Wikipedia 「Three-phase commit protocol」](https://en.wikipedia.org/wiki/Three-phase_commit_protocol))

---

## 4. TC/C의 Try에서 "바로 차감"과 "동결(예약)"은 어떻게 다른가요? 순서 어긋남(빈 롤백·매달림)과 멱등성은 어떻게 처리하나요?

TC/C의 단계별 동작, 단계 상태 테이블, 순서 어긋남 플래그, 빈 롤백·매달림이라는 용어는 notes에 있어요. (→ [notes.md 「TC/C 방식의 분산 트랜잭션」](notes.md#tcc-방식의-분산-트랜잭션-try-confirmcancel), [「TC/C 장애 처리」](notes.md#tcc-장애-처리-tcc-failure-modes), [「순서가 어긋난 실행」](notes.md#순서가-어긋난-실행-out-of-order-execution))

**두 가지 Try 방식**

| | 바로 차감 (이 장의 예시) | 동결/예약 (교과서적인 TCC) |
|---|---|---|
| Try | A 잔액 -$1 (커밋) | A의 `available` -$1, `frozen` +$1 (커밋) |
| Confirm | A는 NOP, C +$1 | A `frozen` -$1, C +$1 |
| Cancel | A +$1 (**보상 = 역연산**) | A `frozen` -$1, `available` +$1 (**동결 해제**) |
| 진행 중 상태가 보이는 모습 | "잔액이 1 줄었다" → 사용자는 이체가 끝났다고 오해할 수 있어요 | "1은 처리 중(보류)"으로 따로 보여 줄 수 있어요 |
| 감사·대사 | 차감 후 되돌림이 원장에 두 줄로 남아요 | 예약 → 확정/해제가 분명히 남아요 |

**동결 방식이 낫다고 보는 이유:** 카드 결제의 **승인(authorization) → 매입(capture)**과 같은 구조예요. "돈이 묶였지만 아직 넘어가지 않은" 상태를 **명시적으로** 표현해서, 사용자 화면과 감사 기록이 모두 정확해져요. 16번의 TigerBeetle "pending/post/void 송금"도 정확히 이 구조예요.

**참여자가 지켜야 할 규칙 4가지** (단계 상태 테이블에 tx_id별 상태를 두고)
1. **Try 멱등:** 같은 tx의 Try가 다시 오면 다시 동결하지 않아요.
2. **Confirm/Cancel 멱등:** 코디네이터는 응답을 못 받으면 계속 재시도하니, 두 번째부터는 "이미 처리됨"을 성공으로 돌려줘요.
3. **빈 롤백:** Try 기록 없이 Cancel이 오면 되돌릴 게 없으니 성공을 주되, **"취소됨" 기록(순서 어긋남 플래그)**을 남겨요.
4. **매달림 방지:** 그 뒤에 늦은 Try가 오면 기록을 보고 **거절**해요. 받아들이면 아무도 Confirm/Cancel을 보내지 않으니 돈이 영원히 묶여요.

```python
# TC/C 참여자(출금 계정 A의 DB, Try = 동결 방식)가 Try·Confirm·Cancel을 어떤 순서로 받아도 안전하게 처리하는지 확인해요.
class TccParticipant:
    def __init__(self, balance):
        self.balance = balance
        self.frozen = 0
        self.phase = {}   # 단계 상태 테이블: tx_id -> "tried" | "confirmed" | "cancelled"

    def try_(self, tx, amount):
        st = self.phase.get(tx)
        if st == "cancelled":          # Cancel이 먼저 왔음(순서 어긋남 플래그) → 매달림 방지
            return "fail(이미 취소됨)"
        if st is not None:             # 중복 Try → 멱등
            return "ok(중복)"
        if self.balance < amount:
            return "fail(잔액 부족)"
        self.balance -= amount; self.frozen += amount   # 예약(동결)
        self.phase[tx] = "tried"
        return "ok"

    def confirm(self, tx, amount):
        st = self.phase.get(tx)
        if st == "confirmed": return "ok(중복)"
        if st != "tried":     return "fail(Try 없음)"
        self.frozen -= amount; self.phase[tx] = "confirmed"
        return "ok"

    def cancel(self, tx, amount):
        st = self.phase.get(tx)
        if st == "cancelled": return "ok(중복)"
        if st is None:                 # 빈 롤백: Try 기록이 없으면 플래그만 남겨요
            self.phase[tx] = "cancelled"
            return "ok(빈 롤백, 플래그 기록)"
        if st == "confirmed": return "fail(이미 확정)"
        self.balance += amount; self.frozen -= amount
        self.phase[tx] = "cancelled"
        return "ok(동결 해제)"

scenarios = {
    "정상":            [("try", "t1"), ("confirm", "t1"), ("confirm", "t1")],
    "취소":            [("try", "t2"), ("cancel", "t2"), ("cancel", "t2")],
    "Cancel이 먼저":   [("cancel", "t3"), ("try", "t3")],
}
for name, steps in scenarios.items():
    p = TccParticipant(balance=10)
    results = [f"{op}={getattr(p, op + ('_' if op == 'try' else ''))(tx, 3)}" for op, tx in steps]
    print(f"{name:12} {' → '.join(results)} | 잔액={p.balance}, 동결={p.frozen}")
```

실행 결과:
```
정상           try=ok → confirm=ok → confirm=ok(중복) | 잔액=7, 동결=0
취소           try=ok → cancel=ok(동결 해제) → cancel=ok(중복) | 잔액=10, 동결=0
Cancel이 먼저   cancel=ok(빈 롤백, 플래그 기록) → try=fail(이미 취소됨) | 잔액=10, 동결=0
```

**읽는 법:** 세 번째 줄이 notes 그림의 "Cancel이 Try보다 먼저 도착"한 경우예요. 플래그가 없었다면 늦게 온 Try가 3을 동결하고, 그 돈은 영원히 풀리지 않았을 거예요(잔액=7, 동결=3).

> 💡 보충: 이 네 규칙이 성립하려면 "상태 확인 → 잔액 변경 → 상태 기록"이 **참여자 DB의 한 로컬 트랜잭션**이어야 해요. 그래서 단계 상태 테이블을 잔액과 **같은 DB**에 둬요. Apache Seata도 TCC 모드에서 이 세 문제(멱등성, 빈 롤백, 매달림)를 위해 별도 제어 테이블을 둬요.

(출처: [Apache Seata 「TCC Mode」](https://seata.apache.org/docs/user/mode/tcc/), [TigerBeetle 「Two-Phase Transfers」](https://docs.tigerbeetle.com/coding/two-phase-transfers/))

---

## 5. Saga는 격리성이 없다는데 어떤 이상 현상이 생기나요? 왜 "차감 먼저"가 중요하고, 보상이 실패하면 어떻게 하나요?

Saga의 동작, 오케스트레이션/안무, TC/C와의 비교, "차감을 증액보다 먼저"라는 규칙(TC/C 절)은 notes에 있어요. (→ [notes.md 「Saga 방식의 분산 트랜잭션」](notes.md#saga-방식의-분산-트랜잭션-distributed-transaction-using-saga), [「불균형 상태」](notes.md#불균형-상태-unbalanced-state))

**격리성이 없다는 말의 뜻:** 각 단계가 **즉시 커밋**되니, Saga가 끝나기 전의 중간 결과를 다른 요청이 볼 수 있어요. Azure 아키텍처 문서는 대표 이상 현상을 이렇게 정리해요.

| 이상 현상 | 지갑에서의 예 |
|---|---|
| **갱신 손실 (lost update)** | 두 Saga가 같은 계정 잔액을 읽고 각자 덮어써서 한쪽 변경이 사라져요 |
| **더티 읽기 (dirty read)** | 나중에 보상으로 취소될 입금을 보고, 그 돈을 써 버려요 |
| **퍼지 읽기 (fuzzy/nonrepeatable read)** | Saga의 앞 단계와 뒤 단계가 서로 다른 잔액을 읽어요 |

**"차감 먼저"는 더티 읽기를 막는 장치예요.** 아래는 같은 이체를 두 순서로 실행하고, 첫 단계 직후 C가 받은 돈을 써 버리는 상황이에요(A는 잔액이 없어서 차감이 실패해야 해요).

```python
# Saga 오케스트레이터: 단계를 순서대로 실행하고, 실패하면 성공한 단계만 거꾸로 보상해요.
def run_saga(balances, steps, between=None):
    done = []
    for i, (acct, delta) in enumerate(steps):
        if balances[acct] + delta < 0:                 # 로컬 트랜잭션 실패(잔액 부족)
            print(f"  {acct}{delta:+} 실패 → 보상 시작")
            for a, d in reversed(done):
                balances[a] -= d
                print(f"  보상 {a}{-d:+} → {a}={balances[a]}")
            return "rolled back"
        balances[acct] += delta
        done.append((acct, delta))
        print(f"  {acct}{delta:+} 성공 → {balances}")
        if between and i == 0:
            between(balances)                          # 단계 사이에 다른 요청이 끼어듦
    return "completed"

def c_spends_everything(b):
    print(f"  (끼어듦) C가 {b['C']}을 전부 결제에 씀")
    b["C"] = 0

for name, steps in [("증액 먼저 [C+1, A-1]", [("C", +1), ("A", -1)]),
                    ("차감 먼저 [A-1, C+1]", [("A", -1), ("C", +1)])]:
    print(name)
    b = {"A": 0, "C": 0}                               # A는 잔액이 없어서 차감이 실패해야 해요
    print("  결과:", run_saga(b, steps, between=c_spends_everything), "| 최종:", b)
```

실행 결과:
```
증액 먼저 [C+1, A-1]
  C+1 성공 → {'A': 0, 'C': 1}
  (끼어듦) C가 1을 전부 결제에 씀
  A-1 실패 → 보상 시작
  보상 C-1 → C=-1
  결과: rolled back | 최종: {'A': 0, 'C': -1}
차감 먼저 [A-1, C+1]
  A-1 실패 → 보상 시작
  결과: rolled back | 최종: {'A': 0, 'C': 0}
```

**읽는 법:** 증액을 먼저 하면 C가 "아직 확정되지 않은 돈"을 써 버리고, 보상 C-1은 **C를 음수로** 만들어요. 차감을 먼저 하면 실패가 첫 단계에서 나서 아무도 중간 상태를 이용할 수 없어요.

**Azure 문서가 정리한 대응책 중 지갑에 맞는 것**

| 대응책 | 뜻 | 지갑 적용 |
|---|---|---|
| **의미적 잠금 (semantic lock)** | "처리 중" 표시를 애플리케이션 수준에서 걸어요 | 4번의 `frozen`(동결) 금액. 다른 출금은 `available`만 쓸 수 있어요 |
| **교환 가능한 갱신 (commutative updates)** | 어떤 순서로 적용해도 결과가 같게 | 잔액을 "덮어쓰기"가 아니라 **+/- 증분**으로 기록해요 (이벤트 소싱이 자연히 이렇게 해요) |
| **비관적 관점 (pessimistic view)** | 위험한 갱신을 뒤쪽(재시도 가능 단계)으로 옮겨요 | **증액을 마지막에.** 바로 위의 "차감 먼저"예요 |
| **값 다시 읽기 (reread value)** | 갱신 전에 값이 그대로인지 확인 | 버전 번호로 낙관적 잠금 (→ [22장 notes 「방법 2: 낙관적 잠금」](../Ch22/notes.md#방법-2-낙관적-잠금-optimistic-locking)) |

**보상이 실패하면?** Azure 문서도 "보상 트랜잭션이 항상 성공하는 건 아니다"라고 경고해요.
- 보상은 **멱등**하게 만들고 **성공할 때까지 재시도**해요. 일시적 장애라면 결국 성공해요.
- 같은 문서는 단계를 **보상 가능(compensable) → 피벗(pivot, 되돌릴 수 없는 지점) → 재시도 가능(retryable)** 으로 나눠 설명해요. 피벗 뒤의 단계는 되돌리지 않고 멱등하게 재시도해서 끝까지 가요. 지갑에서 피벗은 "A 차감 성공"이고, 그 뒤의 "C 증액"은 실패하면 되돌리는 게 아니라 **될 때까지 재시도**하는 단계로 설계해요. C 계정은 증액을 거절할 이유가 거의 없으니까요(정지된 계정 같은 예외만 보상으로 처리).
- 그래도 안 끝나면 **사람에게 넘기고(수동 처리 큐)**, 매일 **대사**로 다시 잡아요. (→ 9번, [26장 notes 「대사」](../Ch26/notes.md#대사-reconciliation))

(출처: [Azure Architecture Center 「Saga design pattern」](https://learn.microsoft.com/en-us/azure/architecture/patterns/saga), [microservices.io 「Pattern: Saga」](https://microservices.io/patterns/data/saga.html))

---

## 6. 2PC, TC/C, Saga 중 무엇을 고르나요? 애초에 분산 트랜잭션을 피할 방법은 없나요?

notes에는 2PC vs TC/C, TC/C vs Saga 비교표와 "지연 시간이 기준이면 TC/C"가 있어요. (→ [notes.md 「2PC vs TC/C 비교」](notes.md#2pc-vs-tcc-비교), [「TC/C vs Saga 비교」](notes.md#tcc-vs-saga-비교))

**세 방식을 한 표로**

| | 2PC (XA) | TC/C | Saga (오케스트레이션) |
|---|---|---|---|
| 원자성 | DB가 보장 | 앱이 보상으로 보장 | 앱이 보상으로 보장 |
| 격리성 | 있음 (락 유지) | 없음 (동결로 일부 흉내) | 없음 |
| 락 보유 시간 | 전체 트랜잭션 내내 | 각 로컬 트랜잭션 동안만 | 각 로컬 트랜잭션 동안만 |
| 참여자 요구사항 | XA를 지원하는 DB | Try/Confirm/Cancel API 3개 | 작업 API + 보상 API |
| 지연 | 2왕복 + 락 대기 | 2단계, 단계 안은 **병렬** | 단계 수만큼 **순차** |
| 구현 부담 | 낮음 (DB가 처리) | 높음 (참여자마다 3개 API + 4가지 규칙) | 중간 |
| 맞는 곳 | 같은 조직의 DB 몇 개, 낮은 처리량 | 지연이 중요하고 참여자를 직접 고칠 수 있을 때 | 단계가 많고 외부 서비스가 섞일 때 |

이 장의 지갑처럼 **두 계정, 두 단계**라면 TC/C와 Saga의 차이가 작아요. "A 동결 → C 증액 → A 확정"은 TC/C이면서 "차감 먼저"인 Saga와 거의 같아요.

**분산 트랜잭션을 줄이는 방법**
1. **같은 샤드면 로컬 트랜잭션으로:** 두 계정이 같은 파티션에 있으면 한 번에 처리해요. 파티션이 P개면 무작위 두 계정이 같을 확률은 1/P라 이것만으로는 큰 효과가 없어요(12번 계산). 하지만 **관련 계정을 같은 샤드에 모을 수 있다면** 효과가 커요. 예를 들어 한 사용자의 여러 하위 지갑(포인트, 현금)은 같은 샤드에 둬요. Dropbox Edgestore도 관련 데이터를 "colo"로 묶고, 여러 샤드에 걸치는 트랜잭션을 전체의 5~10%로 줄였어요. (→ [15장 답변 8번](../Ch15/answers.md#8-메타데이터-db는-어떻게-샤딩하고-강한-일관성은-어떻게-지키나요-실제-dropboxedgestore는-어떻게-하나요))
2. **샤딩하지 않기:** 노드 하나의 처리량을 극단까지 올리면 분산 트랜잭션 자체가 필요 없어요. TigerBeetle이 이 길이에요. (→ 16번)
3. **분산 SQL DB에 맡기기:** 2PC를 DB 내부에서 합의 위에 돌려서 앱은 일반 트랜잭션만 써요. (→ 17번)

---

## 7. 이벤트 소싱에서 명령·이벤트·상태를 왜 나누나요? 상태 기계가 "결정론적"이어야 한다는 건 구체적으로 무엇을 금지하나요?

네 개념의 정의와 정적·동적 그림은 notes에 있어요. (→ [notes.md 「이벤트 소싱」](notes.md#이벤트-소싱-event-sourcing))

**나누는 이유: "실패할 수 있는 것"과 "이미 일어난 것"을 분리하려고**

| | 명령 (Command) | 이벤트 (Event) | 상태 (State) |
|---|---|---|---|
| 시제 | "해 줘" (미래) | "했다" (과거) | "지금 이렇다" |
| 실패? | 할 수 있어요 (잔액 부족 등) | 안 해요. 이미 일어난 사실이에요 | — |
| 처리 함수 | `validate(state, cmd) → events` | `apply(state, event) → state` | — |
| 진실의 원천? | 아니요 | **예** | 아니요 (이벤트로 재생성) |

**결정론이 필요한 곳은 `apply`예요.** 같은 상태에 같은 이벤트를 적용하면 **언제, 어느 노드에서, 어느 코드 버전으로** 돌려도 같은 결과가 나와야 재생(replay)이 의미가 있어요.

**`apply` 안에서 금지되는 것**

| 금지 | 왜 | 대안 |
|---|---|---|
| 현재 시각 읽기 (`now()`) | 재생할 때마다 값이 달라요 | 시각이 필요하면 **이벤트에 기록**해 두고 그걸 써요 |
| 난수, UUID 생성 | 노드마다 다른 값 | 필요한 값은 `validate`에서 만들어 이벤트에 넣어요 |
| 외부 API·DB 조회 (환율, 수수료표) | 재생 시점에 값이 바뀌어 있어요 | 조회 결과를 이벤트에 넣어요 |
| 해시 맵 순회 순서에 의존 | 언어·버전에 따라 순서가 달라질 수 있어요 | 정렬된 순서로 처리 |
| 부동소수점 금액 | 플랫폼마다 반올림이 다를 수 있어요 | 최소 단위 정수 (→ [notes.md 「API 설계」](notes.md#api-설계-api-design)) |
| 외부로 알림·메일 보내기 | 재생할 때 고객에게 또 나가요 | Fowler: 외부 시스템은 **게이트웨이로 감싸고 재생 중엔 꺼요** |

`validate`는 notes 말대로 무작위성이 있어도 돼요(검증 시점의 상태가 같아도 외부 사기 탐지 결과는 다를 수 있어요). 그 결과를 **이벤트로 굳혀 두기** 때문에 재생은 결정론적이에요. 이게 notes의 "명령 목록은 신뢰성 보장 대상이 아니다"의 이유예요.

아래 코드는 명령 → 이벤트 → 상태 흐름에 멱등성(14번)과 스냅숏(8번)까지 넣은 작은 지갑이에요.

```python
import json, hashlib

# ── 상태 기계: 명령 검증(validate)과 이벤트 적용(apply)을 분리해요 ──
def validate(state, cmd):
    """명령 → 이벤트 목록(0개 이상). 상태만 읽고 시계·난수·외부 I/O는 쓰지 않아요."""
    if cmd["tx"] in state["seen"]:
        return []                                         # 같은 transaction_id 재시도 → 이벤트 없음(멱등)
    if state["bal"].get(cmd["from"], 0) < cmd["amount"]:
        return [{"type": "Rejected", "tx": cmd["tx"]}]    # 거절도 사실로 기록
    return [{"type": "Debited",  "tx": cmd["tx"], "acct": cmd["from"], "amount": cmd["amount"]},
            {"type": "Credited", "tx": cmd["tx"], "acct": cmd["to"],   "amount": cmd["amount"]}]

def apply(state, ev):
    """이벤트 → 새 상태. 실패하지 않고 결정론적이에요."""
    state["seen"].add(ev["tx"])
    if ev["type"] == "Debited":
        state["bal"][ev["acct"]] = state["bal"].get(ev["acct"], 0) - ev["amount"]
    elif ev["type"] == "Credited":
        state["bal"][ev["acct"]] = state["bal"].get(ev["acct"], 0) + ev["amount"]
    return state

def new_state(): return {"bal": {"A": 5}, "seen": set()}
def digest(state):  # 상태 지문: 두 상태가 같은지 비교용
    s = json.dumps({"bal": state["bal"], "seen": sorted(state["seen"])}, sort_keys=True)
    return hashlib.sha256(s.encode()).hexdigest()[:12]

# ── 쓰기 경로: 명령 큐를 처리해 이벤트 로그를 만들어요 ──
commands = [{"tx": "t1", "from": "A", "to": "B", "amount": 1},
            {"tx": "t2", "from": "A", "to": "C", "amount": 1},
            {"tx": "t2", "from": "A", "to": "C", "amount": 1},   # 클라이언트 재시도(중복)
            {"tx": "t3", "from": "B", "to": "C", "amount": 9},   # 잔액 부족
            {"tx": "t4", "from": "C", "to": "A", "amount": 1}]
state, log = new_state(), []
for cmd in commands:
    for ev in validate(state, cmd):
        log.append(ev)          # 실제로는 여기서 이벤트를 Raft로 복제·커밋한 뒤 적용해요
        apply(state, ev)
print("이벤트 수:", len(log), "| 현재 잔액:", state["bal"], "| 지문:", digest(state))

# ── 감사 1: 특정 시점(이벤트 4개까지)의 잔액 ──
s = new_state()
for ev in log[:4]: apply(s, ev)
print("이벤트 4개 시점 잔액:", s["bal"])

# ── 감사 2: 처음부터 전부 재생하면 같은 상태가 나와야 해요 ──
s = new_state()
for ev in log: apply(s, ev)
print("전체 재생 지문:", digest(s), "| 일치:", digest(s) == digest(state))

# ── 스냅숏: 이벤트 3개까지 적용한 상태를 저장하고, 그 뒤 이벤트만 재생 ──
s = new_state()
for ev in log[:3]: apply(s, ev)
snapshot = {"seq": 3, "state": json.dumps({"bal": s["bal"], "seen": sorted(s["seen"])})}
loaded = json.loads(snapshot["state"]); s2 = {"bal": loaded["bal"], "seen": set(loaded["seen"])}
for ev in log[snapshot["seq"]:]: apply(s2, ev)
print("스냅숏(seq=3)+나머지 재생 지문:", digest(s2), "| 일치:", digest(s2) == digest(state))
```

실행 결과:
```
이벤트 수: 7 | 현재 잔액: {'A': 4, 'B': 1, 'C': 0} | 지문: 4ceaa45ded98
이벤트 4개 시점 잔액: {'A': 3, 'B': 1, 'C': 1}
전체 재생 지문: 4ceaa45ded98 | 일치: True
스냅숏(seq=3)+나머지 재생 지문: 4ceaa45ded98 | 일치: True
```

**읽는 법**
- 명령 5개에서 이벤트 7개가 나왔어요. 중복 t2는 **이벤트 0개**, 잔액 부족 t3는 **Rejected 1개**예요. "하나의 명령은 0개 이상의 이벤트를 만든다"는 notes 설명 그대로예요.
- 처음부터 재생해도, 스냅숏에서 이어서 재생해도 **지문이 같아요.** `apply`가 결정론적이기 때문이에요.

(출처: [Martin Fowler 「Event Sourcing」](https://martinfowler.com/eaaDev/EventSourcing.html))

---

## 8. 스냅숏은 언제 어떻게 뜨나요? 이벤트 형식(스키마)이 바뀌면 옛 이벤트는 어떻게 재생하나요?

notes에는 "주기적으로 스냅숏을 떠서 HDFS/객체 저장소에 둔다"가 있어요. (→ [notes.md 「고성능 이벤트 소싱」](notes.md#고성능-이벤트-소싱-high-performance-event-sourcing))

**언제 뜨나요?**
- **시간 기준:** LMAX는 **매일 밤** 스냅숏을 뜨고, 재시작하면 스냅숏을 올린 뒤 그날의 입력 이벤트만 재생해요. 이 장의 그림도 날짜별 스냅숏이에요.
- **개수 기준:** "N개 이벤트마다". 복구 시간을 일정하게 묶고 싶을 때 좋아요.
- 기준은 **복구 시간 목표**예요. 상태 기계가 초당 100만 이벤트를 재생할 수 있고 복구 목표가 1분이면, 스냅숏 사이 이벤트는 6천만 개 이하로 유지해요.

**어떻게 뜨나요?**
- 스냅숏에는 상태와 함께 **"몇 번째 이벤트까지 반영했는지(seq)"**를 꼭 넣어요. 7번 코드의 `{"seq": 3, ...}`이 그 역할이에요.
- 서비스를 멈추지 않고 떠야 해요. Fowler도 "실행 중인 애플리케이션을 내리지 않고 언제든 병렬로 만들 수 있다"고 해요. 방법은 **팔로워나 읽기 전용 상태 기계**에서 뜨는 것(notes 그림이 읽기 전용 상태 기계에서 뜨는 구조예요), 또는 RocksDB 체크포인트처럼 저장소의 일관된 시점 복사 기능을 쓰는 거예요.
- **스냅숏은 최적화일 뿐이에요.** 잃어도 이벤트로 다시 만들 수 있으니(notes의 신뢰성 표) 스냅숏이 깨졌으면 이전 스냅숏이나 처음부터 재생하면 돼요.

> 💡 보충 (Raft 로그 압축과의 차이): Raft 논문 7절은 로그가 무한정 커지지 않게 **스냅숏을 뜨고 그 앞의 로그를 버리는** 로그 압축을 설명해요. 하지만 이 장의 이벤트 목록은 **감사의 근거**라서 버리면 안 돼요. 그래서 Raft 쪽 로그는 압축하더라도, 오래된 이벤트 구간은 **객체 저장소에 보관(archive)**해서 언제든 처음부터 재생할 수 있게 해 둬야 해요. (출처: [Raft 논문](https://raft.github.io/raft.pdf) 7절)

**이벤트 형식이 바뀌면?** 이벤트는 불변이라 옛 이벤트를 고쳐 쓸 수 없어요. 흔한 방법은 세 가지예요.

| 방법 | 설명 | 주의 |
|---|---|---|
| **새 필드는 선택 사항으로** | `Debited v1`에 없던 `fee` 필드를 "없으면 0"으로 해석 | 가장 단순해요. 대부분 이걸로 끝나요 |
| **업캐스팅 (upcasting)** | 읽을 때 v1 이벤트를 v2 형식으로 **변환하는 함수**를 거쳐서 `apply`는 최신 형식만 알게 해요 | 변환도 결정론적이어야 해요 |
| **새 이벤트 타입** | 의미가 달라졌으면 `DebitedV2`처럼 새 타입을 만들고 `apply`가 둘 다 처리 | 옛 처리 코드를 지우면 안 돼요 |

**절대 하면 안 되는 것:** 옛 이벤트의 **의미를 바꾸는** 코드 변경이에요. 예를 들어 `apply`에서 수수료 계산식을 바꾸면 과거 잔액이 바뀌어요. 규칙이 날짜에 따라 달라지면, Fowler 말대로 **날짜에 따라 다른 규칙 객체를 고르는** 식으로 도메인 모델 안에 넣어요. 9번의 "버전 비교 재생"이 이런 실수를 잡는 장치예요.

(출처: [Martin Fowler 「LMAX Architecture」](https://martinfowler.com/articles/lmax.html), [Martin Fowler 「Event Sourcing」](https://martinfowler.com/eaaDev/EventSourcing.html), [Greg Young, *Versioning in an Event Sourced System*](https://leanpub.com/esversioning))

---

## 9. 이벤트 소싱으로 재현성과 감사를 어떻게 증명하나요? 대사(reconciliation)와는 어떻게 다른가요?

세 가지 감사 질문과 답(특정 시점 재생, 전체 재계산, 버전별 비교)은 notes에 있어요. 대사는 26장 notes에 있어요. (→ [notes.md 「이벤트 소싱」](notes.md#이벤트-소싱-event-sourcing), [26장 notes 「대사」](../Ch26/notes.md#대사-reconciliation))

**대사와 이벤트 소싱은 서로 다른 질문에 답해요.** notes 1단계의 면접관 답변이 바로 이 차이예요("대사는 불일치를 찾을 뿐 원인은 알려주지 않는다").

| | 대사 | 이벤트 소싱 재생 |
|---|---|---|
| 비교 대상 | **우리 기록 vs 외부 기록** (PSP 정산 파일, 은행) 또는 내부 시스템끼리 | **같은 이벤트 vs 다른 코드/시점** |
| 답하는 질문 | "어디가 안 맞나?" | "왜 이렇게 됐나? 몇 번째 이벤트부터 달라졌나?" |
| 잡는 오류 | 외부와의 유실·중복, 서비스 간 어긋남 | 상태 계산 버그, 코드 변경 회귀 |
| 못 잡는 것 | 원인 | 이벤트 로그 **자체가** 틀린 경우 (예: 들어오지 말았어야 할 명령) |

그래서 둘은 대체가 아니라 **함께** 써요. 대사가 "B 계정이 PSP 기록보다 $1 많다"를 찾으면, 이벤트 로그를 재생해서 **어느 이벤트에서 그렇게 됐는지** 추적해요.

**증명을 단단하게 만드는 장치 두 가지**
1. **버전 비교 재생:** 새 코드를 배포하기 전에 운영 이벤트 로그 전체를 새 버전과 옛 버전에 돌려서 **처음 갈라지는 이벤트**를 찾아요.
2. **해시 체인:** 각 이벤트에 "앞 이벤트까지의 해시"를 넣어 두면, 누군가 과거 이벤트를 고치거나 지웠을 때 그 뒤 해시가 모두 달라져서 드러나요. TigerBeetle도 데이터를 체크섬과 해시 체인으로 묶어 디스크 손상을 감지해요(16번).

```python
import hashlib, json

events = [("Credited", "A", 500), ("Debited", "A", 125), ("Credited", "B", 125),
          ("Debited", "B", 33), ("Credited", "C", 33)]          # 금액은 센트 단위 정수

def apply_v1(bal, ev):
    kind, acct, amt = ev
    bal[acct] = bal.get(acct, 0) + (amt if kind == "Credited" else -amt)

def apply_v2(bal, ev):        # "리팩터링"하면서 달러 단위 반올림을 잘못 넣은 버전
    kind, acct, amt = ev
    amt = round(amt / 100) * 100 if kind == "Debited" else amt
    bal[acct] = bal.get(acct, 0) + (amt if kind == "Credited" else -amt)

# ① 같은 이벤트를 두 버전에 돌려서 처음 갈라지는 지점을 찾아요
b1, b2 = {}, {}
for i, ev in enumerate(events):
    apply_v1(b1, ev); apply_v2(b2, ev)
    if b1 != b2:
        print(f"이벤트 #{i} {ev}에서 갈라짐: v1={b1} v2={b2}")
        break

# ② 해시 체인: 각 이벤트가 앞 이벤트의 해시를 품게 해서 중간 수정·삭제를 드러내요
def chain(evs):
    h, out = "0" * 8, []
    for ev in evs:
        h = hashlib.sha256((h + json.dumps(ev)).encode()).hexdigest()[:8]
        out.append(h)
    return out

original = chain(events)
tampered = list(events); tampered[1] = ("Debited", "A", 25)    # 누군가 과거 이벤트 금액을 고침
t = chain(tampered)
print("원본 체인 끝:", original[-1], "| 변조본 체인 끝:", t[-1])
print("처음 달라지는 위치:", next(i for i, (x, y) in enumerate(zip(original, t)) if x != y))
```

실행 결과:
```
이벤트 #1 ('Debited', 'A', 125)에서 갈라짐: v1={'A': 375} v2={'A': 400}
원본 체인 끝: 4694ccaf | 변조본 체인 끝: e61b91c4
처음 달라지는 위치: 1
```

**읽는 법:** v2의 반올림 버그는 **이벤트 #1**(125센트 차감)에서 바로 드러나요. 테스트 몇 개로는 놓칠 수 있는 버그를, 실제 이벤트 전체로 돌려서 잡는 거예요. 해시 체인은 고친 위치(1)부터 끝까지 값이 달라져요.

> 💡 보충: 해시 체인은 **변조를 감지**할 뿐 막지는 못해요. 체인 끝 해시를 별도 시스템(다른 팀의 저장소, WORM 저장소 등)에 주기적으로 적어 두면, 내부자가 로그와 해시를 함께 다시 계산하는 것까지 잡을 수 있어요.

---

## 10. CQRS 읽기 모델은 쓰기와 얼마나 어긋날 수 있나요? 방금 이체한 결과를 바로 보여 주려면 어떻게 하나요?

CQRS 구조, 폴링의 문제, 역방향 프록시와 푸시는 notes에 있어요. (→ [notes.md 「CQRS」](notes.md#cqrs), [「분산 이벤트 소싱」](notes.md#분산-이벤트-소싱-distributed-event-sourcing)) 일관성 모델과 read-your-writes 일반론은 6장 답변에 있어요. (→ [6장 답변 7번](../Ch6/answers.md#7-강한-일관성-약한-일관성-결과적-일관성은-어떻게-다른가요-내가-쓴-건-내가-읽는다read-your-writes는-어떻게-보장하나요))

**얼마나 어긋나나요?** 읽기 모델은 이벤트를 **받아서 적용한 만큼만** 최신이에요. 지연 = 이벤트 복제·전달 시간 + 적용 시간이고, 평소엔 밀리초 단위지만 읽기 쪽이 밀리면(재시작, 재생 중) 초~분까지 늘 수 있어요. 그래서 "몇 초"라고 약속하지 말고 **"몇 번째 이벤트까지 반영했는지(오프셋)"**로 관리해요.

**read-your-writes를 보장하는 방법: 오프셋을 함께 돌려주기**

```
1. 쓰기 쪽이 이체 명령을 커밋하고 응답: {status: success, seq: 1042}
2. 클라이언트(또는 역방향 프록시)가 조회할 때 seq를 같이 보냄: GET /balance?min_seq=1042
3. 읽기 모델은 자기 applied_seq ≥ 1042가 될 때까지 잠깐 기다렸다가 응답
   (제한 시간 넘으면 "처리 중"을 돌려주거나 쓰기 쪽 리더에서 읽음)
```

| 방법 | 장점 | 단점 |
|---|---|---|
| **오프셋 기다리기** (위) | 정확하고 읽기 모델을 그대로 써요 | 읽기 모델이 밀리면 대기 |
| **쓰기 결과를 응답에 넣기** | 명령 응답에 "이체 후 잔액"을 바로 담아요. 상태 기계가 검증하면서 이미 알고 있는 값이에요 | 그 계정 하나만 최신이고 목록·내역은 여전히 지연 |
| **리더에서 읽기** | 항상 최신 | 쓰기 경로에 부하. CQRS를 쓰는 이유가 줄어요 |
| **푸시** (notes 최종안) | 결과가 준비되면 읽기 상태 기계가 밀어줘요 | 연결 관리(웹소켓 등)가 필요해요 |

**쓰기 → 읽기 전달 자체의 일관성.** 이 장 구조에서는 **이벤트 로그가 곧 전달 수단**이라 "DB엔 썼는데 이벤트 발행은 실패" 같은 이중 쓰기 문제가 없어요. 읽기 모델은 로그를 순서대로 따라 읽기만 하면 돼요. 반대로 일반 DB에 상태를 저장하고 따로 메시지를 발행하는 시스템이라면, 같은 DB 트랜잭션에 **아웃박스(outbox) 테이블**로 메시지를 같이 쓰고 릴레이가 발행하는 **트랜잭셔널 아웃박스** 패턴을 써야 해요. 이때 릴레이는 중복 발행할 수 있으니 소비자가 멱등해야 해요.

> ⚠️ 주의: Fowler는 CQRS가 "대부분의 시스템에 위험한 복잡도를 더한다"며 **시스템의 특정 부분에만** 쓰라고 해요. 지갑처럼 쓰기 정확성과 조회 규모가 함께 큰 곳이 그 "특정 부분"이에요.

(출처: [Martin Fowler 「CQRS」](https://martinfowler.com/bliki/CQRS.html), [microservices.io 「Pattern: Transactional outbox」](https://microservices.io/patterns/data/transactional-outbox.html))

---

## 11. 이벤트 목록을 Raft로 복제할 때 "커밋"은 언제인가요? 리더가 죽으면 이벤트가 사라지거나 순서가 바뀌지 않나요?

notes에는 "이벤트 목록만 신뢰성 보장 대상, Raft로 순서까지 같게 복제, 2f+1대면 f대 장애 허용"이 있어요. (→ [notes.md 「신뢰성 있는 고성능 이벤트 소싱」](notes.md#신뢰성-있는-고성능-이벤트-소싱-reliable-high-performance-event-sourcing)) 과반수와 홀수 구성 이야기는 24장 notes에도 있어요. (→ [24장 notes 「배치 서비스」](../Ch24/notes.md#배치-서비스-placement-service))

**한 이벤트가 커밋되는 과정 (Raft 논문 5.3절)**

```
1. 리더가 명령을 검증해 이벤트를 만들고 자기 로그 끝에 추가
2. 팔로워들에게 AppendEntries로 전송 (앞 항목의 index·term도 같이 보내서 로그가 이어지는지 확인)
3. 팔로워는 로그를 "안정 저장소에 기록한 뒤" 응답
4. 리더 포함 과반수가 저장하면 → 커밋
5. 커밋된 이벤트만 상태 기계에 적용하고, 그 뒤에 클라이언트(조정자)에 성공 응답
```

**리더가 죽으면?**

| 이벤트 상태 | 결과 | 근거 |
|---|---|---|
| **커밋됨** (과반수 저장) | **절대 사라지지 않아요** | 새 리더는 "자기 로그가 충분히 최신인" 후보만 투표를 받아 뽑혀요. 과반수끼리는 반드시 겹치니 새 리더는 커밋된 항목을 모두 갖고 있어요 (리더 완전성) |
| 커밋 안 됨 (일부만 저장) | **덮어써질 수 있어요** | 새 리더의 로그가 기준이 되고, 팔로워의 어긋난 뒷부분은 잘려 나가요 |
| 순서 | 모든 노드에서 같아요 | 같은 index·term이면 그 앞까지의 로그가 모두 같다는 성질(로그 일치)을 유지해요 |

**그래서 생기는 "결과 모름" 상황.** 리더가 이벤트를 받고 커밋 전에 죽으면, 조정자는 응답을 못 받아요. 이벤트가 살아남았을 수도, 사라졌을 수도 있어요. 조정자는 **같은 transaction_id로 재시도**하고, 상태 기계가 중복을 걸러내야 해요. (→ 14번)

> 💡 보충 (mmap과 Raft의 관계): notes의 mmap 검토처럼 페이지 캐시에만 있는 데이터는 정전에 사라져요. Raft 논문 그림 2는 영속 상태를 "**RPC에 응답하기 전에 안정 저장소에 기록**"하라고 해요. 즉 Raft를 쓴다고 fsync가 필요 없어지는 게 아니에요. 과반수 노드가 **동시에** 전원을 잃는 경우(같은 랙, 같은 데이터센터)까지 대비하려면 각 노드도 응답 전에 디스크에 내려써야 해요. 성능은 여러 이벤트를 모아 **한 번에 fsync(group commit)**하는 방식으로 메워요.

> 💡 보충 (Kafka와 비교): Kafka의 ISR 복제도 "리더 + 따라잡은 팔로워 집합"으로 비슷한 보장을 주지만, 리더 선출을 Raft처럼 로그 자체의 투표로 하지 않고 컨트롤러가 ISR 중에서 고르는 구조예요. (→ [19장 notes 「동기화된 사본」](../Ch19/notes.md#동기화된-사본-in-sync-replicas-isr))

(출처: [Raft 논문 (Ongaro & Ousterhout, USENIX ATC 2014)](https://raft.github.io/raft.pdf), [Raft 공식 사이트](https://raft.github.io/))

---

## 12. 100만 TPS 계산을 다시 검증하면 어떻게 되나요? 단일 스레드 상태 기계로 그 처리량이 가능한가요?

원서의 계산(노드당 1,000 TPS, 이체 1건 = 연산 2개 → 2,000대)과 "이 수치는 계산용 가정"이라는 검토는 notes에 있어요. (→ [notes.md 「개략적인 규모 추정」](notes.md#개략적인-규모-추정-back-of-the-envelope-estimation))

**최종 설계로 다시 계산해 봐요.** 가정은 이래요.
- 계정을 P개 Raft 그룹(파티션)에 고르게 나눠요. 무작위 두 계정이 같은 그룹일 확률은 1/P예요.
- 같은 그룹이면 명령 1개, 다르면 Saga로 **명령 2개 + 조정자의 단계 상태 기록 3개**(notes의 생애 주기: 레코드 생성, 1단계 성공, 2단계 성공)예요.
- Raft 그룹은 노드 3대로 구성해요.

```python
import math

TPS = 1_000_000                       # 이체 요청/초 (요구사항)

# ① 원서 계산: 관계형 DB 노드당 1,000 TPS, 이체 1건 = 연산 2개
print("원서 방식 노드 수:", 2 * TPS // 1_000)

# ② 최종 설계: 계정을 P개 Raft 그룹(파티션)에 나눠요.
#    두 계정이 같은 파티션이면 명령 1개, 다르면 Saga로 명령 2개 + 조정자 기록 3개(생성·1단계 성공·2단계 성공)
def load(P):
    same = 1 / P
    commands = TPS * (same * 1 + (1 - same) * 2)
    coordinator_writes = TPS * (1 - same) * 3
    return commands, coordinator_writes

for per_group in (10_000, 100_000, 1_000_000):
    P = 1
    while load(P)[0] / P > per_group:   # 그룹당 명령이 용량 이하가 될 때까지 늘려요
        P += 1
    cmds, coord = load(P)
    print(f"그룹당 {per_group:,} 명령/초 → 그룹 {P}개, 노드 {P * 3}대(복제 3), 조정자 기록 {coord:,.0f}/초")
```

실행 결과:
```
원서 방식 노드 수: 2000
그룹당 10,000 명령/초 → 그룹 200개, 노드 600대(복제 3), 조정자 기록 2,985,000/초
그룹당 100,000 명령/초 → 그룹 20개, 노드 60대(복제 3), 조정자 기록 2,850,000/초
그룹당 1,000,000 명령/초 → 그룹 1개, 노드 3대(복제 3), 조정자 기록 0/초
```

**읽는 법**
- 그룹 하나가 초당 10만 명령을 처리하면 **노드 60대**로 충분해요. 원서의 2,000대와 비교하면 노드당 처리량이 결정적이라는 notes의 결론이 숫자로 보여요.
- **조정자가 새 병목이에요.** 파티션이 여러 개면 이체 대부분이 파티션을 넘으니, 조정자 쪽 기록이 초당 약 **285만~300만 건**이 돼요. 조정자와 단계 상태 테이블도 샤딩·복제해야 해요. 원서는 이 부분을 자세히 다루지 않아요.
- 그룹 하나가 100만을 다 처리할 수 있다면 분산 트랜잭션이 아예 필요 없어요(마지막 줄). 이게 6번의 "샤딩하지 않기" 전략이에요.

**단일 스레드로 그룹당 10만~100만이 가능한가요?**
- **LMAX 사례:** 금융 거래소 LMAX의 비즈니스 로직 처리기는 **단일 스레드**로 **초당 600만 주문**을 처리했다고 Fowler가 소개해요. 락 없이 메모리에서 이벤트 소싱으로 상태를 다루고, 입력 이벤트는 파일에 기록하고 다른 노드로 복제해요. 이 장의 설계와 거의 같은 구조예요.
- **TigerBeetle:** 의도적으로 **코어 하나, 리더 하나**로 처리하고, 요청 하나에 최대 **8,190건**을 묶어 복제 비용을 한 번만 내요. (→ 16번)
- 단일 스레드가 빠른 이유: 락·컨텍스트 전환이 없고, 데이터가 CPU 캐시에 머물러요. 대신 **한 스레드가 처리할 일을 순수 계산으로만** 채워야 해요. 디스크와 네트워크는 일괄 처리로 따로 돌려요.

> ⚠️ 주의: 위 계산의 "그룹당 10만"은 예시 가정이에요. 실제 한계는 **Raft 복제 왕복 + fsync**를 얼마나 크게 묶느냐(배치 크기)에 달려 있어요. 처리량을 위해 배치를 키우면 지연이 늘어요.

(출처: [Martin Fowler 「The LMAX Architecture」](https://martinfowler.com/articles/lmax.html), [TigerBeetle 「Performance」](https://docs.tigerbeetle.com/concepts/performance/))

---

## 13. 핫 계정(hot account) 문제는 무엇이고 어떻게 푸나요?

notes는 다루지 않아요. 21장의 핫스팟(인기 광고) 문제와 같은 종류예요. (→ [21장 notes 「핫스팟 문제」](../Ch21/notes.md#핫스팟-문제-hotspot-issue))

**문제:** 이체가 계정에 고르게 퍼지지 않아요. 대형 가맹점, 수수료 수입 계정, 은행 정산 계정처럼 **거의 모든 거래에 등장하는 계정**이 있어요. TigerBeetle 문서는 "소수의 핫 계정이 거래의 큰 비율에 관여하는 경우가 많아서" 그 계정이 있는 샤드가 병목이 되고, 그래서 금융 DB의 샤딩이 어렵다고 해요.

- **관계형 DB:** 같은 행의 락을 모두가 기다려요. 락을 잡은 채 앱과 네트워크를 왕복하면(대화형 트랜잭션) 더 나빠요.
- **이 장의 설계:** 핫 계정이 있는 Raft 그룹 하나에 부하가 몰려요. 그룹을 늘려도 그 계정은 한 그룹에만 있어요.

**해법**

| 해법 | 방법 | 실제 사례 |
|---|---|---|
| **일괄 처리 (batching)** | 짧은 시간 창의 연산을 모아 **한 번 읽고, 메모리에서 적용하고, 한 번 써요** | Uber: 계정당 초당 3~4건이던 한계를 **250ms 창**으로 묶어 초당 30건 이상 처리하는 것을 목표로 했어요 |
| **비동기 잔액 반영** | 잔액 조건 검사가 필요 없는 항목은 큐에 넣고 나중에 모아서 잔액 캐시에 반영 | Modern Treasury: 잔액 잠금이 필요한 항목만 동기로 계정 락을 잡고, 나머지는 SQS → 일괄 반영 |
| **하위 계정으로 쪼개기** | 핫 계정을 N개 하위 계정으로 나누고 합계를 잔액으로 봐요 | Uber는 DynamoDB 여러 행으로 쪼개는 방식을 검토했다가 "단일 잔액 개념이 복잡해진다"며 택하지 않았어요 |
| **로직을 DB 안으로** | 락을 쥔 채 네트워크를 왕복하지 않게 검증을 DB(상태 기계) 안에서 끝내요 | TigerBeetle의 설계 이유. 이 장의 상태 기계도 같은 원리예요 |

**핵심 관찰: 입금만 받는 핫 계정은 쉬워요.** 가맹점 계정은 대부분 **입금(+)**만 받아요. 입금은 잔액 검사가 필요 없고 **교환 가능**(어떤 순서로 더해도 같음)해서, 쪼개거나 모았다가 나중에 반영해도 돼요. 어려운 건 **출금이 몰리는** 계정이에요. 출금은 "잔액이 충분한가"를 직렬로 확인해야 해서(15번), 일괄 처리처럼 **직렬 처리를 더 빠르게** 하는 방법이 주로 쓰여요.

(출처: [TigerBeetle 「Performance」](https://docs.tigerbeetle.com/concepts/performance/), [Uber 「Building High Throughput Payment Account Processing」 (2026)](https://www.uber.com/blog/high-throughput-processing/), [Modern Treasury 「How We Built Ledgers for High Throughput」](https://moderntreasury.com/journal/behind-the-scenes-how-we-built-ledgers-for-high-throughput))

---

## 14. 이체 API의 멱등성은 이벤트 소싱 구조에서 어디서 보장하나요?

API의 `transaction_id`가 멱등성 키라는 건 notes에, 멱등성 키를 DB 유니크 제약으로 구현하는 방법과 Stripe의 동작은 26장 notes에 있어요. (→ [notes.md 「API 설계」](notes.md#api-설계-api-design), [26장 notes 「최대 한 번 보장: 멱등성」](../Ch26/notes.md#최대-한-번-보장-멱등성-idempotency))

**이 장 구조에서는 중복이 생기는 곳이 네 군데예요.**

| 구간 | 중복이 생기는 이유 | 어디서 거르나요 |
|---|---|---|
| 클라이언트 → 지갑 API | 타임아웃 후 재시도 | **상태 기계** (아래) |
| 조정자 → 파티션 | 리더 장애로 결과 모름 → 재시도 (11번) | **상태 기계** |
| 조정자의 Confirm/Cancel 재전송 | 응답 유실 | 단계 상태 테이블 (4번) |
| 읽기 쪽 → 조정자 푸시 | 푸시 재전송 | 조정자가 단계별 성공 기록으로 무시 |

**왜 상태 기계에서 걸러야 하나요?** API 서버 앞에서 Redis 같은 별도 저장소로 거르면, 그 저장소와 이벤트 로그가 어긋날 수 있어요(Redis엔 기록됐는데 이벤트는 커밋 안 됨 등). 대신 **"처리한 transaction_id 집합"을 상태의 일부**로 두면:
- 중복 검사가 **이벤트와 같은 순서로, 같은 커밋 안에서** 일어나요.
- 재생해도 같은 결과가 나와요. 7번 코드의 `seen` 집합이 그 예예요(중복 t2 → 이벤트 0개).
- 모든 복제본이 같은 판단을 해요.

**실무 디테일**
- **같은 키에 다른 내용:** 같은 transaction_id로 금액이 다른 요청이 오면 조용히 무시하지 말고 **오류**를 돌려줘요. Stripe도 같은 키에 다른 파라미터를 보내면 오류를 내요. 이벤트에 요청 내용의 해시를 함께 저장하면 비교할 수 있어요.
- **이전 응답 돌려주기:** 중복이면 "이미 처리됨 + 당시 결과(성공/거절)"를 돌려줘요. 그래서 거절도 이벤트(Rejected)로 남기는 게 좋아요.
- **집합이 무한히 커지는 문제:** 보관 기간(Stripe는 최소 24시간)을 정하고, 그보다 오래된 키는 상태에서 빼요. 이 정리도 **이벤트(또는 이벤트에 기록된 시각 기준)**로 해야 재생이 결정론적이에요. `now()`로 지우면 7번의 금지 사항을 어겨요.
- TigerBeetle은 송금 `id` 자체가 고유 키라서 "같은 `id`의 송금은 최대 하나"를 DB가 보장해요. (→ 16번)

(출처: [Stripe 「Idempotent requests」](https://docs.stripe.com/api/idempotent_requests), [TigerBeetle 「Transfer」](https://docs.tigerbeetle.com/reference/transfer/))

---

## 15. 음수 잔액(초과 인출)은 어떻게 막나요? 동시에 들어온 출금 두 건에도 안전한가요?

notes의 "차감을 먼저" 규칙은 **분산 트랜잭션 중간 상태**를 악용하지 못하게 하는 장치예요. (→ [notes.md 「불균형 상태」](notes.md#불균형-상태-unbalanced-state)) 여기서는 **한 계정에 동시에 들어온 출금**의 경쟁을 다뤄요. 비관적·낙관적 잠금과 DB 제약 조건은 22장 notes에 있어요. (→ [22장 notes 「방법 1: 비관적 잠금」](../Ch22/notes.md#방법-1-비관적-잠금-pessimistic-locking), [「방법 3: 데이터베이스 제약 조건」](../Ch22/notes.md#방법-3-데이터베이스-제약-조건-database-constraints))

**문제는 "확인"과 "차감" 사이의 틈이에요.** 잔액 100에서 80짜리 출금 두 건이 동시에 오는 상황을 단계별로 섞어 봐요.

```python
# 잔액 100인 계정에서 80짜리 출금 두 건이 동시에 들어오는 상황을 단계별로 섞어 실행해요.
def naive(db):
    """읽고 → 앱에서 검사 → 쓰기 (검사와 쓰기 사이에 틈이 있음)"""
    seen = {}
    seen["t1"] = db["bal"]                       # t1 읽기: 100
    seen["t2"] = db["bal"]                       # t2 읽기: 100 (t1이 아직 안 씀)
    for t in ("t1", "t2"):
        if seen[t] >= 80:                        # 둘 다 "충분하다"고 판단
            db["bal"] = db["bal"] - 80           # 현재 값에서 뺌 → 음수
    return db["bal"]

def conditional(db):
    """UPDATE ... SET bal = bal - 80 WHERE id = ? AND bal >= 80  (검사와 쓰기가 한 문장)"""
    results = []
    for t in ("t1", "t2"):
        if db["bal"] >= 80:                      # DB가 행 락을 잡은 채 조건을 평가해요
            db["bal"] -= 80; results.append(f"{t}:1행")
        else:
            results.append(f"{t}:0행→잔액 부족")
    return db["bal"], results

def single_writer(db, commands):
    """이벤트 소싱: 파티션의 상태 기계가 명령을 하나씩 순서대로 검증해요"""
    events = []
    for t, amt in commands:
        if db["bal"] >= amt:
            db["bal"] -= amt; events.append(f"{t}:Debited")
        else:
            events.append(f"{t}:Rejected")
    return db["bal"], events

print("① 읽고-검사-쓰기:", naive({"bal": 100}))
print("② 조건부 UPDATE:", conditional({"bal": 100}))
print("③ 단일 작성자 상태 기계:", single_writer({"bal": 100}, [("t1", 80), ("t2", 80)]))
```

실행 결과:
```
① 읽고-검사-쓰기: -60
② 조건부 UPDATE: (20, ['t1:1행', 't2:0행→잔액 부족'])
③ 단일 작성자 상태 기계: (20, ['t1:Debited', 't2:Rejected'])
```

**읽는 법:** ①은 두 요청이 모두 "100이니까 충분"이라고 읽은 뒤 각자 빼서 **-60**이 됐어요. ②와 ③은 확인과 차감이 **끊기지 않는 한 단위**라 두 번째 요청이 거절돼요.

**방법별 정리**

| 방법 | 어떻게 | 비고 |
|---|---|---|
| **조건부 UPDATE** | `UPDATE account SET balance = balance - :amt WHERE id = :id AND balance >= :amt` → 영향받은 행이 0이면 잔액 부족 | 가장 간단해요. DB가 행 락을 잡은 채 조건을 평가해요 |
| **CHECK 제약** | `CHECK (balance >= 0)` | 앱 버그가 있어도 DB가 마지막에 막아요. 조건부 UPDATE와 **같이** 써요 |
| **SELECT ... FOR UPDATE** | 행을 잠그고 읽은 뒤 앱에서 검사, 차감 | 락을 쥔 채 앱과 왕복해서 핫 계정에 약해요 (13번) |
| **단일 작성자 상태 기계** (이 장) | 파티션의 상태 기계가 명령을 **하나씩 순서대로** 검증 | 경쟁 자체가 없어요. 계정은 한 파티션에만 있으니 그 계정의 출금은 모두 직렬화돼요 |
| **원장 DB의 계정 플래그** | TigerBeetle `debits_must_not_exceed_credits` | 위반하는 송금을 DB가 거절해요 (16번) |

**분산 트랜잭션과 겹칠 때:** TC/C·Saga에서 출금 검증은 **출금 계정이 있는 파티션의 Try(또는 첫 단계)**에서 일어나요. 그 파티션 안에서는 위 방법으로 직렬화되니, 여러 Saga가 같은 계정에서 동시에 빼려 해도 음수가 되지 않아요. 4번의 동결 방식이면 "사용 가능 잔액 = 잔액 - 동결액"으로 검사해서, 진행 중인 이체 금액도 이중으로 쓰지 못해요.

---

## 16. TigerBeetle 같은 실제 복식부기 원장 DB는 이 장의 설계와 무엇이 같고 다른가요?

복식부기의 개념은 26장 notes에 있어요. (→ [26장 notes 「복식부기 원장 시스템」](../Ch26/notes.md#복식부기-원장-시스템-double-entry-ledger-system))

**TigerBeetle**은 금융 거래(OLTP) 전용으로 만든 오픈소스 원장 DB예요. 공식 문서로 확인한 특징을 이 장의 설계와 나란히 놓으면 이래요.

| 주제 | 이 장의 설계 | TigerBeetle |
|---|---|---|
| 데이터 모델 | `map<계정, 잔액>` | **계정(Account) + 송금(Transfer)**. 송금은 항상 한 계정의 차변과 다른 계정의 대변을 함께 바꿔요(복식부기) |
| 처리 방식 | 단일 리더 상태 기계, 결정론적 | **코어 하나, 리더 하나**. 노드를 늘리면 신뢰성은 오르지만 **처리량은 늘지 않는다**고 명시 |
| 복제·합의 | Raft | **Viewstamped Replication(VSR)**. 권장 구성은 클라우드 3곳에 2대씩, **6개 복제본** |
| 처리량 확보 | 로컬 디스크 + mmap + 캐시 | 요청당 최대 **8,190건 일괄 처리**, 메모리 **정적 할당**(GC 멈춤·메모리 부족 없음) |
| 샤딩 | 여러 Raft 그룹 + TC/C/Saga | 샤딩하지 않고 **단일 클러스터**. 핫 계정 때문에 금융 DB 샤딩이 어렵다는 게 설계 이유예요 (13번) |
| 분산 트랜잭션 | TC/C (Try → Confirm/Cancel) | **2단계 송금**: `pending`(예약) → `post_pending_transfer`(확정) / `void_pending_transfer`(취소), 시간 초과 시 자동 취소. **TC/C의 동결 방식(4번)을 DB가 직접 제공**하는 셈이에요 |
| 여러 건 원자 실행 | 분산 트랜잭션 필요 | **`linked` 플래그**로 연속된 송금을 묶으면 **모두 성공하거나 모두 실패** |
| 음수 잔액 방지 | 상태 기계의 검증 | 계정 플래그 `debits_must_not_exceed_credits`. 2단계 송금은 **예약 시점에** 검사해서 확정·취소 단계는 절대 위반하지 않아요 |
| 멱등성 | transaction_id | 송금 `id`가 고유. "같은 id의 송금은 최대 하나" |
| 불변성·감사 | 불변 이벤트 목록 | 송금은 생성 후 **수정·삭제 불가**, 잘못되면 **정정 송금**을 추가해요 |
| 금액 타입 | 문자열로 받기 | **부호 없는 128비트 정수** |
| 정확성 검증 | 재생으로 재현 | **VOPR**: 실제 코드로 클러스터 전체를 시뮬레이션하며 네트워크·디스크·프로세스 장애를 넣는 결정론적 시뮬레이션 테스트. 데이터는 체크섬과 **해시 체인**으로 손상을 감지 |

**정리:** 핵심 철학(결정론적 단일 스레드 상태 기계 + 합의 복제 + 불변 기록)은 이 장과 같아요. 가장 큰 차이는 **확장 방향**이에요. 이 장은 "여러 그룹으로 나누고 분산 트랜잭션으로 묶기"를 택했고, TigerBeetle은 "노드 하나를 극한까지 빠르게 해서 나누지 않기"를 택했어요. 그 대신 복식부기·2단계 송금·연결 송금을 DB의 기본 기능으로 넣어서, 이 장에서 앱이 짊어지던 TC/C 규칙(4번)을 DB가 대신 지켜요.

> ⚠️ 주의: 이 장의 Raft처럼 "리더가 바뀌어도 커밋된 기록은 잃지 않는다"는 보장은 VSR도 같지만 프로토콜 세부는 달라요. TigerBeetle 문서는 합의가 주로 **장애 조치 때** 필요하고, 평소에는 복제 비용만 낸다고 설명해요.

(출처: [TigerBeetle 「Performance」](https://docs.tigerbeetle.com/concepts/performance/), [TigerBeetle 「Safety」](https://docs.tigerbeetle.com/concepts/safety/), [TigerBeetle 「Two-Phase Transfers」](https://docs.tigerbeetle.com/coding/two-phase-transfers/), [TigerBeetle 「Transfer」](https://docs.tigerbeetle.com/reference/transfer/))

---

## 17. Spanner, CockroachDB 같은 분산 SQL DB를 쓰면 이 장의 복잡한 설계가 필요 없나요?

NewSQL의 일반적인 특징과 대가(합의로 인한 쓰기 지연)는 1장 답변에, 결제 시스템에서 합의 기반 분산 DB를 쓰는 선택지는 26장 notes에 있어요. (→ [1장 답변 12번](../Ch1/answers.md#12-nosql-rdbms-newsql의-차이점), [26장 notes 「일관성」](../Ch26/notes.md#일관성-consistency))

**분산 SQL DB가 대신해 주는 것: 2PC의 약점 제거**

Spanner 논문은 여러 Paxos 그룹에 걸친 트랜잭션에서 **그룹 리더들끼리 2PC를 한다**고 설명해요. 참여자 하나하나가 이미 **복제된 그룹**이라, 2번의 "코디네이터가 죽으면 영원히 기다림"이 생기지 않아요. 논문도 "Paxos 위에서 2PC를 돌리면 가용성 문제가 완화된다"고 해요. 즉 **2PC + 합의 복제**라는, 이 장의 마지막 단계(여러 Raft 그룹 + 조정자)와 같은 구조를 **DB가 내부에서** 해 주는 거예요.

| 항목 | Spanner | CockroachDB |
|---|---|---|
| 기본 격리 수준 | **외부 일관성(external consistency)**: 직렬화 가능성보다 강해요. 커밋 순서가 실제 시간 순서와도 맞아요 | **SERIALIZABLE** (READ COMMITTED도 지원) |
| 핵심 장치 | **TrueTime**(불확실성 범위가 있는 시계) + **커밋 대기**(보통 몇 밀리초) | 범위(range)별 Raft 복제 + 자체 트랜잭션 프로토콜 |
| 앱이 할 일 | 일반 트랜잭션 | 직렬화 충돌 시 **40001 "restart transaction" 오류를 재시도**해야 해요 |

**그래서 필요 없어지는 것**
- TC/C·Saga의 보상 로직, 단계 상태 테이블, 순서 어긋남 플래그(4~5번)
- 중간 불균형 상태 노출: 분산 트랜잭션이 **격리성**까지 줘요
- `UPDATE ... WHERE balance >= amount` 한 문장이 여러 노드에 걸쳐도 원자적이에요

**그래도 남는 것**

| 남는 문제 | 이유 |
|---|---|
| **재현성·감사** | DB는 현재 상태를 줄 뿐이에요. "특정 시점 잔액"과 "코드가 맞다는 증명"을 위해서는 여전히 **추가 전용 원장(거래 내역) 테이블**을 따로 설계해야 해요. 이벤트 소싱을 DB 위에 얹는 셈이에요 |
| **핫 계정** | 같은 행을 갱신하는 트랜잭션은 결국 직렬화돼요. SERIALIZABLE에서는 충돌·재시도가 늘어요 (13번) |
| **지연** | 노드 간 합의와 2PC는 단일 노드 커밋보다 느려요. 여러 리전에 복제하면 커밋마다 리전 간 왕복이 들어요 |
| **100만 TPS 비용** | 처리량은 노드를 늘려서 얻어요. 노드당 처리량이 단일 스레드 상태 기계(12번)보다 낮다면 노드 수가 그만큼 늘어요 |
| **외부 시스템** | 은행·PSP처럼 DB 밖의 참여자가 끼면 여전히 Saga와 대사가 필요해요 (→ [26장 notes 「대사」](../Ch26/notes.md#대사-reconciliation)) |

**면접에서 쓰는 법:** "100만 TPS와 재현성이 핵심 요구사항이라 이벤트 소싱 상태 기계를 택했지만, 처리량이 그보다 훨씬 낮고 팀이 작다면 **분산 SQL DB + 추가 전용 원장 테이블**이 더 단순한 선택"이라고 트레이드오프를 말하면 좋아요.

(출처: [Spanner: Google's Globally-Distributed Database (OSDI 2012)](https://research.google/pubs/spanner-googles-globally-distributed-database-2/), [Google Cloud 「Spanner: TrueTime and external consistency」](https://docs.cloud.google.com/spanner/docs/true-time-external-consistency), [CockroachDB 「Transactions」](https://docs.cockroachlabs.com/docs/stable/transactions))
