import 'package:bcc_chat/core/services/push_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Messaging extends Mock implements FirebaseMessaging {}

class _Settings extends Mock implements NotificationSettings {}

void main() {
  late _Messaging messaging;
  late _Settings settings;

  setUp(() {
    messaging = _Messaging();
    settings = _Settings();
    when(() => settings.authorizationStatus).thenReturn(AuthorizationStatus.authorized);
    when(() => messaging.requestPermission(alert: true, badge: true, sound: true)).thenAnswer((_) async => settings);
    when(
      () => messaging.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false),
    ).thenAnswer((_) async {});
    when(() => messaging.getToken()).thenAnswer((_) async => 'fcm-token');
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('iOS waits for APNs before requesting an FCM token', (tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var registered = false;
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => registered ? 'apns-token' : null);
    final result = PushService(messaging).requestPermissionAndGetToken();
    await tester.pump();
    verifyNever(() => messaging.getToken());
    registered = true;
    await tester.pump(const Duration(milliseconds: 500));
    expect(await result, 'fcm-token');
    verify(() => messaging.getToken()).called(1);
  });

  testWidgets('iOS without APNs stops waiting without calling FCM', (tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => null);
    final result = PushService(messaging).requestPermissionAndGetToken();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(await result, isNull);
    verifyNever(() => messaging.getToken());
  });

  test('Android obtains an FCM token without APNs', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await PushService(messaging).requestPermissionAndGetToken(), 'fcm-token');
    verifyNever(() => messaging.getAPNSToken());
  });

  test('denied permission does not request a token', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    when(() => settings.authorizationStatus).thenReturn(AuthorizationStatus.denied);
    expect(await PushService(messaging).requestPermissionAndGetToken(), isNull);
    verifyNever(() => messaging.getAPNSToken());
    verifyNever(() => messaging.getToken());
  });
}
