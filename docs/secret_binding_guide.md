# SafeTalk: Production Secret Binding & Signing Guide

This guide covers binding API keys to Firebase Cloud Functions, generating the Android upload keystore, and configuring release signing.

> **Current status (29 December 2026):** all 4 Firebase secrets are bound in GCP Secret Manager, 8 Cloud Functions and Firestore rules are deployed/ACTIVE in `safe-talk-767df`, the upload SHA-1 is registered for `com.safetalk.app` (`client_type: 1` in `google-services.json`), and the release-signed APK is distributed directly from the website — **Google Play / Play App Signing is not in the current release path**. Use §§1–3 for rotation or a new environment; see [operations_handover_brief.md](./operations_handover_brief.md).

---

## 1. Firebase Cloud Functions — Secret Binding

SafeTalk's cloud functions use `defineSecret()` to reference 4 secrets at runtime. These must be set via the Firebase CLI before deploying to production.

### Prerequisites
- Firebase CLI installed and logged in (`firebase login`)
- Project selected (`firebase use safe-talk-767df`)

### Set Secrets

Run each command and paste the corresponding key when prompted:

```bash
# Agora Voice SDK credentials (project must be in Secured mode)
firebase functions:secrets:set AGORA_APP_ID
firebase functions:secrets:set AGORA_APP_CERTIFICATE

# Razorpay Payment Gateway credentials
firebase functions:secrets:set RAZORPAY_KEY_ID
firebase functions:secrets:set RAZORPAY_KEY_SECRET
```

### Verify Secrets

```bash
# There is NO `firebase functions:secrets:list` command (firebase-tools 15.x).
# List secrets in GCP Secret Manager, or check metadata for one secret:
gcloud secrets list --project=safe-talk-767df
firebase functions:secrets:get AGORA_APP_ID

# Test access to a specific secret value
firebase functions:secrets:access AGORA_APP_ID
```

### Deploy Functions to Production

```bash
firebase deploy --only functions
```

### Deploy Firestore Rules & Indexes

```bash
firebase deploy --only firestore
```

---

## 2. Android Upload Keystore Generation

The direct-APK release must be signed with a consistent upload key so users can install updates; Google Play also requires one if Play distribution is added later. Generate the keystore **inside `app/android/app/`** so `storeFile=upload-keystore.jks` resolves correctly from the app module directory:

```bash
cd app/android/app
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

You will be prompted for:
- **Keystore password**: Choose a strong password (save it securely)
- **Key password**: Can be the same as the keystore password
- **First and last name**: Your name or organization
- **Organization unit**: e.g., "SafeTalk Dev"
- **Organization**: e.g., "SafeTalk"
- **City/State/Country**: Your location

> **CRITICAL**: Store `upload-keystore.jks` securely. If lost, you cannot ship updates to the same app identity (direct APK or Play). Never commit it to git.

### Create `key.properties`

After generating the keystore, create `app/android/key.properties`:

```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=upload
storeFile=upload-keystore.jks
```

> This file is gitignored and must be created manually on each development machine or injected via CI secrets.

### Register SHA-1 Fingerprints with Firebase (Required for Google Sign-In)

Generating and configuring the upload keystore above is not sufficient on its own for Google Sign-In to work. Google Play Services authenticates the *combination* of the app's package name (`com.safetalk.app`) and the SHA-1 fingerprint of the certificate that signed the running build. If that pair is not registered as an Android OAuth client on the Google Cloud project backing this Firebase project, sign-in fails on-device with `ApiException: 10` (`DEVELOPER_ERROR`) — no client-side code change can work around this; it is a console-side registration step.

> **Current release path (direct signed APK):** end users run under the **upload keystore's** certificate — no Play re-signing is involved. The upload SHA-1 (`64caa7235af4be36d7f12ef663401b82ebd9688d`) is already registered (`client_type: 1` in `google-services.json`); SHA-256 `67c32f1bc3a7eec4eee87bdce3f6a3bc12368e8e0a432727a16d1e8938a6504e` should also be added in Firebase Console. Register the **debug SHA-1** too if you use `flutter run` locally: the current `google-services.json` contains only the upload `client_type: 1` entry, so a debug-key-signed build can hit Code 10. If Google Play distribution is added later, additionally register Play's **App Signing key** (Play re-signs uploaded bundles, changing the SHA-1 end users run under).

1. **Upload keystore** — used for the distributed release APK, generated above:

   ```bash
   keytool -list -v -alias upload -keystore app/android/app/upload-keystore.jks
   ```

2. **Debug keystore** — used by `flutter run` and local debug builds:

   ```bash
   keytool -list -v -alias androiddebugkey -keystore ~/.android/debug.keystore -storepass android -keypass android
   ```

3. **Play App Signing key (only if Play distribution is added later)** — **Play Console → Release → Setup → App signing**.

For each fingerprint, copy the `SHA1:` value from the `keytool`/Play Console output and register it in **Firebase Console → Project settings → Your apps → Android app → Add fingerprint**.

**Verify registration took effect** by re-downloading `google-services.json` from Firebase Console and checking its `oauth_client` array:
- A registered Android fingerprint produces an entry with `"client_type": 1`.
- A config containing only a `"client_type": 3` (web) entry means no Android fingerprint is registered yet, and Google Sign-In will fail with Code 10.

---

## 3. GitHub Secrets Checklist

Configure these in **GitHub → Settings → Secrets and variables → Actions**:

These are the **7 secret names referenced by `.github/workflows/`** (`PLAY_STORE_JSON_KEY` is unused):

| Secret Name | How to Get It |
|:---|:---|
| `GOOGLE_SERVICES_JSON` | Base64 of `app/android/app/google-services.json` (`flutter_ci.yml` writes mock stubs if unset) |
| `FIREBASE_OPTIONS_DART` | Base64 of `app/lib/firebase_options.dart` (mock stubs if unset) |
| `ANDROID_KEYSTORE_BASE64` | Base64 of `app/android/app/upload-keystore.jks`; on Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('app/android/app/upload-keystore.jks'))` |
| `ANDROID_KEY_ALIAS` | `upload` (or whatever you chose) |
| `ANDROID_KEY_PASSWORD` | The key password from keytool |
| `ANDROID_STORE_PASSWORD` | The store password from keytool |
| `FIREBASE_SERVICE_ACCOUNT_KEY` | GCP Console → IAM → Service Accounts → Create Key (JSON) |

---

## 4. Production Deployment Checklist

Status at 29 December 2026 (for a new environment, all items must be completed):
- [x] All 4 Firebase secrets set (`AGORA_APP_ID`, `AGORA_APP_CERTIFICATE`, `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`)
- [x] 8 Functions deployed and ACTIVE in `safe-talk-767df`
- [x] Firestore rules deployed (indexes declared in `firestore.indexes.json`; confirm deployment separately)
- [x] Upload keystore generated and stored securely (`app/android/app/upload-keystore.jks`)
- [x] `app/android/key.properties` created locally
- [ ] All 7 GitHub secrets configured (verify on GitHub — not determinable from the repo)
- [x] Signed APK (`SafeTalk-1.0.0.apk`) downloads and installs correctly (`.aab` is a CI artifact, not directly installable)
