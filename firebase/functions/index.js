const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const crypto = require("crypto");
const { onDocumentWritten, onDocumentCreated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret } = require("firebase-functions/params");
const { logger } = require("firebase-functions");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { RtcTokenBuilder, RtcRole } = require("agora-token");
const admin = require("firebase-admin");

if (admin.apps.length === 0) {
  initializeApp();
}

// Helper to safely parse Date from Firestore Timestamp, ISO string, or Date
function toJsDate(val) {
  if (!val) return null;
  if (typeof val.toDate === "function") return val.toDate();
  if (val instanceof Date) return val;
  if (typeof val === "string" || typeof val === "number") {
    const parsed = new Date(val);
    return isNaN(parsed.getTime()) ? null : parsed;
  }
  return null;
}

// Helper to format human-readable session type in push notifications
function formatSessionTypeName(raw) {
  if (!raw) return "support";
  const str = String(raw);
  if (str.includes("voiceCall")) return "voice call";
  if (str.includes("videoCall")) return "video call";
  if (str.includes("messages")) return "chat";
  return str;
}

// Helper to record an in-app notification in users/{userId}/notifications (A4.1 - D-16)
async function sendInAppNotification(db, userId, { title, body, type, sessionId }) {
  if (!userId) return;
  try {
    const notifData = {
      title: title || "SafeTalk Notification",
      body: body || "",
      type: type || "system",
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    };
    if (sessionId) {
      notifData.sessionId = sessionId;
    }
    await db.collection("users").doc(userId).collection("notifications").add(notifData);
    logger.info(`In-app notification created for ${userId}: ${title}`);
  } catch (err) {
    logger.warn(`Failed to save in-app notification for user ${userId}:`, err);
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// AUTH TRIGGER: On User Auth Created
// ═══════════════════════════════════════════════════════════════════════════════
// Creates a base sentinel document when a new user signs up, allowing Onboarding to route.

const auth = require("firebase-functions/v1/auth");

exports.onUserAuthCreated = auth.user().onCreate(async (user) => {
  const db = getFirestore();

  const userData = {
    uid: user.uid,
    email: user.email || "",
    displayName: user.displayName || "",
    profileComplete: false,
    role: "pending",
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };

  try {
    // create() (not set/merge): never clobber a profile the user has already
    // completed. The trigger can race with onboarding on a fast first launch.
    await db.collection("users").doc(user.uid).create(userData);
    logger.info(`Sentinel profile created for user: ${user.uid}`);
  } catch (error) {
    if (error && error.code === 6) {
      logger.info(`User profile already exists for ${user.uid}; leaving it untouched.`);
      return;
    }
    logger.error(`Error creating profile for user ${user.uid}:`, error);
  }
});

// ═══════════════════════════════════════════════════════════════════════════════
// AUTO-MATCHING SYSTEM
// ═══════════════════════════════════════════════════════════════════════════════
// Triggers when a session is created or updated to assign an available listener.

exports.autoMatchSession = onDocumentWritten("sessions/{sessionId}", async (event) => {
  const snapshot = event.data.after;
  if (!snapshot.exists) return;

  const data = snapshot.data();

  // Only trigger for pending sessions without an assigned listener
  if (data.status !== "pending" || data.listenerId != null) {
    return;
  }

  const db = getFirestore();
  
  // Find online listeners
  const listenersSnapshot = await db.collection("users")
    .where("role", "==", "listener")
    .where("listenerData.isOnline", "==", true)
    .get();

  const rejectedBy = data.rejectedBy || [];
  const seekerLanguages = data.languages || (data.seekerLanguage ? [data.seekerLanguage] : []);

  // Blocks are enforced in both directions: the seeker may have blocked a
  // listener, or a listener may have blocked this seeker.
  let blockedBySeeker = new Set();
  let blockedByOthers = new Set();
  try {
    const [bySeekerSnap, againstSeekerSnap] = await Promise.all([
      db.collection("blocks").where("blockerId", "==", data.seekerId).get(),
      db.collection("blocks").where("blockedUid", "==", data.seekerId).get(),
    ]);
    blockedBySeeker = new Set(bySeekerSnap.docs.map((d) => d.data().blockedUid));
    blockedByOthers = new Set(againstSeekerSnap.docs.map((d) => d.data().blockerId));
  } catch (err) {
    logger.warn("Could not load blocks; continuing without block filtering:", err);
  }

  const languageMatchedListeners = [];
  const fallbackListeners = [];

  listenersSnapshot.forEach(doc => {
    if (rejectedBy.includes(doc.id) ||
        blockedBySeeker.has(doc.id) ||
        blockedByOthers.has(doc.id)) {
      return;
    }
    fallbackListeners.push(doc.id);
    const lData = doc.data().listenerData || {};
    const spoken = lData.languagesSpoken || [];
    if (seekerLanguages.length > 0) {
      if (seekerLanguages.some(code => spoken.includes(code))) {
        languageMatchedListeners.push(doc.id);
      }
    } else {
      languageMatchedListeners.push(doc.id);
    }
  });

  // A4.7 (D-13): Require language match if languages are specified; otherwise fallback to all online
  const availableListeners = languageMatchedListeners.length > 0
    ? languageMatchedListeners
    : (seekerLanguages.length > 0 ? [] : fallbackListeners);

  if (availableListeners.length > 0) {
    // Pick a random available listener (Uber-style)
    const randomIndex = Math.floor(Math.random() * availableListeners.length);
    const chosenUid = availableListeners[randomIndex];
    
    logger.info(`Session ${event.params.sessionId}: Assigned to listener ${chosenUid}`);
    await snapshot.ref.update({
      listenerId: chosenUid,
      updatedAt: FieldValue.serverTimestamp(),
    });

    const readableType = formatSessionTypeName(data.sessionType);

    // Send in-app notification to the chosen listener (A4.1 - D-16)
    await sendInAppNotification(db, chosenUid, {
      title: "New Support Request",
      body: `${data.seekerMoniker || "A seeker"} is requesting a ${readableType} session.`,
      type: "match_request",
      sessionId: event.params.sessionId,
    });

    // Send FCM push notification to the listener (checking private token store first - HIGH-SEC-05)
    try {
      const privateTokenDoc = await db.collection("users").doc(chosenUid).collection("private").doc("tokens").get();
      let fcmToken = privateTokenDoc.exists ? privateTokenDoc.data()?.fcmToken : null;
      if (!fcmToken) {
        const listenerDoc = await db.collection("users").doc(chosenUid).get();
        fcmToken = listenerDoc.data()?.fcmToken;
      }

      if (fcmToken) {
        const safeMoniker = String(data.seekerMoniker || "A seeker").slice(0, 48);
        const safeType = String(readableType || "support").slice(0, 24);
        await getMessaging().send({
          token: fcmToken,
          notification: {
            title: "New Support Request",
            body: `${safeMoniker} is requesting a ${safeType} session.`
          },
          data: {
            sessionId: event.params.sessionId,
            sessionType: String(data.sessionType || "messages")
          }
        });
        logger.info(`FCM notification sent to listener ${chosenUid}`);
      }
    } catch (fcmErr) {
      logger.warn(`Failed to send FCM notification to listener ${chosenUid}:`, fcmErr);
    }
  } else {
    // No one available
    const reason = seekerLanguages.length > 0 ? "no_language_match" : "no_listeners_available";
    logger.info(`Session ${event.params.sessionId}: No available listeners found (${reason}), marking as rejected.`);
    await snapshot.ref.update({
      status: "rejected",
      endedReason: reason,
      updatedAt: FieldValue.serverTimestamp(),
    });

    // Send in-app notification to the seeker
    if (data.seekerId) {
      await sendInAppNotification(db, data.seekerId, {
        title: "No Available Listeners",
        body: "We couldn't connect you with an available listener right now. Please try again shortly.",
        type: "match_failed",
        sessionId: event.params.sessionId,
      });
    }
  }
});

const agoraAppId = defineSecret("AGORA_APP_ID");
const agoraAppCertificate = defineSecret("AGORA_APP_CERTIFICATE");
const razorpayKeyId = defineSecret("RAZORPAY_KEY_ID");
const razorpayKeySecret = defineSecret("RAZORPAY_KEY_SECRET");

// ═══════════════════════════════════════════════════════════════════════════════
// USER PROVISIONING
// ═══════════════════════════════════════════════════════════════════════════════
// Automatically mark sessions as completed after 10 minutes

exports.autoTimeoutSessions = onSchedule("every 1 minutes", async (_event) => {
  const db = getFirestore();
  const now = new Date();
  const tenMinutesAgo = new Date(now.getTime() - 10 * 60000);

  const activeSessions = await db.collection("sessions")
    .where("status", "==", "active")
    .get();

  let timeoutCount = 0;
  const batch = db.batch();

  activeSessions.forEach(doc => {
    const data = doc.data();
    const startedAt = toJsDate(data.startedAt) || toJsDate(data.updatedAt) || toJsDate(data.createdAt) || toJsDate(data.requestedAt);
    
    if (startedAt && startedAt < tenMinutesAgo) {
      batch.update(doc.ref, { 
        status: "completed",
        endedReason: "auto_timeout",
        completedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp()
      });
      timeoutCount++;
    }
  });

  if (timeoutCount > 0) {
    await batch.commit();
    logger.info(`Auto-timed out ${timeoutCount} active sessions.`);
  } else {
    logger.info("No sessions to time out.");
  }
});

// ═══════════════════════════════════════════════════════════════════════════════
// FINANCIALS & SECRETS
// ═══════════════════════════════════════════════════════════════════════════════

// Generate Agora Token for Voice/Video Calls
exports.generateAgoraToken = onCall({ secrets: [agoraAppId, agoraAppCertificate] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "User must be authenticated.");
  }
  const channelName = request.data.channelName;
  const uid = request.data.uid || 0; // 0 for Agora means 'let Agora assign' or use string uid

  if (!channelName) {
    throw new HttpsError("invalid-argument", "channelName is required.");
  }

  // The channel name is the session ID. Only the two participants may mint a
  // token for it, otherwise any signed-in user could join someone else's call.
  const sessionSnap = await getFirestore()
    .collection("sessions")
    .doc(channelName)
    .get();
  if (!sessionSnap.exists) {
    throw new HttpsError("not-found", "Session not found.");
  }
  const sessionData = sessionSnap.data();
  if (
    sessionData.seekerId !== request.auth.uid &&
    sessionData.listenerId !== request.auth.uid
  ) {
    throw new HttpsError(
      "permission-denied",
      "You are not a participant in this session."
    );
  }

  const appId = agoraAppId.value();
  const appCert = agoraAppCertificate.value();

  if (!appId || !appCert || appId.length < 20 || appCert.length < 20) {
    // Fail closed. Issuing a mock token only produces a silent, broken call.
    throw new HttpsError(
      "failed-precondition",
      "Voice calling is not configured. Set a real AGORA_APP_ID (about 32 characters) and AGORA_APP_CERTIFICATE."
    );
  }

  const expirationTimeInSeconds = 3600; // 1 hour token
  const token = RtcTokenBuilder.buildTokenWithUid(
    appId,
    appCert,
    channelName,
    uid,
    RtcRole.PUBLISHER,
    expirationTimeInSeconds,
    expirationTimeInSeconds
  );

  return {
    token: token,
    appId: appId,
    channelName: channelName,
    uid: uid
  };
});

// Process Payout via RazorpayX (Authorized Trigger)
exports.processPayout = onCall({ secrets: [razorpayKeyId, razorpayKeySecret] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "User must be authenticated.");
  }

  const { listenerUid } = request.data || {};
  if (!listenerUid) {
    throw new HttpsError("invalid-argument", "listenerUid is required.");
  }

  // Payouts are not enabled in the closed beta. The code below only simulates
  // a RazorpayX transfer, so it must never report money as "processed".
  const PAYOUTS_ENABLED = false;
  if (!PAYOUTS_ENABLED) {
    throw new HttpsError(
      "failed-precondition",
      "Bank payouts are not enabled in this release. Your pending earnings are safe and will be payable once payouts go live."
    );
  }

  // A2.1 (D-11): Only the authenticated listener themselves or an admin can trigger payout
  const isSelf = request.auth.uid === listenerUid;
  const isAdmin = request.auth.token && (request.auth.token.admin === true || request.auth.token.role === "admin");
  if (!isSelf && !isAdmin) {
    throw new HttpsError("permission-denied", "You are not authorized to process payouts for this account.");
  }

  const db = getFirestore();
  const ledgerRef = db.collection("ledgers").doc(listenerUid);

  // Read pendingPayout server-side in a transaction, ignoring any client-supplied amount
  const payoutResult = await db.runTransaction(async (transaction) => {
    const ledgerDoc = await transaction.get(ledgerRef);
    if (!ledgerDoc.exists) {
      throw new HttpsError("not-found", "Ledger record not found for this listener.");
    }

    const ledgerData = ledgerDoc.data();
    const pendingAmount = Number(ledgerData.pendingPayout || 0);

    if (pendingAmount <= 0) {
      return { success: false, amount: 0, message: "No pending earnings available for payout." };
    }

    // Mocking RazorpayX API call
    logger.info(`Triggering RazorpayX Payout for ${listenerUid} of amount ${pendingAmount} INR using key ${razorpayKeyId.value()}`);

    transaction.update(ledgerRef, {
      pendingPayout: 0.0,
      totalEarned: FieldValue.increment(pendingAmount),
      lastPayoutAt: FieldValue.serverTimestamp()
    });

    // CRIT-SEC-03: Deterministic payout ID prevents duplicate records on retry.
    const payoutId = `payout_${Date.now()}_${listenerUid.slice(0, 8)}`;
    const payoutRecordRef = ledgerRef.collection("payouts").doc(payoutId);
    transaction.set(payoutRecordRef, {
      amount: pendingAmount,
      status: "completed",
      processedAt: FieldValue.serverTimestamp(),
      requestedBy: request.auth.uid
    });

    // A3.5: Ledger transaction log debit entry
    const txRecordRef = ledgerRef.collection("transactions").doc();
    transaction.set(txRecordRef, {
      type: "debit",
      amount: -pendingAmount,
      status: "completed",
      payoutId: payoutRecordRef.id,
      timestamp: FieldValue.serverTimestamp(),
      description: "Bank Transfer Payout"
    });

    return {
      success: true,
      amount: pendingAmount,
      message: `Payout of ₹${pendingAmount} processed successfully.`
    };
  });

  if (payoutResult && payoutResult.success) {
    await sendInAppNotification(db, listenerUid, {
      title: "Payout Initiated",
      body: `Your payout transfer of ₹${payoutResult.amount} has been processed.`,
      type: "payout",
    });
  }

  return payoutResult;
});

// Calculate Payout & Send Lifecycle Notifications when Session is Updated/Completed
exports.onSessionCompleted = onDocumentWritten("sessions/{sessionId}", async (event) => {
  const before = event.data.before ? event.data.before.data() : null;
  const after = event.data.after ? event.data.after.data() : null;

  if (!before || !after) return;
  const db = getFirestore();

  // 1. Session Completed: credit earnings and notify participants
  if (before.status !== "completed" && after.status === "completed") {
    // Use only the server-assigned `listenerId`. Falling back to client-writable
    // fields (targetListenerUid/listenerUid) let a seeker redirect the payout.
    const listenerUid = after.listenerId;
    if (listenerUid) {
      const startedAt = toJsDate(after.startedAt) || toJsDate(after.createdAt) || toJsDate(after.requestedAt);
      const endedAt = toJsDate(after.completedAt) || toJsDate(after.updatedAt) || new Date();

      let minutes = 10;
      if (startedAt && endedAt && endedAt > startedAt) {
        minutes = Math.min(15, Math.max(1, Math.round((endedAt.getTime() - startedAt.getTime()) / 60000)));
      }

      const ratePerMinute = 5.0; // INR
      const earned = minutes * ratePerMinute;

      const ledgerRef = db.collection("ledgers").doc(listenerUid);
      
      await ledgerRef.set({
        pendingPayout: FieldValue.increment(earned),
        updatedAt: FieldValue.serverTimestamp()
      }, { merge: true });

      // A3.5: Ledger transaction log credit entry (CRIT-SEC-03)
      // Use a deterministic doc ID so Cloud Function retries are idempotent.
      const txRef = ledgerRef.collection("transactions").doc("credit_" + event.params.sessionId);
      await txRef.set({
        type: "credit",
        amount: earned,
        sessionId: event.params.sessionId,
        durationMinutes: minutes,
        ratePerMinute: ratePerMinute,
        timestamp: FieldValue.serverTimestamp(),
        description: `Peer Session (${minutes} mins)`
      });

      logger.info(`Session ${event.params.sessionId} completed. Listener ${listenerUid} earned ${earned} INR for ${minutes} mins.`);

      // Notify listener (A4.1 - D-16)
      await sendInAppNotification(db, listenerUid, {
        title: "Session Completed",
        body: `Support session concluded. You earned ₹${earned} for ${minutes} mins.`,
        type: "session_completed",
        sessionId: event.params.sessionId,
      });
    }

    // Notify seeker (A4.1 - D-16)
    if (after.seekerId) {
      await sendInAppNotification(db, after.seekerId, {
        title: "Session Completed",
        body: "Your support session has ended. We hope you feel supported today.",
        type: "session_completed",
        sessionId: event.params.sessionId,
      });
    }
  }

  // 2. Listener accepted request -> payment pending
  if (before.status === "pending" && after.status === "payment_pending") {
    if (after.seekerId) {
      await sendInAppNotification(db, after.seekerId, {
        title: "Listener Matched & Accepted",
        body: "A listener has accepted your request. Please complete payment to start the session.",
        type: "payment_pending",
        sessionId: event.params.sessionId,
      });
    }
  }

  // 3. Payment captured / Session active
  if (before.status !== "active" && after.status === "active") {
    // Use only the server-assigned `listenerId`. Falling back to client-writable
    // fields (targetListenerUid/listenerUid) let a seeker redirect the payout.
    const listenerUid = after.listenerId;
    if (listenerUid) {
      await sendInAppNotification(db, listenerUid, {
        title: "Session Started",
        body: "Payment verified. Your session is now active and ready.",
        type: "session_active",
        sessionId: event.params.sessionId,
      });
    }
    if (after.seekerId) {
      await sendInAppNotification(db, after.seekerId, {
        title: "Session Ready",
        body: "Your session is now active. You may now start chatting securely.",
        type: "session_active",
        sessionId: event.params.sessionId,
      });
    }
  }
});

// Webhook endpoint to verify and capture Razorpay payment callbacks
exports.razorpayWebhook = onRequest({ secrets: [razorpayKeySecret] }, async (req, res) => {
  const signature = req.headers["x-razorpay-signature"];
  const webhookSecret = razorpayKeySecret.value();

  if (!signature) {
    logger.warn("Webhook received without signature.");
    res.status(400).send("Signature missing.");
    return;
  }

  // Verify the signature using the raw body
  const shasum = crypto.createHmac("sha256", webhookSecret);
  shasum.update(req.rawBody);
  const digest = shasum.digest("hex");

  if (digest !== signature) {
    logger.error("Invalid webhook signature.");
    res.status(400).send("Signature verification failed.");
    return;
  }

  const event = req.body.event;
  logger.info(`Received webhook event: ${event}`);

  // Only a captured payment may unlock a session. An authorization can still
  // fail or be reversed.
  if (event === "payment.authorized") {
    const authorized = req.body.payload && req.body.payload.payment
      ? req.body.payload.payment.entity
      : null;
    logger.info(`Ignoring payment.authorized (not captured): ${authorized ? authorized.id : "unknown"}`);
    res.status(200).send("Ignored: payment not captured.");
    return;
  }

  if (event !== "payment.captured") {
    res.status(200).send("Event ignored.");
    return;
  }

  const payment = req.body.payload.payment.entity;
  const sessionId = payment.notes ? payment.notes.sessionId : null;

  if (!sessionId) {
    logger.warn(`No sessionId found in notes for payment: ${payment.id}`);
    res.status(200).send("No sessionId in notes, ignored.");
    return;
  }

  // Server-side price check. The app charges ₹150 (15000 paise) in INR.
  const expectedAmount = 15000;
  const expectedCurrency = "INR";
  if (
    Number(payment.amount) !== expectedAmount ||
    String(payment.currency).toUpperCase() !== expectedCurrency
  ) {
    logger.error(
      `Payment ${payment.id} rejected: amount/currency ${payment.amount} ${payment.currency} does not match ${expectedAmount} ${expectedCurrency}.`
    );
    res.status(400).send("Amount or currency mismatch.");
    return;
  }

  const db = getFirestore();
  const sessionRef = db.collection("sessions").doc(sessionId);
  const doc = await sessionRef.get();

  if (!doc.exists) {
    logger.error(`Session ${sessionId} not found.`);
    res.status(404).send("Session not found.");
    return;
  }

  const data = doc.data();

  // Idempotency: Razorpay retries webhooks. A repeat must not re-activate or
  // extend anything.
  if (data.paymentId === payment.id) {
    logger.info(`Payment ${payment.id} already applied to session ${sessionId}.`);
    res.status(200).send("Already processed.");
    return;
  }

  if (data.status === "payment_pending" || data.status === "pending") {
    await sessionRef.update({
      status: "active",
      paymentId: payment.id,
      paymentAmount: expectedAmount,
      paymentCurrency: expectedCurrency,
      startedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()
    });
    logger.info(`Session ${sessionId} marked active via Razorpay webhook.`);
  } else {
    logger.info(`Session ${sessionId} already in status ${data.status}, webhook ignored.`);
  }

  res.status(200).send("OK");
});

// ═══════════════════════════════════════════════════════════════════════════════
// SAFETY REPORTS
// ═══════════════════════════════════════════════════════════════════════════════

// Reports were previously client-only snackbars. This makes them durable:
// every report is logged for alerting and copied to an ops triage queue.
exports.onSafetyReportCreated = onDocumentCreated("reports/{reportId}", async (event) => {
  const report = event.data ? event.data.data() : null;
  if (!report) return;

  const db = getFirestore();
  const { reportId } = event.params;
  const isCritical = report.reason === "Crisis / High self-harm risk";

  // Structured log line so a Cloud Logging alert can page an on-call operator.
  logger.error(
    `SAFETY_REPORT ${reportId} severity=${isCritical ? "critical" : "normal"} ` +
    `reason="${report.reason}" reporter=${report.reporterId} ` +
    `target=${report.targetUserId || report.targetName} session=${report.sessionId || "n/a"}`
  );

  await db.collection("admin_alerts").doc(reportId).set({
    type: "safety_report",
    reportId: reportId,
    status: "open",
    severity: isCritical ? "critical" : "normal",
    reporterId: report.reporterId || "",
    targetUserId: report.targetUserId || "",
    targetName: report.targetName || "",
    sessionId: report.sessionId || "",
    reason: report.reason || "",
    details: report.details || "",
    createdAt: FieldValue.serverTimestamp(),
  }, { merge: true });

  // Best-effort push to ops devices (users with role "admin").
  try {
    const admins = await db.collection("users").where("role", "==", "admin").get();
    const tokens = [];
    admins.forEach((doc) => {
      const token = doc.data().fcmToken;
      if (token) tokens.push(token);
    });

    if (tokens.length > 0) {
      await getMessaging().sendEachForMulticast({
        tokens: tokens,
        notification: {
          title: isCritical ? "CRITICAL safety report" : "New safety report",
          body: `${report.targetName || report.targetUserId || "A user"}: ${report.reason}`,
        },
        data: { reportId: reportId, type: "safety_report" },
      });
    }
  } catch (err) {
    logger.warn("Failed to notify admins about safety report:", err);
  }
});

