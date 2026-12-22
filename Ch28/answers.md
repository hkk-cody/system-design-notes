# Chapter 28 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 이벤트 소싱·Raft: [27장 notes](../Ch27/notes.md#이벤트-소싱-event-sourcing) · 메시지 큐 복제: [19장 notes](../Ch19/notes.md#복제-replication) · 샤딩: [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은)

---

## 1. 주문서는 실제로 어떻게 구현하나요? 가격 단계를 찾는 자료구조로 해시맵, 정렬 맵, 배열 중 무엇을 쓰나요?

가격 단계별 이중 연결 리스트, `orderMap`으로 O(1) 취소, "해시맵만으로는 다음 최우선 가격을 O(1)에 못 찾는다"는 검토는 notes에 있어요. (→ [notes.md 「주문서」](notes.md#주문서-order-book))

여기서는 **"가격 → 가격 단계"를 찾는 부분을 무엇으로 만드나**를 비교해요. 주문서가 자주 하는 일은 네 가지예요.

| 연산 | 얼마나 자주 | 필요한 것 |
|---|---|---|
| 특정 가격 단계 찾기 (신규 주문을 붙일 곳) | 매우 자주 | 가격 → 단계 조회 |
| 최우선 호가 보기 | 매 주문마다 | 최댓값(매수)/최솟값(매도) |
| 최우선 단계가 비면 다음 단계로 | 체결이 많을 때 자주 | 정렬 순서상 다음 원소 |
| 취소 | 전체 메시지의 상당 부분 | 주문 ID → 주문 |

**가격 단계 자료구조 비교**

| 방식 | 가격 조회 | 다음 최우선 가격 | 장점 | 단점 |
|---|---|---|---|---|
| **해시맵만** | O(1) | O(n) (전부 훑어야 함) | 단순 | 최우선 단계가 빌 때 느려요 |
| **해시맵 + 정렬 맵** (레드-블랙 트리, Java `TreeMap`) | O(1) | O(log n) | 가격 범위에 제한이 없어요 | 노드 할당이 많고, 포인터를 따라가서 캐시에 불리해요 |
| **틱 배열** (인덱스 = (가격 − 기준가) ÷ 호가 단위) | O(1) | 비어 있지 않은 칸까지 이동. 비트맵을 같이 두면 아주 빨라요 | 메모리가 연속이라 캐시에 유리, 할당이 없어요 | 가격 범위를 미리 정해야 해요. 범위 밖 주문은 따로 처리해요 |
| **힙(우선순위 큐)** | 없음 (해시맵 병행) | O(log n) | 구현이 쉬워요 | 중간 원소 삭제가 어려워서 "지연 삭제"가 필요해요 |

**실무에서 틱 배열이 자주 쓰이는 이유**
- 주식 가격은 **호가 단위(tick)의 정수배**라서 연속값이 아니라 **이산값**이에요. $100짜리 주식을 $0.01 단위로 ±10% 범위만 담으면 칸이 2,000개면 돼요.
- 대부분의 주문은 **최우선 호가 근처**에 몰려요. 그래서 "다음 비어 있지 않은 칸"을 찾을 때 대개 몇 칸만 움직이면 돼요.
- 하루 가격 범위는 상하한가나 가격 밴드(→ 15번)로 어느 정도 묶여 있어서, 범위를 미리 정하기도 쉬워요.

**주문 객체 쪽 최적화**
- 주문 노드에 `prev`/`next` 포인터를 **직접** 넣어요(침습형 리스트, intrusive list). 리스트 노드를 따로 만들지 않아도 돼서 할당이 한 번 줄어요.
- 주문 객체는 **미리 만들어 둔 풀(pool)**에서 꺼내 쓰고 돌려줘요. GC나 `malloc` 비용을 핵심 경로에서 없애려는 거예요. (→ 10번)
- 가격과 수량은 **정수**로 둬요(예: 100.08 → 10008). 나스닥 ITCH 피드도 가격을 소수점 자릿수가 정해진 정수(고정소수점)로 보내요. (→ 8번, 11번)

> 💡 notes의 `limitMap`(해시맵)과 `bestBid`/`bestOffer` 포인터 조합은 **가격 조회와 최우선 호가 보기**는 O(1)이에요. 빠진 건 "최우선 단계가 비었을 때 다음 단계 찾기" 하나예요. 그 부분만 정렬 맵이나 틱 배열로 보완하면 돼요. 2번 코드는 학습용이라 정렬된 파이썬 리스트(`bisect`)를 썼어요.

(출처: [Nasdaq TotalView-ITCH 5.0 규격 「Data Types」](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHspecification.pdf))

---

## 2. 가격-시간 우선 매칭은 단계별로 어떻게 진행되나요? notes의 의사 코드를 바르게 고쳐서 실행해 볼 수 있나요?

가격-시간 우선의 뜻과 원서 의사 코드의 문제 다섯 가지는 notes에 있어요. (→ [notes.md 「매칭 알고리즘」](notes.md#매칭-알고리즘-matching-algorithms))

**고친 매칭 순서**
1. 상대편 **최우선 호가**를 봐요. (매수 주문이면 가장 싼 매도 단계)
2. 그 가격이 내 지정가와 **교차(cross)**하는지 확인해요. 매수라면 `매도 호가 ≤ 내 가격`일 때만 체결돼요. 시장가는 가격 조건 없이 계속 진행해요.
3. 그 단계의 **머리(head)** 주문, 즉 가장 먼저 온 주문과 체결해요. 체결 수량은 `min(내 남은 수량, 상대 남은 수량)`이에요.
4. 상대 주문이 다 체결됐을 때만 리스트에서 빼요. 일부만 체결됐으면 수량만 줄여요.
5. 단계가 비면 단계를 지우고 다음 최우선 단계로 가서 1번부터 반복해요.
6. 내 주문이 남았으면 주문 유형에 따라 **주문서에 올리거나(rest)** 취소해요. (→ 3번)

체결 가격은 **먼저 와서 기다리던 주문(maker)의 가격**이에요. 매수 $100.12 지정가로 들어왔어도 매도 단계가 $100.10이면 $100.10에 체결돼요. notes 검토에 있는 "지정한 가격 또는 그보다 유리한 가격"이 이 뜻이에요.

아래 코드는 notes의 "2,700주 시장가 매수" 예시를 그대로 재현하고, IOC·FOK·취소까지 확인해요.

```python
from bisect import insort

class Order:
    __slots__ = ("oid", "side", "price", "qty", "prev", "next", "level")
    def __init__(self, oid, side, price, qty):
        self.oid, self.side, self.price, self.qty = oid, side, price, qty
        self.prev = self.next = self.level = None

class PriceLevel:                      # 한 가격 단계 = 이중 연결 리스트 (FIFO)
    def __init__(self, price):
        self.price, self.head, self.tail, self.total = price, None, None, 0
    def append(self, o):               # 꼬리에 추가: O(1)
        o.level, o.prev = self, self.tail
        if self.tail: self.tail.next = o
        else: self.head = o
        self.tail = o
        self.total += o.qty
    def unlink(self, o):               # 어디에 있든 제거: O(1)
        if o.prev: o.prev.next = o.next
        else: self.head = o.next
        if o.next: o.next.prev = o.prev
        else: self.tail = o.prev
        self.total -= o.qty

class OrderBook:
    def __init__(self):
        self.levels = {"buy": {}, "sell": {}}    # 가격 -> PriceLevel (O(1) 조회)
        self.prices = {"buy": [], "sell": []}    # 정렬된 가격 목록 (최우선 호가 찾기)
        self.orders = {}                         # 주문 ID -> Order (O(1) 취소)
        self.fills = []

    def best(self, side):
        p = self.prices[side]
        if not p: return None
        return p[-1] if side == "buy" else p[0]  # 매수는 가장 높은 값, 매도는 가장 낮은 값

    def _rest(self, o):
        lv = self.levels[o.side].get(o.price)
        if lv is None:
            lv = self.levels[o.side][o.price] = PriceLevel(o.price)
            insort(self.prices[o.side], o.price)
        lv.append(o)
        self.orders[o.oid] = o

    def _drop_level_if_empty(self, side, lv):
        if lv.head is None:
            del self.levels[side][lv.price]
            self.prices[side].remove(lv.price)

    def _crosses(self, side, limit, opp_price):
        if limit is None: return True            # 시장가: 가격 제한 없음
        return opp_price <= limit if side == "buy" else opp_price >= limit

    def _available(self, side, limit):           # FOK용: 지금 체결 가능한 총수량
        opp = "sell" if side == "buy" else "buy"
        return sum(self.levels[opp][p].total for p in self.prices[opp]
                   if self._crosses(side, limit, p))

    def submit(self, oid, side, qty, price=None, tif="GTC"):
        # tif: GTC = 남으면 주문서에 올림, IOC = 남으면 취소, FOK = 전량 아니면 아예 안 함
        if tif == "FOK" and self._available(side, price) < qty:
            return f"{oid}: FOK 거부 (전량 체결 불가)"
        opp = "sell" if side == "buy" else "buy"
        left = qty
        while left > 0:
            bp = self.best(opp)
            if bp is None or not self._crosses(side, price, bp): break
            lv = self.levels[opp][bp]
            maker = lv.head                       # 같은 가격이면 먼저 온 주문부터 (시간 우선)
            n = min(left, maker.qty)              # 남은 수량끼리 비교
            self.fills.append((oid, maker.oid, bp, n))
            left -= n
            maker.qty -= n; lv.total -= n
            if maker.qty == 0:                    # 다 체결된 상대만 제거
                lv.unlink(maker); del self.orders[maker.oid]
                self._drop_level_if_empty(opp, lv)
        if left and price is not None and tif == "GTC":
            self._rest(Order(oid, side, price, left))
            return f"{oid}: {qty - left}주 체결, {left}주 주문서에 대기"
        return f"{oid}: {qty - left}주 체결" + (f", {left}주 취소" if left else "")

    def cancel(self, oid):
        o = self.orders.pop(oid, None)
        if o is None: return f"{oid}: 취소 실패 (이미 체결됐거나 없음)"
        o.level.unlink(o)
        self._drop_level_if_empty(o.side, o.level)
        return f"{oid}: 취소 완료 ({o.qty}주)"

    def l2(self, depth=3):
        f = lambda p: f"{p/100:.2f}"
        asks = [(f(p), self.levels["sell"][p].total) for p in self.prices["sell"][:depth]]
        bids = [(f(p), self.levels["buy"][p].total) for p in reversed(self.prices["buy"][-depth:])]
        return f"매도 {asks}\n  매수 {bids}"

book = OrderBook()
# notes의 "주문서 체결 예시"와 같은 매도 호가 (가격은 센트 단위 정수)
for oid, q in [("s1", 200), ("s2", 400), ("s3", 1100), ("s4", 100)]:
    book.submit(oid, "sell", q, 10010)
book.submit("s5", "sell", 900, 10011); book.submit("s6", "sell", 300, 10011)
book.submit("b1", "buy", 2000, 10008); book.submit("b2", "buy", 500, 10007)
print("처음\n ", book.l2())
print(book.submit("m1", "buy", 2700))                       # 시장가 2,700주 매수
print("  체결:", [(m, p / 100, n) for _, m, p, n in book.fills])
print(" ", book.l2())
print(book.submit("i1", "buy", 500, 10011, tif="IOC"))       # 300주만 가능 -> 나머지 취소
print(book.submit("f1", "sell", 3000, 10007, tif="FOK"))     # 매수 쪽 합계 2,500주 -> 거부
print(book.submit("g1", "sell", 2100, 10008))                # b1 2,000 체결 + 100주 대기
print(book.cancel("b2"))
print(book.cancel("b1"))
print("마지막\n ", book.l2())
```

실행 결과:
```
처음
  매도 [('100.10', 1800), ('100.11', 1200)]
  매수 [('100.08', 2000), ('100.07', 500)]
m1: 2700주 체결
  체결: [('s1', 100.1, 200), ('s2', 100.1, 400), ('s3', 100.1, 1100), ('s4', 100.1, 100), ('s5', 100.11, 900)]
  매도 [('100.11', 300)]
  매수 [('100.08', 2000), ('100.07', 500)]
i1: 300주 체결, 200주 취소
f1: FOK 거부 (전량 체결 불가)
g1: 2000주 체결, 100주 주문서에 대기
b2: 취소 완료 (500주)
b1: 취소 실패 (이미 체결됐거나 없음)
마지막
  매도 [('100.08', 100)]
  매수 []
```

**결과 읽기**
- `m1`: 100.10 단계의 주문 4개(s1→s2→s3→s4)를 **들어온 순서대로** 다 먹고, 100.11의 머리 주문 s5 900주를 체결했어요. notes 그림과 같아요. 남은 매도 최우선 호가가 100.11이 돼서 스프레드가 0.03으로 넓어졌어요.
- `g1`: 매도 지정가 100.08로 들어와 b1 2,000주와 체결하고, 남은 100주는 **매도 100.08 단계에 대기**해요. 이 순간 최우선 매도가 100.08이에요.
- `b1` 취소 실패: 이미 체결돼서 `orders`에 없어요. notes의 `CANNOT_CANCEL_ALREADY_MATCHED`와 같은 상황이에요.

> 💡 이 코드에서 가격 단계를 지울 때 쓴 `list.remove`는 O(n)이에요. 단계 수가 적어서 문제없지만, 실제 엔진은 1번의 틱 배열이나 트리를 써요. 주문 추가·체결·취소 자체는 이중 연결 리스트라 O(1)이에요.

---

## 3. 지정가·시장가 말고 IOC, FOK, 스톱 주문은 무엇이고, 매칭 엔진은 이를 어떻게 처리하나요?

지정가·시장가의 정의와 슬리피지는 notes에 있어요. (→ [notes.md 「비즈니스 기초 지식」](notes.md#비즈니스-기초-지식-business-knowledge-101)) 사이트의 설계는 지정가만 다루지만, 실제 거래소는 **가격 조건 × 유효 기간(time in force)** 조합으로 주문을 받아요.

**유효 기간 조건 (Time in Force)**

| 조건 | 뜻 | 매칭 엔진에서 | 2번 코드 |
|---|---|---|---|
| **Day / GTC** | 장 마감까지 / 취소할 때까지 유효 | 남은 수량을 주문서에 올려요 | `tif="GTC"` |
| **IOC** (Immediate-or-Cancel) | 지금 체결할 수 있는 만큼만 체결하고 **나머지는 즉시 취소** | 매칭 후 남은 수량을 올리지 않고 버려요. 주문서에 절대 남지 않아요 | `i1`: 300주 체결, 200주 취소 |
| **FOK** (Fill-or-Kill) | **전량을 즉시** 체결할 수 없으면 **하나도 체결하지 않음** | 매칭 **전에** 교차하는 수량 합계를 먼저 계산해서 부족하면 거부해요 | `f1`: 거부 |

FOK는 "일단 체결하다가 모자라면 되돌린다"로 구현하면 안 돼요. 이미 나간 체결은 시장 데이터로 퍼져서 되돌릴 수 없어요. 그래서 **먼저 세고, 그다음 체결**해요. 단일 스레드라서 세는 동안 주문서가 바뀌지 않으니 이게 안전해요. (→ 5번)

**스톱 주문 (Stop order)**

| 유형 | 동작 |
|---|---|
| **스톱 (stop)** | 지정한 **스톱 가격에 도달하면 시장가 주문으로** 바뀌어요. 체결 가격은 스톱 가격과 크게 다를 수 있어요 |
| **스톱 리밋 (stop-limit)** | 스톱 가격에 도달하면 **지정가 주문으로** 바뀌어요. 가격은 통제되지만 체결이 안 될 수 있어요 |

매칭 엔진에 넣는다면 이렇게 해요.
- 스톱 주문은 **보이는 주문서에 올리지 않아요.** 스톱 가격별로 정렬된 별도 **트리거 목록**에 보관해요.
- 체결이 날 때마다 **마지막 체결가**로 트리거 목록을 확인해요. 매도 스톱이면 "체결가 ≤ 스톱 가격"인 것들이 발동돼요.
- 발동된 주문이 또 체결되면서 가격을 움직여 **다른 스톱을 연쇄 발동**시킬 수 있어요. 급락장이 더 깊어지는 원인 중 하나예요.
- 여러 개가 동시에 발동되면 처리 순서를 **결정론적으로**(예: 스톱 주문이 접수된 순서) 정해야 재생 결과가 같아요. (→ 8번)

> 💡 **실제로는 거래소가 스톱 주문을 안 받는 경우도 많아요.** NYSE는 2016년 2월 말부터 **스톱 주문과 GTC 주문을 더 이상 받지 않았어요.** 이후 스톱 주문은 **브로커가 자기 시스템에 들고 있다가** 조건이 되면 시장가나 지정가로 거래소에 보내는 방식이 흔해요. 사이트가 "지정가만 지원"으로 범위를 좁힌 것도 현실과 크게 다르지 않아요. 증권사마다 지원하는 주문 유형과 조합이 다르다는 점은 SEC 투자자 안내도 강조해요.

(출처: [SEC Investor.gov: Understanding Order Types](https://www.investor.gov/additional-resources/news-alerts/alerts-bulletins/investor-bulletin-understanding-order-types), [SEC Investor.gov: Stop, Stop-Limit, and Trailing Stop Orders](https://www.investor.gov/introduction-investing/general-resources/news-alerts/alerts-bulletins/investor-bulletins-15), [NYSE 고객 공지: Stop·GTC 주문 제거 (2015년 11월)](https://www.nyse.com/publicdocs/NYSE_Client_Notice_Removal_of_Stop_and_GTC_orders_112015.pdf))

---

## 4. 장 시작과 마감 때 쓰는 단일가 매매(동시호가, 콜 옥션)는 연속 매매와 무엇이 다르고, 가격은 어떻게 정하나요?

notes의 매칭 엔진은 주문이 올 때마다 바로 체결하는 **연속 매매(continuous trading)**예요. 실제 거래소는 그 앞뒤에 **단일가 매매(call auction)**를 둬요.

| | 연속 매매 | 단일가 매매 (콜 옥션) |
|---|---|---|
| **체결 시점** | 주문이 들어오는 즉시 | 일정 시간 주문을 **모아 두었다가 한 번에** |
| **체결 가격** | 체결마다 다름 (maker 가격) | 모든 체결이 **하나의 가격** |
| **쓰는 때** | 정규 시간 대부분 | 장 시작·마감, 거래 정지 후 재개, 신규 상장 첫 가격 |
| **장점** | 즉시성 | 주문이 몰리는 순간의 가격 급변을 줄이고, 정보가 많이 모인 상태에서 가격을 정해요 |

**한국거래소 예시**
- 정규시장: 08:30~09:00 **장 시작 단일가**, 09:00~15:20 **연속 매매**, 15:20~15:30 **장 마감 단일가**.
- 단일가 매매로 시가, 종가, 신규 상장 종목의 최초 가격, **서킷브레이커나 거래 정지 뒤 재개 가격**을 정해요.
- 단일가 매매가 끝나는 시각은 예정 시각에서 **최대 30초 안에서 무작위**로 정해져요. 마감 직전에 허수 주문을 넣었다 빼는 식의 가격 조작을 막으려는 장치예요.

**가격 정하는 법:** 나스닥 Opening/Closing Cross 문서가 기준을 이 순서로 밝혀요.
1. **체결 수량이 최대**가 되는 가격
2. 그런 가격이 여럿이면 **남는 수량(불균형, imbalance)이 최소**인 가격
3. 그래도 여럿이면 연속 매매 호가의 **중간값에 가장 가까운** 가격

```python
# 장 시작 전에 모인 주문 (가격은 원, 수량은 주). 시장가는 price=None
buys  = [(None, 300), (10100, 200), (10050, 400), (10000, 500), (9950, 300)]
sells = [(None, 100), (9950, 300), (10000, 400), (10050, 300), (10100, 600)]

def demand(p):   # 가격 p에 살 의향이 있는 총수량 (그 가격 이상을 부른 매수 + 시장가)
    return sum(q for lp, q in buys if lp is None or lp >= p)
def supply(p):   # 가격 p에 팔 의향이 있는 총수량 (그 가격 이하를 부른 매도 + 시장가)
    return sum(q for lp, q in sells if lp is None or lp <= p)

prices = sorted({lp for lp, _ in buys + sells if lp is not None})
print(" 가격   매수잔량  매도잔량  체결가능  불균형")
for p in prices:
    d, s = demand(p), supply(p)
    print(f"{p:6d} {d:8d} {s:8d} {min(d, s):8d} {d - s:+7d}")

# 1순위: 체결 수량 최대, 2순위: 불균형(남는 수량) 최소
best = max(prices, key=lambda p: (min(demand(p), supply(p)), -abs(demand(p) - supply(p))))
d, s = demand(best), supply(best)
print(f"단일가 = {best}원, 체결 {min(d, s)}주, 남는 {'매수' if d > s else '매도'} {abs(d - s)}주")
```

실행 결과:
```
 가격   매수잔량  매도잔량  체결가능  불균형
  9950     1700      400      400   +1300
 10000     1400      800      800    +600
 10050      900     1100      900    -200
 10100      500     1700      500   -1200
단일가 = 10050원, 체결 900주, 남는 매도 200주
```

10,050원에서 900주가 체결돼 가장 많아요. 이 가격보다 높게 산다고 한 매수와 낮게 판다고 한 매도는 **모두 체결**되고, 10,050원에 정확히 걸린 매도 중 200주만 남아요. 한국거래소 문서가 단일가를 "그 가격보다 높은 매수와 낮은 매도가 모두 체결되는 가격"이라고 설명하는 것과 같은 결과예요. 단일가가 정해진 뒤 누가 체결될지는 다시 **가격 → 시간 우선**으로 정해요.

**설계 관점에서 달라지는 점**
- 단일가 매매 동안 매칭 엔진은 **체결하지 않고 쌓기만** 해요. 대신 "지금 마감하면 예상 체결가와 수량"을 계속 계산해서 시세로 알려 줘요(나스닥의 NOII 메시지가 그런 예예요).
- 종목별로 **상태 기계**가 필요해요: `단일가 접수 → 체결 → 연속 매매 → 단일가 접수 → 체결 → 마감`. 상태를 바꾸는 시점도 **시퀀서를 거친 제어 이벤트**로 넣어야 재생 결과가 같아요. (→ 8번, 15번)

(출처: [KRX: Trading hours and holiday](https://global.krx.co.kr/contents/GLB/06/0606/0606010101/GLB0606010101T2.jsp), [KRX: Periodic call auction](https://global.krx.co.kr/contents/GLB/06/0602/0602020202/GLB0602020202T6.jsp), [Nasdaq Opening and Closing Cross FAQ](https://www.nasdaqtrader.com/content/productsservices/trading/crosses/openclose_faqs.pdf))

---

## 5. 매칭 엔진과 시퀀서는 왜 단일 스레드로 만드나요? 멀티스레드가 더 빠르지 않나요?

애플리케이션 루프, CPU 고정, 락 경합이 없어진다는 점은 notes에 있어요. (→ [notes.md 「성능」](notes.md#성능-performance))

**이유 1: 한 종목의 매칭은 원래 순서대로만 할 수 있어요.** 가격-시간 우선은 "누가 먼저 왔나"로 결과가 달라져요. 같은 종목 주문 두 개를 두 스레드가 동시에 처리하면, 결국 주문서에 락을 걸어서 **한 번에 하나씩** 처리해야 해요. 스레드를 늘려도 일은 직렬이고, 락 비용만 더해져요.

**이유 2: 실제로 측정해 보면 단일 스레드가 빨라요.** LMAX 사례를 정리한 Martin Fowler의 글에 따르면 이래요.
- 비즈니스 로직 처리기(Business Logic Processor)는 **스레드 하나로 초당 600만 건**의 주문을 처리했어요(2011년 당시 3GHz Nehalem 서버).
- 초기에 액터 모델로 만든 시제품은 **비즈니스 로직보다 큐를 관리하는 데 시간을 더 썼어요.** 여러 스레드가 큐에 쓰면 락, 커널 컨텍스트 스위치, 캐시 무효화가 생기기 때문이에요.
- 단순한 순차 코드가 초당 1만 건 수준이었는데, 코드를 잘게 나누고 다듬자 **10만 건 수준**으로 올라갔다고 해요. 병목이 스레드 수가 아니라 **코드와 메모리 접근 방식**이었다는 뜻이에요.

**이유 3: 결정론이 공짜로 따라와요.** 단일 스레드는 같은 입력 순서면 항상 같은 결과를 내요. 이게 hot-warm 복제와 재생 복구의 토대예요. (→ 7번, 9번)

**그럼 병렬성은 어디서 얻나요?**

| 위치 | 방법 |
|---|---|
| **핵심 로직 앞뒤** | 입력 스레드(네트워크 수신, 역직렬화, 저널링, 복제)와 출력 스레드(직렬화, 송신)를 따로 두고, 링 버퍼로 핵심 스레드와 이어요. notes의 애플리케이션 루프 그림이 이 구조예요. LMAX도 입력 쪽에서 역직렬화·저널링·복제를 **병렬로** 해요. (→ 6번) |
| **종목 사이** | 종목끼리는 독립이라 **종목별로 샤딩**하면 엔진을 여러 개 돌릴 수 있어요. (→ 17번) |
| **핵심 경로 밖** | 시장 데이터, 보고, 위험 집계는 이벤트 저장소를 구독해서 각자 돌아요. |

> 💡 이 원칙을 **단일 작성자 원칙(Single Writer Principle)**이라고 해요. 어떤 데이터든 **쓰는 스레드는 하나**로 정하면 상호 배제가 필요 없어요. Disruptor 논문은 "경쟁하는 쓰기"가 동시성 코드에서 가장 비싼 연산이라고 해요. 하드웨어 동작 원리(캐시, 메모리 배리어)에 맞춰 설계하자는 이런 태도를 LMAX는 **기계적 공감(mechanical sympathy)**이라고 불러요.

(출처: [Martin Fowler, "The LMAX Architecture"](https://martinfowler.com/articles/lmax.html), [LMAX Disruptor 기술 논문](https://lmax-exchange.github.io/disruptor/disruptor.html))

---

## 6. LMAX Disruptor의 링 버퍼는 일반 큐와 무엇이 다른가요? 시퀀서는 링 버퍼를 어떻게 쓰나요?

링 버퍼의 정의, 미리 할당, 패딩, "링 버퍼라고 자동으로 락 프리는 아니다"라는 검토, 거짓 공유는 notes에 있어요. (→ [notes.md 「시장 데이터 게시자 최적화」](notes.md#시장-데이터-게시자-최적화-market-data-publisher-optimizations)) 시퀀서가 링 버퍼에서 끌어와 순서를 매긴다는 그림도 있어요. (→ [notes.md 「이벤트 소싱」](notes.md#이벤트-소싱-event-sourcing))

**일반 큐가 느린 이유 (Disruptor 논문)**
- 큐는 **머리, 꼬리, 크기** 변수를 생산자와 소비자가 같이 써요. 이 변수들이 같은 캐시 라인에 있는 경우가 많아서 서로의 캐시를 계속 무효화해요.
- 큐는 대개 **거의 비었거나 거의 찼어요.** 그래서 생산자와 소비자가 늘 같은 끝에서 부딪혀요.
- 연결 리스트 큐는 원소마다 **노드를 할당**해서 GC 부담이 생겨요.

**Disruptor 링 버퍼의 차이**

| | 일반 큐 (예: `ArrayBlockingQueue`) | Disruptor 링 버퍼 |
|---|---|---|
| 동기화 | 락 + 조건 변수 | 각자 자기 **순서 번호(sequence)**만 써요. 생산자가 하나면 단순 카운터, 여럿이면 CAS |
| 메모리 | 원소마다 할당 가능 | 시작할 때 칸을 **전부 할당**하고 계속 재사용 |
| 위치 계산 | 나머지 연산 | 크기를 2의 거듭제곱으로 정해 **비트 마스크** (`seq & (size-1)`) |
| 소비자 | 하나씩 꺼냄 | 밀린 게 있으면 **현재 커서까지 한 번에** 처리 (일괄 처리) |
| 꽉 찼을 때 | 블로킹 | 생산자가 가장 느린 소비자의 순서 번호를 보고 기다려요 (배압) |

논문의 3단계 파이프라인 측정에서 **홉당 평균 지연은 Disruptor 52ns, `ArrayBlockingQueue` 32,757ns**였어요. 대략 세 자릿수 차이예요. 다만 LMAX가 직접 잰 수치예요.

**시퀀서가 쓰는 방식:** notes 그림대로 게이트웨이와 매칭 엔진이 **각자 자기 링 버퍼에만** 쓰고(생산자 하나), 시퀀서가 **유일한 소비자이자 이벤트 저장소의 유일한 작성자**가 돼요. 그래서 어디에도 락이 없어요.

```python
class RingBuffer:
    """단일 생산자-단일 소비자 링 버퍼. 칸을 미리 만들어 두고 재사용해요."""
    def __init__(self, size):
        assert size & (size - 1) == 0, "크기는 2의 거듭제곱 (나머지 연산 대신 비트 마스크)"
        self.slots = [None] * size        # 미리 할당
        self.mask = size - 1
        self.write_seq = 0                # 생산자만 씀
        self.read_seq = 0                 # 소비자만 씀
    def try_publish(self, item):
        if self.write_seq - self.read_seq == len(self.slots):
            return False                  # 가득 참: 생산자가 기다려야 함 (배압)
        self.slots[self.write_seq & self.mask] = item
        self.write_seq += 1               # 실제 구현에선 여기서 메모리 배리어(release)
        return True
    def drain(self, limit):
        items = []
        while self.read_seq < self.write_seq and len(items) < limit:
            items.append(self.slots[self.read_seq & self.mask])
            self.read_seq += 1
        return items

gateway_rb, engine_rb = RingBuffer(4), RingBuffer(4)
event_store, seq = [], 0

def sequencer_step(batch=8):              # 시퀀서: 유일한 작성자(single writer)
    global seq
    for src, rb in (("GW", gateway_rb), ("ME", engine_rb)):
        for ev in rb.drain(batch):        # 밀린 만큼 한 번에 가져감 (일괄 처리)
            seq += 1
            event_store.append((seq, src, ev))

for i in range(1, 7):                     # 게이트웨이가 주문 6개를 연달아 넣음
    ok = gateway_rb.try_publish(f"NewOrder#{i}")
    print(f"NewOrder#{i} 게시 {'성공' if ok else '실패(버퍼 가득) -> 재시도 대기'}")
engine_rb.try_publish("Fill#1")
sequencer_step()
for i in (5, 6):                          # 자리가 비었으니 다시 게시
    gateway_rb.try_publish(f"NewOrder#{i}")
sequencer_step()
for e in event_store:
    print(e)
print("게이트웨이 버퍼 write_seq =", gateway_rb.write_seq, "/ 실제 칸 인덱스 =", gateway_rb.write_seq & gateway_rb.mask)
```

실행 결과:
```
NewOrder#1 게시 성공
NewOrder#2 게시 성공
NewOrder#3 게시 성공
NewOrder#4 게시 성공
NewOrder#5 게시 실패(버퍼 가득) -> 재시도 대기
NewOrder#6 게시 실패(버퍼 가득) -> 재시도 대기
(1, 'GW', 'NewOrder#1')
(2, 'GW', 'NewOrder#2')
(3, 'GW', 'NewOrder#3')
(4, 'GW', 'NewOrder#4')
(5, 'ME', 'Fill#1')
(6, 'GW', 'NewOrder#5')
(7, 'GW', 'NewOrder#6')
게이트웨이 버퍼 write_seq = 6 / 실제 칸 인덱스 = 2
```

- 버퍼 크기가 4라서 5번째 게시는 실패해요. 실제 구현은 여기서 생산자가 **바쁜 대기**를 하거나 잠깐 양보해요. (→ 10번)
- 시퀀서가 한 번에 4개를 가져가고(일괄 처리), 게이트웨이와 엔진 출처를 섞어 **전역 순서 번호 1~7**을 매겨요.
- `write_seq`는 계속 늘어나는 64비트 정수이고, 실제 칸은 `& mask`로 계산해요. 순서 번호가 줄어들지 않으니 "몇 번까지 처리했나"를 그대로 복구 지점으로 쓸 수 있어요.

> 💡 이 파이썬 코드는 스레드 하나로 흉내만 낸 거예요. 진짜 락 프리 구현은 `write_seq`를 올리기 **전에** 칸에 쓴 내용이 다른 코어에 보이도록 **메모리 배리어**(Java `volatile`/`VarHandle`의 release-acquire, C++ `std::atomic`)를 써야 해요. 순서 번호 변수는 앞뒤로 패딩해서 다른 변수와 같은 캐시 라인에 두지 않아요.

(출처: [LMAX Disruptor 기술 논문](https://lmax-exchange.github.io/disruptor/disruptor.html), [Disruptor 사용자 가이드](https://lmax-exchange.github.io/disruptor/user-guide/index.html))

---

## 7. 이벤트 소싱으로 매칭 엔진을 어떻게 복구하나요? 스냅숏과 결정론적 재생은 어떻게 함께 쓰나요?

이벤트 소싱의 개념, hot-warm 구조, 결정론은 notes에 있어요. (→ [notes.md 「이벤트 소싱」](notes.md#이벤트-소싱-event-sourcing), [「고가용성」](notes.md#고가용성-high-availability), [「결정론」](notes.md#결정론-determinism)) 이벤트 저장소·상태 기계·스냅숏의 일반 구조는 27장에서 다뤘어요. (→ [27장 「고성능 이벤트 소싱」](../Ch27/notes.md#고성능-이벤트-소싱-high-performance-event-sourcing))

**복구 절차**
1. 가장 최근 **스냅숏**을 불러와요. 스냅숏에는 주문서 전체와 "몇 번 이벤트까지 반영했는지"(`next_seq`)가 들어 있어요.
2. 이벤트 저장소에서 **그다음 번호부터** 끝까지 재생해요.
3. 재생 중에는 체결을 **다시 발행하지 않아요.** 이미 나간 결과니까요. 출력에도 순서 번호가 있어서 "어디까지 내보냈나"를 비교해 중복을 막아요.
4. 마지막 이벤트까지 따라잡으면 새 입력을 받기 시작해요.

LMAX는 이 방식을 이렇게 써요: **매일 밤** 거래가 적을 때 스냅숏을 뜨고, JVM 재시작 → 스냅숏 로드 → 그날 저널 재생까지 **1분이 안 걸린다**고 해요.

```python
import copy, hashlib, json
from collections import deque

class Engine:
    """아주 작은 매칭 엔진. 상태는 오직 '입력 이벤트 순서'로만 정해져요."""
    def __init__(self):
        self.book = {"buy": {}, "sell": {}}   # 가격 -> deque[(주문ID, 수량)]
        self.next_seq = 1
        self.out = []                          # 출력 이벤트(체결)
    def apply(self, ev):
        seq, kind, oid, side, price, qty = ev
        if seq < self.next_seq: return "중복 무시"
        if seq > self.next_seq: raise RuntimeError(f"순서 누락: {self.next_seq} 기대, {seq} 받음")
        self.next_seq += 1
        if kind == "CANCEL":
            for lv in self.book[side].values():
                for o in list(lv):
                    if o[0] == oid: lv.remove(o)
            return "ok"
        opp = "sell" if side == "buy" else "buy"
        while qty:
            ps = [p for p, lv in self.book[opp].items() if lv]
            if not ps: break
            bp = min(ps) if side == "buy" else max(ps)
            if (side == "buy" and bp > price) or (side == "sell" and bp < price): break
            moid, mq = self.book[opp][bp][0]
            n = min(qty, mq); qty -= n
            self.out.append((oid, moid, bp, n))
            if n == mq: self.book[opp][bp].popleft()
            else: self.book[opp][bp][0] = (moid, mq - n)
        if qty:
            self.book[side].setdefault(price, deque()).append((oid, qty))
        return "ok"
    def digest(self):                          # 상태 비교용 해시 (정렬해서 직렬화)
        state = {s: {p: list(lv) for p, lv in sorted(b.items()) if lv} for s, b in self.book.items()}
        return hashlib.sha256(json.dumps([state, self.next_seq]).encode()).hexdigest()[:12]

log = [  # 시퀀서가 순서를 매긴 입력 이벤트 = 이벤트 저장소
    (1, "NEW", "a", "sell", 101, 50), (2, "NEW", "b", "sell", 100, 30),
    (3, "NEW", "c", "buy", 99, 40),   (4, "NEW", "d", "buy", 101, 60),
    (5, "CANCEL", "c", "buy", 0, 0),  (6, "NEW", "e", "sell", 98, 25),
    (7, "NEW", "f", "buy", 102, 10),
]

hot, warm = Engine(), Engine()
snapshot = None
for ev in log:
    hot.apply(ev); warm.apply(ev)          # warm도 같은 입력을 처리 (출력은 발행 안 함)
    if ev[0] == 4:
        snapshot = copy.deepcopy(hot)      # 4번까지 반영한 스냅숏

print("hot  체결:", hot.out)
print("hot  상태:", hot.digest(), "| warm 상태:", warm.digest())

full = Engine()                            # 처음부터 전부 재생
for ev in log: full.apply(ev)
fast = copy.deepcopy(snapshot)             # 스냅숏 + 5번부터만 재생
for ev in log[snapshot.next_seq - 1:]: fast.apply(ev)
print("전체 재생:", full.digest(), "| 스냅숏+나머지 재생:", fast.digest(), "| 체결 동일:", full.out == fast.out == hot.out)

print("6번 재전송 ->", full.apply(log[5]))
try:
    Engine().apply(log[1])                 # 1번 없이 2번부터 받으면
except RuntimeError as e:
    print("새 엔진에 2번부터 ->", e)
```

실행 결과:
```
hot  체결: [('d', 'b', 100, 30), ('d', 'a', 101, 30), ('f', 'e', 98, 10)]
hot  상태: 200424470790 | warm 상태: 200424470790
전체 재생: 200424470790 | 스냅숏+나머지 재생: 200424470790 | 체결 동일: True
6번 재전송 -> 중복 무시
새 엔진에 2번부터 -> 순서 누락: 1 기대, 2 받음
```

- **hot과 warm**: 같은 입력을 같은 순서로 처리했더니 상태 해시가 같아요. warm은 출력만 안 할 뿐 언제든 넘겨받을 수 있어요.
- **스냅숏 + 나머지 재생 = 처음부터 재생**: 해시와 체결 목록이 모두 같아요. 이벤트가 수십억 개여도 스냅숏 뒤 부분만 재생하면 돼요.
- **중복과 누락**: 이미 처리한 6번이 다시 오면 무시하고, 1번 없이 2번이 오면 처리를 멈춰요. notes의 `OUT_OF_ORDER` 검사가 이 역할이에요.

**스냅숏을 언제 뜨나요?**
- 스냅숏을 뜨는 동안 엔진이 멈추면 안 돼요. 그래서 **warm 인스턴스나 별도 재생 프로세스**에서 떠요. 어차피 같은 상태니까요.
- 스냅숏에는 반드시 **어느 이벤트까지 반영했는지**를 같이 저장해요. 이게 없으면 재생 시작점을 모르거나 이벤트를 두 번 적용해요.
- 스냅숏이 맞는지 검증하려면 위처럼 **상태 해시**를 주기적으로 기록해 두고, 재생 결과와 비교해요.

(출처: [Martin Fowler, "The LMAX Architecture"](https://martinfowler.com/articles/lmax.html))

---

## 8. 결정론을 깨뜨리는 요인은 무엇이고, 어떻게 막나요?

"순서만 같으면 결과가 같다"는 기능적 결정론과 지연 시간 결정론의 구분은 notes에 있어요. (→ [notes.md 「결정론」](notes.md#결정론-determinism)) 27장도 상태 기계는 외부 I/O나 난수에 의존하면 안 된다고 했어요. (→ [27장 「이벤트 소싱」](../Ch27/notes.md#이벤트-소싱-event-sourcing))

하지만 "단일 스레드 + 같은 입력 순서"만으로는 부족해요. 코드 **안에서** 결과가 달라질 수 있는 곳이 있어요.

| 요인 | 무엇이 문제인가요 | 막는 법 |
|---|---|---|
| **현재 시각 읽기** | 재생할 때는 시각이 달라요. "09:00이 지나면 연속 매매로"를 엔진이 시계로 판단하면 재생 결과가 달라져요 | 시각은 **시퀀서가 이벤트에 찍은 타임스탬프**만 써요. 장 상태 전환, 서킷브레이커 해제 같은 시간 이벤트도 **제어 이벤트로 로그에** 넣어요 |
| **부동소수점** | 계산 순서에 따라 결과가 달라요 (아래 예). CPU·컴파일러 옵션에 따라 미세하게 다를 수도 있어요 | 가격·수량은 **정수 틱**으로 |
| **해시 순회 순서** | 해시맵을 순회해서 처리 순서를 정하면 구현이나 실행마다 순서가 달라질 수 있어요. 파이썬은 문자열 해시가 프로세스마다 무작위라서 문자열 `set`의 순회 순서가 실행마다 달라져요 | 순서가 결과에 영향을 주는 곳은 **정렬된 구조**나 접수 순서로 |
| **난수** | 무작위 배분, 단일가 마감 시각 무작위화(→ 4번) | 난수 값 자체를 **이벤트로 기록**하거나, 로그에 있는 시드로 생성 |
| **외부 조회** | 처리 중에 DB나 설정 파일을 읽으면 재생 시점의 값이 달라요 | 참조 데이터 변경(종목 추가, 위험 한도 변경)도 **이벤트로** 넣어요 |
| **코드 버전** | 버그를 고친 새 버전으로 옛 로그를 재생하면 결과가 달라요 | 스냅숏·로그에 **버전**을 기록하고, 재생은 같은 버전으로. 버전 교체는 스냅숏 경계에서 |
| **멀티스레드** | 스레드 실행 순서는 매번 달라요 | 상태 변경은 단일 스레드에서만 (→ 5번) |
| **초기화 안 된 메모리** (C/C++) | 쓰레기 값이 결과에 섞여요 | 정적 분석, 메모리 검사 도구 |

부동소수점이 왜 위험한지 바로 보여요.

```python
a, b, c = 0.1, 0.2, 0.3
print("부동소수점:", (a + b) + c == a + (b + c), (a + b) + c, a + (b + c))
ticks = [10, 20, 30]                        # 같은 값을 정수 틱(0.01 단위)으로 표현
print("정수 틱  :", (ticks[0] + ticks[1]) + ticks[2] == ticks[0] + (ticks[1] + ticks[2]))
```

실행 결과:
```
부동소수점: False 0.6000000000000001 0.6
정수 틱  : True
```

같은 세 수를 더했는데 **묶는 순서**에 따라 결과가 달라요. 체결 금액을 쌓는 순서가 재생 때 조금만 달라도 잔액이 어긋날 수 있어요. 정수는 그런 일이 없어요. notes의 API 검토에서 가격을 Long으로 통일하자고 한 이유도 이거예요. (→ [notes.md 「API 설계」](notes.md#api-설계-api-design))

> 💡 결정론이 깨졌는지 알아채는 방법은 7번처럼 **hot과 warm의 상태 해시를 주기적으로 비교**하는 거예요. 다르면 warm은 이미 믿을 수 없는 대기 인스턴스라서, 장애 조치 대상에서 빼고 경보를 내야 해요.

---

## 9. hot-warm 장애 조치와 Raft는 어떻게 다른가요? 매칭 엔진에 Raft를 쓰면 지연은 얼마나 늘어나나요?

hot-warm 구조, 하트비트, Raft 리더 선출과 임기, RTO/RPO는 notes에 있어요. (→ [notes.md 「고가용성」](notes.md#고가용성-high-availability), [「장애 내성」](notes.md#장애-내성-fault-tolerance)) Raft의 과반수 원리와 2f+1 구성은 27장에 있어요. (→ [27장 「신뢰성 있는 고성능 이벤트 소싱」](../Ch27/notes.md#신뢰성-있는-고성능-이벤트-소싱-reliable-high-performance-event-sourcing))

**둘이 푸는 문제가 달라요**

| | hot-warm (notes의 고가용성 절) | Raft (notes의 장애 내성 절) |
|---|---|---|
| **복제하는 것** | 입력 이벤트를 warm에 흘려 보내 같은 상태를 유지 | 입력 이벤트 **로그 자체**를 과반수 노드에 복제 |
| **"커밋"의 의미** | 별도 정의 없음. warm이 받기 전에 hot이 죽으면 그 이벤트는 사라질 수 있어요 | **과반수가 저장해야 커밋.** 커밋된 이벤트는 소수 노드가 죽어도 남아요 |
| **누가 리더인지** | 하트비트가 끊기면 warm이 넘겨받아요. 네트워크만 끊긴 경우 **둘 다 hot이라고 믿는(split brain)** 위험이 있어요 | 임기(term)와 과반수 투표로 **리더는 항상 하나** |
| **장애 견딤** | 보통 1대 | 2f+1대 중 f대 |
| **추가 지연** | 거의 없음 (비동기로 흘려 보냄) | 과반수 응답을 기다리는 왕복 1회 + 저장 |

즉 hot-warm은 **빠른 넘겨받기**를, Raft는 **유실 없는 로그와 단일 리더 보장**을 줘요. 둘은 함께 써요. Raft로 입력 로그를 복제하고, 팔로워 노드에서 매칭 엔진이 그 로그를 재생하면 그게 곧 warm 인스턴스예요.

**지연은 얼마나 늘어나나요?**
- Raft에서 리더는 로그 항목을 팔로워들에게 보내고, **과반수가 저장했다고 응답해야** 그 항목을 커밋해요. Raft 논문은 노드가 RPC에 응답하기 **전에** 로그를 안정 저장소에 기록하라고 해요.
- 그래서 추가 지연은 대략 **"가장 빠른 과반수 팔로워까지 네트워크 왕복 1회 + 저장 시간"**이에요. 팔로워들에게는 동시에 보내니까 노드가 5대여도 왕복은 한 번이에요.
- 같은 데이터센터 안이면 이 왕복은 마이크로초 단위까지 줄일 수 있어요. 예를 들어 Raft 기반 클러스터 프레임워크인 **Aeron Cluster**에 대해, 이를 쓰는 업체(Adaptive)가 발표에서 초당 50만 메시지에서 **p99 40μs**를 보고했어요. 업체가 직접 발표한 벤치마크라 참고치로만 봐요.
- 도시 간 복제는 빛의 속도 때문에 **밀리초**가 걸려요. 그래서 보통 **같은 데이터센터 안 노드끼리 과반수**를 이루고, 다른 도시(DR)는 비동기로 따라오게 해요. 이 경우 DR로 넘어가면 마지막 몇 개의 이벤트를 잃을 수 있어요(RPO > 0). notes의 "데이터 손실은 용납되지 않는다"와 지연 사이의 트레이드오프예요.

**출력은 언제 내보내나요?** 엔진이 입력을 처리하는 것과 체결을 **밖으로 알리는 것**을 나눠서 생각해요.
- 안전한 방법: 입력이 **커밋된 뒤에** 처리하고 체결을 보내요.
- 빠른 방법: 커밋을 기다리며 미리 처리해 두고, **체결 통지만 커밋 뒤에** 내보내요. 리더가 바뀌어 커밋되지 않은 입력이 사라지면 미리 계산한 결과도 버려요. 아직 밖에 알리지 않았으니 문제없어요.

> 💡 **LMAX는 Raft를 쓰지 않았어요.** Fowler의 글에 따르면 입력 Disruptor가 이벤트를 **저널(파일)에 기록하고 IP 멀티캐스트로 다른 노드에 복제**한 뒤에 비즈니스 로직이 처리해요. 주 데이터센터에 두 대, DR 사이트에 한 대가 모두 입력을 처리해요. Raft는 사이트(원서)가 제안한 방법 중 하나이고, 핵심은 어떤 방식이든 "결과를 알리기 전에 입력이 충분히 복제됐는가"예요. 메시지 큐에서 같은 문제를 ISR과 `acks`로 다룬 내용은 19장에 있어요. (→ [19장 「동기화된 사본」](../Ch19/notes.md#동기화된-사본-in-sync-replicas-isr))

(출처: [Raft 논문 (Ongaro & Ousterhout)](https://raft.github.io/raft.pdf), [Aeron 위키: Cluster Tutorial](https://github.com/real-logic/aeron/wiki/Cluster-Tutorial), [Antithesis BugBash: "Fast and fault-tolerant: pick two"](https://antithesis.com/bugbash/talks/fast-and-fault-tolerant/), [Martin Fowler, "The LMAX Architecture"](https://martinfowler.com/articles/lmax.html))

---

## 10. 마이크로초 단위 지연을 위해 실제로 어떤 기법을 쓰나요? (커널 우회, CPU 격리, 바쁜 대기, GC 회피 등)

서버 한 대 통합, mmap(`/dev/shm`), CPU 고정, `isolcpus`·바쁜 대기, GC 회피는 notes에 짧게 있어요. (→ [notes.md 「성능」](notes.md#성능-performance), [「결정론」](notes.md#결정론-determinism))

마이크로초 단위에서는 **"평균"보다 "가끔 튀는 것"**이 문제예요. 아래 기법들은 대부분 **튀는 원인을 하나씩 없애는** 거예요.

| 영역 | 기법 | 없애는 것 |
|---|---|---|
| **네트워크** | **커널 우회(kernel bypass)**: DPDK 같은 사용자 공간 드라이버가 NIC를 **인터럽트 없이 폴링** | 시스템 콜, 인터럽트, 커널 네트워크 스택, 데이터 복사 |
| | **FPGA**: 패킷 처리나 시세 생성을 하드웨어 회로로 | 소프트웨어 처리 시간 자체 |
| **CPU** | **CPU 격리**: 리눅스 `isolcpus`, `nohz_full`로 그 코어에 다른 작업과 타이머 틱이 오지 않게 | 컨텍스트 스위치, 스케줄러 개입 |
| | **인터럽트 친화도(IRQ affinity)**: 장치 인터럽트를 다른 코어로 | 핵심 코어의 인터럽트 |
| | **바쁜 대기(busy-spin)**: 잠들지 않고 계속 확인 | 깨어나는 데 걸리는 시간 |
| | **NUMA 배치**: 스레드·메모리·NIC를 같은 CPU 소켓에 | 소켓 간 메모리 접근 |
| **메모리** | **미리 할당 + 재사용**(객체 풀, 링 버퍼) | GC 정지, `malloc` 지연 |
| | **큰 페이지(huge pages)** | TLB 미스 |
| | **캐시 라인 정렬·패딩** | 거짓 공유 (→ 6번) |
| **런타임** | GC 없는 언어(C++, Rust), 또는 Java에서 할당 없는 코딩 + 저지연 GC | GC 정지 |
| | 시작 직후 **워밍업**(JIT 컴파일 유도) | 첫 요청들의 느린 실행 |
| **I/O** | 핵심 경로에서 로깅·디스크 쓰기 제거, 로그는 링 버퍼로 다른 스레드에 넘김 | 디스크 지연 |

**바쁜 대기의 비용:** Disruptor 사용자 가이드는 대기 전략을 네 가지로 나눠요. 기본값인 `BlockingWaitStrategy`(락 + 조건 변수)는 가장 느리지만 CPU를 가장 아껴요. 가장 빠른 `BusySpinWaitStrategy`는 **처리 스레드 수가 물리 코어 수보다 적고 하이퍼스레딩을 끈** 환경에서만 쓰라고 해요. 코어 하나를 100% 태우는 대가로 지연을 사는 거예요.

**실제 예:** 나스닥 TotalView-ITCH는 일반 소프트웨어 피드 말고 **FPGA 버전**도 있어요. 카터렛(뉴저지) 데이터센터에서 MoldUDP64로만 보내고, 대역폭을 조절하지 않기 때문에 10Gb나 40Gb 회선을 요구해요. 메시지 내용과 순서는 소프트웨어 버전과 같다고 보장해요.

> 💡 이 기법들은 **측정이 먼저**예요. p99, p99.9를 히스토그램으로 계속 보면서 무엇이 꼬리를 만드는지 찾아요(notes의 지연 시간 결정론). 원인 없이 다 적용하면 운영만 어려워져요. Fowler 글의 LMAX 사례처럼, 코드를 다듬는 것만으로 처리량이 10배 오르기도 해요. (→ 5번)

(출처: [DPDK Programmer's Guide: Overview](https://doc.dpdk.org/guides/prog_guide/overview.html), [Linux 커널 문서: NO_HZ](https://docs.kernel.org/timers/no_hz.html), [Disruptor 사용자 가이드](https://lmax-exchange.github.io/disruptor/user-guide/index.html), [Nasdaq TotalView-ITCH 5.0 규격](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHspecification.pdf))

---

## 11. 시세 피드는 L3 데이터를 어떤 메시지로 보내고, 받는 쪽은 주문서를 어떻게 다시 만드나요? 패킷이 빠지면 어떻게 하나요?

L1/L2/L3의 차이, MBP/MBO 용어, 신뢰성 있는 UDP 멀티캐스트와 MoldUDP64 재전송, A/B 중복 피드는 notes에 있어요. (→ [notes.md 「비즈니스 기초 지식」](notes.md#비즈니스-기초-지식-business-knowledge-101), [「시장 데이터의 공정한 배포와 멀티캐스트」](notes.md#시장-데이터의-공정한-배포와-멀티캐스트-distribution-fairness-of-market-data-and-multicast))

**L3 피드는 주문서 "상태"가 아니라 "변경"을 보내요.** 나스닥 TotalView-ITCH 5.0의 주문 관련 메시지는 이래요.

| 유형 | 메시지 | 받는 쪽이 할 일 |
|---|---|---|
| `A` / `F` | Add Order (`F`는 회원사 ID 포함) | 주문 참조 번호로 새 주문 등록, 해당 가격 단계에 수량 더하기 |
| `E` | Order Executed | 그 주문 수량에서 체결 수량 빼기. 여러 번 나눠 체결되면 여러 번 와요 |
| `C` | Order Executed with Price | 주문 가격과 다른 가격에 체결된 경우 |
| `X` | Order Cancel | 일부 취소. 줄어든 수량만큼 빼기 |
| `D` | Order Delete | 주문 전체 제거 |
| `U` | Order Replace | 옛 주문 삭제 + 새 참조 번호로 추가 |
| `P` | Trade | 보이지 않는 주문의 체결. 주문서는 안 바뀌어요 |

규격의 다른 특징도 이 장과 이어져요.
- 메시지는 모두 **순서가 매겨져** 있고, 순서·전달 보장은 아래 계층(SoupBinTCP 또는 **MoldUDP64**)이 맡아요.
- 타임스탬프는 **자정 이후 나노초**예요.
- 가격은 **소수점 자릿수가 정해진 정수**예요(예: `Price(4)`는 소수 넷째 자리까지).
- 종목은 문자열 대신 **Stock Locate**라는 작은 정수로 표시해요. 규격은 이걸 **배열 인덱스로 바로 쓰라고** 만든 거라고 설명해요. 날마다 새로 매겨지니 하루 단위로만 써야 해요.

**받는 쪽의 재구성:** 주문 참조 번호 → 주문(L3)을 들고 있으면서, 가격별 합계(L2)와 최우선 호가(L1)를 함께 갱신해요. notes의 주문서 자료구조를 받는 쪽에서도 그대로 쓰는 거예요.

```python
from collections import defaultdict

# ITCH 스타일 L3 메시지: (순서 번호, 유형, 주문 참조 번호, ...)
# A=신규 주문(side, 가격, 수량)  E=체결(수량)  X=일부 취소(수량)  D=삭제
feed = [
    (1, "A", 101, "S", 10010, 200), (2, "A", 102, "S", 10010, 400),
    (3, "A", 103, "B", 10008, 2000), (4, "A", 104, "S", 10011, 900),
    (5, "E", 101, 200), (6, "X", 102, 150), (7, "D", 103), (8, "A", 105, "B", 10009, 300),
]

class BookBuilder:
    def __init__(self):
        self.orders = {}                                   # L3: 주문별
        self.levels = {"B": defaultdict(int), "S": defaultdict(int)}   # L2: 가격별 합계
        self.expected = 1
    def on_message(self, msg):
        seq = msg[0]
        if seq != self.expected:
            gap = list(range(self.expected, seq))
            return f"순서 {gap} 빠짐 -> 재전송 서버에 요청"
        self.expected += 1
        kind, ref = msg[1], msg[2]
        if kind == "A":
            side, price, qty = msg[3:]
            self.orders[ref] = [side, price, qty]
            self.levels[side][price] += qty
        else:
            side, price, qty = self.orders[ref]
            n = qty if kind == "D" else msg[3]             # E, X는 줄어든 수량을 알려 줌
            self.orders[ref][2] -= n
            self.levels[side][price] -= n
            if self.orders[ref][2] == 0: del self.orders[ref]
            if self.levels[side][price] == 0: del self.levels[side][price]
        return "ok"
    def l1(self):
        b, s = self.levels["B"], self.levels["S"]
        bb, ba = max(b, default=None), min(s, default=None)
        return f"best bid {bb}({b.get(bb)}) / best ask {ba}({s.get(ba)})"

r = BookBuilder()
lost = {6}                                                 # 6번 패킷이 UDP에서 유실됐다고 가정
for m in feed:
    if m[0] in lost: continue
    res = r.on_message(m)
    print(f"#{m[0]} {m[1]}: {res}")
    if res != "ok":
        print(f"   재전송 #6 반영: {r.on_message(feed[5])}, 대기 중이던 #{m[0]} 다시 처리: {r.on_message(m)}")
print("L2 매도:", dict(sorted(r.levels['S'].items())), " L2 매수:", dict(sorted(r.levels['B'].items(), reverse=True)))
print("L1:", r.l1())
print("L3 주문 수:", len(r.orders), sorted(r.orders))
```

실행 결과:
```
#1 A: ok
#2 A: ok
#3 A: ok
#4 A: ok
#5 E: ok
#7 D: 순서 [6] 빠짐 -> 재전송 서버에 요청
   재전송 #6 반영: ok, 대기 중이던 #7 다시 처리: ok
#8 A: ok
L2 매도: {10010: 250, 10011: 900}  L2 매수: {10009: 300}
L1: best bid 10009(300) / best ask 10010(250)
L3 주문 수: 3 [102, 104, 105]
```

6번(102번 주문 150주 취소)이 빠지자 7번을 받는 순간 **번호 공백**을 알아채고 멈췄어요. 재전송으로 6번을 채운 뒤 7번을 처리하니 최종 상태가 맞아요. 6번을 건너뛰고 계속 갔다면 100.10 매도 단계가 250주가 아니라 400주로 **영원히 틀린 채** 남아요. 변경만 보내는 피드라서 하나라도 빠지면 이후 상태가 모두 틀려지기 때문이에요.

**중간에 접속하거나 너무 많이 빠졌을 때:** 처음부터 모든 메시지를 재생할 수는 없어요. 그래서 거래소는 **현재 주문서 스냅숏**을 주는 별도 서비스를 둬요. 나스닥은 GLIMPSE라는 서비스로 현재 상태를 받고, 그 뒤 순서 번호부터 실시간 피드를 이어 붙이게 해요. 7번의 "스냅숏 + 이후 이벤트 재생"과 같은 원리예요.

(출처: [Nasdaq TotalView-ITCH 5.0 규격](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHspecification.pdf))

---

## 12. 코로케이션은 공정한가요? 거래소와 규제 기관은 속도 차이를 어떻게 다루나요?

코로케이션의 개념, Cboe의 케이블 길이 균등화, 멀티캐스트로 동시에 보내는 이유는 notes에 있어요. (→ [notes.md 「코로케이션」](notes.md#코로케이션-colocation), [「시장 데이터의 공정한 배포와 멀티캐스트」](notes.md#시장-데이터의-공정한-배포와-멀티캐스트-distribution-fairness-of-market-data-and-multicast))

거래소가 말하는 공정성은 **"모두가 똑같이 빠르다"가 아니라 "같은 서비스를 고르면 같은 조건을 받는다"**에 가까워요. 코로케이션으로 생기는 속도 차이 자체를 없앨 수는 없으니, 차이를 줄이거나 이득을 줄이는 방법을 여러 층에 둬요.

| 층 | 방법 | 예 |
|---|---|---|
| **물리** | 고객 랙까지 케이블 길이를 똑같이 | Cboe (notes) |
| **시세 배포** | 모든 구독자에게 동시에 보내요. 특히 **통합 시세보다 유료 직접 피드에 먼저 보내면 안 돼요** | 아래 NYSE 사례 |
| **의도적 지연** | 모든 주문에 같은 지연을 넣어 속도 경쟁의 이득을 줄여요 | IEX 스피드 범프 |
| **시간 무작위화** | 단일가 매매 마감 시각을 무작위로 정해서 마지막 순간 경쟁을 막아요 | 한국거래소 (→ 4번) |
| **매칭 방식** | 순수한 시간 우선 대신 프로라타 배분 등 | 일부 선물·옵션 시장 (notes 「매칭 알고리즘」 보충) |

**NYSE 사례 (2012):** 미국 Regulation NMS 603(a)는 거래소가 시세를 "공정하고 합리적이며 부당하게 차별하지 않는" 조건으로 배포하라고 해요. SEC는 NYSE가 2008년부터 상당 기간 일부 유료 직접 피드(OpenBook Ultra, PDP Quotes) 고객에게 **통합 시세(consolidated feed, 흔히 SIP라고 불러요)로 보내기 전에** 데이터를 보냈다고 판단했어요. 차이는 수 밀리초에서 수 초였고, 원인은 시스템 구조와 소프트웨어 문제였어요. NYSE는 **500만 달러**를 내고 합의했는데, SEC가 거래소에 금전 제재를 한 첫 사례였어요. 설계 관점에서 보면 **배포 경로마다 지연이 다르다는 것 자체가 규제 문제**가 될 수 있다는 뜻이에요.

**IEX 스피드 범프:** IEX는 주문이 매칭 엔진에 닿기 전에 **350마이크로초** 지연을 넣었어요. 처음에는 약 38마일(61km)의 **코일 모양으로 감은 광섬유**로 이 지연을 만들었어요. 목적은 거래소가 다른 시장의 가격 변화를 먼저 반영할 시간을 벌어서, 더 빠른 참여자가 낡은 호가를 낚아채지 못하게 하는 거예요. 이 방식에는 고빈도 거래 업체들의 반대도 있었어요.

> 💡 "모두에게 똑같이"를 소프트웨어로 보장하기는 생각보다 어려워요. 멀티캐스트라도 스위치 포트마다 몇 나노초씩 다르고, 고객 쪽 처리 속도는 거래소가 통제할 수 없어요. 그래서 거래소의 책임 범위는 보통 **"거래소 경계까지 같은 조건"**이에요.

(출처: [SEC 보도자료 2012-189: NYSE 시장 데이터 배포 제재](https://www.sec.gov/news/press/2012/2012-189.htm), [Wikipedia: IEX](https://en.wikipedia.org/wiki/IEX), [KRX: Periodic call auction](https://global.krx.co.kr/contents/GLB/06/0602/0602020202/GLB0602020202T6.jsp))

---

## 13. FIX 프로토콜은 세션을 어떻게 관리하나요? 순서 번호, 재전송, BodyLength와 CheckSum은 어떻게 동작하나요?

FIX 메시지 읽는 법(주요 태그), FIXT 세션 계층, 내부용 SBE는 notes에 있어요. (→ [notes.md 「비즈니스 기초 지식」](notes.md#비즈니스-기초-지식-business-knowledge-101), [「거래 흐름」의 클라이언트 게이트웨이](notes.md#거래-흐름-trading-flow))

FIX는 두 층으로 나뉘어요. **세션 계층**은 "메시지가 빠짐없이, 순서대로 갔나"를, **애플리케이션 계층**은 "주문을 낸다, 체결됐다"를 다뤄요.

**자주 쓰는 메시지 (`35=` 값)**

| 계층 | MsgType | 뜻 |
|---|---|---|
| 세션 | `A` Logon / `5` Logout | 세션 시작·종료. Logon이 항상 첫 메시지 |
| | `0` Heartbeat / `1` TestRequest | 정해진 간격(`HeartBtInt(108)`) 동안 보낼 게 없으면 Heartbeat. 상대가 조용하면 TestRequest로 살아 있는지 확인 |
| | `2` ResendRequest | "몇 번부터 몇 번까지 다시 보내 줘" |
| | `4` SequenceReset | 재전송할 필요 없는 구간을 건너뛰게 함(GapFill) |
| 애플리케이션 | `D` NewOrderSingle | 신규 주문 |
| | `F` OrderCancelRequest / `G` 정정 요청 | 취소 / 정정 |
| | `8` ExecutionReport | 접수, 체결, 취소 결과 (notes 예시 메시지) |

**순서 번호와 재전송:** 양쪽은 방향마다 `MsgSeqNum(34)`을 1씩 올려요. 받은 번호가 기대보다 **크면** 사이가 빠진 거라 `ResendRequest`를 보내요. 보내는 쪽은 그 구간의 애플리케이션 메시지는 다시 보내고(`PossDupFlag`를 붙여서), Heartbeat 같은 세션 메시지는 다시 보낼 의미가 없으니 `SequenceReset`의 GapFill로 건너뛰게 해요. 받은 번호가 기대보다 **작은데** 재전송 표시(`PossDupFlag`)도 없으면 심각한 오류로 보고, 보통 Logout 후 세션을 끊고 사람이 확인해요. 이 구조는 notes의 시퀀서, 11번의 시세 피드와 같은 원리예요. 번호로 빠짐과 중복을 찾아요.

**BodyLength(9)와 CheckSum(10)**
- `9=`: `9=값<SOH>` **다음 바이트부터** `10=` **직전까지**의 바이트 수예요.
- `10=`: 메시지 처음부터 `10=` 직전(마지막 SOH 포함)까지 **모든 바이트 값의 합을 256으로 나눈 나머지**를, 세 자리(앞을 0으로 채움)로 써요.
- 구분자는 실제로는 `|`가 아니라 **SOH(0x01)** 한 바이트예요. 문서에서는 읽기 쉽게 `|`로 바꿔 써요.

```python
SOH = "\x01"

def checksum(raw):           # 10= 앞까지(마지막 SOH 포함) 모든 바이트 합 % 256, 세 자리
    return f"{sum(raw.encode('ascii')) % 256:03d}"

def build(msg_type, fields, begin="FIX.4.2"):
    body = f"35={msg_type}{SOH}" + "".join(f"{t}={v}{SOH}" for t, v in fields)
    head = f"8={begin}{SOH}9={len(body.encode('ascii'))}{SOH}"   # 9= 다음부터 10= 직전까지 바이트 수
    return head + body + f"10={checksum(head + body)}{SOH}"

def verify(msg):
    body_start = msg.index(SOH, msg.index("9=")) + 1
    cks_start = msg.rindex("10=")
    declared_len = int(msg[msg.index("9=") + 2: body_start - 1])
    return (declared_len, cks_start - body_start), (msg[cks_start + 3:cks_start + 6], checksum(msg[:cks_start]))

# 신규 주문(35=D): MSFT 15주를 15달러 지정가로 매수
order = build("D", [(49, "PERS"), (56, "PHLX"), (34, 2), (52, "20071123-05:30:00.000"),
                    (11, "ORD0001"), (21, 1), (55, "MSFT"), (54, 1), (60, "20071123-05:30:00.000"),
                    (38, 15), (40, 2), (44, 15)])
print(order.replace(SOH, "|"))
print("검증 (선언 길이, 실제 길이), (선언 체크섬, 계산 체크섬):", verify(order))

# notes에 실린 예시 메시지를 SOH로 바꿔서 검증
sample = ("8=FIX.4.2 | 9=176 | 35=8 | 49=PHLX | 56=PERS | 52=20071123-05:30:00.000 | "
          "11=ATOMNOCCC9990900 | 20=3 | 150=E | 39=E | 55=MSFT | 167=CS | 54=1 | 38=15 | 40=2 | "
          "44=15 | 58=PHLX EQUITY TESTING | 59=0 | 47=C | 32=0 | 31=0 | 151=15 | 14=0 | 6=0 | 10=128 |")
sample = sample.replace(" | ", SOH).replace(" |", SOH)
print("notes 예시:", verify(sample))
```

실행 결과:
```
8=FIX.4.2|9=122|35=D|49=PERS|56=PHLX|34=2|52=20071123-05:30:00.000|11=ORD0001|21=1|55=MSFT|54=1|60=20071123-05:30:00.000|38=15|40=2|44=15|10=238|
검증 (선언 길이, 실제 길이), (선언 체크섬, 계산 체크섬): ((122, 122), ('238', '238'))
notes 예시: ((176, 178), ('128', '126'))
```

직접 만든 주문은 선언한 값과 계산한 값이 맞아요. 반면 **notes(사이트)에 실린 예시는 BodyLength가 176이 아니라 178, CheckSum이 128이 아니라 126**으로 계산돼요. 또 모든 FIX 메시지 헤더에 필요한 `MsgSeqNum(34)`도 빠져 있어요. 원래 형식을 보여 주려고 실은 예시라 값까지 맞춘 메시지는 아니라고 보면 돼요. 실제 엔진에 넣으면 거부될 거예요. (notes에도 이 점을 적어 뒀어요.)

> 💡 FIX는 사람이 읽을 수 있는 텍스트라 파싱이 느려요. 그래서 거래소들은 외부 접속에는 FIX를 지원하면서도 저지연 주문용으로 **고유 바이너리 프로토콜**(나스닥 OUCH 등)을 따로 두고, 내부 메시지는 SBE 같은 바이너리 인코딩을 써요. notes의 「API 설계」 검토와 같은 이야기예요.

(출처: [Cboe FIX 규격: Session Protocol – Message Recovery](https://www.cboe.com/document/tech-spec/content/technical-specifications/cboe-titanium-u.s.-options-fix-specification/implementation-issues/common-session-level-issues/financial-information-exchange-protocol--session-protocol--message-recovery), [FIX Trading Community 포럼: Body Length](https://forum.fixtrading.org/t/body-length/4035), [Cboe FIX 규격: Standard Message Trailer (CheckSum)](https://www.cboe.com/document/tech-spec/content/technical-specifications/cboe-titanium-u.s.-equities-fix-specification/fix-messages/standard-message-trailer-message-fields))

---

## 14. 주문 전 위험 점검(pre-trade risk check)은 무엇을 검사하고, 지연을 늘리지 않으려면 어떻게 하나요?

사이트의 위험 점검(하루 100만 주 한도)과 지갑 확인·자금 묶기, 주문 관리자의 위치는 notes에 있어요. (→ [notes.md 「1단계」](notes.md#1단계-문제-이해-및-설계-범위-확정-understand-the-problem-and-establish-design-scope), [「거래 흐름」](notes.md#거래-흐름-trading-flow))

**규제가 요구하는 점검 (미국 SEC Rule 15c3-5, "시장 접근 규칙")**
이 규칙은 거래소에 직접 주문을 보내는 **증권사(broker-dealer)**에 적용돼요. 요구하는 것은 이래요.
- **신용·자본 한도**: 고객별로 미리 정한 신용 한도, 회사 자기매매의 자본 한도를 넘는 주문을 **막아야** 해요.
- **잘못된 주문**: 가격이나 수량 기준을 벗어나거나 **중복으로 보이는** 주문을 막아요("팻 핑거" 방지).
- **규제상 요건**: 거래가 제한된 종목 등 주문 전에 충족해야 하는 규제 요건을 확인해요.
- **주문이 시장에 닿기 전에, 자동으로**: 일단 보내고 나중에 취소하는 방식은 인정되지 않아요.
- 통제는 증권사가 **직접 그리고 단독으로** 관리해야 해요.

**거래소 쪽에서 흔히 하는 점검**

| 점검 | 예 |
|---|---|
| 가격 범위 | 현재가에서 너무 먼 지정가 거부, 상하한가 밖 주문 거부 (→ 15번) |
| 주문 크기 | 주문당 최대 수량·금액 |
| 처리율 | 세션당 초당 메시지 수 (→ [4장 답변](../Ch4/answers.md)) |
| 자전 거래 방지 | 같은 계정의 매수와 매도가 서로 체결되지 않게 |
| 킬 스위치 | 회원사나 계정의 미체결 주문을 한 번에 취소하고 새 주문 차단 |

**지연을 늘리지 않는 방법**
- **원격 호출을 하지 않아요.** 한도와 현재 사용량을 위험 점검 컴포넌트가 **메모리에** 들고 있어요. 점검은 카운터 몇 개를 비교하는 O(1) 연산이 돼요.
- **상태를 이벤트로 갱신해요.** 체결·취소 이벤트를 구독해서 사용량을 바꿔요. notes의 mmap 버스 그림에서 위험 점검과 포지션 관리가 이벤트 저장소에 붙어 있는 이유예요.
- **한도 변경도 이벤트로** 넣어요. 그래야 재생해도 같은 판단이 나와요. (→ 8번)
- **무거운 계산은 핵심 경로 밖에서** 해요. 포트폴리오 전체 위험 같은 건 비동기로 계산하고, 결과를 "이 계정 차단" 같은 이벤트로 넣어요.

**지갑의 자금 묶기(hold) 흐름**

| 이벤트 | 가용 잔액 | 묶인 금액 | 설명 |
|---|---|---|---|
| 처음 | $10,000 | $0 | |
| 매수 100주 × $50 지정가 접수 | $5,000 | $5,000 | 지정가 기준으로 묶어요 |
| 40주가 $49에 체결 | $5,040 | $3,000 | 40주분 묶음 $2,000 중 $1,960은 대금으로 나가고 차액 $40은 돌려받아요. 남은 60주 × $50만 묶여 있어요 |
| 나머지 60주 취소 | $8,040 | $0 | 묶음을 풀어요. $10,000 − $1,960 = $8,040 |

묶을 때는 **지정가 기준**으로 묶고, 더 싸게 체결되면 차액을 돌려줘요. 이렇게 하면 "체결됐는데 돈이 없다"는 상황이 생기지 않아요. 시장가 매수는 가격 상한이 없으니, 거래소나 증권사가 **보호 가격**(예: 현재가 + 일정 비율)을 붙여 그 기준으로 묶는 경우가 많아요.

(출처: [SEC: Rule 15c3-5 FAQ](https://www.sec.gov/files/faq-15c-5-risk-management-controls-bd.htm), [eCFR 17 CFR 240.15c3-5](https://www.ecfr.gov/current/title-17/chapter-II/part-240/subject-group-ECFRc8401dcba174f73/section-240.15c3-5))

---

## 15. 서킷브레이커, 상하한가(LULD), 변동성 완화장치(VI)는 무엇이고, 매칭 엔진에는 어떻게 구현하나요?

사이트에는 이 내용이 없어요. 하지만 실제 거래소의 매칭 엔진에는 반드시 들어가는 기능이에요.

**미국**

| 제도 | 범위 | 기준 | 효과 |
|---|---|---|---|
| **시장 전체 서킷브레이커 (MWCB)** | 시장 전체 | S&P 500이 전일 종가 대비 **7%(1단계), 13%(2단계)** 하락 | 오후 3시 25분 전이면 **15분 정지**. 3시 25분 이후면 정지하지 않음 |
| | | **20%(3단계)** 하락 | 시각과 관계없이 발동, **그날 남은 정규 거래를 중단** |
| **LULD (Limit Up-Limit Down)** | 개별 종목 | 직전 5분 평균 가격 기준 밴드. 1등급(S&P 500, Russell 1000 등) $3 초과 종목은 **±5%**, 2등급은 **±10%**. 장 마감 무렵(3:35~4:00 PM)에는 1등급 종목과 $3 이하 2등급 종목의 밴드가 두 배(2등급 $3 초과 종목은 2020년 개정 뒤 그대로 ±10%) | 호가가 밴드에 닿아 **15초** 안에 벗어나지 못하면 **5분 거래 정지**, 이후 재개 단일가 매매 |

FINRA 안내는 3단계 정지가 "다음 거래일 오전 4시 이후까지"라고 적어요. 오전 4시부터 시작하는 장전 거래까지 고려한 표현이에요.

**한국**

| 제도 | 기준 | 효과 |
|---|---|---|
| **가격제한폭** | 기준가 대비 **±30%** (2015년 6월 15일부터) | 그 밖의 가격으로는 주문 자체를 못 내요 |
| **서킷브레이커** | 코스피가 전일 대비 **8%** 이상 하락한 상태가 1분 지속(1단계), **15%** 이상 + 1단계보다 1%p 추가 하락(2단계) | **20분** 매매 정지 후 **10분** 단일가 매매로 재개 |
| | **20%** 이상 + 2단계보다 1%p 추가 하락(3단계) | 당일 장 종료 |
| **사이드카** | 코스피200 선물이 **5%**(코스닥150 선물은 6%) 이상 변동한 상태가 1분 지속 | **프로그램 매매** 호가 효력을 5분 정지. 하루 한 번, 장 종료 40분 전 이후에는 발동 안 함 |
| **변동성 완화장치 (VI)** | 동적 VI: 직전 체결가 대비 일정 비율(코스피200 종목 3%, 일반 종목 6% 등). 정적 VI: 기준가 대비 10% | 해당 종목을 **2분간 단일가 매매**로 전환 |

**매칭 엔진에 넣는 방법**
1. **종목별 거래 상태 기계**: `연속 매매 ↔ 단일가 접수 ↔ 정지`. 4번의 단일가 매매가 여기서 다시 쓰여요. 서킷브레이커와 VI는 결국 "연속 매매를 멈추고 단일가로 다시 가격을 찾는" 장치예요.
2. **체결 직전 가격 검사**: 2번 코드의 매칭 루프에서 상대 단계 가격이 밴드 밖이면, 그 체결을 하지 **않고** 멈춘 뒤 상태를 바꿔요. 체결을 먼저 하고 나중에 되돌리면 안 돼요(3번의 FOK와 같은 이유).
3. **시장 전체 정지는 제어 이벤트로**: 지수는 여러 종목에서 계산되니 매칭 엔진 밖(또는 별도 컴포넌트)에서 판단하고, "정지" 명령을 **시퀀서를 거쳐** 모든 엔진에 넣어요. 그래야 모든 샤드가 같은 지점에서 멈추고, 재생해도 같은 결과가 나와요. (→ 8번, 17번)
4. **시간 조건**(15초, 2분, 20분)은 엔진이 시계를 읽지 말고 **타이머 이벤트**로 받아요. (→ 8번)
5. **시세로 알리기**: 나스닥 ITCH에도 거래 정지(`H`), 시장 전체 서킷브레이커 단계(`V`)와 상태(`W`), LULD 단일가 범위(`J`) 메시지가 따로 있어요.

(출처: [FINRA: Guardrails for Market Volatility](https://www.finra.org/investors/insights/guardrails-market-volatility), [Cboe: LULD Amendment 18 Update](https://www.cboe.com/document/tech-spec/content/technical-specifications/cboe-limit-updown-faq/luld-amendment-18-update), [KRX: Daily Price Limits](https://global.krx.co.kr/contents/GLB/06/0602/0602010201/GLB0602010201T5.jsp), [뉴시스: VI·사이드카·서킷브레이커 차이 (2026년 7월)](https://www.newsis.com/view/NISX20260724_0003722742), [Nasdaq TotalView-ITCH 5.0 규격](https://www.nasdaqtrader.com/content/technicalsupport/specifications/dataproducts/NQTVITCHspecification.pdf))

---

## 16. 체결 다음에는 무슨 일이 일어나나요? 청산과 결제, T+1과 T+2는 무엇인가요?

notes의 보고 흐름 그림에 "결제·청산(Settlement & Clearing)"이 있지만 설명은 없어요. (→ [notes.md 「보고 흐름」](notes.md#보고-흐름-reporting-flow))

매칭 엔진의 체결은 "거래하기로 **약속**했다"는 뜻이에요. 실제로 돈과 주식이 오가는 건 나중이에요.

| 단계 | 하는 일 | 미국 | 한국 |
|---|---|---|---|
| **체결 (trade)** | 매칭 엔진이 매수·매도를 짝지음 | 각 거래소 | 한국거래소 |
| **청산 (clearing)** | 누가 무엇을 얼마나 주고받을지 확정하고 **상계(netting)** 해요. 중앙청산소(CCP)가 모든 거래의 **상대방이 되어(경개, novation)** 결제를 보증해요 | NSCC (DTCC 자회사) | 한국거래소 (CCP 역할) |
| **결제 (settlement)** | 실제로 주식과 대금을 옮겨요 | DTC (DTCC 자회사) | 한국예탁결제원 |

**상계가 왜 중요한가요?** 증권사 A가 하루 동안 삼성전자를 1,000번 사고 900번 팔았다면, 1,900번 주고받을 필요 없이 **차이만** 주고받으면 돼요. DTCC는 NSCC의 상계가 주고받아야 할 대금 규모를 **평균 98%** 줄인다고 밝혀요. CCP가 상대방이 되니, 거래 상대 증권사가 망해도 결제가 보장돼요.

**T+1, T+2:** 체결일(T)로부터 며칠 뒤에 결제하느냐예요.
- **미국**: SEC가 2023년 2월에 규칙을 바꿔, **2024년 5월 28일**부터 대부분의 증권 거래가 **T+1**로 결제돼요(그전에는 T+2).
- **한국**: 지금은 **T+2**예요. 월요일에 팔면 수요일에 대금을 받아요. 2026년 11월 한국거래소·예탁결제원 등이 **T+1 전환 로드맵 초안**을 발표했고, 목표 시점은 **2028년**이에요. 아직 초안이라 일정은 바뀔 수 있어요.

**결제 주기가 짧을수록** 미결제 상태로 남는 위험(상대방이 망하거나 가격이 급변하는 위험)이 줄고, 그만큼 CCP가 요구하는 증거금도 줄어요. 대신 체결 뒤 확인·배분·외화 환전 같은 후속 업무를 **하루 안에** 끝내야 해서, 특히 시차가 있는 외국인 투자자의 업무 자동화가 필요해요.

**설계 관점에서:** 이 단계는 모두 notes의 **보고 흐름** 쪽이에요. 핵심 경로가 아니니 마이크로초가 아니라 **정확성**이 중요해요. 체결 이벤트를 하나도 빠짐없이, 두 번 세지 않고 넘겨야 하니, 이벤트 저장소의 순서 번호로 "어디까지 넘겼나"를 관리해요. 27장의 대사(reconciliation)와 같은 문제예요. (→ [27장 「1단계」](../Ch27/notes.md#1단계-문제-이해-및-설계-범위-확정-understand-the-problem-and-establish-design-scope))

(출처: [SEC 보도자료 2023-29: T+1 결제 주기](https://www.sec.gov/newsroom/press-releases/2023-29), [DTCC: NSCC](https://www.dtcc.com/about/businesses-and-subsidiaries/nscc), [KRX: Clearing Division](https://global.krx.co.kr/contents/GLB/01/0103/0103020700/GLB0103020700.jsp), [Clearstream: South Korea 결제 정보](https://www.clearstream.com/clearstream-en/res-library/market-coverage/settlement-process-south-korea-1283572), [서울신문: 결제주기 단축 로드맵 (2026년 11월)](https://m.seoul.co.kr/news/economy/2026/11/02/20261102500159))

---

## 17. 사이트의 규모 추정을 다시 계산하면 서버 한 대로 충분한가요? 더 커지면 어떻게 샤딩하나요?

사이트의 규모 추정(QPS 43,000, 최대 215,000)과 "모든 걸 서버 한 대에"가 과장이라는 검토는 notes에 있어요. (→ [notes.md 「개략적인 규모 추정」](notes.md#개략적인-규모-추정-back-of-the-envelope-estimation), [「3단계: 상세 설계」](notes.md#3단계-상세-설계-design-deep-dive))

사이트의 숫자에 몇 가지 가정을 더해서 계산해 봐요. 이벤트 크기와 살아 있는 주문 수는 **설명을 위해 정한 가정**이에요.

```python
orders_per_day = 1_000_000_000
session_sec = 6.5 * 3600
avg_qps = orders_per_day / session_sec
peak_qps = 5 * avg_qps
print(f"평균 {avg_qps:,.0f} QPS, 최대 {peak_qps:,.0f} QPS")
print(f"최대 부하에서 주문 1건당 시간 예산(단일 스레드): {1e6 / peak_qps:.2f} μs")

# 이벤트 저장소 크기: 주문 1건이 만드는 이벤트(신규 + 체결/취소 등)를 평균 2개, 이벤트당 64바이트로 가정
events_per_order, event_bytes = 2, 64
daily_log = orders_per_day * events_per_order * event_bytes
print(f"하루 이벤트 로그: {daily_log / 1e9:.0f} GB, 최대 부하 시 쓰기 대역폭: {peak_qps * events_per_order * event_bytes / 1e6:.1f} MB/s")

# 주문서 메모리: 동시에 살아 있는 주문이 종목당 10만 건, 주문 객체 128바이트라고 가정
symbols, live_per_symbol, order_obj = 100, 100_000, 128
print(f"주문서 메모리: {symbols * live_per_symbol * order_obj / 1e9:.2f} GB")

# 종목 하나에 거래가 몰리는 경우: 상위 1개 종목이 전체의 20%
print(f"상위 종목 1개(20%)의 최대 QPS: {peak_qps * 0.2:,.0f}")
```

실행 결과:
```
평균 42,735 QPS, 최대 213,675 QPS
최대 부하에서 주문 1건당 시간 예산(단일 스레드): 4.68 μs
하루 이벤트 로그: 128 GB, 최대 부하 시 쓰기 대역폭: 27.4 MB/s
주문서 메모리: 1.28 GB
상위 종목 1개(20%)의 최대 QPS: 42,735
```

**결과 읽기**
- **CPU**: 최대 부하에서 주문 하나에 **4.7μs**를 쓸 수 있어요. LMAX가 스레드 하나로 초당 600만 건, 즉 건당 약 0.17μs를 처리했으니 **수십 배 여유**가 있어요. (→ 5번) 사이트의 최대 QPS 215,000은 43,000을 5배 한 반올림 값이고, 정확히 계산하면 213,675예요.
- **메모리**: 주문서는 1GB 남짓이라 문제없어요.
- **이벤트 로그**: 하루 128GB, 초당 27MB 정도라 `/dev/shm`(메모리)에 하루치를 담을 수 있어요. 다만 notes 검토대로 재부팅하면 사라지니 **복제와 장 마감 후 영구 저장**이 필요해요. (→ [notes.md 「성능」](notes.md#성능-performance))
- **결론**: 이 규모라면 핵심 경로는 **서버 한 대(+ 대기 복제본)**로 충분해요. 병목은 CPU보다 **지연의 꼬리**와 **장애 대비**예요.

**더 커지면: 종목으로 샤딩해요**
- 종목끼리는 주문서를 공유하지 않으니 **종목이 자연스러운 샤딩 키**예요. 샤드마다 시퀀서, 매칭 엔진, 이벤트 저장소, hot-warm 쌍을 따로 둬요.
- **실제 예**: Cboe 미국 주식 거래소의 시세 피드는 종목을 여러 **유닛(unit)**으로 나누고, **유닛마다 순서 번호를 따로** 매겨요. BZX 상장 종목의 유닛 배정은 고정이 아니라 **날마다 바뀔 수 있어서** 매일 매핑을 내려받게 해요. 순서 번호가 전체가 아니라 샤드 단위라는 점이 핵심이에요.

**샤딩하면 생기는 문제**

| 문제 | 설명 | 대응 |
|---|---|---|
| **핫 종목** | 거래가 한두 종목에 몰리면 그 샤드만 바빠요. 한 종목은 더 쪼갤 수 없어요 | 종목 배정을 거래량 기준으로 조정 (Cboe처럼 매일 배정). 한 종목의 상한이 곧 엔진 한 개의 상한이라 단일 스레드 성능이 여전히 중요해요 |
| **샤드 간 순서** | 종목 A와 B의 이벤트 사이에는 전역 순서가 없어요 | 대부분 필요 없어요. 시장 전체 정지처럼 꼭 필요한 건 제어 이벤트를 모든 샤드에 넣어요 (→ 15번) |
| **계정 단위 위험 점검** | 한 사용자가 여러 종목을 거래하면 한도가 여러 샤드에 걸쳐요 | 위험 점검과 지갑을 **계정 기준**으로 매칭 엔진 앞에 따로 두고, 체결 이벤트로 갱신 (→ 14번) |
| **시세·보고 통합** | 소비자는 여러 샤드의 스트림을 받아요 | 샤드별 순서 번호로 각각 공백 검사 (→ 11번) |

27장도 "Raft 그룹 하나의 용량에는 한계가 있어 결국 샤딩한다"는 같은 결론이에요. 다만 지갑은 계정 간 이체 때문에 분산 트랜잭션이 필요했지만, 거래소의 매칭은 **종목 안에서 끝나서** 샤드 간 트랜잭션이 필요 없어요. 계정 잔액 쪽이 지갑과 같은 문제를 가져요. (→ [27장 「분산 이벤트 소싱」](../Ch27/notes.md#분산-이벤트-소싱-distributed-event-sourcing))

(출처: [Cboe Titanium U.S. Equities/Options Multicast PITCH 규격](https://cdn.cboe.com/resources/techspec/technical-specifications-cboe-titanium-u-s-equitiesoptions-multicast-pitch-specification.pdf), [Martin Fowler, "The LMAX Architecture"](https://martinfowler.com/articles/lmax.html))
