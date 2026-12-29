# SafeTalk — Launch Readiness Audit

> ⚠️ **POINT-IN-TIME AUDIT — MAIN BODY SUPERSEDED (29 December 2026).** Sections 1–12 describe the 2026-12-09 pre-salvage code. The fixes are listed in **Appendix C** below and were subsequently committed (`3a4b0e0`, `f59f843`, `e05803a`, `c2b54e8`, `1b40e45`), deployed (Firestore rules + 8 Cloud Functions ACTIVE in `safe-talk-767df`), and packaged as a signed APK (`SafeTalk-1.0.0.apk`, 247,724,502 bytes, SHA-256 `75983321a14852a15947e8b2813c45a511ce7937352b130648f0500f31f28778`) distributed as a direct download from `safetalk-website.vercel.app`. Current operational truth is in [`operations_handover_brief.md`](./operations_handover_brief.md). Still open: real-device verification, server-created Razorpay orders + dedicated webhook secret, real payout provider, 30-day transcript purge, legal review, and removing stale video/pricing copy on the website.

**Date:** 2026-12-09
**Scope:** Flutter app (`safe_talk_flutter/app`), Cloud Functions/Firestore (`firebase/functions`, `firestore.rules`), release/signing path. Website/APK hosting is referenced only where it changes the launch story.
**Method:** Current source of truth only. `docs/future_actions.md` and `docs/project_state_spec.md` were treated as untrusted backlog notes, then each claimed fix was re-checked in code. No code was modified for this audit.
**Lens:** Early-stage investor deciding whether a 10-day launch is credible: acquisition, core loop, money, safety/trust, compliance, operations.

---

## 1. Verdict

**A paid public launch in 10 days is not credible on the current code. A scoped, free/closed beta is credible in 10 days if the team cuts the money and premium-video promises and fixes the hard blockers below.**

The product is further along than the September docs suggest in some areas (real Firestore history, real Agora voice, encrypted per-session chat, server-side matching functions, in-app notifications). But the three things an investor will test first — **can a new user get in, can two real devices complete a paid session, and does a safety report do anything** — are all broken in current code. Most fundamentally, the seeker app **never initializes its Firebase identity**, so **no `sessions/{id}` document is ever created from the UI** (see B0). The "live" seeker loop is a local state machine.

Ranking summary:

| Theme | Status | Launch impact |
|---|---|---|
| Seeker session creation | ❌ Never happens (`initFromFirebaseUser` never called) | No backend session exists; core loop is local-only |
| Onboarding | ❌ Broken (rules vs. write path; one-shot routing) | New users get stuck; activation ≈ 0 |
| Two-device session | ❌ Broken (listener stream filters `pending` only) | Listener never joins after accept/payment |
| Payments | ❌ Not production-viable | Cannot collect revenue; webhook not idempotent; amount unchecked |
| Payouts | ❌ Simulated | Listeners cannot actually be paid |
| Safety / blocking | ❌ Cosmetic | Reports do nothing; no block; severe liability |
| Video tier | ❌ Sold but absent | Refund/chargeback + misrepresentation risk |
| Auth | ⚠️ Email works; Google broken in shipped APK | Funnel loss; `ApiException: 10` |
| Core chat/history/voice | ✅ Real | Do not regress |
| Compliance/account lifecycle | ❌ Missing deletion/legal surface | Store review + privacy risk |
| Local privacy (biometric, local data) | ❌ Mock / leaks across accounts | Trust breach on shared devices |

**Recommendation:** Ship a 10-day **closed beta with payments disabled and video removed**. Do not market "pay ₹150" until the payment + listener-join + payout chain is proven end-to-end on two physical devices. If a paid pilot is required for the investor story, scope it to one city, manual payouts, and a server-authoritative order — but treat that as a stretch, not the base plan.

---

## 2. Current build/test health (measured today)

| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** |
| `flutter test` | **44/44 passing** |
| Release APK | Built and published (`SafeTalk-1.0.0.apk`, 247,478,742 bytes at audit time; **current published APK is 247,724,502 bytes**) |
| Signing | Release keystore configured; SHA-1 `64:CA:A7:...:68:8D` |
| Backend tests | 3 unit test files only; `auth.test.js` is stale (expects `role:"user"`) |
| CI | Can build a release artifact with **stub** Firebase config and **debug** signing if secrets are absent |

Green analyze/tests create false confidence: the failing paths (session creation, onboarding persistence, two-device join, payments, safety) are **not covered by tests**, and the one backend auth test asserts behavior that no longer exists.

---

## 3. P0 — Launch blockers

### B0. The app never creates a real session — seeker Firebase identity is never initialized

**Evidence**
- `SessionController.initFromFirebaseUser()` is the only code that sets `_firebaseUid` (`app/lib/controllers/session_controller.dart:44-59`). A repo-wide search finds **zero call sites**.
- `seekerSendsRequest` only writes a Firestore session when that UID is non-null (`session_controller.dart:140-147`). With `_firebaseUid == null`, tapping "Find a listener" only flips local `phase = seekerRequesting`; **no `sessions/{id}` document is created**, `autoMatchSession` never runs, and no listener is notified.
- The request screen then animates "Awaiting acceptance" with a local timer (`app/lib/screens/user/request_screen.dart:77-101`) and the payment path falls back to `mock_session_id` (`request_screen.dart:504-506`).
- This is why `app/test/matching_flow_test.dart` passes: it tests the local state machine and explicitly notes it cannot inject Firebase.

**Investor impact:** The paid marketplace does not exist in the shipped client. A seeker cannot reach the backend at all. Everything downstream (matching, listener accept, payment activation, ledger) is unreachable from a fresh install.

**Fix (0.5 day):** Call `SessionController().initFromFirebaseUser()` after auth/role resolution (e.g., in `AuthWrapper` when a completed profile is routed, or in both role layouts on init), and `await` it before allowing a request. Add an integration test that asserts a `sessions` doc is created for a signed-in seeker.

---

### B1. New users cannot complete onboarding (two independent defects)

**Evidence**
- Auth trigger creates the profile as `role:"pending"` on signup: `firebase/functions/index.js:67-86`.
- Onboarding persists the finished profile via a client `set(..., merge:true)` including `role`, `profileComplete`, `seekerData`/`listenerData`: `app/lib/screens/shared/onboarding_screen.dart:82-112`, `app/lib/services/user_service.dart:26-35`.
- Firestore `update` rule only permits a small allow-list that **excludes** `role`, `profileComplete`, and the `seekerData`/`listenerData` maps: `firestore.rules:25-33`. Once the sentinel doc exists, the onboarding write is an **update** and is rejected. `UserService.createUser` swallows the error and only `debugPrint`s it (`user_service.dart:26-35`), so the user sees no error and simply loops back to onboarding.
- Even if the write succeeded, `AuthWrapper` uses a **one-shot** `FutureBuilder` on `getUser`, not a profile stream, so it does not rebuild after the write: `app/lib/screens/shared/auth_wrapper.dart:37-67`.

**Investor impact:** First-run activation is the top of the funnel. A user who cannot finish onboarding is a 100% churn. This alone blocks any launch.

**Fix (pick one, 0.5–1 day):**
1. Move profile completion into an `onCall` function (admin write), or
2. Add `role`, `profileComplete`, `seekerData`, `listenerData`, `displayName` to the allowed update keys with a rule that only permits `pending → seeker|listener`, and
3. Make `AuthWrapper` subscribe to `users/{uid}` (`snapshots()`), not a one-shot future.
4. Make `UserService.createUser` rethrow so failures are visible.

> Caveat: if the currently *deployed* rules predate this file (looser `allow update`), onboarding may appear to work in production today. Deploying the repo rules as-is will break it. Fix the rules and the write path together before launch.

---

### B2. Payments are not production-viable

**Evidence**
- Native checkout is only launched on Android/iOS (`razorpay_service.dart:58-59, 69-74`). The key comes from `--dart-define=RAZORPAY_KEY_ID` with empty default (`razorpay_service.dart:12-18`). The published APK was not built with this define, so checkout opens with an empty key and fails.
- The client sends the amount directly (`razorpay_service.dart:83-96`) and there is **no server-created Razorpay order** anywhere (`grep` finds no `createOrder`/`order_id`). The webhook is the only server-side payment code (`functions/index.js:486-545`).
- On client "success" the app flips to `callActive` locally (`request_screen.dart:142-159`, `session_controller.dart:213-218`). The Firestore session only becomes `active` via the webhook, which requires manual Razorpay dashboard configuration and `notes.sessionId`.
- The webhook does **not** verify amount/currency/order, is **not idempotent**, and activates any `pending|payment_pending` session on a signed `payment.authorized|captured` (`functions/index.js:510-541`). A ₹1 payment can unlock a ₹150–₹499 session.
- Checkout prefill is hardcoded: `seeker@safetalk.org` / `9999999999` (`request_screen.dart:502-503`) → wrong receipts and support confusion.
- Reload/restart before payment leaves `currentSessionId` possibly `null`; the code falls back to `mock_session_id` (`request_screen.dart:504-506`).

**Investor impact:** The revenue path is the demo. As written it either fails to charge or can be underpaid. Neither is investable without a caveat.

**Fix (2–3 days):** server-created order (`onCall`) with server-side price → client checkout with `order_id` → verify signature server-side → idempotent webhook keyed by `payment.id` → validate amount/currency/session → only then set `active`. Use the real user's email/phone. Gate `_simulateRazorpaySuccess` behind a non-prod flag (already `kDebugMode`, keep it).

---

### B3. The listener never joins the session after accepting (two-device flow broken)

**Evidence**
- Listener's request stream filters **only** `status == 'pending'`: `app/lib/services/session_service.dart:58-69`.
- On accept, the session moves to `payment_pending` (`session_service.dart:117-122`), so it immediately drops out of the stream; `listener_layout.dart:60-73, 134-142` then passes `currentRequest = null` to `AcceptUserScreen`.
- `AcceptUserScreen` only auto-launches the call when `currentRequest?.status == 'active'` (`accept_user_screen.dart:71-117`). That branch is unreachable because the stream never returns non-`pending` sessions.
- The seeker, meanwhile, enters the call from local state. Result: **one side in the call, the other side stranded on "waiting"**.

**Investor impact:** Even after B0 is fixed so a real session exists, the listener silently drops it after accepting. The core two-sided product does not work across two devices even if payment were also fixed. This is the most important fix for a credible live demo.

**Fix (0.5–1 day):** Change the listener stream to include `pending`, `payment_pending`, and `active` (or add a second stream for the active session), and launch on `active`. Add an end-to-end two-device test.

---

### B4. Safety reporting and blocking are cosmetic (liability)

**Evidence**
- `SafetyReportDialog` promises "automatic review of recent chat transcripts … by our clinical support coordinators" (`app/lib/widgets/safety_report_dialog.dart:80-82`).
- Both submit handlers only show a snackbar; nothing is written to Firestore or any backend: `app/lib/screens/user/listener_detail_screen.dart:455-469`, `app/lib/screens/shared/session_chat_screen.dart:1325-1339`.
- There is no `reports` collection, no moderation function, and no block/blocked-user model in the repo.

**Investor impact:** For a mental-health-adjacent product, "report" is the safety promise. A report that silently does nothing is worse than no button — it is a misrepresentation with real liability and app-store policy exposure.

**Fix (1 day):** Persist reports server-side (immutable `reports` collection + notify ops), add a block list that prevents matching, and remove the "automatic clinical review" claim until a human process exists.

---

### B5. Payouts are simulated but reported as paid

**Evidence**
- `processPayout` logs "Mocking RazorpayX API call", zeroes `pendingPayout`, increments `totalEarned`, and returns success without any transfer (`functions/index.js:304-384`, especially `338-347`).
- Payout IDs are time-based, so retries/races can duplicate records (`functions/index.js:348-350`).
- Listener UI presents the result as a real payout (`app/lib/screens/listener/profile_screen.dart` payout section).

**Investor impact:** The supply side cannot be paid; the ledger records money that never moved. This is an accounting and trust failure.

**Fix (post-beta, or 2 days for a manual pilot):** For the beta, label earnings "estimated" and pay manually via a logged, reconciled transfer. Do not claim "paid" until a real RazorpayX payout with idempotency and status webhook exists.

---

### B5a. Earnings can be diverted to an attacker-controlled account

**Evidence**
- Completion credits whichever UID it finds here: `const listenerUid = after.targetListenerUid || after.listenerUid || after.listenerId;` (`firebase/functions/index.js:396`).
- Session create/update rules do **not** reject extra fields or protect `targetListenerUid`/`listenerUid`: `firestore.rules:58-62` freezes only `seekerId`, `createdAt`, and conditionally `listenerId`; `firestore.rules:89-94` validates only a few create fields; `firestore.rules:64-82` allows same-status metadata updates.
- A crafted seeker client can set `targetListenerUid: <attacker-uid>` at creation (or while `active`) and complete the session; the real listener does the work and the attacker's ledger is credited.

**Investor impact:** A direct money-theft path from the paying side. Even if not exploited at launch, it is a diligence red flag in the ledger design.

**Fix (0.5 day):** Drop `targetListenerUid` entirely; credit only the immutable `listenerId` that the server assigned. Deny unknown fields on session create/update (`.keys().hasOnly([...])`).

---

### B5b. Completion can silently fail or double-credit

**Evidence**
- `SessionController.sessionCompleted()` calls `endSession()` without `await` or error handling (`app/lib/controllers/session_controller.dart:227-236`). Rules permit `completed` only from `active` (`firestore.rules:73-79`), so if the webhook hasn't fired the write fails silently and no completion credit is generated.
- Completion increments `pendingPayout` in a non-idempotent `set(merge)` while separately writing an idempotent `credit_<sessionId>` log (`firebase/functions/index.js:411-427`). `onDocumentWritten` is at-least-once; a retry can credit twice.
- `totalEarned` is only incremented on payout, but the dashboard shows it as lifetime earnings (`functions/index.js:341-343`; `dashboard_screen.dart:48-60`), so listeners see ₹0 earned until they withdraw.

**Investor impact:** Listeners can be underpaid after a real session, or paid twice; the earnings dashboard contradicts the ledger.

**Fix (1 day):** Credit inside a transaction keyed by `credit_<sessionId>` (write-once), `await` completion and surface errors, and compute "earned" as `pendingPayout + totalEarned`.

---

### B6. Video is sold but does not exist

**Evidence**
- Video is offered as a paid type (`app/lib/screens/user/explore_screen.dart:139-140`, `regulars_screen.dart:92-93`); selection shows an "upgrade" warning (`regulars_screen.dart:124`).
- `VideoCallScreen` is fully written but **never instantiated** (no call sites; only its definition). Every match opens `SessionChatScreen`.
- The website pricing page sells video at 7 minutes (`safe_talk/app/pricing/page.tsx:41`).

**Investor impact:** Charging for video and delivering chat is refund/chargeback and misrepresentation risk.

**Fix (0.25 day):** Remove video from all paid/pricing surfaces and marketing until implemented; keep the code dormant.

---

### B7. Google Sign-In is broken in the shipped APK

**Evidence**
- `app/android/app/google-services.json` contains only `client_type: 3` (web) OAuth clients; there is **no Android OAuth client** (`client_type: 1`).
- Google Sign-In then fails with `ApiException: 10` unless the upload SHA-1 is registered and the config refreshed.
- Current SHA-1: `64:CA:A7:23:5A:F4:BE:36:D7:F1:2E:F6:63:40:1B:82:EB:D9:68:8D`.

**Investor impact:** The "one-tap" signup funnel silently fails for a large share of Android users; only email/password works.

**Fix (0.5 day + console access):** Register the upload SHA in Firebase, re-download `google-services.json`, rebuild, and verify on a physical device.

---

### B8. No account deletion / legal surface in-app

**Evidence**
- Auth service stops at sign-out; no `deleteUser`/re-auth path (`app/lib/services/auth_service.dart`).
- Profile screens expose only sign-out; no Privacy, Terms, Help, or Delete Account rows (`app/lib/screens/user/profile_screen.dart:309-552`, listener equivalent).

**Investor impact:** Fails Play/App Store account-deletion expectations and creates GDPR/DPDP exposure. Undermines the privacy positioning.

**Fix (0.5–1 day):** Delete-account flow (re-auth + server-side anonymization/delete), plus Privacy/Terms/Support links wired to the website pages.

---

### B9. The flagship "biometric lock" is a mock and does not persist

**Evidence**
- `BiometricService.authenticate` shows a custom dialog whose button always returns `true` (`app/lib/services/biometric_service.dart:48-60, 137`).
- Settings are written to a relative `data/` path (`biometric_service.dart:24, 40`) — not writable on Android — so the lock resets to disabled each launch. Same pattern in `listener_settings_service.dart:33, 50` (panic/supervision toggles silently fail).

**Investor impact:** The privacy differentiation is a screenshot of a lock. On a mental-health app this is a credibility problem in diligence.

**Fix (1 day):** Use `local_auth` for real device biometrics and `path_provider` for settings. Or remove the feature from the pitch until real.

---

### B10. Cross-account local data leakage on a shared device

**Evidence**
- `ChatController` loads plaintext local JSON at startup (`app/lib/controllers/chat_controller.dart:11-13, 29-54`; `offline_chat_service.dart`).
- Sign-out never clears `ChatController` or `SessionController`; `SessionController.clearFirebaseUser()` exists but is **never called** (`session_controller.dart:62-85`). `AuthService.signOut` only signs out Firebase/Google.

**Investor impact:** User A's private threads/journals can appear to User B on the same phone. This is a privacy incident waiting to be reported.

**Fix (0.5 day):** Clear in-memory controllers and local caches on sign-out; scope local storage per uid.

---

## 4. P1 — Launch-critical but de-scope-able

| # | Finding | Evidence | Investor impact |
|---|---|---|---|
| P1-1 | Pricing contradiction: ₹150 vs ₹499 vs ₹5/min | `request_screen.dart:436,535`; `user/profile_screen.dart:437`; `functions/index.js:406` | Users can't tell the price; refunds/trust |
| P1-2 | Website says "never share a phone number or an email" but app requires email/Google | `safe_talk/components/Hero.tsx:35`; auth flow | Misleading claim; store/legal risk |
| P1-3 | Economics mismatch: backend credits ₹5/min capped 15 min (₹75), site promises ₹50 cap | `functions/index.js:401-428`; `pricing/page.tsx:103` | Margin/marketing inconsistency |
| P1-4 | No email verification; no "forgot password" UI despite service method | `auth_service.dart:72-86, 167-176`; login UI | Account recovery/support load |
| P1-5 | Google/raw auth errors surfaced as exception text | `auth_service.dart:243-245` | Confusing failures |
| P1-6 | `WelcomeScreen` role selection is dead/unwired | `welcome_screen.dart`; `auth_wrapper.dart:33-35` | Confusing two-sided onboarding |
| P1-7 | Listener "therapist verification" is a local fake toggle | `listener/profile_screen.dart:1184-1223` | Trust/compliance misrepresentation |
| P1-8 | User display-name edit is local-only (not persisted) | `user/profile_screen.dart:49-56` | Lost profile changes |
| P1-9 | `explore`/`regulars` show "Coming Soon" tiers | `explore_screen.dart:145,236`; `regulars_screen.dart:98,189` | Dead-end UX |
| P1-10 | No App Check or rate limiting on callables/webhook | `functions/index.js:259-307,486-545` | Cost/abuse, token/payout abuse |
| P1-11 | Agora token: any authenticated user can request any channel; fails open to mock token | `functions/index.js:259-300` | Free/unauthorized calls, silent failure |
| P1-12 | FCM tap handler never wired; inbox never marks read; foreground alerts are transient SnackBars | `push_notification_service.dart:24,80-86,128-139`; notification screens | Retention loop missing |
| P1-13 | Ratings written but never aggregated; listener rating stays default 5.0 | `session_service.dart:143-165`; no aggregation in functions | Trust/reputation loop broken |
| P1-14 | Listener dashboard stats are hardcoded demo data | `dashboard_screen.dart:275-303` | Investor demo credibility |
| P1-15 | Inbox message list is local mock without session IDs; search is a no-op | `chat_controller.dart:147-170`; `messages_screen.dart` | "Message a listener" dead end |
| P1-16 | CI can ship stub Firebase config with debug signing; actions pinned to `@master`/`latest` | `.github/workflows/flutter_ci.yml`, `firebase_ci.yml` | Non-reproducible/broken releases |
| P1-17 | No storage rules; no backups/PITR; no admin/support tooling | `firebase.json`; repo | Operational/compliance risk |
| P1-18 | No observability/alerting on payment/match/payout failures | `functions/index.js` logging only | Incidents found by users |
| P1-19 | Language matching is inert: server filters on a field the client never writes, so it falls back to any online listener | `functions/index.js:113-136`; `session_service.dart:21-33` | Promised "same language" is cosmetic |
| P1-20 | Completion is fire-and-forget; ledger credit can double-pay on retry; `totalEarned` shows ₹0 until payout | `session_controller.dart:227-236`; `functions/index.js:341-343,411-427` | Underpaid/double-paid listeners, wrong dashboards |
| P1-21 | "Double-encrypted / deleted after 30 days" claim is overstated: per-session key is stored beside the ciphertext and there is no 30-day purge | `chat_crypto_service.dart`; `session_service.dart:20,28`; `messages_screen.dart:114` | Diligence/trust and compliance risk |

---

## 5. P2 — Post-launch hygiene

- No analytics/funnel events (no `firebase_analytics`); cannot measure signup → match → pay → complete.
- No referral/growth loop (`share_plus`/invite codes absent).
- No localization/accessibility framework; all copy hardcoded English.
- Billing history UI is permanently empty (`user/profile_screen.dart` `_billingHistory` never loaded).
- Notification delete/clear swallows errors.
- Dead ~700-line `VideoCallScreen` increases maintenance and misleads.
- `main.dart` uses a light `ThemeData` with a dark background; theme architecture is inconsistent (cosmetic).

---

## 6. What is genuinely working (protect this)

These were verified in current code and should not be regressed or re-scoped:

- **Server-side auto-matching** with language filtering and FCM/in-app notification (`functions/index.js:93-206`) — works in isolation, but is never triggered by the client today (B0) and the language filter is inert because the client never writes `languages`/`seekerLanguage` (see P1-19).
- **Real Firestore session history** with status filtering/transcripts (`app/lib/screens/shared/history_screen.dart:42-125`).
- **Real per-session encrypted chat** with AES-GCM and send-block until key negotiation (`session_chat_screen.dart:147-197`; `session_service.dart`).
- **Real Agora voice calls** (`voice_call_screen.dart:30-78`; `generateAgoraToken`).
- **In-app notification producer** at lifecycle points (`functions/index.js:39-58`).
- **FCM token registration** (private token store) and server sends (`push_notification_service.dart:160-193`; `functions/index.js:168-183`).
- **Safe Circle / regulars / mood check-ins** persisted to Firestore (`user_layout.dart`; `MoodService`).
- **Firestore rules block client-set `active`, role self-elevation, and ledger writes** (`firestore.rules:52-133`).
- **Payout authorization** (self/admin) is correct even though execution is mocked (`functions/index.js:305-319`).
- **Vault directory** uses `path_provider` correctly (`vault_service.dart:32`; `main.dart:64`).

---

## 7. Revenue & unit-economics reality check

- **Price:** ₹150/session surfaced in the payment UI; ₹499 appears in the seeker profile; ₹5/min in the listener ledger. Pick one and make it server-authoritative.
- **Take rate:** ₹150 price, ₹5/min capped at 15 min (₹75 max) → up to 50% platform, but the website promises ₹50 to the listener and a 10-min session. Reconcile.
- **Payouts:** currently simulated. Any "listener earnings" shown today are not payable.
- **Chargeback/refund:** no refund path, no order/amount validation, no dispute evidence. A single underpayment or failed video session is a support incident.
- **Investor framing:** "We monetize at ₹150/session" is only defensible after B0 (real session), B2 (payments), and B3 (listener join) are proven on two devices. Until then the honest framing is "pre-revenue beta."

---

## 8. What changed vs. the September docs (stale items to stop repeating)

These September gaps are now **actually addressed** in code and should be removed from the risk list:
- Per-session chat key + AES-GCM encryption (CRIT-SEC-04 addressed).
- Firestore session/history, Safe Circle, mood check-ins, notification producer.
- Role self-elevation and wallet tampering are blocked by rules (CRIT-SEC-02 / HIGH-DATA-01) — but the same allow-list currently blocks legitimate onboarding writes (see B1).
- Client no longer writes `status:"active"` directly (server/webhook authoritative).
- Google sign-in cancellation is handled without a false error (A5.5).

These are **still open** (do not mark done): onboarding persistence/routing, real payments, payout execution, safety reporting, video, account deletion, CI hardening, App Check.

---

## 9. Ten-day critical path (free/closed beta — recommended)

Assume 2 engineers, one shared staging project, one Android device each. Do the P0s in this order; do not start polish until B0–B4 are green on two physical devices.

**Day 1 — Identity + onboarding + auth green**
- Call `SessionController().initFromFirebaseUser()` after auth/role resolution and `await` it before a request; assert a `sessions` doc is created for a signed-in seeker.
- Fix onboarding write path (server callable or rules + reactive `AuthWrapper`), make `createUser` rethrow.
- Register upload SHA, refresh `google-services.json`, verify Google Sign-In on device.
- Gate: two fresh accounts (seeker + listener) complete onboarding, land in the right layout, and a seeker request creates a real Firestore session.

**Day 2 — Two-device session**
- Listener stream includes `pending`/`payment_pending`/`active`; launch call on `active`.
- Add a two-device manual test script.
- Gate: listener accepts, both sides reach the same session screen with the same `sessionId`.

**Day 3 — Safety + trust**
- Persist reports to a `reports` collection with an ops notification; add block list that prevents matching; remove "clinical review" copy until a process exists.
- Clear controllers/local caches on sign-out; scope storage per uid.
- Gate: a report creates a readable record; blocked users cannot be matched.

**Day 4 — Real biometrics + settings**
- Replace mock dialog with `local_auth`; move `data/` files to `path_provider`.
- Gate: lock survives relaunch and blocks access.

**Day 5 — Payments (beta mode)**
- Decide: **disable in-app payment** for the free beta (recommended) or implement server order + signature verify + idempotent webhook + amount check.
- Remove hardcoded payer email/phone. Remove ₹499.
- Gate: price shown = price charged; no client-only "active".

**Day 6 — Video + pricing surfaces**
- Remove video from paid surfaces and website until implemented.
- Reconcile ₹150 / ₹5-per-min / listener cap everywhere.
- Gate: every price surface matches the server.

**Day 7 — Account lifecycle + legal**
- Delete-account flow, Privacy/Terms/Support links.
- Gate: deletion removes/anonymizes data and signs out.

**Day 8 — Release hardening**
- CI fails on missing Firebase config/keystore; pin actions; publish only real-config signed APKs.
- Add App Check (or at minimum callable auth + quota) and tighten session-create fields.
- Gate: clean-room build from CI installs and signs in.

**Day 9 — Observability + backups**
- Alerts on payment/webhook/payout/match failures; Firestore backup/PITR check; basic admin lookup for sessions/reports.
- Gate: a forced failure produces an alert.

**Day 10 — Two-device dress rehearsal + go/no-go**
- Full run: signup → match → accept → (beta) session start → chat/voice → complete → report → sign out → delete account.
- Load/abuse smoke; confirm secrets deployed; freeze.
- Gate: go/no-go checklist below is all green.

---

## 10. Scope cuts required for a 10-day launch

Cut or hide, explicitly:
- **In-app payments** (free beta invite/credit model) — unless the full server-authoritative chain lands and is proven.
- **Video sessions** — remove from app and website.
- **Payout execution** — label earnings "estimated"; pay manually with a logged transfer.
- **"Clinical review" / "therapist verification" claims** — remove until a real process exists.
- **Mock listener dashboard analytics** — replace with real data or hide.
- **Premium/pricing tiers beyond the single ₹150 (or free) session.**

---

## 11. Go/No-Go checklist

All must be true before a public (even beta) announcement:

- [ ] A signed-in seeker request creates a real `sessions/{id}` document (never `mock_session_id`).
- [ ] Two fresh accounts complete onboarding on two physical devices.
- [ ] Listener receives, accepts, and joins the same session as the seeker.
- [ ] Chat send/receive works both directions; history reloads.
- [ ] Voice call connects with real Agora credentials (no mock-token fallback).
- [ ] Price displayed = price charged; no client-only "active".
- [ ] Payment webhook is signature-verified, amount-checked, and idempotent (if payments on).
- [ ] A safety report creates a persisted record; blocking prevents matching.
- [ ] Ledger credit goes only to the server-assigned `listenerId`, never a client-supplied field.
- [ ] Sign-out clears controllers and local caches; account deletion works.
- [ ] Biometric lock is real and persists.
- [ ] Google Sign-In succeeds on the shipped APK.
- [ ] CI produces only real-config, release-signed artifacts.
- [ ] Privacy/Terms/Support reachable in-app.
- [ ] Alerts fire on payment/match/payout failures; backup verified.

---

## 12. Honest recommendation to the user (investor lens)

- **Do not raise on "we're launching paid in 10 days."** The core paid loop is not demonstrable on two devices, and the safety feature is a placebo. An investor will find both in a 20-minute demo.
- **Do raise on "we're launching a closed beta in 10 days with a proven free core loop."** Fix B0–B4 and B8–B10, hide money/video, and you have a credible, honest story: real matching, real encrypted chat, real voice, real safety logging — with monetization deliberately staged.
- **The fastest credibility win** is B0 (create a real session) + B3 (listener join) + B4 (persisted reports). Those three turn the demo from "two phones on a local state machine" into "a working two-sided product with a real safety trail."
- **The fastest revenue win** is B2 done properly (server order + verified, idempotent webhook + real payouts). Budget 2–3 focused days and prove it with one real ₹1 and one real ₹150 transaction in staging.

---

## Appendix A — High-signal evidence index

| Area | File:line |
|---|---|
| Seeker identity never initialized (no session created) | `app/lib/controllers/session_controller.dart:44-59` (zero call sites); `:140-147` |
| Earnings recipient trusts client-supplied field | `firebase/functions/index.js:396`; `firestore.rules:58-62,89-94` |
| Auth trigger sets `role:"pending"` | `firebase/functions/index.js:67-86` |
| Rules update allow-list excludes role/profile | `firestore.rules:18-33` |
| Onboarding merge write / swallowed errors | `app/lib/screens/shared/onboarding_screen.dart:82-125`; `app/lib/services/user_service.dart:26-35` |
| One-shot profile fetch | `app/lib/screens/shared/auth_wrapper.dart:37-67` |
| Razorpay key default empty | `app/lib/services/razorpay_service.dart:12-18, 76-81` |
| Client amount + no order | `app/lib/services/razorpay_service.dart:83-96` |
| Client-only payment success | `app/lib/screens/user/request_screen.dart:142-159`; `session_controller.dart:213-218` |
| Hardcoded payer contact | `app/lib/screens/user/request_screen.dart:502-506` |
| Webhook not idempotent/amount-unchecked | `firebase/functions/index.js:486-541` |
| Payout simulated | `firebase/functions/index.js:304-384` |
| Listener stream pending-only | `app/lib/services/session_service.dart:58-69` |
| Listener accept → payment_pending | `app/lib/services/session_service.dart:117-122` |
| Listener auto-launch dead branch | `app/lib/screens/listener/accept_user_screen.dart:71-117` |
| Safety report no-op | `app/lib/screens/user/listener_detail_screen.dart:455-469`; `app/lib/screens/shared/session_chat_screen.dart:1325-1339` |
| Safety dialog promise | `app/lib/widgets/safety_report_dialog.dart:80-82` |
| Video sold, screen unused | `app/lib/screens/user/regulars_screen.dart:92-124`; `video_call_screen.dart` (no call sites) |
| Biometric mock + `data/` path | `app/lib/services/biometric_service.dart:24,40,48-60,137` |
| Settings `data/` path | `app/lib/services/listener_settings_service.dart:33,50` |
| Controllers not cleared on sign-out | `app/lib/controllers/session_controller.dart:62-85` (no callers) |
| Stale Google config (web only) | `app/android/app/google-services.json:15-18` |
| Price contradictions | `app/lib/screens/user/request_screen.dart:436,535`; `app/lib/screens/user/profile_screen.dart:437`; `functions/index.js:406` |
| Website "never share email" | `safe_talk/components/Hero.tsx:35` |
| CI stub config / debug signing | `.github/workflows/flutter_ci.yml`; `app/android/app/build.gradle.kts:55-58` |

---

## Appendix B — Launch narrative (use only once the checklist is green)

> "SafeTalk is in closed beta. We match people to peer listeners for encrypted chat and voice, with in-app safety reporting and blocking. Monetization is staged: the beta is free, and paid sessions open once we've verified the payment and payout chain end-to-end. Our next milestone is a paid pilot in one city."

Do not use until the checklist is green: "Pay ₹150 and connect in under a minute on video."

---

## Appendix C — Remediation status (2026-12-09 salvage pass)

What was fixed in the 2026-12-09 salvage pass (since committed, deployed, and built into the signed release APK; real-device verification of Google Sign-In, safety reporting, Agora voice, and two-device session end is still outstanding):

- **B0 core loop:** `SessionController.initFromFirebaseUser()` is called on
  sign-in and before request creation, so a real `sessions/{id}` document is
  created. Create failures return the UI to idle instead of hanging.
- **B1 onboarding:** `AuthWrapper` now watches the `users/{uid}` document as a
  live stream, and the rules allow the one-time `pending` → real-role
  completion. The old one-shot `FutureBuilder` race is gone.
- **B3 listener join:** the incoming-request stream is listener-scoped and
  filtered to `pending`/`payment_pending`/`active`; both sides launch when the
  session goes active. Seeker beta path skips the checkout screen.
- **B4 safety:** reports are persisted to `reports`, a Cloud Function creates an
  ops alert and notifies admins, and filing a report now also creates a block.
  Matching (client + Cloud Function) excludes blocked pairs in both directions.
- **B5/B5a/B5b payouts:** the payout callable now fails closed with a clear
  message instead of zeroing a balance; completion credits only the
  server-assigned `listenerId`; the Razorpay webhook ignores authorizations,
  checks amount/currency, and is idempotent.
- **B6 video:** video remains visibly "coming soon" and is not selectable.
- **B7 Google Sign-In:** requires the Firebase Console steps in
  `docs/firebase_agora_setup_plain_language.md`; code side is ready.
- **B9 biometric lock:** the prototype lock is disabled on Android/iOS and the
  UI says "Coming soon" instead of pretending to protect the device.
- **B10 sign-out leakage:** sign-out clears the session controller and the
  local chat cache.
- **Agora:** token generation fails closed and verifies the caller is a session
  participant; no more mock tokens.

Completed after this audit: Firestore rules and 8 Cloud Functions deployed and
ACTIVE; signing SHA-1/SHA-256 registered in Firebase and `google-services.json`
refreshed with `client_type: 1`; Agora/Razorpay secrets bound; signed APK
published as a direct download with checksum. Later commits also fixed history
decryption with `sessionKey` and sender mapping, synced terminal session status
across chat/voice screens, added session-type routing, fixed the mobile header
overflow, and replaced listener profile placeholder stats with live Firestore
data.

Still required before a paid public launch: real end-to-end device testing,
a server-created Razorpay order + dedicated webhook secret, a real payout
provider (bank payouts are hard-disabled), idempotent `pendingPayout` crediting,
30-day message purge or corrected retention copy, legal review of the in-app
terms/privacy copy, and removing stale video/pricing copy on the website.

