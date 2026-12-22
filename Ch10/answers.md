# Chapter 10 질문 답변

> 질문: [question.md](question.md) · 본문 정리: [notes.md](notes.md) · 메시지 큐: [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요) · 처리율 제한: [4장 답변](../Ch4/answers.md)

---

## 1. APNs에 실제로 알림을 보내려면 무엇이 필요한가요? 토큰 기반(.p8) 인증과 인증서 인증은 어떻게 다른가요?

공급자(Provider), APNs, iOS 단말의 관계와 "HTTP/2만 지원, 토큰 또는 인증서 인증"이라는 요약은 notes에 있어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components))

여기서는 **요청 하나가 실제로 어떻게 생겼는지**를 Apple 문서 기준으로 정리해요.

**요청 구성**

| 항목 | 내용 |
|---|---|
| **연결** | HTTP/2 + TLS 1.2 이상. 운영 서버 `api.push.apple.com`, 개발 서버 `api.sandbox.push.apple.com`. 포트는 443, 또는 방화벽용으로 2197 |
| **경로** | `POST /3/device/<단말 토큰>` |
| **`authorization`** | 토큰 인증일 때 `bearer <JWT>`. 인증서 인증이면 무시돼요 |
| **`apns-topic`** | 보통 앱의 번들 ID. 푸시 종류에 따라 접미사가 붙어요 (예: VoIP는 `.voip`) |
| **`apns-push-type`** | `alert`, `background`, `voip` 등. watchOS 6 이상은 필수, 나머지 OS는 권장. 페이로드와 안 맞으면 **오류·지연·폐기**될 수 있어요 |
| **`apns-priority`** | `10` 즉시 전송(기본값), `5` 기기 전력 상황을 고려해 전송, `1` 기기를 깨우지 않음 |
| **`apns-expiration`** | 이 시각(UNIX 초)까지 저장해 두고 재시도해요. `0`이면 **한 번만 시도하고 저장 안 함** |
| **`apns-collapse-id`** | 같은 값을 주면 여러 알림이 하나로 합쳐져요. 최대 64바이트 |
| **`apns-id`** | 알림의 UUID. 생략하면 APNs가 만들어서 응답에 돌려줘요. 로그에 남겨 추적용으로 써요 |
| **페이로드** | JSON, 최대 **4KB**(4,096바이트). VoIP만 5KB. 압축한 JSON은 안 돼요 |

**두 인증 방식 비교**

| | 토큰 기반 (.p8 키 + JWT) | 인증서 기반 (.p12) |
|---|---|---|
| **원리** | Apple에서 받은 서명 키(.p8)로 JWT를 만들어 매 요청 헤더에 넣어요 | TLS 연결을 맺을 때 클라이언트 인증서를 보내요 |
| **JWT 구성** | 헤더: `alg`=`ES256`, `kid`=10자리 키 ID / 클레임: `iss`=10자리 팀 ID, `iat`=발급 시각(초) | 해당 없음 |
| **적용 범위** | 팀 단위 키 하나로 팀의 모든 앱(토픽)에 보낼 수 있어요. 토픽 전용 키도 만들 수 있어요 | 보통 앱(번들 ID)마다 따로 |
| **갱신** | JWT를 **20분~60분 사이마다** 새로 만들어요 | 인증서 만료 전에 교체해야 해요 |
| **장점** | Apple 표현으로 "상태 없는(stateless)" 방식이라 인증서 조회가 필요 없어서 더 빠르고, 여러 서버가 같은 토큰을 써도 돼요 | 요청마다 토큰이 붙지 않아 요청이 조금 작아요 |

**JWT 갱신에서 자주 하는 실수**
- `iat`가 **1시간보다 오래되면** 모든 요청이 `403 ExpiredProviderToken`으로 거절돼요.
- 반대로 **같은 연결에서 20분보다 자주** 새 토큰을 쓰면 `429 TooManyProviderTokenUpdates`가 나요. 요청마다 JWT를 새로 서명하는 구현이 이 오류를 내요.
- 그래서 워커는 JWT를 **캐시해 두고 주기적으로(예: 30~50분마다) 한 번만** 갱신해요.

**성능 팁 (Apple 문서)**
- 연결 하나에 여러 스트림을 동시에 열 수 있지만 **스트림 수를 가정하지 말라**고 해요. 토큰 인증을 쓰면 유효한 토큰으로 첫 요청을 보내기 전까지는 스트림을 하나만 허용해요.
- 많이 보낼 때는 **연결을 여러 개** 맺어도 돼요.
- 연결 하나를 **여러 팀 계정에 쓸 수 없어요.** 여러 개발자 계정을 관리하면 연결 풀을 따로 둬요.

> 💡 보충: notes의 보안 절에 나온 AppKey/AppSecret은 **우리 API**를 지키는 값이고, 여기의 .p8 키는 **Apple에 우리를 증명**하는 값이에요. .p8 키가 새면 누구나 우리 앱 사용자에게 푸시를 보낼 수 있으니, Apple 문서도 의심되면 즉시 폐기(revoke)하고 기존 HTTP/2 연결을 모두 끊으라고 해요. (→ [notes.md 「보안」](notes.md#보안-security))

(출처: [Apple: Sending notification requests to APNs](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns), [Apple: Establishing a token-based connection to APNs](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns), [Apple: Generating a remote notification](https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification))

---

## 2. FCM HTTP v1은 레거시 API와 무엇이 다른가요? 지금 FCM에서 바뀌고 있는 점은 무엇인가요?

레거시 API가 2023년 6월 20일 지원 중단되고 HTTP v1으로 옮겨야 한다는 요약은 notes에 있어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components))

**레거시 vs HTTP v1**

| | 레거시 HTTP/XMPP | HTTP v1 |
|---|---|---|
| **상태** | 2023-06-20 지원 중단, **2024-07-22부터 단계적 종료** | 현재 표준 |
| **인증** | 영구적인 **서버 키** | 서비스 계정으로 발급한 **짧은 수명의 OAuth 2.0 액세스 토큰** (scope: `https://www.googleapis.com/auth/firebase.messaging`) |
| **엔드포인트** | `fcm.googleapis.com/fcm/send` | `POST https://fcm.googleapis.com/v1/projects/<프로젝트ID>/messages:send` |
| **플랫폼별 설정** | 공통 필드 위주 | `android`, `apns`, `webpush` 블록으로 **플랫폼마다 따로** 덮어쓸 수 있어요 (예: `apns` 안에 `apns-priority`, `apns-collapse-id` 헤더) |
| **여러 기기에 한 번에** | `registration_ids`로 한 요청 | 요청 하나에 대상 **하나**. Admin SDK의 `sendEachForMulticast`가 최대 500개 대상을 받아 **각각 보내 줘요** |

**키 유출 위험이 줄어든 게 핵심이에요.** 레거시 서버 키는 한 번 새면 폐기할 때까지 계속 쓸 수 있었어요. v1의 액세스 토큰은 금방 만료되고, 서비스 계정 권한(IAM 역할)으로 누가 보낼 수 있는지 좁힐 수 있어요.

**2026년 현재 진행 중인 변화** (Firebase 문서 기준)

| 변화 | 내용 | 설계에 주는 영향 |
|---|---|---|
| **등록 토큰 → FID** | FCM이 대상 식별자를 **FCM 등록 토큰에서 Firebase 설치 ID(FID)로** 바꾸는 중이에요. 문서는 "토큰 관련 API는 모든 플랫폼에서 **지원 중단(deprecated)**"이라고 해요. 백엔드는 `token`/`tokens` 대신 `fid`/`fids`로 보내요 | `device` 테이블에 토큰 대신 FID를 저장할 칼럼이 필요해요. 전환 기간에는 둘 다 받아야 해요 |
| **InstanceId 서버 API, 기기 그룹 폐지** | 2027년 9월 29일부터 요청이 실패한다고 공지됐어요. 토픽 구독도 새 토픽 구독 API로 옮겨야 해요 | 기기 그룹(notification_key)에 의존한 설계는 개별 대상 전송으로 바꿔요 |
| **AndroidConfigV2 (프리뷰)** | Android 설정을 `priority` 값 대신 **메시지 종류**로 정해요. `RemoteNotification`(급한, 사용자에게 보이는 알림)과 `BackgroundSync`(급하지 않은 동기화)예요 | 우선순위 설계가 "high/normal"에서 "보이는 알림/백그라운드 동기화"로 바뀌어요 (→ 9번) |

> ⚠️ 검토: notes의 출처였던 Firebase FAQ에서는 레거시 API 종료 항목이 지금 빠져 있어요. 날짜(2023-06-20 지원 중단, 2024-07-22 종료 시작)는 마이그레이션 가이드 원문에 그대로 남아 있어서 그쪽으로 확인했어요. 레거시 API는 종료된 지 오래라 **새 설계에서는 고려 대상이 아니에요.**

(출처: [Firebase: Migrate from legacy FCM APIs to HTTP v1 (원문 텍스트)](https://firebase.google.com/docs/cloud-messaging/migrate-v1.md.txt), [Firebase: Migrate from Registration Tokens to FIDs](https://firebase.google.com/docs/cloud-messaging/migrate/tokens-to-fids), [Firebase: Troubleshooting & FAQ 「FCM legacy API deprecations」](https://firebase.google.com/docs/cloud-messaging/troubleshooting), [Firebase: Send a message using Admin SDK](https://firebase.google.com/docs/cloud-messaging/send/admin-sdk), [Firebase: Migrate to AndroidConfigV2](https://firebase.google.com/docs/cloud-messaging/send/v2-api))

---

## 3. 단말 토큰은 언제 바뀌거나 무효가 되나요? 죽은 토큰은 어떻게 정리하나요?

notes에는 "가입·설치할 때 토큰을 모아 `device` 테이블(1:N)에 저장한다"까지만 있어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components)) 실제로는 토큰이 **계속 바뀌고 죽기** 때문에 수집보다 **관리**가 더 중요해요.

**토큰이 무효가 되는 경우**
- 앱 삭제, 기기 초기화, 앱 데이터 삭제
- 오래 접속하지 않은 기기. FCM은 **한 달 넘게** 접속하지 않은 등록을 오래된(stale) 것으로 보고, Android는 **270일** 비활성이면 만료시켜 삭제해요. (iOS는 이런 비활성 만료가 없다고 적혀 있어요)
- 개발용(sandbox) 토큰을 운영 서버로 보내는 등 **환경이 안 맞는** 경우 (APNs `BadDeviceToken`)

**제공자가 알려 주는 신호**

| 제공자 | 응답 | 의미와 처리 |
|---|---|---|
| APNs | `410 Unregistered` | 이 토픽에서 토큰이 비활성이에요. 응답에 `timestamp`(밀리초)가 오는데, **APNs가 무효를 확인한 시각**이에요. 그 뒤로 같은 토큰이 다시 등록되지 않았다면 삭제해요 |
| APNs | `410 ExpiredToken` | 토큰이 만료됐어요 |
| APNs | `400 BadDeviceToken` | 토큰 형식이 틀렸거나 환경(개발/운영)이 안 맞아요. **환경 설정 실수일 수도 있으니** 대량으로 나오면 지우기 전에 설정부터 확인해요 |
| FCM | `404 UNREGISTERED` | 더 이상 유효하지 않아요. 문서: "앱 서버에서 지우고 더 이상 쓰지 마라" |
| FCM | `400 INVALID_ARGUMENT` | **페이로드가 완전히 정상일 때만** 토큰 문제로 봐요. 페이로드 오류도 같은 코드가 나와요 |

**`410 timestamp`가 왜 필요한가요?** 다음 경쟁 상황 때문이에요.

```
10:00  사용자가 앱 재설치 → 같은 토큰을 다시 등록 (DB: registered_at = 10:00)
09:59  APNs가 그 토큰을 무효로 판정했던 응답이 10:01에 늦게 도착
→ timestamp(09:59) < registered_at(10:00) 이므로 지우면 안 돼요
```

**권장 운영 방식 (FCM 모범 사례)**
1. 앱은 **시작할 때마다** 토큰(또는 FID)을 서버로 올리고, 서버는 `last_seen_at` 타임스탬프를 갱신해요. FCM 문서는 **한 달에 한 번** 정도 갱신이 배터리와 정확도의 균형점이고, **일주일보다 자주 할 이점은 없다**고 해요.
2. 앱이 "이미 올렸으니 생략"하면 안 돼요. 앞선 업로드가 실패했거나 서버가 지웠을 수 있어요. (FID 가이드도 같은 경고를 해요)
3. 서버는 **응답 기반으로 즉시** 지우고(위 표), 추가로 `last_seen_at`이 기준(예: 30~60일)보다 오래된 토큰을 **주기적으로 정리**해요. 그래야 FCM 할당량을 404에 낭비하지 않아요.
4. 오래된 기기는 **토픽 구독도 해제**해요. 토큰이 바뀌면(FID가 바뀌면) 토픽에 **다시 구독**해야 해요.
5. 로그아웃하면 `device` 행에서 `user_id` 연결을 끊어요. 안 그러면 공용 기기에서 **이전 사용자의 알림이 다음 사용자에게** 가요.

**`device` 테이블 보강안**

| 칼럼 | 용도 |
|---|---|
| `platform`, `provider` | ios/android/web, apns/fcm |
| `environment` | sandbox/production (APNs) |
| `app_version`, `locale`, `timezone` | 페이로드 호환성, 다국어(10번), 방해 금지 시간(7번) |
| `registered_at`, `last_seen_at` | 410 경쟁 판정, 비활성 정리 |
| `status`, `invalidated_at` | 바로 지우지 않고 비활성 표시 후 나중에 정리하면 분석과 디버깅이 쉬워요 |

(출처: [Firebase: Best practices for FCM registration management](https://firebase.google.com/docs/cloud-messaging/manage-tokens), [Firebase: FCM Error Codes](https://firebase.google.com/docs/cloud-messaging/error-codes), [Apple: Handling notification responses from APNs](https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns))

---

## 4. 알림을 "정확히 한 번" 보낼 수 있나요? 이벤트 ID와 멱등성 키로 중복을 어떻게 줄이나요?

**아니요.** 원서도 "정확히 한 번은 아니다"라고 답하고, 그 이유(보낸 직후 기록 전에 죽는 경우, 원자적이지 않은 확인)는 notes 검토에 있어요. (→ [notes.md 「중복 전송 방지」](notes.md#중복-전송-방지-deduplication)) 전달 보장 세 단계와 "최소 한 번 + 멱등성"이 기본값이라는 점은 1장 답변에 있어요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))

여기서는 **알림에서는 왜 끝까지 못 막는지**를 코드로 보여 줘요. 핵심은 마지막 구간인 **APNs·FCM·SMS 업체가 우리 트랜잭션에 참여하지 않는다**는 점이에요. "보내기"와 "보냈다고 기록하기"를 한 번에 묶을 방법이 없어요.

```python
# 워커가 "보내기"와 "기록하기" 사이에서 죽으면 무슨 일이 생기는지 비교해요.
class Provider:                      # APNs/FCM 흉내: 받은 알림 수를 셉니다
    def __init__(self): self.delivered = []
    def send(self, event_id): self.delivered.append(event_id)

class Store:                         # Redis/DB 흉내: SET NX(없을 때만 저장)를 제공해요
    def __init__(self): self.keys = {}
    def set_nx(self, key, value):
        if key in self.keys: return False
        self.keys[key] = value; return True
    def set(self, key, value): self.keys[key] = value

def worker_send_then_mark(event_id, store, apns, crash_after_send):
    """방식 A: 보내고 나서 '보냄' 표시 (최소 한 번 쪽)"""
    if store.keys.get(event_id) == "sent":
        return "skip"
    apns.send(event_id)
    if crash_after_send:
        raise RuntimeError("워커 죽음")       # ack/기록 전에 죽음 → 큐가 다시 줌
    store.set(event_id, "sent")
    return "ok"

def worker_claim_then_send(event_id, store, apns, crash_before_send):
    """방식 B: 먼저 이벤트 ID를 선점하고 보냄 (최대 한 번 쪽)"""
    if not store.set_nx(event_id, "claimed"):
        return "skip"
    if crash_before_send:
        raise RuntimeError("워커 죽음")       # 선점만 하고 못 보냄
    apns.send(event_id)
    store.set(event_id, "sent")
    return "ok"

for name, fn in [("A 보낸 뒤 기록", worker_send_then_mark),
                 ("B 선점 후 전송", worker_claim_then_send)]:
    store, apns = Store(), Provider()
    try:
        fn("evt-1", store, apns, True)       # 첫 시도: 하필 그 순간 죽음
    except RuntimeError:
        pass
    result = fn("evt-1", store, apns, False) # 큐가 같은 메시지를 다시 전달
    print(f"{name}: 재전달 처리={result}, 사용자가 받은 횟수={apns.delivered.count('evt-1')}")
```

실행 결과:
```
A 보낸 뒤 기록: 재전달 처리=ok, 사용자가 받은 횟수=2
B 선점 후 전송: 재전달 처리=skip, 사용자가 받은 횟수=0
```

**읽는 법:** 어느 순서로 해도 죽는 순간이 나쁘면 **중복(A)이나 유실(B)** 중 하나가 생겨요. notes의 원칙이 "늦어도 되지만 사라지면 안 된다"이므로 **A(최소 한 번)를 기본**으로 하고, 중복이 생기는 구간을 최대한 좁혀요.

**실무 조합**

| 장치 | 무엇을 막나요 | 방법 |
|---|---|---|
| **멱등성 키 (요청 단계)** | 트리거 서비스가 타임아웃 후 **같은 요청을 다시 보내는** 중복 | 호출자가 `Idempotency-Key`(예: UUID)를 보내고 알림 서버는 키별 첫 응답을 저장해 같은 키에 같은 응답을 돌려줘요. Stripe는 키를 최소 24시간 보관하고, 같은 키에 **다른 파라미터**가 오면 오류를 내요 |
| **이벤트 ID 선점 (워커 단계)** | 큐가 같은 메시지를 **두 워커에 주거나** 재전달하는 중복 | Redis `SET key value NX EX <초>`로 원자적으로 선점해요. "확인 후 저장"을 두 번 하면 그 사이에 경쟁이 생겨요 |
| **선점에 만료 두기** | B처럼 선점만 하고 죽어서 **영원히 안 나가는** 유실 | 선점 값에 짧은 만료(예: 처리 제한 시간)를 두고, 끝나면 `sent`로 바꾸며 긴 TTL(예: 24시간)을 줘요. 만료되면 다른 워커가 다시 가져가요 |
| **기기 쪽 합치기** | 그래도 남는 중복이 **눈에 띄는 것** | APNs `apns-collapse-id`, FCM `collapse_key`에 이벤트 ID를 넣으면 아직 전달 안 된 같은 알림을 하나로 합쳐요. 앱이 받은 이벤트 ID를 기억해 두 번째는 표시하지 않을 수도 있어요 |

> 💡 보충: 이벤트 ID는 **트리거 쪽에서 비즈니스 의미로** 만드는 게 좋아요. 예를 들어 `order-123:shipped`처럼 만들면 같은 사건이 두 번 발생해도 같은 ID가 나와요. 무작위 UUID를 알림 서버가 새로 만들면 호출자 재시도마다 ID가 달라져서 중복 제거가 안 돼요. (7장의 ID 생성기는 "새 객체"용이고, 중복 제거 키는 "같은 사건이면 같은 값"이어야 해요.)

(출처: [Stripe: Idempotent requests](https://docs.stripe.com/api/idempotent_requests), [Redis: SET 명령 (NX, EX 옵션)](https://redis.io/docs/latest/commands/set/), [Apple: Sending notification requests to APNs](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns))

---

## 5. 알림 서버가 요청을 받고 큐에 넣기 전에 죽으면 알림이 사라지나요? 알림 로그 DB는 언제 기록하나요?

**사이트 설계 그대로면 사라질 수 있어요.** notes의 그림에서 알림 로그는 **워커가** 기록해요. (→ [notes.md 「데이터 유실 방지」](notes.md#데이터-유실-방지-prevent-data-loss)) 그런데 유실이 생길 수 있는 지점은 워커 앞에도 있어요.

| 구간 | 무슨 일이 생기나요 | 대책 |
|---|---|---|
| ① 트리거 → 알림 서버 | 응답을 못 받으면 트리거는 성공인지 모름 | 트리거가 **재시도 + 멱등성 키** (→ 4번) |
| ② 알림 서버 → 큐 | 200을 돌려준 뒤 큐 저장 전에 죽으면 **조용히 사라짐** | 큐가 **저장을 확인(ack)한 뒤에** 200 응답 (Kafka `acks=all` 등) |
| ③ 트리거 DB 변경 + 알림 요청 | "주문 저장 성공, 알림 요청 실패" 같은 **반쪽 성공** | **트랜잭셔널 아웃박스** |
| ④ 큐 → 워커 → 제공자 | 처리 전에 ack하면 유실 | **보낸 뒤에** ack (→ 4번 방식 A) |

**트랜잭셔널 아웃박스(Transactional Outbox):** 트리거 서비스가 자기 DB 트랜잭션 안에서 "보낼 알림" 행을 `outbox` 테이블에 함께 넣어요. 별도 릴레이 프로세스가 이 테이블을 읽어 알림 서버나 큐로 보내고, 성공하면 표시해요. DB 커밋이 되면 알림 요청도 **언젠가는 반드시** 나가요(최소 한 번). 1장 답변에서 소개한 패턴을 알림 경로에 적용한 거예요. (→ [1장 답변 19번](../Ch1/answers.md#19-메시지-큐에서-메시지가-중복-처리되거나-유실되는-문제는-어떻게-다루나요))

**알림 로그는 상태가 바뀔 때마다 남겨요.** "보낸 것만 기록"하면 재시도할 대상을 찾을 수 없어요.

```
요청 접수 → pending  (알림 서버가 큐 저장 직후 기록)
워커 전송 → sent     (제공자가 200 응답)
실패      → error / retrying (재시도 횟수, 마지막 오류 코드)
제공자 콜백·앱 이벤트 → delivered / opened / clicked (→ 13번)
```

이 상태 흐름은 notes의 이벤트 추적 그림(start → pending → sent → deliver → click)과 같아요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components))

**로그 DB 선택:** 쓰기가 압도적으로 많고, `notification_id`로 조회하고, 오래된 건 지워도 되는 데이터예요. Cassandra 같은 **쓰기 최적화 저장소 + TTL**이 잘 맞아요. 6장의 쓰기 경로(커밋 로그 → 멤테이블 → SSTable)가 이런 부하를 위한 구조예요. (→ [6장 notes 4.1](../Ch6/notes.md#41-쓰기-경로-write-path--cassandra-구조-기반))

(출처: [microservices.io: Transactional outbox](https://microservices.io/patterns/data/transactional-outbox.html))

---

## 6. 제3자 서비스가 실패하면 어떤 오류는 재시도하고 어떤 오류는 버리나요? 재시도 큐와 DLQ는 어떻게 구성하나요?

notes에는 "실패하면 재시도 큐에 넣고, 계속 실패하면 개발자에게 경고"까지 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components)) 지수 백오프와 지터의 원리는 4장 답변에 있어요. (→ [4장 답변 15번](../Ch4/answers.md#15-클라이언트는-처리율-제한에-어떻게-대응해야-하나요-재시도-백오프-지터))

**가장 중요한 원칙: 모든 실패를 재시도하면 안 돼요.** 죽은 토큰에 계속 보내면 할당량만 낭비하고, Apple 문서는 `BadDeviceToken` 같은 오류가 많으면 **APNs가 연결을 더 빨리 끊는다**고 경고해요.

```python
import random

# (제공자, HTTP 상태, reason) → 무엇을 할지. APNs·FCM 공식 문서의 권고를 옮겼어요.
def classify(provider, status, reason=None):
    if status == 200:
        return "성공"
    if provider == "apns":
        if status == 410 or reason == "BadDeviceToken":
            return "토큰 비활성화, 재시도 안 함"
        if status == 429:
            return "같은 기기에 너무 자주 보냄 → 지연 후 재시도"
        if status >= 500:
            return "재시도 (Apple 문서: 15분 뒤부터, 백오프)"
        return "재시도 안 함 → DLQ (reason 보고 요청·자격 증명 수정)"
    if provider == "fcm":
        if status == 404:
            return "토큰 비활성화, 재시도 안 함"
        if status == 429:
            return "Retry-After만큼 대기 (없으면 60초) 후 재시도"
        if status >= 500:
            return "지수 백오프 + 지터로 재시도 (최소 10초)"
        return "재시도 안 함 → DLQ (요청·자격 증명 수정)"
    return "알 수 없음 → DLQ"

cases = [("apns", 200), ("apns", 410, "Unregistered"), ("apns", 400, "BadDeviceToken"),
         ("apns", 413, "PayloadTooLarge"), ("apns", 429, "TooManyRequests"),
         ("apns", 503, "ServiceUnavailable"), ("fcm", 404, "UNREGISTERED"),
         ("fcm", 401, "THIRD_PARTY_AUTH_ERROR"), ("fcm", 429, "QUOTA_EXCEEDED"),
         ("fcm", 503, "UNAVAILABLE")]
for c in cases:
    reason = c[2] if len(c) > 2 else ""
    print(f"{c[0]:4} {c[1]} {reason:22} → {classify(*c)}")

# 백오프 일정: 최소 10초에서 2배씩, 상한 15분, 지터, 누적 60분을 넘기면 포기(DLQ)
def schedule(base=10, factor=2, cap=900, give_up_after=3600, seed=7):
    rnd, total, n, out = random.Random(seed), 0, 0, []
    while True:
        ceiling = min(cap, base * factor ** n)
        wait = rnd.uniform(base, ceiling) if ceiling > base else base
        if total + wait > give_up_after:
            return out
        total += wait; n += 1
        out.append((round(wait), round(total)))

plan = schedule()
print("(대기 초, 누적 초):", plan)
print(f"{len(plan)}번 재시도한 뒤 DLQ로 이동")
```

실행 결과 (`seed=7`로 고정했어요. 지터라서 시드를 바꾸면 값이 달라져요):
```
apns 200                        → 성공
apns 410 Unregistered           → 토큰 비활성화, 재시도 안 함
apns 400 BadDeviceToken         → 토큰 비활성화, 재시도 안 함
apns 413 PayloadTooLarge        → 재시도 안 함 → DLQ (reason 보고 요청·자격 증명 수정)
apns 429 TooManyRequests        → 같은 기기에 너무 자주 보냄 → 지연 후 재시도
apns 503 ServiceUnavailable     → 재시도 (Apple 문서: 15분 뒤부터, 백오프)
fcm  404 UNREGISTERED           → 토큰 비활성화, 재시도 안 함
fcm  401 THIRD_PARTY_AUTH_ERROR → 재시도 안 함 → DLQ (요청·자격 증명 수정)
fcm  429 QUOTA_EXCEEDED         → Retry-After만큼 대기 (없으면 60초) 후 재시도
fcm  503 UNAVAILABLE            → 지수 백오프 + 지터로 재시도 (최소 10초)
(대기 초, 누적 초): [(10, 10), (13, 23), (15, 38), (56, 93), (21, 114), (176, 290), (240, 531), (62, 592), (462, 1054), (43, 1097), (396, 1493), (72, 1565), (91, 1656), (388, 2044), (746, 2790), (120, 2910), (209, 3119)]
17번 재시도한 뒤 DLQ로 이동
```

**문서별 권고 요약**

| 제공자 | 재시도 안 함 | 재시도 |
|---|---|---|
| **APNs** | `BadDeviceToken`, `DeviceTokenNotForTopic`, `Forbidden`, `ExpiredToken`, `Unregistered`, `PayloadTooLarge`. 그 밖의 4xx는 `reason`을 보고 **고친 뒤** 보내요 | `TooManyRequests`는 지연 후. 5xx는 "**15분 뒤부터** 재시도할 수 있고 백오프를 써도 된다" |
| **FCM** | 400, 401, 403, 404 | 429는 `retry-after`만큼(없으면 **60초**). 5xx는 지수 백오프 + 지터. 실패 후 **최소 10초** 기다리고, 요청 타임아웃도 최소 10초 |

> 💡 보충: APNs `429`에는 의미가 다른 두 가지가 있어요. `TooManyRequests`는 **같은 기기에** 너무 자주 보낸 것이고, `TooManyProviderTokenUpdates`는 **JWT를 너무 자주 갱신한** 우리 버그예요(→ 1번). 후자는 재시도가 아니라 코드를 고쳐야 해요. FCM 오류 코드 문서는 `UNAVAILABLE` 예시로 "1초, 2초, 4초"를 들지만, 대규모 전송 가이드는 "최소 10초"를 권해요. 대량 발송이라면 **더 보수적인 10초**를 따르는 게 안전해요.

**재시도 큐와 DLQ 구성**

```
[iOS PN 큐] → 워커 ──성공──→ 알림 로그: sent
                 │
                 ├─ 재시도 가능 → [지연 재시도 큐] (대기 후 원래 큐로)
                 │                 시도 횟수·다음 시각을 메시지에 기록
                 ├─ 재시도 불가 / 한도 초과 → [DLQ] → 경보 + 사람이 확인 후 재처리(redrive)
                 └─ 토큰 무효 → device 테이블 비활성화 (DLQ로 보내지 않음)
```

- **지연 큐:** Amazon SQS의 지연 큐·메시지 타이머는 **최대 15분**까지만 지연돼요. 더 길게 기다려야 하면 EventBridge Scheduler나 직접 만든 예약 저장소(→ 16번)를 써요.
- **DLQ 설정:** SQS는 `maxReceiveCount`(받아 간 횟수 한도)를 넘은 메시지를 DLQ로 옮겨요. 문서는 일시적 오류를 견디도록 이 값을 **충분히 크게** 두고, 표준 큐에서는 DLQ로 옮겨도 원래 큐에 넣은 시각이 유지되니 **DLQ 보관 기간을 원래 큐보다 길게** 잡으라고 해요.
- **포기 기준은 시간으로도 둬요.** FCM 가이드는 60분 동안 백오프해도 실패하면 오류 분류가 잘못됐거나 FCM 장애라서 재시도가 오히려 상황을 악화시킬 수 있다고 해요. "1시간 뒤 도착한 할인 알림"은 차라리 안 가는 게 나을 수도 있어요. 알림의 **유효 기간(TTL)**을 넘으면 재시도하지 말고 버려요. (→ 9번)
- **채널 전체가 죽으면** 개별 재시도 대신 **서킷 브레이커**로 그 채널 워커를 잠시 멈추고 큐에 쌓아 둬요. notes가 말한 "채널별 큐 분리"의 효과가 여기서 나와요. (→ [notes.md 「개선된 설계」](notes.md#개선된-설계-improved-design))

(출처: [Apple: Handling notification responses from APNs](https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns), [Firebase: FCM Error Codes](https://firebase.google.com/docs/cloud-messaging/error-codes), [Firebase: Best practices when sending FCM messages at scale](https://firebase.google.com/docs/cloud-messaging/scale-fcm), [AWS: Amazon SQS delay queues](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-delay-queues.html), [AWS: Using dead-letter queues in Amazon SQS](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html))

---

## 7. 알림 설정은 `opt_in` 하나로 충분한가요? 카테고리, 방해 금지 시간, 법 규제는 어떻게 반영하나요?

원서의 설정 테이블(`user_id`, `channel`, `opt_in`)과 "보내기 전에 반드시 확인"은 notes에 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components)) 실제 서비스에는 **채널 하나당 켜고 끄기**로는 부족해요.

**필요한 축**

| 축 | 예 | 이유 |
|---|---|---|
| **카테고리** | 보안(OTP, 로그인 경고), 거래(주문·배송), 소셜(댓글), 마케팅 | 사용자는 "마케팅만 끄고 배송 알림은 받고 싶어요". 보안 알림은 **끌 수 없게** 하기도 해요 |
| **채널** | push, sms, email | 원서의 축 |
| **방해 금지 시간** | 22:00~08:00 | 사용자 **현지 시간** 기준이어야 해요 (`device.timezone` 또는 프로필) |
| **동의 근거** | 동의 시각, 경로, 문구 버전 | 분쟁이 생기면 "언제 무엇에 동의했는지"를 증명해야 해요 |

```
notification_setting(user_id, category, channel, opt_in, updated_at)
user_consent(user_id, type='marketing'|'marketing_night', granted_at, source, terms_version)
```

**한국 법 규제 (영리 목적 광고성 정보)**
- 정보통신망법 제50조 제3항: **오후 9시부터 다음 날 오전 8시까지** 전자적 전송매체로 광고를 보내려면 일반 광고 동의와 **별도로 사전 동의**를 받아야 해요. 다만 시행령 제61조가 정한 매체(**전자우편**)는 예외예요.
- 같은 조 제4항: 광고에는 **전송자 명칭·연락처**와 **수신 거부 방법**을 밝혀야 해요.
- KISA의 「불법스팸 방지를 위한 정보통신망법 안내서」는 **앱 푸시 광고**도 다뤄요. 보도에 따르면 2026년 3월 개정판은 앱 푸시 광고를 거부할 때 **로그인 같은 복잡한 절차를 요구할 수 없고** 광고 화면에서 거부 화면으로 바로 이동하게 해야 한다고 했고, 11월 개정판은 로그인·로그아웃 상태별 거부 방법 예시를 더했어요.
- 즉 **광고성 푸시·문자는 법적으로 "방해 금지 시간"이 강제**되고, 거래·보안 알림은 광고가 아니라서 이 규정의 대상이 아니에요. 그래서 카테고리 구분이 필수예요.

> 💡 보충: 이 조항들은 개정이 잦아요. 실제 서비스에 적용할 때는 국가법령정보센터의 현행 조문과 KISA 최신 안내서를 확인하고, 법무 검토를 받는 게 좋아요.

**판단 로직 예시** (보안은 항상, 마케팅은 현지 야간이면 보류, 야간 별도 동의가 있으면 허용)

```python
from datetime import datetime, time, timedelta
from zoneinfo import ZoneInfo

QUIET_START, QUIET_END = time(21, 0), time(8, 0)     # 21:00 ~ 다음 날 08:00 (한국 야간 광고 기준과 같게)

def in_quiet(t):
    return t >= QUIET_START or t < QUIET_END

def decide(now_utc, user, category, channel):
    """보낼지, 언제 보낼지 결정해요. category: 'security' | 'transactional' | 'marketing'"""
    pref = user["prefs"].get((category, channel), False)
    if not pref:
        return "보내지 않음 (수신 거부)"
    if category == "security":                         # OTP·보안 경고는 방해 금지 시간에도 보냄
        return "즉시"
    local = now_utc.astimezone(ZoneInfo(user["tz"]))
    if category == "marketing" and in_quiet(local.time()):
        if user.get("night_ads_opt_in"):              # 야간 광고 별도 동의가 있으면 허용
            return "즉시 (야간 별도 동의)"
        nxt = local.replace(hour=8, minute=0, second=0, microsecond=0)
        if local.time() >= QUIET_START:
            nxt += timedelta(days=1)
        return f"보류 → 현지 {nxt:%m-%d %H:%M} ({nxt.astimezone(ZoneInfo('UTC')):%H:%M} UTC)에 발송"
    return "즉시"

now = datetime(2026, 12, 14, 13, 30, tzinfo=ZoneInfo("UTC"))   # 서울 22:30, 뉴욕 08:30
users = {
    "seoul":   {"tz": "Asia/Seoul",       "prefs": {("marketing", "push"): True, ("security", "sms"): True}},
    "newyork": {"tz": "America/New_York", "prefs": {("marketing", "push"): True}},
    "seoul_night_ok": {"tz": "Asia/Seoul", "night_ads_opt_in": True, "prefs": {("marketing", "push"): True}},
    "opted_out": {"tz": "Asia/Seoul", "prefs": {("marketing", "push"): False}},
}
for name, cat, ch in [("seoul", "marketing", "push"), ("seoul", "security", "sms"),
                      ("newyork", "marketing", "push"), ("seoul_night_ok", "marketing", "push"),
                      ("opted_out", "marketing", "push")]:
    print(f"{name:15} {cat:9} {ch:4} → {decide(now, users[name], cat, ch)}")
```

실행 결과:
```
seoul           marketing push → 보류 → 현지 12-15 08:00 (23:00 UTC)에 발송
seoul           security  sms  → 즉시
newyork         marketing push → 즉시
seoul_night_ok  marketing push → 즉시 (야간 별도 동의)
opted_out       marketing push → 보내지 않음 (수신 거부)
```

**설계 포인트**
- **같은 UTC 시각이라도** 서울은 야간, 뉴욕은 아침이에요. 대상자를 시간대별로 나눠 보내야 해요. (→ 16번)
- 보류된 알림은 버리지 말고 **예약 저장소**에 넣어요. (→ 16번)
- 설정은 거의 모든 알림에서 읽으니 **캐시**해요. 단, 수신 거부는 **바로 반영**돼야 하니 설정이 바뀌면 캐시를 지워요. (Yahoo는 이메일 수신 거부를 2일 안에 반영하라고 요구해요 → 11번)
- 확인 위치는 **두 곳**이 안전해요. 알림 서버가 요청을 받을 때 1차로 걸러 큐 낭비를 줄이고, 예약·재시도로 늦게 나가는 알림은 워커가 **보내기 직전에 다시** 확인해요. 그 사이에 수신 거부했을 수 있기 때문이에요.

(출처: [국가법령정보센터: 정보통신망법 제50조](https://www.law.go.kr/법령/정보통신망이용촉진및정보보호등에관한법률/제50조), [국가법령정보센터: 정보통신망법 시행령 제61조](https://www.law.go.kr/법령/정보통신망이용촉진및정보보호등에관한법률시행령/제61조), [바이라인네트워크: 불법스팸 막는 사업자 의무 구체화…KISA, 안내서 개정 (2026-11)](https://byline.network/2026/11/30-628/), [보안뉴스: '혜택 알림'이라면서 광고 동의 유도?... 불법 스팸 안내서 발간 (2026-03)](https://www.boannews.com/news/articleView.html?idxno=142460))

---

## 8. 사용자별 알림 빈도 제한(frequency capping)은 어떻게 구현하나요? 4장의 처리율 제한과 무엇이 다른가요?

notes에는 "한 사용자가 받는 알림 빈도에 상한을 둔다, 너무 많으면 알림을 꺼 버린다"까지 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components)) 알고리즘 자체(이동 윈도, Redis 원자 연산)는 4장 답변을 그대로 쓰면 돼요. (→ [4장 답변 5번](../Ch4/answers.md#5-이동-윈도-로그와-이동-윈도-카운터는-경계-문제를-어떻게-해결하나요-정확도와-메모리는-어떻게-다른가요), [7번](../Ch4/answers.md#7-분산-환경에서-경쟁-조건은-왜-생기고-redisincr-lua-스크립트-정렬-집합로-어떻게-막나요))

**무엇이 다른가요?**

| | 4장 처리율 제한 | 알림 빈도 제한 |
|---|---|---|
| **보호 대상** | **우리 서버** (과부하·남용) | **받는 사람** (피로감, 수신 거부) |
| **키** | 호출자 (API 키, IP, 사용자 ID) | **수신자** × 카테고리 (× 채널) |
| **기간** | 초·분 단위 | 시간·일·주 단위 (예: 마케팅 하루 2건, 주 5건) |
| **넘으면** | 429로 거절 | **버리기, 미루기, 묶기** 중 고름 |
| **예외** | 거의 없음 | 보안·거래 알림은 **제외**해요. OTP가 막히면 로그인이 안 돼요 |

**넘었을 때 처리 방법**

| 처리 | 언제 | 예 |
|---|---|---|
| **버리기** | 가치가 시간과 함께 사라지는 알림 | 오늘의 추천 |
| **미루기** | 내용은 유효한데 지금은 많을 때 | 다음 윈도로 예약 (→ 16번) |
| **묶기(digest)** | 같은 종류가 연달아 올 때 | "댓글 1개 × 10번" 대신 "새 댓글 10개" 한 번. 몇 분 동안 모았다가 하나로 보내요 |
| **우선순위로 고르기** | 한도 안에서 무엇을 보낼지 | 하루 2건 한도면 점수가 높은 캠페인 2개만 |

**구현 위치:** 알림 서버(요청 시점)에서 세면 **나중에 실패하거나 취소된 알림도** 한도를 써 버려요. 정확히 하려면 워커가 **실제로 보내기 직전에** 세고, 보냈을 때만 확정해요. 대신 4장의 분산 경쟁 문제(→ 4장 7번)를 신경 써야 해요. 실무에서는 "대략 맞으면 된다"고 보고 요청 시점에서 세는 경우도 많아요. 사용자 경험용 제한이라 1~2건 오차는 큰 문제가 아니기 때문이에요.

> 💡 보충: 제공자 쪽에도 기기별 한도가 있어요. FCM은 Android 기기 하나에 **분당 240건, 시간당 5,000건**까지 보낼 수 있고, 접기 가능(collapsible) 메시지는 기기당 **20건 버스트, 3분에 1건 충전**으로 제한해요. iOS는 APNs 한도를 넘으면 오류를 돌려줘요. 우리 빈도 제한은 이보다 훨씬 낮게 잡으니 보통 문제가 안 되지만, 채팅처럼 한 기기에 많이 보내는 서비스는 알아 둬야 해요. (출처: [Firebase: FCM Throttling and Quotas](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas))

---

## 9. OTP와 마케팅 알림을 같은 큐에 넣어도 되나요? 우선순위와 만료 시간(TTL)은 어떻게 다루나요?

**넣으면 안 돼요.** notes는 큐를 **채널별로** 나눠서 SMS 장애가 이메일에 번지지 않게 해요. (→ [notes.md 「개선된 설계」](notes.md#개선된-설계-improved-design)) 같은 이유로 **같은 채널 안에서도 급한 것과 대량인 것**을 나눠야 해요. 오후 6시에 500만 건짜리 마케팅 이메일이 큐에 들어간 직후의 비밀번호 재설정 메일이 그 뒤에 줄 서면 안 되니까요.

**큐를 나누는 두 번째 축: 우선순위**

| 등급 | 예 | 큐·워커 | TTL |
|---|---|---|---|
| **P0 긴급** | OTP, 보안 경고, 결제 실패 | 전용 큐 + 전용 워커 (마케팅 부하와 격리) | 짧게 (OTP 유효 시간, 예: 3~5분) |
| **P1 거래** | 주문·배송 상태, 채팅 | 일반 큐 | 수 시간 |
| **P2 대량** | 마케팅, 추천, 다이제스트 | 대량 큐. 속도를 일부러 제한하고(→ 14번) 뒤로 미뤄져도 돼요 | 캠페인 종료 시각 |

- **큐 하나에 우선순위 필드**를 두는 방식보다 **큐를 물리적으로 나누는 방식**이 안전해요. 우선순위 큐도 결국 워커가 꺼내 가는 속도는 같아서, 대량 작업이 워커를 다 차지하면 급한 것도 늦어져요.
- 같은 SMS 업체를 쓰면 **업체의 전송 한도**를 마케팅이 다 쓸 수 있어요. 급한 쪽에 할당량을 따로 떼어 두거나 다른 업체·발신 번호를 써요. (→ 12번)

**제공자 쪽 우선순위와 TTL도 맞춰야 해요**

| | 우선순위 | 만료 |
|---|---|---|
| **APNs** | `apns-priority: 10`(즉시) / `5`(전력 상황 고려, 묶여서 늦게 올 수 있음) / `1` | `apns-expiration`. `0`이면 한 번만 시도, 그 외에는 이 시각까지 저장(최대 30일 이하) |
| **FCM (Android)** | `high`: 잠든 기기도 깨워요 / `normal`: 기본값, **잠자기(Doze) 모드에서는 늦어질 수 있어요** | `ttl` 0~2,419,200초(**28일**). 안 주면 기본 4주 |
| **FCM AndroidConfigV2** | 우선순위 필드 대신 `RemoteNotification`(급함, Doze 우회) / `BackgroundSync`(늦어도 됨) | 위와 같음 |

**주의할 점**
- FCM은 high 우선순위 메시지가 **사용자에게 보이는 알림으로 이어지지 않으면** 우선순위를 **낮출 수 있다**고 해요. 사용자가 앱 알림 권한을 꺼 둔 경우도 낮춰요. "다 high로 보내면 빠르겠지"는 통하지 않아요.
- APNs도 우선순위 5와 1 알림은 **묶여서 한꺼번에** 전달될 수 있다고 해요.
- **TTL은 반드시 넣어요.** 기본값(FCM 4주)이면 한 달 동안 꺼져 있던 기기가 켜지자마자 "오늘 자정까지 50% 할인", "인증번호 123456"을 받을 수 있어요. 우리 큐의 재시도도 같은 TTL을 넘으면 멈춰요. (→ 6번)

(출처: [Firebase: Set and manage Android message priority](https://firebase.google.com/docs/cloud-messaging/android-message-priority), [Firebase: Set the lifespan of a message](https://firebase.google.com/docs/cloud-messaging/customize-messages/setting-message-lifespan), [Firebase: Migrate to AndroidConfigV2](https://firebase.google.com/docs/cloud-messaging/send/v2-api), [Apple: Sending notification requests to APNs](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns))

---

## 10. 알림 템플릿과 다국어(i18n)는 어떻게 관리하나요?

원서의 템플릿 예시(`[ITEM NAME] is back — only until [DATE]`)와 장점(일관성, 오류 감소)은 notes에 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components))

**템플릿 저장 구조**

```
template(template_id, version, channel, locale, title, body, status=draft|active, created_by)
  예) order_shipped, v3, push, ko-KR, "배송 시작", "{item}이(가) 출발했어요."
      order_shipped, v3, push, en-US, "Shipped", "Your {item} is on its way."
```

- **트리거는 템플릿 ID와 변수만** 보내요(`order_shipped`, `{item: "..."}`). 문구는 알림 시스템이 관리해요. 그래야 기획자가 배포 없이 문구를 바꾸고, 모든 서비스의 말투가 같아져요.
- **버전을 남겨요.** 알림 로그에 `template_id + version`을 기록해야 "이 사용자가 정확히 어떤 문구를 받았나"를 나중에 확인할 수 있어요. 문구를 바꿨더니 클릭률이 어떻게 변했는지 비교(A/B 테스트)할 때도 필요해요.
- **채널마다 따로** 만들어요. 푸시는 짧게(APNs·FCM 페이로드 4KB 제한, 화면에서 잘림), SMS는 글자 수가 곧 비용, 이메일은 HTML + 텍스트 버전이 필요해요.

**다국어에서 자주 틀리는 것**

| 문제 | 예 | 해결 |
|---|---|---|
| **언어 선택** | 기기 언어? 앱 설정 언어? | 우선순위를 정해요: 사용자가 앱에서 고른 언어 → 기기 locale → 기본값. 없는 locale은 `ko-KR → ko → en` 순으로 **대체(fallback)** |
| **복수형** | "1 new messages" | 언어마다 복수형 규칙이 달라요. ICU MessageFormat의 `plural` 같은 방식을 써요 (`{n, plural, one {# message} other {# messages}}`) |
| **어순** | 변수 위치를 문자열 붙이기로 고정 | 문장 전체를 템플릿으로 두고 변수 이름으로 넣어요 |
| **조사** | "{item}이 출발" | 한국어는 받침에 따라 이/가가 달라요. "(이)가"로 쓰거나 조사 처리 함수를 둬요 |
| **날짜·시간** | "12/1"이 1월 12일? 12월 1일? | 받는 사람 locale과 **시간대**로 서식을 정해요 |

**서버에서 번역할까, 기기에서 번역할까?**
- **서버 렌더링:** 위 구조처럼 서버가 완성된 문장을 보내요. 문구를 바로 바꿀 수 있어요. 대신 서버가 사용자의 언어를 알아야 해요.
- **기기 렌더링:** APNs는 `title-loc-key`, `loc-key`와 인자(`loc-args`)를 보내면 앱 번들의 `Localizable.strings`에서 문장을 찾아 표시해요. FCM도 `title_loc_key`, `body_loc_key`를 지원해요. 기기 언어를 그대로 따르지만 **앱을 업데이트해야** 문구를 바꿀 수 있어요.
- 마케팅처럼 자주 바뀌는 문구는 서버, 시스템 알림처럼 고정된 문구는 기기 방식이 잘 맞아요.

> 💡 보충: 변수에 사용자 입력(닉네임, 댓글 내용)이 들어가면 이메일 HTML에서는 **이스케이프**해야 해요. 안 하면 다른 사용자가 보낸 HTML·스크립트가 메일 본문에 그대로 들어가요. 푸시·SMS는 길이를 넘기면 **잘라서** 넣어요.

(출처: [Apple: Generating a remote notification](https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification), [Firebase: Localize Messages](https://firebase.google.com/docs/cloud-messaging/customize-messages/localize-messages), [ICU User Guide: Formatting Messages](https://unicode-org.github.io/icu/userguide/format_parse/messages/))

---

## 11. 이메일이 스팸함에 가지 않게 하려면 무엇이 필요한가요? (SPF, DKIM, DMARC, 대량 발신자 요건)

notes에는 "SendGrid, Mailchimp 같은 상용 서비스를 쓴다"까지만 있어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components)) 상용 서비스를 써도 **우리 도메인 설정**이 없으면 메일이 스팸함으로 가요.

**세 가지 인증**

| | 무엇을 증명하나요 | 어디에 설정하나요 |
|---|---|---|
| **SPF** (RFC 7208) | "이 IP는 우리 도메인 메일을 보내도 되는 서버다" | 우리 도메인 DNS TXT에 허용 서버 목록 (예: `include:sendgrid.net`) |
| **DKIM** (RFC 6376) | "이 메일은 우리 도메인이 서명했고 중간에 바뀌지 않았다" | 발송 서비스가 비밀 키로 서명, 공개 키는 우리 DNS에 |
| **DMARC** (RFC 9989, 2026년 5월에 RFC 7489 대체) | "SPF나 DKIM이 **From 주소의 도메인과 일치(정렬)**해야 한다. 실패하면 이렇게 처리해라(`none`/`quarantine`/`reject`)" | `_dmarc.우리도메인` TXT |

SPF·DKIM만으로는 "발송 서버의 도메인"을 증명할 뿐, 사용자가 보는 **From 주소**와 같다는 보장이 없어요. DMARC가 이 둘을 묶어요.

**대형 메일 업체의 대량 발신자 요건**

| | Gmail (2024-02-01부터) | Yahoo | Outlook.com (2025-05-05부터) |
|---|---|---|---|
| **기준** | 하루 5,000통 넘게 | 대량 발신자 | 하루 5,000통 넘게 |
| **인증** | SPF **와** DKIM, DMARC(`p=none`도 가능), From 도메인 정렬 | SPF와 DKIM, DMARC(`p=none` 이상) 통과 | SPF와 DKIM 통과, DMARC(`p=none` 이상), 정렬 |
| **수신 거부** | 마케팅 메일은 **원클릭 수신 거부** | 원클릭 수신 거부, **2일 안에 반영** | 필수는 아니고 "추가 권장 사항"으로 동작하는 수신 거부 링크 |
| **스팸 신고율** | 0.3% 미만 유지, 0.1% 미만 권장 | 0.3% 미만 | - |

- 모든 발신자에게도 Gmail은 SPF 또는 DKIM, 정상 정방향·역방향 DNS(PTR), **TLS 전송**을 요구해요.
- Outlook은 요건을 지키지 않은 대량 메일을 먼저 **정크 폴더**로 보내고, 계속되면 `550 5.7.515` 오류로 거부할 수 있다고 했어요.

**원클릭 수신 거부 (RFC 8058)**

```
List-Unsubscribe: <https://example.com/unsub?u=abc123>, <mailto:unsub@example.com>
List-Unsubscribe-Post: List-Unsubscribe=One-Click
```

- 메일 앱의 "구독 취소" 버튼을 누르면 메일 업체가 이 HTTPS 주소로 **POST**를 보내요. 우리는 로그인이나 확인 페이지 없이 바로 처리해야 해요.
- 두 헤더는 **DKIM 서명 범위에 포함**돼야 해요. 서명이 없으면 메일 업체는 원클릭을 제공하지 않아야 한다고 RFC가 정해요.
- 이 요청은 7번의 **설정 테이블**에 바로 반영돼야 해요.

**인증 말고도 필요한 것**
- **반송(bounce) 처리:** 존재하지 않는 주소(하드 바운스)와 스팸 신고는 발송 서비스의 웹훅으로 받아 **억제 목록(suppression list)**에 넣고 다시 보내지 않아요. 계속 보내면 평판이 떨어져요.
- **스트림 분리:** 거래 메일(비밀번호 재설정)과 마케팅 메일을 **다른 서브도메인이나 IP**로 보내면, 마케팅 신고율이 올라가도 거래 메일 도달률이 덜 흔들려요. 9번의 "큐 분리"와 같은 생각이에요.
- **IP 워밍업:** 새 전용 IP로 갑자기 대량 발송하면 의심받아요. 발송 서비스들은 며칠~몇 주에 걸쳐 양을 늘리라고 안내해요.

(출처: [Google: Email sender guidelines](https://support.google.com/a/answer/81126), [Yahoo Sender Hub: Best Practices](https://senders.yahooinc.com/best-practices/), [Microsoft: Outlook's new requirements for high-volume senders](https://techcommunity.microsoft.com/blog/microsoftdefenderforoffice365blog/strengthening-email-ecosystem-outlooks-new-requirements-for-high%E2%80%90volume-senders/4399730), [RFC 8058](https://www.rfc-editor.org/rfc/rfc8058.html), [RFC 7208 (SPF)](https://www.rfc-editor.org/rfc/rfc7208.html), [RFC 6376 (DKIM)](https://www.rfc-editor.org/rfc/rfc6376.html), [RFC 9989 (DMARC)](https://www.rfc-editor.org/rfc/rfc9989.html))

---

## 12. SMS 발송에서는 무엇을 고려해야 하나요? 업체 장애와 전송 결과 확인은 어떻게 하나요?

notes에는 "Twilio, Nexmo(현 Vonage) 같은 제3자 서비스를 쓴다"까지 있어요. (→ [notes.md 「구성요소」](notes.md#구성요소-components))

**SMS가 푸시·이메일과 다른 점**

| 특징 | 설계에 주는 영향 |
|---|---|
| **건당 비용**이 있어요 (국가·통신사마다 다름) | 같은 내용이면 푸시를 먼저 시도하고 SMS는 **대체 채널**로 써요. 중복 발송(→ 4번)이 곧 돈이에요 |
| **나라마다 규제**가 달라요 | 예: 미국은 일반 10자리 번호(10DLC)로 기업 문자(A2P)를 보내려면 **브랜드·캠페인 등록**이 필요해요. Twilio는 2023년 9월 1일부터 미등록 10DLC 메시지를 **전부 차단**했어요 |
| **결과가 늦게, 불완전하게** 와요 | 아래 "전송 결과" 참고 |
| 길이 제한, 문자셋에 따라 분할 | 한글 등은 한 통에 들어가는 글자 수가 적어 여러 건으로 나뉘고 비용이 늘어요 (구체적 한도는 업체 문서 확인) |

**전송 결과 확인 (Twilio 기준)**

| 상태 | 의미 |
|---|---|
| `queued` | 요청 접수, 보낼 차례를 기다리는 중 |
| `sending` | Twilio가 통신사로 넘기는 중 |
| `sent` | **가장 가까운 통신사가 받았음.** 사용자에게 도착했다는 뜻은 아니에요 |
| `delivered` | 통신사로부터 **전달 확인**을 받음 |
| `undelivered` | 통신사가 **전달 실패**를 알려 옴 |
| `failed` | 아예 나가지 못함 |

- 결과는 **상태 콜백(StatusCallback) 웹훅**으로 비동기로 와요. 알림 로그를 이 콜백으로 갱신해요. (→ 5번)
- Twilio 문서는 콜백이 네트워크 지연 때문에 **순서가 뒤바뀌어 올 수 있다**고 경고해요. `delivered` 다음에 `sent`가 와도 상태를 되돌리면 안 돼요. 상태에 순위를 매겨 **앞으로만** 바꿔요. (→ 15번)
- 콜백 요청은 **서명을 검증**해요(Twilio SDK의 검증 기능 사용). 아니면 누구나 가짜 "delivered"를 보낼 수 있어요.

**업체 장애 대비 (다중 업체 구성)**
- 업체를 **2곳 이상** 계약하고, 워커 앞에 **라우터**를 둬요: 국가·비용·최근 성공률로 업체를 고르고, 한 곳의 오류율이 오르면 서킷 브레이커로 다른 곳으로 넘겨요.
- notes가 강조한 "제3자 서비스를 쉽게 붙이고 떼는 구조"가 바로 이거예요. 워커는 `send_sms(to, text)` 같은 **공통 인터페이스**만 알고, 업체별 차이는 어댑터가 맡아요. (→ [notes.md 「핵심 정리」](notes.md#핵심-정리))
- 업체를 바꿔 다시 보낼 때는 **중복**에 주의해요. 첫 업체가 타임아웃이었을 뿐 실제로는 보냈을 수 있어요. OTP라면 새 코드를 만들어 다시 보내고 이전 코드는 무효로 하는 식으로 중복을 무해하게 만들어요.

(출처: [Twilio: Message resource 「Message Status values」](https://www.twilio.com/docs/messaging/api/message-resource), [Twilio: Track the message status of outbound messages](https://www.twilio.com/docs/messaging/guides/track-outbound-message-status), [Twilio Error 30034: Message from an Unregistered Number](https://www.twilio.com/docs/api/errors/30034))

---

## 13. 열람률과 클릭률은 어떻게 측정하나요? 이메일 열람 추적은 믿을 만한가요?

이벤트 상태 흐름(start → pending → sent → deliver → click / unsubscribe)과 분석 서비스 연동은 notes에 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components))

**채널별로 측정 방법이 달라요**

| 채널 | 도착(delivered) | 열람(open) | 클릭(click) |
|---|---|---|---|
| **푸시** | APNs·FCM 응답 200은 "**접수**"일 뿐이에요. FCM은 Android 전달 데이터를 BigQuery로 내보내는 기능이 있어요(앱에서 켜야 함) | 사용자가 알림을 **눌러 앱이 열릴 때** 앱이 `notification_id`와 함께 이벤트를 보내요 | 열람과 같거나, 알림 안의 버튼(액션) 이벤트 |
| **SMS** | 통신사 전달 확인 (→ 12번) | 측정 불가 | 문자 속 링크를 **추적용 단축 URL**로 |
| **이메일** | 수신 서버가 받았는지 (반송 아님) | 본문의 1×1 **추적 픽셀** 이미지가 로드되면 | 링크를 **추적용 리디렉트 URL**로 바꿔서 |

**클릭 추적은 8장의 단축 URL 리디렉션과 같은 구조예요.** `https://t.example.com/c/<토큰>` → 서버가 클릭을 기록하고 원래 URL로 302 리디렉트해요. 캐시 때문에 클릭이 빠지지 않게 하는 방법과 대규모 클릭 집계는 8장 답변에 있어요. (→ [8장 답변 2번](../Ch8/answers.md#2-301을-쓰면-브라우저-캐시-때문에-클릭-분석이나-목적지-변경이-불가능해지나요-cache-control로-어떻게-조절하나요), [17번](../Ch8/answers.md#17-클릭-분석클릭-수-유입-경로-순-방문자을-대규모로-모으려면-어떻게-하나요))

**이메일 열람률은 믿기 어려워요**
- Apple의 **메일 개인정보 보호(Mail Privacy Protection)**는 2021년 iOS 15·macOS Monterey와 함께 나왔어요. Apple 설명에 따르면 Mail이 원격 콘텐츠를 **사용자가 메일을 읽든 말든 백그라운드에서 기본으로 내려받고**, 두 개의 중계 서버를 거쳐 **IP 주소도 숨겨요.**
- 그래서 추적 픽셀이 **안 읽은 메일에서도 로드돼** "열람"으로 잡혀요. 열람률이 실제보다 높게 나오고, 열람 시각·위치 정보도 의미가 없어져요.
- 반대로 이미지 표시를 꺼 둔 메일 앱에서는 읽어도 열람이 안 잡혀요.
- 결론: 이메일은 **클릭률**(또는 클릭 후 전환)을 주 지표로 쓰고, 열람률은 추세를 보는 참고값으로만 써요.

**지표를 볼 때 분모를 조심해요**

```
전송 성공률 = 제공자 접수 / 발송 시도
도착률     = delivered / 제공자 접수        (측정 가능한 채널만)
클릭률     = 클릭한 고유 알림 수 / delivered (또는 접수)
수신 거부율 = 이 알림 직후 수신 거부 / 접수   ← 빈도 제한(8번)의 근거
```

같은 알림을 두 번 클릭하면 한 번으로 세도록 `notification_id` 기준으로 중복을 제거해요.

(출처: [Apple: Mail Privacy Protection & Privacy](https://www.apple.com/legal/privacy/data/en/mail-privacy-protection/), [MacRumors: Mail Privacy Protection in iOS 15 (2021-06)](https://www.macrumors.com/2021/06/10/ios-15-mail-privacy-protection-tracking-pixels/), [Firebase: Understanding message delivery](https://firebase.google.com/docs/cloud-messaging/understand-delivery))

---

## 14. 수백만 명에게 같은 알림을 한꺼번에 보내려면(브로드캐스트) 어떻게 하나요?

notes의 요구사항은 하루 1,600만 건(평균 약 185건/초)이고, 피크가 평균의 몇 배가 될 수 있다는 보충이 있어요. (→ [notes.md 「요구사항」](notes.md#요구사항-requirements)) 브로드캐스트는 이 피크를 **우리가 직접 만드는** 경우예요.

**두 가지 방법**

| | 개별 전송 (대상 목록을 펼쳐서) | FCM 토픽 (`/topics/news`) |
|---|---|---|
| **서버 요청 수** | 대상 수만큼 | **1건** |
| **개인화** | 이름, 언어, 시간대별로 가능 | 모두 같은 내용 (언어별로 토픽을 나누는 정도) |
| **설정·빈도 제한 적용** | 사용자마다 가능 (→ 7, 8번) | 구독 여부로만 |
| **추적** | 알림별 로그 | 토픽 단위 |
| **한계** | 할당량, 우리 워커 용량 | 토픽 메시지는 **지연보다 처리량에 최적화**, 페이로드 **2KB**, 프로젝트당 동시 팬아웃 1,000개 |

공지·날씨 경보처럼 **모두에게 같은 내용**이면 토픽, 마케팅처럼 **개인화와 설정 확인**이 필요하면 개별 전송이 맞아요. APNs에 직접 보낼 때는 일반 알림용 구독(토픽) 기능이 없어서 개별 전송이에요. APNs의 브로드캐스트 푸시(iOS 18부터)는 **Live Activity 전용**이에요.

**개별 전송으로 1,000만 기기에 보내면 얼마나 걸릴까요?**

```python
import math

audience = 10_000_000          # 푸시 대상 기기 수 (사이트 요구사항: 하루 1,000만 건)
fcm_quota_per_min = 600_000    # FCM HTTP v1 기본 할당량(프로젝트당 분당)
latency_s = 0.1                # 요청 1건 왕복 시간 가정 (100 ms)

# 1) 할당량만 보면 최소 몇 분?
min_minutes = audience / fcm_quota_per_min
print(f"할당량 한계: 최소 {min_minutes:.1f}분")

# 2) 할당량을 다 쓰지 않고 80%만 고르게 쓴다면?
target_rps = fcm_quota_per_min * 0.8 / 60
print(f"목표 속도: {target_rps:,.0f} 요청/초 → {audience / target_rps / 60:.1f}분")

# 3) 그 속도에 필요한 동시 요청 수 (리틀의 법칙: 동시 처리 수 = 처리율 × 지연)
in_flight = target_rps * latency_s
print(f"필요한 동시 요청 수: {in_flight:,.0f}개")
for streams_per_worker in (100, 500):
    print(f"  워커 1대가 동시에 {streams_per_worker}개 보내면 → 워커 {math.ceil(in_flight / streams_per_worker)}대")

# 4) 같은 1,000만 건을 토픽 1번으로 보내면? (FCM 문서: 프로젝트당 1만 QPS 정도가 흔하지만 보장 아님)
topic_qps = 10_000
print(f"토픽 팬아웃(1만 QPS 가정): 약 {audience / topic_qps / 60:.1f}분, 서버 요청은 1건")
```

실행 결과:
```
할당량 한계: 최소 16.7분
목표 속도: 8,000 요청/초 → 20.8분
필요한 동시 요청 수: 800개
  워커 1대가 동시에 100개 보내면 → 워커 8대
  워커 1대가 동시에 500개 보내면 → 워커 2대
토픽 팬아웃(1만 QPS 가정): 약 16.7분, 서버 요청은 1건
```

**읽는 법:** 병목은 우리 워커 수가 아니라 **제공자 할당량**이에요. 워커는 HTTP/2 다중 스트림으로 몇 대면 충분해요. 리틀의 법칙은 2장 답변에 있어요. (→ [2장 답변 14번](../Ch2/answers.md#14-필요한-서버-수는-어떻게-추정하나요-리틀의-법칙littles-law은-어떻게-쓰나요)) "1,000만 명에게 1분 안에"는 기본 할당량으로는 **불가능**하고, 그런 요구가 정말 필요한지부터 되물어야 해요.

**FCM 대규모 전송 가이드의 권고**
- **한꺼번에 쏟아붓지 마요.** 할당량을 분 초반에 다 쓰고 다음 분을 기다리는 패턴을 피하고, 최소 **60초에 걸쳐** 0에서 최대 속도로 올려요.
- FCM은 **매시 정각 직후 30초~2분 동안 트래픽이 두 배 이상** 몰린대요. 가능하면 **:00, :15, :30, :45 전후 2분**은 피해요.
- "모든 사용자가 1분 안에 받아야 하나? 5분이면 안 되나?", "우선순위로 사용자를 나눌 수 있나?", "미리 예약할 수 있나?"를 먼저 따져 보라고 해요.
- 캘린더 알림처럼 **기기에서 로컬 알림**으로 띄울 수 있는 건 서버 푸시를 쓰지 말라고 해요.

**우리 쪽 구조**

```
캠페인 생성 → 대상 추출(세그먼트 쿼리) → user_id 범위로 N개 청크로 나눔
→ 청크 작업을 큐에 넣음 → 팬아웃 워커가 청크별로 설정·빈도 제한 확인, 템플릿 렌더링
→ 채널 큐(P2 대량) → 전송 워커가 토큰 버킷으로 속도 제한하며 발송
```

- 대상 추출을 한 번에 메모리에 올리지 말고 **청크 단위로** 나눠요. 청크 처리 진행 상황을 기록해 두면 중간에 실패해도 그 청크부터 다시 할 수 있어요.
- **천둥 떼(thundering herd)도 조심해요.** 1,000만 명이 알림을 받고 동시에 앱을 열면 **우리 API 서버**가 맞아요. 발송 속도 제한은 우리 백엔드를 보호하는 장치이기도 해요.

(출처: [Firebase: Best practices when sending FCM messages at scale](https://firebase.google.com/docs/cloud-messaging/scale-fcm), [Firebase: FCM Throttling and Quotas](https://firebase.google.com/docs/cloud-messaging/throttling-and-quotas), [Apple: Setting up broadcast push notifications](https://developer.apple.com/documentation/usernotifications/setting-up-broadcast-push-notifications), [Firebase: Topic Messaging](https://firebase.google.com/docs/cloud-messaging/topic-messaging), [Firebase: FCM Error Codes (토픽 페이로드 2,048바이트)](https://firebase.google.com/docs/cloud-messaging/error-codes))

---

## 15. 알림 순서는 보장되나요? 순서가 중요하면 어떻게 하나요?

**보장되지 않아요.** notes도 "알림은 늦거나 순서가 바뀌어도 괜찮지만 사라지면 안 된다"고 정리해요. (→ [notes.md 「데이터 유실 방지」](notes.md#데이터-유실-방지-prevent-data-loss)) 순서가 깨지는 곳이 여러 군데예요.

| 구간 | 왜 바뀌나요 |
|---|---|
| **우리 큐와 워커** | 워커 여러 대가 병렬로 처리하고, 실패한 건 재시도 큐를 거쳐 **나중에** 나가요 |
| **APNs** | Apple 문서: "최선 노력(best-effort) 서비스라서 같은 단말 토큰으로 보낸 알림의 **순서를 바꿀 수 있다**." 기기가 오프라인이면 번들 ID당 **하나만** 저장하고, 보통 최신 것을 남기지만 짧은 시간에 여러 개면 보장되지 않는대요 |
| **FCM** | 문서: "FCM은 전달 순서를 **보장하지 않는다**." |
| **SMS 상태 콜백** | Twilio: 콜백이 **순서가 바뀌어** 올 수 있어요 (→ 12번) |

**순서가 필요할 때 쓰는 방법**

1. **우리 구간은 키로 순서를 묶어요.** Kafka는 **같은 키의 이벤트를 같은 파티션**에 쓰고, 한 파티션은 **쓴 순서대로** 읽힌다고 보장해요. `user_id`(또는 `order_id`)를 키로 쓰면 한 사용자의 알림은 워커에 순서대로 도착해요. 대신 그 파티션에서 하나가 재시도로 막히면 뒤가 다 기다려요(head-of-line blocking).
2. **마지막 구간은 "순서" 대신 "최신 것만"으로 바꿔요.** 배송 상태처럼 최신 값만 의미 있으면 `apns-collapse-id`나 FCM `collapse_key`에 `order-123`을 넣어 **이전 알림을 덮어쓰게** 해요. 순서가 뒤집혀 도착해도 화면에는 결국 하나만 남아요. (FCM은 기기당 접기 키를 **4개까지만** 저장해요)
3. **페이로드에 순번이나 시각을 넣어요.** 앱이 받은 알림의 `seq`가 이미 본 것보다 작으면 무시하거나 정렬해서 보여 줘요. 상태 콜백도 같은 방식으로 **앞으로만** 갱신해요.
4. **알림을 "신호"로만 써요.** 채팅처럼 순서가 정말 중요하면 알림에는 "새 메시지 있음"만 담고, 앱이 서버에서 **정렬된 목록을 받아 와요**. FCM도 기기에 쌓인 메시지가 한도(Android 100개)를 넘어 버려지면 앱이 **서버에서 전체 동기화**를 하라고 안내해요.

> 💡 보충: 1번과 SQS DLQ를 같이 쓸 때 주의할 점이 있어요. AWS 문서는 정확한 순서가 깨지면 안 되는 작업이면 FIFO 큐에 DLQ를 쓰지 말라고 해요. DLQ로 빠진 메시지가 나중에 돌아오면 **순서가 깨지기** 때문이에요.

(출처: [Apple: Sending notification requests to APNs](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns), [Firebase: Non-collapsible and collapsible messages](https://firebase.google.com/docs/cloud-messaging/customize-messages/collapsible-message-types), [Apache Kafka: Introduction](https://kafka.apache.org/intro), [Twilio: Track the message status of outbound messages](https://www.twilio.com/docs/messaging/guides/track-outbound-message-status), [AWS: Using dead-letter queues in Amazon SQS](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html))

---

## 16. 정해진 시각에 보내는 예약 알림이나 지연 알림은 어떻게 구현하나요?

notes의 요구사항에는 "서버 측에서 **스케줄링**해서 발생"이 있고, 트리거 예시로 **크론 잡**이 나와요. (→ [notes.md 「요구사항」](notes.md#요구사항-requirements), [「구성요소」](notes.md#구성요소-components)) 그런데 큐는 "지금 처리할 것"을 담는 곳이라, "내일 오전 9시"를 담을 **별도 저장소**가 필요해요.

**방법 비교**

| 방법 | 장점 | 한계 |
|---|---|---|
| **큐의 지연 기능** (SQS 메시지 타이머 등) | 구현이 간단 | SQS는 **최대 15분** |
| **예약 테이블 + 폴러** | 기간 제한 없음, 취소·수정 쉬움, 조회 가능 | 폴링 주기만큼 늦어지고, 폴러가 여러 대면 중복 선점을 막아야 함 |
| **Redis 정렬 집합(ZSET)** (점수 = 발송 시각) | 빠름, `ZRANGEBYSCORE`로 "지금까지 도래한 것" 조회 | 메모리, 영속성 설정 필요 |
| **관리형 스케줄러** (EventBridge Scheduler 등) | 운영 부담 적음 | 비용, 특정 클라우드에 종속 |

**예약 테이블 + 폴러의 핵심 동작** (힙으로 흉내 냈어요)

```python
import heapq

class Scheduler:
    """예약 알림 저장소 흉내. 실제로는 DB 테이블(인덱스: send_at) 또는 Redis 정렬 집합(ZSET)을 써요."""
    def __init__(self):
        self.heap, self.cancelled = [], set()
    def schedule(self, send_at, notif_id, payload):
        heapq.heappush(self.heap, (send_at, notif_id, payload))
    def cancel(self, notif_id):                 # "장바구니 알림" 전에 사용자가 결제하면 취소
        self.cancelled.add(notif_id)
    def poll(self, now, batch=100):
        """send_at <= now 인 것만 꺼내 큐로 넘겨요. 폴러가 몇 초마다 호출해요."""
        due = []
        while self.heap and self.heap[0][0] <= now and len(due) < batch:
            send_at, nid, payload = heapq.heappop(self.heap)
            if nid not in self.cancelled:
                due.append((send_at, nid, payload))
        return due

s = Scheduler()
s.schedule(100, "n1", "결제 기한 D-1")
s.schedule(160, "n2", "장바구니에 담은 상품이 있어요")
s.schedule(130, "n3", "이벤트 시작 10분 전")
s.schedule(400, "n4", "주간 리포트")
s.cancel("n2")                                  # 사용자가 이미 결제함

for now in (90, 150, 200, 500):                 # 폴러가 깨어나는 시각(초)
    print(f"t={now}: ", [(nid, f"예정 {at}, 지연 {now - at}초") for at, nid, _ in s.poll(now)])
```

실행 결과:
```
t=90:  []
t=150:  [('n1', '예정 100, 지연 50초'), ('n3', '예정 130, 지연 20초')]
t=200:  []
t=500:  [('n4', '예정 400, 지연 100초')]
```

**읽는 법:** 지연은 최대 **폴링 간격**만큼 생겨요(여기서는 간격을 일부러 크게 잡았어요). 실제로는 1~5초 간격으로 돌려요. n2는 **취소**돼서 나가지 않았어요. 예약 알림은 "보내기 직전에 아직 유효한가?"를 꼭 다시 확인해야 해요. (설정 재확인 → 7번)

**실무 포인트**
- **DB 폴러 여러 대:** `SELECT ... WHERE send_at <= now() AND status='scheduled' ORDER BY send_at LIMIT 100 FOR UPDATE SKIP LOCKED`처럼 행을 잠그며 가져가면, 여러 폴러가 **같은 행을 두 번 가져가지 않아요**(PostgreSQL·MySQL 8.0 지원). 가져간 행은 `status='enqueued'`로 바꾸고, 큐에 넣는 것과 상태 변경 사이의 실패는 4번과 같은 방식(최소 한 번 + 중복 제거)으로 다뤄요.
- **"현지 시각 오전 9시" 발송:** 사용자마다 `send_at`을 **UTC로 변환해 저장**해요. 서울 09:00은 UTC 00:00, 뉴욕 09:00은 UTC 14:00(겨울)이에요. 서머타임 때문에 날짜에 따라 달라지니 `zoneinfo` 같은 시간대 데이터로 계산해요. 결과적으로 발송이 시간대별로 나뉘어 **피크도 분산**돼요. (→ 14번)
- **정각 몰림:** 모두가 "9:00:00"에 예약하면 그 1초에 몰려요. 몇 분에 걸쳐 **무작위로 흩뿌리면** FCM이 권하는 "정각 피하기"에도 맞아요. (→ 14번)
- **반복 알림**(매주 월요일 리포트)은 크론 잡이 다음 회차를 예약 테이블에 넣는 방식이 단순해요.

(출처: [AWS: Amazon SQS delay queues](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-delay-queues.html), [PostgreSQL: SELECT 「The Locking Clause」 (SKIP LOCKED)](https://www.postgresql.org/docs/current/sql-select.html#SQL-FOR-UPDATE-SHARE), [Redis: ZRANGEBYSCORE](https://redis.io/docs/latest/commands/zrangebyscore/))

---

## 17. 알림 시스템은 어떤 지표로 모니터링하고, 워커 수는 무엇을 기준으로 늘리나요?

notes에는 "큐에 쌓인 알림 수를 보고 워커 수를 조절한다"가 있어요. (→ [notes.md 「추가로 필요한 구성요소」](notes.md#추가로-필요한-구성요소-additional-components)) 로그·메트릭·트레이스의 구분과 오토스케일링 지표 일반론은 1장 답변에 있어요. (→ [1장 답변 22번](../Ch1/answers.md#22-오토스케일링은-어떤-지표를-기준으로-하나요), [23번](../Ch1/answers.md#23-로그-메트릭-트레이스는-각각-무엇이고-어떻게-다른가요))

**지표 체크리스트**

| 영역 | 지표 | 왜 보나요 |
|---|---|---|
| **큐** | 큐 길이(쌓인 메시지 수) | notes의 기준. 하지만 단독으로는 부족해요 (아래) |
| | **가장 오래된 메시지 나이** (SQS `ApproximateAgeOfOldestMessage`, Kafka 소비자 지연을 시간으로 환산) | "지금 넣은 알림이 몇 초 뒤에 나가나"를 직접 보여 줘요 |
| | 큐별·우선순위별로 따로 | P0(OTP) 큐가 10초 밀리는 것과 P2(마케팅) 큐가 10분 밀리는 것은 심각도가 달라요 (→ 9번) |
| **제공자** | 채널·업체별 **성공률**, 오류 코드 분포 (410/404, 429, 5xx) | 429가 늘면 할당량, 5xx면 업체 장애, 400대가 늘면 우리 배포 버그 |
| | 제공자 응답 시간 p50/p99 | 리틀의 법칙상 지연이 2배면 같은 처리량에 필요한 동시 요청도 2배 (→ 14번) |
| | 무효 토큰 비율 | 갑자기 뛰면 토큰 정리 누락이나 환경(sandbox/production) 설정 실수 (→ 3번) |
| **전체 흐름** | **종단 간 지연**: 요청 접수 → 제공자 접수 | 사용자 체감 품질. P0는 SLO를 따로 둬요 (예: 99%가 10초 안) |
| | 재시도율, DLQ 유입량 | DLQ에 하나라도 들어오면 경보 |
| | 중복 제거로 버린 수 | 갑자기 늘면 상류에서 재시도 폭주 |
| **사용자 반응** | 클릭률, 수신 거부율, 이메일 반송·스팸 신고율 | 시스템은 정상인데 **너무 많이 보내는** 문제를 잡아요. 스팸 신고율 0.3%는 Gmail·Yahoo 기준선이에요 (→ 11번) |

**워커 수는 무엇으로 늘리나요?**
- **큐 길이만 보면 틀려요.** 마케팅 캠페인이 100만 건을 한 번에 넣으면 큐 길이가 폭증하지만, 의도적으로 천천히 보내는 중일 수 있어요. 반대로 큐가 짧아도 제공자가 느려져서 메시지 하나가 오래 걸릴 수 있어요.
- 더 나은 기준은 **"쌓인 양 ÷ 처리 속도 = 다 비우는 데 걸리는 시간"**이 목표(예: P1은 1분)를 넘는지, 또는 **가장 오래된 메시지 나이**예요.
- **늘려도 소용없는 경우를 구분해요.** 병목이 제공자 할당량(429)이면 워커를 늘릴수록 429와 재시도만 늘어요. 이때는 워커를 늘리지 말고 속도를 지켜야 해요. 스케일링 규칙에 "429 비율이 높으면 확장 중지" 조건을 넣어요.
- Kafka를 쓰면 한 소비자 그룹에서 동시에 일하는 소비자 수는 **파티션 수를 넘을 수 없어요.** 워커를 늘릴 여지를 위해 파티션을 넉넉히 잡아요.

**큐가 한없이 쌓일 때 (백로그 대응)**
- Amazon Builders' Library는 큐 길이보다 **꺼낼 때 메시지가 얼마나 오래됐는지**를 주로 측정한다고 해요. 백로그 대책으로는 고객(테넌트)별로 큐를 나누거나 셔플 샤딩으로 섞기, 한도를 넘긴 고객의 메시지를 **별도 넘침(spillover) 큐로 빼기**, 오래된 메시지는 **버리기**(유실을 견딜 수 있는 시스템이라면), 실시간 시스템이라면 **최신 것부터 처리(LIFO에 가깝게)**를 소개해요.
- 알림은 9번의 **TTL**이 그 기준이에요. 유효 기간이 지난 알림은 보내지 않고 "expired"로 기록한 뒤 버려요.

(출처: [Amazon Builders' Library: Avoiding insurmountable queue backlogs](https://builder.aws.com/content/3EuRcgkTP1MI0c7zM8W6HL3WIqA/avoiding-insurmountable-queue-backlogs), [Firebase: Understanding message delivery](https://firebase.google.com/docs/cloud-messaging/understand-delivery), [AWS: Using dead-letter queues in Amazon SQS](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html))
