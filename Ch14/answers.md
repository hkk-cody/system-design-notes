# Chapter 14 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · CDN 기초: [1장 답변 4번](../Ch1/answers.md#4-cdn에-대한-내용-동적-콘텐츠-캐싱) · 재시도·백오프: [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터)

---

## 1. HLS와 MPEG-DASH는 실제로 어떻게 동작하나요? 매니페스트와 세그먼트는 무엇이고, CMAF는 왜 나왔나요?

프로토콜 이름과 "세그먼트로 나누고 여러 화질을 준비한다"는 기본 개념, Adobe HDS가 사라졌다는 검토는 notes에 있어요. (→ [notes.md 「동영상 스트리밍 흐름」](notes.md#2-동영상-스트리밍-흐름-video-streaming-flow))

여기서는 **실제로 파일이 어떻게 생겼는지**를 봐요.

**공통 구조: 매니페스트 + 세그먼트**

둘 다 "특별한 스트리밍 서버" 없이 **평범한 HTTP 파일 서버(=CDN)**로 동작해요. 플레이어가 먼저 **매니페스트(manifest)**라는 목차 파일을 받고, 거기 적힌 **세그먼트(segment)** 파일을 차례로 `GET`해요.

```
# HLS 마스터 플레이리스트 (master.m3u8) - "어떤 화질이 있나"
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2"
360p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2"
1080p/index.m3u8

# HLS 미디어 플레이리스트 (1080p/index.m3u8) - "그 화질의 조각 목록"
#EXTM3U
#EXT-X-TARGETDURATION:6
#EXT-X-MAP:URI="init.mp4"
#EXTINF:6.0,
seg_0001.m4s
#EXTINF:6.0,
seg_0002.m4s
#EXT-X-ENDLIST
```

플레이어는 마스터 플레이리스트에서 화질 목록을 보고, 지금 네트워크에 맞는 화질의 미디어 플레이리스트를 골라 세그먼트를 받아요. 화질을 바꿀 때는 **다음 세그먼트부터 다른 화질의 파일**을 받으면 돼요. (→ 2번)

| | HLS | MPEG-DASH |
|---|---|---|
| **만든 곳** | Apple. 2017년 RFC 8216(정보 제공용 RFC)으로 공개 | MPEG. 국제 표준 ISO/IEC 23009-1 |
| **매니페스트** | `.m3u8` 텍스트 플레이리스트 (마스터 + 화질별 미디어 플레이리스트) | `.mpd` XML 파일 하나 (Period → AdaptationSet → Representation 계층) |
| **세그먼트 컨테이너** | 처음엔 MPEG-TS(`.ts`)만, 지금은 **fMP4**도 지원 | 보통 fMP4 (코덱·컨테이너에 중립적) |
| **애플 기기** | Safari·iOS가 기본(네이티브) 재생 | Safari가 네이티브로 재생하지 않아서, 애플 기기에는 보통 HLS로 서비스 |
| **그 밖의 환경** | 대부분의 플레이어가 지원 | 브라우저에서는 MSE(Media Source Extensions) 위의 JS 플레이어(dash.js 등)로 재생 |

Apple의 HLS 작성 가이드는 **세그먼트 목표 길이 6초**, **키프레임(IDR) 2초마다**, **모든 비디오 세그먼트는 IDR 프레임으로 시작**하라고 권해요. (→ 7번)

**CMAF는 왜 나왔나요?**

예전에는 애플 기기용으로 **HLS + TS 파일**, 나머지용으로 **DASH + MP4 파일**을 **따로 만들어 저장**해야 했어요. 같은 영상을 두 벌씩 저장하고, CDN 캐시도 두 벌로 나뉘니 비용이 두 배에 가까웠어요.

**CMAF(Common Media Application Format, ISO/IEC 23000-19)**는 **세그먼트 형식(fMP4)을 하나로 통일**한 표준이에요.
- 세그먼트 파일은 **한 벌만** 만들고, 매니페스트만 `.m3u8`과 `.mpd` 두 개를 둬요. 저장 공간과 CDN 캐시 효율이 좋아져요.
- CMAF는 **세그먼트 형식만** 정해요. 매니페스트나 전송 프로토콜은 정하지 않아요. 그래서 "CMAF vs HLS"가 아니라 "CMAF 세그먼트를 HLS나 DASH로 전달"하는 관계예요.
- 암호화까지 한 벌로 통일하려면 `cbcs` 암호화 방식을 써야 해요. (→ 13번)
- 세그먼트를 더 잘게 쪼갠 **청크(chunk)** 단위 전송을 지원해서 저지연 라이브에도 쓰여요. (→ 15번)

> 💡 보충: 유튜브는 화질별 파일 안에 영상과 소리를 함께 넣지 않고 **비디오 트랙과 오디오 트랙을 따로** 두는 경우가 많아요. 그러면 비디오 7개 화질 × 오디오 3개 음질을 21벌 만들 필요 없이 7 + 3 = 10벌만 만들면 돼요. HLS(`EXT-X-MEDIA`)와 DASH(AdaptationSet) 모두 이런 분리 구성을 지원해요.

(출처: [RFC 8216 (HLS)](https://www.rfc-editor.org/rfc/rfc8216.html), [Apple HLS Authoring Specification](https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices), [ISO/IEC 23000-19 (CMAF)](https://www.iso.org/standard/85623.html), [ISO/IEC 23009-1 (DASH)](https://www.iso.org/standard/83314.html))

---

## 2. 플레이어는 화질을 언제, 어떻게 바꾸나요? 적응형 비트레이트(ABR) 알고리즘에는 어떤 것이 있나요?

ABR의 개념은 notes 보충에 있어요. (→ [notes.md 「동영상 스트리밍 흐름」](notes.md#2-동영상-스트리밍-흐름-video-streaming-flow))

**결정 시점:** 플레이어는 **세그먼트 하나를 받을 때마다** "다음 세그먼트는 어떤 화질로 받을까"를 정해요. 서버는 관여하지 않아요. **모든 판단은 클라이언트**가 해요. 그래서 서버(CDN)는 파일만 잘 내주면 되고, 규모 확장이 쉬워요.

**목표는 서로 부딪혀요**
- 화질은 **최대한 높게**
- 재생 멈춤(rebuffering)은 **최대한 적게** (사용자는 저화질보다 멈춤을 훨씬 싫어해요)
- 화질이 **너무 자주 바뀌지 않게**

| 방식 | 판단 기준 | 장점 | 단점 |
|---|---|---|---|
| **처리량 기반 (throughput-based)** | 최근 세그먼트 다운로드 속도를 측정해 "그보다 낮은 비트레이트 중 최고" | 단순하고 빠르게 올라가요 | 대역폭 측정이 들쭉날쭉하고, 갑자기 떨어지면 늦게 반응해 멈춰요 |
| **버퍼 기반 (buffer-based, BBA)** | 미리 받아둔 버퍼가 몇 초인지만 보고 결정 | 대역폭이 급변해도 멈춤이 적어요 | 시작할 때 버퍼가 비어 있어서 저화질로 오래 머물러요 |
| **BOLA** | 버퍼 양을 기반으로 "화질 효용 − 멈춤 위험"을 최대화하는 수학적 최적화(리아푸노프 최적화) | 이론적으로 최적에 가깝다는 증명이 있어요 | 구현이 조금 더 복잡해요 |
| **혼합형** | 시작 구간은 처리량, 안정 구간은 버퍼 | 둘의 장점 결합 | 실제 플레이어 대부분이 이쪽이에요 |

- **BBA**: 넷플릭스와 스탠퍼드 연구진이 SIGCOMM 2014에 발표했어요. 넷플릭스 실서비스 A/B 테스트(각 50만 명 이상)에서 당시 기본 알고리즘보다 **멈춤 비율을 10~20% 줄이면서** 안정 구간 화질도 높였어요. 버퍼에 정보가 거의 없는 **시작 구간에서만 대역폭 추정을 보조로** 썼어요.
- **BOLA**: 논문에 따르면 개선판이 DASH 표준 참조 플레이어(dash.js)에 들어갔고, Akamai, BBC, CBS 등이 실서비스에 썼어요.

**간단한 시뮬레이션:** 6Mbps로 잘 보다가 지하철에 들어가 0.4Mbps로 급락하는 상황이에요.

```python
LADDER = [300, 700, 1200, 2500, 5000]   # kbps
SEG = 4                                  # 세그먼트 길이(초)

def throughput_rule(history, buffer_s):
    """최근 3개 측정값의 조화평균 × 안전계수 0.8 이하인 최고 화질"""
    recent = history[-3:]
    if not recent:
        return LADDER[0]
    est = len(recent) / sum(1 / x for x in recent) * 0.8
    return max([b for b in LADDER if b <= est], default=LADDER[0])

def buffer_rule(history, buffer_s, reservoir=8, cushion=20):
    """BBA처럼 버퍼 양만 보고 고름: 8초 이하면 최저, 28초 이상이면 최고, 사이는 선형"""
    if buffer_s <= reservoir:
        return LADDER[0]
    if buffer_s >= reservoir + cushion:
        return LADDER[-1]
    idx = int((buffer_s - reservoir) / cushion * (len(LADDER) - 1))
    return LADDER[idx]

def simulate(rule, bandwidth):
    buffer_s, history, picks, stall = 0.0, [], [], 0.0
    for bw in bandwidth:                  # 세그먼트마다 그 시점 대역폭(kbps)
        rate = rule(history, buffer_s)
        dl = rate * SEG / bw              # 다운로드 시간(초)
        if dl > buffer_s:                 # 버퍼가 바닥나면 멈춤(rebuffering)
            stall += dl - buffer_s
            buffer_s = 0.0
        else:
            buffer_s -= dl
        buffer_s = min(buffer_s + SEG, 30)  # 최대 30초까지 미리 받음
        history.append(bw)
        picks.append(rate)
    return picks, stall

# 대역폭: 6Mbps로 잘 나오다가 지하철에서 0.4Mbps로 급락, 다시 회복
trace = [6000] * 8 + [400] * 6 + [6000] * 6
for name, rule in [("처리량 기반", throughput_rule), ("버퍼 기반", buffer_rule)]:
    picks, stall = simulate(rule, trace)
    print(f"{name}: 평균 {sum(picks)/len(picks):,.0f} kbps, 멈춤 {stall:.1f}초")
    print("   ", " ".join(str(p) for p in picks))
```

실행 결과:
```
처리량 기반: 평균 1,550 kbps, 멈춤 7.9초
    300 2500 2500 2500 2500 2500 2500 2500 2500 700 300 300 300 300 300 300 700 2500 2500 2500
버퍼 기반: 평균 960 kbps, 멈춤 0.2초
    300 300 300 300 700 1200 1200 2500 2500 300 300 300 300 300 300 700 1200 1200 2500 2500
```

- 처리량 기반은 금방 2500kbps로 올라가지만, 급락 직후에도 과거 측정값(6Mbps) 때문에 높은 화질을 고르다가 **7.9초 멈춰요.**
- 버퍼 기반은 시작이 느리지만(처음 네 세그먼트가 300kbps) 버퍼가 줄어드는 걸 보고 바로 내려서 **멈추지 않아요.** (0.2초는 첫 세그먼트를 받는 시작 지연이에요.)
- 그래서 실제 플레이어는 **시작은 처리량, 안정 구간은 버퍼**를 보는 혼합형을 많이 써요. 이 코드는 원리를 보여주는 장난감 모델이에요.

(출처: [Huang et al., "A Buffer-Based Approach to Rate Adaptation" (SIGCOMM 2014)](https://web.stanford.edu/class/cs244/papers/sigcomm2014-video.pdf), [Spiteri et al., "BOLA" (arXiv)](https://arxiv.org/abs/1601.06748))

---

## 3. H.264, VP9, HEVC, AV1은 무엇이 다르고, 유튜브는 어떤 코덱을 쓰나요?

컨테이너와 코덱의 구분은 notes에 있어요. (→ [notes.md 「인코딩 포맷의 두 요소」](notes.md#인코딩-포맷의-두-요소-components))

| 코덱 | 만든 곳 / 연도 | 라이선스 | 압축 효율 | 특징 |
|---|---|---|---|---|
| **H.264 (AVC)** | ITU-T·MPEG, 2003 | 특허료 있음 | 기준 | **거의 모든 기기가 하드웨어로 디코딩**해요. 호환성 최강 |
| **VP9** | 구글, 2013 | 로열티 없음 | H.264보다 좋음 | 유튜브가 널리 쓰며 키웠어요 |
| **HEVC (H.265)** | ITU-T·MPEG, 2013 | 특허풀이 여러 개라 복잡 | VP9과 비슷한 세대 | 애플 기기, 방송, 4K 블루레이 |
| **AV1** | AOMedia(구글·넷플릭스·아마존 등), 2018 | 로열티 없음 | VP9보다 약 30% 좋음 | **인코딩이 매우 느려요** |

**AV1이 얼마나 좋은가 (페이스북 2018년 실측)**

| 비교 대상 | 같은 화질(PSNR)에서 AV1이 줄인 비트레이트 |
|---|---|
| x264 (H.264 main) | 50.0% |
| x264 (H.264 high) | 45.8% |
| libvpx-vp9 | 32.9% |

대신 같은 실험에서 AV1 인코딩은 x264보다 **약 5,700배**, VP9보다 **약 660배** 느렸어요. (초기 인코더 기준이라 지금은 많이 빨라졌어요.)

**그럼 왜 다 AV1로 안 바꾸나요?**
- **디코딩 비용:** 하드웨어 AV1 디코더가 없는 오래된 기기는 소프트웨어로 풀어야 해서 배터리를 많이 써요. 그래서 기기마다 **지원하는 가장 좋은 코덱**을 골라서 보내요.
- **인코딩 비용:** 한 번 만들고 많이 보면 이득이에요. **조회수가 많은 영상일수록 비싼 코덱으로 인코딩**하는 게 경제적이에요. 이건 notes의 "비인기 영상은 on-demand 인코딩"과 같은 발상이에요. (→ [notes.md 「비용 최적화」](notes.md#비용-최적화-cost-saving-optimizations))
- **호환성:** H.264는 여전히 "어디서나 재생되는 바닥"으로 남겨 둬요. Apple 가이드도 "하위 호환을 위해 일부는 H.264로 인코딩하라"고 권해요.

**유튜브는?** 유튜브 엔지니어링 디렉터에 따르면 **2026년 3월 19일 기준, 시청 시간 가중으로 유튜브 카탈로그의 90% 이상이 AV1로 준비**돼 있어요. 주의할 점은 이게 "재생의 90%가 AV1"이라는 뜻이 아니라는 거예요. 많이 보는 영상에 가중치를 둔 **"AV1 버전이 있는 비율"**이에요. 실제 재생 중 AV1 비율은 기기 지원에 달려 있고, 공개된 수치는 찾지 못했어요. 유튜브는 후속 코덱 **AV2**를 2027년 초 웹 플레이어에 도입할 계획이라고 밝혔어요.

(출처: [Facebook Engineering, "AV1 beats x264 and libvpx-vp9 in practical use case"](https://engineering.fb.com/2018/04/10/video-engineering/av1-beats-x264-and-libvpx-vp9-in-practical-use-case/), [TV Technology, "YouTube to Commence AV2 Streaming in 2027"](https://www.tvtechnology.com/platform/streaming/youtube-to-commence-av2-streaming-in-2027), [Apple HLS Authoring Specification](https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices))

---

## 4. 비트레이트 래더(bitrate ladder)는 무엇이고, 동영상 하나를 여러 화질로 만들면 저장 용량은 얼마나 늘어나나요?

**비트레이트 래더:** "해상도 + 비트레이트" 조합의 목록이에요. 사다리 칸처럼 240p부터 4K까지 준비해 두고, 플레이어가 칸을 오르내리며 골라요(→ 2번). notes의 "여러 해상도·코덱·비트레이트로 변환"이 바로 이 래더를 만드는 일이에요. (→ [notes.md 「DAG 모델」](notes.md#방향성-비순환-그래프-모델-dag-directed-acyclic-graph))

**저장 용량 계산 (10분 영상, 값은 설명용 가정)**

```python
# 예시 래더 (H.264 기준, 값은 설명용 가정)
LADDER = [  # (이름, 비디오 kbps)
    ("240p", 300), ("360p", 700), ("480p", 1_200),
    ("720p", 2_500), ("1080p", 5_000), ("1440p", 9_000), ("2160p", 18_000),
]
AUDIO_KBPS = 128            # 렌디션마다 오디오를 같이 넣지 않고 별도 트랙 1개로 가정
MINUTES = 10                # 10분짜리 동영상

def mb(kbps, minutes):
    return kbps * 1000 * 60 * minutes / 8 / 1e6   # kbit/s → MB

total = 0
for name, kbps in LADDER:
    size = mb(kbps, MINUTES)
    total += size
    print(f"{name:>6} {kbps:>6} kbps → {size:7.1f} MB")
audio = mb(AUDIO_KBPS, MINUTES)
total += audio
top = mb(LADDER[-1][1], MINUTES)
print(f"오디오 {AUDIO_KBPS} kbps → {audio:.1f} MB")
print(f"합계 {total:,.1f} MB = 최고 화질 하나의 {total/top:.2f}배")

# 코덱을 여러 개 준비하면? (같은 화질에 VP9 0.65배, AV1 0.5배 비트레이트라고 가정)
for codecs, factor in [("H.264", 1.0), ("H.264+VP9", 1.65), ("H.264+VP9+AV1", 2.15)]:
    print(f"{codecs:<14} 비디오 {(total-audio)*factor:,.0f} MB + 오디오 {audio:.0f} MB")
```

실행 결과:
```
  240p    300 kbps →    22.5 MB
  360p    700 kbps →    52.5 MB
  480p   1200 kbps →    90.0 MB
  720p   2500 kbps →   187.5 MB
 1080p   5000 kbps →   375.0 MB
 1440p   9000 kbps →   675.0 MB
 2160p  18000 kbps →  1350.0 MB
오디오 128 kbps → 9.6 MB
합계 2,762.1 MB = 최고 화질 하나의 2.05배
H.264          비디오 2,752 MB + 오디오 10 MB
H.264+VP9      비디오 4,542 MB + 오디오 10 MB
H.264+VP9+AV1  비디오 5,918 MB + 오디오 10 MB
```

**읽는 법**
- 칸이 7개인데 용량은 **7배가 아니라 약 2배**예요. 비트레이트가 칸마다 대략 두 배씩 커지는 **등비수열**이라, 아래 칸을 다 합쳐도 맨 위 칸 하나 정도밖에 안 돼요. "래더 = 최고 화질 × 약 2"로 어림하면 편해요.
- 정작 크게 늘리는 건 **코덱 개수**예요. 코덱을 하나 더할 때마다 래더 전체가 한 벌씩 더 생겨요. 그래서 3번처럼 **인기 영상만** 비싼 코덱을 추가로 만드는 게 합리적이에요.
- 원본도 지워지지 않아요. 나중에 새 코덱으로 다시 인코딩하려면 원본이 필요해서 보통 **원본 + 래더 여러 벌**을 모두 보관해요. (→ 12번)

> 💡 보충: notes의 "하루 150TB"는 **원본**만 계산한 값이에요. 위 결과처럼 트랜스코딩 결과물이 원본 이상으로 생기고, 저장소는 보통 여러 벌 복제되니 실제 필요한 용량은 그 몇 배예요. (→ [notes.md 「가정」](notes.md#가정-assumptions))

(출처: 계산은 위 가정 기준. 코덱 효율 배수는 3번 표를 단순화한 가정)

---

## 5. 넷플릭스의 타이틀별(per-title) 인코딩과 샷 기반(shot-based) 인코딩은 무엇이고, 고정 래더보다 왜 나은가요?

**고정 래더의 문제:** 모든 영상을 같은 래더(예: 1080p = 5,800kbps)로 인코딩하면,
- 단순한 **애니메이션**은 훨씬 낮은 비트레이트로도 똑같이 깨끗해서 **대역폭을 낭비**하고,
- 움직임이 많은 **액션·스포츠**는 그 비트레이트로도 **깍두기(블록)가 보여요.**

**타이틀별 인코딩 (Per-Title, 넷플릭스 2015년 12월 기술 블로그)**
1. 작품마다 여러 해상도 × 여러 품질로 **시험 인코딩**해요.
2. "비트레이트 대비 화질" 점들을 찍고, 가장 효율 좋은 점들을 잇는 **볼록 껍질(convex hull)**을 구해요.
3. 그 곡선 위에서 칸을 골라 **그 작품 전용 래더**를 만들어요.

넷플릭스는 이걸로 같은 화질에서 약 **20%** 비트레이트를 줄였다고 추정했어요.

**샷 기반 인코딩 (Dynamic Optimizer, 2018년 발표)**

한 작품 안에서도 장면마다 복잡도가 달라요. 대화 장면은 쉽고 폭발 장면은 어려워요. 그래서 영상을 **샷(shot, 카메라가 끊기지 않는 한 장면, 보통 수 초)** 단위로 자르고 **샷마다** 최적의 해상도·품질을 골라 이어 붙여요. 지각 화질 지표 **VMAF**를 목표로 최적화해요. 넷플릭스는 2020년에 4K 작품에 이 방식을 적용하면서, 래더 전체에서 **평균 약 50%** 효율 개선(BD-rate 기준)을 보고했어요.

| | 고정 래더 | 타이틀별 | 샷 기반 |
|---|---|---|---|
| 래더 단위 | 서비스 전체 하나 | 작품마다 | 작품마다 + 장면마다 |
| 인코딩 비용 | 낮음 | 시험 인코딩만큼 증가 | 더 큼 |
| 대역폭·저장 | 낭비 많음 | 줄어듦 | 가장 적음 |

**유튜브 설계에 주는 시사점**
- 이 방식들은 **"인코딩은 한 번, 시청은 수백만 번"**일 때 이득이에요. 넷플릭스처럼 카탈로그가 한정된 서비스에 특히 잘 맞아요.
- 유튜브처럼 하루 수십만 개가 올라오는 롱테일 서비스에서는 모든 영상에 비싸게 적용할 수 없어요. 그래서 **조회수가 늘어나는 영상부터 더 좋은 인코딩으로 다시 만드는** 단계적 전략이 자연스러워요. (→ 3번, 11번)
- 샷 경계로 자르는 건 7번의 "GOP 단위 병렬 인코딩"과도 잘 맞아요. 샷 경계에서는 어차피 화면이 바뀌어서 키프레임을 넣어도 손해가 적어요.

> 💡 보충: 넷플릭스 기술 블로그 원문은 자동 접근이 막혀 있어서, 위 수치는 원문을 인용한 기사로 확인했어요.

(출처: [Streaming Learning Center, "How Netflix Pioneered Per-Title Video Encoding Optimization"](https://streaminglearningcenter.com/articles/how-netflix-pioneered-per-title-video-encoding-optimization.html), [Mux, "Instant Per-Title Encoding"](https://www.mux.com/blog/instant-per-title-encoding), [TV Technology, "Netflix Dynamically Adjusts Bitrates to Match 4K Content"](https://tvtechnology.com/news/netflix-dynamically-adjusts-bitrates-to-match-4k-content), [Digital Production, "Netflix Cuts 4K Streaming Bitrates with Shot-Based Encoding"](https://digitalproduction.com/2020/10/26/netflix-4k-streaming/))

---

## 6. 트랜스코딩 DAG는 실제로 어떻게 스케줄링하고, 실패하면 어떻게 재시도하나요? 페이스북 SVE는 어떻게 만들었나요?

전처리기 → DAG 스케줄러 → 자원 관리자 → 작업 서버의 구조와 큐 3개는 notes에 있어요. (→ [notes.md 「트랜스코딩 아키텍처」](notes.md#동영상-트랜스코딩-아키텍처-video-transcoding-architecture))

**DAG 스케줄링의 핵심 = 위상 정렬(topological sort)**

"선행 작업이 다 끝난 작업만 실행할 수 있다"는 규칙이에요. 들어오는 간선(선행 작업)이 0개인 작업부터 실행하고, 끝나면 그 자식들의 선행 작업 수를 하나씩 줄여요. 이게 **칸(Kahn) 알고리즘**이에요.

```python
from collections import defaultdict

# 작업: (선행 작업 목록, 예상 소요 시간[초])
TASKS = {
    "split":        ([], 5),
    "inspect":      (["split"], 10),
    "metadata":     (["split"], 1),
    "encode_360p":  (["inspect"], 40),
    "encode_720p":  (["inspect"], 90),
    "encode_1080p": (["inspect"], 150),
    "thumbnail":    (["inspect"], 8),
    "watermark":    (["encode_1080p"], 20),
    "audio_encode": (["split"], 15),
    "assemble":     (["encode_360p", "encode_720p", "watermark",
                      "thumbnail", "audio_encode", "metadata"], 10),
}

def stages(tasks):
    """칸(Kahn) 알고리즘으로 위상 정렬하면서 '동시에 시작할 수 있는 묶음'으로 나눔"""
    indeg = {t: len(deps) for t, (deps, _) in tasks.items()}
    children = defaultdict(list)
    for t, (deps, _) in tasks.items():
        for d in deps:
            children[d].append(t)
    ready = sorted(t for t, n in indeg.items() if n == 0)
    result, done = [], 0
    while ready:
        result.append(ready)
        done += len(ready)
        nxt = []
        for t in ready:
            for c in children[t]:
                indeg[c] -= 1
                if indeg[c] == 0:
                    nxt.append(c)
        ready = sorted(nxt)
    if done != len(tasks):
        raise ValueError("사이클이 있어요 (DAG가 아님)")
    return result

def finish_times(tasks):
    """작업 서버가 충분하다고 가정한 가장 빠른 완료 시각 (임계 경로)"""
    order = [t for s in stages(tasks) for t in s]
    end = {}
    for t in order:
        deps, dur = tasks[t]
        end[t] = max((end[d] for d in deps), default=0) + dur
    return end

for i, s in enumerate(stages(TASKS), 1):
    print(f"단계 {i}: {', '.join(s)}")
end = finish_times(TASKS)
serial = sum(d for _, d in TASKS.values())
print(f"순서대로 하나씩: {serial}초 / 병렬(서버 충분): {end['assemble']}초")

# 임계 경로 역추적
path, t = [], "assemble"
while t:
    path.append(t)
    deps = TASKS[t][0]
    t = max(deps, key=lambda d: end[d]) if deps else None
print("임계 경로:", " → ".join(reversed(path)))
```

실행 결과:
```
단계 1: split
단계 2: audio_encode, inspect, metadata
단계 3: encode_1080p, encode_360p, encode_720p, thumbnail
단계 4: watermark
단계 5: assemble
순서대로 하나씩: 349초 / 병렬(서버 충분): 195초
임계 경로: split → inspect → encode_1080p → watermark → assemble
```

**여기서 알 수 있는 것**
- 서버를 아무리 늘려도 **임계 경로(critical path)**보다 빨라질 수 없어요. 이 예에서는 1080p 인코딩(150초)이 병목이에요. 그래서 7번처럼 **영상을 GOP 조각으로 잘라 1080p 인코딩 자체를 병렬화**하는 게 핵심이에요.
- notes의 그림은 작업을 "단계(stage)"로 묶어 보여주지만, 실제 스케줄러는 단계 전체가 끝나길 기다리지 않고 **선행 작업이 끝난 작업부터 바로** 큐에 넣는 게 보통이에요. 예를 들어 `audio_encode`는 3단계 작업들과 상관없이 계속 진행돼요.
- **썸네일**은 이 예처럼 검사 직후 몇 장면을 뽑는 가벼운 작업이에요. 유튜브는 자동 후보 중 고르거나 직접 올리게 해요. 선택된 썸네일은 이미지라서 CDN에 따로 캐시해요.

**페이스북 SVE (SOSP 2017 논문)**: 이 장의 DAG 설계가 참고한 시스템이에요.

| 항목 | 내용 |
|---|---|
| 규모 | 15개 넘는 앱, 하루 **수천만 건** 업로드, 처리 작업 수십억 개 |
| DAG 크기 | 페이스북 영상 평균 **153개 작업**, 메신저 약 18개, 인스타그램 22개, 360도 영상은 수천 개 (병렬 조각 포함) |
| 병렬화 | ① 업로드와 처리를 **겹침**(다 올라오기 전에 앞 조각부터 처리) ② GOP **조각별 병렬 처리** ③ 원본 저장(복제)과 처리를 병렬로 |
| 분할 위치 | 가능하면 **클라이언트(휴대폰)**에서 GOP 단위로 분할 |
| 결과 | 기존 단일 파이프라인(MES) 대비 업로드 완료~공유 가능 시간을 **2.3~9.3배** 단축 |
| DAG 맞춤 | 영상마다 DAG를 다르게 만들어요. 예를 들어 저화질로 올린 영상은 고화질 인코딩 작업을 만들지 않아요 |

**재시도 정책 (SVE 논문)**
- 실패한 작업은 **같은 작업 서버에서 최대 2번** 다시 하고, 그래도 안 되면 **다른 작업 서버에서 최대 6번** 더 해요. 합쳐서 최대 21번 실행할 수 있어요.
- 하루치 작업을 분석해 보니, 회복 불가능한 예외를 빼고 성공률이 첫 서버에서 99.788% → 2번 재시도 후 99.795%, 다른 서버 재시도 후 최종 **99.995%**까지 올라갔어요. "같은 서버 재시도"보다 **"다른 서버로 옮기기"**가 훨씬 효과적이었다는 뜻이에요. 서버 자체 문제(디스크, 메모리)가 원인인 경우가 많기 때문이에요.
- 재시도가 필요했던 기록을 분석해서 **비결정적 버그**를 찾는 데도 썼어요.

이건 notes의 오류 처리 표("작업 서버 장애 → 다른 서버에서 재시도")를 실제 숫자로 보여줘요. (→ [notes.md 「오류 처리」](notes.md#오류-처리-error-handling))

**재시도 설계 시 주의할 점**
- 재시도하려면 작업이 **멱등(idempotent)**해야 해요. 같은 조각을 두 번 인코딩해도 결과 파일 이름이 같아 덮어쓰기만 되도록 만들어요. 메시지 큐의 중복 처리 문제는 1장 답변에 있어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))
- 재시도 간격은 **지수 백오프 + 지터**로 둬요. (→ [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터))
- 계속 실패하는 작업은 무한 재시도하지 말고 **데드 레터 큐(DLQ)**로 빼서 사람이 보게 해요. notes의 "회복 불가능한 오류(손상된 파일)"는 재시도 없이 바로 실패 처리해요.

(출처: [Huang et al., "SVE: Distributed Video Processing at Facebook Scale" (SOSP 2017)](https://www.cs.princeton.edu/~wlloyd/papers/sve-sosp17.pdf), [the morning paper 요약](https://blog.acolyer.org/2017/11/27/sve-distributed-video-processing-at-facebook-scale/))

---

## 7. GOP 단위로 나눠 병렬 인코딩하면 화질이나 압축률에 손해는 없나요? 세그먼트 길이와 키프레임 간격은 어떻게 맞추나요?

GOP의 정의와 "GOP 단위 분할" 흐름은 notes에 있어요. (→ [notes.md 「전처리기」](notes.md#①-전처리기-preprocessor), [「속도 최적화」](notes.md#속도-최적화-speed-optimizations))

**먼저, 열린 GOP와 닫힌 GOP**

| | 닫힌 GOP (closed GOP) | 열린 GOP (open GOP) |
|---|---|---|
| 다른 GOP 참조 | 안 해요 (IDR 프레임으로 시작) | B-프레임이 **이전 GOP의 프레임을 참조**할 수 있어요 |
| 독립 디코딩 | 가능 | 앞 GOP 없이 깔끔하게 풀 수 없어요 |
| 압축 효율 | 조금 손해 | 조금 더 좋아요 |

그래서 "GOP 단위로 자르면 독립적으로 처리할 수 있다"는 말은 **닫힌 GOP일 때** 정확해요. 업로드된 원본이 열린 GOP라면, 자를 때 경계 근처 프레임을 조금 겹쳐서 디코딩하는 등의 처리가 필요해요.

**병렬 인코딩의 손해**
1. **키프레임 비용:** 조각마다 I-프레임으로 시작해야 해요. I-프레임은 P·B-프레임보다 훨씬 커서, 조각이 짧을수록 전체 크기가 늘어요.
2. **비트 배분이 지역적이에요:** 한 인코더가 영상 전체를 보면 "쉬운 장면에서 아낀 비트를 어려운 장면에 쓰는" 배분을 할 수 있어요. 조각을 따로 인코딩하면 각자 자기 조각만 보고 정해요. 그래서 조각 경계에서 **화질이 들쭉날쭉**해질 수 있어요.
3. **해결책:** 조각마다 같은 **품질 목표(예: 고정 품질 모드)**로 인코딩해서 화질을 맞추거나, 1차로 복잡도를 분석한 뒤 비트를 나눠주는 2-패스 방식을 써요. 넷플릭스는 아예 **샷 경계**로 잘라서 경계의 손해를 줄여요. (→ 5번)

**세그먼트 길이와 키프레임 간격 맞추기**

ABR에서는 **모든 화질의 세그먼트 경계가 같은 시각**이어야 화질을 바꿀 때 끊기지 않아요. 그래서 모든 렌디션의 키프레임 위치를 맞춰요(GOP 정렬).

| Apple HLS 작성 가이드 | 내용 |
|---|---|
| 7.5 | 목표 세그먼트 길이는 **6초**여야 해요(SHOULD) |
| 1.13 | 키프레임(IDR)은 **2초마다** 있어야 해요(SHOULD) |
| 7.4 | 비디오 세그먼트는 **반드시 IDR 프레임으로 시작**해요(MUST) |
| 8.2 | 오디오와 비디오 플레이리스트는 같은 목표 길이를 써요(MUST) |

- 키프레임을 2초마다 두면, 세그먼트를 6초(키프레임 3개)로 묶을 수도 있고, 저지연 라이브용으로 2초나 더 잘게 쪼갤 수도 있어요.
- 세그먼트가 **짧으면** 화질 전환과 시작이 빨라지지만, 파일 수·요청 수가 늘고 키프레임 비용 때문에 압축 효율이 떨어져요. **길면** 그 반대예요.

(출처: [Wikipedia, "Group of pictures"](https://en.wikipedia.org/wiki/Group_of_pictures), [Apple HLS Authoring Specification](https://developer.apple.com/documentation/http-live-streaming/hls-authoring-specification-for-apple-devices))

---

## 8. 이어 올리기(resumable upload)는 실제로 어떻게 구현하나요? (tus, 구글·유튜브 재개 가능 업로드, S3 멀티파트 업로드)

notes는 "작은 조각으로 나누면 실패해도 이어서 올릴 수 있다"까지만 말해요. (→ [notes.md 「속도 최적화」](notes.md#속도-최적화-speed-optimizations))

모든 방식의 핵심은 같아요. **① 업로드 세션을 만들고 ② 서버가 "어디까지 받았는지(offset)"를 기억하고 ③ 끊기면 그 위치를 물어본 뒤 나머지만 보내요.**

| | tus (오픈 프로토콜) | 유튜브·GCS 재개 가능 업로드 | S3 멀티파트 업로드 |
|---|---|---|---|
| 세션 생성 | `POST` + `Upload-Length` → `201` + `Location` | `POST ...?uploadType=resumable` → `Location`에 세션 URI | `CreateMultipartUpload` → `UploadId` |
| 데이터 전송 | `PATCH` + `Upload-Offset`, `Content-Type: application/offset+octet-stream` → `204` | `PUT` + `Content-Range` | 파트마다 `UploadPart` (파트 번호 1~10,000) |
| 진행 상황 조회 | `HEAD` → `Upload-Offset` | 빈 `PUT` + `Content-Range: bytes */전체크기` → `308` + `Range` | `ListParts` |
| 오프셋 불일치 | `409 Conflict` | 겹치거나 건너뛴 바이트가 있으면 받지 않음 | 파트 단위라 해당 없음 |
| 병렬 전송 | 확장(Concatenation)으로 가능 | 순차 | **파트를 병렬로** 올릴 수 있어요 |
| 마무리 | 마지막 바이트 도착 시 완료 | 마지막 조각에 `201`/`200` | `CompleteMultipartUpload` |
| 제한 | 서버가 `Upload-Expires`로 만료 지정 가능 | GCS 세션 URI는 **1주일** 뒤 만료, 조각은 256KiB 배수 | 파트 5MiB~5GiB(마지막 파트 제외), 객체 최대 48.8TiB |

**유튜브 업로드 API가 정한 오류 처리**
- `500`, `502`, `503`, `504` → **지수 백오프**로 재개해요.
- `404` → 세션이 만료됐으니 **처음부터** 새 세션을 만들어요.
- 그 밖의 `4xx` → 영구 실패예요. notes의 "회복 가능 / 불가능 오류" 구분과 같아요. (→ [notes.md 「오류 처리」](notes.md#오류-처리-error-handling))

**설계 포인트**
- **GOP 분할 업로드와의 관계:** notes의 "GOP 단위로 나눠 올리기"는 단순히 바이트로 자르는 게 아니라 **의미 있는 단위**로 잘라서, 서버가 다 받기 전에 **앞 조각부터 트랜스코딩을 시작**할 수 있게 하는 게 핵심이에요(SVE의 "업로드와 처리 겹치기", 6번). 바이트 단위 멀티파트는 "이어 올리기·병렬 전송"까지만 해줘요.
- **미완료 업로드 청소:** S3 멀티파트는 완료하지 않은 파트도 저장 요금이 나와요. 수명 주기 규칙(`AbortIncompleteMultipartUpload`)으로 며칠 뒤 자동 삭제하게 해 둬요.
- **무결성:** 조각마다 체크섬(tus `Upload-Checksum`, S3 파트 체크섬)을 보내 깨진 조각을 바로 다시 보내게 해요.

(출처: [tus 1.0 프로토콜](https://tus.io/protocols/resumable-upload), [YouTube Data API 재개 가능 업로드](https://developers.google.com/youtube/v3/guides/using_resumable_upload_protocol), [Google Cloud Storage 재개 가능 업로드](https://docs.cloud.google.com/storage/docs/resumable-uploads), [Amazon S3 멀티파트 업로드 제한](https://docs.aws.amazon.com/AmazonS3/latest/userguide/qfacts.html))

---

## 9. 미리 서명된 URL은 어떻게 만들고, 무엇을 조심해야 하나요?

흐름(`POST /upload` → URL 발급 → 저장소로 직접 업로드)과 Azure SAS 같은 다른 이름은 notes에 있어요. (→ [notes.md 「안전성 최적화」](notes.md#안전성-최적화-safety-optimizations))

**어떻게 만들어지나요?** API 서버가 **자기 비밀 키로** "버킷, 객체 키, HTTP 메서드(PUT), 만료 시간"에 서명해서 URL 쿼리 문자열에 붙여요. **저장소에 따로 요청하지 않고 서버 안에서 계산만 해요.** S3는 요청이 오면 서명을 다시 계산해 맞는지, 만료됐는지 확인해요.

```
https://bucket.s3.amazonaws.com/uploads/abc123.mp4
  ?X-Amz-Algorithm=AWS4-HMAC-SHA256
  &X-Amz-Credential=.../20261214/us-east-1/s3/aws4_request
  &X-Amz-Date=20261214T120000Z
  &X-Amz-Expires=900            ← 15분 뒤 만료
  &X-Amz-SignedHeaders=host
  &X-Amz-Signature=...          ← 위 내용 전체에 대한 HMAC 서명
```

**만료 시간 제한 (S3)**

| 서명에 쓴 자격 증명 | 최대 유효 기간 |
|---|---|
| IAM 사용자 (SigV4) | **7일** |
| 콘솔에서 생성 | 1분 ~ 12시간 |
| IAM 역할 / STS 임시 자격 증명 | **그 자격 증명이 만료되면 URL도 만료** (설정값이 더 길어도) |
| EC2 인스턴스 역할 | 역할 자격 증명 유효 기간 (보통 최대 약 6시간) |

> 💡 보충: 흔한 장애예요. "7일짜리로 만들었는데 1시간 만에 403이 나요" → 서버가 STS나 인스턴스 역할의 **임시 자격 증명**으로 서명했기 때문이에요. 업로드용이면 어차피 **몇 분~몇십 분**이면 충분해요.

**조심할 점**
1. **URL = 소지자 토큰(bearer token)이에요.** AWS 문서도 그렇게 말해요. 가진 사람은 누구나 만료 전까지 **여러 번** 쓸 수 있어요. 로그나 분석 도구에 URL을 통째로 남기지 마요.
2. **객체 키는 서버가 정해요.** 클라이언트가 보낸 파일 이름을 그대로 키로 쓰면 남의 파일을 덮어쓸 수 있어요. (같은 키에 올리면 S3는 기존 객체를 **교체**해요.) `uploads/{user_id}/{uuid}`처럼 서버가 만들어요.
3. **크기·형식 제한:** 단순 PUT URL로는 업로드 크기를 강제하기 어려워요. 크기 상한(notes의 1GB 제한)을 강제하려면 `content-length-range` 조건을 넣을 수 있는 **POST 정책(presigned POST)**을 쓰거나, 업로드 뒤 검사 단계에서 거르고 지워요.
4. **업로드 = 아직 믿을 수 없는 파일이에요.** 원본 저장소에 올라온 파일은 검사(Inspection) 단계를 거치기 전까지 공개하지 않아요. (→ [notes.md 「DAG 모델」](notes.md#방향성-비순환-그래프-모델-dag-directed-acyclic-graph))
5. **추가 방어:** 버킷 정책의 `s3:signatureAge` 조건으로 "서명한 지 10분 넘은 요청은 거부" 같은 규칙을 걸 수 있어요.
6. **시계 오차:** 서명에 시각이 들어가서, 서버 시계가 틀어지면 `SignatureDoesNotMatch`가 나요. NTP 동기화가 필요해요.

**재생 쪽도 같은 원리예요.** CDN도 **서명된 URL·서명된 쿠키**(CloudFront signed URL 등)를 지원해서 "로그인한 사용자만, 몇 시간 동안만" 세그먼트를 받게 할 수 있어요. 유료·비공개 영상에 써요.

(출처: [Amazon S3, "Download and upload objects with presigned URLs"](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html))

---

## 10. CDN 비용 하루 $150,000 계산은 맞나요? 구간별 요금과 원본에서 직접 보내는 비용까지 넣으면 어떻게 되나요?

빠진 가정(1인당 하루 5개 시청)과 "$0.02는 월 5PB 초과 구간 단가"라는 검토는 notes에 있어요. (→ [notes.md 「가정」](notes.md#가정-assumptions))

여기서는 **구간별 요금으로 직접 계산**해 봐요. 단가는 CloudFront 종량제(미국·멕시코·캐나다) 기준이에요(2026년 12월 확인).

```python
# CloudFront 종량제(미국·멕시코·캐나다) 구간별 단가, 1TB = 1,000GB로 근사
TIERS = [  # (구간 크기 GB, GB당 단가)
    (1_000, 0.0),            # 첫 1TB 무료 (상시 무료 등급)
    (9_000, 0.085),
    (40_000, 0.080),
    (100_000, 0.060),
    (350_000, 0.040),
    (524_000, 0.030),
    (4_000_000, 0.025),
    (float("inf"), 0.020),   # 5PB 초과
]

def tiered_cost(gb):
    cost, left = 0.0, gb
    for size, price in TIERS:
        used = min(left, size)
        cost += used * price
        left -= used
        if left <= 0:
            break
    return cost

DAU, VIDEOS, SIZE_GB = 5_000_000, 5, 0.3
daily_gb = DAU * VIDEOS * SIZE_GB
monthly_gb = daily_gb * 30
print(f"하루 전송량: {daily_gb:,.0f} GB ({daily_gb/1e6:.1f} PB)")
print(f"책 계산(전부 $0.02): 하루 ${daily_gb*0.02:,.0f}")
m = tiered_cost(monthly_gb)
print(f"구간별 요금(30일): 월 ${m:,.0f} → 하루 ${m/30:,.0f}, 실효 단가 ${m/monthly_gb:.5f}/GB")

# 사용자가 적은 서비스라면? (DAU 5만)
small = 50_000 * VIDEOS * SIZE_GB * 30
print(f"DAU 5만: 월 {small/1e3:,.0f} TB, 월 ${tiered_cost(small):,.0f}, "
      f"실효 단가 ${tiered_cost(small)/small:.4f}/GB")

# 비인기 20%를 S3에서 인터넷으로 직접 내보내면? (150TB 초과 구간 $0.05로 근사)
cdn_part = tiered_cost(monthly_gb * 0.8)
origin_part = monthly_gb * 0.2 * 0.05
print(f"80% CDN + 20% S3 직접: 월 ${cdn_part + origin_part:,.0f} (전부 CDN보다 ${cdn_part + origin_part - m:+,.0f})")
```

실행 결과:
```
하루 전송량: 7,500,000 GB (7.5 PB)
책 계산(전부 $0.02): 하루 $150,000
구간별 요금(30일): 월 $4,539,205 → 하루 $151,307, 실효 단가 $0.02017/GB
DAU 5만: 월 2,250 TB, 월 $70,335, 실효 단가 $0.0313/GB
80% CDN + 20% S3 직접: 월 $5,889,205 (전부 CDN보다 $+1,350,000)
```

**결론 1: 책의 숫자는 이 규모에서는 거의 맞아요.** 월 225PB나 쓰면 대부분이 5PB 초과 구간이라 실효 단가가 $0.0202예요. 하루 약 $151,000으로 책과 1%도 차이 나지 않아요. 다만 **규모가 작으면** 실효 단가가 올라가요(DAU 5만이면 $0.031). "GB당 2센트"는 초대형 규모에서만 맞는 숫자예요. 실제로 이 정도 규모면 공시가가 아니라 **별도 계약 가격**을 협상하는 게 보통이에요.

**결론 2: "비인기 영상은 저장소에서 직접"은 클라우드에서는 오히려 비싸요.**

> ⚠️ 검토: notes(사이트·원서)의 비용 최적화는 "덜 인기 있는 동영상은 대용량 저장소 동영상 서버에서 직접 서비스"하라고 해요. → 그런데 AWS에서 S3가 인터넷으로 직접 내보내는 요금은 월 150TB 초과 구간에서도 **$0.05/GB**로, CloudFront 최저 구간($0.02)보다 **2.5배 비싸요.** 반면 S3 같은 AWS 원본에서 CloudFront로 가져오는 전송(origin fetch)은 **무료**예요. 위 계산처럼 트래픽 20%를 S3에서 직접 보내면 월 135만 달러가 **더** 들어요. → 이 최적화는 **자체 데이터센터·자체 네트워크·ISP와의 무료 피어링**처럼 대역폭 단가가 CDN보다 싼 환경(유튜브·넷플릭스 규모)에서 성립해요. 퍼블릭 클라우드 위에서라면 비인기 영상도 CDN을 거치게 하되, **CDN에 오래 캐시되지 않게** 두는 편이 보통 더 싸요(캐시 미스 때만 원본에서 무료로 가져옴). (근거: [CloudFront 종량제 요금](https://aws.amazon.com/cloudfront/pricing/pay-as-you-go/), [Amazon EC2 온디맨드 요금의 인터넷 전송 요금](https://aws.amazon.com/ec2/pricing/on-demand/) 미국 동부 기준 월 150TB 초과 $0.05/GB, 2026년 12월 AWS 공시 요금 데이터로 확인)

**비용을 실제로 줄이는 레버**

| 레버 | 효과 | 관련 |
|---|---|---|
| 더 좋은 코덱(AV1 등) | 같은 화질에 바이트 30~50% 감소 → CDN 비용 직접 감소 | 3번 |
| 타이틀별·샷 기반 인코딩 | 래더 비트레이트 감소 | 5번 |
| 자체 CDN·ISP 내 캐시 | 단가 자체를 낮춤 | 11번 |
| 별도 계약·약정 | 공시가보다 낮은 단가 | — |

> 💡 보충: CDN 비용은 전송량 외에 **요청 수**로도 나와요(CloudFront 미국 기준 HTTPS 요청 1만 건당 $0.01). 세그먼트를 너무 짧게 자르면 요청 수가 늘어요(→ 7번). 다만 이 규모에서는 전송 요금이 압도적이에요.

(출처: [CloudFront 종량제 요금](https://aws.amazon.com/cloudfront/pricing/pay-as-you-go/), [CloudFront 요금 개요(정액제 포함)](https://aws.amazon.com/cloudfront/pricing/))

---

## 11. 인기 동영상과 비인기(롱테일) 동영상은 어떻게 나눠서 서비스하나요? 넷플릭스 Open Connect와 구글 GGC는 어떻게 동작하나요?

롱테일 전제와 네 가지 비용 최적화, Open Connect 소개는 notes에 있어요. (→ [notes.md 「비용 최적화」](notes.md#비용-최적화-cost-saving-optimizations)) CDN의 일반 동작은 1장에 있어요. (→ [1장 notes 「CDN」](../Ch1/notes.md#7-콘텐츠-전송-네트워크-cdn), [1장 답변 4번](../Ch1/answers.md#4-cdn에-대한-내용-동적-콘텐츠-캐싱))

**롱테일이 얼마나 치우쳐 있나요?** Cha 등(IMC 2007)은 유튜브 인기도가 **꼬리가 잘린 멱법칙(power-law with truncated tail)**을 따른다고 보고했어요. 지프(Zipf) 분포로 단순화해서 계산해 봐요.

```python
# 동영상 N개의 인기도가 지프 분포(k번째 인기 영상 조회수 ∝ 1/k^s)를 따른다고 가정
N = 1_000_000

def top_share(s, fractions):
    w = [1 / (k ** s) for k in range(1, N + 1)]
    total = sum(w)
    out, acc, i = {}, 0.0, 0
    for f in sorted(fractions):
        cut = int(N * f)
        while i < cut:
            acc += w[i]
            i += 1
        out[f] = acc / total
    return out

for s in (0.8, 1.0):
    shares = top_share(s, [0.001, 0.01, 0.1, 0.2])
    print(f"s={s}: " + ", ".join(f"상위 {f*100:g}% → 조회 {v*100:.0f}%" for f, v in shares.items()))
```

실행 결과:
```
s=0.8: 상위 0.1% → 조회 21%, 상위 1% → 조회 36%, 상위 10% → 조회 61%, 상위 20% → 조회 71%
s=1.0: 상위 0.1% → 조회 52%, 상위 1% → 조회 68%, 상위 10% → 조회 84%, 상위 20% → 조회 89%
```

- 지수 s가 조금만 달라도 결과가 크게 바뀌어요. 그래서 원서도 "**실제 시청 데이터를 분석한 뒤** 적용하라"고 해요.
- 하위 80% 영상도 조회의 **11~29%**를 차지해요. 비인기 영상을 대충 다루면 안 되는 이유예요. 개수가 압도적으로 많아서 **저장 비용**은 대부분 꼬리 쪽에서 나와요.

**인기도에 따른 계층 설계**

| 계층 | 대상 | 어디서 서비스 | 인코딩 |
|---|---|---|---|
| 핫 | 상위 소수 (신작, 급상승) | ISP 내 캐시·CDN 에지에 **미리 배포** | 전체 래더 + 고효율 코덱 |
| 웜 | 중간 | 지역 캐시 (요청 시 채움) | 기본 래더 |
| 콜드 | 롱테일 대부분 | 중앙 원본 (캐시 미스 시 가져옴) | 최소 래더, 필요하면 **요청 시 인코딩** |

**넷플릭스 Open Connect: "미리 밀어 넣기(push)"**
- 넷플릭스는 **OCA(Open Connect Appliance)**라는 캐시 서버를 조건을 갖춘 ISP에 **무료로** 제공해요. ISP는 랙 공간, 전력, 연결만 대요.
- 출고 전에 그 지역에 맞는 콘텐츠를 **미리 채워서** 보내고, 설치 뒤에는 **매일 밤 콘텐츠를 채우고 갱신(nightly fill)**해요. 트래픽이 적은 밤 시간에 미리 옮겨 두니, 저녁 피크 시간에는 ISP 안에서 바로 서비스할 수 있어요.
- 무엇을 채울지 **미리 정해서 밀어 넣는(push)** 방식이에요. 카탈로그가 한정돼 있어서 가능한 전략이에요. (넷플릭스가 채울 콘텐츠를 고르는 구체적인 모델은 공개 자료로 확인하지 못했어요.)

**구글 GGC(Google Global Cache): "요청 시 채우기(pull)"에 가까움**
- 구글도 ISP 네트워크 안에 캐시 서버를 **무료로** 두고, ISP가 랙·전력·포트를 대요. GGC 트래픽의 **대부분은 캐시 가능한 유튜브 콘텐츠**예요.
- 새 노드는 처음에 사용자 요청만큼 **캐시 채우기(cache fill) 트래픽**이 필요하다고 안내해요. 즉 요청이 오면서 채워지는 방식이에요. 같은 위치의 여러 노드끼리 서로 채우기도 해요.

| | 넷플릭스 Open Connect | 구글 GGC (유튜브) |
|---|---|---|
| 콘텐츠 특성 | 한정된 전문 콘텐츠 카탈로그 | 사용자 업로드, 하루 수십만 개, 예측 어려움 |
| 채우는 방식 | **매일 밤 미리 채움(push)** | 주로 **요청 시 채움** |
| 공통점 | ISP 안에 무료로 설치 → ISP는 외부 연결 비용 감소, 서비스는 대역폭 비용 감소 | |

이게 notes의 "**자체 CDN을 만들고 ISP와 제휴**"의 실제 모습이에요. 10번에서 본 것처럼 대역폭 단가를 근본적으로 낮추는 방법이에요.

(출처: [Netflix Open Connect](https://openconnect.netflix.com/en/), [Google, "Introduction to GGC"](https://support.google.com/interconnect/answer/9058809), [Cha et al., "I Tube, You Tube, Everybody Tubes" (IMC 2007)](https://www.cl.cam.ac.uk/~jac22/camhor/mia_imc07_sumitted.pdf))

---

## 12. 원본 동영상과 트랜스코딩된 동영상은 어떤 저장소 계층에 두나요?

notes는 원본 저장소와 트랜스코딩 완료 저장소를 둘 다 BLOB 저장소로만 말해요. (→ [notes.md 「구성요소」](notes.md#구성요소-components)) 실제로는 **접근 빈도에 따라 저장소 등급(storage class)**을 나눠요.

**S3 저장소 등급 (미국 동부 버지니아, GB·월 기준, 2026년 12월 확인)**

| 등급 | 저장 단가 | 최소 보관 기간 | 꺼낼 때 | 쓰임 |
|---|---|---|---|---|
| Standard | $0.023 (첫 50TB) → $0.021 (500TB 초과) | 없음 | 즉시, 추가 요금 없음 | 자주 보는 트랜스코딩 결과, 임시 저장소 |
| Standard-IA | $0.0125 | 30일 | 즉시, GB당 조회 요금 | 가끔 보는 영상 |
| Glacier Instant Retrieval | $0.004 | 90일 | 즉시(밀리초), GB당 $0.03 | 거의 안 보지만 요청 오면 바로 줘야 하는 영상 |
| Glacier Deep Archive | 약 $0.00099 | 180일 | **수 시간** | 원본 보관(재인코딩용) |
| Intelligent-Tiering | 접근 패턴 따라 자동 이동 | 없음 | 객체당 모니터링 요금 | 인기 예측이 어려운 경우 |

**동영상 서비스에 적용하면**
- **원본:** 업로드 직후에는 트랜스코딩 때문에 Standard에 두고, 처리가 끝나면 **딥 아카이브**로 옮겨요. 원본은 새 코덱이 나왔을 때 다시 인코딩하거나(→ 3번), 법적 분쟁이 생겼을 때만 필요해요. Standard 대비 약 **23배** 싸요.
- **트랜스코딩 결과:** 조회가 많은 동안은 Standard, 조회가 줄면 IA나 Glacier Instant Retrieval로 내려요. CDN이 대부분의 요청을 받아 주니 원본 저장소 조회는 드물어요.
- **임시 저장소(GOP 조각, 중간 결과):** Standard에 두고 수명 주기 규칙으로 **며칠 뒤 자동 삭제**해요. (→ [notes.md 「임시 저장소」](notes.md#⑤-임시-저장소-temporary-storage))
- **요청 시 인코딩과의 조합:** 롱테일 영상은 낮은 화질 몇 개만 남기고 나머지는 지운 뒤, 요청이 늘면 원본에서 다시 만드는 방법도 있어요. 대신 원본이 딥 아카이브에 있으면 꺼내는 데 몇 시간이 걸리니, "즉시 다시 인코딩"이 필요하면 원본을 더 빠른 등급에 둬야 해요.

**함정**
- **최소 보관 기간:** IA에 넣고 10일 만에 지워도 30일치 요금을 내요. 금방 지울 임시 파일을 IA에 넣으면 오히려 손해예요.
- **조회 요금:** 생각보다 자주 읽히는 데이터를 낮은 등급에 두면 꺼내는 요금이 저장 절약분보다 커질 수 있어요.

(출처: [Amazon S3 요금](https://aws.amazon.com/s3/pricing/), [Amazon S3 저장소 등급](https://aws.amazon.com/s3/storage-classes/))

---

## 13. DRM과 AES-128 암호화는 어떻게 다르고, Widevine·FairPlay·PlayReady를 모두 지원하려면 어떻게 하나요?

notes는 DRM, AES 암호화, 워터마크를 표로 나열만 해요. (→ [notes.md 「안전성 최적화」](notes.md#안전성-최적화-safety-optimizations))

**핵심 차이: "키를 누가, 어떻게 지키나"**

| | HLS AES-128 (단순 암호화) | DRM (Widevine·FairPlay·PlayReady) |
|---|---|---|
| 암호화 | 세그먼트 **전체**를 AES-128-CBC로 암호화 | 샘플 단위 암호화 (CENC: `cenc` 또는 `cbcs` 방식) |
| 키 전달 | 플레이리스트의 `EXT-X-KEY` URI에서 **키를 그냥 받아요** (HTTPS + 인증으로 보호) | **라이선스 서버**가 기기별로 암호화한 라이선스를 발급 |
| 복호화 위치 | 플레이어(JavaScript 등) 안 | 기기 안의 **CDM(Content Decryption Module)**, 가능하면 하드웨어 보안 영역 |
| 키 노출 | 개발자 도구로 키와 복호화된 영상을 꺼낼 수 있어요 | 키가 앱에 노출되지 않아요 |
| 추가 정책 | 없음 | 만료, 오프라인 재생 기간, 해상도 제한, 화면 녹화·HDCP 출력 제한 |
| 쓰임 | 가벼운 보호, 비공개 링크 영상 | 영화·드라마 같은 유료 콘텐츠 (스튜디오 계약 조건) |

HLS 표준(RFC 8216)은 `EXT-X-KEY`의 방식으로 `NONE`, `AES-128`, `SAMPLE-AES`를 정의해요. AES-128은 128비트 키, CBC 모드, PKCS7 패딩으로 세그먼트를 **통째로** 암호화하고, 세그먼트마다 CBC를 새로 시작해요.

**DRM이 셋이나 필요한 이유: 플랫폼마다 하나씩만 돼요**

| DRM | 주요 환경 |
|---|---|
| **Widevine** (구글) | Chrome, Firefox, Android, 많은 스마트 TV |
| **FairPlay** (애플) | Safari, iOS, macOS, Apple TV |
| **PlayReady** (마이크로소프트) | Edge, Windows, Xbox, 많은 스마트 TV |

브라우저에서는 **EME(Encrypted Media Extensions)**라는 표준 API로 각 브라우저의 CDM을 불러 써요. 애플 기기는 FairPlay만 쓸 수 있어서, 모든 기기에서 재생하려면 보통 **세 DRM을 모두** 지원해요(멀티 DRM).

**한 벌의 파일로 세 DRM을 다 지원하기**
- **CENC(Common Encryption, ISO/IEC 23001-7)**는 "암호화는 한 번, 키를 푸는 DRM은 여러 개"를 가능하게 하는 표준이에요. 같은 콘텐츠 키로 암호화하고, 매니페스트에 DRM별 정보를 따로 넣어요.
- CENC에는 `cenc`(AES-CTR)와 `cbcs`(AES-CBC 패턴) 방식이 있어요. FairPlay는 **`cbcs`만** 지원했고, Widevine과 PlayReady(4.0 이상)가 나중에 `cbcs`를 지원하게 됐어요.
- 그래서 **CMAF 세그먼트 + `cbcs` 암호화** 한 벌로 HLS(FairPlay)와 DASH(Widevine·PlayReady)를 모두 서비스할 수 있어요. (→ 1번) 단, 오래된 기기는 `cbcs`를 못 풀어요. 공식 문서 기준 지원 범위는 이래요: Widevine은 **Android 7.1(API 25) 이상**(ExoPlayer 문서, Widevine 표는 "7.x 이상"), Chrome(데스크톱·모바일)·ChromeOS·Firefox·Chromecast에서 `cbcs`를 지원하고, Android 4.4~6.x는 `cenc`만 돼요. PlayReady는 **클라이언트 4.0부터** `cbcs`를 지원하지만 4.0에서도 지원은 선택 사항이고, Xbox One은 **1709 이상**이면 지원해요. Windows는 처음엔 SL3000(하드웨어 DRM) 기기에서만 CBC 키를 지원했고, PlayReady 4.2 서버 SDK 문서에서 "하드웨어·소프트웨어 DRM 모두 CBCS 지원"으로 넓어졌어요. 다만 어느 Windows 빌드부터인지는 문서에 나와 있지 않아요. 스마트 TV는 Fraunhofer FOKUS 정리로 **2020년형 이후 모델**이 `cbcs`를 지원하고, 2011~2017년 출시 TV 상당수는 PlayReady 2.x·3.x라 `cenc`만 돼요. 그래서 구형 TV·셋톱박스까지 지원하려면 `cenc`로 암호화한 사본을 따로 둬야 해요.

**DRM의 한계와 워터마크**
- DRM은 "파일 복사"를 막지만, **화면을 카메라로 찍는 것**은 못 막아요. 그래서 시청자마다 다른 보이지 않는 표시를 넣는 **포렌식 워터마크**로 유출 경로를 추적해요. notes의 "보이는 워터마크(로고)"와는 목적이 달라요.
- 유튜브의 일반 무료 영상은 대부분 DRM 없이 서비스돼요. DRM은 라이선스 서버 호출, 기기 호환성 문제 등 **비용과 복잡도**가 커서 유료 콘텐츠처럼 필요한 곳에만 써요.

(출처: [RFC 8216 4.3.2.4절 (EXT-X-KEY)](https://www.rfc-editor.org/rfc/rfc8216.html#section-4.3.2.4), [Fraunhofer FOKUS, "cbcs 암호화와 DRM 지원"](https://websites.fraunhofer.de/video-dev/?p=936), [Widevine DRM 개요 (지원 암호화 방식 표)](https://developers.google.com/widevine/drm/overview), [Android ExoPlayer DRM 문서](https://developer.android.com/media/media3/exoplayer/drm), [Microsoft, "PlayReady Content Encryption Modes"](https://learn.microsoft.com/en-us/playready/packaging/content-encryption-modes), [Microsoft, "What's New in PlayReady 4.2"](https://learn.microsoft.com/en-us/playready/overview/what-is-new/what-is-new-4-2), [web.dev, "EME 기초"](https://web.dev/articles/eme-basics))

---

## 14. 조회수는 대규모로 어떻게 집계하나요? 유튜브 조회수가 가끔 멈춘 것처럼 보이는 이유는?

클릭 이벤트를 큐로 모으고 스트림·배치로 집계하는 구조, 순 방문자(HyperLogLog)는 8장 답변에 정리돼 있어요. 조회수도 같은 구조를 따라요. (→ [8장 답변 17번](../Ch8/answers.md#17-클릭-분석클릭-수-유입-경로-순-방문자을-대규모로-모으려면-어떻게-하나요))

여기서는 **동영상 조회수만의 특징**을 봐요.

**1) 단순 `UPDATE views = views + 1`이 안 되는 이유**
- 인기 영상 하나에 초당 수만 번 쓰기가 몰리면 그 행 하나가 **핫스팟**이 돼요. DB 락 경합으로 다른 요청까지 느려져요.
- 해결: 이벤트를 **메시지 큐(Kafka 등)**에 쌓고, 스트림 처리기가 몇 초 단위로 **모아서(batch)** `+N`을 해요. 그래도 몰리면 **분할 카운터(sharded counter)**로 한 영상의 카운터를 여러 행에 나눠 쓰고, 읽을 때 합쳐요.
- 화면에 보이는 숫자는 **캐시**에서 읽어요. 몇 초~몇 분 늦어도 괜찮은 대표적인 **결과적 일관성** 데이터예요.

**2) 조회 검증: "재생 = 조회"가 아니에요**

유튜브 고객센터에 따르면:
- 조회수는 공개 지표 기준으로 **재생이 시작되는 순간** 집계돼요(Shorts, 일반 영상, 라이브 모두).
- 그런데 시스템이 **어떤 조회·좋아요·구독이 정상인지 판단하는 데 시간이 걸려요.** 그래서 지표가 **멈춘 것처럼** 보이거나 예상과 다르게 보일 수 있고, 검증된 수치가 다 반영되는 데 **며칠**이 걸릴 수도 있어요.
- 유튜브는 지표를 일시적으로 **늦추거나, 멈추거나, 바꾸고**, **품질이 낮은 재생은 버릴** 수 있어요. 여러 기기나 여러 창·탭으로 동시에 트는 것도 낮은 품질 재생으로 봐요.
- **2026년 11월부터**는 시청 페이지의 공개 조회수에 TV 화면 앞에서 **여럿이 함께 보는 시청(co-view) 추정치**도 포함한다고 안내하고 있어요.

**3) 그래서 설계는 두 갈래로 나뉘어요**

| | 빠른 경로 (실시간 추정) | 느린 경로 (검증) |
|---|---|---|
| 목적 | 화면에 대략적인 숫자를 빨리 | 스팸·봇 제거, 수익 정산용 정확한 숫자 |
| 처리 | 스트림 집계, 근사치 허용 | 배치 처리, 중복·이상 패턴 탐지 |
| 결과 | 캐시에 반영 | 확정되면 공개 수치를 **보정** |

이게 람다(Lambda) 아키텍처와 같은 발상이에요. 조회수가 수익(광고 정산)과 연결되기 때문에 **정확성은 느린 경로가 책임**지고, 빠른 경로는 사용자 경험을 맡아요.

**4) 그 밖의 설계 포인트**
- **중복 제거:** 같은 사용자의 짧은 시간 안 반복 재생을 걸러야 해요. 이벤트에 `(user/device, video, session)` 같은 키를 넣어 처리기에서 중복을 거르게 해요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))
- **조회수와 시청 시간은 별개:** 추천과 수익에는 "얼마나 오래 봤나"가 더 중요해서, 플레이어가 주기적으로 **하트비트(heartbeat)** 이벤트를 보내 시청 시간을 따로 모아요.

(출처: [YouTube 고객센터, "How engagement metrics are counted"](https://support.google.com/youtube/answer/2991785?hl=en), [YouTube 고객센터, "Fake engagement policy"](https://support.google.com/youtube/answer/3399767))

---

## 15. 라이브 스트리밍은 VOD 설계에서 무엇이 달라지나요? 지연을 줄이려면 어떻게 하나요? (LL-HLS, WebRTC)

원서가 마무리에서 든 차이점(지연 요구가 엄격, 병렬화 필요성 낮음, 오류 처리가 빨라야 함)은 notes에 있어요. (→ [notes.md 「오류 처리」의 원서 마무리 주제 보충](notes.md#오류-처리-error-handling))

**구조 비교**

| 단계 | VOD (이 장의 설계) | 라이브 |
|---|---|---|
| 업로드 | 파일 전체를 올림 (재개 가능) | 송출기가 **연속 스트림**을 밀어 넣음(ingest) |
| 트랜스코딩 | DAG로 몇 분 걸려도 됨, GOP 병렬 | **실시간**으로 따라가야 함. 늦어지면 지연이 계속 쌓여요 |
| 매니페스트 | 한 번 만들면 끝 (`EXT-X-ENDLIST`) | 몇 초마다 **계속 갱신**, 플레이어도 계속 다시 받아요 |
| CDN | 인기 영상은 오래 캐시 | 세그먼트 수명이 짧고, **모든 시청자가 같은 순간 같은 세그먼트**를 요청 → 원본 보호(요청 병합)가 중요 |
| 실패 | 재시도하면 됨 | 놓친 구간은 돌아오지 않아요. **이중 송출·이중 인코더**로 대비 |

**지연은 어디서 생기나요?** 일반 HLS·DASH는 세그먼트가 **완성돼야** 목록에 올라가고, 플레이어는 안전하게 보통 **세그먼트 여러 개를 버퍼**에 쌓은 뒤 재생해요. 6초 세그먼트 × 3개면 그것만으로 18초가 넘어요. 여기에 인코딩·전송 지연이 더해져요.

**유튜브 라이브의 지연 옵션 (공식 고객센터)**

| 설정 | 대부분의 시청자 지연 | 비고 |
|---|---|---|
| 일반 (Normal) | 수치 명시 없음 | 버퍼링이 가장 적고 화질 최고, 모든 해상도·기능 지원 |
| 낮은 지연 (Low) | **10초 미만** | 4K 미지원 |
| 매우 낮은 지연 (Ultra-low) | **5초 미만** | 4K 미지원, 버퍼링이 늘 수 있음 |

**지연을 줄이는 기술**

| 기술 | 방식 | 지연 수준 | 특징 |
|---|---|---|---|
| **일반 HLS/DASH** | 완성된 세그먼트 단위 | 수십 초까지 | CDN으로 무한 확장, 가장 안정적 |
| **LL-HLS** (Apple) | 세그먼트를 더 잘게 나눈 **부분 세그먼트(`EXT-X-PART`)** + 서버가 새 조각이 생길 때까지 응답을 붙잡는 **블로킹 플레이리스트 갱신** + 다음 조각 미리 알림(`EXT-X-PRELOAD-HINT`) | 수 초 | 여전히 HTTP + CDN으로 확장 가능 |
| **LL-DASH / CMAF 청크** | 세그먼트를 다 만들기 전에 **청크 단위로 흘려보냄**(HTTP chunked transfer) | 수 초 | |
| **WebRTC** | UDP 기반 실시간 전송, 세그먼트 개념 없음 | **1초 미만** | 화상 회의 수준. 대신 시청자가 많으면 CDN처럼 쉽게 확장하기 어렵고 서버 비용이 커요 |

- Apple 엔지니어는 저지연 재생을 위해 **부분 세그먼트, 블로킹 플레이리스트 갱신, 미리 알림을 모두** 써야 한다고 답했어요. 하나만 쓰면 지연이 크게 줄지 않아요.
- **송출(ingest) 쪽:** 유튜브는 서드파티 송출 프로토콜로 **RTMP, RTMPS, HLS, DASH**를 지원해요. HLS·DASH 송출은 세그먼트 기반이라 RTMP보다 지연이 커요. 업계에서는 WebRTC 송출 표준 **WHIP(RFC 9725, 2025년)**도 나왔어요.
- **트레이드오프:** 지연을 줄일수록 버퍼가 작아져서 네트워크가 조금만 흔들려도 **멈춤**이 생겨요. 유튜브가 "매우 낮은 지연은 버퍼링이 늘 수 있다"고 안내하는 이유예요. 2번의 ABR도 버퍼가 작으면 판단할 여유가 줄어요.

**언제 무엇을?** 일방향 방송(스포츠 중계, 콘서트)은 LL-HLS·LL-DASH로 수 초, 실시간 상호작용(경매, 화상 강의, 함께 보기)은 WebRTC, 채팅만 곁들인 방송은 유튜브의 "낮은 지연" 수준이면 충분한 경우가 많아요. 채팅 자체의 실시간 전송은 12장의 웹소켓 설계를 참고하면 돼요. (→ [12장 notes](../Ch12/notes.md))

(출처: [YouTube 고객센터, "Understand live streaming latency"](https://support.google.com/youtube/answer/7444635?hl=en), [YouTube Live 송출 프로토콜 비교](https://developers.google.com/youtube/v3/live/guides/ingestion-protocol-comparison), [Apple, "Enabling Low-Latency HTTP Live Streaming (HLS)"](https://developer.apple.com/documentation/http-live-streaming/enabling-low-latency-http-live-streaming-hls), [Apple 개발자 포럼 답변](https://developer.apple.com/forums/thread/745254), [RFC 9725 (WHIP)](https://www.rfc-editor.org/rfc/rfc9725))

---

## 16. 저작권 침해 영상은 어떻게 걸러내나요? 유튜브 Content ID는 어떻게 동작하나요?

원서가 마무리에서 언급한 "업로드 단계에서 거르거나 신고로 내린다"는 notes에 있어요. (→ [notes.md 「오류 처리」의 원서 마무리 주제 보충](notes.md#오류-처리-error-handling))

**Content ID 동작 (유튜브 고객센터)**
1. 저작권자가 **참조 파일(오디오·영상)**을 제출해 데이터베이스를 만들어요.
2. 새로 올라오는 **모든 영상이 자동으로 검사**돼요.
3. 일치하면 그 영상에 **Content ID claim(권리 주장)**이 붙어요.
4. 저작권자가 미리 정한 정책에 따라:
   - **차단(block):** 시청 불가
   - **수익화(monetize):** 광고를 붙여 수익을 가져가고, 경우에 따라 업로더와 나눠요
   - **추적(track):** 시청 통계만 봐요
   - 이 조치는 **국가별로 다르게** 정할 수 있어요.
- 아무나 쓸 수 있는 건 아니에요. **유튜브에 자주 올라오는 상당한 양의 원본 저작물에 독점 권리**가 있어야 하고, 잘못된 주장을 반복하면 접근이 막혀요.

**규모 (유튜브 저작권 투명성 보고서)**
- Content ID는 유튜브 저작권 조치의 **99% 이상**을 차지해요(2021년 상반기 첫 보고서).
- 2023년 하반기 Content ID 권리 주장의 **99% 이상이 자동**이었어요.
- 2025년 한 해 권리 주장은 약 **25억 건**이고, 이의 제기는 그중 **0.5%** 정도였어요. 저작권자는 90% 이상을 차단 대신 **수익화**로 처리했어요. (2025년 수치는 보고서를 인용한 TorrentFreak 기사로 확인)

**시스템 설계 관점: 어떻게 대규모로 비교하나요?**
- **파일 해시(MD5 등)로는 안 돼요.** 한 프레임만 잘라내거나, 화질을 바꾸거나, 좌우 반전만 해도 해시가 완전히 달라져요.
- 대신 **지각 지문(perceptual fingerprint)**을 써요. 오디오는 스펙트로그램의 특징점, 영상은 프레임의 특징을 짧은 지문으로 만들어서 **재인코딩·자르기·약간의 변형에도 비슷한 값**이 나오게 해요. (유튜브가 Content ID의 구체적 알고리즘을 공개하지는 않았어요.)
- 수억 개 참조 지문과 비교해야 하니 **근사 최근접 이웃(ANN) 검색 인덱스**를 써요. 9장 웹 크롤러의 중복 콘텐츠 검사(SimHash 등)와 비슷한 문제예요. (→ [9장 답변 7번](../Ch9/answers.md#7-중복-콘텐츠-검사에서-체크섬해시과-simhash-minhash는-어떻게-다른가요))

**파이프라인 어디에 넣나요?**
- 이 장의 DAG에 **지문 추출 작업**을 하나 더 넣으면 돼요. 검사(Inspection)와 병렬로 실행하고, 결과는 별도의 **매칭 서비스**에 비동기로 보내요.
- 매칭은 업로드 직후뿐 아니라 **나중에도** 다시 돌아요. 저작권자가 새 참조 파일을 등록하면 **이미 올라와 있는 영상**과도 비교해야 하기 때문이에요.
- 매칭 결과는 메타데이터 DB의 영상 상태(공개, 국가별 차단, 수익 귀속)에 반영되고, 차단이면 **CDN 캐시도 무효화**해야 해요.

(출처: [YouTube 고객센터, "How Content ID works"](https://support.google.com/youtube/answer/2797370?hl=en), [YouTube 저작권 투명성 보고서](https://transparencyreport.google.com/youtube-copyright), [TorrentFreak, "YouTube Processed 2.5 Billion Content ID Copyright Claims in 2025"](https://torrentfreak.com/youtube-processed-2.5-billion-content-id-copyright-claims-in-2025/))

---

## 17. 메타데이터 DB는 어떻게 확장하나요? 유튜브가 만든 Vitess는 무엇인가요?

원서가 마무리에서 "DB 확장: 다중화와 샤딩"을 언급했고, 메타데이터 DB 장애 대응(주 서버 승격 등)은 notes에 있어요. (→ [notes.md 「오류 처리」](notes.md#오류-처리-error-handling)) 샤딩 방식과 샤딩 키 고르는 법은 1장 답변에 있어요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

**메타데이터의 특징**
- 동영상 파일보다 **훨씬 작지만**(행 하나에 수 KB) 개수가 많고, **읽기가 쓰기보다 압도적으로 많아요.** 영상 페이지를 열 때마다 제목, 채널, 조회수, 좋아요 수를 읽어요.
- 그래서 순서는 보통 **① 캐시 → ② 읽기 복제본 → ③ 샤딩**이에요. notes의 설계도 메타데이터 캐시를 먼저 둬요.

**샤딩 키 고르기**

| 후보 | 장점 | 단점 |
|---|---|---|
| `video_id` | 고르게 분산, 영상 하나 조회가 한 샤드 | "이 채널의 영상 목록"이 모든 샤드에 흩어져요 |
| `channel_id` (업로더) | 채널 페이지 조회가 한 샤드 | **대형 채널**이 한 샤드에 몰려요(핫스팟) |

- 보통 **영상 테이블은 `video_id`**, **채널별 목록은 별도 인덱스 테이블**(채널 → 영상 ID 목록)로 따로 샤딩해서 두 조회를 모두 한 샤드에서 끝내요.
- 조회수·좋아요 수처럼 쓰기가 몰리는 값은 메타데이터 행에 직접 쓰지 말고 14번처럼 **따로 집계한 뒤 반영**해요.

**Vitess: 유튜브가 MySQL을 확장하려고 만든 시스템**
- **2010년** 유튜브에서 MySQL 확장 문제를 풀려고 시작했어요. 처음에는 애플리케이션이 읽기·쓰기 분리를 직접 하지 않아도 되도록 DB 트래픽을 대신 보내는 **프록시**에서 출발했어요.
- **2011년**부터 유튜브 DB 인프라의 핵심이 됐고, 2019년 CNCF 발표 기준 **수만 대의 MySQL 노드**로 커졌어요.
- 2018년 2월 CNCF에 기증됐고, **2019년 11월 졸업(Graduated)** 프로젝트가 됐어요.

**Vitess가 해주는 일**

| 구성 | 역할 |
|---|---|
| **VTGate** | 애플리케이션이 붙는 가벼운 프록시. MySQL 프로토콜을 말해서 앱은 **MySQL 서버에 붙듯이** 접속해요. 샤딩 방식을 보고 쿼리를 **알맞은 샤드로 보내고** 결과를 합쳐 돌려줘요 |
| **VTTablet** | MySQL 프로세스마다 하나씩 붙어서 커넥션 풀, 쿼리 재작성 등을 맡아요. 주(primary)·복제본(replica)·분석용(rdonly) 같은 역할이 있어요 |
| **토폴로지 서비스** | 키스페이스·샤드 구성, 샤드별 주 서버 등 메타 정보를 저장하는 분산 키-값 저장소 (기본 플러그인은 etcd) |
| **리샤딩** | 서비스를 켜 둔 채 데이터를 새 샤드로 복사·동기화한 뒤 트래픽을 전환해서 샤드를 나누거나 합쳐요. 1장의 "재샤딩이 어렵다"는 문제를 도구로 푼 거예요 |

> 💡 보충: Vitess를 만든 엔지니어들이 나중에 PlanetScale이라는 회사를 세워 Vitess 기반 DB 서비스를 제공하고 있어요. 유튜브가 지금도 모든 메타데이터를 Vitess로 운영하는지는 공개 자료로 확인하지 못했어요.

(출처: [Vitess 공식 문서 「History」](https://vitess.io/docs/overview/history/), [CNCF, "Vitess 졸업 발표" (2019)](https://www.cncf.io/announcements/2019/11/05/cloud-native-computing-foundation-announces-vitess-graduation/), [CNCF Vitess 프로젝트 페이지](https://www.cncf.io/projects/vitess/), [Vitess 「VTGate」](https://vitess.io/docs/concepts/vtgate/), [Vitess 「Topology Service」](https://vitess.io/docs/concepts/topology-service/), [Vitess 「Tablet」](https://vitess.io/docs/concepts/tablet/))
