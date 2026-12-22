# Chapter 16 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 읽기 확장과 캐시: [1장 답변 2번](../Ch1/answers.md#2-부-데이터베이스-서버로-읽기를-분산하는-건-어떻게-이루어지나요), [5번](../Ch1/answers.md#5-캐시-전략에-대한-내용) · 샤딩: [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은)

---

## 1. 지오해시는 실제로 어떻게 계산하나요? 비트 교차와 base32 문자열을 코드로 확인할 수 있나요?

"경도·위도 비트를 번갈아 붙이고 base32로 바꾼다"는 원리와 1·2단계 분할 그림은 notes에 있어요. (→ [notes.md 「방안 3: 지오해시」](notes.md#방안-3-지오해시-geohash))

여기서는 **직접 계산해 봐요.** 규칙은 세 가지예요.

| 규칙 | 내용 |
|---|---|
| **이분 탐색** | 범위를 반으로 나눠 값이 위쪽 절반이면 `1`, 아래쪽이면 `0`. 경도는 −180~180, 위도는 −90~90에서 시작해요 |
| **교차 순서** | **경도 비트가 먼저**, 그다음 위도, 다시 경도… 순서로 번갈아 붙여요 |
| **base32** | 5비트씩 끊어 `0123456789bcdefghjkmnpqrstuvwxyz`의 한 글자로 바꿔요. 헷갈리기 쉬운 `a`, `i`, `l`, `o`는 빠져 있어요 |

지오해시는 2008년 Gustavo Niemeyer가 만들어 퍼블릭 도메인으로 공개했어요. 비트를 번갈아 섞는 방식이라 **Z-순서 곡선(Z-order curve)**과 같은 구조예요. (→ 10번)

```python
BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"   # a, i, l, o 제외

def encode(lat, lon, length=6):
    lat_rng, lon_rng = [-90.0, 90.0], [-180.0, 180.0]
    bits, even = [], True                  # 첫 비트는 경도
    while len(bits) < length * 5:
        rng, val = (lon_rng, lon) if even else (lat_rng, lat)
        mid = (rng[0] + rng[1]) / 2
        if val >= mid:
            bits.append(1); rng[0] = mid   # 오른쪽(동쪽)/위쪽(북쪽) 절반
        else:
            bits.append(0); rng[1] = mid
        even = not even
    chars = [BASE32[int("".join(map(str, bits[i:i+5])), 2)]
             for i in range(0, len(bits), 5)]
    return "".join(chars), "".join(map(str, bits))

def decode_box(gh):
    lat_rng, lon_rng, even = [-90.0, 90.0], [-180.0, 180.0], True
    for c in gh:
        n = BASE32.index(c)
        for shift in range(4, -1, -1):
            rng = lon_rng if even else lat_rng
            mid = (rng[0] + rng[1]) / 2
            if (n >> shift) & 1: rng[0] = mid
            else:                rng[1] = mid
            even = not even
    return lat_rng, lon_rng

gh, bits = encode(37.776720, -122.416730, 6)   # notes 검색 예시 좌표
print("geohash :", gh)
print("bits    :", " ".join(bits[i:i+5] for i in range(0, 30, 5)))
print("1단계 2비트(경도,위도):", bits[:2])
lat_r, lon_r = decode_box(gh)
print("격자 위도 범위:", [round(x, 5) for x in lat_r])
print("격자 경도 범위:", [round(x, 5) for x in lon_r])
print("길이별 :", [encode(37.776720, -122.416730, n)[0] for n in (4, 5, 6, 8, 12)])
```

실행 결과:
```
geohash : 9q8yym
bits    : 01001 10110 01000 11110 11110 10011
1단계 2비트(경도,위도): 01
격자 위도 범위: [37.77649, 37.78198]
격자 경도 범위: [-122.42065, -122.40967]
길이별 : ['9q8y', '9q8yy', '9q8yym', '9q8yym4c', '9q8yym4c77n0']
```

**읽는 법**
- 첫 두 비트 `01`은 "경도는 서쪽 절반(0), 위도는 북쪽 절반(1)"이에요. notes 그림에서 **왼쪽 위 사분면이 `01`**인 것과 같아요.
- 길이를 늘려도 **앞부분은 그대로**고 뒤에 글자만 붙어요. 지오해시가 계층 구조인 이유예요. 그래서 "길이 6 격자 `9q8yym`에 속한 사업장"은 길이 8 지오해시를 저장해 둔 색인에서 `LIKE '9q8yym%'` 같은 **접두어 범위 검색**으로도 찾을 수 있어요.
- 디코딩하면 점이 아니라 **사각형**이 나와요. 지오해시는 "이 격자 안 어딘가"라는 뜻이에요.

(출처: [Wikipedia: Geohash](https://en.wikipedia.org/wiki/Geohash))

---

## 2. 지오해시 길이별 격자 크기는 어떻게 나오나요? 위도가 높아지면 격자 모양이 어떻게 바뀌나요?

notes에는 길이 4~6의 격자 크기(39.1km × 19.5km, 4.9km × 4.9km, 1.2km × 609.4m)가 있어요. (→ [notes.md 「방안 3: 지오해시」](notes.md#방안-3-지오해시-geohash))

**계산 방법**
- 길이 n이면 비트가 5n개예요. 경도부터 번갈아 붙이니 **경도 비트 = ⌈5n/2⌉, 위도 비트 = ⌊5n/2⌋**예요.
- 격자 폭(도) = 360 ÷ 2^(경도 비트), 높이(도) = 180 ÷ 2^(위도 비트)
- 길이가 **홀수**면 경도 비트가 하나 더 많아서 가로세로 각도가 같고(정사각형에 가까움), **짝수**면 경도 폭이 위도 폭의 2배예요.
- 도를 km로 바꿀 때 **위도 1도는 어디서나 약 111.2km**지만, **경도 1도는 111.2km × cos(위도)**로 줄어요.

```python
import math

R = 6371.0088                      # 지구 평균 반지름(km)
KM_PER_DEG = math.pi * R / 180     # 위도 1도 ≈ 111.2km

def cell_deg(length):
    bits = length * 5
    lon_bits = (bits + 1) // 2     # 경도가 먼저 → 홀수 비트면 경도가 1비트 더
    lat_bits = bits // 2
    return 180 / 2**lat_bits, 360 / 2**lon_bits

print("길이  위도폭(°)    경도폭(°)    세로(km)  가로@적도  가로@37.5°  가로@60°")
for n in range(1, 10):
    dlat, dlon = cell_deg(n)
    h = dlat * KM_PER_DEG
    w = lambda lat: dlon * KM_PER_DEG * math.cos(math.radians(lat))
    print(f"{n:>3}  {dlat:<11.6g}  {dlon:<11.6g}  {h:>8.3f}  {w(0):>9.3f}  {w(37.5):>10.3f}  {w(60):>8.3f}")
```

실행 결과:
```
길이  위도폭(°)    경도폭(°)    세로(km)  가로@적도  가로@37.5°  가로@60°
  1  45           45           5003.779   5003.779    3969.764  2501.889
  2  5.625        11.25         625.472   1250.945     992.441   625.472
  3  1.40625      1.40625       156.368    156.368     124.055    78.184
  4  0.175781     0.351562       19.546     39.092      31.014    19.546
  5  0.0439453    0.0439453       4.887      4.887       3.877     2.443
  6  0.00549316   0.0109863       0.611      1.222       0.969     0.611
  7  0.00137329   0.00137329      0.153      0.153       0.121     0.076
  8  0.000171661  0.000343323     0.019      0.038       0.030     0.019
  9  4.29153e-05  4.29153e-05     0.005      0.005       0.004     0.002
```

**읽는 법**
- 적도 기준 길이 4·5·6 값이 notes(원서·Elasticsearch 표)와 같아요. **그 표는 적도에서의 최대 크기**예요.
- 서울(위도 약 37.5°)에서 길이 6 격자는 약 **0.97km × 0.61km**, 위도 60°(오슬로·헬싱키 부근)에서는 **0.61km × 0.61km**로 가로가 줄어요.
- 같은 길이여도 **위도에 따라 격자 넓이가 달라요.** 그래서 반경 → 길이 표를 위도와 상관없이 쓰면 고위도에서 문제가 생겨요. (→ 4번)

(출처: [Elastic: Geohash grid aggregation 「Cell dimensions at the equator」](https://www.elastic.co/docs/reference/aggregations/search-aggregations-bucket-geohashgrid-aggregation), [Wikipedia: Earth radius (IUGG 평균 반지름 6371.0088km)](https://en.wikipedia.org/wiki/Earth_radius))

---

## 3. 이웃 8개 지오해시는 어떻게 계산하나요? "상수 시간"이라는 말은 무슨 뜻인가요?

"내 격자 + 이웃 8개를 조회하고, 이웃은 상수 시간에 계산할 수 있다"는 내용은 notes에 있어요. (→ [notes.md 「방안 3: 지오해시」의 경계 문제](notes.md#방안-3-지오해시-geohash))

**가장 쉬운 방법: 중심점을 한 칸 옮겨서 다시 인코딩**
1. 지오해시를 디코딩해 격자 사각형(남·북·서·동 경계)을 구해요.
2. 중심점을 격자 높이·폭만큼 위아래·좌우로 옮긴 8개 점을 만들어요.
3. 각 점을 **같은 길이**로 다시 인코딩해요. 경도가 ±180°를 넘으면 반대편으로 감고, 극을 넘으면 이웃이 없어요.

```python
BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"

def encode(lat, lon, length):
    lat_rng, lon_rng, even, bits = [-90.0, 90.0], [-180.0, 180.0], True, 0
    for _ in range(length * 5):
        rng, val = (lon_rng, lon) if even else (lat_rng, lat)
        mid = (rng[0] + rng[1]) / 2
        bits <<= 1
        if val >= mid: bits |= 1; rng[0] = mid
        else:          rng[1] = mid
        even = not even
    return "".join(BASE32[(bits >> (5 * i)) & 31] for i in reversed(range(length)))

def decode_box(gh):
    lat_rng, lon_rng, even = [-90.0, 90.0], [-180.0, 180.0], True
    for c in gh:
        n = BASE32.index(c)
        for s in range(4, -1, -1):
            rng = lon_rng if even else lat_rng
            mid = (rng[0] + rng[1]) / 2
            if (n >> s) & 1: rng[0] = mid
            else:            rng[1] = mid
            even = not even
    return lat_rng, lon_rng

def neighbors(gh):
    """중심점을 격자 한 칸만큼 옮겨 다시 인코딩. 길이와 무관하게 9번 계산 → O(1)"""
    (s, n), (w, e) = decode_box(gh)
    clat, clon, dlat, dlon = (s + n) / 2, (w + e) / 2, n - s, e - w
    grid = []
    for dy in (1, 0, -1):                       # 북 → 남
        row = []
        for dx in (-1, 0, 1):                   # 서 → 동
            lat = clat + dy * dlat
            lon = (clon + dx * dlon + 180) % 360 - 180   # 경도 ±180° 넘어가면 반대편으로
            row.append(encode(lat, lon, len(gh)) if -90 < lat < 90 else "(극 너머)")
        grid.append(row)
    return grid

for gh in ("9q8zn9", "s00000", "8"):
    print(f"[{gh}]")
    for row in neighbors(gh):
        print("  ", "  ".join(f"{c:>9}" for c in row))
```

실행 결과:
```
[9q8zn9]
      9q8zn6     9q8znd     9q8znf
      9q8zn3     9q8zn9     9q8znc
      9q8zn2     9q8zn8     9q8znb
[s00000]
      ebpbpc     s00001     s00003
      ebpbpb     s00000     s00002
      7zzzzz     kpbpbp     kpbpbr
[8]
           z          b          c
           x          8          9
           r          2          3
```

**읽는 법**
- `9q8zn9`의 결과가 notes의 경계 문제 그림(6·d·f / 3·9·c / 2·8·b)과 **똑같아요.**
- `s00000`은 적도와 본초 자오선이 만나는 곳 바로 북동쪽 격자예요. 바로 옆 칸인데 `ebpbpb`, `7zzzzz`, `kpbpbp`처럼 **접두어가 하나도 안 겹쳐요.** notes의 "경계 문제 1"을 숫자로 본 거예요.
- `8`(경도 −180~−135)의 서쪽 이웃은 날짜 변경선을 넘어 `x`(경도 135~180)예요. 경도를 감아 주지 않으면 이 이웃을 놓쳐요. (→ 6번)

**"상수 시간"의 뜻**
- 사업장 수와 상관없이 **항상 8개만 계산**해요. 계산량은 지오해시 길이(최대 12)에 비례하는데, 길이에 상한이 있으니 사실상 상수예요.
- 디코딩·재인코딩 대신 **비트 연산**으로 할 수도 있어요. 경도 비트와 위도 비트를 따로 떼어 내 각각 ±1 한 뒤 다시 섞으면 돼요. 글자 단위 조회 표(lookup table)로 마지막 글자만 바꾸고, 격자 경계를 넘을 때만 앞 글자로 올라가는 구현도 흔해요.

(출처: [Wikipedia: Geohash](https://en.wikipedia.org/wiki/Geohash))

---

## 4. 내 격자와 이웃 8개만 조회하면 검색 반경이 항상 다 덮이나요? 반경별 지오해시 길이 표는 믿어도 되나요?

반경별 길이 표(0.5km → 6, 1~2km → 5, 5~20km → 4)는 notes에 있어요. (→ [notes.md 「방안 3: 지오해시」](notes.md#방안-3-지오해시-geohash))

**결론: 대부분 덮이지만 항상은 아니에요.**

**왜 그런가요?** 사용자가 내 격자 **가장자리에 딱 붙어** 있으면, 3×3 블록이 그 방향으로 보장하는 거리는 **이웃 한 칸의 폭**뿐이에요. 그래서 반경이 다 덮이려면 다음이 필요해요.

> 반경 ≤ min(격자 세로, 격자 가로) — 가로는 위도에 따라 cos(위도)만큼 줄어요

```python
import math

KM_PER_DEG = math.pi * 6371.0088 / 180

def cell_km(length, lat):
    bits = length * 5
    dlat, dlon = 180 / 2**(bits // 2), 360 / 2**((bits + 1) // 2)
    return dlat * KM_PER_DEG, dlon * KM_PER_DEG * math.cos(math.radians(lat))

# 원서 표: 반경 → 지오해시 길이
table = {0.5: 6, 1: 5, 2: 5, 5: 4, 20: 4}

print("반경    길이  보장거리@0°  @37.5°  @60°  @70°   (보장거리 = min(세로, 가로) km)")
for radius, length in table.items():
    row = []
    for lat in (0, 37.5, 60, 70):
        h, w = cell_km(length, lat)
        g = min(h, w)
        row.append(f"{g:6.2f}{'' if g >= radius else 'X'}")
    print(f"{radius:>4}km  {length:>3}   " + "  ".join(row))
```

실행 결과:
```
반경    길이  보장거리@0°  @37.5°  @60°  @70°   (보장거리 = min(세로, 가로) km)
 0.5km    6     0.61    0.61    0.61    0.42X
   1km    5     4.89    3.88    2.44    1.67
   2km    5     4.89    3.88    2.44    1.67X
   5km    4    19.55   19.55   19.55   13.37
  20km    4    19.55X   19.55X   19.55X   13.37X
```

(`X` = 반경보다 보장거리가 짧아서 빠지는 사업장이 생길 수 있음. 셀 하나 안에서도 위도에 따라 가로 길이가 조금씩 달라서 대략적인 값이에요.)

**읽는 법**
- **20km → 길이 4**는 적도에서도 부족해요. 길이 4 격자의 세로가 19.55km라서, 남북 경계에 붙은 사용자는 19.55~20km 사이의 사업장을 놓칠 수 있어요. 차이는 작지만 "반경을 다 덮는다"는 보장은 깨져요.
- **위도 70°**(노르웨이 북부 등)에서는 0.5km·2km도 부족해요. 경도 폭이 cos(70°) ≈ 0.34배로 줄기 때문이에요.

**실제 구현은 어떻게 하나요? Redis 사례**

Redis의 `GEOSEARCH`도 지오해시 "1+8 영역"을 써요. 소스 코드를 보면 이 문제를 직접 처리해요.
- 반경으로 비트 정밀도(step)를 추정한 뒤, **위도 66° 넘으면 한 단계, 80° 넘으면 한 단계 더** 낮춰서 격자를 키워요.
- 그다음 **북·남·동·서 이웃 격자가 검색 영역의 바운딩 박스를 실제로 덮는지 확인**하고, 못 덮으면 한 단계 더 낮춰요.
- 반대로 검색 영역과 상관없는 이웃 칸은 **조회 목록에서 빼요.**

즉 고정된 표 대신 **"덮였는지 확인하고, 안 되면 격자를 키운다"**가 안전한 방법이에요. 면접에서는 원서 표를 쓰되 "고위도와 경계에서는 길이를 한 단계 줄여야 한다"고 덧붙이면 좋아요.

**덮어도 끝이 아니에요: 거리 필터는 필수**
- 3×3 블록은 원보다 훨씬 커요. 적도에서 길이 6 블록은 약 3.67km × 1.83km ≈ 6.7km²인데, 반경 0.5km 원은 약 0.785km²예요. 사업장이 고르게 퍼져 있다면 **후보의 약 88%는 반경 밖**이에요.
- 그래서 후보를 모은 뒤 **하버사인 거리로 반경 밖을 버리고** 정렬해요. notes 검색 단계 6의 "거리순 정렬" 앞에 이 필터가 들어가야 해요. (→ 5번)

(출처: [Redis 소스 geohash_helper.c](https://github.com/redis/redis/blob/unstable/src/geohash_helper.c), [Redis: GEOADD 「How it works」](https://redis.io/docs/latest/commands/geoadd/))

---

## 5. 하버사인 공식은 무엇이고, 평면 근사와는 얼마나 차이 나나요?

notes에는 "사각형으로 후보를 거른 뒤 하버사인 공식으로 한 번 더 거른다"는 검토 내용이 있어요. (→ [notes.md 「방안 1: 2차원 검색」](notes.md#방안-1-2차원-검색-two-dimensional-search-단순한-방법))

**하버사인(Haversine) 공식:** 지구를 구로 보고 두 점 사이의 **대원 거리(great-circle distance)**를 구해요.

> a = sin²(Δφ/2) + cos φ₁ · cos φ₂ · sin²(Δλ/2), 거리 = 2R · asin(√a) (φ = 위도, λ = 경도, 라디안)

| 방법 | 계산 | 정확도 | 쓰는 곳 |
|---|---|---|---|
| **하버사인** | 삼각함수 여러 번 | 구 모델 오차. 보통 0.3% 이하, 최악 약 0.55% | Redis GEO, 대부분의 근접 검색 |
| **평면 근사 (equirectangular)** | 경도 차이에 cos(평균 위도)를 곱하고 피타고라스 | 짧은 거리에서는 하버사인과 거의 같아요 | 수 km 이내 후보 정렬처럼 속도가 중요할 때 |
| **타원체 공식 (Vincenty 등)** | 반복 계산 | mm 수준 | 측량, 정밀 항법 |
| **도 단위 그대로 피타고라스** | 위도·경도 차이를 그냥 평면 좌표로 | **틀려요.** 경도 방향이 부풀려져요 | 쓰면 안 돼요 |

```python
import math

R = 6371.0088  # km

def haversine(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dphi, dlmb = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dphi / 2)**2 + math.cos(p1) * math.cos(p2) * math.sin(dlmb / 2)**2
    return 2 * R * math.asin(math.sqrt(a))

def equirect(lat1, lon1, lat2, lon2):
    """평면 근사: 경도 차이에 cos(평균 위도)를 곱해 피타고라스"""
    x = math.radians(lon2 - lon1) * math.cos(math.radians((lat1 + lat2) / 2))
    y = math.radians(lat2 - lat1)
    return R * math.hypot(x, y)

def naive_deg(lat1, lon1, lat2, lon2):
    """흔한 실수: 위도·경도를 그냥 평면 좌표로 보고 1도=111.2km"""
    return math.hypot(lat2 - lat1, lon2 - lon1) * math.pi * R / 180

me = (37.776720, -122.416730)
cases = {
    "북쪽 400m":    (37.780320, -122.416730),
    "동쪽 400m":    (37.776720, -122.412180),
    "서울-부산":     ((37.5665, 126.9780), (35.1796, 129.0756)),
    "위도60° 동서 1°": ((60.0, 10.0), (60.0, 11.0)),
}
print(f"{'구간':<14}{'하버사인':>10}{'평면근사':>10}{'도 단위 그대로':>14}")
for name, v in cases.items():
    a, b = (me, v) if isinstance(v[0], float) else v
    print(f"{name:<14}{haversine(*a, *b):>9.3f}km{equirect(*a, *b):>9.3f}km{naive_deg(*a, *b):>12.3f}km")
```

실행 결과:
```
구간                  하버사인      평면근사      도 단위 그대로
북쪽 400m           0.400km    0.400km       0.400km
동쪽 400m           0.400km    0.400km       0.506km
서울-부산           325.112km  325.134km     353.335km
위도60° 동서 1°      55.597km   55.598km     111.195km
```

**읽는 법**
- 근접 검색 범위(수백 m~수십 km)에서는 **평면 근사와 하버사인이 사실상 같아요.** 수백 개 후보를 정렬하는 데는 평면 근사로도 충분해요.
- **도 단위 그대로** 계산하면 동서 방향 거리가 1/cos(위도)배로 부풀어요. 샌프란시스코(37.8°)에서 26%, 위도 60°에서는 2배예요. notes의 2차원 검색 SQL이 반경을 도 단위에 바로 더한 것도 같은 실수예요.
- 지구 반지름 값은 시스템마다 조금씩 달라요. Redis는 6,372,797.56m, MySQL `ST_Distance_Sphere`의 기본값은 6,370,986m예요. 그래서 같은 두 점이라도 시스템마다 결과가 0.1% 정도 차이 날 수 있어요.

(출처: [Movable Type Scripts: Calculate distance, bearing and more between Latitude/Longitude points](https://www.movable-type.co.uk/scripts/latlong.html), [Redis 소스 geohash_helper.c](https://github.com/redis/redis/blob/unstable/src/geohash_helper.c), [MySQL: Spatial Convenience Functions (ST_Distance_Sphere)](https://dev.mysql.com/doc/refman/8.4/en/spatial-convenience-functions.html))

---

## 6. 반경을 덮는 위경도 사각형(바운딩 박스)은 어떻게 정확히 구하나요? 극지방과 날짜 변경선 근처에서는 무엇이 달라지나요?

notes에는 "반경을 도 단위로 바꿔야 하고 경도 1도의 거리는 위도에 따라 다르다"까지 있어요. (→ [notes.md 「방안 1: 2차원 검색」](notes.md#방안-1-2차원-검색-two-dimensional-search-단순한-방법))

**정확한 계산 (Matuschek의 방법)**
- 각거리 r = 반경 ÷ 지구 반지름 (라디안)
- **위도 범위:** 위도 ± r. 자오선은 대원이라 그대로 더하면 돼요.
- **경도 범위:** 경도 ± asin(sin r ÷ cos 위도)
  - 흔히 쓰는 "경도 ± r ÷ cos 위도"는 **위도선(소원)을 따라 움직인 거리**라서 틀려요. 원의 가장 동쪽 점은 같은 위도에 있지 않고 극 쪽으로 조금 치우쳐 있어서, 이 식은 고위도·큰 반경에서 사각형을 실제보다 좁게 잡아요.
- **극 포함:** 위도 + r이 90°를 넘으면(또는 위도 − r이 −90°보다 작으면) 원이 극을 덮어요. 이때는 **경도 전체(−180~180)**를 봐야 해요.
- **날짜 변경선:** 경도 범위가 ±180°를 넘으면 사각형을 **두 개로 쪼개서** 각각 검색해요.

```python
import math

R = 6371.0088  # km

def bounding_boxes(lat, lon, radius_km):
    """반경 원을 덮는 위경도 사각형 목록. 날짜변경선을 넘으면 2개로 쪼갬"""
    d = radius_km / R                         # 각거리(라디안)
    phi, lmb = math.radians(lat), math.radians(lon)
    min_phi, max_phi = phi - d, phi + d
    if max_phi >= math.pi / 2 or min_phi <= -math.pi / 2:   # 극을 포함
        return [(math.degrees(max(min_phi, -math.pi/2)),
                 math.degrees(min(max_phi, math.pi/2)), -180.0, 180.0)]
    dlmb = math.asin(math.sin(d) / math.cos(phi))           # 경도 반폭
    w, e = math.degrees(lmb - dlmb), math.degrees(lmb + dlmb)
    s, n = math.degrees(min_phi), math.degrees(max_phi)
    if w < -180:  return [(s, n, w + 360, 180.0), (s, n, -180.0, e)]
    if e > 180:   return [(s, n, w, 180.0), (s, n, -180.0, e - 360)]
    return [(s, n, w, e)]

for name, (lat, lon) in {"샌프란시스코": (37.77672, -122.41673),
                         "피지 근처(경도 179.9°)": (-17.0, 179.9),
                         "북극점에서 22km": (89.8, 0.0),
                         "북극점에서 11km": (89.9, 0.0)}.items():
    print(name)
    for s, n, w, e in bounding_boxes(lat, lon, 20):
        print(f"   위도 {s:9.4f} ~ {n:8.4f}, 경도 {w:9.4f} ~ {e:9.4f}")
```

실행 결과:
```
샌프란시스코
   위도   37.5969 ~  37.9566, 경도 -122.6443 ~ -122.1892
피지 근처(경도 179.9°)
   위도  -17.1799 ~ -16.8201, 경도  179.7119 ~  180.0000
   위도  -17.1799 ~ -16.8201, 경도 -180.0000 ~ -179.9119
북극점에서 22km
   위도   89.6201 ~  89.9799, 경도  -64.0689 ~   64.0689
북극점에서 11km
   위도   89.7201 ~  90.0000, 경도 -180.0000 ~  180.0000
```

**읽는 법**
- 피지처럼 날짜 변경선 근처에서는 `WHERE lon BETWEEN 179.71 AND -179.91`이 **아무것도 못 찾아요.** 두 범위를 `OR`로 묶어야 해요. GeoJSON 표준(RFC 7946)도 날짜 변경선을 넘는 도형은 둘로 자르라고 권하고, 이런 바운딩 박스는 "동쪽 경도 < 서쪽 경도"로 표현해요.
- 극에서 22km 떨어진 곳에서 반경 20km만 검색해도 경도 폭이 **128°**나 돼요. 극에 더 가까워지면 경도 전체를 봐야 해요.

**지오해시·Redis에서의 극과 날짜 변경선**
- 지오해시도 날짜 변경선 양쪽, 극 주변의 가까운 점이 **완전히 다른 해시**를 가져요. 3번 코드처럼 이웃을 계산할 때 경도를 감아 줘야 해요.
- Redis GEO는 **위도 ±85.05112878°** 밖은 아예 저장할 수 없어요(웹 메르카토르 범위). 극지방 데이터가 필요하면 다른 시스템을 써야 해요.
- 실무 서비스(식당 검색)에서는 극 문제가 거의 안 생기지만, 날짜 변경선은 피지·뉴질랜드 근처·알류샨 열도·러시아 극동처럼 **사람이 사는 곳**을 지나가니 꼭 처리해야 해요.

(출처: [Jan Philip Matuschek, "Finding Points Within a Distance of a Latitude/Longitude Using Bounding Coordinates"](http://janmatuschek.de/LatitudeLongitudeBoundingCoordinates), [RFC 7946 (GeoJSON) 3.1.9, 5.2, 5.3절](https://www.rfc-editor.org/rfc/rfc7946#section-3.1.9), [Redis: GEOADD](https://redis.io/docs/latest/commands/geoadd/))

---

## 7. 쿼드트리는 실제로 어떻게 만들고, k-최근접 검색은 어떻게 하나요?

"사업장이 100개 이하가 될 때까지 재귀적으로 4등분한다", "말단 노드까지 내려가고 부족하면 이웃 노드를 더한다"는 설명은 notes에 있어요. (→ [notes.md 「방안 4: 쿼드트리」](notes.md#방안-4-쿼드트리-quadtree))

여기서는 **직접 만들어 보고, k-최근접 검색이 정확한지 전수 비교로 확인**해요. 도심에 80%가 몰린 가상의 사업장 10만 개를 써요. (코드를 단순하게 하려고 좌표는 평면 0~100으로 뒀어요. 실제로는 위경도와 하버사인 거리를 써요.)

**k-최근접 검색 방법: 최선 우선(best-first) 탐색**
- 우선순위 큐에 "노드까지의 최소 거리"를 기준으로 노드를 넣어요.
- 가장 가까운 노드부터 꺼내서, 내부 노드면 자식 4개를 넣고, 말단이면 사업장을 후보로 넣어요.
- 꺼낸 노드까지의 최소 거리가 **지금 k번째 후보보다 멀면** 멈춰요. 남은 노드에는 더 가까운 사업장이 있을 수 없기 때문이에요.

```python
import heapq, itertools, math, random

CAP = 100                                    # 말단 노드 최대 사업장 수 (원서와 같음)

class Node:
    __slots__ = ("x0", "y0", "x1", "y1", "pts", "kids")
    def __init__(self, x0, y0, x1, y1, pts):
        self.x0, self.y0, self.x1, self.y1 = x0, y0, x1, y1
        self.pts, self.kids = pts, None
        if len(pts) > CAP:                  # 100개 넘으면 4등분 (재귀)
            mx, my = (x0 + x1) / 2, (y0 + y1) / 2
            q = [[], [], [], []]
            for p in pts:
                q[(p[0] >= mx) + 2 * (p[1] >= my)].append(p)
            self.kids = [Node(x0, y0, mx, my, q[0]), Node(mx, y0, x1, my, q[1]),
                         Node(x0, my, mx, y1, q[2]), Node(mx, my, x1, y1, q[3])]
            self.pts = None

    def mindist(self, x, y):                # 점에서 이 사각형까지 최소 거리
        dx = max(self.x0 - x, 0, x - self.x1)
        dy = max(self.y0 - y, 0, y - self.y1)
        return math.hypot(dx, dy)

def knn(root, x, y, k):
    """최선 우선 탐색: 가까운 노드부터 열어 보고, k번째 후보보다 먼 노드는 버림"""
    tie = itertools.count()                  # 거리가 같을 때 순서 정하기용
    heap, best, opened = [(0.0, next(tie), root)], [], 0
    while heap:
        d, _, node = heapq.heappop(heap)
        if len(best) == k and d > -best[0][0]:
            break                            # 남은 노드는 모두 더 멂 → 종료
        opened += 1
        if node.kids:
            for c in node.kids:
                heapq.heappush(heap, (c.mindist(x, y), next(tie), c))
        else:
            for p in node.pts:
                dd = math.hypot(p[0] - x, p[1] - y)
                if len(best) < k: heapq.heappush(best, (-dd, p))
                elif dd < -best[0][0]: heapq.heapreplace(best, (-dd, p))
    return sorted((-d, p) for d, p in best), opened

def stats(node, depth=0):                    # (말단 수, 내부 수, 최대 깊이, 빈 말단 수)
    if not node.kids: return 1, 0, depth, int(not node.pts)
    s = [stats(c, depth + 1) for c in node.kids]
    return (sum(t[0] for t in s), 1 + sum(t[1] for t in s),
            max(t[2] for t in s), sum(t[3] for t in s))

rnd = random.Random(42)
pts = [(rnd.uniform(0, 100), rnd.uniform(0, 100)) for _ in range(20_000)]        # 교외
pts += [(rnd.gauss(30, 2), rnd.gauss(70, 2)) for _ in range(80_000)]             # 도심
pts = [p for p in pts if 0 <= p[0] < 100 and 0 <= p[1] < 100]
root = Node(0, 0, 100, 100, pts)
leaves, internal, depth, empty = stats(root)
print(f"사업장 {len(pts):,}개 → 말단 {leaves:,} (빈 말단 {empty}), 내부 {internal:,}, 최대 깊이 {depth}")
print(f"말단당 평균 {len(pts)/leaves:.1f}개, 내부/말단 = {internal/leaves:.3f}")

for name, (x, y) in {"도심": (30, 70), "교외": (80, 20)}.items():
    res, opened = knn(root, x, y, 5)
    brute = sorted(math.hypot(p[0] - x, p[1] - y) for p in pts)[:5]
    ok = all(abs(a - b) < 1e-12 for (a, _), b in zip(res, brute))
    print(f"{name}: 가장 가까운 5곳 거리 {[round(d, 3) for d, _ in res]}, "
          f"연 노드 {opened}개, 전수 비교와 일치={ok}")
```

실행 결과:
```
사업장 100,000개 → 말단 2,023 (빈 말단 0), 내부 674, 최대 깊이 10
말단당 평균 49.4개, 내부/말단 = 0.333
도심: 가장 가까운 5곳 거리 [0.02, 0.02, 0.021, 0.024, 0.024], 연 노드 13개, 전수 비교와 일치=True
교외: 가장 가까운 5곳 거리 [0.319, 0.336, 0.555, 0.752, 0.842], 연 노드 5개, 전수 비교와 일치=True
```

**읽는 법**
- **밀도 적응:** 도심 쪽은 깊이 10까지 잘게 나뉘고 교외는 얕아요. 노드 2,700개 중 열어 본 건 5~13개뿐이에요. 반경을 정하지 않아도 "가장 가까운 5곳"이 정확히 나와요. notes에서 쿼드트리가 **k-최근접**에 강하다고 한 이유예요.
- **내부/말단 = 1/3:** 자식이 정확히 4개인 트리에서는 항상 내부 노드 = (말단 − 1) ÷ 3이에요. 원서의 "내부 노드 ≈ 말단의 1/3"은 근사가 아니라 이 성질에서 나와요.
- **말단당 평균 49개:** 100개 넘으면 쪼개니 말단은 **꽉 차 있지 않아요.** 원서는 말단마다 100개가 꽉 찬다고 가정했어요. 이 차이가 메모리 계산에 어떤 영향을 주는지는 8번에서 봐요.
- 원서 방식(말단까지 내려가서 부족하면 이웃 추가)은 단순하지만, 내 말단의 사업장이 이웃 말단의 사업장보다 **더 멀 수도** 있어요. 최선 우선 탐색은 이런 경우에도 정확해요.

---

## 8. 규모 추정(QPS, 쿼드트리 1.71GB, 캐시 5GB)을 다시 계산하면 맞나요?

원래 숫자들은 notes에 있어요. (→ [notes.md 「개략적 규모 추정」](notes.md#개략적-규모-추정-back-of-the-envelope-estimation), [「방안 4: 쿼드트리」 메모리 계산](notes.md#방안-4-쿼드트리-quadtree), [「캐시 전략」](notes.md#캐시-전략-cache-strategy))

```python
GB = 1e9
dau, searches, biz = 100e6, 5, 200e6

qps_exact = dau * searches / 86_400
qps_book  = dau * searches / 1e5
print(f"평균 검색 QPS: 86,400초로 {qps_exact:,.0f}, 10^5초로 {qps_book:,.0f}, 피크(×5 가정) {qps_exact*5:,.0f}")

# 쿼드트리 (원서 가정: 말단마다 사업장 100개가 꽉 참)
leaf_b, internal_b = 32 + 100 * 8, 32 + 4 * 8
for fill, label in ((100, "꽉 참(원서)"), (50, "평균 절반만 참")):
    leaves = biz / fill
    internal = (leaves - 1) / 3            # 4진 트리: 내부 = (말단 - 1) / 3
    mem_fixed = leaves * leaf_b + internal * internal_b              # ID 배열을 100칸 고정 할당
    mem_dyn = leaves * 32 + biz * 8 + internal * internal_b          # ID를 실제 개수만큼만
    print(f"쿼드트리 {label}: 말단 {leaves/1e6:.1f}M, 내부 {internal/1e6:.2f}M, "
          f"고정 배열 {mem_fixed/GB:.2f}GB, 가변 배열 {mem_dyn/GB:.2f}GB")

# 지오해시 캐시: 길이 4·5·6 세 벌, 사업장 ID 8바이트 (원서 계산)
print(f"지오해시 캐시(ID만): {8 * biz * 3 / GB:.1f}GB")
# 지리 색인 테이블: (geohash 6자 + business_id 8바이트) 행, 길이 6 한 벌
print(f"색인 테이블 원시 데이터: {(6 + 8) * biz / GB:.1f}GB (B-트리 오버헤드 제외)")
# 사업장 상세 정보: 1건 1KB 가정
print(f"사업장 상세 정보(1KB/건 가정): {1_000 * biz / GB:,.0f}GB")
```

실행 결과:
```
평균 검색 QPS: 86,400초로 5,787, 10^5초로 5,000, 피크(×5 가정) 28,935
쿼드트리 꽉 참(원서): 말단 2.0M, 내부 0.67M, 고정 배열 1.71GB, 가변 배열 1.71GB
쿼드트리 평균 절반만 참: 말단 4.0M, 내부 1.33M, 고정 배열 3.41GB, 가변 배열 1.81GB
지오해시 캐시(ID만): 4.8GB
색인 테이블 원시 데이터: 2.8GB (B-트리 오버헤드 제외)
사업장 상세 정보(1KB/건 가정): 200GB
```

**판정**

| 항목 | 원서 | 다시 계산 | 평가 |
|---|---|---|---|
| 검색 QPS | 5,000 | 5,787 (하루를 86,400초로) | 맞아요. 10^5초로 어림한 값이에요 (notes ⚠️ 검토와 같음) |
| 피크 QPS | 언급 없음 | 평균의 몇 배인지는 서비스마다 달라요. 여기서는 5배로 **가정**해 약 2.9만 | 점심·저녁 시간대에 몰리니 피크를 따로 잡는 게 좋아요 |
| 쿼드트리 | 1.71GB | 말단이 꽉 차면 1.71GB. **7번처럼 절반만 차면 3.41GB**, ID 배열을 실제 크기로 잡으면 1.81GB | 계산은 맞지만 "말단이 꽉 찬다"는 가정이 낙관적이에요. 그래도 **서버 한 대 메모리에 충분히 들어간다**는 결론은 그대로예요 |
| 지오해시 캐시 | ≈5GB | 4.8GB (ID만, Redis 자료구조 오버헤드 제외) | 맞아요. 실제 Redis 메모리는 자료구조 오버헤드로 몇 배 커질 수 있지만 여전히 작아요 |
| 사업장 상세 캐시 | 계산 없음 | 1건 1KB면 200GB | 이건 서버 한 대에 안 들어가요. 상세 정보 캐시는 **business_id로 나눈 Redis 클러스터**가 필요하고, 인기 사업장만 캐시하는 것도 방법이에요 |

**핵심:** 지리 색인(쿼드트리·지오해시 색인)은 수 GB라 **복제로 확장**하고, 덩치가 큰 건 사업장 상세 정보라 **샤딩**한다는 notes의 결론은 숫자로도 맞아요. (→ [notes.md 「지리 정보 색인 확장」](notes.md#지리-정보-색인-확장-scaling-the-geospatial-index))

---

## 9. 사업장이 추가·삭제되면 쿼드트리는 어떻게 갱신하나요? 서비스 중단 없이 다시 만들려면 어떻게 하나요?

"점진적 재구축이 가장 쉽고, 실시간 갱신은 잠금이 필요해 복잡하다"는 내용과, "전체 재구축이 필수는 아니다"라는 검토는 notes에 있어요. (→ [notes.md 「운영 시 고려사항」](notes.md#운영-시-고려사항-operational-considerations), [「트레이드오프 비교」](notes.md#트레이드오프-비교-tradeoff-comparison))

**방법 1: 트리를 직접 고치기 (in-place)**

| 연산 | 방법 | 주의할 점 |
|---|---|---|
| **추가** | 루트에서 해당 말단까지 내려가 사업장을 넣어요. 100개를 넘으면 그 말단을 4등분해요 | 분할이 일어나는 순간 다른 스레드가 같은 노드를 읽고 있으면 안 돼요 |
| **삭제** | 말단까지 내려가 지워요 | 형제 4개의 합이 적어지면 **병합**해요. 분할 기준(100)과 병합 기준(예: 50)을 다르게 두면, 경계에서 분할·병합이 반복되는 걸 막을 수 있어요 |
| **위치 변경** | 삭제 + 추가 | 두 연산 사이에 검색이 들어오면 사업장이 잠깐 사라져 보여요 |

- 동시성은 **읽기-쓰기 잠금(RW lock)**이 기본이에요. 읽기가 압도적으로 많아서, 쓰기 잠금을 잡는 동안 검색이 잠깐 멈추는 게 지연 꼬리(p99)를 늘릴 수 있어요.

**방법 2: 옆에서 새로 만들고 참조만 바꾸기 (copy-on-write, 이중 버퍼)**
- 서비스 중인 트리는 그대로 두고, **새 트리를 백그라운드에서 만든 뒤 참조(포인터)를 원자적으로 바꿔요.** 검색은 항상 완성된 트리만 봐요.
- 메모리는 잠깐 **두 배**(수 GB → 수 GB × 2)가 필요하지만, 8번에서 본 크기라면 감당할 만해요.
- 우버의 지오펜스 서비스(→ 17번)가 이 방식을 썼어요. 백그라운드 작업이 메모리 색인을 갱신하고 검색과는 읽기-쓰기 잠금으로 동기화했는데, 잠금 경합을 줄이려고 **새 색인 조각을 옆에서 만든 뒤 원자적으로 바꿔 넣었다**고 해요.
- 자동완성 트라이를 매주 교체하는 문제와 같은 구조예요. (→ [13장 답변 9번](../Ch13/answers.md#9-매주-새-트라이로-교체할-때-서비스-중단이나-결과-섞임-없이-어떻게-바꾸나요))

**방법 3: 서버 단위로 돌아가며 재시작 (원서 방식)**
- 일부 서버씩 내리고, 새 데이터로 트리를 만든 뒤 다시 넣어요. 그동안 나머지 서버가 트래픽을 받아요.
- 재시작하는 서버들이 한꺼번에 DB에서 2억 건을 읽으면 DB가 힘들어요. 흔한 대책은 배치 작업이 **트리 스냅숏(또는 정렬된 사업장 목록 파일)**을 한 번 만들어 객체 저장소에 올리고, 서버는 그 파일을 받아 트리를 만드는 거예요. Yelp의 예전 검색 시스템도 마스터가 색인 스냅숏을 S3에 올리고 서빙 서버가 주기적으로 받아 가는 구조였어요. (→ 16번)

**어떤 걸 고르나요?** 요구사항이 "다음 날 반영"이라면 방법 2나 3으로 충분해요. 몇 초 안에 반영해야 한다면 방법 1이 필요하지만, 그 경우엔 지오해시 색인 테이블(행 하나 추가·삭제)이 훨씬 단순해요.

(출처: [Uber Engineering: How We Built Uber Engineering's Highest Query per Second Service Using Go](https://www.uber.com/blog/go-geofence-highest-query-per-second-service/), [Yelp Engineering: Moving Yelp's Core Business Search to Elasticsearch](https://engineeringblog.yelp.com/2017/06/moving-yelps-core-business-search-to-elasticsearch.html))

---

## 10. 구글 S2의 셀은 어떻게 생겼고, 힐베르트 곡선은 지오해시의 Z-순서 곡선보다 무엇이 좋은가요?

"힐베르트 곡선으로 구를 1차원에 매핑하고, 지오펜싱과 영역 덮기에 강하다"는 내용과 지역성 보존에 대한 검토는 notes에 있어요. (→ [notes.md 「방안 5: 구글 S2」](notes.md#방안-5-구글-s2-google-s2))

**S2 셀 구조 (공식 문서 기준)**

| 항목 | 내용 |
|---|---|
| **투영** | 지구를 감싼 **정육면체의 6개 면**을 구에 투영해요. 셀 크기가 고르도록 비선형 변환을 한 번 더 해요 |
| **단계(level)** | 0~30, 총 31단계. 0단계는 면 하나, 30단계(말단 셀)는 **약 1cm** 크기 |
| **곡선** | 각 면을 힐베르트 곡선으로 훑고, 6개 면의 곡선을 이어 **구 전체를 한 줄**로 만들어요 |
| **셀 ID** | 64비트 정수. 면 번호 3비트 + 단계마다 자식 위치 2비트 + 끝 표시 `1` + 나머지 0. 맨 아래 `1` 비트의 위치로 단계를 알 수 있어요 |

**단계별 셀 넓이 (S2 Cell Statistics)**

| 단계 | 평균 넓이 | 최소~최대 |
|---|---|---|
| 7 | 5,189km² | 3,175~6,529km² |
| 8 | 1,297km² | 786~1,632km² |
| 12 | 5.07km² | 3.04~6.38km² |
| 13 | 1.27km² | 0.76~1.59km² |
| 14 | 0.32km² | 0.19~0.40km² |
| 16 | 0.0198km² | 0.0119~0.0249km² |

같은 단계 안에서 넓이 차이가 **약 2배 이내**예요. 지오해시는 2번에서 봤듯이 위도에 따라 격자 넓이가 cos(위도)만큼 줄어들어서(위도 60°에서 절반, 70°에서 약 1/3) 고위도로 갈수록 차이가 커져요.

**힐베르트 vs Z-순서: 직접 비교**

```python
import random

def z_index(x, y, order):                  # 지오해시 방식: 비트 교차 (Z-order)
    d = 0
    for i in range(order):
        d |= ((x >> i) & 1) << (2 * i + 1) | ((y >> i) & 1) << (2 * i)
    return d

def hilbert_index(x, y, order):            # 위키백과 xy2d 알고리즘
    n, d, s = 1 << order, 0, 1 << (order - 1)
    while s > 0:
        rx, ry = int(x & s > 0), int(y & s > 0)
        d += s * s * ((3 * rx) ^ ry)
        if ry == 0:                        # 사분면 회전
            if rx == 1:
                x, y = n - 1 - x, n - 1 - y
            x, y = y, x
        s //= 2
    return d

ORDER = 6; N = 1 << ORDER                  # 64 × 64 격자
for name, f in (("Z-order", z_index), ("Hilbert", hilbert_index)):
    pos = {f(x, y, ORDER): (x, y) for x in range(N) for y in range(N)}
    jumps = sum(abs(pos[i][0] - pos[i+1][0]) + abs(pos[i][1] - pos[i+1][1]) != 1
                for i in range(N * N - 1))
    rnd, ranges = random.Random(7), []
    for _ in range(2000):                  # 무작위 4×4 검색 창
        x0, y0 = rnd.randrange(N - 3), rnd.randrange(N - 3)
        ids = sorted(f(x, y, ORDER) for x in range(x0, x0 + 4) for y in range(y0, y0 + 4))
        ranges.append(1 + sum(b != a + 1 for a, b in zip(ids, ids[1:])))
    print(f"{name}: 다음 칸으로 '점프'하는 횟수 {jumps:4d}/{N*N-1}, "
          f"4×4 창 하나를 덮는 1차원 구간 수 평균 {sum(ranges)/len(ranges):.2f}, 최대 {max(ranges)}")
```

실행 결과:
```
Z-order: 다음 칸으로 '점프'하는 횟수 2047/4095, 4×4 창 하나를 덮는 1차원 구간 수 평균 6.20, 최대 10
Hilbert: 다음 칸으로 '점프'하는 횟수    0/4095, 4×4 창 하나를 덮는 1차원 구간 수 평균 3.92, 최대 6
```

**읽는 법**
- **점프:** 힐베르트 곡선은 번호가 1 늘 때마다 **항상 바로 옆 칸**으로 가요. Z-순서는 절반이 옆 칸이 아닌 곳으로 건너뛰어요(Z 모양의 대각선 이동과 큰 블록 사이 이동).
- **구간 수:** 같은 4×4 영역을 찾을 때 힐베르트는 평균 **약 4개**, Z-순서는 **약 6개**의 1차원 범위 검색이 필요해요. DB에서는 범위 검색 하나가 색인 탐색 한 번이라, 구간이 적을수록 빨라요.
- 둘 다 **완벽하진 않아요.** 힐베르트도 2D에서 가까운 두 칸이 1D에서 멀 수 있어요(notes ⚠️ 검토). 그래서 S2도 이웃 셀이나 영역 덮기(Region Cover)를 함께 써요.

**영역 덮기(S2RegionCoverer)에서 알아둘 점**
- 셀 개수 상한(`max_cells`)이 **적으면** 덮개가 헐렁해서 버려야 할 후보가 늘고, **많으면** 딱 맞지만 범위 검색 수가 늘어요.
- 셀 개수를 너무 적게 주면 비효율이 극단적으로 커질 수 있어요. S2 문서는 정육면체 면 경계에 걸친 원을 4개 미만 셀로 덮으면 덮개 넓이가 원보다 엄청나게 커질 수 있다고 경고해요. 그래서 보통 **수 개~수십 개** 셀로 덮어요.

(출처: [S2 Geometry: S2 Cell Hierarchy](https://s2geometry.io/devguide/s2cell_hierarchy), [S2 Geometry: S2 Cell Statistics](https://s2geometry.io/resources/s2cell_statistics), [S2 Geometry: Coverings 예시](https://s2geometry.io/devguide/examples/coverings), [Wikipedia: Hilbert curve](https://en.wikipedia.org/wiki/Hilbert_curve))

---

## 11. 우버의 H3는 무엇이고, 왜 육각형을 쓰나요? 지오해시·S2와는 어떻게 다른가요?

notes·사이트에는 H3가 나오지 않아요. 우버가 2018년에 공개한 **육각형 계층 격자**예요.

**H3 구조 (공식 문서 기준)**
- **정이십면체**를 구에 씌우고 그 위에 육각형 격자를 깔아요.
- 해상도(resolution) **0~15, 총 16단계.** 해상도 0에는 기본 셀 **122개**(육각형 110 + 오각형 12)가 있어요.
- 구를 육각형만으로 덮을 수는 없어서, 모든 해상도에 **오각형이 정확히 12개** 있어요(정이십면체 꼭짓점마다 하나).
- **간격(aperture) 7:** 한 단계 내려갈 때마다 셀 넓이가 약 1/7이 돼요. 해상도 15 셀은 1m²보다 작아요.

**왜 육각형인가요? (우버 블로그)**
- 사각형은 이웃까지의 중심 거리가 **두 종류**(변 이웃, 꼭짓점 이웃)이고 삼각형은 세 종류인데, 육각형은 이웃 6개가 **모두 같은 거리**예요. 주변 칸의 값을 평균 내거나 확산시키는 분석이 단순해져요.
- 도시에서 사람들이 계속 움직이니, 칸 경계를 넘을 때 생기는 **양자화 오차**를 줄이기 좋아요.
- 이웃 칸을 고리 모양으로 모으면(`kRing`, H3 v4부터 이름이 `gridDisk`) **원에 가까운 영역**이 돼요.
- 우버는 도시를 육각형으로 나눠 칸마다 수요·공급을 재서 **탄력 요금(surge pricing)**을 계산하는 데 썼다고 해요.

**한계: 부모-자식이 정확히 포개지지 않아요**
- 육각형 하나는 작은 육각형 7개로 **딱 나눠지지 않아요.** 그래서 자식 셀이 부모 안에 **대략적으로만** 들어가요.
- H3 문서는 이걸 "지리적 포함은 근사, **색인상(논리적) 포함은 정확**"이라고 설명해요. 한 해상도에 저장한 데이터를 색인으로 묶는 건 정확하지만, ID를 잘라 상위 셀로 올리면 모양이 조금 어긋나요.

**세 방식 비교**

| | 지오해시 | 구글 S2 | 우버 H3 |
|---|---|---|---|
| 셀 모양 | 위경도 사각형 | 정육면체 면을 투영한 사각형 | 육각형 (+ 오각형 12개) |
| 곡선·순서 | Z-순서 | 힐베르트 | (공간 채움 곡선 순서 없음) |
| 계층 | 비트당 2배, 글자 하나당 32배 | 4배씩, **정확히 포개짐** | 7배씩, **대략 포개짐** |
| 이웃 | 8개, 거리 두 종류 | 변 이웃 4개(+꼭짓점) | **6개, 모두 같은 거리** |
| 셀 크기 균일성 | 고위도로 갈수록 나빠짐 | 같은 단계 안에서 약 2배 이내 | 고른 편이지만 오각형 주변은 특이점 |
| 잘 맞는 일 | 단순한 반경 검색, 문자열 접두어 색인 | 범위 검색 색인, 임의 영역 덮기, 지오샤딩 | 칸 단위 집계·분석(수요 예측, 요금), 시각화 |

**정리:** 근접 검색처럼 "범위 검색 색인"이 목적이면 S2나 지오해시가 자연스럽고, H3는 "칸마다 통계를 모으고 이웃과 비교하는" **분석·집계**에 특히 강해요.

(출처: [Uber Engineering: H3: Uber's Hexagonal Hierarchical Spatial Index (2018)](https://www.uber.com/blog/h3/), [H3: Overview](https://h3geo.org/docs/core-library/overview), [H3: Indexing highlights](https://h3geo.org/docs/highlights/indexing), [H3: v3 → v4 함수 이름 변경표](https://h3geo.org/docs/library/migration-3.x/functions))

---

## 12. Redis GEO(GEOADD, GEOSEARCH)는 내부적으로 어떻게 동작하나요? 정밀도와 한계는?

notes 보충에 "Redis GEO는 52비트 지오해시를 정렬 집합 점수로 저장한다"가 있어요. (→ [notes.md 「트레이드오프 비교」의 실제 사용 사례](notes.md#트레이드오프-비교-tradeoff-comparison))

**저장: 정렬 집합(sorted set) 하나**
- `GEOADD key 경도 위도 이름` → 위도·경도를 26비트씩 섞은 **52비트 지오해시 정수**를 정렬 집합의 점수(score)로 넣어요. double은 52비트 정수를 손실 없이 표현할 수 있어서 가능해요.
- **경도가 먼저**예요(x, y 순서). 위도를 먼저 넣는 실수가 흔해요.
- 따로 삭제 명령(`GEODEL`)은 없고 `ZREM`으로 지워요. 정렬 집합 그 자체니까요.
- 정밀도를 계산해 보면, 26비트로 나눈 격자는 적도에서 가로 약 **0.6m**, 세로 약 **0.3m**예요. 식당 검색에는 충분해요.

**검색: `GEOSEARCH` (6.2부터)**

```
GEOSEARCH places FROMLONLAT -122.41673 37.77672 BYRADIUS 500 m ASC COUNT 20 WITHDIST
```

1. 반경으로 적당한 지오해시 정밀도를 고르고(고위도면 격자를 더 키움, → 4번)
2. **내 칸 + 이웃 8칸**의 점수 범위를 계산해 정렬 집합에서 범위 조회(`ZRANGEBYSCORE`와 같은 원리)를 하고
3. 하버사인 거리로 **원 밖을 버린 뒤** 정렬해요.

notes의 최종 설계(이웃 9칸 조회 → 거리 필터·정렬)를 Redis가 명령 하나로 해 주는 셈이에요.

| 옵션 | 뜻 |
|---|---|
| `FROMMEMBER` / `FROMLONLAT` | 기존 멤버 위치 또는 좌표를 중심으로 |
| `BYRADIUS` / `BYBOX` | 원 또는 사각형 |
| `ASC` / `DESC` | 거리순 정렬 |
| `COUNT n [ANY]` | 최대 n개. `ANY`를 붙이면 **n개를 찾는 즉시** 반환해서 빠르지만, 가장 가까운 n개라는 보장이 없어요. `ANY` 없이 넓은 영역에 작은 `COUNT`를 주면, 영역 안 전부를 거리 계산·정렬하니 느릴 수 있어요 |
| `WITHDIST` / `WITHCOORD` / `WITHHASH` | 거리, 좌표, 52비트 점수를 함께 반환 |

- 예전 `GEORADIUS`, `GEORADIUSBYMEMBER`는 **사용 중단(deprecated)**됐고 `GEOSEARCH`를 쓰라고 해요.
- 시간 복잡도는 O(N + log M)이에요. N은 **격자에 맞춘 바운딩 박스 안**의 원소 수라서, 도심에서 넓은 반경으로 검색하면 N이 커져요.

**한계**

| 한계 | 내용 |
|---|---|
| **극지방** | 위도 ±85.05112878° 밖은 저장 불가 (웹 메르카토르 범위) |
| **거리 오차** | 지구를 구로 보고 하버사인을 써서 **최악 0.5%** 오차. 문서도 오차가 중요한 곳엔 다른 시스템을 고려하라고 해요 |
| **키 하나 = 샤드 하나** | 정렬 집합 하나는 Redis 클러스터에서 **한 노드**에만 있어요. 2억 개를 키 하나에 넣으면 그 노드에 메모리와 트래픽이 몰려요. 지역별로 키를 나누면(예: `geo:{지오해시 3자리}`) 분산되지만, 경계를 넘는 검색은 여러 키를 조회해 합쳐야 해요 (→ 16번) |
| **필터 없음** | "영업 중", "업종" 같은 조건은 못 걸어요. 결과를 받아서 애플리케이션에서 거르거나(notes 보충 방식), 업종별로 키를 따로 둬요 |

(출처: [Redis: GEOADD](https://redis.io/docs/latest/commands/geoadd/), [Redis: GEOSEARCH](https://redis.io/docs/latest/commands/geosearch/), [Redis 소스 geohash_helper.c](https://github.com/redis/redis/blob/unstable/src/geohash_helper.c))

---

## 13. PostGIS와 MySQL에서는 반경 검색을 어떻게 하나요? 공간 색인은 언제 쓰이나요?

notes 보충에 "MySQL의 SPATIAL INDEX와 PostGIS의 GiST 색인은 R-트리 계열"이라고 있어요. (→ [notes.md 「더 나은 접근」](notes.md#더-나은-접근-better-approach))

**PostGIS**

```sql
-- geography 타입: 단위가 미터, 지구 곡률 반영
CREATE TABLE business (id bigint PRIMARY KEY, geog geography(Point, 4326));
CREATE INDEX business_geog_idx ON business USING GIST (geog);

-- 반경 500m 안 (색인 사용)
SELECT id FROM business
WHERE ST_DWithin(geog, ST_MakePoint(-122.41673, 37.77672)::geography, 500);

-- 가장 가까운 10곳 (k-최근접, 색인 사용)
SELECT id FROM business
ORDER BY geog <-> ST_MakePoint(-122.41673, 37.77672)::geography
LIMIT 10;
```

| 포인트 | 내용 |
|---|---|
| **geometry vs geography** | `geometry`의 `ST_DWithin` 거리는 **좌표계 단위**예요. SRID 4326 geometry면 단위가 "도"라서 `500`을 넣으면 500도가 돼요. `geography`는 **미터**이고, 기본으로 타원체(`use_spheroid = true`)로 계산해요. `false`면 구로 계산해서 더 빨라요 |
| **`ST_DWithin`이 빠른 이유** | 안에 **바운딩 박스 비교**가 들어 있어서 공간 색인을 써요. 반대로 `WHERE ST_Distance(...) < 500`은 거리 값을 먼저 계산해야 해서 색인을 못 타요 |
| **`<->` 연산자** | `ORDER BY ... <-> 점 LIMIT n`이면 색인을 쓰면서 가까운 순서대로 꺼내요. 쿼드트리의 최선 우선 탐색(→ 7번)과 같은 발상이에요. geography에서 `<->`는 구 거리라서 `ST_Distance`(타원체)와 값이 조금 달라요 |
| **확인** | 색인 없이도 답은 맞게 나와서, 데이터가 커질 때까지 문제를 모를 수 있어요. `EXPLAIN`으로 색인 스캔인지 꼭 확인해요 |

**MySQL 8**

```sql
CREATE TABLE business (
  id BIGINT PRIMARY KEY,
  pt POINT NOT NULL SRID 4326,
  SPATIAL INDEX (pt)
);
-- SRID 4326은 기본 축 순서가 (위도, 경도)! 경도부터 쓰려면 옵션을 줘요
INSERT INTO business VALUES
  (1, ST_GeomFromText('POINT(-122.41673 37.77672)', 4326, 'axis-order=long-lat'));
```

| 포인트 | 내용 |
|---|---|
| **R-트리** | `SPATIAL INDEX`는 InnoDB에서도 R-트리 색인이에요. 열은 `NOT NULL`이어야 해요 |
| **SRID 필수** | 옵티마이저는 **SRID가 지정된 열**의 공간 색인만 써요. SRID 없이 만든 공간 색인은 유지는 되지만 쓰이지 않아요 |
| **축 순서 함정** | MySQL은 EPSG 정의를 따라서 SRID 4326 WKT를 **위도, 경도** 순서로 읽어요. GeoJSON·Redis·PostGIS 습관대로 경도를 먼저 쓰면 좌표가 뒤바뀌어요 |
| **반경 검색 패턴** | `ST_Distance_Sphere`는 거리 값을 돌려주는 함수라서 `WHERE`에 써도 색인을 못 타요. 그래서 6번처럼 **바운딩 박스 다각형을 만들어 `MBRContains`/`ST_Contains`로 색인을 타게** 하고, 그 결과에 `ST_Distance_Sphere(...) <= 500` 조건을 덧붙여 걸러요 |

**어느 쪽이든 원리는 같아요:** "색인이 탈 수 있는 사각형 조건으로 후보를 줄이고 → 정확한 거리로 거른다." notes의 2차원 검색 ⚠️ 검토에서 말한 순서를 DB가 R-트리로 해 주는 거예요.

(출처: [PostGIS: ST_DWithin](https://postgis.net/docs/ST_DWithin.html), [PostGIS Workshop: Nearest-Neighbour Searching](https://postgis.net/workshops/postgis-intro/knn.html), [MySQL: Creating Spatial Indexes](https://dev.mysql.com/doc/refman/8.4/en/creating-spatial-indexes.html), [MySQL: Spatial Index Optimization](https://dev.mysql.com/doc/refman/8.4/en/spatial-index-optimization.html), [MySQL Server Blog: Axis order in spatial reference systems](https://dev.mysql.com/blog-archive/axis-order-in-spatial-reference-systems/))

---

## 14. 검색 결과를 거리순 말고 어떻게 순위를 매기나요? 별점·리뷰 수·영업 여부는 어떻게 섞나요?

notes는 "거리순으로 정렬해 반환"하고, 시간대·업종 필터는 "후보가 적으니 애플리케이션에서 거른다"고 해요. (→ [notes.md 「주변 사업장 검색 단계」](notes.md#주변-사업장-검색-단계-steps-to-retrieve-nearby-businesses), [「실시간 갱신 처리」](notes.md#실시간-갱신-처리-handling-real-time-updates))

실제 서비스는 거리만으로 정렬하지 않아요. 흔한 구조는 **"필터 → 점수 → 정렬"**이에요.

| 단계 | 내용 |
|---|---|
| **1. 후보 수집** | 지오해시 9칸 / 쿼드트리 / 공간 색인으로 반경 안 후보를 모아요 |
| **2. 필터** | 영업 중, 업종, 가격대 같은 **반드시 맞아야 하는 조건**으로 걸러요 |
| **3. 점수** | 거리, 별점, 리뷰 수, 사용자 취향 등을 하나의 점수로 합쳐요 |
| **4. 정렬·자르기** | 점수순으로 상위 N개를 반환해요 |

**거리를 점수로 바꾸기: 감쇠 함수(decay function)**
- Elasticsearch의 `function_score`는 거리를 점수로 바꾸는 `gauss`, `exp`, `linear` 감쇠 함수를 제공해요.
- `origin`(사용자 위치), `offset`(이 거리 안은 감점 없음), `scale`(offset + scale 거리에서 점수가 `decay`가 됨), `decay`(기본 0.5)를 정해요.
- gauss 식: 점수 = exp(−d² / 2σ²), σ² = −scale² / (2·ln decay), d = max(0, 거리 − offset)

**별점 보정: 리뷰가 적으면 평균 쪽으로 당기기 (베이즈 평균)**
- 리뷰 2개로 5.0점인 가게가 리뷰 2,000개로 4.6점인 가게보다 위에 오면 이상해요. 그래서 "가상의 평균 리뷰 m개"를 섞어 (평균 × n + 전체평균 × m) ÷ (n + m)으로 보정하는 방법을 많이 써요.

```python
import math

def gauss_decay(dist_m, scale_m=1500, offset_m=100, decay=0.5):
    """Elasticsearch function_score의 gauss 감쇠와 같은 식:
    offset 안은 1점, offset + scale 거리에서 decay(0.5)점"""
    d = max(0.0, dist_m - offset_m)
    sigma2 = -scale_m**2 / (2 * math.log(decay))
    return math.exp(-d * d / (2 * sigma2))

def bayes_rating(avg, n, prior=3.7, m=20):
    """리뷰가 적으면 전체 평균(prior)쪽으로 당김 (베이즈 평균)"""
    return (avg * n + prior * m) / (n + m)

shops = [  # 이름, 거리(m), 평균 별점, 리뷰 수, 지금 영업 중?
    ("A 국밥",   150, 4.1,  850, True),
    ("B 파스타", 420, 4.6,   12, True),
    ("C 버거",   900, 4.5, 2300, True),
    ("D 초밥",   300, 4.8,  400, False),
    ("E 분식",  1800, 4.7, 3100, True),
]
rows = []
for name, dist, avg, n, is_open in shops:
    if not is_open:
        continue                                  # 필터는 점수 전에 (notes 「실시간 갱신 처리」 보충)
    r = bayes_rating(avg, n)
    score = gauss_decay(dist) * (r / 5) * (1 + 0.05 * math.log10(1 + n))
    rows.append((score, name, dist, avg, n, r))

print("순위  이름       거리   별점(리뷰수)  보정별점  점수")
for i, (score, name, dist, avg, n, r) in enumerate(sorted(rows, reverse=True), 1):
    print(f"{i:>3}   {name:<8} {dist:>5}m  {avg} ({n:>4})    {r:.2f}   {score:.3f}")
print("거리순:", [s[0] for s in sorted(shops, key=lambda s: s[1]) if s[4]])
```

실행 결과:
```
순위  이름       거리   별점(리뷰수)  보정별점  점수
  1   A 국밥       150m  4.1 ( 850)    4.09   0.937
  2   C 버거       900m  4.5 (2300)    4.49   0.862
  3   B 파스타      420m  4.6 (  12)    4.04   0.826
  4   E 분식      1800m  4.7 (3100)    4.69   0.453
거리순: ['A 국밥', 'B 파스타', 'C 버거', 'E 분식']
```

**읽는 법**
- B 파스타는 평균 4.6점이지만 리뷰가 12개뿐이라 보정 후 4.04점이 돼요. 그래서 더 멀지만 리뷰가 많은 C 버거가 앞서요.
- D 초밥은 별점이 가장 높지만 **영업 중이 아니라서** 점수 계산 전에 빠졌어요.
- 가중치(`scale`, `m`, 0.05 등)는 예시 값이에요. 실제로는 클릭·예약 같은 사용자 행동 데이터로 **A/B 테스트**하거나, 기계 학습 순위 모델(learning to rank)로 정해요.

**설계에 주는 영향**
- 점수를 매기려면 후보마다 별점·리뷰 수가 필요해요. 그래서 지오해시 캐시 값에 **ID만이 아니라 순위에 필요한 요약 필드**(별점, 리뷰 수, 업종)를 같이 넣기도 해요. 상세 정보 캐시를 수백 번 조회하지 않아도 되지만, 캐시 크기가 커지고 갱신할 곳이 늘어요. (→ 8번, 15번)
- Yelp의 예전 검색 엔진도 사업장 필드, 사용자 활동에서 뽑은 인기 검색어, 업종 같은 데이터를 쓰는 여러 휴리스틱으로 순위를 매겼고, 순위 코드를 하루에도 여러 번 배포했다고 해요. (→ 16번)

(출처: [Elastic: Function score query 「Decay functions」](https://www.elastic.co/docs/reference/query-languages/query-dsl/query-dsl-function-score-query), [Yelp Engineering: Moving Yelp's Core Business Search to Elasticsearch](https://engineeringblog.yelp.com/2017/06/moving-yelps-core-business-search-to-elasticsearch.html))

---

## 15. 사업장 정보 변경을 지리 색인과 캐시에 어떻게 반영하나요? 야간 배치 대신 실시간에 가깝게 하려면?

notes에는 "하루 한 번 배치로 처리", "야간 배치는 캐시 키가 한꺼번에 무효화되어 부하가 몰릴 수 있다", "색인 테이블은 (geohash, business_id) 행 단위가 갱신하기 쉽다"가 있어요. (→ [notes.md 「실시간 갱신 처리」](notes.md#실시간-갱신-처리-handling-real-time-updates), [「운영 시 고려사항」](notes.md#운영-시-고려사항-operational-considerations), [「지리 정보 색인 확장」](notes.md#지리-정보-색인-확장-scaling-the-geospatial-index))

**변경 하나가 건드리는 곳**

| 변경 | 지리 색인 테이블 | 지오해시 캐시 (길이 4·5·6) | 상세 정보 캐시 |
|---|---|---|---|
| 사업장 추가 | 행 추가 | 세 길이의 지오해시 키에 ID 추가 | (처음 조회 때 채움) |
| 이름·영업시간 변경 | 없음 | 없음 (ID만 있다면) | 해당 `business_id` 키 갱신/삭제 |
| **위치 변경** | 옛 행 삭제 + 새 행 추가 | **옛 지오해시 키에서 빼고 새 키에 넣기** × 3 | 갱신/삭제 |
| 삭제(폐업) | 행 삭제 | 세 키에서 ID 제거 | 삭제 |

- 위치 변경이 가장 까다로워요. 새 위치만 처리하고 **옛 위치에서 빼는 걸 잊으면** 폐업한 자리에서 계속 검색돼요. 그래서 변경 이벤트에 **변경 전 위치**도 담아야 해요.
- 캐시 값을 "ID 목록(JSON 배열)" 하나로 두면 notes의 색인 테이블 방안 1처럼 읽고-고치고-쓰기 경쟁이 생겨요. Redis **집합(SET)**으로 두면 `SADD`/`SREM`으로 원소 하나만 원자적으로 바꿀 수 있어요. 테이블에서 방안 2(행 단위)를 고른 것과 같은 이유예요.

**방법 1: 야간 배치 (원서)**
- 단순하지만 키가 한꺼번에 바뀌거나 만료되면 **캐시 눈사태**가 생길 수 있어요. 키별 만료 시간에 무작위 값을 더하거나, 지우지 말고 **새 값으로 덮어쓰는** 방식이 흔한 대책이에요. (→ [1장 답변 17번](../Ch1/answers.md#17-캐시-쇄도-캐시-관통-캐시-눈사태는-무엇이고-어떻게-막나요))

**방법 2: 변경 데이터 캡처(CDC)로 거의 실시간**
1. 사업장 서비스는 주 DB에만 써요.
2. **Debezium** 같은 CDC 도구가 DB 트랜잭션 로그(MySQL binlog, PostgreSQL 논리 복제 스트림)를 읽어 변경 이벤트를 Kafka 등으로 보내요.
3. 소비자가 이벤트를 받아 지오해시 캐시·상세 정보 캐시를 고쳐요.

| 장점 | 주의할 점 |
|---|---|
| 애플리케이션이 DB와 캐시에 **두 번 쓰지 않아도** 돼요. DB에 커밋된 것만 이벤트가 되니 "DB는 실패했는데 캐시만 바뀐" 상태가 안 생겨요 (→ [1장 답변 6번](../Ch1/answers.md#6-저장소-원본을-갱신하는-연산과-캐시를-갱신하는-연산이-단일-트랜잭션으로-처리되어야-한다는-무슨-뜻인가요)) | 같은 사업장의 이벤트는 **순서대로** 처리해야 해요. Kafka 파티션 키를 `business_id`로 잡아요 |
| 지연이 보통 초 단위예요 | 이벤트가 중복될 수 있어요. `SADD`/`SREM`, "값 덮어쓰기"처럼 **여러 번 해도 같은 결과**인 연산을 써요 |
| 같은 이벤트로 검색 엔진·분석 시스템도 갱신할 수 있어요 | 소비자가 밀리면 캐시가 낡아요. 지연(lag) 모니터링과 주기적인 전체 비교·보정 배치를 같이 둬요 |

**사업장 주인은 바로 보여야 해요**
- 요구사항은 "다음 날 반영"이지만, 주인이 수정하고 자기 가게 페이지를 열었는데 옛 정보가 보이면 버그로 느껴요. 주인이 보는 상세 페이지만 **주 DB에서 읽게** 하는 식으로 "내가 쓴 건 내가 읽는다"를 보장하면 돼요. (→ [1장 답변 16번](../Ch1/answers.md#16-복제-지연-때문에-방금-쓴-데이터가-안-보이는-문제는-어떻게-해결하나요))

**실제 사례:** Yelp의 예전 검색 시스템은 색인 스냅숏을 S3로 주고받아 반영까지 몇 분이 걸렸어요. 예약·거래 데이터는 몇 초 안에 반영해야 해서 실시간 색인이 되는 Elasticsearch로 옮긴 게 이전 이유 중 하나였어요.

(출처: [Debezium: Architecture](https://debezium.io/documentation/reference/stable/architecture.html), [Yelp Engineering: Moving Yelp's Core Business Search to Elasticsearch](https://engineeringblog.yelp.com/2017/06/moving-yelps-core-business-search-to-elasticsearch.html))

---

## 16. 지리 데이터를 꼭 샤딩해야 한다면 어떻게 나누나요? 도심에 몰리는 핫스팟은 어떻게 하나요? (틴더, Yelp 사례)

notes는 "사업장 테이블은 business_id로 샤딩, 지리 색인은 작아서 샤딩 대신 부 서버"라고 해요. (→ [notes.md 「사업장 테이블 확장」](notes.md#사업장-테이블-확장-scaling-the-business-table), [「지리 정보 색인 확장」](notes.md#지리-정보-색인-확장-scaling-the-geospatial-index)) 샤딩 방식 일반론은 1장 답변에 있어요. (→ [1장 답변 20번](../Ch1/answers.md#20-샤딩-방식범위-해시-디렉터리의-차이와-좋은-샤딩-키의-조건은))

그래도 데이터가 커지거나(사업장 + 리뷰·사진 등으로 검색 색인이 수 TB), 검색 한 번에 훑는 문서 수를 줄이고 싶으면 **지역 기준 샤딩(지오샤딩, geosharding)**을 해요.

**두 가지 기준 비교**

| | business_id 해시 샤딩 | 지역(지오) 샤딩 |
|---|---|---|
| 데이터 분산 | 고르게 | 도심 샤드가 커요 |
| 근접 검색 | **모든 샤드에 물어봐야** 해요 (scatter-gather) | 근처 **샤드 1~몇 개**만 물어보면 돼요 |
| 핫스팟 | 거의 없음 | 도심·피크 시간대에 몰려요 |
| 위치 변경 | 샤드 그대로 | 샤드를 옮겨야 할 수 있어요 |

**틴더: S2 셀을 이어 붙여 부하가 고른 샤드 만들기**
- 대부분 사용자가 반경 약 50마일 안에서 찾는다는 데이터를 보고, **S2 레벨 7(약 45마일)·8(약 22.5마일)** 셀을 기본 단위로 골랐어요.
- S2는 힐베르트 곡선 순서로 구 전체를 한 줄로 세우니(→ 10번), 이 줄을 **샤드마다 활성 사용자 수가 비슷해지도록 구간별로 잘라** 샤드를 만들어요. 샤드별 활성 사용자 수의 표준편차가 가장 작은 구성을 골랐다고 해요. 한 샤드 안의 셀들은 지리적으로도 붙어 있어요.
- 결과적으로 도심은 **좁은 영역**이 샤드 하나, 사용자가 적은 곳은 **넓은 영역**이 샤드 하나가 돼요(예: 잉글랜드·그린란드·대서양 대부분이 한 샤드). 쿼드트리가 밀도에 따라 칸 크기를 바꾸는 것과 같은 생각이에요.
- 검색할 때는 사용자 위치와 거리 설정으로 **겹치는 샤드만** 골라 물어봐요. 사용자가 다른 샤드 영역으로 이동하면 문서가 샤드를 옮겨야 해서, 그 사이 일관성 문제도 따로 다뤄요(블로그 3부).

**Yelp: 지역 + ID 2단계**
- 예전 검색 시스템은 **먼저 위치로 지오샤딩**하고, 그 안에서 다시 `business_id % n`으로 **마이크로샤딩**한 뒤, 샤드마다 복제본을 뒀어요. 예를 들어 샌프란시스코와 시카고의 사업장은 서로 다른 색인에 들어갔어요. Elasticsearch로 옮긴 뒤에도 **지역별로 색인을 나눴어요**(Nrtsearch 글).
- 이후 자체 검색 엔진(Nrtsearch)으로 옮길 때도 **가장 밀집한 지오샤드**를 감당하는 게 어려운 문제였다고 해요. 어떤 검색은 수십 제곱마일을 훑기 때문이에요.

**핫스팟 대책 정리**

| 대책 | 내용 |
|---|---|
| **넓이가 아니라 사용자 수·부하로 자르기** | 틴더처럼 S2/지오해시 셀을 순서대로 이어 붙이되 부하가 같아지게 경계를 정해요. 경계는 **디렉터리(셀 범위 → 샤드)**로 관리해요 |
| **뜨거운 샤드만 더 쪼개기** | 쿼드트리 분할처럼 한 샤드가 커지면 그 영역만 둘로 나눠요 |
| **복제본 늘리기** | 읽기 위주라서 핫 샤드의 **복제본만 더 두는** 게 가장 쉬워요 |
| **지역 + ID 2단계** | Yelp처럼 지역 샤드 안을 다시 ID로 나눠 한 지역이 노드 하나에 몰리지 않게 해요 |
| **경계 검색은 여러 샤드에** | 샤드 경계 근처 검색은 이웃 샤드에도 묻고 합쳐요. 지오해시 이웃 8칸 문제의 샤드 버전이에요 |

자동완성의 접두어 샤딩 쏠림, 핫 키 문제와 같은 구조예요. (→ [13장 답변 11번](../Ch13/answers.md#11-접두어-기준-샤딩에서-데이터와-트래픽-쏠림은-어떻게-해결하나요), [5장 답변 9번](../Ch5/answers.md#9-안정-해시로-핫-키hot-key-문제도-해결되나요-안-된다면-어떻게-하나요))

(출처: [Tinder Tech Blog: Geosharded Recommendations Part 1: Sharding Approach](https://medium.com/tinder/geosharded-recommendations-part-1-sharding-approach-d5d54e0ec77a), [Part 3: Consistency](https://medium.com/tinder/geosharded-recommendations-part-3-consistency-2d2cb2f0594b), [High Scalability: Designing Tinder](https://highscalability.com/designing-tinder/), [Yelp Engineering: Moving Yelp's Core Business Search to Elasticsearch](https://engineeringblog.yelp.com/2017/06/moving-yelps-core-business-search-to-elasticsearch.html), [Yelp Engineering: Nrtsearch](https://engineeringblog.yelp.com/2021/09/nrtsearch-yelps-fast-scalable-and-cost-effective-search-engine.html))

---

## 17. "내 위치가 어느 구역(지오펜스) 안에 있나"는 어떻게 빨리 찾나요? 우버는 어떻게 했나요?

notes에는 "S2가 지오펜싱에 좋고, 관심 지역을 둘러싼 가상의 경계(perimeter)를 정의한다"가 있어요. (→ [notes.md 「방안 5: 구글 S2」](notes.md#방안-5-구글-s2-google-s2))

근접 검색이 "점 주변의 **점들**"을 찾는 문제라면, 지오펜싱은 "점을 포함하는 **다각형**"을 찾는 문제예요. (예: 이 위치가 공항 픽업존인가? 할증 구역인가? 배달 가능 지역인가?)

**기본 도구: 점-다각형 포함 판정 (광선 투사법)**
- 점에서 한 방향으로 반직선을 그어 다각형 변과 **몇 번 만나는지** 세요. 홀수면 안, 짝수면 밖이에요.
- 다각형 변이 많으면 비싸니, 먼저 **바운딩 박스로 빠르게 걸러요.**

```python
def point_in_polygon(x, y, poly):
    """광선 투사(ray casting): 점에서 오른쪽으로 반직선을 그어 변과 몇 번 만나는지 셈. 홀수면 안"""
    inside = False
    for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
        if (y1 > y) != (y2 > y):                         # 변이 점의 y를 가로지를 때만
            x_cross = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x_cross > x:
                inside = not inside
    return inside

def bbox(poly):
    xs, ys = zip(*poly)
    return min(xs), min(ys), max(xs), max(ys)

# (경도, 위도) 순서. 단순화한 가상의 구역들
fences = {
    "공항 픽업존": [(126.42, 37.44), (126.47, 37.44), (126.47, 37.47), (126.42, 37.47)],
    "도심 할증존": [(126.96, 37.55), (127.00, 37.55), (127.02, 37.58), (126.98, 37.60), (126.95, 37.58)],
    "ㄷ자 구역":  [(127.0, 37.0), (127.3, 37.0), (127.3, 37.1), (127.1, 37.1),
                   (127.1, 37.2), (127.3, 37.2), (127.3, 37.3), (127.0, 37.3)],
}
boxes = {name: bbox(p) for name, p in fences.items()}

def lookup(lon, lat):
    hits, tested = [], 0
    for name, (x0, y0, x1, y1) in boxes.items():
        if not (x0 <= lon <= x1 and y0 <= lat <= y1):   # 1차: 사각형으로 빠르게 탈락
            continue
        tested += 1                                     # 2차: 정확한 다각형 검사
        if point_in_polygon(lon, lat, fences[name]):
            hits.append(name)
    return hits, tested

for lon, lat in [(126.45, 37.45), (126.98, 37.57), (127.2, 37.15), (127.05, 37.15), (127.5, 37.5)]:
    hits, tested = lookup(lon, lat)
    print(f"({lon}, {lat}) → {hits or '어느 구역도 아님'}  (다각형 정밀 검사 {tested}번)")
```

실행 결과:
```
(126.45, 37.45) → ['공항 픽업존']  (다각형 정밀 검사 1번)
(126.98, 37.57) → ['도심 할증존']  (다각형 정밀 검사 1번)
(127.2, 37.15) → 어느 구역도 아님  (다각형 정밀 검사 1번)
(127.05, 37.15) → ['ㄷ자 구역']  (다각형 정밀 검사 1번)
(127.5, 37.5) → 어느 구역도 아님  (다각형 정밀 검사 0번)
```

**읽는 법**
- `(127.2, 37.15)`는 ㄷ자 구역의 **바운딩 박스 안**이지만 오목하게 파인 부분이라 실제로는 밖이에요. 사각형 검사만으로는 틀리고, 정밀 검사가 필요한 이유예요.
- 구역이 수만 개면 바운딩 박스를 하나씩 비교하는 것도 느려요. 그래서 **바운딩 박스를 색인**해요. R-트리(PostGIS `ST_Contains` + GiST), 또는 S2로 각 다각형을 셀 집합으로 덮어 두고(→ 10번 영역 덮기) "점의 셀 ID → 후보 다각형" 표를 만드는 방식이에요.

**우버의 선택: 일부러 단순하게**
- 우버는 2015년 초에 지오펜스 조회 전용 마이크로서비스를 만들었는데, 1년 뒤 **우버에서 QPS가 가장 높은 서비스**가 됐어요. 2015년 마지막 날 밤 피크에 **17만 QPS**를 서버 40대(CPU 35%)로 처리했고, 응답 시간은 p95 5ms 미만, p99 50ms 미만이었다고 해요.
- R-트리나 S2 대신 **2단계 선형 탐색**을 골랐어요. 1단계에서 **도시 경계 지오펜스**를 훑어 도시를 찾고, 2단계에서 그 도시 안의 지오펜스만 점-다각형 검사를 해요. 사업 규칙이 도시 단위라서 후보가 **수만 개 → 수백 개**로 줄었어요.
- 지오펜스 데이터는 메모리에 두고 백그라운드에서 갱신하는데, 새 색인 조각을 옆에서 만든 뒤 원자적으로 바꿔 넣었어요. (→ 9번)

**정리:** 도메인이 데이터를 자연스럽게 나눠 주면(도시, 국가) **단순한 2단계 분할**만으로 충분할 수 있어요. 범용 색인(R-트리, S2)은 그 분할이 없거나 구역이 매우 많을 때 꺼내요.

(출처: [Uber Engineering: How We Built Uber Engineering's Highest Query per Second Service Using Go (2016)](https://www.uber.com/blog/go-geofence-highest-query-per-second-service/), [S2 Geometry: Coverings 예시](https://s2geometry.io/devguide/examples/coverings))
