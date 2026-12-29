# SafeTalk Developer & Release Documentation

Welcome to the SafeTalk project documentation. This folder serves as the central directory for local setup, phase-wise development milestones, and release/operations manuals. **Current distribution is a free closed-beta, release-signed APK downloaded directly from the website — not Google Play.** Start with the [Operations Handover Brief](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/operations_handover_brief.md) and the [Plain-Language Firebase/Agora Setup Guide](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/firebase_agora_setup_plain_language.md).

## Document Index

1.  **[Phase-Wise Goals](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/phase_wise_goals.md)**: A detailed roadmap broken down into development phases, enabling continuous progress over multiple sessions.
2.  **[User Intervention Manual](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/user_intervention_manual.md)**: Step-by-step guides detailing where developer and client actions are required (Agora setup, Razorpay activation, App Store listing, and Google API credential generation).
3.  **[CI/CD Deployment Guide](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/cicd_deployment_guide.md)**: Pipeline stages and GitHub secrets for CI (`.aab` artifact + Firebase deploy; **Fastlane/Play upload is not active**).
4.  **[Automated Test Suites Manual](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/automated_test_suites.md)**: Full details on running test suites locally, mock coverage assertions, and test directory hierarchy mapping.
5.  **[System Architecture & Specifications Manual](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)**: The architecture index (sub-pages under `architecture/`), database schemas, cryptographic vault specifications, and transaction ledger details.

### Current operational guides
-   **[Operations Handover Brief](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/operations_handover_brief.md)**: live beta state, deployed functions/secrets, APK + backend runbooks, triage, known gaps.
-   **[Plain-Language Firebase/Agora Setup Guide](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/firebase_agora_setup_plain_language.md)**: non-technical setup/troubleshooting reference (setup already completed for `safe-talk-767df`).
-   **[Android Distribution](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/android_distribution.md)**, **[Secret Binding Guide](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/secret_binding_guide.md)**, **[Launch Readiness Audit (2026-12-09)](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/launch_readiness_audit_2026-12-09.md)** (historical; Appendix C + handover brief are current).

## Quick Local Environment Commands

To spin up the emulators for local development (from the repo root, where `firebase.json` lives):
```bash
firebase emulators:start
```
To run backend security rules and functions test suites the same way CI does (Firestore emulator only, `demo-` project; `npm test` alone will fail without the emulator and env vars):
```bash
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
RAZORPAY_KEY_SECRET='local_mock_razorpay_key_secret' \
GCLOUD_PROJECT='demo-safetalk' \
firebase emulators:exec --project demo-safetalk --only firestore \
  "npm --prefix firebase/functions test"
```
> ⚠️ **Current test status (29 Dec 2026):** `flutter analyze` is clean and `flutter test` passes 44/44, but the Jest backend suite has **2 failing tests** (`auth.test.js` expects `role:"user"` instead of `"pending"`; `webhook.test.js` expects `payment.authorized` to activate a session). These stale assertions currently block `firebase_ci.yml` from deploying on a qualifying push to `main`. See [Automated Test Suites Manual](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/automated_test_suites.md).
