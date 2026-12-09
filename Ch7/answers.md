# Chapter 7 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · B-트리와 LSM 트리: [6장 답변 16번](../Ch6/answers.md#16-lsm-트리와-b-트리는-어떻게-다르고-언제-무엇을-쓰나요)

---

## 1. 스노플레이크의 비트 수는 어떻게 계산하나요? 수명, 서버 수, 처리량의 한계는 어디인가요?

각 절의 비트 수, 41비트 ≈ 69년, 밀리초당 4,096개 계산은 notes에 있어요. (→ [notes.md 2.4](notes.md#24-트위터-스노플레이크-twitter-snowflake))

여기서는 **공식 하나로 일반화**하고, 다른 회사들이 비트를 어떻게 나눴는지 같이 계산해 봐요.

**공식** (t = 시간 비트, u = 시간 단위, n = 노드 비트, s = 시퀀스 비트)

| 한계 | 공식 | 트위터 (41/1ms/10/12) |
|---|---|---|
| 수명 | 2^t × u | 2⁴¹ ms ≈ **69.7년** |
| 동시에 돌 수 있는 생성기 수 | 2^n | 2¹⁰ = **1,024대** (데이터센터 32 × 서버 32) |
| 생성기 한 대의 최대 처리량 | 2^s ÷ u | 4,096개/ms = **초당 약 409만 개** |
| 전체 최대 처리량 | 2^(n+s) ÷ u | 약 **42억 개/초** |

비트는 63개(부호 비트 제외)로 **고정**이라 한쪽을 늘리면 다른 쪽이 줄어요. 이게 notes의 "절 길이 조정"이에요. (→ [notes.md 「2. 절 길이 조정」](notes.md#2-절-길이-조정-section-length-tuning))

```python
layouts = {
    # 이름: (시간 비트, 시간 단위(ms), 노드 비트, 시퀀스 비트)
    "Twitter Snowflake": (41, 1, 10, 12),
    "Discord":           (42, 1, 10, 12),
    "Instagram":         (41, 1, 13, 10),
    "Sonyflake":         (39, 10, 16, 8),
    "Baidu uid-gen":     (28, 1000, 22, 13),
}
YEAR_MS = 365.25 * 24 * 3600 * 1000

print(f"{'layout':<18}{'years':>9}{'nodes':>10}{'ids/sec/node':>16}")
for name, (t, unit, node, seq) in layouts.items():
    years = (2**t) * unit / YEAR_MS
    per_sec = (2**seq) * (1000 / unit)
    print(f"{name:<18}{years:>9.1f}{2**node:>10,}{per_sec:>16,.0f}")

# 트위터 epoch 기준 41비트가 끝나는 시점
import datetime as dt
twepoch = 1288834974657
end = dt.datetime.fromtimestamp((twepoch + 2**41 - 1) / 1000, dt.timezone.utc)
print("Twitter 41비트 소진 시점:", end.strftime("%Y-%m-%d %H:%M UTC"))
```

실행 결과:
```
layout                years     nodes    ids/sec/node
Twitter Snowflake      69.7     1,024       4,096,000
Discord               139.4     1,024       4,096,000
Instagram              69.7     8,192       1,024,000
Sonyflake             174.2    65,536          25,600
Baidu uid-gen           8.5 4,194,304           8,192
Twitter 41비트 소진 시점: 2080-07-10 17:30 UTC
```

**읽는 법**
- **소니(Sonyflake)**는 시간 단위를 **10ms**로 늘려서 수명을 174년으로 늘리고, 대신 한 대당 처리량은 초당 2만 5,600개로 줄였어요. 노드 비트가 16개라 **IP 주소 하위 16비트**를 그대로 서버 ID로 쓸 수 있어요. 처리량은 작은 대신 서버가 많은 환경에 맞춘 설계예요.
- **바이두(uid-generator)**는 시간을 **초** 단위 28비트로 줄이고 워커 비트를 22개로 크게 잡았어요. 서버가 **재시작할 때마다 새 워커 ID를 받기** 때문이에요(→ 4번). 계산하면 수명이 약 8.5년이에요(README는 약 8.7년으로 적어요). 그래서 README도 용도에 맞게 비트를 바꿔 쓰라고 안내해요.
- **디스코드**는 부호 비트를 쓰지 않고 64비트를 다 써서 시간 비트가 42개예요.
- **epoch을 서비스 시작 시점으로** 잡는 이유도 이 표로 보여요. 수명은 epoch부터 세니까, epoch을 1970년으로 잡으면 41비트 중 이미 반 이상을 쓴 상태로 시작해요.

**부호 비트는 왜 남겨 두나요?** Java의 `long`, PostgreSQL의 `bigint`, MySQL의 `BIGINT`(SIGNED)처럼 **부호 있는 64비트 정수**가 기본인 환경이 많아요. 최상위 비트가 1이면 **음수**가 되어 정렬이 깨져요. 0으로 두면 어디서든 양수로 안전하게 다룰 수 있어요.

(출처: [twitter-archive/snowflake README](https://github.com/twitter-archive/snowflake/tree/snowflake-2010), [Discord API 문서 「Snowflakes」](https://docs.discord.com/developers/reference), [sony/sonyflake](https://github.com/sony/sonyflake), [baidu/uid-generator](https://github.com/baidu/uid-generator), [Instagram, "Sharding & IDs at Instagram" (보관본)](https://web.archive.org/web/20231226180337/https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c))

---

## 2. 스노플레이크 생성기를 직접 구현하면 어떻게 되나요? 같은 밀리초에 일련번호를 다 쓰거나 시계가 뒤로 가면 어떻게 처리하나요?

트위터 원본 구현이 "시계 역행 시 거부, 일련번호 소진 시 다음 밀리초까지 대기"를 한다는 점은 notes에 있어요. (→ [notes.md 「1. 시계 동기화」](notes.md#1-시계-동기화-clock-synchronization))

아래는 그 로직을 그대로 옮기고, **짧은 역행(5ms 이하)은 기다려 주는** 정책을 더한 버전이에요(5ms 기준은 메이퇀 Leaf에서 가져왔어요, → 3번).

```python
import threading, time

class ClockMovedBackwards(Exception):
    pass

class Snowflake:
    EPOCH = 1288834974657          # 트위터 epoch (ms)
    DC_BITS, WORKER_BITS, SEQ_BITS = 5, 5, 12
    MAX_SEQ = (1 << SEQ_BITS) - 1  # 4095
    MAX_BACKWARD_WAIT_MS = 5       # 이 정도까지는 기다려 주고, 넘으면 거부

    def __init__(self, dc_id, worker_id, clock=lambda: time.time_ns() // 1_000_000):
        assert 0 <= dc_id < 32 and 0 <= worker_id < 32
        self.dc_id, self.worker_id, self.clock = dc_id, worker_id, clock
        self.last_ts, self.seq = -1, 0
        self.lock = threading.Lock()

    def _wait_until_after(self, ts):
        now = self.clock()
        while now <= ts:
            time.sleep(0.0001)
            now = self.clock()
        return now

    def next_id(self):
        with self.lock:
            now = self.clock()
            if now < self.last_ts:                       # ① 시계가 뒤로 감
                gap = self.last_ts - now
                if gap > self.MAX_BACKWARD_WAIT_MS:
                    raise ClockMovedBackwards(f"clock moved back {gap} ms")
                now = self._wait_until_after(self.last_ts - 1)  # 짧으면 따라잡을 때까지 대기
            if now == self.last_ts:                      # ② 같은 밀리초
                self.seq = (self.seq + 1) & self.MAX_SEQ
                if self.seq == 0:                        # 4096개 소진 → 다음 ms까지 대기
                    now = self._wait_until_after(self.last_ts)
            else:
                self.seq = 0
            self.last_ts = now
            return ((now - self.EPOCH) << 22) | (self.dc_id << 17) \
                   | (self.worker_id << 12) | self.seq

    @classmethod
    def decode(cls, id_):
        return {"ts_ms": (id_ >> 22) + cls.EPOCH, "dc": (id_ >> 17) & 31,
                "worker": (id_ >> 12) & 31, "seq": id_ & 4095}

# --- 가짜 시계로 동작 확인 ---
fake = [1586451091225]
gen = Snowflake(dc_id=10, worker_id=12, clock=lambda: fake[0])

first = gen.next_id()
print(first, Snowflake.decode(first))       # notes.md 그림의 예시와 같은 값

ids = [gen.next_id() for _ in range(4095)]  # 같은 ms에 4095개 더 → seq 4095까지
print("마지막 seq:", Snowflake.decode(ids[-1])["seq"])

def tick():                                 # 다음 호출은 대기해야 하니 1ms 뒤 시계를 진행
    time.sleep(0.01); fake[0] += 1
threading.Thread(target=tick).start()
nxt = gen.next_id()                         # 4097번째 → 다음 ms로 넘어가 seq 0
print("4097번째:", Snowflake.decode(nxt))

fake[0] -= 100                              # 시계가 100ms 뒤로 감
try:
    gen.next_id()
except ClockMovedBackwards as e:
    print("거부:", e)

# --- 실제 시계로 여러 스레드에서 중복 확인 ---
real = Snowflake(dc_id=1, worker_id=1)
out = []
def work():
    out.extend(real.next_id() for _ in range(50_000))
ts = [threading.Thread(target=work) for _ in range(4)]
[t.start() for t in ts]; [t.join() for t in ts]
print("생성:", len(out), "중복 없음:", len(set(out)) == len(out))
```

실행 결과:
```
1248292468186988544 {'ts_ms': 1586451091225, 'dc': 10, 'worker': 12, 'seq': 0}
마지막 seq: 4095
4097번째: {'ts_ms': 1586451091226, 'dc': 10, 'worker': 12, 'seq': 0}
거부: clock moved back 100 ms
생성: 200000 중복 없음: True
```

**읽는 법**
- 첫 줄은 notes 그림의 예시(2020-04-09 16:51:31.225 UTC, 데이터센터 10, 서버 12, 일련번호 0)를 그대로 만든 ID예요. `decode`로 거꾸로 풀면 같은 값이 나와요.
- 같은 밀리초에 4,096개를 다 쓰면 **4,097번째 호출은 시계가 다음 밀리초로 넘어갈 때까지 기다렸다가** 일련번호 0으로 발급해요. 원본의 `tilNextMillis`와 같아요.
- 시계가 100ms 뒤로 가면 **발급을 거부**해요. 기다리면 언젠가 풀리지만, 100ms 동안 요청을 붙잡고 있는 것보다 에러를 내고 다른 생성기로 넘기는 편이 나을 때가 많아요.

**구현할 때 놓치기 쉬운 점**
- **`last_ts`와 `seq`는 반드시 한 락(또는 원자 연산) 안에서** 읽고 써야 해요. 락이 없으면 두 스레드가 같은 (ms, seq)를 받을 수 있어요.
- **같은 워커 ID로 프로세스를 두 개 띄우면** 락이 있어도 소용없어요. 프로세스끼리는 `last_ts`를 공유하지 않으니까요. 워커 ID 유일성은 코드 밖에서 보장해야 해요. (→ 4번)
- **트래픽이 적으면 일련번호가 거의 항상 0이에요.** ID를 `id % 샤드 수`로 샤딩하면 한쪽에 몰릴 수 있어요. 이럴 땐 밀리초가 바뀔 때 일련번호를 0 대신 작은 난수에서 시작하거나, 샤딩 키로 ID 대신 다른 값을 쓰는 방법이 있어요.
- 재시작 직후에는 `last_ts`가 메모리에서 사라져요. 재시작 사이에 시계가 뒤로 갔다면 이 코드로는 못 잡아요. 트위터 원본은 **시작할 때 다른 생성기들과 시계를 비교**해서 이 경우를 막았어요. (→ 3번)

(출처: [twitter-archive/snowflake `IdWorker.scala`](https://github.com/twitter-archive/snowflake/blob/snowflake-2010/src/main/scala/com/twitter/service/snowflake/IdWorker.scala))

---

## 3. 서버 시계는 왜 뒤로 가나요? NTP와 윤초는 어떤 영향을 주고, 어떻게 대비하나요?

notes는 "NTP로 시계 차이를 줄인다", "시계가 뒤로 가면 원본은 거부한다"까지 다뤄요. (→ [notes.md 「1. 시계 동기화」](notes.md#1-시계-동기화-clock-synchronization)) 여기서는 **NTP가 오히려 시계를 뒤로 돌리는 경우**와 대응책을 정리해요.

**시계가 뒤로 가는 주요 원인**

| 원인 | 설명 |
|---|---|
| **NTP 스텝(step)** | ntpd는 오차가 **128ms 미만이면 천천히 맞추고(slew)**, **넘으면 시계를 한 번에 옮겨요(step).** 시계가 빨랐다면 이때 뒤로 점프해요. |
| **윤초(leap second)** | UTC에 1초를 끼워 넣을 때 OS에 따라 23:59:59를 **두 번 반복**하는 식으로 처리돼서 시계가 1초 뒤로 간 것처럼 보여요. |
| **사람/스크립트의 수동 변경** | `date` 명령, 잘못된 설정의 동기화 데몬 등 |
| **VM 일시 정지·이동, 서버 교체** | 재개 직후 시계를 한 번에 맞추거나, 같은 워커 ID를 시계가 늦은 새 서버가 이어받는 경우 |

**실제 사고: Cloudflare DNS (2017-01-01).** 윤초 때 시계가 뒤로 가면서, Go의 `time.Now()` 두 값을 뺀 응답 시간이 **음수**가 됐어요. 이 값이 `rand.Int63n()`에 들어가 패닉이 났고, 일부 DNS 조회가 실패했어요(최대 약 0.2%). 원인은 "시간은 뒤로 가지 않는다"는 가정이었어요. ID 생성기에서는 패닉 대신 **중복 ID**라는 더 조용한 사고가 나요.

**NTP의 slew 방식도 공짜는 아니에요.** ntpd 문서에 따르면 보통 유닉스 커널은 **초당 0.5ms**까지만 조정할 수 있어서, 1초를 맞추는 데 **2,000초**가 걸려요. 그 동안 시계는 뒤로 가지 않지만 **실제보다 틀린 시각**을 가리켜요.

**대응책**

| 단계 | 방법 | 예시 |
|---|---|---|
| **예방** | NTP를 **slew 전용**으로 돌려 스텝을 막아요 | ntpd `-x` 옵션 (스텝 기준을 600초로 올림). 트위터 README도 "NTP가 시계를 뒤로 옮기지 않는 모드로 돌리라"고 권해요 |
| **예방** | 윤초를 하루에 걸쳐 **번지게(smear)** 해요 | 구글은 정오~정오 **24시간 동안** 1초를 선형으로 나눠 넣어요(1초가 약 11.6μs씩 길어짐) |
| **시작 시 검사** | 다른 생성기들과 시계를 비교해 많이 다르면 **시작을 거부**해요 | 트위터 원본: ZooKeeper에 등록된 다른 노드 시각의 평균과 **10초 넘게** 다르면 시작 실패 |
| **시작 시 검사** | 지난번 실행의 마지막 시각을 **어딘가 저장**해 두고 비교해요 | 메이퇀 Leaf: 자기 ZooKeeper 노드에 **3초마다** 시각을 기록하고, 재시작 때 그보다 시계가 이르면 시작 실패 |
| **실행 중** | 짧은 역행은 **기다리고**, 긴 역행은 **거부** | Leaf: **5ms 이하**면 그 두 배만큼 기다렸다 재확인, 그래도 늦거나 5ms 초과면 예외 (→ 2번 코드) |
| **실행 중** | 역행을 **다른 워커 ID로 우회** | 워커 ID를 여분으로 확보해 두고, 시계가 뒤로 가면 다른 ID로 바꿔서 계속 발급하는 변형도 있어요 |

**"단조 시계(monotonic clock)를 쓰면 되지 않나요?"** 단조 시계(`time.monotonic()`, `CLOCK_MONOTONIC`)는 뒤로 가지 않지만 **기준점이 부팅 시각**이라 서버마다 다르고 재부팅하면 초기화돼요. ID에 넣을 "벽시계 시각"으로는 쓸 수 없어요. 대신 **시작할 때 벽시계를 한 번 읽고, 그 뒤 경과 시간은 단조 시계로 더하는** 방식은 실행 중 역행을 막아 줘요. 그래도 재시작 시점의 역행은 위의 "시작 시 검사"로 따로 막아야 해요.

(출처: [ntpd 문서](https://www.ntp.org/documentation/4.2.8-series/ntpd/), [Cloudflare, "How and why the leap second affected Cloudflare DNS"](https://blog.cloudflare.com/how-and-why-the-leap-second-affected-cloudflare-dns/), [Google 「Leap Smear」](https://developers.google.com/time/smear), [twitter-archive/snowflake README](https://github.com/twitter-archive/snowflake/tree/snowflake-2010), [`SnowflakeServer.scala`](https://github.com/twitter-archive/snowflake/blob/snowflake-2010/src/main/scala/com/twitter/service/snowflake/SnowflakeServer.scala), [메이퇀 Leaf 소개 글 (중국어)](https://tech.meituan.com/2017/04/21/mt-leaf.html))

---

## 4. 데이터센터 ID와 서버 ID(워커 ID)는 누가 어떻게 배정하나요? 서버가 자동으로 늘고 줄면 어떻게 하나요?

notes의 ⚠️ 검토에서 "SPOF가 없으려면 (데이터센터 ID, 서버 ID) 조합이 절대 겹치지 않아야 하고, 그 배정은 별도로 관리해야 한다"고 짚었어요. (→ [notes.md 2.4](notes.md#24-트위터-스노플레이크-twitter-snowflake)) 실제 방법은 다음과 같아요.

| 방법 | 동작 | 장점 | 단점 |
|---|---|---|---|
| **설정 파일·환경 변수** | 배포할 때 서버마다 번호를 적어 줘요 | 단순, 외부 의존 없음 | 사람이 실수하면 **같은 번호 두 대** → 조용히 ID 중복. 자동 확장과 안 맞아요 |
| **ZooKeeper 임시(ephemeral) 노드** | `/workers/7` 같은 노드를 만들어 **선점**해요. 이미 있으면 실패 | 중복을 원천 차단. 프로세스가 죽으면 세션 종료 후 노드가 사라져 번호가 반납돼요 | 세션이 끊긴 뒤 같은 번호를 남이 가져가면, 아직 살아 있던 옛 프로세스와 겹칠 수 있어요 |
| **ZooKeeper 영구 순차(persistent sequential) 노드** | 서버(IP:포트)마다 순차 번호를 한 번 받아 **영구 보관**, 로컬 파일에도 캐시 | 재시작해도 같은 번호. ZooKeeper가 잠깐 죽어도 로컬 캐시로 시작 가능 | 서버가 사라져도 번호가 반납되지 않아 **번호가 점점 소진**돼요 |
| **DB 테이블에서 매번 새로 발급** | 시작할 때마다 `WORKER_NODE` 테이블에 행을 넣고 그 auto_increment 값을 워커 ID로 써요 | 재시작 사이의 시계 역행 문제도 함께 피해요(매번 다른 워커 ID라서) | 재시작마다 번호를 쓰니 **워커 비트를 크게** 잡아야 해요 (바이두: 22비트) |
| **환경이 주는 고유 번호** | 쿠버네티스 StatefulSet의 순번(0, 1, 2 …), IP 주소 하위 비트(소니) | 별도 코디네이션 서비스가 필요 없어요 | 쿠버네티스 클러스터 여러 개나 IP 대역이 겹치면 다시 충돌 가능 |

**실제 사례**
- **트위터 원본:** 설정된 워커 ID로 ZooKeeper에 **임시 노드**를 만들어 선점해요. 노드가 이미 있으면 "지난번 실행의 노드일 수 있다"며 1초씩 두 번 재시도하고, 그래도 있으면 시작을 포기해요. 그리고 다른 생성기들과 워커 ID·데이터센터 ID·시각을 RPC로 대조해요.
- **메이퇀 Leaf-snowflake:** **영구 순차 노드** + 로컬 파일 캐시로 ZooKeeper를 "약한 의존성"으로 만들었어요.
- **바이두 uid-generator:** 재시작마다 DB에서 새 워커 ID를 받아요. 그래서 워커 비트가 22개예요. (→ 1번)

**핵심:** 생성 자체는 서버마다 독립이지만, **"번호가 겹치지 않게 나눠 주는 일"은 어디선가 한 번은 조율해야** 해요. 다만 그 조율은 **시작할 때 한 번**이라, 매 요청마다 조율이 필요한 티켓 서버보다 부담이 훨씬 작아요.

(출처: [`SnowflakeServer.scala`](https://github.com/twitter-archive/snowflake/blob/snowflake-2010/src/main/scala/com/twitter/service/snowflake/SnowflakeServer.scala), [메이퇀 Leaf 소개 글](https://tech.meituan.com/2017/04/21/mt-leaf.html), [baidu/uid-generator](https://github.com/baidu/uid-generator), [sony/sonyflake](https://github.com/sony/sonyflake), [Kubernetes 문서 「StatefulSets」](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/))

---

## 5. 스노플레이크의 "시간순 정렬"은 정확히 어디까지 보장되나요?

notes에는 "타임스탬프가 맨 앞이라 ID 크기 순 = 시간 순"이라고 정리돼 있어요. (→ [notes.md 「핵심 정리」](notes.md#핵심-정리)) 엄밀히는 **"대략(roughly) 시간순"**이에요.

**트위터 README의 원래 약속:** ID는 **k-정렬(k-sorted)** 되어 있고, 오차 범위는 "**1초를 약속하지만, 목표는 수십 ms**"라고 적었어요. k-정렬이란 "각 원소가 제자리에서 최대 k만큼만 벗어나 있다"는 뜻이에요. 완전히 정렬된 건 0-정렬이에요.

**보장되는 것과 안 되는 것**

| 경우 | 순서 보장? | 이유 |
|---|---|---|
| **같은 생성기**가 만든 두 ID | **O** (시계가 뒤로 안 가면) | 시간이 같으면 일련번호가 커지고, 시간이 지나면 타임스탬프가 커져요 |
| **다른 생성기**가 **같은 밀리초**에 만든 두 ID | **X** | 순서는 데이터센터/서버 ID 비트로 정해질 뿐, 실제 발생 순서와 무관해요 |
| **다른 생성기**가 **시계 오차보다 짧은 간격**으로 만든 두 ID | **X** | 서버 A 시계가 5ms 빠르면, 서버 B가 3ms 뒤에 만든 ID가 더 작을 수 있어요 |
| 시계 오차보다 **충분히 떨어진** 두 ID | **O** | 이 간격이 README가 말한 "1초" 같은 경계예요 |

**실무에서 생기는 함정: "이 ID 이후 것 주세요" 페이지네이션.** 트위터 README도 "이 ID 이후"로 조회하는 API(`since_id`) 때문에 정렬이 필요하다고 했어요. 그런데 클라이언트가 가장 큰 ID 1000을 받아 간 **직후에**, 시계가 조금 늦은 다른 서버가 ID 998을 발급하면 그 글은 **다음 조회에서 영영 빠져요.**
- 대응 1: "최근 몇 초"는 겹쳐서 다시 읽고 중복을 걸러요 (`since_id - 오차 범위`).
- 대응 2: 저장 시점 기준으로 따로 증가하는 **오프셋(예: 로그·스트림의 오프셋)**을 페이지네이션 기준으로 써요.
- ID의 **정확한 순서**가 비즈니스에 중요하면 스노플레이크만으로는 부족해요. (→ 16번)

(출처: [twitter-archive/snowflake README](https://github.com/twitter-archive/snowflake/tree/snowflake-2010), [Wikipedia: K-sorted sequence](https://en.wikipedia.org/wiki/K-sorted_sequence))

---

## 6. 티켓 서버는 실제로 어떻게 구현하나요? SPOF는 어떻게 피하나요?

티켓 서버의 개념과 장단점, Flickr가 2대를 홀짝으로 나눴다는 점은 notes에 있어요. (→ [notes.md 2.3](notes.md#23-티켓-서버-ticket-server))

**Flickr의 실제 구현 (2010)**

```sql
CREATE TABLE `Tickets64` (
  `id` bigint(20) unsigned NOT NULL auto_increment,
  `stub` char(1) NOT NULL default '',
  PRIMARY KEY  (`id`),
  UNIQUE KEY `stub` (`stub`)
) ENGINE=InnoDB

-- 새 ID 받기
REPLACE INTO Tickets64 (stub) VALUES ('a');
SELECT LAST_INSERT_ID();
```

- 테이블에는 **행이 딱 하나**만 있어요. `REPLACE INTO`는 MySQL 확장 문법으로, 같은 유니크 키(`stub='a'`)의 행이 있으면 **지우고 새로 넣어요.** 새로 넣을 때마다 auto_increment가 올라가니, 행 하나로 계속 새 번호를 뽑는 거예요.
- `LAST_INSERT_ID()`는 **연결(세션)마다** 따로 관리돼서, 다른 클라이언트가 동시에 뽑아도 내 값이 섞이지 않아요.
- 용도별(사진, 계정 등)로 이런 테이블을 따로 둘 수 있어요.

**SPOF 대응:** 서버 2대에 `auto-increment-increment = 2`, `offset = 1 / 2`로 홀수·짝수를 나누고, 클라이언트가 **라운드 로빈**으로 번갈아 써요. 한 대가 죽으면 다른 한 대만 쓰면 돼요. 두 서버 사이 **복제는 하지 않아요.** 쓰기량이 많아 복제·잠금이 오히려 성능을 해치기 때문이에요.

**Flickr가 직접 인정한 단점**
- 두 서버의 번호가 **나란히 가지 않아요.** 글 작성 당시 홀수 객체가 짝수보다 "수십만 개 더 많다"고 했어요. 그래서 **전체 시간순 정렬은 깨져요.** (notes의 다중 마스터 복제 단점과 같아요.)
- 저자 스스로 "특별히 우아하지는 않다"고 했어요. 그래도 GUID 대신 이걸 고른 이유는 **GUID는 크고 MySQL 인덱스에 잘 안 맞기 때문**이었어요. (→ 9번)

**그 밖의 단점**
- ID 하나마다 **DB 왕복 1번**이에요. 쓰기 하나에 네트워크 지연과 DB 부하가 추가돼요. 이걸 줄인 게 7번의 **세그먼트 방식**이에요.
- 인스타그램은 티켓 서버를 검토하고 "**결국 쓰기 병목이 될 수 있고**(Flickr는 문제없다고 했지만), **관리할 서버가 늘고**, 여러 대를 쓰면 시간순 정렬을 보장할 수 없다"는 이유로 택하지 않았어요. (→ 13번)

(출처: [Flickr, "Ticket Servers: Distributed Unique Primary Keys on the Cheap"](https://code.flickr.net/2010/02/08/ticket-servers-distributed-unique-primary-keys-on-the-cheap/), [Instagram, "Sharding & IDs at Instagram" (보관본)](https://web.archive.org/web/20231226180337/https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c))

---

## 7. 매번 DB에 묻지 않고 ID를 범위로 미리 받아 오는 방법(세그먼트 방식)은 무엇인가요?

사이트에는 없는 방식이에요. 티켓 서버(→ 6번)의 "ID마다 DB 왕복" 문제를 줄인 변형으로, 중국 메이퇀(美团)의 **Leaf-segment**가 대표적이에요.

**아이디어:** DB에서 ID를 **하나씩** 받지 말고 **1,000개짜리 구간(segment)**을 한 번에 받아서, 그 안에서는 **메모리에서** 숫자를 하나씩 올려 줘요.

```
테이블: biz_tag(업무 구분, PK) | max_id | step | ...

① 서버 A:  UPDATE ... SET max_id = max_id + step WHERE biz_tag = 'order';
           SELECT max_id ...;   → 1000   ⇒ A는 1~1000을 메모리에서 발급
② 서버 B:  같은 쿼리               → 2000   ⇒ B는 1001~2000
③ A가 1000까지 다 쓰면 다시 ①      → 3000   ⇒ A는 2001~3000
```

**이중 버퍼(double buffer):** 구간을 다 쓴 순간 DB에 가면 그 요청이 느려지고, DB가 잠깐 죽으면 발급이 멈춰요. Leaf는 현재 구간을 **10% 쓰면** 백그라운드 스레드가 **다음 구간을 미리** 받아 둬요. 현재 구간이 끝나면 바로 다음 버퍼로 바꿔요.

| | 티켓 서버 | 세그먼트 방식 | 스노플레이크 |
|---|---|---|---|
| ID당 DB 접근 | 1번 | **step분의 1번** | 0번 |
| DB 장애 시 | 즉시 중단 | **버퍼가 남은 동안 계속 발급** | 영향 없음 |
| 시계 의존 | 없음 | **없음** | 있음 (→ 3번) |
| 시간순 정렬 | 한 대면 O | **X** (서버마다 다른 구간을 동시에 씀) | 대략 O |
| 번호 빈틈 | 거의 없음 | 서버가 재시작하면 **남은 구간이 버려져요** | 많음 |
| 발급량 노출 | 있음 | **있음** | 시각만 노출 (→ 12번) |

**성능:** Leaf 글에 따르면 4코어 8GB 서버에서 약 **5만 QPS**, TP999 **1ms**를 냈어요.

**메이퇀이 Leaf-snowflake도 따로 만든 이유:** 세그먼트 방식 ID는 연속 숫자라 **추측하기 쉽고 발급량이 드러나요.** 글은 "경쟁사가 이틀 연속 정오에 주문을 하나씩 넣어 주문번호를 빼면 하루 주문량을 알 수 있다"는 예를 들고, 그래서 **주문번호에는 Leaf-snowflake**를 쓴다고 했어요. (→ 12번)

(출처: [메이퇀 기술 블로그, "Leaf——美团点评分布式ID生成系统" (2017, 중국어)](https://tech.meituan.com/2017/04/21/mt-leaf.html))

---

## 8. UUID v4, UUID v7, ULID는 어떻게 다른가요?

UUID의 장단점과 "v7은 시간순 정렬이 되지만 여전히 128비트"라는 ⚠️ 검토는 notes에 있어요. (→ [notes.md 2.2](notes.md#22-uuid-universally-unique-identifier))

| | UUID v4 | UUID v7 | ULID |
|---|---|---|---|
| 정의 | RFC 9562 (예전 RFC 4122) | **RFC 9562 (2024)** | 커뮤니티 명세 (github.com/ulid/spec) |
| 크기 | 128비트 | 128비트 | 128비트 |
| 구성 | 난수 122비트 + 버전/변형 6비트 | **ms 타임스탬프 48비트** + 버전 4 + 난수 12 + 변형 2 + 난수 62 | **ms 타임스탬프 48비트** + 난수 80비트 |
| 시간순 정렬 | X | **O** (바이트 그대로 비교해도 시간순) | **O** (문자열 그대로 비교해도 시간순) |
| 표기 | `8-4-4-4-12` 16진수 36자 | 같음 | **Crockford Base32 26자** (I, L, O, U 제외, 대소문자 무관) |
| 같은 ms 안의 순서 | 해당 없음 | 선택: 전용 카운터 / 난수를 증가 / ms 아래 정밀도 (RFC 6.2절 방법 1~3) | 같은 ms면 난수 부분을 **+1** (넘치면 에러) |
| DB 지원 | 거의 모든 곳 | PostgreSQL 18 `uuidv7()`, Python 3.14 `uuid.uuid7()` 등 | 주로 라이브러리 |
| 노출 정보 | 없음 | **생성 시각** | **생성 시각** |

**직접 만들어 보기 (RFC 9562의 v7 배치 그대로)**

```python
import os, time, uuid

def uuid7(ts_ms=None):
    """RFC 9562 UUIDv7: 48비트 ms 타임스탬프 | ver(4)=7 | rand_a(12) | var(2)=0b10 | rand_b(62)"""
    if ts_ms is None:
        ts_ms = time.time_ns() // 1_000_000
    rand = int.from_bytes(os.urandom(10), "big")       # 80비트 난수 중 74비트 사용
    rand_a = rand >> 68                                # 12비트
    rand_b = rand & ((1 << 62) - 1)                    # 62비트
    value = (ts_ms << 80) | (0x7 << 76) | (rand_a << 64) | (0b10 << 62) | rand_b
    return uuid.UUID(int=value)

u = uuid7(1586451091225)
print(u, "version:", u.version, "variant:", u.variant == uuid.RFC_4122)
print("앞 48비트 → ms:", u.int >> 80)

# 시간순 정렬 비교: 1ms씩 늦게 만든 ID 1000개
v7 = [uuid7(1586451091225 + i) for i in range(1000)]
v4 = [uuid.uuid4() for _ in range(1000)]
print("v7 생성 순서 = 정렬 순서:", v7 == sorted(v7))
print("v4 생성 순서 = 정렬 순서:", v4 == sorted(v4))
print("문자열 정렬도 같은가(v7):", [str(x) for x in v7] == sorted(str(x) for x in v7))
```

실행 결과 (첫 줄의 UUID 뒷부분은 난수라 실행마다 달라요):
```
01715fda-8f19-7a79-88bc-1e5ff4f6d773 version: 7 variant: True
앞 48비트 → ms: 1586451091225
v7 생성 순서 = 정렬 순서: True
v4 생성 순서 = 정렬 순서: False
문자열 정렬도 같은가(v7): True
```

- 앞 12자리 `01715fda-8f19`가 2번 예시와 **같은 시각**(1586451091225 ms)이에요. 세 번째 묶음이 `7`로 시작하는 게 **버전 7** 표시예요.
- 이 간단한 구현은 **같은 ms 안에서는 순서를 보장하지 않아요.** 난수 부분이 순서를 정하니까요. 필요하면 RFC 6.2절의 카운터 방식을 써요. Python 3.14의 `uuid.uuid7()`은 **42비트 카운터**로 같은 ms 안의 단조 증가를 보장한다고 문서에 적혀 있어요. (이 저장소에서 쓴 Python 3.9에는 없어서 직접 만들었어요.)

**고르는 기준**
- 외부에 보여도 되는지 모르겠고, 정렬도 필요 없다 → **v4**
- DB 기본 키로 쓰고 정렬도 필요하다 → **v7** (표준이라 DB·언어 지원이 늘고 있어요)
- 짧은 문자열(URL 등)이 중요하다 → **ULID** (26자). 다만 v7도 저장은 16바이트 이진값으로 하고 표기만 Base32로 바꿀 수 있어요.
- RFC 9562는 "가능하면 v1·v6 대신 v7을 쓰라(SHOULD)"고 해요.

(출처: [RFC 9562](https://www.rfc-editor.org/rfc/rfc9562), [ULID 명세](https://github.com/ulid/spec), [Python `uuid` 문서](https://docs.python.org/3/library/uuid.html), [PostgreSQL 18 UUID 함수](https://www.postgresql.org/docs/18/functions-uuid.html))

---

## 9. 무작위 ID를 기본 키로 쓰면 DB 인덱스에 왜 안 좋나요?

사이트에는 없는 내용이에요. B-트리 자체는 6장 답변에 있어요. (→ [6장 답변 16번](../Ch6/answers.md#16-lsm-트리와-b-트리는-어떻게-다르고-언제-무엇을-쓰나요))

**핵심:** B-트리 인덱스는 키를 **정렬된 페이지**에 담아요.
- **시간순 ID**는 항상 **맨 오른쪽 페이지 끝**에 붙어요. 지금 쓰는 페이지 하나만 메모리에 있으면 되고, 페이지가 꽉 차면 새 페이지를 열기만 하면 돼요.
- **무작위 ID**는 **아무 페이지 중간**에나 끼어들어요. 그 페이지를 디스크에서 읽어 와야 하고, 꽉 찬 페이지는 **반으로 쪼개져서(page split)** 빈 공간이 생겨요.

**간단한 시뮬레이션** (페이지당 키 100개, 20만 건 삽입)

```python
import bisect, random

PAGE = 100  # 리프 페이지 하나에 들어가는 키 수

def simulate(keys):
    pages = [[]]            # 정렬된 리프 페이지 목록
    firsts = [None]         # 각 페이지의 첫 키 (어느 페이지로 갈지 찾는 용도)
    splits, touched = 0, []
    for k in keys:
        i = max(bisect.bisect_right(firsts, k, lo=1) - 1, 0) if len(pages) > 1 else 0
        p = pages[i]
        bisect.insort(p, k)
        if len(p) > PAGE:
            splits += 1
            if i == len(pages) - 1 and p[-1] == k:   # 맨 끝에 붙는 삽입 → 새 페이지만 열기
                new = [p.pop()]
            else:                                     # 중간 삽입 → 반으로 쪼개기
                new = p[PAGE // 2 + 1:]; del p[PAGE // 2 + 1:]
            pages.insert(i + 1, new); firsts.insert(i + 1, new[0])
        firsts[i] = p[0] if i else None
        touched.append(id(p))                         # 어느 페이지 객체를 건드렸나
    n = len(keys)
    fill = n / (len(pages) * PAGE)
    hot = len(set(touched[-10_000:]))                 # 최근 1만 건이 건드린 페이지 수
    return len(pages), splits, fill, hot

N = 200_000
seq = list(range(N))                                  # 시간순 ID (스노플레이크, v7 비슷)
rng = random.Random(42)
rnd = [rng.getrandbits(122) for _ in range(N)]       # 무작위 ID (v4의 122비트 난수 흉내)
for name, keys in [("시간순", seq), ("무작위", rnd)]:
    pages, splits, fill, hot = simulate(keys)
    print(f"{name}: 페이지 {pages:,}개, 분할 {splits:,}회, 채움률 {fill:.0%}, 최근 1만 건이 건드린 페이지 {hot:,}개")
```

실행 결과:
```
시간순: 페이지 2,000개, 분할 1,999회, 채움률 100%, 최근 1만 건이 건드린 페이지 101개
무작위: 페이지 2,881개, 분할 2,880회, 채움률 69%, 최근 1만 건이 건드린 페이지 2,739개
```

**읽는 법**
- **채움률 100% vs 69%:** 무작위 삽입은 페이지가 반씩 쪼개져서 평균 약 70%만 차요. 같은 데이터에 페이지가 **약 44% 더** 필요해요. PlanetScale 글도 InnoDB가 순차 삽입에서는 약 94%, 무작위 삽입에서는 50%까지 떨어질 수 있다고 적었어요.
- **건드린 페이지 101개 vs 2,739개:** 시간순은 페이지를 **하나씩 차례로** 채우고 지나간 페이지는 다시 안 봐요. 무작위는 최근 1만 건이 **전체 페이지의 95%**를 건드렸어요. 인덱스 **전체가 메모리(버퍼 풀)에 올라와 있어야** 빠르고, 인덱스가 메모리보다 커지는 순간 삽입마다 디스크 읽기가 생겨요.
- 이 시뮬레이션은 **리프 페이지만** 본 단순 모델이에요. 실제 DB는 페이지 크기, 분할 위치, 채움 정책이 달라 숫자가 다르지만 경향은 같아요.

**추가로 커지는 비용**
- MySQL InnoDB는 **기본 키 순서대로 행 자체를 저장**(클러스터드 인덱스)하고, **보조 인덱스마다 기본 키를 복사**해 둬요. 기본 키가 8바이트(BIGINT) → 16바이트(BINARY(16))가 되면 **모든 보조 인덱스**가 커져요. UUID를 `CHAR(36)` 문자열로 저장하면 36바이트예요.
- RFC 9562도 v4 같은 비시간순 UUID는 **인덱스 지역성이 나쁘고**, 시간순 UUID가 **"한 자릿수 이상"** 성능이 나을 수 있다고 적었어요.

**그래서:** 기본 키로는 **스노플레이크, UUID v7, ULID처럼 시간순인 ID**가 유리해요. Flickr가 GUID 대신 티켓 서버를 택한 이유도 "GUID는 MySQL에서 인덱스가 나쁘다"였어요. (→ 6번)

> 참고: Cassandra처럼 **해시로 파티션을 나누는 LSM 저장소**에서는 이 문제가 덜해요. 반대로 HBase처럼 **키 범위로 나누는** 저장소에서는 시간순 키가 한 서버에만 몰리는 **핫스팟**이 생길 수 있어서, 일부러 키 앞을 섞기도 해요. "시간순이 항상 좋다"가 아니라 **저장 구조에 따라** 달라요.

(출처: [RFC 9562 2.1절·6.11절](https://www.rfc-editor.org/rfc/rfc9562), [PlanetScale, "The Problem with Using a UUID Primary Key in MySQL"](https://planetscale.com/blog/the-problem-with-using-a-uuid-primary-key-in-mysql), [Flickr 티켓 서버 글](https://code.flickr.net/2010/02/08/ticket-servers-distributed-unique-primary-keys-on-the-cheap/))

---

## 10. 64비트 ID와 128비트 ID 중 무엇을 골라야 하나요?

notes는 요구사항이 "64비트"라서 UUID가 탈락한다고 정리해요. (→ [notes.md 「네 가지 방식 비교」](notes.md#네-가지-방식-비교-정리)) 실무에서는 이 요구사항 자체를 따져 봐야 해요.

| | 64비트 (스노플레이크 계열) | 128비트 (UUID v4/v7, ULID) |
|---|---|---|
| 저장 크기 | 8바이트. DB의 `BIGINT`에 그대로 | 16바이트. `uuid` 타입이나 `BINARY(16)` |
| 조율 | **워커 ID 배정이 필요**해요 (→ 4번) | **필요 없어요.** 난수 비트가 충분히 커서 각자 만들어도 충돌 확률이 무시할 만해요 |
| 시계 의존 | 시계 역행에 **취약**해요 (→ 3번) | v4는 무관. v7도 같은 ms 안 순서만 영향, **중복 위험은 난수 덕에 거의 없어요** |
| 오프라인·클라이언트 생성 | 어려워요 (워커 ID를 받아야 해서) | **쉬워요.** 모바일 앱이 오프라인에서 만든 ID도 써요 |
| JavaScript | 2⁵³ 넘어서 **문자열로** 보내야 해요 (→ 11번) | 원래 문자열로 다뤄요 |
| 인덱스·메모리 | 작아서 유리 | 2배 크지만, v7이면 지역성 문제는 없어요 (→ 9번) |
| 사람이 읽기 | 19자리 숫자 | 36자 또는 26자 문자열 |

**왜 128비트는 조율이 필요 없나요?** 스노플레이크는 64비트 중 **노드 10비트**에 유일성을 맡겨요. 이 10비트가 겹치면 바로 중복이에요. 반면 UUID v4는 122비트 난수라 **약 2.71×10¹⁸개**를 만들어야 충돌 확률이 50%가 돼요(notes 보충 참고). 비트가 넉넉하니 "번호를 나눠 주는 사람"을 없앤 거예요.

**고르는 기준**
- **64비트:** 저장·인덱스 크기가 정말 중요한 초대형 테이블(트윗, 메시지), 기존 시스템이 `BIGINT`를 전제로 할 때, 숫자 ID가 필요할 때.
- **128비트(v7):** 조율 서버를 두기 싫을 때, 여러 팀·서비스·클라이언트가 각자 ID를 만들 때, 서비스 간에 ID를 섞어도 절대 안 겹쳐야 할 때.
- 많은 서비스에게 8바이트 차이는 작아요. **"64비트" 요구사항이 왜 있는지 면접관에게 확인**하는 게 좋은 1단계 질문이에요. (→ [notes.md 1단계](notes.md#1단계-문제-이해-step-1-understanding-the-problem))

(출처: [RFC 9562](https://www.rfc-editor.org/rfc/rfc9562), [Wikipedia: Universally unique identifier](https://en.wikipedia.org/wiki/Universally_unique_identifier))

---

## 11. 64비트 ID를 JSON으로 JavaScript에 보내면 왜 값이 바뀌나요?

사이트에는 없는 내용이에요. 스노플레이크를 쓰는 서비스가 실제로 많이 겪는 문제예요.

**원인:** JavaScript의 `Number`는 **IEEE 754 64비트 부동소수점(double)**이에요. 정수를 정확히 표현할 수 있는 건 **2⁵³ − 1 (= 9,007,199,254,740,991, `Number.MAX_SAFE_INTEGER`)**까지예요. 스노플레이크 ID는 타임스탬프가 22비트 왼쪽으로 밀려 있어서 금방 이 값을 넘어요. `JSON.parse`는 숫자를 `Number`로 읽으니 **조용히 반올림**돼요.

```python
import json, math

tweet_id = 1248292468186988545            # 2번 예시와 같은 ms, seq=1인 ID (약 2^60)
print("2^53 - 1         =", 2**53 - 1)     # JS Number.MAX_SAFE_INTEGER
print("ID               =", tweet_id)
print("double로 바꾸면  =", int(float(tweet_id)))   # JS Number와 같은 IEEE 754 double
print("손실 =", int(float(tweet_id)) - tweet_id)

# 1 차이 나는 두 ID가 double에서는 같은 값이 돼요
print("이 크기에서 double 간격:", math.ulp(float(tweet_id)))
print("구분 가능?", float(tweet_id) != float(tweet_id + 1))

# 해결: JSON에는 문자열로 같이 내려주기 (트위터의 id_str, 디스코드의 문자열 ID)
print(json.dumps({"id": tweet_id, "id_str": str(tweet_id)}))
```

실행 결과:
```
2^53 - 1         = 9007199254740991
ID               = 1248292468186988545
double로 바꾸면  = 1248292468186988544
손실 = -1
이 크기에서 double 간격: 256.0
구분 가능? False
{"id": 1248292468186988545, "id_str": "1248292468186988545"}
```

- 이 크기(약 2⁶⁰)에서 double은 **256 단위**로만 값을 표현할 수 있어요. 일련번호만 다른 ID 수백 개가 **같은 숫자**가 돼요. 엉뚱한 글을 조회하거나 수정하는 버그로 이어져요.
- 트위터는 스노플레이크 ID가 53비트를 넘기 전에 JSON에 `id`와 함께 문자열 `id_str`을 넣었고, 지금 X 문서도 "**항상 `id_str`을 쓰라**"고 적고 있어요. (당시 트위터 개발자 공지를 보면, 2010년 10월 19일 공지는 "11월 4일 약 41비트 길이로 스노플레이크를 켜고, 11월 26일 53비트를 넘는다"는 일정이었어요. 이후 그 주 일요일을 앞두고 낸 공지에서 53비트 도달 시점을 **2010년 11월 28일 22:14 UTC(태평양 시간 14:14)**로 다시 예고했어요. 실제로 그 시각에 넘었는지를 기록한 사후 공지는 찾지 못했어요.) 디스코드는 아예 HTTP API에서 ID를 **항상 문자열로** 돌려줘요.

**해결책**
- **API에서는 ID를 문자열로** 주고받아요. 가장 흔하고 안전해요.
- JavaScript에서 숫자 연산이 꼭 필요하면 `BigInt`를 써요. 다만 `JSON.parse`는 기본으로 `BigInt`를 만들지 않으니 문자열로 받은 뒤 변환해요.
- 서버 쪽 언어(Java `long`, Go `int64`, Python `int`)는 문제없어요. **경계(JSON, 스프레드시트, 일부 로그·분석 도구)**에서 깨져요.

(출처: [X 개발자 문서 「X IDs」](https://docs.x.com/fundamentals/x-ids), [Discord API 문서 「Snowflakes」](https://docs.discord.com/developers/reference), [MDN: Number.MAX_SAFE_INTEGER](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Number/MAX_SAFE_INTEGER), [twitter-development-talk 「Snowflake: An update and some very important information」 (2010-10-19)](https://groups.google.com/g/twitter-development-talk/c/ahbvo3VTIYI), [twitter-development-talk 53비트 도달 예고 공지 (2010년 11월)](https://groups.google.com/g/twitter-development-talk/c/ccJeIN3T4_A))

---

## 12. ID만 보고 생성 시각이나 서비스 규모를 알아낼 수 있나요? 보안상 문제는 없나요?

사이트에는 없는 내용이에요.

**ID 종류별로 드러나는 정보**

| ID | 드러나는 것 |
|---|---|
| auto_increment, 티켓 서버, 세그먼트 | **총 발급량**, 두 시점의 차이로 **기간당 발급량**, 다음 ID (바로 추측 가능) |
| 스노플레이크 계열 | **생성 시각(ms)**, 데이터센터·서버 번호, 그 ms의 일련번호 (=순간 부하의 힌트) |
| UUID v7, ULID | **생성 시각(ms)** |
| UUID v4 | 없음 |

- 디스코드 문서는 아예 ID에서 시각을 꺼내는 공식(`(snowflake >> 22) + 1420070400000`)을 공개해요. 즉 **"생성 시각은 공개 정보"**로 취급해요.
- **연속 번호로 규모 추정:** 메이퇀 Leaf 글은 경쟁사가 이틀 연속 정오에 주문을 넣어 주문번호를 빼면 **하루 주문량**을 알 수 있다고 경고해요. (→ 7번) 2차 세계대전 때 연합군이 노획한 독일 전차의 **일련번호**로 생산량을 추정한 **"독일 전차 문제(German tank problem)"**와 같은 원리예요.

**보안상 진짜 위험: 번호를 바꿔 남의 데이터 보기.** `/orders/1001`을 `/orders/1002`로 바꿨을 때 남의 주문이 보인다면, 문제는 ID가 아니라 **권한 검사가 없는 것**이에요(OWASP에서 말하는 IDOR, 객체 수준 권한 검사 실패). ID를 추측하기 어렵게 만드는 건 **보조 수단**일 뿐이에요.
- RFC 9562도 "UUID를 추측하기 어렵다고 가정하지 말라", "**보안 자격(capability)으로 쓰면 안 된다(MUST NOT)**"고 적었어요. 비밀번호 재설정 링크, API 키, 세션 토큰에는 ID가 아니라 **암호학적 난수 토큰**(`secrets.token_urlsafe()` 등)을 써요.

**대응**
- **모든 조회에서 권한 검사** (가장 중요)
- 내부 PK는 시간순 ID를 쓰고, **외부에 보이는 ID는 따로** 둬요 (예: 무작위 공개 ID 열).
- 시각 노출도 싫으면 외부 ID에는 v4를 써요. RFC 9562도 보안이 걸린 곳에는 v4를 권해요.
- Hashids/Sqids 같은 **인코딩은 암호화가 아니에요.** Sqids FAQ는 "민감한 데이터를 숨기는 기법이 전혀 아니다"라고 적었어요. 순번을 숨기려면 진짜 암호화(예: 블록 암호로 64비트 값을 변환)를 써야 하고, 그것도 결국 권한 검사를 대신하진 못해요.

(출처: [RFC 9562 8절](https://www.rfc-editor.org/rfc/rfc9562), [Discord API 문서 「Snowflakes」](https://docs.discord.com/developers/reference), [메이퇀 Leaf 소개 글](https://tech.meituan.com/2017/04/21/mt-leaf.html), [Wikipedia: German tank problem](https://en.wikipedia.org/wiki/German_tank_problem), [OWASP API Security: Broken Object Level Authorization](https://owasp.org/API-Security/editions/2023/en/0xa1-broken-object-level-authorization/), [Sqids FAQ](https://sqids.org/faq))

---

## 13. 실제 서비스(트위터, 디스코드, 인스타그램, 소니, MongoDB 등)는 ID를 어떻게 만들고 있나요?

notes의 「실무 변형」 보충에 디스코드와 인스타그램이 짧게 나와요. (→ [notes.md 「3. 고가용성」](notes.md#3-고가용성-high-availability))

| 서비스 | 크기 | 구성 | 어디서 만드나 | 특징 |
|---|---|---|---|---|
| **트위터 Snowflake** (2010) | 64비트 | 시간 41(ms) + 데이터센터 5 + 워커 5 + 일련번호 12 | 별도 **Thrift 서비스** | 워커 ID는 ZooKeeper로 선점, 시작 시 시계 검사 (→ 3, 4번) |
| **디스코드** | 64비트 | 시간 42(ms, 2015-01-01 epoch) + 워커 5 + 프로세스 5 + 증가값 12 | 내부 서비스 | API에서 **문자열**로 전달 (→ 11번) |
| **인스타그램** (2011) | 64비트 | 시간 41(ms) + **논리 샤드 ID 13** + 시퀀스 10 | **PostgreSQL 안의 PL/pgSQL 함수** | ID에 샤드 번호가 들어 있어 ID만 보고 데이터 위치를 알아요 |
| **소니 Sonyflake** | 64비트 | 시간 39(**10ms**) + 일련번호 8 + 머신 ID 16 | 라이브러리 (Go) | 수명 174년, 머신 ID = 사설 IP 하위 16비트 (v2는 비트 배분 설정 가능) |
| **바이두 uid-generator** | 64비트 | 시간 28(**초**) + 워커 22 + 일련번호 13 | 라이브러리 (Java) | 재시작마다 DB에서 새 워커 ID, 미리 만들어 링 버퍼에 쌓아 둠 |
| **메이퇀 Leaf** | 64비트 | segment 방식 / snowflake 방식 둘 다 제공 | 별도 서비스 | 7번 참고 |
| **MongoDB ObjectId** | **96비트** | 시간 4바이트(**초**) + 프로세스별 난수 5바이트 + 카운터 3바이트(난수로 시작) | **클라이언트 드라이버** | 조율 없이 만들도록 비트를 늘린 절충형 |

**인스타그램이 스노플레이크 대신 DB 안에서 만든 이유:** 검토 결과 스노플레이크가 가장 가까웠지만, **ZooKeeper와 스노플레이크 서버라는 "움직이는 부품"이 늘어나는 게** 부담이었어요. 이미 쓰던 PostgreSQL 안에서 `시각 << 23 | 샤드ID << 10 | (nextval % 1024)`를 계산해서, 새 인프라 없이 같은 효과를 냈어요.

> ⚠️ **원문 확인 (인스타그램 글):** 웹 아카이브 보관본으로 **41 + 13 + 10비트** 배분이 맞다는 걸 확인했어요(notes에도 반영). 다만 원문에는 오류가 두 개 있어요.
> - "41비트면 사용자 epoch로 **41년**"이라고 적었지만, 2⁴¹ ms는 **약 69.7년**이에요. (→ 1번 코드)
> - 예시에서 epoch를 "2011년 1월 1일"이라 하고 9월 9일까지 "1387263000 ms"가 지났다고 했지만, 실제로는 약 217억 ms예요. 코드 속 epoch `1314220021721`은 **2011-08-24 21:07:01 UTC**라서 글의 설명과도 맞지 않아요. 비트 배치와 원리는 그대로 이해하면 되고, 예시 숫자는 무시하는 게 좋아요.

**공통점:** 모두 **"시간(앞) + 생성 위치 + 순번"**이에요. 차이는 **시간 단위(ms/10ms/초), 위치를 무엇으로 볼지(데이터센터·서버/샤드/프로세스), 비트를 어디에 더 줄지**뿐이에요.

(출처: [twitter-archive/snowflake](https://github.com/twitter-archive/snowflake/tree/snowflake-2010), [Discord API 문서](https://docs.discord.com/developers/reference), [Instagram 글 보관본](https://web.archive.org/web/20231226180337/https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c), [sony/sonyflake](https://github.com/sony/sonyflake), [baidu/uid-generator](https://github.com/baidu/uid-generator), [메이퇀 Leaf](https://tech.meituan.com/2017/04/21/mt-leaf.html), [MongoDB ObjectId 문서](https://www.mongodb.com/docs/manual/reference/method/ObjectId/))

---

## 14. 다중 마스터 복제 방식에서 서버를 추가하면 정확히 무엇이 깨지나요?

notes에는 "서버를 추가/삭제할 때 k가 바뀌어서 기존 규칙이 깨진다"는 한 줄과 MySQL 설정 이름이 있어요. (→ [notes.md 2.1](notes.md#21-다중-마스터-복제-multi-master-replication))

**MySQL의 실제 규칙:** 다음 값은 `offset + N × increment` 수열에서 **"그 컬럼의 현재 최댓값보다 큰 가장 작은 값"**이에요. 수열은 **이미 있는 값과 상관없이** 계산돼요. (`offset`이 `increment`보다 크면 `offset`은 무시돼요.)

**서버 2대 → 3대로 늘리는 예**

```
처음 (k=2):  A: offset 1 → 1, 3, 5, … 99, 101
             B: offset 2 → 2, 4, 6, … 100
C를 추가하고 모두 k=3으로 바꾸면:
             A: offset 1 → 1, 4, 7, …   현재 최댓값보다 큰 값부터 → 103, 106, …
             B: offset 2 → 2, 5, 8, …   → 104, 107, …
             C: offset 3 → 3, 6, 9, …   → C의 테이블 최댓값 기준
```

**문제점**
1. **모든 서버의 설정을 동시에 바꿔야 해요.** 한 서버만 k=3이고 다른 서버가 아직 k=2인 순간에는 수열이 겹쳐서(예: 둘 다 106 생성 가능) **중복 ID**가 나올 수 있어요.
2. **새 서버의 시작점:** 새 서버 C의 "현재 최댓값"은 C 자신의 테이블 기준이에요. 복제가 덜 된 상태로 시작하면 다른 서버가 이미 쓴 범위를 다시 쓸 수 있어요. 시작값을 충분히 큰 값으로 따로 정해 줘야 해요.
3. **서버를 빼도 문제예요.** k를 줄이지 않으면 그 offset 번호대가 비어서 버려지고, 줄이면 1번과 같은 전환 위험이 생겨요.
4. **여러 데이터센터에 걸치면** 설정 변경을 원자적으로 맞추기가 더 어려워요.

**실무 우회:** 처음부터 **k를 넉넉하게**(예: 10, 100) 잡고 지금은 일부 offset만 써요. 서버를 늘릴 때 **비어 있는 offset**을 새 서버에 주면 k를 바꿀 필요가 없어요. 스노플레이크가 노드 비트를 미리 10비트 잡아 두는 것과 같은 발상이에요.

> 참고: MySQL 문서는 이 두 변수가 **원형(source-to-source) 복제**를 위한 것이라고 적었어요. 즉 서로를 복제하는 두 서버가 같은 auto_increment 값을 만들지 않게 하려는 장치예요.

(출처: [MySQL 8.0 문서 `auto_increment_increment`/`auto_increment_offset`](https://dev.mysql.com/doc/refman/8.0/en/replication-options-source.html))

---

## 15. ID 생성기는 애플리케이션 안에 라이브러리로 넣어야 하나요, 별도 서비스로 둬야 하나요?

notes는 "ID 생성기는 필수 컴포넌트라 고가용성이 필요하다"까지만 말해요. (→ [notes.md 「3. 고가용성」](notes.md#3-고가용성-high-availability)) 고가용성을 어떻게 얻느냐는 **어디에 두느냐**에 크게 좌우돼요.

| | 라이브러리 (각 앱 서버 안) | 별도 ID 서비스 | DB 안 (함수·시퀀스) |
|---|---|---|---|
| 예 | Sonyflake, 바이두 uid-generator | 트위터 Snowflake, 메이퇀 Leaf | 인스타그램, 티켓 서버 |
| 지연 | **함수 호출** (ns~μs) | 네트워크 왕복 (트위터 목표: 2ms + 네트워크) | 쓰기와 같은 왕복에 포함 |
| 장애 범위 | 그 앱 서버만 | **서비스가 죽으면 전체 쓰기 중단** → 여러 대 + 로드밸런서 필요 | DB와 운명 공동체 (DB가 죽으면 어차피 못 씀) |
| 워커 ID 수 | **앱 서버(프로세스) 수만큼** 필요 → 비트가 많이 필요 | ID 서비스 대수만큼만 | 샤드 수만큼 |
| 시계 관리 | 모든 앱 서버의 시계를 챙겨야 해요 | ID 서버 몇 대만 엄격히 관리 | DB 서버만 |
| 언어 | 언어마다 구현이 필요 | 아무 언어에서나 호출 | SQL만 |

**고르는 기준**
- 앱 서버 수가 적당하고 언어가 하나 → **라이브러리**가 가장 단순하고 빨라요. SPOF도 없어요.
- 앱 서버가 수천 개, 언어가 여러 개, 시계·워커 ID를 한곳에서 관리하고 싶다 → **별도 서비스**. 대신 서비스 자체를 **여러 대 + 클라이언트 쪽 재시도/폴백**으로 고가용성을 챙겨요.
- 이미 샤딩된 DB가 있고 새 인프라를 늘리기 싫다 → **DB 안**에서 (인스타그램 방식).

**별도 서비스일 때 지연과 장애를 줄이는 방법**
- **미리 받아 두기:** 클라이언트가 ID를 한 번에 여러 개 받아 캐시해요. 세그먼트 방식(→ 7번)이나 바이두의 링 버퍼가 같은 아이디어예요.
- **여러 대에 분산:** 각 인스턴스가 다른 워커 ID를 가지니 아무 인스턴스나 불러도 돼요. 하나가 죽으면 다른 인스턴스로 재시도해요.

(출처: [twitter-archive/snowflake README](https://github.com/twitter-archive/snowflake/tree/snowflake-2010), [Instagram 글 보관본](https://web.archive.org/web/20231226180337/https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c), [baidu/uid-generator](https://github.com/baidu/uid-generator), [메이퇀 Leaf](https://tech.meituan.com/2017/04/21/mt-leaf.html))

---

## 16. 주문번호나 송장번호처럼 빈틈없이 1씩 증가하는 번호가 꼭 필요하면 어떻게 하나요?

notes의 요구사항은 "시간이 지날수록 커지지만 **꼭 1씩 증가할 필요는 없다**"예요. (→ [notes.md 「기본 요구사항」](notes.md#기본-요구사항-basic-requirements)) 이 조건 덕분에 스노플레이크가 가능해요. 반대로 **빈틈 없는(gapless) 번호**가 필요하면 분산 생성은 포기해야 해요.

**DB의 auto_increment/시퀀스도 빈틈이 생겨요.** PostgreSQL 문서는 `nextval`로 받은 값은 **트랜잭션이 롤백돼도 되돌리지 않는다**고 적었어요. 동시에 번호를 받는 다른 트랜잭션을 막지 않기 위해서예요. 그래서 롤백, DB 장애, `INSERT … ON CONFLICT`만으로도 빈틈이 생기고, 문서는 "**시퀀스로는 빈틈 없는 번호를 얻을 수 없다**"고 분명히 적었어요. MySQL auto_increment도 롤백된 값을 재사용하지 않아서 비슷해요.

**빈틈 없는 번호를 만드는 일반적인 방법**

```sql
-- 번호 카운터 행을 같은 트랜잭션 안에서 잠그고 올려요
BEGIN;
UPDATE invoice_counter SET last_no = last_no + 1
 WHERE year = 2026 RETURNING last_no;      -- 이 행에 잠금이 걸려요
INSERT INTO invoices (invoice_no, ...) VALUES (<위 값>, ...);
COMMIT;                                    -- 롤백되면 카운터도 같이 되돌아가요
```

- 롤백되면 카운터도 같이 되돌아가니 **빈틈이 안 생겨요.**
- 대신 같은 카운터를 쓰는 트랜잭션이 **한 줄로 서요(직렬화).** 처리량이 낮아지고, 한 DB에 묶여 분산이 안 돼요.

**실무 설계**
- **기본 키(내부 ID)와 업무용 번호를 분리**해요. 기본 키는 스노플레이크나 v7으로 빠르게 만들고, 송장번호처럼 법·회계상 연속성이 필요한 번호만 위 방식으로 **따로** 매겨요.
- 카운터를 **연도·지점·사업자별로 나누면** 경합이 줄어요 (`2026-SEOUL-000123`).
- 꼭 "빈틈 없음"이 필요한지 **먼저 확인**해요. 많은 경우 "증가만 하면 된다", "사람이 읽기 좋으면 된다" 정도의 요구예요. 면접에서도 1단계에서 "1씩 증가해야 하나요?"를 묻는 이유가 이거예요. (→ [notes.md 1단계 보충](notes.md#1단계-문제-이해-step-1-understanding-the-problem))
- 빈틈이 생긴 이유를 설명할 수 있으면 된다면(예: 취소 처리) **빈 번호를 "취소" 상태로 기록**해 두는 방식도 써요. 세금 규정은 나라마다 달라요. EU 부가가치세 지침(2006/112/EC) 제226조 2호는 송장에 "하나 이상의 계열(series)에 기반한, **송장을 고유하게 식별하는** 일련번호"를 요구해요. 집행위원회 해설서는 계열을 지점·거래 유형·고객별로 나눠도 된다고 하지만, 빈 번호 허용 여부는 지침에 직접 나오지 않아서 회원국 규정을 따로 봐야 해요. 한국 전자세금계산서는 국세청에 전송한 뒤에는 **취소(삭제)할 수 없고**, 계약 해제 같은 사유가 생기면 처음 것을 지우지 않고 **음(-)의 수정세금계산서**를 새로 발급해 상쇄해요. 즉 "지우지 말고 취소 기록을 남긴다"는 위 방식과 같은 발상이에요.

(출처: [PostgreSQL 문서 「Sequence Manipulation Functions」](https://www.postgresql.org/docs/current/functions-sequence.html), [MySQL 8.0 문서 「AUTO_INCREMENT Handling in InnoDB」](https://dev.mysql.com/doc/refman/8.0/en/innodb-auto-increment-handling.html), [EU 부가가치세 지침 2006/112/EC 제226조 (legislation.gov.uk 사본)](https://www.legislation.gov.uk/eudr/2006/112/article/226), [EU 집행위원회 송장 규정 해설서 C-1 「Sequential numbering」](https://taxation-customs.ec.europa.eu/system/files/2016-09/explanatory_notes_en.pdf), [국세청 「수정세금계산서 발급방법」](https://www.nts.go.kr/nts/cm/cntnts/cntntsView.do?mi=2465&cntntsId=7791), [국세청 「전자계산서를 잘못 발급한 경우 취소할 수 있는지?」](https://nts.go.kr/nts/na/ntt/selectNttInfo.do?nttSn=1413&mi=12363))
