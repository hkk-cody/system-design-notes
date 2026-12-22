# Chapter 28. 증권 거래소 (Stock Exchange)

> 출처: https://amritanshuj.github.io/system-design-notes/chapters/ch28.html
> (원서: Alex Xu & Sahn Lam, *System Design Interview – An Insider's Guide Volume 2* 13장 / 번역서 『가상 면접 사례로 배우는 대규모 시스템 설계 기초 2』)
>
> 표기: 본문 = 사이트 내용 정리 · `💡 보충` = 사이트에 없는 내용 추가 · `⚠️ 검토` = 사이트 내용 정정/주의

---

## 들어가며 (Introduction)

이 장에서는 **전자 증권 거래소(electronic stock exchange)**를 설계해요.

거래소의 기본 기능은 **매수자와 매도자를 효율적으로 연결(매칭)**하는 거예요. 대표적인 거래소로 **NYSE**(뉴욕증권거래소), **NASDAQ**(나스닥) 등이 있어요.

![세계 주요 증권 거래소](images/world-stock-exchanges.png)

*세계 주요 거래소를 시가총액 크기(다각형 크기, $2T~$20T)로 표시한 지도예요. NYSE와 NASDAQ이 가장 크고, 한국거래소(Korea Exchange)도 보여요.*

**이 장의 설계 흐름 한눈에 보기**

```
비즈니스 기초(주문·호가·캔들·FIX) → 개략 설계(거래/시장 데이터/보고 3개 흐름)
→ API·데이터 모델(주문서 자료구조) → 상세 설계: 단일 서버 + mmap + 애플리케이션 루프
→ 이벤트 소싱 → 고가용성/장애 내성(Raft) → 매칭 알고리즘·결정론
→ 시장 데이터 최적화(링 버퍼)·멀티캐스트 공정성·코로케이션·보안
```

---

## 1단계: 문제 이해 및 설계 범위 확정 (Understand the Problem and Establish Design Scope)

| 질문 (지원자) | 답변 (면접관) |
|---|---|
| 어떤 증권을 거래하나요? 주식, 옵션, 선물? | 단순화를 위해 **주식만** |
| 어떤 주문 연산을 지원하나요? (주문, 취소, 정정) 지정가·시장가·조건부 주문은요? | **주문 접수와 취소**만. 주문 유형은 **지정가 주문(limit order)**만 고려해요. |
| 시간외 거래(after hours trading)도 지원하나요? | 아니요, **정규 거래 시간**만 |
| 거래소의 기본 기능은? | 클라이언트가 지정가 주문을 내거나 취소하고, **체결 결과를 실시간**으로 받아요. **주문서(order book)도 실시간**으로 볼 수 있어야 해요. |
| 규모는요? | 동시에 거래하는 사용자 **수만 명**, 종목 **약 100개**, 하루 **수십억 건**의 주문. **규정 준수를 위한 위험 점검(risk check)**도 필요해요. |
| 어떤 위험 점검인가요? | 간단한 것만. 예: 한 사용자가 하루에 **애플 주식 100만 주까지만** 거래하도록 제한 |
| 사용자 지갑은 어떻게 다루나요? | 주문 전에 **잔액이 충분한지 확인**해야 해요. 체결 대기 중인 주문에 필요한 자금은 주문이 끝날 때까지 **묶어 둬야(withheld)** 해요. |

### 비기능 요구사항 (Non-functional requirements)

면접관이 말한 규모로 보면 **중소 규모 거래소**를 설계하는 거예요. 그래도 앞으로 종목과 사용자가 늘어날 수 있게 **유연성**을 확보해야 해요.

| 항목 | 내용 |
|---|---|
| **가용성 (Availability)** | 최소 **99.99%**. 다운타임은 평판을 해쳐요. |
| **장애 내성 (Fault tolerance)** | 장애 영향을 줄이려면 장애 내성과 **빠른 복구 메커니즘**이 필요해요. |
| **지연 시간 (Latency)** | 왕복 지연은 **밀리초(ms) 수준**이어야 하고, 특히 **99번째 백분위수(p99)**에 집중해요. p99가 계속 높으면 일부 사용자가 나쁜 경험을 해요. |
| **보안 (Security)** | **계정 관리 시스템**이 필요해요. 법규 준수를 위해 **KYC(Know Your Customer, 고객 신원 확인)**를 지원하고, 공개 자원은 **DDoS**로부터 보호해야 해요. |

### 개략적인 규모 추정 (Back-of-the-envelope estimation)

- 종목 100개, 하루 주문 **10억 건**
- 정규 거래 시간: **09:30 ~ 16:00 (6.5시간)** (미국 동부 시간 기준)
- **QPS** = 10억 / 6.5 / 3600 ≈ **43,000**
- **최대 QPS** = 5 × QPS ≈ **215,000**
- 거래량은 **장 시작 직후**에 훨씬 많아요.

> 💡 **보충:** 계산을 확인하면 1,000,000,000 ÷ 23,400초 ≈ 42,735라서 약 43,000이 맞아요. "최대 = 평균의 5배"는 원서의 가정이에요. 실제 거래량은 **장 시작과 장 마감 직전**에 몰리는 U자 모양을 보이는 경우가 많아요.

---

## 2단계: 개략적 설계안 제시 및 동의 구하기 (Propose High-Level Design and Get Buy-In)

### 비즈니스 기초 지식 (Business Knowledge 101)

**브로커(Broker, 증권사)**는 거래소와 최종 사용자 사이를 중개해요. 예: Robinhood, Fidelity

**기관 고객(Institutional clients)**은 전용 트레이딩 소프트웨어로 **대량**으로 거래해서 특별한 처리가 필요해요. 예를 들어 대량 주문이 시장 가격에 영향을 주지 않도록 **주문을 쪼개서(order splitting)** 내요.

**주문 유형 (Types of orders)**

| 유형 | 설명 |
|---|---|
| **지정가 주문 (Limit order)** | **정해진 가격**에 사거나 팔아요. 바로 체결되지 않을 수도 있고, **일부만 체결(partially matched)**될 수도 있어요. |
| **시장가 주문 (Market order)** | 가격을 지정하지 않아요. **현재 시장 가격으로 즉시** 체결돼요. |

> ⚠️ **검토 (주문 유형):**
> - 지정가 주문은 정확히 "정해진 가격"이 아니라 **"지정한 가격 또는 그보다 유리한 가격"**에 체결돼요. 매수 지정가 $100이면 $99.9에도 체결될 수 있어요.
> - 시장가 주문은 즉시 체결되지만 **체결 가격이 보장되지 않아요.** 호가 잔량이 얇으면 여러 가격대를 훑으면서 예상보다 불리한 가격에 체결될 수 있어요(**슬리피지, slippage**). 아래 "주문서 체결 예시" 그림이 그런 상황이에요.
> - (SEC: "A limit order is an order to buy or sell a stock at a specific price or better." https://www.sec.gov/answers/limit.htm)

**가격 (Prices)**

| 용어 | 설명 |
|---|---|
| **매수 호가 (Bid)** | 매수자가 **사려는** 가격 |
| **매도 호가 (Ask)** | 매도자가 **팔려는** 가격 |

> ⚠️ **검토:** 사이트는 Bid를 "매수자가 사려는 **가장 높은** 가격", Ask를 "매도자가 팔려는 **가장 낮은** 가격"이라고 정의했어요. 그건 **최우선 매수 호가(best bid)**와 **최우선 매도 호가(best ask)**의 정의예요. Bid/Ask 자체는 각 매수/매도 주문의 호가이고, 그중 가장 좋은 값을 best bid/ask라고 해요. 둘의 차이가 **스프레드(bid-ask spread)**예요.

**시세 데이터 등급 (L1, L2, L3)**

미국 시장에는 **L1, L2, L3** 세 등급의 시세(price quote) 데이터가 있어요.

**L1**: **최우선 매수/매도 호가와 수량**만 보여줘요.

![L1 시세](images/l1-price.png)

*애플 주식의 최우선 매도 호가 100.10(1,800주)과 최우선 매수 호가 100.08(2,000주)만 보여요.*

**L2**: **더 많은 가격 단계(price level)**를 보여줘요.

![L2 시세](images/l2-price.png)

*매도 쪽 100.10~100.13, 매수 쪽 100.05~100.08까지 가격 단계별 총 수량을 보여줘요. 가장 먼 가격이 depth(호가 깊이)예요.*

**L3**: 가격 단계와 함께 **각 단계에 줄 서 있는 개별 주문 수량**까지 보여줘요.

![L3 시세](images/l3-price.png)

*100.10 단계의 1,800주가 실제로는 200, 400, 1,100, 100주짜리 개별 주문 4개로 이루어져 있다는 걸 보여줘요.*

> 💡 **보충 (용어):** 업계에서는 L2를 **MBP(Market By Price, 가격별 집계)**, L3를 **MBO(Market By Order, 주문별)** 데이터라고도 불러요. 참고로 미국 나스닥의 전통적인 "Level III"는 원래 **시장 조성자(market maker)가 호가를 입력할 수 있는 권한**까지 포함하는 서비스 이름이었어요(Level II 정보 + 호가 입력·수정 기능, 해당 종목 등록 시장 조성자 전용). 그래서 L3의 의미는 문맥에 따라 다를 수 있어요. (참고: https://achievable.me/define/nasdaq-market-center/) 이 장에서는 원서 정의(주문별 수량)를 따라요.

**캔들스틱 (Candlestick)**

캔들스틱은 일정 구간 동안의 **시가(open), 종가(close), 고가(high), 저가(low)**를 보여줘요.

![캔들스틱](images/candlestick.png)

*몸통(Real Body)은 시가와 종가 사이, 위아래 꼬리(Shadow)는 고가와 저가까지예요. 이 그림은 시가가 종가보다 높으니 하락 캔들이에요.*

> 💡 **보충:** 이 네 값을 줄여서 **OHLC**(Open, High, Low, Close)라고 하고, 거래량(Volume)까지 합쳐 **OHLCV**라고도 해요. 미국식 차트는 보통 상승 = 초록, 하락 = 빨강이고, 한국은 **상승 = 빨강, 하락 = 파랑**이라 반대예요.

**FIX 프로토콜**

**FIX(Financial Information eXchange)**는 증권 거래 정보를 주고받는 프로토콜이고, 대부분의 업체가 써요. 거래 메시지 예시는 이래요.

```
8=FIX.4.2 | 9=176 | 35=8 | 49=PHLX | 56=PERS | 52=20071123-05:30:00.000 | 11=ATOMNOCCC9990900 | 20=3 | 150=E | 39=E | 55=MSFT | 167=CS | 54=1 | 38=15 | 40=2 | 44=15 | 58=PHLX EQUITY TESTING | 59=0 | 47=C | 32=0 | 31=0 | 151=15 | 14=0 | 6=0 | 10=128 |
```

> 💡 **보충 (FIX 메시지 읽는 법):** FIX는 `태그=값` 쌍의 나열이에요. 주요 태그는 이래요.
>
> | 태그 | 의미 | 예시 값 |
> |---|---|---|
> | 8 | BeginString (버전) | FIX.4.2 |
> | 35 | MsgType | 8 = **Execution Report (체결 보고)** |
> | 49 / 56 | 보내는 쪽 / 받는 쪽 ID | PHLX / PERS |
> | 11 | ClOrdID (클라이언트 주문 ID) | |
> | 55 | Symbol | MSFT |
> | 54 | Side | 1 = 매수 |
> | 38 | OrderQty | 15 |
> | 40 | OrdType | 2 = 지정가 |
> | 44 | Price | 15 |
> | 151 / 14 | 미체결 수량 / 누적 체결 수량 | 15 / 0 |
> | 10 | CheckSum | 128 |
>
> 공식 규격: FIX Trading Community (https://www.fixtrading.org/)

> ⚠️ **검토 (예시 메시지):** 위 메시지는 형식을 보여 주는 예시예요. 구분자 `|`를 실제 구분자 SOH(0x01)로 바꿔 계산하면 `BodyLength(9)`는 176이 아니라 **178**, `CheckSum(10)`은 128이 아니라 **126**이 나와요. 헤더 필수 필드인 `MsgSeqNum(34)`도 빠져 있어요. 그대로 보내면 거부되는 메시지라서 태그 읽는 법만 참고하면 돼요. (계산 코드: [answers.md 13번](answers.md#13-fix-프로토콜은-세션을-어떻게-관리하나요-순서-번호-재전송-bodylength와-checksum은-어떻게-동작하나요))

### 개략적 설계 (High-level design)

![개략적 설계](images/high-level-design.png)

*실선(①~⑭)은 거래 흐름(핵심 경로), 긴 점선(M1~M3)은 시장 데이터 흐름, 짧은 점선(R1~R2)은 보고 흐름이에요.*

**거래 흐름 (Trade flow, ①~⑭)**
1. 클라이언트가 **트레이딩 인터페이스**로 주문을 내요.
2. **브로커**가 주문을 거래소로 보내요.
3. 주문은 **클라이언트 게이트웨이(client gateway)**를 통해 거래소로 들어와요. 게이트웨이는 입력 검증, 처리율 제한(rate limit), 인증 등을 하고 주문을 **주문 관리자(order manager)**로 넘겨요.
4. ~ 5. 주문 관리자가 **위험 관리자(risk manager)**가 정한 규칙으로 **위험 점검**을 해요.
6. 위험 점검을 통과하면, 주문 관리자는 **지갑(wallet)**에 주문에 필요한 **자금이 충분한지** 확인해요.
7. ~ 9. 주문이 **매칭 엔진(matching engine)**으로 가요. 매칭이 되면 매칭 엔진은 매수 쪽과 매도 쪽에 하나씩 **체결(execution, fill)** 2개를 내보내요. 두 주문 모두 **순서가 매겨져서(sequenced)** 결과가 결정론적이에요.
10. ~ 14. 체결 결과가 클라이언트에게 돌아가요.

**시장 데이터 흐름 (Market data flow, M1~M3)**
- M1. 매칭 엔진이 만든 **체결 스트림**이 **시장 데이터 게시자(market data publisher)**로 가요.
- M2. 시장 데이터 게시자가 **캔들스틱 차트**(와 주문서)를 만들어 **데이터 서비스(data service)**로 보내요.
- M3. 시장 데이터는 **실시간 분석용 특수 저장소**에 저장되고, 브로커는 데이터 서비스에 연결해서 시장 데이터를 제때 받아요.

**보고 흐름 (Reporter flow, R1~R2)**
- R1. **보고기(reporter)**가 주문과 체결에서 보고에 필요한 필드를 모아요.
- R2. 이를 **DB에 기록**해요. 필드 예: `client_id, price, quantity, order_type, filled_quantity, remaining_quantity`

**거래 흐름만 핵심 경로(critical path)**이고 나머지는 아니에요. 그래서 흐름마다 **지연 시간 요구사항이 달라요.**

#### 거래 흐름 (Trading flow)

거래 흐름은 핵심 경로라서 **저지연에 맞춰 철저히 최적화**해야 해요.

**① 매칭 엔진 (Matching engine)** — 거래 흐름의 심장이에요. **크로스 엔진(cross engine)**이라고도 불러요.

주요 책임:
- **종목별 주문서(order book) 유지**: 종목별 매수/매도 주문 목록
- **매수·매도 주문 매칭**: 매칭 한 번에 매수 쪽과 매도 쪽 **체결(fill) 2개**가 생겨요. **빠르고 정확**해야 해요.
- **체결 스트림을 시장 데이터로 배포**
- 매칭 결과는 **결정론적(deterministic) 순서**로 나와야 해요. 이게 **고가용성의 토대**예요.

**② 시퀀서 (Sequencer)** — 매칭 엔진을 결정론적으로 만드는 핵심 컴포넌트예요. **들어오는 주문(inbound)**과 **나가는 체결(outbound)** 모두에 **순서 ID(sequence ID)**를 찍어요.

![시퀀서](images/sequencer.png)

*주문 관리자 → 입력 시퀀서 → 매칭 엔진, 매칭 엔진 → 출력 시퀀서 → 주문 관리자로 오가는 모든 메시지에 순서 번호가 붙어요.*

순서 ID를 찍는 이유:
- **적시성과 공정성(timeliness and fairness)**: 먼저 온 주문이 먼저 처리돼요.
- **빠른 복구/재생(fast recovery/replay)**: 순서대로 다시 실행하면 같은 상태가 나와요.
- **정확히 한 번(exactly-once) 보장**: 순서 번호로 중복과 누락을 찾아낼 수 있어요.

개념적으로는 **Kafka**를 시퀀서로 쓸 수도 있어요. 사실상 입력/출력 메시지 큐이기 때문이에요. 하지만 **더 낮은 지연**을 위해 직접 구현해요.

**③ 주문 관리자 (Order manager)** — 주문의 **상태**를 관리하고, 매칭 엔진과 주문/체결을 주고받아요.

책임:
- 주문을 **위험 점검**에 보내요. 예: 사용자의 하루 거래량이 100만 주 미만인지 확인
- 사용자 **지갑**에 주문을 실행할 자금이 충분한지 확인해요.
- 주문을 **시퀀서를 거쳐 매칭 엔진**으로 보내요. 대역폭을 줄이려고 **필요한 정보만** 넘겨요.
- 시퀀서로부터 **체결(fill)**을 받아서 클라이언트 게이트웨이를 통해 브로커에게 보내요.

주문 관리자 구현의 가장 큰 어려움은 **상태 전이(state transition) 관리**예요. **이벤트 소싱**이 좋은 해법이에요. (상세 설계에서 다뤄요)

**④ 클라이언트 게이트웨이 (Client gateway)** — 사용자로부터 주문을 받아 주문 관리자로 보내요. 책임은 그림과 같아요.

![클라이언트 게이트웨이](images/client-gateway.png)

*게이트웨이의 기능: 인증(Auth), 입력 검증(Validation), 처리율 제한(Rate Limit), 정규화(Normalization), FIXT 지원*

> 💡 **보충:** **정규화(Normalization)**는 여러 형식으로 들어온 주문을 내부 표준 형식으로 바꾸는 일이에요. **FIXT**는 FIX 5.0부터 분리된 **FIX 세션(전송) 계층 프로토콜**(FIXT.1.1)이에요. FIX 5.0부터 `BeginString(8)`은 `FIXT.1.1`이 되고, 애플리케이션 버전은 `ApplVerID(1128)`로 따로 표시해요. (FIX Trading Community: https://forum.fixtrading.org/t/technical-standard-fix-session-protocol/15159)

클라이언트 게이트웨이도 **핵심 경로**에 있어서 **가볍게** 유지해야 해요.

클라이언트 종류마다 **게이트웨이가 여러 개** 있을 수 있어요. 예를 들어 **코로 엔진(colo engine)**은 브로커가 **거래소 데이터센터 안에 빌린** 트레이딩 엔진 서버예요.

![여러 클라이언트 게이트웨이](images/client-gateways.png)

*거래소 웹/앱은 HTTP로 App/Web 게이트웨이에, 브로커와 API 사용자는 API 게이트웨이(FIX/Non-FIX)에 연결해요. 브로커는 코로 엔진으로 직접 붙기도 해요.*

#### 시장 데이터 흐름 (Market data flow)

**시장 데이터 게시자(MDP, Market Data Publisher)**는 매칭 엔진에서 체결 결과를 받아 **체결 스트림으로 주문서와 캔들스틱 차트를 만들어요.** 이 데이터를 **데이터 서비스**로 보내고, 데이터 서비스는 구독자에게 집계 데이터를 보여줘요.

![시장 데이터 흐름](images/market-data.png)

*MDP가 매칭 엔진의 주문·체결 결과로 종목별 주문서와 캔들스틱 차트를 만들고, 영속화(Persistence)한 뒤 데이터 서비스로 보내요.*

#### 보고 흐름 (Reporting flow)

보고기(reporter)는 핵심 경로는 아니지만 **중요한 컴포넌트**예요.

![보고 흐름](images/reporting-flow.png)

*보고기가 주문 요청(NewOrderReq)과 응답(NewOrderAck, Fill)을 합쳐 체결 보고서(ExecutionReport)를 만들고, 결제·청산(Settlement & Clearing)과 장부(Books & Records)를 거쳐 보고(Reporting)로 보내요.*

**거래 이력, 세금 보고, 규정 준수 보고, 결제(settlement)** 등을 담당해요. 보고 흐름은 **지연 시간보다 정확성과 규정 준수**가 더 중요해요.

> ⚠️ **검토 (그림):** 원서 그림을 그대로 쓴 것인데, 맨 위 화살표 방향이 본문과 반대로 보여요. 본문 설명대로라면 **주문(orders)은 주문 관리자 → 매칭 엔진**으로, **체결/거부(fills/rejects)는 매칭 엔진 → 주문 관리자**로 가야 해요. 또 그림의 "Matching Manager"는 **매칭 엔진(Matching Engine)**을 가리키는 것으로 보면 돼요.

### API 설계 (API Design)

클라이언트는 **브로커를 통해** 거래소와 상호작용해요. 주문 접수, 체결 조회, 시장 데이터 조회, 분석용 과거 데이터 다운로드 등을 해요.

클라이언트 게이트웨이와 브로커 사이는 **RESTful API**로 통신해요. **기관 고객**에게는 저지연 요구를 맞추기 위해 **독점 프로토콜(proprietary protocol)**을 써요.

> ⚠️ **검토:** 실제 거래소와 브로커 사이의 주문 경로는 REST가 아니라 대부분 **FIX**나 거래소 고유의 **바이너리 프로토콜**(예: 나스닥의 OUCH)을 써요. REST는 면접에서 설명하기 쉽게 단순화한 거예요. 사이트도 뒤의 상세 설계에서는 외부 도메인이 **FIX**로 게이트웨이와 통신한다고 해요.

#### 주문 생성 (Create order)

```
POST /v1/order
```

| 파라미터 | 설명 | 타입 |
|---|---|---|
| `symbol` | 종목 기호 | String |
| `side` | buy 또는 sell | String |
| `price` | 지정가 주문의 가격 | Long |
| `orderType` | limit 또는 market (이 설계는 limit만 지원) | String |
| `quantity` | 주문 수량 | Long |

| 응답 필드 | 설명 | 타입 |
|---|---|---|
| `id` | 주문 ID | Long |
| `creationTime` | 시스템이 주문을 만든 시각 | Long |
| `filledQuantity` | 체결된 수량 | Long |
| `remainingQuantity` | 아직 체결되지 않은 수량 | Long |
| `status` | new / canceled / filled | String |
| 나머지 | 입력 파라미터와 같음 | |

#### 체결 조회 (Get execution)

```
GET /execution?symbol={:symbol}&orderId={:orderId}&startTime={:startTime}&endTime={:endTime}
```

| 파라미터 | 설명 | 타입 |
|---|---|---|
| `symbol` | 종목 기호 | String |
| `orderId` | 주문 ID (선택) | String |
| `startTime` | 조회 시작 시각 (epoch) | Long |
| `endTime` | 조회 종료 시각 (epoch) | Long |

응답: `executions` 배열. 각 체결의 속성은 `id`(Long), `orderId`(Long), `symbol`(String), `side`(String), `price`(Long), `orderType`(String), `quantity`(체결 수량, Long)예요.

#### 주문서 조회 (Get order book)

```
GET /marketdata/orderBook/L2?symbol={:symbol}&depth={:depth}
```

- 파라미터: `symbol`(String), `depth`(한쪽당 주문서 깊이, Int)
- 응답: `bids`(가격과 수량 배열), `asks`(가격과 수량 배열)

#### 캔들스틱 조회 (Get candlesticks)

```
GET /marketdata/candles?symbol={:symbol}&resolution={:resolution}&startTime={:startTime}&endTime={:endTime}
```

- 파라미터: `symbol`(String), `resolution`(캔들 하나의 구간 길이, 초 단위, Long), `startTime`/`endTime`(epoch, Long)
- 응답: `candles` 배열. 각 캔들은 `open`, `close`, `high`, `low`(모두 Double)

> ⚠️ **검토 (타입 불일치):** 원서 API를 그대로 옮기면서 타입이 섞여 있어요.
> - 주문/체결의 `price`는 **Long**(고정소수점 정수, 예: 100.08 → 10008)인데, 캔들의 가격은 **Double**이에요. 금융 가격은 부동소수점 오차를 피하려고 **정수(최소 호가 단위 배수)**로 통일하는 게 안전해요. 데이터 모델의 `Candlestick` 클래스도 `long`을 써요.
> - `orderId`가 체결 조회 파라미터에서는 **String**, 응답에서는 **Long**이에요. 한 가지로 맞추는 게 맞아요.
> - 주문 생성은 `/v1/order`인데 다른 API에는 버전(`/v1`)이 없어요.

### 데이터 모델 (Data models)

거래소의 주요 데이터는 세 가지예요.
1. **상품(product), 주문(order), 체결(execution)**
2. **주문서(order book)**
3. **캔들스틱 차트(candlestick chart)**

#### 상품, 주문, 체결 (Product, order, execution)

- **상품(Product)**: 거래 종목의 속성(상품 유형, 거래 기호, UI 표시 기호 등). **자주 바뀌지 않고** 주로 UI 표시에 써요.
- **주문(Order)**: 매수/매도 **지시**
- **체결(Execution)**: 매칭된 **결과(outbound)**

![상품·주문·체결 데이터 모델](images/product-order-execution-data-model.png)

*주문 1건은 상품 1개를 가리키고, 체결은 0~n건 생길 수 있어요(부분 체결). 가격·수량은 long 정수로, 상품에는 호가 단위(tickSize)와 거래 단위(lotSize)가 있어요.*

주문과 체결은 세 흐름 모두에 등장해요.
- **핵심 경로**에서는 고성능을 위해 **메모리에서** 처리해요. 저장과 복구는 **시퀀서**에서 해요.
- **보고기**는 보고용으로 주문과 체결을 **DB에 기록**해요.
- 체결은 **시장 데이터**로 전달돼서 주문서와 캔들스틱 차트를 재구성하는 데 쓰여요.

#### 주문서 (Order book)

주문서는 한 종목의 매수/매도 주문 목록을 **가격 단계별로 정리**한 거예요. 효율적인 자료구조는 다음을 만족해야 해요.

- **상수 시간 조회**: 특정 가격 단계의 수량, 또는 가격 단계 사이의 수량 조회
- 빠른 **추가/체결/취소**
- **최우선 매수/매도 호가** 조회
- **가격 단계 순회**

**주문서 체결 예시**

![주문서 체결 예시](images/order-book-execution.png)

*2,700주 매수 시장가 주문이 들어오면 최우선 매도 단계 100.10의 주문 4개(200+400+1,100+100=1,800주)를 모두 체결하고, 다음 단계 100.11의 첫 주문 900주까지 체결해요.*

이 큰 주문을 처리하고 나면 최우선 매도 호가가 100.10 → 100.11로 올라가서 **가격이 오르고 매수-매도 스프레드가 넓어져요**(0.02 → 0.03).

**주문서 구현 의사 코드**

```java
class PriceLevel {
    private Price limitPrice;
    private long totalVolume;
    private List<Order> orders;
}

class Book<Side> {
    private Side side;
    private Map<Price, PriceLevel> limitMap;
}

class OrderBook {
    private Book<Buy> buyBook;
    private Book<Sell> sellBook;
    private PriceLevel bestBid;
    private PriceLevel bestOffer;
    private Map<OrderID, Order> orderMap;
}
```

더 효율적으로 만들려면 일반 리스트 대신 **이중 연결 리스트(doubly-linked list)**를 써요.

| 연산 | 시간 복잡도 | 이유 |
|---|---|---|
| **새 주문 추가** | O(1) | 리스트 **꼬리(tail)**에 붙이면 돼요. |
| **주문 매칭** | O(1) | 리스트 **머리(head)**에서 지우면 돼요. |
| **주문 취소** | O(1) | `orderMap`으로 주문을 O(1)에 찾고, 주문이 **이전 원소에 대한 참조**를 갖고 있어서 O(1)에 삭제해요. |

![주문서 구현](images/order-book-impl.png)

*가격(키)별 PriceLevel이 연결돼 있고, 각 단계의 주문은 이중 연결 리스트로 이어져 있어요. ① 100.07에 새 매수 주문을 꼬리에 추가, ② 100.08의 머리 주문 매칭 후 제거, ③ orderMap으로 100.06의 400주 주문을 찾아 리스트에서 바로 제거해요.*

이 자료구조는 시장 데이터 서비스에서 **주문서를 재구성할 때**도 써요.

> ⚠️ **검토 (최우선 호가 갱신):** `limitMap`이 일반 해시맵이면 특정 가격 조회는 O(1)이지만, **최우선 호가 단계가 비었을 때 다음 최우선 가격을 찾는 건 O(1)이 아니에요.** 해시맵은 정렬돼 있지 않기 때문이에요. 실무 구현은 보통 ① **정렬된 맵**(레드-블랙 트리, Java `TreeMap`: O(log n)), 또는 ② 가격이 호가 단위(tick)로 이산적이라는 점을 이용해 **가격 → 배열 인덱스**로 매핑한 배열을 써서 다음 단계를 빠르게 찾아요.

#### 캔들스틱 차트 (Candlestick chart)

캔들스틱 데이터는 **시장 데이터 서비스**에서 일정 시간 구간의 처리 결과를 바탕으로 계산해요.

```java
class Candlestick {
    private long openPrice;
    private long closePrice;
    private long highPrice;
    private long lowPrice;
    private long volume;
    private long timestamp;
    private int interval;
}

class CandlestickChart {
    private LinkedList<Candlestick> sticks;
}
```

> ⚠️ **검토:** 사이트는 캔들을 "구간 안의 **주문(orders)**을 처리해서" 계산한다고 했어요. 시가·고가·저가·종가·거래량은 접수된 주문이 아니라 **실제 체결(executions/trades)**로 계산해요. 체결되지 않은 주문은 가격에 반영되지 않아요.

**메모리를 너무 많이 쓰지 않기 위한 최적화**
- **미리 할당한 링 버퍼(ring buffer)**에 캔들을 담아서 메모리 할당 횟수를 줄여요.
- 메모리에 두는 캔들 수를 **제한**하고 나머지는 **디스크에 저장**해요.

실시간 분석에는 **인메모리 칼럼형 DB**(예: **KDB**, kdb+)를 써요. 장 마감 후에는 데이터를 **과거 데이터용 DB(historical database)**에 영속화해요.

---

## 3단계: 상세 설계 (Design Deep Dive)

현대 거래소의 흥미로운 점은, 다른 소프트웨어와 달리 **보통 모든 걸 거대한 서버 한 대에서** 돌린다는 거예요. 자세히 살펴봐요.

> ⚠️ **검토:** "보통 모든 걸 서버 한 대에서"는 과장이에요. 정확히는 **핵심 경로(게이트웨이 일부·주문 관리·시퀀서·매칭 엔진)**를 한 서버에 모아 네트워크 홉을 없애는 설계가 저지연 거래소에서 흔하다는 뜻이에요. 실제 거래소는 **종목 그룹별로 매칭 엔진을 샤딩**해서 여러 서버에 나누고, 각 서버마다 대기(standby) 복제본을 둬요. 사이트도 마무리에서 "모든 거래소가 그런 건 아니다"라고 정정해요.

### 성능 (Performance)

거래소는 평균만이 아니라 **모든 백분위수에서** 지연 시간이 좋아야 해요.

**지연 시간을 줄이는 방법**
1. **핵심 경로의 작업 수를 줄인다.**
2. 각 작업에 드는 시간을 줄인다. **네트워크/디스크 사용을 줄이거나** 작업 실행 시간 자체를 줄여요.

1번을 위해 핵심 경로에서 부수적인 책임을 모두 걷어냈어요. **로깅조차 빼서** 최적의 지연 시간을 확보해요.

원래 설계대로라면 병목은 **서비스 간 네트워크 지연**과 **시퀀서의 디스크 사용**이에요. 그 구조로는 종단 간 지연이 **수십 밀리초(ms)**인데, 목표는 **수십 마이크로초(μs)**예요.

그래서 **모든 걸 서버 한 대에 넣고**, 프로세스끼리 **mmap을 이벤트 저장소**로 써서 통신해요.

![mmap 버스](images/mmap-bus.png)

*서버 한 대 안에서 주문 관리자, 매칭 엔진, 시장 데이터 게시자가 각자 애플리케이션 루프를 돌고, mmap을 공용 버스로 보고기·로깅·위험 점검·포지션 관리 컴포넌트와 데이터를 주고받아요.*

**애플리케이션 루프 (Application loop)**

또 다른 최적화는 **애플리케이션 루프**예요. 핵심 작업을 실행하는 `while` 루프를 **같은 CPU 코어에 고정(pinning)**해서 **컨텍스트 스위칭**을 피해요.

![애플리케이션 루프](images/application-loop.png)

*주문 관리자 안에서 입력 스레드가 주문을 넘겨주면, CPU 1번에 고정된 애플리케이션 루프 스레드가 주문 상태를 갱신하고 출력 스레드로 넘겨요.*

애플리케이션 루프를 쓰면 **락 경합(lock contention)**도 없어요. 상태를 단일 스레드가 처리하니 여러 스레드가 같은 자원을 두고 싸우지 않기 때문이에요.

> 💡 **보충:** CPU 고정만으로는 OS가 다른 작업을 그 코어에 올리는 걸 완전히 막지 못해요. 실무에서는 Linux `isolcpus`/`cpuset`으로 코어를 **격리**하고, 루프를 **바쁜 대기(busy-spin)**로 돌려 잠들지 않게 하는 기법을 함께 써요. 이런 단일 스레드 + 링 버퍼 설계의 유명한 사례가 **LMAX 거래소**의 Disruptor예요. (Martin Fowler, "The LMAX Architecture": https://martinfowler.com/articles/lmax.html)

**mmap 동작 방식**

**mmap**은 디스크의 파일을 애플리케이션 메모리에 매핑하는 **UNIX 시스템 콜**이에요.

한 가지 요령은 파일을 **`/dev/shm`**에 만드는 거예요. "shared memory(공유 메모리)"의 약자로, 이렇게 하면 **디스크 접근이 전혀 없어요.**

> ⚠️ **검토 (/dev/shm):** `/dev/shm`은 메모리 기반 파일 시스템(**tmpfs**)이라 디스크 접근이 없는 건 맞아요. 하지만 그만큼 **서버가 재부팅되거나 전원이 나가면 데이터가 모두 사라져요.** (POSIX 공유 메모리 객체는 "시스템이 종료될 때까지" 존재하는 커널 지속성만 가져요: https://man7.org/linux/man-pages/man7/shm_overview.7.html) 그래서 이 설계에서 내구성은 디스크가 아니라 뒤에 나오는 **다른 서버로의 복제(Raft 등)**에 기대야 해요.

### 이벤트 소싱 (Event sourcing)

이벤트 소싱은 디지털 지갑 장(27장)에서 자세히 다뤘어요.

한마디로, **현재 상태를 저장하는 대신 변경 불가능한 상태 전이(이벤트)**를 저장하는 거예요.

![이벤트 소싱 비교](images/event-sourcing.png)

*왼쪽(전통 방식)은 주문 상태를 V1(New) → V2(Filled)로 덮어쓰고, 오른쪽(이벤트 소싱)은 NewOrderEvent(100), OrderFilledEvent(101) 이벤트를 순서대로 쌓아요.*

- **왼쪽**: 전통적인 스키마
- **오른쪽**: 이벤트 소싱 스키마

**지금까지의 설계**

![지금까지의 설계](images/design-so-far.png)

*외부 도메인은 FIX, 내부 거래 도메인은 SBE로 인코딩해요. 게이트웨이가 NewOrderEvent를 mmap 이벤트 저장소에 넣으면, 매칭 엔진이 이를 끌어와 처리하고 OrderFilledEvent를 다시 저장소에 넣어요. 시장 데이터 게시자와 보고기도 저장소를 구독해요.*

- 외부 도메인은 **FIX 프로토콜**로 클라이언트 게이트웨이와 통신해요.
- 주문 관리자가 **새 주문 이벤트(NewOrderEvent)**를 받아 검증하고 내부 상태에 추가한 뒤 **매칭 코어(matching core)**로 보내요.
- 주문이 매칭되면 **OrderFilledEvent**가 생성돼 mmap으로 전달돼요.
- 다른 컴포넌트들은 **이벤트 저장소를 구독**하고 각자 할 일을 처리해요.

**추가 최적화:** 주문 관리자를 **라이브러리로 패키징**해서 모든 컴포넌트가 사본을 가져요. 주문 관리를 위한 추가 호출이 필요 없어요.

> 💡 **보충 (SBE):** 그림의 **SBE(Simple Binary Encoding)**는 FIX Trading Community가 만든 **저지연용 바이너리 인코딩**이에요. 텍스트 기반 FIX(`태그=값`)보다 파싱이 훨씬 빨라서 내부 메시지에 써요. (https://www.fixtrading.org/standards/sbe/)

이 설계에서 **시퀀서**는 더 이상 이벤트 저장소가 아니라 **단일 작성자(single writer)**가 돼요. 이벤트에 순서를 매긴 뒤 이벤트 저장소로 넘겨요.

![시퀀서 상세](images/sequencer-deep-dive.png)

*① 게이트웨이와 매칭 엔진이 각자 링 버퍼에 쓰고 ② 시퀀서가 링 버퍼에서 데이터를 끌어와 ③ 순서를 매겨 mmap 이벤트 저장소에 기록해요.*

> 💡 **보충:** 쓰는 쪽을 **하나(single writer)**로 두면 여러 작성자 사이의 락이나 경쟁이 필요 없어서, 순서가 자연스럽게 하나로 정해지고 빠르기도 해요.

### 고가용성 (High availability)

목표는 **99.99%** 가용성이에요. 하루에 **8.64초**만 다운될 수 있어요.

이를 위해 거래소 구조에서 **단일 장애 지점(SPOF)**을 찾아내요.
- 매칭 엔진 같은 핵심 서비스에 **대기(stand-by) 백업 인스턴스**를 둬요.
- **장애 감지와 백업으로의 장애 조치(failover)를 적극적으로 자동화**해요.

클라이언트 게이트웨이 같은 **무상태 서비스**는 서버를 늘려서 쉽게 수평 확장할 수 있어요.

**상태 유지 컴포넌트**는, 리더가 아닌 인스턴스도 **입력 이벤트는 처리하되 출력 이벤트는 발행하지 않는** 방식으로 대기해요.

![리더 선출 (hot/warm)](images/leader-election.png)

*Hot 매칭 엔진은 NewOrderEvent를 처리하고 OrderFilledEvent를 발행해요. Warm 매칭 엔진도 같은 NewOrderEvent를 받아 상태를 똑같이 만들지만, 결과는 발행하지 않아요.*

주 복제본(primary)이 죽었는지는 **하트비트(heartbeat)**로 감지해요.

이 방식은 **서버 한 대 안에서만** 통해요. 범위를 넓히려면 **서버 전체를 hot/warm 복제본**으로 두고 장애 시 그쪽으로 넘기면 돼요.

복제본 사이에 이벤트 저장소를 복제할 때는 빠른 통신을 위해 **신뢰성 있는 UDP(reliable UDP)**를 쓸 수 있어요.

> 💡 **보충:** Warm 인스턴스가 같은 입력으로 같은 상태를 만들 수 있는 건 앞에서 본 **시퀀서 + 결정론적 매칭 엔진** 덕분이에요. 같은 순서의 입력을 넣으면 항상 같은 결과가 나오니까, 대기 인스턴스가 주 인스턴스와 **상태를 완벽히 일치**시킬 수 있어요. 이를 **상태 기계 복제(state machine replication)**라고 해요.

### 장애 내성 (Fault tolerance)

warm 인스턴스까지 모두 죽으면 어떻게 할까요? 가능성은 낮지만 대비해야 해요.

대형 기술 기업들은 자연재해 등에 대비해 **핵심 데이터를 여러 도시의 데이터센터에 복제**해요.

**고려할 질문**
- 주 인스턴스가 죽으면 **언제, 어떻게** 백업으로 넘길까?
- 백업 인스턴스 중 **리더를 어떻게 고를까?**
- **복구 목표 시간(RTO, Recovery Time Objective)**은 얼마인가?
- **어떤 기능을 복구**해야 하나? **기능을 줄인 상태(degraded)로** 운영할 수 있나?

**대응 방법**
- **버그** 때문에 주 인스턴스와 복제본이 **같이** 죽을 수 있어요. **카오스 엔지니어링(chaos engineering)**으로 이런 엣지 케이스와 최악의 결과를 미리 드러내요.
- 처음에는 시스템의 장애 양상을 충분히 알 때까지 **수동으로 장애 조치**를 해도 돼요.
- 주 인스턴스가 죽었을 때 어떤 복제본이 리더가 될지는 **리더 선출(leader election)**(예: **Raft**)로 정해요.

**서버 간 복제 예시**

![서버 간 복제](images/replication-across-servers.png)

*리더의 이벤트 저장소가 AppendEntries RPC로 다른 서버 4대의 이벤트 저장소에 같은 이벤트를 복제해요(총 5대).*

**리더 선출 임기(term) 예시**

![리더 선출 임기](images/leader-election-terms.png)

*Raft는 시간을 임기(term)로 나눠요. 각 임기는 선거로 시작하고, 리더가 뽑히면 정상 운영을 해요. Term 4처럼 표가 갈리면(split vote) 리더 없이 끝나고 다음 임기에서 다시 선거해요.*

Raft의 자세한 동작은 Raft 공식 사이트(https://raft.github.io/)와 논문 *In Search of an Understandable Consensus Algorithm*을 참고하면 돼요.

> ⚠️ **검토 (링크 누락):** 사이트 본문은 "For details on how Raft works, check this out"이라고만 하고 **링크가 빠져 있어요.** 위의 Raft 공식 사이트로 대신했어요.

마지막으로 **손실 허용 범위(loss tolerance)**도 정해야 해요. 데이터를 얼마나 잃어도 되는지에 따라 **백업 주기**가 정해져요.

거래소에서는 **데이터 손실이 용납되지 않아요.** 그래서 백업을 자주 하고 **Raft의 복제**로 데이터 손실 확률을 낮춰요.

> 💡 **보충 (RTO와 RPO):** "얼마나 빨리 복구하나"가 **RTO**라면, 사이트가 말한 "얼마나 잃어도 되나"는 **RPO(Recovery Point Objective, 복구 목표 시점)**예요. 거래소는 RPO = 0(손실 없음)을 목표로 해요. Raft는 과반수에 복제된 뒤에만 커밋하므로, 노드 5대면 **2대가 동시에 죽어도** 커밋된 데이터를 잃지 않아요.

### 매칭 알고리즘 (Matching algorithms)

매칭이 어떻게 동작하는지 의사 코드로 살펴봐요.

```java
Context handleOrder(OrderBook orderBook, OrderEvent orderEvent) {
    if (orderEvent.getSequenceId() != nextSequence) {
        return Error(OUT_OF_ORDER, nextSequence);
    }

    if (!validateOrder(symbol, price, quantity)) {
        return ERROR(INVALID_ORDER, orderEvent);
    }

    Order order = createOrderFromEvent(orderEvent);
    switch (msgType):
        case NEW:
            return handleNew(orderBook, order);
        case CANCEL:
            return handleCancel(orderBook, order);
        default:
            return ERROR(INVALID_MSG_TYPE, msgType);
}

Context handleNew(OrderBook orderBook, Order order) {
    if (BUY.equals(order.side)) {
        return match(orderBook.sellBook, order);
    } else {
        return match(orderBook.buyBook, order);
    }
}

Context handleCancel(OrderBook orderBook, Order order) {
    if (!orderBook.orderMap.contains(order.orderId)) {
        return ERROR(CANNOT_CANCEL_ALREADY_MATCHED, order);
    }
    removeOrder(order);
    setOrderStatus(order, CANCELED);
    return SUCCESS(CANCEL_SUCCESS, order);
}

Context match(OrderBook book, Order order) {
    Quantity leavesQuantity = order.quantity - order.matchedQuantity;
    Iterator<Order> limitIter = book.limitMap.get(order.price).orders;
    while (limitIter.hasNext() && leavesQuantity > 0) {
        Quantity matched = min(limitIter.next.quantity, order.quantity);
        order.matchedQuantity += matched;
        leavesQuantity = order.quantity - order.matchedQuantity;
        remove(limitIter.next);
        generateMatchedFill();
    }
    return SUCCESS(MATCH_SUCCESS, order);
}
```

**흐름 정리**
1. **순서 ID 확인**: 기대한 다음 순서 번호가 아니면 `OUT_OF_ORDER` 오류
2. **주문 검증**: 종목, 가격, 수량이 유효한지
3. 메시지 유형에 따라 **신규(NEW)**는 매칭, **취소(CANCEL)**는 주문서에서 제거
4. 매수 주문은 **매도 주문서**와, 매도 주문은 **매수 주문서**와 매칭해요.
5. 취소하려는 주문이 `orderMap`에 없으면 **이미 체결된 것**이라 취소할 수 없어요.

이 매칭 알고리즘은 같은 가격 단계 안에서 **FIFO(먼저 온 주문 먼저)**로 매칭 대상을 정해요.

> ⚠️ **검토 (의사 코드의 단순화):** 원서 의사 코드라 개념 설명용으로는 괜찮지만, 그대로 구현하면 틀려요.
> - `limitMap.get(order.price)`로 **주문 가격과 정확히 같은 단계만** 찾아요. 실제로는 매수 주문이면 **최우선 매도 호가부터 주문 가격 이하인 모든 단계**를 차례로 훑어야 해요. (위 "2,700주 매수" 예시처럼 여러 단계에 걸쳐 체결)
> - `min(..., order.quantity)`는 **남은 수량(`leavesQuantity`)**과 비교해야 해요. 이미 일부 체결된 뒤에도 원래 수량과 비교하면 과다 체결이 생겨요.
> - 상대 주문이 **일부만 체결**돼도 `remove`로 통째로 지워요. 남은 수량은 줄여서 남겨둬야 해요.
> - `limitIter.next`를 여러 번 부르면 실제 이터레이터에서는 **매번 다음 원소로 넘어가요.** 한 번만 꺼내 변수에 담아야 해요.
> - 매칭 후 **남은 수량을 주문서에 새로 올리는(rest)** 단계가 빠져 있어요.

> 💡 **보충 (매칭 우선순위):** 이 방식을 **가격-시간 우선(price-time priority)**이라고 해요. 더 좋은 가격이 먼저, 같은 가격이면 먼저 들어온 주문이 먼저 체결돼요. 주식 시장에서 가장 흔하고, 일부 선물·옵션 시장은 같은 가격의 주문들에 수량 비율대로 나눠 주는 **프로라타(pro-rata)** 방식을 쓰기도 해요.

### 결정론 (Determinism)

**기능적 결정론(functional determinism)**은 앞에서 쓴 **시퀀서 기법**으로 보장돼요. 이벤트가 **실제로 언제 일어났는지는 중요하지 않아요.** 순서만 같으면 결과가 같아요.

![결정론](images/determinism.png)

*위는 실제 시간에 띄엄띄엄 일어난 이벤트, 아래는 같은 이벤트를 몰아서 재생한 것이에요. 순서가 같으니 결과도 같아요.*

**지연 시간 결정론(latency determinism)**은 지속적으로 추적해야 해요. **p99나 p99.99 지연 시간**을 모니터링해서 계산해요.

지연 시간이 튀는 원인으로는 Java 같은 언어의 **가비지 컬렉션(GC)** 이벤트가 있어요.

> 💡 **보충:** 그래서 저지연 Java 시스템은 객체를 미리 할당해 **재사용**하고(링 버퍼가 그 예예요), 핵심 경로에서 새 객체를 거의 만들지 않아 GC 자체를 피해요. 또는 ZGC 같은 **저지연 GC**를 쓰거나 C++/Rust처럼 GC가 없는 언어를 쓰기도 해요.

### 시장 데이터 게시자 최적화 (Market data publisher optimizations)

시장 데이터 게시자는 매칭 엔진에서 체결 결과를 받아 **주문서와 캔들스틱 차트를 재구성**해요.

메모리가 무한하지 않으니 **캔들 일부만** 보관해요. 클라이언트는 원하는 **세분화 수준(granularity)**을 고를 수 있고, 더 세밀한 정보는 **더 비쌀** 수 있어요.

![시장 데이터 게시자](images/market-data-publisher.png)

*1분·1시간·1일 캔들스틱을 각각 링 버퍼에 담아 최근 100틱만 메모리에 두고, 나머지는 영속화(Persistence)해요.*

**링 버퍼(ring buffer, 원형 버퍼)**는 머리와 꼬리가 이어진 **고정 크기 큐**예요. 공간을 **미리 할당**해서 할당이 일어나지 않아요. 이 자료구조는 **락 프리(lock-free)**이기도 해요.

링 버퍼를 더 최적화하는 기법으로 **패딩(padding)**이 있어요. **순서 번호(sequence number)가 다른 데이터와 같은 캐시 라인에 놓이지 않게** 해줘요.

> ⚠️ **검토 (링 버퍼와 락 프리):** 링 버퍼라는 자료구조 자체가 자동으로 락 프리인 건 아니에요. **단일 생산자-단일 소비자(SPSC)**나 "각 시퀀스 카운터는 한 스레드만 쓴다(single writer)" 같은 설계에서 **메모리 배리어**(생산자가 여럿이면 **CAS**)로 구현했을 때 락 없이 동작하는 거예요. LMAX Disruptor가 대표적인 예예요. (Martin Fowler, "The LMAX Architecture": https://martinfowler.com/articles/lmax.html)

> 💡 **보충 (거짓 공유):** 패딩이 필요한 이유는 **거짓 공유(false sharing)** 때문이에요. CPU 캐시는 64바이트 같은 **캐시 라인** 단위로 움직여요. 서로 다른 코어가 쓰는 변수가 같은 캐시 라인에 있으면, 서로 관계없는 값을 바꿔도 캐시 라인이 계속 무효화돼서 느려져요.

### 시장 데이터의 공정한 배포와 멀티캐스트 (Distribution fairness of market data and multicast)

구독자들이 데이터를 **동시에** 받게 해야 해요. 누군가 먼저 받으면 중요한 시장 정보를 먼저 알게 되고, 이를 **시장 조작**에 이용할 수 있기 때문이에요.

이를 위해 구독자에게 데이터를 보낼 때 **신뢰성 있는 UDP 기반 멀티캐스트(multicast)**를 써요.

데이터 전송 방식은 세 가지예요.

| 방식 | 설명 |
|---|---|
| **유니캐스트 (Unicast)** | 출발지 하나 → 목적지 하나 |
| **브로드캐스트 (Broadcast)** | 출발지 하나 → **서브넷 전체** |
| **멀티캐스트 (Multicast)** | 출발지 하나 → **여러 서브넷에 걸친 특정 호스트 집합** |

이론상 멀티캐스트를 쓰면 모든 구독자가 데이터를 **동시에** 받아요.

하지만 UDP는 **신뢰성이 없어서** 일부 구독자에게 데이터가 도착하지 않을 수 있어요. **재전송(retransmission)**을 붙여서 보완할 수 있어요.

> ⚠️ **검토 (멀티캐스트):**
> - 사이트는 "인터넷으로 데이터를 보내는 세 가지 방법"이라고 했지만, **IP 멀티캐스트는 공용 인터넷에서는 대부분 라우팅되지 않아요.** 거래소 시세 멀티캐스트는 **거래소 데이터센터(코로케이션)나 전용 회선** 같은 사설 네트워크 안에서 써요. (NANOG 운영자 논의, 2018: https://seclists.org/nanog/2018/Jul/505)
> - 멀티캐스트의 핵심은 "다른 서브넷"이 아니라 **그룹에 가입(join)한 수신자에게만** 보낸다는 점이에요. 같은 서브넷 안에서도 쓸 수 있어요.
> - 전송 방식에는 **애니캐스트(anycast)**도 있어요(가장 가까운 한 곳으로 전달).

> 💡 **보충 (신뢰성 있는 UDP 실무):** 거래소 시세 피드는 보통 메시지에 **순서 번호**를 붙여 보내고, 수신자가 번호가 빈 걸 발견하면 별도 **재전송 서버**에 요청해서 채워요. 예로 나스닥의 **MoldUDP64** 프로토콜이 있어요(UDP 멀티캐스트로 한 번만 송신하고, 빠진 패킷은 Re-request 서버에 요청하면 유니캐스트로 다시 받아요. ITCH 시세 피드가 이 위에서 전달돼요. 규격: https://www.finra.org/sites/default/files/2024-03/moldudp64.pdf). 같은 피드를 **A/B 두 경로로 중복 전송**해서 유실을 줄이기도 해요.

### 코로케이션 (Colocation)

거래소는 브로커가 자기 서버를 **거래소와 같은 데이터센터에 둘 수 있게(colocate)** 해줘요.

이렇게 하면 **지연 시간이 크게 줄어들어요.** 일종의 **VIP 서비스**라고 볼 수 있어요.

> 💡 **보충:** 코로케이션 고객끼리 공정하도록, 일부 거래소는 고객 랙까지의 **케이블 길이를 똑같이 맞춰서** 거리 차이로 생기는 지연 차이를 없애요. 예: Cboe는 고객 위치와 관계없이 동일한 길이의 광섬유 스풀을 써요. (https://www.cboe.com/document/tech-spec/content/technical-specifications/cboe-titanium-cboe-futures-exchange-connectivity-manual/ordering-cross-connects-to-cboe/latency-equalization)

### 네트워크 보안 (Network Security)

거래소에는 인터넷에 노출된 서비스가 있어서 **DDoS**가 과제예요. 대응 방법은 이래요.

| 방법 | 설명 |
|---|---|
| **공개/비공개 서비스 분리** | 공개 서비스와 데이터를 비공개 서비스와 **격리**해서, DDoS 공격이 가장 중요한 고객에게 영향을 주지 않게 해요. |
| **캐시 계층** | 자주 바뀌지 않는 데이터를 캐시에 저장해요. |
| **URL 강화** | `https://my.website.com/data?from=123&to=456`보다 `https://my.website.com/data/recent`가 나아요. 앞의 것은 **쿼리 값을 바꿔 가며 캐시를 우회**하기 쉽고, 뒤의 것은 **캐시하기 좋아요.** |
| **허용/차단 목록** | 효과적인 **allowlist/blocklist** 메커니즘이 필요해요. |
| **처리율 제한** | **rate limiting**으로 DDoS를 완화해요. (→ 4장 처리율 제한 장치) |

---

## 4단계: 마무리 (Wrap Up)

그 밖의 흥미로운 점:
- 모든 거래소가 **모든 걸 큰 서버 한 대에** 두는 건 아니지만, 여전히 그렇게 하는 곳도 있어요.
- 현대 거래소는 점점 **클라우드 인프라**를 더 많이 쓰고, 주문서를 유지하지 않으려고 **자동화된 시장 조성자(AMM, Automatic Market Maker)**를 쓰기도 해요.

> ⚠️ **검토 (AMM):** **AMM**은 Uniswap 같은 **탈중앙화 거래소(DEX, 암호화폐)**에서 쓰는 방식이에요. 주문서 대신 **유동성 풀과 가격 공식**(예: x·y=k)으로 가격을 정해요(Uniswap 문서: https://developers.uniswap.org/docs/get-started/concepts/how-uniswap-works). NYSE·NASDAQ 같은 **전통 증권 거래소는 여전히 주문서 기반 매칭**을 써요. "현대 거래소 전반이 AMM으로 간다"고 이해하면 안 돼요. 클라우드 도입도 일부 거래소의 흐름이고, 초저지연이 필요한 핵심 매칭은 여전히 자체 데이터센터에서 운영하는 경우가 많아요.

---

## 핵심 정리

- 거래소의 핵심은 **매칭 엔진**이에요. 종목별 **주문서**를 유지하고, 매수·매도를 매칭해 **체결 2건(fill)**을 만들고, 결과를 **결정론적 순서**로 내보내요.
- **시퀀서**가 모든 입력 주문과 출력 체결에 **순서 ID**를 찍어요. 이 덕분에 **공정성, 재생을 통한 빠른 복구, 정확히 한 번 처리**가 가능해요.
- 흐름은 셋이에요. **거래 흐름**(핵심 경로, 초저지연), **시장 데이터 흐름**(주문서·캔들 배포), **보고 흐름**(정확성·규정 준수 우선).
- 시세는 **L1(최우선 호가) → L2(가격 단계별) → L3(주문별)**로 세밀해져요. 캔들스틱은 체결 기준 **OHLC**예요.
- **주문서 자료구조**: 가격 단계별 **이중 연결 리스트** + `orderMap`으로 추가·매칭·취소를 O(1)에 처리해요. 다음 최우선 가격을 빨리 찾으려면 **정렬 맵이나 가격 인덱스 배열**이 필요해요.
- 저지연을 위해 핵심 경로를 **서버 한 대**에 모으고, **mmap(`/dev/shm`) 이벤트 저장소**로 통신하고, **CPU에 고정된 단일 스레드 애플리케이션 루프**로 컨텍스트 스위칭과 락 경합을 없애요. 목표는 ms → **μs**예요.
- **이벤트 소싱 + 단일 작성자 시퀀서** 구조라서, **hot/warm** 인스턴스가 같은 이벤트로 같은 상태를 유지하고 하트비트로 장애를 감지해 넘겨받아요.
- 서버·데이터센터 수준의 장애 내성은 **Raft 리더 선출과 복제**로 해결해요. **RTO**와 손실 허용 범위(**RPO = 0**)를 정의해야 해요.
- 매칭은 **가격-시간 우선(FIFO)**이에요. **지연 시간 결정론**은 p99/p99.99로 추적하고 **GC 같은 지연 급증 요인**을 없애요.
- 시장 데이터는 **링 버퍼(미리 할당 + 패딩)**로 최적화하고, **신뢰성 있는 UDP 멀티캐스트**로 공정하게 배포해요. **코로케이션**은 지연을 줄이는 VIP 서비스이고, DDoS는 **격리·캐시·URL 설계·허용/차단 목록·처리율 제한**으로 막아요.
