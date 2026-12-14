# Chapter 6 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 안정 해시: [5장 답변](../Ch5/answers.md)

---

## 1. CAP 정리는 정확히 무엇을 말하나요? "셋 중 둘만 고른다"는 설명은 왜 오해인가요?

세 속성의 뜻과 "셋 중 둘"이 단순화된 표현이라는 점은 notes에 있어요. (→ [notes.md 「CAP 정리」](notes.md#cap-정리-cap-theorem))

여기서는 **증명이 실제로 말하는 범위**를 정리해요.

**원래 정리 (Gilbert & Lynch, 2002):** Brewer가 2000년에 추측으로 던진 내용을 Gilbert와 Lynch가 증명했어요. 정의가 생각보다 **아주 좁아요.**

| 속성 | 증명에서의 정의 | 흔한 오해 |
|---|---|---|
| **C** | **원자적(atomic) = 선형성(linearizable)** 일관성. 모든 연산이 마치 서버 한 대에서 순서대로 실행된 것처럼 보여야 해요. | "데이터가 대충 맞으면 일관성" → 아니에요. ACID의 C와도 달라요. |
| **A** | **장애가 나지 않은 노드가 받은 모든 요청**은 (언젠가) 응답을 받아야 해요. | "99.99% 가동률" → 아니에요. 응답 시간 제한도 없고, **모든** 살아 있는 노드가 응답해야 해요. |
| **P** | 네트워크가 메시지를 **지연시키거나 잃어버릴 수 있어요.** | "P를 고른다" → P는 고르는 게 아니라 **네트워크의 성질**이에요. |

**증명이 말하는 것:** "메시지가 사라질 수 있는 네트워크에서는 **선형성 + 모든 요청에 응답**을 동시에 보장할 수 없다." 그래서 분할이 **일어난 동안** C와 A 중 하나를 포기해야 해요.

**"셋 중 둘"이 오해인 이유**
- **P는 선택지가 아니에요.** 네트워크는 언제든 끊길 수 있으니, 실제 선택은 "분할이 나면 C와 A 중 무엇을 포기할까"예요. "CA 시스템"은 "분할이 나면 어떻게 될지 정하지 않은 시스템"이라는 뜻에 가까워요.
- **분할이 없을 때는 둘 다 가질 수 있어요.** Brewer는 2012년 글에서 "분할은 드물기 때문에 대부분의 시간에는 완벽한 C와 A를 허용해야 한다"고 했어요.
- **선택은 시스템 전체가 아니라 연산 단위로 해도 돼요.** Brewer는 "C와 A 사이의 선택은 같은 시스템 안에서도 아주 세밀한 단위로 여러 번 일어날 수 있다"고 했어요. (→ 3번)
- **CAP는 지연(latency)을 말하지 않아요.** 2분 뒤에 오는 응답도 CAP의 A로는 "가용"이에요. 이 빈틈을 메우려고 나온 게 PACELC예요. (→ 2번)

(출처: [Gilbert & Lynch 2002 논문](https://www.comp.nus.edu.sg/~gilbert/pubs/BrewersConjecture-SigAct.pdf), [Brewer, "CAP Twelve Years Later"](https://www.infoq.com/articles/cap-twelve-years-later-how-the-rules-have-changed/), [Gilbert & Lynch, "Perspectives on the CAP Theorem" (2012)](https://groups.csail.mit.edu/tds/papers/Gilbert/Brewer2.pdf))

---

## 2. PACELC는 무엇이고, 실제 시스템은 어떻게 분류되나요?

notes에 한 문단 소개가 있어요. (→ [notes.md 「CAP 정리」의 PACELC 보충](notes.md#cap-정리-cap-theorem))

**정의 (Daniel Abadi, IEEE Computer 2012년 2월호):**
> 분할(**P**)이 있으면 가용성(**A**)과 일관성(**C**) 중 무엇을 택하나? 그렇지 않으면(**E**lse), 즉 정상 동작 중에는 지연(**L**)과 일관성(**C**) 중 무엇을 택하나?

**왜 필요한가요?** CAP는 분할 상황만 다루는데, 분할은 드물어요. 반면 **"복제본을 기다릴까, 말까"**는 **모든 요청**에서 일어나는 선택이에요. 복제본 응답을 더 많이 기다리면 일관성은 올라가고 응답은 느려져요. Abadi는 이 L-C 트레이드오프가 **복제를 하는 시스템에만** 생긴다고 짚었어요.

**논문의 분류 (2012년 기준)**

| 분류 | 의미 | 논문이 든 시스템 |
|---|---|---|
| **PA/EL** | 분할 시 가용성, 평상시 지연 우선 | Dynamo, Cassandra, Riak (기본 설정) |
| **PC/EC** | 분할 시에도, 평상시에도 일관성 우선 | VoltDB/H-Store, Megastore, BigTable, HBase |
| **PA/EC** | 평상시엔 일관성, 분할 시엔 가용성 | MongoDB (당시 버전) |
| **PC/EL** | 평상시엔 지연, 분할 시엔 일관성 | Yahoo PNUTS |

**알아둘 점**
- PA/EL 시스템도 **설정으로 EL→EC 쪽으로 옮길 수 있어요.** 논문은 R + W를 늘리면 지연을 대가로 일관성을 얻지만, **R + W > N이어도 Gilbert & Lynch가 정의한 완전한 일관성은 얻을 수 없다**고 적었어요. (→ 5번)
- 이 분류는 **2012년 당시 기본 설정** 기준이에요. 그 뒤 MongoDB는 기본값이 바뀌었어요. **5.0부터 기본 write concern이 `w: "majority"`**예요(아비터가 있어서 데이터 노드가 과반을 못 넘는 구성만 `w: 1`). 읽기는 기본적으로 **프라이머리(primary)**로 가고, 기본 read concern은 `local`이에요. ([MongoDB 기본값 문서](https://www.mongodb.com/docs/manual/reference/mongodb-defaults/), [Read Preference 문서](https://www.mongodb.com/docs/manual/core/read-preference/))
  - **평상시(E):** 쓰기 응답 전에 과반 복제를 기다리니 지연을 내고 일관성을 택해요. 그래서 **EC**예요.
  - **분할 시(P):** 소수 쪽에 남은 프라이머리는 과반 확인을 못 받아서 쓰기에 성공 응답을 못 줘요. 쓰기만 보면 **PC에 가까워요.** 다만 `local` 읽기는 문서에도 적혀 있듯 **나중에 롤백될 수 있는 데이터**를 돌려줄 수 있어요. 그래서 읽기까지 완전히 일관적이진 않아요.
  - 정리하면 **2012년 기본값은 PA/EC, 현재 기본값은 "쓰기 기준 PC/EC에 가깝다"**고 볼 수 있어요. 다만 MongoDB가 PACELC 등급을 직접 밝힌 적은 없어요. [위키백과 PACELC 표](https://en.wikipedia.org/wiki/PACELC_design_principle)는 출처 없이 여전히 PA/EC로 적고 있어서, 이 정리는 위 공식 문서에 근거한 해석이에요.
  - 참고로 [Jepsen의 MongoDB 4.2.6 분석(2020년 5월)](https://jepsen.io/analyses/mongodb-4.2.6)은 당시 기본값(`w:1`, `local`)에서 **성공 응답을 받은 쓰기가 장애 조치 때 사라질 수 있다**고 지적했어요. 5.0 이전 버전은 기본값이 `w:1`이라 따로 설정하지 않으면 이 위험이 그대로 있어요.
  - Cassandra·Riak·HBase 등 나머지 시스템은 위키백과 표에도 논문 분류가 그대로 실려 있어요.

(출처: [Abadi, "Consistency Tradeoffs in Modern Distributed Database System Design"](https://www.cs.umd.edu/~abadi/papers/abadi-pacelc.pdf))

---

## 3. CP와 AP 중 무엇을 고를지 어떻게 정하나요? 예시는?

**질문 하나로 정해요: "분할 중에 낡은 값을 보여주거나 충돌을 나중에 합치는 것"과 "에러를 내는 것" 중 무엇이 덜 나쁜가?** (→ [notes.md 「분할이 생기면 어떻게 될까?」](notes.md#분할이-생기면-어떻게-될까))

| 상황 | 고를 쪽 | 이유 |
|---|---|---|
| 계좌 잔액, 송금 | **CP** | 잔액이 틀리면 돈이 사라지거나 두 번 빠져요. 잠깐 에러가 나는 게 나아요. |
| 재고 "마지막 1개" 차감, 좌석 예약 | **CP** | 두 사람에게 같은 좌석을 팔면 사후 처리 비용이 커요. |
| 분산 락, 리더 선출, 설정 저장 (ZooKeeper, etcd) | **CP** | 리더가 둘이 되면(split brain) 시스템 전체가 망가져요. |
| 장바구니 | **AP** | Dynamo의 원래 용도예요. "장바구니에 담기"가 실패하면 매출이 줄어요. 충돌은 나중에 합쳐요. |
| 좋아요 수, 조회수, 피드 | **AP** | 숫자가 잠깐 다르게 보여도 문제없어요. |
| 세션 정보, 최근 본 상품 | **AP** | 잠깐 낡아도 괜찮고, 끊기는 게 더 나빠요. |

**실무 관점 세 가지**
1. **연산마다 다르게 골라요.** 쇼핑몰 하나 안에서도 장바구니 담기는 AP, 결제는 CP로 해요. Cassandra나 DynamoDB처럼 **요청마다 일관성 수준을 고르는** 저장소가 이걸 지원해요. (→ 5번, 17번)
2. **보상(compensation)으로 AP를 쓰기도 해요.** Brewer의 2012년 글에 따르면 요즘 ATM은 네트워크가 끊기면 "대기 모드(stand-in mode)"로 들어가 순출금액을 일정 한도(예: 200달러)까지만 허용하고, 나중에 초과 인출이 드러나면 수수료를 매기고 상환을 받는 식으로 **보상**해요. 즉 "은행 = 무조건 CP"도 단순화예요.
3. **"우리 DB는 CP/AP"라는 딱지는 거칠어요.** Kleppmann은 CAP의 A 정의가 너무 엄격해서 대부분의 실제 시스템은 엄밀히 **CP도 AP도 아니라고** 지적해요. 예를 들어 Dynamo식 정족수 저장소도 R + W > N으로 설정하면, 분할의 소수 쪽은 정족수를 못 채워 응답하지 못해요(AP 아님). 그렇다고 선형성을 보장하지도 않아요(CP 아님). 그래서 딱지 대신 **"분할 때 이 연산은 어떻게 동작하나"**를 구체적으로 묻는 게 좋아요.

(출처: [Brewer 2012](https://www.infoq.com/articles/cap-twelve-years-later-how-the-rules-have-changed/), [Kleppmann, "Please stop calling databases CP or AP"](https://martin.kleppmann.com/2015/05/11/please-stop-calling-databases-cp-or-ap.html))

---

## 4. 데이터 파티션과 다중화는 어떻게 함께 동작하나요? 선호 목록(preference list)과 중재자는 무엇인가요?

안정 해시 링과 "시계 방향 N대 복제", 가상 노드일 때 같은 물리 서버를 건너뛰는 규칙은 5장 답변에 있어요. (→ [5장 답변 10번](../Ch5/answers.md#10-데이터를-여러-서버에-복제할-때-안정-해시를-어떻게-쓰나요), [notes.md 3.1](notes.md#31-데이터-파티션-data-partitioning), [3.2](notes.md#32-데이터-다중화-data-replication))

**한 번에 보는 흐름 (Dynamo 논문 기준)**

```
put(key, value)
 ① 아무 노드나 요청을 받아요 (또는 로드밸런서가 아무 노드로 보내요)
 ② 키를 해시해서 링 위 위치를 구해요
 ③ 시계 방향으로 가며 "서로 다른 물리 노드" N개를 고르면 → 선호 목록(preference list)
 ④ 선호 목록의 첫 번째(가장 순위 높은) 정상 노드가 중재자(coordinator)가 돼요
    (요청을 받은 노드가 목록에 없으면 그 노드에게 넘겨요)
 ⑤ 중재자가 N개 노드에 쓰기를 보내고, W개 ACK가 오면 성공을 응답해요
```

**선호 목록:** 어떤 키를 책임지는 노드들의 순서 있는 목록이에요. 논문에 따르면 장애에 대비해 이 목록에는 **N개보다 많은 노드**가 들어 있어요. 앞의 N개가 원래 담당이고, 뒤쪽은 장애 시 대신 받을 후보예요. (→ 6번) 또 Dynamo는 이 목록의 노드들이 **여러 데이터센터에 퍼지도록** 만들어요. (→ 12번)

**중재자:** 클라이언트와 복제본 사이의 프록시예요. 하는 일이 꽤 많아요.
- 새 버전의 **벡터 시계를 만들어요.** (→ 8번)
- N개 노드에 요청을 보내고 W개(또는 R개) 응답을 기다려요.
- 읽기에서 여러 버전이 오면 **인과 관계가 없는 버전들을 모두** 클라이언트에 돌려줘요.

모든 노드가 같은 코드로 이 역할을 다 할 수 있어서 **SPOF가 없어요.** (→ [notes.md 5절](notes.md#5-최종-아키텍처-final-architecture))

**알아둘 점:** 모든 노드가 "이 키의 선호 목록이 무엇인지" 알아야 해요. Dynamo는 링 정보(각 노드의 토큰)를 **가십으로 퍼뜨려서** 모든 노드가 서로의 담당 구간을 알게 해요. (→ 10번, [5장 답변 12번](../Ch5/answers.md#12-모든-클라이언트와-서버가-같은-링-정보를-갖게-하려면-어떻게-하나요))

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.3, 4.5, 4.8절)

---

## 5. 정족수 N, W, R은 어떻게 동작하나요? W + R > N이 보장하는 것과 보장하지 않는 것은?

기호의 뜻, W = 1의 의미, 설정별 효과, 비둘기집 원리 설명은 notes에 있어요. (→ [notes.md 3.3](notes.md#33-데이터-일관성-consistency))

**예시: N = 3, W = 2, R = 2** (Dynamo 논문에 따르면 여러 Dynamo 인스턴스가 흔히 쓰는 설정이 (N, R, W) = (3, 2, 2)예요)

| 시점 | s0 | s1 | s2 | 설명 |
|---|---|---|---|---|
| 처음 | x = v1 | x = v1 | x = v1 | |
| 쓰기 `x = v2` | **v2** ✓ | **v2** ✓ | v1 (아직 도착 안 함) | s0, s1에서 ACK 2개 → W = 2 충족, **성공 응답** |
| 읽기 (s1, s2가 응답) | | v2 | v1 | R = 2 충족. 중재자가 **버전을 비교**해서 v2를 돌려줘요 |
| 읽기 복구(read repair) | | | **v2** | 중재자가 낡은 s2에 v2를 써 줘요 |

R개 중 **어느 2개가 응답하든** 쓰기를 받은 2개와 최소 1개가 겹쳐요. 이걸 모든 경우에 대해 확인해 보면 이래요.

```python
from itertools import combinations

N = 3
nodes = [f"s{i}" for i in range(N)]

def min_overlap(W, R):
    # 쓰기가 성공한 W개 집합과 읽기가 응답한 R개 집합의 모든 조합에서 겹치는 노드 수의 최솟값
    return min(len(set(w) & set(r))
               for w in combinations(nodes, W)
               for r in combinations(nodes, R))

for W, R in [(1, 1), (1, 2), (2, 1), (2, 2), (1, 3), (3, 1)]:
    m = min_overlap(W, R)
    print(f"W={W} R={R}  W+R={W+R}  최소 겹침={m}  {'최신 값이 응답에 꼭 포함' if m > 0 else '최악엔 낡은 값만 읽음'}")
```

실행 결과:
```
W=1 R=1  W+R=2  최소 겹침=0  최악엔 낡은 값만 읽음
W=1 R=2  W+R=3  최소 겹침=0  최악엔 낡은 값만 읽음
W=2 R=1  W+R=3  최소 겹침=0  최악엔 낡은 값만 읽음
W=2 R=2  W+R=4  최소 겹침=1  최신 값이 응답에 꼭 포함
W=1 R=3  W+R=4  최소 겹침=1  최신 값이 응답에 꼭 포함
W=3 R=1  W+R=4  최소 겹침=1  최신 값이 응답에 꼭 포함
```

최소 겹침은 항상 **W + R − N**이에요(음수면 0).

**W, R은 가용성도 정해요.** 쓰기는 노드가 **N − W대**까지 죽어도, 읽기는 **N − R대**까지 죽어도 성공해요.

| (N, W, R) | 쓰기가 버티는 장애 | 읽기가 버티는 장애 | 특징 |
|---|---|---|---|
| (3, 2, 2) | 1대 | 1대 | 균형. 가장 흔해요 |
| (3, 3, 1) | 0대 | 2대 | 읽기 빠름, 노드 하나만 죽어도 쓰기 불가 |
| (3, 1, 3) | 2대 | 0대 | 쓰기 빠름, 노드 하나만 죽어도 읽기 불가 |
| (3, 1, 1) | 2대 | 2대 | 가장 빠르고 가용성 높음, 낡은 값 가능 |

**W + R > N이 보장하는 것:** 정상적으로 **성공한** 쓰기 뒤에 **시작한** 읽기라면, 응답 R개 중 **최소 하나는** 그 쓰기를 갖고 있어요.

**보장하지 않는 것** (notes의 ⚠️ 검토를 구체적인 상황으로 풀면)

| 상황 | 무슨 일이 생기나요? |
|---|---|
| **느슨한 정족수** | W개 ACK가 원래 담당이 아닌 노드에서 왔을 수 있어요. 읽기 R개와 안 겹칠 수 있어요. (→ 6번) |
| **쓰기와 읽기가 동시에** | 쓰기가 s0에만 반영된 순간 읽기가 오면, 어떤 읽기는 새 값을, 바로 뒤의 읽기는 옛 값을 볼 수 있어요. 선형성이 깨져요. |
| **실패한 쓰기** | W개를 못 채워 클라이언트는 "실패"를 받았는데, 이미 쓴 1~2개 노드에서 **되돌리지 않아요.** 이후 읽기가 이 값을 볼 수도, 못 볼 수도 있어요. |
| **새 값을 가진 노드가 죽고 복구** | 그 노드가 낡은 복제본에서 복구되면 새 값을 가진 노드 수가 W 아래로 떨어져요. |
| **"어느 게 최신인가" 판단 실패** | 응답에 최신 값이 있어도, 고르는 기준이 시계 타임스탬프(LWW)면 시계가 틀린 노드의 값이 이길 수 있어요. (→ 9번) |

Abadi도 PACELC 논문에서 R + W > N이어도 Gilbert & Lynch 정의의 완전한 일관성은 얻을 수 없다고 했어요. (→ 2번)

**보완 장치:** Cassandra는 QUORUM 읽기에서 복제본 응답이 다르면 **응답하기 전에 읽기 복구를 끝내는(blocking read repair)** 방식으로 "**한 번 본 값보다 옛 값을 다시 보지 않는**(monotonic quorum reads)" 성질을 보장해요. 4.0부터는 배경에서 확률적으로 하던 읽기 복구(`read_repair_chance`)는 없어졌어요.

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.5절·6절, [Abadi 2012](https://www.cs.umd.edu/~abadi/papers/abadi-pacelc.pdf), [Cassandra 읽기 복구 문서](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/read_repair.html), Martin Kleppmann 『Designing Data-Intensive Applications』 5장 "Limitations of Quorum Consistency")

---

## 6. 느슨한 정족수와 단서 후 임시 위탁(hinted handoff)은 어떻게 동작하고, 어떤 한계가 있나요?

기본 동작과 그림은 notes에 있어요. (→ [notes.md 「b. 일시적 장애 처리」](notes.md#b-일시적-장애-처리-temporary-failures))

**Dynamo 논문의 예시 (N = 3)**

```
선호 목록: A, B, C, D, ...   (앞의 3개 A, B, C가 원래 담당)

평소:     key → A, B, C
A가 죽음: key → D, B, C      (D가 A 대신 받아요)
          D에 저장되는 값에는 "원래 A 것"이라는 단서(hint)가 붙어요
          D는 단서 붙은 데이터를 별도 로컬 DB에 두고 주기적으로 확인해요
A 복구:   D → A로 전달, 성공하면 D는 자기 사본을 지워요 (전체 사본 수는 3 유지)
```

논문은 이를 "읽기와 쓰기는 선호 목록의 **처음 N개 정상 노드**에서 수행하며, 이는 링을 따라 처음 만나는 N개 노드와 항상 같지는 않다"고 표현해요.

**느슨한 정족수 vs 엄격한 정족수**

| | 엄격한 정족수 (strict) | 느슨한 정족수 (sloppy) |
|---|---|---|
| W개 ACK를 받는 곳 | 원래 담당 N개 중에서만 | 선호 목록의 **정상 노드** 중 아무 데서나 |
| 담당 노드 2대가 죽으면 (N=3, W=2) | 쓰기 **실패** | 대체 노드에 써서 **성공** |
| W + R > N의 겹침 | 보장돼요 | **깨질 수 있어요** (→ 5번) |
| 성격 | 일관성 쪽 | 가용성 쪽 ("항상 쓸 수 있는 저장소") |

**한계**
1. **겹침이 깨져요.** 쓰기는 D, B에 들어갔는데 읽기는 A(복구 직후, 아직 데이터 없음), C에서 응답을 받으면 최신 값을 못 봐요. 그래서 느슨한 정족수는 일관성 보장이 아니라 **내구성(durability) 보장**에 가까워요. "W대에 저장은 됐다"는 뜻이에요.
2. **단서가 사라질 수 있어요.** 원래 노드가 돌아오기 전에 D가 죽으면 단서도 함께 없어져요. Dynamo 논문도 "단서 후 임시 위탁은 멤버 변동이 적고 장애가 일시적일 때 가장 잘 동작한다"며 이런 경우를 위해 **반-엔트로피**를 따로 둔다고 했어요. (→ 11번)
3. **무한정 쌓을 수 없어요.** Cassandra는 장애 노드에 대한 단서를 기본 **3시간**(`max_hint_window`)까지만 만들어요. 그보다 오래 죽어 있던 노드는 읽기 복구나 **수동 복구(repair)**로 맞춰야 해요.

**알아둘 점: Cassandra는 단서 후 임시 위탁은 쓰지만, Dynamo식 느슨한 정족수는 아니에요.** Cassandra에서 단서는 일관성 수준(ONE, QUORUM 등)의 **ACK 개수에 들어가지 않아요.** 예외는 쓰기 전용 수준인 `ANY`로, 이때만 "아무 복제본도 못 썼지만 중재자가 단서를 저장했다"로 성공을 줄 수 있어요. 그래서 Cassandra의 QUORUM은 원래 담당 복제본 기준이에요.

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.6·4.7절, [Cassandra 단서 문서](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/hints.html), [Cassandra Dynamo 아키텍처 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html))

---

## 7. 강한 일관성, 약한 일관성, 결과적 일관성은 어떻게 다른가요? "내가 쓴 건 내가 읽는다(read-your-writes)"는 어떻게 보장하나요?

세 모델의 정의는 notes에 있어요. (→ [notes.md 「일관성 모델」](notes.md#일관성-모델-consistency-models))

**강한 순서대로 늘어놓으면** (위로 갈수록 강하고, 비싸고, 분할 시 가용성이 떨어져요)

| 모델 | 보장 | 예시 시나리오 |
|---|---|---|
| **선형성 (linearizable)** = 이 장의 "강한 일관성" | 쓰기가 끝난 뒤 **누가 읽든** 새 값을 봐요 | A가 쓰고, B가 바로 읽어도 새 값 |
| **인과적 일관성 (causal)** | 원인이 된 쓰기는 결과보다 **먼저** 보여요 | 댓글이 원글보다 먼저 보이지 않아요 |
| **세션 보장 (session guarantees)** | **한 클라이언트 입장에서만** 앞뒤가 맞아요 | 아래 표 |
| **결과적 일관성 (eventual)** | 쓰기가 멈추면 **언젠가** 모두 같아져요 | 시간 제한도 순서 보장도 없어요 |

**세션 보장 (결과적 일관성 위에 얹는 약속)**

| 보장 | 막아 주는 이상 현상 |
|---|---|
| **내 쓰기 읽기 (read-your-writes)** | 프로필 사진을 바꿨는데 새로고침하니 옛 사진이 보여요 |
| **단조 읽기 (monotonic reads)** | 새로고침할 때마다 댓글이 보였다 안 보였다 해요 (시간이 거꾸로 가는 느낌) |
| **단조 쓰기 (monotonic writes)** | 내가 보낸 쓰기 두 개가 순서가 바뀌어 적용돼요 |

**read-your-writes를 보장하는 방법**

| 방법 | 설명 | 비용 |
|---|---|---|
| **정족수 읽기·쓰기** | W + R > N으로 설정해요 (→ 5번) | 모든 사용자의 지연이 늘어요 |
| **고정 연결 (sticky session)** | 같은 사용자를 항상 같은 복제본으로 보내요 | 그 복제본이 죽으면 보장이 깨져요 |
| **버전 토큰** | 쓰기 응답으로 받은 버전(타임스탬프, 벡터 시계)을 클라이언트가 들고 다니다가, 읽을 때 "이 버전 이상"을 요구해요 | 구현이 복잡해요 |
| **잠깐 동안 리더/강한 읽기** | 최근 N초 안에 쓴 사용자의 읽기만 강한 일관성 읽기로 보내요 (예: DynamoDB `ConsistentRead=true`) | 그 요청만 비싸요 |

Jepsen의 분류에 따르면 read-your-writes는 **"고정 가용(sticky available)"**이에요. 분할이 나도 클라이언트가 **같은 서버와만 이야기한다면** 모든 노드가 계속 동작하면서 보장할 수 있다는 뜻이에요. 즉 AP 시스템에서도 고정 연결로 얻을 수 있어요.

(출처: [Jepsen: Read Your Writes](https://jepsen.io/consistency/models/read-your-writes), [DynamoDB 읽기 일관성 문서](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/HowItWorks.ReadConsistency.html))

---

## 8. 벡터 시계로 충돌을 어떻게 감지하나요? 단계별 예시로 보여주세요.

구조, 갱신 규칙, 그림은 notes에 있어요. 특히 사이트의 충돌 판별 조건이 부족하다는 ⚠️ 검토도 함께 보세요. (→ [notes.md 「벡터 시계」](notes.md#벡터-시계-vector-clock))

**판별 규칙은 딱 하나예요.**
- X의 **모든** 카운터 ≤ Y의 대응 카운터 (없는 서버는 0) → **X는 Y의 조상.** Y만 남겨요.
- 반대도 마찬가지예요.
- **둘 다 아니면 충돌(형제).** 양쪽 모두 상대보다 큰 카운터가 하나 이상 있어요.

**단계별 예시 (notes 그림 = Dynamo 논문 그림 3)**

| 단계 | 일어난 일 | 벡터 시계 | 이전 버전과의 관계 |
|---|---|---|---|
| ① | 클라이언트가 쓰기, Sx가 처리 | D1 `{Sx:1}` | |
| ② | 같은 클라이언트가 D1을 수정, Sx가 처리 | D2 `{Sx:2}` | D1 ≤ D2 → D1 버려도 돼요 |
| ③ | 누군가 D2를 읽고 수정, **Sy**가 처리 | D3 `{Sx:2, Sy:1}` | D2 ≤ D3 |
| ④ | 다른 누군가도 D2를 읽고 수정, **Sz**가 처리 | D4 `{Sx:2, Sz:1}` | D2 ≤ D4 |
| | D3 vs D4 | D3엔 Sy:1 > 0, D4엔 Sz:1 > 0 | **양쪽 다 상대보다 큰 칸이 있음 → 충돌** |
| ⑤ | 클라이언트가 D3, D4를 함께 읽고 합쳐서 씀, Sx가 처리 | D5 `{Sx:3, Sy:1, Sz:1}` | D3 ≤ D5, D4 ≤ D5 → 둘 다 정리 |

⑤에서 중재자는 D3와 D4의 시계를 **칸별 최댓값으로 합친** `{Sx:2, Sy:1, Sz:1}`에서 자기(Sx) 칸을 1 올려요. 그래서 D5가 두 형제 모두의 후손이 돼요.

```python
def leq(a, b):
    """a의 모든 카운터가 b의 대응 카운터 이하인가? (없는 서버는 0으로 봐요)"""
    return all(v <= b.get(s, 0) for s, v in a.items())

def compare(a, b):
    if a == b:
        return "같은 버전"
    if leq(a, b):
        return "a가 b의 조상 → b만 남기면 돼요"
    if leq(b, a):
        return "b가 a의 조상 → a만 남기면 돼요"
    return "충돌(형제) → 클라이언트가 합쳐야 해요"

def write(clock, server):
    """server가 쓰기를 처리하면 자기 카운터를 1 올려요."""
    new = dict(clock)
    new[server] = new.get(server, 0) + 1
    return new

def merge(*clocks):
    """충돌 해소용: 서버별 최댓값을 취해요."""
    out = {}
    for c in clocks:
        for s, v in c.items():
            out[s] = max(out.get(s, 0), v)
    return out

D1 = write({}, "Sx")          # [Sx,1]
D2 = write(D1, "Sx")          # [Sx,2]
D3 = write(D2, "Sy")          # [Sx,2],[Sy,1]
D4 = write(D2, "Sz")          # [Sx,2],[Sz,1]
D5 = write(merge(D3, D4), "Sx")
for name, c in [("D1", D1), ("D2", D2), ("D3", D3), ("D4", D4), ("D5", D5)]:
    print(name, c)
print("D2 vs D3:", compare(D2, D3))
print("D3 vs D4:", compare(D3, D4))
print("D3 vs D5:", compare(D3, D5))

# notes의 반례: Y의 s0 카운터가 X보다 작지만 충돌이 아니에요
X = {"s0": 2, "s1": 2}
Y = {"s0": 1, "s1": 2}
print("X vs Y:", compare(X, Y))
```

실행 결과:
```
D1 {'Sx': 1}
D2 {'Sx': 2}
D3 {'Sx': 2, 'Sy': 1}
D4 {'Sx': 2, 'Sz': 1}
D5 {'Sx': 3, 'Sy': 1, 'Sz': 1}
D2 vs D3: a가 b의 조상 → b만 남기면 돼요
D3 vs D4: 충돌(형제) → 클라이언트가 합쳐야 해요
D3 vs D5: a가 b의 조상 → b만 남기면 돼요
X vs Y: b가 a의 조상 → a만 남기면 돼요
```

마지막 줄이 notes의 ⚠️ 검토에서 든 반례예요. "카운터 하나라도 작으면 충돌"이라는 규칙이면 충돌로 잘못 판정했을 거예요.

**충돌을 "합친다"는 건 구체적으로?** Dynamo의 장바구니는 두 버전의 **합집합**을 취해요. 그래서 "담기"는 절대 사라지지 않지만, 논문에 따르면 **삭제한 상품이 다시 나타날 수 있어요.** 한쪽에서 지운 상품이 다른 쪽 형제에는 남아 있기 때문이에요. (→ 9번)

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.4절)

---

## 9. 벡터 시계의 단점은 무엇이고, 최종 쓰기 승리(LWW)와 비교하면 어떤가요?

notes에 단점 두 가지(클라이언트 복잡도, 시계 크기)와 LWW 소개가 있어요. (→ [notes.md 「벡터 시계」 단점](notes.md#벡터-시계-vector-clock))

**벡터 시계의 단점 자세히**

| 단점 | 설명 |
|---|---|
| **클라이언트가 합쳐야 해요** | 저장소는 "충돌이에요"까지만 알려줘요. 어떻게 합칠지는 데이터의 의미를 아는 **애플리케이션**만 알아요. 모든 클라이언트가 합치기 로직을 구현해야 해요. |
| **읽고-수정하고-쓰기가 필요해요** | 쓰기 전에 읽어서 받은 버전 정보(context)를 같이 보내야 "무엇을 덮어쓰는지" 알 수 있어요. 버전 없이 쓰면 계속 새 형제가 생겨요. |
| **시계 크기가 커져요** | 쓰기를 처리한 서버마다 칸이 생겨요. Dynamo는 보통 선호 목록 상위 N개가 쓰기를 처리해서 크게 문제되지 않지만, 장애로 다른 노드가 처리하면 칸이 늘어요. 그래서 칸마다 마지막 갱신 시각을 저장하고, **칸이 10개 같은 임계치에 이르면 가장 오래된 칸을 지워요.** |
| **지우면 판단이 부정확해져요** | 칸을 지우면 조상 관계를 정확히 못 따져서 **가짜 충돌**이 생길 수 있어요. 논문은 "운영 환경에서 문제가 드러나지 않았다"고 했어요. |
| **형제 폭발 (sibling explosion)** | 충돌을 제때 합치지 않으면 형제가 계속 쌓여 객체가 커져요. Riak은 이를 줄이려고 2.0부터 **점 버전 벡터(DVV, dotted version vectors)**를 권장해요. |

**LWW (Last-Write-Wins)**

충돌이 나면 **타임스탬프가 가장 큰 값 하나만** 남겨요. 클라이언트는 아무것도 안 해도 돼요. Dynamo 논문에서도 세션 정보 서비스가 이 모드를 썼고, Cassandra는 모든 쓰기에 타임스탬프를 붙이는 LWW 모델을 써요.

**LWW의 함정: 동시 쓰기와 시계 차이**

| 시각 (실제) | 노드 A (시계가 2초 빠름) | 노드 B (시계 정확) | 결과 |
|---|---|---|---|
| 10:00:00 | 사용자1의 `x = "사과"` → 타임스탬프 **10:00:02** | | |
| 10:00:01 | | 사용자2의 `x = "배"` → 타임스탬프 **10:00:01** | |
| 동기화 | | | **"사과" 승리.** 실제로는 나중에 쓴 "배"가 조용히 사라져요 |

에러도 경고도 없이 쓰기가 사라져요. 그래서 LWW는 "덮어써도 되는 데이터"에만 써요.

**비교**

| | 벡터 시계 + 클라이언트 해소 | LWW |
|---|---|---|
| 동시 쓰기 | **모두 보존**하고 형제로 돌려줘요 | **하나만 남기고 버려요** |
| 클라이언트 부담 | 큼 (합치기 로직) | 없음 |
| 시계 의존 | 없음 (논리 시계) | 있음 (물리 시계가 틀리면 엉뚱한 값이 이겨요) |
| 메타데이터 | 서버 수만큼 칸 | 타임스탬프 하나 |
| 어울리는 데이터 | 장바구니, 협업 문서처럼 **합칠 수 있는** 데이터 | 세션, 캐시, 센서 최신값처럼 **덮어써도 되는** 데이터 |

> **더 나아가 (CRDT):** 합치기 규칙이 수학적으로 정해진 자료구조(카운터, 집합 등)를 쓰면 저장소가 **자동으로** 충돌을 합칠 수 있어요. 이걸 CRDT(Conflict-free Replicated Data Type)라고 해요. Riak 문서에서도 CRDT 쓰기는 형제를 만들지 않는다고 구분해요.

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.4절·6절, [Riak 인과 컨텍스트 문서](https://docs.riak.com/riak/kv/latest/learn/concepts/causal-context/index.html), [Cassandra Dynamo 아키텍처 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html))

---

## 10. 가십 프로토콜로 장애를 어떻게 감지하나요? 얼마나 빨리 퍼지나요?

다섯 단계 동작과 그림은 notes에 있어요. (→ [notes.md 「a. 장애 감지」](notes.md#a-장애-감지-failure-detection))

**왜 가십인가요?**

| 방식 | 주기마다 보내는 메시지 수 | 문제 |
|---|---|---|
| 모든-대-모든 하트비트 | 약 n² | 노드 1,000대면 주기마다 약 100만 개 |
| 중앙 감시 서버 | n | 감시 서버가 SPOF |
| **가십** | 약 n (노드마다 몇 개) | 소식이 퍼지는 데 몇 라운드가 걸려요 |

**얼마나 빨리 퍼지나요?** 매 라운드 소식을 아는 노드가 무작위 노드 하나에게 전달한다고 해 봐요.

```python
import math, random

def gossip_rounds(n, seed):
    """푸시 가십: 매 라운드 소식을 아는 노드가 각자 무작위 노드 1개에게 전달해요."""
    rng = random.Random(seed)
    informed = {0}                      # 노드 0이 처음 소식(예: "s2가 죽은 것 같다")을 알아요
    rounds = 0
    while len(informed) < n:
        for _ in list(informed):
            informed.add(rng.randrange(n))
        rounds += 1
    return rounds

for n in [10, 100, 1000, 10000]:
    avg = sum(gossip_rounds(n, seed) for seed in range(20)) / 20
    theory = math.log2(n) + math.log(n)
    print(f"노드 {n:>5}개: 평균 {avg:4.1f} 라운드  (이론 log2 n + ln n = {theory:4.1f})")
```

실행 결과:
```
노드    10개: 평균  6.5 라운드  (이론 log2 n + ln n =  5.6)
노드   100개: 평균 12.8 라운드  (이론 log2 n + ln n = 11.2)
노드  1000개: 평균 18.0 라운드  (이론 log2 n + ln n = 16.9)
노드 10000개: 평균 23.1 라운드  (이론 log2 n + ln n = 22.5)
```

노드가 **1,000배** 늘어도 라운드는 약 **3.5배**만 늘어요. 처음에는 아는 노드 수가 라운드마다 약 2배로 늘고(log₂ n), 마지막 몇 개 노드를 찾는 데 추가로 시간이 걸려요(ln n). 이 log₂ n + ln n은 Pittel(1987)이 보인 결과로 알려져 있어요. 라운드가 1초라면 1만 대 클러스터 전체에 20여 초면 퍼진다는 뜻이에요.

**실제 시스템은 조금 달라요**
- **Cassandra:** 노드마다 **매초 무작위 피어 하나**와 상태를 교환해요. 장애 판정에는 하트비트가 "일정 시간 안 오면 죽음"이라는 고정 타임아웃 대신 **파이 누적(Phi Accrual) 장애 감지기**의 변형을 써요. 하트비트 도착 간격의 분포를 보고 "죽었을 의심 정도"를 연속 값으로 계산해서, 네트워크가 원래 느린 노드를 성급히 죽었다고 판단하지 않게 해요.
- **Dynamo:** 멤버십 변경(노드 추가·제거)과 링 정보는 매초 무작위 피어와 가십으로 맞춰요. 그런데 논문에 따르면 초기 설계의 "전역 장애 상태" 가십은 나중에 필요 없다고 판단했어요. 영구적 추가·제거는 **관리자가 명시적으로** 알리고, 일시적 장애는 **요청을 보냈는데 응답이 없을 때 각 노드가 로컬로** 판단하면 충분했기 때문이에요.

**알아둘 점:** 원서의 "두 대 이상이 보고해야 장애로 판단"은 오판을 줄이려는 거예요. 그래도 분산 시스템에서 "느린 노드"와 "죽은 노드"는 **원리적으로 구분할 수 없어요.** 그래서 장애 감지는 항상 확률적인 추정이에요.

(출처: [Cassandra Dynamo 아키텍처 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html), [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.8절, 푸시 가십의 라운드 수: [Asymptotics for Push on the Complete Graph (arXiv)](https://arxiv.org/abs/2003.10762)에 Pittel 결과 인용)

---

## 11. 일시적 장애와 영구 장애는 어떻게 다르게 처리하나요? 머클 트리는 불일치를 어떻게 찾나요?

일시적 장애 처리는 6번에서, 머클 트리를 만드는 4단계와 그림은 notes에서 봐요. (→ [notes.md 「c. 영구 장애 처리」](notes.md#c-영구-장애-처리-permanent-failures))

**복제본을 맞추는 세 가지 장치**

| 장치 | 언제 동작하나요? | 무엇을 고치나요? | 한계 |
|---|---|---|---|
| **단서 후 임시 위탁** | 쓰기 시점, 노드가 잠깐 죽었을 때 | 장애 동안 놓친 쓰기 | 단서를 가진 노드도 죽거나, 장애가 길면(Cassandra 기본 3시간) 놓쳐요 (→ 6번) |
| **읽기 복구 (read repair)** | 읽기 시점 | **읽힌 키**만 | 안 읽히는 키는 영원히 틀린 채 남아요 |
| **반-엔트로피 (anti-entropy) + 머클 트리** | 주기적으로, 또는 노드 교체 뒤 | **전체 데이터** | 트리 계산과 비교 비용이 있어요 |

앞의 둘은 **빠르지만 빈틈이 있고**, 반-엔트로피가 그 빈틈을 메우는 **마지막 그물**이에요.

**머클 트리로 다른 곳 찾기:** notes와 같은 예시(키 1~12, 버킷 4개, server 2에 키 8이 없음)를 코드로 돌려 봐요.

```python
import hashlib

def h(s):
    return hashlib.sha256(s.encode()).hexdigest()[:8]

def build(data, buckets):
    """data: {키: 값}. 버킷별 해시(리프) → 위로 합쳐 루트까지. 레벨 목록을 돌려줘요."""
    leaves = []
    for b in buckets:
        content = ",".join(f"{k}={data[k]}" for k in b if k in data)
        leaves.append(h(content))
    levels = [leaves]
    while len(levels[-1]) > 1:
        prev = levels[-1]
        levels.append([h(prev[i] + prev[i + 1]) for i in range(0, len(prev), 2)])
    return levels                         # levels[0]=리프, levels[-1]=[루트]

def diff(t1, t2):
    """루트부터 내려가며 다른 버킷 번호를 찾아요. 비교한 해시 개수도 세요."""
    compared, todo = 0, [(len(t1) - 1, 0)]
    found = []
    while todo:
        lvl, i = todo.pop()
        compared += 1
        if t1[lvl][i] == t2[lvl][i]:
            continue                      # 같으면 이 아래는 볼 필요 없어요
        if lvl == 0:
            found.append(i)
        else:
            todo += [(lvl - 1, 2 * i), (lvl - 1, 2 * i + 1)]
    return sorted(found), compared

buckets = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [10, 11, 12]]
server1 = {k: f"v{k}" for k in range(1, 13)}
server2 = {k: f"v{k}" for k in range(1, 13) if k != 8}   # 키 8이 빠졌어요

t1, t2 = build(server1, buckets), build(server2, buckets)
print("루트:", t1[-1][0], "vs", t2[-1][0])
print("다른 버킷, 비교한 해시 수:", diff(t1, t2))

# 키 100만 개, 버킷 1,024개(트리 높이 10)에서 키 하나만 다를 때
buckets = [list(range(i * 1000, (i + 1) * 1000)) for i in range(1024)]
a = {k: 0 for k in range(1024 * 1000)}
b = dict(a); b[777_777] = 1
found, compared = diff(build(a, buckets), build(b, buckets))
print("다른 버킷:", found, "비교한 해시 수:", compared, "→ 옮길 키 수:", len(buckets[found[0]]))
```

실행 결과:
```
루트: 7a6cb628 vs a7a2fd52
다른 버킷, 비교한 해시 수: ([2], 5)
다른 버킷: [777] 비교한 해시 수: 21 → 옮길 키 수: 1000
```

- 첫 예시: 세 번째 버킷(번호 2, 키 7~9)만 다르다는 걸 해시 **5개** 비교로 찾았어요. 루트 1개 + 자식 2개 + 다른 쪽 자식의 자식 2개예요.
- 큰 예시: 약 100만 개 키 중 하나가 달라도 비교는 **21번**(= 1 + 2 × 트리 높이 10)이고, 옮길 데이터는 **버킷 하나(키 1,000개)**뿐이에요. 머클 트리 없이 비교하면 키 100만 개의 해시를 모두 주고받아야 해요.

다른 버킷이 k개면 비교 횟수는 대략 **k × 2 × 트리 높이**로 늘어요. 그래서 원서 말대로 전송량은 **"다른 부분의 양"에 비례**해요.

**Dynamo의 실제 방식과 단점:** 각 노드는 **자기가 맡은 키 범위(가상 노드)마다 머클 트리를 따로** 유지하고, 그 범위를 함께 맡은 노드끼리 루트를 교환해요. 단점은 노드가 들어오거나 나가면 **많은 키 범위가 바뀌어서 트리를 다시 계산**해야 한다는 거예요.

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.7절, [Cassandra 단서 문서](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/hints.html), [Cassandra 읽기 복구 문서](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/read_repair.html))

---

## 12. 데이터센터 전체가 죽으면 어떻게 하나요? 여러 데이터센터에 복제할 때 일관성은 어떻게 맞추나요?

notes는 "여러 데이터센터에 다중화한다"는 한 문장이에요. (→ [notes.md 3.6](notes.md#36-데이터센터-장애-처리-handling-data-center-outages))

**복제본을 데이터센터에 나누는 방법**
- **Dynamo:** 선호 목록을 만들 때 노드들이 **여러 데이터센터에 퍼지도록** 구성하고, 데이터센터 사이는 고속 링크로 연결해요. 논문은 이 방식으로 데이터센터 전체 장애도 **데이터 손실(outage) 없이** 처리한다고 했어요.
- **Cassandra:** `NetworkTopologyStrategy`로 **데이터센터마다 복제 수를 따로** 정해요(예: `dc1: 3, dc2: 3`). 같은 데이터센터 안에서도 **서로 다른 랙**에 놓으려고 해요. 운영 환경에서는 이 전략을 쓰라고 권장해요.

**핵심 고민: 데이터센터 사이 지연.** 같은 데이터센터 안 왕복은 보통 1ms 미만이지만, 대륙 간 왕복은 수십~수백 ms예요. 그래서 "몇 개 데이터센터의 응답을 기다리나"가 지연을 좌우해요(PACELC의 L, → 2번).

**Cassandra의 일관성 수준으로 보면** (데이터센터 2개, 각 복제 수 3, 총 6개)

| 수준 | 기다리는 응답 | 지연 | 데이터센터 하나가 통째로 죽으면 |
|---|---|---|---|
| `LOCAL_QUORUM` | **내 데이터센터** 3개 중 2개 | 짧음 | 살아 있는 쪽은 계속 동작 |
| `QUORUM` | **전체** 6개 중 4개 | 다른 데이터센터를 기다려 길어요 | 남은 3개로는 4개를 못 채워 **실패** |
| `EACH_QUORUM` (쓰기) | **각** 데이터센터에서 과반 | 가장 길어요 | 실패 |
| `ONE` / `LOCAL_ONE` | 1개 | 가장 짧음 | 계속 동작, 낡은 값 가능 |

그래서 여러 데이터센터 구성에서는 **`LOCAL_QUORUM`을 흔히 써요.** 데이터센터 안에서는 겹침이 보장되고, 다른 데이터센터로는 비동기로 퍼져요. Cassandra 문서도 LOCAL_QUORUM을 "약하지만 여전히 쓸모 있는 보장"이라고 표현해요. 대신 **다른 데이터센터에서 읽으면 잠깐 낡은 값**을 볼 수 있어요.

**DynamoDB 글로벌 테이블의 두 모드**

| 모드 | 동작 | 충돌 처리 | 장애 시 데이터 |
|---|---|---|---|
| **MREC** (기본) | 다른 리전으로 **비동기** 복제, 보통 1초 이내 | 같은 항목을 여러 리전에서 동시에 고치면 **항목 단위 LWW** ("last writer wins") | 아직 복제 안 된 쓰기는 잃을 수 있어요 (RPO = 복제 지연) |
| **MRSC** | 쓰기가 다른 리전 **최소 하나에 동기 복제**된 뒤 성공 | 다른 리전에서 수정 중인 항목에 쓰면 `ReplicatedWriteConflictException` | **RPO 0.** 대신 쓰기·강한 읽기 지연이 길어요. 정확히 리전 3개로 구성해요 |

같은 서비스 안에서도 **AP(MREC)와 CP(MRSC)를 고를 수 있게** 해 둔 셈이에요. (→ 3번)

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf) 4.6절, [Cassandra Dynamo 아키텍처 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html), [DynamoDB 글로벌 테이블 동작 문서](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/V2globaltables_HowItWorks.html))

---

## 13. 쓰기 경로(커밋 로그 → 멤테이블 → SSTable)는 왜 이렇게 생겼나요? 서버가 갑자기 죽으면 데이터는 안전한가요?

세 단계와 LSM 트리 소개는 notes에 있어요. (→ [notes.md 4.1](notes.md#41-쓰기-경로-write-path--cassandra-구조-기반))

**각 단계가 왜 필요한가요?**

| 단계 | 하는 일 | 없으면? |
|---|---|---|
| **커밋 로그** | 디스크 파일 **끝에 덧붙이기(append)** 만 해요 | 서버가 죽으면 메모리(멤테이블)의 데이터가 사라져요 |
| **멤테이블** | 메모리에서 **키 순으로 정렬**해 둬요 | 디스크에 정렬된 파일을 만들려면 매번 디스크에서 정렬해야 해요 |
| **SSTable 플러시** | 정렬된 멤테이블을 **한 번에 순차로** 파일에 써요. 이후 **절대 수정하지 않아요(불변)** | 메모리가 무한히 커져요 |

**왜 빠른가요?** 모든 디스크 쓰기가 **순차 쓰기**예요. 기존 데이터를 찾아가서 고치는(제자리 갱신, in-place update) 일이 없어요. 갱신도 삭제도 **새 기록을 추가**하는 거예요. 같은 키의 옛 값은 나중에 컴팩션이 정리해요. (→ 15번)

**서버가 갑자기 죽으면?** Cassandra 기준으로 **설정에 따라 달라요.**

| `commitlog_sync` | 동작 | 크래시 시 |
|---|---|---|
| `periodic` (**기본**) | 쓰기는 **바로 ACK**, 커밋 로그 fsync는 주기적으로 (기본 `commitlog_sync_period` 10초) | 문서에 따르면 **최대 동기화 주기만큼(또는 그 이상)** 의 쓰기를 잃을 수 있어요 |
| `batch` | 커밋 로그가 **fsync된 뒤에야** ACK | 이 노드에서 ACK한 쓰기는 디스크에 있어요. 대신 쓰기 지연이 늘어요 |

"커밋 로그가 있으니 안전하다"는 **반만 맞아요.** 기본 설정은 운영체제 버퍼에만 있는 몇 초치 쓰기를 잃을 수 있어요. 그래도 기본값이 `periodic`인 건 **복제** 덕분으로 보여요(추론). 한 노드가 몇 초치를 잃어도 다른 복제본에 남아 있고, 복구 장치(→ 11번)로 다시 받아요. 모든 복제본이 **동시에** 죽는 경우(예: 데이터센터 정전)에는 정말로 잃을 수 있어요.

**커밋 로그는 언제 지우나요?** 그 안의 데이터가 모두 SSTable로 플러시되면 해당 커밋 로그 조각(segment)을 재활용하거나 지워요.

(출처: [Cassandra 저장 엔진 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/storage-engine.html))

---

## 14. 읽기 경로에서 블룸 필터는 어떻게 동작하나요? 거짓 양성률과 메모리는 어떻게 계산하나요?

읽기 순서와 "블룸 필터는 위치를 찾는 게 아니라 없는 걸 걸러낸다"는 ⚠️ 검토는 notes에 있어요. (→ [notes.md 4.2](notes.md#42-읽기-경로-read-path))

**동작 원리**
- **m비트 배열**과 **해시 함수 k개**를 준비해요.
- **추가:** 키를 k개 해시 함수에 넣어 나온 k개 위치의 비트를 1로 만들어요.
- **조회:** k개 위치가 **모두 1**이면 "있을 수도 있음", **하나라도 0**이면 "확실히 없음".
- 다른 키들이 우연히 같은 비트들을 1로 만들어 놨으면 **거짓 양성**이 나요. 반대로 넣은 키의 비트는 지워지지 않으니 **거짓 음성은 없어요.**
- 기본 블룸 필터는 **삭제가 안 돼요.** 비트를 0으로 되돌리면 같은 비트를 쓰는 다른 키까지 "없음"이 돼요. SSTable은 불변이라 문제없어요.

**공식** (n = 키 수, m = 비트 수, k = 해시 함수 수)
- 거짓 양성 확률 ≈ (1 − e^(−kn/m))^k
- 최적 해시 함수 수 k = (m/n) · ln 2
- 목표 거짓 양성률 p에 필요한 키당 비트 수 m/n = −log₂(p) / ln 2 ≈ 1.44 · log₂(1/p)

```python
import math, hashlib

def fp_rate(m, n, k):
    """비트 m개, 원소 n개, 해시 함수 k개일 때 거짓 양성 확률(근사)"""
    return (1 - math.exp(-k * n / m)) ** k

def bits_per_key(p):
    """거짓 양성률 p를 맞추는 데 필요한 키당 비트 수 (최적 k 기준)"""
    return -math.log2(p) / math.log(2)

for p in [0.1, 0.01, 0.001]:
    b = bits_per_key(p)
    k = b * math.log(2)
    print(f"p={p:<6} 키당 {b:4.1f}비트, 최적 해시 함수 {k:3.1f}개")

print("키당 10비트, k=7:", round(fp_rate(10, 1, 7), 4))
n = 1_000_000_000
print("키 10억 개, p=1%:", round(n * bits_per_key(0.01) / 8 / 2**30, 2), "GiB")

# 직접 만들어서 측정해 보기
class Bloom:
    def __init__(self, m, k):
        self.m, self.k, self.bits = m, k, bytearray(m)
    def _idx(self, key):
        d = hashlib.sha256(key.encode()).digest()
        h1, h2 = int.from_bytes(d[:8], "big"), int.from_bytes(d[8:16], "big")
        return [(h1 + i * h2) % self.m for i in range(self.k)]   # 이중 해싱
    def add(self, key):
        for i in self._idx(key): self.bits[i] = 1
    def might_contain(self, key):
        return all(self.bits[i] for i in self._idx(key))

n = 100_000
bf = Bloom(m=10 * n, k=7)
for i in range(n): bf.add(f"key{i}")
assert all(bf.might_contain(f"key{i}") for i in range(n))      # 거짓 음성 없음
fp = sum(bf.might_contain(f"other{i}") for i in range(n)) / n
print(f"측정한 거짓 양성률: {fp:.4f}")
```

실행 결과:
```
p=0.1    키당  4.8비트, 최적 해시 함수 3.3개
p=0.01   키당  9.6비트, 최적 해시 함수 6.6개
p=0.001  키당 14.4비트, 최적 해시 함수 10.0개
키당 10비트, k=7: 0.0082
키 10억 개, p=1%: 1.12 GiB
측정한 거짓 양성률: 0.0082
```

**읽는 법**
- 거짓 양성률을 **10배 낮추는 데 키당 약 4.8비트**가 더 들어요.
- 키 크기와 **상관없이** 키당 약 10비트(1.25바이트)면 1% 수준이에요. 키 10억 개에 약 1.1GiB예요.
- 공식(0.0082)과 직접 만든 필터의 측정값(0.0082)이 맞아요. (코드에서는 bytearray로 비트 하나에 1바이트를 썼지만, 확률 계산은 같아요.)
- 코드의 `_idx`는 해시 두 개로 k개 위치를 만드는 **이중 해싱** 기법이에요. 해시 함수를 k번 따로 돌리지 않아도 돼요.

**읽기 경로에서 얼마나 아끼나요?** SSTable이 10개 있고 키가 그중 1개에만 있다면, 블룸 필터 없이는 최악에 10개를 다 봐야 해요. 거짓 양성률 1%면 나머지 9개 중 평균 **0.09개**만 헛걸음해요.

**Cassandra 설정:** `bloom_filter_fp_chance` 기본값은 **0.01**이고, LCS를 쓰는 테이블은 **0.1**이에요(LCS는 원래 한 레벨에서 SSTable 하나만 보면 돼서, → 15번). 블룸 필터는 **힙 밖(off-heap) 메모리**에 둬요. 블룸 필터가 "있을 수도"라고 하면 그다음에 파티션 인덱스(`Index.db` 등)로 실제 위치를 찾아요.

(출처: [Wikipedia: Bloom filter](https://en.wikipedia.org/wiki/Bloom_filter), [Cassandra 블룸 필터 문서](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/bloom_filters.html), [Cassandra 저장 엔진 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/storage-engine.html))

---

## 15. 컴팩션은 왜 필요하고, 어떤 전략이 있나요? 삭제는 어떻게 처리하나요?

notes에는 "쌓인 SSTable을 백그라운드에서 합친다"는 한 줄 보충만 있어요. (→ [notes.md 4.1](notes.md#41-쓰기-경로-write-path--cassandra-구조-기반))

**왜 필요한가요?** SSTable은 불변이라 같은 키를 갱신하면 **새 SSTable에 새 값이 또 쓰여요.** 그대로 두면
- 읽기가 **여러 SSTable**을 뒤져서 합쳐야 해요 (읽기 증폭).
- 옛 값과 삭제된 값이 **디스크를 계속 차지**해요 (공간 증폭).

컴팩션은 여러 SSTable을 **병합 정렬**하듯 합쳐서, 키마다 **가장 최신 값만** 남긴 새 SSTable을 만들고 옛 파일을 지워요. 대신 같은 데이터를 **여러 번 다시 쓰게** 돼요 (쓰기 증폭).

**세 가지 증폭 (RocksDB 문서의 정의)**

| 증폭 | 정의 |
|---|---|
| **쓰기 증폭 (write amplification)** | DB에 쓴 바이트 대비 실제 디스크에 쓴 바이트 비율. 예: 10MB/s 쓰는데 디스크엔 30MB/s → 3 |
| **읽기 증폭 (read amplification)** | 쿼리 하나당 디스크 읽기 횟수 |
| **공간 증폭 (space amplification)** | 실제 데이터 크기 대비 디스크 파일 크기 비율 |

세 가지를 **동시에 최소화할 수는 없고**, 컴팩션 전략이 이 사이에서 어디에 설지를 정해요.

**Cassandra의 컴팩션 전략**

| 전략 | 방식 | 어울리는 곳 | 단점 |
|---|---|---|---|
| **STCS** (Size-Tiered) | 비슷한 크기의 SSTable끼리 모아 합쳐요 | **쓰기 위주** | 한 키가 여러 SSTable에 흩어져 읽기가 느려요. 합칠 때 옛 파일과 새 파일이 동시에 있어 **디스크 공간이 많이 필요**해요. **테이블에 전략을 따로 정하지 않으면 기본값**이에요 |
| **LCS** (Leveled) | 레벨마다 크기가 10배(기본 `fanout_size` 10), SSTable 목표 크기 160MB. L1부터는 같은 레벨 안에서 키 범위가 **겹치지 않아요** | **읽기 위주**. 한 행을 읽을 때 레벨당 SSTable **하나만** 보면 돼요 | 쓰기 증폭이 커서 디스크 I/O와 CPU를 많이 써요. 대신 필요한 여유 디스크는 약 10% |
| **TWCS** (Time Window) | 시간 구간(window)별로 묶고, 구간이 끝나면 **다시는 컴팩션하지 않아요** | **시계열, TTL로 만료되는 데이터**. 통째로 만료된 파일을 쉽게 버려요 | 옛 데이터와 새 데이터가 섞여 들어오면(늦게 도착한 쓰기, 읽기 복구) 효과가 떨어져요. 구간 수는 총 20~30개가 되게 잡으라고 해요 |
| **UCS** (Unified) | 매개변수로 STCS처럼도(T4 등), LCS처럼도(L10 등) 동작하고, 샤딩해서 병렬로 컴팩션해요 | 문서가 **대부분의 작업 부하와 새 테이블에 권장**해요 | 비교적 새 전략이에요 |

**삭제는 어떻게?** SSTable은 불변이라 지울 수가 없어요. 그래서 **삭제도 쓰기**예요. "이 키는 지워졌음"이라는 타임스탬프 붙은 표시, **툼스톤(tombstone)**을 써요. 읽기는 툼스톤보다 옛 값을 무시하고, 컴팩션이 나중에 진짜로 지워요.

**툼스톤의 함정: 좀비 데이터.** 툼스톤을 너무 빨리 지우면, 삭제 당시 죽어 있던 복제본이 돌아와서 옛 값을 "새 데이터"로 착각하고 다른 노드에 다시 퍼뜨려요. 지운 데이터가 **되살아나요.** 그래서 Cassandra는 툼스톤을 **`gc_grace_seconds`(기본 864,000초 = 10일)** 동안은 지우지 않고, 그 안에 **복구(repair)**를 돌려 모든 복제본에 툼스톤을 전달하라고 해요. 8번의 "삭제한 상품이 다시 나타난다"와 같은 종류의 문제예요.

(출처: [Cassandra 컴팩션 개요](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/index.html), [STCS](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/stcs.html), [LCS](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/lcs.html), [TWCS](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/twcs.html), [UCS](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/ucs.html), [툼스톤](https://cassandra.apache.org/doc/latest/cassandra/managing/operating/compaction/tombstones.html), [RocksDB 튜닝 가이드](https://github.com/facebook/rocksdb/wiki/RocksDB-Tuning-Guide))

---

## 16. LSM 트리와 B-트리는 어떻게 다르고, 언제 무엇을 쓰나요?

이 장의 쓰기·읽기 경로는 **LSM 트리**예요. (→ 13번, 14번, 15번) 전통적인 관계형 DB는 주로 **B-트리**를 써요.

| | LSM 트리 | B-트리 |
|---|---|---|
| **쓰기 방식** | 메모리에 모았다가 **순차로** 새 파일에 써요 (덧붙이기) | 디스크의 **해당 페이지를 찾아가 제자리 갱신**해요 (임의 쓰기) |
| **쓰기 속도** | 빨라요. 디스크에 순차 쓰기만 해요 | 상대적으로 느려요. 페이지 단위로 다시 쓰고, WAL도 따로 써요 |
| **읽기** | 멤테이블 + 여러 SSTable을 확인해요. 블룸 필터·컴팩션으로 줄여요 | 트리를 한 번 내려가면 끝. **예측 가능**해요 |
| **범위 조회** | 여러 SSTable의 결과를 합쳐야 해요 | 리프 노드를 따라 순서대로 읽어요 |
| **쓰기 증폭** | 컴팩션 때 같은 데이터를 여러 번 다시 써요 | 작은 변경에도 페이지 전체를 써요 |
| **공간** | 옛 값·툼스톤이 컴팩션 전까지 남아요. 대신 압축이 잘 돼요 | 페이지 안 빈 공간(단편화)이 생겨요 |
| **성능 변동** | 백그라운드 컴팩션이 몰리면 지연이 튈 수 있어요 | 비교적 안정적이에요 |
| **대표 예** | Cassandra, HBase, RocksDB, LevelDB, ScyllaDB | MySQL InnoDB, PostgreSQL 인덱스, 대부분의 RDBMS |

**고르는 기준**
- **쓰기가 압도적으로 많다** (로그, 이벤트, 시계열, 메시지) → LSM
- **읽기 지연이 일정해야 하고, 범위 조회·트랜잭션이 많다** → B-트리
- 실제로는 둘 다 튜닝 폭이 넓어서 "LSM은 쓰기, B-트리는 읽기"는 **경향**일 뿐이에요. LSM도 LCS 같은 전략으로 읽기 쪽으로 옮길 수 있어요. (→ 15번)

**재미있는 예: DynamoDB.** 이름은 Dynamo에서 왔지만, 2022년 USENIX ATC 논문에 따르면 DynamoDB의 저장 노드는 각 파티션 복제본마다 **WAL과 B-트리**를 갖고 있어요. 키-값 저장소라고 꼭 LSM을 쓰는 건 아니에요. (→ 17번)

(출처: [RocksDB 튜닝 가이드](https://github.com/facebook/rocksdb/wiki/RocksDB-Tuning-Guide), [DynamoDB 논문 (USENIX ATC 2022)](https://www.usenix.org/conference/atc22/presentation/elhemali), Martin Kleppmann 『Designing Data-Intensive Applications』 3장 "Comparing B-Trees and LSM-Trees")

---

## 17. 실제 시스템(Dynamo, Cassandra, DynamoDB, Riak)은 이 장의 기술을 어떻게 쓰나요?

이 장의 설계는 **Dynamo 논문 그대로**에 가까워요. 그런데 이름이 비슷한 시스템들도 실제로는 많이 달라요.

| 기술 | Dynamo (2007 논문, Amazon 사내) | Cassandra | DynamoDB (AWS 관리형) | Riak KV |
|---|---|---|---|---|
| **파티션** | 안정 해시 + 가상 노드 | 안정 해시 + 토큰(vnode) | 파티션 단위로 자동 분할 | 안정 해시 + 가상 노드 |
| **복제 방식** | 리더 없음, 선호 목록 N개 | 리더 없음, 데이터센터별 복제 수 | 파티션마다 복제 그룹, **Multi-Paxos로 리더 선출**, 리더가 쓰기 처리 | 리더 없음 |
| **정족수** | (N, R, W), 흔히 (3, 2, 2) | 요청마다 일관성 수준 (ONE, QUORUM, LOCAL_QUORUM, ALL, ANY …) | 쓰기는 복제본 정족수가 WAL에 기록하면 성공. 읽기는 **결과적(기본) / 강한 일관성 선택** | (N, R, W) 설정 |
| **충돌 해소** | 벡터 시계 + 클라이언트 해소 (LWW도 선택 가능) | **LWW** (셀 단위 타임스탬프) | 리전 안에서는 리더가 순서를 정해요. 글로벌 테이블(MREC)은 **LWW** | 벡터 시계 → 2.0부터 **DVV** 권장, 형제(siblings), CRDT |
| **일시적 장애** | 느슨한 정족수 + 단서 후 임시 위탁 | 단서 후 임시 위탁 (단서는 `ANY`에서만 ACK로 인정) | 리더 재선출, 복제본 교체 | 느슨한 정족수 + 단서 후 임시 위탁 |
| **영구 장애** | 머클 트리 반-엔트로피 | 읽기 복구 + `nodetool repair`(머클 트리) | 복제본 자동 교체 (사용자에게 안 보여요) | 읽기 복구 + 머클 트리 기반 AAE(active anti-entropy) |
| **멤버십·장애 감지** | 가십 (매초 무작위 피어) | 가십 (매초) + 파이 누적 장애 감지기 | 관리형 내부 | 가십 (링 상태를 무작위 피어에게 주기적으로 전송) |
| **저장 엔진** | 플러그형 (BDB, MySQL 등) | LSM (커밋 로그, 멤테이블, SSTable) | **WAL + B-트리** | 플러그형 (기본 Bitcask, LevelDB, 메모리 등) |
| **PACELC** (Abadi 2012) | PA/EL | PA/EL | (분류 안 됨) | PA/EL |

**가장 큰 오해: "DynamoDB = Dynamo"가 아니에요.** DynamoDB 논문은 Dynamo를 "전신(predecessor)"이라고 부르고 그 경험을 바탕으로 설계했다고 해요. 하지만 복제 방식은 리더 없는 정족수가 아니라 **파티션마다 리더가 있는 Multi-Paxos**예요. 그래서 강한 일관성 읽기를 **리더에서** 줄 수 있어요. 강한 읽기는 결과적 읽기보다 **비용이 2배**예요(문서: "결과적 일관성 읽기는 강한 일관성 읽기의 절반 비용"). 글로벌 보조 인덱스(GSI)와 스트림은 결과적 일관성 읽기만 지원해요.

**면접에서 쓰는 법:** 이 장의 설계(리더 없음, 정족수, 벡터 시계)는 **"항상 쓸 수 있어야 하는" AP 쪽 설계**예요. 강한 일관성이 필요하다고 하면 리더 기반 복제나 합의 알고리즘(Raft, Paxos)으로 가는 게 자연스러워요. DynamoDB가 바로 그 예예요.

(출처: [Dynamo 논문](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf), [Cassandra Dynamo 아키텍처 문서](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html), [DynamoDB 논문 PDF](https://www.usenix.org/system/files/atc22-elhemali.pdf), [DynamoDB 읽기 일관성 문서](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/HowItWorks.ReadConsistency.html), [Riak 인과 컨텍스트 문서](https://docs.riak.com/riak/kv/latest/learn/concepts/causal-context/index.html), [Riak 결과적 일관성 문서](https://docs.riak.com/riak/kv/latest/learn/concepts/eventual-consistency/index.html), [Riak AAE 문서](https://docs.riak.com/riak/kv/latest/learn/concepts/active-anti-entropy/index.html), [Riak 용어집](https://docs.riak.com/riak/kv/latest/learn/glossary/index.html), [Riak 백엔드 문서](https://docs.riak.com/riak/kv/latest/setup/planning/backend/index.html), [Abadi 2012](https://www.cs.umd.edu/~abadi/papers/abadi-pacelc.pdf))
