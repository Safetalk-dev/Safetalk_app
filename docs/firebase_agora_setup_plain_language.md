# SafeTalk setup guide (plain language)

This guide is written for someone who is **not** a developer. Follow it top to
bottom. It fixes two things:

1. **Google Sign-In in the Android app** — it currently fails with
   `ApiException: 10` because Google does not recognise the key the APK was
   signed with.
2. **Voice calls** — they currently fail because the Agora keys are missing.

Do the Firebase part first. You do not need to change any code for Part 1.

Values you will need (copy them exactly):

| Item | Value |
| --- | --- |
| Firebase project | `safe-talk-767df` |
| Android package name | `com.safetalk.app` |
| App signing SHA-1 | `64:CA:A7:23:5A:F4:BE:36:D7:F1:2E:F6:63:40:1B:82:EB:D9:68:8D` |
| App signing SHA-256 | `67:C3:2F:1B:C3:A7:EE:C4:EE:E8:7B:DC:E3:F6:A3:BC:12:36:8E:8E:0A:43:27:27:A1:6D:1E:89:38:A6:50:4E` |

> **Do not share the keystore file or its passwords.** These two "fingerprints"
> are safe to paste into Firebase Console.

---

## Part 1 — Fix Google Sign-In (Firebase Console, about 10 minutes)

Sign in at <https://console.firebase.google.com> with the Google account that
owns the `safe-talk-767df` project.

### Step 1: Tell Firebase about the app's signing key

1. Click the **gear icon** (top left, next to "Project Overview") and choose
   **Project settings**.
2. Stay on the **General** tab.
3. Scroll down to **Your apps** and click the Android app
   **`com.safetalk.app`**.
4. Find the **SHA certificate fingerprints** section and click
   **Add fingerprint**.
5. Paste the **SHA-1** value from the table above and click **Save**.
6. Click **Add fingerprint** again, paste the **SHA-256** value, and click
   **Save**.

You should now see two fingerprints listed.

### Step 2: Download the updated configuration file

1. Still on the same Android app card, click **Download google-services.json**.
2. Replace the existing file at:

   ```
   D:\Coding\st_wb\safe_talk_flutter\app\android\app\google-services.json
   ```

   Keep the file name exactly `google-services.json`. Do not rename it and do
   not put it in a different folder.

The old file only knew about the website version of the app, which is why the
phone could not sign in with Google.

### Step 3: Make sure the sign-in methods are switched on

1. In the left menu, open **Authentication**.
2. Open the **Sign-in method** tab.
3. Make sure **Email/Password** and **Google** both say **Enabled**.
   If either is disabled, click it, turn it on, choose a support email, and
   click **Save**.

### Step 4: Publish the updated security rules

These rules stop users from editing things they should not (roles, wallets,
other people's sessions) and let safety reports and blocks work.

1. In the left menu, open **Firestore Database**.
2. Open the **Rules** tab.
3. On your computer, open this file in Notepad:

   ```
   D:\Coding\st_wb\safe_talk_flutter\firestore.rules
   ```

4. Select everything in Notepad (`Ctrl+A`), copy it (`Ctrl+C`), then paste it
   over everything in the Firebase Rules box (`Ctrl+A`, `Ctrl+V`).
5. Click **Publish**.

> If the **Publish** button warns about a syntax error, do not save. Send the
> red error text to your developer instead.

### Step 5: Check that the fix worked

1. Rebuild and reinstall the Android app (the developer does this with
   `flutter build apk --release`).
2. On the phone, open SafeTalk and tap **Continue with Google**.
3. You should see the Google account picker. If you still see an error,
   the new `google-services.json` was not picked up or the app was not rebuilt.

---

## Part 2 — Turn on voice calls (Agora, about 15 minutes + developer step)

Voice and video need a free Agora account. The app already contains the calling
code; it just needs an App ID and App Certificate. **Treat the App Certificate
like a password.**

### Step 1: Create the Agora project

1. Go to <https://console.agora.io> and sign up or sign in.
2. Click **Create Project** (or **New Project**).
3. Name it `SafeTalk`, choose **Secured mode: APP ID + APP Certificate**
   (sometimes shown as "Testing mode: APP ID + Token"), and create it.
4. Open the project. Copy the **App ID**.
5. Next to **App Certificate**, click **Show** / **Copy** and copy it too.

### Step 2: Give the two values to Firebase (developer step)

Firebase keeps secrets out of the code. A developer runs these two commands in
a terminal **inside** `D:\Coding\st_wb\safe_talk_flutter`, pasting the values
when asked:

```powershell
firebase functions:secrets:set AGORA_APP_ID
firebase functions:secrets:set AGORA_APP_CERTIFICATE
```

Then deploy the backend:

```powershell
firebase deploy --only functions
```

If `firebase` is not installed yet, the same developer can install it once with:

```powershell
npm install -g firebase-tools
firebase login
```

### Step 3: Test a call

1. Sign in on two phones (or one phone and one emulator) with different accounts.
2. Put the listener account **online** and let a seeker start a session.
3. Accept as the listener. Both sides should join the call.

If you see **"Voice calling is not configured"**, the two Agora secrets have not
been saved or the functions were not deployed. Nothing else is wrong.

---

## Part 3 — Closed beta settings (what is already set)

The app is currently in **free closed beta**:

- Sessions start without an in-app payment.
- Prices in the app read **"Free during beta"**, not ₹150.
- In-app purchases, bank payouts, and video calls are switched off on purpose.
  They are not broken — they are disabled until the money and safety flows are
  properly finished.

When real payments are enabled later, the release build is switched on with:

```powershell
flutter build apk --release --dart-define=BETA_MODE=false
```

Do **not** turn this on until the payment webhook and payout checks have been
reviewed, because the current paid path has not been approved for real money.

---

## Quick checklist

- [ ] Both SHA fingerprints added in Firebase for `com.safetalk.app`
- [ ] Fresh `google-services.json` downloaded into `app/android/app/`
- [ ] Email/Password and Google enabled under Authentication
- [ ] `firestore.rules` pasted into Firestore → Rules and published
- [ ] Agora project created in secured mode
- [ ] `AGORA_APP_ID` and `AGORA_APP_CERTIFICATE` saved as Firebase secrets
- [ ] `firebase deploy --only functions` completed
- [ ] APK rebuilt and Google Sign-In tested on a real phone
- [ ] Two-device voice call tested

## If something goes wrong

Take a screenshot of the exact error and note **which step** you were on. Send
that to the developer. Do not send the App Certificate, passwords, or the
keystore file in chat.
