# SafeTalk: Product & Technical Architecture Specifications

> ⚠️ **DESIGN BLUEPRINT WITH STALE CLAIMS (corrected 29 December 2026).** The product spec below mixes accurate vault/theme details with pre-beta assumptions. Current shipped reality: **free closed beta** (`BETA_MODE=true`, no ₹150 in-app checkout, bank payouts hard-disabled), **chat + Agora voice only** (video is "Coming Soon" and blocked), **encrypted chat transcripts are retained indefinitely in Firestore** and decrypted in history (`sessionKey` is stored on `sessions/{id}`), and **roles come from Firestore `users/{uid}.role`, not email substrings**. For current operational truth see [`docs/operations_handover_brief.md`](../docs/operations_handover_brief.md) and [`docs/architecture/`](../docs/architecture/overview.md).

SafeTalk is a secure, anonymized safe-listening and peer-support platform. It bridges the gap between active emotional support, professional clinical therapy, and seeker confidentiality.

This document serves as the master blueprint for the product’s design system, cryptographic workflows, functional behaviors, user flows, and technical systems.

---

## 🌟 1. Product Mission & Strategy

### The Problem
Traditional mental health avenues are often high-friction, expensive, and present significant privacy concerns. Seekers are hesitant to share vulnerable struggles due to fear of social exposure, digital tracing, or prohibitive pricing structures. Conversely, qualified peer counselors and licensed therapists lack secure, lightweight tools to manage high-confidentiality caseloads, secure journals, and structured timed sessions.

### The Solution: SafeTalk
SafeTalk provides a luminous, glassmorphic haven. In the current **free closed beta**, it offers anonymous matching, chat and voice sessions without in-app payment, and locally encrypted listener journals. Paid pricing (₹150) and bank payouts are staged for a later release once verified.

---

## 🎯 2. Product Manager Toolkit: Customer Discovery & JTBD

Applying modern product management frameworks, we define the value proposition using the **Jobs-to-be-Done (JTBD)** framework and target user personas.

```mermaid
graph TD
  NSM["North Star Metric - Confidential Containment Minutes"]
  ADOPTION["Adoption - Seeker Match Activation Rate"]
  FREQUENCY["Frequency - Sessions per Active Counselor per Month"]
  RETENTION["Retention - Repeat Match Recurrence in 30 Days"]
  
  NSM --> ADOPTION
  NSM --> FREQUENCY
  NSM --> RETENTION
```

### Jobs-to-be-Done (JTBD)
1. **The Seeker's Job**: *"When I am experiencing acute anxiety, stress, or a toxic life situation, I want to immediately match with a qualified, judgment-free listener anonymized under a temporary moniker, so that I can safely vent and receive emotional stabilization without fear of permanent digital footprints or financial strain."*
2. **The Peer Helper's Job**: *"When I am on duty providing peer emotional support, I want a secure dashboard that helps me manage incoming match queues, take secure clinical notes, and protect my personal identity, so that I can focus entirely on active listening."*
3. **The Licensed Therapist's Job**: *"When I am providing professional clinical interventions, I want an elevated, prestigious workspace that distinguishes my verified board status, while retaining absolute cryptographic lockouts on client logs, so that I can uphold the highest standards of professional therapy and secure caseload management."*

---

## 👥 3. Target Audience & User Personas

| Dimension | Seeker (User) | Certified Peer Helper (Listener) | Licensed Clinical Therapist |
| :--- | :--- | :--- | :--- |
| **Persona Moniker** | Anxious Seeker / "Mist Pebble #482" | Compassionate Peer / Amber R. | Verified Clinical Specialist |
| **Primary Goal** | Emotional containment & relief | Active support & secondary income | Clinical diagnosis, counseling & therapy |
| **Theme Alignment** | Terracotta Seeker Theme | Soothing Sage Green Theme | Royal Amethyst Prestige Theme |
| **Pricing Context (beta)** | Free during beta (₹150 paid mode staged) | ₹5/min simulated ledger credit; bank payouts hard-disabled | Same listener ledger; no therapist rate multiplier |
| **Caseload Access** | Encrypted transcripts retained in Firestore history | Accesses locally-sealed PIN vault | Accesses locally-sealed PIN vault |

---

## ⚙️ 4. System Architecture & State Machine

The interaction loop is managed by `SessionController` (`SessionPhase`: `idle`, `seekerRequesting`, `listenerIncoming`, `paymentPending`, `callActive`, `callEnded`) plus Firestore `sessions/{id}` streams, and `ChatController` (local JSON/offline threads and the encrypted PIN journal vault). Session chat itself uses live Firestore messages.

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> seekerRequesting: Seeker selects Messages/Voice and creates sessions/{id} (pending)
    seekerRequesting --> listenerIncoming: autoMatchSession assigns listener (language + block filter)
    listenerIncoming --> callActive: Listener accepts (beta: no payment)
    listenerIncoming --> paymentPending: Listener accepts (paid mode only)
    paymentPending --> callActive: razorpayWebhook payment.captured
    callActive --> callEnded: Either side ends (status completed) or 10-min autoTimeoutSessions
    callEnded --> idle: Rating / feedback / return to idle
```

---

## 🔒 5. Local Journal Vault & Session Chat Encryption

Listener journal notes are protected by a zero-knowledge local vault inside `VaultService` and never touch an external cloud in cleartext. **Separately**, chat messages use a single AES-256-GCM layer with a random per-session `sessionKey` stored on `sessions/{id}` in Firestore — cloud-readable by Firebase Admin, not zero-knowledge end-to-end encryption.

### Cryptographic Workflow
1. **Key Derivation (PBKDF2)**:
   - Standard peer counselors or verified therapists set a custom **PIN**.
   - A unique 256-bit cryptographically secure random **salt** is generated.
   - The PIN and salt are passed through **PBKDF2 HMAC-SHA256** with **50,000 iterations** to derive a 256-bit AES Master Key.
2. **Encryption (AES-GCM-256)**:
   - Counselor notes are serialized into cleartext JSON.
   - A unique 96-bit **Initialization Vector (IV/Nonce)** is generated for GCM.
   - The master key, nonce, and cleartext are passed to **AES-GCM-256**, yielding a **ciphertext** and a **128-bit authentication MAC tag**.
   - Payload is stored in local storage as a Base64-encoded package: `ciphertext`, `nonce`, and `mac`.
3. **Lock Behavior (accurate scope)**:
   - Decrypted notes are held in memory while unlocked; master keys are re-derived per operation rather than cached.
   - Locking sets `_userPin = null` and clears the in-memory note maps; listener notes are stripped before offline thread JSON is written. Dart string reassignment does **not** wipe previous heap bytes/registers, so "absolute forensic protection" is not claimed.

```mermaid
graph TD
  PIN["Counselor PIN Input"]
  SALT["Cryptographic Salt (256-bit)"]
  PBKDF2["PBKDF2 HMAC-SHA256 (50,000 Iterations)"]
  KEY["Derived AES Master Key (256-bit)"]
  
  ENCRYPT["Encryption - Cleartext Caseload Notes JSON"]
  AES["AES-GCM-256 with 96-bit IV"]
  CIPHER["Base64 Encrypted Payload (ciphertext, nonce, mac)"]
  
  DECRYPT["Decryption - Base64 Payload (ciphertext, nonce, mac)"]
  VAL["Authenticated Tag Validation via MAC tag"]
  CLEAR["Decrypted Cleartext Caseload Notes JSON"]
  
  PIN --> PBKDF2
  SALT --> PBKDF2
  PBKDF2 --> KEY
  
  KEY --> ENCRYPT
  ENCRYPT --> AES
  AES --> CIPHER
  
  KEY --> DECRYPT
  CIPHER -.-> DECRYPT
  DECRYPT --> VAL
  VAL --> CLEAR
```

---

## 💸 6. Billing Integration — **inactive in closed beta**

- **Closed beta (`BETA_MODE=true`, shipped):** sessions are **free**; prices display `"Free during beta"`, the listener's accept moves `pending → active` directly, and the Razorpay checkout/invoice UI is never rendered.
- **Paid mode (`BETA_MODE=false`, staged, not shipped):** ₹150 flat fee for **10-minute Messages or Voice** sessions via Razorpay Standard Checkout (native SDK presents its own UPI/card options); `razorpayWebhook` verifies HMAC signature, requires `payment.captured` at 15000 paise INR, and is idempotent. Video is **not** offered.
- **Listener credits:** `onSessionCompleted` credits ₹5/min (min 1, max 15 min) to `ledgers/{uid}.pendingPayout` in beta as simulated accounting; `processPayout` is hard-disabled (`PAYOUTS_ENABLED = false`).

---

## 🎨 7. Design System & Thematic Color Shifting

SafeTalk features a sophisticated, responsive glassmorphic aesthetic built on vanilla CSS values and Dart styling tokens in `tokens.dart`.

### Visual Design Tokens
- **Midnight Canvas** (`0xFFFAF9FC`): A light periwinkle/lavender off-white backing that prevents visual fatigue.
- **Luminous Glass** (`SafeTalkTheme.glassCardDecoration`): Translucent white containers bounded by very light periwinkle borders (`0xFFE4E8F2`), supported by an extremely soft periwinkle drop shadow (`0x0C6C82C5`) to provide elevation.
- **Terracotta Seeker Accents** (`0xFF6C82C5`): A calming, comforting slate periwinkle blue designated for seekers.

### Dynamic Counselor Theme Shifts
Dark mode is a user toggle; the listener workspace also shifts between Sage Green and Royal Amethyst via a **local, simulated** "Verify Clinical Credentials" action (not persisted as a Firestore role):

```
               PEER SPECIALIST                        LICENSED THERAPIST
          ┌───────────────────────┐               ┌───────────────────────┐
          │   Sage Green Theme    │               │ Royal Amethyst Theme  │
          │                       │               │                       │
          │   - brandSage         │               │   - brandTherapist    │
          │     (0xFF537A70)      │               │     (0xFF6B4F82)      │
          │                       │               │                       │
          │   - brandSageLight    │               │   - brandTherapistLight│
          │     (0xFF6B8E86)      │               │     (0xFF836999)      │
          └───────────────────────┘               └───────────────────────┘
```

#### Triggering Shifting Behaviors
1. **Role from Firestore (not email)**: `AuthWrapper` routes on `users/{uid}.role` (`pending` → onboarding; `listener` → listener app; otherwise seeker). New users start with `role: "pending"` from `onUserAuthCreated`. There is no email-substring role trigger.
2. **Simulated Board Verification**: Counselor profiles (`profile_screen.dart`) contain an interactive "Clinical Status" card. Entering a license ID and tapping "Verify Clinical Credentials" runs a local 1.2-second timer and switches the theme to Royal Amethyst; it does **not** verify credentials or modify the Firestore role.
3. **App-wide Propagation**: Layouts, unread channels, notification badges, macro chips, note vault locked status sheets, active session counting timers, and chat bubbles dynamically re-render color aesthetics between Soothing Sage Green and prestige Royal Amethyst Purple immediately.

---

## 📈 8. Product Success Metrics (North Star Framework)

*Based on Product Manager Toolkit best practices.*

1. **North Star Metric: Confidential Containment Minutes (CCM)**
   - *Definition*: The cumulative sum of AES-256-GCM encrypted, safely completed connection minutes across Messages and Voice sessions.
   - *Why*: Directly reflects the core value delivered to seekers (containment time) and counselors (duty desk utilization).
2. **Leading Metrics (Input Funnel)**:
   - **Activation**: % of matched sessions that reach `active` and are completed (payment via Razorpay only after paid launch).
   - **Retention**: Seeker recurrence rate (percentage of users returning for another secure match within 30 days).
   - **Prestige Penetration**: % of counselor cohort upgraded to verified Licensed Therapist status.
   - **Macro Empathy Ratio**: Average counselor response time using active empathy macros vs raw inputs.

---

## 📂 9. Developer Guide & Codebase Map

### Folder Structure
```
app/
├── lib/
│   ├── main.dart                  # Application entry point & router
│   ├── controllers/
│   │   ├── session_controller.dart # SessionPhase state, betaMode & matching controller
│   │   └── chat_controller.dart    # Encrypted notes & local JSON thread controller
│   ├── models/
│   │   └── session_model.dart      # SessionType normalization & parsing
│   ├── constants/
│   │   └── languages.dart          # ISO language codes
│   ├── services/                  # 14 services: auth, user, session, matcher, chat_crypto,
│   │                              # vault, ledger, razorpay, push_notification, mood, etc.
│   ├── theme/
│   │   └── tokens.dart             # Styling metrics & Sage/Amethyst brand colors
│   ├── screens/
│   │   ├── shared/
│   │   │   ├── login_screen.dart   # Email/password + Google sign-in
│   │   │   ├── session_chat_screen.dart # Timed Firestore messaging room (sessionKey decrypt)
│   │   │   ├── history_screen.dart      # Decrypted Firestore session transcripts
│   │   │   ├── auth_wrapper.dart        # Firestore role onboarding router
│   │   │   ├── onboarding_screen.dart   # Role & language selection
│   │   │   ├── voice_call_screen.dart   # 10-minute Agora voice session
│   │   │   └── video_call_screen.dart   # Unused mock UI ("Coming Soon", no Agora)
│   │   ├── listener/
│   │   │   ├── accept_user_screen.dart  # Active matching queue & swipe card
│   │   │   ├── listener_layout.dart     # Counselor tab controller
│   │   │   ├── dashboard_screen.dart    # Listener dashboard
│   │   │   ├── transactions_screen.dart # Live ledger & transactions
│   │   │   ├── messages_screen.dart     # Caseload channels & note vaults
│   │   │   ├── profile_screen.dart      # Live derived performance & earnings
│   │   │   └── regulars_screen.dart / notification_screen.dart
│   │   └── user/
│   │       ├── explore_screen.dart      # Seeker connection hub (Video = Coming Soon)
│   │       ├── request_screen.dart      # Request/matching & beta connecting UI
│   │       ├── regulars_screen.dart / notification_screen.dart / messages_screen.dart
│   │       └── user_layout.dart         # Seeker routing control
│   └── widgets/
│       ├── breathing_pulse.dart     # Therapeutic breathing animations
│       └── pin_sheet.dart           # Vault PIN security overlay
```

### Static Verification & Analyzer Commands
Ensure the project remains free of compiler issues prior to commits:
```bash
# Execute compilation and syntax checking
flutter analyze
```
