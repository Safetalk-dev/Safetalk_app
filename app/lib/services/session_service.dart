import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:app/models/session_model.dart';
import 'package:app/services/chat_crypto_service.dart';

class SessionService {
  final FirebaseFirestore _firestore;

  SessionService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Creates a new session request
  Future<String> createSessionRequest({
    required String seekerId,
    required String seekerMoniker,
    required String seekerMoodTag,
    required String seekerConcern,
    required String sessionType,
    List<String> languages = const [],
  }) async {
    final docRef = _firestore.collection('sessions').doc();
    final sessionKey = ChatCryptoService.generateSessionKey();
    final json = {
      'seekerId': seekerId,
      'seekerMoniker': seekerMoniker,
      'seekerMoodTag': seekerMoodTag,
      'seekerConcern': seekerConcern,
      'status': 'pending',
      'sessionType': SessionModel.normalizeSessionType(sessionType),
      'sessionKey': sessionKey,
      'languages': languages,
      'requestedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'rejectedBy': [],
    };

    await docRef.set(json);
    return docRef.id;
  }

  /// Listens to session updates
  Stream<SessionModel?> streamSession(String sessionId) {
    return _firestore.collection('sessions').doc(sessionId).snapshots().map((
      doc,
    ) {
      if (!doc.exists || doc.data() == null) return null;
      return SessionModel.fromJson(doc.data()!, doc.id);
    });
  }

  /// One-shot fetch of a session document (used to eagerly populate the
  /// session key without waiting for the first stream event — CRIT-SEC-04).
  Future<SessionModel?> getSession(String sessionId) async {
    final doc = await _firestore.collection('sessions').doc(sessionId).get();
    if (!doc.exists || doc.data() == null) return null;
    return SessionModel.fromJson(doc.data()!, doc.id);
  }

  /// Listens to requests assigned to a listener.
  ///
  /// Fix: the previous query filtered `status == "pending"` only, so a session
  /// vanished the moment the listener accepted it (status becomes
  /// `payment_pending`, then `active`). The listener never saw the payment
  /// buffer or the active session, and the two-device call never connected.
  ///
  /// We query by `listenerId` only (no composite index required) and filter in
  /// Dart, keeping `pending`, `payment_pending`, and `active`, with `active`
  /// first so the call launches as soon as payment/acceptance completes.
  Stream<List<SessionModel>> streamIncomingRequests(String listenerId) {
    return _firestore
        .collection('sessions')
        .where('listenerId', isEqualTo: listenerId)
        .snapshots()
        .map((snapshot) {
          final live = snapshot.docs
              .map((doc) => SessionModel.fromJson(doc.data(), doc.id))
              .where(
                (s) =>
                    s.status == 'pending' ||
                    s.status == 'payment_pending' ||
                    s.status == 'active',
              )
              .toList();

          int rank(String status) {
            switch (status) {
              case 'active':
                return 0;
              case 'payment_pending':
                return 1;
              default:
                return 2;
            }
          }

          live.sort((a, b) => rank(a.status).compareTo(rank(b.status)));
          return live;
        });
  }

  // ---------------------------------------------------------------------------
  // CHAT METHODS
  // ---------------------------------------------------------------------------

  /// Sends a message to a session's chat subcollection.
  /// Note: Encryption should ideally happen before this point.
  Future<void> sendMessage(
    String sessionId,
    String text,
    String senderId,
  ) async {
    final msgData = {
      'text': text,
      'senderId': senderId,
      'timestamp': FieldValue.serverTimestamp(),
    };

    await _firestore
        .collection('sessions')
        .doc(sessionId)
        .collection('messages')
        .add(msgData);
  }

  /// Streams messages from a session's chat subcollection, ordered by time.
  Stream<List<Map<String, dynamic>>> streamMessages(String sessionId) {
    return _firestore
        .collection('sessions')
        .doc(sessionId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            final data = doc.data();
            return {
              'id': doc.id,
              'text': data['text'] ?? '',
              'senderId': data['senderId'] ?? '',
              'timestamp': data['timestamp'],
            };
          }).toList();
        });
  }

  /// Listener accepts session
  ///
  /// In closed-beta mode the session starts immediately (no payment step), so
  /// both devices receive `active` and join the call.
  Future<void> acceptSession(
    String sessionId, {
    bool startImmediately = false,
  }) async {
    await _firestore.collection('sessions').doc(sessionId).update({
      'status': startImmediately ? 'active' : 'payment_pending',
      if (startImmediately) 'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Listener rejects session
  Future<void> rejectSession(String sessionId, String listenerId) async {
    await _firestore.collection('sessions').doc(sessionId).update({
      'listenerId': FieldValue.delete(),
      'rejectedBy': FieldValue.arrayUnion([listenerId]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// End session
  Future<void> endSession(String sessionId) async {
    await _firestore.collection('sessions').doc(sessionId).update({
      'status': 'completed',
      'completedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Submit seeker rating and feedback for completed session (HIGH-BUG-05)
  Future<void> submitSessionRating({
    required String sessionId,
    required int rating,
    int? sessionRating,
    String? feedback,
  }) async {
    final sessionRef = _firestore.collection('sessions').doc(sessionId);
    await sessionRef.update({
      'rating': rating,
      'sessionRating': ?sessionRating,
      if (feedback != null && feedback.isNotEmpty) 'feedback': feedback,
      'ratedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final reviewRef = sessionRef.collection('reviews').doc();
    await reviewRef.set({
      'rating': rating,
      'sessionRating': ?sessionRating,
      if (feedback != null && feedback.isNotEmpty) 'feedback': feedback,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Cancel session
  Future<void> cancelSession(String sessionId) async {
    await _firestore.collection('sessions').doc(sessionId).update({
      'status': 'cancelled',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Persist a safety report.
  ///
  /// Previously the report dialog only showed a snackbar, so an urgent safety
  /// signal vanished with the dialog. Writing to `reports` gives the safety
  /// team a durable queue (a Cloud Function fan-outs an ops alert).
  Future<void> submitSafetyReport({
    required String reporterId,
    required bool isReportingListener,
    required String targetName,
    required String reason,
    required String details,
    String? targetUserId,
    String? sessionId,
  }) async {
    await _firestore.collection('reports').add({
      'reporterId': reporterId,
      'isReportingListener': isReportingListener,
      'targetName': targetName,
      'targetUserId': ?targetUserId,
      'sessionId': ?sessionId,
      'reason': reason,
      'details': details,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Make the report actionable immediately: the reporter is not matched with
    // this person again while the safety team reviews. Derive the target from
    // the session when the caller did not pass a uid.
    var blockedUid = targetUserId;
    if ((blockedUid == null || blockedUid.isEmpty) && sessionId != null) {
      try {
        final snap = await _firestore
            .collection('sessions')
            .doc(sessionId)
            .get();
        final data = snap.data();
        if (data != null) {
          blockedUid = data['seekerId'] == reporterId
              ? data['listenerId'] as String?
              : data['seekerId'] as String?;
        }
      } catch (_) {
        // Best effort; the report itself is already durable.
      }
    }
    if (blockedUid != null && blockedUid.isNotEmpty && blockedUid != reporterId) {
      await blockUser(uid: reporterId, blockedUid: blockedUid, reason: reason);
    }
  }

  /// Records a one-way block. Matching (client and Cloud Function) excludes
  /// blocked pairs so a reported user cannot be re-matched silently.
  Future<void> blockUser({
    required String uid,
    required String blockedUid,
    String? reason,
  }) async {
    if (uid == blockedUid) return;
    await _firestore.collection('blocks').doc('${uid}_$blockedUid').set({
      'blockerId': uid,
      'blockedUid': blockedUid,
      'reason': ?reason,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// UIDs this user has blocked, or who have blocked this user.
  Future<Set<String>> blockedUidsFor(String uid) async {
    final blocked = <String>{};
    try {
      final byMe = await _firestore
          .collection('blocks')
          .where('blockerId', isEqualTo: uid)
          .get();
      for (final doc in byMe.docs) {
        final other = doc.data()['blockedUid'] as String?;
        if (other != null) blocked.add(other);
      }
      final againstMe = await _firestore
          .collection('blocks')
          .where('blockedUid', isEqualTo: uid)
          .get();
      for (final doc in againstMe.docs) {
        final other = doc.data()['blockerId'] as String?;
        if (other != null) blocked.add(other);
      }
    } catch (e) {
      // Failing open here would re-match a blocked pair; failing closed empties
      // the listener list. Prefer availability with the report still queued.
      // (Rules should allow these reads; log if they do not.)
      // ignore: avoid_print
      print('blockedUidsFor failed: $e');
    }
    return blocked;
  }
}
