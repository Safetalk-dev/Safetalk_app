import 'dart:async';
import 'package:flutter/material.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../../theme/tokens.dart';
import '../../models/session_model.dart';
import '../../services/session_service.dart';

/// Mints a real Agora token for an active session and returns the voice UI.
/// Both seeker and listener use the same channel name (the session ID).
Future<VoiceCallScreen> createVoiceCallScreen({
  required String sessionId,
  required String myUid,
  String? partnerName,
}) async {
  final callable = FirebaseFunctions.instance.httpsCallable(
    'generateAgoraToken',
  );
  final result = await callable.call({'channelName': sessionId});
  final data = result.data as Map<String, dynamic>;
  return VoiceCallScreen(
    channelName: data['channelName'] as String? ?? sessionId,
    token: data['token'] as String,
    appId: data['appId'] as String,
    sessionId: sessionId,
    myUid: myUid,
    partnerName: partnerName,
  );
}

class VoiceCallScreen extends StatefulWidget {
  final String channelName;
  final String token;
  final String appId;
  final String? sessionId;
  final String? myUid;
  final String? partnerName;

  const VoiceCallScreen({
    super.key,
    required this.channelName,
    required this.token,
    required this.appId,
    this.sessionId,
    this.myUid,
    this.partnerName,
  });

  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen> {
  RtcEngine? _engine;
  bool _isJoined = false;
  bool _isMuted = false;
  bool _ending = false;
  int _secondsRemaining = 600;
  Timer? _sessionTimer;
  StreamSubscription<SessionModel?>? _sessionSub;

  final SessionService _sessionService = SessionService();

  @override
  void initState() {
    super.initState();
    _initAgora();
    final watchedId = widget.sessionId ?? widget.channelName;
    _sessionSub = _sessionService.streamSession(watchedId).listen((
      session,
    ) {
      if (!mounted) return;
      if (session == null) {
        _handleRemoteEnd('completed');
      } else if (session.status == 'completed' ||
          session.status == 'cancelled' ||
          session.status == 'timeout') {
        _handleRemoteEnd(session.status);
      }
    });
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _ending) return;
      if (_secondsRemaining > 0) {
        setState(() => _secondsRemaining--);
      } else {
        timer.cancel();
        _endCallLocally();
      }
    });
  }

  Future<void> _initAgora() async {
    try {
      await [Permission.microphone].request();

      final engine = createAgoraRtcEngine();
      _engine = engine;
      await engine.initialize(
        RtcEngineContext(
          appId: widget.appId,
          channelProfile: ChannelProfileType.channelProfileCommunication,
        ),
      );

      engine.registerEventHandler(
        RtcEngineEventHandler(
          onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
            if (mounted) setState(() => _isJoined = true);
          },
          onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
            debugPrint('remote user $remoteUid joined');
          },
          onUserOffline: (
            RtcConnection connection,
            int remoteUid,
            UserOfflineReasonType reason,
          ) {
            debugPrint('remote user $remoteUid left channel');
          },
          onTokenPrivilegeWillExpire: (RtcConnection connection, String token) {
            debugPrint('[onTokenPrivilegeWillExpire] Agora token expired');
          },
        ),
      );

      await engine.joinChannel(
        token: widget.token,
        channelId: widget.channelName,
        uid: 0,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
        ),
      );
    } catch (e) {
      debugPrint('Failed to join Agora channel: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to connect call: $e')),
        );
      }
    }
  }

  void _leaveEngine() {
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      engine.leaveChannel();
      engine.release();
    }
  }

  void _handleRemoteEnd(String status) {
    if (_ending || !mounted) return;
    _ending = true;
    _sessionTimer?.cancel();
    _leaveEngine();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: SafeTalkTheme.bgMidnight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: SafeTalkTheme.brandTerracotta.withValues(alpha: 0.3),
          ),
        ),
        title: Text(
          'Session Ended',
          style: SafeTalkTheme.headingStyle(
            color: SafeTalkTheme.textPrimary,
          ),
        ),
        content: Text(
          status == 'cancelled'
              ? 'This session was cancelled.'
              : 'The support session has concluded. Take a deep breath.',
          style: SafeTalkTheme.bodyStyle(
            color: SafeTalkTheme.textSecondary,
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              if (mounted) Navigator.of(context).pop();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: SafeTalkTheme.brandSage,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Close',
              style: SafeTalkTheme.bodyStyle(
                color: SafeTalkTheme.bgMidnight,
                bold: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _endCallLocally() async {
    if (_ending) return;
    _ending = true;
    _sessionTimer?.cancel();
    final sessionId = widget.sessionId;
    if (sessionId != null && sessionId.isNotEmpty) {
      try {
        await _sessionService.endSession(sessionId);
      } catch (e) {
        debugPrint('Failed to persist session completion: $e');
      }
    }
    _leaveEngine();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.pop(context);
    }
  }

  void _onToggleMute() {
    final engine = _engine;
    if (engine == null) return;
    setState(() => _isMuted = !_isMuted);
    engine.muteLocalAudioStream(_isMuted);
  }

  String _formatTimer(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _sessionSub?.cancel();
    _sessionTimer?.cancel();
    _leaveEngine();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SafeTalkTheme.bgMidnight,
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Spacer(),
            CircleAvatar(
              radius: 60,
              backgroundColor: SafeTalkTheme.brandSage.withValues(alpha: 0.2),
              child: const Icon(
                Icons.person_rounded,
                size: 60,
                color: SafeTalkTheme.brandSage,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              widget.partnerName ?? 'Secure Voice Session',
              style: SafeTalkTheme.headingStyle(
                color: SafeTalkTheme.textPrimary,
              ).copyWith(fontSize: 24),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _isJoined ? 'Connected • Encrypted' : 'Connecting...',
              style: SafeTalkTheme.bodyStyle(
                color: _isJoined
                    ? SafeTalkTheme.brandSage
                    : SafeTalkTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _formatTimer(_secondsRemaining),
              style: SafeTalkTheme.bodyStyle(
                color: SafeTalkTheme.textPrimary,
                bold: true,
              ).copyWith(fontFamily: 'monospace', fontSize: 15),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildCallAction(
                  icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color: _isMuted
                      ? SafeTalkTheme.textSecondary
                      : SafeTalkTheme.brandSage,
                  onPressed: _onToggleMute,
                ),
                const SizedBox(width: 32),
                _buildCallAction(
                  icon: Icons.call_end_rounded,
                  color: SafeTalkTheme.brandTerracotta,
                  onPressed: _endCallLocally,
                  size: 64,
                ),
              ],
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }

  Widget _buildCallAction({
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
    double size = 56,
  }) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(size / 2),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: size * 0.5),
      ),
    );
  }
}
