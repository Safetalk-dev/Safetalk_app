# SafeTalk Billing & Automated Payout Ledger Systems

This document describes the financial architecture, billing tariff, and ledger audit mechanisms governing SafeTalk sessions and listener payouts (A3.1 - D-06).

> **Beta status (29 December 2026):** The shipped closed-beta build runs with `BETA_MODE=true` — seekers are **not charged** and sessions start free when a listener accepts. Listener earnings credits below are simulated accounting entries only, and `processPayout` is hard-disabled (`PAYOUTS_ENABLED = false`). The paid flow described here is implemented in code but **not active**. Do not enable it without real payouts and a payment security review; see the [Operations Handover Brief](../operations_handover_brief.md).

---

## 1. Rate Tariff & Economics Specification (paid mode, not active in beta)

SafeTalk's paid-mode financial model is:

*   **Seeker Session Charge (paid mode)**: **₹150.00 INR** flat fee per session (up to 10 minutes), captured server-authoritatively via Razorpay standard checkout and verified via webhook HMAC signatures (`payment.captured`, amount/currency check, idempotent on `paymentId`).
*   **Listener Remuneration Rate**: **₹5.00 INR** per minute metered against verified call/chat session duration.
*   **Minimum Duration**: 1 minute.
*   **Standard Ceiling**: 10 minutes (maximum earned: ₹50.00 INR per standard session; hard capped at 15 minutes for grace periods).
*   **Platform Take / Infrastructure Margin**: **₹100.00 INR** retained for Agora RTC media servers, Firebase infrastructure, SMS/FCM delivery, and gateway processing fees.
*   **Calculation Formula**:
    $$\text{Earned Amount} = \min(15, \max(1, \text{Elapsed Minutes})) \times ₹5.00$$

---

## 2. Server-Authoritative Ledger Flow

```
[Session ended status: "completed"]
               │
               ▼
[Trigger: onSessionCompleted Function]
               │ Calculates duration (completedAt - startedAt)
               ▼
[Atomic Transaction in Firestore: /ledgers/{listenerUid}]
               ├── Increment pendingPayout by earned amount
               └── Append credit entry to /ledgers/{listenerUid}/transactions/{txId}
```

1.  **Session Completion**: When a session moves to status `"completed"`, the `onSessionCompleted` trigger calculates the verified session duration using Firestore server timestamps (`completedAt - startedAt`).
2.  **Atomic Firestore Ledger Updates**: The function increments the listener's ledger details dynamically in Firestore:
    ```javascript
    await db.collection("ledgers").doc(listenerUid).set({
      pendingPayout: FieldValue.increment(earned),
      updatedAt: FieldValue.serverTimestamp()
    }, { merge: true });
    ```
3.  **Transaction Audit Log**: A credit record is written to `/ledgers/{listenerUid}/transactions/{txId}`:
    ```javascript
    await txRef.set({
      type: "credit",
      amount: earned,
      sessionId: sessionId,
      durationMinutes: minutes,
      ratePerMinute: 5.0,
      timestamp: FieldValue.serverTimestamp(),
      description: `Peer Session (${minutes} mins)`
    });
    ```
    *This runs fully isolated on the server side; security rules forbid client-side write access to ledgers and transactions.*
    *Idempotency caveat:* the `transactions/credit_<sessionId>` document ID is deterministic, but `pendingPayout: FieldValue.increment(earned)` is not guarded by that ID. A Cloud Function retry can double-credit `pendingPayout`; fix this before paid launch. Credits use the server-assigned `listenerId` only (client-writable target UID fields are ignored).

---

## 3. Payout Settlement & Bank Transfer — **DISABLED in closed beta**

1.  **Payout Request**: When the listener requests a settlement via the [TransactionsScreen](https://github.com/Safetalk-dev/Safetalk_app/blob/main/app/lib/screens/listener/transactions_screen.dart) or Profile screen, it calls the HTTPS callable function `processPayout`.
2.  **Hard gate**: `processPayout` sets `PAYOUTS_ENABLED = false` and immediately throws `failed-precondition` ("Bank payouts are not enabled in this release. Your pending earnings are safe and will be payable once payouts go live."). **No settlement transaction executes and no bank transfer is made.**
3.  **Authorization (only reachable if the gate is removed)**: `request.auth.uid === listenerUid` or admin privileges; client-supplied amounts are ignored.
4.  **Unreachable settlement code (specification only, unsafe as written)**: within a Firestore transaction it reads `pendingPayout`, resets it to `0.0`, increments `totalEarned`, sets `lastPayoutAt: FieldValue.serverTimestamp()`, and appends `/ledgers/{listenerUid}/payouts/{payoutId}` plus a `"debit"` transaction. The payout ID uses `Date.now()`, so retries can create duplicate records.
5.  **Missing RazorpayX integration**: the only API call is `logger.info("Triggering RazorpayX Payout ...")` / `"Mocking RazorpayX API call"`. Even if `PAYOUTS_ENABLED` were flipped, the function would mark a debit and payout as `"completed"` **without calling any bank payout provider**. Real RazorpayX (or equivalent) settlement plus verified webhooks must be implemented before any paid launch.

---

### Navigation
**◄ [Previous: Security & Cryptography](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/security_cryptography.md)** | **[Table of Contents](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)** | Next: None
