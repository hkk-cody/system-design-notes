# Chapter 25 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 정렬 집합 기초: [11장 답변 3번](../Ch11/answers.md#3-뉴스-피드-캐시는-redis에서-어떤-자료구조로-만드나요-리스트와-정렬-집합sorted-set-중-무엇이-좋고-score에는-무엇을-넣나요) · 샤딩: [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은)

---

## 1. Redis 정렬 집합은 안에서 어떻게 생겼나요? 해시 테이블과 스킵 리스트는 각각 무슨 일을 하고, 작은 집합은 왜 다르게 저장하나요?

"해시 테이블 + 스킵 리스트"라는 구조와 listpack 보충은 notes에 있어요. (→ [notes.md 「Redis 방안」](notes.md#redis-방안-redis-solution)) 리스트와 비교한 장단점은 11장 답변에 있어요. (→ [11장 답변 3번](../Ch11/answers.md#3-뉴스-피드-캐시는-redis에서-어떤-자료구조로-만드나요-리스트와-정렬-집합sorted-set-중-무엇이-좋고-score에는-무엇을-넣나요))

여기서는 **두 구조가 서로 무엇을 나눠 맡는지**를 정리해요.

| 질문 | 맡는 구조 | 비용 |
|---|---|---|
| "mary1934의 점수는?" (`ZSCORE`, `ZMSCORE`) | **해시 테이블** (member → 점수) | O(1) |
| "점수를 바꿔 줘" (`ZINCRBY`) | 해시로 옛 점수를 찾고, 스킵 리스트에서 노드를 **빼서 새 자리에 넣어요** | O(log N) |
| "몇 등?" (`ZREVRANK`) | **스킵 리스트** (span 합산, → 2번) | O(log N) |
| "10~20등은?" (`ZRANGE`) | 스킵 리스트로 시작 위치를 찾고 **옆으로 따라가요** | O(log N + M) |

- 두 구조가 **데이터를 두 벌 갖는 건 아니에요.** Redis 7.2 소스를 보면 해시 테이블의 키는 스킵 리스트 노드와 **같은 문자열(sds)을 가리키고**, 값은 노드 안의 **score 필드 주소**예요. 그래서 member 문자열은 한 번만 저장돼요.
- 스킵 리스트는 **(score, member) 순서**로 정렬돼요. 점수가 같으면 member를 **바이트 단위 사전순**으로 비교해요. 그래서 동점자의 순서가 항상 정해져 있어요. (→ 4번, 5번)
- 노드가 위층으로 올라갈 확률은 **1/4**(`ZSKIPLIST_P 0.25`), 최대 층은 **32**(`ZSKIPLIST_MAXLEVEL`)예요.

**작은 집합은 listpack**

| | listpack | 해시 + 스킵 리스트 |
|---|---|---|
| 조건 (기본값) | 원소 **128개 이하**이고 각 member **64바이트 이하** (`zset-max-listpack-entries 128`, `zset-max-listpack-value 64`) | 둘 중 하나라도 넘으면 자동 변환 |
| 구조 | (member, score)를 정렬된 순서로 **한 덩어리 메모리에 붙여 저장** | 원소마다 노드·엔트리를 따로 할당 |
| 조회 | 처음부터 훑어요 (O(N)이지만 N ≤ 128이라 빠름) | O(log N) |
| 메모리 | 포인터가 없어서 **훨씬 적게 써요** | 원소당 포인터·할당 오버헤드 (→ 7번) |

- 6.2 이하에서는 같은 역할을 **ziplist**가 했고 설정 이름도 `zset-max-ziplist-*`였어요.
- 순위표는 원소가 수백만 개라 **무조건 스킵 리스트 인코딩**이에요. listpack이 의미 있는 건 **친구 순위표**(→ 15번)나 **작은 길드 순위표**처럼 키가 많고 각 키가 작은 경우예요. `OBJECT ENCODING key`로 어떤 인코딩인지 확인할 수 있어요.

(출처: [Redis 정렬 집합 문서](https://redis.io/docs/latest/develop/data-types/sorted-sets/), [Redis 메모리 최적화 문서](https://redis.io/docs/latest/operate/oss_and_stack/management/optimization/memory-optimization/), [Redis 7.2 `t_zset.c`](https://github.com/redis/redis/blob/7.2/src/t_zset.c), [Redis `server.h`](https://github.com/redis/redis/blob/unstable/src/server.h))

---

## 2. 스킵 리스트로 "몇 등인지"를 어떻게 O(log N)에 구하나요? span은 무엇인가요?

스킵 리스트가 층을 타고 내려가며 **찾는** 원리와 그림은 notes에 있어요. (→ [notes.md 「Redis 방안」](notes.md#redis-방안-redis-solution)) 그런데 "찾기"만으로는 **몇 번째인지** 알 수 없어요. 연결 리스트는 위치를 모르니까요.

**span이 그 빈칸을 채워요.** Redis 스킵 리스트는 각 층의 링크마다 **"이 링크를 타면 원소 몇 개를 건너뛰는지(span)"**를 같이 저장해요.

```
층 2:  head ──────────(span 4)──────────▶ D ──(span 2)──▶ F
층 1:  head ──(span 2)──▶ B ──(span 2)──▶ D ──(span 1)──▶ E ──(span 1)──▶ F
층 0:  head ─▶ A ─▶ B ─▶ C ─▶ D ─▶ E ─▶ F      (span은 전부 1)
```

- E를 찾을 때: 층 2에서 head→D(**+4**), D→F는 지나치므로 내려가요. 층 1에서 D→E(**+1**). 합이 **5** → E는 오름차순 5번째예요.
- 탐색 경로만큼만 더하니까 비용은 탐색과 같은 **O(log N)**이에요.
- 삽입·삭제할 때 지나온 경로의 span만 고치면 돼서 갱신도 O(log N)이에요.
- `ZREVRANK`는 오름차순 순위를 구한 뒤 **(전체 개수 − 순위)**로 뒤집어요. 그래서 1등이 **0**이에요.

아래는 Redis와 같은 규칙(확률 1/4, 최대 32층, (점수, 이름) 순 비교)으로 span을 유지하는 스킵 리스트예요. 20만 명을 넣고, 무작위 1,000명의 순위를 정렬 결과와 비교해요.

```python
import random

class Node:
    def __init__(self, score, member, level):
        self.score, self.member = score, member
        self.forward = [None] * level   # 층별 다음 노드
        self.span = [0] * level         # 층별 "건너뛰는 원소 수"

class SkipList:
    MAX_LEVEL, P = 32, 0.25             # Redis와 같은 값 (ZSKIPLIST_MAXLEVEL, ZSKIPLIST_P)

    def __init__(self, seed=7):
        self.rng = random.Random(seed)
        self.head = Node(None, None, self.MAX_LEVEL)
        self.level, self.length = 1, 0

    def _random_level(self):
        lv = 1
        while self.rng.random() < self.P and lv < self.MAX_LEVEL:
            lv += 1
        return lv

    @staticmethod
    def _less(a, b):                    # (점수, 이름) 순 오름차순 - Redis와 같은 비교
        return (a.score, a.member) < b

    def insert(self, score, member):
        update, rank = [None] * self.MAX_LEVEL, [0] * self.MAX_LEVEL
        x = self.head
        for i in range(self.level - 1, -1, -1):
            rank[i] = 0 if i == self.level - 1 else rank[i + 1]
            while x.forward[i] and self._less(x.forward[i], (score, member)):
                rank[i] += x.span[i]
                x = x.forward[i]
            update[i] = x
        lv = self._random_level()
        if lv > self.level:
            for i in range(self.level, lv):
                rank[i], update[i] = 0, self.head
                self.head.span[i] = self.length
            self.level = lv
        node = Node(score, member, lv)
        for i in range(lv):
            node.forward[i] = update[i].forward[i]
            update[i].forward[i] = node
            node.span[i] = update[i].span[i] - (rank[0] - rank[i])
            update[i].span[i] = rank[0] - rank[i] + 1
        for i in range(lv, self.level):
            update[i].span[i] += 1
        self.length += 1

    def rank(self, score, member):
        """오름차순 1-based 순위와 지나간 노드 수"""
        x, r, steps = self.head, 0, 0
        for i in range(self.level - 1, -1, -1):
            while x.forward[i] and (x.forward[i].score, x.forward[i].member) <= (score, member):
                r += x.span[i]
                x = x.forward[i]
                steps += 1
            if x.member == member:
                return r, steps
        return None, steps

N = 200_000
rng = random.Random(1)
sl, data = SkipList(), []
for i in range(N):
    s = rng.randint(0, 300)             # 한 달 최대 승수 정도의 점수
    sl.insert(s, f"user{i}")
    data.append((s, f"user{i}"))
data.sort()

total_steps = 0
for idx in rng.sample(range(N), 1000):
    s, m = data[idx]
    r, steps = sl.rank(s, m)
    assert r == idx + 1                 # 정렬 결과와 순위가 같은지 확인
    total_steps += steps
print("원소 수:", sl.length, "/ 최고 층:", sl.level)
print("순위 1,000건 모두 정렬 결과와 일치")
print("평균 이동 횟수:", total_steps // 1000, "(연결 리스트라면 평균 약", N // 2, "번)")
s, m = data[-1]
r, _ = sl.rank(s, m)
print("1등의 ZREVRANK 값 =", N - r)
```

실행 결과:
```
원소 수: 200000 / 최고 층: 12
순위 1,000건 모두 정렬 결과와 일치
평균 이동 횟수: 23 (연결 리스트라면 평균 약 100000 번)
1등의 ZREVRANK 값 = 0
```

- 20만 개에서 **수십 번** 이동으로 순위를 구해요. 원소가 4배 늘 때마다 평균 이동이 몇 번씩만 늘어나요(밑이 4인 log).
- 관계형 DB의 `COUNT(*) WHERE score >= ?`는 인덱스가 있어도 **나보다 위에 있는 행을 하나씩 세야** 해요. 일반 B-트리는 "이 아래 몇 개"를 저장하지 않기 때문이에요. 이 차이가 notes에서 말한 "하위권일수록 느려진다"의 정체예요.

(출처: [Redis 7.2 `t_zset.c` (`zslInsert`, `zslGetRank`)](https://github.com/redis/redis/blob/7.2/src/t_zset.c), [Pugh, "Skip Lists: A Probabilistic Alternative to Balanced Trees" (1990)](https://www.cs.ucdavis.edu/~amenta/w04/skiplists.pdf))

---

## 3. 순위표에 쓰는 Redis 명령의 시간 복잡도는 각각 얼마이고, 어떤 명령을 조심해야 하나요?

기본 명령 4개(`ZADD`, `ZINCRBY`, `ZRANGE`, `ZRANK`)의 복잡도 표는 notes에 있어요. (→ [notes.md 「Redis 방안」](notes.md#redis-방안-redis-solution)) 여기서는 순위표를 만들다 보면 함께 쓰게 되는 명령까지 넓혀요.

| 명령 | 용도 | 시간 복잡도 (공식 문서) | 비고 |
|---|---|---|---|
| `ZCARD` | 전체 인원 | **O(1)** | 고정 파티션의 상위 샤드 인원 합 (→ 11번) |
| `ZSCORE` / `ZMSCORE` | 점수 조회 | O(1) / **O(N)** (N = 요청한 member 수) | 친구 순위표 (→ 15번) |
| `ZCOUNT` | 점수 구간 인원 | **O(log N)** | 공동 순위, 해시 파티션 순위 (→ 5번, 12번) |
| `ZREVRANK ... WITHSCORE` | 순위 + 점수 한 번에 | O(log N) | `WITHSCORE`는 **7.2부터** |
| `ZADD ... GT` | 최고 기록만 남기기 | 원소당 O(log N) | `GT`/`LT`는 **6.2부터**. "최고 점수" 방식 게임에 맞아요 |
| `ZREM` | 사용자 삭제 | O(M log N) | 치터 제거 (→ 16번) |
| `ZUNIONSTORE` | 주간·친구 합산 | **O(N) + O(M log M)** | 입력 전체를 훑어요 |
| `DEL` (정렬 집합) | 지난달 키 삭제 | **O(M)** (M = 원소 수) | 2,500만 개면 서버가 멈출 수 있어요 |
| `UNLINK` | 지난달 키 삭제 | 키당 **O(1)** + 다른 스레드에서 메모리 회수 | `DEL` 대신 써요 (→ 10번) |

**규모로 바꿔 보면:** log₂(2,500만) ≈ 24.6이에요. 스킵 리스트 확률이 1/4이라 층 수는 대략 log₄ N ≈ 12층이고, 한 번의 순위 조회는 2번 예제처럼 **수십 번의 포인터 이동**이에요. 피크 2,500 QPS × 수십 번이면 Redis 한 대에 아주 작은 부하예요.

**조심할 명령 (O(N)으로 커지는 것)**
- `ZRANGE key 0 -1`: 2,500만 명 전체를 한 번에 돌려줘요. Redis는 명령을 **한 스레드에서 순서대로** 처리하니 그동안 다른 요청이 모두 기다려요. 전체가 필요하면 `ZSCAN`이나 구간을 나눠 가져와요.
- `DEL`, 만료(`EXPIRE`)로 인한 삭제: 큰 정렬 집합은 원소 수만큼 해제 작업을 해요. `UNLINK`를 쓰거나 `lazyfree-lazy-expire` 같은 설정을 켜요. (`redis.conf` 기본값은 `no`)
- `ZUNIONSTORE`로 2,500만 명짜리 집합 여러 개를 합치기: 순위표 서비스 노드가 아닌 **복제본이나 별도 배치**에서 하는 게 안전해요.

(출처: [ZCARD](https://redis.io/docs/latest/commands/zcard/), [ZMSCORE](https://redis.io/docs/latest/commands/zmscore/), [ZCOUNT](https://redis.io/docs/latest/commands/zcount/), [ZRANK](https://redis.io/docs/latest/commands/zrank/), [ZADD](https://redis.io/docs/latest/commands/zadd/), [ZREM](https://redis.io/docs/latest/commands/zrem/), [ZUNIONSTORE](https://redis.io/docs/latest/commands/zunionstore/), [DEL](https://redis.io/docs/latest/commands/del/), [UNLINK](https://redis.io/docs/latest/commands/unlink/), [Redis 기본 설정 파일 `redis.conf`](https://github.com/redis/redis/blob/unstable/redis.conf))

---

## 4. 동점자를 먼저 도달한 사람 순으로 세우려면 점수에 시간을 어떻게 넣나요? double 정밀도 한계는 어디인가요?

원서의 방법(Redis 해시에 마지막 승리 시각 저장)과 복합 점수 공식 한 줄은 notes에 있어요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-wrap-up)) score가 64비트 double이라 2^53을 넘으면 정수가 뭉개진다는 점은 11장 답변에서 스노플레이크 ID로 보였어요. (→ [11장 답변 3번](../Ch11/answers.md#3-뉴스-피드-캐시는-redis에서-어떤-자료구조로-만드나요-리스트와-정렬-집합sorted-set-중-무엇이-좋고-score에는-무엇을-넣나요))

**두 방식 비교**

| | 원서: 해시에 시각 저장 | 복합 점수 |
|---|---|---|
| 정렬 | 정렬 집합은 점수만, 동점은 **애플리케이션이** 시각으로 재정렬 | Redis가 **처음부터 올바른 순서**로 유지 |
| `ZREVRANK` | 동점자 사이 순서가 틀릴 수 있음 (member 사전순) | 그대로 정확 |
| 상위 10명 | 10등 경계에 동점이 많으면 더 가져와서 재정렬 | `ZRANGE 0 9 REV` 한 번 |
| 점수 갱신 | `ZINCRBY` + `HSET` | 옛 값을 알아야 해서 **Lua 스크립트** 필요 |

**인코딩 규칙:** `복합점수 = 승수 × SHIFT + (시즌 종료 시각 − 도달 시각)`. 시간 부분은 **"남은 시간"**이라 먼저 도달할수록 커요. `SHIFT`는 시간 부분의 최댓값보다 커야 해요. 한 달 시즌이면 초 단위로 약 268만이라 10^7이면 충분해요.

```python
from datetime import datetime, timezone

MONTH_END = int(datetime(2021, 3, 1, tzinfo=timezone.utc).timestamp())  # 2월 순위표가 끝나는 시각(초)
SHIFT = 10**7                     # 시간 칸: 한 달(약 268만 초)을 넉넉히 담는 크기

def encode(wins, reached_at):
    # 같은 점수면 먼저 도달한 사람(남은 시간이 큰 사람)이 위로
    return wins * SHIFT + (MONTH_END - reached_at)

def decode(score):
    wins, rest = divmod(int(score), SHIFT)
    return wins, MONTH_END - rest

t = lambda d, h, m: int(datetime(2021, 2, d, h, m, tzinfo=timezone.utc).timestamp())
players = {"alice": (120, t(20, 9, 0)), "bob": (120, t(18, 21, 30)), "carol": (121, t(27, 23, 59))}
board = sorted(players, key=lambda p: encode(*players[p]), reverse=True)
print("순위:", board)
print("bob 복원:", decode(float(encode(*players["bob"]))) == players["bob"])

# double로 정확히 저장되는 최대 정수 = 2**53
limit = 2**53
print("SHIFT=10^7일 때 최대 점수:", limit // SHIFT)
print("초 단위 타임스탬프(10^10)를 통째로 넣으면 최대 점수:", limit // 10**10)
print("밀리초 타임스탬프(10^13)를 통째로 넣으면 최대 점수:", limit // 10**13)

big = 2**53 + 1
print("2^53+1을 double로 저장하면:", int(float(big)), "(1이 사라짐)")
```

실행 결과:
```
순위: ['carol', 'bob', 'alice']
bob 복원: True
SHIFT=10^7일 때 최대 점수: 900719925
초 단위 타임스탬프(10^10)를 통째로 넣으면 최대 점수: 900719
밀리초 타임스탬프(10^13)를 통째로 넣으면 최대 점수: 900
2^53+1을 double로 저장하면: 9007199254740992 (1이 사라짐)
```

**읽는 법**
- `SHIFT`를 시즌 길이에 맞춰 작게 잡으면 승수를 9억까지 담을 수 있어요. notes 예시처럼 **유닉스 시각 전체(10^10)**를 쓰면 승수 90만까지, **밀리초 시각(10^13)**을 쓰면 **900점**까지만 정확해요. 이 장의 규칙(하루 평균 10경기라 한 달 평균 약 300승)에서는 셋 다 대체로 되지만, 아주 많이 하는 사용자가 900승을 넘기거나 점수가 큰 게임에서는 마지막 방식이 조용히 틀어져요.
- 한계를 넘으면 오류가 나는 게 아니라 **값이 반올림돼서** 동점이 아닌 사람이 동점이 되거나 순서가 뒤바뀌어요. 그래서 설계할 때 `최대 점수 × SHIFT < 2^53`을 꼭 계산해요.

**갱신은 원자적으로:** 1승하면 승수 +1과 동시에 도달 시각이 "지금"으로 바뀌어야 해요. 옛 점수를 읽고 계산해서 쓰는 사이에 다른 요청이 끼면 틀어지니, Redis 안에서 한 번에 해요.

```lua
-- KEYS[1] = 순위표, ARGV = member, SHIFT, 시즌 종료 시각, 지금 시각
local old = tonumber(redis.call('ZSCORE', KEYS[1], ARGV[1]) or '0')
local wins = math.floor(old / ARGV[2])
local new = (wins + 1) * ARGV[2] + (ARGV[3] - ARGV[4])
redis.call('ZADD', KEYS[1], new, ARGV[1])
return wins + 1
```

Lua 스크립트는 실행 중에 다른 명령이 끼어들지 못해요. 경쟁 조건과 Lua의 관계는 4장 답변에 있어요. (→ [4장 답변 7번](../Ch4/answers.md#7-분산-환경에서-경쟁-조건은-왜-생기고-redisincr-lua-스크립트-정렬-집합로-어떻게-막나요))

> 💡 보충: 동점 기준은 게임 기획에 따라 달라요. "먼저 도달한 사람"이 흔하지만, "최근에 이긴 사람"을 위로 올리고 싶으면 시간 부분을 `도달 시각 − 시즌 시작 시각`으로 바꾸면 돼요. 어느 쪽이든 **사용자에게 규칙을 공지**해야 분쟁이 줄어요.

(출처: [Redis ZADD 문서 (score 정밀도)](https://redis.io/docs/latest/commands/zadd/), [Redis EVAL 문서 (스크립트 원자성)](https://redis.io/docs/latest/commands/eval/))

---

## 5. "점수가 같으면 같은 순위" 요구사항은 `ZREVRANK`로 충족되나요? 공동 순위와 상위 몇 %는 어떻게 구하나요?

**충족되지 않아요.** notes의 1단계 표에서 면접관은 "점수가 같으면 같은 순위"라고 했어요. (→ [notes.md 「1단계」](notes.md#1단계-문제-이해-및-설계-범위-확정-understand-the-problem-and-establish-design-scope)) 그런데 `ZREVRANK`는 **0부터 시작하는 위치(index)**라서 동점자에게도 모두 다른 값을 줘요. 동점자 사이 순서는 member 사전순(내림차순 조회에서는 역사전순)이라 사용자 입장에선 **임의로** 보여요.

**순위를 매기는 방식 세 가지**

| 방식 | 50, 42, 42, 42, 30 의 순위 | Redis로 구하기 |
|---|---|---|
| 위치 (row number) | 1, 2, 3, 4, 5 | `ZREVRANK + 1` |
| **공동 순위 (competition, "1224")** | 1, 2, 2, 2, **5** | `ZCOUNT key (내점수 +inf` + 1 |
| 조밀 순위 (dense, "1223") | 1, 2, 2, 2, **3** | 서로 다른 점수의 개수가 필요해서 정렬 집합만으로는 비싸요 |

SQL의 `RANK()`가 공동 순위, `DENSE_RANK()`가 조밀 순위예요. notes의 MySQL 검토에서 `RANK()`를 쓴 이유가 이거예요. (→ [notes.md 「관계형 데이터베이스 방안」](notes.md#관계형-데이터베이스-방안-relational-database-solution))

`ZCOUNT`의 `(`는 "그 값은 빼고"라는 뜻이에요. 그래서 `ZCOUNT key (42 +inf`는 **42점보다 엄격히 높은 사람 수**예요.

```python
import bisect

scores = {"amy": 50, "ben": 42, "cat": 42, "dan": 42, "eve": 30, "fay": 30, "gus": 10}
asc = sorted(scores.values())                      # 정렬 집합의 점수 배열이라고 생각

def zcount_gt(x):                                  # ZCOUNT key (x +inf
    return len(asc) - bisect.bisect_right(asc, x)

def zcount_ge(x):                                  # ZCOUNT key x +inf
    return len(asc) - bisect.bisect_left(asc, x)

by_rank = sorted(scores, key=lambda u: (scores[u], u), reverse=True)  # ZREVRANGE 순서: 동점은 이름 역사전순
print(f"{'user':<5}{'점수':>4}{'ZREVRANK+1':>12}{'공동순위':>8}{'상위%':>8}")
for i, u in enumerate(by_rank):
    s = scores[u]
    shared = zcount_gt(s) + 1                     # 나보다 "엄격히" 높은 사람 수 + 1
    top_pct = 100 * zcount_ge(s) / len(asc)       # 나 이상인 사람 비율
    print(f"{u:<5}{s:>4}{i + 1:>12}{shared:>8}{top_pct:>7.0f}%")
```

실행 결과:
```
user   점수  ZREVRANK+1    공동순위     상위%
amy    50           1       1     14%
dan    42           2       2     57%
cat    42           3       2     57%
ben    42           4       2     57%
fay    30           5       5     86%
eve    30           6       5     86%
gus    10           7       7    100%
```

- 공동 순위는 `ZSCORE`(O(1)) + `ZCOUNT`(O(log N)) 두 번이면 돼요. 파이프라인이나 Lua로 묶으면 왕복 한 번이에요.
- **복합 점수(4번)를 쓰면** 공동 순위가 필요 없어져요. 동점이 사라지니까요. 반대로 "같은 승수면 같은 순위"를 보여 주고 싶으면 복합 점수에서도 `(승수+1)×SHIFT` 값을 경계로 `ZCOUNT key <그 값> +inf`(`(` 없이, 경계 포함)처럼 **승수 경계**로 세면 돼요.
- **상위 %**는 `ZCOUNT key 내점수 +inf / ZCARD`예요. 동점자 전체를 포함할지(위 코드) 뺄지에 따라 값이 달라지니 기준을 정해 둬요.

(출처: [Redis ZCOUNT 문서](https://redis.io/docs/latest/commands/zcount/), [Redis ZREVRANGE 문서 (동점은 역사전순)](https://redis.io/docs/latest/commands/zrevrange/), [MySQL 윈도 함수 문서](https://dev.mysql.com/doc/refman/8.0/en/window-function-descriptions.html))

---

## 6. 내 주변 순위(위아래 4명)를 가져올 때 맨 위·맨 아래 경계와 동시성 문제는 어떻게 처리하나요?

0-based 인덱스라서 `ZREVRANGE key (r-4) (r+4)`가 맞고, 사이트의 `357 365`는 한 칸 밀린다는 검토는 notes에 있어요. (→ [notes.md 「Redis 방안」](notes.md#redis-방안-redis-solution))

**경계 처리**

| 상황 | 그대로 하면 | 처리 |
|---|---|---|
| 내가 2등 (r = 1) | 시작이 −3 → Redis는 **음수를 "끝에서부터"**로 해석해서 이상한 구간이 나와요 | `start = max(0, r − 4)` |
| 내가 꼴찌 근처 | `stop`이 범위를 넘음 | Redis가 알아서 끝까지만 돌려줘요. 문제없어요 |
| "항상 9명을 보여 줘" | 위가 모자라면 7명만 나옴 | 모자란 만큼 아래로 늘려요: `start = max(0, r−4)`, `stop = start + 8` |
| 순위표에 없는 사용자 | `ZREVRANK`가 nil | "아직 기록 없음"으로 표시해요. 0점짜리를 미리 넣으면 2,500만 명 전부가 메모리를 써요 |

**동시성:** `ZREVRANK`와 `ZRANGE`를 따로 보내면 그 사이에 다른 사람 점수가 바뀌어 **내가 목록에서 빠지거나 두 번 보이는** 일이 생길 수 있어요. 한 번에 실행하면 해결돼요.

```lua
-- KEYS[1] = 순위표, ARGV[1] = member, ARGV[2] = 위아래 몇 명
local r = redis.call('ZREVRANK', KEYS[1], ARGV[1])
if not r then return nil end
local n = tonumber(ARGV[2])
local start = math.max(0, r - n)
return {r, redis.call('ZRANGE', KEYS[1], start, start + 2 * n, 'REV', 'WITHSCORES')}
```

- 실시간 순위표에서는 응답을 받는 순간 이미 순위가 바뀌었을 수 있어요. **"조회한 시점의 일관된 한 장면"**이면 충분하고, 그걸 위 스크립트가 보장해요.
- 주변 순위는 사용자마다 달라서 **캐시가 잘 안 돼요.** 반면 상위 10명은 모두가 같은 결과라 notes처럼 캐시해요. 그래서 둘의 부하 특성이 다르다는 점을 면접에서 짚으면 좋아요.

(출처: [Redis ZRANGE 문서 (음수 인덱스, 범위 초과)](https://redis.io/docs/latest/commands/zrange/), [Redis ZREVRANK 문서](https://redis.io/docs/latest/commands/zrevrank/))

---

## 7. 저장 공간 650MB 추정은 현실적인가요? 원소당 메모리를 실제 구조로 계산하면 얼마인가요?

책은 **24바이트 ID + 2바이트 점수 = 26바이트 × 2,500만 ≈ 650MB**, 오버헤드로 두 배가 돼도 충분하다고 했어요. notes 보충은 "실제로는 수십~100바이트 이상"이라고 적었어요. (→ [notes.md 「Redis 방안」의 저장 공간 추정](notes.md#redis-방안-redis-solution)) 여기서는 Redis 7.x의 실제 구조로 계산해 봐요.

**원소 하나가 쓰는 메모리 (Redis 7.2 구조 기준)**
- **member 문자열(sds):** 헤더 3B + 24B + 끝 문자 1B = 28B → 할당기(jemalloc)가 **32B** 칸을 줘요.
- **스킵 리스트 노드:** 문자열 포인터 8B + score 8B + backward 포인터 8B + **층마다 (forward 8B + span 8B)**. 층 수는 1/4 확률로 늘어나요.
- **해시 테이블 엔트리:** key, value, next 포인터 = 24B → **32B** 칸.
- **해시 버킷:** 테이블 크기는 2의 거듭제곱이라 2,500만 개면 2^25칸 × 8B.
- 점수가 2바이트라는 가정은 Redis에선 의미가 없어요. score는 **항상 8바이트 double**이에요.

```python
# Redis 7.x 정렬 집합(skiplist 인코딩)의 원소당 메모리 "추정". 실제 값은 MEMORY USAGE로 재야 해요.
def jemalloc(n):                      # jemalloc 소형 크기 등급: 8, 16, 32, 48, ..., 128, 160, ..., 256, 320 ...
    if n <= 8: return 8
    if n <= 16: return 16
    if n <= 128: return (n + 15) // 16 * 16
    if n <= 256: return (n + 31) // 32 * 32
    return (n + 63) // 64 * 64        # 512B까지 (노드는 최대 24 + 16*32 = 536B지만 그럴 확률은 거의 0)

P, N, ID_LEN = 0.25, 25_000_000, 24

sds = jemalloc(3 + ID_LEN + 1)        # sdshdr8(3B) + 문자열 + 끝 '\0'
node = sum((1 - P) * P ** (k - 1) * jemalloc(8 + 8 + 8 + 16 * k)  # ele 포인터, score, backward + 층마다 (forward, span)
           for k in range(1, 33))
entry = jemalloc(8 + 8 + 8)           # dictEntry: key, value, next
buckets = 1
while buckets < N: buckets *= 2       # 해시 테이블 크기는 2의 거듭제곱
bucket = buckets * 8 / N              # 버킷 포인터 8B를 원소 수로 나눔

per = sds + node + entry + bucket
print(f"문자열 {sds}B + 스킵리스트 노드 {node:.1f}B + 해시 엔트리 {entry}B + 버킷 {bucket:.1f}B")
print(f"원소당 약 {per:.0f}B (책의 순수 데이터 26B의 약 {per / 26:.1f}배)")
print(f"2,500만 명: 약 {per * N / 1e9:.1f} GB")
print(f"책의 100배 가정(원소 25억 개, 책은 65GB): 약 {per * N * 100 / 1e9:.0f} GB")
```

실행 결과:
```
문자열 32B + 스킵리스트 노드 53.3B + 해시 엔트리 32B + 버킷 10.7B
원소당 약 128B (책의 순수 데이터 26B의 약 4.9배)
2,500만 명: 약 3.2 GB
책의 100배 가정(원소 25억 개, 책은 65GB): 약 320 GB
```

**읽는 법**
- 원소당 **약 128B**, 2,500만 명이면 **약 3GB**예요. 책의 650MB × 2 = 1.3GB보다 **2배 이상** 커요. 그래도 "Redis 한 대에 들어간다"는 결론은 그대로예요.
- 스킵 리스트 노드만 보면 순수 데이터(포인터 + score 16B)를 뺀 오버헤드가 약 37B예요. Dragonfly 팀이 실제 고객 메모리 분석에서 보고한 "엔트리당 37바이트"와 같은 수준이에요.
- 100배 규모에서는 책의 65GB가 아니라 **수백 GB**가 돼요. 그래서 샤딩이 필요하다는 결론은 더 확실해져요.
- 이 값은 **추정**이에요. 최신 Redis(8.x)는 노드에 문자열을 직접 붙이는 등 구조를 계속 바꾸고 있어요. 실제 크기는 비슷한 데이터를 넣고 `MEMORY USAGE key`로 재서 원소 수로 나눠 보는 게 정확해요.
- 메모리 계획에는 여기에 **fork/COW 여유**(notes의 "메모리 두 배" 보충), 복제 버퍼, 해시 테이블 확장(rehash) 중 잠깐 두 배가 되는 버킷 배열도 더해요.

(출처: [Redis 7.2 `server.h` (zskiplistNode)](https://github.com/redis/redis/blob/7.2/src/server.h), [Redis 7.2 `dict.c` (dictEntry)](https://github.com/redis/redis/blob/7.2/src/dict.c), [jemalloc 크기 등급표](https://jemalloc.net/jemalloc.3.html), [Dragonfly, "Dragonfly's New Sorted Set Implementation" (2024)](https://www.dragonflydb.io/blog/dragonfly-new-sorted-set), [Redis MEMORY USAGE 문서](https://redis.io/docs/latest/commands/memory-usage/))

---

## 8. Redis가 죽으면 점수를 얼마나 잃나요? 복제·AOF·`WAIT`는 어디까지 막아 주고, MySQL로 재구성은 어떻게 하나요?

복제가 비동기라 최근 쓰기를 잃을 수 있고, RDB·AOF의 유실 범위가 다르다는 보충은 notes에 있어요. (→ [notes.md 「Redis 방안」의 복제·영속화 보충](notes.md#redis-방안-redis-solution)) 주 서버 복제 방식 일반은 1장 답변에 있어요. (→ [1장 답변 1번](../Ch1/answers.md#1-부-데이터베이스-서버는-어떤-방식으로-주-데이터베이스-서버와-동기화되나요))

**장애 유형별로 잃는 양**

| 장애 | 설정 | 잃을 수 있는 것 |
|---|---|---|
| 프로세스만 죽고 재시작 | AOF `everysec` (기본값, 단 AOF 자체는 기본 꺼짐) | 문서 기준 **최대 약 1초** |
| | AOF `always` | 거의 없음. 대신 쓰기마다 fsync라 느려요 |
| | RDB만 | **마지막 스냅숏 이후 전부** (수 분) |
| 주 서버가 통째로 사라지고 복제본이 승격 | 비동기 복제 | 복제본에 **아직 안 간 쓰기** |
| | `WAIT 1 100` 사용 | 줄어들지만 **0은 아니에요** |
| 네트워크 분할 (Redis Cluster) | 기본 | 소수 쪽 주 서버가 받은 쓰기는 분할이 길면 사라져요 |

- **`WAIT n timeout`**: 앞서 보낸 쓰기가 복제본 n개에 전달될 때까지 기다려요. 공식 문서도 "`WAIT`가 Redis를 강한 일관성 저장소로 만들지는 않는다"고 적고 있어요. 장애 조치 때 승격되는 복제본이 그 쓰기를 받은 복제본이라는 보장이 없기 때문이에요.
- **`WAITAOF` (7.2+)**: 쓰기가 로컬 및/또는 복제본의 **AOF 파일에 fsync될 때까지** 기다려요. 피크 2,500 QPS 정도면 써 볼 만하지만, 지연이 그만큼 늘어요.
- Redis Cluster 명세도 "비동기 복제와 마지막 장애 조치가 이기는 방식이라 **분할 중 쓰기를 잃을 수 있는 시간 창이 항상 있다**"고 밝혀요.

**그래서 원본은 MySQL 점수 테이블이에요.** 순위표 Redis는 **"다시 만들 수 있는 캐시"**로 보는 게 이 장 설계의 핵심이에요. 재구성 절차는 이렇게 돼요.

1. 점수 테이블에서 이번 시즌 기록을 **사용자별로 집계**해요: `SELECT user_id, COUNT(*) FROM points WHERE season = ? GROUP BY user_id`. 기록을 한 건씩 `ZINCRBY`하는 것보다 **사용자당 `ZADD` 한 번**이 훨씬 빨라요.
2. 새 키(`leaderboard_feb_2021:rebuild`)에 파이프라인으로 수천 건씩 `ZADD`해요.
3. 다 채우면 `RENAME`으로 바꿔 끼워요. 원자적이라 조회 중인 사용자가 반쯤 찬 순위표를 보지 않아요. 단, 대상 키가 이미 있으면 `RENAME`이 그 키를 **암묵적으로 `DEL`**해서 큰 키일수록 지연이 생겨요. `lazyfree-lazy-server-del yes`(기본 `no`)를 켜면 이 삭제도 백그라운드로 돌릴 수 있어요. Redis Cluster에서는 두 키가 **같은 해시 슬롯**이어야 하니 `{leaderboard_feb_2021}:rebuild`처럼 해시 태그를 맞춰요.
4. **재구성 중 들어온 승리**는 빠질 수 있어요. 재구성 시작 시점의 기록 ID(또는 시각)를 적어 두고, 바꿔 끼운 뒤 그 이후 기록만 다시 반영해요. 이때 9번의 멱등성이 있어야 두 번 더해지지 않아요.

> 💡 보충: 순위표가 잠깐 틀리는 것과 점수 자체가 사라지는 것은 무게가 달라요. 점수 테이블 쓰기가 성공해야 "승리 처리 완료"로 보고, Redis 반영은 실패해도 재시도·재구성으로 따라잡게 하면 **점수는 잃지 않고 순위표만 잠시 늦는** 구조가 돼요. 10장 알림 로그와 같은 생각이에요. (→ [10장 답변 5번](../Ch10/answers.md#5-알림-서버가-요청을-받고-큐에-넣기-전에-죽으면-알림이-사라지나요-알림-로그-db는-언제-기록하나요))

(출처: [Redis 영속화 문서](https://redis.io/docs/latest/operate/oss_and_stack/management/persistence/), [Redis 복제 문서](https://redis.io/docs/latest/operate/oss_and_stack/management/replication/), [Redis WAIT 문서](https://redis.io/docs/latest/commands/wait/), [Redis WAITAOF 문서](https://redis.io/docs/latest/commands/waitaof/), [Redis Cluster 명세](https://redis.io/docs/latest/operate/oss_and_stack/reference/cluster-spec/), [Redis RENAME 문서](https://redis.io/docs/latest/commands/rename/))

---

## 9. 같은 경기 결과가 두 번 오면 점수가 두 번 오르나요? 점수 갱신을 멱등하게 만들려면 어떻게 하나요?

**네, 두 번 올라요.** `ZINCRBY`는 "1 더하기"라서 같은 요청을 두 번 받으면 2가 더해져요. 게임 서비스가 순위표 서비스 응답을 **타임아웃으로 못 받으면** 성공했는지 모르니 재시도하고, 그때 중복이 생겨요. notes가 언급한 메시지 큐(Kafka)를 넣으면 "최소 한 번" 전달이라 중복은 **정상 동작**이에요. (→ [notes.md 「게임 서비스와 순위표 서비스 사이에 메시지 큐를 둘까?」](notes.md#게임-서비스와-순위표-서비스-사이에-메시지-큐를-둘까), [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))

**해결: 경기 ID로 중복을 거른다.** 승리 하나에는 게임 서버가 만든 **고유한 경기 ID(match_id)**가 있어요. 이걸 멱등성 키로 써요.

```python
import random

class FakeRedis:
    def __init__(self): self.z, self.keys = {}, set()
    def zincrby(self, key, inc, member):
        self.z[member] = self.z.get(member, 0) + inc
    def apply_win(self, match_id, member):   # Lua 스크립트 하나로 "중복 확인 + 점수 증가"를 원자적으로
        if match_id in self.keys:
            return 0
        self.keys.add(match_id)
        self.zincrby("lb", 1, member)
        return 1

rng = random.Random(11)
naive, safe = FakeRedis(), FakeRedis()
wins = [(f"match-{i}", "mary1934") for i in range(1000)]
for match_id, user in wins:
    sends = 1
    while rng.random() < 0.05:              # 5% 확률로 응답 타임아웃 -> 게임 서비스가 재시도
        sends += 1
    for _ in range(sends):                  # 실제로는 매번 서버에 도착해서 처리됨
        naive.zincrby("lb", 1, user)
        safe.apply_win(match_id, user)
print("실제 승리 수:", len(wins))
print("그냥 ZINCRBY:", naive.z["mary1934"])
print("경기 ID로 중복 제거:", safe.z["mary1934"])
```

실행 결과:
```
실제 승리 수: 1000
그냥 ZINCRBY: 1042
경기 ID로 중복 제거: 1000
```

**Redis에서는 확인과 증가를 한 스크립트로 묶어요.** 따로 하면 "확인 → (죽음) → 증가 못 함"이나 두 요청이 동시에 확인을 통과하는 문제가 생겨요.

```lua
-- KEYS[1] = 처리한 경기 표시 키 (예: lb:feb_2021:match:{match_id}), KEYS[2] = 순위표
-- ARGV[1] = member, ARGV[2] = 보관 시간(초)
if redis.call('SET', KEYS[1], 1, 'NX', 'EX', ARGV[2]) then
  return redis.call('ZINCRBY', KEYS[2], 1, ARGV[1])
end
return false   -- 이미 반영된 경기
```

| 방법 | 장점 | 주의 |
|---|---|---|
| **Redis `SET NX` + `ZINCRBY` (Lua)** | 빠르고 단순 | Redis Cluster에선 두 키가 **같은 슬롯**이어야 해요. `{lb:feb_2021}` 해시 태그를 붙여요. 표시 키도 메모리를 써서 만료 시간이 필요해요 |
| **MySQL 점수 테이블에 `match_id` 유니크 키** | 원본이 곧 중복 제거 장치 | 삽입이 성공했을 때만 Redis에 반영해요. 이게 가장 튼튼해요 |
| **절대값으로 쓰기** (`ZADD key 집계값 member`) | 몇 번 반복해도 결과가 같아요 | 집계값을 원본에서 다시 세야 해서 매번은 비싸요. 재구성(8번)에 맞아요 |

- 표시 키 보관 시간은 **재시도가 일어날 수 있는 최대 시간**보다 길면 돼요. 시즌 키가 지워지면 의미가 없으니 시즌 길이까지만 둬요.
- 이벤트 ID는 **같은 사건이면 같은 값**이어야 해요. 순위표 서비스가 새 UUID를 만들면 재시도마다 달라져서 소용없어요. 10장에서 본 원칙과 같아요. (→ [10장 답변 4번](../Ch10/answers.md#4-알림을-정확히-한-번-보낼-수-있나요-이벤트-id와-멱등성-키로-중복을-어떻게-줄이나요))

(출처: [Redis SET 문서 (NX, EX)](https://redis.io/docs/latest/commands/set/), [Redis Cluster 명세 (해시 태그)](https://redis.io/docs/latest/operate/oss_and_stack/reference/cluster-spec/), [Redis EVAL 문서](https://redis.io/docs/latest/commands/eval/))

---

## 10. 매달 순위표를 새로 시작할 때 키 이름, 시간대, TTL, 지난 시즌 보관은 어떻게 하나요?

책은 `leaderboard_feb_2021`처럼 **달마다 새 키**를 쓰고 지난 순위표는 과거 기록 저장소로 옮긴다고만 했어요. (→ [notes.md 「Redis 방안」](notes.md#redis-방안-redis-solution)) 실제로 돌려 보면 아래를 정해야 해요.

**1) 키 이름은 시즌 ID로.** 키를 "지금 날짜"로 계산하면 월말 자정 근처에 서버마다 시계가 달라 **두 키에 나눠 쓰는** 일이 생겨요. 게임 서비스가 경기 결과에 **시즌 ID를 붙여 보내고**, 순위표 서비스는 그걸로 키를 정해요. "경기가 끝난 시각"이 기준이면 자정을 걸친 경기도 한 시즌에만 들어가요.

**2) 시간대를 명시해요.** "2월"이 서울 기준인지 UTC 기준인지 공지해야 해요. 예를 들어 Google Play 게임즈 서비스는 일간 순위표를 **UTC−7 자정**, 주간 순위표를 토요일→일요일 넘어가는 자정(같은 시간대)에 초기화한다고 명시해요.

**3) 시즌 종료 처리 순서**

| 단계 | 할 일 |
|---|---|
| 마감 | 종료 시각 이후 도착한 이전 시즌 결과는 **거절하거나 유예 시간**(예: 5분) 안에만 받아요 |
| 확정 | 최종 상위권과 보상 대상을 뽑아 MySQL 등에 **스냅숏**으로 저장해요. 전체 순위는 `ZSCAN`으로 나눠 읽어 객체 저장소에 파일로 남겨요 |
| 보관 | 원본(점수 테이블)이 있으니 Redis 키는 오래 둘 필요가 없어요 |
| 삭제 | `EXPIREAT`으로 시즌 종료 며칠 뒤 만료를 걸거나 `UNLINK`로 지워요 |

- **큰 키 삭제 주의:** 2,500만 원소짜리 정렬 집합을 `DEL`하면 O(M) 작업이라 Redis가 잠깐 멈춰요. `UNLINK`는 키를 즉시 떼어 내고 메모리 회수는 **다른 스레드**에서 해요. 만료로 지울 거면 `lazyfree-lazy-expire yes`를 켜야 같은 효과가 나요(기본 `no`). (→ 3번)
- **새 시즌 첫 요청:** `ZINCRBY`는 키가 없으면 만들어 주니 "새 순위표 생성" 작업은 따로 필요 없어요.

**4) 주간·일간·통산을 같이 운영하려면**
- **쓸 때 여러 키에 동시에** `ZINCRBY` (일간·주간·월간·통산 4번). 피크 2,500 QPS × 4 = 1만 QPS라 여전히 한 대로 충분해요. 가장 단순하고 실시간이에요.
- 또는 일간 키만 쓰고 주간은 `ZUNIONSTORE`로 합쳐요. 쓰기는 줄지만 합치는 동안 O(N) 작업이고 실시간성이 떨어져요.
- Play 게임즈 서비스도 순위표 하나마다 **일간·주간·통산 버전을 자동으로** 만들어 줘요. 흔한 요구라는 뜻이에요.

(출처: [Google Play 게임즈 서비스 순위표 문서](https://developer.android.com/games/pgs/leaderboards), [Redis EXPIREAT 문서](https://redis.io/docs/latest/commands/expireat/), [Redis UNLINK 문서](https://redis.io/docs/latest/commands/unlink/), [Redis ZINCRBY 문서](https://redis.io/docs/latest/commands/zincrby/))

---

## 11. 점수 범위 고정 파티션을 실제로 운영하면 무엇이 어렵나요? 경계는 어떻게 정하나요?

고정 파티션의 원리(상위 10명은 최고 샤드만, 순위는 샤드 내 순위 + 상위 샤드 `ZCARD` 합), `INFO keyspace` 검토, 경계 이동·불균형 보충은 notes에 있어요. (→ [notes.md 「방법 1: 고정 파티션」](notes.md#방법-1-고정-파티션-fixed-partition--range-partition)) 범위 샤딩 일반의 쏠림 문제는 1장 답변에 있어요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

아래 코드는 **승수 분포가 한쪽으로 치우친 10만 명**을 두 가지 경계로 나눠 봐요. 그리고 샤드 계산 순위가 전체 정렬과 같은지, 1승하면 샤드를 옮겨야 하는 사람이 몇 명인지 세요.

```python
import bisect, random

rng = random.Random(42)
# 승수 분포는 보통 한쪽으로 치우쳐요: 대부분 적게 이기고 소수만 많이 이김 (지수 분포로 흉내)
users = {f"u{i}": min(300, int(rng.expovariate(1 / 25))) for i in range(100_000)}

def make_shards(bounds):            # bounds = 각 샤드의 하한 점수(오름차순)
    shards = [[] for _ in bounds]
    for u, s in users.items():
        shards[bisect.bisect_right(bounds, s) - 1].append(s)
    return [sorted(x) for x in shards]

def rank(shards, bounds, s):        # 샤드 안 순위 + 더 높은 샤드들의 ZCARD 합
    i = bisect.bisect_right(bounds, s) - 1
    in_shard = len(shards[i]) - bisect.bisect_right(shards[i], s)   # 샤드 안에서 나보다 높은 사람
    higher = sum(len(x) for x in shards[i + 1:])                       # ZCARD 합
    return in_shard + higher + 1

equal = [0, 60, 120, 180, 240]                 # 점수 범위를 똑같이 나눔
all_scores = sorted(users.values())
quant = sorted({all_scores[len(all_scores) * k // 5] for k in range(5)})  # 인원이 비슷하게 나눔
quant[0] = 0

for name, b in [("균등 범위", equal), ("분위수 기준", quant)]:
    sh = make_shards(b)
    print(f"{name} 경계 {b} -> 샤드별 인원 {[len(x) for x in sh]}")

sh = make_shards(quant)
s = users["u7"]
exact = sum(1 for v in users.values() if v > s) + 1
print(f"u7(점수 {s}) 샤드 계산 순위 = {rank(sh, quant, s)}, 전체 정렬 순위 = {exact}")
crossed = sum(1 for v in users.values() if v + 1 in quant[1:])   # 1점 얻으면 경계를 넘는 사람
print(f"지금 1승하면 샤드를 옮겨야 하는 사용자: {crossed}명")
```

실행 결과:
```
균등 범위 경계 [0, 60, 120, 180, 240] -> 샤드별 인원 [90819, 8340, 778, 56, 7]
분위수 기준 경계 [0, 5, 12, 22, 40] -> 샤드별 인원 [18292, 19764, 20358, 21384, 20202]
u7(점수 2) 샤드 계산 순위 = 88581, 전체 정렬 순위 = 88581
지금 1승하면 샤드를 옮겨야 하는 사용자: 8417명
```

**읽는 법과 운영 포인트**
- **균등 범위는 거의 쓸모가 없어요.** 첫 샤드에 90%가 몰려요. 경계는 **지난 시즌 분포의 분위수**로 정해요. 다만 시즌 초에는 모두 0점 근처라 분포가 계속 움직여요. 시즌 초에는 샤드 하나로 시작해 커지면 쪼개는 식으로 운영하기도 해요.
- **경계 이동이 생각보다 잦아요.** 저득점 구간의 경계는 촘촘해서, 1승으로 경계를 넘는 사람이 8%를 넘어요. 그때마다 "옛 샤드에서 `ZREM` + 새 샤드에 `ZADD` + 매핑 갱신"을 해야 해요. 샤드들이 다른 노드에 있으면 이 세 동작을 **원자적으로 묶을 수 없어서**, 잠깐 두 샤드에 다 있거나 어디에도 없을 수 있어요. 옮기는 순서를 "새 샤드에 먼저 추가 → 매핑 변경 → 옛 샤드 삭제"로 하면 **중복은 생겨도 사라지진** 않아요.
- **최고 샤드에 쓰기가 몰려요.** 상위 10명 조회는 최고 샤드 하나만 보니 좋지만, 상위권 선수는 경기를 많이 하니 쓰기도 그 샤드에 몰려요. 피크 2,500 QPS 정도면 문제없지만, 100배 규모에서는 최고 샤드를 더 잘게 나눠야 해요.
- **순위는 여러 샤드를 읽어 만들어요.** 샤드 내 순위와 상위 샤드들의 `ZCARD`는 서로 다른 순간의 값이라 점수가 바뀌는 중에는 약간 어긋날 수 있어요. 순위표에서는 보통 허용해요.
- **user_id → 샤드 매핑**도 갱신 경로에 하나 더 붙는 저장소예요. 대안으로 사용자 점수를 해시(`HGET scores user`)로 따로 두면 점수로 샤드를 **계산**할 수 있어서 매핑을 따로 관리하지 않아도 돼요.

(출처: [Redis ZCARD 문서](https://redis.io/docs/latest/commands/zcard/), [Redis ZREM 문서](https://redis.io/docs/latest/commands/zrem/))

---

## 12. 해시 파티션에서 샤드마다 상위 K명만 가져와도 전체 상위 K명이 정확한가요? 특정 사용자 순위는 정말 못 구하나요?

분산-수집(scatter-gather)과 그 한계는 notes에 있어요. (→ [notes.md 「방법 2: 해시 파티션」](notes.md#방법-2-해시-파티션-hash-partition--redis-cluster))

**정확해요.** 전체 상위 K명 중 누군가가 어떤 샤드에 있다면, 그 샤드 안에서는 **최소한 상위 K명 안에** 들어요. 그 샤드에서 그 사람보다 높은 사람은 전체에서도 그 사람보다 높으니, K명이 넘을 수 없거든요. 그래서 샤드마다 K명씩, 총 S×K명만 모아 다시 상위 K명을 뽑으면 돼요. 13장 답변에서 본 **힙으로 top-k 합치기**와 같은 원리예요. (→ [13장 답변 3번](../Ch13/answers.md#3-노드별-top-k-목록은-트라이를-만들-때-어떻게-채우나요-힙heap은-어디에-쓰나요))

**특정 사용자 순위도 구할 수 있어요.** 모든 샤드에 `ZCOUNT key (내점수 +inf`를 보내 더하면 "나보다 높은 사람 수"가 나와요. 각 샤드에서 O(log N)이에요. 사이트의 "간단한 방법이 없다"는 표현은 이 점에서 과장이라 notes에 검토를 추가했어요.

```python
import heapq, random, zlib

rng = random.Random(3)
S, K = 8, 10
users = {f"player{i}": rng.randint(0, 5000) for i in range(50_000)}

shards = [dict() for _ in range(S)]           # 해시 파티션: user_id 해시로 샤드 결정
for u, s in users.items():
    shards[zlib.crc32(u.encode()) % S][u] = s

def zrevrange_top(shard, k):                  # 각 샤드의 ZRANGE key 0 k-1 REV WITHSCORES
    return heapq.nlargest(k, ((s, u) for u, s in shard.items()))

# scatter: 샤드마다 상위 K명 / gather: S*K명 중 상위 K명
gathered = [x for sh in shards for x in zrevrange_top(sh, K)]
top = heapq.nlargest(K, gathered)
truth = heapq.nlargest(K, ((s, u) for u, s in users.items()))
print("샤드별 인원:", [len(sh) for sh in shards])
print(f"가져온 후보 {len(gathered)}명 -> 상위 {K}명이 전체 정렬과 같음:", top == truth)

# 특정 사용자의 정확한 순위: 모든 샤드에 ZCOUNT key (내점수 +inf 를 보내 합산
me = "player123"
mine = users[me]
by_shard = [sum(1 for s in sh.values() if s > mine) for sh in shards]   # 샤드별 ZCOUNT 결과
print(f"{me} 점수 {mine}: 샤드별 ZCOUNT {by_shard} -> 공동 순위 {sum(by_shard) + 1}")
print("전체 정렬로 구한 공동 순위:", sum(1 for s in users.values() if s > mine) + 1)
```

실행 결과:
```
샤드별 인원: [6250, 6249, 6251, 6250, 6251, 6250, 6250, 6249]
가져온 후보 80명 -> 상위 10명이 전체 정렬과 같음: True
player123 점수 4879: 샤드별 ZCOUNT [150, 156, 145, 142, 149, 150, 161, 151] -> 공동 순위 1205
전체 정렬로 구한 공동 순위: 1205
```

**그래도 고정 파티션을 선호하는 이유**

| | 해시 파티션 | 비용 |
|---|---|---|
| 상위 10명 | S개 샤드 × 10명 | 요청 S번, **가장 느린 샤드**가 응답 시간을 정해요 |
| 내 순위 | S개 샤드에 `ZCOUNT` | 요청 S번. 고정 파티션은 샤드 1개 + `ZCARD` 몇 번 |
| 주변 순위 (위아래 4명) | **어려워요.** 내 점수 근처를 각 샤드에서 4명씩 가져와 합쳐야 해요 | 요청 S번 + 병합 |
| 상위 K, K가 클 때 | 샤드마다 K명씩 → S×K 전송 | 1,000등까지면 샤드 100개에서 10만 건 |

- 꼬리 지연(tail latency)이 문제예요. 샤드 하나의 p99가 1ms라도 샤드 100개 중 **가장 느린 하나**를 기다리면 전체 p99가 훨씬 나빠져요. 샤드 수가 늘수록 지연이 는다는 notes 설명이 이 뜻이에요.
- 상위 10명은 모두가 같은 결과라 **몇 초마다 한 번 계산해 캐시**하면 분산-수집 비용이 거의 사라져요. 실시간 요구와 타협할 지점이에요.
- 샤드들을 같은 순간에 읽지 않으니, 점수가 바뀌는 중에는 합친 결과가 **어느 한 순간의 정확한 스냅숏은 아니에요.** 순위표에서는 보통 괜찮아요.

(출처: [Redis ZCOUNT 문서](https://redis.io/docs/latest/commands/zcount/), [Dean & Barroso, "The Tail at Scale" (2013)](https://research.google/pubs/the-tail-at-scale/))

---

## 13. 정확한 순위 대신 백분위나 근사 순위는 어떻게 계산하나요?

책은 크론 작업이 점수 분포를 분석해 "상위 몇 %"를 알려 주는 방법을 제안했어요. (→ [notes.md 「대안: NoSQL」](notes.md#대안-nosql-alternative-solution-nosql))

**이 장의 점수는 근사가 필요 없을 수도 있어요.** 점수가 "이긴 횟수"라서 범위가 작아요. 하루 평균 10경기면 한 달 약 300경기이고, 아주 많이 하는 사람도 수천 점 수준이에요(아래 예시는 최대 300점으로 잡았어요). **서로 다른 점수가 수백~수천 개뿐**이니, 점수마다 인원을 세는 **히스토그램**을 두면 정확한 공동 순위를 바로 계산할 수 있어요.

- 저장: Redis 해시 `hist:feb_2021`에 `점수 → 인원`. 1승하면 옛 칸 −1, 새 칸 +1을 Lua로 묶어요.
- 순위: `나보다 높은 점수 칸들의 합 + 1`. 칸 수가 (최대 점수 + 1)개로 고정이에요.
- 사용자가 몇 억 명이 돼도 히스토그램 크기는 그대로예요. 샤딩한 뒤에도 **샤드별 히스토그램을 더하기만** 하면 돼요.

```python
import random
from itertools import accumulate

rng = random.Random(5)
MAX = 300                                   # 예시로 잡은 최대 승수 (하루 평균 10경기 x 30일)
count = [0] * (MAX + 1)                     # count[s] = 지금 s점인 사람 수 (Redis라면 HINCRBY hist s 1)
score = {}
for i in range(1_000_000):
    s = min(MAX, int(rng.expovariate(1 / 25)))
    score[f"u{i}"] = s
    count[s] += 1

def win(u):                                 # 1승: 옛 칸 -1, 새 칸 +1 (원자적으로 해야 함)
    s = score[u]
    count[s] -= 1
    score[u] = min(MAX, s + 1)
    count[score[u]] += 1

for u in rng.sample(list(score), 1000):
    win(u)

higher = list(accumulate(reversed(count)))[::-1]   # higher[s] = s점 이상인 사람 수
total = higher[0]

def shared_rank(s):                         # 정확한 공동 순위 = (s보다 높은 사람 수) + 1
    return (higher[s + 1] if s < MAX else 0) + 1

for u in ["u1", "u2", "u3"]:
    s = score[u]
    exact = sum(1 for v in score.values() if v > s) + 1
    print(f"{u}: 점수 {s:>3}  히스토그램 순위 {shared_rank(s):>7,}  전체 정렬 순위 {exact:>7,}  상위 {100 * higher[s] / total:.1f}%")

cut = {p: next(s for s in range(MAX, -1, -1) if higher[s] >= total * p / 100) for p in (1, 10, 50)}
print("상위 1%/10%/50% 커트라인 점수:", cut[1], cut[10], cut[50])
```

실행 결과:
```
u1: 점수  33  히스토그램 순위 256,441  전체 정렬 순위 256,441  상위 26.7%
u2: 점수  39  히스토그램 순위 201,758  전체 정렬 순위 201,758  상위 21.0%
u3: 점수  71  히스토그램 순위  56,524  전체 정렬 순위  56,524  상위 5.9%
상위 1%/10%/50% 커트라인 점수: 115 57 17
```

**점수 종류가 많을 때 (실수 점수, 수백만 가지 값)**

| 방법 | 정확도 | 비고 |
|---|---|---|
| **구간 히스토그램** (점수를 100칸으로 묶기) | 같은 칸 안에서만 오차 | 칸 경계는 분위수로 정해요. 칸 안은 선형 보간 |
| **크론으로 분위수 표 만들기** (책의 방법) | 표를 만든 시점 기준 | 실시간이 아니라서 "상위 10%" 같은 거친 표시에 맞아요 |
| **t-digest** (Redis `TDIGEST.REVRANK`) | 꼬리(상위권)에서 특히 정확 | 관측값을 **추가만** 할 수 있어요. 점수가 올라 옛 값을 지워야 하는 순위표에는 직접 맞지 않아서, "시즌 최종 점수 분포"나 "경기별 점수 분포" 같은 데 써요 |
| **혼합** | 상위권은 정확, 나머지는 근사 | notes 보충에 있는 실무 방식. 상위 1만 명만 정렬 집합에 두고 나머지는 히스토그램 |

> 💡 보충: 샘플링하면 메모리를 더 줄일 수 있지만, 순위표는 사용자가 **자기 숫자를 확인하는** 기능이라 오차가 눈에 띄어요. 히스토그램처럼 정확하면서 작은 방법이 먼저예요. 비슷한 샘플링 오차 논의는 13장 답변에 있어요. (→ [13장 답변 7번](../Ch13/answers.md#7-데이터-샘플링n개-중-1개만-기록을-하면-순위가-틀어지지-않나요))

(출처: [Redis TDIGEST.REVRANK 문서](https://redis.io/docs/latest/commands/tdigest.revrank/), [Redis t-digest 문서](https://redis.io/docs/latest/develop/data-types/probabilistic/t-digest/), [Redis HINCRBY 문서](https://redis.io/docs/latest/commands/hincrby/))

---

## 14. DynamoDB로 순위표를 만들면 비용과 한계는 무엇인가요? 쓰기 샤드 수는 어떻게 정하나요?

GSI(순위표 이름 + 점수 정렬 키), 핫 파티션, 쓰기 샤딩, 파티션 수 트레이드오프는 notes에 있어요. (→ [notes.md 「대안: NoSQL」](notes.md#대안-nosql-alternative-solution-nosql)) 여기서는 **AWS 공식 문서의 숫자**로 계산해요.

**알아둘 공식 수치**
- 파티션 하나는 **초당 읽기 3,000 단위, 쓰기 1,000 단위**까지 낼 수 있어요. 쓰기 1단위 = 1KB 이하 항목 1번.
- GSI는 **비동기로, 결과적 일관성**으로 갱신돼요. 보통 1초 안에 반영되지만 늦을 수 있어요. GSI 조회는 강한 일관성 읽기를 지원하지 않아요.
- GSI의 **키 속성(여기선 score)이 바뀌면 GSI에 쓰기가 2번**(옛 항목 삭제 + 새 항목 쓰기) 일어나요. 순위표는 점수가 계속 바뀌니 매 갱신이 GSI 쓰기 2번이에요.
- GSI 쓰기 용량이 모자라면 **원본 테이블 쓰기까지 막혀요(throttling).**
- Query는 결과에 담는 속성이 아니라 **읽은 항목 크기로** 용량을 소모하고, 한 번에 **최대 1MB**만 읽어요.

```python
import math

PART_WCU = 1000                      # DynamoDB 파티션 하나의 쓰기 한도(초당 1KB 쓰기 1,000번)
def shards_needed(peak_updates, headroom=0.5):
    gsi_wcu = peak_updates * 2       # 점수(GSI 정렬 키)가 바뀌면 GSI에 삭제 1 + 쓰기 1
    return gsi_wcu, math.ceil(gsi_wcu / (PART_WCU * headroom))   # 한도의 50%만 쓰도록 여유

for name, peak in [("책 규모 (피크 2,500/초)", 2_500), ("100배 (피크 25만/초)", 250_000)]:
    wcu, n = shards_needed(peak)
    print(f"{name}: GSI 쓰기 {wcu:,} WCU/초 -> 쓰기 샤드 최소 {n}개, 상위 10명 조회 = Query {n}번 + 병합")

# 특정 사용자 순위를 '나보다 점수 높은 항목 수 세기'로 구하면 읽는 양
items_above, item_bytes = 1_000_000, 100   # 나보다 위에 100만 명, 인덱스 항목 약 100B
rcu = math.ceil(items_above * item_bytes / 4096) * 0.5   # GSI 읽기는 결과적 일관성: 4KB당 0.5 RCU
pages = math.ceil(items_above * item_bytes / 1_048_576)  # Query 한 번은 최대 1MB
print(f"100만 명 위에 있는 사용자 순위 1번 계산: 약 {rcu:,.0f} RCU, Query 페이지 {pages}번")
```

실행 결과:
```
책 규모 (피크 2,500/초): GSI 쓰기 5,000 WCU/초 -> 쓰기 샤드 최소 10개, 상위 10명 조회 = Query 10번 + 병합
100배 (피크 25만/초): GSI 쓰기 500,000 WCU/초 -> 쓰기 샤드 최소 1000개, 상위 10명 조회 = Query 1000번 + 병합
100만 명 위에 있는 사용자 순위 1번 계산: 약 12,208 RCU, Query 페이지 96번
```

**읽는 법**
- 책 규모에서도 GSI 파티션 키 `chess#2020-02` 하나로는 **쓰기 한도를 넘어요.** 그래서 쓰기 샤딩이 "선택"이 아니라 **필수**예요. 여유를 두면 샤드 10개 정도가 필요하고, 상위 10명은 Query 10번을 합쳐요.
- 100배 규모면 샤드가 1,000개라 상위 10명 한 번에 Query 1,000번이에요. 이건 캐시 없이 실시간으로 할 수 없어요.
- **내 순위**를 "나보다 점수 높은 항목 수 세기"로 구하면 위에 있는 사람 수만큼 읽어야 해요. 하위권 사용자 한 명의 순위에 RCU 수천~수만이 들어요. Redis의 O(log N)과 가장 크게 다른 점이고, 책이 "NoSQL은 정확한 순위가 어렵다 → 백분위"로 간 이유예요.
- 샤드 번호는 notes처럼 `user_id % N`으로 **계산할 수 있게** 해야 특정 사용자 항목을 다시 찾을 수 있어요. AWS 문서도 무작위 접미사보다 **계산된 접미사**를 권해요.

**다른 저장소와 비교**

| 저장소 | 상위 K | 특정 사용자 순위 | 메모 |
|---|---|---|---|
| Redis 정렬 집합 | O(log N + K) | O(log N) | 메모리 기반, 원본은 따로 |
| DynamoDB (GSI + 쓰기 샤딩) | 샤드 수만큼 Query | 위에 있는 항목 수만큼 읽기 | 관리형, 쓰기 확장 쉬움 |
| Cassandra (파티션 + 정렬 키) | 파티션 하나 읽기 | 카운트가 비쌈 | DynamoDB와 비슷한 한계 |
| 관계형 DB (인덱스) | 인덱스 + LIMIT | `COUNT(*)`가 O(위에 있는 행 수) | 소규모면 충분 (notes) |

(출처: [DynamoDB 파티션 키 설계 모범 사례](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-partition-key-design.html), [DynamoDB 쓰기 샤딩](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-partition-key-sharding.html), [DynamoDB GSI 문서](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/GSI.html), [DynamoDB Query 문서 (용량, 1MB)](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Query.Other.html))

---

## 15. 친구끼리만 비교하는 친구 순위표는 어떻게 만드나요?

사이트에는 없는 주제예요. 전체 순위표와 달리 **사용자마다 순위표가 다르다**는 게 핵심이에요. 친구 관계 저장은 11장 답변의 소셜 그래프 논의를 참고하세요. (→ [11장 답변 9번](../Ch11/answers.md#9-소셜-그래프는-꼭-그래프-db에-저장해야-하나요-관계형-db로는-안-되나요))

**방법 비교**

| 방법 | 동작 | 장점 | 단점 |
|---|---|---|---|
| **읽을 때 계산** | 친구 목록을 가져와 전체 순위표에 `ZMSCORE key 친구1 친구2 ...` → 애플리케이션에서 정렬 | 쓰기 추가 없음, 항상 최신 | 친구 수 F에 대해 O(F) + 정렬. 친구가 수천 명이면 무거워요 |
| **쓸 때 퍼뜨리기** | 내 점수가 오르면 **친구들 각자의** `friends_lb:{친구}`에 `ZADD` | 읽기는 O(log F) | 1승마다 친구 수만큼 쓰기. 11장 팬아웃과 같은 문제 |
| **주기적으로 만들기** | 몇 분마다 활동 중인 사용자의 친구 순위표를 계산해 캐시 | 부하 예측 가능 | 실시간이 아님 |

- 친구 수에 상한이 있는 게임(예: 수백 명)이면 **읽을 때 계산**이 가장 단순해요. `ZMSCORE`는 요청한 member 수만큼만 일해요. 친구 100명이면 O(100)이라 아주 가벼워요.
- 친구가 128명 이하이면 친구 순위표는 Redis가 **listpack**으로 저장해요. 쓸 때 퍼뜨리는 방식으로 키가 수백만 개가 돼도 키 하나가 작아서 메모리 효율이 좋아요. (→ 1번)
- 친구 추가·삭제, 차단이 바로 반영돼야 하면 읽을 때 계산이 유리해요. 미리 만든 순위표는 관계가 바뀔 때 고쳐야 해요.
- 상용 서비스도 이 둘을 따로 제공해요. Google Play 게임즈 서비스는 순위표마다 **공개(public)와 소셜(social) 버전**을 따로 보여 주고, 각각에 플레이어 기준 주변 점수 조회도 제공해요.

(출처: [Redis ZMSCORE 문서](https://redis.io/docs/latest/commands/zmscore/), [Google Play 게임즈 서비스 순위표 문서](https://developer.android.com/games/pgs/leaderboards))

---

## 16. 점수 조작(치트)은 어떻게 막나요? 서버는 무엇을 검증해야 하나요?

점수 갱신 API를 게임 서버 전용 내부 API로 두고, 근본 원칙이 **"클라이언트를 믿지 않는다"**라는 검토는 notes에 있어요. (→ [notes.md 「대안: 클라이언트가 직접 점수를 갱신하면?」](notes.md#대안-클라이언트가-직접-점수를-갱신하면))

**검증을 층으로 나눠요**

| 층 | 무엇을 | 예시 |
|---|---|---|
| **1. 결과를 서버가 판정** | 승패를 클라이언트가 보고하지 않게 해요 | 서버 권위(server-authoritative) 게임. 원서 표현으로 "게임 로직을 서버가 관리하면 승리를 서버가 자동 기록" |
| **2. 점수 갱신 경로 보호** | 내부 API는 서비스 간 인증으로만 호출 | 서비스 간 mTLS, 게이트웨이에서 외부 차단 |
| **3. 값의 범위 검사** | 물리적으로 불가능한 값 거절 | 승리 1번에 +1만 허용, **하루 승수 ≤ 하루 경기 수**, 경기 시간이 최소 시간보다 짧으면 의심 |
| **4. 중복·재전송 차단** | 같은 결과를 여러 번 보내기 | 경기 ID 멱등성 (→ 9번) |
| **5. 클라이언트 무결성** | 변조된 앱·에뮬레이터 감지 (클라이언트가 결과를 내는 게임일 때) | Android Play Integrity API, Apple App Attest |
| **6. 사후 탐지와 제거** | 통계로 이상치 찾기 | 승률·점수 증가 속도가 분포의 극단인 계정 검토 후 `ZREM`, 보상 회수 |

- **완전히 막을 수는 없어요.** 클라이언트에서 결과가 나오는 게임(싱글 플레이 점수 등)은 결국 사용자 기기에서 계산되니, 범위 검사·무결성 검사·사후 탐지로 **비용을 높이는** 게 현실적인 목표예요.
- 상용 서비스도 같은 층을 써요. Google Play 게임즈 서비스 순위표는 **점수 하한·상한 설정**으로 명백히 조작된 점수를 버리고, **순위표 변조 방지(tamper protection)** 기능으로 의심 점수를 자동으로 숨기며, 관리 API(`Players.hide`)로 특정 플레이어를 순위표에서 숨길 수 있어요.
- **숨기기 vs 지우기:** 의심 점수를 바로 지우면 오탐일 때 되돌리기 어려워요. 순위표에서만 빼고(`ZREM`) 원본 기록은 남겨 두면 검토 후 복구할 수 있어요. 이때 8번의 재구성 스크립트가 "숨긴 사용자 제외"를 알아야 해요.
- **순위표 자체가 공격 표적**이기도 해요. 상위 10명 프로필(이름·사진)은 모두에게 보이니, 욕설 닉네임이나 광고성 이름도 검사 대상이에요.

(출처: [Google Play 게임즈 서비스 순위표 문서 (Limits, tamper protection)](https://developer.android.com/games/pgs/leaderboards), [Android Play Integrity API](https://developer.android.com/google/play/integrity/overview), [Apple: Establishing your app's integrity](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity))

---

## 17. 순위가 바뀌면 사용자 화면에 실시간으로 밀어 주려면 어떻게 하나요?

책의 설계는 사용자가 순위표를 **조회할 때** 최신 값을 주는 방식(pull)이에요. "실시간"을 밀어 주기(push)까지 넓히면 아래를 정해야 해요. 웹소켓·SSE·폴링 선택은 12장 답변에 있어요. (→ [12장 답변 1번](../Ch12/answers.md#1-폴링-롱-폴링-sse-웹소켓은-각각-언제-쓰나요-채팅에-웹소켓이-꼭-필요한가요))

**무엇을 밀어 줄지부터 줄여요.** 1승이 일어날 때마다 2,500만 명의 순위가 동시에 바뀔 수 있어요(내 아래 사람들이 모두 한 칸씩 밀려요). 그래서 "모든 순위 변화를 모두에게"는 불가능하고, 의미 있는 이벤트만 골라요.

| 이벤트 | 받는 사람 | 방법 |
|---|---|---|
| **상위 10명 변화** | 순위표 화면을 열어 둔 사람 모두 | 갱신 후 상위 10명이 바뀌었는지 비교 → 바뀌었으면 채널에 발행. **초당 1번 정도로 묶어서** 보내요 |
| **내 순위 변화** | 나 | 내 점수가 바뀔 때 새 순위를 응답에 같이 줘요(`ZINCRBY` 직후 `ZREVRANK`). 남 때문에 밀리는 건 화면을 볼 때 다시 조회 |
| **"친구가 나를 추월"** | 추월당한 친구 | 친구 순위표(15번)에서 순서가 바뀐 경우만 알림. 앱 밖이면 푸시 알림 (→ [10장 notes](../Ch10/notes.md)) |

**전달 경로**
- 순위표 서비스 → **Redis Pub/Sub** → 웹소켓 서버들 → 클라이언트. Redis Pub/Sub는 **최대 한 번(at-most-once)** 전달이라 구독자가 잠깐 끊기면 그동안 메시지는 사라져요. 순위표처럼 **최신 값만 중요한** 데이터라면 괜찮아요. 재접속하면 최신 상위 10명을 다시 조회하면 되니까요.
- 놓치면 안 되는 이벤트(보상 지급 등)는 **Redis Streams**나 Kafka처럼 저장되는 경로를 써요.
- 키스페이스 알림(keyspace notification)으로 `ZINCRBY`마다 `zincr` 이벤트를 받을 수도 있지만, **기본으로 꺼져 있고** 역시 발사 후 망각(fire and forget)이에요. 순위표 서비스가 직접 발행하는 게 제어하기 쉬워요.
- 대규모 Redis Pub/Sub 운영(채널 수, 구독자 분산)은 17장 notes에 자세히 있어요. (→ [17장 notes 「Redis pub/sub 확장 상세」](../Ch17/notes.md#redis-pubsub-확장-상세-scaling-deep-dive-on-redis-pubsub))

**규모 감각:** 피크에 순위표 화면을 열어 둔 사람이 10만 명이고 상위 10명 변화를 초당 1번씩 보내면 초당 10만 메시지예요. 웹소켓 서버 여러 대로 나눠야 하는 규모라서, **몇 초 간격으로 묶어 보내기**와 **화면을 보고 있는 사람에게만 보내기**가 가장 효과적인 절약이에요.

(출처: [Redis Pub/Sub 문서 (전달 보장)](https://redis.io/docs/latest/develop/pubsub/), [Redis 키스페이스 알림 문서](https://redis.io/docs/latest/develop/pubsub/keyspace-notifications/), [Redis Streams 문서](https://redis.io/docs/latest/develop/data-types/streams/))
