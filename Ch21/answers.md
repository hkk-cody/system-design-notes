# Chapter 21 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 메시지 큐: [19장 정리](../Ch19/notes.md) · 시계열 DB: [20장 정리](../Ch20/notes.md) · 메시지 중복·유실: [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요)

---

## 1. 이벤트 시각은 어디서 찍어야 하나요? 클라이언트 시계가 틀리거나 조작되면 어떻게 하나요?

이벤트 시각과 처리 시각의 정의, 장단점, "정확성 때문에 이벤트 시각을 쓴다"는 결정은 notes에 있어요. (→ [notes.md 「시간 (Time)」](notes.md#시간-time))

notes의 단점 칸에 "클라이언트 시계가 틀리거나 조작될 수 있다"고 적혀 있는데, 그래서 실무에서는 **타임스탬프 후보가 여러 개**라는 점부터 알아두면 좋아요.

**클릭 하나에 붙을 수 있는 시각들**

| 시각 | 누가 찍나요 | 장점 | 단점 |
|---|---|---|---|
| **클라이언트 시각** | 브라우저·앱 SDK | 실제 클릭 순간에 가장 가까워요 | 기기 시계가 틀릴 수 있고, 사용자가 값을 바꿀 수 있어요. 오프라인으로 모았다가 나중에 보내면 몇 시간 늦게 와요 |
| **서버 수신 시각** | 클릭을 받는 광고 서버(로그를 쓰는 서버) | 우리가 관리하는 시계라 믿을 만해요 | 네트워크 지연만큼 늦어요. 서버 시계도 NTP로 맞춰야 해요 |
| **Kafka 레코드 시각** | 생산자(`CreateTime`) 또는 브로커(`LogAppendTime`) | 토픽 설정 `message.timestamp.type`으로 고를 수 있어요 | 로그 감시자(Log Watcher)가 파일을 늦게 읽으면 그만큼 늦은 값이 돼요 |
| **처리 시각** | 집계 서버 | 가장 단순해요 | notes에 나온 대로 부정확해요 |

**실무에서 흔한 조합**
- 원시 이벤트에 **클라이언트 시각과 서버 수신 시각을 둘 다** 저장해요. 원시 데이터를 남겨 두는 이유(재계산·디버깅)와도 맞아요.
- 집계에 쓸 이벤트 시각은 **서버 수신 시각**을 기본으로 하고, 클라이언트 시각은 분석·부정 탐지용 보조 값으로 쓰는 경우가 많아요. 과금 기준을 사용자가 바꿀 수 있는 값에 두면 안 되기 때문이에요.
- 클라이언트 시각을 꼭 써야 하면 **서버 시각과 차이가 일정 범위를 넘을 때** 서버 시각으로 바꾸거나, 의심 이벤트로 표시해요. 미래 시각은 특히 위험해요. 워터마크는 "지금까지 본 최대 이벤트 시각"으로 만들기 때문에, 그 입력의 워터마크가 한 번에 앞으로 가서 뒤따르는 정상 이벤트가 "늦은 이벤트"가 될 수 있어요. (→ [2번](#2-flink에서-워터마크는-실제로-어떻게-만들어지고-전파되나요-조용한-파티션이-하나-있으면-왜-집계가-멈추나요))
- Kafka도 비슷한 안전장치가 있어요. `CreateTime`을 쓸 때 메시지 시각이 브로커 시각보다 너무 이르거나(`message.timestamp.before.max.ms`) 너무 늦으면(`message.timestamp.after.max.ms`) 메시지를 거절해요.

> 💡 보충: 예전 Flink에는 이벤트 시각, 처리 시각 외에 **수집 시각(ingestion time)**이라는 세 번째 모드가 있었어요. 소스에 들어온 순간을 이벤트 시각처럼 쓰는 방식이에요. Flink 1.12부터 기본 모드가 이벤트 시각으로 바뀌었고, 수집 시각을 쓰려면 워터마크 전략을 직접 지정하라고 안내해요. 또 Flink의 Kafka 소스는 별도 설정이 없으면 **Kafka 레코드에 들어 있는 타임스탬프**를 이벤트 시각으로 써요. 로그 줄 안의 `click_timestamp`를 쓰려면 직접 꺼내도록 설정해야 해요.

(출처: [Apache Kafka 토픽 설정 문서](https://kafka.apache.org/documentation/#topicconfigs_message.timestamp.type), [Flink 1.12 릴리스 노트](https://nightlies.apache.org/flink/flink-docs-release-1.12/release-notes/flink-1.12.html), [Flink Kafka 커넥터 문서](https://nightlies.apache.org/flink/flink-docs-stable/docs/connectors/datastream/kafka/))

---

## 2. Flink에서 워터마크는 실제로 어떻게 만들어지고 전파되나요? 조용한 파티션이 하나 있으면 왜 집계가 멈추나요?

사이트의 워터마크(윈도를 늘린 부분)와 엔진의 워터마크(이벤트 시각의 진행 표시)가 어떻게 다른지는 notes의 검토 블록에 있어요. (→ [notes.md 「워터마크 (Watermark)」](notes.md#워터마크-watermark))

여기서는 **엔진 안에서 워터마크가 어떻게 흘러가는지**를 정리해요.

**1) 만들기**
- 가장 흔한 전략은 `forBoundedOutOfOrderness(지연 한도)`예요. "순서가 뒤바뀌어도 이 한도 안에서만 늦게 온다"고 가정해요.
- Flink 구현(`BoundedOutOfOrdernessWatermarks`)은 지금까지 본 **최대 이벤트 시각 − 지연 한도 − 1ms**를 워터마크로 내보내요.
- 워터마크는 이벤트마다가 아니라 **주기적으로** 내보내요. 기본 주기(`pipeline.auto-watermark-interval`)는 **200ms**예요. 값이 이전보다 커질 때만 내보내요.

**2) 윈도 발화**
- Flink의 시간 윈도는 끝이 열린 구간 `[시작, 끝)`이에요. 워터마크가 **끝 − 1ms 이상**이 되면 윈도를 계산해요.
- 위 공식의 "−1ms"와 합치면, **최대 이벤트 시각이 "윈도 끝 + 지연 한도"에 닿는 순간** 윈도가 닫힌다고 이해하면 돼요.

**3) 전파: 입력이 여러 개면 최솟값**
- 연산자에 입력이 여러 개(예: Kafka 파티션 여러 개, 상류 병렬 인스턴스 여러 개)면 연산자의 워터마크는 **모든 입력 워터마크 중 최솟값**이에요.
- 가장 느린 입력이 전체 진행을 결정해요. 하나라도 "아직 10:00까지만 봤다"고 하면 10:01 윈도는 닫을 수 없어요. 그 입력에서 10:00대 이벤트가 더 올 수 있기 때문이에요.

**4) 조용한 파티션 문제**

| 상황 | 결과 |
|---|---|
| 파티션 12개 중 1개에 이벤트가 안 들어와요 (예: 새벽 시간대 지역 토픽, 키 분포가 고르지 않음) | 그 파티션의 워터마크가 멈춰요 → **최솟값이 멈춰요** → 모든 윈도가 안 닫혀요 |
| 소스 병렬도가 파티션 수보다 커요 | 파티션을 하나도 못 받은 소스 인스턴스가 워터마크를 붙잡아요. Flink 문서는 이 경우 자동으로 idle 상태가 되지 않으니 병렬도를 줄이거나 idle 시간 제한을 두라고 해요 |

해결책은 `withIdleness(시간)`이에요. 정해진 시간 동안 이벤트가 없는 입력을 **idle로 표시**해서 최솟값 계산에서 빼요. 이벤트가 다시 오면 다시 계산에 들어가요.

반대 문제도 있어요. 한 파티션만 **훨씬 앞서가면** 다른 파티션을 기다리는 동안 열린 윈도 상태가 계속 쌓여요. `withWatermarkAlignment`는 앞서간 소스·분할(split)의 소비를 잠시 멈춰서 차이를 일정 범위로 묶어요. 새 소스 API(FLIP-27)에서만 동작해요.

**광고 클릭 시스템에 대입하면**
- 1번의 미래 시각 이벤트 하나가 들어오면 그 입력의 워터마크가 크게 앞으로 가요. Kafka 소스처럼 **파티션별로** 워터마크를 만들면 최솟값 규칙 덕분에 전체가 끌려가지는 않아요. 하지만 파티션이 하나뿐이거나, 여러 파티션을 합친 **뒤에** 워터마크를 만들면 전체 워터마크가 그 값까지 뛰어서 이후 정상 이벤트가 모두 늦은 이벤트가 돼요. 미래 윈도에 쓸데없는 상태도 생겨요. 그래서 타임스탬프 검증이 워터마크보다 먼저예요.
- 지연 한도는 notes 표처럼 정확도와 지연의 트레이드오프예요. 요구사항이 "종단 간 수 분"이니, 늦게 오는 이벤트 분포(예: 99.9 백분위 지연)를 측정해서 그보다 약간 크게 잡는 게 일반적이에요.

(출처: [Flink: Generating Watermarks](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/event-time/generating_watermarks/), [Flink 소스 코드 BoundedOutOfOrdernessWatermarks.java](https://github.com/apache/flink/blob/master/flink-core/src/main/java/org/apache/flink/api/common/eventtime/BoundedOutOfOrdernessWatermarks.java), [Flink 소스 코드 PipelineOptions.java](https://github.com/apache/flink/blob/master/flink-core/src/main/java/org/apache/flink/configuration/PipelineOptions.java), [Flink Kafka 커넥터 문서 「Idleness」](https://nightlies.apache.org/flink/flink-docs-stable/docs/connectors/datastream/kafka/))

---

## 3. 워터마크가 지난 뒤에 도착한 이벤트는 어떻게 처리하나요? allowed lateness와 사이드 출력은 무엇인가요?

"워터마크로 줄이고, 남은 건 하루 끝 대사로 바로잡는다"는 사이트의 결론과 allowed lateness의 기본값이 0이라는 점은 notes에 있어요. (→ [notes.md 「워터마크 (Watermark)」](notes.md#워터마크-watermark))

엔진에서는 늦은 이벤트를 **세 단계 방어선**으로 다뤄요.

| 단계 | 언제 도착한 이벤트 | 처리 |
|---|---|---|
| **① 워터마크 지연 한도** | 윈도 끝 + 지연 한도 전 | 정상 집계. 윈도가 아직 안 닫혔어요 |
| **② allowed lateness** | 워터마크가 윈도 끝을 지났지만, 끝 + 허용 지연 전 | 윈도 상태를 **지우지 않고 남겨 뒀다가** 이벤트를 더하고 **다시 발화(late firing)**해요. 결과가 갱신돼요 |
| **③ 사이드 출력 (side output)** | 끝 + 허용 지연 이후 | 윈도 상태가 이미 지워졌어요. 그냥 버리지 않고 `sideOutputLateData`로 **별도 스트림**에 모아요 |
| **④ 일일 대사** | ③으로 빠진 것까지 | 원시 데이터로 다시 계산해서 바로잡아요 (→ [10번](#10-대사reconciliation는-무엇을-어떤-기준으로-비교하나요-차이를-찾으면-집계-db는-어떻게-고치나요)) |

Flink 문서는 늦은 발화로 나온 결과를 **이전 계산의 갱신 결과**로 다뤄야 하고, 하류에서 같은 윈도 결과가 여러 번 올 수 있다고 경고해요. 그래서 notes의 멱등 보충처럼 집계 DB는 `(ad_id, click_minute, filter_id)` 키로 **덮어쓰기(upsert)**해야 해요. 누적(`count += n`)하면 늦은 발화 때마다 값이 부풀어요.

아래 코드는 1분 텀블링 윈도에 지연 한도 15초, 허용 지연 30초를 둔 흐름을 흉내 내요.

```python
# 이벤트 시각 기준 1분 텀블링 윈도 + 워터마크(지연 한도 15초) + allowed lateness(30초) + 사이드 출력
WINDOW, BOUND, LATENESS = 60, 15, 30

# (도착 순서대로) 광고 ID, 이벤트 시각(초)
arrivals = [("ad1", 5), ("ad1", 30), ("ad2", 50), ("ad1", 62), ("ad1", 58),   # 58초는 순서가 뒤바뀐 이벤트
            ("ad2", 80), ("ad1", 76), ("ad1", 40), ("ad2", 95), ("ad1", 110),  # 40초는 늦게 온 이벤트
            ("ad1", 20), ("ad2", 130), ("ad1", 140)]                             # 20초는 너무 늦은 이벤트

windows, fired, max_ts, wm = {}, set(), float("-inf"), float("-inf")
for ad, ts in arrivals:
    start = ts // WINDOW * WINDOW
    end = start + WINDOW
    if wm >= end + LATENESS:                       # 정리까지 끝난 윈도 → 사이드 출력으로
        print(f"  [사이드 출력] {ad}@{ts}s: 윈도 [{start},{end}) 이미 정리됨")
    else:
        key = (start, ad)
        windows[key] = windows.get(key, 0) + 1
        if start in fired:                         # 이미 결과를 냈던 윈도 → 갱신 결과
            print(f"  [늦은 발화] [{start},{end}) {ad}={windows[key]} (이전 결과를 덮어써야 해요)")
    max_ts = max(max_ts, ts)
    wm = max_ts - BOUND                            # Flink 구현은 여기서 1ms를 더 빼요
    for s in sorted({k[0] for k in windows}):
        if s not in fired and wm >= s + WINDOW:    # 워터마크가 윈도 끝을 지나면 발화
            fired.add(s)
            res = {a: c for (st, a), c in sorted(windows.items()) if st == s}
            print(f"워터마크 {wm}s → 윈도 [{s},{s + WINDOW}) 발화: {res}")
```

실행 결과:
```
워터마크 65s → 윈도 [0,60) 발화: {'ad1': 3, 'ad2': 1}
  [늦은 발화] [0,60) ad1=4 (이전 결과를 덮어써야 해요)
  [사이드 출력] ad1@20s: 윈도 [0,60) 이미 정리됨
워터마크 125s → 윈도 [60,120) 발화: {'ad1': 3, 'ad2': 2}
```

**읽는 법**
- 58초 이벤트는 62초보다 늦게 왔지만 워터마크(47초)가 아직 60초 전이라 **정상 집계**돼요. 지연 한도의 역할이에요.
- 40초 이벤트는 윈도 [0,60)이 이미 발화된 뒤에 왔어요. 워터마크 65초가 아직 60+30=90초 전이라 **늦은 발화**로 ad1이 3 → 4로 갱신돼요.
- 20초 이벤트가 올 때 워터마크는 95초예요. 90초를 넘었으니 윈도 상태가 정리됐고 **사이드 출력**으로 빠져요.

**사이드 출력을 어떻게 쓰나요?**
- 버리지 말고 원시 데이터와 같이 저장하거나 별도 토픽에 써요. 늦은 이벤트 비율을 지표로 보면 지연 한도를 조정할 근거가 돼요.
- 양이 적으면 대사 단계에서 한꺼번에 반영하고, 과금 마감 전이라면 해당 분의 집계를 **재계산해서 덮어써요.**

> 💡 보충: 허용 지연을 길게 잡으면 그동안 **모든 윈도 상태를 메모리(상태 저장소)에 들고 있어야** 해요. 광고 200만 개 × 필터 조합 × 열린 윈도 수만큼 상태가 커지니, 허용 지연은 "몇 분" 정도로 두고 그보다 늦은 것은 사이드 출력 + 대사로 넘기는 게 보통이에요.

(출처: [Flink: Windows 「Allowed Lateness」, 「Getting late data as a side output」](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/operators/windows/))

---

## 4. 슬라이딩 윈도는 어떻게 효율적으로 계산하나요? 텀블링·슬라이딩·세션 윈도는 각각 어디에 쓰나요?

네 가지 윈도의 정의, 엔진마다 "슬라이딩/호핑" 이름이 다르다는 점은 notes에 있어요. (→ [notes.md 「집계 윈도 (Aggregation window)」](notes.md#집계-윈도-aggregation-window)) 처리율 제한기에서 본 고정 윈도·이동 윈도와 같은 아이디어예요. (→ [4장 답변 5번](../Ch4/answers.md#5-이동-윈도-로그와-이동-윈도-카운터는-경계-문제를-어떻게-해결하나요-정확도와-메모리는-어떻게-다른가요))

**슬라이딩 윈도가 비싼 이유**
- "크기 M분, 이동 간격 1분"이면 이벤트 하나가 **M개의 윈도**에 동시에 속해요. Flink 문서도 이동 간격이 크기보다 작으면 원소가 여러 윈도에 들어간다고 설명해요.
- 윈도마다 따로 세면 같은 클릭을 M번 세는 셈이에요. M=60이면 60배 일이에요.

**해결: 1분 버킷(pane)을 만들고 더하고 빼기**
- 먼저 **1분 텀블링 윈도**로 광고별 분당 클릭 수를 만들어요. 이건 어차피 API 1 때문에 필요해요.
- 슬라이딩 결과는 "최근 M개 버킷의 합"이에요. 새 1분을 **더하고**, 가장 오래된 1분을 **빼면** 돼요.
- notes의 결함 내성 그림에서 스냅숏에 **분 단위 클릭 수까지 저장**하는 이유가 바로 이 "빼기" 때문이에요. (→ [notes.md 「결함 내성」](notes.md#결함-내성-fault-tolerance))

```python
# "최근 3분간 상위 2개 광고"를 1분마다 계산: 분 단위 버킷(pane)을 더하고 빼는 방식
from collections import Counter, deque
import heapq

M, N = 3, 2
per_minute = [                          # 1분 텀블링 윈도 결과 (분 → 광고별 클릭 수)
    {"ad1": 1, "ad2": 4, "ad3": 2},
    {"ad1": 3, "ad3": 2},
    {"ad1": 2, "ad2": 1, "ad3": 1},
    {"ad2": 5, "ad3": 1},
    {"ad1": 3, "ad3": 4},
]

panes, total = deque(), Counter()
for minute, counts in enumerate(per_minute, start=1):
    panes.append(counts)
    total.update(counts)                # 새 1분을 더하고
    if len(panes) > M:
        total.subtract(panes.popleft()) # 가장 오래된 1분을 빼요
    top = heapq.nsmallest(N, ((-c, ad) for ad, c in total.items() if c > 0))  # 동점이면 ID순
    print(f"{minute}분 끝: 최근 {len(panes)}분 합계 {dict(sorted(total.items()))} → 상위 {N}: {[(ad, -c) for c, ad in top]}")
```

실행 결과:
```
1분 끝: 최근 1분 합계 {'ad1': 1, 'ad2': 4, 'ad3': 2} → 상위 2: [('ad2', 4), ('ad3', 2)]
2분 끝: 최근 2분 합계 {'ad1': 4, 'ad2': 4, 'ad3': 4} → 상위 2: [('ad1', 4), ('ad2', 4)]
3분 끝: 최근 3분 합계 {'ad1': 6, 'ad2': 5, 'ad3': 5} → 상위 2: [('ad1', 6), ('ad2', 5)]
4분 끝: 최근 3분 합계 {'ad1': 5, 'ad2': 6, 'ad3': 4} → 상위 2: [('ad2', 6), ('ad1', 5)]
5분 끝: 최근 3분 합계 {'ad1': 5, 'ad2': 6, 'ad3': 6} → 상위 2: [('ad2', 6), ('ad3', 6)]
```

**읽는 법:** 4분 끝에는 1분 버킷을 빼서 ad2가 1위로 올라와요. 매분 하는 일은 "버킷 하나 더하기 + 하나 빼기 + 상위 N 고르기"뿐이라 M이 커져도 이벤트를 다시 세지 않아요.

> 💡 보충: 더하고 빼기는 **합계·개수처럼 뺄 수 있는(invertible) 집계**에서만 돼요. 최댓값, 고유 사용자 수(HyperLogLog)처럼 뺄 수 없는 집계는 버킷 M개를 매번 다시 합치거나(HyperLogLog는 합치기가 돼요) 트리 형태로 미리 묶어 둬요.

**어떤 윈도를 어디에 쓰나요**

| 윈도 | 이 시스템에서의 쓰임 | 비고 |
|---|---|---|
| **텀블링 1분** | API 1(광고별 분당 클릭 수), 모든 집계의 기본 단위 | 이 결과를 시간·일 단위로 굴려 올리면(roll-up) 긴 기간 조회도 빨라요. 20장의 다운샘플링과 같은 생각이에요 (→ [20장 「다운샘플링」](../Ch20/notes.md#다운샘플링-down-sampling)) |
| **슬라이딩(호핑) M분/1분** | API 2(최근 M분 상위 N개) | 위처럼 1분 버킷 위에서 계산 |
| **세션** | 이 장의 요구사항에는 없어요 | "한 사용자가 한 번 방문하는 동안 몇 번 클릭했나", 클릭 후 일정 시간 안의 전환(conversion) 분석 같은 **사용자 행동 분석**에 써요. 활동 사이 간격(gap)으로 윈도를 나누고, Flink는 가까운 윈도를 **병합**해요 |

(출처: [Flink: Windows](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/operators/windows/))

---

## 5. Kafka 트랜잭션(read-process-write)은 내부적으로 어떻게 동작하나요? 어디까지 보장하고 무엇은 보장하지 않나요?

두 번째 메시지 큐가 원자적 커밋을 위해 있다는 점, read-process-write 패턴의 개념은 notes에 있어요. (→ [notes.md 「개략적 설계안」](notes.md#개략적-설계안-high-level-design)) 멱등 생산자와 `read_committed`의 기본은 19장에 있어요. (→ [19장 「정확히 한 번」](../Ch19/notes.md#정확히-한-번-exactly-once))

여기서는 **한 번의 트랜잭션 안에서 실제로 무슨 일이 일어나는지**를 정리해요.

**구성 요소**

| 이름 | 역할 |
|---|---|
| **`transactional.id`** | 생산자의 고정 이름. 재시작해도 같은 값을 써야 이전 트랜잭션을 정리할 수 있어요 |
| **트랜잭션 코디네이터** | 브로커 중 하나. 트랜잭션 상태를 내부 토픽(트랜잭션 로그)에 기록해요 |
| **에포크(epoch)** | 같은 `transactional.id`로 새 생산자가 등록할 때마다 1씩 올라가요. **옛 생산자(좀비)**의 요청은 거절돼요 |
| **트랜잭션 마커** | 커밋/중단 시 참여한 모든 파티션에 쓰는 표시. 애플리케이션에는 안 보여요 |

**집계 서비스 한 바퀴**
1. `beginTransaction()`
2. 메시지 큐 1에서 클릭을 읽고 1분 집계를 계산해요.
3. 결과를 메시지 큐 2에 `send()`해요. 아직 커밋 전이에요.
4. `sendOffsetsToTransaction(읽은 오프셋, 소비자 그룹 정보)`로 **입력 오프셋 커밋도 같은 트랜잭션**에 넣어요.
5. `commitTransaction()` → 코디네이터가 마커를 쓰면 출력과 오프셋이 **함께** 보이게 돼요. 중간에 죽으면 둘 다 없던 일이 돼요.

**소비자 쪽**
- `isolation.level=read_committed`인 소비자는 **열린 트랜잭션의 메시지는 기다리고, 중단된 트랜잭션의 메시지는 걸러요.**
- 기본값은 `read_uncommitted`예요. DB Writer에 `read_committed`를 **직접 설정하지 않으면** 중단된 결과까지 읽어서 exactly-once가 깨져요.

**자주 걸리는 설정과 비용**

| 항목 | 내용 |
|---|---|
| `transaction.timeout.ms` (생산자) | 기본 60초. 이 시간 안에 끝나지 않으면 코디네이터가 중단시켜요 |
| `transaction.max.timeout.ms` (브로커) | 기본 15분. 생산자 값이 이보다 크면 요청이 실패해요 |
| 처리량 비용 | 트랜잭션 비용은 메시지 수와 무관하게 커밋마다 들어요. 그래서 커밋을 자주 하면 처리량이 줄고, 드물게 하면 하류가 그만큼 늦게 봐요. Confluent 글은 1KB 메시지·100ms 커밋 간격에서 처리량 감소가 약 3%였다고 적어요 |

**보장하지 않는 것**
- 보장 범위는 **Kafka에서 읽어 Kafka에 쓰는 것**까지예요. Confluent 글도 처리 중에 다른 저장소에 영향을 주면 이 API만으로는 exactly-once가 안 된다고 해요.
- 그래서 이 설계는 집계 DB 직전에 **큐 2 + 멱등 DB Writer**를 둬요. DB Writer가 `read_committed`로 읽고, `(ad_id, click_minute, filter_id)` 키로 덮어쓰면 재시작해도 결과가 같아요.
- 집계 노드 메모리의 **중간 상태**(분이 끝나지 않은 카운트)도 Kafka 트랜잭션 밖이에요. 그건 6번의 체크포인트가 담당해요.

> 💡 보충: 초기 Kafka EOS는 입력 파티션마다 생산자를 따로 둬야 해서 생산자 수가 많아지는 문제가 있었어요. Kafka 2.5의 KIP-447부터는 `sendOffsetsToTransaction`에 **소비자 그룹 메타데이터**를 넘겨 좀비를 걸러내므로, 인스턴스(스레드)당 생산자 하나로 충분해요.

(출처: [KIP-98](https://cwiki.apache.org/confluence/display/KAFKA/KIP-98+-+Exactly+Once+Delivery+and+Transactional+Messaging), [Confluent: Transactions in Apache Kafka](https://www.confluent.io/blog/transactions-apache-kafka/), [KIP-447](https://cwiki.apache.org/confluence/display/KAFKA/KIP-447%3A+Producer+scalability+for+exactly+once+semantics), [Confluent: Simplified, Robust Exactly-Once Semantics in Kafka 2.5](https://www.confluent.io/blog/simplified-robust-exactly-one-semantics-in-kafka-2-5/), [Kafka 소스 코드 ProducerConfig.java](https://github.com/apache/kafka/blob/trunk/clients/src/main/java/org/apache/kafka/clients/producer/ProducerConfig.java))

---

## 6. Flink는 종단 간 exactly-once를 어떻게 구현하나요? 체크포인트와 2단계 커밋 싱크는 무엇인가요?

스냅숏 + 오프셋으로 복구한다는 notes 내용, Flink 체크포인트가 Chandy-Lamport 변형이라는 보충, 사이트의 "분산 트랜잭션" 방식은 notes에 있어요. (→ [notes.md 「결함 내성」](notes.md#결함-내성-fault-tolerance), [notes.md 「데이터 중복 제거」](notes.md#데이터-중복-제거-data-deduplication))

종단 간 exactly-once는 **세 구간**이 모두 맞아야 해요.

| 구간 | 필요한 것 | Flink에서 |
|---|---|---|
| **소스** | 다시 읽을 수 있어야 해요 | Kafka 오프셋을 **체크포인트에 같이 저장**해요. Kafka에 커밋하는 오프셋은 모니터링용일 뿐이에요 |
| **처리 중 상태** | 상태와 오프셋이 같은 시점이어야 해요 | **체크포인트**: 소스가 스트림에 배리어(barrier)를 끼워 보내고, 각 연산자는 배리어가 지나갈 때 상태를 저장해요 |
| **싱크** | 출력도 체크포인트와 함께 확정돼야 해요 | **2단계 커밋(2PC) 싱크** |

**2단계 커밋 싱크의 흐름** (Flink 공식 블로그 기준)
1. **트랜잭션 시작:** 체크포인트 사이에 나오는 출력은 열린 트랜잭션 안에 써요. Kafka라면 Kafka 트랜잭션이에요.
2. **사전 커밋(pre-commit):** 배리어가 싱크에 도착해 상태를 저장할 때 버퍼를 비우고 트랜잭션을 "커밋 직전" 상태로 둬요. 다음 트랜잭션을 새로 열어요.
3. **커밋:** 모든 연산자의 체크포인트가 끝났다는 알림을 JobManager가 보내면 그때 실제로 커밋해요.
4. **실패:** 사전 커밋이 하나라도 실패하면 모두 중단(abort)해요. 사전 커밋 후 커밋 전에 죽으면, 복구할 때 체크포인트에 저장해 둔 트랜잭션 정보로 **다시 커밋**해요. 그래서 커밋은 멱등해야 해요.

**이 시스템에 대입하면**
- 사이트 그림의 "결과 전송 + 오프셋 저장 + ack를 하나의 분산 트랜잭션으로"가 바로 이 구조예요. 오프셋은 체크포인트에, 결과는 Kafka 트랜잭션에 있고, 체크포인트 완료가 둘을 함께 확정해요.
- **대가는 지연이에요.** 결과는 다음 체크포인트가 끝나야 `read_committed` 소비자에게 보여요. 체크포인트 간격이 2분이면 집계 결과도 최대 2분 더 늦어요. 요구사항이 "종단 간 수 분"이라 받아들일 수 있는 범위예요. (→ [16번](#16-실제-회사는-광고-이벤트-집계를-어떻게-구현했나요-uber-사례))

**Flink KafkaSink 설정 체크리스트** (Flink Kafka 커넥터 문서)
- 체크포인트를 켜야 해요. 기본 보장은 `NONE`이에요.
- `DeliveryGuarantee.EXACTLY_ONCE` + `setTransactionalIdPrefix(...)`. 접두어는 **같은 Kafka 클러스터의 작업마다 달라야** 해요.
- Kafka 생산자의 `transaction.timeout.ms`를 **최대 체크포인트 시간 + 최대 재시작 시간보다 넉넉히** 크게 잡아요. 그 전에 Kafka가 미커밋 트랜잭션을 만료시키면 **데이터가 유실**될 수 있어요. 동시에 5번의 브로커 상한(기본 15분)도 넘으면 안 돼요.
- 하류 소비자는 `read_committed`로 읽어요.

> 💡 보충: 블로그에 나온 `TwoPhaseCommitSinkFunction`은 Flink 1.4(2017년 12월)에 들어왔어요. Flink 2.0에서는 `SinkFunction` 계열 API가 제거됐고, 새 Sink API(Sink V2)의 커미터(committer)가 같은 원리를 담당해요. 이름은 바뀌어도 "체크포인트 때 사전 커밋, 완료 알림 후 커밋"이라는 원리는 같아요.

> 💡 보충: 외부 DB가 트랜잭션을 지원하지 않으면 2PC 싱크를 쓸 수 없어요. 그때는 **at-least-once + 멱등 쓰기**(결정적인 키로 upsert)가 현실적인 대안이에요. notes의 "하류가 멱등하면 분산 트랜잭션이 필요 없다"는 메모가 이 뜻이에요.

(출처: [Flink 블로그: An Overview of End-to-End Exactly-Once Processing in Apache Flink](https://flink.apache.org/2018/02/28/an-overview-of-end-to-end-exactly-once-processing-in-apache-flink-with-apache-kafka-too/), [Flink Kafka 커넥터 문서 「Fault Tolerance」](https://nightlies.apache.org/flink/flink-docs-stable/docs/connectors/datastream/kafka/), [Flink 2.0 릴리스 노트](https://nightlies.apache.org/flink/flink-docs-release-2.0/release-notes/flink-2.0/))

---

## 7. 클릭 자체가 중복되면(더블 클릭, 클라이언트 재전송) 어떻게 걸러내나요? 고유 ID가 없으면요?

중복의 두 원인(클라이언트, 서버 장애)과 서버 쪽 중복을 오프셋·분산 트랜잭션으로 막는 방법은 notes에 있어요. (→ [notes.md 「데이터 중복 제거」](notes.md#데이터-중복-제거-data-deduplication)) 5·6번은 **파이프라인이 만든 중복**을 막을 뿐이에요. **들어올 때부터 두 번 들어온 클릭**은 따로 걸러야 해요.

**중복의 종류부터 나눠요**

| 종류 | 예 | 같은 클릭인가요? | 누가 처리하나요 |
|---|---|---|---|
| **기술적 중복** | SDK가 응답을 못 받아 재전송, 로그 감시자가 같은 줄을 두 번 읽음 | 예 (같은 사건) | 중복 제거 단계 |
| **행동 중복** | 사용자가 같은 광고를 1초 안에 두 번 누름 | 사건은 둘이지만 과금은 하나로 보는 게 일반적 | 무효 트래픽 규칙 (→ [8번](#8-무효-클릭봇-클릭-사기은-어떻게-걸러내나요-걸러낸-클릭은-과금과-집계에서-어떻게-다루나요)) |
| **악의적 반복** | 봇이 같은 광고를 계속 클릭 | 아니요 | notes의 리스크 엔진 |

**기술적 중복 걸러내기**
- **가장 좋은 방법은 클릭 ID예요.** 광고를 내보낼 때 노출 ID를 만들고, 클릭 이벤트가 그 ID(또는 노출 ID + 클릭 순번)를 갖고 다니게 해요. 재전송하면 같은 ID가 와요. 10장 답변의 "같은 사건이면 같은 값" 원칙과 같아요. (→ [10장 답변 4번](../Ch10/answers.md#4-알림을-정확히-한-번-보낼-수-있나요-이벤트-id와-멱등성-키로-중복을-어떻게-줄이나요))
- **ID가 없으면** 원서의 로그처럼 `ad_id, timestamp, user_id, ip`만 있으니 **필드 조합의 해시**를 키로 써요. 다만 이건 "같은 초에 같은 사람이 같은 광고를 두 번 눌렀다"와 "재전송"을 구분하지 못해요. 타임스탬프 정밀도를 높일수록 재전송을 놓치고, 낮출수록 진짜 클릭을 지워요.
- **상태에 TTL을 둬요.** 본 키를 영원히 기억할 수는 없으니 "재전송이 올 수 있는 최대 시간"만큼만 기억해요.

```python
# 클릭 중복 제거: click_id가 있으면 그것으로, 없으면 필드 조합 + 시간 버킷으로 키를 만들고,
# 일정 시간(TTL)이 지난 키는 상태에서 지워 메모리를 묶어 둬요.
import hashlib

TTL = 600                 # 10분 동안 본 키를 기억
seen = {}                 # 키 → 처음 본 처리 시각(초)

def dedup_key(e):
    if e.get("click_id"):
        return e["click_id"]
    # 고유 ID가 없을 때의 차선책: 같은 사용자·광고·IP의 같은 초 클릭을 하나로 봐요
    raw = f'{e["ad_id"]}|{e["user_id"]}|{e["ip"]}|{e["ts"]}'
    return hashlib.sha256(raw.encode()).hexdigest()[:12]

def accept(e, now):
    for k in [k for k, t in seen.items() if now - t > TTL]:   # 만료 정리
        del seen[k]
    k = dedup_key(e)
    if k in seen:
        return False
    seen[k] = now
    return True

events = [  # (처리 시각, 이벤트)
    (0,   {"click_id": "c-1", "ad_id": "ad1", "user_id": "u1", "ip": "1.1.1.1", "ts": 0}),
    (2,   {"click_id": "c-1", "ad_id": "ad1", "user_id": "u1", "ip": "1.1.1.1", "ts": 0}),  # 재전송
    (3,   {"click_id": None,  "ad_id": "ad2", "user_id": "u2", "ip": "2.2.2.2", "ts": 3}),
    (4,   {"click_id": None,  "ad_id": "ad2", "user_id": "u2", "ip": "2.2.2.2", "ts": 3}),  # 같은 초 중복
    (5,   {"click_id": None,  "ad_id": "ad2", "user_id": "u2", "ip": "2.2.2.2", "ts": 5}),  # 2초 뒤 다시 클릭
    (700, {"click_id": "c-1", "ad_id": "ad1", "user_id": "u1", "ip": "1.1.1.1", "ts": 0}),  # TTL 뒤 재전송
]
for now, e in events:
    print(f"t={now:>3}s {e['click_id'] or dedup_key(e)}: {'집계' if accept(e, now) else '중복 → 버림'}")
print("상태에 남은 키 수:", len(seen))
```

실행 결과:
```
t=  0s c-1: 집계
t=  2s c-1: 중복 → 버림
t=  3s cdebcb91af97: 집계
t=  4s cdebcb91af97: 중복 → 버림
t=  5s 61aa21afe504: 집계
t=700s c-1: 집계
상태에 남은 키 수: 1
```

**읽는 법**
- 2초 뒤 재전송과 같은 초의 중복은 걸러졌어요.
- 2초 뒤 다시 누른 클릭은 키가 달라 **집계돼요.** 이걸 과금에서 뺄지는 8번의 무효 트래픽 규칙이 정해요.
- 마지막 줄이 TTL의 한계예요. **TTL보다 늦게 온 재전송은 다시 집계돼요.** 그래서 TTL은 재전송 최대 지연보다 길게 잡고, 그래도 남는 건 대사(원시 데이터에서 전체 기간 중복 제거)가 잡아요.

**Flink에서 구현할 때**
- 키별 상태(`ValueState<Boolean>`)에 TTL을 걸어요. 다만 Flink 상태 TTL은 **처리 시각 기준만** 지원해요. 이벤트 시각 기준으로 지우려면 타이머로 직접 지워야 해요.
- Flink SQL에는 `ROW_NUMBER() OVER (PARTITION BY 키 ORDER BY 시각)`으로 첫 행만 남기는 **중복 제거 쿼리 패턴**이 있어요.
- 상태가 너무 크면 블룸 필터로 줄일 수 있지만, 거짓 양성이면 **진짜 클릭을 버려요.** 과금 데이터에서는 "적게 청구"하는 쪽 오류라 허용할 수도 있지만, 오차율을 수치로 관리해야 해요. (블룸 필터 계산은 → [6장 답변 14번](../Ch6/answers.md#14-읽기-경로에서-블룸-필터는-어떻게-동작하나요-거짓-양성률과-메모리는-어떻게-계산하나요))

(출처: [Flink: State Time-To-Live (TTL)](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/fault-tolerance/state/#state-time-to-live-ttl), [Flink SQL: Deduplication](https://nightlies.apache.org/flink/flink-docs-stable/docs/sql/reference/queries/deduplication/))

---

## 8. 무효 클릭(봇, 클릭 사기)은 어떻게 걸러내나요? 걸러낸 클릭은 과금과 집계에서 어떻게 다루나요?

notes에는 "악의적 중복은 리스크 엔진에서 처리한다"와 대안 설계의 **리스크 제어 엔진**이 짧게 나와요. (→ [notes.md 「데이터 중복 제거」](notes.md#데이터-중복-제거-data-deduplication), [notes.md 「대안 설계」](notes.md#대안-설계-alternative-design)) 광고 업계는 이걸 **무효 트래픽(IVT, Invalid Traffic)**이라고 불러요.

**Google Ads의 정의:** 무효 클릭은 "광고주 사업에 대한 진짜 관심을 나타내지 않는 클릭"이에요. 예로 잘못된 광고 배치로 생긴 **실수 클릭**, 봇·자동화 도구의 **자동 트래픽**, 광고비를 올리거나 매체 수익을 부풀리려는 **수동 클릭**을 들어요.

**업계 표준 분류 (MRC 가이드라인, Google Campaign Manager 문서 기준)**

| | GIVT (General IVT, 일반 무효 트래픽) | SIVT (Sophisticated IVT, 정교한 무효 트래픽) |
|---|---|---|
| **탐지 방법** | 목록·규칙 같은 **일상적 검사** | 사람의 개입이나 **심층 분석**이 필요 |
| **예** | 데이터센터 IP, 스스로 봇이라고 밝히는 크롤러, 자동 새로고침·**중복 클릭** 같은 비정상 패턴 | 정체를 숨긴 봇(봇넷), 다른 사이트에서 표시되는 광고, 사용자를 속여 클릭하게 만드는 UI, 보상을 주고 클릭하게 하는 행위 |
| **이 시스템에서** | 실시간 스트림에서 바로 걸러도 돼요 | 대부분 **사후 배치 분석**으로 찾아요 |

GIVT의 "알려진 크롤러" 목록으로는 IAB Tech Lab과 ABC가 관리하는 **국제 스파이더·봇 목록**이 업계에서 쓰여요.

**파이프라인 안에서의 위치**

```
로그 감시자 → 큐 1 → [실시간 규칙: GIVT] → 집계 서비스 → 큐 2 → 집계 DB
                  ↘ 원시 데이터 DB ← [배치 분석: SIVT, ML] → 나중에 무효 판정
```

- **실시간 규칙:** 데이터센터 IP 목록, 봇 User-Agent, 같은 사용자·광고의 짧은 시간 반복 클릭 같은 규칙이에요. 키별 카운터라 스트림에서 쉽게 돼요.
- **사후 분석:** 클릭 후 행동(바로 이탈, 전환 없음), 기기·IP 군집 같은 신호는 시간이 지나야 보여요.

**걸러낸 클릭을 어떻게 다루나요**
- **지우지 말고 표시해요.** 원시 데이터에 `valid` / `invalid_reason`을 남기고, 집계는 유효·무효를 **따로** 세요. 광고주 보고서에 무효 클릭 수를 보여주는 데도 쓰이고, 판정이 틀렸을 때 되돌릴 수도 있어요.
- **과금에서는 빼요.** Google Ads는 무효 클릭에 요금을 물리지 않고, 청구 후에 무효로 판정되면 이후 청구서에 **크레딧**을 줄 수 있다고 해요.
- **사후 판정은 집계를 바꿔요.** 그래서 집계 DB는 "한 번 쓰면 끝"이 아니라 **재계산으로 덮어쓸 수 있어야** 해요. Google Campaign Manager 문서는 무효 데이터가 유효 데이터보다 먼저 처리되면 보고서에 **일시적으로 음수**가 보일 수 있다고 적어요. 정정이 별도 흐름으로 들어온다는 뜻이에요. (→ [10번](#10-대사reconciliation는-무엇을-어떤-기준으로-비교하나요-차이를-찾으면-집계-db는-어떻게-고치나요))

> 💡 보충: 탐지 규칙을 자세히 공개하지 않는 이유는 공개하면 사기꾼이 피해 가기 때문이에요. 면접에서는 "실시간 규칙 + 사후 분석 + 과금 정정" 세 층으로 설명하면 충분해요.

(출처: [Google Ads 고객센터: 무효 클릭](https://support.google.com/google-ads/answer/42995), [Google Campaign Manager 360: Filtering invalid traffic](https://support.google.com/campaignmanager/answer/6076504), [IAB Tech Lab: IAB/ABC International Spiders and Bots List](https://iabtechlab.com/software/iababc-international-spiders-and-bots-list/))

---

## 9. 람다와 카파 아키텍처는 실무에서 어떻게 고르나요? 카파에서 재처리는 구체적으로 어떻게 하나요?

두 아키텍처의 구조, 이 설계가 카파를 따른다는 점, 제안자는 notes에 있어요. (→ [notes.md 「람다 vs 카파 아키텍처」](notes.md#람다-vs-카파-아키텍처))

**Jay Kreps가 제안한 카파식 재처리 4단계** (2014년 7월 글)
1. 입력 전체 로그를 Kafka처럼 여러 소비자가 읽을 수 있는 곳에 **보관**해요. 30일치를 재처리하려면 보관 기간을 30일로 둬요.
2. 재처리가 필요하면 스트림 작업의 **두 번째 인스턴스**를 띄워 로그 처음부터 읽고 **새 출력 테이블**에 써요.
3. 두 번째 작업이 따라잡으면 애플리케이션이 **새 테이블을 읽도록 전환**해요.
4. 옛 작업을 멈추고 옛 테이블을 지워요.

Kreps는 람다의 핵심 문제를 "같은 로직을 두 시스템에 두 번 구현하고 맞춰야 하는 것"으로 봤고, 이 문제는 고칠 수 없다고 했어요.

**원서 설계는 엄밀히는 "섞인" 형태예요**
- notes의 재계산 서비스는 Kafka 로그가 아니라 **원시 데이터 DB(Cassandra/콜드 스토리지)를 일괄로 읽어요.** 입력 경로는 배치이고, 처리 코드는 **같은 집계 서비스**예요.
- 카파의 핵심 가치인 "코드는 하나"는 지키고, "로그를 몇 달씩 보관"하는 비용은 피한 절충이라고 보면 돼요.

**선택 기준**

| 상황 | 기울어지는 쪽 |
|---|---|
| 스트림 엔진 하나로 배치도 돌릴 수 있어요 (예: Flink는 같은 DataStream 프로그램을 `BATCH` 실행 모드로 돌릴 수 있어요) | 카파 (코드 하나) |
| 재처리 범위가 길어요 (몇 달~몇 년) | 원시 데이터를 객체 저장소에 두고 같은 코드를 배치로 실행 |
| 배치 쪽만 할 수 있는 무거운 계산이 있어요 (대규모 조인, ML 기반 무효 트래픽 판정) | 람다식 이중 경로가 남을 수 있어요 |
| 로그 보관 비용이 부담돼요 | Kafka 3.9부터 정식(production-ready)이 된 **계층형 저장소(tiered storage)**로 오래된 세그먼트를 원격 저장소에 둘 수 있어요 |

> 💡 보충: 재처리 중에는 **같은 기간을 두 번 처리**하고 있으니, 새 결과는 반드시 **별도 테이블(또는 버전)**에 써야 해요. 실시간 테이블에 바로 덮어쓰면 재처리 도중의 불완전한 값이 대시보드에 보여요. Kreps의 2~3단계가 이 문제를 피하는 방법이에요.

(출처: [Jay Kreps, Questioning the Lambda Architecture (O'Reilly, 2014)](https://www.oreilly.com/radar/questioning-the-lambda-architecture/), [Nathan Marz, How to beat the CAP theorem (2011)](http://nathanmarz.com/blog/how-to-beat-the-cap-theorem.html), [Flink: Execution Mode (Batch/Streaming)](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/execution_mode/), [Apache Kafka 3.9.0 릴리스 공지](https://kafka.apache.org/blog/2024/11/06/apache-kafka-3.9.0-release-announcement/))

---

## 10. 대사(reconciliation)는 무엇을 어떤 기준으로 비교하나요? 차이를 찾으면 집계 DB는 어떻게 고치나요?

대사가 하루 끝 일괄 작업이라는 점, 재계산 서비스의 3단계 흐름은 notes에 있어요. (→ [notes.md 「데이터 모니터링 및 정확성」](notes.md#데이터-모니터링-및-정확성-data-monitoring-and-correctness), [notes.md 「데이터 재계산」](notes.md#데이터-재계산-data-recalculation))

사이트는 "비교한다"까지만 말해요. 실제로 돌리려면 **무엇을, 어떤 단위로, 얼마나 달라야 문제로 볼지**를 정해야 해요. 아래는 일반적인 설계 방법이에요.

**1) 비교 단위**
- 기준 값: 원시 데이터에서 **중복 제거·무효 트래픽 제외 규칙을 똑같이 적용해** 다시 센 값이에요. 규칙이 다르면 차이는 버그가 아니라 정의 차이예요.
- 비교 키: `(ad_id, click_minute, filter_id)` 전체를 비교하면 행이 너무 많아요. 보통 **시간 단위·광고 단위 합계**를 먼저 비교하고, 차이가 난 칸만 분 단위로 내려가요.

**2) 허용 오차**
- 늦은 이벤트, TTL 밖의 재전송 때문에 실시간 값과 정확히 같지 않을 수 있어요. 그래서 "광고별 하루 합계 차이가 0.1%와 N건 중 큰 값 이하면 정상"처럼 **상대·절대 기준을 함께** 둬요. 절대 기준이 없으면 클릭이 적은 광고에서 1건 차이도 "10% 오차"가 돼요.
- 차이가 **한 방향으로만** 계속 나면(예: 늘 실시간이 적음) 시스템적 문제예요. 무작위로 작은 차이면 늦은 이벤트일 가능성이 커요.

**3) 고치는 방법**

| 방법 | 내용 | 주의 |
|---|---|---|
| **덮어쓰기(upsert)** | 재계산 결과를 같은 키로 집계 DB에 다시 써요 | 멱등 쓰기라 여러 번 해도 안전해요. 누적형 저장이면 안 돼요 |
| **버전/파티션 교체** | 하루치를 새 테이블(파티션)에 다 쓴 뒤 한 번에 바꿔요 | 9번의 Kreps 방식. 중간 상태가 안 보여요 |
| **정정 레코드** | 원래 값은 두고 "+3", "−5" 같은 조정 행을 추가해요 | 이미 청구서가 나간 기간에 맞아요. 무엇이 왜 바뀌었는지 남아요 |

**4) 마감(close) 개념**
- 과금은 언젠가 숫자를 확정해야 해요. 그래서 보통 **"N일 전까지는 정정 가능, 그 뒤는 마감"** 규칙을 둬요. 마감 후 발견한 차이는 다음 청구서의 조정·크레딧으로 처리해요. Google Ads가 사후에 찾은 무효 클릭을 크레딧으로 돌려주는 것과 같은 방식이에요. (→ [8번](#8-무효-클릭봇-클릭-사기은-어떻게-걸러내나요-걸러낸-클릭은-과금과-집계에서-어떻게-다루나요))

> 💡 보충: 대사도 결국 원시 데이터를 다시 세는 일이라 **재계산 서비스와 같은 코드**를 쓰는 게 좋아요. 둘이 다른 코드면 "어느 쪽이 맞는가"를 또 따져야 해요. 9번의 "코드는 하나" 원칙이 여기에도 적용돼요.

---

## 11. 상위 N개를 근사로 구하는 방법(Count-Min Sketch, Space-Saving)은 무엇이고, 언제 필요한가요?

같은 `ad_id`를 같은 노드로 보내고 노드별 힙 → 리듀스로 정확한 상위 N개를 구하는 방법은 notes에 있어요. (→ [notes.md 「주요 사용 사례」](notes.md#주요-사용-사례-main-use-cases)) 힙으로 상위 k개를 유지하는 방법은 13장 답변에 있어요. (→ [13장 답변 3번](../Ch13/answers.md#3-노드별-top-k-목록은-트라이를-만들-때-어떻게-채우나요-힙heap은-어디에-쓰나요))

**먼저: 이 장의 요구사항에는 근사가 꼭 필요하지 않아요**
- 광고는 200만 개예요. 광고별 카운터 200만 개는 메모리에 충분히 들어가요. 과금과 연결된 숫자라 **정확한 값**이 맞아요.
- 근사가 필요한 건 **키 공간이 훨씬 클 때**예요. 예를 들어 "가장 많이 클릭한 IP 상위 100개", "광고 × 국가 × 기기 조합 상위 N개", 무효 트래픽 탐지용 "클릭이 비정상적으로 많은 사용자" 같은 경우예요.

**Count-Min Sketch (CMS)**
- `d`행 × `w`열 카운터 표와 행마다 다른 해시 함수를 둬요. 추가할 때는 각 행에서 해시한 칸을 1씩 올리고, 조회할 때는 **d개 칸 중 최솟값**을 써요.
- 다른 키와 칸을 같이 쓰니 값이 **늘기만 하고 줄지 않아요.** 그래서 **과소추정은 절대 없어요.**
- `w = ⌈e/ε⌉`, `d = ⌈ln(1/δ)⌉`로 잡으면, 확률 1−δ 이상으로 오차가 **ε × 전체 개수(N)** 이하예요.
- CMS는 개수만 알려줘요. 상위 k개를 알려면 **최소 힙**을 같이 둬서 추정치가 힙 최솟값보다 큰 키를 넣어요.

```python
# Count-Min Sketch + 최소 힙으로 상위 k개 광고 근사하기 (정확한 Counter와 비교)
import hashlib, heapq, math, random
from collections import Counter

class CountMin:
    def __init__(self, eps, delta):
        self.w = math.ceil(math.e / eps)          # 폭: 오차 ε·N
        self.d = math.ceil(math.log(1 / delta))   # 깊이: 실패 확률 δ
        self.t = [[0] * self.w for _ in range(self.d)]
    def _idx(self, key, row):
        h = hashlib.blake2b(f"{row}:{key}".encode(), digest_size=8).digest()
        return int.from_bytes(h, "big") % self.w
    def add(self, key):
        for r in range(self.d):
            self.t[r][self._idx(key, r)] += 1
    def estimate(self, key):
        return min(self.t[r][self._idx(key, r)] for r in range(self.d))

random.seed(21)
ads = [f"ad{i}" for i in range(20000)]
weights = [1 / (i + 1) ** 1.1 for i in range(len(ads))]   # 소수의 인기 광고 + 긴 꼬리
stream = random.choices(ads, weights, k=300_000)

K = 5
cms, exact, heap, in_heap = CountMin(eps=0.001, delta=0.01), Counter(), [], {}
for ad in stream:
    cms.add(ad); exact[ad] += 1
    est = cms.estimate(ad)
    if ad in in_heap:                                    # 이미 후보면 추정치 갱신
        in_heap[ad] = est
        heap = [(v, a) for a, v in in_heap.items()]; heapq.heapify(heap)
    elif len(heap) < K:
        in_heap[ad] = est; heapq.heappush(heap, (est, ad))
    elif est > heap[0][0]:                               # 최소값보다 크면 교체
        _, out = heapq.heapreplace(heap, (est, ad)); del in_heap[out]; in_heap[ad] = est

print(f"스케치 크기: {cms.d}행 x {cms.w}열 = {cms.d * cms.w:,}칸 (광고 {len(exact):,}종 등장)")
print("근사 상위:", [(a, v) for v, a in sorted(heap, reverse=True)])
print("정확 상위:", exact.most_common(K))
errs = [cms.estimate(a) - c for a, c in exact.items()]
print(f"과대추정 최댓값 {max(errs)} (허용 한도 εN = {0.001 * len(stream):.0f}), 과소추정 {sum(e < 0 for e in errs)}건")
```

실행 결과:
```
스케치 크기: 5행 x 2719열 = 13,595칸 (광고 16,318종 등장)
근사 상위: [('ad0', 43973), ('ad1', 20391), ('ad2', 12964), ('ad3', 9530), ('ad4', 7457)]
정확 상위: [('ad0', 43958), ('ad1', 20384), ('ad2', 12954), ('ad3', 9501), ('ad4', 7455)]
과대추정 최댓값 109 (허용 한도 εN = 300), 과소추정 0건
```

**읽는 법**
- 등장한 키(16,318종)보다 적은 칸(13,595칸)으로 상위 5개의 **순서를 정확히** 맞혔어요. 개수는 조금씩 크게 나왔고(과소추정 0건), 최대 오차 109는 이론 한도 300 안이에요.
- 대신 개별 값이 정확하지 않으니 **과금에는 못 써요.** "인기 순위 대시보드"나 "이상 탐지 후보 고르기"처럼 순위가 중요한 곳에 맞아요.

**다른 방법들**

| 방법 | 아이디어 | 특징 |
|---|---|---|
| **Space-Saving** (Metwally 외, 2005) | 카운터 k개만 유지. 새 키가 오면 **가장 작은 카운터를 빼앗아** 그 값 + 1로 시작해요 | 메모리가 k개로 고정돼요. 자주 나오는 키는 반드시 남아요 |
| **HeavyKeeper** | CMS 같은 표 + 최소 힙. 충돌하면 기존 카운트를 **확률적으로 감소**시켜 작은 흐름을 밀어내요 | Redis의 Top-K 자료구조가 이 알고리즘 기반이에요 |
| **정확한 계산 + 2단계 집계** | 이 장의 방법 | 키 수가 메모리에 들어가면 이게 가장 좋아요 |

> 💡 보충: CMS 두 개는 **칸끼리 더해서 합칠 수** 있어요(같은 크기·같은 해시일 때). 그래서 노드별·분별 스케치를 리듀스 노드에서 합치거나, 4번의 1분 버킷처럼 쓸 수 있어요. 다만 힙에 든 후보 목록은 단순히 합쳐지지 않으니, 각 노드가 상위 후보를 넉넉히(예: k의 몇 배) 보내야 해요.

(출처: [Cormode & Muthukrishnan, An Improved Data Stream Summary: The Count-Min Sketch and its Applications (LATIN 2004)](https://dsf.berkeley.edu/cs286/papers/countmin-latin2004.pdf), [Metwally, Agrawal, El Abbadi, Efficient Computation of Frequent and Top-k Elements in Data Streams (ICDT 2005)](https://link.springer.com/chapter/10.1007/978-3-540-30570-5_27), [Redis 문서: Top-K](https://redis.io/docs/latest/develop/data-types/probabilistic/top-k/))

---

## 12. 특정 광고에 클릭이 몰리는 데이터 쏠림은 키 솔팅(salting)으로 어떻게 푸나요? 상위 N개 계산과는 어떻게 맞추나요?

사이트의 "자원 관리자에 추가 자원 요청" 방식, Local-Global 집계와 Split Distinct 집계 설명은 notes에 있어요. (→ [notes.md 「핫스팟 문제」](notes.md#핫스팟-문제-hotspot-issue)) 안정 해시로 핫 키가 안 풀리는 이유는 5장 답변에 있어요. (→ [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요))

**솔팅이란?** 핫 키 `ad1`에 무작위(또는 순번) 접미사를 붙여 `ad1#0`, `ad1#1`, … 처럼 **여러 키로 쪼개요.** 해시 파티셔닝이 이 키들을 여러 작업자에 흩어 줘요. 집계가 끝나면 **접미사를 떼고 한 번 더 합쳐요.** Flink의 Split Distinct 집계도 `hash(user_id) % 1024` 버킷을 붙이는 같은 원리예요.

```python
# 핫 광고 키 솔팅(salting): ad_id → ad_id#0..S-1로 쪼개 여러 작업자에 나누고, 2단계에서 다시 합쳐요
import zlib
from collections import Counter

WORKERS = 4
HOT = {"ad1"}                                   # 감지된 핫 키 목록
events = ["ad1"] * 9000 + ["ad2"] * 400 + ["ad3"] * 350 + ["ad4"] * 250

def worker(key):                                # 실행할 때마다 같은 결과가 나오게 crc32 사용
    return zlib.crc32(key.encode()) % WORKERS

def run(S):                                     # S = 솔트 개수 (0이면 솔팅 안 함)
    load, partial = Counter(), Counter()
    for i, ad in enumerate(events):
        key = f"{ad}#{i % S}" if S and ad in HOT else ad   # 1단계 키
        load[worker(key)] += 1
        partial[key] += 1
    final = Counter()                                      # 2단계: 접미사 떼고 합치기
    for key, c in partial.items():
        final[key.split("#")[0]] += c
    return [load[w] for w in range(WORKERS)], final

for S in (0, 4, 8):
    load, final = run(S)
    name = "솔팅 없음" if S == 0 else f"솔트 {S}개"
    print(f"{name:>6}: 작업자별 부하 {load}, 최대/평균 = {max(load) / (sum(load) / WORKERS):.2f}, 최종 ad1 = {final['ad1']}")
```

실행 결과:
```
 솔팅 없음: 작업자별 부하 [9350, 0, 400, 250], 최대/평균 = 3.74, 최종 ad1 = 9000
 솔트 4개: 작업자별 부하 [4850, 0, 4900, 250], 최대/평균 = 1.96, 최종 ad1 = 9000
 솔트 8개: 작업자별 부하 [2600, 2250, 2650, 2500], 최대/평균 = 1.06, 최종 ad1 = 9000
```

**읽는 법**
- 솔팅 없이는 작업자 0이 평균의 3.74배를 처리해요. 이 작업자가 전체 속도를 정해요.
- 솔트 4개면 작업자도 4개니 고르게 퍼질 것 같지만, **해시가 겹쳐서** 두 작업자에만 몰렸어요. 해시는 균등 분배를 "평균적으로"만 보장해요. 그래서 솔트 수는 **작업자 수보다 넉넉히** 잡아요. 솔트 8개면 거의 고르게(1.06배) 돼요.
- 어떤 경우든 최종 합계는 9000으로 같아요. 2단계 합치기 덕분이에요.

**상위 N개와 맞추기 (중요)**
- notes 보충에서 "같은 `ad_id`가 같은 노드로 가야 노드별 상위 N개를 합쳐도 정확하다"고 했어요. 솔팅은 **이 전제를 일부러 깨요.** `ad1#0`~`ad1#7`이 각자 2,250건이면, 노드별 상위 N에서 ad1이 탈락할 수도 있어요.
- 그래서 순서를 지켜요: **① 솔트 키로 부분 집계 → ② 접미사를 떼고 `ad_id`별로 합치기 → ③ 그다음에 상위 N개.** ②의 입력은 이미 작업자 수 × 솔트 수 정도로 줄어 있어서 가벼워요.

**운영 팁**
- 모든 키에 솔트를 붙이면 2단계 비용이 늘어요. 보통 **핫 키 목록**에만 붙여요. 핫 키는 광고주가 큰 캠페인을 예약해 두면 미리 알 수 있고, 아니면 11번의 근사 상위 N으로 실시간 탐지해요.
- 솔트 값은 순번이나 무작위로 정해요. 같은 클릭이 재처리 때도 같은 솔트를 받도록 **클릭 ID의 해시로 정하면** 재현성이 좋아요.
- Kafka 파티션 키에 솔트를 붙이면 **브로커 쪽 쏠림**(한 파티션에 몰림)도 같이 풀려요. 대신 같은 광고의 순서가 파티션 사이에서는 보장되지 않아요. 집계는 순서에 덜 민감하니 보통 괜찮아요.

(출처: [Flink: Performance Tuning 「Split Distinct Aggregation」](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/table/tuning/))

---

## 13. 집계 DB로 Cassandra 대신 Druid, Pinot, ClickHouse 같은 OLAP DB를 쓰면 무엇이 달라지나요?

사이트가 Cassandra를 고른 이유, 대안 설계에서 ClickHouse/Druid를 언급한 부분은 notes에 있어요. (→ [notes.md 「올바른 데이터베이스 선택」](notes.md#올바른-데이터베이스-선택), [notes.md 「대안 설계」](notes.md#대안-설계-alternative-design)) 시계열 DB를 고르는 기준은 20장과 비슷해요. (→ [20장 「데이터 저장소 선택」](../Ch20/notes.md#데이터-저장소-선택))

**가장 큰 차이: 누가 집계하나요?**
- **Cassandra 설계:** 집계 서비스가 모든 집계를 **미리** 만들고, Cassandra는 키로 꺼내기만 해요. 새 필터가 생기면 **집계 서비스를 고치고 재계산**해야 해요.
- **OLAP DB 설계:** 원시(또는 가볍게 굴린) 이벤트를 넣으면 DB가 **질의 시점에 칼럼 단위로 빠르게** 집계해요. 새 필터는 SQL만 바꾸면 돼요.

**세 가지 OLAP DB 비교 (공식 문서 기준)**

| | Apache Druid | Apache Pinot | ClickHouse |
|---|---|---|---|
| **Kafka 수집** | Kafka 인덱싱 작업이 파티션·오프셋으로 **exactly-once 수집**을 보장한다고 해요 | 실시간 테이블이 Kafka를 직접 소비해요. Uber가 기여한 **업서트(upsert)**로 같은 키의 중복을 막을 수 있어요 | Kafka 테이블 엔진 + 구체화 뷰(materialized view)로 받는 구성이 흔해요 |
| **사전 집계** | **롤업(rollup):** 수집 때 같은 차원·타임스탬프(`queryGranularity`로 자른 값)의 행을 합쳐요. Kafka 수집은 항상 **best-effort 롤업**이에요 | **스타 트리 인덱스** (→ [14번](#14-필터-차원이-많아지면-사전-집계는-얼마나-커지나요-큐브-스타-트리-인덱스-질의-시점-집계-중-무엇을-고르나요)) | `SummingMergeTree`/`AggregatingMergeTree`가 **백그라운드 병합** 때 합쳐요 |
| **주의점** | 롤업하면 **개별 이벤트를 조회할 수 없어요** | 필터·그룹 칼럼이 인덱스 설정에 있어야 스타 트리를 써요 | 병합 시점을 알 수 없으니 질의할 때도 `sum()` + `GROUP BY`를 꼭 써야 해요 |

**이 장의 요구사항에 대입하면**

| 요구사항 | Cassandra + 사전 집계 | OLAP DB |
|---|---|---|
| 광고 X의 최근 M분 클릭 수 | 키 조회라 아주 빨라요 | 시간 + 광고 필터 집계라 충분히 빨라요 |
| 최근 M분 상위 N개 | 별도 `most_clicked_ads` 구조가 필요해요 | `ORDER BY count DESC LIMIT N` 질의 하나 |
| ip, user_id, country 필터 | 정의된 `filter_id`만 돼요 | 임의 조합 가능 (단, ip·user_id처럼 값이 많은 칼럼은 롤업 효과가 떨어져요) |
| 과금용 정확성 | 집계 서비스의 exactly-once에 달려 있어요 | 수집의 exactly-once·업서트에 달려 있어요 |

> 💡 보충: 실무에서는 둘을 섞는 경우가 많아요. 과금처럼 **정의가 고정된 숫자**는 스트림에서 정확히 미리 계산하고, 탐색적 분석·광고주 대시보드는 OLAP DB에서 질의해요. 16번의 Uber 사례도 Flink로 1분 집계를 만든 뒤 Pinot에 넣어요.

(출처: [Druid: Data rollup](https://druid.apache.org/docs/latest/ingestion/rollup/), [Druid: Apache Kafka ingestion](https://druid.apache.org/docs/latest/ingestion/kafka-ingestion/), [Pinot: Star-tree index](https://docs.pinot.apache.org/basics/indexing/star-tree-index), [ClickHouse: SummingMergeTree](https://clickhouse.com/docs/engines/table-engines/mergetree-family/summingmergetree))

---

## 14. 필터 차원이 많아지면 사전 집계는 얼마나 커지나요? 큐브, 스타 트리 인덱스, 질의 시점 집계 중 무엇을 고르나요?

사이트의 "필터 기준이 많아지면 버킷과 레코드 수가 크게 늘어난다"는 한계, 그리고 이것이 엄밀한 스타 스키마가 아니라 사전 집계(큐브)에 가깝다는 검토는 notes에 있어요. (→ [notes.md 「주요 사용 사례」](notes.md#주요-사용-사례-main-use-cases))

얼마나 늘어나는지 직접 계산해 봐요. 차원 5개를 **모든 조합으로** 미리 집계하는 경우(완전한 큐브)예요.

```python
# 차원을 늘릴 때 "모든 조합을 미리 집계(큐브)"하면 칸 수가 얼마나 커지는지 계산해요
from itertools import combinations
from math import prod

dims = {"country": 200, "device": 3, "os": 6, "age_group": 7, "gender": 3}   # 차원별 값 개수 가정

# 각 차원은 "특정 값" 또는 "*(전체)" 중 하나 → 차원마다 (값 개수 + 1)가지
print("광고 1개·1분당 큐브 칸 수 상한:", f"{prod(c + 1 for c in dims.values()):,}")
for r in range(len(dims) + 1):
    groups = list(combinations(dims, r))
    cells = sum(prod(dims[d] for d in g) for g in groups)
    print(f"  차원 {r}개짜리 그룹 {len(groups):>2}종 → 칸 {cells:>6,}개")
print(f"그룹 하나에서 실제로 채워지는 칸은 그 1분의 클릭 수를 넘지 못해요 → 행 수 상한 = 클릭 수 x {2 ** len(dims)}")
```

실행 결과:
```
광고 1개·1분당 큐브 칸 수 상한: 180,096
  차원 0개짜리 그룹  1종 → 칸      1개
  차원 1개짜리 그룹  5종 → 칸    219개
  차원 2개짜리 그룹 10종 → 칸  3,929개
  차원 3개짜리 그룹 10종 → 칸 26,169개
  차원 4개짜리 그룹  5종 → 칸 74,178개
  차원 5개짜리 그룹  1종 → 칸 75,600개
그룹 하나에서 실제로 채워지는 칸은 그 1분의 클릭 수를 넘지 못해요 → 행 수 상한 = 클릭 수 x 32
```

**읽는 법**
- 차원 5개만으로 광고 하나·1분에 칸이 18만 개 가능해요. 빈 칸은 저장하지 않으니 실제로는 클릭 수가 상한이지만, 그룹이 32종(2⁵)이라 **최악에는 원시 이벤트의 32배** 행을 쓰게 돼요. 사전 집계가 "데이터를 줄이는" 게 아니라 **늘릴 수도** 있어요.
- 요구사항의 `ip`, `user_id`는 값이 사실상 무한해요. 이 차원으로 사전 집계하면 행 수가 원시 데이터와 거의 같아져서 의미가 없어요.

**선택지 비교**

| 방법 | 저장 공간 | 질의 속도 | 맞는 경우 |
|---|---|---|---|
| **자주 쓰는 조합만 사전 집계** (사이트의 `filter_id`) | 작아요 | 정의된 필터는 키 조회 | 필터가 몇 개로 고정된 과금·표준 보고서 |
| **완전한 큐브** | 차원 수에 따라 지수적으로 커져요 | 모든 조합이 빠름 | 차원이 적고 값 종류가 적을 때 |
| **Pinot 스타 트리 인덱스** | 설정으로 조절 (`maxLeafRecords`, 기본 10,000) | 질의 지연에 **상한**을 둘 수 있어요 | 큐브와 스캔 사이를 조절하고 싶을 때. 문서도 "공간과 시간 사이의 설정 가능한 트레이드오프"라고 소개해요 |
| **질의 시점 집계** (칼럼형 저장 + 스캔) | 원시 데이터만큼 | 데이터 양에 비례 | `ip`·`user_id` 같은 고카디널리티 필터, 드문 분석 질의 |

> 💡 보충: 스타 트리는 차원 순서(`dimensionsSplitOrder`)대로 트리를 나누고, 각 단계에 **"이 차원은 전체(*)"인 스타 노드**를 둬서 그 차원을 뺀 미리 합친 값을 저장해요. 레코드가 `maxLeafRecords`보다 많은 노드만 더 쪼개니까, 데이터가 많은 조합만 미리 집계되고 적은 조합은 질의 때 잠깐 스캔해요. 필터·그룹 칼럼이 모두 이 목록에 있어야 인덱스를 써요.

**정리:** 과금과 정해진 대시보드는 사이트처럼 **소수 필터 사전 집계**, 임의 필터는 **OLAP DB의 질의 시점 집계(+스타 트리 같은 부분 사전 집계)**로 나누는 게 일반적이에요. 20장의 "집계는 어디서 할까" 표와 같은 트레이드오프예요. (→ [20장 「집계는 어디서 할까?」](../Ch20/notes.md#집계는-어디서-할까-where-aggregations-can-happen))

(출처: [Pinot: Star-tree index](https://docs.pinot.apache.org/basics/indexing/star-tree-index))

---

## 15. 규모 추정을 더 자세히 하면 어떻게 되나요? 성장률, 복제, Kafka 보관 기간, 집계 행 수까지 계산하면?

사이트의 기본 추정(평균 1만 QPS, 피크 5만, 100GB/일, 3TB/월)과 하루를 10⁵초로 반올림하는 요령은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation))

사이트가 쓰지 않은 두 가지를 더해요. ① 질의응답에 나온 **연 30% 성장**, ② **복제와 보관 기간**이에요. 복제 계수 3, Kafka 보관 7일은 흔한 값을 가정한 거예요.

```python
# 원서 가정(하루 10억 클릭, 0.1KB/건, 피크 5배, 광고 200만 개, 연 30% 성장)을 몇 가지로 확장해 계산해요
clicks_per_day = 1_000_000_000
event_kb, peak_x, ads, growth = 0.1, 5, 2_000_000, 0.30
RF = 3                                            # Kafka 복제 계수 가정
kafka_retention_days = 7                          # 재처리용 보관 기간 가정

def eok(n):                                       # 억 단위 표기
    return f"{n / 1e8:,.1f}억"

for year in range(4):
    c = clicks_per_day * (1 + growth) ** year
    avg_qps = c / 86_400
    raw_gb_day = c * event_kb / 1e6               # KB → GB
    print(f"{year}년 후: 하루 {eok(c)} 클릭, 평균 {avg_qps:,.0f} QPS, 피크 {avg_qps * peak_x:,.0f} QPS, "
          f"원시 {raw_gb_day:,.0f}GB/일, Kafka 보관({kafka_retention_days}일 x 복제 {RF}) {raw_gb_day * kafka_retention_days * RF / 1000:.1f}TB")

# 집계 행 수의 상한: (광고, 분) 조합 수와 클릭 수 중 작은 쪽
pairs = ads * 1440
rows = min(pairs, clicks_per_day)
print(f"\n(광고, 분) 조합 최대 {eok(pairs)}개, 클릭 {eok(clicks_per_day)}건 → 0이 아닌 집계 행은 하루 많아야 {eok(rows)}개")
for filters in (1, 3, 10):
    print(f"  필터 {filters}개를 각각 사전 집계하면 하루 최대 {eok(rows * filters)}행")
```

실행 결과:
```
0년 후: 하루 10.0억 클릭, 평균 11,574 QPS, 피크 57,870 QPS, 원시 100GB/일, Kafka 보관(7일 x 복제 3) 2.1TB
1년 후: 하루 13.0억 클릭, 평균 15,046 QPS, 피크 75,231 QPS, 원시 130GB/일, Kafka 보관(7일 x 복제 3) 2.7TB
2년 후: 하루 16.9억 클릭, 평균 19,560 QPS, 피크 97,801 QPS, 원시 169GB/일, Kafka 보관(7일 x 복제 3) 3.5TB
3년 후: 하루 22.0억 클릭, 평균 25,428 QPS, 피크 127,141 QPS, 원시 220GB/일, Kafka 보관(7일 x 복제 3) 4.6TB

(광고, 분) 조합 최대 28.8억개, 클릭 10.0억건 → 0이 아닌 집계 행은 하루 많아야 10.0억개
  필터 1개를 각각 사전 집계하면 하루 최대 10.0억행
  필터 3개를 각각 사전 집계하면 하루 최대 30.0억행
  필터 10개를 각각 사전 집계하면 하루 최대 100.0억행
```

**읽는 법**
- **성장:** 3년이면 2.2배예요. notes의 "파티션을 미리 충분히 만들어 둔다"는 권고를 숫자로 보면, 지금 피크(약 5.8만)가 아니라 **3년 뒤 피크(약 12.7만)**를 기준으로 파티션 수를 정해야 해요. 파티션 수를 바꾸면 `ad_id`→파티션 매핑이 바뀌기 때문이에요. (→ [notes.md 「메시지 큐 확장」](notes.md#메시지-큐-확장))
- **Kafka 저장:** 하루 100GB는 작아 보여도 보관 7일 × 복제 3이면 2TB가 넘어요. 9번처럼 카파식 재처리를 위해 30일을 보관하면 4배 넘게 늘어나요.
- **집계 행 수, 의외의 포인트:** 광고 200만 × 1,440분 = 28.8억 칸이지만, 클릭이 하루 10억 건이라 **값이 0이 아닌 칸은 많아야 10억 개**예요. 실제로는 인기 광고에 클릭이 몰려서 훨씬 적어요. 반대로 필터를 늘리면 필터 수에 비례해 늘어요. 14번에서 본 것처럼 사전 집계가 원시 데이터보다 커질 수도 있어요.

**처리 용량은 어떻게 추정하나요?**
- 집계 노드 하나가 초당 몇 건을 처리하는지는 하드웨어와 코드에 따라 크게 달라서 **실측해야** 해요. 계산식은 `필요 노드 수 = 피크 QPS ÷ (노드당 처리량 × 목표 사용률)`이에요. 목표 사용률은 장애 시 다른 노드가 몫을 넘겨받을 여유를 두고 정해요(예: 50~70%).
- Kafka 파티션 수도 같은 방식이에요. `max(목표 처리량 ÷ 파티션당 생산 처리량, 목표 처리량 ÷ 파티션당 소비 처리량)`처럼 **측정값**으로 정해요. 소비자 수는 파티션 수를 넘을 수 없다는 점도 함께 고려해요.

---

## 16. 실제 회사는 광고 이벤트 집계를 어떻게 구현했나요? (Uber 사례)

Uber Eats 광고 팀이 2021년 9월 공개한 글은 이 장의 설계와 아주 비슷해서 비교하기 좋아요. 아래는 그 글의 내용을 이 장의 용어로 옮긴 거예요.

**구성**

| Uber 구성요소 | 하는 일 | 이 장에서 대응하는 것 |
|---|---|---|
| **Aggregation 작업 (Flink)** | 광고 이벤트를 정제하고, **중복 제거**하고, 광고·분 단위로 **1분 텀블링 윈도** 집계 | 집계 서비스 |
| **Attribution 작업 (Flink)** | 주문 이벤트를 앞서 저장해 둔 광고 이벤트와 맞춰 "광고 덕분에 생긴 주문"을 만들어요 | 이 장에는 없어요 (전환 추적) |
| **Union and Load 작업 (Flink)** | 두 리전의 결과를 합쳐 **Pinot과 Hive**에 써요 | DB Writer |
| **Kafka** | 작업 사이의 연결. 트랜잭션으로 쓰고 `read_committed`로 읽어요 | 메시지 큐 1, 2 |

**정확성을 지킨 방법**
- **Exactly-once:** Flink와 Kafka의 exactly-once 설정으로 쓰기를 트랜잭션으로 묶고, 다음 체크포인트에서 2단계 커밋으로 확정해요. (→ [6번](#6-flink는-종단-간-exactly-once를-어떻게-구현하나요-체크포인트와-2단계-커밋-싱크는-무엇인가요))
- **체크포인트 간격 2분:** 글에 따르면 기본값은 10분이었고, **체크포인트 간격이 지연의 주된 병목**이라 2분으로 줄였어요. 6번에서 말한 "보이는 시점이 체크포인트에 묶인다"는 대가가 실제로 나타난 거예요.
- **중복 제거:** Flink 키별 상태로 이미 본 이벤트를 기억해요. (→ [7번](#7-클릭-자체가-중복되면더블-클릭-클라이언트-재전송-어떻게-걸러내나요-고유-id가-없으면요))
- **레코드 UUID:** 집계 결과마다 UUID를 붙이고, 이 값을 광고 예산 서비스의 **멱등성 키**, Hive의 **중복 제거 키**, Pinot의 **업서트 키**로 써요. notes의 "하류를 멱등하게" 원칙을 하나의 키로 통일한 거예요.
- **1분 윈도를 고른 이유:** 더 큰 단위로 굴려 올릴 수 있으면서 DB에 부담을 주지 않는 크기라서예요.

**이 장과 다른 점**
- **두 리전 운영:** 리전마다 파이프라인을 돌리고, Pinot은 리전 간 복제 없이 active-active로 운영해요.
- **Pinot 업서트:** 이 기능은 Uber 팀이 Pinot에 기여한 거예요. 13번에서 말한 "OLAP DB의 업서트로 중복 방지"의 실제 예예요.

> 💡 보충: Uber는 결과에 붙이는 UUID를 Aggregation 작업에서는 무작위로, Attribution 작업에서는 **결정적으로(같은 입력이면 같은 값)** 만든다고 적었어요. 무작위 UUID는 재처리 때 값이 달라질 수 있으니, 체크포인트로 결과 자체가 한 번만 확정되는 구간에서만 안전해요. 새로 설계한다면 `(ad_id, 분, 필터)`처럼 **내용에서 나오는 키**가 재처리에도 안전해요.

(출처: [Uber 블로그: Real-Time Exactly-Once Ad Event Processing with Apache Flink, Kafka, and Pinot (2021)](https://www.uber.com/blog/real-time-exactly-once-ad-event-processing/))

---

## 17. 개인정보 규제(GDPR)는 이 설계에 어떤 영향을 주나요? IP·user_id 보관과 삭제 요청은 어떻게 다루나요?

이 장의 원시 데이터에는 `user_id`, `ip`, `country`가 들어 있어요. (→ [notes.md 「데이터 모델」](notes.md#데이터-모델-data-model)) 이 장은 개인정보를 다루지 않지만, 원시 데이터를 오래 보관하는 설계라서 규제의 영향을 크게 받아요. 아래는 EU GDPR 기준이에요. 법률 자문이 아니라 **설계에 미치는 영향**을 정리한 거예요.

**이 데이터가 개인정보인가요?**
- GDPR 전문(recital) 30은 **IP 주소, 쿠키 식별자** 같은 온라인 식별자가 다른 정보와 결합돼 사람을 식별하는 데 쓰일 수 있다고 적어요.
- 유럽사법재판소의 Breyer 판결(C-582/14, 2016)은 웹사이트 운영자가 저장한 **동적 IP 주소도** 일정 조건에서 개인정보가 될 수 있다고 봤어요.
- 전문 26은 **가명 처리(pseudonymisation)한 데이터도 여전히 개인정보**이고, 익명 정보만 GDPR 적용 대상이 아니라고 해요.

**설계에 영향을 주는 조항**

| 원칙 | 조항 | 설계에서 |
|---|---|---|
| **데이터 최소화** | 5조 1항 (c) | 집계에 필요 없는 필드는 원시 데이터에도 남기지 않아요. 예: IP는 무효 트래픽 탐지에 필요한 기간만 원본으로 두고, 이후엔 국가·대역만 남겨요 |
| **보관 기간 제한** | 5조 1항 (e) | "디버깅·재계산용으로 원시 데이터를 보관"하는 기간을 **목적에 맞게 정하고** 자동으로 지워요. Kafka 보관 기간, 콜드 스토리지 수명 주기 규칙이 모두 대상이에요 |
| **삭제권** | 17조 | 사용자가 요청하면 그 사람의 데이터를 지워야 해요 (예외 있음) |
| **응답 기한** | 12조 3항 | 요청을 받으면 지체 없이, 원칙적으로 **1개월 안에** 조치 결과를 알려야 해요 |

**집계 데이터는 어떤가요?**
- `(ad_id, 분, 국가, 클릭 수)`처럼 **개인 식별자가 없는 집계**는 보통 익명 정보로 볼 수 있어서 삭제 요청의 직접 대상이 되기 어려워요.
- 다만 필터가 아주 잘게 쪼개져 **칸 하나에 한두 명만** 남으면 다시 식별될 수 있어요. 14번의 `user_id`·`ip` 필터가 위험한 이유예요. 그래서 보고서에서 너무 작은 칸은 숨기는(최소 집계 크기) 정책을 두기도 해요.

**원시 데이터에서 "한 사람 지우기"가 어려운 이유와 대응**
- Kafka 로그, Parquet 파일, 콜드 스토리지는 **추가 전용(append-only)**이라 한 행만 지우기가 어려워요.
- 흔한 대응:
  - **짧은 보관 기간:** Kafka 보관 기간이 1개월보다 짧으면, 삭제 요청 기한 안에 로그가 저절로 사라져요.
  - **식별자 분리:** 원시 이벤트에는 가명 ID만 두고, 가명 ID ↔ 실제 사용자 매핑은 별도 테이블에 둬요. 삭제 요청이 오면 매핑을 지워요. 단, 전문 26에 따라 가명 데이터도 개인정보이니 이것만으로 "삭제 완료"라고 하기는 어려워요. 다른 정보로 다시 연결할 수 없게 만들어야 해요.
  - **사용자별 암호화 키 삭제 (crypto-shredding):** 사용자마다 다른 키로 민감 필드를 암호화하고, 삭제 요청 때 키를 지워 남은 데이터를 읽을 수 없게 하는 기법이에요. 이것이 GDPR상 삭제로 인정되는지는 상황에 따라 판단이 달라서, 확정적인 기준으로 보지는 말아야 해요.
  - **배치 재작성:** 콜드 스토리지는 주기적으로 파일을 다시 쓰면서 삭제 요청 목록에 있는 행을 빼요.
- **IP 해시는 익명화가 아니에요.** IPv4 주소는 약 43억 개(2³²)라 모두 해시해 보면 원래 값을 쉽게 찾을 수 있어요. 비밀 키를 쓴 해시(HMAC)도 키를 가진 쪽에서는 가명 데이터일 뿐이에요.

**재계산·대사와의 충돌**
- 원시 데이터를 지우면 그 기간은 **다시 계산할 수 없어요.** 그래서 "과금 마감(10번) 전까지만 원시 데이터 보관 → 마감 후에는 집계만 보관"처럼 **마감 기간과 보관 기간을 맞추는** 설계가 자연스러워요. 오래된 데이터를 저렴한 곳으로 옮기는 20장의 냉동 저장소도 보관 기간 규칙과 함께 정해야 해요. (→ [20장 「냉동 저장소」](../Ch20/notes.md#냉동-저장소-cold-storage))

> 💡 보충: 한국 개인정보 보호법 제21조도 보유 기간이 지나거나 처리 목적을 이루는 등 개인정보가 불필요해지면 **지체 없이 파기**하고(다른 법령상 보존 의무가 있으면 예외), 복구·재생되지 않게 조치하라고 해요. 세부 요건은 GDPR과 다르니 서비스 지역마다 따로 확인해야 해요. (출처: [국가법령정보센터: 개인정보 보호법 제21조](https://www.law.go.kr/법령/개인정보보호법/제21조))

(출처: [GDPR 5조](https://gdpr-info.eu/art-5-gdpr/), [GDPR 12조](https://gdpr-info.eu/art-12-gdpr/), [GDPR 17조](https://gdpr-info.eu/art-17-gdpr/), [GDPR 전문 26](https://gdpr-info.eu/recitals/no-26/), [GDPR 전문 30](https://gdpr-info.eu/recitals/no-30/), [유럽사법재판소 C-582/14 Breyer](https://curia.europa.eu/juris/liste.jsf?num=C-582/14))
