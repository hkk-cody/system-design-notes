# Chapter 24 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 복제와 소거 코드·저장 등급: [15장 답변 14번](../Ch15/answers.md#14-콜드-스토리지는-어떻게-운영하나요-복제와-삭제-코딩erasure-coding은-어떻게-다른가요) · 멀티파트 업로드: [14장 답변 8번](../Ch14/answers.md#8-이어-올리기resumable-upload는-실제로-어떻게-구현하나요-tus-구글유튜브-재개-가능-업로드-s3-멀티파트-업로드) · 미리 서명된 URL: [14장 답변 9번](../Ch14/answers.md#9-미리-서명된-url은-어떻게-만들고-무엇을-조심해야-하나요)

---

## 1. "11 nines" 내구성은 정확히 무슨 뜻인가요? 3중 복제가 6 nines라는 계산은 맞나요?

내구성과 가용성의 차이, "0.0081³ ≈ 6 nines" 계산, 그리고 이 계산이 디스크 고장이 서로 독립이라고 가정한다는 점은 notes에 있어요. 11 nines가 SLA가 아니라 설계 목표라는 점도 notes에 있어요. (→ [notes.md 「비기능 요구사항」](notes.md#비기능-요구사항-non-functional-requirements), [「내구성」](notes.md#내구성-durability), [「객체 저장소 용어」](notes.md#객체-저장소-용어))

**11 nines를 숫자로 풀면**
- 객체 하나를 1년 동안 잃을 확률이 10⁻¹¹ 정도라는 뜻이에요. **기대값**이지 보장이 아니에요.
- AWS가 2010년에 처음 이 수치를 밝히면서 든 예는 "객체 10,000개를 맡기면 평균 **1,000만 년에 1개**쯤 잃는다"였어요.
- 객체가 100억 개라면 1년에 0.1개, 즉 10년에 1개꼴이에요. 객체 수가 많아지면 nines 하나하나의 무게가 커져요.

**원서의 "3중 복제 = 6 nines"는 복구를 빼고 계산한 값이에요**

0.0081³은 "세 디스크가 1년 안에 **모두** 고장 날 확률"이에요. 하지만 실제 시스템은 디스크 하나가 죽으면 며칠 안에 **다른 디스크에 복제본을 다시 만들어요**. 그래서 데이터를 잃으려면 "복구가 끝나기 전, 짧은 시간 창 안에서" 여러 개가 함께 죽어야 해요. Backblaze가 공개한 계산 모델과 같은 방식으로 다시 계산해 봐요.

```python
from math import comb, log10, log1p, expm1

def annual_loss(n, m, afr, repair_days):
    """조각 n개 중 m개까지 견딜 때, 1년 안에 데이터를 잃을 확률 (근사)
    - 복구 창(repair_days) 하나 안에서 m+1개 이상이 함께 고장 나면 손실
    - 1년 = 365/repair_days 개의 독립적인 창이라고 단순화"""
    p = afr * repair_days / 365          # 한 조각이 창 하나 안에서 고장 날 확률
    window = sum(comb(n, k) * p**k * (1 - p)**(n - k) for k in range(m + 1, n + 1))
    return -expm1((365 / repair_days) * log1p(-window))

def nines(loss):
    return -log10(loss)

afr = 0.0081
print(f"원서식 단순 계산: 0.0081^3 = {afr**3:.2e} -> {nines(afr**3):.1f} nines")
print()
print(f"{'방식':10s} {'복구 기간':>6s} {'연간 손실 확률':>12s} {'nines':>6s} {'객체 10억 개당 연간 손실':>14s}")
for name, n, m in [("3중 복제", 3, 2), ("RS 8+4", 12, 4), ("RS 17+3", 20, 3)]:
    for days in (1, 6.5, 30):
        L = annual_loss(n, m, afr, days)
        print(f"{name:10s} {days:>7}일 {L:>14.2e} {nines(L):>6.1f} {L*1e9:>18.4g}개")

# Backblaze 가정 재현: 17+3, 실효 AFR 0.405%(0.81%의 절반), 복구 6.5일
L = annual_loss(20, 3, 0.00405, 6.5)
print(f"\nBackblaze 가정(17+3, AFR 0.405%, 6.5일): {L:.2e} -> {nines(L):.1f} nines")
```

실행 결과:
```
원서식 단순 계산: 0.0081^3 = 5.31e-07 -> 6.3 nines

방식          복구 기간     연간 손실 확률  nines 객체 10억 개당 연간 손실
3중 복제            1일       3.99e-12   11.4           0.003989개
3중 복제          6.5일       1.69e-10    9.8             0.1685개
3중 복제           30일       3.59e-09    8.4               3.59개
RS 8+4           1일       1.56e-18   17.8          1.556e-09개
RS 8+4         6.5일       2.78e-15   14.6          2.775e-06개
RS 8+4          30일       1.26e-12   11.9           0.001255개
RS 17+3          1일       4.29e-13   12.4          0.0004288개
RS 17+3        6.5일       1.18e-10    9.9             0.1176개
RS 17+3         30일       1.15e-08    7.9              11.48개

Backblaze 가정(17+3, AFR 0.405%, 6.5일): 7.35e-12 -> 11.1 nines
```

**읽는 법**
- 같은 3중 복제라도 **복구 시간**에 따라 8~11 nines까지 달라져요. 원서의 6 nines는 "1년 내내 복구를 안 한다"는 가정과 같아요. 반면 "소거 코드 = 11 nines"는 Backblaze가 **복구 6.5일**을 넣어 계산한 값이에요. 그래서 원서의 6 nines와 11 nines 비교는 **가정이 다른 두 숫자를 비교한 것**이에요. (notes의 ⚠️ 검토가 말한 "특정 가정"이 바로 이거예요.)
- 마지막 줄은 Backblaze의 가정(17+3, 실효 AFR 0.405%, 복구 6.5일)을 넣은 결과예요. Backblaze가 발표한 값(연간 손실 확률 7.354×10⁻¹², 11 nines)과 같아요. Backblaze는 고장 난 디스크의 절반은 복구 업체에서 살려 낸다고 보고 AFR 0.81%를 절반으로 줄였어요.
- 핵심 변수는 **복구 시간**이에요. 복구가 빠를수록 nines가 크게 늘어나요. 그래서 실제 시스템은 고장 감지와 재복제 속도에 많은 공을 들여요. (→ 16번의 "디스크 1개 복구 56시간")

**이 계산이 놓치는 것**

| 위험 | 왜 모델 밖인가 | 대응 |
|---|---|---|
| **연관 고장** (같은 랙 전원, 같은 제조 배치, AZ 화재) | 모델은 고장이 서로 독립이라고 가정해요 | 장애 도메인 분리 (→ 3번의 AZ 배치) |
| **많은 객체가 디스크를 공유** | 객체를 무작위로 흩으면 "아무 디스크 3개"가 동시에 죽기만 해도 **어떤 객체 하나는** 잃어요. Copysets 논문은 5,000노드 RAMCloud 클러스터에 정전이 나 여러 노드가 동시에 죽는 상황에서, 무작위 복제는 데이터를 잃을 확률이 99.99%라고 했어요. 복제 조합 수를 줄이면 0.15%로 떨어져요 | 복제본 조합(copyset) 수를 제한하는 배치 |
| **조용한 손상** (bit rot, 펌웨어 버그) | 디스크는 멀쩡한데 내용이 바뀌어요 | 체크섬 + 주기적 검사 (→ 12번) |
| **소프트웨어 버그, 운영 실수, 실수로 지우기** | 모든 복제본에 똑같이 적용돼요 | 버전 관리, Object Lock (→ 13, 14번), 형식 검증 (→ 17번) |

> 💡 보충: AWS 문서를 보면 **단일 AZ에 저장하는 S3 One Zone-IA와 Express One Zone도 내구성이 똑같이 11 nines**로 적혀 있어요. 대신 "AZ가 물리적으로 사라지면 데이터를 잃는다"는 단서가 붙어요. 즉 11 nines는 **장치 고장**에 대한 수치이고, AZ를 통째로 잃는 재해는 따로 따져야 해요. Backblaze도 같은 글에서 nines가 8개쯤을 넘어가면 전쟁·재해·요금 미납으로 인한 계정 삭제 같은 다른 위험이 훨씬 크다고 말해요.

(출처: [AWS, "New Amazon S3 Reduced Redundancy Storage" (2010)](https://aws.amazon.com/blogs/aws/new-amazon-s3-reduced-redundancy-storage-rrs/), [Backblaze, "Cloud Storage Durability"](https://www.backblaze.com/blog/cloud-storage-durability/), [Backblaze erasure-coding-durability 계산 코드](https://github.com/Backblaze/erasure-coding-durability), [Amazon S3 저장 등급 비교](https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-class-intro.html), [Cidon 외, "Copysets" (USENIX ATC 2013)](https://www.usenix.org/conference/atc13/technical-sessions/presentation/cidon))

---

## 2. 소거 코드는 실제로 어떻게 잃어버린 조각을 복원하나요? XOR 패리티와 Reed-Solomon의 원리는?

4+2 그림과 8+4 구성, 복제와의 비교는 notes에 있어요. (→ [notes.md 「내구성」](notes.md#내구성-durability)) 여기서는 **복원 계산이 실제로 어떻게 돌아가는지** 코드로 보여 줘요.

**두 가지 원리**
- **XOR 패리티 (k+1):** 패리티 = d1 ⊕ d2 ⊕ … ⊕ dk. 하나를 잃으면 나머지를 전부 XOR하면 돼요. RAID 5와 같은 원리예요. 견딜 수 있는 고장은 **1개**뿐이에요.
- **Reed-Solomon (k+m):** 데이터 k개를 "k−1차 다항식 위의 점 k개"로 보고, 같은 다항식 위의 점 m개를 더 계산해 패리티로 저장해요. 다항식은 **아무 점 k개만 있으면 하나로 정해지니까**, n = k+m개 중 아무 k개만 남아도 원본을 다시 구할 수 있어요. 이렇게 "아무 k개로 복원"되는 성질을 **MDS(Maximum Distance Separable)**라고 해요.

```python
from functools import reduce

# ① XOR 패리티 (데이터 3조각 + 패리티 1조각): 아무 조각 1개를 잃어도 복원
def xor(*chunks):
    return bytes(reduce(lambda a, b: a ^ b, col) for col in zip(*chunks))

d = [b"HELLO", b"WORLD", b"S3OBJ"]
p = xor(*d)
lost = d[1]                       # d2가 있던 디스크 고장
recovered = xor(d[0], d[2], p)    # 남은 조각을 전부 XOR
print("XOR 패리티:", p.hex(), "| 복원:", recovered, recovered == lost)

# ② Reed-Solomon 원리 (4+2): 데이터 4개를 지나는 3차 다항식의 값 2개를 더 저장
#    아무 4개 점만 있으면 다항식(=원본)을 다시 구할 수 있어요.
#    설명을 위해 소수 257의 유한체를 써요. (실제 구현은 GF(2^8) 바이트 연산)
P = 257
def lagrange_at(points, x):
    """points[(xi, yi)]를 지나는 다항식의 x에서의 값 (mod P)"""
    total = 0
    for i, (xi, yi) in enumerate(points):
        num = den = 1
        for j, (xj, _) in enumerate(points):
            if i != j:
                num = num * (x - xj) % P
                den = den * (xi - xj) % P
        total = (total + yi * num * pow(den, P - 2, P)) % P
    return total

data = [ord(c) for c in "OBJ!"]                  # 데이터 조각 4개 (각 1바이트로 단순화)
pts = list(zip(range(1, 5), data))               # x=1..4 에 데이터
shards = pts + [(x, lagrange_at(pts, x)) for x in (5, 6)]   # x=5,6 에 패리티
print("저장된 조각 6개:", shards)

alive = [s for s in shards if s[0] not in (2, 3)]  # d2, d3 디스크 동시 고장
restored = [lagrange_at(alive, x) for x in range(1, 5)]
print("살아남은 4개:", alive)
print("복원한 데이터:", "".join(map(chr, restored)))
```

실행 결과:
```
XOR 패리티: 4c39514241 | 복원: b'WORLD' True
저장된 조각 6개: [(1, 79), (2, 66), (3, 74), (4, 33), (5, 130), (6, 38)]
살아남은 4개: [(1, 79), (4, 33), (5, 130), (6, 38)]
복원한 데이터: OBJ!
```

**코드와 실제 구현의 차이**

| | 위 코드 | 실제 구현 |
|---|---|---|
| 연산 체계 | 소수 257의 유한체 (값이 256이 될 수 있어 1바이트에 안 들어감) | **GF(2⁸)** 유한체. 덧셈이 XOR이고 결과가 항상 1바이트예요 |
| 단위 | 조각당 1바이트 | 조각당 수 MB. 같은 계산을 바이트마다 반복해요 |
| 인코딩 방식 | 라그랑주 보간 | 방데르몽드(Vandermonde)나 코시(Cauchy) 행렬을 곱하고, 복원은 역행렬로 계산해요. SIMD 명령으로 빠르게 계산하는 라이브러리를 많이 써요 |
| 데이터 조각 | 원본 그대로 (systematic) | 대부분 같아요. **장애가 없으면 데이터 조각만 읽고 계산을 안 해요** |

**"소거(erasure)"라는 이름의 뜻:** 소거 코드는 **어느 조각이 없어졌는지 알 때** 쓰는 코드예요. 위치를 모르는 오류까지 고치는 오류 정정 코드보다 같은 패리티로 더 많이 복원할 수 있어요. 그래서 조각마다 **체크섬**을 붙여 "이 조각은 깨졌다"를 먼저 판정하고, 깨진 조각을 "없는 조각"으로 취급해 복원해요. notes의 "8개 조각을 각각 체크섬으로 검증한다"가 이 역할이에요. (→ [notes.md 「정확성 검증」](notes.md#정확성-검증-correctness-verification), 12번)

(출처: [Backblaze erasure-coding-durability 설명](https://github.com/Backblaze/erasure-coding-durability), [Warfield, "Building and operating a pretty big storage system called S3" (2023)](https://www.allthingsdistributed.com/2023/07/building-and-operating-a-pretty-big-storage-system.html))

---

## 3. 소거 코드의 조각 수(k+m)는 어떻게 정하나요? 복구 트래픽 문제와 LRC는 무엇인가요?

복제와 소거 코드의 일반적인 비교, Dropbox·Facebook f4·Azure·HDFS 사례는 [15장 답변 14번](../Ch15/answers.md#14-콜드-스토리지는-어떻게-운영하나요-복제와-삭제-코딩erasure-coding은-어떻게-다른가요)에 있어요. 여기서는 **파라미터를 고르는 기준**에 집중해요.

**고려할 네 가지**

| 기준 | 계산 | 방향 |
|---|---|---|
| 저장 배수 | n / k | k를 키우면 줄어요 |
| 견디는 고장 수 | m | m을 키우면 늘어요 |
| 조각 하나 복구 시 읽는 양 | 보통 k개 조각 | k를 키우면 **늘어요** |
| 필요한 장애 도메인 수 | n개 (조각마다 다른 도메인) | n을 키우면 배치가 어려워요 |

| 방식 | 저장 배수 | 견디는 고장 | 조각 1개 복구 시 읽는 조각 |
|---|---|---|---|
| 3중 복제 | 3.00 | 2 | 1 |
| RS(6,3) (HDFS 기본 정책) | 1.50 | 3 | 6 |
| RS(8,4) (이 장의 설계) | 1.50 | 4 | 8 |
| RS(10,4) (Facebook HDFS, f4 셀 안) | 1.40 | 4 | 10 |
| RS(12,4) | 1.33 | 4 | 12 |
| LRC(12,2,2) (Azure) | 1.33 | 아무 3개 (4개 조합 중 일부도) | **6** |
| 17+3 (Backblaze) | 1.18 | 3 | 17 |

**① 장애 도메인과 저장 배수의 하한**

AZ 3곳에 조각을 고르게 나눠 두고 **AZ 하나를 통째로 잃어도 버티려면**, AZ 하나에 있는 조각 수(n/3)가 m 이하여야 해요. 정리하면 k ≤ 2n/3이라서 **저장 배수 n/k ≥ 1.5**가 돼요. 이 장의 8+4를 AZ 3곳에 4개씩 두면 AZ 하나를 잃을 때 4개를 잃어서 **딱 한계**예요. 이때 디스크가 하나만 더 죽어도 데이터를 잃어요. 그래서 AZ 단위 장애까지 견디는 설계는 여유를 더 두거나, AZ 사이에 다른 계층의 보호를 추가해요. (f4는 지역 사이에 XOR 계층을 하나 더 뒀어요.) 이 계산은 한 단계짜리 단순 소거 코드 기준이에요.

**② 복구 트래픽: 소거 코드의 숨은 비용**
- 20TB 디스크 하나가 죽으면 3중 복제는 다른 복제본에서 **20TB**를 복사하면 끝이에요. RS(10,4)는 잃은 조각마다 다른 조각 10개를 읽어야 해서 **약 200TB**를 네트워크로 읽어요.
- Facebook 데이터 웨어하우스 클러스터 측정(HotStorage 2013)에서는 석 달 넘게 안 쓴 데이터를 RS(10,4)로 저장했어요. 이걸 복구하는 데만 랙 사이 트래픽이 **하루 100TB 넘게** 나왔어요.
- 그래서 k를 무작정 키울 수 없어요. 저장 배수는 조금 줄지만, 복구할 때 읽는 양과 꼬리 지연(tail latency)이 늘어요.

**③ LRC (Locally Repairable Code)**

Azure는 데이터 12조각을 6개씩 두 그룹으로 나눠 그룹마다 **로컬 패리티**를 1개씩 두고, 전체에 **글로벌 패리티** 2개를 더 둬요.
- 가장 흔한 상황인 "조각 하나 고장"은 **같은 그룹 6개만** 읽어 복구해요. RS(12,4)는 12개를 읽어야 해요.
- 저장 배수는 1.33으로 RS(12,4)와 같아요. 대신 "아무 4개 고장"까지 모두 견디지는 못해요. 즉 **최악의 경우 내구성을 조금 내주고, 흔한 경우의 복구 비용을 절반으로** 줄인 거예요.

**정리: 실무에서의 선택**
- 새로 쓴 데이터나 자주 읽는 데이터 → **복제** (쓰기·읽기가 빠르고 복구가 싸요)
- 식은 데이터 → **넓은 RS나 LRC** (k를 10~20까지)
- 지역·AZ 단위 장애 → 지역 사이 복제나 XOR 같은 **별도 계층**
- AWS는 S3가 Reed-Solomon 계열 소거 코드를 쓴다고 밝혔지만(2023년 Warfield 글), **구체적인 k, m 값은 공개하지 않았어요.**

(출처: [Rashmi 외, HotStorage 2013 (Facebook 웨어하우스 클러스터 복구 트래픽)](https://www.usenix.org/conference/hotstorage13/solution-network-challenges-data-recovery-erasure-coded-distributed-storage), [Huang 외, "Erasure Coding in Windows Azure Storage" (USENIX ATC 2012)](https://www.usenix.org/conference/atc12/technical-sessions/presentation/huang), [Muralidhar 외, "f4" (OSDI 2014)](https://www.usenix.org/conference/osdi14/technical-sessions/presentation/muralidhar), [HDFS Erasure Coding 문서](https://hadoop.apache.org/docs/stable/hadoop-project-dist/hadoop-hdfs/HDFSErasureCoding.html), [Warfield (2023)](https://www.allthingsdistributed.com/2023/07/building-and-operating-a-pretty-big-storage-system.html))

---

## 4. S3는 2020년에 어떻게 강한 일관성을 갖게 됐나요? 강한 일관성이 보장하지 않는 것은?

2020년 12월부터 강한 read-after-write 일관성을 제공한다는 사실은 notes에 있어요. 원서 설계가 "모든 복제가 끝난 뒤 응답"으로 데이터 쪽 강한 일관성을 고른 것도 notes에 있어요. (→ [notes.md 「세 저장소 비교」](notes.md#세-저장소-비교), [「데이터 저장 흐름」](notes.md#데이터-저장-흐름-data-persistence-flow))

**왜 예전에는 최종적 일관성이었나 (Werner Vogels, 2021)**
- 객체 메타데이터는 별도 메타데이터 시스템에 있고, 그 앞에 가용성을 위한 **캐시 계층**이 있었어요.
- 쓰기와 읽기가 **서로 다른 캐시**를 거칠 수 있어서, 방금 쓴 내용 대신 옛 값을 읽을 수 있었어요. Vogels는 이것이 최종적 일관성의 주된 원인이었다고 해요.
- 고객들은 Netflix의 s3mper, Cloudera의 S3Guard 같은 외부 도구로 이 문제를 직접 메웠어요.

**어떻게 바꿨나**
1. 저장 계층의 복제 로직을 바꿔 **객체마다 연산 순서**를 알 수 있게 했어요.
2. **증인(witness)** 구성요소를 새로 뒀어요. 객체가 바뀔 때마다 증인이 알림을 받아요. 캐시는 읽기 전에 증인에게 "내 값이 최신인가"를 물어요. 최신이면 그대로 응답하고, 아니면 무효화한 뒤 저장 계층에서 다시 읽어요. 증인은 메모리에 아주 작은 상태만 들고 있어서 쉽게 늘리고 바꿀 수 있어요.
3. 캐시를 아예 빼면 성능이 떨어지니, 대신 캐시 일관성 프로토콜을 만든 거예요.
4. 증명(deductive proof)과 모델 검사로 정확성을 확인했어요. Vogels는 이 검증 작업이 구현보다 일이 더 많았다고 해요.
5. 목표는 **추가 비용 없이, 성능·가용성 손해 없이, 기존 객체까지 모두** 적용하는 것이었어요.

**보장하는 것 / 보장하지 않는 것 (AWS 문서 기준)**

| 보장해요 | 보장하지 않아요 |
|---|---|
| PUT이 성공 응답을 받은 **뒤에 시작한** GET·LIST는 새 데이터를 봐요 | **동시 쓰기의 순서**: 같은 키에 PUT 두 개가 동시에 오면 **타임스탬프가 늦은 쪽이 이겨요(LWW)**. 잠금은 없어요 |
| 덮어쓰기와 DELETE도 마찬가지예요 (삭제 직후 GET하면 데이터가 없고, LIST에도 안 나와요) | **여러 키에 걸친 원자적 갱신**: "A를 바꾸면 B도 함께" 같은 트랜잭션은 없어요 |
| 키 하나의 갱신은 원자적이에요. 쓰는 동안 읽으면 옛 값 아니면 새 값이고, 반쯤 쓴 값은 없어요 | **버킷 설정**: 버킷 삭제·버전 관리 켜기 같은 설정은 최종적 일관성이에요. 버전 관리를 처음 켜면 **15분쯤** 기다린 뒤 쓰라고 권해요 |
| 태그, ACL, HEAD 같은 메타데이터 읽기도 강한 일관성이에요 | **리전 간 복제**: S3 Replication은 **비동기**예요. 다른 리전의 복사본은 늦을 수 있어요 |

**원서 설계에 적용하면**
- 업로드 순서가 "데이터 저장 → 메타데이터 기록"이라서, **메타데이터 행이 커밋되는 순간**이 객체가 보이기 시작하는 시점이에요. 메타데이터 저장소만 강한 일관성(샤드마다 하나의 리더, 동기 복제)을 지키면 read-after-write가 성립해요.
- 메타데이터 앞에 캐시를 두는 순간 S3가 겪었던 문제가 똑같이 생겨요. 무효화 순서를 보장하는 장치(S3의 증인 같은 것)가 필요해요.
- 동시 쓰기를 막고 싶으면 5번의 **조건부 쓰기**를 써요.
- 일관성 모델 일반론은 [6장 답변 7번](../Ch6/answers.md#7-강한-일관성-약한-일관성-결과적-일관성은-어떻게-다른가요-내가-쓴-건-내가-읽는다read-your-writes는-어떻게-보장하나요), LWW의 함정은 [6장 답변 9번](../Ch6/answers.md#9-벡터-시계의-단점은-무엇이고-최종-쓰기-승리lww와-비교하면-어떤가요)에 있어요.

(출처: [Vogels, "Diving Deep on S3 Consistency" (2021)](https://www.allthingsdistributed.com/2021/04/s3-strong-consistency.html), [Amazon S3 데이터 일관성 모델](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html#ConsistencyModel), [Amazon S3 Replication](https://docs.aws.amazon.com/AmazonS3/latest/userguide/replication.html))

---

## 5. 조건부 쓰기(If-None-Match, If-Match)는 무엇이고, 어떤 문제를 해결하나요?

notes에는 없는 내용이에요. 4번에서 본 것처럼 S3는 동시 쓰기를 **최종 쓰기 승리(LWW)**로 처리해요. 그래서 "읽고 → 고치고 → 쓰는" 클라이언트 둘이 겹치면 한쪽 수정이 **조용히 사라져요(lost update)**. 조건부 쓰기는 이 문제를 서버에서 막아 줘요.

| 헤더 | 의미 | 실패 시 | S3 지원 시점 |
|---|---|---|---|
| `If-None-Match: *` | "이 키가 **없을 때만** 써라" (생성 전용) | `412 Precondition Failed` | 2024년 8월 |
| `If-Match: <ETag>` | "현재 ETag가 **내가 읽은 값과 같을 때만** 써라" (비교 후 교체, CAS) | ETag가 다르면 `412`, 객체가 없으면 `404` | 2024년 11월 |

- 처음에는 `PutObject`와 `CompleteMultipartUpload`에 생겼고, 2025년 10월 `CopyObject`에도 추가됐어요.
- 2024년 11월부터는 **버킷 정책으로 조건부 쓰기를 강제**할 수 있어요(`s3:if-none-match`, `s3:if-match` 조건 키). "이 버킷에는 덮어쓰기 금지"를 클라이언트 실수와 상관없이 지킬 수 있어요.
- 서명은 SigV4로만 해야 해요.

```python
import hashlib, json

class Store:
    """S3 PutObject의 If-None-Match / If-Match 동작만 흉내 낸 단순 저장소"""
    def __init__(self):
        self.objs = {}
    def get(self, key):
        body = self.objs[key]
        return body, hashlib.md5(body).hexdigest()       # (본문, ETag)
    def put(self, key, body, if_match=None, if_none_match=None):
        cur = self.objs.get(key)
        if if_none_match == "*" and cur is not None:
            return 412
        if if_match is not None:
            if cur is None:
                return 404
            if hashlib.md5(cur).hexdigest() != if_match:
                return 412
        self.objs[key] = body
        return 200

def add_item(store, who, item, conditional):
    body, etag = store.get("cart.json")                   # ① 읽기
    cart = json.loads(body)
    cart.append(item)                                      # ② 수정
    new = json.dumps(cart).encode()
    return lambda: store.put("cart.json", new, if_match=etag if conditional else None)  # ③ 쓰기

for conditional in (False, True):
    s = Store()
    s.put("cart.json", b"[]")
    write_a = add_item(s, "A", "book", conditional)        # A와 B가 동시에 읽고
    write_b = add_item(s, "B", "pen", conditional)
    ra, rb = write_a(), write_b()                          # 둘 다 쓰기 시도
    log = f"A={ra} B={rb}"
    if rb == 412:                                          # 실패한 쪽은 다시 읽고 재시도
        log += f" -> B 재시도={add_item(s, 'B', 'pen', conditional)()}"
    print(f"조건부={conditional!s:5}  {log:24s} 결과={s.get('cart.json')[0].decode()}")

s = Store()
print("첫 생성:", s.put("lock", b"worker-1", if_none_match="*"),
      "/ 두 번째 생성:", s.put("lock", b"worker-2", if_none_match="*"),
      "/ 소유자:", s.get("lock")[0].decode())
```

실행 결과:
```
조건부=False  A=200 B=200              결과=["pen"]
조건부=True   A=200 B=412 -> B 재시도=200 결과=["book", "pen"]
첫 생성: 200 / 두 번째 생성: 412 / 소유자: worker-1
```

- 조건 없이 쓰면 B의 쓰기가 A의 `"book"`을 덮어써요. `If-Match`를 쓰면 B가 412를 받고 **다시 읽은 뒤** 재시도해서 둘 다 남아요. 낙관적 동시성 제어(optimistic concurrency control)예요.
- `If-None-Match: *`는 "먼저 만든 쪽이 이긴다"라서 **분산 잠금, 리더 선출, 중복 실행 방지**(같은 작업 결과를 한 번만 기록)에 쓸 수 있어요. "커밋 로그 N번 파일을 먼저 만든 쪽이 커밋에 성공한다" 같은 로그 기반 커밋 방식을 외부 잠금 서비스 없이 S3만으로 만들 수 있어요.

**알아 둘 세부 동작 (AWS 문서)**
- 같은 키에 조건부 쓰기가 동시에 여러 개 오면 **먼저 끝난 쪽이 성공**하고 나머지는 412예요.
- 쓰는 도중에 그 객체를 지우는 요청이 먼저 끝나면 `409 Conflict`(If-None-Match)나 `404`(If-Match)가 날 수 있어요. 멀티파트라면 업로드를 처음부터 다시 해야 해요.
- **진행 중인 멀티파트 업로드는 "아직 객체가 아니라서"** 조건 검사에 걸리지 않아요. 그래서 완료 시점에 412가 날 수 있어요.
- 버전 관리 버킷에서는 **현재 버전**만 봐요. 현재 버전이 삭제 마커면 "없는 것"으로 쳐요.

**원서 설계에서 구현하려면:** 메타데이터 저장소의 object 행에 대한 **조건부 갱신** 하나면 돼요. 예를 들어 `UPDATE object SET object_id = :new WHERE bucket_name = :b AND object_name = :k AND object_id = :old`를 실행하고 갱신된 행이 0개면 412를 돌려줘요. 생성 전용은 `(bucket_name, object_name)` 유일 제약 + INSERT로 돼요. 4번처럼 객체가 메타데이터 커밋으로 "보이기" 때문에, 데이터 저장소는 건드릴 필요가 없어요. 실패한 쪽이 이미 올린 데이터는 고아 데이터가 되니 GC가 치워요(→ 10번). (→ [notes.md 「메타데이터 데이터 모델」](notes.md#메타데이터-데이터-모델-metadata-data-model))

(출처: [Amazon S3 조건부 쓰기 문서](https://docs.aws.amazon.com/AmazonS3/latest/userguide/conditional-writes.html), [AWS 발표 2024-08](https://aws.amazon.com/about-aws/whats-new/2024/08/amazon-s3-conditional-writes/), [AWS 발표 2024-11](https://aws.amazon.com/about-aws/whats-new/2024/11/amazon-s3-functionality-conditional-writes/), [AWS 발표 2024-11 (버킷 정책 강제)](https://aws.amazon.com/about-aws/whats-new/2024/11/amazon-s3-enforcement-conditional-write-operations-general-purpose-buckets/), [AWS 발표 2025-10 (CopyObject)](https://aws.amazon.com/about-aws/whats-new/2025/10/amazon-s3-conditional-write-functionality-copy-operations/))

---

## 6. S3 목록 API의 prefix, delimiter, 연속 토큰은 어떻게 동작하나요? "폴더"는 어떻게 만들어지나요?

"S3의 폴더는 prefix와 delimiter로 보여 줄 뿐"이라는 점과 ListObjectsV2가 한 번에 최대 1,000개를 continuation token으로 이어 준다는 점은 notes에 있어요. (→ [notes.md 「객체 다운로드」](notes.md#객체-다운로드-downloading-an-object), [「버킷 내 객체 목록 조회」](notes.md#버킷-내-객체-목록-조회-listing-objects-in-a-bucket)) 여기서는 **파라미터가 정확히 어떻게 동작하는지** 흉내 내 봐요.

**파라미터 정리 (ListObjectsV2)**

| 파라미터 | 동작 |
|---|---|
| `prefix` | 이 문자열로 **시작하는** 키만. `/`로 끝날 필요 없어요 |
| `delimiter` | prefix 뒤에서 처음 나오는 구분자까지가 같은 키들을 **`CommonPrefixes` 한 항목으로 묶어요**. 묶인 키는 따로 나오지 않아요 |
| `max-keys` | 기본·최대 1,000. **CommonPrefixes 한 항목도 1개로 세요** |
| `continuation-token` | 이전 응답의 `NextContinuationToken`. 내용은 불투명(opaque)해요 |
| `start-after` | 이 키 **다음부터** 시작 (첫 요청에서만 의미 있어요) |
| 정렬 | 일반 버킷은 **UTF-8 바이트 순서(사전순)**. 디렉터리 버킷은 정렬하지 않아요 (→ 15번) |

```python
import base64, bisect

KEYS = sorted([
    "photos/2024/a.jpg", "photos/2024/b.jpg", "photos/2025/c.jpg",
    "photos/cover.jpg", "photos/2025/d.jpg", "photosX.txt",
    "readme.txt", "videos/v1.mp4",
])  # S3처럼 UTF-8 바이트 순서로 정렬된 키 목록 (메타데이터 DB의 정렬 인덱스라고 생각)

def list_objects_v2(prefix="", delimiter=None, max_keys=1000, token=None):
    start = base64.b64decode(token).decode() if token else ""
    i = bisect.bisect_right(KEYS, start) if start else bisect.bisect_left(KEYS, prefix)
    contents, prefixes, last = [], [], None
    while i < len(KEYS) and KEYS[i].startswith(prefix):
        key = KEYS[i]
        rest = key[len(prefix):]
        if delimiter and delimiter in rest:                # 구분자 앞까지를 묶어 "폴더"로
            cp = prefix + rest.split(delimiter, 1)[0] + delimiter
            if len(contents) + len(prefixes) == max_keys:
                break
            prefixes.append(cp)
            last = cp + "\U0010ffff"                        # 이 접두어 아래는 건너뛰기
            i = bisect.bisect_right(KEYS, last)
            continue
        if len(contents) + len(prefixes) == max_keys:
            break
        contents.append(key); last = key; i += 1
    more = i < len(KEYS) and KEYS[i].startswith(prefix)
    nxt = base64.b64encode(last.encode()).decode() if more else None
    return contents, prefixes, nxt

print("① prefix='photos/', delimiter='/'")
print("   ", list_objects_v2("photos/", "/")[:2])
print("② prefix='photos' (슬래시 없음), delimiter='/'")
print("   ", list_objects_v2("photos", "/")[:2])
print("③ delimiter 없이 max_keys=3 페이지네이션")
tok, page = None, 1
while True:
    c, p, tok = list_objects_v2("", None, 3, tok)
    print(f"   page {page}: {c}  next_token={'있음' if tok else None}")
    page += 1
    if not tok:
        break
```

실행 결과:
```
① prefix='photos/', delimiter='/'
    (['photos/cover.jpg'], ['photos/2024/', 'photos/2025/'])
② prefix='photos' (슬래시 없음), delimiter='/'
    (['photosX.txt'], ['photos/'])
③ delimiter 없이 max_keys=3 페이지네이션
   page 1: ['photos/2024/a.jpg', 'photos/2024/b.jpg', 'photos/2025/c.jpg']  next_token=있음
   page 2: ['photos/2025/d.jpg', 'photos/cover.jpg', 'photosX.txt']  next_token=있음
   page 3: ['readme.txt', 'videos/v1.mp4']  next_token=None
```

**읽는 법**
- ①: `photos/` 아래의 **"하위 폴더"** 두 개와 **"파일"** 하나가 나와요. 콘솔이 폴더처럼 보여 주는 게 바로 이 응답이에요.
- ②: prefix가 `/`로 끝나지 않으면 `photosX.txt`까지 걸려요. prefix는 그냥 **문자열 앞부분 비교**라는 걸 보여 줘요.
- ③: 토큰에 "마지막으로 본 키"를 넣고, 다음 요청은 그 키 **다음부터** 정렬 인덱스를 이어 읽어요. offset 방식이었다면 앞의 키를 매번 다시 세야 하고, 그 사이에 객체가 추가되거나 지워지면 중복·누락이 생겨요. **커서 방식이 정렬된 인덱스에서 O(log N)으로 이어 읽을 수 있는 이유**예요. AWS 문서도 목록 성능이 버킷 전체 키 수에 크게 영향받지 않는다고 해요.

**"폴더 만들기"의 정체:** 콘솔에서 `photos` 폴더를 만들면 S3는 키가 `photos/`인 **0바이트 객체**를 만들어요. 그래서 빈 폴더도 보이는 거예요. 반대로 그 객체 없이 `photos/a.jpg`만 올려도 목록에는 `photos/`가 CommonPrefixes로 나와요. "폴더 이름 바꾸기"가 무거운 이유는 notes에 있어요.

(출처: [Amazon S3 API: ListObjectsV2](https://docs.aws.amazon.com/AmazonS3/latest/API/API_ListObjectsV2.html), [Amazon S3: 키 목록을 프로그램으로 조회하기](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ListingKeysUsingAPIs.html), [Amazon S3: 폴더로 객체 정리하기](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-folders.html))

---

## 7. 해시로 샤딩한 메타데이터에서 목록 조회와 페이지네이션은 어떻게 하나요? 범위 파티셔닝과는 무엇이 다른가요?

원서가 `hash(bucket_name, object_name)`으로 샤딩하고, 그 때문에 목록 조회가 모든 샤드를 거쳐야 하며 페이지네이션이 어렵다는 점은 notes에 있어요. 해결책으로 "버킷 ID로 샤딩한 비정규화 목록 테이블"을 제시한 것도 notes에 있어요. (→ [notes.md 「메타데이터 데이터 모델」](notes.md#메타데이터-데이터-모델-metadata-data-model), [「버킷 내 객체 목록 조회」](notes.md#버킷-내-객체-목록-조회-listing-objects-in-a-bucket))

**해시 샤딩에서 페이지 하나 만들기: scatter-gather + 병합**

각 샤드 안에서는 `(bucket, key)`가 정렬돼 있어요(B+ 트리 인덱스). 그래서 모든 샤드에 "커서 다음 키부터 limit개"를 묻고, 받은 정렬 목록들을 **k-way 병합**해서 앞에서 limit개만 돌려주면 돼요. 커서는 offset이 아니라 **마지막으로 돌려준 키**예요. 키는 샤드와 상관없이 전체 순서가 정해져 있으니 샤드별 offset을 따로 관리할 필요가 없어요.

```python
import hashlib, heapq, bisect

N_SHARDS = 4
shards = [[] for _ in range(N_SHARDS)]          # 샤드마다 (bucket, key) 정렬 인덱스를 가짐
def shard_of(bucket, key):                      # hash(bucket_name, object_name) 샤딩 (원서 방식)
    return int(hashlib.md5(f"{bucket}/{key}".encode()).hexdigest(), 16) % N_SHARDS

for i in range(20):
    key = f"logs/2026-12-{i:02d}.gz"
    bisect.insort(shards[shard_of("b1", key)], key)

def shard_query(sid, prefix, after, limit):
    """샤드 하나에서: prefix로 시작하고 after보다 큰 키를 limit개 (각 샤드의 B+트리 범위 조회)"""
    rows = shards[sid]
    i = bisect.bisect_right(rows, after) if after else bisect.bisect_left(rows, prefix)
    out = []
    while i < len(rows) and rows[i].startswith(prefix) and len(out) < limit:
        out.append(rows[i]); i += 1
    return out

def list_page(prefix, after, limit):
    # 모든 샤드에 같은 질의(scatter) → 정렬 병합(gather) → 앞에서 limit개
    # 각 샤드에 limit개씩 요청해야 어느 샤드에 몰려 있어도 빠짐없음
    per_shard = [shard_query(s, prefix, after, limit) for s in range(N_SHARDS)]
    merged = list(heapq.merge(*per_shard))[:limit]
    fetched = sum(map(len, per_shard))
    return merged, (merged[-1] if len(merged) == limit else None), fetched

print("샤드별 키 수:", [len(s) for s in shards])
cursor, page = None, 1
while True:
    rows, cursor, fetched = list_page("logs/", cursor, 6)
    print(f"page {page}: {rows[0][5:]} ~ {rows[-1][5:]} ({len(rows)}개 반환, 샤드에서 {fetched}개 읽음)")
    page += 1
    if not cursor:
        break
```

실행 결과:
```
샤드별 키 수: [3, 5, 5, 7]
page 1: 2026-12-00.gz ~ 2026-12-05.gz (6개 반환, 샤드에서 19개 읽음)
page 2: 2026-12-06.gz ~ 2026-12-11.gz (6개 반환, 샤드에서 14개 읽음)
page 3: 2026-12-12.gz ~ 2026-12-17.gz (6개 반환, 샤드에서 8개 읽음)
page 4: 2026-12-18.gz ~ 2026-12-19.gz (2개 반환, 샤드에서 2개 읽음)
```

- 페이지당 6개를 돌려주려고 샤드에서 최대 19개를 읽었어요. 어느 샤드에 다음 키가 몰려 있을지 모르니 **샤드마다 limit개씩** 받아야 해요. 샤드가 100개면 페이지 하나에 최대 100×1,000행을 읽고 버리게 돼요.
- 모든 샤드가 응답해야 페이지가 나오니, **가장 느린 샤드가 지연을 정해요.**

**범위 파티셔닝과 비교**

| | 해시 샤딩 `hash(bucket, key)` | 범위 파티셔닝 `(bucket, key)` 사전순 구간 |
|---|---|---|
| 단건 조회·쓰기 | 샤드 1개 | 파티션 1개 (경계표를 보고 찾아요) |
| 부하 분산 | 자동으로 고르게 퍼져요 | 특정 구간에 몰릴 수 있어요 (→ 8번) |
| prefix 목록 조회 | **모든 샤드** scatter-gather | prefix가 들어 있는 **연속된 파티션 몇 개만** 순서대로 읽으면 돼요 |
| 페이지네이션 | 병합 필요, 읽고 버리는 양이 많아요 | 커서 위치의 파티션부터 이어 읽으면 돼요 |
| 확장 | 샤드 수를 바꾸면 재배치 (안정 해시로 완화) | 뜨거운 구간을 **쪼개고(split)**, 식은 구간은 합쳐요 |
| 예 | 원서 설계, Dynamo 계열 | Bigtable, Spanner, HBase 같은 정렬 키 저장소 |

**원서의 "버킷 ID로 샤딩한 목록 테이블"의 약점:** 버킷 하나에 객체가 수십억 개 있으면 그 테이블도 한 샤드에 안 들어가요. notes의 `bucket_id` 샤딩 핫스팟 문제가 다시 생겨요. 그래서 큰 시스템은 보통 "버킷 + 키" 전체를 **범위 파티셔닝하고 부하에 따라 자동으로 쪼개는** 방식을 써요.

**S3는?** AWS 문서는 S3가 요청이 늘어나는 **접두어(prefix)에 파티션을 붙여** 처리량을 늘린다고 설명해요. 목록이 사전순으로 나오는 것과 함께 보면 키의 앞부분(사전순 구간) 단위로 나누는 방식으로 보여요. 다만 내부 구현은 공개하지 않았어요. 샤딩 방식 일반론은 [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은), 안정 해시는 [5장 답변](../Ch5/answers.md), Dropbox의 메타데이터 샤딩은 [15장 답변 8번](../Ch15/answers.md#8-메타데이터-db는-어떻게-샤딩하고-강한-일관성은-어떻게-지키나요-실제-dropboxedgestore는-어떻게-하나요)에 있어요.

(출처: [Amazon S3 성능 최적화 문서](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html), [Amazon S3 API: ListObjectsV2](https://docs.aws.amazon.com/AmazonS3/latest/API/API_ListObjectsV2.html))

---

## 8. S3의 "접두어당 초당 요청 수" 한도는 무엇이고, 핫 프리픽스는 어떻게 피하나요?

notes에는 없는 내용이에요. 7번의 범위 파티셔닝을 쓰면 생기는 문제와 같은 이야기예요.

**현재 수치 (AWS 문서, 2026년 12월 확인)**
- **파티션된 접두어 하나당** 초당 최소 **PUT/COPY/POST/DELETE 3,500건**, **GET/HEAD 11,000건**.
- GET/HEAD는 원래 5,500건이었는데 **2026년 11월 일반 버킷 기준 11,000건으로 두 배**가 됐어요(모든 리전). 오래된 자료의 "3,500 / 5,500"은 2018년 7월 발표 기준이에요.
- **접두어 개수에는 제한이 없어요.** 접두어 10개에 고르게 나누면 읽기는 초당 11만 건까지 갈 수 있다는 뜻이에요.

**자동 확장과 503**
- 트래픽이 늘면 S3가 그 접두어를 **자기 파티션으로 떼어 내요**("partitioned prefix"). 이 확장은 **점진적**이라서, 그동안에는 `503 Slow Down`이 날 수 있어요.
- 특히 **그동안 트래픽이 거의 없던 접두어에 갑자기 많이 보내면** 확장될 때까지 503이 나요.
- `/`는 특별한 문자가 아니에요. `a/b/c/` 같은 경로 모양 자체가 처리량을 늘려 주지는 않아요.

**흔한 함정: 날짜로 시작하는 키**

`logs/2026-12-22/...`처럼 쓰면 **오늘 쓰는 모든 쓰기가 키 공간의 맨 끝 한 구간**에 몰려요. 그리고 매일 0시에 "어제까지 트래픽이 없던 새 접두어"로 옮겨 가요. 범위 파티셔닝 시스템에서 시간순 키가 핫스팟을 만드는 고전적인 예예요.

**대응**

| 방법 | 설명 |
|---|---|
| 해시 문자를 키 앞에 | `a7/logs/2026-12-22/...`처럼 키 이름 해시의 일부를 앞에 붙여요. 요청이 **고정된 접두어 집합**에 퍼져서, S3가 한 번 확장해 두면 계속 그 상태로 써요. 현재 AWS 문서가 최고 처리량을 위해 권하는 방법이에요 |
| 날짜 대신 다른 값을 앞에 | `tenant_id/날짜/...`처럼 이미 고르게 퍼져 있는 값을 앞에 둬요 |
| 재시도 | 503을 받으면 **지수 백오프 + 지터**로 재시도해요. AWS SDK가 기본으로 해 줘요 |
| 캐시 | 같은 객체를 반복해서 읽는다면 CloudFront나 ElastiCache를 앞에 둬요 |

> ⚠️ 주의: 2018년 7월 AWS 발표는 "이제 접두어를 무작위로 만들 필요가 없다, 순차적인 이름을 써도 성능에 영향이 없다"고 했어요. 지금 문서는 "**최고** 처리량이 필요하면 해시 문자를 앞에 붙이라"고 해요. 둘이 모순은 아니에요. 보통 규모에서는 신경 쓸 필요가 없고, 접두어 하나의 한도를 넘는 워크로드에서만 필요해요.

**우리 설계에 주는 교훈:** 메타데이터를 범위 파티셔닝했다면 ① 파티션별 요청률을 재서 **뜨거운 구간을 자동으로 쪼개고**, ② 쪼개는 동안에는 503 같은 **재시도 가능한 오류**로 밀어내고, ③ 클라이언트가 키를 잘 설계하도록 안내해야 해요. 핫 키 일반론은 [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요)에 있어요.

(출처: [Amazon S3 성능 최적화 문서](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html), [AWS 발표 2026-11 (GET/HEAD 11,000건)](https://aws.amazon.com/about-aws/whats-new/2026/11/amazon-s3-increases-read-request-rate/), [AWS 발표 2018-07](https://aws.amazon.com/about-aws/whats-new/2018/07/amazon-s3-announces-increased-request-rate-performance/))

---

## 9. 작은 객체를 큰 파일에 묶는 방식은 실제 시스템(Haystack, Ambry, f4)에서 어떻게 구현되나요?

"작은 객체를 큰 파일에 이어 붙이고, `object_mapping` 테이블(파일, 오프셋, 크기)로 찾는다"는 설계, 데이터 노드 안에 SQLite를 둔다는 결정, Haystack이 대표 사례라는 점은 notes에 있어요. (→ [notes.md 「데이터는 어떻게 구성되는가」](notes.md#데이터는-어떻게-구성되는가-how-data-is-organized), [「객체 위치 조회」](notes.md#객체-위치-조회-object-lookup))

**Facebook Haystack (OSDI 2010)**
- 당시 사진 **2,600억 장, 20PB 이상**, 매주 **10억 장(약 60TB)**이 새로 올라왔어요.
- NFS에 사진을 파일 하나씩 저장하던 때는 사진 한 장을 읽는 데 디스크 연산이 보통 **3번**(디렉터리 메타데이터, inode, 파일 내용) 필요했어요. 디렉터리에 파일이 수천 개면 **10번 넘게**도 나왔어요. Haystack의 목표는 **메타데이터를 전부 메모리에 두고 디스크는 데이터 읽기 1번**만 하는 거였어요.
- **물리 볼륨:** 약 100GB짜리 큰 파일 하나에 사진(needle) 수백만 장을 이어 붙여요.
- **needle 구조:** 헤더 매직 넘버, 쿠키(추측 공격 방지용 난수), 64비트 키, 32비트 보조 키, 플래그(삭제 표시), 크기, 데이터, 푸터 매직 넘버, **데이터 체크섬**, 패딩. 매직 넘버는 장애 뒤 파일을 훑으며 복구할 때 써요.
- **메모리 인덱스:** 사진 하나당 평균 **약 10바이트**예요. 비교하면 Linux XFS의 inode 구조체 하나가 536바이트예요. 이 차이가 "메타데이터를 메모리에 다 올릴 수 있는가"를 갈라요.
- **인덱스 파일:** 메모리 인덱스의 체크포인트예요. 재시작할 때 볼륨 전체를 훑지 않으려고 둬요. 쓰기를 빨리 끝내려고 **비동기로** 갱신하기 때문에, 재시작 때 인덱스에 없는 needle(고아)을 볼륨 끝에서 찾아 보충해요.
- **삭제와 정리:** 삭제는 플래그만 켜요. **1년에 사진의 약 25%가 삭제**돼서, 주기적으로 살아 있는 needle만 새 파일로 복사하는 정리(compaction)를 해요. 정리하는 동안 들어온 삭제는 두 파일 모두에 반영하고, 끝나면 파일과 메모리 구조를 원자적으로 바꿔요.

**LinkedIn Ambry (SIGMOD 2016)**
- **파티션** = 미리 할당한 100GB짜리 append-only 로그예요. 용량의 80~90%에 이르면 읽기 전용이 돼요. 원서의 "읽기-쓰기 파일 → 읽기 전용" 전환과 같아요.
- 파티션마다 blob 오프셋 인덱스를 두고, 디스크 세그먼트마다 **블룸 필터**, 최근에 쓴 blob은 메모리 저널로 찾아요.
- **큰 blob은 4~8MB 청크로** 쪼개 각각 저장하고, 청크 ID 목록을 담은 **메타데이터 blob**을 따로 둬요. 작은 객체와 큰 객체를 같은 저장소로 처리하는 방법이에요. (→ 11번 멀티파트)

**Facebook f4 (OSDI 2014):** Haystack 위에 만든 "식은(warm) 데이터" 계층이에요. 사진은 석 달, 다른 blob은 한 달이 지나면 f4로 옮겨요. 셀 안에서는 **RS(10,4)**, 지역 사이에는 **XOR**로 보호해서 실효 복제 배수를 Haystack의 3.6에서 **2.1**로 낮췄어요. 삭제는 10번에서 다뤄요.

**직접 만들어 보면**

```python
import io, struct, zlib, uuid

HDR = struct.Struct(">I16sBI")   # magic, object_id(16B), flags(1=삭제), size
MAGIC = 0xFACE0B1E

class Volume:
    """작은 객체를 큰 파일 하나에 이어 붙이는 볼륨 (Haystack의 needle 구조를 단순화)"""
    def __init__(self):
        self.f = io.BytesIO()          # 실제로는 수 GB짜리 파일
        self.index = {}                # object_id -> (offset, size)  (메모리 인덱스 / SQLite 테이블)
    def put(self, data):
        oid = uuid.uuid4().bytes
        off = self.f.seek(0, io.SEEK_END)
        self.f.write(HDR.pack(MAGIC, oid, 0, len(data)) + data + struct.pack(">I", zlib.crc32(data)))
        self.index[oid] = (off, len(data))
        return oid
    def get(self, oid):
        off, size = self.index[oid]            # 디스크 탐색 1번이면 끝
        self.f.seek(off)
        magic, _, flags, n = HDR.unpack(self.f.read(HDR.size))
        data = self.f.read(n)
        (crc,) = struct.unpack(">I", self.f.read(4))
        if crc != zlib.crc32(data):
            raise IOError("체크섬 불일치: 다른 복제본에서 읽어야 함")
        return data
    def delete(self, oid):
        off, _ = self.index.pop(oid)           # 지연 삭제: 플래그만 켜고 공간은 그대로
        self.f.seek(off + 4 + 16); self.f.write(b"\x01")
    def compact(self):
        new = Volume()
        for oid, (off, size) in self.index.items():   # 살아 있는 객체만 새 파일로 복사
            data = self.get(oid)
            o = new.f.seek(0, io.SEEK_END)
            new.f.write(HDR.pack(MAGIC, oid, 0, size) + data + struct.pack(">I", zlib.crc32(data)))
            new.index[oid] = (o, size)
        self.f, self.index = new.f, new.index          # 파일과 인덱스를 한 번에 교체

vol = Volume()
ids = [vol.put(f"photo-{i}".encode() * 100) for i in range(1000)]   # 700~900바이트짜리 1,000개
size = vol.f.getbuffer().nbytes
print(f"객체 1,000개 → 파일 1개, {size:,}바이트 (4KB 블록에 하나씩 두면 {1000*4096:,}바이트)")
print("읽기:", vol.get(ids[42])[:14])

for oid in ids[:250]:                      # 25% 삭제 (Haystack 논문: 1년에 약 25%가 삭제됨)
    vol.delete(oid)
print(f"삭제 후 파일 크기: {vol.f.getbuffer().nbytes:,} (그대로)")
vol.compact()
print(f"정리 후 파일 크기: {vol.f.getbuffer().nbytes:,}, 남은 객체 {len(vol.index)}개, 읽기:", vol.get(ids[999])[:16])

raw = bytearray(vol.f.getbuffer())          # 비트 하나 뒤집기 (bit rot)
off, _ = vol.index[ids[500]]
raw[off + HDR.size + 3] ^= 0x01
vol.f = io.BytesIO(raw)
try:
    vol.get(ids[500])
except IOError as e:
    print("손상 감지:", e)
```

실행 결과:
```
객체 1,000개 → 파일 1개, 918,000바이트 (4KB 블록에 하나씩 두면 4,096,000바이트)
읽기: b'photo-42photo-'
삭제 후 파일 크기: 918,000 (그대로)
정리 후 파일 크기: 696,750, 남은 객체 750개, 읽기: b'photo-999photo-9'
손상 감지: 체크섬 불일치: 다른 복제본에서 읽어야 함
```

- 작은 객체 1,000개를 파일 하나에 묶으니 4KB 블록에 하나씩 둘 때보다 공간이 4배 넘게 줄었어요. inode도 1,000개가 아니라 1개예요.
- 삭제해도 파일 크기는 그대로고, **정리(compaction)를 해야 공간이 돌아와요.**
- needle마다 CRC를 붙여 두면 비트 하나만 바뀌어도 읽을 때 잡아내요. (→ 12번)

**"인덱스는 관계형 DB(B+ 트리)가 낫다"는 원서 의견에 대해:** 실제 시스템의 선택은 다양해요. Haystack은 **메모리 해시 테이블 + 체크포인트 파일**, Ambry는 **세그먼트별 인덱스 + 블룸 필터**, Amazon S3의 저장 노드 ShardStore는 **LSM 트리**예요(→ 17번). 공통점은 **인덱스가 데이터에 비해 아주 작아서 대부분 메모리에 올라간다**는 거예요. 그러면 B+ 트리냐 LSM이냐보다 "메모리에 들어가는가", "장애 뒤 얼마나 빨리 다시 만들 수 있는가"가 더 중요해져요. LSM과 B 트리 비교는 [6장 답변 16번](../Ch6/answers.md#16-lsm-트리와-b-트리는-어떻게-다르고-언제-무엇을-쓰나요)에 있어요.

(출처: [Beaver 외, "Finding a needle in Haystack" (OSDI 2010)](https://www.usenix.org/conference/osdi10/finding-needle-haystack-facebooks-photo-storage), [The Morning Paper: Ambry 요약](https://blog.acolyer.org/2016/07/13/ambry-linkedins-scalable-geo-distributed-object-store/), [The Morning Paper: f4 요약](https://blog.acolyer.org/2014/12/16/f4-facebooks-warm-blob-storage-system/), [Muralidhar 외, "f4" (OSDI 2014)](https://www.usenix.org/conference/osdi14/technical-sessions/presentation/muralidhar))

---

## 10. 쓰레기 수집은 언제, 어떻게 돌리나요? 고아 데이터는 어떻게 찾고, 소거 코드로 저장한 데이터는 어떻게 지우나요?

쓰레기의 세 종류(지연 삭제, 고아 데이터, 손상 데이터), 정리(compaction) 과정, "정리할 읽기 전용 파일이 충분히 쌓인 뒤 한다"는 점은 notes에 있어요. (→ [notes.md 「쓰레기 수집」](notes.md#쓰레기-수집-garbage-collection))

**① 고아 데이터는 어디서 생기나**

원서의 업로드 순서는 "데이터 저장소에 저장(UUID 반환) → 메타데이터 기록"이에요. (→ [notes.md 「객체 업로드」](notes.md#객체-업로드-uploading-an-object)) 그래서 둘 사이에서 API 서버가 죽거나, 5번의 조건부 쓰기가 412로 실패하면 **데이터는 있는데 아무도 가리키지 않는** 객체가 남아요. 순서를 거꾸로 하면 "메타데이터는 있는데 데이터가 없는" 더 나쁜 상태가 되니 이 순서가 맞아요. 대신 고아를 치울 장치가 필요해요.

| 방법 | 동작 | 주의 |
|---|---|---|
| **표시 후 쓸기(mark-and-sweep)** | 데이터 노드의 object_mapping 목록과 메타데이터의 object_id 목록을 비교해서, 메타데이터에 없는 것을 지워요 | **유예 기간이 꼭 필요해요.** 방금 저장해서 메타데이터 기록 직전인 객체를 지우면 안 되니, 예를 들어 "만든 지 하루가 넘었고 참조가 없는 것"만 지워요 |
| **의도 기록(intent log)** | 데이터를 쓰기 전에 메타데이터에 "업로드 중(pending)" 행을 먼저 만들고, 끝나면 "완료"로 바꿔요 | 오래된 pending만 찾으면 돼서 전체 비교가 필요 없어요 |
| **멀티파트 잔여물** | 완료·중단되지 않은 업로드의 파트 | S3는 수명 주기 규칙 `AbortIncompleteMultipartUpload`로 며칠 뒤 자동 정리해요 (→ 11번) |

**② 정리는 언제 하나: 복사 비용 계산**

읽기 전용 파일에서 살아 있는 데이터 비율을 u라고 하면, 정리할 때 **u만큼 복사해서 (1−u)만큼 공간을 돌려받아요.** 돌려받는 1바이트당 복사하는 양은 u/(1−u)예요.

| 살아 있는 비율 u | 1바이트 회수에 복사하는 양 |
|---|---|
| 90% | 9바이트 |
| 75% | 3바이트 |
| 50% | 1바이트 |
| 20% | 0.25바이트 |

그래서 **살아 있는 비율이 낮은 파일부터** 정리해요. "얼마나 기다릴까"는 **공간 낭비 vs 디스크 I/O** 사이의 선택이에요. 너무 일찍 하면 같은 데이터를 여러 번 복사하고, 너무 늦게 하면 디스크가 죽은 데이터로 차요. 9번에서 본 Haystack은 1년에 약 25%가 삭제되는 패턴을 보고 정리를 돌렸어요. 같은 문제를 LSM 트리 쪽에서 다룬 이야기는 [6장 답변 15번](../Ch6/answers.md#15-컴팩션은-왜-필요하고-어떤-전략이-있나요-삭제는-어떻게-처리하나요)에 있어요.

**③ 복제본마다 따로 정리해도 되나요?** 원서 설계에서는 돼요. object_mapping이 **데이터 노드마다 따로** 있고(→ [notes.md 「객체 위치 조회」](notes.md#객체-위치-조회-object-lookup)), 메타데이터 저장소는 파일 이름·오프셋이 아니라 **object_id만** 알아요. 그래서 각 복제본이 각자 시간에 정리해서 오프셋이 서로 달라져도 문제가 없어요. 이게 "위치 정보를 노드 안에 두는" 설계의 숨은 장점이에요.

**④ 소거 코드 데이터는 지우기가 어려워요**

8+4 스트라이프는 여러 객체를 함께 인코딩해요. 그 안의 객체 하나를 지워도 **패리티가 나머지 객체에 묶여 있어서** 그 공간만 따로 비울 수 없어요.
- **다시 인코딩:** 삭제가 충분히 쌓이면 살아 있는 객체만 모아 새 스트라이프로 다시 인코딩해요. 비용이 커서 드물게 해요.
- **암호화 키 삭제 (f4):** blob마다 따로 암호화하고 키는 외부 DB에 둬요. 지울 때는 **키만 지워요.** 데이터는 즉시 읽을 수 없게 되지만 공간은 돌아오지 않아요. 삭제가 적은 식은 데이터라서 이렇게 단순하게 처리해도 됐어요.
- 그래서 실무에서는 **지워질 가능성이 높은 새 데이터는 복제로 두고, 식은 뒤에 소거 코드로** 옮겨요(→ 3번). 갓 올라온 데이터가 가장 많이 지워지기 때문이에요(Haystack 논문 관찰).

**⑤ GC 버그 = 데이터 유실:** GC는 "멀쩡한 데이터를 지우는" 유일한 구성요소라서 가장 위험해요. 바로 지우지 않고 격리(quarantine) 기간을 두거나, 지우기 전에 메타데이터를 한 번 더 확인해요. S3도 저장 노드의 공간 회수 로직을 형식 검증 대상으로 삼았어요(→ 17번).

(출처: [Beaver 외, Haystack (OSDI 2010)](https://www.usenix.org/conference/osdi10/finding-needle-haystack-facebooks-photo-storage), [The Morning Paper: f4 요약](https://blog.acolyer.org/2014/12/16/f4-facebooks-warm-blob-storage-system/), [Amazon S3 멀티파트 업로드 개요](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html), [Bornholt 외, ShardStore (SOSP 2021)](https://www.cs.utexas.edu/~bornholt/papers/shardstore-sosp21.pdf))

---

## 11. 멀티파트 업로드의 파트 크기는 어떻게 정하나요? 최종 ETag는 어떻게 계산되고, 최대 객체 크기는 얼마인가요?

멀티파트 업로드의 3단계 흐름(uploadID, 파트별 ETag, 완료 요청), 파트 크기 5MiB~5GiB와 최대 10,000개라는 제한, 미완료 업로드의 비용 문제는 notes에 있어요. (→ [notes.md 「큰 파일의 업로드 성능 최적화」](notes.md#큰-파일의-업로드-성능-최적화-optimizing-uploads-of-large-files)) tus·GCS 재개 가능 업로드와의 비교는 [14장 답변 8번](../Ch14/answers.md#8-이어-올리기resumable-upload는-실제로-어떻게-구현하나요-tus-구글유튜브-재개-가능-업로드-s3-멀티파트-업로드)에 있어요.

**S3 제한 (2026년 12월 확인)**

| 항목 | 값 |
|---|---|
| 최대 객체 크기 | **50TB** (2025년 12월에 5TB에서 10배로 늘었어요). 문서 표에는 정확히 **48.8TiB**(= 10,000 × 5GiB)로 적혀 있어요 |
| 파트 수 | 1~10,000 |
| 파트 크기 | 5MiB~5GiB (마지막 파트는 제한 없음) |
| ListParts / ListMultipartUploads 한 번에 | 최대 1,000개 |
| 권장 | 객체가 **100MB쯤** 되면 멀티파트를 고려하라고 해요 |

**파트 크기 고르기:** "객체 크기 ÷ 10,000"보다 커야 해요. 그 범위 안에서는 **병렬도**(동시에 올릴 파트 수)와 **재시도 비용**(실패하면 파트 하나를 통째로 다시 보냄)을 맞춰서 정해요. 파트가 작을수록 재시도 비용은 작아지지만 요청 수(요금, 오버헤드)가 늘어요.

```python
import hashlib, math

MiB, GiB = 2**20, 2**30
TB = 10**12

def multipart_etag(data, part_size):
    """S3 멀티파트 객체의 ETag: 각 파트 MD5(바이너리)를 이어 붙여 다시 MD5 + '-파트 수'"""
    parts = [data[i:i + part_size] for i in range(0, len(data), part_size)]
    digests = b"".join(hashlib.md5(p).digest() for p in parts)
    return f"{hashlib.md5(digests).hexdigest()}-{len(parts)}"

data = bytes(range(256)) * (12 * MiB // 256)        # 12MiB짜리 데이터
print("한 번에 PUT  ETag:", hashlib.md5(data).hexdigest())
print("5MiB 파트    ETag:", multipart_etag(data, 5 * MiB))
print("8MiB 파트    ETag:", multipart_etag(data, 8 * MiB))

print("\n객체 크기별 최소 파트 크기 (파트 최대 10,000개, 5MiB~5GiB)")
for label, size in [("100MiB", 100 * MiB), ("50GiB", 50 * GiB), ("1TB", TB), ("5TB", 5 * TB), ("50TB", 50 * TB)]:
    need = max(5 * MiB, math.ceil(size / 10_000))
    ok = need <= 5 * GiB
    print(f"  {label:>6s} -> 파트 ≥ {need/MiB:>7.1f} MiB  {'가능' if ok else '불가'}")
print(f"이론상 최대: 10,000 × 5GiB = {10_000*5*GiB/2**40:.1f} TiB = {10_000*5*GiB/TB:.1f} TB")
```

실행 결과:
```
한 번에 PUT  ETag: ee8e104a3ce4b8f60f0e0106f20f51a4
5MiB 파트    ETag: 19019d16dd0f439825c39a2c5b9178fd-3
8MiB 파트    ETag: ced53fb2e4a477a442f2b7ad14abff57-2

객체 크기별 최소 파트 크기 (파트 최대 10,000개, 5MiB~5GiB)
  100MiB -> 파트 ≥     5.0 MiB  가능
   50GiB -> 파트 ≥     5.1 MiB  가능
     1TB -> 파트 ≥    95.4 MiB  가능
     5TB -> 파트 ≥   476.8 MiB  가능
    50TB -> 파트 ≥  4768.4 MiB  가능
이론상 최대: 10,000 × 5GiB = 48.8 TiB = 53.7 TB
```

**읽는 법**
- 멀티파트 객체의 ETag는 **전체 내용의 MD5가 아니에요.** 파트마다 MD5를 구해 **바이너리로 이어 붙인 값의 MD5** 뒤에 `-파트 수`를 붙여요(AWS 문서). 그래서 **같은 파일이라도 파트 크기가 다르면 ETag가 달라져요.** "ETag가 다르면 파일이 다르다"고 판단하는 동기화 도구가 흔히 빠지는 함정이에요.
- 50TB는 파트 약 4.66GiB로 5GiB 한도 안에 들어가요. 그래서 "최대 50TB"와 "10,000 × 5GiB = 53.7TB(48.8TiB)"가 함께 성립해요.

**원서 설계로 구현할 때: 재조립을 꼭 해야 하나요?** 원서는 완료 단계에서 "조각을 순서대로 재조립하고, 옛 조각은 GC로 지운다"고 해요. 다른 방법은 파트를 **각각 데이터 저장소의 객체로 둔 채** 메타데이터에 **파트 object_id 목록(manifest)**만 기록하는 거예요. 그러면 완료가 메타데이터 쓰기 한 번으로 끝나고 데이터 복사가 없어요. Ambry가 큰 blob을 4~8MB 청크 + 메타데이터 blob으로 저장하는 방식이 이와 같아요(→ 9번). S3가 내부에서 어느 방식을 쓰는지는 공개되지 않았어요.

**기타 알아 둘 점**
- 파트를 같은 번호로 다시 올리면 **덮어써요.** 완료 요청에 적은 (파트 번호, ETag) 목록만 객체가 돼요.
- 파트별 체크섬을 쓰는 합성(composite) 방식이면 파트 번호가 **1부터 연속**이어야 해요. 디렉터리 버킷은 항상 연속이어야 해요(→ 12, 15번).
- 미완료 업로드의 파트도 저장 요금이 나와요. 수명 주기 규칙으로 정리해요(→ 10번).

(출처: [Amazon S3 멀티파트 업로드 제한](https://docs.aws.amazon.com/AmazonS3/latest/userguide/qfacts.html), [AWS 발표 2025-12 (최대 객체 50TB)](https://aws.amazon.com/about-aws/whats-new/2025/12/amazon-s3-maximum-object-size-50-tb/), [Amazon S3: 업로드 데이터 무결성 검사 (ETag 계산)](https://docs.aws.amazon.com/AmazonS3/latest/userguide/checking-object-integrity-upload.html), [Amazon S3 멀티파트 업로드 개요](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html))

---

## 12. S3의 체크섬은 어떻게 동작하나요? CRC64NVME, 전체 객체 체크섬과 합성 체크섬은 무엇인가요?

원서가 파일마다, 객체마다 체크섬을 저장하고 소거 코드 조각마다 검증한다는 점은 notes에 있어요. (→ [notes.md 「정확성 검증」](notes.md#정확성-검증-correctness-verification)) 여기서는 **클라이언트에서 디스크까지 이어지는(end-to-end)** 무결성을 S3가 어떻게 하는지 정리해요.

**S3의 체크섬 흐름**
1. 클라이언트(SDK)가 보내기 전에 체크섬을 계산해 요청에 넣어요. 큰 업로드는 본문 끝에 붙이는 **trailing checksum**으로 한 번에 처리해요.
2. S3가 받은 데이터로 **따로 다시 계산해서** 비교하고, 다르면 `BadDigest`로 거부해요.
3. 체크섬을 객체 메타데이터로 함께 저장해요. 다운로드할 때 요청하면 돌려줘서 클라이언트가 다시 확인할 수 있어요.
4. **2024년 12월부터 기본 적용:** 최신 SDK는 업로드 때 CRC 체크섬을 **기본으로** 계산해요. 체크섬 없이 올라온 객체에는 S3가 **CRC64NVME 전체 객체 체크섬**을 자동으로 붙여요. 추가 요금은 없어요.
5. 저장된 뒤에도 감사(auditor) 서비스들이 전체 플릿의 바이트를 계속 검사하고, 손상을 찾으면 복구 시스템을 돌려요(2026년 AWS 블로그).

**지원 알고리즘 (현재 문서 기준):** CRC64NVME, CRC32, CRC32C, SHA-1, SHA-256, MD5, XXHash64, XXHash3, XXHash128, SHA-512.

**전체 객체(full object) vs 합성(composite)**

| | 전체 객체 체크섬 | 합성 체크섬 |
|---|---|---|
| 계산 대상 | 첫 파트 첫 바이트부터 마지막 바이트까지 **전체 내용** | **파트별 체크섬들**을 모아 다시 계산 |
| 지원 알고리즘 | **CRC 계열만** (CRC64NVME, CRC32, CRC32C) | CRC32, CRC32C, SHA 계열, MD5, XXHash |
| 장점 | 파일을 어떻게 나눠 올렸든 값이 같아서, 로컬 파일 체크섬과 바로 비교돼요 | 파트 단위로 어디가 깨졌는지 알 수 있어요 |
| 단일 PUT | 항상 이 방식 | 해당 없음 |

**왜 CRC만 "전체 객체"가 되나요?** CRC는 수학적으로 **선형**이라서 crc(A), crc(B), B의 길이만 알면 crc(A+B)를 계산할 수 있어요. 그래서 파트를 병렬로 받으면서도 전체 체크섬을 구할 수 있어요. MD5·SHA는 이게 안 돼서 "체크섬의 체크섬"(합성)만 가능해요.

```python
import zlib, hashlib

# zlib의 crc32_combine을 파이썬으로 옮긴 것: crc(A), crc(B), len(B)만으로 crc(A+B)를 계산
def _gf2_times(mat, vec):
    s, i = 0, 0
    while vec:
        if vec & 1:
            s ^= mat[i]
        vec >>= 1; i += 1
    return s

def _gf2_square(mat):
    return [_gf2_times(mat, m) for m in mat]

def crc32_combine(crc1, crc2, len2):
    odd = [0xEDB88320] + [1 << i for i in range(31)]   # 비트 1개를 미는 연산자
    even = _gf2_square(odd)                            # 2비트
    odd = _gf2_square(even)                            # 4비트
    while len2:
        even = _gf2_square(odd)                        # 첫 반복에서 1바이트(8비트)
        if len2 & 1:
            crc1 = _gf2_times(even, crc1)
        len2 >>= 1
        if not len2:
            break
        odd = _gf2_square(even)
        if len2 & 1:
            crc1 = _gf2_times(odd, crc1)
        len2 >>= 1
    return crc1 ^ crc2

data = bytes((i * 7) % 251 for i in range(3_000_000))
parts = [data[i:i + 1_000_000] for i in range(0, len(data), 1_000_000)]

part_crcs = [zlib.crc32(p) for p in parts]            # 파트마다 따로(병렬로) 계산
full = part_crcs[0]
for c, p in zip(part_crcs[1:], parts[1:]):
    full = crc32_combine(full, c, len(p))              # 파트 CRC만으로 전체 CRC 합성
print(f"파트 CRC로 합성: {full:08x}")
print(f"전체를 직접 계산: {zlib.crc32(data):08x}")

# 같은 일을 MD5로 하면? 파트 MD5로는 전체 MD5를 만들 수 없어요 → 'MD5의 MD5'(합성형)만 가능
md5_of_md5 = hashlib.md5(b"".join(hashlib.md5(p).digest() for p in parts)).hexdigest()
print(f"전체 MD5: {hashlib.md5(data).hexdigest()} / 합성형: {md5_of_md5}-3")

# 비트 하나 손상
bad = bytearray(data); bad[1_234_567] ^= 0x04
print("비트 1개 손상 감지:", zlib.crc32(bad) != zlib.crc32(data))
```

실행 결과:
```
파트 CRC로 합성: 9c8fa6ba
전체를 직접 계산: 9c8fa6ba
전체 MD5: d0bae90605f7827e1602b0adec7dfa40 / 합성형: b8976609398550eb5b01ffe7aa705c8b-3
비트 1개 손상 감지: True
```

**CRC와 암호학적 해시의 차이**
- CRC는 **우연한 손상**(전송 오류, 비트 뒤집힘)을 잡는 용도예요. 빠르고, 1비트 오류나 체크섬 길이 이하의 연속(burst) 오류는 반드시 잡아요.
- 하지만 일부러 같은 CRC를 만드는 건 쉬워서 **변조 방지는 못 해요.** 변조 방지가 필요하면 SHA-256 같은 해시나 서명을 써요. notes의 "MD5, SHA-1" 예시는 둘 다 이제 충돌 공격이 알려져 있어서 보안 용도로는 권하지 않아요.

**함정:** 멀티파트로 올린 객체를 `CopyObject`로 복사하면 단일 동작으로 다시 써져서, **데이터는 같아도 체크섬 값이 바뀔 수 있어요**(AWS 문서). 11번의 ETag 함정과 같은 종류예요.

(출처: [Amazon S3: 업로드 데이터 무결성 검사](https://docs.aws.amazon.com/AmazonS3/latest/userguide/checking-object-integrity-upload.html), [AWS 발표 2024-12 (기본 무결성 보호)](https://aws.amazon.com/about-aws/whats-new/2024/12/amazon-s3-default-data-integrity-protections/), [AWS 블로그, "Introducing default data integrity protections for new objects in Amazon S3"](https://aws.amazon.com/blogs/aws/introducing-default-data-integrity-protections-for-new-objects-in-amazon-s3/), [AWS 블로그, "Twenty years of Amazon S3" (2026)](https://aws.amazon.com/blogs/aws/twenty-years-of-amazon-s3-and-building-whats-next/), [Wikipedia: Cyclic redundancy check](https://en.wikipedia.org/wiki/Cyclic_redundancy_check))

---

## 13. 버전 관리를 켜면 실제로 무엇이 달라지나요? null 버전, 버전 관리 일시 중지, 오래된 버전 정리는?

TIMEUUID 버전 컬럼, 버전마다 새 object_id, 삭제 마커와 404, 버전 ID를 지정한 영구 삭제, 삭제 마커를 지워 복원하기는 notes에 있어요. (→ [notes.md 「객체 버전 관리」](notes.md#객체-버전-관리-object-versioning)) 버전 관리가 저장 비용을 얼마나 늘리는지는 [15장 답변 13번](../Ch15/answers.md#13-버전-관리는-저장-비용을-얼마나-늘리나요-실제-서비스는-이력을-얼마나-보관하나요)에 있어요.

**버킷의 세 가지 상태**

| 상태 | PUT 하면 | DELETE 하면 |
|---|---|---|
| **꺼짐 (unversioned, 기본값)** | 덮어써요. 버전 ID는 `null` | 진짜 지워요 |
| **켜짐 (Enabled)** | 새 버전 ID로 **새 버전 추가**. 이전 버전은 "현재가 아닌(noncurrent) 버전"이 돼요 | 삭제 마커 추가 |
| **일시 중지 (Suspended)** | 버전 ID `null`로 저장해요. **기존 `null` 버전이 있으면 그것만 덮어쓰고**, 다른 버전들은 그대로 둬요 | 버전 ID가 `null`인 삭제 마커를 추가해요 (기존 `null` 버전은 사라져요) |

- **한 번 켜면 "꺼짐"으로 돌아갈 수 없어요.** 일시 중지만 할 수 있어요.
- 켜기 전에 있던 객체는 그대로 **버전 ID `null`**로 남아요. 그래서 버전 목록에 `null`과 실제 ID가 섞여 있을 수 있어요.
- 버전 ID는 S3가 만드는 불투명한 문자열(최대 1,024바이트)이에요. 사용자가 정할 수 없어요.
- **버전마다 객체 전체를 저장해요. 차이(diff)가 아니에요.** 1GB 파일을 세 번 고치면 3GB 요금이 나와요.
- 버전 관리를 **처음 켠 직후 15분 정도**는 쓰기를 미루라고 권해요. 설정이 퍼지는 동안 `404 NoSuchKey`가 간헐적으로 날 수 있어요(4번의 "버킷 설정은 최종적 일관성").

**오래된 버전 정리: 수명 주기 규칙**

| 규칙 | 하는 일 |
|---|---|
| `NoncurrentVersionExpiration` | 현재가 아닌 버전을 N일 뒤 **영구 삭제**. `NewerNoncurrentVersions`(1~100)로 "최근 몇 개는 남기기"를 함께 걸 수 있어요 |
| `NoncurrentVersionTransition` | 현재가 아닌 버전을 더 싼 저장 등급으로 옮겨요 |
| `ExpiredObjectDeleteMarker` | 이전 버전이 모두 지워지고 **삭제 마커만 남은** 객체의 마커를 치워요 |

삭제 마커만 남은 키가 쌓이면 버전 목록 조회 결과를 계속 차지해요. 그래서 위 세 규칙을 함께 거는 게 보통이에요.

**MFA 삭제:** 켜 두면 **버전 영구 삭제**와 **버전 관리 상태 변경**에 MFA 기기 코드가 추가로 필요해요. 자격 증명이 털려도 이력을 지우기 어렵게 만드는 장치예요. 14번의 Object Lock이 더 강한 버전이에요.

**원서 설계에 매핑하면**
- `null` 버전은 "버전 관리 꺼짐/일시 중지 상태에서 쓴, 덮어쓸 수 있는 특별한 버전 하나"예요. object 테이블에서는 `object_version = NULL`인 행 하나로 두고, 일시 중지 상태의 PUT은 **그 행만 교체**하면 돼요.
- "현재 버전 조회"는 `(bucket, key)`의 버전 중 가장 최신(TIMEUUID 순)을 고르는 거예요. 그 버전이 삭제 마커면 404예요.
- 교체되거나 영구 삭제된 버전의 데이터는 GC 대상이에요(→ 10번).

(출처: [Amazon S3: S3 버전 관리 동작 방식](https://docs.aws.amazon.com/AmazonS3/latest/userguide/versioning-workflows.html), [Amazon S3: 버전 관리](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html), [Amazon S3: 일시 중지된 버킷에 객체 추가](https://docs.aws.amazon.com/AmazonS3/latest/userguide/AddingObjectstoVersionSuspendedBuckets.html), [Amazon S3: 수명 주기 규칙 요소](https://docs.aws.amazon.com/AmazonS3/latest/userguide/intro-lifecycle-rules.html), [Amazon S3: MFA 삭제](https://docs.aws.amazon.com/AmazonS3/latest/userguide/MultiFactorAuthenticationDelete.html))

---

## 14. Object Lock(WORM)은 무엇이고, 버전 관리·삭제 마커와 어떻게 함께 동작하나요?

notes에는 없는 내용이에요. 원서의 "객체는 불변"은 "내용을 고칠 수 없다"는 뜻이지 "지울 수 없다"는 뜻은 아니에요. **WORM(Write Once Read Many)**은 정해진 기간 동안 **지우는 것과 덮어쓰는 것도 막는** 기능이에요. 금융 기록 보관 규제나 랜섬웨어 대비에 써요.

**구성요소**

| 요소 | 설명 |
|---|---|
| **보존 기간 (retention period)** | "이 날짜까지 잠금(retain-until-date)". 객체 버전마다 따로 걸거나, 버킷 기본값(일·년 단위)으로 자동 적용해요. **늘릴 수는 있지만 줄일 수는 없어요** |
| **법적 보존 (legal hold)** | 기한 없는 잠금이에요. 해제할 때까지 유지돼요. 보존 기간과 **독립적**이라서 둘 다 걸려 있으면 둘 다 풀려야 지울 수 있어요 |
| **가변 보존 (variable retention)** | 현재 문서에 있는 방식이에요. 이벤트 홀드를 켜 두면 잠금 만료일이 계속 미뤄지고, 홀드를 해제한 시각 + 기간으로 만료일이 정해져요. "계약 종료 후 N년 보관"처럼 시작 시점을 미리 모를 때 써요 |

**두 가지 모드**

| | 거버넌스 (Governance) | 컴플라이언스 (Compliance) |
|---|---|---|
| 지우거나 설정 바꾸기 | `s3:BypassGovernanceRetention` 권한 + `x-amz-bypass-governance-retention:true` 헤더가 있으면 가능 | **루트 사용자도 불가능.** 모드 변경·기간 단축도 불가능 |
| 기한 전에 없애는 방법 | 특수 권한 | 문서상 **AWS 계정 자체를 삭제하는 것**뿐이에요 |
| 용도 | 실수 방지, 컴플라이언스 설정을 미리 시험해 보기 | 규제 요구(감사 기관이 SEC 17a-4 등에 대해 평가함) |

**버전 관리·삭제 마커와의 관계**
- Object Lock은 **버전 관리가 켜진 버킷에서만** 동작해요. 잠금은 **객체 버전 단위**로 그 버전의 메타데이터에 저장돼요.
- 잠긴 키에 새로 PUT하면 **새 버전이 생길 뿐**이고, 잠긴 옛 버전은 그대로 보호돼요.
- **버전 ID 없는 일반 DELETE는 성공해요(200).** 삭제 마커가 추가돼서 GET은 404가 되지만 데이터는 남아 있어요.
- **버전 ID를 지정한 영구 DELETE는 `403 Access Denied`**예요.
- 그래서 "잠갔는데 지워졌어요"라는 오해가 자주 생겨요. 실제로는 삭제 마커가 덮였을 뿐이고, 마커를 지우면 다시 보여요.
- 디렉터리 버킷(Express One Zone)은 버전 관리도 Object Lock도 지원하지 않아요(→ 15번).

**원서 설계에서 구현하려면**
- object 테이블의 버전 행에 `retain_until`, `lock_mode`, `legal_hold` 컬럼을 추가해요.
- 영구 삭제 API와 **GC**(→ 10번) 둘 다 이 값을 확인해야 해요. 특히 GC가 잠긴 버전의 데이터를 지우면 규제 위반이에요.
- 컴플라이언스 모드에서는 관리자 API에도 "우회" 경로가 없어야 해요. 권한 검사(IAM)만으로는 부족하고, 메타데이터 저장소 쓰기 경로 자체에서 막아야 해요.

(출처: [Amazon S3: Object Lock](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-lock.html), [Amazon S3: Object Lock 고려 사항](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-lock-managing.html))

---

## 15. S3 Express One Zone과 디렉터리 버킷은 일반 버킷과 무엇이 다른가요?

notes에는 없는 내용이에요. 원서가 객체 저장소를 "성능을 희생하는 대신 내구성·규모·비용을 얻는" 저장소로 소개했는데(→ [notes.md 「들어가며」](notes.md#들어가며-introduction)), Express One Zone은 그 트레이드오프를 **반대쪽으로** 조정한 상품이에요. 2023년 11월에 나왔어요.

**무엇을 바꿨나**

| | 일반 버킷 (S3 Standard) | 디렉터리 버킷 (Express One Zone) |
|---|---|---|
| 저장 위치 | 최소 **AZ 3곳** | **AZ 1곳** (사용자가 고름, 컴퓨팅과 같은 AZ에 두는 걸 권장) |
| 지연 시간 | 작은 객체 대략 100~200ms (성능 문서) | **한 자릿수 ms**, 최대 10배 빠르다고 해요 |
| 요청 요금 | 기준 | Standard보다 **80% 낮다**고 해요 (출시 때는 50%였고 이후 인하) |
| 설계 가용성 | 99.99% | 99.95% |
| 설계 내구성 | 11 nines | 11 nines로 적혀 있지만, **AZ가 사라지면 데이터를 잃어요** (→ 1번) |
| 네임스페이스 | 평평함 (`/`는 보통 문자) | **계층형**: `/`가 진짜 디렉터리 경계예요. `dir1/dir2/file.txt`를 올리면 디렉터리가 생기고, 비면 자동으로 지워져요 |
| 목록 조회 | **사전순** | **정렬 안 함**. prefix는 `/`로 끝나야 하고 구분자는 `/`만 돼요 |
| 인증 | 요청마다 SigV4 | `CreateSession`으로 **5분짜리 세션 자격 증명**을 받아 써요. SDK가 자동으로 갱신해요 |
| ETag | 단일 PUT이면 대개 MD5 | **무작위 문자열** (MD5 아님) |
| 처리량 | 접두어당 한도 (→ 8번) | **버킷당** 기본 읽기 20만 TPS, 쓰기 10만 TPS |
| 버킷 이름 | 전역 유일 | `이름--AZ ID--x-s3` 형식 |

**지원하지 않는 기능 (일부):** 버전 관리, Object Lock, MFA 삭제, 복제, 수명 주기 **전환**, 객체 태그, 이벤트 알림, MD5 체크섬, 서버 액세스 로그 등.

**대신 생긴 기능:** 기존 객체 끝에 **데이터 이어 붙이기**(2024년 11월), 데이터 이동 없는 **원자적 이름 바꾸기 `RenameObject`**(2025년 6월). 이름 바꾸기는 Express One Zone만 지원해요.

**설계 관점에서 배울 점**
- **지연 시간의 상당 부분은 "여러 AZ에 동기 복제"와 "요청마다 인증"에서 나와요.** 복제를 AZ 하나 안으로 줄이고 세션 인증으로 바꾸니 지연이 크게 줄었어요. 원서의 "모든 복제본 저장 후 응답" 비용이 얼마나 큰지 보여 주는 사례예요(→ [notes.md 「데이터 저장 흐름」](notes.md#데이터-저장-흐름-data-persistence-flow)).
- **계층형 네임스페이스**는 "디렉터리 하나의 목록, 이름 바꾸기"를 싸게 만들어요. 대신 전체 키를 사전순으로 정렬해 돌려주는 기능을 포기했어요. 6·7번의 "평평한 키 + 정렬 인덱스" 방식과 반대 선택이에요.
- 쓰임새: ML 학습 데이터, 분석 작업의 중간 결과, 동영상 편집처럼 **작은 요청이 많고 지연에 민감한** 작업이에요. 원본 보관은 여전히 다중 AZ 등급에 둬요.

(출처: [Amazon S3: S3 Express One Zone](https://docs.aws.amazon.com/AmazonS3/latest/userguide/directory-bucket-high-performance.html), [Amazon S3: 디렉터리 버킷의 차이점](https://docs.aws.amazon.com/AmazonS3/latest/userguide/s3-express-differences.html), [Amazon S3: 디렉터리 버킷 다루기](https://docs.aws.amazon.com/AmazonS3/latest/userguide/directory-buckets-overview.html), [AWS 발표 2023-11 (출시)](https://aws.amazon.com/about-aws/whats-new/2023/11/amazon-s3-express-one-zone-storage-class/), [AWS 발표 2024-11 (이어 붙이기)](https://aws.amazon.com/about-aws/whats-new/2024/11/amazon-s3-express-one-zone-append-data-object/), [AWS 발표 2025-06 (RenameObject)](https://aws.amazon.com/about-aws/whats-new/2025/06/amazon-s3-express-one-zone-atomic-renaming-objects-api/), [Amazon S3 성능 최적화 문서](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html))

---

## 16. 100PB 요구사항으로 디스크와 서버 수를 계산하면 어떻게 되나요? 병목은 용량인가요, IOPS인가요?

원서의 추정(평균 객체 59.3MB, 사용률 40%로 약 6.8억 개, 메타데이터 0.68TB)과 계산 풀이는 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation)) 원서는 객체 수에서 멈추니, 여기서는 **디스크·서버 수**까지 이어 가요. 비슷한 방식의 추정은 [15장 답변 7번](../Ch15/answers.md#7-개략적-추정을-다시-하면-어떻게-되나요-저장-공간-메타데이터-알림-연결-수까지-계산하면)에도 있어요.

**가정에 대한 주의:** 원서는 100PB를 **전체 용량**으로 보고 그중 40%를 쓴다고 계산해서 6.8억 개가 나왔어요. 아래는 요구사항 그대로 "**1년에 새 데이터 100PB**"로 보고 계산해요. 그래서 객체 수가 16.9억 개예요. 어느 쪽인지 면접에서 먼저 확인하면 좋아요. 20TB HDD, 노드당 디스크 60개, 디스크 랜덤 IOPS 120은 설명을 위한 가정이에요.

```python
PB, TB, MB = 10**15, 10**12, 10**6
YEAR = 365 * 24 * 3600

logical = 100 * PB                       # 1년에 새로 저장하는 데이터 (원서)
avg_obj = (0.2 * 0.5 + 0.6 * 32 + 0.2 * 200) * MB   # 원서의 중앙값 가정 → 59.3MB
objects = logical / avg_obj
disk, disk_iops, disks_per_node = 20 * TB, 120, 60    # 20TB HDD, 랜덤 IOPS ~120, 노드당 60개 (가정)

print(f"객체 수: {objects/1e8:.1f}억 개, 평균 PUT {objects/YEAR:.0f}/s, "
      f"평균 유입 {logical/YEAR/1e9:.2f} GB/s")
reads = objects / YEAR * 19              # 읽기 95% → 쓰기 1번당 읽기 19번
print(f"평균 GET {reads:.0f}/s (읽기 95% 가정)\n")

print(f"{'방식':8s} {'사용률':>5s} {'원시 용량':>9s} {'디스크':>8s} {'노드':>6s} {'디스크 IOPS 합':>12s}")
for name, factor in [("3중 복제", 3.0), ("EC 8+4", 1.5)]:
    for util in (0.4, 0.8):
        raw = logical * factor / util
        n_disk = raw / disk
        print(f"{name:8s} {util:>6.0%} {raw/PB:>8.0f}PB {n_disk:>9,.0f} {n_disk/disks_per_node:>7,.0f} "
              f"{n_disk*disk_iops:>12,.0f}/s")

print(f"\n메타데이터: {objects/1e8:.1f}억 개 × 1KB = {objects*1000/TB:.2f} TB (1년치)")
print(f"디스크 1개 복구 시간(20TB를 100MB/s로 다시 쓰기): {disk/(100*MB)/3600:.0f}시간")
print(f"디스크 37,500개 × AFR 0.81% = 연간 약 {37_500*0.0081:.0f}개 고장 (거의 매일 1개)")
```

실행 결과:
```
객체 수: 16.9억 개, 평균 PUT 53/s, 평균 유입 3.17 GB/s
평균 GET 1016/s (읽기 95% 가정)

방식         사용률     원시 용량      디스크     노드   디스크 IOPS 합
3중 복제       40%      750PB    37,500     625    4,500,000/s
3중 복제       80%      375PB    18,750     312    2,250,000/s
EC 8+4      40%      375PB    18,750     312    2,250,000/s
EC 8+4      80%      188PB     9,375     156    1,125,000/s

메타데이터: 16.9억 개 × 1KB = 1.69 TB (1년치)
디스크 1개 복구 시간(20TB를 100MB/s로 다시 쓰기): 56시간
디스크 37,500개 × AFR 0.81% = 연간 약 304개 고장 (거의 매일 1개)
```

**읽는 법**
- **병목은 용량이에요.** 평균 객체가 59MB로 커서 PUT은 평균 초당 53건, GET은 1,000건 정도예요. 디스크 IOPS 합계는 수백만이라 평균으로는 아주 넉넉해요. 원서가 "병목은 디스크 용량 또는 IOPS"라고 했는데, 이 분포에서는 **용량**이 디스크 수를 정해요.
- 소거 코드(8+4)는 디스크·서버 수를 **절반**으로 줄여요. 사용률을 40%에서 80%로 올리는 것도 같은 효과예요. 실제 운영에서는 고장 난 디스크를 다시 채울 여유 공간과 새 서버를 들여오는 데 걸리는 시간 때문에 100%까지 채우지 않아요. 상한을 얼마로 둘지는 운영 정책이에요.
- **그래도 IOPS를 무시하면 안 되는 이유**
  - **평균이 아니라 피크와 쏠림**이 문제예요. 작은 객체(20%)는 바이트는 적어도 요청 수는 같고, 인기 객체는 특정 디스크에 몰려요.
  - **디스크 용량은 계속 커지는데 IOPS는 그대로**예요. Warfield(2023)는 HDD 랜덤 I/O가 초당 약 120회에서 늘지 않는다고 했어요. 200TB 디스크가 나오면 **2TB당 초당 1회** 수준이 된다고 계산했어요. 디스크가 커질수록 TB당 IOPS는 줄어요. 그래서 S3는 데이터를 수많은 디스크에 흩어 "열(heat)"을 고르게 하는 데 공을 들여요(→ 17번).
  - **복구 트래픽:** 디스크가 3만 7천 개면 1년에 약 300개, 거의 매일 하나씩 고장 나요. 하나를 다시 채우는 데 56시간(100MB/s 가정)이 걸려요. 복구 I/O는 늘 배경에서 돌고 있고, 소거 코드라면 3번처럼 읽는 양이 k배예요.
- **메타데이터는 1년치 1.7TB**라서 데이터(수백 PB)와 규모가 완전히 달라요. notes의 결론("두 저장소의 확장 전략이 달라도 된다")이 그대로 성립해요.

(출처: [Warfield, "Building and operating a pretty big storage system called S3" (2023)](https://www.allthingsdistributed.com/2023/07/building-and-operating-a-pretty-big-storage-system.html), [Backblaze, "Cloud Storage Durability" (AFR 0.81%)](https://www.backblaze.com/blog/cloud-storage-durability/))

---

## 17. 실제 Amazon S3는 내부적으로 어떻게 만들어져 있나요? (규모, ShardStore, 열 관리)

원서 설계 전체는 notes에 있어요. 여기서는 AWS가 **공개한** S3 내부 정보만 모아 원서 설계와 비교해요. 공개되지 않은 부분은 추측하지 않아요.

**규모 (2026년 3월, S3 20주년 AWS 블로그)**
- 객체 **500조 개 이상**, 전 세계 **초당 2억 건 이상** 요청, 데이터 **수백 엑사바이트**, AZ 123곳·리전 39곳.
- 하드디스크가 **수천만 개**예요. 최대 객체 크기는 2006년 5GB에서 지금 50TB가 됐어요.
- 원서의 "1년 100PB"는 S3 전체의 1만분의 1도 안 되는 규모예요.

**원서 구성요소와 비교**

| 원서 구성요소 | 실제 S3에 대해 공개된 내용 |
|---|---|
| API 서비스, IAM, 메타데이터, 데이터 저장소 | S3는 **수백 개의 마이크로서비스**로 이루어져 있어요(Warfield 2023). 객체 메타데이터는 별도 메타데이터 시스템이 맡고, 그 앞에 캐시와 증인(witness)이 있어요(→ 4번) |
| 데이터 노드 + 큰 파일에 이어 붙이기 + object_mapping | 저장 노드 소프트웨어 **ShardStore**. 디스크를 수만 개의 **익스텐트(extent, 연속된 물리 영역)**로 나누고, 익스텐트 안에서는 **순차 쓰기(append)만** 해요. **LSM 트리**가 샤드 ID → 데이터 청크 위치를 매핑하고, 데이터 자체는 트리 밖 익스텐트에 둬서 쓰기 증폭을 줄여요 |
| 쓰레기 수집·정리 | ShardStore의 **청크 회수(reclamation)**: 지운 샤드의 청크가 남은 익스텐트에서 살아 있는 청크를 다른 곳으로 옮긴 뒤 익스텐트를 처음부터 다시 써요. 원서의 compaction과 같은 구조예요 |
| 복제·소거 코드 | Reed-Solomon 소거 코드를 쓴다고 밝혔어요. 구체적인 k, m은 비공개예요(→ 3번) |
| 체크섬으로 정확성 검증 | 전체 플릿의 바이트를 계속 검사하는 감사 서비스 + 자동 복구 (→ 12번) |
| 배치 서비스 | 고객 하나의 객체를 **매우 많은 디스크 집합에 흩어** 둬요. 그래서 고객 하나의 순간적인 요청 폭주를 **백만 개가 넘는 디스크**가 나눠 받을 수 있다고 해요(Warfield 2023) |

**열 관리 (heat management):** Warfield는 디스크가 "용량은 커지는데 I/O는 그대로"라서 S3의 핵심 문제가 **어느 디스크에도 요청이 몰리지 않게 하는 것**이라고 설명해요(→ 16번). 수많은 고객의 워크로드를 섞으면 개별 워크로드는 폭주해도 합계는 **매끄럽고 예측 가능**해져요. 규모가 커질수록 오히려 운영이 쉬워지는 지점이에요. 원서의 배치 서비스가 "어느 노드에 둘까"를 정할 때 용량뿐 아니라 **열**도 봐야 한다는 뜻이에요.

**정확성: 가벼운 형식 검증 (SOSP 2021)**
- ShardStore는 **Rust 코드 4만 줄 이상**이에요. 장애 복구 일관성(crash consistency)은 WAL 대신 **soft updates** 방식으로 지켜요.
- 팀은 실제 코드의 약 1% 크기인 **실행 가능한 참조 모델**을 만들고, 속성 기반 테스트로 구현이 모델과 같은지 **커밋마다** 확인해요.
- 이 방법으로 장애 복구·동시성 버그를 포함한 **16개 문제를 운영 투입 전에** 막았어요.
- 2026년 블로그에 따르면 지난 8년 동안 요청 경로의 성능 핵심 코드를 Rust로 다시 써 왔고, blob 이동과 디스크 저장 계층은 이미 바꿨어요.

**정리:** 원서 설계(메타데이터/데이터 분리, append-only 파일, 위치 매핑, 정리, 소거 코드, 체크섬)는 실제 S3의 공개된 구조와 큰 틀이 같아요. 실제와 크게 다른 점은 세 가지예요. ① 인덱스로 RDB 대신 **LSM 트리**를 썼고(→ 9번), ② 규모 때문에 **열 분산과 연관 고장**이 핵심 문제가 됐고, ③ 정확성을 테스트만이 아니라 **형식 검증**으로 지켜요.

(출처: [AWS 블로그, "Twenty years of Amazon S3 and building what's next" (2026)](https://aws.amazon.com/blogs/aws/twenty-years-of-amazon-s3-and-building-whats-next/), [Warfield, "Building and operating a pretty big storage system called S3" (2023)](https://www.allthingsdistributed.com/2023/07/building-and-operating-a-pretty-big-storage-system.html), [Bornholt 외, "Using Lightweight Formal Methods to Validate a Key-Value Storage Node in Amazon S3" (SOSP 2021)](https://www.cs.utexas.edu/~bornholt/papers/shardstore-sosp21.pdf), [Amazon Science: ShardStore 논문 소개](https://www.amazon.science/publications/using-lightweight-formal-methods-to-validate-a-key-value-storage-node-in-amazon-s3), [Vogels (2021)](https://www.allthingsdistributed.com/2021/04/s3-strong-consistency.html))
