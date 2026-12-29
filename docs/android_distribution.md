# Android APK distribution

The website distributes the Android build directly from
`safe_talk/public/releases/`. No Play Store account or installer page is
involved: the button downloads the signed APK.

**Current live release (29 December 2026):** `SafeTalk-1.0.0.apk`, 247,724,502
bytes, SHA-256 `75983321a14852a15947e8b2813c45a511ce7937352b130648f0500f31f28778`,
available at `https://safetalk-website.vercel.app/releases/SafeTalk-1.0.0.apk`
with matching `.sha256`. Built with `BETA_MODE=true` (free closed beta, no
in-app payments, bank payouts disabled).

## One-time setup

### 1. Back up the signing key

The release key is **not** in git:

| File | Purpose |
| :--- | :--- |
| `app/android/app/upload-keystore.jks` | Release signing key |
| `app/android/key.properties` | Passwords and alias used by Gradle |

Losing either file means you cannot ship updates to the same app identity.
Back both up somewhere private. If the machine changes, restore them before
building.

### 2. Register the release fingerprint with Firebase

Google Sign-In only works for fingerprints listed in the Firebase project.
Extract the key's SHA-1:

```powershell
keytool -list -v `
  -keystore app/android/app/upload-keystore.jks `
  -alias upload
```

Add the **SHA-1** (and SHA-256 for good measure) under **Firebase Console →
Project settings → Your apps → Android (`com.safetalk.app`)**. Then download
the refreshed `google-services.json` into `app/android/app/`.

### 3. Keep Firebase config local

`app/android/app/google-services.json` and `app/lib/firebase_options.dart`
are gitignored. The CI workflow (`flutter_ci.yml`) decodes them from
repository secrets `GOOGLE_SERVICES_JSON` and `FIREBASE_OPTIONS_DART`; if
either secret is unset, CI writes mock stubs (`safetalk-demo`), so a CI `.aab`
artifact is not guaranteed to point at `safe-talk-767df`. CI only produces an
`.aab` artifact — it does not build or publish the website APK.

## Publish a release

1. Bump `version` in `app/pubspec.yaml` (for example `1.0.0+1` → `1.0.1+2`).
2. From the repository root, run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/build_and_publish_apk.ps1
   ```

   The script:

   - runs `flutter pub get` and `flutter build apk --release` with no
     `--dart-define=BETA_MODE=false`, so the resulting APK is a **free closed-beta**
     build (`BETA_MODE` defaults to `true` in `SessionController`)
   - copies `app-release.apk` to
     `../safe_talk/public/releases/SafeTalk-<version>.apk`
   - writes the matching `.sha256` file
   - regenerates `../safe_talk/data/apk-release.json` with the version, size,
     build date, and checksum used by the website
   - removes installers from older versions

3. **Update Git LFS tracking before committing a new version.** The website
   repo's `.gitattributes` currently tracks only the exact filename
   `public/releases/SafeTalk-1.0.0.apk`. If you bump to e.g. `1.0.1`, add a
   wildcard rule so the new ~247 MB APK is not committed as a normal Git blob
   (which GitHub rejects above 100 MB and Vercel would serve as an LFS pointer):

   ```gitattributes
   public/releases/*.apk filter=lfs diff=lfs merge=lfs -text
   ```

   Then commit the changes in `safe_talk` (including deletions of the previous
   APK/checksum):

   ```powershell
   git add -A public/releases data/apk-release.json .gitattributes
   git commit -m "Publish signed APK <version>"
   git push origin main
   ```

4. Confirm **Vercel → Settings → Git → Git LFS = on**, then deploy the website
   (or redeploy the latest deployment). The Android buttons, download section,
   and QR code pick up `data/apk-release.json` automatically. Verify the live
   download size matches `sizeBytes` and the `.sha256` file; a ~134-byte
   `version https://git-lfs.github.com/spec/v1` response means LFS is off.

To reuse an existing build without compiling again:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_and_publish_apk.ps1 -SkipBuild
```

## How the website serves it

- `public/releases/*.apk` is served by the Next.js static file handler.
- `next.config.ts` adds `Content-Disposition: attachment` for everything under
  `/releases`, so the browser saves the APK instead of rendering it.
- `app/api/download-qr/route.ts` generates a QR code at request time for the
  current origin plus the APK path, so previews and production domains both
  produce a working code.
