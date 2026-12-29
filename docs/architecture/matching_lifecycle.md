# SafeTalk Seeker-Listener Matching Lifecycle

This page describes the lifecycle of session requests, matching logic, and the beta vs. paid activation paths.

> **Current release (closed beta, `BETA_MODE=true`):** sessions are free, the Razorpay checkout step is skipped, and the assigned listener moves `pending → active` directly. The paid checkout path below exists in code but is inactive.

---

## 1. Interaction Flow Diagram

The state machine is driven by changes to the `sessions` collection in Firestore:

```mermaid
sequenceDiagram
    participant Seeker
    participant Firestore
    participant Cloud Functions
    participant Listener
    participant Razorpay

    Seeker->>Firestore: Create Session Request (status: "pending", languages, sessionKey)
    Note over Cloud Functions: Trigger: autoMatchSession (language + block filtering)
    Cloud Functions->>Firestore: Assign Listener UID
    Firestore->>Listener: Realtime Stream + FCM new-request push
    alt Closed beta (BETA_MODE = true, active today)
        Listener->>Firestore: Accept Session (status: "active", startedAt)
    else Paid mode (BETA_MODE = false, not active)
        Listener->>Firestore: Accept Session (status: "payment_pending")
        Seeker->>Razorpay: Open standard checkout (₹150)
        Razorpay-->>Seeker: Payment Captured
        Razorpay->>Cloud Functions: Webhook POST (x-razorpay-signature)
        Note over Cloud Functions: razorpayWebhook verifies HMAC + 15000 paise INR + idempotency
        Cloud Functions->>Firestore: Server-Authoritative Update (status: "active")
    end
    Note over Seeker,Listener: Route by sessionType: Agora voice via generateAgoraToken<br/>or AES-256-GCM encrypted chat via sessionKey
    Seeker->>Firestore: End session (status: "completed") / autoTimeoutSessions after 10 min
    Note over Seeker,Listener: Both screens stream terminal status and close
    Note over Cloud Functions: Trigger: onSessionCompleted
    Cloud Functions->>Firestore: Increment pendingPayout (₹5/min, 1–15 min) + credit_<sessionId> tx
```

---

## 2. Process Breakdown

1.  **Request Initiation**: `SessionService.createSessionRequest` writes `sessions/{sessionId}` with status `"pending"`, `sessionType` (`messages` or `voiceCall`), `languages` (seeker's preferred ISO codes), and a fresh random `sessionKey`.
2.  **Autonomous Server Matcher**: Firestore trigger `autoMatchSession` loads online `role: "listener"` users, requires overlap between `sessions/{id}.languages` and `listenerData.languagesSpoken`, excludes pairs present in either side's `blocks` records, and excludes `rejectedBy`. If no compatible listener is online, it marks the session `rejected` with `endedReason: "no_language_match"` (or `"no_listeners_available"`) and sends an in-app notification; otherwise it assigns `listenerId`, sends an in-app + FCM request notification.
3.  **Acceptance**:
    *   **Beta (default):** the assigned listener's accept writes `status: "active"` plus `startedAt`. `firestore.rules` explicitly permits this `pending → active` transition only for the assigned listener.
    *   **Paid mode (`BETA_MODE=false`):** acceptance writes `"payment_pending"` and the seeker opens Razorpay checkout. `razorpayWebhook` activates the session only on `payment.captured` with valid HMAC-SHA256 signature, `15000` paise / `INR`, and an unused `payment.id` (idempotent via `data.paymentId`). `payment.authorized` is ignored.
    *   In both modes, rules block reviving terminal states (`completed`, `cancelled`, `rejected`, `timeout`) and enforce immutable `seekerId`/`createdAt`/`listenerId`.
4.  **Agora Voice Session / Encrypted Chat**: `user_layout.dart` and `accept_user_screen.dart` route on `sessionType`: `voiceCall` → `VoiceCallScreen` (Agora channel = session ID, participant-checked token from `generateAgoraToken`), `messages` → `SessionChatScreen` (AES-256-GCM via `ChatCryptoService` using `sessionKey`).
5.  **Ending & Sync**: `_concludeSession` (chat) or `_endCallLocally` (voice) writes `status: "completed"` via `SessionService.endSession`. Both screens stream the session document and show a "Session Ended" dialog when it reaches a terminal status. `autoTimeoutSessions` completes active sessions older than 10 minutes every minute with `endedReason: "auto_timeout"`.
6.  **Ledger Credit**: `onSessionCompleted` runs on a non-idempotent `before.status != completed → after.status == completed` transition, uses only the server-assigned `listenerId`, computes `₹5/min` (min 1, max 15 min), increments `pendingPayout`, and writes a deterministic `credit_<sessionId>` transaction log + in-app notifications. Note: `pendingPayout` increment itself is not idempotent across function retries, and payouts are hard-disabled (`PAYOUTS_ENABLED = false`).

---

### Navigation
**◄ [Previous: Overview](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/overview.md)** | **[Table of Contents](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)** | **[Next: Database Schemas](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/database_schema.md) ──►**
