# Chapter 19 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 메시지 큐 기초: [1장 notes 10절](../Ch1/notes.md#10-메시지-큐-message-queue), [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요) · 알림 시스템의 큐 활용: [10장 답변](../Ch10/answers.md)

> 기준 버전: 2026년 12월 현재 Apache Kafka 최신 릴리스는 **4.4.0**(2026-10-22)이에요. 아래 설정 기본값은 4.4 문서 기준이에요.

---

## 1. 카프카 파티션은 디스크에 실제로 어떻게 저장되나요? 세그먼트 파일과 인덱스 파일(.log, .index, .timeindex)은 어떻게 쓰이나요?

"WAL을 세그먼트로 나누고, 쓰기는 최신 세그먼트에만 한다"는 큰 그림은 notes에 있어요. (→ [notes.md 「데이터 저장소」](notes.md#데이터-저장소-data-storage))

여기서는 **실제 카프카의 파일 배치**를 정리해요.

**디렉터리와 파일**

토픽 `my-topic`의 파티션 0은 `my-topic-0/` 디렉터리가 돼요. 그 안에 세그먼트마다 파일 묶음이 생기고, **파일 이름은 그 세그먼트의 첫 오프셋**(20자리 0 채움)이에요.

```
my-topic-0/
  00000000000000000000.log        # 메시지 배치 본체 (추가 전용)
  00000000000000000000.index      # 오프셋 → 파일 내 위치
  00000000000000000000.timeindex  # 타임스탬프 → 오프셋
  00000000000000368769.log        # 다음 세그먼트 (첫 오프셋이 368769)
  00000000000000368769.index
  00000000000000368769.timeindex
```

| 파일 | 내용 | 항목 크기 |
|---|---|---|
| **.log** | 생산자가 보낸 형식 그대로의 **레코드 배치**. 길이·CRC가 함께 들어 있어요 | 가변 |
| **.index** | (세그먼트 기준 **상대 오프셋** 4바이트, **파일 위치** 4바이트). 상대 오프셋이라 4바이트로 충분해요 | 8바이트 |
| **.timeindex** | (타임스탬프 8바이트, 상대 오프셋 4바이트). "이 시각 이후 메시지는 이 오프셋 뒤에 있다"는 뜻 | 12바이트 |

**인덱스는 희소(sparse)해요.** 모든 메시지마다가 아니라 **약 4KB를 쓸 때마다 한 항목**(`log.index.interval.bytes` 기본 4096)만 남겨요. 그래서 인덱스가 작아 메모리 맵(mmap)으로 통째로 올릴 수 있어요. 오프셋 하나를 찾는 과정은 이래요.

1. 세그먼트 첫 오프셋 목록에서 **이진 탐색**으로 세그먼트를 골라요.
2. 그 세그먼트의 .index에서 **목표 이하인 가장 큰 항목**을 이진 탐색으로 찾아요.
3. 거기서부터 .log를 **순차로 조금** 읽어 목표 메시지에 도착해요.

```python
# 파티션 하나를 세그먼트로 나누고, 4KB마다 인덱스 항목을 남기는 "희소 인덱스"를 흉내 내요.
import bisect

MSG_SIZE = 1000            # 메시지 하나 1KB라고 가정
SEGMENT_BYTES = 1_000_000  # 세그먼트 하나 1MB (실제 기본값은 1GiB)
INDEX_INTERVAL = 4096      # log.index.interval.bytes 기본값

segments = []              # [(base_offset, [(상대 오프셋, 파일 위치), ...])]
for offset in range(5000):
    if not segments or pos + MSG_SIZE > SEGMENT_BYTES:
        segments.append((offset, []))          # 새 세그먼트: 이름 = 첫 오프셋
        pos, since_index = 0, INDEX_INTERVAL   # 첫 메시지는 바로 색인
    base, index = segments[-1]
    if since_index >= INDEX_INTERVAL:
        index.append((offset - base, pos)); since_index = 0
    pos += MSG_SIZE; since_index += MSG_SIZE

def lookup(target):
    bases = [b for b, _ in segments]
    seg_no = bisect.bisect_right(bases, target) - 1           # 1단계: 세그먼트 찾기
    base, index = segments[seg_no]
    i = bisect.bisect_right([rel for rel, _ in index], target - base) - 1  # 2단계: 인덱스 이진 탐색
    rel, file_pos = index[i]
    scanned = (target - base) - rel                            # 3단계: 그 위치부터 순차로 읽기
    return f"{base:020d}.log", base + rel, file_pos, scanned

print("세그먼트 수:", len(segments), "/ 세그먼트당 인덱스 항목:", len(segments[0][1]))
for t in (0, 2347, 4999):
    name, start, file_pos, scanned = lookup(t)
    print(f"오프셋 {t}: {name}, 인덱스가 가리킨 오프셋 {start}(파일 위치 {file_pos}), 건너뛰며 읽은 메시지 {scanned}개")
```

실행 결과:
```
세그먼트 수: 5 / 세그먼트당 인덱스 항목: 200
오프셋 0: 00000000000000000000.log, 인덱스가 가리킨 오프셋 0(파일 위치 0), 건너뛰며 읽은 메시지 0개
오프셋 2347: 00000000000000002000.log, 인덱스가 가리킨 오프셋 2345(파일 위치 345000), 건너뛰며 읽은 메시지 2개
오프셋 4999: 00000000000000004000.log, 인덱스가 가리킨 오프셋 4995(파일 위치 995000), 건너뛰며 읽은 메시지 4개
```

**읽는 법:** 오프셋 2347은 인덱스가 정확히 가리키지 않아서 2345부터 두 개를 건너뛰며 읽었어요. 인덱스 항목 간격이 4KB라서 건너뛰는 양은 **최대 4KB 남짓**이에요. 시간으로 찾을 때(`offsetsForTimes`, "어제 오후 3시부터 다시 읽기")는 .timeindex로 오프셋을 먼저 구한 뒤 같은 과정을 밟아요.

**세그먼트가 굴러가는(roll) 조건**

| 설정 | 기본값 | 의미 |
|---|---|---|
| `log.segment.bytes` / `segment.bytes` | 1GiB | 세그먼트가 이 크기를 넘으면 새로 만들어요 (4.0부터 최솟값 1MB) |
| `log.roll.hours` | 168(7일) | 크기가 안 차도 이 시간이 지나면 새로 만들어요 |
| `log.index.size.max.bytes` | 10MiB | 인덱스 파일이 꽉 차도 새 세그먼트로 넘어가요 |

**왜 이렇게 나누나요?** 삭제와 복구가 쉬워져요. 보관 기간이 지나면 **세그먼트 파일을 통째로 지우면** 되고(→ 10번), 비정상 종료 뒤에는 fsync가 확인되지 않은 세그먼트만 CRC로 검사하고 인덱스를 다시 만들어요. 인덱스에는 체크섬이 없어서 문제가 생기면 그냥 **다시 만들어요**.

> 💡 보충: 6장의 LSM 트리도 "추가 전용 로그 + 정렬된 불변 파일" 구조예요. 차이는 카프카는 **키로 찾지 않고 오프셋으로만 찾기** 때문에 정렬·병합(컴팩션)이 기본으로 필요 없다는 점이에요. (→ [6장 답변 16번](../Ch6/answers.md#16-lsm-트리와-b-트리는-어떻게-다르고-언제-무엇을-쓰나요))

(출처: [Kafka 문서: Implementation → Log](https://kafka.apache.org/44/implementation/log/), [Kafka 소스: OffsetIndex.java](https://github.com/apache/kafka/blob/trunk/storage/src/main/java/org/apache/kafka/storage/internals/log/OffsetIndex.java), [Kafka 소스: TimeIndex.java](https://github.com/apache/kafka/blob/trunk/storage/src/main/java/org/apache/kafka/storage/internals/log/TimeIndex.java), [Kafka 문서: Broker Configs](https://kafka.apache.org/44/configuration/broker-configs/), [Kafka 4.0 업그레이드 노트](https://kafka.apache.org/40/getting-started/upgrade/))

---

## 2. 페이지 캐시와 제로 카피(sendfile)는 왜 빠른가요? 언제 그 효과가 사라지나요?

notes 보충에 "페이지 캐시 + sendfile, TLS면 sendfile 안 씀"이 한 줄로 있어요. (→ [notes.md 「데이터 저장소」](notes.md#데이터-저장소-data-storage))

**페이지 캐시를 직접 쓰는 이유**

카프카는 JVM 힙에 메시지 캐시를 따로 두지 않고 **OS 페이지 캐시**에 맡겨요. 카프카 설계 문서가 드는 이유는 이래요.
- 객체로 들고 있으면 JVM 객체 오버헤드와 **GC 부담**이 커요. 바이트 그대로 페이지 캐시에 두면 32GB 장비에서 **28~30GB를 GC 없이** 캐시로 쓸 수 있어요.
- 브로커 프로세스를 재시작해도 **캐시가 살아 있어요**(OS가 들고 있으니까요).
- 그래서 쓰기는 "파일 시스템에 바로 쓰되 **디스크 fsync는 강제하지 않는**" 방식이에요. `log.flush.interval.messages` 기본값이 Long 최댓값이라 사실상 앱 수준 fsync가 꺼져 있고, 내구성은 **복제**로 확보해요. (→ 3번, 4번)

**sendfile이 줄이는 복사**

| 단계 | 일반 read + write | sendfile |
|---|---|---|
| ① 디스크 → 페이지 캐시 | 복사 | 복사 (캐시에 있으면 생략) |
| ② 페이지 캐시 → 사용자 버퍼 | 복사 + 시스템 호출 `read` | **없음** |
| ③ 사용자 버퍼 → 소켓 버퍼 | 복사 + 시스템 호출 `write` | **없음** |
| ④ 소켓 버퍼 → NIC | 복사 | 복사 |

카프카 문서 표현으로 일반 경로는 "**복사 4번, 시스템 호출 2번**"이고, sendfile을 쓰면 페이지 캐시에서 네트워크로 바로 보내서 **NIC로 가는 마지막 복사만** 남아요. 이게 가능한 전제가 notes의 "메시지 형식을 생산자·브로커·소비자가 공유한다"예요. 브로커가 메시지를 **풀어 보거나 바꾸지 않으니** 파일 바이트를 그대로 소켓에 흘려보낼 수 있어요. (→ [notes.md 「메시지 자료구조」](notes.md#메시지-자료구조-message-data-structure))

**효과가 사라지는 경우**

| 상황 | 왜 |
|---|---|
| **TLS/SSL 사용** | 암호화가 사용자 공간 라이브러리에서 일어나서 커널이 파일을 바로 보낼 수 없어요. 카프카 문서도 SSL을 켜면 sendfile을 쓰지 않는다고 해요 |
| **뒤처진 소비자(lagging consumer)** | 오래된 데이터는 페이지 캐시에 없어 **디스크를 읽어요.** 이 읽기가 최신 데이터를 캐시에서 밀어내면 따라잡은 소비자들까지 느려질 수 있어요 (→ 11번 계층형 저장소의 동기) |
| **메모리 부족** | 다른 프로세스나 큰 JVM 힙이 메모리를 차지하면 페이지 캐시가 줄어요 |

카프카 문서는 소비자가 대부분 따라잡은 상태라면 **디스크 읽기가 거의 0**이 된다고 해요. 거꾸로 말하면 **"카프카가 빠르다"는 소비자가 꼬리(tail)를 읽을 때 이야기**예요.

> 💡 보충: 같은 이유로 카프카 운영 문서는 앱 수준 fsync 설정을 건드리지 말고 **기본값(OS 백그라운드 플러시)**을 쓰라고 권해요. fsync를 자주 하면 OS가 쓰기를 재정렬할 여지가 줄고, 대부분의 리눅스 파일 시스템에서 fsync가 그 파일 쓰기를 막아 지연이 생겨요.

(출처: [Kafka 문서: Design → Persistence, Efficiency](https://kafka.apache.org/44/design/design/), [Linux man page: sendfile(2)](https://man7.org/linux/man-pages/man2/sendfile.2.html), [IBM Developer: Efficient data transfer through zero copy](https://developer.ibm.com/articles/j-zerocopy/), [Kafka 문서: Hardware and OS → Application vs. OS Flush Management](https://kafka.apache.org/44/operations/hardware-and-os/))

---

## 3. ISR, 하이 워터마크, acks, min.insync.replicas는 어떻게 함께 동작하나요? 브로커가 몇 대 죽으면 쓰기가 멈추나요?

ISR의 뜻, ACK 0/1/all 비교, `min.insync.replicas` 한 줄 소개는 notes에 있어요. (→ [notes.md 「동기화된 사본」](notes.md#동기화된-사본-in-sync-replicas-isr))

여기서는 **네 개념이 맞물리는 방식**을 정리해요.

| 개념 | 누가 정하나 | 역할 |
|---|---|---|
| **LEO (Log End Offset)** | 각 사본 | 그 사본에 **다음에 쓸** 오프셋 |
| **ISR** | 리더가 관리, 컨트롤러가 메타데이터에 저장 | `replica.lag.time.max.ms`(기본 30초) 안에 리더를 따라온 사본 집합 |
| **하이 워터마크 (HW)** | 리더 | **ISR 전체가 가진** 오프셋의 경계. HW 앞까지가 "커밋됨" |
| **acks** | 생산자 | 언제 "성공" 응답을 받을지 (0 / 1 / all) |
| **min.insync.replicas** | 토픽·클러스터 설정 (기본 1) | `acks=all`일 때 **ISR이 최소 몇 개여야** 쓰기를 받을지 |

**핵심 규칙 세 가지**
1. **소비자는 HW 앞까지만 읽어요.** 리더에만 있고 아직 복제 안 된 메시지는 소비자에게 보이지 않아요. 그래야 리더가 죽어도 "읽었던 메시지가 사라지는" 일이 없어요.
2. **`acks=all`은 "ISR 전원"을 기다려요.** 복제 계수 3이어도 ISR이 1개로 줄어 있으면 리더 혼자 저장하고 성공을 줘요. 이걸 막는 게 `min.insync.replicas`예요. ISR이 이 값보다 작으면 `NotEnoughReplicas` 오류로 **쓰기를 거부**해요.
3. **`acks=1`이나 `0`은 `min.insync.replicas`와 상관없이 받아요.** 그래서 `min.insync.replicas`만 올리고 생산자를 `acks=1`로 두면 효과가 없어요.

```python
# (1) 복제 계수 3에서 min.insync.replicas와 죽은 브로커 수에 따라 acks=all 쓰기가 되는지 표로 봐요.
RF = 3
print("min.insync | 0대 죽음 | 1대 죽음 | 2대 죽음")
for min_isr in (1, 2, 3):
    row = []
    for down in (0, 1, 2):
        isr = RF - down                      # 죽은 브로커는 결국 ISR에서 빠져요
        row.append("쓰기 OK" if isr >= min_isr else "거부")
    print(f"{min_isr:>10} | " + " | ".join(row))

# (2) 하이 워터마크(HW): ISR 중 가장 느린 사본의 LEO(로그 끝 오프셋)까지만 커밋으로 봐요.
leo = {"leader": 16, "r2": 15, "r3": 14}     # 각 사본이 가진 다음 오프셋 (notes 그림과 같은 상황)
isr = {"leader", "r2", "r3"}
hw = min(leo[r] for r in isr)
print(f"\nHW = {hw} → 소비자는 오프셋 {hw - 1}까지만 읽을 수 있어요")

# (3) acks=1로 받은 메시지가 리더 장애 때 사라지는 과정
leader_log = list(range(16))                 # 0~15
follower_log = list(range(14))               # 0~13만 복제됨 (14, 15는 아직)
print("acks=1 응답을 받은 오프셋:", leader_log[-2:])
new_leader = follower_log                    # 리더가 죽고 r3가 새 리더가 됨
print("새 리더의 마지막 오프셋:", new_leader[-1], "→ 14, 15는 사라짐 (옛 리더가 돌아와도 새 리더에 맞춰 잘라냄)")
```

실행 결과:
```
min.insync | 0대 죽음 | 1대 죽음 | 2대 죽음
         1 | 쓰기 OK | 쓰기 OK | 쓰기 OK
         2 | 쓰기 OK | 쓰기 OK | 거부
         3 | 쓰기 OK | 거부 | 거부

HW = 14 → 소비자는 오프셋 13까지만 읽을 수 있어요
acks=1 응답을 받은 오프셋: [14, 15]
새 리더의 마지막 오프셋: 13 → 14, 15는 사라짐 (옛 리더가 돌아와도 새 리더에 맞춰 잘라냄)
```

**읽는 법**
- 표는 "복제 계수 3 + `min.insync.replicas=2`"가 왜 표준 조합인지 보여 줘요. **1대가 죽어도 쓰기가 계속되고**, 성공 응답을 받은 메시지는 **항상 2곳 이상**에 있어요. `min.insync.replicas=3`은 1대만 죽어도 쓰기가 멈추고, `1`은 사본 하나에만 있는 메시지를 성공으로 처리할 수 있어요.
- 세 번째 출력은 notes ACK 표의 "리더가 복제 전에 죽으면 유실"이 실제로 어떻게 일어나는지예요. 옛 리더가 돌아오면 새 리더 기준으로 **자기 로그 끝을 잘라내요(truncate).**

**쓰기가 멈추는 브로커 수 = RF − min.insync.replicas + 1** (위 표의 "거부"가 처음 나오는 칸이에요.)

> 💡 보충 (리더 에포크): 예전 카프카는 팔로워가 재시작할 때 **HW 기준으로** 로그를 잘라서, 특정 순서로 장애가 겹치면 커밋된 메시지가 사라지거나 사본끼리 내용이 달라지는 버그가 있었어요. 0.11부터는 리더가 바뀔 때마다 번호가 올라가는 **리더 에포크(leader epoch)**를 기준으로 잘라서 이 문제를 고쳤어요(KIP-101). Raft 합의 알고리즘에서 "임기(term)"가 하는 역할과 같아요.

> ⚠️ 주의: `acks=all` 성공은 "ISR의 **메모리(페이지 캐시)까지** 들어갔다"는 뜻이지 **디스크 fsync**를 뜻하지 않아요(→ 2번). 같은 데이터센터의 사본이 **동시에 전원을 잃으면** 확인받은 메시지도 사라질 수 있어요. 그래서 사본을 **랙·AZ에 나눠 배치**(`broker.rack`)하는 게 중요해요. (→ [notes.md 「브로커」](notes.md#브로커-broker))

(출처: [Kafka 문서: Design → Replication](https://kafka.apache.org/44/design/design/), [Kafka 문서: Broker Configs (min.insync.replicas, replica.lag.time.max.ms)](https://kafka.apache.org/44/configuration/broker-configs/), [Kafka 문서: Producer Configs (acks)](https://kafka.apache.org/44/configuration/producer-configs/), [KIP-101](https://cwiki.apache.org/confluence/display/KAFKA/KIP-101+-+Alter+Replication+Protocol+to+use+Leader+Epoch+rather+than+High+Watermark+for+Truncation))

---

## 4. ISR이 모두 죽으면 어떻게 되나요? 언클린 리더 선출(unclean leader election)과 ELR은 무엇인가요?

notes는 "사본이 모두 죽으면 데이터는 영영 사라진다"까지 말해요. (→ [notes.md 「브로커」](notes.md#브로커-broker)) 실제로는 **"누구를 새 리더로 세울지"**라는 선택이 하나 더 있어요.

**ISR 밖의 사본만 살아 있을 때 두 가지 선택**

| | 기다린다 (`unclean.leader.election.enable=false`, 기본값) | ISR 밖 사본을 리더로 (`true`) |
|---|---|---|
| **동작** | ISR에 있던 사본이 돌아올 때까지 파티션을 **쓸 수 없음** | 뒤처진 사본이 리더가 되고, 그 로그가 **새 정답**이 됨 |
| **대가** | **가용성** 손실. ISR 사본의 디스크가 망가졌다면 영원히 못 씀 | **확인받은 메시지 유실**. 옛 리더가 돌아오면 새 리더에 맞춰 잘라냄 |
| **어울리는 곳** | 결제, 주문 등 유실이 치명적인 토픽 | 로그·지표 수집처럼 **멈추는 것보다 조금 잃는 게 나은** 토픽 |

카프카 설계 문서는 이걸 "가용성과 일관성 사이의 단순한 트레이드오프"라고 하고, **어떤 정족수 방식에도 있는 딜레마**라고 해요. 6장 CAP에서 본 선택이 파티션 단위로 나타나는 거예요. (→ [6장 답변 3번](../Ch6/answers.md#3-cp와-ap-중-무엇을-고를지-어떻게-정하나요-예시는))

- 기본값은 **0.11.0부터 `false`**예요(KIP-106). 그 전에는 `true`였어요.
- 토픽마다 덮어쓸 수 있어요. KRaft에서는 동적으로 켜도 주기적 선출 스레드(기본 5분)가 돌 때 적용되니, 급하면 `kafka-leader-election.sh`의 unclean 옵션으로 바로 실행해요.

**ELR (Eligible Leader Replicas, KIP-966)**

ISR 방식에는 빈틈이 하나 있었어요. **"마지막 남은 사본"** 문제예요.
1. 다른 사본이 느려서 ISR에서 빠지고 리더 하나만 남아요.
2. 그 리더가 **비정상 종료**하면서 fsync 안 된 데이터를 잃어요. (→ 2번)
3. 재시작한 그 사본이 ISR 유일 멤버라 **다시 리더**가 되고, 다른 사본들이 그에 맞춰 잘라내면 커밋된 데이터가 **모든 사본에서** 사라져요.

ELR은 이렇게 막아요.
- **HW는 ISR 크기가 `min.insync.replicas` 이상일 때만 올라가요.** ("엄격한 min ISR" 규칙)
- 그러면 ISR에서 빠졌더라도 **HW까지는 확실히 가진** 사본이 생기는데, 컨트롤러가 이들을 **ELR**로 기록해요.
- 리더를 뽑을 때 ISR이 비어 있으면 **ELR 중에서** 고르니 데이터 유실 없이 복구돼요.

| 버전 | 상태 |
|---|---|
| 4.0 | 프리뷰. `eligible.leader.replicas.version=1`로 켜야 해요 |
| 4.1 이후 | **새 클러스터에서 기본 활성화** |

켜면 브로커 단위 `min.insync.replicas`가 없어지고 **클러스터 단위** 설정으로 옮겨가요. 기존 클러스터를 올리면서 켤 때 이 점을 확인해야 해요.

> 💡 보충: KIP-966은 2단계로 무작위 언클린 선출을 "가장 높은 리더 에포크, 그다음 가장 긴 로그"를 고르는 **결정적 복구(unclean recovery)**로 바꾸고 `unclean.recovery.strategy` 설정을 도입한다고 제안해요. 4.4 문서 기준으로 1단계(ELR)만 제공되고, 2단계가 어느 버전에 들어갈지는 아직 발표되지 않았어요.

(출처: [Kafka 문서: Design → Unclean leader election](https://kafka.apache.org/44/design/design/), [Kafka 문서: Broker Configs (unclean.leader.election.enable)](https://kafka.apache.org/44/configuration/broker-configs/), [KIP-106](https://cwiki.apache.org/confluence/display/KAFKA/KIP-106+-+Change+Default+unclean.leader.election.enabled+from+True+to+False), [Kafka 3.9 문서: Upgrade (0.11.0 변경 사항)](https://kafka.apache.org/39/getting-started/upgrade/), [KIP-966](https://cwiki.apache.org/confluence/display/KAFKA/KIP-966%3A+Eligible+Leader+Replicas), [Kafka 문서: Eligible Leader Replicas](https://kafka.apache.org/44/operations/eligible-leader-replicas/), [Kafka 4.0 릴리스 공지](https://kafka.apache.org/blog/2025/03/18/apache-kafka-4.0.0-release-announcement/))

---

## 5. KRaft는 ZooKeeper를 어떻게 대체했나요? 이 장의 "ZooKeeper에 메타데이터와 상태 저장" 설계와 무엇이 다른가요?

"4.0에서 ZooKeeper 모드 완전 제거, 메타데이터는 컨트롤러가 관리하는 내부 로그에 저장"과 "오프셋은 `__consumer_offsets` 토픽"이라는 정정은 notes 검토 블록에 있어요. (→ [notes.md 「주키퍼」](notes.md#주키퍼-zookeeper), [「상태 저장소」](notes.md#상태-저장소-state-storage))

**원서 설계와 현재 카프카 비교**

| 원서 설계의 구성요소 | 원서 | 현재 카프카 (4.x) |
|---|---|---|
| **메타데이터 저장소** | ZooKeeper | **KRaft 컨트롤러 쿼럼**이 관리하는 메타데이터 로그 (`__cluster_metadata`) |
| **상태 저장소** (소비자 오프셋) | ZooKeeper | 일반 브로커의 내부 토픽 **`__consumer_offsets`** (컴팩션 토픽) |
| **조정 서비스** (브로커 탐색, 리더 선출) | ZooKeeper | **활성 컨트롤러**. 브로커는 컨트롤러에 heartbeat를 보내고 메타데이터를 받아요 |
| **소비자 그룹 코디네이터** | 브로커 | 브로커 (같음) |

**KRaft의 구조**
- 서버마다 `process.roles`로 역할을 정해요: `broker`, `controller`, 또는 둘 다(`broker,controller`, "결합 모드"). 결합 모드는 개발 환경처럼 작은 곳에 쓰고, 운영에서는 컨트롤러를 따로 두는 게 권장돼요. 컨트롤러가 브로커와 격리되지 않기 때문이에요.
- 컨트롤러는 보통 **3대 또는 5대**를 둬요. **과반이 살아 있어야** 동작하니 3대면 1대, 5대면 2대 장애를 견뎌요. 컨트롤러 하나가 **활성(active)**이고 나머지는 대기(hot standby)예요.
- 메타데이터 변경(토픽 생성, 리더 변경, ISR 변경)은 **Raft로 복제되는 로그의 레코드**예요. 브로커는 이 로그를 따라 읽어서 자기 메타데이터 캐시를 갱신해요.

**왜 바꿨나요?**

| ZooKeeper 시절의 문제 | KRaft에서 |
|---|---|
| **시스템 두 개**를 배포·보안 설정·모니터링해야 했어요 | 카프카 하나로 끝나요 |
| 컨트롤러가 바뀌면 새 컨트롤러가 ZooKeeper에서 **전체 메타데이터를 다시 읽어야** 해서, 파티션이 많으면 장애 조치가 느렸어요 | 대기 컨트롤러가 이미 로그를 따라 읽고 있어서 **바로 이어받아요** |
| 메타데이터 전파가 RPC 위주라 브로커마다 상태가 어긋날 수 있었어요 | 모든 브로커가 **같은 로그를 오프셋 순서대로** 읽어요. "지금 어디까지 반영했나"가 숫자 하나로 보여요 |

**설계 사상:** 카프카는 메타데이터마저 **"복제되는 로그"**로 다뤄요. 이 장의 핵심 자료구조(추가 전용 로그 + 오프셋)를 자기 자신의 메타데이터 관리에 다시 쓴 셈이에요.

**업그레이드 주의:** 4.0 이상은 KRaft만 지원해요. ZooKeeper 모드 클러스터는 **3.x에서 먼저 KRaft로 마이그레이션**한 뒤에 4.0으로 올릴 수 있어요. KRaft 클러스터라도 3.3 미만이면 3.9로 먼저 올리라고 권해요.

> 💡 면접 팁: 원서처럼 "ZooKeeper(또는 etcd)에 메타데이터를 둔다"고 말해도 설계로는 틀리지 않아요. 다만 "**자주 바뀌는 소비자 오프셋은 ZooKeeper에 두지 않는다**"는 점과 "요즘 카프카는 Raft 기반 내장 쿼럼을 쓴다"는 점을 덧붙이면 좋아요.

(출처: [KIP-500](https://cwiki.apache.org/confluence/display/KAFKA/KIP-500%3A+Replace+ZooKeeper+with+a+Self-Managed+Metadata+Quorum), [Kafka 문서: Operations → KRaft](https://kafka.apache.org/44/operations/kraft/), [Kafka 4.0 업그레이드 노트](https://kafka.apache.org/40/getting-started/upgrade/), [Kafka 4.0 릴리스 공지](https://kafka.apache.org/blog/2025/03/18/apache-kafka-4.0.0-release-announcement/))

---

## 6. 소비자 재조정은 왜 문제가 되나요? eager, cooperative, 정적 멤버십, 새 프로토콜(KIP-848)은 어떻게 다른가요?

재조정이 일어나는 조건, 코디네이터·그룹 리더의 역할, JoinGroup/SyncGroup 흐름은 notes에 있어요. (→ [notes.md 「소비자 재조정」](notes.md#소비자-재조정-consumer-rebalancing))

**문제는 "stop-the-world"예요.** notes 사례 1의 흐름(모두 다시 가입 → 리더가 계획 → 배포)은 **eager** 방식이에요. 다시 가입하기 전에 **모든 소비자가 자기 파티션을 전부 반납**해요. 그 사이 그룹 전체가 소비를 멈춰요. 소비자 100명 그룹에서 한 명이 재시작해도 100명이 다 멈춰요.

```python
# 파티션 6개를 A, B, C가 2개씩 맡고 있을 때 D가 들어오면, 소비가 멈추는 파티션은 몇 개일까요?
before = {"A": [0, 1], "B": [2, 3], "C": [4, 5]}
members = ["A", "B", "C", "D"]

def balanced_sticky(before, members, n_partitions=6):
    """기존 배정을 최대한 유지하면서 개수만 고르게 맞춰요 (Sticky 계열의 핵심 아이디어)"""
    quota = {m: n_partitions // len(members) + (i < n_partitions % len(members))
             for i, m in enumerate(members)}
    after = {m: list(before.get(m, []))[:quota[m]] for m in members}
    spare = [p for m in before for p in before[m] if p not in after[m]]
    for m in members:
        while len(after[m]) < quota[m]:
            after[m].append(spare.pop(0))
    return after

after = balanced_sticky(before, members)
moved = [p for m in members for p in after[m] if p not in before.get(m, [])]

print("새 배정:", after)
print("eager: 재조정 동안 6개 파티션 전부 반납 → 전체 소비 중단")
print(f"cooperative: 주인이 바뀌는 파티션 {moved}만 반납 → 나머지 {6 - len(moved)}개는 계속 소비")
```

실행 결과:
```
새 배정: {'A': [0, 1], 'B': [2, 3], 'C': [4], 'D': [5]}
eager: 재조정 동안 6개 파티션 전부 반납 → 전체 소비 중단
cooperative: 주인이 바뀌는 파티션 [5]만 반납 → 나머지 5개는 계속 소비
```

**네 가지 방식 비교**

| 방식 | 도입 | 핵심 아이디어 | 효과 |
|---|---|---|---|
| **Eager** | 처음부터 | 전원 반납 → 재배정 | 단순하지만 매번 전체 중단 |
| **정적 멤버십 (static membership)** | 2.3 (KIP-345) | 소비자에 고정 ID(`group.instance.id`)를 줘요. 재시작해도 **세션 타임아웃 안에 돌아오면 같은 멤버**로 보고 재조정을 안 해요 | 롤링 재시작, 쿠버네티스 파드 재생성 때 재조정 자체를 없애요 |
| **Cooperative (점진적)** | 2.4 (KIP-429) | **옮겨야 하는 파티션만** 반납해요. 두 번의 짧은 재조정으로 나눠 처리 | 나머지 파티션은 재조정 중에도 계속 소비 |
| **새 프로토콜 (KIP-848)** | 4.0 GA | 배정을 **브로커(그룹 코디네이터)가 계산**하고, heartbeat로 소비자마다 **따로따로** 바뀐 것만 전달해요. 그룹 전체가 맞춰 기다리는 전역 동기화 장벽(barrier)이 없어요 | 재조정 시간이 크게 줄고 클라이언트가 단순해져요 |

**KIP-848을 쓸 때 알아둘 것** (4.4 문서 기준)
- 서버 쪽은 4.0부터 자동으로 켜져 있지만, 소비자는 여전히 **`group.protocol=consumer`를 직접 설정**해야 해요. 기본값은 아직 `classic`이에요.
- 배정 전략도 서버가 정해요. 기본 제공은 `uniform`(기본값)과 `range`이고, 기존 `CooperativeSticky`/`Sticky`/`RoundRobin`은 `uniform`, `Range`는 `range`에 대응해요.
- `session.timeout.ms`, `heartbeat.interval.ms`, `partition.assignment.strategy` 클라이언트 설정은 더 이상 쓸 수 없고, 브로커 설정(`group.consumer.session.timeout.ms` 기본 45초, `group.consumer.heartbeat.interval.ms` 기본 5초)으로 옮겨가요.
- 4.3에서 클래식 프로토콜 사용 시 경고를 남기기 시작했어요(KIP-1274 1단계). 앞으로 폐기될 예정이에요.
- 그룹이 **비어 있으면** 클래식 ↔ 새 프로토콜로 자동 변환돼요. 운영 중 무중단 전환 경로도 문서에 있어요.

**클래식 프로토콜을 계속 쓴다면 실무 기본값**
- 클래식 소비자의 기본 `partition.assignment.strategy`는 3.0부터 `[RangeAssignor, CooperativeStickyAssignor]`예요. 처음엔 Range로 동작하고, **롤링 재시작 한 번**으로 Range를 빼면 cooperative로 넘어가요.
- 오래 걸리는 처리가 있으면 `max.poll.interval.ms`(poll 사이 최대 간격)를 넘지 않게 `max.poll.records`(기본 500)를 줄여요. 넘으면 "죽은 소비자"로 보고 재조정이 일어나요. 처리 시간이 들쭉날쭉해서 생기는 **재조정 폭풍**의 흔한 원인이에요.

(출처: [Kafka 문서: Consumer Rebalance Protocol](https://kafka.apache.org/44/operations/consumer-rebalance-protocol/), [KIP-848](https://cwiki.apache.org/confluence/display/KAFKA/KIP-848%3A+The+Next+Generation+of+the+Consumer+Rebalance+Protocol), [KIP-345](https://cwiki.apache.org/confluence/display/KAFKA/KIP-345%3A+Introduce+static+membership+protocol+to+reduce+consumer+rebalances), [KIP-429](https://cwiki.apache.org/confluence/display/KAFKA/KIP-429%3A+Kafka+Consumer+Incremental+Rebalance+Protocol), [Kafka 3.9 문서: Upgrade (2.3, 2.4, 3.0 변경 사항)](https://kafka.apache.org/39/getting-started/upgrade/), [Kafka 4.3 릴리스 공지](https://kafka.apache.org/blog/2026/05/22/apache-kafka-4.3.0-release-announcement/), [Kafka 문서: Consumer Configs](https://kafka.apache.org/44/configuration/consumer-configs/))

---

## 7. 오프셋 커밋은 언제, 어떻게 해야 하나요? 자동 커밋은 안전한가요?

"처리와 커밋의 순서가 전달 방식을 정한다"(먼저 커밋 = 최대 한 번, 처리 후 커밋 = 최소 한 번)는 notes에 있어요. (→ [notes.md 「메시지 전달 방식」](notes.md#메시지-전달-방식-data-delivery-semantics)) 소비자 쪽 멱등성 만드는 법은 1장 답변에 있어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))

**커밋 방법 비교**

| 방법 | 동작 | 장점 | 주의 |
|---|---|---|---|
| **자동 커밋** (`enable.auto.commit=true`, 기본값) | `auto.commit.interval.ms`(기본 5초)마다 **poll로 받은 위치**를 커밋해요 | 코드가 간단 | 아래 참고 |
| **동기 커밋** (`commitSync`) | 커밋 응답까지 기다려요. 실패하면 재시도 | 확실 | 커밋마다 지연이 생겨요 |
| **비동기 커밋** (`commitAsync`) | 기다리지 않아요 | 빠름 | 실패해도 재시도하지 않아요(늦게 도착한 옛 커밋이 새 커밋을 덮을 수 있어서). 보통 평소엔 async, **종료·재조정 직전엔 sync**로 섞어요 |
| **외부 저장소에 함께 저장** | 처리 결과와 오프셋을 **같은 DB 트랜잭션**에 저장하고, 시작할 때 `seek`로 그 위치부터 읽어요 | 외부 DB 기준 **정확히 한 번** | 재조정 리스너에서 위치를 직접 관리해야 해요 |

**자동 커밋은 안전한가요?** 자동 커밋은 **다음 `poll()` 호출 때** 이전 poll에서 받은 위치를 커밋해요. 그래서 **받은 메시지를 poll 루프 안에서 다 처리하고 나서 다음 poll을 부르는** 일반적인 코드라면 **최소 한 번**이 돼요. 위험한 건 이런 경우예요.
- 받은 메시지를 **다른 스레드나 내부 큐로 넘기고** 바로 다음 poll을 부르면, 처리가 끝나기 전에 커밋돼서 **유실**될 수 있어요.
- 반대로 5초 사이에 소비자가 죽으면 마지막 커밋 이후 처리한 것은 **다시 처리**돼요. (중복, 최소 한 번의 정상 동작)

**커밋 관련해서 자주 놓치는 설정**

| 설정 | 기본값 | 의미 |
|---|---|---|
| `auto.offset.reset` | `latest` | 커밋된 오프셋이 **없거나 보관 기간이 지나 사라졌을 때** 어디서 시작할지. `latest`면 그동안 쌓인 메시지를 **건너뛰어요.** 처음 붙는 그룹이 과거 데이터를 다 읽어야 하면 `earliest`로 해요. 4.x에는 `by_duration:<기간>`도 있어요 |
| `offsets.retention.minutes` (브로커) | 10080(7일) | 그룹이 **비어 있는 상태로** 이 시간이 지나면 커밋된 오프셋이 지워져요. 2.0부터 1일에서 7일로 늘었어요(KIP-186). 주말 내내 꺼져 있던 배치 소비자가 월요일에 `latest`로 시작해 **주말치 데이터를 건너뛰는** 사고가 여기서 나요 |

**되감기(재처리):** 카프카의 장점인 "다시 읽기"는 오프셋을 옮기는 것뿐이에요. 그룹을 멈추고 `kafka-consumer-groups.sh --reset-offsets --to-datetime ...`(또는 `--to-earliest`, `--shift-by` 등)로 옮겨요. 버그 수정 후 어제 데이터를 다시 처리할 때 써요. 이때 **소비자가 멱등해야** 결과가 망가지지 않아요.

(출처: [Kafka 문서: Consumer Configs](https://kafka.apache.org/44/configuration/consumer-configs/), [Kafka 문서: Broker Configs (offsets.retention.minutes)](https://kafka.apache.org/44/configuration/broker-configs/), [Kafka 3.9 문서: Upgrade (2.0 변경 사항, KIP-186)](https://kafka.apache.org/39/getting-started/upgrade/), [Kafka 문서: Basic Kafka Operations → Managing Consumer Groups](https://kafka.apache.org/44/operations/basic-kafka-operations/), [Kafka 문서: Design → Message Delivery Semantics](https://kafka.apache.org/44/design/design/))

---

## 8. 카프카의 "정확히 한 번"은 어떻게 구현되나요? 멱등 생산자와 트랜잭션은 각각 무엇을 막나요?

멱등 생산자·트랜잭션·`read_committed`의 개요와 "외부 DB에 쓰면 직접 멱등 처리해야 한다"는 한계는 notes 보충에 있어요. (→ [notes.md 「정확히 한 번」](notes.md#정확히-한-번-exactly-once)) 알림처럼 외부 서비스로 나가는 경우 왜 끝까지 못 막는지는 10장 답변에 있어요. (→ [10장 답변 4번](../Ch10/answers.md#4-알림을-정확히-한-번-보낼-수-있나요-이벤트-id와-멱등성-키로-중복을-어떻게-줄이나요))

여기서는 **두 장치가 막는 구간이 다르다**는 점을 보여 줘요.

| 장치 | 막는 중복/불일치 | 범위 |
|---|---|---|
| **멱등 생산자** | 생산자 **재시도**로 같은 배치가 두 번 저장되는 것 | 생산자 세션 하나 × 파티션 하나 |
| **트랜잭션** | 여러 파티션 쓰기와 오프셋 커밋 중 **일부만 반영**되는 것, 죽었다 살아난 생산자(좀비)의 쓰기 | 여러 파티션 + 소비자 오프셋 |

**멱등 생산자의 원리**

생산자는 시작할 때 브로커에서 **생산자 ID(PID)**와 **에포크**를 받고, 파티션마다 배치에 **0부터 1씩 늘어나는 시퀀스 번호**를 붙여요. 브로커는 (PID, 파티션)별 마지막 시퀀스를 기억해요.

```python
# 멱등 생산자: 브로커가 (생산자 ID, 파티션)별 마지막 시퀀스 번호를 기억해 재시도 중복을 걸러요.
class Partition:
    def __init__(self, idempotent):
        self.log, self.last_seq, self.idempotent = [], {}, idempotent
    def append(self, pid, seq, value):
        if self.idempotent:
            last = self.last_seq.get(pid, -1)
            if seq <= last:
                return "중복 → 저장 안 하고 성공 응답"
            if seq != last + 1:
                return "순서 어긋남 → OutOfOrderSequence 오류"
            self.last_seq[pid] = seq
        self.log.append(value)
        return "저장"

for idem in (False, True):
    p = Partition(idem)
    p.append(pid=7, seq=0, value="주문-A")
    # seq=1을 보냈는데 응답이 네트워크에서 사라짐 → 생산자가 같은 배치를 재시도
    p.append(pid=7, seq=1, value="주문-B")
    retry = p.append(pid=7, seq=1, value="주문-B")
    gap = p.append(pid=7, seq=3, value="주문-D")   # seq=2가 빠진 채 도착
    print(f"멱등성 {'켬' if idem else '끔'}: 로그={p.log}, 재시도 결과={retry}, seq 3 결과={gap}")
```

실행 결과:
```
멱등성 끔: 로그=['주문-A', '주문-B', '주문-B', '주문-D'], 재시도 결과=저장, seq 3 결과=저장
멱등성 켬: 로그=['주문-A', '주문-B'], 재시도 결과=중복 → 저장 안 하고 성공 응답, seq 3 결과=순서 어긋남 → OutOfOrderSequence 오류
```

- 재시도된 seq 1은 "이미 받은 것"이라 다시 쓰지 않아요. 생산자는 성공으로 처리해요.
- seq 2를 건너뛴 seq 3은 **순서 어긋남**으로 거부돼요. 그래서 멱등성을 켜면 재시도해도 **파티션 안 순서가 지켜져요.**
- 브로커는 생산자당 **최근 배치 5개**까지만 기억해요. 그래서 멱등성에는 `max.in.flight.requests.per.connection ≤ 5`, `acks=all`, `retries > 0`이 필요해요. 3.0부터 생산자 기본값이 이 조합이에요(notes 보충의 KIP-679).
- 한계: PID는 생산자 **프로세스가 재시작하면 새로 받아요.** 앱이 죽었다 살아나 같은 메시지를 다시 `send()`하면 멱등 생산자는 못 막아요. 그건 트랜잭션(고정 `transactional.id`)이나 메시지 키 기반 중복 제거의 몫이에요.

**트랜잭션의 원리 (읽기 → 처리 → 쓰기)**

1. 생산자에 고정 `transactional.id`를 줘요. 재시작하면 같은 ID로 **에포크를 올려서** 옛 인스턴스(좀비)의 쓰기를 막고, 끝나지 않은 옛 트랜잭션은 중단시켜요.
2. **트랜잭션 코디네이터**(브로커)가 트랜잭션 상태를 내부 토픽 `__transaction_state`에 기록해요.
3. 출력 토픽에 쓰고, `sendOffsetsToTransaction`으로 **입력 토픽의 오프셋 커밋도 같은 트랜잭션**에 넣어요. 오프셋도 `__consumer_offsets` 토픽에 쓰는 메시지라서 가능한 일이에요.
4. 커밋하면 관련 파티션마다 **커밋/중단 마커(control record)**가 써져요.
5. `isolation.level=read_committed` 소비자는 **LSO(Last Stable Offset, 아직 열린 트랜잭션의 첫 오프셋 바로 앞)**까지만 받아요. 중단된 트랜잭션의 메시지는 걸러져요.

**알아둘 점**
- 기본 `isolation.level`은 `read_uncommitted`예요. 트랜잭션을 쓰는데 소비자 설정을 안 바꾸면 **중단된 메시지까지 읽어요.**
- `read_committed` 소비자는 열린 트랜잭션이 끝날 때까지 그 뒤 메시지를 못 받아요. 트랜잭션이 길면 **지연이 늘어요**(`transaction.timeout.ms` 기본 1분, 브로커 상한 15분).
- 카프카 문서 권장: 재조정과 함께 쓰려면 **소비자 인스턴스마다 생산자 하나**를 둬요. 2.5부터는 KIP-447 덕분에 소비자 그룹 메타데이터로 좀비를 막아서 이 구성이 더 쉬워졌어요.
- 문서는 직접 구현하기보다 **Kafka Streams**를 쓰는 게 가장 쉬운 길이라고 해요. Streams에서는 `processing.guarantee=exactly_once_v2` 설정 하나로 켜져요.

(출처: [KIP-98](https://cwiki.apache.org/confluence/display/KAFKA/KIP-98+-+Exactly+Once+Delivery+and+Transactional+Messaging), [KIP-447](https://cwiki.apache.org/confluence/display/KAFKA/KIP-447%3A+Producer+scalability+for+exactly+once+semantics), [Confluent: Simplified, Robust Exactly-Once Semantics in Kafka 2.5](https://www.confluent.io/blog/simplified-robust-exactly-one-semantics-in-kafka-2-5/), [Kafka 문서: Design → Message Delivery Semantics, Using Transactions](https://kafka.apache.org/44/design/design/), [Kafka 문서: Producer Configs (enable.idempotence, max.in.flight.requests.per.connection)](https://kafka.apache.org/44/configuration/producer-configs/), [Kafka 문서: Consumer Configs (isolation.level)](https://kafka.apache.org/44/configuration/consumer-configs/), [Kafka Streams 문서: Configuring a Streams Application](https://kafka.apache.org/44/streams/developer-guide/config-streams/))

---

## 9. 파티션 수는 어떻게 정하나요? 키 선택, 핫 파티션, 파티션 추가 시 순서 문제는 어떻게 다루나요?

파티션 키로 같은 키의 순서를 지킨다는 점, 키가 몰리면 핫 파티션이 생긴다는 점, 파티션을 늘리면 키 매핑이 바뀐다는 함정은 notes 검토·보충에 있어요. (→ [notes.md 「토픽, 파티션, 브로커」](notes.md#토픽-파티션-브로커-topics-partitions-and-brokers), [「파티션」](notes.md#파티션-partition))

**파티션 수 공식 (Jun Rao, 2015)**

> 목표 처리량 t, 파티션 하나의 생산 처리량 p, 소비 처리량 c를 **직접 측정**했다면 → 파티션 수 ≥ **max(t/p, t/c)**

- 소비 처리량 c는 **소비자 애플리케이션 로직**에 달려 있어서 보통 p보다 작아요. DB에 쓰는 소비자라면 파티션 하나가 초당 몇 MB밖에 못 낼 수 있어요.
- 그룹 안 소비자 수 ≤ 파티션 수이니(notes), **파티션 수가 소비 병렬도의 상한**이에요.
- 같은 글은 키 순서 때문에 나중에 늘리기 어려우니 **1~2년 뒤 예상 처리량 기준으로 조금 넉넉하게** 잡으라고 해요.

**너무 많으면 생기는 비용**: 파티션마다 파일 핸들, 생산자 버퍼(파티션별 배치), 복제 스레드 부담이 늘어요. 같은 글의 2015년 기준 권고(브로커당 2,000~4,000개, 클러스터당 수만 개)는 **ZooKeeper 시절 컨트롤러가 리더 선출을 하나씩 처리하던 구조** 때문이었어요. KRaft에서는 장애 조치 부담이 줄었지만, 파일·메모리·복제 비용은 여전해요.

**키는 어떻게 파티션이 되나요?**

| 경우 | 기본 동작 |
|---|---|
| 파티션을 직접 지정 | 그 파티션 |
| 키가 있음 | `toPositive(murmur2(키 바이트)) % 파티션 수` |
| 키가 없음 | **스티키 파티셔너**: 한 파티션에 `batch.size`만큼 채운 뒤 다음 파티션으로 바꿔요. 2.4(KIP-480)에서 도입, 3.3(KIP-794)에서 느린 브로커 쪽으로 몰리는 문제를 고쳤어요 |

notes의 "메시지가 파티션에 고르게 분산"은 키가 없을 때 **배치 단위로** 고르게 퍼진다는 뜻이에요. 메시지 하나하나를 라운드 로빈하면 배치가 작아져서 이렇게 바뀌었어요.

```python
# 키 → 파티션 배정. 카프카는 murmur2 해시를 쓰지만, 여기서는 표준 라이브러리 md5로 원리만 보여요.
import hashlib
from collections import Counter

def partition_for(key, n):
    return int.from_bytes(hashlib.md5(key.encode()).digest()[:4], "big") % n

users = [f"user-{i}" for i in range(10_000)]

# (1) 파티션 수를 6 → 8로 늘리면 키가 얼마나 다른 파티션으로 옮겨 가나?
moved = sum(partition_for(u, 6) != partition_for(u, 8) for u in users)
print(f"6→8 파티션: 키 {moved / len(users):.0%}가 다른 파티션으로 이동 (그 키의 순서가 섞일 수 있음)")
moved = sum(partition_for(u, 6) != partition_for(u, 12) for u in users)
print(f"6→12 파티션: 키 {moved / len(users):.0%}가 이동 (배수로 늘려도 절반은 옮겨 감)")

# (2) 핫 키: 전체 메시지의 30%가 한 판매자(seller-1)에게서 온다면?
events = ["seller-1"] * 3000 + [f"seller-{i}" for i in range(2, 7002)]
load = Counter(partition_for(k, 6) for k in events)
avg = len(events) / 6
print("파티션별 메시지 수:", [load[p] for p in range(6)])
print(f"가장 바쁜 파티션은 평균의 {max(load.values()) / avg:.1f}배")

# (3) 키에 접미사를 붙여 나누면(salting) 부하는 퍼지지만 seller-1의 전체 순서는 포기해요.
salted = [f"{k}#{i % 4}" if k == "seller-1" else k for i, k in enumerate(events)]
load = Counter(partition_for(k, 6) for k in salted)
print(f"seller-1을 4갈래로 나눈 뒤 가장 바쁜 파티션: 평균의 {max(load.values()) / avg:.1f}배")
```

실행 결과:
```
6→8 파티션: 키 75%가 다른 파티션으로 이동 (그 키의 순서가 섞일 수 있음)
6→12 파티션: 키 49%가 이동 (배수로 늘려도 절반은 옮겨 감)
파티션별 메시지 수: [1167, 1163, 1157, 1185, 1152, 4176]
가장 바쁜 파티션은 평균의 2.5배
seller-1을 4갈래로 나눈 뒤 가장 바쁜 파티션: 평균의 1.6배
```

**읽는 법**
- 6 → 8로 늘리면 키 **75%**가 이사해요. 배수(6 → 12)로 늘려도 절반이 옮겨 가요. 이사한 키는 "옛 파티션에 남은 메시지"와 "새 파티션의 메시지"를 다른 소비자가 동시에 처리할 수 있어서 **순서가 섞여요**.
- 한 판매자가 30%를 차지하면 그 파티션이 평균의 2.5배를 받아요. 파티션을 아무리 늘려도 **키 하나는 파티션 하나**라서 해결되지 않아요.
- 접미사로 키를 나누면(salting) 부하가 퍼지지만, 그 판매자 메시지의 **전체 순서는 포기**해요. 4갈래 중 둘이 같은 파티션에 떨어져 1.6배가 남은 것도 해시 분산의 현실이에요.

**순서를 지키면서 파티션을 늘려야 한다면**
1. **새 토픽**을 원하는 파티션 수로 만들고, 생산자를 새 토픽으로 전환해요.
2. 소비자는 **옛 토픽을 끝까지 다 읽은 뒤** 새 토픽을 읽어요. (키별 순서는 "옛 토픽 → 새 토픽"으로 유지)
3. 이게 번거로워서 처음부터 넉넉하게 잡는 거예요.

**좋은 파티션 키의 조건**: ① 순서가 필요한 단위와 같아야 하고(주문 이벤트면 `order_id`), ② 값 종류가 파티션 수보다 **훨씬 많아야** 하고, ③ 특정 값에 몰리지 않아야 해요. 1장의 샤딩 키 조건과 같아요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은)) 채팅처럼 "채널 안 순서"만 필요하면 채널 ID가 키예요. (→ [12장 답변 8번](../Ch12/answers.md#8-메시지-순서는-어떻게-보장하나요-채널별-순번은-어떻게-만들고-순서가-뒤바뀌어-도착하면-어떻게-하나요))

(출처: [Confluent: How to choose the number of topics/partitions in a Kafka cluster? (Jun Rao, 2015)](https://www.confluent.io/blog/how-choose-number-topics-partitions-kafka-cluster/), [Kafka 소스: BuiltInPartitioner.java](https://github.com/apache/kafka/blob/trunk/clients/src/main/java/org/apache/kafka/clients/producer/internals/BuiltInPartitioner.java), [KIP-480](https://cwiki.apache.org/confluence/display/KAFKA/KIP-480%3A+Sticky+Partitioner), [KIP-794](https://cwiki.apache.org/confluence/display/KAFKA/KIP-794%3A+Strictly+Uniform+Sticky+Partitioner), [Kafka 문서: Producer Configs (partitioner.class)](https://kafka.apache.org/44/configuration/producer-configs/))

---

## 10. 보관 기간(retention)은 실제로 어떻게 동작하나요? 로그 컴팩션(log compaction)은 무엇인가요?

요구사항의 "2주 보관"과 "오래된 데이터 삭제(truncate)"는 notes에 있어요. (→ [notes.md 「기능 요구사항」](notes.md#기능-요구사항-functional-requirements))

**삭제 정책 (`cleanup.policy=delete`, 기본값)**

| 설정 | 기본값 | 의미 |
|---|---|---|
| `retention.ms` | 7일 | 이보다 오래된 **세그먼트**를 지워요. 요구사항대로라면 14일(1209600000)로 바꿔요 |
| `retention.bytes` | -1 (무제한) | **파티션당** 크기 상한. 넘으면 가장 오래된 세그먼트부터 지워요 |

**정확히 7일 뒤에 지워지지 않는 이유**
- 삭제 단위가 **세그먼트**예요. 세그먼트 안 **가장 큰 타임스탬프**가 기준이라, 세그먼트의 마지막 메시지까지 기간이 지나야 통째로 지워져요.
- **활성 세그먼트는 지우지 않아요.** 트래픽이 적은 토픽은 세그먼트가 1GiB까지 안 차서 `log.roll.hours`(7일)가 지나야 굴러가요. 그러면 보관 7일 설정에서도 데이터가 **최대 약 14일** 남을 수 있어요. 개인정보 삭제 기한처럼 엄격해야 하면 `segment.ms`를 줄여요.
- 보관 기간 검사도 주기적으로 돌아요(`log.retention.check.interval.ms`).

**로그 컴팩션 (`cleanup.policy=compact`)**

시간이 아니라 **키 기준**으로 정리해요. **키마다 마지막 값만 남겨요.** "사용자별 최신 주소", "계좌별 최신 잔액"처럼 **현재 상태**를 담은 토픽에 써요. 카프카 자신도 `__consumer_offsets`(그룹·파티션별 최신 오프셋)에 써요.

```python
# 로그 컴팩션: 키마다 "마지막 값"만 남기고, 값이 None(툼스톤)이면 그 키를 지워요.
log = [  # (오프셋, 키, 값)
    (0, "user-1", "서울"), (1, "user-2", "부산"), (2, "user-1", "대전"),
    (3, "user-3", "광주"), (4, "user-2", None),   (5, "user-1", "인천"),
    (6, "user-4", "울산"),                          # ← 아직 컴팩션 안 된 활성 구간
]
active_start = 6   # 활성 세그먼트(가장 최근 쓰기 중인 부분)는 정리 대상에서 빠져요

def compact(log, active_start, drop_tombstones):
    last = {}
    for off, k, v in log:
        if off < active_start:
            last[k] = off                        # 키별 마지막 오프셋
    kept = []
    for off, k, v in log:
        if off >= active_start:
            kept.append((off, k, v)); continue
        if last[k] != off:
            continue                             # 더 새로운 값이 있으면 버림
        if v is None and drop_tombstones:
            continue                             # delete.retention.ms가 지난 툼스톤은 제거
        kept.append((off, k, v))
    return kept

print("컴팩션 1회차:", compact(log, active_start, drop_tombstones=False))
print("툼스톤 보관 기간 후:", compact(log, active_start, drop_tombstones=True))
print("오프셋은 그대로라서 중간이 비어 있어요 → 소비자는 '다음 오프셋'으로 건너뛰며 읽어요")
```

실행 결과:
```
컴팩션 1회차: [(3, 'user-3', '광주'), (4, 'user-2', None), (5, 'user-1', '인천'), (6, 'user-4', '울산')]
툼스톤 보관 기간 후: [(3, 'user-3', '광주'), (5, 'user-1', '인천'), (6, 'user-4', '울산')]
오프셋은 그대로라서 중간이 비어 있어요 → 소비자는 '다음 오프셋'으로 건너뛰며 읽어요
```

**읽는 법**
- user-1의 서울·대전은 지워지고 인천만 남아요. 처음부터 읽은 소비자는 **모든 키의 최신 상태**를 복원할 수 있어요.
- 값이 null인 메시지(**툼스톤**)는 "이 키 삭제"예요. 툼스톤 자체도 `delete.retention.ms`(기본 1일) 뒤에 지워져요. 그 전에 소비자가 읽어야 "삭제됐다"는 걸 알 수 있어요.
- **오프셋은 바뀌지 않아요.** 그래서 컴팩션 토픽은 오프셋에 빈 곳이 생겨요.

| 설정 | 기본값 | 의미 |
|---|---|---|
| `min.cleanable.dirty.ratio` | 0.5 | 아직 정리 안 된 부분이 50%를 넘으면 정리 대상 |
| `min.compaction.lag.ms` | 0 | 쓰고 나서 최소 이 시간은 정리하지 않음 |
| `delete.retention.ms` | 1일 | 툼스톤 보관 시간 |

`cleanup.policy=compact,delete`로 둘을 함께 쓸 수도 있어요. 키별 최신 값만 남기되 너무 오래된 건 지워요.

> 💡 보충: 컴팩션은 이 장의 "메시지는 수정·삭제가 없다"는 전제의 예외예요. 그래서 원서 설계에는 없어요. 다만 정리할 때도 기존 파일을 고치지 않고 **새 세그먼트를 만들어 바꿔 끼워요**(추가 디스크는 세그먼트 하나 분량). 6장 LSM 트리의 컴팩션과 같은 방식이에요. (→ [6장 답변 15번](../Ch6/answers.md#15-컴팩션은-왜-필요하고-어떤-전략이-있나요-삭제는-어떻게-처리하나요))

(출처: [Kafka 문서: Topic Configs](https://kafka.apache.org/44/configuration/topic-configs/), [Kafka 문서: Broker Configs](https://kafka.apache.org/44/configuration/broker-configs/), [Kafka 문서: Implementation → Log (Deletes)](https://kafka.apache.org/44/implementation/log/), [Kafka 문서: Design → Log Compaction](https://kafka.apache.org/44/design/design/))

---

## 11. 계층형 저장소(Tiered Storage)는 무엇이고, 이 장의 "이력 데이터 아카이브"와 어떻게 다른가요?

notes 마무리에 "오래된 메시지를 HDFS·S3에 백업"과 "KIP-405, 3.6 early access, 3.9 production-ready" 보충이 있어요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-wrap-up))

**동기:** 카프카 데이터는 대부분 **꼬리 읽기**(최신 데이터)로 소비되고 페이지 캐시에서 나가요(→ 2번). 오래된 데이터는 재처리나 장애 복구 때만 가끔 읽혀요. 그런데 보관 기간을 늘리면 **브로커 디스크**를 그만큼 사야 하고, 브로커를 추가·교체할 때 옮길 데이터도 늘어요.

**구조**

| 계층 | 위치 | 담는 것 |
|---|---|---|
| **로컬** | 브로커 디스크 | 최근 데이터 (`local.retention.ms` / `local.retention.bytes`) |
| **원격** | S3, HDFS 등 | **닫힌(활성 아닌) 세그먼트**와 그 인덱스 (`retention.ms` / `retention.bytes`까지) |

- 브로커 설정 `remote.log.storage.system.enable=true` + 토픽 설정 `remote.storage.enable=true`로 켜요.
- 카프카는 **원격 저장소 구현(RemoteStorageManager)을 기본 제공하지 않아요.** S3 등에 맞는 플러그인을 따로 붙여야 해요. 원격 세그먼트의 메타데이터는 기본적으로 내부 토픽에 저장해요.
- 소비자는 **아무것도 바꾸지 않아요.** 오래된 오프셋을 요청하면 브로커가 원격에서 가져와 줘요.

**"아카이브"와의 차이**

| | 원서의 이력 데이터 아카이브 | 계층형 저장소 |
|---|---|---|
| 소비자가 읽는 법 | 별도 시스템(HDFS, S3)에서 **다른 도구**로 | **같은 토픽, 같은 오프셋**으로 그대로 |
| 보관 기간 | 카프카 보관 기간과 별개 | 토픽의 `retention.ms` 안에 포함 |
| 데이터 형식 | 보통 Parquet 등으로 변환 (Kafka Connect S3 싱크 등) | 카프카 세그먼트 그대로 |
| 용도 | 분석, 장기 감사 | 브로커 디스크 줄이기, 긴 재처리 창 |

**제약 (4.4 문서 기준)**
- **컴팩션 토픽은 지원하지 않아요.**
- 브로커 수준에서 끄려면 먼저 그 기능을 쓰는 토픽을 모두 정리해야 해요.
- 원격 읽기는 로컬보다 **느려요.** 오래된 데이터를 자주 읽는 워크로드라면 효과가 줄어요.
- 4.3.2에서 계층형 저장소의 크기 기반 보관과 관련된 **데이터 유실 가능성 버그**(KAFKA-20732)가 고쳐졌어요. 쓰고 있다면 패치 버전을 챙겨야 해요.

> 💡 보충: 기본 동작은 세그먼트가 닫히자마자 원격에 올려서, 로컬 보관 기간 동안은 **양쪽에 중복 저장**돼요. 4.4에서 `remote.copy.lag.ms`/`remote.copy.lag.bytes`로 업로드를 늦춰 중복을 줄이는 기능이 추가됐어요(KIP-1241).

용량 면에서 얼마나 차이 나는지는 12번 계산에 적용해 볼 수 있어요.

(출처: [KIP-405](https://cwiki.apache.org/confluence/display/KAFKA/KIP-405%3A+Kafka+Tiered+Storage), [Kafka 문서: Tiered Storage](https://kafka.apache.org/44/operations/tiered-storage/), [Kafka 다운로드 페이지 (4.3.2 릴리스 설명)](https://kafka.apache.org/community/downloads/), [Kafka 4.4 릴리스 공지](https://kafka.apache.org/blog/2026/10/22/apache-kafka-4.4.0-release-announcement/))

---

## 12. 이 장의 요구사항(수 KB 메시지, 2주 보관, 복제)으로 저장 용량, 브로커 수, 파티션 수를 추정하면?

사이트(와 원서)는 이 장에서 구체적인 트래픽 숫자를 주지 않아요. (→ [notes.md 「1단계」](notes.md#1단계-문제-이해-및-설계-범위-확정-understand-the-problem-and-establish-design-scope)) 그래서 숫자를 **가정**하고 계산 방법을 보여 줘요. 추정 일반론(저장소·대역폭·서버 수)은 2장 답변에 있어요. (→ [2장 답변 11번](../Ch2/answers.md#11-저장소-요구량을-추정할-때-빠뜨리기-쉬운-것은-무엇인가요), [12번](../Ch2/answers.md#12-네트워크-대역폭은-어떻게-추정하나요), [14번](../Ch2/answers.md#14-필요한-서버-수는-어떻게-추정하나요-리틀의-법칙littles-law은-어떻게-쓰나요))

```python
# 이 장 요구사항(수 KB 메시지, 2주 보관, 복제)에 숫자를 가정해서 규모를 추정해요.
import math

msgs_per_sec   = 100_000       # 평균 초당 메시지 (가정)
msg_kb         = 2             # "수 KB" → 2KB로 가정
peak_factor    = 3             # 피크는 평균의 3배 (가정)
retention_days = 14            # 요구사항: 2주
rf             = 3             # 복제 계수
consumer_groups = 3            # 같은 데이터를 읽는 소비자 그룹 수
compression    = 0.5           # 배치 압축으로 절반 (가정)

MB = 1000                      # KB → MB (10진 단위로 단순화)
ingress = msgs_per_sec * msg_kb * compression / MB           # MB/s (압축 후)
peak_in = ingress * peak_factor
daily_tb = ingress * 86_400 / 1_000_000
stored_tb = daily_tb * retention_days * rf
disk_tb = stored_tb / 0.7                                     # 디스크는 70%까지만 채움

print(f"유입: 평균 {ingress:.0f} MB/s, 피크 {peak_in:.0f} MB/s")
print(f"하루 {daily_tb:.2f} TB × {retention_days}일 × 복제 {rf} = {stored_tb:.0f} TB → 여유 포함 {disk_tb:.0f} TB")

# 브로커 한 대: 디스크 24TB, 네트워크 10Gbps 중 실사용 60%(≈ 750 MB/s) 가정
broker_disk_tb, broker_net = 24, 10_000 / 8 * 0.6
by_disk = math.ceil(disk_tb / broker_disk_tb)
# 네트워크는 양방향(full duplex)이라 들어오는 쪽과 나가는 쪽을 따로 봐요.
net_in  = peak_in * rf                          # 생산자 쓰기 + 팔로워가 받는 복제
net_out = peak_in * (rf - 1) + peak_in * consumer_groups  # 복제로 보내기 + 소비자 읽기
by_net = math.ceil(max(net_in, net_out) / broker_net)
print(f"브로커 수: 디스크 기준 {by_disk}대, 네트워크(피크 입력 {net_in:.0f} / 출력 {net_out:.0f} MB/s) 기준 {by_net}대")
print(f"→ 큰 쪽인 {max(by_disk, by_net)}대 + 장애 대비 여유")

# 파티션 수: 파티션 하나가 생산 10MB/s, 소비 5MB/s를 낸다고 측정됐다면 max(t/p, t/c)
p, c = 10, 5
print(f"파티션 수(피크 기준): 최소 {math.ceil(max(peak_in / p, peak_in / c))}개")
```

실행 결과:
```
유입: 평균 100 MB/s, 피크 300 MB/s
하루 8.64 TB × 14일 × 복제 3 = 363 TB → 여유 포함 518 TB
브로커 수: 디스크 기준 22대, 네트워크(피크 입력 900 / 출력 1500 MB/s) 기준 2대
→ 큰 쪽인 22대 + 장애 대비 여유
파티션 수(피크 기준): 최소 60개
```

**읽는 법**
- **장기 보관 시스템은 디스크가 브로커 수를 정해요.** 네트워크로는 2대면 되지만 디스크 때문에 22대가 필요해요. 2주 보관 × 복제 3이라 하루치 한 벌의 **42배**(14일 × 3)를 들고 있어야 하기 때문이에요.
- 그래서 11번의 **계층형 저장소**가 효과적이에요. 예를 들어 로컬에 1일만 두면 로컬 디스크는 대략 1/14로 줄고, 나머지 13일치는 객체 저장소에 **한 벌**만 둬요(S3 같은 서비스가 자체적으로 내구성을 보장하니 카프카 복제 3벌이 필요 없어요).
- 네트워크 출력이 입력보다 커요. **소비자 그룹이 늘 때마다** 출력이 유입량만큼 늘어나요. 소비자 그룹이 많은 토픽은 네트워크가 먼저 한계에 닿을 수 있어요.
- 파티션 수 공식은 9번의 max(t/p, t/c)예요. p와 c는 반드시 **실측**해야 하고, 여기 값은 예시예요.

**빠뜨리기 쉬운 것**
- **압축률**: 텍스트 메시지는 배치 압축(`compression.type`)으로 크게 줄어요. 가정 하나로 결과가 2배 바뀌니 꼭 명시해요.
- **디스크 여유**: 디스크가 꽉 차면 브로커가 멈춰요. 70% 정도에서 경보를 둬요.
- **장애 시 여유**: 브로커 1대가 죽으면 그 몫의 리더와 복제 트래픽이 남은 브로커로 가요. N대가 아니라 N+1대 이상으로 잡아요.
- **페이지 캐시**: 소비자가 최근 몇십 초~몇 분치를 읽는다면 그만큼의 데이터가 브로커 메모리에 있어야 디스크 읽기가 안 생겨요. 예를 들어 피크 300MB/s × 60초 = 18GB를 22대에 나누면 대당 1GB 미만이라 여유가 커요.

---

## 13. 컨슈머 랙(consumer lag)은 무엇이고 어떻게 모니터링하나요? 소비가 밀리면 어떻게 하나요?

notes의 "소비자가 느리면 소비자를 늘려서 따라잡는다"(풀 모델의 장점)와 "소비자 수 ≤ 파티션 수"가 출발점이에요. (→ [notes.md 「푸시 vs 풀」](notes.md#푸시-vs-풀-push-vs-pull), [「소비자 그룹」](notes.md#소비자-그룹-consumer-groups)) 워커 수를 큐 길이로 조절하는 일반론은 10장 답변에 있어요. (→ [10장 답변 17번](../Ch10/answers.md#17-알림-시스템은-어떤-지표로-모니터링하고-워커-수는-무엇을-기준으로-늘리나요))

**정의:** 파티션별로 **랙 = 로그 끝 오프셋(LEO) − 소비자 그룹이 커밋한 오프셋**이에요. "아직 처리 안 한 메시지 수"예요. 전통적 큐의 "큐 길이"에 해당해요.

**보는 방법**

| 도구 | 보이는 것 |
|---|---|
| `kafka-consumer-groups.sh --describe --group <그룹>` | 파티션별 `CURRENT-OFFSET`, `LOG-END-OFFSET`, `LAG`, 담당 소비자 |
| 소비자 클라이언트 지표 `records-lag-max` | 그 소비자가 맡은 파티션 중 최대 랙. 단, **커밋이 아니라 현재 읽은 위치** 기준 |
| 외부 랙 모니터링 도구 | 커밋 오프셋을 주기적으로 읽어 그룹별 추세를 그래프로 봐요 |

**랙 숫자보다 중요한 것**
- **추세**: 랙이 크더라도 줄고 있으면 따라잡는 중이에요. 꾸준히 **늘고 있으면** 처리량이 유입량보다 작은 거예요.
- **시간으로 환산**: 메시지 수보다 "몇 초 밀렸나"가 SLA와 바로 연결돼요. 랙 ÷ 최근 소비 속도로 대략 구해요.
- **파티션별 편차**: 한 파티션만 밀리면 **핫 키**(→ 9번)이거나 그 파티션 담당 소비자가 느린 거예요. 소비자를 늘려도 해결되지 않아요.

**밀릴 때 대응 순서**

| 원인 | 대응 |
|---|---|
| 소비자 수 < 파티션 수 | **소비자를 늘려요.** 쿠버네티스에서는 KEDA의 Kafka 스케일러처럼 랙을 기준으로 자동 확장할 수 있어요. 소비자 수가 파티션 수를 넘으면 남는 소비자는 놀아요 |
| 소비자 수 = 파티션 수 | 파티션을 늘리거나(키 순서 영향 → 9번), 소비자 안에서 **병렬 처리**(키별 순서를 지키는 내부 병렬화 라이브러리 등)하거나, 16번의 **공유 그룹**을 검토해요 |
| 처리 자체가 느림 (외부 DB/API) | 배치로 묶어 쓰기(notes의 일괄 처리 원칙), 외부 호출 병렬화 |
| 특정 메시지가 계속 실패 | 그 메시지에 막혀 있는 거예요 → 14번 재시도 토픽·DLQ |

> ⚠️ 주의: 랙이 **보관 기간보다 오래** 밀리면 아직 안 읽은 세그먼트가 지워져요. 그러면 소비자는 `auto.offset.reset`에 따라 처음이나 끝으로 **건너뛰어요**(→ 7번). "랙(시간) > 보관 기간 × 일정 비율"에 경보를 거는 이유예요.

(출처: [Kafka 문서: Basic Kafka Operations → Managing Consumer Groups](https://kafka.apache.org/44/operations/basic-kafka-operations/), [Kafka 문서: Monitoring (records-lag-max)](https://kafka.apache.org/44/operations/monitoring/), [KEDA: Apache Kafka scaler](https://keda.sh/docs/latest/scalers/apache-kafka/))

---

## 14. 카프카에서 재시도 토픽과 DLQ는 어떻게 구성하나요? 재시도하면 순서는 어떻게 되나요?

notes 마무리에 "처리 못 한 메시지는 재시도 토픽으로", 보충에 "계속 실패하면 DLQ"가 있어요. (→ [notes.md 「4단계: 마무리」](notes.md#4단계-마무리-wrap-up)) 어떤 오류를 재시도하고 어떤 오류를 버릴지, 백오프와 지터는 10장 답변에 있어요. (→ [10장 답변 6번](../Ch10/answers.md#6-제3자-서비스가-실패하면-어떤-오류는-재시도하고-어떤-오류는-버리나요-재시도-큐와-dlq는-어떻게-구성하나요))

**왜 따로 구성해야 하나요?** 카프카 소비자 그룹에는 SQS의 가시성 타임아웃이나 RabbitMQ의 nack 같은 **"이 메시지만 나중에 다시"** 기능이 없어요. 오프셋은 파티션의 **한 지점**이라서, 실패한 메시지 하나를 건너뛰지 않으면 **그 뒤가 전부 막혀요**(독이 든 메시지, poison pill).

**흔한 구성 (Spring for Apache Kafka의 비차단 재시도 패턴)**

```
main-topic ──실패──▶ main-topic-retry-1000 ──실패──▶ main-topic-retry-2000
                                                      │실패
                                                      ▼
                     main-topic-retry-4000 ──실패──▶ main-topic-dlt (DLQ)
```

- 실패한 메시지를 **재시도 토픽**에 "언제 다시 시도할지"(백오프 타임스탬프)와 함께 넣고, 원래 토픽의 오프셋은 **커밋하고 넘어가요.** 원래 파티션은 막히지 않아요.
- 재시도 토픽 소비자는 그 시각이 될 때까지 해당 파티션을 잠시 멈췄다가(pause) 처리해요. 단계마다 토픽을 나누는 이유는 한 토픽 안에서는 앞 메시지가 안 끝나면 뒤 메시지를 못 꺼내기 때문이에요. **같은 지연끼리 모아야** 앞 메시지가 먼저 깨어나요.
- 마지막까지 실패하면 **DLT(Dead Letter Topic)**로 보내고, 원인(예외, 원래 토픽·파티션·오프셋)을 헤더에 남겨요.

**순서는 어떻게 되나요?** Spring 문서도 명시하듯 이 방식을 쓰면 **그 토픽의 순서 보장을 잃어요.** 메시지 5가 재시도 토픽으로 빠진 사이 메시지 6이 먼저 처리되니까요.

| 순서 요구 | 선택 |
|---|---|
| 순서 무관 (알림, 이메일) | 위의 재시도 토픽 패턴 |
| 키별 순서가 중요 (계좌 잔액 이벤트) | **차단 재시도**: 그 자리에서 몇 번 재시도하고, 그래도 안 되면 파티션을 멈추고 사람이 개입해요. 또는 실패한 **키를 기억해 두고** 같은 키의 뒤 메시지도 재시도 토픽으로 함께 보내요 (구현이 복잡) |
| 재처리 가능 여부만 중요 | DLQ에 넣고 원인 수정 후 **DLQ를 다시 원래 토픽으로 재발행** |

**카프카 자체가 제공하는 DLQ**
- **Kafka Connect**: 싱크 커넥터에서 변환·처리에 실패한 레코드를 `errors.deadletterqueue.topic.name`으로 보내요(KIP-298).
- **공유 그룹(→ 16번)**: 4.4부터 최대 전달 횟수를 넘기거나 거부된 레코드를 DLQ로 보내는 기능이 생겼어요(KIP-1191, `share.version` 피처를 2로 올려야 해요).
- 일반 소비자 그룹에는 내장 DLQ가 없어요. 위 패턴을 직접 만들거나 프레임워크를 써요.

(출처: [Spring for Apache Kafka: Non-Blocking Retries](https://docs.spring.io/spring-kafka/reference/retrytopic.html), [Spring for Apache Kafka: How the Pattern Works](https://docs.spring.io/spring-kafka/reference/retrytopic/how-the-pattern-works.html), [Kafka 문서: Kafka Connect User Guide (dead letter queue)](https://kafka.apache.org/44/kafka-connect/user-guide/), [KIP-298](https://cwiki.apache.org/confluence/display/KAFKA/KIP-298%3A+Error+Handling+in+Connect), [Kafka 4.4 릴리스 공지](https://kafka.apache.org/blog/2026/10/22/apache-kafka-4.4.0-release-announcement/))

---

## 15. 실제 메시지 큐들은 지연·예약 메시지를 어떻게 지원하나요? 계층적 타이밍 휠은 어떻게 동작하나요?

"임시 저장소에 두었다가 시간이 되면 파티션으로 옮긴다, 타이밍은 지연 큐나 계층적 타이밍 휠로"는 notes에 있어요. (→ [notes.md 「지연 메시지와 예약 메시지」](notes.md#지연-메시지와-예약-메시지-delayed-messages--scheduled-messages)) 애플리케이션 쪽 구현(예약 테이블 + 폴러, Redis ZSET)은 10장 답변에 있어요. (→ [10장 답변 16번](../Ch10/answers.md#16-정해진-시각에-보내는-예약-알림이나-지연-알림은-어떻게-구현하나요))

**제품별 지원 현황 (2026년 12월 기준)**

| 제품 | 지원 | 한계 |
|---|---|---|
| **Kafka** | 내장 기능 **없음** | 14번의 재시도 토픽처럼 "지연 단계별 토픽 + pause"로 흉내 내거나 외부 스케줄러를 써요 |
| **SQS** | 큐 단위 지연(delay queue), 메시지 단위 타이머(`DelaySeconds`) | **최대 15분** |
| **RabbitMQ** | 4.4부터 **쿼럼 큐**가 `x-opt-delivery-time`(밀리초 Unix 시각) 헤더로 지연 전달을 기본 지원해요. 복제는 즉시 하고 그 시각에 소비자에게 보여요 | 예전에 많이 쓰던 delayed-message-exchange 플러그인은 **더 이상 유지보수되지 않아요.** 단일 노드에만 저장되고 수십만 건 이상에는 맞지 않는다고 README가 밝혀요. TTL + DLX 조합도 대안이에요 |
| **Pulsar** | `deliverAfter` / `deliverAt` | **Shared, Key_Shared 구독에서만** 동작해요. 브로커가 시간 → 메시지 ID 인덱스를 메모리에 들고 있어요(DelayedDeliveryTracker). 오래 지연된 메시지가 있으면 그 앞 원장(ledger)을 못 지워 저장 공간이 늘 수 있어요 |
| **RocketMQ 5.x** | 밀리초 Unix 시각으로 예약 (타이머 메시지) | 기본 최대 **24시간** |

**계층적 타이밍 휠**

"N초 뒤 실행" 작업이 수만~수백만 개일 때 우선순위 큐(힙)는 넣기·빼기가 O(log n)이에요. 타이밍 휠은 **시계 문자판**처럼 칸을 돌려서 넣기·빼기를 O(1)에 해요. 범위를 넘는 작업은 **더 굵은 칸의 위 휠**에 넣었다가, 시간이 가까워지면 아래 휠로 **내려보내요(cascade).**

```python
# 계층적 타이밍 휠: 1초짜리 칸 8개(0~7초) 위에 8초짜리 칸 8개(0~63초) 휠을 얹어요.
class TimingWheel:
    def __init__(self, tick, size, start=0):
        self.tick, self.size = tick, size
        self.current = start - start % tick         # 이 휠의 현재 시각(칸 경계)
        self.buckets = [[] for _ in range(size)]
        self.overflow = None
    def add(self, name, expire):
        if expire < self.current + self.tick:
            return False                             # 이미 만료 → 바로 실행
        if expire < self.current + self.tick * self.size:
            self.buckets[(expire // self.tick) % self.size].append((name, expire))
            return True
        if self.overflow is None:                    # 범위 밖 → 위 휠에 맡김
            self.overflow = TimingWheel(self.tick * self.size, self.size, self.current)
        return self.overflow.add(name, expire)
    def advance(self, now):
        if now >= self.current + self.tick:
            self.current = now - now % self.tick
            if self.overflow:
                self.overflow.advance(self.current)

wheel = TimingWheel(tick=1, size=8)
for name, delay in [("결제확인", 3), ("쿠폰만료", 7), ("리마인드", 12), ("자동취소", 30)]:
    wheel.add(name, delay)
print("위 휠(8초 칸)에 들어간 작업:", [t for b in wheel.overflow.buckets for t in b])

def fire_or_cascade(w, now, out, moved):
    """now 시각 칸을 비우며, 위 휠 작업은 아래 휠로 내려보내고(cascade) 만료된 건 실행"""
    if w.overflow:
        fire_or_cascade(w.overflow, now, out, moved)
    bucket = w.buckets[(now // w.tick) % w.size]
    due = [t for t in bucket if t[1] < now + w.tick]
    for t in due:
        bucket.remove(t)
        if wheel.add(*t):                            # 맨 아래 휠에 다시 넣어 보고
            moved.append(t[0])
        else:                                        # 이미 만료면 실행
            out.append(t[0])

for now in range(31):
    wheel.advance(now)
    fired, moved = [], []
    fire_or_cascade(wheel, now, fired, moved)
    if moved:
        print(f"{now:>2}초: 아래 휠로 내려감 {moved}")
    if fired:
        print(f"{now:>2}초: 실행 {fired}")
```

실행 결과:
```
위 휠(8초 칸)에 들어간 작업: [('리마인드', 12), ('자동취소', 30)]
 3초: 실행 ['결제확인']
 7초: 실행 ['쿠폰만료']
 8초: 아래 휠로 내려감 ['리마인드']
12초: 실행 ['리마인드']
24초: 아래 휠로 내려감 ['자동취소']
30초: 실행 ['자동취소']
```

**읽는 법**
- 12초짜리 "리마인드"는 처음엔 8초 단위 위 휠에 있다가, 8초가 되자 1초 단위 아래 휠로 내려와 12초에 정확히 실행돼요.
- 위 휠이 칸 8개 × 8초 = 64초를 덮으니, 휠 두 개(칸 16개)로 64초 범위를 1초 정밀도로 관리해요. 휠을 하나 더 얹으면 512초예요. 칸 수는 작업 수가 아니라 **범위와 정밀도**로 정해져요.

**카프카에서도 써요.** 카프카 브로커는 `acks=all` 생산 요청(ISR 복제를 기다림)이나 롱 폴링 fetch 요청(데이터를 기다림)처럼 **조건이 채워지거나 시간이 다 되기를 기다리는 요청**을 "퍼거토리(purgatory)"에 보관해요. 이 타임아웃 관리를 Java `DelayQueue`(O(log n))에서 계층적 타이밍 휠로 바꿨어요. 매 틱마다 깨어나지 않도록 **비어 있지 않은 칸(bucket)만** `DelayQueue`에 넣어 시계를 진행시키는 게 요령이에요. 2015년 벤치마크에서 처리량이 크게 올랐어요.

(출처: [AWS: Amazon SQS delay queues](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-delay-queues.html), [RabbitMQ: Quorum Queues → Delayed Messages](https://www.rabbitmq.com/docs/quorum-queues), [GitHub: rabbitmq-delayed-message-exchange README](https://github.com/rabbitmq/rabbitmq-delayed-message-exchange), [Apache Pulsar: Messaging → Delayed message delivery](https://pulsar.apache.org/docs/next/concepts-messaging/), [Apache RocketMQ: Delay Message](https://rocketmq.apache.org/docs/featureBehavior/02delaymessage/), [Confluent: Apache Kafka, Purgatory, and Hierarchical Timing Wheels (2015)](https://www.confluent.io/blog/apache-kafka-purgatory-hierarchical-timing-wheels/))

---

## 16. 카프카도 전통적인 "큐"처럼 쓸 수 있나요? 공유 그룹(share group, KIP-932)은 무엇인가요?

notes는 "모든 소비자를 한 그룹에 넣으면 일대일 모델처럼 동작한다"고 보충해요. (→ [notes.md 「메시지 모델」](notes.md#메시지-모델-messaging-models)) 그런데 소비자 그룹은 **진짜 큐와 두 가지가 달라요.**

| 전통적 큐 (일대일) | 카프카 소비자 그룹 |
|---|---|
| 소비자를 **원하는 만큼** 늘릴 수 있어요 | 소비자 수 ≤ **파티션 수** |
| 메시지마다 **개별 확인(ack)**, 실패한 것만 다시 전달 | 파티션의 **오프셋 하나**로 진행. 하나가 막히면 뒤가 다 막혀요 (→ 14번) |

**공유 그룹은 이 둘을 해결해요.** 카프카 4.2에서 **프로덕션 준비 완료(production-ready)**가 됐어요. (4.0 early access → 4.1 preview → 4.2 production-ready)

| | 소비자 그룹 | 공유 그룹 |
|---|---|---|
| 파티션 배정 | 파티션 하나 = 소비자 하나 | 한 파티션을 **여러 소비자가 함께** 읽어요 |
| 소비자 수 | ≤ 파티션 수 | **파티션 수를 넘어도 돼요** |
| 진행 관리 | 오프셋 커밋 | 레코드마다 **획득 잠금(acquisition lock)**과 개별 확인 |
| 순서 | 파티션 안에서 보장 | **보장 안 함** |
| 실패 처리 | 직접 구현 | 전달 횟수를 세서 한도를 넘으면 포기(4.4부터 DLQ로) |

**레코드 하나의 생애**
1. 소비자가 가져가면 레코드는 **획득(acquired)** 상태가 되고, 잠금 시간(기본 30초, `share.record.lock.duration.ms`) 동안 같은 그룹의 다른 소비자에게 가지 않아요.
2. 소비자가 결과를 알려요.
   - **Accept**: 처리 성공
   - **Release**: 다시 전달 가능하게 돌려놓기
   - **Reject**: 처리 불가, 더 전달하지 않음
   - **Renew**: 아직 처리 중이니 잠금 연장 (4.2에서 추가)
   - **아무것도 안 함**: 잠금 시간이 지나면 자동으로 풀려요 (소비자가 죽은 경우)
3. 전달 횟수가 한도(기본 5, `group.share.delivery.count.limit`)를 넘으면 더 이상 전달하지 않아요.

파티션당 동시에 잡혀 있을 수 있는 레코드 수는 `group.share.partition.max.record.locks`(기본 2000)로 제한돼요. 이 한도에 닿으면 잠금이 풀릴 때까지 더 가져가지 못해요.

**SQS와 비교하면** 획득 잠금 = SQS **가시성 타임아웃**, 전달 횟수 한도 = SQS DLQ의 `maxReceiveCount`에 해당해요. 차이는 공유 그룹은 확인된 레코드를 지우지 않는다는 점이에요. **같은 토픽을 다른 소비자 그룹이나 공유 그룹이 독립적으로** 또 읽을 수 있어요. 이벤트 스트리밍과 작업 큐를 **같은 데이터**로 함께 쓸 수 있는 거예요.

**언제 쓰나요?** 순서가 필요 없는 **작업 분배**(이미지 변환, 이메일 발송, 알림 워커 등)에서 처리 시간이 들쭉날쭉하고, 파티션 수보다 많은 워커로 확장하고 싶을 때예요. 키별 순서가 필요하면 기존 소비자 그룹을 써요.

(출처: [KIP-932](https://cwiki.apache.org/confluence/display/KAFKA/KIP-932%3A+Queues+for+Kafka), [Kafka 문서: Design → The Share Consumer](https://kafka.apache.org/44/design/design/), [Kafka 4.0 릴리스 공지](https://kafka.apache.org/blog/2025/03/18/apache-kafka-4.0.0-release-announcement/), [Kafka 4.1 릴리스 공지](https://kafka.apache.org/blog/2025/09/04/apache-kafka-4.1.0-release-announcement/), [Kafka 4.2 릴리스 공지](https://kafka.apache.org/blog/2026/02/17/apache-kafka-4.2.0-release-announcement/), [Kafka 문서: Broker Configs (group.share.*)](https://kafka.apache.org/44/configuration/broker-configs/))

---

## 17. Kafka, RabbitMQ, Pulsar, SQS는 어떻게 다르고, 언제 무엇을 고르나요?

"메시지 큐 vs 이벤트 스트리밍" 비교와 "카프카·펄사는 엄밀히 이벤트 스트리밍 플랫폼"이라는 구분은 notes에 있어요. (→ [notes.md 「들어가며」](notes.md#들어가며-introduction)) 다만 이 경계는 점점 흐려지고 있어요. 카프카는 공유 그룹(→ 16번)으로 큐 기능을, RabbitMQ는 **스트림**(추가 전용 로그, 비파괴적 소비, 오프셋으로 재생)으로 로그 기능을 얻었어요.

| | **Kafka** | **RabbitMQ** | **Pulsar** | **SQS** |
|---|---|---|---|---|
| **기본 모델** | 파티션 로그 + 소비자 그룹 | 교환기(exchange) → 큐 라우팅. 스트림도 지원 | 토픽(로그) + 구독 | 관리형 큐 |
| **저장** | 브로커 로컬 디스크 (+ 계층형 저장소) | 큐(쿼럼 큐는 Raft 복제), 스트림 | **브로커는 상태 없음**, 저장은 BookKeeper(bookie) | AWS가 관리 |
| **소비 방식** | 풀 | 주로 푸시 + prefetch | 소비자가 허용량(permit)을 보내면 브로커가 그만큼 푸시 (수신 큐 기본 1000) | 풀 (롱 폴링) |
| **확인 단위** | 오프셋 (공유 그룹은 레코드별) | 메시지별 ack | 메시지별 / 누적 ack | 메시지별 삭제 |
| **재생(다시 읽기)** | 보관 기간 안에서 자유 | 스트림만 가능 | 가능 | 불가 (보관 최대 14일, 기본 4일) |
| **순서** | 파티션 안 | 큐 안 (단일 소비자일 때) | 파티션 안 / Key_Shared는 키별 | Standard는 최선 노력, FIFO는 메시지 그룹별 |
| **지연 메시지** | 없음 | 쿼럼 큐 (4.4+) | Shared/Key_Shared에서 | 최대 15분 |
| **운영** | 직접 운영 또는 관리형 (MSK, Confluent 등) | 직접 운영 또는 관리형 | 구성요소가 많아 운영 복잡도 높음 | 운영 없음 |

**Pulsar 구독 방식이 이 장의 모델을 한 번에 보여 줘요.** Exclusive(소비자 하나), Failover(하나만 활성, 나머지 대기), Shared(여러 소비자에게 나눔, 순서 없음), Key_Shared(키별로 나눔, 키 순서 유지)를 **구독마다** 골라요. 구독 이름을 소비자마다 다르게 하면 발행-구독, 같게 하면 큐가 돼요.

**고르는 기준**

| 상황 | 추천 | 이유 |
|---|---|---|
| 이벤트를 **여러 시스템이 각자** 읽고, **재처리**가 필요함 (로그 수집, CDC, 이벤트 소싱) | **Kafka** (또는 Pulsar) | 장기 보관 + 오프셋 재생 + 높은 처리량. 이 장의 요구사항 그대로예요 |
| 작업 분배, **복잡한 라우팅**(토픽 패턴·헤더 기반), 메시지별 ack·재전달, 낮은 지연 | **RabbitMQ** | 교환기 라우팅과 메시지별 확인이 기본이에요 |
| 토픽 수가 아주 많음, 멀티 테넌시, 지역 간 복제, 저장과 컴퓨팅을 **따로 확장** | **Pulsar** | 상태 없는 브로커 + BookKeeper 분리 구조 |
| AWS 위에서 **운영 없이** 단순한 비동기 작업 큐 | **SQS** | 관리형. Standard는 거의 무제한 처리량, FIFO는 순서·중복 제거 |

**SQS 수치 (AWS 문서 기준)**: 메시지 최대 **1MiB**, 가시성 타임아웃 기본 30초·최대 12시간. FIFO 큐는 고처리량 모드가 아니면 파티션당 API 액션별 **초당 300건**(10개씩 배치하면 3,000건)이에요. 고처리량 모드는 리전에 따라 더 높아요(예: 버지니아 북부 비배치 70,000 TPS).

> 💡 면접 팁: "Kafka vs RabbitMQ"는 정답이 있는 질문이 아니에요. 이 장의 1단계 질문(재소비가 필요한가, 순서가 필요한가, 보관 기간, 처리량 vs 지연)에 대한 답이 곧 선택 기준이에요. "재소비·장기 보관이 필요 없고 메시지별 재시도가 중요하다"면 이 장의 무거운 설계가 필요 없을 수도 있어요.

(출처: [RabbitMQ: Streams](https://www.rabbitmq.com/docs/streams), [RabbitMQ: Quorum Queues](https://www.rabbitmq.com/docs/quorum-queues), [Apache Pulsar: Architecture Overview](https://pulsar.apache.org/docs/next/concepts-architecture-overview/), [Apache Pulsar: Messaging](https://pulsar.apache.org/docs/next/concepts-messaging/), [Apache Pulsar: Clients](https://pulsar.apache.org/docs/next/concepts-clients/), [AWS: Amazon SQS message quotas](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/quotas-messages.html), [AWS: Amazon SQS standard queues](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/standard-queues.html), [Kafka 문서: Design](https://kafka.apache.org/44/design/design/))
