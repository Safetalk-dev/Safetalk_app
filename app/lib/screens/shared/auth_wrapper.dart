import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:app/controllers/session_controller.dart';
import 'package:app/services/auth_service.dart';
import 'package:app/models/user_model.dart';
import 'package:app/theme/tokens.dart';
import 'package:app/screens/shared/login_screen.dart';
import 'package:app/screens/shared/onboarding_screen.dart';
import 'package:app/screens/user/user_layout.dart';
import 'package:app/screens/listener/listener_layout.dart';

class AuthWrapper extends StatefulWidget {
  final VoidCallback onLogout;

  const AuthWrapper({super.key, required this.onLogout});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  /// UID we have already bootstrapped into [SessionController].
  String? _sessionUid;

  /// Seed the session controller (Firebase UID, email, role) exactly once per
  /// signed-in user. Without this, the seeker never creates a real
  /// `sessions/{id}` document and the whole core loop stays local-only.
  void _bootstrapSession(User user) {
    if (_sessionUid == user.uid) return;
    _sessionUid = user.uid;
    SessionController().initFromFirebaseUser().catchError((Object error) {
      debugPrint('Failed to initialise session identity: $error');
    });
  }

  Widget _loading() {
    return const Scaffold(
      backgroundColor: SafeTalkTheme.bgMidnight,
      body: Center(
        child: CircularProgressIndicator(color: SafeTalkTheme.brandSage),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService().authStateChanges,
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return _loading();
        }

        final user = authSnapshot.data;

        if (user == null) {
          _sessionUid = null;
          return const LoginScreen();
        }

        _bootstrapSession(user);

        // Reactive user-document stream: onboarding writes are picked up
        // immediately, so the app re-routes to the right layout without a
        // restart (the previous one-shot FutureBuilder never refreshed).
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .snapshots(),
          builder: (context, userSnapshot) {
            if (userSnapshot.connectionState == ConnectionState.waiting &&
                !userSnapshot.hasData) {
              return _loading();
            }

            final data = userSnapshot.data?.data();
            final userModel = data == null ? null : UserModel.fromJson(data);

            if (userModel == null ||
                !userModel.profileComplete ||
                userModel.role.isEmpty ||
                userModel.role == 'pending') {
              // User needs onboarding / role selection.
              return OnboardingScreen(firebaseUser: user);
            }

            // Route based on role.
            if (userModel.role == 'listener') {
              return ListenerLayout(onLogout: widget.onLogout);
            }
            return UserLayout(onLogout: widget.onLogout);
          },
        );
      },
    );
  }
}
