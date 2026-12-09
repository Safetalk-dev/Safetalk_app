import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:app/models/user_model.dart';
import 'package:app/services/session_service.dart';

class MatcherService {
  final FirebaseFirestore _firestore;

  MatcherService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Fetches online listeners matching the seeker's preferred languages.
  Future<List<UserModel>> getOnlineListeners(
    List<String> preferredLanguages,
  ) async {
    if (preferredLanguages.isEmpty) return [];

    try {
      final querySnapshot = await _firestore
          .collection('users')
          .where('role', isEqualTo: 'listener')
          .where('listenerData.isOnline', isEqualTo: true)
          .where(
            'listenerData.languagesSpoken',
            arrayContainsAny: preferredLanguages,
          )
          .get();

      // Exclude anyone the seeker has blocked (or who blocked the seeker) so a
      // reported user is never surfaced again.
      Set<String> blocked = <String>{};
      try {
        final currentUid = FirebaseAuth.instance.currentUser?.uid;
        if (currentUid != null) {
          blocked = await SessionService(
            firestore: _firestore,
          ).blockedUidsFor(currentUid);
        }
      } catch (_) {
        // No Firebase Auth (unit tests / signed-out): skip block filtering.
      }

      return querySnapshot.docs
          .where((doc) => !blocked.contains(doc.id))
          .map((doc) => UserModel.fromJson({...doc.data(), 'uid': doc.id}))
          .toList();
    } catch (e) {
      debugPrint('Error fetching listeners: $e');
      return [];
    }
  }
}
