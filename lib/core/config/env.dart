import 'package:flutter/foundation.dart';

/// Compile-time configuration. Pass values with --dart-define, e.g.
///   flutter run --dart-define=AGORA_APP_ID=xxxxxxxx
abstract final class Env {
  static const agoraAppId = "b2a03090808b46ac8f072d9fddde28f7";

  /// Name of the callable Cloud Function that mints Agora RTC tokens.
  static const agoraTokenFunction = 'generateAgoraToken';

  static const appName = 'BCC Chat';

  static const androidDownloadUrl = 'https://play.google.com/store/apps/details?id=com.bccchat.ammar';
  static const iosDownloadUrl = 'https://apps.apple.com/app/id1668432103';
  static String get downloadUrl => defaultTargetPlatform == TargetPlatform.iOS ? iosDownloadUrl : androidDownloadUrl;

  // ── Company & support (shown in Settings → Help & support) ──
  static const companyName = 'BCC Club Chat';
  static const supportPhone = '+13175096666';
  static const supportEmail = 'zidan74@gmail.com';

  /// Public child safety standards (required by Google Play).
  static const childSafetyUrl = 'https://mutasemjaber.online/child-safety/';
  static const companyAddress = 'UAE, Dubai';
}
