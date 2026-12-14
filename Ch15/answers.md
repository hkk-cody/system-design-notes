# Chapter 15 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 분산 저장소의 일관성·충돌: [6장 답변](../Ch6/answers.md) · 롱 폴링과 웹소켓: [12장 notes](../Ch12/notes.md#통신-프로토콜-communication-protocols)

---

## 1. 델타 동기화에서 "바뀐 블록"은 어떻게 찾나요? 클라이언트와 서버는 무엇을 주고받나요?

"해시가 달라진 블록만 보낸다"는 원리와 그림은 notes에 있어요. (→ [notes.md 「파일 동기화」](notes.md#파일-동기화-file-sync))

여기서는 **실제로 오가는 메시지**를 Dropbox 공개 자료로 따라가 봐요.

**핵심 아이디어: 파일 = 블록 해시의 목록**

Dropbox는 모든 파일을 **4MB 블록**으로 나누고(마지막 블록은 더 작을 수 있어요), 블록마다 **SHA-256** 해시를 구해요. 파일 내용은 이 해시들의 순서 있는 목록으로 유일하게 식별되는데, Dropbox는 이걸 **블록 목록(blocklist)**이라고 불러요. 파일 하나가 `[h1, h2, h3, ...]`라는 짧은 목록으로 표현되니까, 두 버전을 비교할 때 **파일 내용 대신 목록만 비교**하면 돼요.

**업로드 (클라이언트 → 서버)**

```
① 클라이언트: 파일을 4MB 블록으로 나누고 블록마다 SHA-256 계산 → blocklist
② 클라이언트 → 메타데이터 서버: commit(namespace, path, blocklist)
③ 서버: blocklist 중 아직 저장소에 없는 블록이 있으면 "need blocks: [h2, h5]" 응답
④ 클라이언트 → 블록 서버: h2, h5 블록만 업로드
⑤ 클라이언트: 다시 commit → 이번엔 모든 블록이 있으니 성공, 새 버전이 기록됨
```

**다운로드 (서버 → 다른 클라이언트)**

```
① 알림을 받은 클라이언트가 변경 목록을 요청 (→ 9번)
② 새 blocklist를 받아서, 로컬에 이미 있는 블록 해시와 비교
③ 없는 블록만 블록 서버에서 내려받아 순서대로 이어 붙임
```

**표로 정리하면**

| 단계 | 오가는 것 | 크기 |
|---|---|---|
| 변경 감지 | 블록 해시 목록 | 블록당 32바이트 (4MB 파일 1개 ≈ 해시 1개) |
| 업로드 | **서버에 없는 블록만** | 바뀐 블록 수 × 최대 4MB |
| 다운로드 | **로컬에 없는 블록만** | 바뀐 블록 수 × 최대 4MB |

**알아둘 점**
- "바뀐 블록"을 알려면 **비교 기준(이전 상태)**이 필요해요. 업로드 쪽에선 서버가 가진 블록 집합이, 다운로드 쪽에선 클라이언트 로컬에 남아 있는 블록이 기준이에요. 클라이언트가 "마지막으로 동기화된 상태"를 로컬 DB에 저장해 두는 이유예요. (→ 12번)
- 이 방식은 **같은 위치의 블록이 바뀐 경우**에만 잘 동작해요. 파일 앞부분에 몇 바이트를 끼워 넣으면 뒤의 모든 4MB 경계가 밀려서 전부 "다른 블록"이 돼요. 이걸 해결하는 방법이 2번(rsync)과 3번(내용 기반 청킹)이에요.

> ⚠️ 검토 (원서 설계에서 델타 동기화가 아끼는 구간): notes의 설계는 **블록 서버가** 파일을 블록으로 나눠요. (→ [notes.md 「파일 업로드 흐름」](notes.md#파일-업로드-흐름-file-upload-flow)) 이 구조를 그대로 따르면 클라이언트는 블록 서버에 **파일 전체**를 보내야 하고, "바뀐 블록만 전송"은 **블록 서버 → 클라우드 저장소** 구간에서만 일어나요. 비기능 요구사항의 "모바일 사용자의 네트워크 대역폭 절약"까지 지키려면, 위의 Dropbox처럼 **클라이언트가 분할과 해시 계산**을 하고 서버에 없는 블록만 올려야 해요. 원서가 마무리에서 "클라이언트에서 직접 업로드하는 안"의 장단점을 다루는 것도 이 트레이드오프 때문이에요. (→ [notes.md 「장애 처리」 끝의 보충](notes.md#장애-처리-failure-handling))

(출처: [Dropbox, "Streaming File Synchronization" (2014)](https://dropbox.tech/infrastructure/streaming-file-synchronization), [Dropbox, "Inside LAN Sync"](https://dropbox.tech/infrastructure/inside-lan-sync))

---

## 2. rsync의 롤링 체크섬은 어떻게 동작하나요? 블록 경계가 밀려도 같은 부분을 어떻게 찾나요?

notes는 "rsync는 롤링 체크섬을 쓴다"고 한 줄만 적었어요. (→ [notes.md 「파일 동기화」의 보충](notes.md#파일-동기화-file-sync))

**rsync가 푸는 문제:** 받는 쪽 β는 옛 파일 B를, 보내는 쪽 α는 새 파일 A를 갖고 있어요. 두 파일을 다 보내지 않고 **A와 B의 차이만** 보내고 싶어요. 1996년 Tridgell과 Mackerras의 기술 보고서가 정리한 알고리즘은 이래요.

```
① β: B를 S바이트 고정 블록으로 나누고, 블록마다
      - 약한 32비트 "롤링" 체크섬 (싸고 빠름)
      - 강한 128비트 MD4 체크섬 (비쌈, 원 논문 기준)
   을 계산해서 α에게 보냄
② α: A의 "모든 바이트 위치"에서 S바이트 창을 굴리며 약한 체크섬을 계산
      → 표에 있는 값이면 그때만 강한 체크섬으로 확인
③ α → β: "블록 3번 그대로 써" 또는 "이 원본 바이트를 넣어" 명령의 나열
```

핵심은 ②예요. 블록 경계(0, S, 2S...)에서만 비교하는 게 아니라 **모든 오프셋**에서 비교하니까, 앞에 1바이트가 끼어들어 경계가 밀려도 같은 블록을 찾아내요. 모든 위치에서 체크섬을 새로 계산하면 너무 느리니, 창을 한 칸 밀 때 **빠지는 바이트와 들어오는 바이트만으로 O(1)에 갱신**할 수 있는 체크섬을 써요.

**약한 체크섬의 정의** (보고서 그대로, M = 2¹⁶)
- a(k,l) = (X_k + … + X_l) mod M
- b(k,l) = Σ (l − i + 1)·X_i mod M
- s(k,l) = a + 2¹⁶·b
- 한 칸 밀기: a' = a − X_k + X_(l+1), b' = b − (l − k + 1)·X_k + a'

이걸 그대로 구현해서, 옛 파일 맨 앞에 1바이트를 끼워 넣은 새 파일을 보내 봐요.

```python
import hashlib, random

M = 1 << 16

def weak(block):
    """rsync 기술 보고서의 a, b, s 정의 그대로"""
    L = len(block)
    a = sum(block) % M
    b = sum((L - i) * x for i, x in enumerate(block)) % M
    return a, b

def roll(a, b, out_byte, in_byte, L):
    """창을 한 바이트 밀 때 O(1)로 갱신"""
    a = (a - out_byte + in_byte) % M
    b = (b - L * out_byte + a) % M
    return a, b

S = 8                                    # 블록 크기 (예시라 작게)
old = b"The quick brown fox jumps over the lazy dog!!!!!!"[:48]
new = b"X" + old                             # 맨 앞에 1바이트 삽입

# 1) 받는 쪽(old 보유)이 블록별 (약한, 강한) 체크섬을 만들어 보냄
table = {}
for i in range(0, len(old), S):
    blk = old[i:i + S]
    a, b = weak(blk)
    table.setdefault(a + (b << 16), []).append((i // S, hashlib.md5(blk).hexdigest()))

# 2) 보내는 쪽(new 보유)이 모든 오프셋에서 창을 굴리며 찾음
ops, literal, i = [], bytearray(), 0
a, b = weak(new[0:S])
checked = 0
while i + S <= len(new):
    s = a + (b << 16)
    hit = None
    if s in table:                      # 약한 체크섬이 맞을 때만 강한 해시 계산
        checked += 1
        strong = hashlib.md5(new[i:i + S]).hexdigest()
        hit = next((idx for idx, h in table[s] if h == strong), None)
    if hit is not None:
        if literal:
            ops.append(("DATA", bytes(literal))); literal = bytearray()
        ops.append(("BLOCK", hit))
        i += S
        if i + S <= len(new):
            a, b = weak(new[i:i + S])
    else:
        literal.append(new[i])
        if i + S < len(new):
            a, b = roll(a, b, new[i], new[i + S], S)
        i += 1
literal += new[i:]
if literal:
    ops.append(("DATA", bytes(literal)))

print("명령:", ops)
sent = sum(len(x) for k, x in ops if k == "DATA")
print(f"보낸 원본 바이트 {sent} / 새 파일 {len(new)}바이트, 강한 해시 계산 {checked}회")

# 롤링 갱신이 매번 다시 계산한 값과 같은지 확인
rnd = random.Random(1)
data = bytes(rnd.randrange(256) for _ in range(10_000))
L = 700
a, b = weak(data[:L])
ok = True
for k in range(len(data) - L):
    a, b = roll(a, b, data[k], data[k + L], L)
    ok &= (a, b) == weak(data[k + 1:k + 1 + L])
print("롤링 갱신 == 전체 재계산:", ok)
```

실행 결과:
```
명령: [('DATA', b'X'), ('BLOCK', 0), ('BLOCK', 1), ('BLOCK', 2), ('BLOCK', 3), ('BLOCK', 4), ('BLOCK', 5)]
보낸 원본 바이트 1 / 새 파일 49바이트, 강한 해시 계산 6회
롤링 갱신 == 전체 재계산: True
```

**읽는 법**
- 고정 블록 해시 비교(1번)였다면 경계가 모두 밀려서 **6블록 전부**를 다시 보내야 했어요. 롤링 체크섬은 **삽입된 1바이트만** 원본 데이터로 보내고 나머지 6블록은 "그대로 써"로 처리했어요.
- 강한 해시는 약한 체크섬이 일치한 6번만 계산했어요. 약한 체크섬으로 후보를 싸게 거르고, 강한 해시로 **약한 체크섬의 우연한 일치(거짓 양성)**를 걸러내는 2단계 구조예요.

**그런데 왜 Dropbox·구글 드라이브는 rsync 방식을 그대로 쓰지 않을까요?**

| | rsync | 블록 해시(내용 주소 저장) |
|---|---|---|
| 비교 대상 | **특정 옛 파일 하나**와 새 파일 | 저장소 전체에 있는 블록 |
| 필요한 것 | 받는 쪽이 옛 파일을 갖고 체크섬을 매번 계산 | 블록 해시 목록만 |
| 경계 밀림 | **강함** (모든 오프셋 탐색) | 약함 (고정 블록이면 전부 밀림) |
| 서버 부담 | 동기화할 때마다 파일별로 계산 | 해시 조회만 하면 됨 |
| 중복 제거·버전 공유 | 따로 구현해야 함 | 같은 해시 = 같은 블록이라 **자연스럽게 됨** |

수많은 클라이언트가 붙는 서비스에서는 서버가 파일마다 rsync 계산을 하기보다, 블록을 해시로 저장해서 **중복 제거·버전 공유·이어 올리기**를 한꺼번에 얻는 쪽이 유리해요. 대신 경계 밀림 문제는 3번의 내용 기반 청킹으로 보완할 수 있어요.

(출처: [Tridgell & Mackerras, "The rsync algorithm" 기술 보고서 — 알고리즘](https://rsync.samba.org/tech_report/node2.html), [롤링 체크섬](https://rsync.samba.org/tech_report/node3.html))

---

## 3. 고정 크기 청킹과 내용 기반 청킹(Rabin 지문, FastCDC)은 어떻게 다른가요? 블록 크기는 어떻게 정하나요?

notes의 4MB 블록은 **고정 크기 청킹(fixed-size chunking)**이에요. (→ [notes.md 「개선된 설계」](notes.md#개선된-설계-improved-design))

**내용 기반 청킹(Content-Defined Chunking, CDC)의 아이디어:** 경계를 "4MB마다"처럼 **위치**로 정하지 않고, **내용**으로 정해요. 작은 창을 파일 위로 굴리면서 해시를 계산하고, 해시가 특정 조건(예: 하위 13비트가 모두 0)을 만족하는 곳을 경계로 삼아요. 앞에 바이트가 끼어들어도 **경계는 내용을 따라 함께 이동**하니까, 편집한 근처의 청크 한두 개만 바뀌어요.

**대표 구현**

| 방식 | 경계 판정 | 특징 |
|---|---|---|
| **Rabin 지문** (LBFS, 2001) | 48바이트 창의 Rabin 지문 하위 13비트가 정해진 값이면 경계 | 기대 청크 크기 2¹³ = 8KB. 최소 2KB, 최대 64KB로 제한해요 |
| **Gear 해시** | 바이트마다 표에서 무작위 값을 꺼내 `h = (h << 1) + GEAR[byte]` | 곱셈·나눗셈이 없어 Rabin보다 훨씬 빨라요 |
| **FastCDC** (USENIX ATC 2016) | Gear 해시 + 최소 크기 이하 구간 건너뛰기 + 청크 크기 분포 정규화 | 논문 기준 공개된 최고 Rabin 기반 CDC보다 **약 10배**, Gear·AE 기반 CDC보다 **약 3배** 빠르면서 중복 제거율은 Rabin과 거의 같아요 |

LBFS가 최소·최대 크기를 둔 이유도 논문에 나와요. 0으로 가득 찬 구간처럼 경계가 영영 안 나오거나 너무 자주 나오는 **병적인 경우**를 막기 위해서예요.

**직접 비교해 봐요.** 약 1MB 무작위 데이터를 고정 8KB와 CDC(평균 약 8KB)로 각각 나누고, 네 가지 편집 뒤에 **기존 청크를 몇 개 재사용하는지** 세요. CDC는 FastCDC의 정규화를 뺀 단순 Gear 버전이에요.

```python
import hashlib, random

rnd = random.Random(42)
GEAR = [rnd.getrandbits(64) for _ in range(256)]   # 바이트마다 무작위 64비트 값
MASK64 = (1 << 64) - 1

def fixed_chunks(data, size=8192):
    return [data[i:i + size] for i in range(0, len(data), size)]

def cdc_chunks(data, min_size=2048, avg_bits=13, max_size=65536):
    """Gear 해시 기반 내용 기반 청킹(FastCDC의 단순화 버전).
    해시의 상위 avg_bits 비트가 모두 0이면 경계 → 평균 약 2^13 = 8KB (+최소 크기)"""
    mask = ((1 << avg_bits) - 1) << (64 - avg_bits)
    chunks, start, h = [], 0, 0
    for i, byte in enumerate(data):
        h = ((h << 1) + GEAR[byte]) & MASK64
        size = i - start + 1
        if (size >= min_size and (h & mask) == 0) or size >= max_size:
            chunks.append(data[start:i + 1])
            start, h = i + 1, 0
    if start < len(data):
        chunks.append(data[start:])
    return chunks

def reuse(old, new):
    old_set = {hashlib.sha256(c).digest() for c in old}
    new_hashes = [hashlib.sha256(c).digest() for c in new]
    dup = sum(1 for h in new_hashes if h in old_set)
    upload = sum(len(c) for c, h in zip(new, new_hashes) if h not in old_set)
    return dup, len(new), upload

data = bytes(rnd.getrandbits(8) for _ in range(1_000_000))   # 약 1MB
edits = {
    "끝에 1바이트 추가": data + b"!",
    "중간 덮어쓰기(1바이트)": data[:500_000] + b"!" + data[500_001:],
    "맨 앞에 1바이트 삽입": b"!" + data,
    "중간에 100바이트 삽입": data[:500_000] + b"#" * 100 + data[500_000:],
}
cdc_old = cdc_chunks(data)
print(f"원본: 고정 {len(fixed_chunks(data))}개, CDC {len(cdc_old)}개 (평균 {len(data)//len(cdc_old):,}B)")
for name, new in edits.items():
    fd, fn, fu = reuse(fixed_chunks(data), fixed_chunks(new))
    cd, cn, cu = reuse(cdc_old, cdc_chunks(new))
    print(f"{name:14s} 고정: 재사용 {fd:3d}/{fn:3d}, 업로드 {fu:>9,}B | CDC: 재사용 {cd:3d}/{cn:3d}, 업로드 {cu:>7,}B")
```

실행 결과:
```
원본: 고정 123개, CDC 108개 (평균 9,259B)
끝에 1바이트 추가     고정: 재사용 122/123, 업로드       577B | CDC: 재사용 107/108, 업로드  17,863B
중간 덮어쓰기(1바이트)  고정: 재사용 122/123, 업로드     8,192B | CDC: 재사용 107/108, 업로드   6,164B
맨 앞에 1바이트 삽입   고정: 재사용   0/123, 업로드 1,000,001B | CDC: 재사용 107/108, 업로드   3,053B
중간에 100바이트 삽입  고정: 재사용  61/123, 업로드   500,388B | CDC: 재사용 107/108, 업로드   6,264B
```

**읽는 법**
- **덮어쓰기**(크기가 그대로인 수정)는 둘 다 잘해요. 바뀐 청크 하나만 올리면 돼요.
- **삽입**에서 차이가 커요. 맨 앞에 1바이트만 넣어도 고정 청킹은 **재사용 0개, 파일 전체(1MB)**를 다시 올려요. CDC는 첫 청크 하나(약 3KB)만 바뀌었어요.
- "끝에 1바이트 추가"는 오히려 고정 청킹이 적게 올렸어요. 마지막 청크 크기 차이일 뿐이고, 두 방식 모두 청크 하나만 바뀐 건 같아요.
- 평균 청크가 8,192가 아니라 약 9,259바이트인 건 **최소 크기(2KB) 안에서는 경계를 찾지 않기** 때문이에요. LBFS 논문도 기대 크기를 "8KB + 창 크기"처럼 근사로 적어요.

**블록 크기는 어떻게 정하나요?** 작을수록 중복을 잘 찾지만, 블록 수에 비례하는 **메타데이터와 요청 수**가 늘어요.

| 블록 크기 | 500PB를 채우면 블록 수 | 블록당 인덱스 100바이트 가정 시 인덱스 크기 |
|---|---|---|
| 8KB (LBFS) | 약 6.1 × 10¹³개 | 약 6.1PB |
| 1MiB 평균 (restic) | 약 4.8 × 10¹¹개 | 약 48TB |
| 4MB (Dropbox) | 약 1.2 × 10¹¹개 | 약 12TB |

(계산: 500 × 10¹⁵ ÷ 블록 크기 × 100바이트. 인덱스 100바이트는 해시 32바이트 + 위치·참조 수 등을 넣은 가정이에요.)

- 수억 명이 쓰는 서비스에서 8KB 청크는 인덱스만 PB 단위라 부담이 커요. Dropbox의 4MB는 **메타데이터·요청 수를 줄이는 쪽**으로 기운 선택이에요.
- 백업 도구 restic은 Rabin 기반 CDC로 **512KiB~8MiB, 평균 1MiB**를 목표로 해요. 삽입에 강하면서도 청크 수를 적당히 묶어 둔 중간 지점이에요.
- 주의: JPEG, MP4, ZIP처럼 **이미 압축된 파일**은 작은 편집에도 바이트 대부분이 바뀌어서, 어떤 청킹을 써도 재사용이 거의 없어요. 청킹으로 아끼는 효과는 **파일 유형에 따라 크게 달라요.**

(출처: [Muthitacharoen 외, "A Low-bandwidth Network File System" (SOSP 2001)](https://pdos.csail.mit.edu/papers/lbfs:sosp01/lbfs.pdf), [Xia 외, "FastCDC" (USENIX ATC 2016)](https://www.usenix.org/conference/atc16/technical-sessions/presentation/xia), [restic 문서 「References」](https://restic.readthedocs.io/en/stable/100_references.html))

---

## 4. 해시로 중복을 제거하면 해시 충돌은 걱정하지 않아도 되나요? 어떤 해시 함수를 써야 하나요?

notes는 "해시값이 같으면 같은 블록으로 판단한다"고 해요. (→ [notes.md 「저장소 공간 절약」](notes.md#저장소-공간-절약-storage-optimization)) 그러면 **내용이 다른데 해시가 같은 블록**이 생기면, 한 사용자의 파일에 다른 사람의 블록이 섞여 들어가요. 데이터 손실보다도 나쁜 사고예요.

두 가지 위험을 나눠서 봐야 해요.

**① 우연한 충돌: 좋은 해시면 사실상 0이에요.** 생일 문제 근사(p ≈ n² / 2^(비트+1))로 계산해 봐요. 생일 문제는 8장 답변에서 자세히 다뤘어요. (→ [8장 답변 5번](../Ch8/answers.md#5-해시-결과-앞-7자리를-자르면-충돌이-얼마나-자주-나나요))

```python
from math import expm1, log10

def collision_prob(n, bits):
    # 생일 문제 근사: p ≈ 1 - exp(-n^2 / 2^(bits+1))
    return -expm1(-(n * n) / 2 ** (bits + 1))

# 500PB를 4MB 블록으로 꽉 채우면 몇 개? / 훨씬 큰 규모도 가정
for label, n in [("500PB ÷ 4MB", 500 * 10**15 // (4 * 2**20)),
                 ("10^15개 블록", 10**15),
                 ("10^18개 블록", 10**18)]:
    for name, bits in [("MD5(128)", 128), ("SHA-256", 256)]:
        p = collision_prob(n, bits)
        print(f"{label:12s} n={n:.2e}  {name:9s} 충돌 확률 ≈ 10^{log10(p):.0f}")
```

실행 결과:
```
500PB ÷ 4MB  n=1.19e+11  MD5(128)  충돌 확률 ≈ 10^-17
500PB ÷ 4MB  n=1.19e+11  SHA-256   충돌 확률 ≈ 10^-55
10^15개 블록    n=1.00e+15  MD5(128)  충돌 확률 ≈ 10^-9
10^15개 블록    n=1.00e+15  SHA-256   충돌 확률 ≈ 10^-47
10^18개 블록    n=1.00e+18  MD5(128)  충돌 확률 ≈ 10^-3
10^18개 블록    n=1.00e+18  SHA-256   충돌 확률 ≈ 10^-41
```

SHA-256이면 10¹⁸개(현재 어떤 서비스보다도 훨씬 많은 수)의 블록을 저장해도 우연한 충돌 확률이 10⁻⁴¹ 수준이에요. LBFS 논문도 "SHA-1 출력이 겹칠 확률은 하드웨어 비트 오류 확률보다 훨씬 낮다"는 논리로 해시 비교를 믿었어요.

**② 의도적인 충돌: 깨진 해시를 쓰면 실제로 사고가 나요.** 우연이 아니라 **공격자가 일부러** 같은 해시를 가진 두 파일을 만들 수 있으면 이야기가 달라요.
- **MD5**는 이미 충돌을 쉽게 만들 수 있고, **SHA-1**도 2017년 SHAttered 공격으로 **같은 SHA-1을 가진 서로 다른 PDF 두 개**가 공개됐어요.
- 실제 사고: SHAttered 직후 누군가 그 PDF 두 개를 WebKit의 **Subversion 저장소**에 커밋했는데, Subversion 서버가 **SHA-1로 중복 제거(rep-sharing)**를 하고 있어서 저장소가 손상됐어요. Apache는 1.9.6/1.8.18에서 이를 고쳤어요.
- 파일 저장 서비스에서 같은 일이 생기면, 공격자가 먼저 올린 블록이 피해자의 정상 블록을 **대신하는** 중복 제거 오염이 가능해져요.

**정리**

| 해시 | 우연한 충돌 | 의도적 충돌 | 중복 제거 키로 |
|---|---|---|---|
| CRC32 등 체크섬 | 흔함 | 쉬움 | ❌ 오류 검출용일 뿐이에요 |
| MD5 | 매우 드묾 | **쉬움** | ❌ |
| SHA-1 | 매우 드묾 | **가능 (2017년 시연)** | ❌ |
| SHA-256 | 사실상 없음 | 알려진 공격 없음 | ✅ Dropbox가 쓰는 방식 |

- 블록 **위치를 찾는** 용도(예: 안정 해시)에는 빠른 비암호 해시도 괜찮지만, **내용의 동일성을 판정**하는 용도에는 충돌 저항성이 있는 암호 해시가 필요해요. (→ [5장 답변 8번](../Ch5/answers.md#8-안정-해시에-쓸-해시-함수는-어떻게-고르나요-sha-1이-꼭-필요한가요), [9장 답변 7번](../Ch9/answers.md#7-중복-콘텐츠-검사에서-체크섬해시과-simhash-minhash는-어떻게-다른가요))
- 해시가 같아도 **블록 크기까지 같은지** 함께 확인하면 값싼 추가 안전장치가 돼요.

(출처: [Dropbox, "Streaming File Synchronization"](https://dropbox.tech/infrastructure/streaming-file-synchronization), [SHAttered](https://shattered.io/), [Apache Subversion SHA-1 권고문](https://subversion.apache.org/security/sha1-advisory.txt), [LBFS 논문](https://pdos.csail.mit.edu/papers/lbfs:sosp01/lbfs.pdf))

---

## 5. 사용자 간 중복 제거는 왜 보안·프라이버시 문제가 되나요? 어떻게 막나요?

notes에 "업로드가 순식간에 끝나면 누군가 이 파일을 이미 갖고 있다는 게 드러난다"는 요점이 있어요. (→ [notes.md 「저장소 공간 절약」의 중복 제거 주의점](notes.md#저장소-공간-절약-storage-optimization)) 원서가 **계정 단위**로 중복을 제거하는 것도 이 문제와 관련이 있어요.

여기서는 실제로 보고된 공격과 대응책을 정리해요.

**문제가 되는 조건:** **사용자 간(cross-user)** 중복 제거 + **클라이언트 측(client-side)** 중복 제거. 즉 클라이언트가 해시를 먼저 보내고, 서버가 "이미 있으니 안 올려도 돼"라고 답하는 구조예요. 이 응답(또는 업로드에 걸린 시간·트래픽)이 **다른 사람의 저장소에 대한 정보**를 새어 나가게 해요.

**보고된 공격**

| 공격 | 방법 | 출처 |
|---|---|---|
| **파일 존재 확인** | 특정 파일(유출 문서, 불법 파일 등)을 올려 보고 업로드가 생략되면 → 누군가 이미 갖고 있음 | Harnik 외 (IEEE S&P 매거진, 2010) |
| **나머지 정보 알아내기** | 내용 대부분을 아는 양식 문서(예: 이름·급여·PIN만 다른 문서)를 후보 값마다 만들어 올려 보고, 업로드가 생략되는 후보 = 피해자의 실제 값 | Harnik 외 (2010). Dropbox, Mozy 같은 실제 서비스에서 가능함을 확인했다고 후속 연구가 정리해요 |
| **해시만으로 파일 가져오기** | 클라이언트를 조작해 "이 해시의 블록은 내 것"이라고 주장 → 서버가 해시만 믿고 그 블록을 내 계정에 연결 → 해시만 알면 **남의 파일을 내려받기** | Mulazzani 외, "Dark Clouds on the Horizon" (USENIX Security 2011). 당시 Dropbox가 대응책을 적용했다고 연구팀이 밝혔어요 |

**대응책**

| 대응 | 방법 | 대가 |
|---|---|---|
| **계정 단위 중복 제거** (원서의 선택) | 같은 사용자 안에서만 중복 제거 | 사용자 간 절약을 포기해요 |
| **서버 측 중복 제거만** | 클라이언트는 항상 블록을 다 올리고, 서버가 저장할 때만 합침 | 저장 공간은 아끼지만 **대역폭 절약은 없어요** |
| **무작위 임계값** (Harnik 외 제안) | 파일마다 무작위 임계값을 정해, 그 수만큼 사본이 쌓이기 전에는 업로드를 생략하지 않음 | 추가 업로드 트래픽, 확률적으로만 막아요 |
| **소유 증명 (Proof of Ownership)** | 해시만이 아니라, 서버가 낸 질문(파일 일부에서 계산한 값)에 답해야 블록을 연결해 줌 | 프로토콜이 복잡해져요 (Halevi 외, CCS 2011) |
| **수렴 암호화 (Convergent Encryption) / MLE** | 키를 **내용의 해시**에서 만들어, 같은 내용은 같은 암호문이 되게 함 → 암호화한 채로 중복 제거 가능 | 내용을 **추측할 수 있는 파일**은 후보를 다 암호화해 보면 알아낼 수 있어요. DupLESS는 별도 키 서버로 이 약점을 줄여요 |

**알아둘 점**
- 사용자별 키로 암호화하면 같은 내용도 다른 암호문이 되어 사용자 간 중복 제거가 안 돼요(notes의 지적). **중복 제거와 강한 암호화는 서로 부딪혀요.** (→ 15번)
- 내용 기반 청킹(3번)은 **청크 경계 자체**가 내용 정보를 드러낼 수 있어요. 그래서 restic은 저장소마다 **무작위 Rabin 다항식**을 골라 이런 워터마크 공격을 어렵게 해요.
- Dropbox 공식 자료가 밝힌 건 두 가지예요. (1) **저장 계층**: 블록 서버는 "해시 → 암호화된 내용" 키-값 저장소이고 "사용자·파일에 대해 아무것도 모른다"(2014년 글), 블록 저장 서버는 해시로 블록을 꺼내는 **내용 주소 저장소(CAS)**다(현재 보안 아키텍처 페이지). 그래서 같은 내용의 블록은 사용자와 무관하게 같은 키로 저장되는 구조예요. (2) **업로드 생략 범위**: 커밋 때 메타서버는 "그 해시가 알려져 있는가"와 "**이 사용자/네임스페이스가 접근 권한이 있는가**"를 함께 보고, 둘 중 하나라도 아니면 "need blocks"로 업로드를 요구해요(2014년 글, 1번). 즉 다른 사용자만 가진 블록은 해시만 대서 가져올 수 없어요. 이는 "2012년 2월 Dropbox가 사용자 간 중복 제거를 끈 것을 관찰했다"는 Xu·Chang·Zhou(ASIACCS 2013)의 각주, "Dropbox가 최근 클라이언트 측 중복 제거를 중단했다"는 2011년 발표 슬라이드와도 맞아요. 다만 사용자 간 **저장 공간** 중복 제거를 한다/안 한다를 Dropbox가 직접 밝힌 문서는 없고, 2014년 이후 이 규칙이 바뀌었는지도 공개되지 않았어요(**확인 필요**).

(출처: [Harnik, Pinkas, Shulman-Peleg, "Side Channels in Cloud Services: Deduplication in Cloud Storage" (doi:10.1109/MSP.2010.187)](https://doi.org/10.1109/MSP.2010.187), [후속 연구의 정리 (Zuo 외, arXiv:1703.05126)](https://arxiv.org/abs/1703.05126), [Mulazzani 외 (USENIX Security 2011)](https://www.usenix.org/conference/usenix-security-11/dark-clouds-horizon-using-cloud-storage-attack-vector-and-online-slack), [발표 슬라이드](https://static.usenix.org/event/sec11/tech/slides/mulazzani.pdf), [Dropbox Tech Blog, "Streaming File Synchronization" (2014)](https://dropbox.tech/infrastructure/streaming-file-synchronization), [Dropbox, "Under the hood: Architecture overview"](https://www.dropbox.com/business/trust/security/architecture), [Xu, Chang, Zhou, "Weak Leakage-Resilient Client-side Deduplication of Encrypted Data in Cloud Storage" (ASIACCS 2013) 각주 3](https://www.comp.nus.edu.sg/~changec/publications/2013_asiaccs.pdf), [Halevi 외, "Proofs of Ownership in Remote Storage Systems"](https://eprint.iacr.org/2011/207), [Bellare 외, "DupLESS" (USENIX Security 2013)](https://www.usenix.org/conference/usenixsecurity13/technical-sessions/presentation/bellare), [restic 문서](https://restic.readthedocs.io/en/stable/100_references.html))

---

## 6. 이어 올리기(resumable upload)는 실제로 어떻게 구현하나요?

notes의 API 절에 "최초 요청으로 URL 받기 → 업로드하며 상태 확인 → 중단되면 이어서"라는 3단계가 있어요. (→ [notes.md 「API」](notes.md#api))

**구글 드라이브 API의 실제 프로토콜**

```
① 세션 시작
   POST /upload/drive/v3/files?uploadType=resumable
   (선택) X-Upload-Content-Type, X-Upload-Content-Length 헤더
   → 200 OK, Location: <세션 URI>

② 조각 업로드 (256KB의 배수 단위, 마지막 조각만 예외)
   PUT <세션 URI>
   Content-Range: bytes 0-524287/2000000
   → 308 Resume Incomplete (아직 남음)  /  200·201 (완료)

③ 끊겼으면 상태 확인
   PUT <세션 URI>   (본문 없음)
   Content-Range: bytes */2000000
   → 308 + Range: bytes=0-524287  → 524288부터 다시 보냄

④ 404 Not Found → 세션 만료. 처음부터 다시 시작
```

- 세션 URI는 **1주일 뒤 만료**돼요.
- **5MB 이하**의 작은 파일은 단순 업로드(`uploadType=media`)를 쓰고, 그보다 크면 이어 올리기를 권해요. notes의 "작은 파일은 단순 업로드" 구분과 같아요.

**표준화 흐름**

| 방식 | 오프셋 확인 | 이어 보내기 |
|---|---|---|
| 구글 드라이브 API | 빈 `PUT` + `Content-Range: bytes */전체` → `308` + `Range` | `PUT` + `Content-Range` |
| **tus 1.0** (오픈 프로토콜) | `HEAD` → `Upload-Offset` 헤더 | `PATCH` + `Upload-Offset`, `Content-Type: application/offset+octet-stream` |
| **IETF Resumable Uploads** | tus에서 출발한 HTTP 표준 초안 (2026년 11월 기준 draft-15) | 헤더 이름은 tus와 달라요 |

**서버 쪽 구현 포인트**
- **업로드 세션 테이블:** `(upload_id, user_id, 전체 크기, 받은 오프셋, 만료 시각, 기대 체크섬)`. 오프셋은 **디스크에 실제로 쓴 뒤**에만 올려야, 서버가 죽었다 살아나도 "어디까지 받았는지"가 정확해요.
- **저장소 연결:** S3라면 **멀티파트 업로드**에 그대로 대응시킬 수 있어요. 조각(part)은 5MiB~5GiB(마지막 조각은 제한 없음), 최대 10,000개, 객체 최대 48.8TiB예요. 최대 10GB 파일(notes의 가정)도 충분히 담아요.
- **만료된 세션 청소:** 완료되지 않은 조각은 저장 비용이 계속 나가요. 수명 주기 규칙으로 일정 기간 뒤 지워요.
- **완료 시 검증:** 전체 체크섬을 비교한 뒤에야 메타데이터를 "uploaded"로 바꿔요. (→ [notes.md 「파일 업로드 흐름」](notes.md#파일-업로드-흐름-file-upload-flow))

**블록 방식이면 이어 올리기가 거의 공짜예요.** 1번의 commit → need blocks 구조에서는 블록마다 해시가 이름이라 **각 블록 업로드가 멱등(idempotent)**해요. 끊겼다가 다시 commit하면 서버가 "아직 없는 블록"만 알려 주니, 별도의 오프셋 관리 없이 남은 블록만 올리면 돼요. 동영상을 조각내서 병렬·이어 올리기 하는 14장의 방식과도 같은 원리예요. (→ [14장 notes 「속도 최적화」](../Ch14/notes.md#속도-최적화-speed-optimizations))

(출처: [Google Drive API 「Upload file data」](https://developers.google.com/workspace/drive/api/guides/manage-uploads), [tus 1.0 프로토콜](https://tus.io/protocols/resumable-upload), [IETF draft-ietf-httpbis-resumable-upload-15](https://www.ietf.org/archive/id/draft-ietf-httpbis-resumable-upload-15.html), [Amazon S3 멀티파트 업로드 한도](https://docs.aws.amazon.com/AmazonS3/latest/userguide/qfacts.html))

---

## 7. 개략적 추정을 다시 하면 어떻게 되나요? 저장 공간, 메타데이터, 알림 연결 수까지 계산하면?

500PB가 "가입자 5천만 × 10GB"라는 **할당 최대치**이고 실제 증가량은 하루 약 10TB라는 검토, 원서의 QPS 추정은 notes에 있어요. (→ [notes.md 「제약 조건과 가정」](notes.md#제약-조건과-가정-constraints-and-assumptions))

여기서는 원서가 다루지 않은 **복제, 메타데이터, 알림 연결**까지 넣어 봐요.

```python
DAY = 24 * 3600
dau, users = 10_000_000, 50_000_000          # 원서 가정: DAU 1천만, 가입자 5천만
uploads_per_user, avg_file = 2, 500 * 10**3  # 하루 2개, 평균 500KB
quota = 10 * 10**9                           # 사용자당 10GB

upload_qps = dau * uploads_per_user / DAY
print(f"업로드 QPS ≈ {upload_qps:,.0f}, 피크(×2) ≈ {upload_qps*2:,.0f}")
daily = dau * uploads_per_user * avg_file
print(f"하루 신규 데이터 ≈ {daily/1e12:,.0f} TB, 1년 ≈ {daily*365/1e15:,.2f} PB")
print(f"할당 최대치 = {users * quota / 1e15:,.0f} PB (5천만 × 10GB)")
print(f"1년 치를 3벌 복제하면 ≈ {daily*365*3/1e15:,.1f} PB, 1.5배 삭제 코딩이면 ≈ {daily*365*1.5/1e15:,.1f} PB")

# 메타데이터: 500KB 파일은 블록 1개. 파일·버전·블록 행을 합쳐 파일당 약 1KB 가정
files_per_year = dau * uploads_per_user * 365
print(f"1년 신규 파일 = {files_per_year/1e8:,.0f}억 개 → 메타데이터(1KB/파일) ≈ {files_per_year*1e3/1e12:,.1f} TB")

# 알림: 온라인 기기마다 롱 폴링 연결 1개. 동시 접속 비율·기기 수는 가정
for online_ratio, devices in [(0.3, 1.5), (0.5, 2)]:
    conns = dau * online_ratio * devices
    print(f"동시 접속 {online_ratio:.0%} × 기기 {devices}대 → 연결 {conns/1e4:,.0f}만 개"
          f" → 서버당 50만 연결이면 {conns/500_000:,.0f}대 (+여유)")
# 롱 폴링 타임아웃마다 재요청: 60초 주기라면 '빈 응답' QPS
print(f"연결 1,000만 개, 60초마다 재연결 → 재요청 ≈ {10_000_000/60:,.0f} QPS")
```

실행 결과:
```
업로드 QPS ≈ 231, 피크(×2) ≈ 463
하루 신규 데이터 ≈ 10 TB, 1년 ≈ 3.65 PB
할당 최대치 = 500 PB (5천만 × 10GB)
1년 치를 3벌 복제하면 ≈ 10.9 PB, 1.5배 삭제 코딩이면 ≈ 5.5 PB
1년 신규 파일 = 73억 개 → 메타데이터(1KB/파일) ≈ 7.3 TB
동시 접속 30% × 기기 1.5대 → 연결 450만 개 → 서버당 50만 연결이면 9대 (+여유)
동시 접속 50% × 기기 2대 → 연결 1,000만 개 → 서버당 50만 연결이면 20대 (+여유)
연결 1,000만 개, 60초마다 재연결 → 재요청 ≈ 166,667 QPS
```

**읽는 법**
- **업로드 QPS는 정확히 약 231이에요.** 원서는 이를 약 240으로 어림했어요. 수백 QPS는 API 서버 몇 대로 충분해서, 이 문제의 어려움은 처리량이 아니에요.
- **저장 공간:** 실제 증가량은 1년 3.65PB이고, 복제까지 넣어도 수 PB~10PB 수준이에요. 500PB는 "모두가 할당량을 꽉 채우면"이라는 상한이라, 처음부터 그만큼 사 둘 필요는 없어요. 대신 **지속적으로 늘려 가는 저장 계층**과 콜드 스토리지가 중요해요. (→ 14번)
- **메타데이터:** 1년에 파일 73억 개, 수 TB예요. DB 한 대에 넣기는 부담스럽고 **샤딩**이 필요한 규모예요. (→ 8번)
- **알림 연결이 의외의 병목이에요.** 동시 접속 기기 수백만~천만 개가 롱 폴링 연결을 하나씩 잡고 있고, 타임아웃마다 재요청이 와요. 위 가정에선 **초당 약 17만 건**으로 업로드 QPS의 수백 배예요. 롱 폴링 타임아웃을 길게 잡거나 웹소켓을 검토하는 이유예요. (→ 10번)
- 동시 접속 비율, 기기 수, 서버당 연결 수(50만), 파일당 메타데이터 1KB, 재연결 주기 60초는 모두 **가정**이에요. 면접에서는 가정을 먼저 말하고 계산하면 돼요.

> 💡 보충: 원서가 "Dropbox는 알림 서버 한 대에 100만 개 이상의 연결이 열려 있다고 밝혔다"고 한 것과 비교하면, 서버당 50만 연결은 보수적인 가정이에요. (→ [notes.md 「장애 처리」](notes.md#장애-처리-failure-handling))

---

## 8. 메타데이터 DB는 어떻게 샤딩하고, 강한 일관성은 어떻게 지키나요? 실제 Dropbox(Edgestore)는 어떻게 하나요?

원서가 강한 일관성 때문에 관계형 DB를 고르고, 캐시는 DB 변경 시 무효화한다는 내용은 notes에 있어요. (→ [notes.md 「메타데이터 데이터베이스」](notes.md#메타데이터-데이터베이스-metadata-database)) 일관성 모델의 정의와 복제 지연 문제는 6장·1장 답변에 있어요. (→ [6장 답변 7번](../Ch6/answers.md#7-강한-일관성-약한-일관성-결과적-일관성은-어떻게-다른가요-내가-쓴-건-내가-읽는다read-your-writes는-어떻게-보장하나요), [1장 답변 16번](../Ch1/answers.md#16-복제-지연-때문에-방금-쓴-데이터가-안-보이는-문제는-어떻게-해결하나요))

**샤딩 키: 무엇을 한곳에 모아야 하나?**

트랜잭션이 필요한 데이터는 **같은 샤드**에 있어야 단일 DB 트랜잭션으로 처리할 수 있어요. 파일 저장 서비스에서 가장 흔한 트랜잭션은 "한 폴더 트리 안에서 파일 추가·이동·이름 변경"이에요.

| 샤딩 키 | 장점 | 문제 |
|---|---|---|
| `user_id` (notes의 저장소 샤딩) | 한 사용자의 데이터가 한곳에 | **공유 폴더**는 여러 사용자에게 걸쳐 있어요. 누구 샤드에 둘까요? |
| **`namespace_id`** (워크스페이스·공유 폴더 단위) | 한 폴더 트리의 파일·버전·블록 목록이 한곳에 → 트리 안 작업은 단일 샤드 트랜잭션 | 아주 큰 공유 폴더는 핫스팟, 네임스페이스 **사이** 이동은 샤드를 넘나들어요 |
| `file_id` 해시 | 고르게 분산 | 폴더 목록 조회·이동이 전부 여러 샤드에 걸쳐요 |

Dropbox의 2014년 글은 서버 파일 시스템을 **네임스페이스 + 상대 경로**로 식별하고, 네임스페이스마다 단조 증가하는 **저널 ID**를 둔다고 설명해요. notes 스키마의 workspace(원서의 namespace)와 같은 단위예요. 다만 Dropbox가 이 저널을 **네임스페이스 기준으로 샤딩**한다고 직접 밝힌 1차 자료는 찾지 못했어요(**확인 필요**). 공개된 건 이 정도예요: 보안 아키텍처 페이지는 파일 메타데이터가 "샤딩·복제된 MySQL 기반 DB"에 있다고만 하고 샤딩 키는 밝히지 않아요. Dropbox의 파일 저널 특허(US10936622B2)는 네임스페이스마다 따로 증가하는 저널 ID(SJID)를 두고, 네임스페이스 사이 작업은 램포트 시계로 순서를 맞추며 "cross-shard or cross-namespace listing"이라고 적어서 네임스페이스 단위 분할을 암시하지만, 샤드 키를 명시하진 않아요. 네임스페이스 해시로 샤딩한다고 분명히 밝힌 건 저널이 아니라 검색 색인 Firefly예요. 샤딩 키의 일반 원칙은 1장 답변을 보세요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

**실제 Dropbox: Edgestore**

| 항목 | 공개된 내용 |
|---|---|
| 정체 | Dropbox의 메타데이터 저장소. 처음엔 그냥 MySQL을 쓰다가, 기능을 계속 덧붙이는 대신 DB를 추상화하는 계층으로 만들었어요 (2016년 글 기준 약 4년 운영) |
| 데이터 모델 | **엔티티(Entity)**와 **연관(Association)**. 예: 사용자–공유 폴더 관계를 양방향 연관으로 표현해서, 접근 권한 제거가 연관 하나 삭제로 끝나요 |
| 저장 | 엔진이 API를 **샤딩된 MySQL(InnoDB)** 명령으로 바꿔요. 2018년 글 기준 수천 대의 MySQL 노드, 수 PB의 메타데이터, **초당 1,000만 요청** |
| 일관성 | **기본은 강한 일관성**이고, 그래서 **쓰기 때 캐시를 무효화**해요. 낡은 값을 견딜 수 있는 클라이언트는 결과적 일관성을 선택할 수 있어요 |
| 캐시 | 강한 일관성 캐시가 클라이언트 읽기의 **95% 이상**을 흡수해요 |
| 샤드 넘는 트랜잭션 | 관련 데이터를 "colo"로 묶어 같은 샤드에 두지만, 사용자와 그가 남과 공유한 콘텐츠처럼 **묶기 어려운 관계**가 있어요. 그래서 외부 트랜잭션 레코드를 둔 **변형 2PC**를 만들었고, 전체 트랜잭션 중 여러 샤드에 걸치는 건 **5~10%**예요 |

**정리하면**
- 원서의 "관계형 DB + 캐시 무효화"는 실제 Dropbox와 방향이 같아요. 다만 실제로는 **수천 개 샤드 위에 추상화 계층**을 두고, 대부분의 작업은 **단일 샤드**에서 끝나게 데이터를 배치한 뒤, 남는 경우만 분산 트랜잭션으로 처리해요.
- 캐시 무효화와 DB 갱신 사이의 경쟁 조건 문제는 1장 답변을 보세요. (→ [1장 답변 6번](../Ch1/answers.md#6-저장소-원본을-갱신하는-연산과-캐시를-갱신하는-연산이-단일-트랜잭션으로-처리되어야-한다는-무슨-뜻인가요))

(출처: [Dropbox, "(Re)Introducing Edgestore" (2016)](https://dropbox.tech/infrastructure/reintroducing-edgestore), [Dropbox, "Cross shard transactions at 10 million requests per second" (2018)](https://dropbox.tech/infrastructure/cross-shard-transactions-at-10-million-requests-per-second), [Dropbox, "Streaming File Synchronization"](https://dropbox.tech/infrastructure/streaming-file-synchronization), [Dropbox, "Under the hood: Architecture overview"](https://www.dropbox.com/business/trust/security/architecture), [Dropbox 특허 US10936622B2 "Storage interface for synchronizing content"](https://patents.google.com/patent/US10936622B2/en), [Dropbox, "Firefly: Instant, Full-Text Search Engine for Dropbox" (2015)](https://dropbox.tech/infrastructure/firefly-instant-full-text-search-engine))

---

## 9. 알림을 받은 클라이언트는 "무엇이 바뀌었는지" 어떻게 알아내나요? 커서(cursor)와 변경 저널은 무엇인가요?

notes의 흐름은 "알림 수신 → API 서버에서 메타데이터 조회 → 블록 다운로드"예요. (→ [notes.md 「파일 다운로드 흐름」](notes.md#파일-다운로드-흐름-file-download-flow)) 그런데 알림에는 보통 **"바뀐 게 있다"는 사실만** 들어 있어요. 무엇이 바뀌었는지는 **변경 저널 + 커서**로 알아내요.

**변경 저널(change journal):** 네임스페이스마다 모든 변경(추가·수정·삭제·이동)을 **번호 순서대로** 쌓은 추가 전용 로그예요. Dropbox는 이걸 **SFJ(Server File Journal)**라고 부르고, 각 행에 네임스페이스 안에서 단조 증가하는 **저널 ID(JID)**를 붙여요.

**커서(cursor):** "이 클라이언트가 저널을 **어디까지 읽었는지**"를 나타내는 값이에요. Dropbox 데스크톱 클라이언트는 네임스페이스마다 커서(JID)를 하나씩 들고 있고, `list` 호출에 커서를 넘기면 **그 뒤의 새 행만** 돌려받아요.

```
저널(네임스페이스 42):  JID 101 add a.txt | 102 edit b.doc | 103 delete c.png | 104 ...
클라이언트 커서 = 102
→ list(cursor=102) → [103 delete c.png, 104 ...], 새 커서 = 104
```

**실제 API 비교**

| | 커서 얻기 | 변경 가져오기 | "바뀐 게 있나?" 알림 |
|---|---|---|---|
| **Dropbox API** | `list_folder` 결과의 `cursor` | `list_folder/continue(cursor)` | `list_folder/longpoll(cursor)` → `changes: true/false`. 타임아웃 기본 30초, 최대 480초 + 최대 90초 무작위 지터 |
| **Google Drive API** | `changes.getStartPageToken` | `changes.list(pageToken)` → `nextPageToken`(다음 쪽) 또는 `newStartPageToken`(끝, 저장해 둠) | `changes.watch` 웹훅. 알림에는 **변경 내용이 없어서** 받은 뒤 `changes.list`를 불러야 해요 |

**왜 이렇게 나눌까요?**
- **알림이 유실돼도 괜찮아요.** 알림은 "깨워 주는" 역할만 해요. 알림을 놓쳐도 다음에 커서로 물어보면 빠짐없이 받아요. 알림 서버 장애 시 "다른 서버로 재접속"만 하면 되는 이유이기도 해요. (→ [notes.md 「장애 처리」](notes.md#장애-처리-failure-handling))
- **오프라인 기기도 같은 방식이에요.** 며칠 뒤 접속해도 커서 뒤의 변경을 순서대로 받으면 돼요. notes의 "오프라인 백업 큐" 역할을 사실상 저널 + 커서가 해요. (→ [notes.md 「파일 다운로드 흐름」의 검토](notes.md#파일-다운로드-흐름-file-download-flow))
- **순서가 보장돼요.** "a 생성 → a 이름을 b로 변경"을 거꾸로 적용하면 깨지는데, 저널 순서대로 적용하면 안전해요.
- 커서가 너무 오래되면(저널이 정리됨) 서버가 **reset**을 알리고 클라이언트는 전체 목록을 다시 받아요. Dropbox longpoll도 이 경우 `reset` 오류로 알려요.
- 대량 지터는 수많은 클라이언트가 동시에 재요청하는 **쇄도(thundering herd)**를 막으려는 장치예요. (→ [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터))

(출처: [Dropbox, "Streaming File Synchronization"](https://dropbox.tech/infrastructure/streaming-file-synchronization), [Dropbox .NET SDK `ListFolderLongpollArg`](https://dropbox.github.io/dropbox-sdk-dotnet/gh-pages/obj/api/Dropbox.Api.Files.ListFolderLongpollArg.html), [Google Drive API 「Retrieve changes」](https://developers.google.com/workspace/drive/api/guides/manage-changes))

> 💡 보충: longpoll 타임아웃 범위(30~480초)는 Dropbox 공식 포럼의 직원 답변과 SDK 문서에서 확인했어요. (→ [Dropbox 포럼](https://www.dropboxforum.com/discussions/101000014/dbfilesuserauthroutes-listfolderlongpolltimeout-is-timing-out/222429))

---

## 10. 알림 서비스에 롱 폴링, 웹소켓, SSE 중 무엇을 쓰나요? 수백만 개 연결은 어떻게 관리하나요?

원서가 롱 폴링을 고른 이유(단방향, 알림이 드묾)와 "롱 폴링은 엄밀히 푸시가 아니다"라는 검토는 notes에 있어요. (→ [notes.md 「알림 서비스」](notes.md#알림-서비스-notification-service)) 세 방식의 동작과 롱 폴링의 단점은 12장 notes에 있어요. (→ [12장 notes 「통신 프로토콜」](../Ch12/notes.md#통신-프로토콜-communication-protocols))

**세 가지에 SSE까지 넣어 비교하면**

| | 롱 폴링 | SSE (Server-Sent Events) | 웹소켓 |
|---|---|---|---|
| 방향 | 서버 → 클라이언트 (응답으로) | 서버 → 클라이언트 | 양방향 |
| 연결 | 알림마다·타임아웃마다 **재연결** | 하나를 계속 유지, 끊기면 브라우저가 **자동 재연결** | 하나를 계속 유지 |
| 프로토콜 | 평범한 HTTP | 평범한 HTTP (`text/event-stream`) | HTTP 업그레이드 후 별도 프로토콜 |
| 프록시·방화벽 | 가장 무난해요 | 대체로 무난해요 | 중간 장비에 따라 문제될 수 있어요 |
| 재요청 부하 | 타임아웃마다 빈 요청 (→ 7번 계산) | 거의 없어요 | 거의 없어요 |
| 놓친 알림 처리 | 커서로 다시 조회 (→ 9번) | `Last-Event-ID`로 이어 받기 | 직접 구현 |

**이 설계에서의 판단**
- 알림 내용이 "바뀐 게 있음" 한 비트 수준이고 실제 데이터는 커서로 따로 가져와요(9번). 그래서 **어떤 방식을 써도 알림 채널은 단순**해요. 가장 호환성이 좋은 롱 폴링으로 시작하는 원서의 선택은 합리적이에요. 실제 Dropbox 공개 API도 `list_folder/longpoll`을 제공해요.
- 동시 연결이 아주 많아지면 **재연결 부하**(7번에서 초당 약 17만 건)가 커져요. 이때 롱 폴링 타임아웃을 늘리거나(Dropbox는 최대 480초까지 허용), 연결을 유지하는 SSE·웹소켓을 검토해요.
- 모바일 앱은 백그라운드에서 연결을 유지하기 어려워요. 그래서 원서는 device 테이블에 **푸시 알림용 `push_id`**를 둬요(notes의 스키마 보충). 앱이 꺼져 있으면 APNs·FCM 같은 모바일 푸시로 깨워요.

**수백만 개 연결 관리**
- **연결 서버는 상태를 가져요.** "어떤 기기가 어느 서버에 붙어 있나"를 알아야 알림을 보낼 수 있어요. 보통 연결 서버들이 **pub/sub(예: 네임스페이스별 채널)**을 구독하고, 메타데이터가 바뀌면 해당 채널로 발행해요. 12장 채팅 서버의 서비스 탐색·접속 상태 관리와 같은 문제예요. (→ [12장 notes 「접속 상태」](../Ch12/notes.md#접속-상태-online-presence))
- **서버 한 대가 죽으면 대량 재접속이 와요.** notes의 원서 보충처럼 복구가 느려요. 클라이언트 재접속에 **지수 백오프 + 지터**를 넣고, 재접속 직후 커서로 놓친 변경을 받게 하면 알림 유실 없이 넘어가요.
- **연결당 메모리를 줄여야 해요.** 연결 하나에 스레드 하나를 쓰면 수십만 개를 못 버텨요. 이벤트 루프(epoll 등) 기반 비동기 서버를 써요.

(출처: [MDN 「Using server-sent events」](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events/Using_server-sent_events), [HTML 표준 「Server-sent events」](https://html.spec.whatwg.org/multipage/server-sent-events.html), [Dropbox .NET SDK `ListFolderLongpollArg`](https://dropbox.github.io/dropbox-sdk-dotnet/gh-pages/obj/api/Dropbox.Api.Files.ListFolderLongpollArg.html))

---

## 11. 동기화 충돌은 어떻게 감지하나요? "충돌 사본" 방식과 OT·CRDT는 어떻게 다른가요?

"먼저 처리된 쪽이 이기고, 진 쪽은 두 사본을 받아 병합하거나 덮어쓴다"는 원서 정책과, 실시간 공동 편집은 OT·CRDT를 쓴다는 보충은 notes에 있어요. (→ [notes.md 「동기화 충돌」](notes.md#동기화-충돌-sync-conflicts))

**충돌은 어떻게 감지하나요? "내가 수정한 기준 버전"을 함께 보내요.**

클라이언트가 파일을 고쳐 올릴 때 "나는 **버전 7을 바탕으로** 고쳤다"는 정보를 같이 보내요. 서버는 조건부 갱신을 해요.

```sql
UPDATE file SET latest_version = 8, ...
 WHERE file_id = :id AND latest_version = 7;   -- 영향받은 행이 0이면 충돌
```

사용자 1이 먼저 버전 8을 만들었다면 사용자 2의 "버전 7 기반" 요청은 0행이 갱신되어 **충돌**로 판정돼요. 이것이 낙관적 동시성 제어(optimistic concurrency control)이고, HTTP에서는 `If-Match: <ETag>` + `412 Precondition Failed`로 같은 일을 해요. 여러 복제본이 동시에 쓰기를 받는 시스템이라면 벡터 시계 같은 장치가 필요하지만(→ [6장 답변 8번](../Ch6/answers.md#8-벡터-시계로-충돌을-어떻게-감지하나요-단계별-예시로-보여주세요)), 이 설계는 메타데이터 DB가 **한 곳에서 순서를 정해** 주니 버전 번호 비교로 충분해요.

**충돌을 어떻게 해결하나요? 세 가지 접근**

| 방식 | 동작 | 장점 | 단점 | 쓰는 곳 |
|---|---|---|---|---|
| **최종 쓰기 승리 (LWW)** | 나중 것으로 덮어씀 | 단순 | **조용히 데이터가 사라져요.** 파일 저장소엔 부적합 | (→ [6장 답변 9번](../Ch6/answers.md#9-벡터-시계의-단점은-무엇이고-최종-쓰기-승리lww와-비교하면-어떤가요)) |
| **충돌 사본 (conflicted copy)** | 먼저 온 쪽이 원본이 되고, 진 쪽은 **별도 파일**로 남김 | 아무것도 잃지 않아요. 파일 형식을 몰라도 돼요 | 사람이 직접 합쳐야 해요 | Dropbox, 원서 설계 |
| **OT / CRDT** | 편집을 "글자 삽입·삭제" 같은 **연산 단위**로 보내고 자동으로 합침 | 실시간 공동 편집, 충돌 사본이 안 생겨요 | **문서 구조를 이해해야** 해요. 임의의 바이너리 파일엔 못 써요 | 구글 문서(OT) |

- Dropbox의 충돌 사본은 파일 이름에 **편집자 이름, "conflicted copy", 저장 날짜**가 붙어요. Dropbox 도움말은 생기는 경우로 ① 두 사람이 동시에 편집, ② 한 사람이 **오프라인에서** 편집하는 동안 다른 사람이 같은 파일을 편집, ③ 다른 사람 컴퓨터에 열려 있는 파일이 자동 저장되는 경우를 들어요. 해결책으로는 두 버전을 비교해 손으로 합치라고 안내해요.
- **OT(Operational Transformation):** 구글 문서는 2010년 새 편집기부터 OT를 썼어요. 동시에 들어온 두 연산의 위치를 서로에 맞게 **변환**해서 같은 결과로 수렴시켜요. 보통 **중앙 서버**가 연산 순서를 정해요.
- **CRDT(Conflict-free Replicated Data Type):** 연산이 **어떤 순서로 도착해도** 같은 결과가 나오도록 자료구조를 설계해요. 중앙 서버 없이 P2P·오프라인 편집에 유리해요.
- 그래서 원서가 **공동 편집을 범위 밖**으로 둔 거예요. 파일 동기화 서비스는 "내용을 모르는 바이트 덩어리"를 다루니 충돌 사본이 현실적인 선택이에요.

(출처: [Dropbox 도움말 「What's a conflicted copy?」](https://help.dropbox.com/organize/conflicted-copy), [Google Drive Blog, "What's different about the new Google Docs: Conflict resolution" (2010)](https://drive.googleblog.com/2010/09/whats-different-about-new-google-docs_22.html), [RFC 9110 13.1.1절 If-Match](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1.1))

---

## 12. 오프라인에서 편집한 내용은 다시 접속했을 때 어떻게 동기화되나요?

notes는 오프라인 클라이언트 쪽으로 **들어오는** 변경(오프라인 백업 큐, 다시 접속하면 pull)을 다뤄요. (→ [notes.md 「파일 다운로드 흐름」](notes.md#파일-다운로드-흐름-file-download-flow)) 여기서는 반대로 **오프라인 동안 내가 만든** 변경을 어떻게 올리는지 봐요.

**핵심 문제: 방향을 알아야 해요.** 다시 접속했을 때 로컬과 서버가 다르면, 그게 "내가 바꾼 것"인지 "서버에서 바뀐 것"인지 구분해야 해요. 예를 들어 로컬에 파일 X가 없고 서버엔 있다면,
- 내가 오프라인에서 **지운** 걸까요? → 서버에서도 지워야 해요.
- 내가 없는 동안 남이 **새로 만든** 걸까요? → 내려받아야 해요.

두 상태만 비교하면 이 둘을 **구별할 수 없어요.** 그래서 **"마지막으로 서로 같았던 상태"**를 세 번째 기준으로 저장해요.

**Dropbox Nucleus의 세 트리**

| 트리 | 뜻 |
|---|---|
| **Remote Tree** | 클라우드에 있는 사용자 Dropbox의 최신 상태 |
| **Local Tree** | 디스크에서 마지막으로 관찰한 상태 |
| **Synced Tree** | 둘이 마지막으로 "완전히 동기화"됐던 상태 = **병합 기준(merge base)** |

| Synced | Local | Remote | 판단 |
|---|---|---|---|
| X 있음 | X 없음 | X 있음 | 내가 지웠어요 → 서버에서 삭제 |
| X 없음 | X 없음 | X 있음 | 남이 만들었어요 → 다운로드 |
| X v1 | X v2 | X v1 | 내가 고쳤어요 → 업로드 |
| X v1 | X v2 | X v3 | **둘 다 고쳤어요 → 충돌** (→ 11번의 충돌 사본) |

Dropbox는 "병합 기준이 있어야 변경의 **방향**을 알 수 있다"고 설명해요. 목표는 세 트리를 **같은 상태로 수렴**시키는 거예요. git의 3-way merge와 같은 원리예요.

**오프라인 편집 처리 흐름**
1. 오프라인 동안 파일 시스템 변경을 감시해 Local Tree를 갱신해요(업로드는 못 하니 쌓아 둬요).
2. 다시 접속하면 커서로 서버 변경을 받아 Remote Tree를 갱신해요. (→ 9번)
3. 세 트리를 비교해 업로드·다운로드·충돌 사본 생성을 계획하고 실행해요.
4. 성공한 항목만 Synced Tree에 반영해요. 중간에 끊겨도 다음에 같은 비교부터 다시 하면 돼요.

**까다로운 경우들**
- **이동·이름 변경:** 파일에 경로가 아닌 **고유 ID**가 없으면 "a 삭제 + b 생성"으로 보여서 큰 파일을 다시 올리게 돼요. Dropbox는 옛 엔진(Sync Engine Classic)이 이동을 "삭제 + 추가"로 표현해서, 네트워크 요청이 하나 빠지면 서버에서 파일이 사라질 수도 있었다고 밝혔어요. Nucleus는 고유 ID와 **원자적 이동**을 써요.
- **폴더 순환:** 두 사용자가 오프라인에서 서로의 폴더를 상대 폴더 안으로 옮기면 순환이 생겨요. Dropbox 글에 따르면 옛 엔진은 폴더를 복제해 합쳤고, Nucleus는 원래 폴더를 유지하고 **먼저 업로드된 이동**을 따라요.
- **삭제한 폴더 안에 남이 파일을 추가:** 삭제를 그대로 적용하면 남의 새 파일까지 사라져요. 이런 경우는 삭제를 보류하거나 새 파일을 살려 두는 정책이 필요해요.

(출처: [Dropbox, "Testing sync at Dropbox" (2020)](https://dropbox.tech/infrastructure/-testing-our-new-sync-engine), [Dropbox, "Rewriting the heart of our sync engine" (2020)](https://dropbox.tech/infrastructure/rewriting-the-heart-of-our-sync-engine))

---

## 13. 버전 관리는 저장 비용을 얼마나 늘리나요? 실제 서비스는 이력을 얼마나 보관하나요?

원서의 "버전 수 상한 + 중요 버전만 유지" 전략과 구글 드라이브의 보관 정책(30일 또는 새 버전 100개, '영구 보관' 옵션)은 notes에 있어요. (→ [notes.md 「저장소 공간 절약」](notes.md#저장소-공간-절약-storage-optimization))

**블록을 공유하면 버전이 생각보다 싸요.** file_version 행은 **블록 목록**만 가리키고(notes의 스키마), 블록은 해시로 저장되니까, 두 버전이 공유하는 블록은 **한 번만** 저장돼요.

```python
BLOCK = 4 * 2**20
file_size = 100 * 2**20                  # 100MB 파일 → 블록 25개
edits = 100                              # 100번 수정, 매번 블록 1개만 바뀜
blocks = file_size // BLOCK

full_copy = file_size * (edits + 1)                   # 버전마다 파일 전체 저장
block_share = file_size + edits * BLOCK               # 바뀐 블록만 새로 저장
print(f"블록 {blocks}개 파일, 수정 {edits}회")
print(f"버전마다 전체 복사: {full_copy / 2**30:,.2f} GB")
print(f"블록 공유(바뀐 블록만): {block_share / 2**30:,.2f} GB ({full_copy / block_share:.1f}배 절약)")
for keep in (10, 30):
    print(f"최근 {keep}개 버전만 유지: {(file_size + keep * BLOCK) / 2**30:,.2f} GB")
```

실행 결과:
```
블록 25개 파일, 수정 100회
버전마다 전체 복사: 9.86 GB
블록 공유(바뀐 블록만): 0.49 GB (20.2배 절약)
최근 10개 버전만 유지: 0.14 GB
최근 30개 버전만 유지: 0.21 GB
```

**읽는 법**
- 버전마다 파일 전체를 복사하면 100MB 파일이 약 10GB가 돼요. 블록을 공유하면 **약 0.5GB, 20배** 차이예요. 블록 단위 저장은 델타 동기화뿐 아니라 **버전 비용**도 낮춰요.
- 다만 이 계산은 "수정 1회에 블록 1개"라는 **좋은 경우**예요. 3번에서 본 것처럼 고정 블록에 삽입이 생기거나 압축 파일이면 매 버전이 거의 새 블록이라 전체 복사에 가까워져요.
- 버전 수 상한은 여전히 필요해요. 자동 저장하는 앱은 짧은 시간에 수천 개 버전을 만들 수 있어요.

**버전을 지우면 블록도 지울 수 있을까요?** 블록은 **여러 버전·파일(중복 제거 시 여러 사용자)**이 공유하니, 어떤 블록을 아무도 참조하지 않을 때만 지울 수 있어요. 방법은 두 가지예요.

| 방법 | 동작 | 주의 |
|---|---|---|
| 참조 횟수 (reference counting) | 블록마다 참조 수를 두고 0이 되면 삭제 | 참조 수 갱신이 메타데이터 쓰기와 **원자적**이어야 해요. 틀리면 쓰는 중인 블록을 지워요 |
| 표시 후 청소 (mark & sweep) | 주기적으로 모든 버전의 블록 목록을 훑어 참조되는 블록을 표시하고 나머지를 삭제 | 데이터가 크면 오래 걸려요. 방금 올라와 아직 commit 전인 블록을 지우지 않도록 **유예 기간**을 둬요 |

**실제 서비스의 보관 기간**

| 서비스 | 보관 정책 |
|---|---|
| **구글 드라이브** (일반 파일) | 30일이 지나거나 새 버전이 100개 쌓이면 삭제될 수 있어요. 특정 버전은 '영구 보관' 가능 (notes 참고) |
| **Dropbox** | Basic·Plus·Family **30일**, Professional·Essentials·Business·Standard **180일**, Business Plus·Advanced·Enterprise **365일**. 기간을 늘리는 추가 상품이 있어요 (가입 시점부터 적용, 소급 안 됨) |

즉 실제 서비스는 "버전 **개수**" 상한(원서)과 함께 **기간** 상한을 써서, 요금제에 따라 저장 비용과 기능을 맞바꿔요.

(출처: [Dropbox 도움말 「Version history overview」](https://help.dropbox.com/delete-restore/version-history-overview), [Google Drive 도움말](https://support.google.com/drive/answer/2409045))

---

## 14. 콜드 스토리지는 어떻게 운영하나요? 복제와 삭제 코딩(erasure coding)은 어떻게 다른가요?

notes는 "몇 달, 몇 년 안 쓰는 데이터는 S3 Glacier 같은 싼 저장소로 옮긴다"고 해요. (→ [notes.md 「저장소 공간 절약」](notes.md#저장소-공간-절약-storage-optimization))

**① S3 저장 등급 (2026년 12월, 미국 동부(버지니아) 기준)**

| 등급 | GB·월 요금 | 첫 바이트까지 | 최소 보관 기간 |
|---|---|---|---|
| S3 Standard | $0.023 (첫 50TB) | 밀리초 | 없음 |
| S3 Standard-IA | $0.0125 | 밀리초 | 30일 |
| S3 Glacier Instant Retrieval | $0.004 | 밀리초 | 90일 (객체 최소 128KB로 과금) |
| S3 Glacier Flexible Retrieval | $0.0036 | 몇 분 ~ 몇 시간 | 90일 |
| S3 Glacier Deep Archive | 약 $0.00099 | 몇 시간 (12시간 이내) | 180일 |

모든 등급의 설계상 내구성은 **99.999999999%(11 nines)**예요. 싸질수록 **꺼내는 시간·요금, 최소 보관 기간, 최소 객체 크기**가 붙어요.

**파일 저장 서비스에 적용할 때 조심할 점**
- **"사용자가 클릭하면 바로 열려야" 해요.** 몇 시간 걸리는 Flexible·Deep Archive는 "복원 요청 → 나중에 알림" UX를 받아들일 수 있는 데이터(오래된 버전, 삭제 후 보관분 등)에만 써요. 현재 버전은 밀리초 등급에 둬요.
- **최소 보관 기간·최소 크기:** 90일 안에 지우거나 옮기면 남은 기간 요금이 나가요. 4MB 블록은 128KB 최소 크기 문제는 없지만, 작은 블록을 콜드로 보내면 손해일 수 있어요.
- **무엇이 차가운지 판단:** 마지막 접근 시각을 메타데이터에 남겨 두고 배치 작업으로 옮겨요. S3 Intelligent-Tiering처럼 접근 패턴을 보고 자동으로 옮기는 상품도 있어요.
- Dropbox 데이터로는 **전체 파일 조회의 40% 이상이 하루 안에 올라온 데이터**예요. 최근 데이터가 뜨겁고 오래된 데이터는 금방 식어요.

**② 복제 vs 삭제 코딩: 콜드 스토리지가 싼 진짜 이유**

- **복제(replication):** 같은 데이터를 통째로 N벌 저장해요. 3벌이면 저장 배수 3배, 2개 고장까지 견뎌요. 읽기·복구가 단순하고 빨라요.
- **삭제 코딩(erasure coding):** 데이터를 k조각으로 나누고 패리티 m조각을 계산해 n = k + m조각을 서로 다른 디스크·서버에 저장해요. **아무 k조각만 있으면 원본을 복원**할 수 있어요. RS(6,3)이면 저장 배수 1.5배로 3개 고장까지 견뎌요.

```python
from math import comb

def loss_prob(n, tolerate, p):
    """조각 n개 중 tolerate개 넘게 동시에 잃을 확률 (조각마다 독립적으로 확률 p로 고장)"""
    return sum(comb(n, k) * p**k * (1 - p)**(n - k) for k in range(tolerate + 1, n + 1))

schemes = [  # (이름, 데이터 조각 k, 전체 조각 n)
    ("3벌 복제", 1, 3),
    ("RS(6,3)", 6, 9),
    ("RS(10,4)", 10, 14),
    ("2+1 (지역 3곳 XOR)", 2, 3),
]
p = 0.01   # 복구가 끝나기 전 같은 기간 안에 한 조각이 고장 날 확률 (가정)
print(f"{'방식':18s} {'저장 배수':>6s} {'견디는 고장':>6s} {'손실 확률(p=1%)':>14s}")
for name, k, n in schemes:
    print(f"{name:18s} {n/k:>8.2f}x {n-k:>8d}개 {loss_prob(n, n-k, p):>14.1e}")

# 100PB 원본을 저장할 때 필요한 원시 용량
raw = 100
for name, k, n in schemes[:3]:
    print(f"원본 {raw}PB → {name}: {raw*n/k:,.0f}PB")
```

실행 결과:
```
방식                  저장 배수 견디는 고장    손실 확률(p=1%)
3벌 복제                  3.00x        2개        1.0e-06
RS(6,3)                1.50x        3개        1.2e-06
RS(10,4)               1.40x        4개        1.9e-07
2+1 (지역 3곳 XOR)        1.50x        1개        3.0e-04
원본 100PB → 3벌 복제: 300PB
원본 100PB → RS(6,3): 150PB
원본 100PB → RS(10,4): 140PB
```

**읽는 법**
- RS(6,3)은 3벌 복제와 **비슷한 손실 확률을 절반의 공간**으로 얻어요. RS(10,4)는 더 적은 공간(1.4배)으로 더 낮은 손실 확률을 얻어요. 100PB 원본이면 300PB와 140PB의 차이예요.
- 2+1 행은 Dropbox 콜드 계층의 "지역 3곳" 구조를 단순화한 거예요. 실제로는 각 지역 안에서 다시 복제·삭제 코딩을 하므로 위 표의 손실 확률보다 **훨씬 낮아요.** 이 행은 **지역 단위 고장 1개**를 견디는 구조라는 점만 보면 돼요.
- 계산은 조각 고장이 **서로 독립**이라는 단순한 가정이에요. 실제로는 같은 랙·전원·디스크 모델의 **연관 고장**이 있어서, 조각을 장애 도메인별로 흩어 놓는 배치가 더 중요해요.

**대가: 삭제 코딩은 왜 모든 데이터에 쓰지 않나요?**

| | 복제 | 삭제 코딩 |
|---|---|---|
| 저장 배수 | 2~3배 | 1.3~1.5배 |
| 읽기 | 한 사본만 읽으면 끝 | 보통 데이터 조각을 읽지만, 조각을 잃으면 **k개를 모아 재계산** |
| 복구 트래픽 | 사본 하나 복사 | **k조각을 읽어야** 해서 네트워크를 많이 써요 |
| 쓰기 | 바로 저장 | 조각을 다 모아 인코딩해야 해서, 보통 **나중에 배치로** 해요 |

그래서 실제 시스템은 **새 데이터는 복제 → 식으면 삭제 코딩**으로 옮겨요.
- **Dropbox Magic Pocket:** 갓 올라온 블록은 여러 대에 복제하고, 나중에 1GB 버킷들을 모아 **삭제 코딩**해요(Reed-Solomon 변형, LRC와 비슷). 2019년 콜드 계층은 블록을 조각 2개로 나누고 XOR 패리티 1개를 만들어 **세 지역에 하나씩** 둬요. 두 지역에 통째로 두던 웜 계층(1+1)보다 **디스크 25%를 절약**하고, 읽을 땐 가장 빠른 두 응답만 기다려요. 지연은 대부분 구간에서 "네트워크 왕복 한 번" 정도 늘어요.
- **Facebook f4:** 식은 BLOB을 삭제 코딩으로 옮겨 실효 복제 배수를 **3.6에서 2.8 또는 2.1**로 낮췄어요.
- **Azure Storage:** LRC(12,2,2)로 **1.33배**에 저장하고, 조각 하나를 복구할 때 RS(12,4)의 12조각 대신 **6조각만** 읽어요. 봉인된 익스텐트를 백그라운드에서 인코딩한 뒤 원래 3벌 사본을 지워요.
- **HDFS:** 3벌 복제의 저장 오버헤드는 200%, 기본 삭제 코딩 정책 RS-6-3은 50%예요.

(출처: [Amazon S3 저장 등급](https://aws.amazon.com/s3/storage-classes/), [Amazon S3 요금](https://aws.amazon.com/s3/pricing/), [Dropbox, "Inside the Magic Pocket" (2016)](https://dropbox.tech/infrastructure/inside-the-magic-pocket), [Dropbox, "How we optimized Magic Pocket for cold storage" (2019)](https://dropbox.tech/infrastructure/how-we-optimized-magic-pocket-for-cold-storage), [Muralidhar 외, "f4" (OSDI 2014)](https://www.usenix.org/conference/osdi14/technical-sessions/presentation/muralidhar), [Huang 외, "Erasure Coding in Windows Azure Storage" (USENIX ATC 2012)](https://www.usenix.org/conference/atc12/technical-sessions/presentation/huang), [HDFS Erasure Coding 문서](https://hadoop.apache.org/docs/stable/hadoop-project-dist/hadoop-hdfs/HDFSErasureCoding.html))

---

## 15. 파일 암호화는 어디서, 어떻게 하나요? 종단 간 암호화(E2EE)를 하면 무엇을 포기해야 하나요?

원서의 요구사항("파일은 암호화해서 저장"), 블록 서버의 "분할 → 압축 → 암호화", 모든 API의 HTTPS 사용, "암호화 로직을 클라이언트에 두는 건 바람직하지 않다"는 원서 의견은 notes에 있어요. (→ [notes.md 「파일 동기화」](notes.md#파일-동기화-file-sync), [「장애 처리」 끝의 보충](notes.md#장애-처리-failure-handling))

**암호화는 세 군데에서 일어나요**

| 구간 | 방법 | 키를 가진 쪽 | 서비스 회사가 내용을 볼 수 있나 |
|---|---|---|---|
| **전송 중 (in transit)** | TLS (HTTPS), 데이터센터 사이 구간도 암호화 | 연결마다 협상 | 서버에 도착하면 평문 |
| **저장 시 (at rest)** | 서버가 블록을 암호화해 디스크에 저장 | **서비스 회사** (키 관리 시스템) | **볼 수 있어요** |
| **종단 간 (E2EE) / 클라이언트 측** | 클라이언트가 암호화한 뒤 업로드 | **사용자·조직만** | **못 봐요** |

- **구글 드라이브:** 구글 워크스페이스 데이터는 저장 시 청크마다 다른 키로 **AES(128비트 이상)** 암호화되고, 고객이 따로 설정할 필요가 없어요. 전송 중에도 암호화돼요.
- **Dropbox:** 저장 시 **256비트 AES**로 암호화해요.
- 압축은 **암호화 전에** 해야 해요. 암호문은 무작위처럼 보여서 압축이 안 되기 때문이에요. notes의 "분할 → 압축 → 암호화" 순서가 맞는 이유예요.

**저장 시 암호화의 키 관리: 봉투 암호화(envelope encryption)**
- 블록(또는 청크)마다 **데이터 키(DEK)**로 암호화하고, DEK는 다시 **키 암호화 키(KEK)**로 암호화해서 블록 옆에 저장해요. KEK는 키 관리 서비스(KMS)에만 있어요.
- 키를 교체할 때 수 PB의 블록을 다시 암호화하지 않고 **작은 DEK만** 다시 감싸면 돼요.

**E2EE를 하면 포기해야 하는 것**

서버가 내용을 못 보니, **서버가 내용을 봐야 하는 기능**이 모두 안 돼요. 두 회사의 공식 문서가 밝힌 제약이에요.

| 기능 | 구글 워크스페이스 클라이언트 측 암호화 (CSE) | Dropbox 암호화 팀 폴더 (E2EE) |
|---|---|---|
| 내용 검색 | ❌ 제목·소유자 같은 **메타데이터로만** 검색 | - |
| 미리보기 | ❌ 웹 미리보기 불가 | - |
| 악성코드·피싱 검사, DLP | ❌ 서버가 내용에 접근 못 해서 검사 안 됨 | ❌ 콘텐츠 검사, 랜섬웨어 탐지 미지원 |
| 공유·연동 | 댓글 등 일부 기능 제한 | ❌ 팀 밖 공유 제한, API 업로드·다운로드 미지원, 모바일 앱 미지원 |
| 메타데이터 | - | 파일 내용은 암호화, **메타데이터는 평문**으로 남아요 |
| 이용 조건 | 일부 상위 요금제 (Enterprise Plus 등) | 상위 팀 요금제, 관리자가 설정 |

Dropbox는 키 관리에 HPKE(ECC P-256, HKDF-SHA256, AES256-GCM)를, 파일 내용에 AES256-GCM을 써요.

**설계상 함께 생각할 점**
- **중복 제거와 충돌해요.** 사용자별 키로 암호화하면 같은 파일도 다른 암호문이 돼서 사용자 간 중복 제거가 안 돼요. 수렴 암호화는 이걸 풀지만 추측 가능한 파일이 노출돼요. (→ 5번)
- **키를 잃으면 데이터도 잃어요.** 서비스 회사가 키를 복구해 줄 수 없어요. "데이터 손실 불가"라는 요구사항과 정면으로 부딪히는 부분이라, 조직 단위 키 관리(키 서버, 복구 키)를 따로 설계해야 해요.
- 원서의 "클라이언트는 해킹될 수 있으니 암호화 로직을 클라이언트에 두지 말라"는 의견은 **저장 시 암호화** 관점이에요. E2EE는 반대로 **서버를 믿지 않는** 위협 모델이라, 어느 쪽을 믿을지에 따라 정답이 달라져요.

(출처: [Google Workspace(구 G Suite) 암호화 백서 (2020년 판)](https://services.google.com/fh/files/misc/g-suite-encryption-wp.pdf), [Google Workspace 클라이언트 측 암호화 FAQ](https://knowledge.workspace.google.com/admin/security/client-side-encryption-faq), [Google 도움말 「암호화된 파일 시작하기」](https://support.google.com/drive/answer/10519333), [Dropbox, "Implementing end-to-end encryption for Dropbox teams"](https://dropbox.tech/security/end-to-end-encryption-for-dropbox-teams), [Dropbox 도움말 「Encrypted team folders」](https://help.dropbox.com/security/encrypted-team-folders))

---

## 16. 파일 공유와 권한(ACL)은 어떻게 설계하나요? 폴더 권한 상속과 권한 회수는 어떻게 처리하나요?

notes는 "권한을 지정해 파일 공유"를 기능 요구사항으로 들고, workspace 테이블의 `is_shared` 필드를 소개해요. (→ [notes.md 「기능 요구사항」](notes.md#기능-요구사항-functional-requirements), [「스키마 설계」의 보충](notes.md#스키마-설계-schema-design)) 하지만 권한 모델 자체는 사이트·원서 모두 다루지 않아요.

**구글 드라이브 API의 실제 모델**

| 요소 | 값 |
|---|---|
| **역할 (role)** | `owner`(소유자), `organizer`·`fileOrganizer`(공유 드라이브 관리), `writer`(편집), `commenter`(댓글), `reader`(보기) |
| **대상 유형 (type)** | `user`, `group`, `domain`(조직 전체), `anyone`(링크가 있는 모든 사람) |
| **상속** | 하위 파일·폴더는 상위 폴더의 권한을 **자동으로 상속**해요. 상속된 권한은 하위에서 **제거하거나 낮출 수 없어요**. 반대로 하위에 **더 높은 권한**을 추가로 줄 수는 있어요 |
| **이동** | 항목을 옮기면 새 부모 기준으로 권한이 다시 계산돼요 |
| **만료** | `user`·`group` 권한에 최대 1년 뒤까지 만료 시각을 지정할 수 있어요 |

**스키마로 옮기면**

```
permission(item_id, grantee_type, grantee_id, role, inherited_from, expires_at)
```

**권한 확인을 어떻게 빠르게 하나요?** 파일 하나를 열 때마다 "이 파일 → 부모 폴더 → 그 부모 …"를 따라 올라가며 권한을 모으면 느려요. 두 가지 방법이 있어요.

| 방법 | 동작 | 장단점 |
|---|---|---|
| **조회 시 계산** | 파일에서 루트까지 올라가며 각 단계의 ACL을 합침 | 쓰기는 단순, 읽기가 깊이만큼 느려요. 상위 ACL을 캐시해서 보완해요 |
| **쓰기 시 전파** | 폴더에 권한을 주면 하위 모든 항목에 (상속 표시를 달아) 복사 | 읽기는 빠름, 큰 폴더의 공유·이동이 **수백만 행 쓰기**가 돼요 |

Dropbox 방식은 다른 각도에서 이 문제를 풀어요. **공유 폴더 하나가 독립된 네임스페이스**가 되고, 사용자의 루트에 그 네임스페이스를 **마운트**해요. 권한은 "사용자–네임스페이스" 관계 하나로 표현되니, 그 안의 파일 수와 상관없이 공유 추가·회수가 **관계 하나의 추가·삭제**로 끝나요. Edgestore 글도 공유 폴더를 양방향 연관으로 표현해 권한 제거를 연관 하나 삭제로 처리한다고 설명해요. (→ 8번)

**권한 회수에서 조심할 점**
- **"새 적" 문제 (new enemy problem):** 구글의 권한 시스템 Zanzibar 논문이 든 예예요. ① Bob을 폴더 ACL에서 제거하고 ② 그 폴더에 새 문서를 넣었는데, 권한 확인이 **낡은 ACL 복제본**을 보면 Bob이 새 문서를 볼 수 있어요. Zanzibar는 콘텐츠를 쓸 때 시각 정보가 담긴 토큰(**zookie**)을 돌려주고, 권한 확인 때 그 시각 **이후의 스냅숏**으로 판단해서 사용자 행동의 **인과 순서**를 지켜요. 권한 데이터는 **강한 일관성**이 필요하다는 뜻이에요.
- **캐시 무효화:** 권한을 캐시했다면 회수 즉시 무효화해야 해요. 이미 발급된 다운로드 URL(미리 서명된 URL)은 **짧은 만료 시간**을 둬야 회수가 빨리 반영돼요. (→ [14장 notes 「안전성 최적화」](../Ch14/notes.md#안전성-최적화-safety-optimizations))
- **이미 받아 간 사본은 회수할 수 없어요.** 동기화 클라이언트는 권한이 회수되면 로컬 사본을 지우지만, 사용자가 다른 곳에 복사한 파일까지는 어쩔 수 없어요.
- **알림 범위도 권한을 따라요.** 공유 폴더가 바뀌면 그 네임스페이스에 접근할 수 있는 **모든 사용자의 기기**에 알림이 가야 하고(notes의 "관련 클라이언트"), 회수된 사용자에게는 더 이상 가면 안 돼요.

**규모:** Zanzibar 논문에 따르면 이 시스템은 Calendar, Cloud, Drive, Maps, Photos, YouTube 등의 권한을 담당하며 **수조 개의 ACL**과 초당 수백만 건의 권한 확인을 처리하고, 95번째 백분위 지연 10ms 미만, 3년간 가용성 99.999% 이상을 기록했어요.

(출처: [Google Drive API 「Roles and permissions」](https://developers.google.com/workspace/drive/api/guides/ref-roles), [Google Drive API 「Share files, folders, and drives」](https://developers.google.com/workspace/drive/api/guides/manage-sharing), [Pang 외, "Zanzibar: Google's Consistent, Global Authorization System" (USENIX ATC 2019)](https://www.usenix.org/conference/atc19/presentation/pang), [Dropbox, "(Re)Introducing Edgestore"](https://dropbox.tech/infrastructure/reintroducing-edgestore))

---

## 17. 실제 Dropbox는 이 장의 설계와 어떻게 다른가요? (4MB 블록, Magic Pocket, Nucleus)

원서의 블록 크기(4MB) 등 설계 수치가 상당 부분 Dropbox를 참고했다는 점은 notes에 있어요. (→ [notes.md 「들어가며」](notes.md#들어가며-introduction))

**한 표로 비교**

| 항목 | 원서 설계 | 실제 Dropbox (공개 자료) |
|---|---|---|
| **블록** | 최대 4MB, 고유 해시 | 4MB 블록, **SHA-256**. 파일 = 블록 해시 목록(blocklist). 공개 API의 `content_hash`도 "4MB 블록마다 SHA-256 → 이어 붙여 다시 SHA-256"으로 계산해요 |
| **분할 위치** | 블록 서버 | 클라이언트가 블록 목록을 commit하고 서버가 "need blocks"로 없는 블록만 요청 (→ 1번) |
| **블록 저장소** | Amazon S3 | 자체 구축 **Magic Pocket**. 2015년 2월 27일부터 사용자 파일을 자체 인프라에서 저장·제공하기 시작해, 2015년 10월 7일 사용자 데이터의 **90% 이상**을 옮겼어요(당시 사용자 데이터 약 500PB) |
| **저장 방식** | S3에 맡김 | 블록을 1GB 버킷으로 묶고, 새 데이터는 복제 → 나중에 **삭제 코딩**. 미국 서부·중부·동부의 여러 존에 저장하고, 원격 존에 **1초 안에** 복제. 설계상 연간 내구성 99.9999999999% 이상, 가용성 99.99% 이상 (→ 14번) |
| **메타데이터** | 관계형 DB + 캐시 | **Edgestore** (수천 대의 샤딩된 MySQL 위 추상화 계층, 기본 강한 일관성) (→ 8번) |
| **변경 전파** | 알림 서비스 + 오프라인 백업 큐 | 네임스페이스별 **SFJ 저널 + 커서**, 공개 API는 `list_folder/longpoll` (→ 9번) |
| **동기화 엔진** | 다루지 않음 | **Nucleus**: Python으로 된 옛 엔진(Sync Engine Classic)을 약 4년에 걸쳐 **Rust로 재작성**, 2020년 전체 사용자에 배포. 세 트리(Remote·Local·Synced) 모델 (→ 12번) |
| **충돌** | 먼저 처리된 쪽 승리, 두 사본 제공 | 충돌 사본(편집자 이름 + "conflicted copy" + 날짜) (→ 11번) |

**원서에 없는 Dropbox의 최적화 두 가지**
- **스트리밍 동기화 (2014):** 원래는 파일 전체가 업로드·commit된 **뒤에야** 다른 클라이언트가 내려받기 시작했어요. 스트리밍 동기화는 업로드가 진행되는 동안 이미 올라간 블록을 다른 클라이언트가 **미리 받기 시작**하게 해서, 큰 파일의 동기화 지연을 **최대 2배** 줄였어요. 여러 번 저장 요청이 필요한 **큰 새 파일**에만 적용했어요.
- **LAN 동기화:** 같은 네트워크에 있는 다른 기기가 이미 가진 블록은 인터넷 대신 **LAN으로** 받아요. 블록이 SHA-256 해시로 식별되니 "이 해시 가진 기기 있어?"라고 물어보면 돼요.

**Nucleus를 다시 만든 이유 (면접에서 쓸 만한 교훈)**
- 옛 엔진의 데이터 모델은 **공유가 없는 단순한 세상**을 가정했어요. 파일에 이동해도 유지되는 **고유 ID가 없었고**, 일관성 보장이 약해서 드물지만 가능한 상태들이 실서비스에서 나타났어요.
- 스레드 기반 구조와 거친 락 때문에 통합 테스트를 **재현할 수 없었어요.** Nucleus는 테스트하기 쉬운 구조로 설계해서 매일 **수백만 개의 무작위 시나리오**를 돌려요.
- 즉 동기화 서비스의 진짜 어려움은 블록 저장보다 **클라이언트 쪽 상태 관리**(이동, 오프라인, 충돌, 부분 실패)에 있다는 거예요. 원서가 거의 다루지 않는 부분이라 면접에서 언급하면 좋아요.

> 💡 보충: Dropbox 글의 수치는 각 글을 쓴 시점(2014~2020년) 기준이에요. Rewriting 글은 Dropbox가 수천억 개 파일, 수조 개 파일 리비전, 엑사바이트 단위 데이터를 다룬다고 밝혀요.

(출처: [Dropbox, "Streaming File Synchronization" (2014)](https://dropbox.tech/infrastructure/streaming-file-synchronization), [Dropbox API 「Content hash」](https://docs.dropboxapi.com/dropbox-api/docs/technical-reference/content-hash), [Dropbox, "Scaling to exabytes and beyond" (2016)](https://dropbox.tech/infrastructure/magic-pocket-infrastructure), [Dropbox, "Inside the Magic Pocket" (2016)](https://dropbox.tech/infrastructure/inside-the-magic-pocket), [Dropbox, "Inside LAN Sync"](https://dropbox.tech/infrastructure/inside-lan-sync), [Dropbox, "Rewriting the heart of our sync engine" (2020)](https://dropbox.tech/infrastructure/rewriting-the-heart-of-our-sync-engine), [Dropbox, "Testing sync at Dropbox" (2020)](https://dropbox.tech/infrastructure/-testing-our-new-sync-engine))
