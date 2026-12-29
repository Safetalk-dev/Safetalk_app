# Phase-Wise Goals: SafeTalk Development Roadmap

This document outlines the phase-wise development milestones and current verification baseline for SafeTalk. Items are marked completed only when verified by automated tests or live deployment.

---

## Phase 1: Local Backend & Emulator Setup (Verified)
*   **Goal**: Establish a fully verified development environment where the Flutter client communicates seamlessly with Firebase Emulators and local test suites.
*   **Tasks & Verification**:
    *   [x] **Firebase Emulators Configuration**: Auth, Firestore, and Cloud Functions emulators configured in `firebase.json`.
    *   [x] **Firestore Security Rules**: Rules in [firestore.rules](https://github.com/Safetalk-dev/Safetalk_app/blob/main/firestore.rules) covering `users`, `sessions`, `messages`, `ledgers`, `transactions`, `notifications`, and `mood_checkins`. Verified via automated rules tests.
    *   [x] **Index Declarations**: Composite indexes declared in [firestore.indexes.json](https://github.com/Safetalk-dev/Safetalk_app/blob/main/firestore.indexes.json) for listener queries, session histories, and ledger audits.
    *   [x] **Conditional Emulator Wiring**: Emulator connection logic wired into [main.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/main.dart).
    *   [x] **Local Secrets & Env**: Functions secrets defined with fallback support.

---

## Phase 2: Core Loop & Live API Integrations (Verified)
*   **Goal**: Transition from simulated mocks to live, server-authoritative API integrations and cryptographically sound mechanisms.
*   **Tasks & Verification**:
    *   [x] **Autonomous Matching & Role Router**: Implemented server-side language filtering in `autoMatchSession` with dynamic ISO language matching. Verified via [matching_flow_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/matching_flow_test.dart).
    *   [x] **Server-Authoritative Payment (paid mode; inactive in beta)**: `razorpayWebhook` verifies HMAC, requires `payment.captured` + 15000 paise INR, and is idempotent; client revival and client activation denied by security rules **except** the beta exception where the assigned listener may move `pending → active` directly (`BETA_MODE=true`, no in-app payment). Verified via [regression_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/regression_test.dart).
    *   [x] **Agora RTC Voice Integration**: [VoiceCallScreen](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/shared/voice_call_screen.dart) connected to `generateAgoraToken` Cloud Function.
    *   [x] **Messaging & Diary Cryptography**: Zero-knowledge PBKDF2/AES-GCM for Diary Vault; per-session AES-256-GCM with authenticated MACs for chat messages. Verified via [chat_crypto_service_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/services/chat_crypto_service_test.dart) and [vault_service_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/services/vault_service_test.dart).
    *   [x] **Full Ledger Financial Model**: Real duration calculation (`completedAt - startedAt`), ₹5/min rate, atomic balance increments, transaction audit trail, and client ledger streaming in [TransactionsScreen](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/listener/transactions_screen.dart). Verified via [ledger_service_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/services/ledger_service_test.dart).
    *   [x] **FCM Push Notification Handling**: Background handler entry-point, Android high-importance channel, initial message click, and session deep-linking.
    *   [x] **Google SSO Error Handling**: Silent cancellation, Code 10 diagnostic scripts, and server client ID override. Verified via [auth_service_test.dart](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/test/services/auth_service_test.dart).

---

## Phase 3: CI/CD & Play Store Deployment Pipeline (Repaired & Staged)
*   **Goal**: Automated GitHub Actions workflows to build, sign, test, and package the application continuously.
*   **Tasks & Verification**:
    *   [x] **Flutter CI/CD Workflow**: [flutter_ci.yml](https://github.com/Safetalk-dev/Safetalk_app/blob/main/.github/workflows/flutter_ci.yml) repaired (aligned Dart SDK ^3.11.5, `dart format`, `flutter analyze` with 0 issues, 44 unit tests passing, base64 secret decoding, clean heredocs, and release `.aab` compilation).
    *   [x] **Firebase CI/CD Workflow**: [firebase_ci.yml](https://github.com/Safetalk-dev/Safetalk_app/blob/main/.github/workflows/firebase_ci.yml) updated to Node 22, Java 21, and locked npm dependencies.
    *   [x] **Fastlane Android Setup**: Metadata and lanes scaffolded under `app/android/fastlane/`.
    *   [x] **Closed Beta Distribution (direct APK)**: No Google Play closed testing track is used. The release-signed `SafeTalk-1.0.0.apk` is published as a direct download from `safetalk-website.vercel.app/releases/SafeTalk-1.0.0.apk` with a `.sha256` checksum and `data/apk-release.json` metadata (Git LFS enabled in Vercel). See [android_distribution.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/android_distribution.md) and [operations_handover_brief.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/operations_handover_brief.md).

---

## Phase 4: Beta Launch & Paid-Launch Readiness (29 December 2026)
*   **Goal**: Operate the free closed beta safely; defer store submission and paid launch until payments, real payouts, and compliance are verified.
*   **Tasks & Status**:
    *   [x] **Secret Configuration Guide**: Comprehensive binding guide in [secret_binding_guide.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/secret_binding_guide.md) for Agora credentials, Razorpay keys, and SHA-1 keystore fingerprints.
    *   [x] **Gating of Simulation Paths**: Prototype biometric lock disabled on mobile; simulation paths gated behind `kDebugMode`; `processPayout` hard-disabled (`PAYOUTS_ENABLED = false`).
    *   [x] **Production Secret Deployment**: `AGORA_APP_ID`, `AGORA_APP_CERTIFICATE`, `RAZORPAY_KEY_ID`, and `RAZORPAY_KEY_SECRET` bound in GCP Secret Manager; Firestore rules and 8 Cloud Functions deployed and ACTIVE in `safe-talk-767df`; Agora project required in Secured mode.
    *   [x] **Signed APK Beta Release**: Direct APK download live with verified signing certificate and checksum.
    *   [ ] **Paid Public Launch (deferred)**: Requires real payout provider, server-created Razorpay orders + dedicated webhook secret, idempotent `pendingPayout` crediting, 30-day transcript purge or corrected copy, legal review of policies/website, real-device E2E verification, and Google Play submission if store distribution is desired.
