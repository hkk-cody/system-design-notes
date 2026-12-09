# Chapter 9 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 안정 해시: [5장 답변](../Ch5/answers.md) · 블룸 필터: [6장 답변 14번](../Ch6/answers.md#14-읽기-경로에서-블룸-필터는-어떻게-동작하나요-거짓-양성률과-메모리는-어떻게-계산하나요)

---

## 1. 웹 크롤링에 DFS 대신 BFS를 쓰는 이유는 무엇인가요? 실제 크롤러도 순수 BFS를 쓰나요?

"웹 그래프는 깊어서 DFS는 안 맞고, 표준 BFS는 예의와 우선순위를 고려하지 못한다"는 내용은 notes에 있어요. (→ [notes.md 「DFS vs BFS」](notes.md#dfs-vs-bfs))

**DFS가 안 맞는 이유를 조금 더 구체적으로**

| | DFS (깊이 우선) | BFS (너비 우선) |
|---|---|---|
| 자료구조 | 스택 | **FIFO 큐** |
| 먼저 받는 페이지 | 링크를 따라 **끝까지 내려간** 깊은 페이지 | 시작 URL에서 **가까운** 페이지 |
| 거미 덫·무한 URL | 한 번 빠지면 **그 안에서 못 나와요** | 덫에 빠져도 다른 사이트 URL이 큐에 같이 있어서 **피해가 분산돼요** |
| 페이지 품질 | 깊은 곳일수록 덜 중요한 페이지가 많아요 | 시작 URL 가까이에 중요한 페이지가 많아요 (아래 연구) |
| 예의 | 한 사이트를 계속 파고들어 **같은 서버에 집중** | 링크 대부분이 내부 링크라 역시 **같은 서버에 집중** (→ 2번) |

**BFS가 중요한 페이지를 일찍 찾는다는 근거:** Najork와 Wiener는 2001년에 **3억 2,800만 개** 페이지를 크롤링하며 PageRank로 품질을 쟀어요. BFS 순서로 크롤링하면 **품질 높은 페이지를 초반에 찾고**, 크롤링이 진행될수록 받은 페이지의 평균 품질이 내려간다는 결과였어요. 중요한 페이지는 링크를 많이 받으니까 시작점에서 몇 단계 안에 도달하기 쉽기 때문이에요.

**실제 크롤러는 "우선순위가 붙은 BFS"예요.** 순수 FIFO 하나로 돌리지 않고, notes의 앞 큐(우선순위)와 뒤 큐(호스트별)로 순서를 바꿔요. 큰 흐름은 BFS처럼 넓게 퍼지지만,
- 중요도(PageRank, 트래픽, 갱신 빈도)가 높은 URL을 **먼저** 꺼내고,
- 같은 호스트 URL은 **시간 간격을 두고** 꺼내요.

그래서 면접에서는 "BFS가 기본이고, URL 프런티어가 우선순위와 예의를 더해 순서를 조정한다"고 말하면 정확해요.

(출처: [Najork & Wiener, "Breadth-first search crawling yields high-quality pages" (WWW10, 2001)](https://archives.iw3c2.org/www10/cdrom/papers/208/index.html))

---

## 2. URL 프런티어의 앞 큐와 뒤 큐(Mercator 방식)는 구체적으로 어떻게 동작하나요? 작업 스레드는 다음 URL을 어떻게 고르나요?

앞 큐 f1 ~ fn(우선순위), 뒤 큐 b1 ~ bn(호스트별), 매핑 테이블, 큐 선택기의 역할은 notes에 그림과 함께 있어요. (→ [notes.md 「예의」](notes.md#예의-politeness), [「우선순위」](notes.md#우선순위-priority))

notes가 빠뜨린 핵심 부품은 **힙(heap)**이에요. 원서의 프런티어 설계는 Mercator 크롤러에서 왔고, Manning 등의 『Introduction to Information Retrieval』 20장이 이 구조를 자세히 설명해요.

**뒤 큐가 지키는 두 가지 불변식**
1. 크롤링하는 동안 뒤 큐는 **비어 있지 않아요.**
2. 뒤 큐 하나에는 **한 호스트의 URL만** 들어 있어요.

**힙:** 뒤 큐마다 항목이 하나씩 있고, 값은 **"그 호스트에 다시 접속해도 되는 가장 이른 시각 t_e"**예요.

**작업 스레드가 URL 하나를 가져가는 과정**

```
① 힙의 루트(t_e가 가장 이른 뒤 큐 q)를 꺼내요. 아직 t_e가 안 됐으면 기다려요.
② q의 맨 앞 URL u를 꺼내서 다운로드해요.
③ q가 비었으면 앞 큐에서 URL을 하나 꺼내요 (높은 우선순위 큐 쪽으로 치우친 무작위 선택).
   - 그 URL의 호스트에 이미 뒤 큐가 있으면 거기에 넣고 ③을 반복해요.
   - 뒤 큐가 없는 호스트면 q에 넣고 매핑 테이블을 갱신해요. (q가 이제 그 호스트 담당)
④ q의 새 t_e를 계산해 힙에 다시 넣어요. 예: 현재 시각 + 마지막 다운로드 시간 × 10
```

**뒤 큐는 몇 개로 하나요?** 책은 **작업 스레드 수의 약 3배**를 경험칙으로 들어요. 뒤 큐가 너무 적으면 모든 호스트가 "대기 중"일 때 스레드가 놀고, 너무 많으면 관리 비용이 커져요.

아래 코드는 이 흐름을 시간 단위로 흉내 낸 거예요. 실제 스레드 대신 "각 URL을 언제 받을 수 있는지"만 계산해요.

```python
import heapq, random
from collections import deque
from urllib.parse import urlsplit

class Frontier:
    """Mercator식 프런티어: 앞 큐(우선순위) + 뒤 큐(호스트별) + 힙(다음 접속 가능 시각)"""
    def __init__(self, n_front=3, n_back=4, seed=0):
        self.front = [deque() for _ in range(n_front)]   # 0번이 가장 높은 우선순위
        self.back = {}                                   # 호스트 → deque (뒤 큐)
        self.n_back = n_back
        self.heap = []                                   # (다음 접속 가능 시각, 호스트)
        self.rng = random.Random(seed)

    def add(self, url, priority):
        self.front[priority].append(url)

    def _pick_front(self):
        # 우선순위가 높은 큐일수록 자주 뽑히도록 가중치(4:2:1)를 준 무작위 선택
        cands = [i for i, q in enumerate(self.front) if q]
        if not cands:
            return None
        weights = [2 ** (len(self.front) - 1 - i) for i in cands]
        return self.rng.choices(cands, weights)[0]

    def _refill(self, now):
        # 뒤 큐 수가 n_back보다 적으면 앞 큐에서 URL을 꺼내 호스트별로 분배
        while len(self.back) < self.n_back:
            i = self._pick_front()
            if i is None:
                return
            url = self.front[i].popleft()
            host = urlsplit(url).hostname
            if host in self.back:
                self.back[host].append(url)              # 이미 큐가 있는 호스트면 거기에 추가
            else:
                self.back[host] = deque([url])           # 새 호스트면 새 뒤 큐 + 힙 항목
                heapq.heappush(self.heap, (now, host))

    def next_url(self, now):
        self._refill(now)
        if not self.heap:
            return None, None
        ready_at, host = heapq.heappop(self.heap)
        t = max(now, ready_at)                           # 아직 시간이 안 됐으면 기다림
        url = self.back[host].popleft()
        return t, (host, url)

    def done(self, host, finished_at, fetch_time):
        # 다음 접속 가능 시각 = 끝난 시각 + 10 × 방금 다운로드에 걸린 시간 (Mercator 휴리스틱)
        if self.back[host]:
            heapq.heappush(self.heap, (finished_at + 10 * fetch_time, host))
        else:
            del self.back[host]                          # 빈 뒤 큐는 반납 → 다음 refill 때 재사용

f = Frontier()
for i in range(3):
    f.add(f"https://wiki.example/p{i}", priority=1)
f.add("https://apple.example/", priority=0)
f.add("https://apple.example/forum/1", priority=2)
f.add("https://news.example/today", priority=0)

now = 0.0
while True:
    t, item = f.next_url(now)
    if item is None:
        break
    host, url = item
    fetch = 0.2                                          # 다운로드에 0.2초 걸린다고 가정
    print(f"t={t:4.1f}s  {url}")
    f.done(host, t + fetch, fetch)
    now = t
```

실행 결과:
```
t= 0.0s  https://apple.example/
t= 0.0s  https://news.example/today
t= 0.0s  https://wiki.example/p0
t= 2.2s  https://apple.example/forum/1
t= 2.2s  https://wiki.example/p1
t= 4.4s  https://wiki.example/p2
```

**읽는 법**
- t = 0에 서로 다른 호스트 세 곳은 **동시에** 받아요. 여러 작업 스레드가 병렬로 일한다고 보면 돼요.
- 같은 호스트(`wiki.example`, `apple.example`)의 다음 URL은 **0.2초 + 10 × 0.2초 = 2.2초 뒤**에야 나와요. 힙이 이 간격을 지켜요.
- 우선순위 0인 애플 홈페이지가 우선순위 2인 포럼 글보다 먼저 나와요. 이건 앞 큐 덕분이에요.

**분산 환경에서는:** 이 프런티어가 서버마다 하나씩 있고, 각 서버는 자기가 맡은 호스트들만 다뤄요. (→ 14번)

(출처: [Manning, Raghavan, Schütze, 『Introduction to Information Retrieval』 20.2.3 "The URL frontier" (웹 아카이브 사본)](https://web.archive.org/web/2023/https://nlp.stanford.edu/IR-book/html/htmledition/the-url-frontier-1.html))

---

## 3. 같은 사이트에 요청 간격은 얼마나 두나요? 사이트 상태에 따라 속도를 어떻게 조절하나요?

"한 번에 한 페이지만, 다운로드 사이에 지연"이라는 원칙은 notes에 있어요. (→ [notes.md 「예의」](notes.md#예의-politeness)) 그런데 **지연을 얼마로 할지**는 사이트가 말하지 않아요.

**알려진 방식들**

| 방식 | 간격 | 특징 |
|---|---|---|
| **고정 간격** | Cho는 10초 간격을 썼어요 | 단순해요. 큰 사이트에는 너무 느리고, 작은 서버에는 여전히 부담일 수 있어요. |
| **응답 시간 비례 (Mercator)** | 방금 다운로드에 t초 걸렸으면 **10t초** 기다려요 | 서버가 느려지면(= 바쁘면) 자동으로 덜 요청해요. 2번 코드가 이 방식이에요. |
| **사이트가 정한 값** | robots.txt의 `Crawl-delay` | 비표준이에요. 지원하는 크롤러도 있고 무시하는 크롤러도 있어요. (→ 4번) |
| **적응형 (Googlebot)** | 정해진 값 없음 | 응답이 빠르고 안정적이면 **동시 연결 수를 늘리고**, 느려지거나 5xx·429가 오면 **줄여요.** |

**Google의 "크롤링 용량 한도(crawl capacity limit)"**: Google 문서는 이것을 "사이트 서버가 Google을 위해 연결을 열어 두는 총 시간"의 한도라고 설명해요. 동시 연결 수와 연결 지속 시간을 모두 포함해요.
- 응답 시간이 안정적이거나 빨라지면 → 한도가 **올라가요.**
- 사이트가 느려지거나 **5xx나 429**를 보내면 → 한도가 **내려가요.**

즉 실무 크롤러는 "N초 간격" 같은 고정값보다 **서버가 보내는 신호(응답 시간, 오류)에 따라 속도를 조절하는 피드백 루프**를 써요. 네트워크의 혼잡 제어와 비슷한 발상이에요.

**설계할 때 추가로 생각할 것**
- **호스트가 아니라 IP 단위로 묶어야 할 때도 있어요.** 공유 호스팅에서는 서로 다른 호스트 수백 개가 같은 서버(IP)에 있을 수 있어요. 호스트별 큐만 지키면 그 서버 하나에 요청이 몰릴 수 있어요. (실무 고려 사항이에요.)
- 간격을 지키는 단위는 **"뒤 큐 하나 = 호스트 하나"**라서, 간격 계산도 뒤 큐의 힙 값(t_e)에 넣으면 돼요. (→ 2번)

(출처: [Wikipedia: Web crawler 「Politeness policy」](https://en.wikipedia.org/wiki/Web_crawler), [Google: 대규모 사이트의 크롤링 예산 관리](https://developers.google.com/search/docs/crawling-indexing/large-site-managing-crawl-budget))

---

## 4. robots.txt 규칙은 RFC 9309에서 어떻게 정해졌나요? Allow와 Disallow가 겹치면 어떻게 되고, Crawl-delay는 표준인가요?

robots.txt가 무엇인지, 2022년 RFC 9309로 표준화됐다는 점은 notes에 있어요. (→ [notes.md 「Robots.txt」](notes.md#robotstxt))

**RFC 9309의 주요 규칙**

| 항목 | 규칙 |
|---|---|
| **그룹 선택** | `User-agent`의 제품 토큰을 **대소문자 구분 없이** 비교해요. 내 크롤러 이름과 맞는 그룹이 있으면 그 그룹을 따르고, 없으면 `*` 그룹을 따라요. 같은 이름의 그룹이 여러 개면 규칙을 **합쳐요.** |
| **경로 비교** | 경로는 **대소문자를 구분**해요. |
| **겹칠 때** | **가장 구체적인 규칙(일치하는 문자 수가 가장 많은 규칙)**이 이겨요. Allow와 Disallow가 **똑같이 구체적이면 Allow**를 써야 해요(SHOULD). |
| **특수 문자** | `*`(아무 문자열), `$`(경로 끝), `#`(주석)을 반드시 지원해야 해요. |
| **파일 크기** | 파싱 한도를 두되 **최소 500KiB**는 읽어야 해요. |
| **리다이렉트** | robots.txt 요청이 리다이렉트되면 **최소 5번**은 따라가야 해요(SHOULD). |

**흔한 오해: "파일에 적힌 순서대로 첫 번째 규칙이 이긴다"** → RFC 9309에서는 **순서가 아니라 길이**로 정해요. 그런데 Python 표준 라이브러리 `urllib.robotparser`는 **위에서부터 처음 맞는 규칙**을 써서 결과가 달라질 수 있어요. 아래 코드로 확인해요(Python 3.9에서 실행).

```python
import re
from urllib.robotparser import RobotFileParser

ROBOTS = """\
User-agent: *
Disallow: /shop/
Allow: /shop/public/
Crawl-delay: 5

User-agent: MyBot
Disallow: /private
"""

rp = RobotFileParser()
rp.parse(ROBOTS.splitlines())
for agent, path in [("OtherBot", "/shop/cart"), ("OtherBot", "/shop/public/item"),
                    ("OtherBot", "/blog/"), ("MyBot", "/shop/cart"), ("MyBot", "/private/x")]:
    print(f"robotparser  {agent:8} {path:18} → {rp.can_fetch(agent, 'https://example.com' + path)}")
print("crawl_delay(OtherBot) =", rp.crawl_delay("OtherBot"), "/ crawl_delay(MyBot) =", rp.crawl_delay("MyBot"))

# RFC 9309 방식: 가장 긴(구체적인) 규칙이 이기고, 같으면 Allow가 이겨요
def rfc9309_allowed(rules, path):
    best = None                                    # (패턴 길이, allow 여부)
    for kind, pattern in rules:
        if not pattern:                            # 빈 Disallow는 아무것도 막지 않음
            continue
        regex = re.escape(pattern).replace(r"\*", ".*")
        if regex.endswith(r"\$"):
            regex = regex[:-2] + "$"               # $ = 경로 끝
        if re.match(regex, path):
            cand = (len(pattern), kind == "allow")
            if best is None or cand > best:        # 길이 우선, 같으면 allow(True)가 큼
                best = cand
    return True if best is None else best[1]

star_rules = [("disallow", "/shop/"), ("allow", "/shop/public/")]
print("RFC 9309     OtherBot /shop/public/item  →", rfc9309_allowed(star_rules, "/shop/public/item"))

wild = [("disallow", "/*.pdf$"), ("allow", "/docs/")]
for p in ["/docs/a.pdf", "/files/a.pdf", "/files/a.pdf?x=1"]:
    print(f"RFC 9309     wildcard {p:17} → {rfc9309_allowed(wild, p)}")
```

실행 결과:
```
robotparser  OtherBot /shop/cart         → False
robotparser  OtherBot /shop/public/item  → False
robotparser  OtherBot /blog/             → True
robotparser  MyBot    /shop/cart         → True
robotparser  MyBot    /private/x         → False
crawl_delay(OtherBot) = 5 / crawl_delay(MyBot) = None
RFC 9309     OtherBot /shop/public/item  → True
RFC 9309     wildcard /docs/a.pdf       → False
RFC 9309     wildcard /files/a.pdf      → False
RFC 9309     wildcard /files/a.pdf?x=1  → True
```

**읽는 법**
- `/shop/public/item`: `robotparser`는 먼저 나온 `Disallow: /shop/`에 걸려 **False**, RFC 9309 방식은 더 긴 `Allow: /shop/public/`가 이겨서 **True**예요. 표준을 따르려면 `robotparser`를 그대로 쓰면 안 돼요.
- `MyBot`은 자기 이름의 그룹이 있어서 `*` 그룹을 **아예 무시**해요. 그래서 `/shop/cart`도 허용이고, `*` 그룹의 `Crawl-delay`도 적용되지 않아요(None).
- `/docs/a.pdf`: `/*.pdf$`(7글자)가 `/docs/`(6글자)보다 길어서 Disallow가 이겨요.
- `/files/a.pdf?x=1`: `$`는 "끝"이라서 뒤에 쿼리가 붙으면 안 맞아요. (실제 구현은 경로 + 쿼리를 대상으로 비교해요.)

**Crawl-delay는 표준이 아니에요.** RFC 9309에는 `Crawl-delay`가 **아예 나오지 않아요.** Google은 `user-agent`, `allow`, `disallow`, `sitemap` 네 필드만 지원하고 `crawl-delay`는 **지원하지 않는다**고 문서에 밝혔어요. Bing은 지원하는데, 해석이 "요청 사이 N초 대기"와 조금 달라요. Bing 공식 블로그(2012)는 값이 **크롤 속도가 아니라 "BingBot이 사이트를 한 번만 크롤하는 시간 창의 크기(1~30초)"**라고 설명하고, robots.txt의 값이 Bing Webmaster Tools의 크롤 설정보다 **우선한다**고 밝혔어요. 반대로 Yandex는 2018년 2월부터 이 지시어를 쓰지 않고 Yandex Webmaster의 "Crawl rate" 설정으로 대신해요. 이렇게 해석 방식이 크롤러마다 달라요. 그래서 직접 만드는 크롤러는 "있으면 존중하되, 그것만 믿지 않고 3번의 적응형 조절도 함께" 쓰는 게 안전해요.

**robots.txt는 보안 장치가 아니에요.** 지키지 않는 크롤러를 막을 수 없어요. 숨기고 싶은 경로를 `Disallow`에 적으면 오히려 경로가 공개돼요. 접근을 진짜로 막으려면 인증을 써야 해요.

(출처: [RFC 9309](https://www.rfc-editor.org/rfc/rfc9309), [Google: robots.txt 해석 방식](https://developers.google.com/search/docs/crawling-indexing/robots/robots_txt), [Bing Webmaster Blog 「To crawl or not to crawl, that is BingBot's question」 (2012)](https://blogs.bing.com/webmaster/May-2012/To-crawl-or-not-to-crawl,-that-is-BingBot-s-questi/), [Yandex Webmaster 변경 이력 (2018-02-15 항목)](https://www.yandex.com/support/webmaster/service/about.html), [Python urllib.robotparser 문서](https://docs.python.org/3/library/urllib.robotparser.html), [Wikipedia: robots.txt](https://en.wikipedia.org/wiki/Robots.txt))

---

## 5. robots.txt를 가져오다 404나 5xx 오류가 나면 어떻게 해야 하나요? 얼마나 오래 캐시하나요?

notes에는 "주기적으로 다시 받아 캐시하고, RFC 9309는 24시간 넘게 쓰지 말라고 한다"까지 있어요. (→ [notes.md 「Robots.txt」](notes.md#robotstxt)) 여기서는 **실패했을 때**를 정리해요.

**RFC 9309의 규칙**

| robots.txt 응답 | 의미 | 크롤러의 행동 |
|---|---|---|
| **2xx** | 파일 있음 | 파싱해서 따라요 |
| **3xx** | 리다이렉트 | 최소 5번까지 따라가요. 그 이상이면 "없음(unavailable)"으로 봐도 돼요 |
| **4xx** (404 등) | **없음 (unavailable)** | 규칙이 없다고 보고 **아무 페이지나 수집해도 돼요(MAY)** |
| **5xx**, 네트워크 오류 | **접근 불가 (unreachable)** | **전부 금지(complete disallow)로 가정해야 해요(MUST)** |
| 접근 불가가 **오래**(예: 30일) 계속 | | "없음"으로 보거나, **캐시해 둔 사본**을 계속 써도 돼요(MAY) |

**왜 4xx와 5xx를 반대로 다루나요?** 404는 "사이트 주인이 robots.txt를 안 만들었다"는 뜻이니 제한이 없는 거예요. 5xx는 "파일이 있는데 지금 못 읽는 것"일 수 있어서, 금지 규칙을 모르고 긁으면 안 돼요. 그리고 5xx 자체가 **서버가 힘들다는 신호**이기도 해요.

**Google의 실제 동작 (Google 문서 기준)**
- robots.txt가 **429나 5xx**를 주면, 처음 **12시간** 동안은 사이트 크롤링을 멈추고 robots.txt만 계속 다시 시도해요.
- 새 버전을 못 받으면 **마지막으로 성공한 캐시 사본을 최대 30일** 써요. 캐시가 없으면 크롤링을 멈춰요.
- 30일쯤 지나도 오류가 계속되면, 사이트 자체는 잘 열리는 경우 **robots.txt가 없는 것처럼** 다루고, 사이트도 불안정하면 계속 멈춰 둬요.
- 캐시는 보통 **최대 24시간**이에요. 오류 때문에 갱신을 못 하면 더 길게 쓸 수 있고, `Cache-Control: max-age`를 참고해 조정하기도 해요.
- 크기 한도는 **500KiB**이고, 넘는 부분은 무시해요.

**설계에 반영하면**
- robots.txt 캐시를 **호스트별 키-값 저장소**에 두고, 항목마다 "받은 시각, 상태(정상/없음/접근 불가), 규칙"을 저장해요.
- robots.txt 검사는 URL을 프런티어에 **넣을 때가 아니라 다운로드 직전**에 해요. URL이 프런티어에서 며칠씩 기다리는 사이 robots.txt가 바뀔 수 있기 때문이에요(IR 책 20.2.1). 이때 캐시가 24시간을 넘었으면 robots.txt부터 다시 받아요.
- 5xx 상태인 호스트는 뒤 큐를 **일시 정지**시켜 다른 호스트로 스레드를 돌려요. (→ 13번)

(출처: [RFC 9309 2.3.1절, 2.4절](https://www.rfc-editor.org/rfc/rfc9309), [Google: robots.txt 해석 방식](https://developers.google.com/search/docs/crawling-indexing/robots/robots_txt), [Manning 등, 『Introduction to Information Retrieval』 20.2.1 (웹 아카이브 사본)](https://web.archive.org/web/2023/https://nlp.stanford.edu/IR-book/html/htmledition/crawler-architecture-1.html))

---

## 6. URL 정규화(URL normalization)는 왜 필요하고 어떻게 하나요?

notes에는 "URL 추출기가 상대 경로를 절대 경로로 바꾼다"는 내용만 있어요. (→ [notes.md 「컴포넌트」](notes.md#컴포넌트-components))

**왜 필요한가요?** 같은 페이지를 가리키는 URL이 여러 모양으로 나타나요. 정규화 없이 "이미 방문한 URL인가?"를 검사하면 **문자열이 다르니 다른 URL**로 보고 같은 페이지를 여러 번 받아요. 정규화(정식화, canonicalization이라고도 해요)는 URL을 **한 가지 표준 모양으로 바꾸는 것**이에요.

**두 종류로 나눠 생각해요**

| 종류 | 예 | 안전한가요? |
|---|---|---|
| **의미가 같다고 표준이 보장** (RFC 3986 6장) | 스킴·호스트 소문자화, `%7e` → `~`(비예약 문자 디코딩), `%2f` → `%2F`(16진수 대문자화), `/a/./b/../c` → `/a/c`, 기본 포트(`:80`, `:443`) 제거, 빈 경로 → `/` | **안전해요** |
| **크롤러의 정책** (보통 같지만 보장은 없음) | 쿼리 파라미터 정렬, `utm_*` 같은 추적 파라미터 제거, `#프래그먼트` 제거, `www.` 제거, 끝의 `/` 통일 | 사이트에 따라 **다른 페이지가 될 수도** 있어요 |

프래그먼트(`#top`)는 서버로 보내지지 않으니 제거해도 서버가 주는 내용은 같아요. 단, 옛날식 `#!` URL을 쓰는 단일 페이지 앱은 예외일 수 있어요.

```python
from urllib.parse import urlsplit, urlunsplit, parse_qsl, urlencode, urljoin
import posixpath, re

UNRESERVED = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

def fix_percent(path):
    """비예약 문자의 %XX는 풀고, 나머지 %xx는 대문자로 통일 (RFC 3986 6.2.2)"""
    def repl(m):
        ch = chr(int(m.group(1), 16))
        return ch if ch in UNRESERVED else "%" + m.group(1).upper()
    return re.sub(r"%([0-9A-Fa-f]{2})", repl, path)

DEFAULT_PORTS = {"http": 80, "https": 443}
TRACKING = {"utm_source", "utm_medium", "utm_campaign", "gclid", "fbclid"}

def normalize(url, base=None):
    if base:
        url = urljoin(base, url)                     # 상대 경로 → 절대 경로
    s = urlsplit(url)
    scheme = s.scheme.lower()                        # 스킴 소문자
    host = (s.hostname or "").lower().rstrip(".")    # 호스트 소문자, 끝의 점 제거
    port = s.port
    netloc = host if port in (None, DEFAULT_PORTS.get(scheme)) else f"{host}:{port}"
    path = s.path or "/"                             # 빈 경로 → "/"
    trailing = path.endswith("/")
    path = posixpath.normpath(path)                  # "."과 ".." 정리
    if path == ".":
        path = "/"
    path = path.replace("//", "/")                   # normpath가 남기는 맨 앞 "//" 정리
    if trailing and not path.endswith("/"):
        path += "/"
    path = fix_percent(path)                         # 퍼센트 인코딩 통일
    query = [(k, v) for k, v in parse_qsl(s.query, keep_blank_values=True)
             if k not in TRACKING]                   # 추적용 파라미터 제거 (정책)
    query = urlencode(sorted(query))                 # 파라미터 정렬 (정책)
    return urlunsplit((scheme, netloc, path, query, ""))   # 프래그먼트(#...) 제거

tests = [
    "HTTP://Example.COM:80/a/./b/../c/%7euser?b=2&a=1#top",
    "https://example.com:443",
    "https://example.com/files/a%2fb%2Dc",
    "https://example.com/a/b/?utm_source=news&id=7",
    ("../img/logo.png", "https://example.com/blog/post/1.html"),
]
for t in tests:
    if isinstance(t, tuple):
        print(f"{t[0]!r} (base={t[1]})\n  → {normalize(t[0], t[1])}")
    else:
        print(f"{t}\n  → {normalize(t)}")
```

실행 결과:
```
HTTP://Example.COM:80/a/./b/../c/%7euser?b=2&a=1#top
  → http://example.com/a/c/~user?a=1&b=2
https://example.com:443
  → https://example.com/
https://example.com/files/a%2fb%2Dc
  → https://example.com/files/a%2Fb-c
https://example.com/a/b/?utm_source=news&id=7
  → https://example.com/a/b/?id=7
'../img/logo.png' (base=https://example.com/blog/post/1.html)
  → https://example.com/blog/img/logo.png
```

**읽는 법**
- `%2D`는 비예약 문자 `-`라서 풀었지만, `%2f`는 `/`라서 **풀면 안 돼요.** `a%2fb`(파일 이름에 슬래시가 든 한 조각)와 `a/b`(두 단계 경로)는 서버에게 다른 뜻이에요. 그래서 대문자 `%2F`로 모양만 통일했어요.
- 코드의 `posixpath.normpath`는 `/a//b`를 `/a/b`로 합치기도 해요. 이건 RFC가 보장하는 변환이 아니라서 **정책**에 가까워요.

**정규화만으로 부족한 경우:** `?sessionid=...`처럼 방문자마다 다른 파라미터, `http`와 `https`, `www` 유무처럼 **사이트마다 의미가 다른** 차이는 규칙으로 다 못 잡아요. 그래서
- 페이지의 `<link rel="canonical">` 힌트를 참고하고,
- 결국은 **내용 기반 중복 검사**(→ 7번)로 한 번 더 걸러요.

(출처: [RFC 3986 6장 "Normalization and Comparison"](https://www.rfc-editor.org/rfc/rfc3986#section-6), [Wikipedia: URI normalization](https://en.wikipedia.org/wiki/URI_normalization))

---

## 7. 중복 콘텐츠 검사에서 체크섬(해시)과 SimHash, MinHash는 어떻게 다른가요?

notes에는 "해시 비교는 완전히 같은 페이지만 잡고, 거의 같은 페이지는 SimHash, MinHash를 쓴다"는 보충이 있어요. (→ [notes.md 「컴포넌트」의 중복 비율 보충](notes.md#컴포넌트-components))

| | 체크섬·암호 해시 (MD5, SHA 등) | SimHash (Charikar) | MinHash (Broder) |
|---|---|---|---|
| 잡는 것 | **완전히 같은** 문서 | **거의 같은** 문서 | **거의 같은** 문서 |
| 성질 | 한 글자만 바뀌어도 해시가 **완전히 달라져요** | 비슷한 문서는 **비트가 거의 같은** 지문을 가져요 | 두 문서의 **자카드 유사도**를 추정해요 |
| 비교 방법 | 해시 값이 같은지 (해시 테이블 조회) | 64비트 지문의 **해밍 거리**가 k 이하인지 | 서명 중 같은 값의 비율 |
| 저장 크기 | 문서당 16~32바이트 | 문서당 **8바이트** (64비트) | 문서당 해시 수십~수백 개 |
| 대량 검색 | O(1) 조회 | 비트 블록을 나눈 **여러 개의 정렬 표**로 검색 | **LSH**(밴드 나누기)로 후보만 비교 |
| 실제 사용 | 이 장의 기본 설계 | Google 웹 크롤러 (Manku 등, 2007) | AltaVista 중복 검출 (Broder, 1997) |

**SimHash 원리 (아래 코드)**
1. 문서를 특징(여기서는 2단어 묶음, shingle)으로 나눠요.
2. 특징마다 64비트 해시를 구해요.
3. 각 비트 위치에서 해시 비트가 1이면 +1, 0이면 −1을 더해요 (모든 특징이 투표).
4. 합이 양수인 위치만 1로 하면 64비트 지문이 나와요.

특징 몇 개가 바뀌어도 투표 결과는 거의 안 바뀌니까 **지문도 몇 비트만** 바뀌어요.

```python
import hashlib, re

def tokens(text):
    words = re.findall(r"\w+", text.lower())
    return [" ".join(words[i:i + 2]) for i in range(len(words) - 1)]   # 2단어 shingle

def h64(s):
    return int.from_bytes(hashlib.md5(s.encode()).digest()[:8], "big")

def simhash(text, bits=64):
    v = [0] * bits
    for t in tokens(text):
        x = h64(t)
        for i in range(bits):
            v[i] += 1 if (x >> i) & 1 else -1          # 각 비트 위치에 +1/-1 투표
    return sum(1 << i for i in range(bits) if v[i] > 0)

def hamming(a, b):
    return bin(a ^ b).count("1")

def jaccard(a, b):
    A, B = set(tokens(a)), set(tokens(b))
    return len(A & B) / len(A | B)

base = ("The quick brown fox jumps over the lazy dog near the river bank while the farmer "
        "watches from the old wooden fence and the children play in the green field "
        "behind the red barn on a warm sunny afternoon in late summer before the harvest")
near = base.replace("warm sunny", "hot sunny")                 # 단어 하나 바뀜
other = ("Distributed systems replicate data across many machines so that a single failure "
         "does not cause data loss and clients can keep reading and writing during outages")

for name, doc in [("거의 같은 문서", near), ("다른 문서", other)]:
    same_md5 = hashlib.md5(base.encode()).hexdigest() == hashlib.md5(doc.encode()).hexdigest()
    print(f"{name}: MD5 동일={same_md5}, SimHash 해밍 거리={hamming(simhash(base), simhash(doc))}, "
          f"Jaccard={jaccard(base, doc):.2f}")
```

실행 결과:
```
거의 같은 문서: MD5 동일=False, SimHash 해밍 거리=2, Jaccard=0.91
다른 문서: MD5 동일=False, SimHash 해밍 거리=32, Jaccard=0.00
```

**읽는 법**
- 단어 하나만 바꿔도 **MD5는 다르다고** 해요. 체크섬 방식으로는 이 페이지를 중복으로 못 잡아요.
- SimHash 해밍 거리는 거의 같은 문서 **2비트**, 전혀 다른 문서 **32비트**예요. 무관한 두 64비트 값은 평균 32비트가 달라요.
- Manku 등은 **80억 개** 웹 페이지에서 **64비트 지문, 해밍 거리 3 이하**를 "거의 같음"으로 보는 설정이 적절하다고 실험으로 보였어요. 이 예시의 2비트는 그 기준 안이에요.
- 문서가 짧을수록 단어 하나의 영향이 커서 거리가 더 벌어져요. 특징을 무엇으로 잡을지(단어, 2단어, 3단어)와 임계값은 **데이터로 조정**해야 해요.

**실무 팁:** 지문은 **광고, 메뉴, 날짜를 뺀 본문**으로 만들어야 효과가 좋아요. 사이트 공통 틀이 문서 대부분이면 서로 다른 글도 "거의 같음"으로 나와요.

**분산 환경 주의:** 콘텐츠 지문은 호스트와 상관이 없어서(다른 사이트가 같은 글을 복사) **호스트 기준으로 나눌 수 없어요.** 지문 값 자체로 나눠야 하고, 그래서 대부분의 "중복 콘텐츠인가?" 검사는 원격 호출이 돼요. (→ 14번)

(출처: [Manku, Jain, Das Sarma, "Detecting Near-Duplicates for Web Crawling" (WWW 2007)](https://research.google/pubs/detecting-near-duplicates-for-web-crawling/), [Wikipedia: MinHash](https://en.wikipedia.org/wiki/MinHash), [Wikipedia: SimHash](https://en.wikipedia.org/wiki/SimHash))

---

## 8. "이미 방문한 URL인가?"에 블룸 필터를 쓰면 메모리는 얼마나 들고, 거짓 양성은 어떤 영향을 주나요?

블룸 필터 원리, 공식, 직접 구현은 6장 답변에 있어요. (→ [6장 답변 14번](../Ch6/answers.md#14-읽기-경로에서-블룸-필터는-어떻게-동작하나요-거짓-양성률과-메모리는-어떻게-계산하나요)) notes에는 "거짓 양성 때문에 일부 페이지를 놓칠 수 있다"는 보충이 있어요. (→ [notes.md 「컴포넌트」](notes.md#컴포넌트-components))

**거짓 양성의 방향이 6장과 반대예요**

| | 6장 (SSTable 읽기) | 9장 (URL Seen?) |
|---|---|---|
| 블룸 필터가 "있을 수도"라고 하면 | 디스크를 한 번 더 봐요 | URL을 **버려요** |
| 거짓 양성의 비용 | **헛걸음 한 번** (느려질 뿐 결과는 맞아요) | **처음 보는 페이지를 영영 못 받아요** (결과가 틀려져요) |

그래서 크롤러에서는 거짓 양성률을 **더 낮게** 잡거나, 블룸 필터를 "1차 거르기"로만 쓰고 "있을 수도"일 때 **정확한 저장소(URL 저장소)를 한 번 더 확인**하는 2단계 구조를 쓰기도 해요.

```python
import math

def bloom_bytes(n, p):
    """원소 n개, 거짓 양성률 p일 때 최적 블룸 필터 크기(바이트)와 해시 함수 수"""
    m = -n * math.log(p) / (math.log(2) ** 2)
    k = (m / n) * math.log(2)
    return m / 8, k

GiB = 2 ** 30
for n in [10**9, 60 * 10**9]:                 # 1개월치 / 5년치(60개월) URL
    for p in [0.01, 0.001]:
        size, k = bloom_bytes(n, p)
        print(f"URL {n//10**8:>4}억 개, p={p:<5}: {size/GiB:6.1f} GiB, k≈{k:.0f}")

n = 10**9
print(f"비교) URL 원문 저장(평균 100바이트 가정): {n*100/GiB:.0f} GiB, "
      f"8바이트 지문만 저장: {n*8/GiB:.1f} GiB")
print(f"p=1%일 때 처음 보는 URL 10억 개 중 '본 적 있음'으로 잘못 버려지는 URL ≈ {int(n*0.01):,}개")
```

실행 결과:
```
URL   10억 개, p=0.01 :    1.1 GiB, k≈7
URL   10억 개, p=0.001:    1.7 GiB, k≈10
URL  600억 개, p=0.01 :   67.0 GiB, k≈7
URL  600억 개, p=0.001:  100.4 GiB, k≈10
비교) URL 원문 저장(평균 100바이트 가정): 93 GiB, 8바이트 지문만 저장: 7.5 GiB
p=1%일 때 처음 보는 URL 10억 개 중 '본 적 있음'으로 잘못 버려지는 URL ≈ 10,000,000개
```

**읽는 법**
- 월 10억 URL이면 1% 거짓 양성률에 **약 1.1GiB**예요. 서버 한 대 메모리에 들어가요.
- 600억 개는 "5년 동안 매달 새 URL 10억 개"라는 **최대치 가정**이에요. 이때도 67GiB라서 몇 대로 나누면 돼요. (→ 14번)
- 1%가 작아 보여도 **천만 페이지**를 놓친다는 뜻이에요. 위 2단계 구조가 필요한 이유예요. (p는 필터가 가득 찼을 때 값이라, 초반에는 실제 거짓 양성률이 더 낮아요.)
- 해시 테이블에 **8바이트 지문**만 넣으면 7.5GiB 정도예요(테이블 오버헤드 제외). 64비트 지문이면 10억 개 규모에서 충돌이 하나라도 생길 확률이 약 2.7%(생일 문제)라서 사실상 정확해요.

**기본 블룸 필터는 삭제가 안 돼요.** 재수집(→ 11번)하려면 "본 적 있음"을 잊어야 할 때가 있는데, 기본 블룸 필터로는 못 해요. 그래서 "URL Seen?"은 **처음 발견 여부**만 판단하고, 재수집 일정은 URL 저장소의 메타데이터(마지막 수집 시각 등)로 따로 관리해요.

(출처: [Wikipedia: Bloom filter](https://en.wikipedia.org/wiki/Bloom_filter), [Manning 등, 『Introduction to Information Retrieval』 20.2 (웹 아카이브 사본)](https://web.archive.org/web/2023/https://nlp.stanford.edu/IR-book/html/htmledition/crawler-architecture-1.html))

---

## 9. DNS 변환기는 왜 병목이 되나요? DNS 캐시는 어떻게 관리하나요?

"DNS 변환기는 동기식이라 병목이 되기 쉬우니 캐시하고 크론 잡으로 갱신한다"는 내용과 원서의 10~200ms 수치는 notes에 있어요. (→ [notes.md 「성능 최적화」](notes.md#성능-최적화-performance-optimizations))

**왜 병목인가요?**
- 운영체제의 표준 이름 조회 함수(`getaddrinfo` 등)는 보통 **동기식**이에요. 호출한 스레드는 응답이 올 때까지 멈춰요.
- 어떤 호스트 이름은 조회에 **몇 초, 길게는 수십 초**가 걸려요.
- 크롤러는 호스트가 아주 다양해서, 일반 서비스보다 캐시 적중률이 낮아요. 게다가 예의 규칙 때문에 같은 호스트를 연달아 방문하지 않으니 **적중률이 더 떨어져요.**

**Mercator의 해결책 (IR 책 20.2.2 설명):** 크롤러 안에 **자체 DNS 변환기**를 만들었어요.
- 작업 스레드는 DNS 서버에 요청을 보내고 **시간 제한을 둔 대기**를 해요.
- 별도의 DNS 스레드 하나가 53번 포트로 오는 응답을 받아서 해당 작업 스레드를 깨워요.
- 시간 안에 답이 없으면 다시 보내요. Mercator 설계자들은 **5번 정도** 시도를 권했고, 대기 시간은 **1초에서 시작해 약 90초까지 지수적으로** 늘렸어요.

> 💡 보충: 강의 자료에 자주 인용되는 "DNS가 87%" 수치는 Mercator 논문 원문(3.7절 "Domain Name Resolution")에 그대로 있어요. 자체 변환기를 넣기 전에는 DNS 조회가 **각 스레드 경과 시간의 87%**를 차지했고, 넣은 뒤에는 **25%**로 줄었다고 해요. 논문은 이 시간 대부분이 CPU 연산이 아니라 **원격 DNS 서버의 응답을 기다리는 시간**이라고 덧붙여요.

**캐시 관리: "크론 잡으로 주기적 갱신"보다 TTL을 지키는 게 맞아요**
- DNS 응답에는 **TTL(Time To Live, 초 단위)**이 있어요. 레코드를 얼마나 오래 캐시해도 되는지를 서버가 정해 준 값이에요.
- 사이트가 서버를 옮기면 TTL이 지난 뒤 새 IP로 바뀌어요. 정해진 주기로만 갱신하면 **옛 IP에 계속 요청**할 수 있어요.
- 실무에서는 TTL을 따르되 너무 짧은 TTL은 **최소값으로 올리고**(크롤러 쪽 정책), 조회 실패(NXDOMAIN)도 짧게 **부정 캐시(negative cache)**해서 죽은 도메인을 반복 조회하지 않아요.

**설계 정리**

| 방법 | 효과 |
|---|---|
| 비동기 DNS 조회 (자체 변환기, 비동기 라이브러리) | 스레드가 DNS를 기다리며 놀지 않아요 |
| 크롤링 서버 근처에 **로컬 캐싱 DNS 서버** | 여러 작업 스레드가 캐시를 공유해요 |
| 프런티어가 URL을 뒤 큐에 넣을 때 **미리 조회(prefetch)** | 실제로 받을 때는 이미 IP가 있어요 |
| TTL 존중 + 부정 캐시 | 옛 IP와 반복 실패를 피해요 |

(출처: [Manning 등, 『Introduction to Information Retrieval』 20.2.2 "DNS resolution" (웹 아카이브 사본)](https://web.archive.org/web/2023/https://nlp.stanford.edu/IR-book/html/htmledition/dns-resolution-1.html), [Heydon & Najork, "Mercator: A Scalable, Extensible Web Crawler" (World Wide Web, 1999) 3.7절](https://www.cs.ucr.edu/~vagelis/classes/CS242/publications/scalable-crawler.pdf), [RFC 1035 3.2.1절 (TTL)](https://www.rfc-editor.org/rfc/rfc1035), [RFC 2308 (DNS 부정 캐시)](https://www.rfc-editor.org/rfc/rfc2308))

---

## 10. 거미 덫(spider trap)에는 어떤 종류가 있고, URL 길이 제한 말고 어떤 방법으로 막나요?

`/foo/bar/foo/bar/...` 예시, "URL 최대 길이 제한", "만능 해결책은 없고 사람이 확인하기도 한다"는 내용은 notes에 있어요. (→ [notes.md 「문제 있는 콘텐츠 감지 및 회피」](notes.md#문제-있는-콘텐츠-감지-및-회피-avoiding-problematic-content))

거미 덫은 일부러 만든 것도 있지만, **대부분은 사이트의 평범한 기능**이 의도치 않게 무한한 URL을 만드는 경우예요.

| 종류 | 예 | 왜 무한해지나요? |
|---|---|---|
| **무한 달력** | `/calendar?month=2026-12` → "다음 달" 링크 | 날짜는 끝이 없어요 |
| **필터·정렬 조합 (faceted navigation)** | `?color=red&size=M&sort=price` | 파라미터 조합 수가 기하급수로 늘어요. 내용은 거의 같아요 |
| **세션 ID가 들어간 URL** | `?sid=8f3a...` | 방문할 때마다 새 URL이 생겨요 |
| **상대 경로 실수** | `<a href="foo/">`가 같은 페이지를 가리킴 → `/foo/foo/foo/...` | 서버가 어떤 경로든 같은 페이지로 응답해요 |
| **소프트 404** | 없는 주소에도 200과 "검색 결과 없음" 페이지 | 오타 URL이 전부 "있는 페이지"가 돼요 |
| **일부러 만든 덫** | 봇 차단용으로 무한 링크 생성 | 예의 없는 크롤러를 붙잡으려는 목적이에요 |

**여러 겹으로 막아요**

| 방법 | 막는 것 |
|---|---|
| URL 길이 제한 (notes) | 반복되는 경로 |
| **경로 깊이 제한**, **같은 경로 조각 반복 감지** | `/a/b/a/b/...` |
| **호스트당 페이지 수·크롤링 시간 예산** | 모든 종류. 한 사이트가 자원을 독차지하지 못해요 |
| **URL 정규화**, 세션·추적 파라미터 제거 (→ 6번) | 세션 ID, 파라미터 순서 |
| **내용 기반 중복 검사** (→ 7번) | 필터 조합, 소프트 404 (URL은 달라도 내용이 같아요) |
| **수확률(yield) 감시** | 한 호스트에서 받은 페이지 중 **새 콘텐츠 비율**이 계속 낮으면 우선순위를 낮춰요 |
| robots.txt 존중 | 사이트가 스스로 막아 둔 필터·검색 URL |

핵심은 **"호스트별 예산"**이에요. 덫을 하나하나 알아보지 못해도, 한 호스트가 쓸 수 있는 자원의 상한이 있으면 피해가 그 안에서 끝나요. 2번의 뒤 큐 구조와도 잘 맞아요.

**사이트 쪽에서 본 같은 문제:** Google도 크롤링 예산 문서에서 "같은 정보를 반복하는 무한 스크롤 페이지, 정렬만 다른 같은 페이지"가 크롤링을 낭비한다고 하고, **소프트 404 페이지는 계속 크롤링되어 예산을 낭비**한다고 해요.

(출처: [Wikipedia: Spider trap](https://en.wikipedia.org/wiki/Spider_trap), [Google: 대규모 사이트의 크롤링 예산 관리](https://developers.google.com/search/docs/crawling-indexing/large-site-managing-crawl-budget))

---

## 11. 신선도를 위해 어떤 페이지를 얼마나 자주 다시 수집하나요? 페이지가 바뀌었는지 싸게 확인하는 방법은?

"변경 이력을 활용하고 중요한 페이지를 더 자주 재수집한다"는 원칙은 notes에 있어요. (→ [notes.md 「신선도」](notes.md#신선도-freshness))

**놀라운 연구 결과: "자주 바뀌는 페이지를 자주"가 항상 최선은 아니에요**

Cho와 Garcia-Molina는 두 정책을 비교했어요.

| 정책 | 방식 |
|---|---|
| **균일(uniform)** | 모든 페이지를 **같은 빈도**로 다시 방문 |
| **비례(proportional)** | **자주 바뀌는 페이지일수록 자주** 다시 방문 |

평균 신선도(최신 상태인 페이지의 비율) 기준으로 **균일 정책이 비례 정책보다 나았어요.** 시뮬레이션과 실제 크롤링 모두에서요. 이유는 직관적으로 이래요. 너무 자주 바뀌는 페이지(예: 몇 분마다 바뀌는 페이지)는 다시 받아도 **금방 또 낡아져서** 신선도에 별 도움이 안 돼요. 그 자원을 다른 페이지에 쓰는 게 나아요.

그리고 **최적 정책은 균일도 비례도 아니에요.** 변경 빈도가 너무 높은 페이지는 오히려 덜 방문하는 쪽이에요. 실제로는 여기에 **중요도**(PageRank, 트래픽)를 곱해서 정해요. 중요한 뉴스 첫 페이지는 자주 바뀌어도 자주 받아야 하니까요.

**변경 빈도는 어떻게 아나요?** 다시 방문할 때마다 "바뀌었나?"를 기록하고, 그 이력으로 변경률을 추정해요. 연구에서는 페이지 변경을 **포아송 과정**으로 모델링해요. 실무 크롤러의 흔한 방식은 이래요.
- 다시 왔는데 **안 바뀌었으면** 다음 방문 간격을 늘려요 (예: ×1.5).
- **바뀌었으면** 간격을 줄여요 (예: ÷2).
- 최소·최대 간격 안에서 조정해요.

**싸게 확인하는 방법: 조건부 요청 (conditional GET)**

| 방법 | 요청 헤더 | 안 바뀌었을 때 |
|---|---|---|
| **ETag** | `If-None-Match: "abc123"` | **304 Not Modified**, 본문 없음 |
| **Last-Modified** | `If-Modified-Since: <날짜>` | **304 Not Modified**, 본문 없음 |

- 304 응답에는 본문이 없어서 **대역폭과 서버 부하**가 크게 줄어요.
- Google 크롤러는 `ETag`/`If-None-Match`와 `Last-Modified`/`If-Modified-Since`를 지원하고, 둘 다 있으면 HTTP 표준대로 **ETag를 써요.** 날짜 형식 문제가 없어서 ETag를 권해요.
- Google 크롤링 예산 문서도 사이트 운영자에게 **304 응답을 지원하라**고 권해요.
- 서버가 조건부 요청을 지원하지 않으면, 다시 받아서 **콘텐츠 지문을 이전 지문과 비교**해요(→ 7번). 대역폭은 못 아끼지만 "바뀌었나"는 알 수 있어요.

**또 다른 힌트:** 사이트맵의 `lastmod`(→ 12번), RSS/Atom 피드, 그리고 일부 검색 엔진이 지원하는 변경 알림 프로토콜(예: IndexNow)이 있어요. IndexNow 공식 사이트에 참여 검색 엔진으로 올라 있는 곳은 **Amazon, Bing, Naver, Seznam.cz, Yandex, Yep**이에요(2026년 12월 기준). 참여 엔진은 받은 URL을 서로 공유하기로 되어 있어서 한 곳에만 보내면 돼요. **Google은 목록에 없어요.** 2021년 11월에 "이 프로토콜의 잠재적 이점을 시험해 보겠다"고만 밝혔고, 참여를 공식 발표하지는 않았어요.

(출처: [Wikipedia: Web crawler 「Re-visit policy」](https://en.wikipedia.org/wiki/Web_crawler), [Cho & Garcia-Molina, "Synchronizing a database to improve freshness" (SIGMOD 2000)](https://www.kth.se/social/files/554f1d5bf27654514fd00393/synchronizing-a-database-to-improve-freshness.pdf), [RFC 9110 13장 (조건부 요청)](https://www.rfc-editor.org/rfc/rfc9110#section-13), [Google 크롤러 개요 (HTTP 캐싱)](https://developers.google.com/search/docs/crawling-indexing/overview-google-crawlers), [Google: 대규모 사이트의 크롤링 예산 관리](https://developers.google.com/search/docs/crawling-indexing/large-site-managing-crawl-budget), [IndexNow FAQ (참여 검색 엔진 목록)](https://www.indexnow.org/faq), [IndexNow: Documentation for search engines (URL 공유 규칙)](https://www.indexnow.org/searchengines), [Search Engine Roundtable 「Google May Use IndexNow Protocol For Instant Indexing」 (2021-11-10)](https://www.seroundtable.com/google-indexnow-32396.html))

---

## 12. 사이트맵(sitemap)은 크롤러에게 어떤 도움이 되나요? lastmod, changefreq, priority를 믿어도 되나요?

사이트에는 사이트맵 이야기가 없어요. 사이트맵은 사이트가 **"우리 사이트에 이런 URL들이 있어요"**라고 크롤러에게 알려 주는 XML 파일이에요. 링크를 따라가는 방식(이 장의 기본 루프)을 **보완**해요.

**도움이 되는 경우**
- 다른 페이지에서 링크가 거의 없는 페이지 (링크로는 못 찾아요)
- 새로 생긴 큰 사이트 (외부 링크가 아직 없어요)
- 페이지가 아주 많은 사이트 (어떤 URL이 바뀌었는지 `lastmod`로 알려줄 수 있어요)

**사이트맵 프로토콜 (sitemaps.org)**

| 항목 | 규칙 |
|---|---|
| 파일당 한도 | **URL 50,000개**, 비압축 **50MB**(52,428,800바이트). gzip 압축 가능 |
| 더 크면 | **사이트맵 인덱스** 파일로 여러 사이트맵을 묶어요 (인덱스도 사이트맵 50,000개, 50MB 한도) |
| 인코딩 | **UTF-8**, `&`, `<` 등은 엔티티 이스케이프 |
| 범위 | 사이트맵 안의 URL은 **사이트맵 파일과 같은 프로토콜·호스트**여야 하고, 파일 위치가 포함할 수 있는 경로를 제한해요 |
| 알리는 방법 | robots.txt에 `Sitemap: https://example.com/sitemap.xml` (어느 위치에 써도 되고 User-agent와 무관해요) |
| 태그 | `<loc>` 필수(2,048자 미만), `<lastmod>`, `<changefreq>`, `<priority>`는 선택 |

**태그를 믿어도 되나요?**

| 태그 | 프로토콜의 정의 | Google의 입장 | 크롤러 설계 |
|---|---|---|---|
| `lastmod` | 페이지가 **마지막으로 수정된 날짜** (사이트맵을 만든 날짜가 아님) | **일관되고 검증 가능하게 정확하면** 사용해요 | 실제 변경과 맞는지 기록해 두고, 맞는 사이트만 신뢰해요 |
| `changefreq` | 바뀌는 빈도 **힌트** (명령이 아님) | **무시해요** | 11번의 관찰 기반 변경률이 더 정확해요 |
| `priority` | **같은 사이트 안에서의** 상대 중요도 (0.0~1.0, 기본 0.5). 다른 사이트와 비교하는 값이 아니에요 | **무시해요** | 모든 사이트가 1.0을 쓰면 의미가 없어요 |

요약하면 사이트맵은 **"URL 발견"과 "lastmod"**에 쓸모가 있고, 나머지는 사이트가 스스로 매긴 값이라 크롤러가 자기 지표(→ 1번, 11번)로 판단하는 게 맞아요.

**설계에 반영하면:** robots.txt를 받을 때(→ 5번) `Sitemap:` 줄을 같이 읽어 사이트맵 URL을 얻고, 사이트맵의 URL들은 **다른 URL과 똑같이** 정규화 → 필터 → URL Seen? 을 거쳐 프런티어에 넣어요. 사이트맵도 결국 크롤러를 함정에 빠뜨릴 수 있는 입력이라 호스트 예산(→ 10번)을 똑같이 적용해요.

(출처: [sitemaps.org 프로토콜](https://www.sitemaps.org/protocol.html), [Google: 사이트맵 만들기](https://developers.google.com/search/docs/crawling-indexing/sitemaps/build-sitemap))

---

## 13. HTTP 상태 코드(3xx, 4xx, 5xx, 429)와 타임아웃은 어떻게 처리하나요? 재시도는 어떻게 하나요?

notes에는 "짧은 타임아웃", "예외 처리", "크롤링 상태 저장" 정도만 있어요. (→ [notes.md 「성능 최적화」](notes.md#성능-최적화-performance-optimizations), [「안정성」](notes.md#안정성-robustness))

**상태 코드별 처리 (Google 동작을 참고한 설계)**

| 응답 | Google의 동작 (문서 기준) | 크롤러 설계 |
|---|---|---|
| **2xx** | 받은 내용을 다음 단계로 넘겨요. 2xx라고 색인이 보장되진 않아요 | 파서로 보내요. 내용이 "없음" 페이지면 소프트 404로 처리 (→ 10번) |
| **301, 308** | **강한** 신호: 새 URL을 정식으로 봐요 | 새 URL을 프런티어에 넣고, 옛 URL은 "이동됨"으로 기록 |
| **302, 307** | **약한** 신호 | 새 URL을 따라가되 옛 URL도 유지 |
| 리다이렉트 횟수 | 기본 **최대 10번**까지 따라가요 | 횟수 상한 + **리다이렉트 순환 감지** |
| **404, 410** | "내용이 없다"고 처리해요. 이미 색인된 URL은 빠지고, 크롤링 빈도가 점점 줄어요 | 재시도하지 않아요. 재방문 간격을 크게 늘려요 |
| **429** | **과부하 신호**로 보고 5xx처럼 크롤링을 늦춰요 | 그 **호스트 전체**의 속도를 낮춰요 (→ 3번) |
| **5xx** | 크롤링을 **일시적으로 늦춰요.** 2xx가 다시 오면 서서히 올려요. 오래 계속되면 색인에서 빠져요 | 백오프 후 재시도, 호스트 속도 낮춤 |
| 타임아웃·연결 실패 | | 짧은 타임아웃 후 재시도. 계속되면 호스트 일시 정지 |

**재시도 원칙**
1. **재시도할 것과 안 할 것을 구분해요.** 4xx(429 제외)는 다시 보내도 결과가 같아요. 5xx, 429, 타임아웃만 재시도해요.
2. **지수 백오프 + 지터(jitter):** 1초, 2초, 4초, … 처럼 간격을 늘리되 **무작위성을 섞어요.** 여러 작업자가 같은 순간에 일제히 재시도하는 것을 막아요.
3. **`Retry-After` 헤더**가 있으면 따라요. 503, 429와 함께 "몇 초 뒤에 다시 오라"를 알려 주는 표준 헤더예요.
4. **재시도 상한**을 두고, 넘으면 실패로 기록하고 **나중에 재수집 일정**(→ 11번)에 맡겨요.
5. 재시도는 **즉시 같은 스레드에서 하지 말고** URL을 뒤 큐에 시각을 붙여 다시 넣어요. 그래야 스레드가 다른 호스트를 일하고, 예의 규칙도 그대로 지켜져요.

**호스트 단위로 생각하기:** 한 URL의 5xx는 그 URL 문제일 수 있지만, 같은 호스트에서 **연속으로** 오면 서버 전체가 힘든 거예요. 그래서 오류율을 **호스트별로** 집계해서 일정 이상이면 뒤 큐 전체를 멈추는 **서킷 브레이커**처럼 다뤄요.

**데이터 검증과 이어져요:** 응답이 200이어도 `Content-Type`이 HTML이 아니거나, 크기가 비정상적으로 크거나, 문자 인코딩이 깨졌으면 버리거나 격리해요. notes의 "데이터 검증"이 이 부분이에요.

(출처: [Google: HTTP 상태 코드와 네트워크 오류 처리](https://developers.google.com/search/docs/crawling-indexing/http-network-errors), [RFC 9110 10.2.3절 (Retry-After)](https://www.rfc-editor.org/rfc/rfc9110#section-10.2.3), [AWS Architecture Blog, "Exponential Backoff And Jitter"](https://aws.amazon.com/blogs/architecture/exponential-backoff-and-jitter/))

---

## 14. 크롤러를 여러 서버로 분산할 때 URL을 어떻게 나누나요? 서버끼리는 무엇을 주고받나요?

notes에는 "URL 공간을 나눠서 서버마다 일부만 맡는다", "안정 해시로 부하를 나눈다"가 있어요. (→ [notes.md 「성능 최적화」](notes.md#성능-최적화-performance-optimizations), [「안정성」](notes.md#안정성-robustness)) 안정 해시 자체는 5장 답변에 있어요. (→ [5장 답변 2번](../Ch5/answers.md#2-안정-해시는-어떻게-동작하나요))

**무엇을 기준으로 나누나요? → URL이 아니라 호스트**

```python
import hashlib
from collections import defaultdict
from urllib.parse import urlsplit

NODES = 4
def node_for(key):
    return int(hashlib.md5(key.encode()).hexdigest(), 16) % NODES

urls = [f"https://{h}/page{i}" for h in ["wiki.example", "shop.example", "news.example"] for i in range(6)]

by_url, by_host = defaultdict(set), defaultdict(set)
for u in urls:
    host = urlsplit(u).hostname
    by_url[host].add(node_for(u))          # URL 전체로 분할
    by_host[host].add(node_for(host))      # 호스트로 분할
for host in by_url:
    print(f"{host:13} URL 기준 → 노드 {sorted(by_url[host])},  호스트 기준 → 노드 {sorted(by_host[host])}")
```

실행 결과:
```
wiki.example  URL 기준 → 노드 [0, 1, 2],  호스트 기준 → 노드 [2]
shop.example  URL 기준 → 노드 [0, 2, 3],  호스트 기준 → 노드 [0]
news.example  URL 기준 → 노드 [1, 2, 3],  호스트 기준 → 노드 [3]
```

URL 전체로 나누면 한 사이트의 URL이 **여러 서버에 흩어져서**, 각 서버가 따로 예의를 지켜도 그 사이트는 서버 수만큼 동시에 요청을 받아요. 호스트로 나누면 **한 호스트는 한 서버만** 담당하니 예의(→ 2번, 3번), robots.txt 캐시(→ 5번), DNS 캐시(→ 9번)를 **그 서버 안에서** 다 해결해요. (코드는 이해를 위해 `% NODES`를 썼지만, 서버 추가·제거 때 재배치를 줄이려면 안정 해시를 써요.)

**흐름 (IR 책 20.2.1 「Distributing the crawler」의 설명)**
- 서버마다 이 장의 전체 흐름(다운로드 → 파싱 → 링크 추출 → URL 필터)을 똑같이 돌려요.
- 다른 점은 URL 필터 뒤에 **호스트 분배기(host splitter)**가 있다는 거예요. 추출한 URL의 호스트가 다른 서버 담당이면 **그 서버로 보내요.**
- 받은 서버는 자기의 "URL Seen?"을 거쳐 자기 프런티어에 넣어요.

**나누기 어려운 것: 콘텐츠 지문**

| 데이터 | 나누는 기준 | 이유 |
|---|---|---|
| URL 프런티어, URL Seen?, robots.txt 캐시 | **호스트** | 같은 호스트 데이터가 한곳에 모여 있어야 해요 |
| "중복 콘텐츠인가?"의 지문 | **지문 값** (예: 지문 mod 서버 수) | 다른 사이트끼리도 같은 내용을 가질 수 있어서 호스트로는 못 나눠요 |

그래서 콘텐츠 중복 검사는 **대부분 원격 호출**이 돼요(요청을 모아 보내면 줄일 수 있어요). 지문은 지역성도 없어서(인기 있는 지문이 따로 없으니) **캐시도 별 도움이 안 돼요.**

**서버끼리 주고받는 것:** 주로 **URL**이에요. 링크 대부분이 같은 호스트 내부 링크라서(→ 1번 notes 보충) 다른 서버로 가는 URL은 일부예요. 모아서 배치로 보내면 네트워크 비용이 줄어요.

**주의할 점**
- **큰 호스트 쏠림:** 위키백과 같은 거대 호스트를 맡은 서버는 일이 많아요. 다만 예의 때문에 어차피 한 호스트를 빨리 받을 수 없어서, 생각보다 문제가 작아요. 오히려 **호스트 수**가 고르게 나뉘는 게 중요해요.
- **지역 기반 분할:** 유럽 서버가 유럽 도메인을 맡는 식으로 나눌 수도 있지만, IR 책은 패킷 경로가 지리와 일치하지 않고 도메인이 서버 위치를 말해 주지도 않아서 **믿을 만하지 않다**고 해요. notes의 "지역성"은 이런 한계가 있어요.

(출처: [Manning 등, 『Introduction to Information Retrieval』 20.2.1 "Distributing the crawler" (웹 아카이브 사본)](https://web.archive.org/web/2023/https://nlp.stanford.edu/IR-book/html/htmledition/distributing-the-crawler-1.html))

---

## 15. JavaScript로 링크와 내용을 만드는 페이지는 어떻게 수집하나요? 비용은 얼마나 드나요?

"파싱 전에 페이지를 먼저 렌더링한다"는 내용과 "서버 측 렌더링"이라는 용어가 헷갈린다는 검토는 notes에 있어요. (→ [notes.md 「추가로 논의할 것」](notes.md#추가로-논의할-것-additional-considerations))

**Google은 어떻게 하나요? (Google 문서 기준)**
1. **크롤링:** HTML을 받아요.
2. **렌더링 대기열:** 200 응답을 받은 페이지는 JavaScript 사용 여부와 상관없이 **렌더링 큐**에 들어가요. 몇 초 만에 처리될 수도 있지만 **더 오래 걸릴 수도** 있어요. 404 같은 페이지는 렌더링을 건너뛸 수 있어요.
3. **렌더링:** 자원이 허락하면 **최신(evergreen) 버전의 헤드리스 Chromium**이 페이지를 그리고 JavaScript를 실행해요.
4. **링크 추출과 색인:** 렌더링된 HTML에서 다시 링크를 뽑아 크롤링 큐에 넣고, 렌더링된 HTML로 색인해요.

링크는 **`href` 속성이 있는 `<a>` 요소**여야 Google이 찾을 수 있어요. JavaScript로 넣은 링크도 이 형태면 괜찮지만, `onclick`으로만 이동하는 버튼은 링크로 인식되지 않아요.

**설계: 두 단계로 나눠요**

```
다운로더 → 파서(정적 HTML) → 링크 추출 ─┐
               │                      ├→ URL 필터 → ...
               └→ "렌더링 필요?" 판단 → 렌더링 큐 → 헤드리스 브라우저 풀 → 링크 추출 ─┘
```

- **모든 페이지를 렌더링하지 않아요.** 정적 HTML만으로 충분한 페이지가 많아요. 본문이 거의 비어 있거나 `<div id="root"></div>`만 있는 페이지 등 **필요해 보이는 것만** 렌더링 큐로 보내요.
- 렌더링 큐는 **별도 자원 풀**로 두고 다운로더와 따로 확장해요. 느린 렌더링이 다운로드를 막지 않게요.

**비용 비교** (정성적인 비교예요. 실제 수치는 환경마다 달라서 직접 측정해야 해요)

| | 정적 HTML 파싱 | 헤드리스 브라우저 렌더링 |
|---|---|---|
| CPU·메모리 | 작음 | 페이지마다 브라우저 탭 하나 → **훨씬 큼** |
| 시간 | HTML 한 번 다운로드 | JS, CSS, API 호출 등 **추가 요청 다수** + 실행 시간 |
| 대상 서버 부담 | 요청 1개 | **요청 수십 개**가 될 수 있어요 → 예의 예산(→ 3번)에 포함해야 해요 |
| 결정성 | 같은 HTML → 같은 결과 | 타이밍, 무한 스크롤, 외부 API 상태에 따라 **결과가 달라질 수 있어요** |

**추가 주의:** 렌더링하면 페이지가 요청하는 JS·CSS·API URL도 받게 되는데, 이 요청들도 **robots.txt를 지켜야** 해요. 또 렌더링은 시간 제한을 둬야 무한 스크롤이나 끝나지 않는 스크립트에 갇히지 않아요. (→ 10번)

(출처: [Google: JavaScript SEO 기본사항](https://developers.google.com/search/docs/crawling-indexing/javascript/javascript-seo-basics))

---

## 16. 수집한 페이지와 URL 메타데이터는 어디에, 어떤 형식으로 저장하나요?

notes에는 "콘텐츠 저장소는 대부분 디스크, 인기 콘텐츠는 메모리", "프런티어는 디스크 + 메모리 버퍼", "DB 다중화와 샤딩"이 있어요. (→ [notes.md 「컴포넌트」](notes.md#컴포넌트-components), [「신선도」의 저장 방식 보충](notes.md#신선도-freshness), [「추가로 논의할 것」](notes.md#추가로-논의할-것-additional-considerations))

**데이터마다 접근 패턴이 달라서 저장소도 달라요**

| 데이터 | 접근 패턴 | 맞는 저장소 |
|---|---|---|
| **원본 페이지 (HTML)** | 한 번 쓰고 나중에 일괄로 읽어요 (색인 생성, 분석). 양이 아주 많아요 | **객체 저장소**(S3, HDFS 등)에 **큰 파일로 묶어서** 저장 |
| **URL 메타데이터** (상태, 마지막 수집 시각, ETag, 지문, 다음 방문 예정 시각) | URL 하나 단위로 자주 읽고 고쳐요 | **분산 키-값 / 와이드 컬럼 저장소** (Bigtable, HBase, Cassandra 류) |
| **URL Seen? / 콘텐츠 지문** | 아주 많은 "있나?" 조회 | 메모리의 블룸 필터·해시 집합 + 디스크 백업 (→ 8번) |
| **프런티어** | 큐 연산 | 메모리 버퍼 + 디스크 (notes) |
| **robots.txt·DNS 캐시** | 호스트 단위 조회, 짧은 TTL | 서버 로컬 캐시 / 키-값 저장소 |

**원본 페이지는 왜 묶어서 저장하나요?** 페이지는 수십억 개인데 하나하나가 작아요. 파일 하나에 페이지 하나씩 두면 메타데이터 관리 비용이 커져요. 그래서 **페이지 수천~수만 개를 큰 파일 하나에 이어 붙여요.**

**WARC 형식:** 웹 아카이빙의 표준 형식이에요(**ISO 28500**). 한 파일에 여러 "레코드"를 이어 붙이고, 레코드마다 요청·응답(HTTP 헤더 포함)·메타데이터를 담아요. 보통 레코드별로 gzip 압축해서 중간부터도 읽을 수 있게 해요.
- Internet Archive와 Common Crawl이 이 형식을 써요. Common Crawl은 원본 **WARC** 외에 메타데이터만 뽑은 **WAT**, 텍스트만 뽑은 **WET**도 함께 배포해요.
- notes의 용도 중 **웹 아카이빙**(미국 국회도서관 예시)과 바로 이어져요.

**URL 메타데이터의 행 키 설계:** Bigtable 논문의 예시 "웹 테이블(Webtable)"은 URL을 행 키로 쓰되 **호스트 이름을 거꾸로** 써요(`www.cnn.com` → `com.cnn.www`). 그러면 같은 도메인의 페이지들이 **정렬 순서상 붙어 있어서** 도메인 단위로 읽고 분석하기 좋아요. 호스트 기준 분산(→ 14번)과도 잘 맞아요.

**5년 30PB를 어떻게 줄이나요?**
- HTML은 텍스트라 **압축이 잘 돼요.** (압축률은 데이터에 따라 달라서 수치는 직접 측정해야 해요.)
- 중복 콘텐츠를 저장하지 않으면(→ 7번) 그만큼 줄어요.
- 오래된 버전은 **콜드 스토리지**로 옮겨요. 원서 요구사항이 "5년 보관"이라 자주 안 읽는 데이터가 대부분이에요.

(출처: [Library of Congress: WARC 형식 설명](https://www.loc.gov/preservation/digital/formats/fdd/fdd000236.shtml), [ISO 28500:2017](https://www.iso.org/standard/68004.html), [Common Crawl: Get Started](https://commoncrawl.org/get-started), [Chang 등, "Bigtable: A Distributed Storage System for Structured Data" (OSDI 2006)](https://research.google.com/archive/bigtable-osdi06.pdf))

---

## 17. 개략적 추정(400 QPS, 5년 30PB)은 현실적인가요? 대역폭과 동시 연결 수까지 다시 계산하면?

원서의 계산(월 10억 페이지, 페이지당 500KB 가정)과 "정확히는 386"이라는 보충은 notes에 있어요. (→ [notes.md 「개략적 추정」](notes.md#개략적-추정-back-of-the-envelope))

여기서는 **빠진 두 숫자(네트워크 대역폭, 동시 연결 수)**를 더하고, 실제 대규모 크롤러와 비교해 봐요.

```python
pages_per_month = 1_000_000_000
sec_per_month = 30 * 24 * 3600
qps = pages_per_month / sec_per_month
print(f"평균 QPS: {qps:.0f}, 최대(×2): {qps*2:.0f}")

for size_kb in [500, 200, 50]:   # 원서 가정 / Common Crawl 평균 근사 / 작은 HTML 가정
    bw_gbps = qps * size_kb * 1000 * 8 / 1e9
    month_tb = pages_per_month * size_kb * 1000 / 1e12
    five_y_pb = month_tb * 12 * 5 / 1000
    print(f"페이지당 {size_kb:>3}KB: 평균 대역폭 {bw_gbps:5.2f} Gbps, 월 {month_tb:4.0f}TB, 5년 {five_y_pb:5.1f}PB")

# Common Crawl 2025년 10월 크롤: 26.1억 페이지, 비압축 468 TiB
cc_kb = 468 * 2**40 / 2.61e9 / 1000
print(f"Common Crawl 2025-10 페이지당 평균(비압축, 전체 용량 ÷ 페이지 수): 약 {cc_kb:.0f}KB")

# 다운로드 스레드 수 (리틀의 법칙: 동시 요청 수 = 처리율 × 응답 시간)
for latency in [0.5, 2.0]:
    print(f"응답 시간 {latency}s일 때 최대 QPS 800을 내려면 동시 연결 약 {800*latency:.0f}개")
```

실행 결과:
```
평균 QPS: 386, 최대(×2): 772
페이지당 500KB: 평균 대역폭  1.54 Gbps, 월  500TB, 5년  30.0PB
페이지당 200KB: 평균 대역폭  0.62 Gbps, 월  200TB, 5년  12.0PB
페이지당  50KB: 평균 대역폭  0.15 Gbps, 월   50TB, 5년   3.0PB
Common Crawl 2025-10 페이지당 평균(비압축, 전체 용량 ÷ 페이지 수): 약 197KB
응답 시간 0.5s일 때 최대 QPS 800을 내려면 동시 연결 약 400개
응답 시간 2.0s일 때 최대 QPS 800을 내려면 동시 연결 약 1600개
```

**읽는 법**
- **대역폭:** 원서 가정대로면 평균 **약 1.5Gbps**, 최대 약 3Gbps예요. 데이터센터 기준으로 감당할 만한 수준이에요.
- **동시 연결:** 리틀의 법칙(동시 처리 수 = 처리율 × 처리 시간)으로 보면 **수백~천여 개**의 동시 다운로드가 필요해요. 그래서 "스레드 하나 = 다운로드 하나"보다는 **비동기 I/O**로 서버 몇 대가 수천 연결을 다루는 구조가 흔해요. 2번의 "뒤 큐 = 스레드 수 × 3" 경험칙을 적용하면 뒤 큐(= 동시에 다루는 호스트)도 수천 개예요.
- **페이지 크기:** 원서의 500KB는 **넉넉한 가정**이에요. 이 장의 요구사항은 "HTML만"인데, 500KB는 이미지 등을 포함한 페이지 전체 무게에 가까운 값이에요. 실제 대규모 크롤인 Common Crawl 2025년 10월 데이터는 **26.1억 페이지에 비압축 468TiB**로, 단순히 나누면 페이지당 **약 200KB**예요. 공지는 이 468TiB를 무엇으로 쟀는지(HTTP 헤더·WARC 레코드 헤더 포함 여부) 밝히지 않아요. 다만 같은 크롤의 WARC 파일 하나(전체 10만 개 중 첫 번째, 압축 1.1GB)를 직접 풀어 재 보면, 비압축 5.33GB 중 **HTTP 본문이 98.4%**이고 HTTP 헤더는 0.5%, WARC 헤더와 request·metadata 레코드를 합쳐도 나머지 약 1%예요. 이 비율(압축 대비 약 4.8배)을 공지의 WARC 압축 합계 97.73TiB에 곱하면 약 470TiB로 468TiB와 거의 같아요. 그러니 헤더 포함 여부와 상관없이 **페이지당 약 200KB는 거의 본문 크기**라고 봐도 돼요(파일 하나로 잰 추정이에요). 이 값으로 다시 계산하면 5년 **약 12PB**이고, 압축(→ 16번)과 중복 제거(→ 7번)까지 하면 더 줄어요.

**규모 감각 비교:** Common Crawl은 **2주 정도**(2025년 10월 5일~19일) 동안 26.1억 페이지를 모았어요. 이 장의 "한 달에 10억"은 그보다 작은 규모예요. 그러니 **"원서 숫자는 자릿수 감각으로 맞고, 저장 용량은 넉넉하게 잡은 값"**으로 보면 돼요.

**면접에서 함께 말하면 좋은 것**
- 400 QPS는 **다운로드 기준**이에요. 재수집(→ 11번)이 더해지면 실제 요청 수는 더 커요. 304 응답은 작아서 대역폭은 덜 늘어요.
- 병목은 대역폭보다 **DNS(→ 9번), 예의 대기(→ 3번), 느린 서버**인 경우가 많아요. 그래서 동시 연결 수를 넉넉히 잡아야 해요.

(출처: [Common Crawl: 2025년 10월 크롤 아카이브 공지](https://commoncrawl.org/blog/october-2025-crawl-archive-now-available), [Common Crawl CC-MAIN-2025-43 WARC 파일 목록](https://data.commoncrawl.org/crawl-data/CC-MAIN-2025-43/warc.paths.gz), [Wikipedia: Little's law](https://en.wikipedia.org/wiki/Little%27s_law))
