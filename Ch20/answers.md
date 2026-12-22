# Chapter 20 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 로그·메트릭·트레이스: [1장 답변 23번](../Ch1/answers.md#23-로그-메트릭-트레이스는-각각-무엇이고-어떻게-다른가요) · 카프카: [19장 정리](../Ch19/notes.md)

---

## 1. 지표 유형(카운터, 게이지, 히스토그램, 서머리)은 어떻게 다른가요? 카운터는 왜 `rate()`로 봐야 하고, 서버가 재시작되면 어떻게 되나요?

notes는 지표를 "이름 + 레이블 + (타임스탬프, 값)"이라는 데이터 모델로만 설명해요. (→ [notes.md 「데이터 모델」](notes.md#데이터-모델-data-model)) 실제로는 **값이 어떤 성질을 갖느냐**에 따라 유형이 나뉘고, 유형마다 올바른 질의 방법이 달라요. 아래는 프로메테우스 기준이에요.

| 유형 | 성질 | 예시 | 보는 방법 |
|---|---|---|---|
| **카운터 (Counter)** | **올라가기만** 해요. 프로세스가 재시작되면 0으로 리셋돼요 | 누적 요청 수, 누적 에러 수, 보낸 바이트 | `rate()` / `increase()`로 **변화량**을 봐요 |
| **게이지 (Gauge)** | 오르내려요 | 메모리 사용량, 큐 길이, 동시 요청 수, 온도 | 값 그대로 봐요. **`rate()`를 쓰면 안 돼요** |
| **히스토그램 (Histogram)** | 관측값을 **버킷별 누적 카운터**로 세요. `_bucket{le="..."}`, `_sum`, `_count`를 내보내요 | 요청 지연 분포 | `histogram_quantile()`로 서버에서 백분위를 계산해요 (→ 10번) |
| **서머리 (Summary)** | 클라이언트가 **백분위를 직접 계산**해서 `{quantile="0.99"}`로 내보내요 | 요청 지연 p50/p99 | 값 그대로 보지만 **여러 인스턴스끼리 합칠 수 없어요** (→ 10번) |

구분 요령은 프로메테우스 문서의 한 줄이에요: **"값이 내려갈 수 있으면 게이지"**예요.

**카운터를 왜 그대로 안 보나요?** 누적값 `1,234,567`은 그 자체로 의미가 없어요. 궁금한 건 "지금 초당 몇 건이냐"예요. 그리고 누적값은 **재시작하면 0으로 떨어져요.** 그래서 단순히 "끝값 − 처음값"을 계산하면 엉터리 결과가 나와요. `rate()`는 값이 줄어든 지점을 **리셋으로 보고 자동 보정**해요.

```python
# 15초마다 수집한 http_requests_total 카운터. 60초 시점에 프로세스가 재시작돼 0부터 다시 셈
samples = [(0, 1000), (15, 1150), (30, 1300), (45, 1450), (60, 30), (75, 180), (90, 330)]

naive = samples[-1][1] - samples[0][1]          # 끝값 - 처음값
increase = 0
for (_, prev), (_, cur) in zip(samples, samples[1:]):
    # 값이 줄었으면 리셋으로 보고, 리셋 뒤 값 전체를 증가분으로 더함
    increase += cur - prev if cur >= prev else cur

span = samples[-1][0] - samples[0][0]
print(f"단순 차이     : {naive}  -> 요청이 '음수'로 줄었다는 엉터리 결과")
print(f"리셋 보정 증가: {increase}건 / {span}초 = 초당 {increase/span:.2f}건")
```

실행 결과:
```
단순 차이     : -670  -> 요청이 '음수'로 줄었다는 엉터리 결과
리셋 보정 증가: 780건 / 90초 = 초당 8.67건
```

**읽는 법:** 보정해도 45초 수집 뒤부터 죽기 직전까지 들어온 요청은 영영 못 봐요. 그래서 카운터 기반 값은 **약간 적게 나올 수 있어요.** 또 실제 `rate()`는 구간 양 끝까지 **외삽(extrapolation)**을 해서, 정수 카운터인데 `increase()` 결과가 소수로 나오기도 해요.

**자주 하는 실수**
- **집계 먼저, rate 나중:** `rate(sum(x))`가 아니라 `sum(rate(x))`예요. 여러 인스턴스를 먼저 더하면 한 대가 리셋된 걸 합계에서 알아챌 수 없어서 보정이 깨져요. 문서도 "항상 `rate()`를 먼저 하고 나서 집계하라"고 해요.
- **게이지에 `rate()`:** 큐 길이에 `rate()`를 쓰면 줄어드는 순간을 리셋으로 오해해요. 게이지의 변화 속도는 `deriv()`나 `delta()`를 써요.
- **처음 보는 레이블은 나중에 생겨요:** `errors_total{code="500"}`은 첫 500 에러가 날 때 처음 생겨요. 그 전에는 "0"이 아니라 **시계열이 없어서** 경보 식이 아예 평가되지 않아요. 문서는 미리 알 수 있는 시계열은 **0으로 먼저 내보내라**고 권해요.

> 💡 보충: notes의 "에이전트에서 카운터를 1분간 모아 보낸다"는 OpenTelemetry로 말하면 **델타(delta) 방식**이에요. 프로메테우스처럼 누적값을 보내는 **누적(cumulative) 방식**은 중간 전송 하나를 잃어도 다음 값에 합계가 남지만, 델타 방식은 그 구간이 통째로 사라져요. (→ 6번)

(출처: [Prometheus: Metric types](https://prometheus.io/docs/concepts/metric_types/), [Prometheus: Query functions (`rate`, `increase`)](https://prometheus.io/docs/prometheus/latest/querying/functions/), [Prometheus: Instrumentation 「Counter vs. gauge」, 「Avoid missing metrics」](https://prometheus.io/docs/practices/instrumentation/))

---

## 2. 카디널리티 폭발은 왜 일어나고, 얼마나 위험하며, 어떻게 막나요?

"레이블 카디널리티를 낮게 유지하라"는 원칙과 `user_id`·전체 URL을 넣지 말라는 보충은 notes에 있어요. (→ [notes.md 「데이터 저장소 선택」](notes.md#데이터-저장소-선택)) 4장 답변에서도 처리율 제한 지표에 사용자 ID를 넣지 말라고 했어요. (→ [4장 답변 14번](../Ch4/answers.md#14-처리율-제한-장치는-어떻게-모니터링하고-규칙을-안전하게-조정하나요))

**왜 "폭발"인가요?** 시계열 수는 레이블 값 개수의 **곱**이에요. 레이블 하나만 잘못 넣어도 덧셈이 아니라 곱셈으로 늘어요.

```python
from math import prod

# http_requests_total 하나에 붙인 레이블과 레이블별 고유 값 개수
base = {"method": 5, "status": 10, "route": 50, "instance": 100}   # route = /users/{id} 같은 경로 템플릿
raw_url = dict(base, route=50 * 2000)       # /users/123 같은 실제 URL을 그대로 넣으면 (경로당 2,000가지)
user = dict(base, user_id=1_000_000)        # 사용자 100만 명의 ID를 추가하면

for name, labels in [("기본", base), ("실제 URL", raw_url), ("user_id 추가", user)]:
    print(f"{name}: 최대 {prod(labels.values()):,}개 시계열")
```

실행 결과:
```
기본: 최대 250,000개 시계열
실제 URL: 최대 500,000,000개 시계열
user_id 추가: 최대 250,000,000,000개 시계열
```

**읽는 법:** 모든 조합이 실제로 나타나지는 않으니 "최대"예요. 그래도 지표 **하나**가 이 장 전체 규모(1,000만 개, → [notes.md 「개략적 요구사항과 가정」](notes.md#개략적-요구사항과-가정-high-level-requirements-and-assumptions))를 훌쩍 넘을 수 있다는 게 핵심이에요.

**무엇이 터지나요?** 프로메테우스 문서는 레이블 조합 하나하나가 **RAM, CPU, 디스크, 네트워크 비용**을 가진 별도 시계열이라고 해요. 구체적으로는 이래요.
- **메모리:** 최근 데이터를 메모리(헤드 블록)에 시계열별로 들고 있어서 시계열 수에 비례해 메모리가 늘어요. (→ 4번)
- **인덱스:** 레이블 값마다 역색인(posting list)이 생겨서 인덱스가 커지고 질의가 느려져요.
- **압축 효율:** 짧게 살다 사라지는 시계열이 많아지면 Gorilla 압축의 이점(같은 시계열 안의 값이 비슷함)을 못 살려요. (→ 3번)
- **연쇄 장애:** 카디널리티가 터지면 **모니터링 시스템이 먼저 죽어요.** 하필 장애 중에 대시보드가 안 열리는 상황이 돼요. (→ 14번)

**막는 방법**

| 단계 | 방법 |
|---|---|
| **설계** | 문서 기준: 지표 대부분은 카디널리티 **10 이하**, **100을 넘거나 넘을 수 있으면** 차원을 줄이거나 다른 방식(로그, 범용 분석 시스템)을 검토해요. 경로는 실제 URL 대신 **라우트 템플릿**(`/users/{id}`)을 써요. 상태 코드는 `2xx`/`5xx`처럼 묶어도 돼요 |
| **수집 시점 방어** | 프로메테우스 `scrape_config`의 **`sample_limit`, `label_limit`**을 걸면 한도를 넘는 대상의 수집이 통째로 실패 처리돼요. 수집 뒤 재레이블링(`metric_relabel_configs`)으로 문제 레이블을 버릴 수도 있어요 |
| **감시** | 대상마다 자동 생성되는 `scrape_series_added`(이번 수집에서 새로 생긴 시계열 수), `scrape_samples_scraped`를 경보로 걸어 두면 배포 직후 폭증을 바로 잡아요 |
| **대안** | 사용자별·요청별 분석이 필요하면 **로그나 추적**에 남겨요 (→ 16번). 고유 값 개수 자체가 궁금하면 HyperLogLog 같은 근사 자료구조를 써요 |

(출처: [Prometheus: Instrumentation 「Do not overuse labels」](https://prometheus.io/docs/practices/instrumentation/), [Prometheus: Metric and label naming](https://prometheus.io/docs/practices/naming/), [Prometheus: Configuration (`sample_limit`, `label_limit`)](https://prometheus.io/docs/prometheus/latest/configuration/configuration/), [Prometheus: Jobs and instances (자동 생성 지표)](https://prometheus.io/docs/concepts/jobs_instances/))

---

## 3. Gorilla 압축(이중 델타, XOR)은 구체적으로 어떻게 비트를 아끼나요?

델타 → 이중 델타 표, "타임스탬프 96%가 1비트", "포인트당 1.37바이트"라는 결과는 notes에 있어요. (→ [notes.md 「데이터 인코딩과 압축」](notes.md#데이터-인코딩과-압축-data-encoding-and-compression)) 여기서는 **실제 비트 규칙**과 직접 계산한 결과를 보여 줘요.

**타임스탬프: 이중 델타 + 가변 길이 (논문 4.1.1절)**
- 블록 헤더에 **2시간 단위로 정렬된** 시작 시각을 저장하고, 첫 타임스탬프는 그 시각과의 차이를 **14비트**로 저장해요. (14비트 = 16,384초, 4시간 남짓까지 표현)
- 이후 이중 델타 D를 이렇게 저장해요.

| D의 범위 | 저장 비트 | 합계 |
|---|---|---|
| 0 | `0` | **1비트** |
| [-63, 64] | `10` + 7비트 | 9비트 |
| [-255, 256] | `110` + 9비트 | 12비트 |
| [-2047, 2048] | `1110` + 12비트 | 16비트 |
| 그 밖 | `1111` + 32비트 | 36비트 |

수집이 한 번 빠져도(델타 60, 60, 121, 59) 이중 델타는 61, -62라서 9비트 구간에 들어가요. 논문은 이 구간들을 실제 운영 데이터에서 압축률이 가장 좋은 값으로 골랐다고 해요.

**값: 이전 값과 XOR (논문 4.1.2절)**
- 첫 값은 64비트 그대로 저장해요.
- 이전 값과 XOR한 결과가 **0이면(값이 같으면) `0` 1비트.**
- 0이 아니면 앞쪽 0의 개수(leading zeros)와 뒤쪽 0의 개수(trailing zeros)를 세서
  - 의미 있는 비트가 **이전 값의 구간 안에 들어가면** `10` + 그 구간 비트만
  - 아니면 `11` + 앞쪽 0 개수(5비트) + 의미 있는 비트 길이(6비트) + 의미 있는 비트
- double 값이 비슷하면 부호·지수·가수 앞부분이 같아서 XOR하면 앞쪽이 0으로 채워져요. 정수 값은 XOR 결과의 뒤쪽 0 개수도 비슷해서 특히 잘 줄어요.

논문의 실제 분포는 값의 **약 51%가 1비트**(이전 값과 같음), 약 30%가 `10`(평균 26.6비트), 약 19%가 `11`(평균 36.9비트)이었어요.

```python
import struct

def dod_bits(dod):
    """Gorilla 논문의 이중 델타 구간별 비트 수 (제어 비트 + 값 비트)"""
    if dod == 0:               return 1          # '0'
    if -63 <= dod <= 64:       return 2 + 7      # '10' + 7비트
    if -255 <= dod <= 256:     return 3 + 9      # '110' + 9비트
    if -2047 <= dod <= 2048:   return 4 + 12     # '1110' + 12비트
    return 4 + 32                                # '1111' + 32비트

def f2u(x):
    return struct.unpack(">Q", struct.pack(">d", x))[0]

def xor_bits(values):
    """Gorilla XOR 인코딩으로 값들을 쓸 때의 비트 수와 경우별 횟수"""
    bits, cases = 64, {"0": 0, "10": 0, "11": 0}   # 첫 값은 압축 없이 64비트
    prev, p_lead, p_trail = f2u(values[0]), None, None
    for v in values[1:]:
        cur = f2u(v); x = cur ^ prev; prev = cur
        if x == 0:
            bits += 1; cases["0"] += 1; continue
        lead = min(64 - x.bit_length(), 31)          # 5비트로 저장하므로 최대 31
        trail = (x & -x).bit_length() - 1
        if p_lead is not None and lead >= p_lead and trail >= p_trail:
            bits += 2 + (64 - p_lead - p_trail); cases["10"] += 1   # 이전 구간 재사용
        else:
            bits += 2 + 5 + 6 + (64 - lead - trail); cases["11"] += 1
            p_lead, p_trail = lead, trail
    return bits, cases

# 10초 주기로 수집한 시계열 (가끔 1초씩 흔들리고, 한 번은 수집이 빠짐)
ts = [1610087371]
for d in [10, 10, 9, 11, 10, 10, 10, 20, 10, 10, 10, 10, 10, 10, 10]:
    ts.append(ts[-1] + d)
vals = [42, 42, 42, 43, 43, 43, 43, 44, 42, 42, 42, 42, 45, 45, 45, 45]   # 정수 위주 지표

deltas = [b - a for a, b in zip(ts, ts[1:])]
dods = [b - a for a, b in zip(deltas, deltas[1:])]
print("델타     :", deltas)
print("이중 델타:", dods)

ts_bits = 64 + 14 + sum(dod_bits(d) for d in dods)   # 헤더 64 + 첫 델타 14 + 나머지
v_bits, cases = xor_bits(vals)
n = len(ts)
raw = n * 16 * 8                                     # 타임스탬프 8B + 값 8B
print(f"포인트 수: {n}개, 원본 {raw}비트 ({n*16}바이트)")
print(f"타임스탬프: {ts_bits}비트, 값: {v_bits}비트  경우별 {cases}")
total = ts_bits + v_bits
print(f"압축 후 {total}비트 = 포인트당 {total/8/n:.2f}바이트 (원본 대비 {raw/total:.1f}배 축소)")
```

실행 결과:
```
델타     : [10, 10, 9, 11, 10, 10, 10, 20, 10, 10, 10, 10, 10, 10, 10]
이중 델타: [0, -1, 2, -1, 0, 0, 10, -10, 0, 0, 0, 0, 0, 0]
포인트 수: 16개, 원본 2048비트 (256바이트)
타임스탬프: 132비트, 값: 115비트  경우별 {'0': 11, '10': 2, '11': 2}
압축 후 247비트 = 포인트당 1.93바이트 (원본 대비 8.3배 축소)
```

**읽는 법**
- 포인트 16개짜리 짧은 예시라서 **헤더(64비트)와 첫 값(64비트)의 고정 비용**이 커요. 논문의 블록은 2시간(1분 주기면 120개, 10초 주기면 720개)이라 고정 비용이 묻히고, 그래서 1.37바이트까지 내려가요.
- 논문은 블록을 2시간보다 길게 잡아도 압축률이 크게 좋아지지 않았다고 해요. 블록이 길수록 짧은 구간 질의도 블록 전체를 풀어야 하니 2시간이 균형점이었어요.
- 압축된 블록은 **처음부터 순서대로만** 풀 수 있어요(앞 값을 알아야 다음 값을 복원). 그래서 TSDB는 시계열마다 **시간 순서대로 추가(append)**하는 걸 전제로 해요. (→ 4번, 7번)

> 💡 보충: 프로메테우스도 이 방식(코드 이름 `XOR` 청크)을 쓰지만 이중 델타 구간이 달라요. 타임스탬프가 **밀리초** 단위라서 `0` / `10`+14비트 / `110`+17비트 / `1110`+20비트 / `1111`+64비트를 써요. 첫 타임스탬프와 첫 델타는 가변 길이 정수(varint)로 저장해요.

(출처: [Gorilla 논문 (VLDB 2015)](https://www.vldb.org/pvldb/vol8/p1816-teller.pdf) 4.1절, [Prometheus 소스 `tsdb/chunkenc/xor.go`](https://github.com/prometheus/prometheus/blob/main/tsdb/chunkenc/xor.go))

---

## 4. 프로메테우스 TSDB는 내부에서 어떻게 동작하나요? (헤드 블록, WAL, 2시간 블록, 컴팩션)

notes는 "TSDB 내부는 틈새 지식이라 면접에서 몰라도 된다"고 하면서 "메모리 캐시 + 디스크 저장소" 구조라고만 해요. (→ [notes.md 「데이터 저장소 선택」](notes.md#데이터-저장소-선택)) 이력서에 썼다면 물어볼 수 있는 수준으로 정리해요. 구조는 6장의 LSM 쓰기 경로(커밋 로그 → 멤테이블 → SSTable)와 아주 닮았어요. (→ [6장 답변 13번](../Ch6/answers.md#13-쓰기-경로커밋-로그--멤테이블--sstable는-왜-이렇게-생겼나요-서버가-갑자기-죽으면-데이터는-안전한가요))

**쓰기 경로**

```
수집한 샘플
 → WAL에 먼저 기록 (wal/ 디렉터리, 128MB 세그먼트)          ← 6장의 커밋 로그
 → 메모리의 헤드 블록(head block)에 시계열별로 추가          ← 멤테이블
     (가득 찬 청크는 chunks_head/로 내려 메모리 부담을 줄임)
 → 약 2시간 분량이 차면 불변(immutable) 블록으로 디스크에 저장  ← SSTable
 → 백그라운드 컴팩션: 작은 블록들을 큰 블록으로 합침
 → 보관 기간이 지난 블록은 통째로 삭제
```

**블록 하나의 구성**

| 파일 | 내용 |
|---|---|
| `chunks/` | 압축된 샘플 (→ 3번). 세그먼트 파일 하나당 기본 최대 512MB |
| `index` | 레이블 → 시계열 → 청크 위치를 찾는 역색인 |
| `meta.json` | 블록의 시간 범위 등 메타데이터 |
| `tombstones` | API로 지운 시계열 기록. 데이터를 바로 지우지 않고 "지움" 표시만 해요 |

**숫자로 보는 기본값 (공식 문서)**

| 항목 | 값 |
|---|---|
| 블록 단위 | **2시간** |
| WAL | 128MB 세그먼트, 최소 3개 파일 유지 (부하가 크면 2시간 원본을 담을 만큼 더) |
| 컴팩션 최대 블록 길이 | 보관 기간의 **10% 또는 31일** 중 작은 쪽 |
| 기본 보관 기간 | **15일** (`--storage.tsdb.retention.time`) |
| 샘플당 크기 | 평균 **1~2바이트** |

**왜 이렇게 생겼나요?**
- **최근 데이터는 메모리에:** notes의 "질의의 85%가 최근 26시간"과 같은 생각이에요. (→ [notes.md 「저장소 계층」](notes.md#저장소-계층-storage-layer))
- **블록을 시간으로 자르면 삭제가 공짜예요.** 보관 기간이 지난 블록 디렉터리를 지우면 끝이에요. 행 단위 삭제가 필요 없어요. (단, 문서상 만료 블록 정리에 최대 2시간이 걸릴 수 있어요)
- **질의 범위에 겹치는 블록만** 열면 돼요. "최근 1시간" 질의는 헤드 블록만 봐요.
- **불변 블록이라** 백업, 오브젝트 스토리지 업로드(→ 8번)가 쉬워요.

**한계 (문서가 직접 밝힌 것)**
- 로컬 저장소는 **클러스터링도 복제도 안 돼요.** 디스크가 죽으면 그 데이터는 끝이에요. 그래서 고가용성은 "똑같은 프로메테우스 두 대"로, 장기 보관은 원격 저장소로 풀어요. (→ 8번, 14번)
- **NFS(AWS EFS 포함)는 지원하지 않아요.**
- 기본적으로 시계열마다 **시간 순서대로** 들어와야 해요. 늦게 도착한 샘플을 받으려면 `out_of_order_time_window`를 따로 켜야 해요. notes의 "수집 파이프라인 집계는 늦게 도착한 데이터 처리가 어렵다"와 같은 문제예요. (→ [notes.md 「집계는 어디서 할까?」](notes.md#집계는-어디서-할까-where-aggregations-can-happen))

(출처: [Prometheus: Storage](https://prometheus.io/docs/prometheus/latest/storage/), [Prometheus: Using Prometheus as your OpenTelemetry backend 「out-of-order」](https://prometheus.io/docs/guides/opentelemetry/))

---

## 5. 풀과 푸시는 실제로 어떻게 고르나요? 짧은 작업과 Pushgateway는 어떻게 다루나요?

여섯 가지 기준 비교표와 "확실한 승자는 없다"는 결론, "푸시 = UDP"가 과한 일반화라는 검토는 notes에 있어요. (→ [notes.md 「풀 vs 푸시, 어느 쪽이 나을까?」](notes.md#풀-vs-푸시-어느-쪽이-나을까)) 여기서는 **실무에서 결정을 가르는 질문**과 Pushgateway의 함정을 정리해요.

**결정을 가르는 질문**

| 질문 | 그렇다면 |
|---|---|
| 수집 대상의 목록(서비스 탐색)을 중앙에서 알 수 있나요? (쿠버네티스 등) | **풀**이 자연스러워요. `up` 지표로 "대상이 죽었다"를 공짜로 알아요 |
| 수집기가 대상에 **접속할 수 없는** 네트워크인가요? (방화벽, NAT, 고객 단말, IoT) | **푸시**. 또는 프로메테우스 서버를 같은 네트워크 안에 두거나, 방화벽을 넘는 PushProx 같은 도구를 써요 |
| 수집 주기보다 **빨리 끝나는 작업**인가요? | 아래 Pushgateway 절 |
| 이벤트 단위로 보내야 하나요? (StatsD식 "요청 하나 끝날 때마다 +1") | **푸시** + 에이전트에서 집계 (→ [notes.md 「집계는 어디서 할까?」](notes.md#집계는-어디서-할까-where-aggregations-can-happen)) |
| SaaS(Datadog, CloudWatch)로 보내나요? | 사실상 **푸시**예요. 에이전트가 로컬에서 긁어(pull) 와서 밖으로 밀어(push) 내는 **혼합형**이 흔해요 |

프로메테우스 FAQ도 "풀이 **약간** 낫다고 보지만 이건 사소한 요소"라고 말해요. 결국 **네트워크 구조와 대상 목록을 누가 아느냐**가 더 큰 기준이에요.

**짧은 작업(short-lived job)과 Pushgateway**

Pushgateway는 작업이 끝나기 전에 지표를 밀어 넣어 두면 프로메테우스가 나중에 긁어 가는 중간 저장소예요. 그런데 문서는 **"제한된 경우에만"** 쓰라고 해요. 이유는 세 가지예요.
1. 여러 인스턴스가 하나의 게이트웨이를 쓰면 게이트웨이가 **단일 장애 지점이자 병목**이 돼요.
2. 인스턴스별 **`up` 상태 확인을 잃어요.** 풀의 가장 큰 장점이 사라져요.
3. 밀어 넣은 시계열은 **API로 지우기 전까지 영원히 남아요.** 작업이 사라져도 마지막 값이 계속 보여서 "살아 있는 것처럼" 착각하게 해요.

문서가 인정하는 거의 유일한 용도는 **서비스 단위 배치 작업의 결과**(예: "야간 백업 작업이 마지막으로 성공한 시각")예요. 이때는 인스턴스·머신 레이블을 붙이지 않아요.

**대안**

| 상황 | 대안 |
|---|---|
| 머신에 묶인 배치 작업 (보안 업데이트 크론 등) | node exporter의 **textfile collector**: 작업이 파일에 지표를 써 두면 상시 떠 있는 node exporter가 대신 내보내요 |
| 경보에 쓸 것 | 작업마다 `last_success_timestamp_seconds`를 기록하고 "`time() - 그 값 > 26h`면 경보"처럼 **안 돌았음**을 잡아요 |
| OpenTelemetry를 쓰는 환경 | 작업이 OTLP로 컬렉터에 밀어 넣어요 (→ 6번) |

(출처: [Prometheus: When to use the Pushgateway](https://prometheus.io/docs/practices/pushing/), [Prometheus: FAQ](https://prometheus.io/docs/introduction/faq/))

---

## 6. OpenTelemetry와 OTLP는 무엇이고, 이 장의 설계 어디에 들어가나요?

notes는 OpenTelemetry를 "세 가지를 하나의 표준으로 수집하는 도구"라고만 소개해요. (→ [notes.md 「비기능 요구사항」 보충](notes.md#비기능-요구사항-non-functional-requirements)) 1장 답변에도 한 줄 있어요. (→ [1장 답변 23번](../Ch1/answers.md#23-로그-메트릭-트레이스는-각각-무엇이고-어떻게-다른가요))

**구성요소**

| 이름 | 역할 | 이 장의 어디? |
|---|---|---|
| **API / SDK** | 애플리케이션 코드에서 지표·추적·로그를 만드는 언어별 라이브러리 | 지표 출처의 "클라이언트 라이브러리" |
| **OTLP** | 데이터를 주고받는 **전송 규약**. gRPC(기본 포트 4317)와 HTTP(기본 4318, 지표 경로 `/v1/metrics`) | 출처 → 수집기 구간의 프로토콜 |
| **Collector** | 받고(receiver) → 가공하고(processor) → 내보내는(exporter) 독립 프로세스. 에이전트로도, 중앙 게이트웨이로도 둬요 | **수집 에이전트**와 **지표 수집기** |

OTLP 명세는 추적·지표·로그 세 신호 모두 **안정(Stable)** 상태예요.

**왜 쓰나요?** notes의 비기능 요구사항 중 **유연성**("새 기술을 쉽게 통합")에 딱 맞아요. 앱은 OTLP로만 보내고, 컬렉터 설정만 바꿔서 백엔드를 프로메테우스 → Mimir → 상용 SaaS로 옮길 수 있어요. 벤더마다 다른 에이전트를 깔 필요가 없어요.

**프로메테우스와 함께 쓸 때 알아둘 점**
- 프로메테우스는 `--web.enable-otlp-receiver` 옵션으로 **OTLP를 직접 받을 수 있어요** (경로 `/api/v1/otlp/v1/metrics`). 즉 풀 기반 프로메테우스가 **푸시도 받는** 셈이에요. notes의 "큰 조직은 둘 다 지원"이 제품 차원에서 이뤄진 예예요.
- **시간성(temporality):** OpenTelemetry는 카운터를 **누적(cumulative)** 또는 **델타(delta)**로 보낼 수 있어요. 프로메테우스는 누적이 기본이고, 델타 지원은 실험 기능(`otlp-deltatocumulative`)으로 누적으로 바꿔서 저장해요.

| | 누적 (cumulative) | 델타 (delta) |
|---|---|---|
| 보내는 값 | 시작 이후 합계 | 직전 전송 이후 증가분 |
| 전송 하나를 잃으면 | 다음 값에 합계가 남아 **자연히 메워져요** | 그 구간이 **사라져요** |
| 보내는 쪽 부담 | 모든 시계열의 합계를 계속 **기억**해야 해요 (카디널리티만큼 메모리) | 기억할 게 적어요. 카디널리티 비용을 **프로세스 밖으로** 넘겨요 |

- 컬렉터를 여러 대 두면 같은 시계열의 샘플이 **순서가 뒤바뀌어** 도착할 수 있어서, 프로메테우스 가이드는 out-of-order 수집(예: 30분 창)을 켜라고 권해요. (→ 4번)
- 리소스 속성(`service.name` 등)은 기본으로 레이블이 되지 않아요. 필요한 것만 승격(promote)해요. 전부 레이블로 만들면 카디널리티가 터져요. (→ 2번)

(출처: [OpenTelemetry: OTLP Specification](https://opentelemetry.io/docs/specs/otlp/), [OpenTelemetry: Metrics Data Model 「Temporality」](https://opentelemetry.io/docs/specs/otel/metrics/data-model/), [Prometheus: Using Prometheus as your OpenTelemetry backend](https://prometheus.io/docs/guides/opentelemetry/))

---

## 7. 카프카에 "지표 이름마다 파티션 하나"를 두는 설계는 괜찮은가요? 카프카 대신 무엇을 쓸 수 있나요?

notes에는 "지표 이름마다 파티션 하나 → 더 확장하려면 레이블로 더 나누고 우선순위를 둔다"와 카프카의 운영 부담, Gorilla 대안이 있어요. (→ [notes.md 「지표 전송 파이프라인의 규모 확장」](notes.md#지표-전송-파이프라인의-규모-확장-scale-the-metrics-transmission-pipeline)) 파티션·소비자 그룹·전달 보장의 원리는 19장 정리를 봐요. (→ [19장 「토픽, 파티션, 브로커」](../Ch19/notes.md#토픽-파티션-브로커-topics-partitions-and-brokers), [「소비자 그룹」](../Ch19/notes.md#소비자-그룹-consumer-groups))

**"지표 이름 = 파티션"의 문제**

| 문제 | 설명 |
|---|---|
| **핫 파티션** | `cpu.load`는 서버 10만 대가 모두 보내고, 어떤 지표는 몇 대만 보내요. 지표 이름 단위로 자르면 파티션 크기가 수천 배 차이 나요. 소비자 하나가 큰 파티션 하나를 감당 못 하면 확장할 방법이 없어요 (한 파티션은 소비자 그룹에서 한 소비자만 읽어요) |
| **파티션 수** | 지표 이름은 수천~수만 개예요. 이름마다 파티션을 주면 파티션이 너무 많아져요. 결국 `hash(이름) % N`으로 여러 이름을 한 파티션에 몰게 돼요 |
| **파티션 늘리기** | 카프카는 파티션을 늘릴 수만 있고, 늘리면 같은 키가 다른 파티션으로 가요. (→ [19장 「파티션」 보충](../Ch19/notes.md#파티션-partition)) |

**보통 쓰는 키: 시계열 ID** (`hash(지표 이름 + 정렬된 레이블)`)
- 같은 시계열은 **항상 같은 파티션**으로 가서 **시간 순서가 지켜져요.** 3번의 압축과 4번의 TSDB가 "시계열별 순서대로 추가"를 전제로 하니 이게 중요해요.
- 시계열 수(1,000만 개)가 많아서 파티션에 **고르게** 퍼져요.
- 대신 "지표 이름별 집계"를 하려면 여러 파티션을 모아야 해요. notes가 말한 장점(이름별 집계가 쉬움)과 **균등 분산**을 맞바꾸는 거예요. 집계가 필요하면 질의 시점에 하거나, 스트림 처리에서 키를 다시 나눠요(repartition).

**전달 보장은 얼마나 필요한가요?** 19장 표에서 "최대 한 번"의 적합한 용도로 **모니터링 지표**가 나와요. (→ [19장 「메시지 전달 방식」](../Ch19/notes.md#메시지-전달-방식-data-delivery-semantics)) 지표는 하나쯤 잃어도 다음 값이 곧 오고, 카운터는 누적값이라 다음 샘플에 합계가 남아요(→ 1번). 중복은 TSDB가 같은 (시계열, 타임스탬프)를 덮어쓰거나 버려서 대부분 무해해요. 그래서 경보 파이프라인보다 느슨하게 설정해도 돼요.

**카프카 대신 쓰는 것들**

| 방식 | 설명 |
|---|---|
| **에이전트 쪽 디스크 버퍼** | 프로메테우스 **Agent 모드**(v2.32에서 도입)는 질의·경보·로컬 저장을 끄고 **WAL에 쌓았다가 remote write**로 보내요. 원격 저장소가 잠시 죽어도 WAL이 버퍼 역할을 해요 |
| **쓰기 처리량이 높은 TSDB를 바로** | notes의 Gorilla 맥락이에요. 수집기가 TSDB 클러스터에 직접 쓰고, TSDB가 복제(예: Mimir의 기본 복제 계수 3)로 유실을 막아요 (→ 8번) |
| **TSDB 안에 카프카를 품은 구조** | Grafana Mimir의 **ingest storage 아키텍처**는 쓰기 경로에 카프카(호환) 파티션을 두고, 파티션마다 수집기(ingester) 두 대가 읽어요. 이 장의 "수집기 → 카프카 → 소비자 → TSDB"를 제품 안에 넣은 셈이에요 |

(출처: [Prometheus 블로그: Introducing Prometheus Agent Mode](https://prometheus.io/blog/2021/11/16/agent/), [Grafana Mimir: Ingester](https://grafana.com/docs/mimir/latest/references/architecture/components/ingester/))

---

## 8. 프로메테우스 한 대로 1년 보관이 안 되면 어떻게 하나요? remote write와 장기 저장소(Thanos, Mimir, VictoriaMetrics)는 어떻게 다른가요?

notes는 "시계열 DB를 신중하게 고르라"와 냉동 저장소까지만 말해요. (→ [notes.md 「저장소 계층」](notes.md#저장소-계층-storage-layer)) 프로메테우스 로컬 저장소는 **클러스터링·복제가 안 되고** 기본 보관이 15일이라(→ 4번), 이 장의 요구사항(1년 보관, 높은 안정성)은 단독으로 못 맞춰요.

**한 대가 어디까지 버티나요?** 프로메테우스 FAQ는 인스턴스 하나가 **활성 시계열 수천만 개**를 처리할 수 있다고 해요. 이 장 규모(1,000만 개)는 처리량만 보면 한 대 범위일 수 있어요. 문제는 **처리량보다 보관 기간, 내구성, 여러 대를 합친 전역 질의**예요.

**두 가지 연결 방식**
- **remote write:** 프로메테우스(또는 에이전트)가 받은 샘플을 **실시간으로** 원격 저장소에 HTTP로 보내요. 형식은 snappy로 압축한 protobuf예요.
- **블록 업로드:** 2시간마다 만들어지는 **불변 블록을 오브젝트 스토리지(S3 등)에 올려요.** Thanos sidecar 방식이에요. (→ 4번)

**대표 장기 저장소 비교**

| | Thanos | Grafana Mimir | VictoriaMetrics (클러스터) |
|---|---|---|---|
| 데이터 유입 | **sidecar가 블록 업로드**(기본), 또는 Receive로 remote write | **remote write** (distributor → ingester) | **remote write** 등 (vminsert) |
| 장기 저장 위치 | **오브젝트 스토리지** | **오브젝트 스토리지** (ingester가 기본 2시간마다 블록 업로드) | **각 vmstorage 노드의 전용 디스크** |
| 복제·내구성 | 오브젝트 스토리지가 담당. 프로메테우스 HA 쌍의 중복은 질의 시 replica 레이블로 제거 | ingester 복제 계수 기본 **3**, 존(zone) 인식 복제 | 기본은 하부 스토리지에 맡김. `-replicationFactor=N`으로 앱 수준 복제 |
| 특징 | 기존 프로메테우스에 붙이기 쉬움 | 수평 확장, 멀티테넌트 | vmstorage끼리 아무것도 공유하지 않는(shared-nothing) 구조, 운영 단순 |

**이 장의 설계와 연결하면**
- 질의 서비스(→ [notes.md 「질의 서비스」](notes.md#질의-서비스-query-service))는 Thanos Querier, Mimir query-frontend, vmselect가 맡아요. 셋 다 **PromQL 호환 API**를 내놔서 그라파나가 그대로 붙어요. notes의 "질의 서비스를 분리하면 DB를 자유롭게 교체"가 PromQL이라는 공통 인터페이스로 이뤄진 셈이에요.
- 냉동 저장소는 오브젝트 스토리지의 저렴한 등급으로 대신해요. (→ [14장 답변 12번](../Ch14/answers.md#12-원본-동영상과-트랜스코딩된-동영상은-어떤-저장소-계층에-두나요))
- 다운샘플링은 Thanos(Compactor)와 VictoriaMetrics(Enterprise)가 기능으로 제공해요. 방식 차이는 9번을 봐요.
- 고가용성은 **똑같은 프로메테우스 두 대**가 같은 대상을 긁고, 중복은 장기 저장소나 Thanos가 제거해요. FAQ가 직접 권하는 방식이에요.

> 💡 보충: VictoriaMetrics 문서 기준으로 vmstorage는 `-storageDataPath`의 전용 저장소를 쓰고, 문서 예시는 클라우드 영구 디스크예요. Thanos·Mimir처럼 오브젝트 스토리지를 기본 저장소로 쓰는 구조는 아니에요.

(출처: [Prometheus: Storage 「Remote storage integrations」](https://prometheus.io/docs/prometheus/latest/storage/), [Prometheus: Remote-Write specification](https://prometheus.io/docs/specs/prw/remote_write_spec/), [Prometheus: FAQ](https://prometheus.io/docs/introduction/faq/), [Thanos: Sidecar](https://thanos.io/tip/components/sidecar.md/), [Thanos: Quick tutorial](https://thanos.io/tip/thanos/quick-tutorial.md/), [Grafana Mimir: Ingester](https://grafana.com/docs/mimir/latest/references/architecture/components/ingester/), [VictoriaMetrics: Cluster version](https://docs.victoriametrics.com/victoriametrics/cluster-victoriametrics/))

---

## 9. 다운샘플링을 하면 무엇을 잃나요? 어떤 값을 남겨야 하나요?

보관 정책(7일 원본 → 30일 1분 → 1년 1시간), 평균 계산 오류 검토, "min/max/sum/count를 함께 저장"한다는 보충은 notes에 있어요. (→ [notes.md 「다운샘플링」](notes.md#다운샘플링-down-sampling))

**평균만 남기면 잃는 것**

| 잃는 것 | 예시 |
|---|---|
| **순간 급등(spike)** | CPU가 10초 동안 100%를 찍고 나머지 50초는 10%면 1분 평균은 25%예요. "CPU 100% 찍은 적 있나?"에 답할 수 없어요 |
| **다시 집계할 능력** | 1분 평균 60개를 평균 내면 1시간 평균이 되지만, 구간마다 샘플 수가 다르면(수집 누락) **틀려요.** sum과 count가 있어야 정확히 다시 합칠 수 있어요 |
| **백분위** | 1분 p99들을 평균 내도 1시간 p99가 안 돼요 (→ 10번) |
| **카운터 리셋 정보** | 카운터를 평균 내면 리셋 지점이 뭉개져서 `rate()`가 틀려져요 |

**그래서 무엇을 남기나요?**

| 지표 유형 | 남길 값 | 이유 |
|---|---|---|
| 게이지 | **min, max, sum, count** | 평균 = sum/count를 정확히 다시 계산하고, 급등은 max로 남겨요 |
| 카운터 | **리셋 보정된 증가량**(또는 구간 끝 값) | `rate()`를 다시 계산할 수 있게 |
| 히스토그램 | **버킷별 카운터 증가량** | 버킷은 더할 수 있으니 해상도를 낮춰도 백분위를 다시 계산할 수 있어요 |

**실제 제품은 어떻게 하나요?**
- **Thanos Compactor:** 40시간이 넘은 블록에 **5분** 해상도, 10일이 넘은 블록에 **1시간** 해상도를 만들어요. 다운샘플 청크에 **count, sum, min, max, 카운터** 값을 함께 저장해서 위 표대로 동작해요.
  - 흔한 오해: 문서가 직접 "다운샘플링의 첫 목표는 **저장 공간 절약이 아니다**"라고 해요. 원본 블록 하나에 비슷한 크기의 다운샘플 블록이 두 개 더 생겨서, 모든 해상도를 다 보관하면 오히려 **약 3배**가 될 수 있어요. 목적은 **긴 기간 질의를 빠르게** 하는 거예요. 공간은 해상도별 보관 기간(`--retention.resolution-raw` 등)을 다르게 줘야 줄어요. notes의 "7일 원본 → 30일 1분 → 1년 1시간"이 바로 해상도별 보관 기간이에요.
- **VictoriaMetrics (Enterprise):** 구간마다 **마지막 샘플 하나만** 남기고 나머지는 버려요. 단순하고 카운터에는 잘 맞지만, 게이지의 급등은 잃어요.

**질의할 때 주의:** 1분 해상도 데이터에 `rate(x[30s])`처럼 **해상도보다 짧은 창**을 쓰면 샘플이 하나뿐이라 결과가 비어요. 다운샘플 데이터를 볼 때는 창을 해상도의 몇 배로 잡아요.

(출처: [Thanos: Compactor 「Downsampling」](https://thanos.io/tip/components/compact.md/), [VictoriaMetrics: Downsampling](https://docs.victoriametrics.com/victoriametrics/#downsampling))

---

## 10. p99 같은 백분위는 왜 평균 내면 안 되나요? 히스토그램과 t-digest는 어떻게 해결하나요?

notes의 그라파나 대시보드에 "페이지 로드 시간 분포(백분위)"가 나오고, 다운샘플링에서 평균의 한계를 말해요. (→ [notes.md 「시각화 시스템」](notes.md#시각화-시스템-visualization-system), [「다운샘플링」](notes.md#다운샘플링-down-sampling)) 여기서는 **백분위는 더하거나 평균 낼 수 없다**는 점을 숫자로 보여 줘요.

**왜 안 되나요?** 백분위는 "정렬했을 때 몇 번째 값"이라 **요청 수(가중치)와 분포 모양**을 담고 있지 않아요. 서버 A의 p99와 서버 B의 p99만으로는 합친 분포의 p99를 알 수 없어요.

```python
import math

def p(data, q):                      # 정확한 백분위 (nearest-rank)
    s = sorted(data)
    return s[math.ceil(q * len(s)) - 1]

# 서버 A: 요청 9,000건, 10~59.5ms / 서버 B: 요청 1,000건, 200~497ms (느린 서버)
a = [10 + (i % 100) * 0.5 for i in range(9000)]
b = [200 + (i % 100) * 3 for i in range(1000)]

print(f"A의 p99 = {p(a, .99)}ms, B의 p99 = {p(b, .99)}ms")
print(f"p99들의 평균        = {(p(a, .99) + p(b, .99)) / 2}ms   <- 틀린 방법")
print(f"전체 요청의 진짜 p99 = {p(a + b, .99)}ms")

# 히스토그램: 서버마다 버킷별 누적 개수만 보내고, 합친 뒤 백분위를 추정
bounds = [25, 50, 100, 250, 500, 1000, math.inf]
def buckets(data):                   # le(이하) 누적 카운트
    return [sum(1 for x in data if x <= le) for le in bounds]

merged = [x + y for x, y in zip(buckets(a), buckets(b))]    # 버킷끼리 더하기만 하면 됨

def hist_quantile(q, cum):           # Prometheus histogram_quantile과 같은 선형 보간
    rank = q * cum[-1]
    for i, c in enumerate(cum):
        if c >= rank:
            lo = bounds[i - 1] if i else 0
            prev = cum[i - 1] if i else 0
            return lo + (bounds[i] - lo) * (rank - prev) / (c - prev)

print("합친 버킷 누적 개수:", dict(zip(map(str, bounds), merged)))
print(f"히스토그램으로 추정한 p99 = {hist_quantile(.99, merged):.1f}ms")
```

실행 결과:
```
A의 p99 = 59.0ms, B의 p99 = 494ms
p99들의 평균        = 276.5ms   <- 틀린 방법
전체 요청의 진짜 p99 = 467ms
합친 버킷 누적 개수: {'25': 2790, '50': 7290, '100': 9000, '250': 9170, '500': 10000, '1000': 10000, 'inf': 10000}
히스토그램으로 추정한 p99 = 469.9ms
```

**읽는 법**
- p99 평균(276.5ms)은 진짜 값(467ms)의 **약 60%**예요. 느린 서버의 요청이 전체의 10%라서, 전체 p99는 사실상 느린 서버가 결정해요. 평균은 이걸 반으로 희석해요. 반대 방향으로 틀릴 수도 있어요.
- 히스토그램은 **버킷 카운터를 더하기만** 하면 합쳐져요. 추정값(469.9ms)의 오차는 그 백분위가 들어간 **버킷 폭**(여기서는 250~500ms)이 결정해요.

**세 가지 해결책 비교** (프로메테우스 문서 표를 정리)

| | 서머리 | 고전 히스토그램 | 네이티브 히스토그램 / t-digest |
|---|---|---|---|
| 여러 인스턴스 합치기 | **불가** | 가능 (버킷 경계가 같을 때만) | 가능 |
| 오차 | 설정 가능, 보통 아주 작음 | **버킷 폭**에 좌우 | 해상도에 좌우, 꼬리(p99.9)도 정확한 편 |
| 비용 | 클라이언트가 계산 (비쌈) | 클라이언트는 카운터만 증가 (쌈), 서버 계산 | 비슷 |

- **고전 히스토그램의 함정:** 문서 예시에서 진짜 p95가 220ms인데 200~300ms 버킷에 들어가 **295ms**로 추정됐어요. SLO 경계값(예: 300ms)에 **버킷 경계를 맞춰** 두는 게 요령이에요.
- **네이티브 히스토그램:** 프로메테우스의 새 형식으로, 버킷 경계를 지수적으로 자동 설정해서 해상도가 높고 항상 합칠 수 있어요. 문서는 클라이언트 라이브러리가 지원하면(현재 Go, Java) 이쪽을 권해요. OpenTelemetry의 **지수 히스토그램(exponential histogram)**도 같은 생각이에요.
- **t-digest:** Dunning과 Ertl의 근사 백분위 자료구조예요. 작은 요약(sketch)을 **합칠 수 있고**, 정확도가 `max(q, 1−q)`에 비례해서 **양 끝(p99, p99.9)일수록 더 정확**해요. 그래서 다운샘플링(→ 9번)이나 서버 여러 대의 지연을 합칠 때 유용해요.

> 💡 보충: Google SRE 책도 "평균 기반으로 설계하고 싶은 유혹"을 경고하며, 실제 지연 값 대신 **지연 구간별 요청 수(히스토그램)를 모으라**고 권해요.

(출처: [Prometheus: Histograms and summaries](https://prometheus.io/docs/practices/histograms/), [Prometheus: Metric types 「Native histograms」](https://prometheus.io/docs/concepts/metric_types/), [Dunning & Ertl, "Computing Extremely Accurate Quantiles Using t-Digests"](https://arxiv.org/abs/1902.04023), [Google SRE Book: Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/))

---

## 11. 경보 규칙의 `for`는 어떻게 동작하나요? 경보 규칙을 쓸 때 주의할 점은?

`expr: up == 0`, `for: 5m`, `severity: page`의 뜻과 최상위 `groups:`가 빠졌다는 보충은 notes에 있어요. (→ [notes.md 「경보 시스템」](notes.md#경보-시스템-alerting-system))

**`for`의 동작: 상태 기계**

```
inactive ──(식이 결과를 냄)──▶ pending ──(for 동안 매 평가마다 계속 참)──▶ firing
    ▲                            │                                       │
    └──────(한 번이라도 거짓)─────┘                                       │
    └──────────────────(식이 거짓, keep_firing_for가 지나면)──────────────┘
```

- 규칙은 `evaluation_interval`(기본 **1분**)마다 평가돼요. notes의 "경보 관리자가 정해진 주기로 질의 서비스를 호출"이 이 부분이에요.
- 식이 처음 참이 되면 바로 울리지 않고 **pending**이에요. `for` 기간 동안 **매 평가마다** 계속 참이어야 **firing**이 돼요. 중간에 한 번이라도 거짓이면 처음부터 다시 세요.
- `for`가 없으면 첫 평가에서 바로 firing이에요.
- **`keep_firing_for`:** 조건이 마지막으로 참이었던 뒤에도 일정 시간 firing을 유지해요. 값이 들쭉날쭉해 울렸다 꺼졌다를 반복하는 경보(flapping)나 데이터가 잠깐 비어서 생기는 **가짜 해결(resolved)**을 막아요.
- pending·firing 상태는 `ALERTS`라는 시계열로도 저장돼서, 경보 이력을 대시보드에 그릴 수 있어요.

**실제 감지까지 걸리는 시간 (최악)**

```
수집 주기 + 평가 주기 + for + Alertmanager group_wait(→ 12번)
예) 1분 + 1분 + 5분 + 30초 ≈ 7분 30초
```

`for`를 길게 잡을수록 거짓 경보는 줄지만 **감지가 늦어져요.** 이 맞바꿈을 수식으로 다루는 게 13번의 소진율 경보예요.

**규칙을 쓸 때 주의할 점**

| 함정 | 설명 | 대책 |
|---|---|---|
| **데이터가 없으면 안 울려요** | 대상이 서비스 탐색에서 아예 빠지면 그 대상의 `up` 시계열 자체가 없어서 `up == 0`은 결과가 비어요 | 작업 전체가 사라지는 경우는 `absent(up{job="api"})`로, 일부가 빠지는 경우는 `count(up{job="api"}) < 기대 대수`로 따로 경보 |
| **rate 창이 너무 짧음** | `rate(x[1m])`인데 수집 주기가 1분이면 샘플이 1~2개라 결과가 불안정하거나 비어요 | 창을 수집 주기의 몇 배로 |
| **원인 기반 경보 남발** | "CPU 90%" 같은 원인 경보는 사용자 영향이 없어도 울려요 | Google SRE 책: **증상(무엇이 고장났나)**을 먼저, 원인(왜)은 대시보드로. "**모든 호출(page)은 조치 가능해야**" 해요 |
| **심각도 구분 없음** | 모든 경보가 전화를 울리면 경보 피로가 생겨요 | `severity: page`(즉시 대응)와 `ticket`(업무 시간 처리)을 나눠요 (→ 13번) |

> 💡 보충: Google SRE 책은 "네 가지 황금 신호"로 **지연(latency), 트래픽(traffic), 에러(errors), 포화도(saturation)**를 들어요. 이 넷을 재고 문제가 있을 때 사람을 부르면 "적어도 괜찮은 수준"의 모니터링이 된다고 해요.

(출처: [Prometheus: Alerting rules](https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/), [Prometheus: Configuration (`evaluation_interval`)](https://prometheus.io/docs/prometheus/latest/configuration/configuration/), [Google SRE Book: Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/))

---

## 12. Alertmanager의 그룹화, 억제, 묵음, 중복 제거는 어떻게 동작하나요? 경보 관리자 자체의 고가용성은?

notes의 경보 관리자는 "필터링·병합·중복 제거, 접근 제어, 재시도"를 하고, 보충에 Alertmanager가 "그룹화·억제·묵음"을 지원한다고 짧게 나와요. (→ [notes.md 「경보 시스템」](notes.md#경보-시스템-alerting-system))

**역할 분담:** 프로메테우스의 경보 규칙은 "언제 경보 상태인가"만 판단해요. 문서도 규칙만으로는 "완전한 알림 솔루션이 아니다"라고 해요. **알림을 언제, 누구에게, 몇 번 보낼지**는 Alertmanager가 맡아요. notes 그림의 ②~⑦을 이 둘이 나눠 갖는 셈이에요.

**네 가지 기능**

| 기능 | 하는 일 | 예시 |
|---|---|---|
| **그룹화 (grouping)** | 비슷한 경보를 **알림 하나로** 묶어요 | 네트워크 분할로 인스턴스 수백 대가 동시에 죽으면, 알림 수백 개 대신 "api 클러스터: 인스턴스 312대 down" 하나 |
| **억제 (inhibition)** | 어떤 경보가 울리는 동안 **관련된 다른 경보를 숨겨요** | "클러스터 전체 접근 불가"가 울리면 그 클러스터의 개별 인스턴스 경보는 보내지 않아요 |
| **묵음 (silence)** | 조건에 맞는 경보를 **일정 시간 꺼요** | 예정된 점검 시간 2시간 동안 `cluster="db-1"` 경보 끄기 |
| **중복 제거 (dedup)** | 같은 경보가 계속 들어와도 정해진 간격으로만 보내요 | 아래 타이머 |

**그룹 타이머 (기본값)**

| 설정 | 기본값 | 의미 |
|---|---|---|
| `group_wait` | **30초** | 새 그룹의 첫 알림을 보내기 전 기다리는 시간. 같이 터질 경보를 모아요 |
| `group_interval` | **5분** | 이미 보낸 그룹에 새 경보가 추가됐을 때 다음 알림까지 기다리는 시간 |
| `repeat_interval` | **4시간** | 아무 변화가 없어도 같은 알림을 다시 보내는 간격 |

`group_by`에 무엇을 넣느냐가 핵심이에요. `[alertname, cluster]`처럼 잡으면 "클러스터별 장애 하나 = 알림 하나"가 돼요. 너무 잘게(`instance`까지) 넣으면 그룹화 효과가 사라져요.

**고가용성**
- Alertmanager는 여러 대로 **클러스터**를 구성할 수 있어요. 인스턴스끼리 알림 상태와 묵음을 공유해서 **같은 알림을 한 번만** 보내요.
- 중요한 함정: 문서는 **프로메테우스와 Alertmanager 사이에 로드밸런서를 두지 말라**고 해요. 프로메테우스가 **모든 Alertmanager에 경보를 보내고**, 중복 제거는 Alertmanager 클러스터가 해요. 로드밸런서로 한 대에만 보내면 그 한 대가 죽었을 때 경보가 사라져요.
- 프로메테우스도 **똑같은 두 대**를 돌리면 같은 경보가 두 번 오는데, Alertmanager가 같은 레이블의 경보로 보고 하나로 합쳐요.

**notes 설계와 비교:** notes는 경보 저장소(카산드라)와 카프카로 "최소 한 번 전송"을 보장해요. Alertmanager는 외부 DB 대신 **클러스터 멤버끼리 상태를 공유**하는 방식이라 더 가볍지만, 그만큼 "정확히 한 번"은 아니에요. 장애·네트워크 분할 때는 **같은 알림이 두 번 갈 수 있어요.** 경보는 한 번 빠지는 것보다 두 번 오는 게 낫다는 쪽을 고른 설계예요.

(출처: [Prometheus: Alertmanager](https://prometheus.io/docs/alerting/latest/alertmanager/), [Prometheus: Alertmanager configuration (`group_wait` 등)](https://prometheus.io/docs/alerting/latest/configuration/), [Prometheus: Alerting rules](https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/), [Prometheus: FAQ (HA)](https://prometheus.io/docs/introduction/faq/))

---

## 13. SLO 소진율(burn rate) 경보는 무엇이고, 왜 단순 임계값 경보보다 나은가요?

notes 보충에 "증상 기반 경보(SLO 기반)를 우선하라"는 Google SRE 권고가 한 줄 있어요. (→ [notes.md 「경보 시스템」 보충](notes.md#경보-시스템-alerting-system))

**용어**
- **SLO:** 예) "30일 동안 요청의 99.9% 성공"
- **오류 예산(error budget):** 1 − SLO = **0.1%**. 30일 동안 이만큼은 실패해도 돼요.
- **소진율(burn rate):** 예산을 **SLO 기간 대비 얼마나 빨리** 쓰는지예요. 소진율 1이면 30일에 딱 예산을 다 써요. 소진율 = 현재 오류율 ÷ 0.1%.

**단순 임계값 경보의 문제 (SRE 워크북의 접근 1: "최근 10분 오류율 ≥ 0.1%면 경보")**
- **정밀도가 낮아요:** 오류율 0.1%가 10분 지속되면 울리지만, 그건 월 예산의 **0.02%**밖에 안 써요. 워크북은 이 방식이면 SLO를 지키면서도 **하루 최대 144번** 경보를 받을 수 있다고 해요.
- 반대로 기준을 높이면 **천천히 새는 장애**(오류율 0.2%가 며칠 지속)를 놓쳐요.

**다중 창·다중 소진율 경보 (워크북 권장안, 99.9% SLO)**

| 심각도 | 긴 창 | 짧은 창 | 소진율 | 경보 시점까지 쓴 예산 |
|---|---|---|---|---|
| 페이지 | 1시간 | 5분 | 14.4 | 2% |
| 페이지 | 6시간 | 30분 | 6 | 5% |
| 티켓 | 3일 | 6시간 | 1 | 10% |

- 소진율 = 쓴 예산 비율 × SLO 기간 ÷ 창 길이. 예) 0.02 × 720시간 ÷ 1시간 = 14.4
- **짧은 창은 긴 창의 1/12**이 좋은 기준이래요. **두 창이 모두** 넘어야 울려요. 긴 창만 보면 장애가 끝난 뒤에도 한참 울리는데, 짧은 창이 "지금도 진행 중인가"를 확인해서 **빨리 꺼지게** 해요.

```python
SLO = 0.999                    # 30일 동안 요청의 99.9% 성공
budget = 1 - SLO               # 오류 예산: 0.1%
period_h = 30 * 24             # 720시간

def burn_rate(error_ratio):
    return error_ratio / budget

def hours_to_exhaust(rate):
    return period_h / rate

# SRE 워크북 표: (예산 소진 비율, 긴 창, 짧은 창)
for consumed, long_h, short_m, action in [(0.02, 1, 5, "페이지"), (0.05, 6, 30, "페이지"), (0.10, 72, 360, "티켓")]:
    br = consumed * period_h / long_h
    print(f"{long_h}시간 창에서 예산 {consumed:.0%} 소진 -> 소진율 {br:g} "
          f"(오류율 {br * budget:.2%} 이상), 짧은 창 {short_m}분, {action}")

for err in (0.001, 0.005, 0.0144, 0.05):
    br = burn_rate(err)
    print(f"오류율 {err:.2%}: 소진율 {br:.1f}, 예산 바닥까지 {hours_to_exhaust(br):.1f}시간")

def should_page(long_err, short_err, threshold=14.4):
    # 긴 창과 짧은 창이 둘 다 임계값을 넘어야 경보 -> 이미 회복된 장애로는 안 울림
    return burn_rate(long_err) >= threshold and burn_rate(short_err) >= threshold

print("오류율 1시간 2%, 최근 5분 2%    ->", should_page(0.02, 0.02))
print("오류율 1시간 2%, 최근 5분 0.05% ->", should_page(0.02, 0.0005), "(이미 회복됨)")
```

실행 결과:
```
1시간 창에서 예산 2% 소진 -> 소진율 14.4 (오류율 1.44% 이상), 짧은 창 5분, 페이지
6시간 창에서 예산 5% 소진 -> 소진율 6 (오류율 0.60% 이상), 짧은 창 30분, 페이지
72시간 창에서 예산 10% 소진 -> 소진율 1 (오류율 0.10% 이상), 짧은 창 360분, 티켓
오류율 0.10%: 소진율 1.0, 예산 바닥까지 720.0시간
오류율 0.50%: 소진율 5.0, 예산 바닥까지 144.0시간
오류율 1.44%: 소진율 14.4, 예산 바닥까지 50.0시간
오류율 5.00%: 소진율 50.0, 예산 바닥까지 14.4시간
오류율 1시간 2%, 최근 5분 2%    -> True
오류율 1시간 2%, 최근 5분 0.05% -> False (이미 회복됨)
```

**읽는 법:** 소진율 14.4 경보는 "이대로면 **이틀 남짓(50시간)** 안에 한 달 예산이 바닥난다"는 뜻이라 밤에도 깨울 가치가 있어요. 소진율 1은 "이대로면 딱 월말에 바닥"이라 내일 업무 시간에 봐도 되는 티켓이에요. **경보의 긴급도가 사용자 영향과 직접 연결**되는 게 핵심이에요.

**이 장의 설계에 적용하면**
- 소진율은 원본 요청 수가 아니라 **카운터의 `rate()` 비율**로 계산해요: `sum(rate(errors_total[1h])) / sum(rate(requests_total[1h]))`. (→ 1번)
- 창이 여러 개라 질의가 무거워요. 미리 계산해 두는 **기록 규칙(recording rule)**을 쓰는 게 보통이에요. notes의 "질의 서비스 + 캐시"가 이 부담을 덜어 줘요.
- 단점: 트래픽이 아주 적은 서비스는 실패 몇 건만으로 오류율이 튀어요. 워크북도 저트래픽 서비스는 인위적 트래픽(합성 요청)을 넣거나 서비스를 묶는 등 별도 대책을 다뤄요.

(출처: [Google SRE Workbook: Alerting on SLOs](https://sre.google/workbook/alerting-on-slos/), [Prometheus: Recording rules](https://prometheus.io/docs/practices/rules/))

---

## 14. 모니터링 시스템 자체가 죽으면 누가 알려주나요?

notes의 비기능 요구사항에 "중요한 경보를 놓치지 않도록 매우 안정적이어야 한다"가 있어요. (→ [notes.md 「비기능 요구사항」](notes.md#비기능-요구사항-non-functional-requirements)) 문제는 **경보 시스템이 죽으면 "경보가 없음"과 "모든 게 정상"이 구분되지 않는다**는 거예요. 조용한 것 자체가 장애일 수 있어요.

**1. 데드맨 스위치 (dead man's switch): "항상 울리는 경보"**
- 조건이 항상 참인 경보(예: `expr: vector(1)`)를 하나 만들어요. kube-prometheus에서는 이름이 **Watchdog**예요.
- 이 경보는 프로메테우스 → Alertmanager → 수신자까지 **파이프라인 전체를 계속 통과**해야 해요.
- **외부 서비스**(예: PagerDuty의 DeadMansSnitch 연동)가 이 신호를 기다리다가, **끊기면** "경보 시스템이 죽었다"고 알려요.
- 프로메테우스 장애, Alertmanager 설정 오류, 자격 증명 만료, 방화벽 문제를 모두 잡아요.

**2. 감시자를 감시하는 구조 (meta-monitoring)**

| 방법 | 설명 |
|---|---|
| **서로 감시** | 프로메테우스 두 대가 서로를 긁고 `up`을 경보로 걸어요 |
| **다른 장애 영역에 별도 감시자** | 운영 모니터링과 **다른 리전·다른 클라우드**에 작은 프로메테우스를 두고 운영 모니터링 시스템만 감시해요. 같은 장애로 같이 죽지 않게 |
| **외부 합성 감시** | 바깥에서 주기적으로 그라파나·질의 API를 호출해 응답을 확인해요 |

**3. 모니터링 시스템이 자기 자신에 대해 봐야 할 지표**

| 영역 | 지표 |
|---|---|
| 수집 | 대상별 `up`, `scrape_duration_seconds`(타임아웃 근접?), 새 시계열 수 `scrape_series_added` (→ 2번) |
| 파이프라인 | 카프카 소비자 지연(lag), 수집기 거부율, 원격 저장소로 보내지 못하고 쌓인 양 |
| 저장소 | 활성 시계열 수, 메모리, 디스크 여유, 컴팩션 실패 |
| 경보 | 규칙 평가 시간이 `evaluation_interval`보다 길어지는지(평가가 밀리면 경보가 늦어요), 알림 전송 실패 수 |

**4. 설계 원칙**
- **의존성을 줄여요.** 경보 경로가 모니터링 대상과 같은 DB·같은 카프카·같은 쿠버네티스 클러스터에 기대면, 그게 죽을 때 경보도 같이 죽어요. notes 설계의 경보 경로가 카프카를 거치니, 카프카 장애 때 대체 경로가 있는지 확인해야 해요.
- **알림 채널을 여러 개로.** 메일 서버가 죽은 장애를 메일로 알릴 수는 없어요. notes의 채널(이메일, 전화, PagerDuty, 웹훅)을 심각도별로 **두 개 이상** 걸어요.
- **단순하게.** 경보 경로는 시스템에서 **가장 단순하고 가장 튼튼한** 부분이어야 해요. 프로메테우스가 로컬 디스크만으로 동작하고 외부 분산 저장소에 기대지 않는 것도 이런 이유예요.

(출처: [Prometheus Operator Runbooks: Watchdog](https://runbooks.prometheus-operator.dev/runbooks/general/watchdog/), [Prometheus: Jobs and instances (자동 생성 지표)](https://prometheus.io/docs/concepts/jobs_instances/), [Prometheus: FAQ (HA)](https://prometheus.io/docs/introduction/faq/))

---

## 15. 이 장의 규모(지표 1,000만 개)로 저장 용량과 처리량을 계산하면 얼마나 되나요?

규모(1,000 × 100 × 100 = 지표 1,000만 개)와 "10초 수집이면 초당 100만 포인트"라는 보충은 notes에 있어요. (→ [notes.md 「개략적 요구사항과 가정」](notes.md#개략적-요구사항과-가정-high-level-requirements-and-assumptions)) 수집 주기는 원서·사이트에 없으니 **10초로 가정**해요. 바이트/샘플 값은 3번(Gorilla 1.37B)과 4번(프로메테우스 1~2B)에서 가져와요.

```python
series = 1000 * 100 * 100          # 서버 풀 1,000 × 서버 100대 × 지표 100개
interval_s = 10                    # 가정: 10초마다 수집
sps = series / interval_s          # 초당 샘플 수
day = 86400
TB = 1e12

print(f"시계열 {series:,}개, 초당 샘플 {sps:,.0f}개, 하루 {sps*day/1e8:,.0f}억 개")

# 1) 원본 7일: 바이트/샘플 가정별
for name, bps in [("압축 없음(8B 시각+8B 값)", 16), ("Prometheus 상한 2B", 2), ("Gorilla 1.37B", 1.37)]:
    print(f"원본 7일, {name}: {sps * day * 7 * bps / TB:.2f} TB")

# 2) 다운샘플: min/max/sum/count 4개를 저장한다고 가정, 값당 2B로 잡음
agg, bps = 4, 2
m1 = series * (day // 60) * 30 * agg * bps        # 1분 해상도 30일
h1 = series * 24 * 365 * agg * bps                # 1시간 해상도 1년
print(f"1분 해상도 30일 : {m1 / TB:.2f} TB")
print(f"1시간 해상도 1년: {h1 / TB:.2f} TB")

# 3) 카프카 유입량: 레이블 포함 텍스트 한 줄이 약 100바이트라고 가정
line = 100
print(f"카프카 유입: 초당 {sps * line / 1e6:,.0f} MB, 하루 {sps * line * day / TB:.2f} TB (복제 3배 전)")
```

실행 결과:
```
시계열 10,000,000개, 초당 샘플 1,000,000개, 하루 864억 개
원본 7일, 압축 없음(8B 시각+8B 값): 9.68 TB
원본 7일, Prometheus 상한 2B: 1.21 TB
원본 7일, Gorilla 1.37B: 0.83 TB
1분 해상도 30일 : 3.46 TB
1시간 해상도 1년: 0.70 TB
카프카 유입: 초당 100 MB, 하루 8.64 TB (복제 3배 전)
```

**읽는 법**
- **압축이 가장 큰 지렛대예요.** 원본 7일이 압축 없이 약 10TB, Gorilla식 압축이면 1TB 미만이에요. notes가 "좋은 시계열 DB에는 압축이 내장돼 있다"고 강조한 이유예요.
- **의외의 결과:** 1분 해상도 30일(3.46TB)이 원본 7일(1~1.2TB)보다 **커요.** 집계 값 4개를 저장하고, 기간이 4배 이상 길고, 집계값은 압축이 덜 되기 때문이에요(값당 2B로 잡은 것도 낙관적일 수 있어요). 9번에서 본 Thanos 문서의 "다운샘플링은 공간 절약이 목표가 아니다"와 같은 이야기예요. 해상도와 함께 **보관 기간**을 줄여야 공간이 줄어요.
- **저장보다 파이프라인이 더 무거울 수 있어요.** 압축 전 텍스트가 카프카로 초당 100MB 들어와요. 카프카 복제 3배와 보관 기간(예: 하루)을 곱하면 카프카 디스크가 TSDB 원본보다 커질 수 있어요. 그래서 수집기에서 **압축된 이진 형식**(remote write의 snappy+protobuf, → 8번)으로 보내는 게 중요해요.
- **위 계산에 빠진 것:** 인덱스(레이블 → 시계열), 복제본(→ 8번의 복제 계수 3), 메모리. 활성 시계열 1,000만 개를 메모리에 들고 있는 헤드 블록(→ 4번)이 디스크보다 먼저 한계가 될 수 있어요. 이런 값은 사용하는 TSDB에서 직접 재 봐야 해요.

> 💡 보충: 프로메테우스 문서의 용량 공식은 `필요 디스크 = 보관 기간(초) × 초당 수집 샘플 수 × 샘플당 바이트`예요. 위 "Prometheus 상한 2B" 줄이 이 공식 그대로예요.

(출처: [Prometheus: Storage 「Operational aspects」](https://prometheus.io/docs/prometheus/latest/storage/), [Gorilla 논문](https://www.vldb.org/pvldb/vol8/p1816-teller.pdf), [Thanos: Compactor](https://thanos.io/tip/components/compact.md/))

---

## 16. 로그·지표·추적은 비용 구조가 어떻게 다르고, 무엇을 어디에 남겨야 하나요?

세 가지의 정의, 예시, "지표로 발견 → 추적으로 좁힘 → 로그로 확인" 흐름은 1장 답변에 있어요. (→ [1장 답변 23번](../Ch1/answers.md#23-로그-메트릭-트레이스는-각각-무엇이고-어떻게-다른가요)) 이 장이 로그와 추적을 범위 밖으로 둔 이유는 notes에 있어요. (→ [notes.md 「비기능 요구사항」](notes.md#비기능-요구사항-non-functional-requirements)) 여기서는 **비용이 무엇에 비례하는지**를 정리해요.

**비용이 무엇에 비례하나요?**

| | 지표 | 로그 | 추적 |
|---|---|---|---|
| 비용을 키우는 것 | **시계열 수(카디널리티)** × 수집 빈도 | **이벤트 수 × 한 줄 크기** | **요청 수 × 스팬 수** |
| 트래픽이 10배가 되면 | 거의 그대로 (카운터 값만 커짐) | **10배** | **10배** (샘플링하지 않으면) |
| 비용을 줄이는 수단 | 레이블 줄이기, 다운샘플링 (→ 2번, 9번) | 레벨 조정, 내용 대신 **레이블만 색인**(Loki), 짧은 보관 | **샘플링** |
| 잘 답하는 질문 | 얼마나? 추세는? 경보할까? | 이 요청에서 정확히 무슨 일이? | 어디서 느려졌나? |

**핵심:** 지표는 트래픽이 늘어도 비용이 거의 안 늘어요. 대신 **고유 값(사용자 ID 등)을 담을 수 없어요.** 로그·추적은 고유 값을 마음껏 담지만 **트래픽에 비례해** 비싸져요. 그래서 2번의 원칙("고유 값은 레이블이 아니라 로그·추적에")이 비용 면에서도 맞아요.

**비용을 줄이는 대표 수단**
- **로그: 무엇을 색인하나.** Grafana Loki는 로그 **내용은 색인하지 않고** 스트림의 레이블만 색인해요. 색인이 작고 청크를 압축해 저렴한 오브젝트 스토리지에 두어서 비용을 크게 낮춰요. 대신 본문 검색은 느려요. 전문 검색 색인을 만드는 ELK(notes가 언급한 로그 도구)와 정반대의 맞바꿈이에요.
- **추적: 샘플링.** OpenTelemetry 문서는 샘플링을 "가시성을 잃지 않고 관측 비용을 줄이는 가장 효과적인 방법 중 하나"라고 하고, 트래픽이 많은 시스템은 **1% 이하**로도 충분한 경우가 많다고 해요.
  - **헤드 샘플링:** 요청 시작 시점에 남길지 정해요. 단순하고 싸지만, 나중에 에러가 날 요청인지 미리 알 수 없어요.
  - **테일 샘플링:** 추적의 스팬을 (거의) 다 모은 뒤에 정해요. "에러 난 요청, 느린 요청은 모두 남기고 나머지는 1%"가 가능하지만 모아 두는 비용이 들어요.

**무엇을 어디에 남기나요? (실무 기준)**

| 정보 | 어디에 |
|---|---|
| 요청 수, 에러 수, 지연 분포 (서비스·엔드포인트·상태 코드별) | **지표** (카운터 + 히스토그램, → 1번, 10번) |
| CPU·메모리·큐 길이 같은 자원 상태 | **지표** (게이지) |
| 특정 사용자·주문·요청 ID가 얽힌 사건 | **로그** (trace ID를 함께) |
| 요청 하나의 서비스 간 경로와 구간별 시간 | **추적** (샘플링) |
| 비즈니스 수치(매출, 가입 수) | 이 장의 범위 밖. 분석용 데이터 파이프라인으로 |

> 💡 보충: 셋을 잇는 장치로 **예시(exemplar)**가 있어요. 지연 히스토그램의 버킷 옆에 "이 버킷에 들어간 요청 하나의 trace ID"를 붙여 두는 기능이에요. 그라파나에서 p99 급등 지점을 누르면 바로 그 느린 요청의 추적으로 넘어가요. 지표의 낮은 비용과 추적의 상세함을 함께 쓰는 방법이에요. 프로메테우스에서는 아직 기본으로 꺼진 기능 플래그(`--enable-feature=exemplar-storage`)예요. 켜면 모든 시계열이 함께 쓰는 **고정 크기 원형 버퍼**에 메모리로 저장하고(trace ID 하나짜리 exemplar가 약 100바이트), WAL 보관 기간 동안만 유지돼요.

(출처: [Prometheus: Feature flags 「Exemplars storage」](https://prometheus.io/docs/prometheus/latest/feature_flags/), [Grafana Loki: Overview](https://grafana.com/docs/loki/latest/get-started/overview/), [OpenTelemetry: Sampling](https://opentelemetry.io/docs/concepts/sampling/), [OpenTelemetry: Observability primer](https://opentelemetry.io/docs/concepts/observability-primer/))
