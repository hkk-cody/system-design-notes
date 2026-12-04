# Chapter 4 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md)

---

## 1. 처리율 제한 장치는 어디에 두나요? 클라이언트, 서버, 미들웨어(API 게이트웨이)는 각각 어떤 차이가 있나요?

세 위치의 기본 비교와 원서의 배치 가이드라인은 notes에 있어요. (→ [notes.md 「어디에 둘까?」](notes.md#어디에-둘까-placement-options), [「배치 가이드라인」](notes.md#배치-가이드라인-guidelines-for-placement))

여기서는 **"한 곳만 고르는 게 아니라 여러 겹으로 둔다"**는 실무 관점을 더해요.

| 계층 | 막는 대상 | 예시 |
|---|---|---|
| **네트워크 계층 (L3/L4)** | IP 단위의 대량 트래픽, DDoS | 클라우드 DDoS 방어, 방화벽, Linux `iptables` |
| **에지 / API 게이트웨이** | 인증 전후의 IP·API 키 단위 남용 | AWS API Gateway, Kong, NGINX `limit_req`, Envoy |
| **애플리케이션 (서버 코드)** | 비즈니스 규칙 ("하루에 글 10개", "결제 시도 5회") | 서비스 안의 미들웨어나 라이브러리 |
| **클라이언트** | 서버를 지키는 용도가 **아니에요.** 내 앱이 불필요하게 요청을 쏟아내지 않게 하는 예의 | SDK 안의 요청 큐, 디바운스 |

**왜 여러 겹인가요?**
- 바깥 계층일수록 **싸고 빠르게** 막지만, 요청 내용을 잘 몰라요. IP밖에 모르는 방화벽은 "이 사용자가 오늘 글을 몇 개 썼는지" 알 수 없어요.
- 안쪽 계층일수록 **정교한 규칙**을 걸 수 있지만, 거기까지 온 요청은 이미 자원을 썼어요.
- 그래서 **거친 제한은 바깥에서, 세밀한 제한은 안쪽에서** 해요.

**클라이언트 측 제한이 쓸모없는 건 아니에요.** 서버를 지키는 수단으로는 믿을 수 없을 뿐이에요. 정상 클라이언트가 서버 한도를 존중하도록 돕는 용도로는 유용해요. (→ 15번)

---

## 2. 토큰 버킷은 어떻게 동작하고, 버킷 크기와 토큰 공급률은 어떻게 정하나요?

동작 원리와 장단점은 notes에 있어요. (→ [notes.md 「1. 토큰 버킷」](notes.md#1-토큰-버킷-token-bucket))

**두 파라미터의 의미**

| 파라미터 | 의미 | 정하는 기준 |
|---|---|---|
| **토큰 공급률 (refill rate)** | 오래 봤을 때의 **평균 처리율** | 서버가 꾸준히 버틸 수 있는 처리량, 요금제에서 약속한 한도 |
| **버킷 크기 (capacity)** | 한 번에 몰아서 보낼 수 있는 **최대 버스트** | 정상 사용자가 한순간에 보내는 요청 수 (예: 페이지 하나 열 때 API 10개 호출) |

**예:** 공급률 1개/초, 버킷 크기 5
- 한동안 쉬었다면 **한순간에 5개**까지 통과해요.
- 계속 보내면 결국 **초당 1개**로 맞춰져요.
- 어떤 T초 동안이든 통과하는 요청은 최대 **5 + 1 × T개**예요.

**구현 팁: 공급기(refiller)는 필요 없어요.** 그림처럼 토큰을 채우는 별도 스레드를 돌리면 버킷이 수백만 개일 때 감당이 안 돼요. 대신 **요청이 올 때 "마지막으로 본 시각부터 지금까지" 쌓였을 토큰을 한 번에 계산**해요. 버킷마다 `토큰 수`와 `마지막 갱신 시각` 두 값만 저장하면 돼요.

```python
import time

class TokenBucket:
    def __init__(self, capacity, refill_rate, clock=time.monotonic):
        self.capacity = capacity        # 버킷 크기 = 한 번에 허용할 최대 버스트
        self.refill_rate = refill_rate  # 초당 채울 토큰 수 = 평균 처리율
        self.tokens = capacity          # 처음엔 가득 찬 상태로 시작
        self.clock = clock
        self.last = clock()

    def allow(self, cost=1):
        now = self.clock()
        # 공급기(refiller) 스레드 없이, 요청이 올 때 "지난 시간만큼" 한꺼번에 채워요.
        self.tokens = min(self.capacity,
                          self.tokens + (now - self.last) * self.refill_rate)
        self.last = now
        if self.tokens >= cost:
            self.tokens -= cost
            return True
        return False

# 시험: 가짜 시계로 시간 흐름을 흉내 내요.
t = [0.0]
bucket = TokenBucket(capacity=5, refill_rate=1, clock=lambda: t[0])

print([bucket.allow() for _ in range(8)])  # t=0: 한꺼번에 8개
t[0] = 2.0
print([bucket.allow() for _ in range(3)])  # t=2: 2초 동안 토큰 2개 채워짐
t[0] = 60.0
print([bucket.allow() for _ in range(8)])  # t=60: 오래 쉬어도 최대 5개까지만
```

실행 결과:
```
[True, True, True, True, True, False, False, False]
[True, True, False]
[True, True, True, True, True, False, False, False]
```

- 처음 8개 중 **5개만** 통과해요(버스트 = 버킷 크기).
- 2초 뒤에는 토큰이 2개 채워져서 **2개만** 통과해요.
- 1분을 쉬어도 토큰은 **버킷 크기(5)를 넘지 않아요.** 오래 쉬었다고 한도가 무한정 쌓이지 않아요.

**`cost` 인자:** 요청마다 비용을 다르게 매길 수 있어요. 무거운 검색 API는 토큰 5개, 가벼운 조회는 1개처럼요. 이 구조는 분산 환경에서도 그대로 Redis Lua 스크립트로 옮길 수 있어요. (→ 7번)

**튜닝이 어려운 이유:** 버킷이 너무 크면 순간 폭주를 서버가 못 버티고, 너무 작으면 정상 사용자의 짧은 몰림까지 막아요. 그래서 실제 트래픽 분포를 보고 정하고, **관찰 모드로 먼저 돌려 본 뒤** 적용해요. (→ 14번)

---

## 3. 누출 버킷은 토큰 버킷과 무엇이 다른가요? 둘 다 "버킷"인데 버스트를 다르게 다루는 이유는?

notes의 누출 버킷은 원서처럼 **FIFO 큐**로 구현한 형태예요. (→ [notes.md 「2. 누출 버킷」](notes.md#2-누출-버킷-leaking-bucket))

**사실 "누출 버킷"에는 두 가지 버전이 있어요.** 헷갈림의 원인이 여기에 있어요.

| 버전 | 버킷의 정체 | 동작 | 토큰 버킷과의 관계 |
|---|---|---|---|
| **큐 (queue) 버전** (원서·notes) | 요청이 실제로 들어가 기다리는 **큐** | 요청을 큐에 넣고 **고정 속도로 꺼내 처리**해요. 큐가 차면 버려요. | 출력이 **항상 일정**해요. 버스트가 와도 내보내는 속도는 그대로예요. |
| **미터 (meter) 버전** | 요청과 떨어져 있는 **카운터** | 요청마다 물을 붓고, 물은 일정 속도로 새요. 넘치면 그 요청은 거절해요. 통과한 요청은 **바로** 처리해요. | 토큰 버킷과 **정확히 같은 결과**예요(거울상). "물을 붓는다" = "토큰을 꺼낸다"예요. |

(출처: [Wikipedia: Leaky bucket](https://en.wikipedia.org/wiki/Leaky_bucket) — "The leaky bucket as a meter is exactly equivalent to (a mirror image of) the token bucket algorithm")

**그래서 정확한 차이는 "토큰 버킷 vs 누출 버킷"이 아니라 "즉시 통과 vs 큐에서 대기"예요.**

| | 토큰 버킷 (= 미터 버전 누출 버킷) | 큐 버전 누출 버킷 |
|---|---|---|
| 버스트가 오면 | 토큰이 남은 만큼 **즉시** 통과 | 큐에 넣고 **천천히** 처리 |
| 서버가 받는 트래픽 | 순간적으로 몰릴 수 있어요 | **항상 일정** (traffic shaping) |
| 사용자 체감 | 빠르거나, 바로 거절되거나 | 큐에서 **기다리느라 느려질** 수 있어요 |
| 어울리는 곳 | API 호출 한도 | 외부 시스템에 일정 속도로 보내야 할 때 (예: 메일·SMS 발송, 속도 제한이 엄격한 외부 API 호출) |

**실제 예: NGINX `limit_req`.** 문서에 "leaky bucket" 방식이라고 적혀 있고, 두 버전을 옵션으로 오갈 수 있어요.
- `burst=5` → 초과 요청을 **최대 5개까지 지연(대기)**시켜서 정해진 속도로 처리해요. 큐 버전에 가까워요.
- `burst=5 nodelay` → 초과 요청을 **기다리게 하지 않고 바로 처리**해요. 버스트 한도를 넘는 요청만 거절해요. 미터(= 토큰 버킷) 버전에 가까워요.
- 거절 시 기본 상태 코드는 **503**이고, `limit_req_status 429;`로 바꿀 수 있어요.

(출처: [NGINX `ngx_http_limit_req_module` 문서](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html))

---

## 4. 고정 윈도 카운터의 경계 문제는 정확히 무엇이고, 최대 몇 배까지 통과하나요?

그림과 기본 설명은 notes에 있어요. (→ [notes.md 「3. 고정 윈도 카운터」](notes.md#3-고정-윈도-카운터-fixed-window-counter))

**핵심:** 카운터는 **달력처럼 잘린 구간**(0:00~0:59, 1:00~1:59 …)마다 따로 세요. 그런데 사용자가 느끼는 "1분"은 **아무 시점에서 시작하는 60초**예요. 두 구간에 걸친 60초는 어느 카운터도 통째로 보지 않아요.

**최악의 경우:** 한도가 N이면, 윈도 A의 **끝부분**에 N개, 윈도 B의 **시작부분**에 N개를 보내면 아주 짧은 시간에 **2N개**가 통과해요. 각 윈도 기준으로는 둘 다 한도 안이에요. 그래서 **최대 2배**예요. 3배 이상은 안 돼요. 어떤 60초 구간이든 고정 윈도 2개에만 걸치기 때문이에요.

```python
from collections import defaultdict

LIMIT, WINDOW = 5, 60          # 분당 5개
counters = defaultdict(int)    # 윈도 번호 -> 카운터

def allow(ts):
    w = ts // WINDOW           # 윈도 번호 (0 = 0:00~0:59, 1 = 1:00~1:59 ...)
    if counters[w] >= LIMIT:
        return False
    counters[w] += 1
    return True

# 0:50~0:54에 5개, 1:00~1:04에 5개 (초 단위)
reqs = [50, 51, 52, 53, 54, 60, 61, 62, 63, 64]
passed = [ts for ts in reqs if allow(ts)]
print("통과:", len(passed), "개")

# 아무 60초 구간 [s, s+60)에서 통과한 요청 수의 최댓값
worst = max(sum(s <= ts < s + WINDOW for ts in passed) for s in range(0, 120))
print("어떤 60초 구간의 최대 통과 수:", worst)
```

실행 결과:
```
통과: 10 개
어떤 60초 구간의 최대 통과 수: 10
```

분당 5개 한도인데 **15초 사이에 10개**가 모두 통과했어요.

**이게 늘 문제인가요?**
- **문제가 되는 경우:** 한도가 **서버 보호용**이고 윈도가 길 때예요. 예를 들어 "시간당 10,000개"면 정각 앞뒤로 20,000개가 몰릴 수 있어요.
- **괜찮은 경우:** "하루 100건 무료"처럼 **요금·쿼터** 성격일 때예요. 사용자 입장에서 "자정에 초기화"가 오히려 이해하기 쉬워요. notes의 장점("매시 정각에 한도 초기화")이 이 경우예요.

**완화 방법:** 윈도를 짧게 쪼개거나(분당 60 → 초당 1 + 분당 60을 함께), 이동 윈도 방식으로 바꿔요. (→ 5번)

---

## 5. 이동 윈도 로그와 이동 윈도 카운터는 경계 문제를 어떻게 해결하나요? 정확도와 메모리는 어떻게 다른가요?

두 알고리즘의 동작은 notes에 있어요. (→ [notes.md 「4. 이동 윈도 로그」](notes.md#4-이동-윈도-로그-sliding-window-log), [「5. 이동 윈도 카운터」](notes.md#5-이동-윈도-카운터-sliding-window-counter))

**해결 원리:** 둘 다 윈도를 달력에 고정하지 않고 **"지금부터 거꾸로 60초"**로 매번 다시 잡아요.
- **로그:** 그 60초 안의 요청을 **실제로 다 기록해서** 정확히 세요.
- **카운터:** 직전 고정 윈도의 개수에 겹치는 비율을 곱해 **추정**해요.

| | 이동 윈도 로그 | 이동 윈도 카운터 |
|---|---|---|
| 저장하는 것 | 요청마다 타임스탬프 | 카운터 2개 (직전, 현재) |
| 키 하나당 메모리 | **O(한도)** — 분당 1,000개 한도면 최대 1,000개 기록 | **O(1)** |
| 정확도 | 정확해요 | 근삿값이에요 (직전 윈도 요청이 고르게 퍼졌다고 가정) |
| 계산 비용 | 오래된 기록 삭제 + 개수 세기 | 곱셈 한 번 |

**코드로 비교하기:** 4번과 같은 경계 시나리오를 두 방식에 넣어 봐요.

```python
from collections import deque

class SlidingWindowLog:
    def __init__(self, limit, window):
        self.limit, self.window = limit, window
        self.log = deque()                       # 허용된 요청의 타임스탬프

    def allow(self, now):
        while self.log and self.log[0] <= now - self.window:
            self.log.popleft()                   # 윈도 밖의 옛 기록 삭제
        if len(self.log) < self.limit:
            self.log.append(now)
            return True
        return False

class SlidingWindowCounter:
    def __init__(self, limit, window):
        self.limit, self.window = limit, window
        self.curr_start, self.curr, self.prev = 0, 0, 0

    def allow(self, now):
        start = now - now % self.window          # 현재 고정 윈도의 시작
        if start != self.curr_start:             # 새 윈도로 넘어감
            # 바로 다음 윈도면 현재 값을 직전 값으로, 더 지났으면 0
            self.prev = self.curr if start - self.curr_start == self.window else 0
            self.curr, self.curr_start = 0, start
        overlap = 1 - (now - start) / self.window   # 직전 윈도와 겹치는 비율
        estimated = self.curr + self.prev * overlap
        if estimated < self.limit:
            self.curr += 1
            return True
        return False

# 1) 원서 예시: 분당 5개, 직전 1분 5개 + 현재 1분 3개, 현재 윈도의 30% 지점(18초)
c = SlidingWindowCounter(limit=5, window=60)
c.curr_start, c.prev, c.curr = 60, 5, 3
print("원서 예시(60+18초) 허용?", c.allow(78))   # 3 + 5*0.7 = 6.5 → 거절

# 2) 경계 문제 시나리오(0:50~0:54에 5개, 1:00~1:04에 5개)를 두 방식에 넣어 보기
reqs = [50, 51, 52, 53, 54, 60, 61, 62, 63, 64]
log, cnt = SlidingWindowLog(5, 60), SlidingWindowCounter(5, 60)
print("이동 윈도 로그  :", sum(log.allow(t) for t in reqs), "개 통과")
print("이동 윈도 카운터:", sum(cnt.allow(t) for t in reqs), "개 통과")
```

실행 결과:
```
원서 예시(60+18초) 허용? False
이동 윈도 로그  : 5 개 통과
이동 윈도 카운터: 6 개 통과
```

- 고정 윈도는 10개를 통과시켰는데(→ 4번), **로그는 정확히 5개**만 통과시켜요.
- **카운터는 6개**를 통과시켰어요. 1:01 시점에 "직전 윈도 5개 × 겹치는 비율 59/60 ≈ 4.92 < 5"로 추정해서 하나를 더 허용했기 때문이에요. 실제로는 직전 윈도의 5개가 모두 **끝부분(0:50~0:54)에 몰려 있어서** 1:01 기준 최근 60초 안에 5개가 다 들어 있었어요. 이게 "고르게 퍼졌다"는 가정에서 생기는 오차예요. 그래도 고정 윈도의 2배에 비하면 훨씬 작아요.

**구현 참고**
- 이 코드는 원서와 달리 로그에 **허용된 요청만** 기록해요. 거절된 요청까지 기록하면, 계속 두드리는 클라이언트는 영원히 풀리지 않을 수 있어요. (notes의 원서 방식과 차이 → [notes.md 「4. 이동 윈도 로그」 보충](notes.md#4-이동-윈도-로그-sliding-window-log))
- 카운터 방식은 "추정치 + 1 > 한도"로 판단하는 구현도 있어요. 경계 처리(`<` vs `<=`, 내림 여부)는 정하기 나름이에요.
- 분산 환경에서 로그 방식은 Redis 정렬 집합으로, 카운터 방식은 윈도별 키 2개로 구현해요. (→ 7번)

---

## 6. 트래픽이 한꺼번에 몰리면(버스트) 다섯 알고리즘은 각각 어떻게 반응하나요? 어떤 기준으로 골라야 하나요?

장단점 표는 notes에 있어요. (→ [notes.md 「3단계: 처리율 제한 알고리즘」](notes.md#3단계-처리율-제한-알고리즘-rate-limiting-algorithms)) 여기서는 **버스트가 왔을 때의 동작**에 초점을 맞춰요.

**상황:** 한동안 조용하던 사용자가 한순간에 요청을 한도보다 훨씬 많이 보내요.

| 알고리즘 | 그 순간 일어나는 일 | 버스트에 대한 태도 |
|---|---|---|
| **토큰 버킷** | 남은 토큰(최대 버킷 크기)만큼 **즉시 통과**, 나머지 거절 | **허용**해요. 크기를 버킷 크기로 조절해요. |
| **누출 버킷 (큐)** | 큐 크기만큼 받아 두고 **일정 속도로 천천히** 처리, 나머지 거절 | **흡수해서 평탄화**해요. 대신 지연이 생겨요. |
| **고정 윈도 카운터** | 현재 윈도 한도까지 즉시 통과 | 허용하지만, **윈도 경계에 걸치면 최대 2배**까지 통과해요. (→ 4번) |
| **이동 윈도 로그** | 최근 W초 안에 한도까지만 통과 | 어떤 W초 구간도 **한도를 넘지 않아요.** |
| **이동 윈도 카운터** | 직전 윈도 추정치를 빼고 남은 만큼 통과 | 대체로 한도를 지키고 급증을 **완화**해요. 약간의 오차가 있어요. (→ 5번) |

> 주의: notes의 ⚠️ 검토처럼, 이동 윈도 카운터는 버스트를 "허용"하는 알고리즘이 아니라 "완화"하는 쪽이에요. (→ [notes.md 「5. 이동 윈도 카운터」](notes.md#5-이동-윈도-카운터-sliding-window-counter))

**고르는 기준**

| 요구사항 | 추천 |
|---|---|
| 일반적인 API 한도, 짧은 몰림은 봐주고 싶다 | **토큰 버킷** |
| 뒤쪽 시스템이 **일정한 속도**로만 받을 수 있다 | **누출 버킷 (큐)** |
| "하루 100건", "매시 정각 초기화" 같은 **쿼터·요금제** | **고정 윈도 카운터** |
| 어떤 순간에도 한도를 **절대 넘으면 안 되고**, 한도가 작다 (예: 로그인 시도 분당 5회) | **이동 윈도 로그** |
| 사용자가 아주 많고 메모리를 아끼면서도 경계 문제는 피하고 싶다 | **이동 윈도 카운터** |

**실무에서는 섞어 써요.** 예를 들어 "초당 10개(토큰 버킷)이면서 하루 10,000개(고정 윈도)"처럼 **짧은 한도와 긴 한도를 함께** 걸어요. 짧은 한도로 순간 폭주를 막고, 긴 한도로 총량을 관리해요.

---

## 7. 분산 환경에서 경쟁 조건은 왜 생기고, Redis(INCR, Lua 스크립트, 정렬 집합)로 어떻게 막나요?

경쟁 조건이 생기는 과정과 해결책 목록은 notes에 있어요. (→ [notes.md 「분산 환경」](notes.md#분산-환경-distributed-environments))

**핵심:** 문제는 **"읽기 → 판단 → 쓰기"가 여러 단계**로 나뉘어 있다는 거예요. 그 사이에 다른 요청이 끼어들어요. 해결은 이 단계들을 **Redis 안에서 한 번에(원자적으로)** 처리하는 거예요.

| 방법 | 원자성 | 적합한 알고리즘 | 주의 |
|---|---|---|---|
| **`INCR` 하나만** | `INCR` 자체는 원자적 | 고정 윈도 | 처음 만든 키에 `EXPIRE`를 거는 단계가 따로 있어요. 그 사이에 앱이 죽으면 **만료 없는 키**가 남아요. |
| **`MULTI`/`EXEC`** | 묶은 명령들이 한 번에 실행 | 고정 윈도 (`INCR` + `EXPIRE`) | 트랜잭션 **안에서 결과를 보고 분기할 수 없어요.** "개수를 보고 넣을지 말지" 같은 판단은 안 돼요. |
| **Lua 스크립트 (`EVAL`)** | 스크립트 전체가 원자적으로 실행 | **모든 알고리즘** | 스크립트가 도는 동안 Redis 전체가 멈춰요. **짧게** 써야 해요. |
| **정렬 집합** | 명령 하나하나는 원자적 | 이동 윈도 로그 | 정렬 집합 자체가 원자성을 주는 건 아니에요. "삭제 → 개수 확인 → 추가"를 **Lua로 묶어야** 안전해요. |

Redis 공식 문서도 "스크립트가 실행되는 동안 서버의 다른 모든 활동이 막히므로, 스크립트의 효과는 전부 일어났거나 아직 하나도 안 일어난 상태"라고 설명해요. 그리고 `INCR` 문서에는 `INCR` 뒤 `EXPIRE`를 따로 부르면 키가 새는(leak) 경쟁 조건이 있어서 **Lua 스크립트로 묶으라고** 안내해요. (출처: [Redis Lua 스크립팅](https://redis.io/docs/latest/develop/programmability/eval-intro/), [Redis INCR 「Pattern: rate limiter」](https://redis.io/docs/latest/commands/incr/))

### 예 1: 고정 윈도 카운터 (Lua)

```lua
-- KEYS[1]: 카운터 키 (예: rl:user42:28888333 ← 윈도 번호를 키에 포함)
-- ARGV[1]: 윈도 길이(초)
local current = redis.call('INCR', KEYS[1])
if current == 1 then
  redis.call('EXPIRE', KEYS[1], ARGV[1])   -- 처음 만든 키에만 만료 설정
end
return current                              -- 앱에서 current <= 한도 이면 허용
```

### 예 2: 토큰 버킷 (Lua)

2번의 파이썬 코드와 같은 로직을 Redis 안으로 옮긴 거예요.

```lua
-- KEYS[1]: 버킷 키 (예: tb:user42)
-- ARGV[1]: 버킷 크기, ARGV[2]: 초당 공급률, ARGV[3]: 이번 요청 비용
local capacity = tonumber(ARGV[1])
local rate     = tonumber(ARGV[2])
local cost     = tonumber(ARGV[3])

-- 앱 서버 시계 대신 Redis 서버 시계를 써요 (서버마다 시계가 어긋나는 문제 방지)
local t   = redis.call('TIME')                       -- {초, 마이크로초}
local now = tonumber(t[1]) + tonumber(t[2]) / 1000000

local b      = redis.call('HMGET', KEYS[1], 'tokens', 'ts')
local tokens = tonumber(b[1]) or capacity            -- 처음 보면 가득 찬 버킷
local ts     = tonumber(b[2]) or now

tokens = math.min(capacity, tokens + math.max(0, now - ts) * rate)

local allowed, retry_ms = 0, 0
if tokens >= cost then
  tokens  = tokens - cost
  allowed = 1
else
  retry_ms = math.ceil((cost - tokens) / rate * 1000) -- Retry-After 계산용
end

redis.call('HSET', KEYS[1], 'tokens', tokens, 'ts', now)
-- 가득 찰 만큼 시간이 지나면 키가 없어도 "가득 찬 버킷"과 같으니 지워서 메모리 절약
redis.call('PEXPIRE', KEYS[1], math.ceil(capacity / rate * 1000))
return {allowed, math.floor(tokens), retry_ms}
```

### 예 3: 이동 윈도 로그 (정렬 집합 + Lua)

```lua
-- KEYS[1]: 로그 키, ARGV[1]: 현재 시각(ms), ARGV[2]: 윈도(ms), ARGV[3]: 한도, ARGV[4]: 요청 고유 ID
local now, window, limit = tonumber(ARGV[1]), tonumber(ARGV[2]), tonumber(ARGV[3])
redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - window)   -- 윈도 밖 기록 삭제
if redis.call('ZCARD', KEYS[1]) < limit then
  redis.call('ZADD', KEYS[1], now, ARGV[4])   -- 같은 ms 요청이 겹치지 않게 멤버는 고유 ID
  redis.call('PEXPIRE', KEYS[1], window)
  return 1
end
return 0
```

**실행 확인:** 실제 Redis 서버가 없어서, 세 스크립트를 파이썬의 Redis 에뮬레이터(`fakeredis` + Lua 엔진 `lupa`)로 돌려 봤어요. 고정 윈도(한도 3)는 `[1,2,3,4,5]` 중 앞의 3개만 허용, 토큰 버킷(크기 5, 1개/초)은 7번 연속 호출에 5번 허용 후 거절(`retry_ms` ≈ 1000)하고 1.1초 뒤 다시 1번 허용, 정렬 집합(1초에 3개)은 5번 중 3번 허용 후 1초 뒤 다시 허용했어요. **실제 Redis에서는 실행하지 않았으니**, 쓰기 전에 실제 Redis로 한 번 더 확인하세요.

**실제 Redis에서 주의할 점**
- **`TIME` 뒤에 쓰기:** Redis 5.0부터 스크립트의 결과(쓰기 명령)만 복제하는 방식이 기본이라 `TIME`을 쓴 뒤 쓰기를 해도 돼요. 그보다 옛 버전은 기본 설정에서 막혀요(3.2~4.x는 `redis.replicate_commands()`를 먼저 호출하면 돼요). (출처: [Redis Lua 스크립팅 「Script replication」](https://redis.io/docs/latest/develop/programmability/eval-intro/))
- **클러스터:** 스크립트가 쓰는 키는 모두 `KEYS`로 넘겨야 하고, 여러 키를 쓰면 같은 해시 슬롯에 있어야 해요. 위 스크립트들은 키를 하나만 써서 문제없어요.
- **`EVALSHA`:** 매번 스크립트 본문을 보내지 말고 `SCRIPT LOAD` 후 SHA1으로 호출해요. 대부분의 클라이언트 라이브러리(redis-py의 `register_script` 등)가 자동으로 해줘요.
- **반환값은 정수로 잘려요:** 스크립트가 Lua 숫자를 반환하면 Redis는 소수 부분을 버리고 정수로 돌려줘요. 그래서 토큰 버킷 스크립트는 `math.floor(tokens)`로 반환해요. 소수가 필요하면 문자열로 반환해야 해요. (출처: [Redis Lua API 「Lua to RESP2 type conversion」](https://redis.io/docs/latest/develop/programmability/lua-api/))

---

## 8. 처리율 제한 서버가 여러 대일 때 카운터는 어떻게 공유하나요? 중앙 저장소(Redis)가 느려지거나 죽으면 어떻게 하나요?

중앙 저장소를 쓰는 이유와 고정 세션을 피하는 이유는 notes에 있어요. (→ [notes.md 「분산 환경」](notes.md#분산-환경-distributed-environments))

**카운터 공유 방식 비교**

| 방식 | 정확도 | 지연 | 설명 |
|---|---|---|---|
| **중앙 Redis에 매번 확인** | 높음 | 요청마다 네트워크 왕복 1번 | 원서의 기본 설계예요. |
| **로컬 카운터만** | 낮음 | 가장 빠름 | 서버가 N대면 한도를 N으로 나눠 각자 지켜요. 로드밸런서가 고르게 나눠줄 때만 맞아요. |
| **로컬 + 주기적 동기화** | 중간 | 빠름 | 로컬에서 세다가 몇 ms~몇 초마다 중앙에 합산해요. 그 사이에 한도를 조금 넘을 수 있어요. |
| **거절 결과만 로컬 캐시** | 높음 | 빠름 | 이미 한도를 넘은 키는 잠깐 로컬에서 바로 거절해서 Redis 부하를 줄여요. Envoy의 ratelimit 서비스가 이런 로컬 캐시를 선택 기능으로 제공해요. ([envoyproxy/ratelimit](https://github.com/envoyproxy/ratelimit)) |

**Redis가 병목이 되면**
- 키를 **사용자 ID 등으로 샤딩**해서 여러 Redis 노드에 나눠요. 처리율 제한 키는 서로 독립이라 샤딩하기 쉬워요. (5장 안정 해시와 연결돼요.)
- 스크립트를 **짧게** 유지하고, 한 요청에 여러 규칙을 확인해야 하면 **파이프라인**이나 스크립트 하나로 묶어 왕복을 줄여요.

**Redis가 죽으면: fail-open vs fail-closed**

| | Fail-open (열어 두기) | Fail-closed (닫아 두기) |
|---|---|---|
| 동작 | 처리율 제한을 **건너뛰고 통과**시켜요 | 확인할 수 없으니 **거절**해요 |
| 장점 | 처리율 제한 장치 장애가 **서비스 장애로 번지지 않아요** | 남용을 끝까지 막아요 |
| 단점 | 그동안 제한이 없어요 | 처리율 제한 장치 하나가 죽으면 **서비스 전체가 멈춰요** |
| 어울리는 곳 | 일반 API (대부분) | 로그인 시도, 비싼 외부 API 호출처럼 뚫리면 피해가 큰 곳 |

notes 요구사항의 **"높은 결함 감내성: 제한 장치에 문제가 생겨도 전체 시스템에 영향을 주지 않아야"**는 기본이 fail-open이라는 뜻이에요. Stripe도 처리율 제한 코드에 버그가 있거나 Redis가 죽어도 요청에는 영향이 없도록 **모든 단계에서 에러를 잡아 열어 두라고(fail open)** 권해요. (출처: [Stripe 블로그 「Scaling your API with rate limiters」](https://stripe.com/blog/rate-limiters))

**절충안:** Redis가 죽으면 완전히 열지 말고 **서버 로컬의 느슨한 제한**(위 표의 "로컬 카운터만")으로 자동 전환해요. 정확하진 않아도 폭주는 막을 수 있어요.

---

## 9. 여러 데이터센터에 걸쳐 처리율을 제한하려면 어떻게 하나요?

notes는 "가까운 에지 서버로 보내고, 동기화는 최종 일관성으로"라고만 다뤄요. (→ [notes.md 「성능 최적화」](notes.md#성능-최적화-performance-optimizations))

**문제:** 사용자가 서울과 도쿄 데이터센터에 번갈아 접속하면, 각 데이터센터의 카운터는 자기 쪽 요청만 알아요. 그렇다고 요청마다 바다 건너 중앙 Redis에 물으면 **수십~수백 ms**가 더 걸려서 "낮은 지연 시간" 요구사항을 깨요.

**방법 비교**

| 방법 | 동작 | 정확도 | 지연 |
|---|---|---|---|
| **전역 중앙 저장소 1개** | 모든 데이터센터가 한 곳의 Redis에 물어봐요 | 높음 | **나쁨** (먼 곳은 왕복이 길어요) |
| **데이터센터별 독립 한도** | 한도를 데이터센터 수로 나눠 각자 지켜요 (예: 전체 100 → 2곳에 50씩) | 사용자가 한쪽에 몰리면 너무 빡빡해요 | 좋음 |
| **로컬 확인 + 비동기 동기화** (원서 방식) | 각 데이터센터가 로컬 카운터로 바로 판단하고, 카운트를 다른 곳과 **비동기로** 주고받아요 | 동기화 지연만큼 **한도를 조금 넘을 수 있어요** | 좋음 |
| **사용자를 한 데이터센터에 고정** | 사용자의 "홈" 데이터센터에서만 그 사용자의 카운터를 관리해요 | 높음 | 대부분 좋음 (장애 조치 때 복잡해져요) |

**현실적인 선택:** 처리율 제한은 **조금 넘어도 큰일이 아닌 경우가 대부분**이에요. "100개 한도인데 잠깐 103개 통과" 정도는 괜찮아요. 그래서 대부분 **로컬 확인 + 비동기 동기화(최종 일관성)**를 써요. 반대로 결제 시도 횟수처럼 정확해야 하는 한도는 홈 데이터센터 고정이나 중앙 저장소를 써요.

**함께 쓰는 기법:** 아주 큰 전역 한도(예: 시스템 전체 초당 10만 건)는 각 데이터센터가 **할당량(quota)을 미리 나눠 받고**, 남거나 모자라면 주기적으로 다시 나눠요. 1장의 다중 데이터센터, 6장의 최종 일관성과 같은 트레이드오프예요.

---

## 10. 처리율 제한 규칙은 어떻게 정의하고, 어떻게 배포·변경하나요?

원서의 규칙 예시(Lyft/Envoy ratelimit YAML)와 "디스크에 저장 → 워커가 읽어 캐시" 구조는 notes에 있어요. (→ [notes.md 「개략적인 아키텍처」 보충](notes.md#개략적인-아키텍처-high-level-architecture))

**규칙에 들어가는 요소**

| 요소 | 예 |
|---|---|
| **대상(키)** | 사용자 ID, IP, API 키, 엔드포인트, 이들의 조합 (→ 11번) |
| **한도와 윈도** | 분당 100회, 하루 5개 |
| **알고리즘** | 토큰 버킷(버스트 크기 포함), 고정 윈도 등 |
| **초과 시 동작** | 거절(429), 큐에 넣기, 관찰만 하기 (→ 13번, 14번) |
| **우선순위·예외** | 유료 사용자는 더 높게, 내부 서비스는 제외 |

**예: 요금제별 규칙 (가상의 YAML)**
```yaml
rules:
  - match: { plan: free, endpoint: "/v1/search" }
    limit: { requests: 10, per: minute, algorithm: token_bucket, burst: 5 }
  - match: { plan: pro, endpoint: "/v1/search" }
    limit: { requests: 1000, per: minute, algorithm: token_bucket, burst: 100 }
  - match: { ip: "*" }                  # 인증 전 요청은 IP로
    limit: { requests: 60, per: minute }
    mode: shadow                        # 처음엔 막지 않고 기록만 (→ 14번)
```
(이 형식은 설명용 예시예요. 실제 형식은 쓰는 도구마다 달라요.)

**배포·변경 방식**
- **규칙은 코드와 분리**해요. 규칙을 바꿀 때마다 서비스를 다시 배포하지 않게요.
- 규칙 파일을 **Git으로 관리하고 리뷰**를 거쳐요. 한도 하나 잘못 바꾸면 정상 사용자 전체가 막힐 수 있어요.
- 처리율 제한 서버는 규칙을 **메모리(캐시)에 들고** 있다가, 설정 저장소(파일, etcd 등)가 바뀌면 **다시 읽어요(hot reload).** 요청마다 규칙 저장소를 읽으면 느려요.
- 새 규칙은 **관찰 모드 → 일부 트래픽 → 전체** 순서로 적용해요. (→ 14번)

Envoy ratelimit 서비스도 규칙마다 `shadow_mode`(막지 않고 통계만 남김), `unlimited`(제한 없이 통계만), `replaces`(특정 규칙 덮어쓰기) 같은 옵션을 둬요. (출처: [envoyproxy/ratelimit README](https://github.com/envoyproxy/ratelimit))

---

## 11. 제한 기준(키)은 사용자 ID, IP 주소, API 키 중 무엇으로 정하나요?

**정답은 "막고 싶은 대상"에 따라 달라요.** 그리고 보통 **여러 개를 함께** 걸어요. notes의 "버킷은 몇 개 필요할까?"가 이 질문과 연결돼요. (→ [notes.md 「1. 토큰 버킷」 보충](notes.md#1-토큰-버킷-token-bucket))

| 기준 | 장점 | 단점 | 어울리는 곳 |
|---|---|---|---|
| **IP 주소** | 로그인 전에도 쓸 수 있어요 | **NAT·회사망·모바일망**에서는 수많은 사용자가 IP 하나를 공유해서 함께 막혀요. 반대로 공격자는 IP를 쉽게 바꿔요(프록시, 봇넷). | 로그인·회원가입 같은 인증 전 엔드포인트, DDoS 1차 방어 |
| **사용자 ID** | 사람 단위로 공정해요 | 로그인한 요청에만 쓸 수 있어요. 계정을 여러 개 만들면 우회돼요. | 글쓰기, 좋아요 같은 사용자 행동 |
| **API 키 / 클라이언트 ID** | **요금제·계약**과 바로 연결돼요 | 키가 유출되면 남이 내 한도를 써요 | 공개 API, B2B 연동 |
| **엔드포인트별** | 무거운 API를 따로 보호해요 | 규칙 수가 늘어요 | 검색, 파일 업로드, 결제 |
| **전역 (시스템 전체)** | 서버 총용량을 지켜요 | 한 사용자가 전체 한도를 다 쓸 수 있어요 | 마지막 안전장치 |

**실제 예: GitHub REST API**
- 인증 안 한 요청은 **IP 기준 시간당 60회**, 인증한 사용자는 **시간당 5,000회**예요(일부 GitHub App·Enterprise Cloud는 더 높아요).
- 즉, **인증 전에는 IP, 인증 후에는 사용자·토큰** 기준으로 바꿔요.

(출처: [GitHub Docs: Rate limits for the REST API](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api))

**실무 팁**
- **조합해서** 걸어요. 예: 로그인 API는 "IP당 분당 20회 **그리고** 계정당 분당 5회". IP를 바꿔 가며 한 계정을 공격해도, 한 IP로 여러 계정을 공격해도 막혀요.
- 프록시나 로드밸런서 뒤에서는 클라이언트 IP를 `X-Forwarded-For` 헤더에서 읽는데, 이 헤더는 **클라이언트가 위조할 수 있어요.** 믿을 수 있는 프록시가 붙인 값만 써요.
- IPv6는 사용자 한 명이 넓은 주소 대역을 받는 경우가 많아서, 주소 하나 단위로 세면 쉽게 우회돼요. 그래서 **대역(prefix) 단위로 묶어 세는** 경우가 많아요. (몇 비트로 묶을지는 서비스마다 달라요.)

---

## 12. 한도를 넘으면 HTTP 429와 어떤 헤더를 돌려줘야 하나요? (`Retry-After`, `X-RateLimit-*`, 표준 `RateLimit` 헤더)

429와 원서의 `X-Ratelimit-*` 헤더는 notes에 정리돼 있어요. (→ [notes.md 「어디에 둘까?」 보충](notes.md#어디에-둘까-placement-options), [「개략적인 아키텍처」 보충](notes.md#개략적인-아키텍처-high-level-architecture)) 여기서는 표준 문서를 직접 확인한 내용을 더해요.

**429 Too Many Requests (RFC 6585, 4절)**
- "정해진 시간 안에 요청을 너무 많이 보냈다"는 뜻이에요.
- 응답에 상황 설명을 담아야 하고(SHOULD), `Retry-After` 헤더로 얼마 뒤 다시 보낼지 알려줄 수 있어요(MAY).
- 서버가 사용자를 **어떻게 구분하고 어떻게 세는지는 정하지 않아요.** 인증 정보, 쿠키 등 무엇이든 돼요.
- **429 응답은 캐시에 저장하면 안 돼요(MUST NOT).**

(출처: [RFC 6585 4절](https://www.rfc-editor.org/rfc/rfc6585#section-4))

**`Retry-After` (RFC 9110, 10.2.3절)**
- 값은 **초 단위 숫자**(`Retry-After: 120`) 또는 **HTTP 날짜**(`Retry-After: Fri, 31 Dec 1999 23:59:59 GMT`)예요.
- RFC 9110은 503, 3xx와 함께 쓰는 경우를 설명하고, 429와 함께 쓰는 건 RFC 6585가 정해요.

(출처: [RFC 9110 10.2.3절](https://www.rfc-editor.org/rfc/rfc9110#section-10.2.3))

**응답 예**
```http
HTTP/1.1 429 Too Many Requests
Content-Type: application/json
Retry-After: 30
X-RateLimit-Limit: 100
X-RateLimit-Remaining: 0
X-RateLimit-Reset: 1796371200

{"error": "rate_limited", "message": "분당 100회 한도를 넘었어요. 30초 뒤 다시 시도하세요."}
```

**헤더 이름은 아직 회사마다 달라요**

| 출처 | 헤더 | 비고 |
|---|---|---|
| 원서 | `X-Ratelimit-Limit`, `X-Ratelimit-Remaining`, `X-Ratelimit-Retry-After` | 관례 |
| GitHub | `x-ratelimit-limit`, `x-ratelimit-remaining`, `x-ratelimit-used`, `x-ratelimit-reset`(UTC epoch 초), `x-ratelimit-resource` | 한도 초과 시 **403 또는 429**를 돌려줘요 |
| IETF 초안 | `RateLimit-Policy`, `RateLimit` | 표준화 진행 중 |

(출처: [GitHub Docs](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api))

**IETF 표준 `RateLimit` 헤더 초안**
- **아직 RFC가 아니에요.** HTTPAPI 워킹그룹의 Internet-Draft예요. 2026년 12월 확인 기준 최신판은 **-12 (2026년 11월)**예요.
- `RateLimit-Policy`는 서버의 **정책**(한도 `q`, 윈도 `w` 초 등)을, `RateLimit`은 **지금 남은 양**(`a`, available)을 알려줘요.
  ```
  RateLimit-Policy: "burst";q=100;w=60,"daily";q=1000;w=86400
  RateLimit: "default";a=50;w=30
  ```
  첫 줄은 "60초에 100개짜리 burst 정책과 하루 1,000개짜리 daily 정책이 있다", 둘째 줄은 "default 정책 기준으로 30초 동안 50개 남았다"는 뜻이에요.
- 초안의 예전 판([-00](https://www.ietf.org/archive/id/draft-ietf-httpapi-ratelimit-headers-00.txt))에서는 `RateLimit-Limit`, `RateLimit-Remaining`, `RateLimit-Reset` **헤더 3개** 방식이었다가 바뀌었어요. 그래서 블로그마다 형식이 달라요. 초안은 계속 바뀔 수 있으니 쓸 때 최신판을 확인하세요.

(출처: [IETF Datatracker: draft-ietf-httpapi-ratelimit-headers](https://datatracker.ietf.org/doc/draft-ietf-httpapi-ratelimit-headers/), [초안 -12 원문](https://www.ietf.org/archive/id/draft-ietf-httpapi-ratelimit-headers-12.txt))

**429 vs 503**
- **429:** "**당신이** 너무 많이 보냈다" (클라이언트별 한도 초과)
- **503:** "**서버가** 지금 감당할 수 없다" (전체 과부하, 부하 차단)

Stripe는 사용자별 한도에는 429, 시스템 전체 부하 차단(load shedding)에는 503을 쓴다고 설명해요. (출처: [Stripe 블로그](https://stripe.com/blog/rate-limiters)) 참고로 NGINX `limit_req`는 기본값이 503이라, 429로 바꾸려면 `limit_req_status 429;`를 따로 설정해야 해요. (→ 3번)

---

## 13. 한도에 걸린 요청은 어떻게 처리하나요? 경성(hard) 제한과 연성(soft) 제한은 무엇이 다른가요?

notes에는 "429로 거절하거나 큐에 넣어 나중에 처리"와 경성·연성 제한의 정의가 짧게 있어요. (→ [notes.md 「개략적인 아키텍처」 보충](notes.md#개략적인-아키텍처-high-level-architecture), [「모니터링」 보충](notes.md#모니터링-monitoring))

**한도에 걸린 요청의 처리 방법**

| 방법 | 동작 | 어울리는 곳 |
|---|---|---|
| **즉시 거절 (429)** | 바로 에러를 돌려주고, 클라이언트가 재시도해요 | 대부분의 API. 가장 단순해요. |
| **지연 (delay)** | 거절하지 않고 잠깐 기다리게 한 뒤 처리해요 | 짧은 버스트를 부드럽게 넘기고 싶을 때 (NGINX `burst`, → 3번) |
| **큐에 넣고 나중에 처리** | 메시지 큐에 넣고 "접수됨(202)"을 돌려준 뒤 천천히 처리해요 | 주문, 결제처럼 **잃으면 안 되는** 요청. 단, 큐도 한도가 있어야 해요. |
| **기능 축소 (degrade)** | 요청은 받되 가벼운 결과를 줘요 (캐시된 결과, 추천 생략) | 검색, 피드 |
| **우선순위별 차단 (load shedding)** | 서버 전체가 힘들 때 **덜 중요한 요청부터** 버려요 | 핵심 기능을 지켜야 할 때 |

**실제 예: Stripe의 4가지 제한 장치**
1. **요청 처리율 제한 (request rate limiter):** 사용자당 초당 N개. 짧은 버스트는 허용해요. 가장 중요하고 처음 만들어야 하는 것이에요.
2. **동시 요청 제한 (concurrent requests limiter):** 한 사용자가 **동시에 처리 중인** 요청 수를 제한해요. CPU를 많이 쓰는 엔드포인트를 지켜요.
3. **전체 사용량 기반 부하 차단 (fleet usage load shedder):** 인프라의 일부를 결제 생성 같은 **핵심 요청용으로 예약**해 두고, 나머지 요청이 넘치면 503으로 거절해요.
4. **워커 사용률 기반 부하 차단 (worker utilization load shedder):** 장애 상황의 마지막 방어선이에요. 테스트 모드 트래픽처럼 **우선순위 낮은 것부터** 버려요. 너무 빨리 버리고 되살리면 상태가 출렁이니(flapping) 천천히 해야 해요.

(출처: [Stripe 블로그 「Scaling your API with rate limiters」](https://stripe.com/blog/rate-limiters))

1, 2번이 이 장의 "처리율 제한"이고, 3, 4번은 서버 상태를 보고 버리는 **부하 차단(load shedding)**이에요. 둘은 목적이 달라요. 처리율 제한은 **공정성**(한 사용자가 독차지하지 않게), 부하 차단은 **생존**(서버가 무너지지 않게)이에요.

**경성 제한 vs 연성 제한**

| | 경성 제한 (hard) | 연성 제한 (soft) |
|---|---|---|
| 정의 | 한도를 **절대** 넘지 못해요 | 한도를 **잠깐, 조금** 넘을 수 있어요 |
| 한도를 넘으면 | 무조건 거절 | 여유가 있으면 통과, 경고만 하거나 나중에 정산 |
| 구현 예 | 이동 윈도 로그, 중앙 저장소에서 원자적 확인 | 토큰 버킷의 버스트, 최종 일관성 동기화(→ 9번), 서버 여유가 있을 때만 초과 허용 |
| 어울리는 곳 | 로그인 시도, OTP 발송, 비싼 외부 API 호출, 계약상 상한 | 일반 API 호출, 서버 여유가 많을 때 |

**실무에서는 둘을 겹쳐 써요.** 예: "분당 100회까지는 그냥 통과(연성 한도), 100~120회는 서버 여유가 있으면 통과시키고 경고 헤더를 붙임, 120회부터는 무조건 거절(경성 한도)". 요금제에서도 "기본 한도 초과분은 추가 요금"(연성), "계정당 최대 한도"(경성)처럼 나눠요.

> 참고: "hard/soft limit"는 업계에서 뜻이 조금씩 다르게 쓰여요. 이 답변은 원서의 정의("경성은 임계치를 절대 넘지 못하고, 연성은 잠깐 넘을 수 있다")를 따랐어요.

---

## 14. 처리율 제한 장치는 어떻게 모니터링하고, 규칙을 안전하게 조정하나요?

원서가 말하는 모니터링의 목적(규칙이 너무 빡빡한지, 알고리즘이 맞는지)은 notes에 있어요. (→ [notes.md 「모니터링」](notes.md#모니터링-monitoring))

**무엇을 보나요?**

| 지표 | 의미 | 이상 신호 |
|---|---|---|
| **허용 / 거절 수 (규칙별)** | 각 규칙이 얼마나 막고 있는지 | 특정 규칙의 거절이 갑자기 늘면 공격이거나 규칙 실수 |
| **거절 비율 상위 키** | 누가 제일 많이 막히는지 | 정상 대형 고객이 상위에 있으면 한도가 너무 낮아요 |
| **한도 근접 비율** | 한도의 80% 이상 쓴 요청 수 | 곧 많이 막히기 시작할 거라는 예고 |
| **처리율 제한 장치 지연 시간** | Redis 왕복 포함 판단에 걸린 시간 | "낮은 지연" 요구사항 위반 |
| **저장소 에러 / fail-open 횟수** | Redis 장애로 확인을 건너뛴 횟수 | 그동안 제한이 꺼져 있었다는 뜻 (→ 8번) |
| **429를 받은 뒤 재시도 패턴** | 클라이언트가 `Retry-After`를 지키는지 | 바로바로 재시도하는 클라이언트는 따로 대응 |

Envoy ratelimit 서비스는 이런 지표를 기본으로 내보내요. `over_limit`(초과), `near_limit`(기본 한도의 80% 초과, `NEAR_LIMIT_RATIO`로 조정), `total_hits`, `shadow_mode` 등이에요. (출처: [envoyproxy/ratelimit README](https://github.com/envoyproxy/ratelimit))

**주의:** 사용자 ID나 IP를 지표의 라벨로 그대로 넣으면 **라벨 값이 수백만 개**가 되어 모니터링 시스템이 버티지 못해요(카디널리티 폭발). 규칙 단위로 집계하고, 키별 상세는 로그로 남겨요.

**규칙을 안전하게 바꾸는 방법**
1. **관찰 모드(shadow / dry run)로 먼저 켜요.** 실제로 막지는 않고 "막았을 요청"만 기록해요. Stripe는 이걸 "dark launch"라고 부르며 먼저 돌려 보고 한도를 정하라고 권해요. NGINX에는 `limit_req_dry_run`, Envoy ratelimit에는 `shadow_mode`가 있어요.
2. 결과를 보고 정상 사용자가 막히지 않는 한도로 조정해요.
3. **일부 트래픽부터** 실제로 적용하고 지표를 봐요.
4. 문제가 생기면 바로 끌 수 있게 **킬 스위치(기능 플래그)**를 둬요. Stripe도 잘못 동작하는 제한 장치를 끌 수 있는 킬 스위치를 권해요.

(출처: [Stripe 블로그](https://stripe.com/blog/rate-limiters), [NGINX 문서](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html), [envoyproxy/ratelimit](https://github.com/envoyproxy/ratelimit))

---

## 15. 클라이언트는 처리율 제한에 어떻게 대응해야 하나요? (재시도, 백오프, 지터)

원서의 클라이언트 모범 사례(캐시, 한도 이해, 예외 처리, 백오프)는 notes에 있어요. (→ [notes.md 「모니터링」 보충](notes.md#모니터링-monitoring)) 여기서는 **재시도를 어떻게 하는지**를 구체적으로 다뤄요.

**하면 안 되는 것:** 429를 받자마자 바로 재시도하기. 막힌 클라이언트 수천 개가 동시에 재시도하면 그 자체가 또 폭주가 돼요.

**권장 순서**
1. 서버가 **`Retry-After`**를 줬다면 그 시간만큼 기다려요. 가장 정확한 정보예요.
2. 없으면 **지수 백오프(exponential backoff)**로 기다려요. 0.5초 → 1초 → 2초 → 4초 …
3. 대기 시간에 **지터(jitter, 무작위성)**를 섞어요. 모두가 똑같이 "정확히 2초 뒤"에 재시도하면 또 한꺼번에 몰리기 때문이에요.
4. 대기 시간에 **상한(cap)**을 두고, **재시도 횟수에도 상한**을 둬요. 끝까지 안 되면 포기하고 에러를 알려요.

```python
import random, time

class TooManyRequests(Exception):
    def __init__(self, retry_after=None):
        self.retry_after = retry_after          # 서버가 준 Retry-After(초), 없으면 None

def call_with_retry(fn, max_retries=5, base=0.5, cap=30.0, sleep=time.sleep):
    for attempt in range(max_retries + 1):
        try:
            return fn()
        except TooManyRequests as e:
            if attempt == max_retries:
                raise                            # 끝까지 실패하면 포기하고 에러로 알림
            if e.retry_after is not None:
                wait = e.retry_after             # 서버가 알려준 시간을 우선
            else:
                # 지수 백오프 + 전체 지터(full jitter): 0 ~ min(cap, base*2^n) 사이 무작위
                wait = random.uniform(0, min(cap, base * 2 ** attempt))
            sleep(wait)

# 시험: 처음 3번은 429, 4번째에 성공하는 가짜 API
calls = {"n": 0}
def fake_api():
    calls["n"] += 1
    if calls["n"] == 2:
        raise TooManyRequests(retry_after=2)     # 두 번째 실패엔 Retry-After: 2
    if calls["n"] <= 3:
        raise TooManyRequests()
    return "OK"

waits = []
print(call_with_retry(fake_api, sleep=waits.append), "| 기다린 시간:", [round(w, 2) for w in waits])
```

실행 결과 (지터 때문에 실행마다 1번째·3번째 값이 달라요):
```
OK | 기다린 시간: [0.08, 2, 0.98]
```
- 1번째 대기: 0 ~ 0.5초 사이 무작위
- 2번째 대기: 서버가 준 `Retry-After: 2`를 그대로 따름
- 3번째 대기: 0 ~ 2초 사이 무작위

**AWS의 경험 (Amazon Builders' Library)**
- 지터가 없으면 실패한 클라이언트들이 **같은 시점에 재시도해서 다시 과부하**를 만들어요.
- 재시도는 **계층마다 곱해져요.** 5단계 호출 체인에서 각 계층이 3번씩 재시도하면 맨 아래 DB는 부하가 **243배(3^5)**까지 늘 수 있어요. 그래서 재시도는 **한 계층에서만** 하라고 권해요.
- 재시도 자체도 **토큰 버킷으로 제한**해요. 토큰이 남아 있을 때만 재시도하는 방식이고, AWS SDK가 2016년부터 이렇게 해요.

(출처: [Amazon Builders' Library: Timeouts, retries, and backoff with jitter](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/))

**그 밖의 모범 사례**
- **응답 헤더로 미리 속도를 조절해요.** `X-RateLimit-Remaining`이 줄어들면 스스로 천천히 보내요. 429를 받고 나서 대응하는 것보다 나아요. 다만 GitHub 문서는 남은 개수가 리전마다 조금씩 다를 수 있으니 헤더를 **대략적인 기준**으로 쓰라고 해요.
- **동시 요청 수를 제한해요.** GitHub는 REST와 GraphQL을 합쳐 동시 요청을 최대 100개로 제한해요.
- **막혀 있는 동안 계속 보내지 마요.** GitHub는 한도에 걸린 상태에서 계속 요청하면 연동이 차단(ban)될 수 있다고 경고해요.
- **응답을 캐시**하고, 여러 건을 **한 번에 묻는 API**(배치)가 있으면 써요.
- **멱등성(idempotency) 키**를 붙여요. 재시도로 같은 결제가 두 번 처리되지 않게요.

(출처: [GitHub Docs: Rate limits for the REST API](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api))
