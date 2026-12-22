# Chapter 18 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 지오해시·쿼드트리: [16장 notes](../Ch16/notes.md#방안-3-지오해시-geohash) · 위치 갱신: [17장 notes](../Ch17/notes.md#주기적-위치-갱신-periodic-location-update) · CDN: [1장 답변 4번](../Ch1/answers.md#4-cdn에-대한-내용-동적-콘텐츠-캐싱)

---

## 1. 웹 메르카토르에서 위도·경도를 타일 좌표(z/x/y)로 어떻게 바꾸나요? 왜 위도 ±85.05°에서 잘리나요?

웹 메르카토르를 쓴다는 것과 ±85.05°까지만 표시한다는 사실은 notes에 있어요. (→ [notes.md 「3차원에서 2차원으로」](notes.md#3차원에서-2차원으로-going-from-3d-to-2d))

여기서는 **실제 변환 공식**과 **왜 하필 85.05°인지**를 정리해요.

**변환 순서 (OSM 위키, Bing 문서 공통)**

| 단계 | 계산 | 의미 |
|---|---|---|
| ① 경도 → x | `(경도 + 180) / 360` | 경도는 **균등하게** 펴요. 0~1 사이 값 |
| ② 위도 → y | `(1 − asinh(tan(위도)) / π) / 2` | 메르카토르 공식이에요. 위로 갈수록 **간격이 벌어져요.** 0(북쪽 끝)~1(남쪽 끝) |
| ③ 타일 번호 | `floor(x × 2^z)`, `floor(y × 2^z)` | 줌 z에서는 가로·세로 2^z칸이에요 |

- 원점 (0, 0)은 **왼쪽 위(북서쪽)**예요. y는 **남쪽으로 갈수록 커져요.** (→ 3번에서 TMS와 비교)
- 메르카토르의 y는 위도 90°에서 **무한대**가 돼요. 그래서 어딘가에서 잘라야 해요.

**왜 85.05°인가요?** 지도를 **정사각형**으로 만들려고요. 가로(경도 −180~180°)는 라디안으로 −π~π예요. 세로도 −π~π가 되도록 자르면 그 위도가 `atan(sinh(π)) ≈ 85.0511°`예요. 정사각형이어야 줌마다 **2^z × 2^z로 깔끔하게 4등분**할 수 있어요. 그 위쪽(남극 대륙 내부, 북극해 일부)은 웹 지도 타일에 나오지 않아요.

```python
import math

def latlng_to_tile(lat, lng, z):
    """웹 메르카토르: 위도·경도 -> XYZ 타일 좌표 (OSM 위키 공식)"""
    lat = max(min(lat, 85.05112878), -85.05112878)   # 투영 범위 밖은 잘라요
    n = 2 ** z
    x = int((lng + 180.0) / 360.0 * n)
    lat_rad = math.radians(lat)
    y = int((1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n)
    return x, y

print("최대 위도 = atan(sinh(pi)) =", round(math.degrees(math.atan(math.sinh(math.pi))), 8))

seoul = (37.5665, 126.9780)   # 서울시청 부근
for z in (0, 1, 5, 10, 15, 18):
    x, y = latlng_to_tile(*seoul, z)
    print(f"z={z:2d} -> /{z}/{x}/{y}.png")

# 위도가 같은 간격으로 올라갈 때 y(픽셀)가 얼마나 벌어지는지
def merc_y(lat):
    return math.asinh(math.tan(math.radians(lat)))
for a, b in [(0, 10), (60, 70), (80, 85)]:
    print(f"위도 {a}~{b}도 구간의 메르카토르 y 폭: {merc_y(b) - merc_y(a):.3f}")
```

실행 결과:
```
최대 위도 = atan(sinh(pi)) = 85.05112878
z= 0 -> /0/0/0.png
z= 1 -> /1/1/0.png
z= 5 -> /5/27/12.png
z=10 -> /10/873/396.png
z=15 -> /15/27941/12689.png
z=18 -> /18/223534/101515.png
위도 0~10도 구간의 메르카토르 y 폭: 0.175
위도 60~70도 구간의 메르카토르 y 폭: 0.418
위도 80~85도 구간의 메르카토르 y 폭: 0.695
```

**읽는 법**
- 줌이 하나 오를 때마다 x, y가 **약 2배**가 돼요. (27 → 873 → 27941은 2^5 = 32배씩)
- 같은 10° 차이라도 적도 근처(0.175)보다 고위도(0.418)에서 **두 배 넘게 길게** 그려져요. 80~85°는 5°밖에 안 되는데 0.695예요. notes의 "그린란드가 커 보인다"는 현상이 이 숫자예요.
- 그래서 웹 메르카토르 지도에서 **거리나 면적을 화면 픽셀로 재면 틀려요.** 실제 거리는 위·경도로 따로 계산해요. (→ 2번의 cos(위도) 보정)

> 💡 보충: 웹 메르카토르는 계산을 단순하게 하려고 지구를 **구**로 보지만, 입력 좌표는 GPS와 같은 **WGS 84 타원체** 기준이에요. Bing 문서는 이 때문에 y 방향으로 약 **0.33%** 축척 왜곡이 생기지만 눈에 띄지 않는다고 해요. 지도 **표시용**이라 괜찮은 거고, 측량·거리 계산에는 쓰지 않아요.

(출처: [OSM 위키: Slippy map tilenames](https://wiki.openstreetmap.org/wiki/Slippy_map_tilenames), [Microsoft: Bing Maps Tile System](https://learn.microsoft.com/en-us/bingmaps/articles/bing-maps-tile-system))

---

## 2. 줌 레벨이 오르면 타일 수와 한 픽셀이 담는 실제 거리는 어떻게 변하나요? 원서의 "줌 21 = 4.4조 장"은 얼마나 상세한 지도인가요?

"줌이 1 오를 때마다 타일 수 4배"와 70PB 계산 과정은 notes에 있어요. (→ [notes.md 「지도 표시 (Rendering map)」](notes.md#지도-표시-rendering-map), [「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation))

**지상 해상도(ground resolution)** 공식이 핵심이에요.

> 한 픽셀이 담는 실제 거리(m) = **cos(위도) × 적도 둘레 / (256 × 2^z)**

- 적도 둘레는 2π × 6,378,137m ≈ 40,075km예요.
- **cos(위도)**가 붙는 이유: 메르카토르는 고위도의 짧은 위선을 적도 길이만큼 **늘려서** 그려요. 그래서 같은 줌이라도 서울(북위 37.6°)의 한 픽셀은 적도보다 약 21% 짧은 거리를 담아요.

```python
import math

R = 6378137                       # 웹 메르카토르 구 반지름(m)
C = 2 * math.pi * R               # 적도 둘레 ≈ 40,075 km
TILE_KB = 100                     # 원서 가정: 타일 한 장 100KB

def fmt_bytes(b):
    for unit in ("B", "KB", "MB", "GB", "TB", "PB"):
        if b < 1000:
            return f"{b:,.1f}{unit}"
        b /= 1000
    return f"{b:,.1f}EB"

print(" z |            타일 수 |  적도 m/px |  서울 m/px | 타일 한 변(서울) | 100KB 기준 용량")
for z in (1, 5, 10, 12, 15, 18, 19, 20, 21):
    tiles = 4 ** z
    eq = C / (256 * 2 ** z)
    seoul = eq * math.cos(math.radians(37.5665))
    side = seoul * 256
    side_s = f"{side/1000:,.1f}km" if side >= 1000 else f"{side:,.0f}m"
    print(f"{z:2d} | {tiles:>17,} | {eq:10.3f} | {seoul:10.3f} | {side_s:>12} | {fmt_bytes(tiles * TILE_KB * 1000):>10}")

total = sum(4 ** z for z in range(22))
print(f"\n줌 0~21 타일 합계: {total:,} (줌 21의 {total / 4**21:.4f}배)")
```

실행 결과:
```
 z |            타일 수 |  적도 m/px |  서울 m/px | 타일 한 변(서울) | 100KB 기준 용량
 1 |                 4 |  78271.517 |  62041.624 |   15,882.7km |    400.0KB
 5 |             1,024 |   4891.970 |   3877.602 |      992.7km |    102.4MB
10 |         1,048,576 |    152.874 |    121.175 |       31.0km |    104.9GB
12 |        16,777,216 |     38.219 |     30.294 |        7.8km |      1.7TB
15 |     1,073,741,824 |      4.777 |      3.787 |         969m |    107.4TB
18 |    68,719,476,736 |      0.597 |      0.473 |         121m |      6.9PB
19 |   274,877,906,944 |      0.299 |      0.237 |          61m |     27.5PB
20 | 1,099,511,627,776 |      0.149 |      0.118 |          30m |    110.0PB
21 | 4,398,046,511,104 |      0.075 |      0.059 |          15m |    439.8PB

줌 0~21 타일 합계: 5,864,062,014,805 (줌 21의 1.3333배)
```

**읽는 법**
- 적도 m/px 값은 Bing 문서 표와 같아요. (레벨 1 = 78,271.517m/px, 레벨 21 = 0.0746m/px)
- **줌 21 타일 한 장은 서울 기준 한 변 약 15m**예요. 픽셀 하나가 6cm쯤이니 **건물 내부 수준**이에요. 일반 웹 지도 최대 줌은 이보다 낮아요. OSM 위키는 보통 18이 최대이고 일부 서버는 그 이상까지 간다고 해요.
- 100KB × 4.4조 장 = 약 **440PB**로, 원서 계산과 같아요. 줌 0~21 전체 합은 **줌 21의 4/3배**예요. 그래서 notes의 "50 + 50/4 + 50/16 + … ≈ 67PB"가 나와요.

> ⚠️ 검토 (원서 가정 사이의 불일치): notes의 데이터 사용량 보충은 원서 가정대로 **타일 한 장을 200m×200m**로 잡아요. 하지만 위 표에서 한 변이 200m 안팎인 줌은 **17~18**이고, 4.4조 장을 만드는 **줌 21에서는 한 변이 15~19m**예요. 즉 원서는 저장량은 줌 21로, 데이터 사용량은 줌 17~18 정도로 계산한 셈이에요. 각 추정은 따로 보면 말이 되지만 같은 "타일"을 가리키지 않는다는 점을 알아 두세요. (근거: 위 계산, [Bing Maps Tile System 표](https://learn.microsoft.com/en-us/bingmaps/articles/bing-maps-tile-system))

(출처: [Microsoft: Bing Maps Tile System](https://learn.microsoft.com/en-us/bingmaps/articles/bing-maps-tile-system), [OSM 위키: Slippy map tilenames](https://wiki.openstreetmap.org/wiki/Slippy_map_tilenames))

---

## 3. XYZ, TMS, 쿼드키, 지오해시는 타일 주소를 어떻게 다르게 매기나요? 타일을 지오해시로 저장해도 되나요?

notes는 사이트대로 "지오해시로 타일을 저장"한다고 정리하고, 실무에서는 XYZ를 쓴다고 보충해 뒀어요. 지오해시와 쿼드키의 차이도 검토 블록에 있어요. (→ [notes.md 「지오해싱」](notes.md#지오해싱-geohashing), [「지도 표시 (Map rendering)」](notes.md#지도-표시-map-rendering-1)) 지오해시 자체는 16장에서 자세히 다뤘어요. (→ [16장 notes 「지오해시」](../Ch16/notes.md#방안-3-지오해시-geohash))

**네 방식 비교**

| 방식 | 주소 예 | 원점·규칙 | 쓰는 곳 |
|---|---|---|---|
| **XYZ (슬리피 맵)** | `/15/27941/12689` | **왼쪽 위**가 (0,0), y는 남쪽으로 증가 | 구글, OSM, 대부분의 웹 지도 |
| **TMS** | `/15/27941/20078` | **왼쪽 아래**가 (0,0), y는 북쪽으로 증가. XYZ의 y를 뒤집은 것 (`2^z − 1 − y`) | OSGeo 표준, 일부 GIS 도구 |
| **쿼드키 (quadkey)** | `132110320120103` | x·y 비트를 교차시켜 **4진수 문자열**로. 길이 = 줌 | Bing 지도 |
| **지오해시 (geohash)** | `wydm9` 같은 base32 문자열 | 경도·위도를 번갈아 이등분, **5비트 = 문자 1개** | 위치 색인(16장). 타일 주소로는 드묾 |

OSM 위키는 TMS와 XYZ의 y 방향이 반대인 것을 "역사적으로 어긋난 것"이라고 불러요. 타일이 위아래로 뒤집혀 보이면 대개 이 문제예요.

```python
def to_quadkey(x, y, z):
    """Bing 쿼드키: y·x 비트를 교차시켜 4진수 문자열로"""
    digits = []
    for i in range(z, 0, -1):
        mask = 1 << (i - 1)
        d = (1 if x & mask else 0) + (2 if y & mask else 0)
        digits.append(str(d))
    return "".join(digits)

def from_quadkey(q):
    x = y = 0
    z = len(q)
    for i, ch in enumerate(q):
        mask = 1 << (z - i - 1)
        d = int(ch)
        if d & 1: x |= mask
        if d & 2: y |= mask
    return x, y, z

def tms_y(y, z):
    """TMS는 원점이 왼쪽 아래라서 y를 뒤집어요"""
    return (2 ** z - 1) - y

print("Bing 문서 예시 (x=3, y=5, z=3):", to_quadkey(3, 5, 3))

x, y, z = 27941, 12689, 15          # 서울시청 부근 z=15 타일 (1번 답변 결과)
q = to_quadkey(x, y, z)
print("XYZ :", f"/{z}/{x}/{y}")
print("TMS :", f"/{z}/{x}/{tms_y(y, z)}")
print("쿼드키:", q, "-> 역변환", from_quadkey(q))
print("부모 타일(z=14):", q[:-1], "=", from_quadkey(q[:-1]), "| XYZ로는", (x // 2, y // 2))
print("자식 타일 4장:", [q + c for c in "0123"])
```

실행 결과:
```
Bing 문서 예시 (x=3, y=5, z=3): 213
XYZ : /15/27941/12689
TMS : /15/27941/20078
쿼드키: 132110320120103 -> 역변환 (27941, 12689, 15)
부모 타일(z=14): 13211032012010 = (13970, 6344, 14) | XYZ로는 (13970, 6344)
자식 타일 4장: ['1321103201201030', '1321103201201031', '1321103201201032', '1321103201201033']
```

**쿼드키의 좋은 성질 (Bing 문서)**
- **접두사 = 부모 타일**이에요. 마지막 글자만 떼면 한 단계 위 타일이 돼요. (위에서 XYZ의 `x//2, y//2`와 같은 결과)
- 1차원 문자열이라 **B-트리 키**로 쓰기 좋고, 가까운 타일은 대체로 키도 가까워서 **같은 디스크 블록**에 모이기 쉬워요.

**타일을 지오해시로 저장해도 되나요?**
- **가능은 하지만 어긋나요.** 지오해시 칸은 **위·경도를 같은 각도로 나눈** 칸이고, 지도 타일은 **메르카토르 평면을 같은 픽셀로 나눈** 칸이에요. 위도 방향 간격이 다르니(1번) 두 격자의 경계가 맞지 않아요.
- 또 지오해시는 문자 하나가 5비트라 한 글자 늘 때마다 칸이 **32배**로 쪼개져요. 타일 피라미드는 줌마다 **4배**예요. 줌 단계와 문자 길이가 1:1로 대응하지 않아요.
- 그래서 실무에서는 **XYZ나 쿼드키**로 타일 주소를 정하고, 지오해시는 **위치 검색 색인**(16·17장)에 써요. 원서의 "지오해시로 타일 찾기"는 "공간을 재귀적으로 나눈 키로 타일을 찾는다"는 개념으로 이해하면 돼요.

(출처: [Microsoft: Bing Maps Tile System](https://learn.microsoft.com/en-us/bingmaps/articles/bing-maps-tile-system), [OSM 위키: TMS](https://wiki.openstreetmap.org/wiki/TMS), [Wikipedia: Geohash](https://en.wikipedia.org/wiki/Geohash))

---

## 4. 래스터 타일과 벡터 타일(MVT)은 무엇이 다르고, 벡터 타일 안에는 데이터가 어떻게 들어 있나요?

벡터 타일이 대역폭을 아끼고 확대·축소가 부드럽다는 점은 notes에 있어요. (→ [notes.md 「지도 표시 (Rendering map)」](notes.md#지도-표시-rendering-map))

**비교**

| | 래스터 타일 (PNG/JPEG) | 벡터 타일 (MVT) |
|---|---|---|
| **내용** | 서버가 이미 그린 **그림** | 도로·건물·물 같은 **도형 좌표 + 속성** |
| **그리는 곳** | 서버(미리 렌더링) | **클라이언트**(GPU) |
| **확대·축소** | 줌 사이에서는 그림을 늘려서 흐려지거나 단계적으로 튀어요 | 같은 데이터를 **연속적으로** 다시 그려요. 지도 회전·기울이기(3D)도 자연스러워요 |
| **스타일 변경** | 다크 모드·언어를 바꾸려면 **타일 세트를 통째로 다시** 만들어야 해요 | 클라이언트 스타일만 바꾸면 돼요. 같은 타일로 여러 언어·테마를 보여줘요 |
| **상호작용** | 픽셀이라 "이 도로가 무엇인지" 알 수 없어요 | 지물마다 속성이 있어서 클릭·강조가 쉬워요 |
| **단점** | 단말 부담이 적어요 (장점) | 단말 **CPU/GPU·배터리**를 더 써요. 오래된 기기에 부담. 라벨 배치 같은 렌더링 로직이 클라이언트로 와요 |
| **위성 사진** | 래스터만 가능 | 해당 없음 (사진은 여전히 래스터) |

**MVT 내부 구조 (Mapbox Vector Tile 사양 2.1)**
- **Protocol Buffers**로 직렬화해요. 확장자는 `.mvt`예요.
- 타일 하나에 여러 **레이어**(예: roads, buildings, water)가 있고, 레이어마다 **지물(feature)** 목록이 있어요.
- 좌표는 위·경도가 아니라 **타일 안의 정수 좌표**예요. 레이어의 `extent`가 타일 한 변을 몇 칸으로 나눌지 정하고, 사양의 `.proto` 기본값은 **4096**이에요.
- 도형은 **MoveTo(1), LineTo(2), ClosePath(7)** 같은 "펜 이동 명령"으로 적어요. 좌표는 **이전 점과의 차이**로 적고, 작은 음수도 작게 담으려고 **지그재그 인코딩**을 해요.
- 속성은 레이어마다 **키 목록과 값 목록**을 한 번만 두고, 지물은 그 **번호 쌍**만 가져요. "highway"라는 문자열이 지물마다 반복되지 않아요.
- 도형 종류는 점·선·다각형(POINT, LINESTRING, POLYGON)이에요.

**왜 작아질까요?** 좌표를 4096칸 정수의 **차분**으로 적으면 대부분 작은 숫자라 몇 바이트면 돼요. 여기에 문자열 공유가 더해지고, 전송할 때는 보통 gzip 같은 압축도 걸어요. notes의 polyline 인코딩 보충과 같은 원리예요. (→ [notes.md 「내비게이션 서비스」](notes.md#내비게이션-서비스-navigation-service))

> 💡 보충: 벡터 타일도 줌마다 **담는 내용을 줄여요.** 낮은 줌에서 골목길까지 보내면 오히려 커지니, 줌별로 도형을 단순화하고 작은 지물은 빼요. "벡터라서 줌 하나만 있으면 된다"는 오해예요. 반대로 클라이언트가 같은 데이터를 확대해서 다시 그릴 수 있으니, 가장 높은 줌까지 전부 만들 필요는 줄어들어요. 몇 줌까지 만드는지는 서비스마다 달라요.

(출처: [Mapbox Vector Tile Specification 2.1](https://github.com/mapbox/vector-tile-spec/blob/master/2.1/README.md), [vector_tile.proto](https://github.com/mapbox/vector-tile-spec/blob/master/2.1/vector_tile.proto))

---

## 5. 70~100PB나 되는 타일을 정말 전부 미리 만들어 둬야 하나요? 저장과 CDN 캐시는 실제로 어떻게 운영하나요?

사이트가 "미리 만든 타일을 CDN으로 정적 제공"을 고른 이유와 70PB 계산은 notes에 있어요. (→ [notes.md 「지도 표시 (Map rendering)」](notes.md#지도-표시-map-rendering-1), [「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation))

**결론부터:** 원서의 추정은 "다 만들면 이 정도"라는 **상한**이에요. 실제로는 **줌별로 전략을 나눠요.**

| 줌 구간 | 타일 수 | 보통 전략 |
|---|---|---|
| **낮은 줌 (0~10 안팎)** | 수백만 장 이하 | **전부 미리 렌더링.** 누구나 보고 용량도 작아요 |
| **중간 줌** | 수억~수십억 장 | 육지·도시 위주로 미리 렌더링, 바다·사막은 같은 타일 하나로 처리 |
| **높은 줌 (16 이상)** | 수백억 장 이상 | **요청이 올 때 렌더링하고 캐시**. 아무도 안 보는 타일은 만들지 않아요 |

**OSM 사례 (공개 자료)**
- OSM 기본 지도의 타일 서버용으로 만든 **mod_tile**은 "효율적인 캐싱과 즉석 렌더링의 동적 결합"을 표방해요. 캐시에 없거나 **데이터가 바뀌어 낡은(dirty)** 타일만 렌더링 요청을 보내요.
- 렌더링은 256px 타일 하나씩이 아니라 **8×8 = 64장을 묶은 메타타일(metatile)** 단위로 해요. 렌더러를 한 번만 띄우고, 타일 경계에서 **도로 이름 라벨이 잘리는 문제**를 줄이고, 파일 수를 64분의 1로 줄여요. 대신 첫 요청의 응답은 느려져요.
- OSM 위키의 서버 페이지는 렌더 노드 한 대에 **타일 저장용 SSD 1.92TB**를 적고 있어요. 2번 표의 줌 18 전체(100KB 가정 시 6.9PB)와 비교하면, **전부 미리 만들지 않는다**는 걸 알 수 있어요.
- 같은 페이지 기준(2026년 8월) OSM 타일 CDN(Fastly 후원)은 **월 약 1.7PB, 1,350억 건**을 내보내요. 원본이 아니라 **CDN이 트래픽 대부분을 받는** 구조예요.

**원서 설계에 적용하면**
- **중복 제거:** 바다 한가운데 타일은 모두 같은 파란 그림이에요. 내용 해시를 키로 저장하면(15장의 블록 중복 제거와 같은 발상) 수조 장이 **한 장**이 돼요. 원서의 "80~90% 압축" 가정이 이걸 말해요.
- **갱신:** 도로 데이터가 바뀌면 그 영역의 타일만 **dirty 표시 → 다시 렌더링 → CDN 무효화**해요. 타일 URL에 **버전**을 넣으면(예: `/v123/15/x/y`) 무효화 대신 새 URL로 자연스럽게 바뀌어요. (→ [1장 답변 4번](../Ch1/answers.md#4-cdn에-대한-내용-동적-콘텐츠-캐싱))
- **벡터 타일**이면 테마·언어별로 타일 세트를 따로 만들 필요가 없어서 저장량이 크게 줄어요. (→ 4번)

> 💡 보충: 구글이 타일을 정확히 어떻게 저장·렌더링하는지는 공개되지 않았어요. 위 전략은 OSM과 Bing의 공개 자료, 그리고 일반적인 타일 서버 설계를 바탕으로 한 정리예요.

(출처: [OSM 위키: mod_tile](https://wiki.openstreetmap.org/wiki/Mod_tile), [OSM 위키: Meta tiles](https://wiki.openstreetmap.org/wiki/Meta_tiles), [OSM 위키: Servers/Tile Rendering](https://wiki.openstreetmap.org/wiki/Servers/Tile_Rendering))

---

## 6. 다익스트라와 A*는 어떻게 다르고, A*의 휴리스틱은 어떤 조건을 지켜야 하나요? 양방향 탐색은 얼마나 도움이 되나요?

도로를 그래프로 보고 다익스트라·A* 변형을 쓴다는 점은 notes에 있어요. (→ [notes.md 「경로 안내 알고리즘을 위한 도로 데이터 처리」](notes.md#경로-안내-알고리즘을-위한-도로-데이터-처리-road-data-processing-for-navigation-algorithms))

**한 줄 차이**

| 알고리즘 | 다음에 꺼낼 노드 기준 | 특징 |
|---|---|---|
| **다익스트라** | 출발지에서 **지금까지 온 비용 g** | 출발지를 중심으로 **동심원처럼** 사방으로 퍼져요 |
| **A\*** | **g + h** (h = 목적지까지 남은 비용 **추정치**) | 목적지 쪽으로 **쏠려서** 퍼져요 |
| **양방향 다익스트라** | 출발지와 목적지에서 **동시에** 퍼짐 | 두 탐색이 만나면 멈춰요. 반지름 r인 원 하나 대신 r/2인 원 두 개 |

**휴리스틱 h의 조건 (Amit Patel 정리)**
- **h = 0**이면 A*는 그냥 다익스트라예요.
- **h가 실제 남은 비용을 절대 넘지 않으면(허용 가능, admissible)** 최단 경로를 **보장**해요. h가 작을수록 더 많이 탐색해서 느려져요.
- **h가 실제보다 클 때가 있으면** 더 빠를 수 있지만 **최단 경로를 보장하지 않아요.**

```python
import heapq

W, H = 60, 40
start, goal = (5, 20), (55, 20)

def make_cost(jam):
    """jam=True면 가운데에 지나가는 데 칸당 4가 드는 정체 구간을 둬요"""
    def cost(p):
        x, y = p
        return 4 if jam and 25 <= x <= 34 and 8 <= y <= 32 else 1
    return cost

def neighbors(p):
    x, y = p
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        q = (x + dx, y + dy)
        if 0 <= q[0] < W and 0 <= q[1] < H:
            yield q

def astar(cost, h):
    """h가 항상 0이면 다익스트라. (경로 비용, 확정한 노드 수)"""
    dist, done = {start: 0}, set()
    pq = [(h(start), 0, start)]
    while pq:
        _, d, u = heapq.heappop(pq)
        if u in done:
            continue
        done.add(u)
        if u == goal:
            return d, len(done)
        for v in neighbors(u):
            nd = d + cost(v)
            if nd < dist.get(v, float("inf")):
                dist[v] = nd
                heapq.heappush(pq, (nd + h(v), nd, v))

def bidirectional(cost):
    """양방향 다익스트라 (격자가 대칭이라 역방향도 같은 비용 함수 사용)"""
    dist = [{start: 0}, {goal: 0}]
    pq = [[(0, start)], [(0, goal)]]
    done = [set(), set()]
    best = float("inf")
    while pq[0] and pq[1] and pq[0][0][0] + pq[1][0][0] < best:
        s = 0 if pq[0][0][0] <= pq[1][0][0] else 1
        d, u = heapq.heappop(pq[s])
        if u in done[s]:
            continue
        done[s].add(u)
        for v in neighbors(u):
            # 정방향은 v에 들어가는 비용, 역방향은 u에 들어가는 비용
            nd = d + (cost(v) if s == 0 else cost(u))
            if nd < dist[s].get(v, float("inf")):
                dist[s][v] = nd
                heapq.heappush(pq[s], (nd, v))
            if v in dist[1 - s]:
                best = min(best, dist[s][v] + dist[1 - s][v])
    return best, len(done[0]) + len(done[1])

manhattan = lambda p: abs(p[0] - goal[0]) + abs(p[1] - goal[1])
for jam in (False, True):
    cost = make_cost(jam)
    print("[정체 구간 있음]" if jam else "[빈 격자]")
    rows = [
        ("Dijkstra", astar(cost, lambda p: 0)),
        ("Bidirectional Dijkstra", bidirectional(cost)),
        ("A* (h = manhattan)", astar(cost, manhattan)),
        ("A* (h = 3 x manhattan)", astar(cost, lambda p: 3 * manhattan(p))),
    ]
    for name, (c, n) in rows:
        print(f"  {name:<24} 비용 {c:3d} | 확정 노드 {n:4d}")
print("격자 전체 노드:", W * H)
```

실행 결과:
```
[빈 격자]
  Dijkstra                 비용  50 | 확정 노드 1840
  Bidirectional Dijkstra   비용  50 | 확정 노드 1559
  A* (h = manhattan)       비용  50 | 확정 노드   51
  A* (h = 3 x manhattan)   비용  50 | 확정 노드   51
[정체 구간 있음]
  Dijkstra                 비용  76 | 확정 노드 2376
  Bidirectional Dijkstra   비용  76 | 확정 노드 2180
  A* (h = manhattan)       비용  76 | 확정 노드 1336
  A* (h = 3 x manhattan)   비용  80 | 확정 노드   79
격자 전체 노드: 2400
```

**읽는 법**
- **빈 격자:** 휴리스틱이 정확하면 A*는 경로 위 노드(51개)만 확정하고 끝나요. 다익스트라는 격자의 77%를 훑어요.
- **정체 구간:** A*(맨해튼)는 정체 구간 앞에서 막혀 주변을 더 훑지만 여전히 다익스트라의 절반 남짓이고, **최적(76)**을 찾아요.
- **과대추정(3배):** 79개만 보고 끝나지만 **정체 구간을 뚫고 지나는 80짜리 경로**를 골라요. "빨리 찾지만 틀린 길"이에요. notes의 비기능 요구사항 "정확도"와 부딪쳐요.
- **양방향:** 이 작은 격자에서는 8~15%만 줄었어요. 격자 가장자리에 막혀 원이 제대로 안 퍼지기 때문이에요. 실제 큰 도로망에서는 대략 탐색량이 절반쯤 줄어요(원 넓이 비례 r² → 2 × (r/2)²). 진짜 효과는 7번의 CH처럼 **다른 기법과 합칠 때** 나와요.

**도로에서 좋은 h는?**
- 비용이 **거리**면 직선 거리가 허용 가능한 h예요.
- 비용이 **시간**이면 "직선 거리 / **도로망 최고 속도**"를 써야 과대추정이 안 돼요. 그런데 최고 속도(고속도로)로 나누면 h가 너무 작아져서 효과가 약해요.
- 그래서 나온 게 **ALT(A\*, Landmarks, Triangle inequality)**예요. 몇몇 **랜드마크**까지의 실제 최단 거리를 미리 계산해 두고, 삼각 부등식으로 더 정확한 하한(h)을 만들어요. Goldberg와 Harrelson의 논문은 이 방식이 도로망에서 직선 거리 기반 A*보다 낫다고 보고했어요.

(출처: [Amit Patel: Heuristics (A\* 휴리스틱)](https://theory.stanford.edu/~amitp/GameProgramming/Heuristics.html), [Goldberg & Harrelson, "Computing the Shortest Path: A\* Search Meets Graph Theory"](https://www.microsoft.com/en-us/research/publication/computing-the-shortest-path-a-search-meets-graph-theory/))

---

## 7. Contraction Hierarchies(CH)와 Customizable Route Planning(CRP)은 어떻게 대륙 규모 경로를 밀리초 단위로 찾나요? 실시간 교통은 어떻게 반영하나요?

notes에 두 기법의 이름과 "사전 계산 기반"이라는 한 줄 보충이 있어요. (→ [notes.md 「경로 안내 알고리즘을 위한 도로 데이터 처리」](notes.md#경로-안내-알고리즘을-위한-도로-데이터-처리-road-data-processing-for-navigation-algorithms))

핵심 발상은 같아요. **질의할 때 할 일을 미리(전처리) 해 둔다.**

**Contraction Hierarchies (Geisberger 외, WEA 2008)**
1. 노드에 **중요도 순서**를 매겨요. 골목 교차로는 낮게, 고속도로 분기점은 높게.
2. 중요도가 낮은 노드부터 하나씩 **제거(contraction)**해요. 제거한 노드를 거쳐야만 하던 최단 경로가 있으면, 양 끝을 잇는 **지름길(shortcut) 간선**을 추가해요.
3. 질의할 때는 **양방향 다익스트라**를 돌리되, **자기보다 중요한 노드 쪽으로만** 올라가요. 두 탐색이 "산꼭대기"(중요한 노드)에서 만나요.
- 결과: 골목에서 출발해도 몇 단계 만에 고속도로급 노드로 올라가서, 전체 그래프에 비하면 아주 적은 노드만 봐요. 논문은 이전 최고의 계층적 다익스트라 방식보다 **질의가 5배 빠르다**고 보고했어요.
- 약점: 간선 비용(예: 교통으로 바뀐 이동 시간)이 바뀌면 **중요도 순서와 지름길을 다시 계산**해야 해요. 실시간 교통에 약해요.

**Customizable Route Planning (Delling 외, Microsoft Research, SEA 2011)**

세 단계로 나눠요.

| 단계 | 하는 일 | 주기 |
|---|---|---|
| ① **전처리 (metric-independent)** | 도로망을 **여러 층의 셀(cell)로 분할**해요. 셀 경계를 지나는 간선이 적게(자연스러운 절단, natural cuts) | 도로 구조가 바뀔 때만 (느려도 됨) |
| ② **맞춤화 (customization)** | 셀마다 **경계 노드 사이의 최단 비용**을 현재 비용 함수(교통·차종·회피 옵션)로 계산 | **몇 초.** 교통이 바뀔 때마다 다시 |
| ③ **질의** | 출발·도착 셀 안에서만 원래 도로를, 나머지는 상위 층 셀의 **경계 간 요약 간선**을 써요 | 밀리초 |

- 논문은 회전 비용(turn cost)을 지원하고, **새 비용 함수를 몇 초 만에 반영**하며 실시간 질의가 가능하다고 해요. 저널판(Transportation Science, 2017)의 키워드에는 **Bing Maps**가 들어 있어요.
- 이 구조는 원서의 **계층적 라우팅 타일**과 거의 같은 그림이에요. 셀 = 타일, 상위 층 요약 간선 = 큰 타일의 고속도로. (→ 8번)

**실시간 교통 반영 비교**

| | CH | CRP / MLD |
|---|---|---|
| 교통으로 비용이 바뀌면 | 순서·지름길 재계산 (무거움) | **②단계만** 다시 (몇 초, 셀별 병렬) |
| 질의 속도 | 매우 빠름 | 빠름 (CH보다는 조금 느림) |
| 맞는 용도 | 비용이 잘 안 바뀌는 대량 계산(거리 행렬) | **교통이 계속 바뀌는 내비게이션** |

오픈소스 **OSRM**도 CH와 **MLD(Multi-Level Dijkstra, CRP 계열)**를 둘 다 지원하는데, **기본으로 MLD를 권장**하고 CH는 아주 큰 거리 행렬 같은 특수한 경우에 쓰라고 해요. MLD는 `osrm-partition`(①) → `osrm-customize`(②) 순서로 준비해요.

> 💡 보충: 구글은 자사 경로 엔진의 알고리즘을 공개하지 않았어요. "구글 맵은 CH를 쓴다" 같은 말은 근거가 없어요. 공개된 건 ETA에 GNN을 쓴다는 것 정도예요. (→ 11번)

(출처: [Geisberger 외, "Contraction Hierarchies" (WEA 2008)](https://doi.org/10.1007/978-3-540-68552-4_24), [Microsoft Research: Customizable Route Planning](https://www.microsoft.com/en-us/research/publication/customizable-route-planning/), [Delling 외, "Customizable Route Planning" (SEA 2011)](https://doi.org/10.1007/978-3-642-20662-7_32), [OSRM 저장소](https://github.com/Project-OSRM/osrm-backend))

---

## 8. 계층적 라우팅 타일은 실제로 어떻게 나누고, 타일 경계와 계층 사이에서 경로는 어떻게 이어지나요?

3단계 타일(지역 도로·간선도로·고속도로)과 "필요한 타일만 불러온다"는 설명은 notes에 있어요. (→ [notes.md 「경로 안내 알고리즘을 위한 도로 데이터 처리」](notes.md#경로-안내-알고리즘을-위한-도로-데이터-처리-road-data-processing-for-navigation-algorithms), [「경로 안내 타일」](notes.md#경로-안내-타일-routing-tiles))

원서의 그림과 거의 같은 구조를 쓰는 오픈소스 경로 엔진 **Valhalla**를 예로 들어요.

**Valhalla의 3단계 타일 (공식 문서)**

| 레벨 | 타일 크기 | 담는 도로 | 원서 대응 |
|---|---|---|---|
| **0** | 4° × 4° | 고속도로: motorway, trunk, primary | 가장 큰 타일 (파랑) |
| **1** | 1° × 1° | 간선도로: secondary, tertiary | 중간 타일 (초록) |
| **2** | 0.25° × 0.25° | 지역 도로: unclassified, residential, service 등 | 가장 작은 타일 (노랑) |

- 타일은 **위·경도 격자**로 나눠요(지도 타일처럼 메르카토르가 아니라). 왼쪽 아래에서 시작해 서→동으로 번호를 매기고, 번호 = `행 × 열 개수 + 열`이에요. 레벨 2는 한 줄에 360 / 0.25 = **1,440칸**이에요.
- 그래서 위·경도만 알면 **계산으로 타일 번호가 나와요.** 원서의 "지오해시로 타일 찾기"와 같은 역할이에요. 문서 예시로 뉴욕 일대 경계 상자는 레벨 0 타일 1장, 레벨 1 타일 2장, 레벨 2 타일 6장에 걸쳐요.
- Valhalla는 노드·간선 ID(GraphId) 안에 **계층 레벨, 타일 번호, 타일 안 번호**를 함께 담아요. ID만 보고 어느 파일을 열지 알 수 있어요.

**경계와 계층은 어떻게 이어지나요? (일반 원리)**
- **타일 경계:** 경계를 넘는 간선은 다른 타일의 노드를 **ID로 참조**해요. 탐색이 그 간선에 닿으면 그때 옆 타일을 불러와요. notes 그림의 "인접 타일 참조"가 이거예요.
- **계층 사이:** 같은 교차로가 여러 레벨에 함께 있고(예: 고속도로 진입로), 그 점에서 레벨을 **오르내리는 연결**이 있어요. notes 보충의 "고속도로 진입로 같은 연결 간선"이에요.
- **탐색 방식:** 출발·도착 근처에서는 레벨 2를 쓰다가, 거리가 멀어지면 **아래 레벨 간선을 더 이상 펼치지 않고(가지치기)** 상위 레벨만 따라가요. notes의 최단 경로 그림(작은 타일 → 큰 타일 → 작은 타일)과 같아요.

**대가: 최적이 아닐 수 있어요**
- Valhalla 문서는 `disable_hierarchy_pruning` 옵션을 "**실제 최적 경로를 계산하려고** 계층을 끄는 것"이라고 설명하고, 성능을 많이 잡아먹어서 **거리 상한**을 둔다고 해요. 즉 계층 가지치기를 켠 기본값은 **아주 드물게 최적이 아닌 경로**를 낼 수 있다는 뜻이에요.
- 자전거·도보는 계층을 **기본으로 꺼요.** 이런 이동 수단은 고속도로를 못 쓰니 "멀면 고속도로로 올라간다"는 가정이 안 맞기 때문이에요.
- 원서가 내비게이션에 대해 "가장 빠를 필요는 없지만 정확해야 한다"고 한 것과 같은 트레이드오프예요. (→ [notes.md 「내비게이션 서비스」](notes.md#내비게이션-서비스-navigation-service))

(출처: [Valhalla: Tiles](https://valhalla.github.io/valhalla/concepts/tiles/), [Valhalla: Route API reference](https://valhalla.github.io/valhalla/api/route/api-reference/))

---

## 9. GPS 좌표가 흔들리는데 사용자가 어느 도로 위에 있는지 어떻게 알아내나요? (맵 매칭, HMM과 비터비)

notes에는 맵 매칭이 직접 나오지 않지만, 위치 갱신 데이터로 교통·도로 정보를 만드는 모든 소비자 서비스가 이 단계를 거쳐야 해요. (→ [notes.md 「위치 서비스 (Location service)」](notes.md#위치-서비스-location-service-1))

**맵 매칭(map matching)**은 흔들리는 GPS 점들을 **실제 도로 위 경로**로 바꾸는 작업이에요. 스마트폰 GPS는 도심 빌딩 사이에서 수~수십 미터씩 튀어요.

**가장 가까운 도로에 붙이면 안 되나요?** 평행한 도로, 고가도로와 그 아래 길, 교차로 근처에서 자주 틀려요. 점 하나만 보지 말고 **앞뒤 점과 이어지는지**를 같이 봐야 해요.

**HMM 방식 (Newson & Krumm, ACM SIGSPATIAL GIS 2009)**

| HMM 요소 | 맵 매칭에서 |
|---|---|
| **숨은 상태** | 각 시점에 차가 실제로 있는 **도로 구간 후보** |
| **관측** | GPS 좌표 |
| **측정(방출) 확률** | 후보 도로까지 거리가 가까울수록 높게 (가우시안) |
| **전이 확률** | 두 후보 사이 **도로망 위 이동 거리**가 두 GPS 점의 **직선 거리**와 비슷할수록 높게 |
| **비터비(Viterbi)** | 전체 점을 통틀어 확률이 가장 높은 후보 열을 동적 계획법으로 찾아요 |

전이 확률이 핵심이에요. 옆길로 "점프"하려면 도로망으로는 한참 돌아가야 하니 확률이 아주 낮아져요.

```python
import math

# 평행한 두 도로: 본선(y=0)과 옆길(y=30). 두 도로는 x=0, x=1000 에서만 이어져요.
ROADS = {"본선": 0.0, "옆길": 30.0}
CONNECT_X = (0.0, 1000.0)

# 본선을 따라 100m 간격으로 달린 차의 GPS 기록 (오차 섞임, 4번째 점이 크게 튐)
gps = [(100, 8), (200, 12), (300, 6), (400, 21), (500, 9), (600, 11)]

SIGMA = 10.0   # GPS 오차 표준편차(m)
BETA = 5.0     # 전이 확률의 민감도(m)

def emission(pt, road):          # 측정 확률: 도로까지 거리가 가까울수록 높음
    d = abs(pt[1] - ROADS[road])
    return -0.5 * (d / SIGMA) ** 2                     # log 확률 (상수항 생략)

def route_dist(p1, r1, p2, r2):  # 도로망 위에서 두 후보 지점 사이 이동 거리
    if r1 == r2:
        return abs(p2[0] - p1[0])
    via = min(abs(p1[0] - c) + abs(p2[0] - c) for c in CONNECT_X)
    return via + abs(ROADS[r1] - ROADS[r2])

def transition(p1, r1, p2, r2):  # 직선 거리와 도로 거리 차이가 작을수록 높음
    straight = math.dist(p1, p2)
    return -abs(route_dist(p1, r1, p2, r2) - straight) / BETA

def viterbi(points):
    roads = list(ROADS)
    score = {r: emission(points[0], r) for r in roads}
    back = []
    for prev, cur in zip(points, points[1:]):
        new, ptr = {}, {}
        for r in roads:
            best = max(roads, key=lambda q: score[q] + transition(prev, q, cur, r))
            new[r] = score[best] + transition(prev, best, cur, r) + emission(cur, r)
            ptr[r] = best
        score, back = new, back + [ptr]
    last = max(score, key=score.get)
    path = [last]
    for ptr in reversed(back):
        path.append(ptr[path[-1]])
    return path[::-1]

nearest = [min(ROADS, key=lambda r: abs(p[1] - ROADS[r])) for p in gps]
print("가장 가까운 도로:", nearest)
print("HMM + 비터비   :", viterbi(gps))
```

실행 결과:
```
가장 가까운 도로: ['본선', '본선', '본선', '옆길', '본선', '본선']
HMM + 비터비   : ['본선', '본선', '본선', '본선', '본선', '본선']
```

**읽는 법:** 4번째 점은 옆길(9m 거리)이 본선(21m)보다 가깝지만, 옆길로 갔다 돌아오려면 도로망으로 수백 미터를 돌아야 해요. 비터비는 앞뒤 흐름을 보고 **계속 본선**이라고 판단해요.

**실무에서 더 하는 것**
- 논문은 실제 차량 GPS로 검증하고, **샘플링 간격이 길어지거나 잡음이 커질 때** 정확도가 어떻게 떨어지는지도 실험했어요. 위치를 드물게 보낼수록(→ 13번) 맵 매칭은 어려워져요.
- 후보는 GPS 점 반경 안의 도로만 골라요. 이때 **공간 색인**(16장의 지오해시·쿼드트리)이 필요해요. (→ [16장 notes 「쿼드트리」](../Ch16/notes.md#방안-4-쿼드트리-quadtree))
- 오픈소스 예로 Valhalla의 맵 매칭 모듈 **Meili**는 문서에서 이 마이크로소프트 논문을 기법의 출처로 소개하고, **비터비로 확률이 가장 높은 매칭**을 찾는다고 해요.

(출처: [Newson & Krumm, "Hidden Markov Map Matching Through Noise and Sparseness"](https://www.microsoft.com/en-us/research/publication/hidden-markov-map-matching-noise-sparseness/), [Valhalla: Meili 구조](https://valhalla.github.io/valhalla/contributing/architecture/meili/))

---

## 10. 사용자 위치 데이터로 실시간 교통 정보를 어떻게 만드나요? 가짜 데이터에는 어떻게 대비하나요?

위치 갱신이 카프카를 거쳐 교통 갱신 서비스로 간다는 구조는 notes에 있어요. (→ [notes.md 「위치 서비스 (Location service)」](notes.md#위치-서비스-location-service-1))

**구글이 공개한 내용 (2020년 Google 블로그)**
- 실시간 교통은 구글 맵으로 이동 중인 사람들의 **집계된(aggregate) 위치 데이터**로 파악해요.
- 하지만 실시간 데이터만으로는 10분, 20분, 50분 뒤 상황을 알 수 없어서 **과거 교통 패턴**을 함께 써요. 예: 북캘리포니아 280번 고속도로는 오전 6~7시 평균 시속 65마일, 늦은 오후에는 15~20마일.
- 지자체의 **공식 데이터**(제한 속도, 통행료, 공사·통제)와 운전자의 **사고·통제 신고**도 반영해요.
- 코로나 봉쇄 초기 세계 교통량이 최대 50% 줄자, 최근 2~4주 데이터에 **더 큰 가중치**를 주도록 모델을 바꿨다고 해요.

**파이프라인으로 그리면**

```
위치 갱신(카프카) → 맵 매칭(9번) → 구간별 통과 속도 계산
→ 시간 창(예: 최근 몇 분) 안에서 구간별 집계 → 이상치 제거 → 교통 DB
→ 라우팅 비용 갱신(7번의 CRP 맞춤화) · ETA 입력(11번) · 지도 교통 레이어
```

- 차 한 대의 속도는 신호 대기·주차·정차로 크게 흔들려요. 그래서 **여러 대를 모아서** 구간 속도를 정해요. 표본이 적은 구간은 과거 패턴에 더 기대요.
- 지금은 집계 시간 창, 최소 표본 수 같은 값을 구글이 공개하지 않았어요. 위 파이프라인은 일반적인 구조예요.

**가짜 데이터 사례: 휴대폰 99대 수레 (2020년 2월)**
- 베를린의 예술가 Simon Weckert가 구글 맵을 켠 중고 스마트폰 **99대**를 손수레에 싣고 텅 빈 거리를 천천히 걸었어요. 구글 맵에는 그 길이 **빨간색(정체)**으로 표시됐고, 다른 운전자들이 우회 안내를 받았다고 보도됐어요.
- 보도에 따르면 수레가 **멈춰 있으면** 정체로 표시되지 않았고, 실제 차가 정상 속도로 지나가면 정상으로 돌아왔어요.

**이 사례가 주는 설계 교훈**

| 방어 | 내용 |
|---|---|
| **표본 다양성** | 같은 위치·같은 속도로 **똑같이 움직이는 기기 묶음**은 독립된 차량 99대로 보지 않아요 |
| **이동 수단 판별** | 걷는 속도·패턴이면 차량 교통 계산에서 빼요. notes 행 예시의 `user_mode`/`driving_mode` 같은 필드가 여기에 쓰여요 |
| **다른 신호와 교차 확인** | 과거 패턴, 도로 센서, 사용자 신고와 크게 어긋나면 가중치를 낮춰요 |
| **빠른 회복** | 실제 차량 데이터가 들어오면 바로 덮어쓰도록 시간 창을 짧게 유지해요 |

(출처: [Google 블로그: Google Maps 101: How AI helps predict traffic and determine routes (2020)](https://blog.google/products-and-platforms/products/maps/google-maps-101-how-ai-helps-predict-traffic-and-determine-routes/), [Simon Weckert: Google Maps Hacks](http://www.simonweckert.com/googlemapshacks.html), [9to5Google 보도 (2020-02-04)](https://9to5google.com/2020/02/04/google-maps-hack-virtual-traffic-jam/))

---

## 11. 구글 맵의 ETA는 실제로 어떻게 예측하나요? DeepMind의 그래프 신경망(GNN)은 무엇을 바꿨나요?

ETA 서비스가 머신러닝으로 예측하고, 10~20분 뒤 교통까지 내다봐야 해서 어렵다는 점은 notes에 있어요. (→ [notes.md 「내비게이션 서비스」](notes.md#내비게이션-서비스-navigation-service-1))

**공개된 사실 (DeepMind 블로그, Google 블로그 2020년 9월 3일 / CIKM 2021 논문)**

| 항목 | 내용 |
|---|---|
| **출발점** | 구글 맵의 예측 ETA는 이미 **97% 이상의 이동에서 일관되게 정확**했어요. GNN은 나머지 부정확한 경우를 줄이는 게 목표였어요 |
| **슈퍼세그먼트 (Supersegment)** | 도로망을 **교통량을 많이 공유하는 인접 도로 구간 묶음**으로 나눠요. 각 묶음을 작은 그래프로 보고 GNN 하나가 처리해요 |
| **왜 GNN?** | 도로 구간 하나만 보면 안 되고, **앞뒤·옆 도로의 정체가 퍼지는 것**을 봐야 해요. 그래프 구조를 그대로 입력으로 받는 GNN이 잘 맞아요 |
| **성과** | 베를린, 자카르타, 상파울루, 시드니, 도쿄, 워싱턴 D.C. 등에서 실시간 ETA의 **부정확한 예측(오차가 큰 경우)이 최대 50% 줄었어요**. 정확도가 50% 올랐다는 뜻은 아니에요. 도시별로는 런던·코펜하겐 16%부터 타이중 51%까지 |
| **논문 수치** | CIKM 2021 논문 초록은 시드니 같은 도시에서 **부정적 ETA 결과를 40% 넘게** 줄였다고 해요 |
| **학습 안정화** | 학습률을 스스로 조절하는 **MetaGradients**, 여러 손실(전체 소요 시간 L1/L2, 노드별 Huber·음의 로그우도 등)을 섞은 손실 함수로 과적합과 불안정을 줄였어요 |

**원서 설계와 연결하면**
- 원서는 최단 경로 서비스가 **교통을 무시한 상위 k개 경로**를 주고, ETA 서비스가 각 경로의 시간을 예측한 뒤, 순위 결정 서비스가 고른다고 해요. (→ [notes.md 「내비게이션 서비스」](notes.md#내비게이션-서비스-navigation-service-1)) GNN은 이 **ETA 서비스 칸**에 들어가는 모델이에요.
- 입력은 **실시간 교통(10번) + 과거 패턴**이에요. 실시간만으로는 미래를 못 보고, 과거만으로는 오늘의 사고를 못 봐요.
- 경로 계획 서비스는 ETA를 **경로마다** 물어봐야 하니, 이 모델은 지연 시간이 짧아야 해요. 슈퍼세그먼트로 나누는 것도 그래프 전체가 아니라 **작은 그래프 여러 개**로 추론하기 위한 거예요.

> 💡 보충: "97%"는 구글이 밝힌 **정확한 ETA의 비율**이지, 오차 크기가 아니에요. 몇 분 이내를 "정확"으로 보는지 기준은 공개되지 않았어요.

(출처: [DeepMind 블로그: Traffic prediction with advanced Graph Neural Networks](https://deepmind.google/discover/blog/traffic-prediction-with-advanced-graph-neural-networks/), [Derrow-Pinion 외, "ETA Prediction with Graph Neural Networks in Google Maps" (arXiv 2108.11482)](https://arxiv.org/abs/2108.11482), [Google 블로그 (2020)](https://blog.google/products-and-platforms/products/maps/google-maps-101-how-ai-helps-predict-traffic-and-determine-routes/))

---

## 12. 경로 재탐색은 언제 일어나나요? 사고가 났을 때 영향받는 사용자는 어떻게 빨리 찾나요?

원서의 방법 1(사용자별 타일 전부 저장)과 방법 2(출발 타일 + 상위 타일), 그리고 방법 2가 1차 필터일 뿐이라는 검토는 notes에 있어요. (→ [notes.md 「개선: 적응형 ETA와 경로 재탐색」](notes.md#개선-적응형-eta와-경로-재탐색-improvement---adaptive-eta-and-rerouting))

**재탐색이 일어나는 경우는 세 가지예요**

| 계기 | 누가 감지하나요 | 예 |
|---|---|---|
| **① 경로 이탈 (off-route)** | 주로 **클라이언트** | 안내와 다른 출구로 빠짐. 맵 매칭(9번) 결과가 경로에서 일정 거리 이상 벗어나면 새 경로를 요청 |
| **② 경로 갱신 (refresh)** | 클라이언트가 **주기적으로** 요청 | 같은 경로의 교통·ETA만 새로 받아요 |
| **③ 더 빠른 경로 / 사고** | **서버**가 감지해서 밀어줌 | 앞쪽 구간에 사고·정체 발생. notes의 적응형 ETA가 이 경우예요 |

공개된 SDK 예: Mapbox 내비게이션 SDK(안드로이드)는 기기가 경로에서 벗어나면 **기본으로 자동 재탐색**하고, 현재 경로를 **기본 5분마다 갱신**하며, 대체 경로도 기본 5분 간격으로 찾아요. ①②는 클라이언트 주도로도 충분하고, ③만 서버 푸시(웹소켓)가 꼭 필요해요. (→ [notes.md 「전송 프로토콜」](notes.md#전송-프로토콜-delivery-protocols))

**영향받는 사용자를 빨리 찾는 방법: 역색인**

원서의 방법 1이 느린 건 **"사용자 → 타일 목록"** 방향으로만 저장해서예요. 사고가 나면 모든 사용자를 훑어야 해요. 방향을 뒤집으면 돼요.

| 저장 방식 | 사고 1건 처리 | 단점 |
|---|---|---|
| 방법 1: 사용자 → 타일 목록 | 길 안내 중인 **모든 사용자 훑기** O(n×m) | 느림 |
| 방법 2: 사용자 → 출발 타일 + 상위 타일 | 모든 사용자의 마지막 타일만 확인 O(n), **후보가 너무 많음** | 큰 타일이면 거의 다 걸림 |
| **역색인: 타일 → 사용자 집합** | **사고 타일의 집합만 조회** O(영향받는 사용자 수) | 사용자가 타일을 지날 때마다 색인에서 빼야 해요 |

- 역색인은 경로를 받을 때 사용자 ID를 **지나갈 타일마다** 등록해요. 이미 지난 타일에서는 빼요. 레디스의 집합(Set)을 타일 키로 쓰면 간단해요.
- 17장의 "지오해시 격자마다 pub/sub 채널을 두고 그 격자 사용자가 구독"하는 구조와 같은 발상이에요. 라우팅 타일을 채널로 보고, 사고를 그 채널에 발행하는 식이에요. (→ [17장 notes 「무작위 주변 사람」](../Ch17/notes.md#무작위-주변-사람-nearby-random-person))
- 찾은 후보는 **실제 남은 경로가 사고 지점을 지나는지** 확인하고, 지나면 새 경로와 ETA 차이를 계산해 **충분히 빠를 때만** 알려요. 몇십 초 차이로 계속 경로를 바꾸면 오히려 혼란스러워요.

> 💡 보충: 많은 사용자를 한꺼번에 같은 우회로로 보내면 **그 우회로가 막혀요.** 실시간 교통이 반영되면서 다시 재탐색이 일어나는 진동이 생길 수 있어요. 이 문제를 다루는 방법(대안을 나눠 배정 등)은 구글이 공개하지 않았어요.

(출처: [Mapbox Navigation SDK: Rerouting and refresh](https://docs.mapbox.com/android/navigation/guides/turn-by-turn-navigation/rerouting-and-refresh/))

---

## 13. 위치를 15초마다 묶어 보내면 무엇을 얻고 무엇을 잃나요? 카프카 토픽은 어떻게 나누나요?

15초 배치로 QPS가 300만에서 20만으로 줄고, 카산드라와 카프카를 쓴다는 점은 notes에 있어요. (→ [notes.md 「위치 서비스 (Location service)」](notes.md#위치-서비스-location-service), [「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation)) 17장은 친구 위치를 30초마다 보내는 비슷한 설계예요. (→ [17장 notes 「주기적 위치 갱신」](../Ch17/notes.md#주기적-위치-갱신-periodic-location-update))

**얻는 것과 잃는 것**

| 얻는 것 | 잃는 것 |
|---|---|
| **요청 수 1/15.** 연결·헤더·TLS 비용, 서버 요청 처리 부하가 줄어요 | **최대 15초 지연.** 교통 계산과 사고 감지가 그만큼 늦어요 |
| **배터리 절약.** 무선 모뎀을 자주 깨우지 않아요 | 마지막 배치 전송 전 앱이 죽으면 **최대 15초분 유실** |
| 같은 점 개수를 더 적은 요청에 담아 **압축 효율**도 좋아져요 | 서버가 보는 "현재 위치"가 낡을 수 있어요 |

- **배치는 요청 수만 줄이고 점 개수는 그대로**예요. 하루에 저장할 위치 점은 여전히 약 3,000억 개예요. (→ 16번)
- 운영체제도 같은 기능을 제공해요. 안드로이드 `LocationRequest.Builder.setMaxUpdateDelayMillis()`는 위치 갱신을 늦춰 **묶어서(batching)** 전달하게 하고, 이 값이 간격의 2배 이상이면 배치 결과를 줄 수 있다고 문서에 적혀 있어요. 기본값 0은 배치 안 함이에요. `setMinUpdateDistanceMeters()`로 **조금밖에 안 움직였으면 갱신을 건너뛰게** 할 수도 있어요.

**간격을 상황에 따라 바꾸기 (적응형 간격)**
- **길 안내 중**에는 경로 이탈 감지와 ETA를 위해 더 자주, **정지·백그라운드**에서는 드물게 보내요.
- 다만 경로 이탈 감지는 **단말 안에서** 매초 위치로 하고, 서버로는 묶어서 보내도 돼요. 감지와 전송을 분리하는 게 핵심이에요.

**카프카 토픽 설계**
- 카프카는 **같은 키의 이벤트를 같은 파티션**에 쓰고, 한 파티션 안에서는 **쓴 순서대로 읽는 것**을 보장해요.
- **키 = user_id**로 하면 한 사용자의 위치가 **시간 순서대로** 한 소비자에게 가요. 맵 매칭(9번)처럼 **연속된 점이 필요한** 소비자에게 꼭 필요해요. 카산드라의 파티션 키(user_id)와도 맞아요.
- 교통 집계처럼 **도로 구간 단위**로 모아야 하는 소비자는, 맵 매칭 후 **구간 ID(또는 타일)를 키**로 하는 두 번째 토픽에 다시 써요. 한 토픽이 모든 소비자에게 맞는 키를 가질 수는 없어요.
- 유입량은 평균 수백 MB/s, 최대 1GB/s 안팎이에요(16번 계산). 파티션 수는 소비자 처리량에 맞춰 넉넉히 잡아요. 나중에 늘리면 키→파티션 대응이 바뀌어 순서가 잠깐 섞일 수 있어요.

(출처: [Apache Kafka: Introduction](https://kafka.apache.org/intro), [Android: LocationRequest.Builder](https://developer.android.com/reference/android/location/LocationRequest.Builder))

---

## 14. 지오코딩과 역지오코딩은 실제로 어떻게 동작하나요? 레디스 키-값 저장만으로 충분한가요?

지오코딩·역지오코딩의 정의, 보간법, 구글 지오코딩 API 응답, 레디스 선택은 notes에 있어요. (→ [notes.md 「지오코딩」](notes.md#지오코딩-geocoding), [「지오코딩 데이터베이스」](notes.md#지오코딩-데이터베이스-geocoding-database))

**어려운 건 "키"를 만드는 일이에요.** 사용자는 같은 주소를 수십 가지로 입력해요. "1600 Amphitheatre Pkwy", "1600 amphitheatre parkway, mountain view", 오타, 약어, 다른 언어, 도로명/지번 주소…. 정확히 같은 문자열을 키로 찾는 키-값 조회만으로는 거의 안 맞아요.

**지오코딩 파이프라인 (일반 구조)**

| 단계 | 하는 일 | 예 |
|---|---|---|
| ① **파싱** | 입력을 번지·도로·도시·우편번호로 나눠요 | libpostal은 CRF 모델로 주소를 성분별로 나눠요 |
| ② **정규화** | 약어 펼치기, 대소문자·음역 통일 | "Pkwy" → "parkway". libpostal의 `expand_address` |
| ③ **후보 검색** | **전문 검색 색인**(역색인, 퍼지 매칭)에서 후보를 찾아요 | 도로명 + 도시로 후보 수십 개 |
| ④ **순위·위치 결정** | 정확도와 인기도로 고르고, 번지가 없으면 **보간** | 구글 응답의 `location_type` |

- libpostal은 OSM·OpenAddresses 등 **10억 건 넘는 주소**로 학습했고, 보류된 테스트 데이터에서 **전체 파싱 정확도 99.45%**(모든 토큰이 맞아야 정답)를 보고해요.
- 구글 응답의 `location_type`은 이 결과가 얼마나 정확한지 알려줘요: `ROOFTOP`(번지 수준) / `RANGE_INTERPOLATED`(두 정확한 지점 사이 **보간**, 보통 도로 위. 번지 좌표가 없을 때) / `GEOMETRIC_CENTER`(도로·지역의 중심) / `APPROXIMATE`.

**역지오코딩**은 반대로 **좌표 → 가장 가까운 주소**예요.
- **공간 색인**(지오해시·쿼드트리·R-트리)으로 반경 안의 건물·도로를 찾아요. 16장의 "주변 검색"과 같은 문제예요. (→ [16장 notes 「지오해시」](../Ch16/notes.md#방안-3-지오해시-geohash))
- 구글 문서도 "역지오코딩은 **추정**"이고 "일정 허용 범위 안에서 가장 가까운 주소 지정 가능한 위치"를 찾는다고 해요. 결과는 **여러 개**(번지 → 동네 → 도시 → 국가)로 오고, 보통 가장 정확한 주소가 앞에 와요.

**그래서 레디스만으로 충분한가요?**
- **정규화된 주소 → 좌표**, **자주 찾는 장소 → 좌표**의 **캐시**로는 딱 맞아요. 원서의 "읽기 많고 쓰기 드묾"이 이 부분이에요.
- 하지만 **원본 검색**은 전문 검색 엔진(예: Elasticsearch 계열)과 공간 색인이 필요해요. 오픈소스 지오코더 Nominatim(OSM)은 PostgreSQL/PostGIS 위에서 동작해요.
- 레디스도 `GEOADD`/`GEOSEARCH`로 반경 검색을 지원하니(16장), 역지오코딩의 **가벼운 버전**은 레디스로도 만들 수 있어요.

> 💡 보충: 주소 체계가 없는 지역을 위해 구글은 **Plus Codes**(Open Location Code)를 만들었어요. 위·경도를 짧은 문자열로 바꾸는 방식이라 지오해시와 비슷한 발상이고, notes의 지오코딩 응답 예시에 있는 `plus_code` 필드가 이거예요.

(출처: [libpostal](https://github.com/openvenues/libpostal), [Google: Reverse geocoding 요청](https://developers.google.com/maps/documentation/geocoding/requests-reverse-geocoding), [Nominatim 문서](https://nominatim.org/release-docs/latest/), [Google Plus Codes](https://maps.google.com/pluscodes/))

---

## 15. 오프라인 지도는 어떻게 동작하고, 온라인 설계와 무엇이 달라지나요?

notes의 설계는 모두 **서버에 물어보는** 구조예요. 지도 타일은 CDN에서, 경로는 내비게이션 서비스에서 받아요. (→ [notes.md 「개략적 설계」](notes.md#2단계-개략적-설계안-제시-및-동의-구하기-propose-high-level-design-and-get-buy-in)) 오프라인 지도는 이 중 일부를 **단말로 옮기는** 거예요.

**구글 맵 오프라인 지도 (구글 고객센터, 안드로이드 기준)**
- 지역을 미리 내려받으면 **운전 경로 안내**가 돼요. 단, **경로 전체가 내려받은 지역 안**에 있어야 해요.
- **대중교통·자전거·도보 경로는 안 돼요.** 운전 중에도 **교통 정보와 대체 경로는 없어요.**
- 오프라인 지도에는 **만료일**이 있어서 그 전에 갱신해야 해요. 만료가 15일 이내로 남고 Wi-Fi에 연결돼 있으면 자동으로 갱신을 시도해요. (만료 기간 자체는 공식 문서에 숫자로 나오지 않아요. 앱의 오프라인 지도 메뉴에 지역별로 표시돼요.)

**온라인 설계와 비교**

| 구성요소 | 온라인 (원서 설계) | 오프라인 |
|---|---|---|
| **지도 타일** | CDN에서 필요할 때 받기 | 지역의 타일을 **줌 범위째 미리** 받기. **벡터 타일**이 크기 면에서 유리해요(4번) |
| **경로 탐색** | 서버의 라우팅 타일 + 경로 엔진 | 지역의 **라우팅 타일을 받아 단말에서 실행**. 메모리·CPU가 작으니 계층 타일(8번)이 그대로 쓸모 있어요 |
| **지오코딩** | 서버 검색 | 지역의 장소·주소 색인을 함께 받아 단말에서 검색 |
| **교통·ETA** | 실시간 교통 + ML(10·11번) | **없음.** 저장된 기본 속도(제한 속도·과거 평균)로만 계산 |
| **위치 갱신** | 15초 배치 전송 | 단말에 쌓아 두거나 보내지 않음 |

**왜 만료가 있을까요?** 도로·상호가 바뀌어요. 오래된 라우팅 타일로 **이미 막힌 길을 안내**하면 notes의 비기능 요구사항 1번 "정확도"를 어겨요. 그래서 갱신을 강제하는 거예요. 갱신도 지역 전체를 다시 받기보다 **바뀐 타일만** 받으면 데이터를 아낄 수 있어요(타일 단위 저장의 장점).

(출처: [Google 지도 고객센터: Download areas & navigate offline](https://support.google.com/maps/answer/6291838?hl=en))

---

## 16. 이 장의 규모 추정을 다시 계산하면 어떤 숫자가 나오나요? 위치 저장량과 카프카 유입량은 얼마인가요?

원서의 저장소·QPS·CDN 추정 과정은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation), [「지도 표시 (Map rendering)」](notes.md#지도-표시-map-rendering-1)) 원서는 **위치 데이터 저장량**을 계산하지 않아서 여기서 채워요. 점 하나의 크기(50바이트)와 복제 계수(3)는 **가정**이에요.

```python
DAU = 1_000_000_000
MIN_PER_WEEK = 35
BATCH_SEC = 15
PEAK = 5
POINT_BYTES = 50          # user_id·timestamp·위경도·모드 + 저장 오버헤드 가정
REPLICAS = 3              # 카산드라 복제 계수 가정

def h(b):
    for u in ("B", "KB", "MB", "GB", "TB", "PB"):
        if b < 1000:
            return f"{b:,.1f}{u}"
        b /= 1000
    return f"{b:,.1f}EB"

minutes_per_day = DAU * MIN_PER_WEEK / 7
points_per_day = minutes_per_day * 60            # 매초 1개 기록
points_per_sec = points_per_day / 86400
req_per_sec = points_per_sec / BATCH_SEC         # 15초마다 묶어서 전송

print(f"하루 사용 시간      : {minutes_per_day:,.0f}분")
print(f"동시 사용자(평균)    : {minutes_per_day / (24*60):,.0f}명")
print(f"위치 점/초 (평균)    : {points_per_sec:,.0f}")
print(f"요청 QPS 평균/최대   : {req_per_sec:,.0f} / {req_per_sec*PEAK:,.0f}")
print(f"요청 하나당 점 개수  : {BATCH_SEC}")
print(f"유입 대역폭 평균/최대 : {h(points_per_sec*POINT_BYTES)}/s / {h(points_per_sec*POINT_BYTES*PEAK)}/s")
daily = points_per_day * POINT_BYTES
print(f"하루 저장량 (복제 전/후): {h(daily)} / {h(daily*REPLICAS)}")
print(f"1년 보관 시 (복제 후)  : {h(daily*REPLICAS*365)}")

# 원서의 CDN 추정 다시 계산: 분당 1.25MB
cdn_per_day = minutes_per_day * 1.25e6
print(f"CDN 하루 전송량       : {h(cdn_per_day)}  -> 평균 {h(cdn_per_day/86400)}/s")
print(f"POP 200곳일 때 POP당  : {h(cdn_per_day/86400/200)}/s")
```

실행 결과:
```
하루 사용 시간      : 5,000,000,000분
동시 사용자(평균)    : 3,472,222명
위치 점/초 (평균)    : 3,472,222
요청 QPS 평균/최대   : 231,481 / 1,157,407
요청 하나당 점 개수  : 15
유입 대역폭 평균/최대 : 173.6MB/s / 868.1MB/s
하루 저장량 (복제 전/후): 15.0TB / 45.0TB
1년 보관 시 (복제 후)  : 16.4PB
CDN 하루 전송량       : 6.2PB  -> 평균 72.3GB/s
POP 200곳일 때 POP당  : 361.7MB/s
```

**읽는 법**
- **동시 사용자 ≈ 초당 위치 점 수(약 347만)**예요. 사용 중인 사람이 매초 점 하나씩 만드니 당연해요. "10억 DAU"라도 동시에 쓰는 사람은 약 350만 명이라는 감각이 중요해요.
- QPS 평균 23만은 원서의 20만과 거의 같아요. 원서는 초당 약 347만 건을 **300만으로 반올림**한 뒤 15로 나눴어요.
- **위치 데이터는 하루 15TB, 복제하면 45TB, 1년이면 16PB**예요. 지도 타일(70~100PB)보다 작지만 **매년 계속 쌓여요.** 그래서 원본 점은 **보관 기간(TTL)**을 정하고, 오래된 데이터는 구간별 평균 속도 같은 **집계 결과만** 남기는 게 보통이에요. 시계열·TTL 데이터에 맞는 카산드라 컴팩션 전략(TWCS)은 6장 답변에 있어요. (→ [6장 답변 15번](../Ch6/answers.md#15-컴팩션은-왜-필요하고-어떤-전략이-있나요-삭제는-어떻게-처리하나요))
- **CDN 평균 72GB/s**: notes의 "62,500MB/s"는 원서가 **하루를 10만 초로 어림**해서 나온 값이에요(6.25PB / 10⁵초). 정확히 86,400초로 나누면 위 값이에요. 자릿수는 같으니 추정으로는 둘 다 괜찮아요.
- 카프카 유입은 평균 약 170MB/s, 최대 약 870MB/s예요. 소비자가 4종류(notes의 교통·개인화 ML·라우팅 타일·분석)면 **읽기 트래픽은 그 4배**예요.

---

## 17. 위치 데이터는 매우 민감한데, 프라이버시는 어떻게 지키나요?

notes는 위치 데이터를 교통·개인화·분석에 쓴다고만 해요. (→ [notes.md 「위치 서비스 (Location service)」](notes.md#위치-서비스-location-service-1)) 원서도 프라이버시는 다루지 않아요. 그런데 이 시스템은 **10억 명의 이동 기록**을 모으니 빼놓을 수 없는 주제예요.

**"익명화했으니 괜찮다"가 안 되는 이유**
- de Montjoye 외(Scientific Reports, 2013)는 약 150만 명의 15개월 이동 데이터를 분석해서, **시간·장소 점 4개만 알면 95%의 사람을 특정**할 수 있다고 보였어요. 해상도를 낮춰도(장소·시간을 뭉뚱그려도) 고유성은 **아주 천천히**(해상도의 약 1/10 제곱으로) 줄어요.
- 즉 user_id를 지워도 **이동 경로 자체가 지문**이에요. 집(밤에 머무는 곳)과 직장(낮에 머무는 곳)만으로도 대부분 사람을 알아낼 수 있어요.

**설계에 넣는 방어 장치**

| 장치 | 내용 | 이 장 설계의 어디에 |
|---|---|---|
| **목적별 분리** | 교통 계산에는 **누구인지가 필요 없어요.** 맵 매칭 후 구간 속도만 넘기고 사용자 ID는 떼요 | 카프카 두 번째 토픽(13번)을 **구간 키 + 익명**으로 |
| **집계와 최소 표본** | 표본이 너무 적은 구간·시간은 공개하지 않아요 (k-익명성 발상) | 교통 DB, 분석 DB |
| **잡음 추가 (차등 프라이버시)** | 통계에 수학적 잡음을 넣어 **한 사람의 포함 여부**를 알 수 없게 해요 | 분석·인기 장소 통계 |
| **짧은 보관 + 집계만 보관** | 원본 점은 TTL로 지우고 집계만 남겨요 | 카산드라 TTL(16번) |
| **단말 보관** | 개인 이동 기록은 서버가 아니라 **단말에** 둬요 | 개인화 ML 서비스 |
| **수집 최소화** | 길 안내 중이 아닐 때는 보내지 않거나 드물게 | 클라이언트 전송 정책(13번) |

**구글의 공개 사례**
- 구글 개인정보 문서는 익명화 기법으로 **일반화, k-익명성, l-다양성, 잡음 추가(차등 프라이버시)**를 소개해요.
- 2023년 12월, 구글은 **타임라인(위치 기록)을 단말에 저장**하도록 바꾸겠다고 발표했어요. 위치 기록은 원래 기본으로 꺼져 있고, 처음 켤 때 **자동 삭제 기본값을 18개월에서 3개월로** 줄였고, 클라우드 백업은 **구글도 읽을 수 없게 자동 암호화**한다고 했어요. 대가로 컴퓨터 웹에서는 타임라인을 볼 수 없게 됐어요.
- 이건 표의 "단말 보관"을 실제로 적용한 예예요. 개인 기록은 단말에, 교통처럼 **집계가 필요한 용도**만 서버로 보내는 방향이에요.

(출처: [de Montjoye 외, "Unique in the Crowd" (Scientific Reports, 2013)](https://link.springer.com/article/10.1038/srep01376), [Google 블로그: Updates to Location History and new controls coming soon to Maps (2023)](https://blog.google/products-and-platforms/products/maps/updates-to-location-history-and-new-controls-coming-soon-to-maps/), [Google 지도 고객센터: Timeline on your device](https://support.google.com/maps/answer/14169818), [Google 개인정보처리방침: 익명화 기술](https://policies.google.com/technologies/anonymization?hl=en))
