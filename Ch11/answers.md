# Chapter 11 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 캐시 전략: [1장 답변](../Ch1/answers.md) · 핫 키: [5장 답변](../Ch5/answers.md) · 알림: [10장 notes](../Ch10/notes.md)

---

## 1. 쓰기 시점 팬아웃과 읽기 시점 팬아웃은 비용이 실제로 얼마나 차이 나나요? 이 장의 규모(DAU 1,000만, 친구 최대 5,000명)로 계산하면?

두 방식의 장단점 표와 핫키 보충은 notes에 있어요. (→ [notes.md 「팬아웃 서비스」](notes.md#팬아웃-서비스-fanout-service))

여기서는 **숫자로** 비교해요. 사이트가 준 값은 DAU 1,000만 명과 친구 최대 5,000명뿐이라서, 나머지는 가정으로 채웠어요. 추정 방법 자체는 2장 답변에 있어요. (→ [2장 답변 10번](../Ch2/answers.md#10-qps와-피크-qps는-어떻게-추정하나요-읽기쓰기-비율은-왜-따로-봐야-하나요))

```python
DAU = 10_000_000          # 이 장의 요구사항
POSTS_PER_USER = 1        # 가정: DAU 1명이 하루 글 1개
READS_PER_USER = 10       # 가정: 하루 피드 조회 10회
AVG_FRIENDS = 200         # 가정: 평균 친구 수
ACTIVE_RATIO = 0.3        # 가정: 친구 중 오늘 접속하는 비율
DAY = 86_400

posts = DAU * POSTS_PER_USER
reads = DAU * READS_PER_USER

push_writes = posts * AVG_FRIENDS              # 글마다 친구 수만큼 피드 캐시에 쓰기
push_wasted = push_writes * (1 - ACTIVE_RATIO) # 오늘 안 들어오는 친구 피드에 쓴 몫
pull_reads = reads * AVG_FRIENDS               # 피드를 열 때마다 친구 수만큼 조회

print(f"글 {posts:,}개/일, 피드 조회 {reads:,}회/일")
print(f"[push] 피드 캐시 쓰기 {push_writes:,}건/일 = 평균 {push_writes/DAY:,.0f}건/초")
print(f"       그중 오늘 안 읽힐 쓰기 {push_wasted:,.0f}건 ({1-ACTIVE_RATIO:.0%})")
print(f"[push] 피드 조회 1회 = 피드 캐시 1번 읽기 → {reads/DAY:,.0f}회/초")
print(f"[pull] 친구별 최근 글 조회 {pull_reads:,}건/일 = 평균 {pull_reads/DAY:,.0f}건/초")
print(f"최악의 글 1개(친구 5,000명): push 쓰기 5,000건")
for followers in (1_000_000, 31_000_000, 100_000_000):
    secs = followers / 100_000   # 가정: 이 계정 하나에 초당 10만 건 쓰기를 쓸 수 있다
    print(f"팔로워 {followers:>11,}명 계정의 글 1개: 쓰기 {followers:,}건, 초당 10만 건이면 {secs:,.0f}초")
```

실행 결과:
```
글 10,000,000개/일, 피드 조회 100,000,000회/일
[push] 피드 캐시 쓰기 2,000,000,000건/일 = 평균 23,148건/초
       그중 오늘 안 읽힐 쓰기 1,400,000,000건 (70%)
[push] 피드 조회 1회 = 피드 캐시 1번 읽기 → 1,157회/초
[pull] 친구별 최근 글 조회 20,000,000,000건/일 = 평균 231,481건/초
최악의 글 1개(친구 5,000명): push 쓰기 5,000건
팔로워   1,000,000명 계정의 글 1개: 쓰기 1,000,000건, 초당 10만 건이면 10초
팔로워  31,000,000명 계정의 글 1개: 쓰기 31,000,000건, 초당 10만 건이면 310초
팔로워 100,000,000명 계정의 글 1개: 쓰기 100,000,000건, 초당 10만 건이면 1,000초
```

**읽는 법**

| 관점 | push (쓰기 시점) | pull (읽기 시점) |
|---|---|---|
| 일을 하는 시점 | 글 쓸 때 (글 수 × 친구 수) | 피드 열 때 (조회 수 × 친구 수) |
| 이 가정에서의 양 | 하루 20억 건 쓰기 | 하루 200억 건 조회 |
| 낭비 | 안 들어오는 친구 피드에 쓴 70% | 거의 없음 |
| 지연 | 조회는 캐시 1번이라 빠름 | 조회마다 200명 분을 모아 정렬해야 해서 느림 |
| 최악의 경우 | 팔로워 수에 비례해서 커짐 | 팔로우 수에 비례해서 커짐 |

- **읽기가 쓰기보다 훨씬 많으면 push가 유리해요.** 일을 "드물게 일어나는 쪽(쓰기)"으로 옮기는 거예요. 위 가정에서는 조회가 글보다 10배 많아요.
- **친구 수 상한이 있으면 push의 최악이 정해져요.** 이 장처럼 "친구 최대 5,000명"이면 글 하나에 쓰기 5,000건이 끝이에요. 문제는 **상한 없는 팔로우 모델**(트위터, 인스타그램)이에요. 마지막 세 줄처럼 팔로워 수천만 명이면 글 하나에 수천만 건 쓰기가 생겨요.
- 실제로 트위터는 2013년 발표에서 레이디 가가(팔로워 3,100만 명)의 트윗이 모든 팔로워에게 전달되기까지 **최대 5분**이 걸린다고 했어요. 목표는 5초 이내였어요. (→ 2번, 16번)
- pull 쪽 200억 건은 "친구마다 따로 조회"하는 순진한 경우예요. 실제로는 친구들의 최근 글을 메모리 인덱스에 모아 두고 **한 번에 여러 개를 묶어** 가져와요. 페이스북의 Multifeed가 이런 방식이에요. (→ 16번)

(출처: [High Scalability, "The Architecture Twitter Uses To Deal With 150M Active Users"](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/) (Raffi Krikorian의 2012 QCon 발표 [「Timelines at Scale」](https://www.infoq.com/presentations/Twitter-Timeline-Scalability/) 요약))

---

## 2. 혼합 방식에서 "유명인" 기준(임계값)은 어떻게 정하나요? 피드를 열 때 미리 넣어 둔 글과 유명인 글은 어떻게 합치나요?

혼합 방식의 정의와 "유명인의 글을 **팔로워가** 당겨 온다"는 검토는 notes에 있어요. (→ [notes.md 「팬아웃 서비스」](notes.md#팬아웃-서비스-fanout-service))

**임계값은 공개된 정답이 없어요.** 트위터나 인스타그램이 "팔로워 몇 명부터 pull"인지 공개한 자료는 찾지 못했어요. 대신 **무엇을 기준으로 정하는지**는 분명해요.

| 기준 | 질문 |
|---|---|
| **전파 지연 목표(SLO)** | 글 하나가 모든 팔로워에게 몇 초 안에 들어가야 하나? 트위터는 5초가 목표였어요. 팬아웃 처리량 ÷ 팔로워 수가 이 시간을 넘으면 pull 대상이에요. (1번 마지막 세 줄) |
| **쓰기 비용 vs 읽기 비용** | 그 계정의 팔로워 중 실제로 피드를 여는 사람이 적을수록 push 낭비가 커요. |
| **읽기 쪽 부담** | 유명인을 pull로 돌리면 **그 유명인을 팔로우하는 모든 사람의 피드 조회**가 조금씩 느려져요. 한 사람이 팔로우하는 pull 대상이 수백 명이면 조회가 다시 느려져요. |

그래서 실무에서는 "팔로워 N명 이상"이라는 고정값 하나보다, **모니터링하면서 조정하는 설정값**으로 둬요. 또 기준을 넘나드는 계정이 있으니 **전환 중 중복**(예전에 push된 글 + 지금 pull한 글)을 합칠 때 글 ID로 걸러야 해요.

**합치는 방법: 이미 정렬된 목록 여러 개를 k-way 병합**

미리 만들어 둔 내 피드 캐시도, 각 유명인의 최근 글 목록도 **이미 최신순으로 정렬**돼 있어요. 그래서 전부 모아 다시 정렬할 필요 없이 앞에서부터 하나씩 비교하며 합치면 돼요(병합 정렬의 병합 단계와 같아요).

```python
import heapq
from itertools import islice

CELEB_THRESHOLD = 10_000  # 가정: 팔로워가 이보다 많으면 push 하지 않음

followers = {"alice": 120, "bob": 3_000, "idol": 25_000_000, "news": 4_000_000}
following = {"me": ["alice", "bob", "idol", "news"]}

# 각 작성자의 글 목록: (시각, 글 ID), 최신순
posts = {
    "alice": [(1009, "a3"), (1005, "a2"), (1001, "a1")],
    "bob":   [(1007, "b2"), (1002, "b1")],
    "idol":  [(1010, "i2"), (1004, "i1")],
    "news":  [(1008, "n3"), (1006, "n2"), (1003, "n1")],
}

def is_celebrity(user):
    return followers[user] > CELEB_THRESHOLD

# 1) 쓰기 시점: 일반 사용자의 글만 팔로워 피드 캐시에 미리 들어가 있음
feed_cache = {"me": sorted(
    (p for author in following["me"] if not is_celebrity(author) for p in posts[author]),
    reverse=True)}

# 2) 읽기 시점: 내가 팔로우하는 유명인의 최근 글만 가져와서 합침
def get_feed(user, limit):
    celebs = [a for a in following[user] if is_celebrity(a)]
    sources = [feed_cache[user]] + [posts[c] for c in celebs]   # 모두 최신순 정렬된 목록
    merged = heapq.merge(*sources, reverse=True)                # k-way 병합
    return list(islice(merged, limit))

print("push 대상:", [a for a in following["me"] if not is_celebrity(a)])
print("pull 대상:", [a for a in following["me"] if is_celebrity(a)])
print("피드 캐시:", [pid for _, pid in feed_cache["me"]])
print("최종 피드:", [pid for _, pid in get_feed("me", 6)])
```

실행 결과:
```
push 대상: ['alice', 'bob']
pull 대상: ['idol', 'news']
피드 캐시: ['a3', 'b2', 'a2', 'b1', 'a1']
최종 피드: ['i2', 'a3', 'n3', 'b2', 'n2', 'a2']
```

- 피드 캐시에는 일반 친구 글만 있고, 유명인 글(`i2`, `n3`, `n2`)은 **조회할 때** 끼워 넣어졌어요.
- 병합은 목록 k개, 결과 m개일 때 약 O(m log k)라서, 첫 화면(m = 20 정도)만 만들면 금방 끝나요.
- 유명인의 최근 글 목록은 **모든 팔로워가 같이 읽는** 데이터라서 캐시 효율이 아주 좋아요. 대신 그 키에 조회가 몰려요. (→ 10번)

> 💡 보충: 트위터는 2013년 발표에서 "테일러 스위프트 같은 계정은 팬아웃을 하지 말고 **읽을 때 그 사람의 타임라인을 합치자**"는 계획을 밝혔고, 이렇게 하면 계산 자원을 수십 퍼센트 아낄 수 있다고 했어요. Fashiolista의 CTO는 유명인 팬아웃을 끄는 대신 **우선순위 큐와 여유 용량, 오토스케일링**으로 버티고, 우선순위가 낮은 팬아웃은 몇 분 늦어지는 걸 허용했다고 썼어요. 혼합 방식만 정답은 아니에요.

(출처: [High Scalability, Twitter 아키텍처 요약](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/), [High Scalability, "Design Decisions for Scaling Your High Traffic Feeds"](https://highscalability.com/design-decisions-for-scaling-your-high-traffic-feeds/), [Python `heapq.merge` 문서](https://docs.python.org/3/library/heapq.html#heapq.merge))

---

## 3. 뉴스 피드 캐시는 Redis에서 어떤 자료구조로 만드나요? 리스트와 정렬 집합(Sorted Set) 중 무엇이 좋고, score에는 무엇을 넣나요?

notes에 "Redis 정렬 집합이나 리스트에 넣고 일정 길이로 자른다"는 보충이 있어요. (→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서)) 정렬 집합의 기본 명령은 4장 답변에서도 다뤘어요. (→ [4장 답변 7번](../Ch4/answers.md#7-분산-환경에서-경쟁-조건은-왜-생기고-redisincr-lua-스크립트-정렬-집합로-어떻게-막나요))

**두 자료구조 비교**

| | 리스트 (`LPUSH` + `LTRIM`) | 정렬 집합 (`ZADD` + `ZREMRANGEBYRANK`) |
|---|---|---|
| 순서 | **넣은 순서** | **score 순서** |
| 같은 글이 두 번 오면 | 두 번 들어가요 (중복) | 한 번만 남아요. 이미 있으면 score만 갱신돼요 |
| 늦게 도착한 글 | 맨 앞에 들어가서 순서가 틀어져요 | score에 맞는 자리에 들어가요 |
| 특정 글 지우기 | `LREM` (목록을 훑어서 O(N)) | `ZREM` (O(log N)) |
| "이 시각 이전 글 20개" | 위치(인덱스)로만 가능 | score 범위로 가능 → 커서 페이지네이션에 딱 맞아요 (→ 5번) |
| 메모리 | 더 적게 써요 | 해시 테이블 + 스킵 리스트라 더 써요 |

팬아웃은 **메시지 큐 → 여러 워커**로 비동기 처리돼서 중복과 순서 뒤바뀜이 생길 수 있어요. (→ 7번) 그래서 보통 **정렬 집합**이 더 안전해요.

```
ZADD feed:{user_id} <score> <post_id>        # 팬아웃 워커가 넣기
ZREMRANGEBYRANK feed:{user_id} 0 -501        # 최신 500개만 남기고 오래된 것 삭제
ZRANGE feed:{user_id} +inf -inf BYSCORE REV LIMIT 0 20    # 최신 20개
ZRANGE feed:{user_id} (<cursor> -inf BYSCORE REV LIMIT 0 20   # cursor보다 오래된 20개
```

> 💡 보충: `ZREVRANGEBYSCORE`는 Redis 6.2부터 사용 중단(deprecated)으로 표시돼 있고, 위처럼 `ZRANGE ... BYSCORE REV`로 쓰는 게 권장돼요. score 앞의 `(`는 "그 값은 빼고(초과/미만)"라는 뜻이에요. 또 원소가 128개 이하이고 값이 64바이트 이하이면 Redis는 정렬 집합을 메모리를 덜 쓰는 **listpack**으로 저장해요(`zset-max-listpack-entries 128`). 피드를 수백 개로 자르면 이 기준을 넘으니 스킵 리스트로 저장된다고 보면 돼요.

**score에 글 ID(스노플레이크)를 그대로 넣으면 안 돼요**

스노플레이크 ID는 시간순으로 정렬되니까 score로 쓰고 싶어져요. (→ [7장 notes 2.4](../Ch7/notes.md#24-트위터-스노플레이크-twitter-snowflake)) 그런데 Redis의 score는 **64비트 부동소수점(double)**이라 2^53보다 큰 정수는 정확히 표현하지 못해요.

```python
# Redis 정렬 집합의 score는 64비트 부동소수점(double)이에요.
a = 1867543210987654321   # 스노플레이크 ID 예시 (64비트 정수)
b = a + 1                 # 바로 다음에 만들어진 글

print("정수로는 다름:   ", a != b)
print("double로는 같음: ", float(a) == float(b))
print("double로 바꾼 값:", int(float(a)))
print("정확히 표현되는 정수 한계 2**53 =", 2**53)

ts_ms = 1_797_000_000_000  # 밀리초 타임스탬프 (2026년)
print("밀리초 타임스탬프는 안전:", ts_ms < 2**53, int(float(ts_ms)) == ts_ms)
```

실행 결과:
```
정수로는 다름:    True
double로는 같음:  True
double로 바꾼 값: 1867543210987654400
정확히 표현되는 정수 한계 2**53 = 9007199254740992
밀리초 타임스탬프는 안전: True True
```

- 이 크기의 double은 인접한 값 사이 간격이 256이에요. 즉 아래 8비트가 사라져요. 스노플레이크의 아래 12비트는 일련번호라서, **같은 서버에서 같은 밀리초에 연달아 만들어진 글들이 같은 score**가 될 수 있어요.
- score가 같으면 Redis는 member 문자열의 **사전순**으로 정렬해요. 그래서 목록 순서는 우연히 맞을 수 있지만, `(score` 커서로 다음 페이지를 가져오면 **같은 score의 나머지 글을 건너뛰어요.**
- **해결:** score에는 **밀리초 타임스탬프**(2^53보다 훨씬 작음)를 넣고, member에는 글 ID를 **문자열**로 넣어요. 동점은 member 사전순으로 정해지고, 커서는 `(score, post_id)` 두 값으로 만들면 돼요. 같은 문제가 JavaScript에서도 생기는 건 7장 답변에 있어요. (→ [7장 답변 11번](../Ch7/answers.md#11-64비트-id를-json으로-javascript에-보내면-왜-값이-바뀌나요))

(출처: [Redis 정렬 집합 문서](https://redis.io/docs/latest/develop/data-types/sorted-sets/), [Redis `ZRANGEBYSCORE` 문서](https://redis.io/docs/latest/commands/zrangebyscore/), [Redis 기본 설정 파일 `redis.conf`](https://github.com/redis/redis/blob/unstable/redis.conf))

---

## 4. 피드 캐시에 글 ID만, 최근 N개만 두면 메모리는 얼마나 드나요? 캐시에서 밀려난 오래된 글은 어떻게 보여주나요?

"`<post_id, user_id>`만 저장하고, 설정 가능한 개수만큼만 보관한다"는 내용은 notes에 있어요. (→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서)) 캐시 메모리를 추정하는 일반적인 방법은 2장 답변에 있어요. (→ [2장 답변 13번](../Ch2/answers.md#13-캐시-메모리-요구량은-어떻게-추정하나요))

```python
GB = 10**9
DAU = 10_000_000
N = 500                  # 가정: 사용자당 보관할 최근 글 수

def size(users, entries, bytes_per_entry, replicas=1):
    return users * entries * bytes_per_entry * replicas

# 원시 데이터 크기만 계산 (Redis 자료구조 오버헤드 제외)
print(f"글 ID(8B)만          : {size(DAU, N, 8)/GB:>8,.0f} GB")
print(f"<post_id, user_id> 16B: {size(DAU, N, 16)/GB:>8,.0f} GB")
print(f"글 전체(1KB)를 복사   : {size(DAU, N, 1_000)/GB:>8,.0f} GB")

# 트위터 2013년 공개 수치: 항목 = 트윗 ID 8B + 작성자 ID 8B + 플래그 4B, 최대 800개, 3벌 복제
per_user = 800 * (8 + 8 + 4)
print(f"트위터식 1명 최대     : {per_user:,} B")
```

실행 결과:
```
글 ID(8B)만          :       40 GB
<post_id, user_id> 16B:       80 GB
글 전체(1KB)를 복사   :    5,000 GB
트위터식 1명 최대     : 16,000 B
```

- **글 내용을 복사하지 않는 게 핵심이에요.** 글 하나가 친구 수만큼 복제되니까, 1KB짜리 글을 통째로 넣으면 수 TB가 돼요. ID만 넣으면 수십 GB예요. 글 내용은 **콘텐츠 캐시에 한 벌만** 두고 조회할 때 채워요(hydration).
- 위 값은 **원시 크기**예요. 실제 Redis는 키, 스킵 리스트 포인터, 해시 테이블 등 오버헤드가 붙어서 몇 배 더 써요. 정확한 배수는 버전과 인코딩에 따라 달라서 `MEMORY USAGE` 명령으로 실제 측정하는 게 맞아요. 그리고 복제본 수만큼 곱해야 해요.
- **user_id를 같이 넣는 이유:** 조회 시 작성자 정보를 바로 묶어 가져올 수 있고, **언팔로우·차단 때 그 작성자의 글만 골라 지우거나 거를 수** 있어요. (→ 8번) 트위터도 트윗 ID, 작성자 ID, 리트윗·답글 여부를 나타내는 4바이트 플래그를 같이 저장했어요.

**캐시에서 밀려난 오래된 글은?**

| 방법 | 설명 |
|---|---|
| **pull로 이어서 만들기** | 캐시 끝(가장 오래된 글의 시각)을 커서로 삼아, 팔로우하는 사람들의 글을 **DB에서 시간 범위로 조회**해 합쳐요. 느리지만 드물게 일어나요. |
| **아예 끝내기** | "더 이상 글이 없어요"로 끝내요. 트위터 API도 홈 타임라인을 최근 800개까지만 돌려줬어요. |
| **저장소에 길게 보관** | 캐시(메모리)는 짧게, 디스크 기반 저장소(예: Cassandra)에는 길게 둬요. 인스타그램과 Fashiolista는 Redis로 시작했다가 RAM 비용 때문에 Cassandra로 옮겼어요. |

notes의 보충처럼 대부분의 사용자는 최신 글만 보기 때문에 이 경로는 드물어요. 그래서 N은 "**캐시 미스율 vs 메모리**"를 보고 정해요. 모니터링 항목에 캐시 적중률이 있는 이유예요. (→ [notes.md 「모니터링」](notes.md#모니터링-monitoring))

(출처: [High Scalability, Twitter 아키텍처 요약](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/), [High Scalability, "Design Decisions for Scaling Your High Traffic Feeds"](https://highscalability.com/design-decisions-for-scaling-your-high-traffic-feeds/), [Redis `MEMORY USAGE` 문서](https://redis.io/docs/latest/commands/memory-usage/))

---

## 5. 피드를 스크롤할 때 페이지네이션은 오프셋 방식과 커서 방식 중 무엇을 쓰나요? 왜 그런가요?

사이트의 피드 조회 API(`GET /v1/me/feed`)에는 페이지 관련 파라미터가 없어요. (→ [notes.md 「뉴스 피드 API」](notes.md#뉴스-피드-api-news-feed-apis)) 실제로는 **커서 방식**을 써요.

**오프셋 방식의 문제:** 피드는 맨 위에 새 글이 계속 쌓여요. "3개 건너뛰고 3개"를 요청하는 사이에 새 글이 올라오면 **이미 본 글이 다시 나와요.** 반대로 글이 지워지면 **건너뛰는 글**이 생겨요.

```python
feed = [f"p{i}" for i in range(10, 0, -1)]   # 최신순: p10, p9, ..., p1
PAGE = 3

def by_offset(feed, page):
    start = page * PAGE
    return feed[start:start + PAGE]

def by_cursor(feed, cursor):
    # cursor = 마지막으로 본 글 ID. 그 글 "다음"부터 PAGE개
    start = 0 if cursor is None else feed.index(cursor) + 1
    items = feed[start:start + PAGE]
    return items, (items[-1] if items else None)

# 오프셋 방식
p0 = by_offset(feed, 0)
feed_after = ["p12", "p11"] + feed           # 1페이지를 본 뒤 새 글 2개가 올라옴
p1 = by_offset(feed_after, 1)
print("오프셋 1페이지:", p0)
print("오프셋 2페이지:", p1, "← 중복:", sorted(set(p0) & set(p1)))

# 커서 방식
c0, cur = by_cursor(feed, None)
c1, cur = by_cursor(feed_after, cur)
print("커서   1페이지:", c0, "다음 커서:", c0[-1])
print("커서   2페이지:", c1, "← 중복:", sorted(set(c0) & set(c1)))
```

실행 결과:
```
오프셋 1페이지: ['p10', 'p9', 'p8']
오프셋 2페이지: ['p9', 'p8', 'p7'] ← 중복: ['p8', 'p9']
커서   1페이지: ['p10', 'p9', 'p8'] 다음 커서: p8
커서   2페이지: ['p7', 'p6', 'p5'] ← 중복: []
```

| | 오프셋 (`?offset=40&limit=20`) | 커서 (`?cursor=<마지막 항목>&limit=20`) |
|---|---|---|
| 새 글이 올라올 때 | 중복이 생겨요 | 기준점이 고정이라 안정적이에요 |
| 성능 | 큰 오프셋은 앞부분을 다 훑어야 해요 | 인덱스(정렬 집합의 score)로 바로 찾아가요 |
| 특정 페이지로 점프 | 가능 | 불가능 (앞으로만 이동) |
| 전체 개수 표시 | 가능 | 보통 못 해요 |
| 어울리는 곳 | 검색 결과, 관리자 화면 | **무한 스크롤 피드**, 채팅 기록 |

**설계 팁**
- 커서는 **불투명한 문자열**로 줘요. Slack은 커서 내용을 Base64로 인코딩해서, 클라이언트가 내부 구조를 몰라도 되고 서버가 나중에 방식을 바꿔도 API가 깨지지 않게 했어요.
- 커서에는 **정렬 키 전체**를 담아요. 시간순이면 `(타임스탬프, 글 ID)`처럼 동점을 깨는 값까지 넣어요. (→ 3번)
- 위로 당겨서 새로고침할 때는 반대 방향 커서("이 글보다 **새로운** 글")를 써요. 트위터 v1.1 API의 `since_id`(새 글 쪽)와 `max_id`(옛 글 쪽)가 이 두 방향이었고, 현재 X API는 `next_token`을 `pagination_token`으로 돌려보내는 불투명 커서를 써요.
- 페이스북 Graph API 문서도 "커서 기반 페이지 매김은 가장 효율적인 방법이며 가능하면 항상 사용해야 한다", "새 항목이 추가되면 오프셋 기반 페이지의 내용이 바뀐다"고 해요.
- 랭킹 피드에서는 순서 자체가 요청마다 바뀔 수 있어서 커서만으로 부족해요. (→ 13번)

(출처: [Slack Engineering, "Evolving API Pagination at Slack"](https://slack.engineering/evolving-api-pagination-at-slack/), [Facebook Graph API 「페이지 매김된 결과」](https://developers.facebook.com/docs/graph-api/results), [X API 타임라인 통합 가이드](https://docs.x.com/x-api/posts/timelines/integrate))

---

## 6. 거의 접속하지 않는 비활성 사용자의 피드는 어떻게 처리하나요? 오랜만에 돌아온 사용자는요?

notes에 "쓰기 시점 팬아웃은 비활성 사용자의 피드까지 만들어서 낭비"라는 단점이 있어요. (→ [notes.md 「팬아웃 서비스」](notes.md#팬아웃-서비스-fanout-service)) 1번 계산에서 이 낭비가 쓰기의 70%였어요.

**해결: 활성 사용자에게만 push하고, 비활성 사용자는 pull로 돌려요.**

| 단계 | 하는 일 |
|---|---|
| ① 활성 여부 판단 | 최근 접속 시각으로 나눠요. 트위터는 **최근 30일 안에 로그인한 사용자**를 활성으로 봤고, 이 기간은 캐시 용량에 따라 바꿀 수 있다고 했어요. |
| ② 팬아웃 시 걸러내기 | 팬아웃 서비스의 "친구 필터링" 단계에서 비활성 사용자를 빼요. (→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서)) 트위터도 "활성 사용자가 아니면 트윗이 캐시에 들어가지 않는다"고 했어요. |
| ③ 캐시 만료 | 오래 안 읽힌 피드 캐시는 TTL이나 LRU로 지워요. |
| ④ 돌아왔을 때 | 피드 캐시가 없으면 **pull로 다시 만들어요.** 팔로우하는 사람들의 최근 글을 모아 정렬하고, 그 결과를 캐시에 넣은 뒤 다시 push 대상에 포함해요. 트위터는 이 경우 디스크에서 재구성하는데 **더 느리다**고 했어요. |

**차등 보관도 방법이에요.** Fashiolista는 활성 사용자 피드에 최대 3,600개, 비활성 사용자에게는 180개만 보관했어요. 완전히 지우는 것과 다 두는 것 사이의 절충이에요.

**돌아온 사용자의 첫 화면을 빠르게 하려면**
- 재구성 중에는 일단 **인기 글이나 가까운 친구 글 몇 개**로 첫 화면을 채우고, 나머지는 백그라운드에서 만들어요.
- 앱을 열 때(로그인 이벤트) 미리 재구성을 시작하는 방법도 있어요.
- 재구성 요청이 한꺼번에 몰리면(예: 대규모 장애 복구 뒤) DB가 버티지 못해요. 처리율 제한과 큐로 속도를 조절해요. (→ [1장 답변 17번](../Ch1/answers.md#17-캐시-쇄도-캐시-관통-캐시-눈사태는-무엇이고-어떻게-막나요)의 캐시 눈사태)

(출처: [High Scalability, Twitter 아키텍처 요약](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/), [High Scalability, "Design Decisions for Scaling Your High Traffic Feeds"](https://highscalability.com/design-decisions-for-scaling-your-high-traffic-feeds/))

---

## 7. 팬아웃이 비동기라서 생기는 문제(전파 지연, 중복, 순서 뒤바뀜, 내가 쓴 글이 안 보임)는 어떻게 다루나요?

팬아웃은 **메시지 큐 → 팬아웃 워커**로 비동기 처리돼요. (→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서)) 그래서 피드는 **결과적 일관성(eventual consistency)**을 가져요. 일관성 모델 자체는 6장 답변에 있어요. (→ [6장 답변 7번](../Ch6/answers.md#7-강한-일관성-약한-일관성-결과적-일관성은-어떻게-다른가요-내가-쓴-건-내가-읽는다read-your-writes는-어떻게-보장하나요))

| 문제 | 원인 | 대응 |
|---|---|---|
| **전파 지연** | 팔로워가 많을수록 큐에 쌓인 작업이 많아요 | 지연 목표를 정하고 측정해요. 트위터는 5초 목표에, 팔로워 100만 명 계정 기준 중앙값 3.5초, p99 최대 5분이었어요. 목표를 못 지키는 계정은 pull로 돌려요. (→ 2번) |
| **중복** | 큐는 보통 "최소 한 번(at-least-once)" 전달이라 같은 작업이 두 번 올 수 있어요 | **멱등하게 쓰기.** 정렬 집합의 `ZADD`는 같은 member를 다시 넣어도 하나만 남아요. (→ 3번) 큐의 중복 문제 일반론은 1장 답변에 있어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요)) |
| **유실** | 워커가 처리 중 죽음 | 처리 완료 후에 ACK하고, 실패하면 재시도해요. 재시도해도 멱등하니 안전해요. |
| **순서 뒤바뀜** | 워커가 여러 대라 늦게 쓴 글이 먼저 들어갈 수 있어요 | 넣은 순서가 아니라 **score(작성 시각)로 정렬**되게 해요. 리스트였다면 순서가 틀어져요. |
| **내가 쓴 글이 안 보임** | 내 피드도 팬아웃 대상이라 늦게 들어갈 수 있어요 | 아래 참고 |

**내가 쓴 글은 바로 보여야 해요 (read-your-writes)**

친구 피드에 1~2초 늦게 뜨는 건 아무도 모르지만, **글을 올린 본인 피드에 내 글이 없으면** 바로 버그처럼 보여요.
- **내 피드에는 동기로 넣기:** 포스트 서비스가 저장할 때 작성자 본인 피드 캐시에는 바로 넣고, 친구들 쪽만 비동기로 팬아웃해요.
- **화면에서 처리:** 발행 API 응답으로 받은 글을 클라이언트가 피드 맨 위에 바로 그려요.
- **조회 때 합치기:** 피드를 만들 때 "내 최근 글"을 항상 같이 병합해요. (2번의 병합과 같은 방식)

복제 지연 때문에 생기는 같은 문제의 DB 쪽 해법은 1장 답변에 있어요. (→ [1장 답변 16번](../Ch1/answers.md#16-복제-지연-때문에-방금-쓴-데이터가-안-보이는-문제는-어떻게-해결하나요)) 페이스북의 TAO도 평소에는 결과적 일관성이지만, **같은 캐시 계층 안에서는 read-after-write**를 보장하도록 쓰기 결과를 바로 캐시에 반영해요. 복제 지연은 보통 1초 미만이라고 했어요.

**알림과의 순서:** 알림 서비스가 "친구가 새 글을 올렸어요" 푸시를 보냈는데 피드에는 아직 글이 없으면 어색해요. 알림을 누르면 피드가 아니라 **글 상세 화면(글 ID로 직접 조회)**으로 보내면 이 문제를 피할 수 있어요. (→ [10장 notes](../Ch10/notes.md))

(출처: [High Scalability, Twitter 아키텍처 요약](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/), [TAO 논문 (USENIX ATC 2013)](https://www.usenix.org/conference/atc13/technical-sessions/presentation/bronson) 6.1절, [Redis `ZADD` 문서](https://redis.io/docs/latest/commands/zadd/))

---

## 8. 글 삭제·수정, 언팔로우, 차단, 공개 범위 변경은 이미 여러 피드에 퍼진 글에 어떻게 반영하나요?

이미 수천 개 피드 캐시에 글 ID가 들어간 상태에서 상황이 바뀌는 경우예요. 원칙은 **"조회할 때 거르는 것"을 정확성의 기준으로 삼고, 캐시 정리는 비동기로 한다**예요.

**두 가지 수단**

| 수단 | 방법 | 장점 | 단점 |
|---|---|---|---|
| **조회 시 거르기** | 피드를 채우는(hydration) 단계에서 글 상태, 관계, 공개 범위를 확인해 안 되는 글은 빼요 | **즉시** 정확해요 | 조회마다 검사 비용. 걸러진 만큼 한 페이지가 덜 차요 |
| **역(逆) 팬아웃** | 팬아웃처럼 큐에 넣고 워커가 각 피드 캐시에서 `ZREM` | 캐시가 깨끗해져요 | 팬아웃만큼 비싸고 늦어요 |

**상황별로 보면**

| 상황 | 처리 |
|---|---|
| **글 삭제** | 콘텐츠 캐시와 DB에서 글을 지우거나 "삭제됨" 표시. hydration 때 글이 없으면 건너뛰어요. 피드 캐시의 ID는 남아 있어도 화면에는 안 나와요. 필요하면 역 팬아웃으로 정리해요. |
| **글 수정** | 피드 캐시에는 **ID만** 있으니 할 일이 없어요. 콘텐츠 캐시만 갱신(또는 무효화)하면 모든 피드에 반영돼요. ID만 저장하는 설계의 큰 장점이에요. |
| **언팔로우** | 내 피드 하나만 고치면 돼요. 내 피드 캐시(최근 N개)에서 그 작성자의 글을 지워요. **user_id를 같이 저장해 두면** 어떤 항목이 그 사람 글인지 바로 알 수 있어요. (→ 4번) 조회 시에도 "아직 팔로우 중인가"를 확인하면 정리 전에도 안 보여요. |
| **차단·뮤트** | 조회 시 걸러요. X가 2023년에 공개한 홈 타임라인 코드(home-mixer)도 필터 단계에 "차단·뮤트한 작성자/글, 민감 콘텐츠 설정"에 따른 **가시성 필터링**을 둬요. |
| **공개 범위 변경** (전체 → 친구만) | 누가 볼 수 있는지가 **보는 사람마다** 달라서, 결국 조회 시 권한을 검사해야 해요. |

**왜 결국 "조회 시 검사"가 필요한가요?** 페이스북의 TAO 논문은 "세밀한 개인정보 설정 때문에 사용자마다 같은 글을 다르게 볼 수 있다. 활동을 이루는 노드와 엣지는 모든 보기에서 재사용할 수 있지만, **합쳐진 결과와 개인정보 검사 결과는 재사용할 수 없다**"고 해요. 그래서 페이스북은 그래프 데이터는 캐시하되, 권한 판단은 렌더링할 때 해요.

**면접 포인트:** 이 장의 팬아웃 서비스는 **팬아웃 시점**에 사용자 설정으로 친구를 거르지만(→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서)), 그 뒤 설정이 바뀔 수 있으니 **조회 시점 검사도 같이** 있어야 해요.

(출처: [TAO 논문 (USENIX ATC 2013)](https://www.usenix.org/conference/atc13/technical-sessions/presentation/bronson) 3절 도입부, [X home-mixer README](https://github.com/twitter/the-algorithm/blob/main/home-mixer/README.md))

---

## 9. 소셜 그래프는 꼭 그래프 DB에 저장해야 하나요? 관계형 DB로는 안 되나요?

사이트는 "그래프 DB에서 친구 ID를 가져온다"고만 하고, notes 보충에서 Neo4j를 예로 들었어요. (→ [notes.md 「팬아웃 서비스의 동작 순서」](notes.md#팬아웃-서비스의-동작-순서))

**꼭 그래프 DB일 필요는 없어요.** 뉴스 피드가 그래프에 묻는 질문은 대부분 **한 단계(1-hop)**예요.

| 질문 | 형태 |
|---|---|
| A의 팔로워 목록 (팬아웃용) | `followee = A`인 엣지 목록 |
| A가 팔로우하는 사람 (pull용) | `follower = A`인 엣지 목록 |
| A가 B를 팔로우하나? | 엣지 하나 존재 확인 |
| A의 팔로워 수 | 개수 |

이 정도는 **인덱스가 있는 테이블 두 개**(또는 양방향 인덱스)로 충분해요.

```
follows_by_follower(follower_id, followee_id, created_at)  PK(follower_id, followee_id)
follows_by_followee(followee_id, follower_id, created_at)  PK(followee_id, follower_id)
```

샤딩할 때 한쪽 키로만 나누면 반대 방향 조회가 모든 샤드를 뒤져야 해서, **방향별로 따로 저장**하고 각각 자기 키로 샤딩해요. (샤딩 키 선택 → [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

**실제 대형 서비스의 선택**

| 시스템 | 저장 방식 | 특징 |
|---|---|---|
| **페이스북 TAO** (2013) | **MySQL** 위에 그래프 API + 캐시 | 객체(노드)와 연관(엣지) 모델. 엣지는 `(id1, 타입)` 별로 **시간 역순 목록**으로 다뤄요. 양방향 관계는 엣지 두 개(역방향 타입)로 저장하고 자동으로 같이 갱신해요. 엣지는 `id1`의 샤드에 저장돼요. 요청의 **99.8%가 읽기**였고, 초당 읽기 10억 건과 쓰기 수백만 건을 처리했어요. |
| **트위터 FlockDB** (2010) | **MySQL** 위의 분산 그래프 DB | 팔로우·차단 관계를 인접 리스트로 저장. 2010년 4월 기준 엣지 130억 개 이상, 피크 초당 쓰기 2만·읽기 10만 건. README에 **다단계(multi-hop) 그래프 탐색은 목표가 아니라고** 적혀 있어요. 2021년에 저장소가 보관(archived)됐어요. |

두 회사 모두 "그래프"를 다루지만 **범용 그래프 DB가 아니라 관계형 DB + 단순한 그래프 API**를 택했어요. TAO 논문은 MySQL을 고른 이유로 백업, 대량 이전, 복제, 운영 도구처럼 **API 밖의 운영 작업**을 들었어요.

**그래프 DB가 빛나는 곳:** "친구의 친구 중 나와 공통 친구가 많은 사람"(친구 추천), 최단 경로처럼 **여러 단계를 따라가는 질의**예요. 관계형 DB에서는 단계마다 조인이 늘어나지만, 그래프 DB는 노드에서 이웃으로 바로 이동하도록 저장해요. 피드 서비스는 1-hop 조회를 엄청 많이 하고, 추천 서비스는 다단계 탐색을 하니, **용도별로 따로 두는 것**도 흔해요.

(출처: [TAO 논문 PDF](https://www.usenix.org/system/files/conference/atc13/atc13-bronson.pdf) 3·4절·Figure 3, [FlockDB GitHub](https://github.com/twitter-archive/flockdb))

---

## 10. 유명인 글 하나에 조회가 몰리는 핫 키(hot key) 문제는 캐시에서 어떻게 버티나요?

notes에는 핫키가 **쓰기 쪽**(팬아웃) 문제로 나와요. 콘텐츠 캐시에 "인기 글은 핫 캐시에 따로 보관"한다는 내용도 있어요. (→ [notes.md 「캐시 구조」](notes.md#캐시-구조-cache-architecture)) 그런데 혼합 방식으로 바꾸면 핫키가 **읽기 쪽**으로 옮겨 와요. 유명인 팔로워 수천만 명이 피드를 열 때마다 **같은 키**(유명인의 최근 글 목록, 그 글의 내용, 좋아요 수)를 읽기 때문이에요.

안정 해시로는 키 **하나**에 몰리는 부하를 나눌 수 없어요. 일반적인 대책(로컬 캐시, 키 분할, 복제본 분산 등)은 5장 답변에 있어요. (→ [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요))

**피드에서 특히 잘 맞는 방법**

| 방법 | 피드에 적용하면 |
|---|---|
| **앱 서버 로컬 캐시** | 유명인의 최근 글 목록은 **모든 사용자에게 같은 값**이라 몇 초짜리 로컬 캐시만 둬도 분산 캐시 요청이 크게 줄어요. 몇 초 늦는 건 피드에서 괜찮아요. |
| **복제(샤드 복제)** | 같은 데이터를 여러 캐시 서버에 두고 읽기를 나눠요. |
| **동시 요청 합치기** | 캐시 미스가 나면 한 요청만 원본을 읽고 나머지는 기다려요. 인기 키가 만료되는 순간 DB가 맞는 걸 막아요. (→ [1장 답변 17번](../Ch1/answers.md#17-캐시-쇄도-캐시-관통-캐시-눈사태는-무엇이고-어떻게-막나요), [7번 Memcache 리스](../Ch1/answers.md#7-scaling-memcache-at-facebook)) |
| **카운터 분리** | 좋아요 수는 쓰기도 몰려요. (→ 11번) |

**실제 사례: 페이스북 TAO (2013)**
- 캐시 서버에 샤드를 안정 해시로 배치했더니 **부하가 고르지 않아서**, 한 샤드의 읽기를 여러 서버가 나눠 맡는 **샤드 복제(shard cloning)**를 했어요.
- 그래도 인기 객체는 다른 객체보다 **수십~수백 배(orders of magnitude) 더 자주** 조회돼서, 캐시 서버가 응답에 **접근 빈도**를 같이 보내고, 빈도가 기준을 넘으면 **클라이언트가 직접 작은 캐시에 저장**해요. 다음 요청에 버전 번호를 붙여 보내서 바뀌지 않았으면 데이터 없이 "그대로"라고만 받아요. 접근 빈도는 아주 인기 있는 객체의 요청을 **조절(throttle)**하는 데도 써요.

**먼저 찾아야 해요:** 키별 요청 수를 모니터링하거나 샘플링해서 핫 키를 찾아요. 유명인 계정은 미리 알 수 있으니 **처음부터 다른 경로**(로컬 캐시 + 복제)로 보내도 돼요.

(출처: [TAO 논문 PDF](https://www.usenix.org/system/files/conference/atc13/atc13-bronson.pdf) 5.3절)

---

## 11. 좋아요 수, 답글 수 같은 카운터는 어떻게 저장하고 갱신하나요?

5계층 캐시 중 **횟수(Counter)** 계층과, notes의 "카운터는 원자적 증가(`INCR`)에 최적화된 저장소가 맞다"는 보충이 이 내용이에요. (→ [notes.md 「캐시 구조」](notes.md#캐시-구조-cache-architecture))

**왜 따로 두나요?**
- `SELECT COUNT(*) FROM likes WHERE post_id = ?`는 좋아요가 많을수록 느려져요. 피드 한 화면에 글 20개면 이 쿼리가 20번이에요.
- 그래서 개수를 **미리 계산해 저장**해요. 페이스북 TAO도 "비싼 `SELECT COUNT` 쿼리를 피하려고 연관 개수를 **별도 테이블**에 저장"했고, 개수 조회(`assoc_count`)가 읽기 요청의 11.7%였어요.

**기본 구조**

| 저장 | 역할 |
|---|---|
| **행동 기록** (`likes(user_id, post_id)`) | "누가 눌렀나". 중복 방지(한 사람 한 번)와 취소에 필요해요. 행동 캐시 계층이 이걸 캐시해요. |
| **카운터** (`post_id → like_count`) | "몇 명이 눌렀나". 화면 표시용이에요. |

좋아요를 누르면 **행동 기록에 넣기에 성공했을 때만** 카운터를 1 올려요. 같은 사람이 두 번 눌러도 숫자가 두 번 오르지 않게 하기 위해서예요.

**인기 글의 카운터는 쓰기 핫 키예요.** 유명인 글에 초당 수만 번 좋아요가 몰리면 키 하나에 쓰기가 몰려요.

| 방법 | 설명 | 대가 |
|---|---|---|
| **카운터 분할 (sharded counter)** | `like:{post}:0` ~ `like:{post}:15`처럼 여러 키에 나눠 더하고, 읽을 때 합쳐요 | 읽기가 16번이 돼요 |
| **모아서 쓰기 (batching)** | 앱 서버나 스트림 처리기가 몇 초 동안 모은 증가분을 한 번에 더해요 | 숫자가 몇 초 늦어요 |
| **대략적으로 보여주기** | "1.2만"처럼 반올림해서 보여주면 정확한 값을 매번 읽을 필요가 없어요 | 정확한 값은 따로 조회 |

**정확성의 기준은 행동 기록이에요.** 카운터 캐시가 날아가거나 어긋나면 행동 기록에서 **다시 계산**할 수 있어야 해요. 카운터는 피드처럼 결과적 일관성으로 충분하지만, 본인이 누른 좋아요는 바로 반영돼 보여야 해요(7번의 read-your-writes와 같은 이야기예요).

(출처: [TAO 논문 PDF](https://www.usenix.org/system/files/conference/atc13/atc13-bronson.pdf) 5.2절·Figure 3, [Redis `INCR` 문서](https://redis.io/docs/latest/commands/incr/))

---

## 12. 시간순 피드와 랭킹 피드는 어떻게 다른가요? EdgeRank는 무엇이었고, 지금은 어떻게 바뀌었나요?

이 장은 **단순화를 위해 역시간순**으로 범위를 좁혔어요. (→ [notes.md 「요구사항」](notes.md#요구사항-requirements))

| | 시간순 (reverse chronological) | 랭킹 (ranked) |
|---|---|---|
| 정렬 기준 | 작성 시각 | "이 사용자가 관심 가질 확률" 예측값 |
| 장점 | 예측 가능, 구현 단순, 캐시·페이지네이션 쉬움 | 팔로우가 많아도 중요한 글을 놓치지 않음 |
| 단점 | 팔로우가 많으면 중요한 글이 묻혀요 | 왜 이 순서인지 알기 어렵고, 시스템이 훨씬 복잡해요 |
| 사용자 선택 | | 요즘 서비스는 시간순 보기도 같이 제공해요 |

**랭킹이 등장한 이유:** 인스타그램은 2016년 3월 15일 랭킹 피드를 발표하면서 "사람들은 평균적으로 **피드의 70%를 놓친다**"고 했어요. 순서는 **관심 가질 가능성, 게시자와의 관계, 게시 시점**으로 정한다고 했어요.

**EdgeRank (페이스북, 2010년 공개)**

피드의 각 항목(사람의 행동 하나 = "엣지")에 점수를 매겨 정렬하는 공식이었어요.

```
EdgeRank = Σ (친밀도 u_e × 가중치 w_e × 시간 감쇠 d_e)   ← 엣지(행동)마다 곱해서 더함
```

| 요소 | 의미 | 예 |
|---|---|---|
| **친밀도 (affinity)** | 보는 사람과 작성자가 얼마나 가까운가 | 자주 댓글 주고받는 친구일수록 높아요 |
| **가중치 (weight)** | 행동의 종류 | 댓글 > 좋아요 > 단순 클릭 |
| **시간 감쇠 (time decay)** | 오래된 글일수록 낮아요 | |

**지금은 머신러닝 랭킹이에요.**
- 2013년 8월, 페이스북 뉴스 피드 랭킹 담당 Lars Backstrom은 인터뷰에서 내부적으로 **EdgeRank라는 말을 약 2년 반 전부터 쓰지 않았고**, 피드 모델에 **약 10만 개의 가중치**가 있다고 했어요. 친밀도·가중치·시간 감쇠는 여전히 요소지만 "다른 것들도 똑같이 중요하다"고 했어요.
- 요즘 방식은 "좋아요를 누를 확률, 댓글을 달 확률, 오래 볼 확률…"처럼 **여러 행동의 확률을 예측**하고 가중합해서 점수를 내요. X가 공개한 홈 타임라인 랭커도 좋아요, 리트윗, 답글, 프로필 클릭, 신고 등 **10가지 행동 확률**을 예측하고 그 가중합을 최종 점수로 써요. 2023년 4월 기준 README에 적힌 가중치는 예를 들어 좋아요 0.5, 리트윗 1.0, 답글 13.5, "작성자가 반응한 답글" 75.0이고, 부정적 피드백은 −74.0, 신고는 **−369.0**이에요. 좋아요보다 대화(답글)를 훨씬 크게 치고, 신고될 만한 글은 강하게 깎는다는 뜻이에요.
- 인스타그램도 지금은 "Latest(최신)"를 누르면 팔로우하는 계정의 글을 **역시간순**으로 보여주는 선택지를 같이 제공해요.

> 💡 보충: EdgeRank를 공개한 행사(2010년 f8)를 많은 글이 언급하지만, 위키백과는 "2010년에 단순화된 버전이 공개됐다"고만 적고 있어요. 페이스북이 EdgeRank를 그만 쓴 시점도 자료마다 "2011년", "2013년 기준 약 2년 반 전"으로 표현이 조금 달라요.

(출처: [Instagram, "See Posts You Care About First in Your Feed" (2016)](https://about.instagram.com/blog/announcements/see-posts-you-care-about-first-in-your-feed), [위키백과 EdgeRank](https://en.wikipedia.org/wiki/EdgeRank), [MarTech, "EdgeRank Is Dead"](https://martech.org/edgerank-is-dead-facebooks-news-feed-algorithm-now-has-close-to-100k-weight-factors/), [X 랭커 README](https://github.com/twitter/the-algorithm-ml/blob/main/projects/home/recap/README.md), [Meta 투명성 센터: Instagram 피드 추천](https://transparency.meta.com/features/explaining-ranking/ig-feed-recommendations))

---

## 13. 랭킹을 넣으면 이 장의 설계(팬아웃, 피드 캐시, 페이지네이션)는 어떻게 바뀌나요?

**피드 캐시가 "완성된 피드"에서 "후보 목록"으로 바뀌어요.** 이 장의 설계는 피드 캐시를 그대로 잘라서 보여주지만, 랭킹 피드는 후보를 넓게 모은 뒤 점수를 매겨 고르는 **여러 단계 파이프라인**이 돼요.

**X(트위터) 홈 타임라인의 단계 (2023년 공개 코드 기준)**

| 단계 | 하는 일 | 이 장 설계와의 관계 |
|---|---|---|
| ① **후보 수집** (candidate sourcing) | 여러 출처에서 최근·관련 글을 모아요. 공식 블로그는 요청마다 수억 개 중 **약 1,500개**를 뽑는다고 했어요. 팔로우한 계정 글(in-network)은 검색 인덱스에서, 팔로우 안 한 계정 글(out-of-network)은 별도 서비스에서 가져와요 | 이 장의 피드 캐시는 **in-network 후보 출처 하나**가 돼요 |
| ② **특징 채우기** (feature hydration) | 랭킹에 필요한 **약 6,000개 특징**을 가져와요 | 이 장의 hydration보다 훨씬 무거워요 |
| ③ **점수 매기기** | 신경망 랭커가 행동 확률을 예측하고 가중합해요 (→ 12번) | 새로 생기는 단계 |
| ④ **필터·휴리스틱** | 작성자 다양성, in/out-network 비율 조정, 이미 본 글 제거, 차단·뮤트 가시성 필터 | 8번의 "조회 시 거르기"가 여기 들어가요 |
| ⑤ **섞기** (mixing) | 광고, 팔로우 추천 같은 글이 아닌 항목을 끼워 넣어요 | |

**바뀌는 점 정리**

| 영역 | 시간순 (이 장) | 랭킹 |
|---|---|---|
| 팬아웃 | 피드를 완성해 두는 용도 | **후보를 미리 모아 두는** 용도. push/pull/혼합 논의는 그대로 유효해요 |
| 피드 캐시 크기 | 보여줄 만큼 | 랭킹이 고를 수 있도록 더 넉넉하게 |
| 조회 비용 | 캐시 읽기 + hydration | 후보 수집 + 특징 수천 개 + 모델 추론. **조회가 훨씬 비싸요** |
| 결과 캐시 | 피드 캐시 자체가 결과 | 랭킹 결과를 세션 동안 잠깐 캐시하기도 해요 |
| 페이지네이션 | `(시각, ID)` 커서로 충분 (→ 5번) | 다시 랭킹하면 순서가 바뀌어서, **이미 보여준 글 ID를 기억해 제외**하거나 한 번 랭킹한 결과를 세션 동안 고정해요. X 코드에도 "이미 본 글 제거" 단계가 있어요 |
| 모니터링 | QPS, 지연, 캐시 적중률 | 여기에 **참여율**(좋아요, 체류 시간 등)과 모델 품질 지표가 더해져요 |

**면접 팁:** "시간순으로 단순화한다"고 합의했더라도, 마무리에서 "랭킹을 넣는다면 피드 캐시를 후보 출처로 두고 그 뒤에 랭킹 단계를 붙이겠다"고 확장 방향을 말하면 좋아요. (→ [3장 답변 9번](../Ch3/answers.md#9-4단계-마무리에서는-무엇을-말해야-하나요))

> 💡 보충: "약 1,500개 후보"는 X 공식 엔지니어링 블로그 글(2023년 3월)에 나온 값이에요. 이 블로그는 자동 접속을 막아서(HTTP 403) 직접 열어 확인하지는 못했고, 검색 결과에 인용된 원문("we attempt to extract the best 1500 Tweets from a pool of hundreds of millions")으로 확인했어요. in-network가 약 절반이라는 값은 GitHub README의 "검색 인덱스가 전체 글의 약 50%를 담당"이라는 문장으로 확인했어요. 랭커의 파라미터 수(약 4,800만 개)는 2차 자료에만 있고 공식 README에는 없어서 여기서는 빼어요.

(출처: [X home-mixer README](https://github.com/twitter/the-algorithm/blob/main/home-mixer/README.md), [X 추천 알고리즘 저장소 README](https://github.com/twitter/the-algorithm), [X 랭커 README](https://github.com/twitter/the-algorithm-ml/blob/main/projects/home/recap/README.md), [X Engineering, "Twitter's Recommendation Algorithm" (2023)](https://blog.x.com/engineering/en_us/topics/open-source/2023/twitter-recommendation-algorithm))

---

## 14. 팔로우한 사람이 없는 신규 사용자(콜드 스타트)의 피드는 어떻게 채우나요?

이 장의 설계는 "친구의 글"만 피드에 넣어서, **친구가 0명이면 피드도 비어 있어요.** 빈 화면은 신규 사용자가 떠나는 가장 큰 이유라서 따로 다뤄야 해요.

**① 피드를 채울 다른 출처를 써요**

| 출처 | 예 |
|---|---|
| **인기 글** | 전체·지역·언어별 인기 글. 모든 신규 사용자가 같이 쓰니 캐시하기 좋아요 |
| **관심사 기반** | 가입할 때 고른 주제의 인기 글 |
| **팔로우 안 한 계정의 추천 글 (out-of-network)** | X의 홈 타임라인은 팔로우하지 않은 계정의 글도 후보로 써요. (→ 13번) |

**② 빨리 팔로우하게 도와요**

- 가입 단계에서 **추천 계정**을 보여줘요(연락처, 인기 계정, 고른 관심사). X도 계정 추천 서비스(Follow Recommendations Service)가 추천 계정과 그 계정의 글을 후보로 제공해요.
- 친구 그래프가 생기기 시작하면 "친구의 친구" 추천이 가능해져요. (→ 9번의 다단계 그래프 질의)

**③ 처음 팔로우할 때 피드를 바로 채워요 (backfill)**

push 모델에서는 **팔로우 이후에 올라온 글만** 내 피드에 들어와요. 그래서 처음 10명을 팔로우해도 피드가 여전히 비어 있을 수 있어요. 팔로우하는 순간 그 사람의 **최근 글 몇 개를 pull해서 내 피드 캐시에 넣어** 주면 바로 채워져요. 6번의 "돌아온 사용자" 재구성과 같은 방법이에요.

**④ 반대쪽 콜드 스타트: 신규 작성자**

팔로워가 없는 사람의 글은 아무 피드에도 안 들어가요. 랭킹 피드에서는 새 글에 대한 반응 데이터가 없어서 점수를 매기기도 어려워요. 그래서 일부 사용자에게 **조금씩 노출해 보고 반응을 보며** 넓혀 가는 방식(탐색)을 써요. 이건 추천 시스템 영역이라 이 장의 범위 밖이에요.

**설계 관점 정리:** 콜드 스타트 해결책은 결국 "피드 = 팔로우한 사람의 글"이라는 가정을 깨고, **후보 출처를 여러 개로 늘리는 것**이에요. 그래서 13번의 "후보 수집 → 랭킹" 구조와 자연스럽게 이어져요.

(출처: [X 추천 알고리즘 저장소 README](https://github.com/twitter/the-algorithm), [X home-mixer README](https://github.com/twitter/the-algorithm/blob/main/home-mixer/README.md))

---

## 15. 이미지·동영상이 들어간 글은 업로드부터 피드에 보이기까지 어떻게 처리하나요?

사이트 요구사항에 "이미지, 동영상 포함"이 있고, notes 보충에 "미디어 파일은 CDN에 저장"이 있어요. (→ [notes.md 「뉴스 피드 조회 상세」](notes.md#뉴스-피드-조회-상세-news-feed-retrieval-deep-dive)) CDN 동작 자체는 1장에 있어요. (→ [1장 notes 7절](../Ch1/notes.md#7-콘텐츠-전송-네트워크-cdn), [1장 답변 4번](../Ch1/answers.md#4-cdn에-대한-내용-동적-콘텐츠-캐싱))

**핵심: 미디어 파일은 피드 경로(팬아웃, 피드 캐시)에 절대 태우지 않아요.** 피드 캐시에는 글 ID만, 글에는 **미디어 ID(또는 URL)**만 들어가요.

**흐름**

```
① 클라이언트 → 미디어 서비스: "업로드할게요"  → 업로드용 URL 발급 (예: S3 미리 서명된 URL)
② 클라이언트 → 객체 저장소: 파일을 직접 업로드 (웹 서버를 거치지 않음)
③ 업로드 완료 이벤트 → 처리 워커: 썸네일·여러 해상도 이미지 생성, 동영상 트랜스코딩
④ 클라이언트 → POST /v1/me/feed: content + media_id 목록
⑤ 팬아웃: 다른 글과 똑같이 글 ID만 전파
⑥ 조회: hydration 때 media_id → CDN URL(해상도별)로 바꿔 JSON에 넣음
⑦ 클라이언트가 화면 크기에 맞는 URL로 CDN에서 직접 받음
```

| 포인트 | 이유 |
|---|---|
| **직접 업로드** (②) | 큰 파일이 웹 서버를 거치면 웹 서버가 대역폭과 연결을 오래 잡아먹어요. AWS 문서도 미리 서명된 URL을 쓰면 상대방이 **AWS 자격 증명 없이** 업로드할 수 있다고 해요. URL은 만료 시간과 만든 사람의 권한으로 제한돼요. |
| **여러 해상도** (③) | 피드 목록에서는 작은 썸네일, 탭하면 큰 이미지. 모바일 데이터와 로딩 시간을 아껴요. |
| **동영상은 처리 시간이 길어요** (③) | 트랜스코딩이 끝나기 전에 글을 공개할지(처리 중 표시) 정해야 해요. 트랜스코딩 파이프라인은 14장에 있어요. (→ [14장 notes 「동영상 트랜스코딩」](../Ch14/notes.md#동영상-트랜스코딩-video-transcoding)) |
| **피드 JSON에는 URL만** (⑥) | 응답이 작아지고, 미디어는 사용자 가까운 CDN 서버에서 받아요. |
| **삭제·비공개** | 글을 지워도 CDN에 캐시된 사본이 남을 수 있어요. 비공개 미디어는 **만료되는 서명 URL**로 주거나 CDN 무효화를 해요. (→ 8번) |

> 💡 보충: 인스타그램은 초기(2011년)에 사진 수 TB를 **Amazon S3**에 저장하고 **Amazon CloudFront**를 CDN으로 썼어요. 피드와 사진 저장이 완전히 다른 시스템이라는 점이 위 구조와 같아요.

(출처: [AWS S3 「미리 서명된 URL로 객체 업로드」](https://docs.aws.amazon.com/AmazonS3/latest/userguide/PresignedUrlUploadObject.html), [High Scalability, "Instagram Architecture: 14 Million users, Terabytes of Photos"](https://highscalability.com/instagram-architecture-14-million-users-terabytes-of-photos/))

---

## 16. 실제 서비스(트위터, 페이스북, 인스타그램)는 뉴스 피드를 어떻게 만들었나요?

이 장의 설계는 **트위터식 push + 유명인 pull**에 가까워요. 그런데 실제 서비스는 서로 꽤 다른 길을 갔어요.

| | 트위터 (2012~2013 발표) | 페이스북 Multifeed (2015 글) | 인스타그램 (초기, 2011~2013) |
|---|---|---|---|
| **기본 방식** | **push** (쓰기 시점 팬아웃) | **pull** (읽기 시점에 모아서 랭킹) | **push** |
| **피드 저장** | Redis 클러스터의 사용자별 홈 타임라인, **최대 800개** | 리프(leaf) 서버가 최근 활동을 **메모리에 인덱싱** | Redis(메인 피드, 활동 피드) → 이후 Cassandra |
| **저장 항목** | 트윗 ID + 작성자 ID + 4바이트 플래그 | 친구들의 최근 활동 | (공개 자료에서 확인 못 함) |
| **팬아웃 처리** | 한 번에 4,000개 목적지씩 파이프라인 | 팬아웃 없음. 애그리게이터가 리프들에 질의 | Gearman 작업 큐 → Celery + RabbitMQ |
| **유명인** | 레이디 가가(3,100만) 최대 5분 → 읽을 때 합치는 방향으로 | 처음부터 pull이라 쓰기 핫키 문제가 없어요 | (공개 자료에서 확인 못 함) |
| **비활성 사용자** | 30일 안에 로그인한 사용자만 캐시 | 해당 없음 | |
| **규모** | 타임라인 조회 초당 30만 건, 하루 전달 300억 건 | 복제본 하나 = 리프 약 20대 | |
| **정렬** | 시간순 (당시) | 랭킹 | 시간순 → 2016년 랭킹 |

**트위터:** 이 장의 설계와 거의 같아요. 홈 타임라인을 Redis에 **3벌 복제**해 두고, 활성 사용자에게만 push하고, 캐시에서 빠진 사용자는 디스크에서 느리게 재구성해요. 팬아웃 목표는 5초였지만 팔로워가 아주 많은 계정은 지키지 못해서, **유명인은 읽을 때 합치는 혼합 방식**을 계획했어요. 이후 2023년에 공개한 "For You" 타임라인은 후보 수집 → 랭킹 구조예요. (→ 13번)

**페이스북:** 반대로 **읽기 시점 팬아웃**이에요. Multifeed는 **애그리게이터**(질의 엔진: 친구 목록을 보고 최근 활동을 모아 랭킹·필터링)와 **리프**(최근 활동을 메모리에 인덱싱하는 분산 저장소)로 나뉘어요. 처음엔 애그리게이터와 리프를 한 서버에 같이 두었다가, 2015년에 **서로 다른 하드웨어로 분리**해서 RAM 사용을 75~80% 줄이고 애그리게이터 지연을 10% 줄였다고 했어요. 소셜 그래프와 객체는 TAO가 맡아요. (→ 9번) pull을 택한 배경에는 **랭킹**이 있어요. 어차피 조회 때마다 사람별로 다르게 점수를 매겨야 하니, 미리 만들어 둔 순서의 가치가 작아요.

**인스타그램:** 초기에는 Redis가 메인 피드와 활동 피드를 맡고, 피드 팬아웃은 **Gearman 작업 큐**로 비동기 처리했어요. PyCon 2013 발표에서는 이걸 **Celery + RabbitMQ**로 바꾼 경험을 소개했어요. 이후 피드 데이터가 커지면서 RAM 비용 때문에 Redis에서 **Cassandra**로 옮겼다고 Fashiolista CTO의 글이 전해요. 2016년에는 랭킹 피드로 바꿨어요. (→ 12번)

**배울 점**
- **정렬 방식이 팬아웃 방식을 좌우해요.** 시간순이면 미리 만들어 두기(push)가 유리하고, 개인화 랭킹이 강할수록 읽을 때 모으기(pull)나 "후보 미리 모으기 + 읽을 때 랭킹"으로 가요.
- **RAM은 비싸요.** 피드를 메모리에 다 두면 결국 비용 문제가 와요. 그래서 ID만 저장하고, N개로 자르고, 비활성 사용자를 빼고, 디스크 저장소로 옮겨요. (→ 4번, 6번)
- 숫자는 **발표 당시** 값이에요. 지금 아키텍처는 많이 바뀌었을 수 있어요.

(출처: [High Scalability, Twitter 아키텍처 요약](https://highscalability.com/the-architecture-twitter-uses-to-deal-with-150m-active-users/), [Engineering at Meta, "Serving Facebook Multifeed: Efficiency, performance gains through redesign" (2015)](https://engineering.fb.com/2015/03/10/production-engineering/serving-facebook-multifeed-efficiency-performance-gains-through-redesign/), [High Scalability, Instagram 아키텍처 (2011)](https://highscalability.com/instagram-architecture-14-million-users-terabytes-of-photos/), [PyCon 2013 「Messaging at Scale at Instagram」](https://pycon-archive.python.org/2013/schedule/presentation/106), [High Scalability, "Design Decisions for Scaling Your High Traffic Feeds"](https://highscalability.com/design-decisions-for-scaling-your-high-traffic-feeds/), [TAO 논문 (USENIX ATC 2013)](https://www.usenix.org/conference/atc13/technical-sessions/presentation/bronson))
