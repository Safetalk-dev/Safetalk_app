# Android APK distribution

The website distributes the Android build directly from
`safe_talk/public/releases/`. No Play Store account or installer page is
involved: the button downloads the signed APK.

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
are gitignored. The CI workflow supplies them from repository secrets.

## Publish a release

1. Bump `version` in `app/pubspec.yaml` (for example `1.0.0+1` → `1.0.1+2`).
2. From the repository root, run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/build_and_publish_apk.ps1
   ```

   The script:

   - runs `flutter pub get` and `flutter build apk --release`
   - copies `app-release.apk` to
     `../safe_talk/public/releases/SafeTalk-<version>.apk`
   - writes the matching `.sha256` file
   - regenerates `../safe_talk/data/apk-release.json` with the version, size,
     build date, and checksum used by the website
   - removes installers from older versions

3. Commit these files in the `safe_talk` repository:

   ```
   public/releases/SafeTalk-<version>.apk
   public/releases/SafeTalk-<version>.apk.sha256
   data/apk-release.json
   ```

4. Deploy the website. The Android buttons, download section, and QR code pick
   up the new release automatically.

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
