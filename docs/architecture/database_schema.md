# SafeTalk Database Schema & Index Specifications

This page outlines the Firestore collections, subcollections, document schemas, and required database indexes.

---

## 1. Document Schema Definitions

### Users Collection (`users/{uid}`)
Defines the profile and configurations of app participants.
```json
{
  "uid": "String (Auth UID)",
  "email": "String",
  "displayName": "String (Moniker/moniker)",
  "role": "String (pending | user | listener | therapist | admin)",
  "profileComplete": "Boolean",
  "fcmToken": "String (FCM device token; also in users/{uid}/private/tokens)",
  "seekerData": {
    "walletBalance": "Double (Mock balance for local validations)",
    "preferredLanguages": ["en", "hi"],
    "safeCircle": ["UID_1", "UID_2"]
  },
  "listenerData": {
    "isOnline": "Boolean",
    "status": "String (online | busy | offline)",
    "languagesSpoken": ["en", "hi"],
    "specialties": ["Anxiety", "Grief", "Relationships"],
    "bio": "String",
    "stats": {
      "rating": "Double (e.g. 4.9)",
      "minutesListened": "Integer"
    }
  }
}
```

### Sessions Collection (`sessions/{sessionId}`)
Tracks the lifecycle of matching sessions.
```json
{
  "id": "String (Document ID)",
  "seekerId": "String (UID)",
  "seekerMoniker": "String",
  "seekerMoodTag": "String",
  "seekerConcern": "String",
  "listenerId": "String (UID | null)",
  "status": "String (pending | payment_pending | active | completed | cancelled | rejected | timeout)",
  "endedReason": "String (e.g. auto_timeout | no_language_match)",
  "sessionType": "String (voiceCall | messages | videoCall [legacy/unused])",
  "languages": ["en", "hi"],
  "sessionKey": "String (random per-session AES-256-GCM key material; required to decrypt messages)",
  "requestedAt": "Timestamp",
  "createdAt": "Timestamp",
  "startedAt": "Timestamp",
  "completedAt": "Timestamp",
  "paymentId": "String (Razorpay Payment ID - paid mode only)",
  "paymentAmount": "Integer (paise, paid mode only)",
  "paymentCurrency": "String (INR, paid mode only)",
  "rating": "Number (seeker rating, optional)",
  "feedback": "String (seeker feedback, optional)",
  "updatedAt": "Timestamp"
}
```
*Beta path:* `firestore.rules` allows the assigned listener to move `pending → active` directly (`BETA_MODE=true`); `pending → active` via `razorpayWebhook` is the paid-mode path. Clients may write `active → completed` on session end.

### Messages Subcollection (`sessions/{sessionId}/messages/{messageId}`)
Manages the real-time messages.
```json
{
  "text": "String (AES-256-GCM ciphertext payload)",
  "senderId": "String (UID)",
  "timestamp": "ServerTimestamp"
}
```
Decryption uses `sessionKey` from the parent `sessions/{sessionId}` document; chat and history refuse to display ciphertext until that key loads. Encrypted transcripts are retained indefinitely — there is no 30-day purge job.

### Ledgers Collection (`ledgers/{listenerId}`)
Financial transaction tracking (server-only writes).
```json
{
  "pendingPayout": "Double (Accrued beta earnings awaiting settlement; payouts hard-disabled)",
  "totalEarned": "Double (Historical earnings paid out)",
  "lastPayoutAt": "Timestamp",
  "updatedAt": "Timestamp"
}
```
Subcollections: `ledgers/{listenerId}/transactions/{txId}` (deterministic `credit_<sessionId>` credit entries and payout `"debit"` entries) and `ledgers/{listenerId}/payouts/{payoutId}` (currently unreachable because `PAYOUTS_ENABLED = false`).

### Safety Collections
```json
// reports/{reportId} — client can create only (reporterId == auth.uid); server-only read/update/delete
{ "reporterId": "UID", "isReportingListener": "Boolean", "targetName": "String", "targetUserId": "UID?", "sessionId": "String?", "reason": "String", "details": "String", "status": "open", "createdAt": "Timestamp" }

// admin_alerts/{reportId} — written by onSafetyReportCreated; no client access
{ "type": "safety_report", "reportId": "String", "status": "open", "severity": "critical | normal", "reporterId": "String", "targetUserId": "String", "targetName": "String", "sessionId": "String", "reason": "String", "details": "String", "createdAt": "Timestamp" }

// blocks/{blockId} — one-way block, enforced in matching in both directions
{ "blockerId": "UID", "blockedUid": "UID", "reason": "String?", "createdAt": "Timestamp" }
```

---

## 2. Required Firestore Indexes

To query companions based on language and online status efficiently, the following composite index is configured inside [firestore.indexes.json](https://github.com/Safetalk-dev/Safetalk_app/blob/main/firestore.indexes.json):
*   **Collection Group**: `users`
*   **Query Scope**: `COLLECTION`
*   **Indexed Fields**:
    1.  `role` (Ascending)
    2.  `listenerData.isOnline` (Ascending)
    3.  `listenerData.languagesSpoken` (Array Config: Contains)
*   Plus `sessions` indexes on `(seekerId ASC, createdAt DESC)` and `(listenerId ASC, createdAt DESC)` for history queries.

The Cloud Function `autoMatchSession` does **not** use the `array-contains-any` query: it loads online listeners and filters by `sessions/{id}.languages` against each `listenerData.languagesSpoken` in code, while excluding `blocks` pairs in both directions.

---

### Navigation
**◄ [Previous: Matching Lifecycle](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/matching_lifecycle.md)** | **[Table of Contents](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/system_architecture_specification.md)** | **[Next: Security & Cryptography](https://github.com/Safetalk-dev/Safetalk_app/blob/main/docs/architecture/security_cryptography.md) ──►**
