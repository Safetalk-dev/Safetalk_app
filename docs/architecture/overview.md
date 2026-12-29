# SafeTalk System Architecture Overview

This page describes the high-level architecture of the SafeTalk application, separated between client and backend components.

---

## 1. High-Level Diagram

```
       ┌────────────────────────────────────────────────────────┐
       │                      FLUTTER CLIENT                    │
       │  ┌──────────────┐   ┌──────────────┐   ┌─────────────┐ │
       │  │  UI Screens  │◄──►│ Controllers  │◄──►│   Models    │ │
       │  └──────────────┘   └──────┬───────┘   └─────────────┘ │
       │                            │                           │
       │                            ▼                           │
       │                     ┌──────────────┐                   │
       │                     │   Services   │                   │
       │                     └──────┬───────┘                   │
       └────────────────────────────┼───────────────────────────┘
                                    │
            ┌───────────────────────┼───────────────────────┐
            ▼                       ▼                       ▼
     ┌──────────────┐        ┌──────────────┐        ┌─────────────┐
     │Firebase Auth │        │  Firestore   │        │ Agora Voice │
     │Authentication│        │ Realtime DB  │        │   Calling   │
     └──────────────┘        └──────┬───────┘        └─────────────┘
                                    │
                                    ▼
                         ┌───────────────────────┐
                         │   Cloud Functions     │
                         │   & Payout Webhooks   │
                         └──────────┬────────────┘
                                    │
                                    ▼
                         ┌───────────────────────┐
                         │ Razorpay Payouts API  │
                         └───────────────────────┘
```

---

> **Current release (closed beta, `BETA_MODE=true`):** sessions start free when a listener accepts; Razorpay checkout and bank payouts are not enabled. See [Operations Handover Brief](../operations_handover_brief.md).

## 2. Client-Side Architecture (Flutter)

The Flutter application follows a clean separation of concerns:
*   **UI Screens ([app/lib/screens/](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/))**: Isolates Seeker pages ([user](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/user/)), Companion pages ([listener](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/listener/)), and shared screens (login, call screen, chat).
*   **Controllers ([app/lib/controllers/](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/controllers/))**: State managers driving UI updates. For example, [SessionController](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/controllers/session_controller.dart) connects Firestore events to screen actions.
*   **Models ([app/lib/models/](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/models/))**: Structured schemas parsing Firestore documents into Dart objects.
*   **Services ([app/lib/services/](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/services/))**: Independent wrapper modules for Auth, Firestore, Agora token/call integration, Razorpay payments (paid mode only), FCM, and local AES-256-GCM / PBKDF2 cryptography. Live voice calls use Agora RTC (`agora_rtc_engine`), not WebRTC.

---

## 3. Backend-Side Architecture (Firebase)

*   **Firebase Authentication**: Handles secure user registration, logins, and session persistence.
*   **Cloud Firestore**: Real-time Document Database that syncs profiles, active matched session records, chat rooms, and financial ledgers.
*   **Firebase Cloud Functions**: Runs background code on auth triggers, Firestore database triggers, pub/sub schedules, and HTTPS requests.

---

## 4. Platform Support & Device Scope (A7.6)

*   **Primary Tier — Mobile (Android & iOS)**:
    *   Target platforms for production release and end users.
    *   Features requiring native mobile hardware and SDKs: Agora RTC voice engine, Razorpay Checkout SDK (paid mode only), Google Play Services OAuth SSO, and FCM background notifications. Biometric app-lock (`local_auth`) is currently **disabled** on mobile.
*   **Secondary Tier — Desktop & Web (Development & Testing)**:
    *   Supported for rapid development cycles, widget testing, and CI automated verification.
    *   Platform-restricted features (e.g., native Razorpay checkout, Agora native mobile bindings) gracefully degrade with fallback notices or simulated overlays when executed on desktop environments. Video sessions are not live: the video UI is marked "Coming Soon" and blocked in `explore_screen.dart`.

---

### Navigation
**◄ [System Architecture Home](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)** | **[Table of Contents](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)** | **[Next: Matching Lifecycle](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/matching_lifecycle.md) ──►**
