import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// App-lock settings.
///
/// NOTE: the fingerprint dialog in this build is a visual prototype, not a real
/// platform biometric check. It is therefore disabled on mobile: showing a lock
/// screen that any tap can dismiss would falsely imply the data is protected.
/// Desktop keeps the prototype behind the same flag for demos only.
class BiometricService {
  static final BiometricService _instance = BiometricService._internal();
  factory BiometricService() => _instance;
  BiometricService._internal() {
    loadSettings();
  }

  bool _isEnabled = false;

  /// True only where the (prototype) lock is actually allowed to run.
  bool get isEnabled => _isEnabled && isSupported;

  /// Real device biometrics are not wired up yet, so the shield is unavailable
  /// on Android/iOS rather than silently faking a successful unlock.
  bool get isSupported =>
      !kIsWeb &&
      defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS;

  static const String _filename = 'biometrics.json';

  Future<void> setEnabled(bool value) async {
    _isEnabled = value && isSupported;
    await _saveSettings();
  }

  Future<File> _settingsFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_filename');
  }

  Future<void> loadSettings() async {
    try {
      final file = await _settingsFile();
      if (file.existsSync()) {
        final data = jsonDecode(await file.readAsString());
        _isEnabled = data['enabled'] ?? false;
      }
    } catch (e) {
      debugPrint('Error loading biometric settings: $e');
    }
  }

  Future<void> _saveSettings() async {
    try {
      final file = await _settingsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'enabled': _isEnabled}));
    } catch (e) {
      debugPrint('Error saving biometric settings: $e');
    }
  }

  /// Launch biometric prompt to authenticate the user
  Future<bool> authenticate(
    BuildContext context, {
    required String reason,
  }) async {
    if (!_isEnabled) return true; // Auto-pass if disabled

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BiometricAuthDialog(reason: reason),
    );
    return result ?? false;
  }
}

class _BiometricAuthDialog extends StatelessWidget {
  final String reason;
  const _BiometricAuthDialog({required this.reason});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFE4E8F2), width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0C6C82C5),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.fingerprint_rounded,
              color: Color(0xFF6C82C5),
              size: 64,
            ),
            const SizedBox(height: 16),
            const Text(
              'Biometric Verification',
              style: TextStyle(
                fontFamily: 'Georgia',
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Color(0xFF222C3D),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              reason,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF5B6980)),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF5B6980),
                      side: const BorderSide(color: Color(0xFFE4E8F2)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6C82C5),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Authenticate'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
