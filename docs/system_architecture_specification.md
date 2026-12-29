# SafeTalk: System Architecture & Specifications Manual
## Project Table of Contents

This manual is divided into sub-pages to facilitate navigation across different sections of the SafeTalk system architecture and implementations.

> **Current release (29 December 2026):** free closed beta on Android, `BETA_MODE=true`, chat + Agora voice only, no in-app payments, bank payouts hard-disabled, direct signed APK download. For current operational state see the [Operations Handover Brief](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/operations_handover_brief.md).

---

### Page Index

1.  **[1. Architecture Overview](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/overview.md)**
    *   System architecture block diagram.
    *   Client separation of concerns (Screens, Controllers, Models, Services).
    *   Backend services components (Auth, Firestore, Functions).
2.  **[2. Seeker-Listener Matching Lifecycle](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/matching_lifecycle.md)**
    *   Step-by-step match-making sequence diagram.
    *   Matching logic, block filtering, and state transitions list.
    *   Beta immediate-start vs. paid standard checkout validation flow.
3.  **[3. Database Schemas & Indexes](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/database_schema.md)**
    *   Document structure mapping for `users`, `sessions`, `messages`, `ledgers`, `reports`, `admin_alerts`, and `blocks` collections.
    *   Firestore composite index settings and per-session `sessionKey` note.
4.  **[4. Security & Cryptography Protocols](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/security_cryptography.md)**
    *   Client-side Zero-Knowledge Encryption key derivation and GCM authentication tag.
    *   Firestore security rules permissions.
    *   Webhook signature verification checks.
5.  **[5. Billing & Automated Payout Ledger Systems](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/billing_payouts.md)**
    *   Tariff calculations and duration formulas (paid mode only; beta is free).
    *   Firestore credit triggers on session completion (₹5/min, 1–15 min).
    *   Payout settlement — **hard-disabled** (`PAYOUTS_ENABLED = false`); no real RazorpayX integration.
