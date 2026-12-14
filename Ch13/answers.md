# Chapter 13 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 개략적 추정: [2장 답변](../Ch2/answers.md) · 안정 해시·핫 키: [5장 답변](../Ch5/answers.md)

---

## 1. 규모 추정(피크 QPS 48,000, 하루 0.4GB)을 다시 계산하면 맞나요? 트라이 전체는 메모리를 얼마나 차지하나요?

원서의 가정(DAU 1,000만, 1인당 10회, 검색어 20바이트, 글자마다 요청 1번, 새 검색어 20%)과 계산 과정은 notes에 있어요. (→ [notes.md 「요구사항」](notes.md#요구사항-requirements))

코드로 다시 계산하고, 사이트가 다루지 않는 **트라이 크기**까지 어림해 봐요. 아래 트라이 크기 가정(검색어 1억 개, 검색어당 새 노드 5개 등)은 설명을 위한 **예시 값**이에요.

```python
DAU = 10_000_000
searches = 10          # 1인당 하루 검색 수
chars = 20             # 검색어 1개 = 20바이트 = 평균 20번 요청
avg_qps = DAU * searches * chars / 86_400
print(f"평균 QPS = {avg_qps:,.0f}, 피크(×2) = {avg_qps * 2:,.0f}")
print(f"하루 검색어 원본 = {DAU * searches * chars / 1e9:.1f} GB, 그중 새 검색어(20%) = {DAU * searches * chars * 0.2 / 1e9:.1f} GB")

# 트라이(키-값 저장소) 크기 추정: 가정은 모두 예시
unique_queries = 100_000_000          # 임계값을 넘겨 트라이에 들어가는 검색어 수
prefixes_per_query = 5                # 공통 접두어를 빼고 검색어 1개가 새로 만드는 노드 수(가정)
prefixes = unique_queries * prefixes_per_query
key_bytes = 10                        # 접두어 키 평균 길이
k = 5
for label, entry in [("검색어 문자열(20B)+빈도(8B)", 28), ("검색어 ID(8B)만 저장", 8)]:
    total = prefixes * (key_bytes + k * entry)
    print(f"{label}: 접두어 {prefixes/1e6:,.0f}M개 × {key_bytes + k*entry}B ≈ {total/1e9:,.0f} GB")
```

실행 결과:
```
평균 QPS = 23,148, 피크(×2) = 46,296
하루 검색어 원본 = 2.0 GB, 그중 새 검색어(20%) = 0.4 GB
검색어 문자열(20B)+빈도(8B): 접두어 500M개 × 150B ≈ 75 GB
검색어 ID(8B)만 저장: 접두어 500M개 × 50B ≈ 25 GB
```

**읽는 법**
- **QPS는 맞아요.** 평균은 정확히 23,148이고, 원서는 이걸 약 24,000으로 올려 잡은 뒤 2배를 해서 48,000이 나왔어요. 정확히 2배를 하면 46,296이에요. 어림셈이니 둘 다 괜찮아요. (→ [2장 답변 10번](../Ch2/answers.md#10-qps와-피크-qps는-어떻게-추정하나요-읽기쓰기-비율은-왜-따로-봐야-하나요))
- **0.4GB는 "새 검색어 문자열"만이에요.** 로그 원본은 하루 2GB이고, 여기에 시각·사용자 ID·지역 같은 메타데이터가 붙으면 몇 배가 돼요. 0.4GB를 트라이 크기나 로그 크기로 읽으면 안 돼요. (→ [2장 답변 11번](../Ch2/answers.md#11-저장소-요구량을-추정할-때-빠뜨리기-쉬운-것은-무엇인가요))
- **트라이는 수십 GB 수준이에요.** 노드마다 top-5 목록을 들고 있어도, 위 가정에선 25~75GB예요. 요즘 서버 몇 대의 메모리에 들어가는 크기라서, **샤딩보다 통째로 복제**하는 선택지도 생겨요. (→ 11번)
- 검색어 ID만 저장하면 목록이 작아지지만, ID → 문자열 표가 따로 필요해요(1억 개 × 약 28바이트 ≈ 2.8GB). 대신 조회할 때 한 번 더 찾아야 해요.
- 한국어처럼 UTF-8에서 글자당 3바이트인 언어를 넣으면 "20바이트 = 20글자 = 요청 20번" 등식이 깨져요. (→ 15번)

---

## 2. 노드마다 top-k를 캐시하면 저장 공간이 얼마나 늘어나나요? "O(1) 조회"는 정확히 무슨 뜻인가요?

캐시가 없을 때의 O(p) + O(c) + O(c log c)와 두 가지 최적화로 O(1)이 되는 과정은 notes에 있어요. (→ [notes.md 「최적화」](notes.md#최적화-optimizations))

**공간: 노드 수 × k가 상한이에요.**
- 노드 하나에 최대 k개 항목을 저장하니까 전체 캐시 항목은 **노드 수 × k 이하**예요.
- 검색어 하나는 **자기 접두어 노드들에만** 들어갈 수 있어요. 길이 L인 검색어는 최대 L개 목록에 들어가요. 그래서 인기 검색어 하나가 수십 개 목록에 복사돼요.
- 항목에 **문자열 대신 검색어 ID(포인터)**를 저장하면 크기가 크게 줄어요. (→ 1번)

notes의 그림 예시(tr·be 아래 검색어)로 노드별 캐시 트라이를 만들어 봐요. k = 2예요.

```python
import heapq

class Node:
    __slots__ = ("children", "freq", "top")
    def __init__(self):
        self.children = {}
        self.freq = 0      # 이 노드에서 끝나는 검색어의 빈도 (0이면 검색어 아님)
        self.top = []      # 캐시된 상위 k개 [(빈도, 검색어), ...]

def build(freq_table, k):
    root = Node()
    for q, f in freq_table.items():
        node = root
        for ch in q:
            node = node.children.setdefault(ch, Node())
        node.freq = f

    def fill(node, prefix):  # 후위 순회: 자식의 top-k를 모아 내 top-k를 만듦
        cands = [(node.freq, prefix)] if node.freq else []
        for ch, child in node.children.items():
            fill(child, prefix + ch)
            cands.extend(child.top)
        node.top = heapq.nsmallest(k, cands, key=lambda x: (-x[0], x[1]))  # 빈도 내림차순, 같으면 사전순
    fill(root, "")
    return root

def suggest(root, prefix):
    node = root
    for ch in prefix:
        node = node.children.get(ch)
        if node is None:
            return []
    return [q for _, q in node.top]   # 서브트리 탐색 없이 캐시를 그대로 반환

freq = {"tree": 10, "true": 35, "try": 29, "toy": 14, "wish": 25, "win": 50,
        "be": 15, "bee": 20, "beer": 10, "best": 35, "bet": 29}
k = 2
root = build(freq, k)
print("tr  →", suggest(root, "tr"))
print("be  →", suggest(root, "be"))
print("w   →", suggest(root, "w"))
print("xyz →", suggest(root, "xyz"))

def count(node):
    n, e = 1, len(node.top)
    for c in node.children.values():
        cn, ce = count(c)
        n, e = n + cn, e + ce
    return n, e
nodes, entries = count(root)
print(f"노드 {nodes}개, 캐시 항목 {entries}개 (검색어 {len(freq)}개, 노드당 최대 {k}개)")
```

실행 결과:
```
tr  → ['true', 'try']
be  → ['best', 'bet']
w   → ['win', 'wish']
xyz → []
노드 22개, 캐시 항목 30개 (검색어 11개, 노드당 최대 2개)
```

검색어 11개, 노드 22개인데 캐시 항목은 30개예요. 검색어 수보다 캐시 항목이 훨씬 많아지는 게 바로 "공간을 내주고 시간을 사는" 트레이드오프예요.

**"O(1)"의 정확한 뜻**
- **접두어 길이 ≤ 50, k = 5라는 상수 덕분에** O(1)이에요. 실제로는 접두어를 따라 내려가거나 해시하는 데 O(p), 목록을 돌려주는 데 O(k)가 들어요. 둘 다 상한이 정해져 있으니 상수로 본 거예요.
- 키-값 저장소로 바꾸면(→ [notes.md 「개선된 설계」](notes.md#개선된-설계-updated-design)) 조회는 `get(prefix)` 한 번이에요.
- 실제 응답 시간은 자료구조보다 **네트워크 왕복**이 좌우해요. 100ms 예산 중 상당 부분을 클라이언트 ↔ 서버 왕복이 차지해요. 그래서 클라이언트 쪽 최적화(→ 10번)가 중요해요.

> 💡 보충: 노드마다 **정확히 k개만** 저장하면, 필터(→ 12번)가 그중 하나를 지울 때 결과가 k개보다 적어져요. 그래서 실무에서는 k보다 조금 많이(예: 2k) 저장하고, 응답할 때 k개로 자르기도 해요.

---

## 3. 노드별 top-k 목록은 트라이를 만들 때 어떻게 채우나요? 힙(heap)은 어디에 쓰나요?

notes는 "노드마다 top-k를 캐시한다"고만 하고, **어떻게 채우는지**는 다루지 않아요. (→ [notes.md 「상위 k개 검색어를 찾는 단계」](notes.md#상위-k개-검색어를-찾는-단계))

**아래에서 위로(후위 순회) 채워요.** 2번 코드의 `fill` 함수가 이 방식이에요.

```
노드의 top-k = 상위 k개( [이 노드에서 끝나는 검색어] + 각 자식의 top-k )
```

- **왜 맞나요?** 어떤 검색어가 노드 X의 서브트리 전체에서 상위 k 안에 든다면, 그 검색어가 속한 **자식 서브트리 안에서도** 당연히 상위 k 안에 들어요. 그래서 자식들의 top-k만 모아도 빠지는 답이 없어요.
- **비용:** 노드마다 "자식 수 × k"개 후보에서 k개를 고르니 전체가 대략 O(노드 수 × k log k)예요. 노드마다 서브트리 전체를 다시 훑는 것보다 훨씬 싸요.
- 이 계산은 **작업 서버(Workers)**가 주 1회 오프라인으로 해요. (→ [notes.md 「개선된 설계」](notes.md#개선된-설계-updated-design))

**힙은 "많은 후보 중 상위 k개"를 고를 때 써요.** 전부 정렬하면 O(n log n)이지만, 크기 k인 **최소 힙**을 유지하면 O(n log k)이고 메모리도 k개면 돼요. 데이터를 한 번만 훑으면 되니 스트림에도 쓸 수 있어요.

```python
import heapq

def top_k_stream(items, k):
    """크기 k인 최소 힙: 지금까지 본 것 중 상위 k개만 유지"""
    heap = []                       # (빈도, 검색어), 맨 위 = k개 중 가장 작은 것
    for q, f in items:
        if len(heap) < k:
            heapq.heappush(heap, (f, q))
        elif f > heap[0][0]:        # 현재 k등보다 크면 교체
            heapq.heapreplace(heap, (f, q))
    return sorted(heap, reverse=True)

# 결정적인 가짜 데이터 10만 건 (난수 대신 곱셈 해시)
items = [(f"q{i}", (i * 7919) % 100_003) for i in range(100_000)]
k = 5
a = top_k_stream(items, k)
b = sorted(((f, q) for q, f in items), reverse=True)[:k]
print(a)
print("전체 정렬 결과와 같은가:", a == b)
```

실행 결과:
```
[(100002, 'q52685'), (100001, 'q5367'), (100000, 'q58052'), (99999, 'q10734'), (99998, 'q63419')]
전체 정렬 결과와 같은가: True
```

파이썬은 `heapq.nlargest(k, items)`가 같은 일을 해요. 문서에도 n이 작을 때 가장 좋다고 적혀 있어요.

**분산 환경에서 주의할 점: "부분 top-k를 합치기"는 언제 맞나요?**

| 데이터 나누는 방식 | 각 조각의 top-k를 합쳐도 되나요? |
|---|---|
| **검색어 기준**(같은 검색어는 한 조각에만) | 돼요. 각 검색어의 전체 횟수가 한 조각에 다 있으니까요. |
| **시간·서버 기준**(같은 검색어가 여러 조각에 나뉨) | **안 돼요.** 조각마다 6위였던 검색어가 합치면 1위일 수 있어요. 먼저 검색어별로 횟수를 **합산**하고(→ 6번) 그다음 top-k를 골라야 해요. |

(출처: [Python heapq 문서](https://docs.python.org/3/library/heapq.html))

---

## 4. 트라이 말고 정렬 배열 + 이진 탐색, 삼진 탐색 트리(TST), 압축 트라이 같은 자료구조는 어떻게 다른가요?

notes는 SQL `LIKE` → 트라이 → 키-값 저장소 순서로 설명해요. (→ [notes.md 「질의 서비스」](notes.md#질의-서비스-query-service), [「트라이 자료구조」](notes.md#트라이-자료구조-trie-data-structure))

| 자료구조 | 접두어 찾기 | top-k 얻기 | 공간 | 특징 |
|---|---|---|---|---|
| **DB + `LIKE 'tw%'`** | B-트리 인덱스로 범위 검색 | 범위 전체를 정렬 | 작음 | 짧은 접두어(`t%`)는 범위가 커서 느려요 |
| **정렬 배열 + 이진 탐색** | O(log n)으로 구간 찾기 | 구간이 크면 별도 장치 필요 | 아주 작음 | 단순, 캐시 친화적. 갱신은 어려워요 |
| **트라이** | O(p) | 노드별 캐시로 O(k) | 큼 (노드마다 자식 포인터) | 이 장의 기본안 |
| **압축 트라이 (radix/Patricia)** | O(p) | 위와 같음 | 트라이보다 작음 | 자식이 하나뿐인 노드 사슬을 한 간선(문자열)으로 합쳐요 |
| **삼진 탐색 트리 (TST)** | 평균 O(log n + p) | 위와 같음 | 트라이보다 작음 | 노드마다 자식 3개(작음/같음/큼). 26칸 배열이 필요 없어요 |
| **FST** | O(p) | 가중치로 상위 경로 탐색 | 가장 작은 편 | 접미어까지 공유. 불변(immutable). (→ 5번) |
| **키-값 저장소 (접두어 → top-k)** | 해시 한 번 | 값 그대로 | 큼 (접두어마다 목록) | 이 장의 최종안. 분산하기 쉬워요 |

**정렬 배열 + 이진 탐색 예시:** 정렬된 배열에서 접두어로 시작하는 문자열은 **연속된 구간**에 모여 있어요. 그래서 구간의 시작과 끝을 이진 탐색으로 찾으면 돼요.

```python
from bisect import bisect_left

words = sorted(["be", "bee", "beer", "best", "bet", "tree", "true", "try", "twitch", "twitter"])

def prefix_range(arr, p):
    lo = bisect_left(arr, p)
    hi = bisect_left(arr, p[:-1] + chr(ord(p[-1]) + 1))  # 마지막 글자를 하나 올린 값 = 구간의 끝
    return lo, hi

for p in ["be", "tr", "tw", "x"]:
    lo, hi = prefix_range(words, p)
    print(f"{p!r}: 인덱스 [{lo}, {hi}) → {words[lo:hi]}")
```

실행 결과:
```
'be': 인덱스 [0, 5) → ['be', 'bee', 'beer', 'best', 'bet']
'tr': 인덱스 [5, 8) → ['tree', 'true', 'try']
'tw': 인덱스 [8, 10) → ['twitch', 'twitter']
'x': 인덱스 [10, 10) → []
```

- **한계:** 구간은 금방 찾지만, `a` 같은 짧은 접두어는 구간이 전체의 몇 %나 돼요. 그 안에서 top-k를 고르려면 결국 큰 구간을 훑어야 해요. 그래서 짧은 접두어만 top-k를 미리 계산해 두거나, 구간 최댓값 자료구조(세그먼트 트리 등)를 덧붙여요.
- **Redis의 `ZRANGEBYLEX`**가 이 방식이에요. 같은 점수로 넣은 정렬 집합(sorted set)에서 사전순 범위를 O(log N + M)에 꺼내요. 문서도 소문자로 바꾼 앞부분 + 원래 표기를 `foo:Foo`처럼 저장하는 자동완성용 예를 들어요.
- **DB 인덱스 주의:** PostgreSQL은 DB가 "C" 로캘이 아니면 기본 B-트리 인덱스로 `LIKE 'tw%'`를 처리하지 못해서 `text_pattern_ops` 같은 연산자 클래스가 필요해요.

**TST:** 위키백과에 따르면 TST는 표준 트라이보다 **공간 효율이 좋은 대신 느려요.** 각 노드의 "같음" 서브트리가 그 접두어로 시작하는 문자열들이라서 자동완성에 그대로 쓸 수 있어요.

(출처: [Redis ZRANGEBYLEX 문서](https://redis.io/docs/latest/commands/zrangebylex/), [PostgreSQL 「Operator Classes」](https://www.postgresql.org/docs/current/indexes-opclass.html), [위키백과 「Ternary search tree」](https://en.wikipedia.org/wiki/Ternary_search_tree))

---

## 5. Elasticsearch/Lucene 같은 검색 엔진은 자동완성을 어떻게 구현하나요? FST는 트라이와 무엇이 다른가요?

**Elasticsearch의 completion suggester**가 이 장의 설계와 가장 닮았어요.

| 항목 | completion suggester | 이 장의 설계 |
|---|---|---|
| 자료구조 | 메모리에 올린 **FST** | 노드별 top-k 캐시 트라이 |
| 순위 기준 | 문서마다 넣는 정수 `weight` | 검색 빈도 |
| 만드는 시점 | 색인할 때 **세그먼트마다** 만들고, 검색할 때 세그먼트별 결과를 합침 | 매주 통째로 재생성 |
| 반영 속도 | 준실시간(refresh 후 보임) | 주 1회 |
| 비용 | 문서: "빠른 조회를 위한 자료구조지만 **만드는 비용이 크고 메모리에 저장**돼요" | 공간을 써서 속도를 삼 |
| 오타 허용 | `fuzzy` 옵션 (→ 14번) | 없음 |

- FST 질의는 전문 검색이 아니라 **왼쪽부터 따라가는 접두어 매칭**이에요. 그래서 "new york hotel"을 "hotel"로는 못 찾아요. 중간 단어부터 찾아야 하면 `search_as_you_type` 필드(shingle(연속 단어 묶음)과 edge n-gram 하위 필드를 만들어 `bool_prefix` 질의로 아무 위치의 단어나 매칭)를 써요.
- `skip_duplicates`(기본 false)를 켜면 같은 추천어를 가진 문서가 하나만 나오지만, 상위 N개를 찾느라 더 많이 방문해서 느려질 수 있어요.

**FST(유한 상태 변환기, Finite State Transducer)는 트라이와 무엇이 다른가요?**
- 트라이는 **공통 접두어만** 공유해요. FST(값이 없는 FSA 포함)는 **접두어와 접미어를 모두 공유**해요. 예를 들어 "tapping", "topping", "stopping"의 끝부분 "pping"을 한 번만 저장해요.
- 대신 **키를 사전순으로 넣어야** 만들 수 있고, 만든 뒤엔 **수정할 수 없어요.** "매주 통째로 다시 만들어 교체"하는 이 장의 갱신 방식과 잘 맞아요.
- **크기 예:** Lucene의 FST 구현을 소개한 글(McCandless, 2010)은 위키백과 1,000만 문서 색인의 용어 980만 개를 담은 FST가 **69MB**였다고 해요. Rust `fst` 라이브러리 저자의 실험에선 정렬·중복 제거된 URL 16억 개(134GB)가 FST로 **27GB**가 됐어요. 압축률만 보면 gzip(15GB)이 더 작지만, FST는 압축된 상태 그대로 **검색**할 수 있다는 게 장점이에요.

(출처: [Elasticsearch suggesters 문서](https://www.elastic.co/docs/reference/elasticsearch/rest-apis/search-suggesters), [Elastic 블로그 「You Complete Me」](https://www.elastic.co/blog/you-complete-me), [search_as_you_type 문서](https://www.elastic.co/docs/reference/elasticsearch/mapping-reference/search-as-you-type), [McCandless, 「Using Finite State Transducers in Lucene」](https://blog.mikemccandless.com/2010/12/using-finite-state-transducers-in.html), [Andrew Gallant, 「Index 1,600,000,000 Keys with Automata and Rust」](https://burntsushi.net/transducers/))

---

## 6. 분석 로그를 집계해서 빈도 테이블을 만드는 과정은 구체적으로 어떻게 되나요?

구성요소(분석 로그 → 집계 서버 → 작업 서버 → 트라이 DB → 트라이 캐시)와 집계 결과 형태(`query | time | frequency`)는 notes에 있어요. (→ [notes.md 「개선된 설계」](notes.md#개선된-설계-updated-design))

여기서는 집계 서버 안에서 일어나는 일을 단계별로 풀어요.

```
① 로그 기록   {query, 시각, 사용자/세션 ID, 지역, 언어}  ← 추가만(append-only), 시간별 파일
② 정제        정규화(소문자, 공백, 유니코드 → 16번) · 봇/스팸 제거 · 빈 검색어 제거
③ 중복 제거   (사용자, 검색어, 날짜)당 1회만 셈  ← 한 사람이 같은 검색어를 1,000번 쳐도 1
④ 일별 집계   map: query → 1,  reduce: 합계   → daily(query, date, count)
⑤ 주간 합산   최근 7일 daily를 더함 (매일 하루치만 새로 계산하면 됨)
⑥ 임계값      주간 횟수가 기준 미만인 검색어는 버림
⑦ 트라이 생성 작업 서버가 3번 방식으로 top-k를 채워 키-값 저장소에 씀
```

**단계별 이유**
- **④ 맵리듀스:** 단어 세기(word count)는 맵리듀스 논문이 첫 예시로 드는 전형적인 작업이에요. 검색어별로 나눠서(파티션) 합산하니 3번 표의 "검색어 기준 분할"이 돼요.
- **⑤ 일별 → 주간:** 주간 합계를 매번 처음부터 계산하지 않고 **일별 집계를 쌓아 두고 더해요.** 그러면 "최근 7일"처럼 기간을 자유롭게 바꿀 수 있고, 최근 날에 가중치를 주는 것(→ 8번)도 쉬워요.
- **③ 중복 제거:** 봇이나 특정 집단이 같은 검색어를 반복 입력해서 추천어를 조작하는 걸 줄여요. (→ 12번) 봇 차단 자체는 처리율 제한과 같은 기법을 써요. (→ [4장 답변 11번](../Ch4/answers.md#11-제한-기준키은-사용자-id-ip-주소-api-키-중-무엇으로-정하나요))
- **⑥ 임계값:** 긴 꼬리(long tail) 검색어 대부분은 몇 번밖에 안 나와서 top-k에 들 일이 없어요. 버리면 트라이가 크게 줄어요. 또 드문 검색어에는 이름·전화번호 같은 **개인정보**가 섞여 있을 수 있어서, 적은 사람만 검색한 문자열을 추천어로 내보내지 않는 효과도 있어요.

(출처: [Dean & Ghemawat, 「MapReduce: Simplified Data Processing on Large Clusters」 (2004)](https://research.google/pubs/mapreduce-simplified-data-processing-on-large-clusters/))

---

## 7. 데이터 샘플링(N개 중 1개만 기록)을 하면 순위가 틀어지지 않나요?

notes에 "N개 요청 중 1개만 로그로 남긴다"는 원서 보충이 있어요. (→ [notes.md 「최적화」(질의 처리 쪽)](notes.md#최적화-optimizations-1))

**인기 검색어는 거의 안 틀어지고, 드문 검색어는 사라져요.** 실제 c번 검색된 검색어를 1/N 확률로 기록하면 기록 수는 이항분포를 따라요. 평균은 c/N, 상대 오차(표준편차 ÷ 평균)는 약 √(N/c)예요.

```python
import math

N = 100   # 100건 중 1건만 기록 (샘플링 비율 p = 1/N)
p = 1 / N
for c in [10, 100, 1_000, 10_000, 1_000_000]:
    mean = c * p                          # 기대 샘플 수
    rel = math.sqrt(c * p * (1 - p)) / mean   # 상대 오차(1 표준편차)
    p_zero = (1 - p) ** c                 # 한 번도 기록되지 않을 확률
    print(f"실제 {c:>9,}회 → 샘플 평균 {mean:>8,.1f}건, 상대 오차 ±{rel:.1%}, 누락 확률 {p_zero:.3%}")
```

실행 결과:
```
실제        10회 → 샘플 평균      0.1건, 상대 오차 ±314.6%, 누락 확률 90.438%
실제       100회 → 샘플 평균      1.0건, 상대 오차 ±99.5%, 누락 확률 36.603%
실제     1,000회 → 샘플 평균     10.0건, 상대 오차 ±31.5%, 누락 확률 0.004%
실제    10,000회 → 샘플 평균    100.0건, 상대 오차 ±9.9%, 누락 확률 0.000%
실제 1,000,000회 → 샘플 평균 10,000.0건, 상대 오차 ±1.0%, 누락 확률 0.000%
```

**읽는 법**
- 주 100만 번 검색되는 검색어는 오차가 ±1% 정도예요. top-5 경쟁을 하는 검색어들은 대부분 이 영역이라 **순위가 거의 그대로**예요.
- 100번 이하 검색어는 오차가 100% 가까이 되고, 10번짜리는 90% 확률로 **아예 기록되지 않아요.** 하지만 이런 검색어는 어차피 top-k에 못 들고 6번의 임계값에서 버려질 것들이라 손해가 작아요.
- 정확한 횟수가 필요하면 샘플 수 × N으로 되돌려 추정해요.
- 순위가 비슷한 두 검색어(예: 5위와 6위)는 샘플링 때문에 순서가 바뀔 수 있어요. 자동완성에서는 받아들일 만한 오차예요.

> 💡 보충: 샘플링은 `random()`보다 **해시 기반**(예: `hash(요청 ID) % N == 0`)으로 하는 경우가 많아요. 같은 입력이면 항상 같은 결과가 나와서 재처리해도 결과가 같고, 사용자·세션 ID로 해시하면 "한 사용자의 기록은 다 남기거나 다 버리는" 일관된 샘플을 얻어서 6번의 사용자별 중복 제거와도 잘 맞아요.

---

## 8. 주 1회 재생성으로는 급상승 검색어를 못 잡는데, 실시간성은 어떻게 더하나요?

원서의 세 가지 아이디어(샤딩으로 작업량 줄이기, 최근 가중치, 스트림 처리)는 notes에 있어요. (→ [notes.md 「실시간 인기 검색어」](notes.md#실시간-인기-검색어-trending-queries))

**흔한 구조: "느린 기본 트라이 + 빠른 급상승 계층"을 질의 시점에 합쳐요.**

```
[배치 경로]  분석 로그 → 주간/일간 집계 → 기본 트라이 (대부분의 결과)
[실시간 경로] 검색 이벤트 → 메시지 큐 → 스트림 처리(5분 창 집계) → 급상승 검색어 목록
                                                     ↓
              급상승 검색어의 접두어들에 대해서만 작은 top-k 표를 갱신
[질의]       get(기본 트라이, prefix) + get(급상승 표, prefix) → 점수로 합쳐 top-5
```

- 급상승 검색어는 하루에 수천 개 수준이라, **그 검색어들의 접두어만** 갱신하면 돼요. notes가 지적한 "조상 노드까지 갱신하는 비용"을 아주 작은 표에서만 치르는 셈이에요.
- **급상승 판단**은 절대 횟수보다 **평소 대비 비율**(지금 5분 횟수 ÷ 지난주 같은 시간대 평균)로 해야 해요. 그래야 원래 인기 많은 검색어가 계속 급상승으로 잡히지 않아요.

**최근 가중치: 지수 감쇠(exponential decay)**

시간이 지날수록 가중치를 반씩 줄이는 점수예요. 반감기를 24시간으로 두고 두 검색어를 비교해 봐요.

```python
HALF_LIFE = 24  # 시간. 24시간마다 가중치가 절반

def score(hourly_counts):
    """hourly_counts[0] = 지난 1시간, [1] = 1~2시간 전, ..."""
    return sum(c * 0.5 ** (age / HALF_LIFE) for age, c in enumerate(hourly_counts))

week = 7 * 24
steady = [1_000] * week                    # 일주일 내내 시간당 1,000건
spike = [20_000] * 3 + [0] * (week - 3)    # 최근 3시간에만 시간당 2만 건

for name, h in [("꾸준한 검색어", steady), ("급상승 검색어", spike)]:
    print(f"{name}: 주간 합계 {sum(h):,}건, 감쇠 점수 {score(h):,.0f}")
```

실행 결과:
```
꾸준한 검색어: 주간 합계 168,000건, 감쇠 점수 34,853
급상승 검색어: 주간 합계 60,000건, 감쇠 점수 58,308
```

주간 합계로는 꾸준한 검색어가 3배 가까이 많지만, 감쇠 점수로는 급상승 검색어가 앞서요. 반감기가 짧을수록 반응은 빠르지만 결과가 자주 흔들려요.

**실제 사례:** 트위터는 "속보가 난 뒤 몇 분 안에" 관련 검색어를 추천하는 시스템을 처음엔 하둡 기반 분석 스택으로 만들었다가, **지연이 너무 커서** 전용 인메모리 처리 엔진으로 다시 만들었다고 논문에 썼어요. 구글도 자동완성에 흔한 검색어와 함께 **급상승(trending)** 검색어를 보여준다고 설명해요.

> 💡 보충: notes의 원서 보충에는 스트림 처리 예로 하둡 맵리듀스와 카프카가 함께 나와요. 하둡 맵리듀스는 **배치** 처리 도구이고, 카프카는 이벤트를 나르는 **메시지 큐(로그)**예요. 실시간 집계는 Spark Streaming, Flink, Storm, Kafka Streams 같은 스트림 처리기가 맡아요. (→ [notes.md 「실시간 인기 검색어」의 검토](notes.md#실시간-인기-검색어-trending-queries))

(출처: [Mishne et al., 「Fast Data in the Era of Big Data: Twitter's Real-Time Related Query Suggestion Architecture」](https://arxiv.org/abs/1210.7350), [Google 블로그 「How Google autocomplete works in Search」 (2018)](https://blog.google/products/search/how-google-autocomplete-works-search/))

---

## 9. 매주 새 트라이로 교체할 때 서비스 중단이나 결과 섞임 없이 어떻게 바꾸나요?

notes는 "새 트라이로 통째로 교체한다", "트라이 DB의 주간 스냅샷을 캐시로 올린다"고만 해요. (→ [notes.md 「트라이 연산」](notes.md#트라이-연산-trie-operations))

**핵심: 덮어쓰지 말고, 새 버전을 옆에 만든 뒤 포인터만 바꿔요.**

```
① 작업 서버가 새 버전을 별도 이름공간에 씀      v2026w50:tw → [...]
② 검증                                            크기 변화, 주요 접두어 결과, 금지어 포함 여부
③ 트라이 캐시에 미리 올림(warm-up)
④ 설정 저장소의 "현재 버전" 값을 v2026w49 → v2026w50으로 한 번에 바꿈
⑤ 이전 버전은 며칠 보관 → 문제가 생기면 ④를 되돌리기만 하면 롤백
```

- **결과 섞임 방지:** 캐시 키에 버전을 넣으면(`v2026w50:tw`), 교체 도중에도 한 요청은 한 버전만 봐요. 덮어쓰기 방식이면 `t`는 새 버전, `tw`는 옛 버전처럼 섞인 결과가 나올 수 있어요.
- **③ warm-up이 중요한 이유:** 빈 캐시로 바꾸면 모든 요청이 트라이 DB로 몰려요(캐시 쇄도). (→ [1장 답변 17번](../Ch1/answers.md#17-캐시-쇄도-캐시-관통-캐시-눈사태는-무엇이고-어떻게-막나요))
- **② 검증:** 집계 작업이 반쯤 실패해 데이터가 절반만 들어간 트라이를 그대로 배포하는 사고를 막아요. 예를 들어 "새 버전 크기가 지난주보다 30% 이상 줄면 배포 중단" 같은 규칙을 둬요.
- 같은 패턴을 검색 엔진에서도 써요. Elasticsearch는 별칭(alias)을 옮기는 여러 동작을 **한 번의 원자적 요청**으로 처리할 수 있고, 문서에 따르면 그동안 별칭이 끊기거나 두 대상을 동시에 가리키지 않아요.

(출처: [Elasticsearch 「Aliases」 문서](https://www.elastic.co/docs/manage-data/data-store/aliases))

---

## 10. 클라이언트에서 요청 수를 줄이는 방법(디바운싱, 브라우저 캐시, 결과 재사용)은 무엇인가요?

AJAX 요청, 브라우저 캐싱(구글의 `cache-control: private, max-age=3600`), 디바운싱 한 줄 소개는 notes에 있어요. (→ [notes.md 「최적화」(질의 처리 쪽)](notes.md#최적화-optimizations-1)) 2026년 12월에 다시 `curl`로 `https://www.google.com/complete/search?client=gws-wiz&q=tw` 응답을 확인해도 `cache-control: private, max-age=3600`이었어요.

| 방법 | 동작 | 효과 / 주의 |
|---|---|---|
| **디바운싱 (debouncing)** | 마지막 입력 후 일정 시간(예: 100~200ms) 동안 추가 입력이 없을 때만 요청 | 빠르게 치는 사용자의 요청이 크게 줄어요. 너무 길면 반응이 굼떠 보여요 |
| **최소 글자 수** | 1~2글자부터 요청 | 1글자 접두어 결과는 (개인화가 없다면) 모두에게 같으니 페이지에 미리 넣어 둘 수도 있어요 |
| **브라우저 캐시** | `Cache-Control: private, max-age=…` | 지웠다 다시 친 접두어는 네트워크를 안 타요. `private`라 공유 캐시엔 안 남아요. (→ [8장 답변 2번](../Ch8/answers.md#2-301을-쓰면-브라우저-캐시-때문에-클릭-분석이나-목적지-변경이-불가능해지나요-cache-control로-어떻게-조절하나요)) |
| **앱 메모리 캐시** | 접두어 → 결과를 JS 객체에 저장 | 같은 화면 안에서 가장 빨라요 |
| **결과 재사용** | `tw`의 결과가 k개 **미만**이면 그게 `tw`로 시작하는 전부라서, `twi` 결과는 클라이언트에서 걸러 만들 수 있어요 | k개를 꽉 채워 왔으면 더 긴 접두어에 다른 검색어가 있을 수 있어서 쓰면 안 돼요 |
| **이전 요청 취소** | 새 입력이 오면 진행 중인 요청을 `AbortController`로 취소 | 낭비를 줄이고, 늦게 도착한 옛 응답이 새 결과를 덮는 문제도 막아요 |

**늦게 온 응답 문제:** `t` 요청이 느리고 `tw` 요청이 빠르면, `tw` 결과를 보여준 뒤에 `t` 결과가 도착해서 화면을 덮을 수 있어요. 취소하거나, 응답에 요청 번호를 붙여 **최신 요청의 응답만** 반영해요.

```javascript
// 디바운싱 + 이전 요청 취소 (브라우저용 예시)
let timer, controller;
input.addEventListener("input", () => {
  clearTimeout(timer);
  timer = setTimeout(async () => {
    controller?.abort();                       // 진행 중인 이전 요청 취소
    controller = new AbortController();
    const q = input.value;
    try {
      const res = await fetch(`/autocomplete?q=${encodeURIComponent(q)}`, { signal: controller.signal });
      render(await res.json());
    } catch (e) {
      if (e.name !== "AbortError") throw e;    // 취소된 요청은 무시
    }
  }, 150);
});
```

> 💡 보충: 개인화가 없는 짧은 접두어 결과는 **CDN**에 캐시할 수도 있어요. 사용자와 가까운 곳에서 응답하니 왕복 시간이 줄어요. 개인화 결과는 `private`이어야 해서 CDN에 두면 안 돼요. (→ 13번, [1장 notes 「CDN」](../Ch1/notes.md#7-콘텐츠-전송-네트워크-cdn))

(출처: [MDN 「Debounce」](https://developer.mozilla.org/en-US/docs/Glossary/Debounce), [MDN AbortController](https://developer.mozilla.org/en-US/docs/Web/API/AbortController))

---

## 11. 접두어 기준 샤딩에서 데이터와 트래픽 쏠림은 어떻게 해결하나요?

글자 범위 샤딩, 26대를 넘을 때 두 번째 글자로 나누기, 과거 분포를 보고 나누는 샤드 맵 관리자는 notes의 검토에 있어요. (→ [notes.md 「샤딩」](notes.md#샤딩-sharding), [「로드밸런싱」](notes.md#로드밸런싱-load-balancing))

**쏠림은 두 종류예요.**

| 쏠림 | 원인 | 해결 |
|---|---|---|
| **데이터 쏠림** | `s`로 시작하는 검색어가 `x`보다 훨씬 많아요 | 과거 분포를 보고 범위를 나눠요. `s` 한 샤드, `u-z` 한 샤드처럼요 |
| **트래픽 쏠림** | 모든 검색이 **1~2글자 접두어를 반드시 거쳐요.** `t`, `s` 같은 짧은 키에 요청이 몰려요 | 핫 키를 여러 복제본에 두거나, 앱 서버 메모리·CDN·브라우저에 캐시해요 (→ [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요)) |

**두 단계 샤드 맵 예시**

```
1단계 (첫 글자)        2단계 (분포 기반 경계)              샤드
a                  →  [a, am) [am, b)                  →  S1, S2
s                  →  [s, sh) [sh, sp) [sp, t)         →  S7, S8, S9   ← 큰 글자는 잘게
u, v, w, x, y, z   →  [u, ~)                           →  S12          ← 작은 글자는 묶어서
```

샤드 맵은 작고 거의 안 바뀌니까 웹 서버가 **메모리에 들고** 있다가, 트라이 버전이 바뀔 때 함께 갱신해요. 매 요청마다 샤드 맵 관리자에게 묻지 않아요. 이건 1장의 **디렉터리 기반 샤딩**이에요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

**알아둘 점**
- **키-값 저장소로 바꿨다면 범위 샤딩이 꼭 필요하진 않아요.** 질의는 `get(prefix)` 한 건이고 범위 조회가 없어서, 접두어를 **해시**해서 나눠도 돼요. 그러면 데이터 쏠림은 저절로 고르게 퍼져요. 범위 샤딩은 트라이를 **서브트리 단위**로 나눠 저장할 때 의미가 있어요. (→ [5장 notes](../Ch5/notes.md))
- 단, 해시 샤딩도 트래픽 쏠림(핫 키)은 해결하지 못해요. `t` 키는 어느 샤드에 가든 뜨거워요.
- **아예 나누지 않는 선택:** 1번 추정처럼 전체가 수십 GB면 **모든 캐시 서버에 통째로 복제**하는 게 더 단순해요. 샤드 맵이 필요 없고 어느 서버든 모든 접두어에 답해요. 샤딩은 데이터가 서버 한 대 메모리를 넘을 때 꺼내는 도구예요.

---

## 12. 부적절한 추천 검색어는 어느 단계에서, 어떻게 걸러내나요?

필터 계층과 비동기 물리 삭제는 notes에 있어요. (→ [notes.md 「트라이 연산」의 삭제 상세](notes.md#트라이-연산-trie-operations))

**세 곳에서 걸러요.** 각자 속도와 비용이 달라요.

| 단계 | 방법 | 반영 속도 | 장단점 |
|---|---|---|---|
| **① 트라이 생성 시** | 금지어 목록, 분류 모델로 검사해서 아예 넣지 않음 | 다음 재생성 때 (최대 1주) | 질의 시 비용 0. 무거운 모델도 쓸 수 있어요 |
| **② 질의 시 필터 계층** | 응답 직전에 차단 목록과 대조 | 즉시 | 긴급 삭제(법적 요청, 사고)에 필요. 가벼운 검사만 가능 |
| **③ DB 물리 삭제** | 원본 집계에서 지워 다음 트라이에 안 들어가게 | 다음 재생성 때 | ②의 차단 목록이 끝없이 커지는 걸 막아요 |

**실무에서 생기는 문제**
- **결과 개수 부족:** ②에서 하나를 지우면 5개가 4개가 돼요. 그래서 노드마다 k보다 많이 저장해 둬요. (→ 2번)
- **우회 표기:** `b@d w0rd`, 띄어쓰기·특수문자 넣기 등은 단순 문자열 비교로 못 잡아요. 검사 전에 정규화(→ 16번)하고 변형도 함께 막아야 해요.
- **조작:** 특정 검색어를 추천어로 띄우려고 봇으로 반복 검색하는 시도가 있어요. 사용자별 중복 제거(→ 6번)와 봇 탐지로 막아요.
- **맥락 문제:** 단어 자체는 멀쩡해도 "사람 이름 + 범죄"처럼 조합이 문제일 수 있어요. 그래서 단어 목록만으로는 부족하고 규칙과 사람의 검토가 함께 필요해요.

**구글의 실제 정책:** 구글은 자동완성에 대해 다음처럼 설명해요.
- 정책을 어기는 예측어가 **나타나지 않도록 막는 시스템**이 먼저 동작하고, 놓친 것은 **집행팀(enforcement teams)**이 지워요. 지울 때 해당 예측어뿐 아니라 **밀접하게 관련된 변형**도 함께 지워요.
- 정책 대상: 위험한 콘텐츠, 괴롭힘, 혐오, 성적으로 노골적인 콘텐츠, 테러, 폭력, 비속어 등. 자동완성 전용 정책으로 선거, 건강, 실명 인물에 대한 비하, 근거 없는 심각한 혐의 등도 있어요.
- 사용자도 "부적절한 예측 신고"로 알릴 수 있어요.
- 예측어를 지워도 사용자는 **원하는 검색어를 끝까지 직접 입력해서 검색할 수 있어요.** 자동완성 필터는 "검색 차단"이 아니라 "추천하지 않기"예요.

(출처: [Google 검색 고객센터 「How Google autocomplete predictions work」](https://support.google.com/websearch/answer/7368877), [Google 블로그 「How Google autocomplete works in Search」](https://blog.google/products/search/how-google-autocomplete-works-search/))

---

## 13. 사용자별 개인화 추천은 어떻게 설계하나요? 캐시와는 어떻게 함께 쓰나요?

사이트와 notes는 개인화를 다루지 않아요. 국가별 트라이가 가장 가까운 내용이에요. (→ [notes.md 「다국어 지원」](notes.md#다국어-지원-multi-language-support))

**기본 구조: 공통 결과 + 개인 결과를 합쳐요.**

```
공통 top-k   = get(국가·언어별 트라이, prefix)          ← 모두에게 같음, 캐시 가능
개인 후보    = 사용자 최근 검색어 중 prefix로 시작하는 것   ← 사용자별, 작음
최종 결과    = 합쳐서 점수 매기기 → 중복 제거 → top-5
```

- **개인 후보는 작아요.** 한 사용자의 최근 검색어는 수백 개 정도라 트라이 없이 목록을 훑어도 충분해요. 클라이언트(브라우저 저장소)에 두거나 사용자 ID로 샤딩한 작은 저장소에 둬요.
- **점수 합치기:** "개인 검색어는 가산점", "최근에 검색한 것일수록 가산점(→ 8번의 감쇠)" 같은 규칙이나 순위 모델을 써요. 개인 검색어는 화면에서 아이콘(시계 모양 등)으로 구분해 보여주는 경우가 많아요.
- **문맥 신호:** 언어, 지역, 기기 같은 신호는 사용자 개인보다 **집단 단위**라서 국가별 트라이처럼 캐시하기 쉬워요.

**캐시와 함께 쓰는 법**

| 결과 종류 | 어디에 캐시하나 | `Cache-Control` |
|---|---|---|
| 공통 결과 | CDN, 공유 캐시, 트라이 캐시 | `public` 가능 |
| 개인화된 결과 | 사용자 브라우저만 | `private` (공유 캐시 금지) |

개인화가 섞인 응답을 `public`으로 내보내면, CDN이 **다른 사람의 검색 기록이 섞인 결과**를 남에게 보여주는 사고가 날 수 있어요. 공통 부분과 개인 부분을 **따로 요청해서 클라이언트에서 합치면** 공통 부분은 CDN 캐시를 그대로 쓸 수 있어요.

**구글의 설명:** 자동완성은 검색어의 언어, 사용자의 위치, 급상승 관심사, **사용자의 과거 검색**을 고려하고, 로그인 사용자는 구글 활동 기반의 개인화된 예측을 받을 수 있다고 해요. 과거 검색은 "내 활동(My Activity)"에서 개별 또는 한꺼번에 지울 수 있어요. 개인화를 설계하면 이렇게 **사용자가 기록을 지우는 기능**도 함께 만들어야 해요.

(출처: [Google 검색 고객센터 「How Google autocomplete predictions work」](https://support.google.com/websearch/answer/7368877), [Google 블로그 「How Google autocomplete works in Search」](https://blog.google/products/search/how-google-autocomplete-works-search/))

---

## 14. 오타가 있어도 추천하려면(퍼지 검색) 어떻게 하나요?

사이트와 notes는 오타를 다루지 않아요. 이 장의 트라이는 **정확히 일치하는 접두어**만 찾아요.

**편집 거리(edit distance)로 "가까운 접두어"를 찾아요.** 레벤슈타인 거리(Levenshtein distance)는 삽입·삭제·치환 각 1회를 1로 세요. 인접한 두 글자를 바꾼 것(`tiwt` ↔ `twit`)까지 1로 세면 다메라우-레벤슈타인(Damerau-Levenshtein) 계열이에요. 자동완성에서는 "입력 전체"와 "후보의 **어떤 접두어**" 사이 거리를 봐야 해요. 사용자가 아직 다 치지 않았으니까요.

```python
def prefix_edit_distance(typed, candidate):
    """typed와 candidate의 '어떤 접두어' 사이의 최소 편집 거리 (삽입·삭제·치환·인접 교환 = 1)"""
    m, n = len(typed), len(candidate)
    # d[i][j] = typed[:i]와 candidate[:j]의 편집 거리
    d = [[0] * (n + 1) for _ in range(m + 1)]
    for i in range(m + 1):
        d[i][0] = i
    for j in range(n + 1):
        d[0][j] = j
    for i in range(1, m + 1):
        for j in range(1, n + 1):
            cost = 0 if typed[i - 1] == candidate[j - 1] else 1
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
            if i > 1 and j > 1 and typed[i - 1] == candidate[j - 2] and typed[i - 2] == candidate[j - 1]:
                d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)   # 인접 글자 교환
    return min(d[m])   # 마지막 행의 최솟값 = 가장 가까운 접두어까지의 거리

freq = {"twitter": 35, "twitch": 29, "twilight": 25, "twin peaks": 21, "tree": 10, "true": 35}

def fuzzy_suggest(typed, max_edits, k=3):
    hits = [(q, f) for q, f in freq.items() if prefix_edit_distance(typed, q) <= max_edits]
    return [q for q, _ in sorted(hits, key=lambda x: -x[1])[:k]]

for typed in ["tiwt", "twitetr", "trye"]:
    dists = {q: prefix_edit_distance(typed, q) for q in freq}
    print(typed, "→", fuzzy_suggest(typed, 1), "| 거리:", dists)
```

실행 결과:
```
tiwt → ['twitter', 'twitch'] | 거리: {'twitter': 1, 'twitch': 1, 'twilight': 2, 'twin peaks': 2, 'tree': 3, 'true': 3}
twitetr → ['twitter'] | 거리: {'twitter': 1, 'twitch': 3, 'twilight': 4, 'twin peaks': 4, 'tree': 5, 'true': 5}
trye → ['true', 'tree'] | 거리: {'twitter': 3, 'twitch': 3, 'twilight': 3, 'twin peaks': 3, 'tree': 1, 'true': 1}
```

**규모를 키우면**
- 위 코드처럼 후보를 전부 훑으면 느려요. 실제로는 **트라이를 내려가면서 DP 행을 하나씩 계산**하고, 행의 최솟값이 허용 거리를 넘으면 그 아래 서브트리는 통째로 건너뛰어요.
- **레벤슈타인 오토마톤(Levenshtein automaton):** "입력에서 거리 d 이내인 모든 문자열"을 받아들이는 오토마톤을 만들고, 그걸 트라이나 FST와 **동시에 따라가요.** Lucene 4.0은 이 방식(Schulz & Mihov의 알고리즘)으로 FuzzyQuery를 바꿨어요. 그전에는 색인의 **모든 고유 용어**에 대해 편집 거리를 계산했어요. 개발자 McCandless는 이 변경을 "100배 빨라졌다"고 소개했고, 거리 1과 2만 구현했어요(3 이상은 "실용적이지 않다"고 했어요).
- 퍼지로 찾은 접두어 노드가 여러 개면, 각 노드의 **캐시된 top-k를 합쳐서**(→ 3번) 다시 top-k를 골라요.

**Elasticsearch completion suggester의 `fuzzy` 기본값**

| 옵션 | 기본값 | 뜻 |
|---|---|---|
| `fuzziness` | `AUTO` | 길이 0~2: 정확히 일치, 3~5: 1회, 6 이상: 2회까지 허용 |
| `transpositions` | `true` | 인접 글자 교환을 1회로 셈 |
| `min_length` | `3` | 입력이 3글자 이상일 때만 퍼지 적용 |
| `prefix_length` | `1` | 첫 글자는 정확히 맞아야 함 |
| `unicode_aware` | `false` | 길이를 바이트로 셈(true면 유니코드 글자 단위) |

`prefix_length = 1`과 `min_length = 3`은 짧은 입력에서 후보가 폭발하는 걸 막는 장치예요. 1~2글자에 오타를 허용하면 거의 모든 검색어가 후보가 되니까요.

**순위:** 정확히 일치하는 접두어의 결과를 퍼지 결과보다 위에 둬요. `true`를 치려던 사람에게 `tree`가 먼저 나오면 안 되니까요.

> 💡 보충: 한국어에는 **한/영 전환 오타**가 흔해요. 한글 모드인 줄 알고 영어로 친 `dkssud`은 자판 위치로 바꾸면 `안녕`이에요. 이런 건 편집 거리가 아니라 **자판 배열 변환**으로 후보를 하나 더 만들어 찾아요. (→ 15번)

(출처: [McCandless, 「Lucene's FuzzyQuery is 100 times faster in 4.0」 (2011)](http://blog.mikemccandless.com/2011/03/lucenes-fuzzyquery-is-100-times-faster.html), [위키백과 「Levenshtein automaton」](https://en.wikipedia.org/wiki/Levenshtein_automaton), [Elasticsearch suggesters 문서](https://www.elastic.co/docs/reference/elasticsearch/rest-apis/search-suggesters), [Elasticsearch 공통 옵션(fuzziness)](https://www.elastic.co/docs/reference/elasticsearch/rest-apis/common-options))

---

## 15. 한국어 자동완성은 무엇이 다른가요? 자모 분해와 초성 검색은 어떻게 구현하나요?

notes에 "조합형 문자는 입력 중간 상태가 생겨서 자모 분해나 초성 검색 같은 별도 처리가 필요하다"는 보충이 있어요. (→ [notes.md 「다국어 지원」](notes.md#다국어-지원-multi-language-support))

**문제 1: 음절 단위 접두어가 깨져요.** 한글 입력기는 받침을 다음 글자로 옮겨요. `가나다`를 치는 중간 화면은 `ㄱ → 가 → 간 → 가나 → …`예요. `간`은 `가나다`의 음절 접두어가 아니라서, 음절 단위 트라이로는 `간` 상태에서 `가나다`를 추천하지 못해요. `달걀`을 칠 때도 중간에 `닭`이 나타나요.

**해결: 자모(키 입력) 단위로 저장하고 비교해요.** 유니코드 완성형 한글 11,172자(가~힣)는 공식으로 분해돼요.

```
음절 코드 − 0xAC00 = (초성 × 21 + 중성) × 28 + 종성
초성 19개, 중성 21개, 종성 28개(받침 없음 포함) → 19 × 21 × 28 = 11,172
```

```python
import unicodedata

# 호환용 자모(키보드에 보이는 글자) 목록. 순서는 유니코드 표준 3.12절의 L/V/T 순서
CHO = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"                    # 19개
JUNG = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"                # 21개
JONG = ["", *"ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"]  # 28개(받침 없음 포함)
# 두 번 눌러 만드는 겹모음·겹받침은 키 입력 순서대로 쪼갬
SPLIT = {"ㅘ": "ㅗㅏ", "ㅙ": "ㅗㅐ", "ㅚ": "ㅗㅣ", "ㅝ": "ㅜㅓ", "ㅞ": "ㅜㅔ", "ㅟ": "ㅜㅣ", "ㅢ": "ㅡㅣ",
         "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅅ",
         "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ"}

def decompose(ch):
    code = ord(ch) - 0xAC00
    if not 0 <= code < 11172:          # 19 × 21 × 28 = 11,172개 완성형 음절
        return None
    return code // 588, (code % 588) // 28, code % 28   # 588 = 21 × 28

def to_keys(text):
    """'닭' → 'ㄷㅏㄹㄱ' : 사용자가 실제로 누르는 자판 순서"""
    out = []
    for ch in unicodedata.normalize("NFC", text):
        d = decompose(ch)
        if d is None:
            out.append(SPLIT.get(ch, ch))
        else:
            l, v, t = d
            out.append(CHO[l] + SPLIT.get(JUNG[v], JUNG[v]) + SPLIT.get(JONG[t], JONG[t]))
    return "".join(out)

def chosung(text):
    return "".join(CHO[decompose(c)[0]] if decompose(c) else c for c in text)

print("닭갈비 →", to_keys("닭갈비"))
print("음절 접두어: '간'으로 '가나다'를 찾나?", "가나다".startswith("간"))
print("자모 접두어: '간'으로 '가나다'를 찾나?", to_keys("가나다").startswith(to_keys("간")))
print("'달걀'을 치는 중간에 보이는 '닭'으로 '달걀'을 찾나?", to_keys("달걀").startswith(to_keys("닭")))

# 공식 계산이 유니코드 표준 분해(NFD)와 같은지 11,172자 전부 확인
ok = all(unicodedata.normalize("NFD", chr(0xAC00 + i))[0] == chr(0x1100 + decompose(chr(0xAC00 + i))[0])
         for i in range(11172))
print("NFD와 초성 일치:", ok)

queries = {"삼성전자": 90, "서울시청": 40, "수강신청": 70, "스타벅스": 60, "삼겹살": 50}
typed = "ㅅㄱ"
hits = sorted((q for q in queries if chosung(q).startswith(typed)), key=lambda q: -queries[q])
print(f"초성 '{typed}' →", hits, "| 초성:", {q: chosung(q) for q in queries})
```

실행 결과:
```
닭갈비 → ㄷㅏㄹㄱㄱㅏㄹㅂㅣ
음절 접두어: '간'으로 '가나다'를 찾나? False
자모 접두어: '간'으로 '가나다'를 찾나? True
'달걀'을 치는 중간에 보이는 '닭'으로 '달걀'을 찾나? True
NFD와 초성 일치: True
초성 'ㅅㄱ' → ['수강신청', '삼겹살'] | 초성: {'삼성전자': 'ㅅㅅㅈㅈ', '서울시청': 'ㅅㅇㅅㅊ', '수강신청': 'ㅅㄱㅅㅊ', '스타벅스': 'ㅅㅌㅂㅅ', '삼겹살': 'ㅅㄱㅅ'}
```

**문제 2: 초성 검색.** `ㅅㄱ`만 쳐도 `수강신청`이 나오게 하려면, 검색어마다 **초성 문자열**을 따로 계산해서 별도 트라이(또는 키-값 저장소의 다른 키 공간)에 넣어요. 위 코드의 `chosung`이 그 변환이에요. 같은 초성을 가진 검색어가 아주 많아서, 초성 키에도 노드별 top-k 캐시가 꼭 필요해요.

**설계에 미치는 영향**

| 항목 | 영어 기준 설계 | 한국어 추가 고려 |
|---|---|---|
| 트라이 키 | 글자(a~z, 26개) | 자모 키 순서(자식 수 수십 개) 또는 음절(자식 수 최대 11,172개) |
| 저장 크기 | 1글자 1바이트 | UTF-8에서 음절 1개 3바이트. 자모 분해하면 노드 수가 2~3배 |
| 추가 인덱스 | 없음 | 초성 인덱스, 한/영 오타 변환 (→ 14번) |
| 요청 수 | 글자마다 1번 | 자모마다 입력 이벤트가 생겨요. 디바운싱이 더 중요해요 (→ 10번) |

> 💡 보충: 키보드에 보이는 자모(`ㄱ`, U+3131)는 **호환용 자모(Hangul Compatibility Jamo)**이고, NFD로 음절을 분해하면 나오는 자모(`ᄀ`, U+1100)는 **조합용 자모**라서 코드가 달라요. 사용자가 친 `ㅅㄱ`과 NFD 결과를 그대로 비교하면 일치하지 않아요. 위 코드는 그래서 호환용 자모 표를 따로 두고, 공식 계산이 NFD 분해와 같은 초성을 내는지 11,172자 전부 확인했어요. (→ 16번)

(출처: [유니코드 표준 3장, 3.12절 「Conjoining Jamo Behavior」](https://www.unicode.org/versions/latest/ch03.pdf))

---

## 16. 다국어를 지원할 때 유니코드 정규화와 대소문자 처리는 왜 필요하고 어떻게 하나요?

notes는 "트라이 노드에 유니코드 문자를 저장한다"고만 해요. (→ [notes.md 「다국어 지원」](notes.md#다국어-지원-multi-language-support)) 그런데 유니코드에서는 **눈에 똑같이 보이는 문자열이 서로 다른 바이트**일 수 있어서, 정규화하지 않으면 같은 검색어가 따로 집계되고 접두어 매칭도 실패해요.

```python
import unicodedata as ud

nfc = "한글"
nfd = ud.normalize("NFD", nfc)
print("보기엔 같음:", nfc, nfd, "| 같은 문자열?", nfc == nfd)
print("코드 포인트 수:", len(nfc), len(nfd), "| UTF-8 바이트:", len(nfc.encode()), len(nfd.encode()))
print("NFC로 맞추면 같음?", ud.normalize("NFC", nfd) == nfc)

print("é 두 가지:", [hex(ord(c)) for c in "é"], [hex(ord(c)) for c in "é"],
      "→ NFC 후 같음?", ud.normalize("NFC", "é") == "é")
print("전각/호환 문자:", "ＡＢＣ①", "→ NFKC:", ud.normalize("NFKC", "ＡＢＣ①"))
print("lower vs casefold:", "Straße".lower(), "Straße".casefold())
print("터키어 İ.lower():", [hex(ord(c)) for c in "İ".lower()])

# 주의: NFKC는 호환용 자모(키보드 자모)까지 바꿔 버려요
print("NFKC('ㄱㅏ') =", ud.normalize("NFKC", "ㄱㅏ"),
      "| NFKC('ㅅㄱ') 코드:", [hex(ord(c)) for c in ud.normalize("NFKC", "ㅅㄱ")],
      "| 원래:", [hex(ord(c)) for c in "ㅅㄱ"])

def normalize_query(q):
    q = ud.normalize("NFKC", q).casefold()
    return " ".join(q.split())          # 앞뒤 공백 제거, 연속 공백 1칸으로

print(repr(normalize_query("  Ｔｗｉｔｔｅｒ   Search ")))
```

실행 결과:
```
보기엔 같음: 한글 한글 | 같은 문자열? False
코드 포인트 수: 2 6 | UTF-8 바이트: 6 18
NFC로 맞추면 같음? True
é 두 가지: ['0xe9'] ['0x65', '0x301'] → NFC 후 같음? True
전각/호환 문자: ＡＢＣ① → NFKC: ABC1
lower vs casefold: straße strasse
터키어 İ.lower(): ['0x69', '0x307']
NFKC('ㄱㅏ') = 가 | NFKC('ㅅㄱ') 코드: ['0x1109', '0x1100'] | 원래: ['0x3145', '0x3131']
'twitter search'
```

**읽는 법**

| 처리 | 무엇을 맞추나 | 주의 |
|---|---|---|
| **NFC** | 완성형 `한`(1개)과 분해형 `ᄒ+ᅡ+ᆫ`(3개)을 하나로 | 한글·악센트 문자가 있으면 기본으로 해요 |
| **NFKC** | 전각 `Ａ` → `A`, `①` → `1` 같은 호환 문자까지 | **호환용 자모를 바꿔 버려요.** `ㄱㅏ`가 `가`로 합쳐지고, `ㅅㄱ`은 조합용 자모(U+1109 U+1100)로 바뀌어 초성 검색(→ 15번)이 깨져요. 초성 입력은 NFKC 전에 따로 처리해야 해요 |
| **casefold** | 대소문자 구분 없애기. `lower()`보다 강해요(`ß` → `ss`) | 언어 규칙이 다른 경우가 있어요. 터키어 `İ`를 그냥 소문자로 바꾸면 `i` + 결합 점(U+0307) 두 글자가 돼요 |
| **공백 정리** | 앞뒤 공백, 연속 공백 | `twitter  search`와 `twitter search`를 같은 검색어로 집계 |

**원칙**
1. **집계(6번), 트라이 생성, 질의 입력에 똑같은 정규화 함수**를 써요. 한쪽만 하면 매칭이 안 돼요.
2. 정규화한 문자열은 **키로만** 쓰고, 화면에는 원래 표기(대표 표기)를 보여줘요. Redis 문서의 `foo:Foo` 예처럼 "정규화 키 + 표시용 원문"을 함께 저장하는 식이에요. (→ 4번)
3. 정규화 규칙을 바꾸면 이전 트라이와 키가 달라지니, **트라이 버전 교체(9번)와 함께** 배포해요.

(출처: [Unicode 표준 부속서 #15 「Unicode Normalization Forms」](https://unicode.org/reports/tr15/), [Python `str.casefold` 문서](https://docs.python.org/3/library/stdtypes.html#str.casefold))
