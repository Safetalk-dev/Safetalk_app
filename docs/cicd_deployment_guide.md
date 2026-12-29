# SafeTalk CI/CD Deployment Guide

This document details the actual GitHub Actions workflows, required GitHub secrets, and how releases reach users.

> **Current distribution (29 December 2026):** CI builds a Flutter `.aab` **artifact** and runs Firebase rules/functions checks + deploy. **Neither workflow invokes Fastlane or uploads to Google Play.** The user-facing release is a release-signed APK published directly to the website (`safe_talk/public/releases/`); see [android_distribution.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/android_distribution.md) and [operations_handover_brief.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/operations_handover_brief.md).

---

## 1. Pipeline Architecture

SafeTalk uses **two GitHub Actions workflows** (`.github/workflows/`):

```
                  [Push / PR to main]
                           │
           ┌───────────────┴───────────────┐
           ▼                               ▼
┌──────────────────────────┐   ┌──────────────────────────────┐
│  flutter_ci.yml          │   │  firebase_ci.yml             │
│  - decode Firebase config│   │  - npm ci + non-blocking lint│
│  - dart format check     │   │  - Jest rules/functions tests│
│  - flutter analyze       │   │    (Firestore emulator only, │
│  - flutter test (44/44)  │   │     --project demo-safetalk) │
│  - decode keystore*      │   │  - deploy --only firestore,  │
│  - build appbundle       │   │    functions (push to main)  │
│  - upload .aab artifact  │   │    via FIREBASE_SERVICE_     │
└──────────────────────────┘   │    ACCOUNT_KEY               │
                               └──────────────────────────────┘
                           │
                           ▼
       [Separate manual step: scripts/build_and_publish_apk.ps1
        → direct signed APK download on safetalk-website.vercel.app]
```

\* Keystore decode is conditional on `ANDROID_KEYSTORE_BASE64` being non-empty; see §4.2.

---

## 2. GitHub Secrets Configuration

The workflows reference **7 distinct secret names** under **Settings → Secrets and variables → Actions**:

| Secret Name | Used by | Description |
| :--- | :--- | :--- |
| `GOOGLE_SERVICES_JSON` | `flutter_ci.yml` | Base64 `app/android/app/google-services.json` for `safe-talk-767df`; **if unset, CI writes a mock stub** |
| `FIREBASE_OPTIONS_DART` | `flutter_ci.yml` | Base64 `app/lib/firebase_options.dart`; **if unset, CI writes a mock stub** |
| `ANDROID_KEYSTORE_BASE64` | `flutter_ci.yml` | Base64 `upload-keystore.jks` (optional for CI to run; required for upload-key signing) |
| `ANDROID_KEY_ALIAS` | `flutter_ci.yml` | Key alias (e.g. `upload`) |
| `ANDROID_KEY_PASSWORD` | `flutter_ci.yml` | Key password |
| `ANDROID_STORE_PASSWORD` | `flutter_ci.yml` | Keystore password |
| `FIREBASE_SERVICE_ACCOUNT_KEY` | `firebase_ci.yml` | GCP service account JSON for `w9jds/firebase-action@master` (`deploy --only firestore,functions`) |

`PLAY_STORE_JSON_KEY` is **not referenced** by either workflow or by `app/android/fastlane/` (the Fastlane `Appfile` points to `play-store-credentials.json` for manual local runs only). Whether these GitHub secrets are currently set cannot be determined from the repo.

---

## 3. Workflows Configuration

### A. Flutter CI
File: [.github/workflows/flutter_ci.yml](https://github.com/Safetalk-dev/Safetalk_app/blob/main/.github/workflows/flutter_ci.yml)
*   **Trigger:** push or pull request to `main`.
*   **Key operations:** decodes Firebase config from secrets; `dart format --output=none --set-exit-if-changed lib/ test/` (not `flutter format`); `flutter analyze`; `flutter test` (44 tests); conditionally writes `app/android/key.properties` and decodes the keystore; `flutter build appbundle --release --no-pub`; uploads `app-release.aab` as GitHub Actions artifact `android-appbundle`.

### B. Firebase CI
File: [.github/workflows/firebase_ci.yml](https://github.com/Safetalk-dev/Safetalk_app/blob/main/.github/workflows/firebase_ci.yml)
*   **Trigger:** push or PR to `main` touching `firebase/`, `firestore.rules`, `firestore.indexes.json`, `firebase.json`, or (on push) `.github/workflows/firebase_ci.yml`.
*   **Key operations:** `npm ci`; non-blocking `npm run lint`; `firebase emulators:exec --project demo-safetalk --only firestore "npm --prefix firebase/functions test"` with `FIRESTORE_EMULATOR_HOST`, `RAZORPAY_KEY_SECRET`, and `GCLOUD_PROJECT` set; on push to `main`, deploys `firestore,functions` using `FIREBASE_SERVICE_ACCOUNT_KEY`. Functions emulator is deliberately **not** started (functions are wrapped in-process via `firebase-functions-test`).
*   ⚠️ **Current CI blocker (29 Dec 2026):** 2 of 20 Jest tests fail on stale assertions (`auth.test.js` expects `role:"user"`; `webhook.test.js` expects `payment.authorized` to activate). Because the deploy step has implicit `success()`, qualifying pushes to `main` will **not** deploy through CI until those tests are updated. Live Firebase already has rules + 8 ACTIVE functions deployed manually.

---

## 4. Troubleshooting Releases

### 4.1 Fastlane / Play Store upload errors
Fastlane (`app/android/fastlane/Fastfile` with `:alpha` / `:internal` lanes) is **not part of CI**; the current release channel is a direct APK download. Ignore Play Console draft-release errors unless manually running Fastlane.

### 4.2 Silent debug signing / `Keystore file ... not found`
*   If `ANDROID_KEYSTORE_BASE64` is unset, CI logs `"Building unsigned binary only."`, but `app/android/app/build.gradle.kts` falls back to **debug signing** when `key.properties` is missing — the `.aab` is neither unsigned nor upload-signed. Google Sign-In will fail with `ApiException: 10` for users, and app updates will not match signatures.
*   If `key.properties` exists but points to a missing `.jks`, Gradle throws `Keystore file .../upload-keystore.jks not found for signing config.` Check the single-line base64 secret and the `storeFile=upload-keystore.jks` path (resolved under `app/android/app/`).

### 4.3 APK download is ~134 bytes (LFS pointer)
Vercel Git LFS is off or the new APK filename is not covered by `.gitattributes` and Git LFS tracking. Enable **Settings → Git → Git LFS = on**, use `public/releases/*.apk filter=lfs ...`, and redeploy. See [android_distribution.md](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/android_distribution.md).
