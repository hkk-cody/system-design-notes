# Chapter 22 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 멱등성 키: [10장 답변 4번](../Ch10/answers.md#4-알림을-정확히-한-번-보낼-수-있나요-이벤트-id와-멱등성-키로-중복을-어떻게-줄이나요) · 분산 트랜잭션: [27장 notes](../Ch27/notes.md#분산-트랜잭션-distributed-transactions)

---

## 1. 이중 예약 경쟁 조건을 직접 재현하면 어떻게 되나요? "읽은 값 + 1 쓰기"와 `SET total_reserved = total_reserved + n`은 결과가 어떻게 다른가요?

두 사용자가 모두 "1개 남음"을 보고 예약하는 흐름과, 그림의 `100`과 실제 SQL의 `101`이 왜 다른지는 notes 검토에 있어요. (→ [notes.md 「상황 2」](notes.md#상황-2-여러-사용자가-동시에-같은-객실-예약))

여기서는 그 차이를 **직접 돌려 봐요.** 두 연결이 먼저 재고를 읽고(둘 다 99), 그다음 차례로 갱신해요. 갱신 방식만 세 가지로 바꿨어요.

```python
import sqlite3, tempfile, os

def setup(path):
    db = sqlite3.connect(path, isolation_level=None)   # 자동 커밋: SELECT가 각자 끝나요
    db.execute("DROP TABLE IF EXISTS inv")
    db.execute("CREATE TABLE inv (id INTEGER PRIMARY KEY, total_inventory INT, total_reserved INT)")
    db.execute("INSERT INTO inv VALUES (1, 100, 99)")    # 1개 남음
    db.close()

def run(path, how):
    setup(path)
    u1 = sqlite3.connect(path, isolation_level=None)
    u2 = sqlite3.connect(path, isolation_level=None)
    q = "SELECT total_inventory, total_reserved FROM inv WHERE id = 1"
    # ① 두 사용자가 거의 동시에 재고를 확인 → 둘 다 "1개 남음"
    seen = [c.execute(q).fetchone() for c in (u1, u2)]
    results = []
    # ② 각자 예약 (u1 먼저, u2 나중)
    for conn, (inv, res) in zip((u1, u2), seen):
        if res + 1 > inv:
            results.append("거절(확인 단계)"); continue
        if how == "읽은 값+1 쓰기":
            cur = conn.execute("UPDATE inv SET total_reserved = ? WHERE id = 1", (res + 1,))
        elif how == "SET x = x + 1":
            cur = conn.execute("UPDATE inv SET total_reserved = total_reserved + 1 WHERE id = 1")
        else:  # 조건부 UPDATE: 확인과 갱신을 한 문장으로
            cur = conn.execute("UPDATE inv SET total_reserved = total_reserved + 1 "
                               "WHERE id = 1 AND total_reserved + 1 <= total_inventory")
        results.append("성공" if cur.rowcount == 1 else "실패(0행)")
    final = u1.execute("SELECT total_reserved FROM inv WHERE id = 1").fetchone()[0]
    print(f"{how} | 두 사람이 본 값={seen[0][1]},{seen[1][1]} | 결과={results} | 최종 total_reserved={final}")

path = os.path.join(tempfile.mkdtemp(), "race.db")
for how in ["읽은 값+1 쓰기", "SET x = x + 1", "조건부 UPDATE"]:
    run(path, how)
```

실행 결과:
```
읽은 값+1 쓰기 | 두 사람이 본 값=99,99 | 결과=['성공', '성공'] | 최종 total_reserved=100
SET x = x + 1 | 두 사람이 본 값=99,99 | 결과=['성공', '성공'] | 최종 total_reserved=101
조건부 UPDATE | 두 사람이 본 값=99,99 | 결과=['성공', '실패(0행)'] | 최종 total_reserved=100
```

**읽는 법**

| 방식 | 결과 | 문제 이름 |
|---|---|---|
| 읽은 값 + 1을 써넣기 | 예약 2건인데 `total_reserved`는 100 | **갱신 손실(lost update).** 재고 숫자가 실제 예약 수와 어긋나요 |
| `SET x = x + 1` | 예약 2건, `total_reserved` 101 | 숫자는 정확하지만 **한도를 넘어 팔았어요.** 확인(SELECT)과 실행(UPDATE) 사이가 비어 있는 **check-then-act** 경쟁이에요 |
| 조건부 UPDATE | 두 번째는 **0행 갱신 → 실패** | 확인과 갱신이 **한 문장**이라 끼어들 틈이 없어요 |

- **실제 DB에서도 같나요?** MySQL InnoDB의 UPDATE는 스냅숏이 아니라 **최신 커밋된 행**을 대상으로 동작하고, 그 행에 배타 잠금을 걸어요. 그래서 조건부 UPDATE의 `WHERE total_reserved + 1 <= total_inventory`도 앞 트랜잭션이 커밋한 값을 기준으로 다시 따져요. PostgreSQL READ COMMITTED도 문서에 "앞 갱신자가 커밋하면 **WHERE 절을 갱신된 행에 대해 다시 평가**한다"고 적혀 있어요.
- **SQLite 데모의 한계:** SQLite는 쓰기를 **DB 전체 단위로** 직렬화해요. 행 잠금 동작을 보여 주는 게 아니라 "확인과 실행을 나누면 왜 깨지는가"라는 **논리**를 보여 주는 예제예요.
- 사이트의 세 해결책(비관적 잠금, 낙관적 잠금, 제약 조건)은 모두 **"확인과 실행 사이를 막는 방법"**이에요. 조건부 UPDATE는 그중 가장 단순한 형태라서 실무에서 자주 써요. (→ 3번)

(출처: [MySQL: Consistent Nonlocking Reads](https://dev.mysql.com/doc/refman/8.0/en/innodb-consistent-read.html), [PostgreSQL: Transaction Isolation](https://www.postgresql.org/docs/current/transaction-iso.html))

---

## 2. 비관적 잠금(`SELECT ... FOR UPDATE`)은 실제로 어떻게 쓰나요? 잠금 대기, `NOWAIT`, `SKIP LOCKED`, 교착 상태는 어떻게 다루나요?

동작 원리, 장단점, 날짜 순서로 잠그라는 보충은 notes에 있어요. (→ [notes.md 「방법 1: 비관적 잠금」](notes.md#방법-1-비관적-잠금-pessimistic-locking))

**기본 형태 (MySQL·PostgreSQL 공통)**

```sql
BEGIN;
SELECT date, total_inventory, total_reserved
FROM room_type_inventory
WHERE hotel_id = 211 AND room_type_id = 1001
  AND date >= '2021-06-01' AND date < '2021-06-04'
ORDER BY date
FOR UPDATE;                 -- 이 행들을 커밋까지 잠금
-- 애플리케이션에서 모든 날짜가 한도 안인지 확인
UPDATE room_type_inventory SET total_reserved = total_reserved + 2
WHERE hotel_id = 211 AND room_type_id = 1001
  AND date >= '2021-06-01' AND date < '2021-06-04';
INSERT INTO reservation (...) VALUES (...);
COMMIT;
```

**실무에서 꼭 챙길 것**

| 항목 | 내용 |
|---|---|
| **트랜잭션 안에서만 의미가 있어요** | 자동 커밋 상태에서 `FOR UPDATE`만 실행하면 문장이 끝나자마자 잠금이 풀려요 |
| **인덱스가 있어야 해요** | InnoDB는 잠금 읽기나 UPDATE를 할 때 **스캔한 모든 인덱스 레코드**에 잠금을 걸어요. WHERE 조건에서 제외될 행이라도 스캔했다면 잠겨요. `(hotel_id, room_type_id, date)` 기본 키가 없으면 훨씬 많은 행이 잠겨요 |
| **잠금 대기 시간** | InnoDB `innodb_lock_wait_timeout` 기본값은 **50초**예요. 예약 화면에서 50초를 기다리게 할 수는 없으니 세션 단위로 몇 초로 줄이는 게 보통이에요. PostgreSQL은 `lock_timeout`으로 같은 일을 해요 |
| **`NOWAIT`** | 잠긴 행이 있으면 **기다리지 않고 바로 오류**를 내요. "다른 손님이 예약 중이에요, 잠시 후 다시 시도하세요"처럼 바로 응답하고 싶을 때 써요 |
| **`SKIP LOCKED`** | 잠긴 행을 **결과에서 빼고** 바로 돌려줘요. 두 DB 문서 모두 "일관되지 않은 결과라서 일반 트랜잭션에는 맞지 않고, **큐 같은 테이블**에 적합하다"고 해요. 재고 숫자 확인에 쓰면 안 되고, 체크인 때 **"빈 방 아무거나 하나 배정"**처럼 같은 종류의 행 중 아무거나 하나 집으면 되는 일에 써요 |
| **교착 상태** | 여러 날짜를 잠글 때 순서가 다르면 생겨요. 위처럼 `ORDER BY date`로 **항상 같은 순서**로 잠그고, InnoDB가 교착 상태를 감지해 한쪽을 롤백하면(문서: 작은 트랜잭션을 고름) **트랜잭션 전체를 재시도**해요 |
| **잠근 채로 외부 호출 금지** | 결제 API 호출처럼 몇 초 걸리는 일을 잠금 안에서 하면, 그동안 같은 호텔·날짜의 모든 예약이 줄을 서요. 결제는 잠금 밖으로 빼요 (→ 8번, 9번) |

**언제 비관적 잠금이 맞나요?** 저자는 확장성 때문에 권장하지 않지만, 트랜잭션이 **짧고(수 ms)** 경합이 심한 행이라면 오히려 낙관적 잠금보다 나아요. 낙관적 잠금은 경합이 심하면 재시도가 폭증하지만, 비관적 잠금은 줄을 세워 하나씩 처리하니 **헛일이 없어요.** (→ 3번, 14번)

(출처: [MySQL: Locking Reads (NOWAIT, SKIP LOCKED)](https://dev.mysql.com/doc/refman/8.0/en/innodb-locking-reads.html), [MySQL: Locks Set by Different SQL Statements](https://dev.mysql.com/doc/refman/8.0/en/innodb-locks-set.html), [MySQL: innodb_lock_wait_timeout](https://dev.mysql.com/doc/refman/8.0/en/innodb-parameters.html#sysvar_innodb_lock_wait_timeout), [MySQL: Deadlock Detection](https://dev.mysql.com/doc/refman/8.0/en/innodb-deadlock-detection.html), [PostgreSQL: SELECT 잠금 절](https://www.postgresql.org/docs/current/sql-select.html#SQL-FOR-UPDATE-SHARE))

---

## 3. 낙관적 잠금, CHECK 제약 조건, 조건부 UPDATE는 동시 요청이 몰릴 때 정말 초과 판매를 막나요? 무엇을 골라야 하나요?

버전 칼럼을 `WHERE version = ?`로 확인해야 한다는 정정과 CHECK 문법·초과 예약 모순은 notes 검토에 있어요. (→ [notes.md 「방법 2」](notes.md#방법-2-낙관적-잠금-optimistic-locking), [「방법 3」](notes.md#방법-3-데이터베이스-제약-조건-database-constraints))

60명이 **동시에 출발해서** 객실 30개를 하나씩 예약해 봐요. (이해하기 쉽게 초과 예약은 뺐어요.)

```python
import sqlite3, tempfile, os, threading

INVENTORY, USERS = 30, 60             # 객실 30개에 60명이 동시에 1개씩 예약
path = os.path.join(tempfile.mkdtemp(), "inv.db")

def setup():
    db = sqlite3.connect(path, isolation_level=None)
    db.execute("DROP TABLE IF EXISTS inv")
    db.execute("""CREATE TABLE inv (id INTEGER PRIMARY KEY,
                  total_inventory INT, total_reserved INT, version INT,
                  CHECK (total_reserved <= total_inventory))""")
    db.execute("INSERT INTO inv VALUES (1, ?, 0, 0)", (INVENTORY,))
    db.close()

def optimistic(conn):
    while True:                                  # 매진되거나 성공할 때까지 재시도
        inv, res, ver = conn.execute(
            "SELECT total_inventory, total_reserved, version FROM inv WHERE id=1").fetchone()
        if res + 1 > inv:
            return False                         # 매진
        cur = conn.execute("UPDATE inv SET total_reserved = total_reserved + 1, "
                           "version = version + 1 WHERE id = 1 AND version = ?", (ver,))
        if cur.rowcount == 1:
            return True                          # 내가 읽은 버전 그대로였음 → 성공
        # 0행: 그 사이 누가 먼저 갱신 → 다시 읽고 재시도

def constraint(conn):
    try:
        conn.execute("UPDATE inv SET total_reserved = total_reserved + 1 WHERE id = 1")
        return True
    except sqlite3.IntegrityError:               # CHECK 위반 → 매진
        return False

def conditional(conn):
    cur = conn.execute("UPDATE inv SET total_reserved = total_reserved + 1 "
                       "WHERE id = 1 AND total_reserved + 1 <= total_inventory")
    return cur.rowcount == 1


def trial(fn):
    setup()
    start, ok, lock = threading.Barrier(USERS), [], threading.Lock()
    def user():
        conn = sqlite3.connect(path, isolation_level=None, timeout=60)
        start.wait()                             # 60명이 동시에 출발
        r = fn(conn)
        with lock: ok.append(r)
        conn.close()
    ts = [threading.Thread(target=user) for _ in range(USERS)]
    for t in ts: t.start()
    for t in ts: t.join()
    final = sqlite3.connect(path).execute("SELECT total_reserved FROM inv").fetchone()[0]
    return sum(ok), final

for name, fn in [("낙관적 잠금(version)", optimistic), ("CHECK 제약 조건", constraint),
                 ("조건부 UPDATE", conditional)]:
    s, f = trial(fn)
    print(f"{name}: 성공 {s}명, 실패 {USERS - s}명, 최종 total_reserved={f}, 초과 판매 {'없음' if s == f <= INVENTORY else '있음'}")
```

실행 결과:
```
낙관적 잠금(version): 성공 30명, 실패 30명, 최종 total_reserved=30, 초과 판매 없음
CHECK 제약 조건: 성공 30명, 실패 30명, 최종 total_reserved=30, 초과 판매 없음
조건부 UPDATE: 성공 30명, 실패 30명, 최종 total_reserved=30, 초과 판매 없음
```

세 방법 모두 **정확히 30명만** 성공해요. 스레드 실행 순서는 매번 달라지지만 이 결과는 항상 같아요. 달라지는 건 **누가** 성공하느냐와, 낙관적 잠금에서 **재시도가 몇 번** 일어나느냐예요.

**고르는 기준**

| 방법 | 잘 맞는 경우 | 주의할 점 |
|---|---|---|
| **조건부 UPDATE** (`WHERE total_reserved + n <= 한도`) | 확인 조건을 **SQL 한 줄**로 쓸 수 있을 때. 이 장의 재고 차감이 딱 그래요 | 0행이면 실패라는 걸 반드시 확인해야 해요(`rowcount`) |
| **낙관적 잠금** (version) | 애플리케이션에서 **복잡한 계산**을 한 뒤 써야 할 때(요금 계산, 여러 칼럼 동시 변경) | 경합이 심하면 재시도가 폭증해요. 재시도 횟수 상한과 백오프를 둬요 (→ [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터)) |
| **CHECK 제약** | 위 두 방법에 더하는 **마지막 안전망.** 코드 버그가 있어도 DB가 막아요 | 초과 예약을 허용하려면 `CHECK (total_reserved * 10 <= total_inventory * 11)`처럼 써야 해요 (→ 7번) |

> 💡 보충: 실무에서는 **조건부 UPDATE + CHECK 제약**을 함께 쓰는 경우가 많아요. 조건부 UPDATE가 정상 경로를 처리하고, CHECK는 "누군가 관리 도구로 숫자를 잘못 고친" 같은 예외 상황까지 막아요. SQLite는 CHECK를 INSERT·UPDATE마다 검사해요. MySQL은 8.0.16부터 강제한다는 점은 notes에 있어요.

(출처: [SQLite: CREATE TABLE — CHECK constraints](https://www.sqlite.org/lang_createtable.html))

---

## 4. 격리 수준을 SERIALIZABLE로 올리면 잠금 없이 해결되나요? MySQL과 PostgreSQL은 어떻게 다르게 동작하나요?

사이트는 "격리 수준이 **직렬화 가능이 아니라고** 가정"하고 이야기를 시작해요. (→ [notes.md 「상황 2」](notes.md#상황-2-여러-사용자가-동시에-같은-객실-예약)) 그럼 SERIALIZABLE로 올리면 끝일까요? **초과 판매는 막히지만, 공짜는 아니에요.** 두 DB가 막는 방식이 달라요.

| 격리 수준 | MySQL InnoDB | PostgreSQL |
|---|---|---|
| **기본값** | **REPEATABLE READ** | **READ COMMITTED** |
| READ COMMITTED | SELECT는 문장마다 새 스냅숏. check-then-act 경쟁 **남음** | 같음. 단, UPDATE는 앞 커밋 후 WHERE를 **다시 평가**해서 조건부 UPDATE는 안전 |
| REPEATABLE READ | SELECT는 트랜잭션의 첫 읽기 때 만든 스냅숏, 하지만 **UPDATE는 최신 커밋 행**에 적용. 그래서 notes 검토처럼 101이 돼요. 오류 없이 **초과 판매 남음** | 내가 시작한 뒤 남이 바꾼 행을 고치려 하면 `could not serialize access due to concurrent update` **오류**. 앱이 재시도해야 해요 |
| SERIALIZABLE | REPEATABLE READ와 같되, (자동 커밋이 꺼져 있으면) 일반 SELECT를 **`SELECT ... FOR SHARE`로 바꿔요.** 둘이 공유 잠금을 쥔 채 서로 UPDATE하려 하면 **교착 상태 → 한쪽 롤백** | **SSI(Serializable Snapshot Isolation).** 잠그지 않고 읽기·쓰기 의존성을 추적하다가 위험하면 SQLSTATE `40001`로 실패시켜요 |

**정리하면**
- SERIALIZABLE은 "잠금 없이 해결"이 아니라, MySQL에서는 **공유 잠금 + 교착 상태**, PostgreSQL에서는 **직렬화 실패 + 재시도**로 해결해요. 어느 쪽이든 앱에 **재시도 루프**가 필요하고, 경합이 심하면 실패가 많아져요.
- PostgreSQL 문서는 SERIALIZABLE을 쓰는 환경이라면 `40001` 실패를 **일반적인 방법으로 처리**(트랜잭션 전체 재시도)할 수 있어야 한다고 강조해요.
- 그래서 이 장의 재고 차감처럼 **한 행의 숫자를 바꾸는** 문제는 격리 수준을 올리기보다 **조건부 UPDATE나 잠금**으로 푸는 게 단순해요.

**갭 잠금이 중요해지는 경우: "특정 객실" 모델**

notes의 첫 번째 데이터 모델(에어비앤비처럼 특정 객실을 예약)에서는 재고 숫자가 아니라 **"겹치는 예약이 없는지"** 확인한 뒤 INSERT해요. 이건 더 까다로운 경쟁이에요. 확인할 때는 **아직 존재하지 않는 행**을 봐야 하거든요(팬텀, phantom).
- **MySQL:** REPEATABLE READ의 잠금 읽기는 **넥스트키 잠금(next-key lock)**을 걸어서, 스캔한 인덱스 범위의 **틈(gap)에 다른 트랜잭션이 INSERT하는 것**을 막아요. `SELECT ... FROM reservation WHERE room_id = ? AND ... FOR UPDATE`로 범위를 잠그면 같은 객실의 겹치는 INSERT가 기다려요. 대신 인덱스 설계에 따라 생각보다 넓게 잠길 수 있어요.
- **PostgreSQL:** **배제 제약(exclusion constraint)**으로 DB가 직접 막을 수 있어요. 공식 문서 예제가 바로 회의실 예약이에요.

```sql
CREATE EXTENSION btree_gist;
CREATE TABLE room_reservation (
  room_id bigint,
  stay    daterange,                                  -- [체크인, 체크아웃)
  EXCLUDE USING GIST (room_id WITH =, stay WITH &&)   -- 같은 방 + 기간 겹침 금지
);
```

(출처: [MySQL: Transaction Isolation Levels](https://dev.mysql.com/doc/refman/8.0/en/innodb-transaction-isolation-levels.html), [MySQL: InnoDB Locking (gap, next-key)](https://dev.mysql.com/doc/refman/8.0/en/innodb-locking.html), [PostgreSQL: Transaction Isolation](https://www.postgresql.org/docs/current/transaction-iso.html), [PostgreSQL: Range Types — Constraints on Ranges](https://www.postgresql.org/docs/current/rangetypes.html))

---

## 5. 여러 날짜(여러 박)를 한 번에 예약할 때 원자성은 어떻게 지키나요? 일부 날짜만 객실이 없으면요?

`room_type_inventory`는 **날짜마다 한 행**이에요. (→ [notes.md 「개선된 데이터 모델」](notes.md#개선된-데이터-모델-improved-data-model)) 3박 예약은 **세 행을 모두** 갱신해야 하고, 하나라도 안 되면 **전부 없던 일**로 해야 해요. 6/2만 거의 찬 상황을 만들어 봐요.

```python
import sqlite3
from datetime import date, timedelta

db = sqlite3.connect(":memory:", isolation_level=None)
db.execute("""CREATE TABLE room_type_inventory (
    hotel_id INT, room_type_id INT, date TEXT,
    total_inventory INT, total_reserved INT,
    PRIMARY KEY (hotel_id, room_type_id, date))""")
# 6/1~6/3 세 밤. 6/2만 거의 다 찼어요 (110개 한도 중 109개 예약)
for d, reserved in [("2021-06-01", 80), ("2021-06-02", 109), ("2021-06-03", 86)]:
    db.execute("INSERT INTO room_type_inventory VALUES (211, 1001, ?, 100, ?)", (d, reserved))

def nights(check_in, check_out):                 # [체크인, 체크아웃) 반열린 구간
    d = check_in
    while d < check_out:
        yield d.isoformat(); d += timedelta(days=1)

def reserve(hotel, room_type, check_in, check_out, n):
    ds = list(nights(check_in, check_out))
    db.execute("BEGIN IMMEDIATE")                # MySQL이라면 BEGIN + 날짜순 잠금
    for d in sorted(ds):                         # 항상 같은 순서(날짜 오름차순)로 갱신
        cur = db.execute("""UPDATE room_type_inventory
               SET total_reserved = total_reserved + ?
               WHERE hotel_id = ? AND room_type_id = ? AND date = ?
                 AND (total_reserved + ?) * 10 <= total_inventory * 11""",  # 110%를 정수로
               (n, hotel, room_type, d, n))
        if cur.rowcount != 1:                    # 한 밤이라도 안 되면 전부 취소
            db.execute("ROLLBACK")
            return f"실패: {d} 객실 부족 → 전체 롤백"
    db.execute("COMMIT")
    return f"성공: {', '.join(ds)}"

def show():
    return [r[0] for r in db.execute(
        "SELECT total_reserved FROM room_type_inventory ORDER BY date")]

print("처음        :", show())
print(reserve(211, 1001, date(2021, 6, 1), date(2021, 6, 4), 2), "|", show())
print(reserve(211, 1001, date(2021, 6, 1), date(2021, 6, 4), 1), "|", show())
print(reserve(211, 1001, date(2021, 6, 1), date(2021, 6, 2), 2), "|", show())
```

실행 결과:
```
처음        : [80, 109, 86]
실패: 2021-06-02 객실 부족 → 전체 롤백 | [80, 109, 86]
성공: 2021-06-01, 2021-06-02, 2021-06-03 | [81, 110, 87]
성공: 2021-06-01 | [83, 110, 87]
```

**핵심 세 가지**
1. **한 트랜잭션, 날짜마다 결과 확인:** 날짜별 UPDATE의 영향받은 행 수가 1이 아니면 바로 롤백해요. 첫 시도에서 6/1은 이미 갱신됐지만 롤백으로 되돌아갔어요.
2. **항상 같은 순서로 갱신:** 날짜 오름차순으로 행을 건드리면 두 예약이 서로 다른 순서로 행을 잡는 교착 상태를 피해요. (→ 2번)
3. **110%는 정수로 계산:** `(reserved + n) * 10 <= total * 11`로 쓰면 부동소수점 오차 걱정이 없어요. (→ 7번)

> 💡 보충: UPDATE 한 문장으로 모든 날짜를 처리하고 **영향받은 행 수를 박 수와 비교**하는 방법도 있어요(`WHERE date >= ? AND date < ? AND (조건)` → 3박인데 2행만 바뀌면 롤백). 문장 수는 줄지만, MySQL의 "영향받은 행 수"는 기본적으로 **값이 실제로 바뀐 행**만 세니 `n = 0` 같은 경우를 주의해야 해요.

마지막 줄의 체크아웃 날짜 처리(`[체크인, 체크아웃)`)는 사이트 SQL과 다른데, 그 이유는 16번에서 다뤄요.

---

## 6. 멱등 키는 실제로 어떻게 구현하나요? 중복 요청에 에러 대신 첫 응답을 돌려주려면?

`reservation_id`에 유일성 제약을 걸어 두 번째 INSERT를 막는 흐름은 notes에, Stripe식 `Idempotency-Key` 규칙(24시간 보관, 다른 파라미터면 오류)은 10장 답변에 있어요. (→ [notes.md 「상황 1」](notes.md#상황-1-같은-사용자가-두-번-클릭), [10장 답변 4번](../Ch10/answers.md#4-알림을-정확히-한-번-보낼-수-있나요-이벤트-id와-멱등성-키로-중복을-어떻게-줄이나요))

여기서는 예약 API에 맞춰 **"재고 차감 + 키 저장을 한 트랜잭션으로"** 묶는 구현을 보여 줘요.

```python
import sqlite3, json, hashlib

db = sqlite3.connect(":memory:", isolation_level=None)
db.executescript("""
CREATE TABLE inventory (room_type_id INT PRIMARY KEY, total INT, reserved INT);
CREATE TABLE reservation (reservation_id TEXT PRIMARY KEY,   -- 멱등 키 = 유일성 제약
                          room_type_id INT, room_count INT, request_hash TEXT, response TEXT);
INSERT INTO inventory VALUES (1001, 10, 0);
""")

def post_reservation(reservation_id, body):
    h = hashlib.sha256(json.dumps(body, sort_keys=True).encode()).hexdigest()
    db.execute("BEGIN IMMEDIATE")
    row = db.execute("SELECT request_hash, response FROM reservation WHERE reservation_id = ?",
                     (reservation_id,)).fetchone()
    if row:                                          # 같은 키로 다시 온 요청
        db.execute("ROLLBACK")
        if row[0] != h:
            return 422, {"error": "같은 키에 다른 요청 본문"}
        return 200, json.loads(row[1])               # 에러 대신 첫 응답을 그대로
    cur = db.execute("UPDATE inventory SET reserved = reserved + ? "
                     "WHERE room_type_id = ? AND reserved + ? <= total",
                     (body["roomCount"], body["roomTypeID"], body["roomCount"]))
    if cur.rowcount != 1:
        db.execute("ROLLBACK")
        return 409, {"error": "객실 부족"}
    resp = {"reservationID": reservation_id, "status": "PENDING"}
    db.execute("INSERT INTO reservation VALUES (?, ?, ?, ?, ?)",
               (reservation_id, body["roomTypeID"], body["roomCount"], h, json.dumps(resp)))
    db.execute("COMMIT")                             # 재고 차감과 키 저장을 한 트랜잭션으로
    return 201, resp

body = {"roomTypeID": 1001, "roomCount": 3}
print("1차 제출      :", post_reservation("13422445", body))
print("더블 클릭     :", post_reservation("13422445", body))
print("본문 바꿔 재사용:", post_reservation("13422445", {"roomTypeID": 1001, "roomCount": 5}))
print("재고 reserved :", db.execute("SELECT reserved FROM inventory").fetchone()[0])
print("예약 행 수    :", db.execute("SELECT COUNT(*) FROM reservation").fetchone()[0])
```

실행 결과:
```
1차 제출      : (201, {'reservationID': '13422445', 'status': 'PENDING'})
더블 클릭     : (200, {'reservationID': '13422445', 'status': 'PENDING'})
본문 바꿔 재사용: (422, {'error': '같은 키에 다른 요청 본문'})
재고 reserved : 3
예약 행 수    : 1
```

**설계 포인트**

| 항목 | 내용 |
|---|---|
| **키와 결과를 같은 트랜잭션에** | 재고만 줄고 키 저장이 실패하면(또는 반대) 재시도 때 두 번 차감돼요. 같은 DB, 같은 트랜잭션이어야 해요 |
| **두 번째 요청에는 첫 응답을** | 사용자는 "이미 처리됨" 에러보다 **예약 확인 화면**을 다시 보는 게 좋아요. 네트워크가 끊겨 응답을 못 받은 클라이언트도 재시도로 결과를 알 수 있어요 |
| **본문이 다르면 거절** | 같은 키에 다른 내용이면 버그예요. IETF 초안은 이때 **422**, 첫 요청이 **아직 처리 중**이면 **409**를 권해요 |
| **동시에 두 번 오면?** | 예제의 SELECT 확인은 편의일 뿐이에요. 두 요청이 동시에 "없음"을 보더라도 `reservation_id` **PRIMARY KEY/UNIQUE**가 두 번째 INSERT를 막고, 그 트랜잭션의 재고 차감도 함께 롤백돼요. 최종 방어선은 **제약 조건**이에요 |
| **키는 누가 만드나요?** | 사이트 흐름처럼 **예약 주문 페이지를 보여 줄 때 서버가** 만들어 내려 주면, 사용자가 몇 번을 눌러도 같은 키가 와요. 클라이언트가 만든다면 Stripe 권고처럼 UUID v4처럼 충분히 무작위인 값을 써요 (→ [7장 답변 8번](../Ch7/answers.md#8-uuid-v4-uuid-v7-ulid는-어떻게-다른가요)) |

(출처: [Stripe: Idempotent requests](https://docs.stripe.com/api/idempotent_requests), [IETF draft: The Idempotency-Key HTTP Header Field](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/), [Stripe 블로그: Designing robust and predictable APIs with idempotency](https://stripe.com/blog/idempotency))

---

## 7. 10% 초과 예약은 어떻게 계산하나요? 몇 개를 더 팔아야 이익인지 숫자로 정할 수 있나요?

요구사항의 10% 초과 예약과 `total_reserved + n <= 110% × total_inventory` 조건은 notes에 있어요. (→ [notes.md 「면접관과의 질의응답」](notes.md#면접관과의-질의응답), [「개선된 데이터 모델」](notes.md#개선된-데이터-모델-improved-data-model))

```python
from math import comb, floor

# 1) 110% 한도는 객실 유형마다 내림(floor)으로 정해요
for total in [100, 30, 7, 3]:
    limit = total * 11 // 10                     # 정수 연산: floor(total × 1.1)
    print(f"total_inventory={total:3} → 판매 한도 {limit:3} (초과분 {limit - total})")

# 2) 몇 개를 더 팔아야 이익일까? 손님이 독립적으로 p 확률로 나타난다고 가정(이항분포)
ROOMS, P_SHOW = 100, 0.92                        # 노쇼율 8% 가정
EMPTY_COST, WALK_COST = 100, 300                 # 빈 방 손실 100, 손님을 다른 호텔로 보내는(walk) 비용 300

def pmf(n, k, p): return comb(n, k) * p**k * (1 - p)**(n - k)

def expected(booked):
    empty = walk = 0.0
    for shows in range(booked + 1):
        pr = pmf(booked, shows, P_SHOW)
        empty += pr * max(ROOMS - shows, 0)
        walk  += pr * max(shows - ROOMS, 0)
    return empty, walk, empty * EMPTY_COST + walk * WALK_COST

print("\n판매 수 | 기대 빈 방 | 기대 walk 손님 | 기대 비용 | walk 1명 이상 확률")
best = None
for booked in [100, 104, 106, 107, 108, 110]:
    e, w, cost = expected(booked)
    p_walk = sum(pmf(booked, s, P_SHOW) for s in range(ROOMS + 1, booked + 1))
    print(f"{booked:6} | {e:9.2f} | {w:13.2f} | {cost:8.1f} | {p_walk:6.1%}")
best = min(range(100, 121), key=lambda b: expected(b)[2])
print(f"\n100~120 중 기대 비용이 가장 작은 판매 수: {best}")
print(f"임계 비율 = walk / (walk + 빈 방) = {WALK_COST / (WALK_COST + EMPTY_COST):.2f}")
```

실행 결과:
```
total_inventory=100 → 판매 한도 110 (초과분 10)
total_inventory= 30 → 판매 한도  33 (초과분 3)
total_inventory=  7 → 판매 한도   7 (초과분 0)
total_inventory=  3 → 판매 한도   3 (초과분 0)

판매 수 | 기대 빈 방 | 기대 walk 손님 | 기대 비용 | walk 1명 이상 확률
   100 |      8.00 |          0.00 |    800.0 |   0.0%
   104 |      4.36 |          0.04 |    447.9 |   2.9%
   106 |      2.72 |          0.24 |    345.1 |  14.0%
   107 |      2.03 |          0.47 |    344.0 |  23.9%
   108 |      1.45 |          0.81 |    388.0 |  35.9%
   110 |      0.65 |          1.85 |    618.5 |  61.5%

100~120 중 기대 비용이 가장 작은 판매 수: 107
임계 비율 = walk / (walk + 빈 방) = 0.75
```

**1) 한도 계산에서 알아둘 점**
- **객실 수가 적은 유형은 초과 예약이 0이에요.** 7실짜리 스위트는 7 × 1.1 = 7.7이라 내림하면 7이에요. "10%"는 큰 객실 유형에서만 의미가 있어요.
- 반올림/내림 규칙을 정해 **정수 한도를 칼럼으로 저장**하거나 `× 11 / 10`처럼 정수로 계산하면, 언어마다 다른 부동소수점 처리나 DB의 `1.1` 타입 변환을 신경 쓰지 않아도 돼요.

**2) 왜 하필 10%? 비용으로 정해요**

호텔 수익 관리(revenue management)에서는 초과 예약 수를 두 비용의 저울질로 정해요.
- **빈 방 비용:** 손님이 안 와서 못 판 방의 손실
- **워크(walk) 비용:** 방이 모자라 예약 손님을 **다른 호텔로 보내는** 비용(대체 숙소비, 교통비, 보상, 평판)

코넬 대학 Sheryl Kimes의 설명은 `워크 비용 ÷ (워크 비용 + 빈 방 비용)`을 **임계 비율**로 두고, "노쇼가 n명 이상일 확률"이 이 비율 이상인 가장 큰 n만큼 초과 예약하라는 거예요. 위 예제는 같은 생각을 이항분포로 계산했어요. 노쇼율 8%, 워크 비용이 빈 방의 3배라면 **107개(7%)**가 기대 비용이 가장 작고, 110개를 팔면 오히려 비용이 커져요. 즉 **고정 10%보다 날짜·객실 유형별 노쇼율로 한도를 정하는 게** 맞아요.

> 💡 보충: 이 장의 요구사항은 **예약할 때 전액 결제**예요. 노쇼 손님이 돈을 이미 냈다면 빈 방 손실이 작아서 초과 예약의 이득도 줄어요. 이때는 노쇼보다 **무료 취소(환불)**가 초과 예약의 주된 이유가 돼요. 면접에서 "환불 정책에 따라 초과 예약 비율이 달라진다"고 짚으면 좋아요.

> 💡 보충: 위 이항분포 모델은 손님들이 **서로 독립적으로** 나타난다고 가정해요. 단체 예약이나 항공편 결항처럼 여러 손님이 함께 안 오는 경우가 있으면 분산이 커져서 더 보수적으로 잡아야 해요. 또 Kimes도 지적하듯 여러 박 투숙은 날짜 사이에 영향을 주기 때문에, 실제 시스템은 이보다 복잡한 모델을 써요.

(출처: [eCornell: The Cheapest and Best Approach to Overbooking (Sheryl Kimes)](https://ecornell-impact.cornell.edu/the-cheapest-and-best-approach-to-overbooking/))

---

## 8. 결제하는 동안 객실을 잠시 잡아 두는 "홀드"는 어떻게 구현하나요? 결제를 안 하고 떠나면 재고는 어떻게 돌려받나요?

notes의 예약 상태 기계에서 **Pending(결제 대기)**이 바로 홀드 상태예요. (→ [notes.md 「데이터 모델」](notes.md#데이터-모델-data-model)) 사이트는 "결제가 성공하면 예약 상태를 갱신한다"까지만 말하고, **결제를 끝내지 않은 Pending을 언제 풀지**는 다루지 않아요.

**설계:** 예약을 만들 때 재고를 **먼저 차감**하고(Pending), `expires_at`을 둬요. 결제가 그 전에 오면 Paid, 아니면 만료 작업이 Canceled로 바꾸고 재고를 돌려줘요.

```python
import sqlite3

HOLD_SECONDS = 600                                    # 결제까지 10분 유지
db = sqlite3.connect(":memory:", isolation_level=None)
db.executescript("""
CREATE TABLE inventory (room_type_id INT PRIMARY KEY, total INT, reserved INT);
CREATE TABLE reservation (id TEXT PRIMARY KEY, room_type_id INT, n INT,
                          status TEXT, expires_at INT);
INSERT INTO inventory VALUES (1001, 2, 0);
""")

def hold(rid, n, now):                                # Pending 생성 = 재고를 미리 잡음
    db.execute("BEGIN IMMEDIATE")
    cur = db.execute("UPDATE inventory SET reserved = reserved + ? "
                     "WHERE room_type_id = 1001 AND reserved + ? <= total", (n, n))
    if cur.rowcount != 1:
        db.execute("ROLLBACK"); return f"{rid}: 객실 부족"
    db.execute("INSERT INTO reservation VALUES (?, 1001, ?, 'PENDING', ?)",
               (rid, n, now + HOLD_SECONDS))
    db.execute("COMMIT"); return f"{rid}: 홀드 (만료 t={now + HOLD_SECONDS})"

def pay(rid, now):                                    # 만료 전이고 아직 PENDING일 때만 확정
    cur = db.execute("UPDATE reservation SET status = 'PAID' "
                     "WHERE id = ? AND status = 'PENDING' AND expires_at > ?", (rid, now))
    return f"{rid}: {'결제 확정' if cur.rowcount else '거절(이미 만료/처리됨) → 결제 취소·환불'}"

def sweep(now):                                       # 주기적으로 도는 만료 처리 작업
    released = 0
    for rid, n in db.execute("SELECT id, n FROM reservation "
                             "WHERE status = 'PENDING' AND expires_at <= ?", (now,)).fetchall():
        db.execute("BEGIN IMMEDIATE")
        cur = db.execute("UPDATE reservation SET status = 'CANCELED' "
                         "WHERE id = ? AND status = 'PENDING'", (rid,))   # 결제와 경쟁해도 한쪽만 이김
        if cur.rowcount:
            db.execute("UPDATE inventory SET reserved = reserved - ? WHERE room_type_id = 1001", (n,))
            released += n
        db.execute("COMMIT")
    return f"t={now} 만료 처리: {released}개 반환"

def stock(): return db.execute("SELECT reserved, total FROM inventory").fetchone()

print(hold("A", 1, now=0), stock())
print(hold("B", 1, now=60), stock())
print(hold("C", 1, now=120), stock())
print(pay("A", now=300), stock())
print(sweep(now=700), stock())                        # B는 결제 안 하고 10분 지남
print(pay("B", now=710), stock())                     # 늦게 온 결제는 거절
print(hold("C", 1, now=720), stock())
```

실행 결과:
```
A: 홀드 (만료 t=600) (1, 2)
B: 홀드 (만료 t=660) (2, 2)
C: 객실 부족 (2, 2)
A: 결제 확정 (2, 2)
t=700 만료 처리: 1개 반환 (1, 2)
B: 거절(이미 만료/처리됨) → 결제 취소·환불 (1, 2)
C: 홀드 (만료 t=1320) (2, 2)
```

**핵심은 "결제 확정"과 "만료 처리"의 경쟁을 상태 조건으로 푸는 것**이에요. 둘 다 `WHERE status = 'PENDING'`인 UPDATE라서 **한쪽만 1행을 바꾸고** 다른 쪽은 0행이 돼요. B처럼 만료 뒤에 도착한 결제는 확정하지 않고 **결제를 취소·환불**해요. (→ 9번)

| 선택지 | 방법 | 장단점 |
|---|---|---|
| **차감 + 만료 작업** (예제) | Pending도 `total_reserved`에 포함. 주기 작업이 만료분 반환 | 재고 확인이 단순해요. 만료 작업이 늦으면 그만큼 재고가 묶여요 |
| **조회 시 계산** | `가용 = total - 확정 - (만료 안 된 홀드)` | 만료 작업이 필요 없지만 재고 확인 쿼리가 무거워지고 동시성 제어가 어려워져요 |
| **Redis 키 TTL** | 홀드를 `SET hold:{id} ... EX 600`으로 | 화면의 남은 시간 표시에는 편하지만 Redis가 만료돼도 **DB 재고는 자동으로 안 돌아와요.** 진실은 DB에 둬요 (→ 13번) |

> 💡 보충: 홀드 시간은 **결제에 걸리는 시간 + 여유**로 정해요. 너무 길면 인기 날짜에 "잡아만 두고 안 사는" 재고가 많아지고, 너무 짧으면 카드 인증(3-D Secure) 중에 만료돼요. 만료 처리는 Ch19의 **지연 메시지**로 "10분 뒤 이 예약 확인" 이벤트를 예약해 두는 방법도 있어요. (→ [19장 notes 「지연 메시지와 예약 메시지」](../Ch19/notes.md#지연-메시지와-예약-메시지-delayed-messages--scheduled-messages))

---

## 9. 결제는 예약 흐름의 어디에 넣나요? 결제는 됐는데 예약 확정이 실패하면 어떻게 하나요?

사이트 설계에서 결제 서비스는 "결제를 처리하고 성공하면 예약 상태를 갱신"해요. (→ [notes.md 「개략적 설계」](notes.md#개략적-설계-high-level-design)) PSP 연동, 대사, 결제 멱등성 자체는 26장 주제라서 여기서는 **예약과 맞물리는 부분**만 정리해요. (→ [26장 notes 「PSP 연동」](../Ch26/notes.md#psp-연동-psp-integration))

**권장 순서**

```
① 재고 차감 + 예약 Pending 생성 (한 트랜잭션, 짧게)        ← 8번
② PSP에 결제 요청 (멱등 키 = reservation_id)              ← 잠금 밖에서
③ PSP 응답/웹훅 수신 → 예약 Paid (WHERE status='PENDING')
④ 실패·만료 → 예약 Canceled + 재고 반환
```

- **재고를 먼저 잡고 결제해요.** 결제부터 받으면 "돈은 냈는데 방이 없는" 상황이 훨씬 자주 생겨요.
- **PSP 호출에도 멱등 키를 써요.** 타임아웃 후 재시도해도 두 번 청구되지 않게, 예약 ID를 PSP 멱등 키로 넘겨요. (→ 6번)
- **승인과 매입을 나눌 수 있어요.** Stripe는 `capture_method=manual`로 **승인(authorize)만** 해 두고 나중에 매입(capture)할 수 있어요. 문서에 따르면 온라인 카드 승인은 보통 **7일** 유효해요. "승인 → 예약 확정 → 매입" 순서로 하면, 확정이 실패했을 때 **승인 취소**로 끝나요. 실제 청구(매입)가 일어나지 않았으니 환불 절차가 필요 없어요.

**"결제는 됐는데 확정 실패"의 처리**

| 원인 | 처리 |
|---|---|
| 일시적 오류(DB 타임아웃 등) | 확정 단계를 **재시도**해요. `WHERE status='PENDING'` 조건이라 여러 번 실행해도 안전해요 |
| 홀드가 이미 만료됨 | 재고가 남아 있으면 다시 잡아서 확정하고, 없으면 **환불(또는 승인 취소)**해요. 이게 사가의 **보상 트랜잭션**이에요 (→ 10번) |
| 웹훅이 안 옴 / 늦게 옴 | Stripe는 웹훅을 라이브 모드에서 **최대 3일** 동안 재시도하고, **중복 전달**될 수 있으며 **순서도 보장하지 않아요.** 이벤트 ID로 중복을 거르고, 주기적으로 PSP 상태를 조회해 맞춰요 |
| 그래도 어긋난 건 | 매일 PSP 정산 파일과 예약 DB를 비교하는 **대사(reconciliation)**로 찾아요 (→ [26장 notes 「대사」](../Ch26/notes.md#대사-reconciliation)) |

> 💡 보충: 카드 번호는 우리 서버를 거치지 않게 PSP가 제공하는 결제 페이지나 위젯으로 받는 게 보통이에요. 그래야 카드 데이터 보안 규정(PCI DSS)의 부담이 줄어요. (→ [26장 notes 「PSP 호스팅 결제 페이지」](../Ch26/notes.md#psp-호스팅-결제-페이지-hosted-payment-page))

(출처: [Stripe: Place a hold on a payment method](https://docs.stripe.com/payments/place-a-hold-on-a-payment-method), [Stripe: Webhooks](https://docs.stripe.com/webhooks))

---

## 10. 사가(Saga)는 예약 흐름에서 구체적으로 어떻게 동작하나요? 오케스트레이션과 코레오그래피는 무엇이 다른가요?

사가의 정의, 보상 트랜잭션, 두 진행 방식의 이름은 notes 보충에 있어요. (→ [notes.md 「서비스 간 데이터 일관성」](notes.md#서비스-간-데이터-일관성-data-consistency-among-services)) 지갑 송금에 적용한 사례는 27장에 있어요. (→ [27장 notes 「Saga 방식의 분산 트랜잭션」](../Ch27/notes.md#saga-방식의-분산-트랜잭션-distributed-transaction-using-saga))

재고·예약·결제가 **각자 DB를 가진** 순수 마이크로서비스라고 보고, 오케스트레이터가 단계를 실행해요.

```python
# 서비스마다 DB가 따로 있다고 보고, 오케스트레이터가 단계와 보상 단계를 실행해요.
class Inventory:
    def __init__(self): self.reserved, self.total = 0, 1
    def hold(self, rid):
        if self.reserved + 1 > self.total: raise RuntimeError("객실 부족")
        self.reserved += 1
    def release(self, rid): self.reserved -= 1        # 보상: 재고 반환

class Reservation:
    def __init__(self): self.rows = {}
    def create(self, rid): self.rows[rid] = "PENDING"
    def cancel(self, rid): self.rows[rid] = "CANCELED" # 보상: 지우지 않고 상태로 남김
    def confirm(self, rid): self.rows[rid] = "PAID"

class Payment:
    def __init__(self, fail): self.fail, self.charged = fail, []
    def charge(self, rid):
        if self.fail: raise RuntimeError("카드 거절")
        self.charged.append(rid)
    def refund(self, rid): self.charged.remove(rid)

def book(rid, inv, res, pay, log):
    steps = [  # (이름, 실행, 보상)
        ("재고 확보", inv.hold,   inv.release),
        ("예약 생성", res.create, res.cancel),
        ("결제",     pay.charge, pay.refund),
        ("예약 확정", res.confirm, None),
    ]
    done = []
    for name, do, undo in steps:
        try:
            do(rid); log.append(f"  ✓ {name}"); done.append((name, undo))
        except RuntimeError as e:
            log.append(f"  ✗ {name} 실패: {e} → 보상 시작")
            for prev, comp in reversed(done):          # 성공한 단계를 역순으로 되돌림
                if comp: comp(rid); log.append(f"  ↺ {prev} 보상")
            return "실패"
    return "성공"

for fail in (False, True):
    inv, res, pay, log = Inventory(), Reservation(), Payment(fail), []
    r = book("R1", inv, res, pay, log)
    print(f"[결제 {'실패' if fail else '성공'} 시나리오] 결과={r}")
    print("\n".join(log))
    print(f"  최종: 재고 reserved={inv.reserved}, 예약={res.rows}, 결제={pay.charged}")
```

실행 결과:
```
[결제 성공 시나리오] 결과=성공
  ✓ 재고 확보
  ✓ 예약 생성
  ✓ 결제
  ✓ 예약 확정
  최종: 재고 reserved=1, 예약={'R1': 'PAID'}, 결제=['R1']
[결제 실패 시나리오] 결과=실패
  ✓ 재고 확보
  ✓ 예약 생성
  ✗ 결제 실패: 카드 거절 → 보상 시작
  ↺ 예약 생성 보상
  ↺ 재고 확보 보상
  최종: 재고 reserved=0, 예약={'R1': 'CANCELED'}, 결제=[]
```

**두 진행 방식 비교**

| | 오케스트레이션 (Orchestration) | 코레오그래피 (Choreography) |
|---|---|---|
| 방식 | 중앙 조율자가 "이제 재고 잡아", "이제 결제해"라고 **명령** | 각 서비스가 "재고 잡힘" 같은 **이벤트를 발행**하고, 다른 서비스가 듣고 다음 단계 실행 |
| 흐름 파악 | 조율자 코드 한 곳에 흐름이 다 보여요 | 흐름이 여러 서비스에 흩어져 있어 추적이 어려워요 |
| 결합도 | 조율자가 모든 참여자를 알아요 | 서비스끼리 이벤트로만 연결돼 느슨해요 |
| 잘 맞는 경우 | 단계가 많고 보상 순서가 중요할 때 (예약처럼) | 단계가 2~3개로 단순할 때 |

**사가에서 꼭 알아야 할 점**
- **격리(ACID의 I)가 없어요.** microservices.io는 이를 사가의 대표적인 단점으로 꼽고, 설계 기법("대응책")으로 보완하라고 해요. 예약의 **Pending 상태**가 그런 장치예요. "아직 확정 아님"을 표시해 두면 다른 기능(예: 확정 메일 발송)이 중간 상태를 확정으로 오해하지 않아요.
- **보상은 "삭제"가 아니라 "되돌리는 새 작업"이에요.** 예제에서 예약 행을 지우지 않고 `CANCELED`로 남긴 것처럼, 기록을 남겨야 추적과 환불 처리가 돼요.
- **보상도 실패할 수 있어요.** 보상 단계는 **멱등하게** 만들고 성공할 때까지 재시도해요.
- **되돌리기 어려운 단계는 뒤로 보내요.** 결제 매입이나 확정 메일처럼 취소 비용이 큰 단계를 마지막에 두면 보상할 일이 줄어요.
- **"DB 갱신 + 이벤트 발행"도 원자적이어야 해요.** 각 서비스는 트랜잭셔널 아웃박스로 로컬 트랜잭션과 메시지 발행을 묶어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))

> 💡 보충: 사가라는 이름은 Garcia-Molina와 Salem의 1987년 논문 "Sagas"에서 나왔어요. 원래는 마이크로서비스가 아니라 **한 DB 안의 오래 걸리는 트랜잭션(long-lived transaction)**이 잠금을 오래 쥐는 문제를 풀려고, 짧은 트랜잭션 여러 개와 보상 트랜잭션으로 나누자는 제안이었어요.

(출처: [microservices.io: Saga pattern](https://microservices.io/patterns/data/saga.html), [Garcia-Molina & Salem, "Sagas" (1987)](https://www.cs.cornell.edu/andru/cs711/2002fa/reading/sagas.pdf))

---

## 11. 2단계 커밋(2PC)은 왜 마이크로서비스에서 잘 쓰지 않나요? 실제 DB의 XA 지원은 어떤가요?

2PC의 두 단계와 "코디네이터가 준비 단계 뒤에 죽으면 참여자가 잠금을 쥔 채 무한정 대기"한다는 약점은 notes 보충에 있어요. (→ [notes.md 「서비스 간 데이터 일관성」](notes.md#서비스-간-데이터-일관성-data-consistency-among-services), [27장 notes 「2단계 커밋 (2PC)」](../Ch27/notes.md#2단계-커밋-2pc))

**실제 DB는 2PC를 지원해요.** 하지만 문서부터 조심하라고 해요.

| DB | 지원 | 문서의 주의 |
|---|---|---|
| **MySQL** | InnoDB에서 **XA 트랜잭션** 지원 (X/Open XA 규격 기반) | 별도 "XA 제약 사항" 절이 있을 만큼 제약이 있어요 |
| **PostgreSQL** | `PREPARE TRANSACTION` | "**애플리케이션이 쓰라고 만든 기능이 아니다.** 트랜잭션 매니저를 직접 만드는 게 아니라면 쓰지 말라." 준비된 트랜잭션은 **잠금을 계속 쥐고**, 오래 두면 VACUUM을 방해해 극단적으로는 트랜잭션 ID 고갈 방지를 위해 DB가 멈출 수도 있다고 경고해요 |

**마이크로서비스에서 안 쓰는 이유**
1. **참여자가 모두 2PC를 지원해야 해요.** 이 장의 결제 서비스는 결국 **외부 PSP(카드사·Stripe)**를 불러요. PSP의 HTTP API는 우리 XA 트랜잭션에 참여하지 않아요. 메시지 브로커나 많은 NoSQL도 마찬가지예요. microservices.io도 "많은 최신 NoSQL DB는 분산 트랜잭션을 지원하지 않는다"고 적어요.
2. **가용성이 곱해져요.** 모든 참여자와 코디네이터가 살아 있어야 커밋되니, 한 서비스 장애가 예약 전체를 막아요. (→ [2장 답변 8번](../Ch2/answers.md#8-여러-컴포넌트를-직렬이나-병렬로-연결하면-전체-가용성은-어떻게-계산하나요))
3. **잠금이 네트워크 왕복 동안 유지돼요.** 준비 단계부터 커밋까지 재고 행이 잠겨 있어서, 경합이 있는 인기 날짜에서 처리량이 크게 떨어져요. (→ 14번)
4. **서비스 독립성이 깨져요.** 서비스끼리 같은 트랜잭션 매니저에 묶이면 따로 배포·확장한다는 마이크로서비스의 목적과 어긋나요.

그래서 서비스 경계를 넘는 일은 **사가(→ 10번)**나 27장의 **TC/C**로 풀고, 강한 일관성이 꼭 필요한 데이터는 **같은 서비스·같은 DB 안에** 둬요(→ 12번). 이 장의 결론과 같아요.

(출처: [MySQL: XA Transactions](https://dev.mysql.com/doc/refman/8.0/en/xa.html), [PostgreSQL: PREPARE TRANSACTION](https://www.postgresql.org/docs/current/sql-prepare-transaction.html), [microservices.io: Database per service](https://microservices.io/patterns/data/database-per-service.html))

---

## 12. 서비스마다 DB를 꼭 따로 둬야 하나요? 이 장의 "예약 + 재고를 한 서비스에" 선택은 타협인가요?

사이트의 하이브리드 설계(예약 API와 재고 API를 같은 예약 서비스에)와 면접관의 지적은 notes에 있어요. (→ [notes.md 「서비스 간 데이터 일관성」](notes.md#서비스-간-데이터-일관성-data-consistency-among-services))

**"DB를 따로"의 정확한 뜻:** microservices.io의 Database per service 패턴은 **DB 서버를 꼭 따로 띄우라는 게 아니에요.** 데이터를 **다른 서비스가 직접 못 건드리게** 하라는 거예요. 방법은 세 가지예요.

| 방법 | 내용 | 비용 |
|---|---|---|
| 서비스별 전용 테이블 | 같은 DB, 테이블 소유권만 나눔 | 가장 낮음 |
| 서비스별 스키마 | 같은 서버, 스키마로 분리 | 낮음. 소유권이 더 분명해요 |
| 서비스별 DB 서버 | 완전 분리 | 높음. 처리량이 아주 큰 서비스에만 |

**장단점 (같은 문서 기준)**

| 장점 | 단점 |
|---|---|
| 서비스 간 **느슨한 결합.** 한 서비스의 스키마 변경이 다른 서비스에 영향을 주지 않아요 | 여러 서비스에 걸친 **트랜잭션 구현이 어려워요** (→ 10번, 11번) |
| 서비스마다 **맞는 DB를 고를 수 있어요** (검색은 Elasticsearch 등, → 15번) | 여러 DB에 걸친 **조인 쿼리**가 어려워요 |

**이 장의 선택은 타협이 아니라 경계를 잘 그은 거예요.** "예약 수 ≤ 재고 × 1.1"은 **예약과 재고를 함께 봐야 지킬 수 있는 규칙(불변식, invariant)**이에요. 이런 규칙을 지키는 데이터는 **한 서비스 안에 두는 것**이 서비스를 나누는 원칙에 오히려 맞아요. 서비스를 나누는 기준은 "테이블마다 하나"가 아니라 "**함께 일관돼야 하는 데이터 묶음**마다 하나"예요.

- **결제를 분리한 건 자연스러워요.** 어차피 외부 PSP가 끼어 있어서 같은 트랜잭션으로 묶을 수 없어요. (→ 9번)
- **요금 서비스는 점유율이 필요해요.** notes처럼 요금이 호텔이 얼마나 찼는지에 따라 달라진다면, 재고 DB를 직접 읽지 말고 **CDC나 이벤트로 받은 사본**을 써요. (→ 15번의 CQRS)
- **공유 DB가 무조건 나쁜 것도 아니에요.** microservices.io에도 Shared database가 별도 패턴으로 있어요. 익숙한 **ACID 트랜잭션으로 일관성을 지킬 수 있고** DB 하나라 운영이 단순하다는 장점이 있지만, 스키마를 바꿀 때 다른 서비스 팀과 조율해야 하는 **개발 시점 결합**과, 한 서비스의 긴 트랜잭션이 잠금을 쥐면 다른 서비스까지 막히는 **실행 시점 결합**이라는 대가가 있어요.

(출처: [microservices.io: Database per service](https://microservices.io/patterns/data/database-per-service.html), [microservices.io: Shared database](https://microservices.io/patterns/data/shared-database.html))

---

## 13. 재고를 Redis에 캐시하면 일관성은 어떻게 되나요? 아예 Redis에서 재고를 차감하면 안 되나요?

사이트 설계(조회는 Redis, 갱신은 DB, CDC로 비동기 반영, 최종 검증은 DB)와 Debezium 동작은 notes에 있어요. (→ [notes.md 「재고 데이터 캐시」](notes.md#재고-데이터-캐시)) DB와 캐시를 함께 갱신할 때의 일반적인 문제는 1장 답변에 있어요. (→ [1장 답변 6번](../Ch1/answers.md#6-저장소-원본을-갱신하는-연산과-캐시를-갱신하는-연산이-단일-트랜잭션으로-처리되어야-한다는-무슨-뜻인가요))

**캐시로만 쓸 때 (사이트 설계): 안전해요.** 캐시가 틀려도 결과는 두 가지뿐이에요.
- 캐시는 "있음", DB는 "없음" → 예약 단계에서 DB가 거절해요. 사용자 경험만 조금 나빠요.
- 캐시는 "없음", DB는 "있음" → 팔 수 있는 방을 못 팔아요. CDC 지연이 짧으면 금방 풀려요.

초과 판매는 생기지 않아요. **정확성은 DB, 속도는 캐시**로 역할이 나뉘어 있기 때문이에요.

**Redis를 재고의 원본으로 쓰면 (차감까지 Redis에서)**

Lua 스크립트로 "확인 후 차감"을 원자적으로 할 수 있어요. Redis는 스크립트 실행 중 **다른 모든 작업을 막아서** 스크립트가 원자적으로 실행된다고 보장해요. (원리는 → [4장 답변 7번](../Ch4/answers.md#7-분산-환경에서-경쟁-조건은-왜-생기고-redisincr-lua-스크립트-정렬-집합로-어떻게-막나요))

```lua
-- KEYS: 예약할 날짜들의 재고 키, ARGV[1]: 객실 수
for i, k in ipairs(KEYS) do
  if tonumber(redis.call('GET', k) or '0') < tonumber(ARGV[1]) then return 0 end
end
for i, k in ipairs(KEYS) do redis.call('DECRBY', k, ARGV[1]) end
return 1
```

빠르지만 예약 시스템의 원본으로 쓰기에는 문제가 있어요.

| 문제 | 내용 |
|---|---|
| **확인된 쓰기가 사라질 수 있어요** | Redis 복제는 기본적으로 **비동기**예요. 문서는 `WAIT`를 써도 "Redis를 강한 일관성의 CP 시스템으로 만들어 주지는 않으며, 장애 조치 때 확인된 쓰기가 사라질 수 있다"고 해요. 차감이 사라지면 그만큼 **초과 판매**돼요 |
| **예약 기록과 원자적으로 묶이지 않아요** | 재고는 Redis, 예약 행은 DB라면 둘 중 하나만 성공하는 이중 쓰기 문제가 다시 생겨요 |
| **여러 날짜 키는 같은 슬롯이어야 해요** | Redis Cluster에서 다중 키 작업은 모든 키가 **같은 해시 슬롯**에 있어야 해요. `inv:{211:1001}:2021-06-01`처럼 **해시 태그**로 묶어야 해요 |

> 💡 보충: 티켓 오픈처럼 순간 트래픽이 아주 큰 서비스에서는 Redis를 **원본이 아니라 "입장권 발급기"**로 쓰기도 해요. Redis에서 먼저 차감에 성공한 요청만 DB 트랜잭션으로 보내고, 최종 확정은 DB가 해요. Redis 숫자가 조금 틀려도 DB가 막으니 정확성은 유지되고, DB로 가는 요청 수는 크게 줄어요. (→ 14번)

(출처: [Redis: Scripting with Lua](https://redis.io/docs/latest/develop/programmability/eval-intro/), [Redis: Replication](https://redis.io/docs/latest/operate/oss_and_stack/management/replication/), [Redis Cluster specification (hash tags)](https://redis.io/docs/latest/operate/oss_and_stack/reference/cluster-spec/))

---

## 14. 인기 호텔이나 성수기 날짜에 예약이 몰리면(핫스팟) 어떻게 버티나요? 샤딩으로 해결되나요?

hotel_id 샤딩과 "인기 호텔은 한 샤드에 몰리는 핫스팟이 될 수 있다"는 보충은 notes에 있어요. (→ [notes.md 「데이터베이스 샤딩」](notes.md#데이터베이스-샤딩))

**샤딩으로는 안 풀려요.** 같은 호텔·같은 객실 유형·같은 날짜는 **DB의 행 하나**예요. 샤드를 아무리 늘려도 그 행은 한 샤드에만 있고, 그 행을 바꾸는 트랜잭션은 **한 번에 하나씩** 처리돼요.

**행 하나의 처리량 한계 (어림셈):** 행 잠금을 쥐는 시간이 트랜잭션당 5 ms면, 그 행은 초당 최대 약 1 ÷ 0.005 = **200건**만 갱신할 수 있어요. 결제 API 호출처럼 잠금 안에서 100 ms를 쓰면 **초당 10건**으로 떨어져요. 그래서 잠금 시간을 줄이는 게 첫 번째 대책이에요.

| 대책 | 방법 | 대가 |
|---|---|---|
| **트랜잭션을 짧게** | 조건부 UPDATE 한 문장으로 끝내고, 결제 같은 외부 호출은 밖으로 (→ 3번, 9번) | 거의 없음. 가장 먼저 할 일 |
| **읽기는 캐시로** | 상세 페이지 조회(예약의 100배)를 DB에 보내지 않아요 (→ 13번, [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요)) | 잠깐 낡은 재고 표시 |
| **대기실 (waiting room)** | 들어오는 사용자 수를 정해 두고 나머지는 **줄을 세워** 순서대로 입장시켜요. Cloudflare Waiting Room 같은 상용 제품이 있어요 | 사용자가 기다려야 해요. 공정성은 오히려 좋아져요 |
| **호텔별 요청 큐** | 예약 요청을 `hotel_id`로 파티셔닝한 큐에 넣고, 파티션마다 **한 소비자가 순서대로** 처리해요. 같은 행을 두고 다투는 일이 없어져요 (→ [19장 notes 「토픽, 파티션, 브로커」](../Ch19/notes.md#토픽-파티션-브로커-topics-partitions-and-brokers)) | 응답이 비동기가 돼요("처리 중" 화면). notes의 "몇 초 지연은 괜찮다" 요구사항과는 맞아요 |
| **재고 쪼개기** | 100실을 25실짜리 행 4개로 나누고, 요청을 무작위 행으로 보내요. 그 행이 비면 다른 행을 시도해요. 21장의 핫스팟 대책처럼 **키를 쪼개는** 방식이에요 (→ [21장 notes 「핫스팟 문제」](../Ch21/notes.md#핫스팟-문제-hotspot-issue)) | 남은 객실이 여러 행에 흩어져 "3실 한꺼번에" 같은 요청 처리와 110% 한도 계산이 복잡해져요 |
| **처리율 제한** | 봇이나 과도한 재시도를 막아요 (→ [4장 답변 11번](../Ch4/answers.md#11-제한-기준키은-사용자-id-ip-주소-api-키-중-무엇으로-정하나요)) | 정상 사용자가 걸리지 않게 기준을 잘 정해야 해요 |

> 💡 보충: 호텔 예약에서 진짜 극단적인 핫스팟은 드물어요. 한 호텔·한 날짜의 객실은 많아야 수백 개라서, **재고가 금방 동나면 경쟁도 끝나요.** 경쟁이 훨씬 심한 건 콘서트·한정판처럼 수만 명이 수천 개를 노리는 경우예요. 면접에서는 "호텔은 트랜잭션 단축과 캐시로 충분하고, 티켓 오픈 수준이면 대기실과 큐를 더한다"고 규모에 따라 나눠 말하면 좋아요.

(출처: [Cloudflare Waiting Room 문서](https://developers.cloudflare.com/waiting-room/))

---

## 15. 날짜·지역·가격으로 호텔을 찾는 검색은 예약과 왜 분리하나요? 검색 결과의 "예약 가능"은 얼마나 믿을 수 있나요?

사이트는 객실 검색 API를 "기술적으로 어렵지 않다"며 범위에서 뺐어요. (→ [notes.md 「API 설계」](notes.md#api-설계-api-design)) 하지만 실제 트래픽의 대부분은 검색이에요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation))

**분리하는 이유**

| | 검색 | 예약 |
|---|---|---|
| 질의 | "서울, 6/1~6/3, 2인, 10만~20만 원, 수영장, 평점순" | "호텔 211, 유형 1001, 이 날짜들 2실 차감" |
| 필요한 것 | 위치·텍스트·여러 조건 필터, 정렬, 빠른 응답 | **정확성(ACID)** |
| 맞는 저장소 | 검색 엔진(Elasticsearch 등) | 관계형 DB |
| 트래픽 | 예약의 수십~수백 배 | 적음 |

두 요구를 한 DB로 처리하면 검색 쿼리가 예약 DB를 괴롭혀요. 그래서 **CQRS** 방식으로 나눠요. microservices.io의 설명처럼, 원본 서비스가 발행하는 이벤트를 받아 **조회 전용 사본(view DB)**을 유지하고, 그 사본의 스키마와 저장소를 검색에 맞게 고르는 거예요.

**검색 인덱스에 무엇을 넣나요?**
- 호텔 정보(위치, 편의 시설, 평점): 거의 정적이라 쉬워요. 위치 검색 원리는 16장에 있어요. (→ [16장 notes](../Ch16/notes.md))
- **날짜별 가용 여부와 최저가:** 문서마다 "앞으로 N일 동안 날짜별 남은 객실 수·가격"을 넣어 두고, 재고 DB의 변경을 **CDC로 비동기 반영**해요. 사이트의 Redis 캐시와 같은 구조예요.

**"예약 가능"은 얼마나 믿을 수 있나요?** **힌트일 뿐이에요.** CDC 지연 동안은 이미 팔린 방이 "가능"으로 보일 수 있어요. 그래도 괜찮은 이유는 13번과 같아요. **최종 확인은 예약 시점에 DB가** 하니까요. 실무에서는 검색 결과에서 호텔을 클릭하면 상세 페이지에서 **재고 캐시나 DB로 한 번 더 확인**하고, 예약 버튼에서 최종 확인하는 **3단 확인**을 해요. 단계마다 더 정확하고 더 비싼 저장소를 쓰는 깔때기 구조예요.

> 💡 보충: Elasticsearch로 자동완성이나 검색어 처리를 하는 원리는 13장 답변에 있어요. (→ [13장 답변 5번](../Ch13/answers.md#5-elasticsearchlucene-같은-검색-엔진은-자동완성을-어떻게-구현하나요-fst는-트라이와-무엇이-다른가요))

(출처: [microservices.io: CQRS](https://microservices.io/patterns/data/cqrs.html))

---

## 16. 체크인·체크아웃 날짜와 시간대는 어떻게 저장하나요? 사이트의 `BETWEEN startDate AND endDate`는 맞나요?

사이트의 재고 확인·예약 SQL은 `date BETWEEN ${startDate} AND ${endDate}`예요. (→ [notes.md 「개선된 데이터 모델」](notes.md#개선된-데이터-모델-improved-data-model)) `BETWEEN`은 **양끝을 포함**해요. 그런데 사이트는 `endDate`가 **마지막 숙박일**인지 **체크아웃 날짜**인지 정의하지 않아요. 호텔에서 흔한 의미(체크아웃 날짜)로 읽으면 **하루를 더 잡아요.**

```python
from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo

check_in, check_out = date(2021, 4, 28), date(2021, 4, 30)   # 사이트 예시 요청
inclusive = [(check_in + timedelta(d)).isoformat() for d in range((check_out - check_in).days + 1)]
half_open = [(check_in + timedelta(d)).isoformat() for d in range((check_out - check_in).days)]
print("BETWEEN(양끝 포함):", inclusive, f"→ {len(inclusive)}박치 재고 차감")
print("[체크인, 체크아웃):", half_open, f"→ {len(half_open)}박")

# 취소 마감 "체크인 전날 18:00(호텔 현지 시각)"을 UTC로 바꿔 저장
hotel_tz = ZoneInfo("America/New_York")
for ci in [date(2021, 3, 14), date(2021, 3, 15)]:             # 2021-03-14 미국 서머타임 시작
    deadline_local = datetime.combine(ci - timedelta(days=1), time(18, 0), tzinfo=hotel_tz)
    print(f"체크인 {ci} → 마감 {deadline_local.isoformat()} = UTC {deadline_local.astimezone(ZoneInfo('UTC')):%Y-%m-%d %H:%M}")

# 같은 순간에 "오늘 날짜"는 호텔마다 달라요
now_utc = datetime(2021, 4, 27, 20, 0, tzinfo=ZoneInfo("UTC"))
for tz in ["Asia/Seoul", "Europe/London", "America/Los_Angeles"]:
    print(f"UTC {now_utc:%m-%d %H:%M} 일 때 {tz:20} 현지 날짜 = {now_utc.astimezone(ZoneInfo(tz)).date()}")
```

실행 결과:
```
BETWEEN(양끝 포함): ['2021-04-28', '2021-04-29', '2021-04-30'] → 3박치 재고 차감
[체크인, 체크아웃): ['2021-04-28', '2021-04-29'] → 2박
체크인 2021-03-14 → 마감 2021-03-13T18:00:00-05:00 = UTC 2021-03-13 23:00
체크인 2021-03-15 → 마감 2021-03-14T18:00:00-04:00 = UTC 2021-03-14 22:00
UTC 04-27 20:00 일 때 Asia/Seoul           현지 날짜 = 2021-04-28
UTC 04-27 20:00 일 때 Europe/London        현지 날짜 = 2021-04-27
UTC 04-27 20:00 일 때 America/Los_Angeles  현지 날짜 = 2021-04-27
```

**권장 규칙**

| 대상 | 저장 방법 | 이유 |
|---|---|---|
| **숙박 기간** | 시간대 없는 `DATE` 두 개, **반열린 구간 `[체크인, 체크아웃)`** | 재고는 "밤(night)" 단위예요. 4/28 체크인, 4/30 체크아웃이면 4/28·4/29 **두 밤**만 차감해요. SQL은 `date >= :check_in AND date < :check_out` |
| **호텔 시간대** | 호텔 테이블에 IANA 이름(`America/New_York`) | "+09:00" 같은 고정 오프셋은 서머타임을 표현 못 해요 |
| **순간(결제 시각, 취소 마감, 홀드 만료)** | **UTC 타임스탬프** | 서버 위치와 무관하게 비교할 수 있어요 |
| **"오늘"·"지난 날짜"** | 호텔 현지 시각으로 판단 | 같은 순간에도 서울은 이미 4/28, 런던은 4/27이에요. 매일 CRON으로 행을 채우거나 Redis TTL로 지난 날짜를 지울 때도 호텔 시간대 기준이어야 해요 |

- **서머타임 함정:** 예제에서 "체크인 전날 18:00 마감"이 날짜에 따라 UTC 23:00 또는 22:00이 돼요. 마감을 "UTC로 고정된 시각"으로 계산해 두면 서머타임이 바뀌는 날 한 시간 어긋나요. **현지 시각 규칙을 저장하고, 필요할 때 시간대 DB로 변환**해요.
- **시간대 규칙은 바뀌어요.** 나라들이 서머타임 규칙을 바꾸면 IANA tz 데이터베이스가 갱신돼요. 미래 날짜의 현지 시각을 미리 UTC로 바꿔 저장해 두면, 규칙이 바뀌었을 때 틀린 값이 남아요.

> 💡 보충: 사이트 SQL은 요청의 `endDate`를 "마지막 숙박일"로 정의하면 맞는 코드예요. 원서가 어느 쪽을 의도했는지는 사이트만으로는 알 수 없지만, API를 설계할 때는 **이름부터 `checkIn`/`checkOut`으로 정하고 반열린 구간이라고 문서에 못 박는 것**이 혼란을 막는 방법이에요.

(출처: [IANA: Time Zone Database](https://www.iana.org/time-zones), [Python 문서: zoneinfo](https://docs.python.org/3/library/zoneinfo.html))

---

## 17. 규모 추정을 다시 하면 어떻게 되나요? 재고 테이블 크기, 예약 이력, booking.com 규모(1,000배)까지 계산하면?

사이트의 추정(하루 약 24만 건, 약 3 TPS, 7,300만 행, QPS 30,000을 16샤드로 나누면 1,875)은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation), [「개선된 데이터 모델」](notes.md#개선된-데이터-모델-improved-data-model), [「데이터베이스 샤딩」](notes.md#데이터베이스-샤딩)) 추정 요령 자체는 2장 답변에 있어요. (→ [2장 답변 10번](../Ch2/answers.md#10-qps와-피크-qps는-어떻게-추정하나요-읽기쓰기-비율은-왜-따로-봐야-하나요), [11번](../Ch2/answers.md#11-저장소-요구량을-추정할-때-빠뜨리기-쉬운-것은-무엇인가요))

```python
GB = 10**9
hotels, room_types, days = 5_000, 20, 365 * 2
rows = hotels * room_types * days
# InnoDB 행: 헤더 5B + 트랜잭션 ID 6B + 롤백 포인터 7B, 칼럼: INT 4B×5(호텔·유형·재고·예약·version) + DATE 3B
row_bytes = 5 + 6 + 7 + 4 * 5 + 3
print(f"room_type_inventory 행 수 = {rows:,}")
print(f"행당 약 {row_bytes}B → 순수 데이터 {rows * row_bytes / GB:.1f} GB, 페이지 여유·인덱스 감안 ×1.5 ≈ {rows * row_bytes * 1.5 / GB:.1f} GB")

rooms, occupancy, stay = 1_000_000, 0.7, 3
per_day = rooms * occupancy / stay
print(f"\n하루 예약 {per_day:,.0f}건 → 평균 {per_day / 86_400:.1f} TPS (사이트처럼 10^5초로 나누면 {per_day / 1e5:.1f})")
print(f"1년 예약 {per_day * 365 / 1e6:.1f}백만 건, 건당 500B 가정 → {per_day * 365 * 500 / GB:.0f} GB/년")

peak = 10                                          # 피크 = 평균의 10배 가정
for scale in (1, 1000):
    tps = per_day / 86_400 * scale
    print(f"규모 ×{scale:<4}: 평균 예약 {tps:7,.0f} TPS, 피크 {tps * peak:8,.0f} TPS, 상세 조회 QPS(×100) {tps * 100:9,.0f}")
```

실행 결과:
```
room_type_inventory 행 수 = 73,000,000
행당 약 41B → 순수 데이터 3.0 GB, 페이지 여유·인덱스 감안 ×1.5 ≈ 4.5 GB

하루 예약 233,333건 → 평균 2.7 TPS (사이트처럼 10^5초로 나누면 2.3)
1년 예약 85.2백만 건, 건당 500B 가정 → 43 GB/년
규모 ×1   : 평균 예약       3 TPS, 피크       27 TPS, 상세 조회 QPS(×100)       270
규모 ×1000: 평균 예약   2,701 TPS, 피크   27,006 TPS, 상세 조회 QPS(×100)   270,062
```

**읽는 법**
- **TPS:** 사이트는 24만 ÷ 10⁵ = 2.4를 "약 3"이라고 했고, 정확히 86,400초로 나누면 2.7이에요. 어느 쪽이든 "**초당 몇 건**"이라는 결론은 같아요. 하루를 10⁵초로 잡는 건 2장의 흔한 근사예요.
- **재고 테이블:** InnoDB 행 하나는 헤더 5바이트, 트랜잭션 ID 6바이트, 롤백 포인터 7바이트가 칼럼 외에 더 붙어요. 그래도 7,300만 행이 **몇 GB**라서 메모리에 다 올라가요. "DB 한 대로 충분하다"는 사이트 결론이 맞아요. (×1.5는 페이지 여유 공간을 감안한 어림 가정이에요.)
- **예약 이력이 더 커요.** 예약 행(고객 정보, 금액, 상태 등)을 건당 500바이트로 가정하면 1년에 수십 GB씩 쌓여요. notes의 "과거 예약은 콜드 스토리지로"가 이 때문이에요.
- **1,000배 규모:** 평균 예약 약 2,700 TPS, 피크를 10배로 잡으면 약 27,000 TPS예요. 사이트의 "QPS 30,000"은 이 정도 규모를 가정한 숫자로 볼 수 있어요. 샤드당 1,875 QPS는 MySQL 한 대가 감당할 만하지만, **핫스팟(→ 14번)**은 샤드 수와 상관없이 따로 풀어야 해요.
- **조회는 예약의 100배:** 1,000배 규모면 상세 조회만 수십만 QPS예요. 이건 DB가 아니라 **캐시와 CDN**이 받아야 하는 양이에요. (→ 13번, 15번)

(출처: [MySQL: InnoDB Row Formats](https://dev.mysql.com/doc/refman/8.0/en/innodb-row-format.html), [MySQL: Data Type Storage Requirements](https://dev.mysql.com/doc/refman/8.0/en/storage-requirements.html))
