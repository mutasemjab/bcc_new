import 'package:bcc_chat/app/router.dart';
import 'package:bcc_chat/app/routes.dart';
import 'package:bcc_chat/core/config/env.dart';
import 'package:bcc_chat/features/auth/presentation/bloc/session/session_bloc.dart';
import 'package:bcc_chat/features/users/domain/entities/user_entity.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _Session extends Mock implements SessionBloc {}

class _Context extends Mock implements BuildContext {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a group invite survives session restoration, sign-in and profile setup', () async {
    final session = _Session();
    SessionState current = const SessionUnknown();
    when(() => session.state).thenAnswer((_) => current);
    when(() => session.stream).thenAnswer((_) => const Stream<SessionState>.empty());
    final router = buildRouter(session);
    addTearDown(router.dispose);

    Future<String?> redirect(String location) async => router.configuration.topRedirect(
      _Context(),
      GoRouterState(
        router.configuration,
        uri: Uri.parse(location),
        matchedLocation: location,
        fullPath: location,
        pathParameters: const {},
        pageKey: ValueKey(location),
      ),
    );

    const invite = '/join/abc123/XyZ789';
    expect(await redirect(invite), AppRoutes.splash);
    current = const SessionUnauthenticated();
    expect(await redirect(AppRoutes.splash), AppRoutes.welcome);
    expect(await redirect(AppRoutes.emailAuth), isNull);
    current = const SessionNeedsProfile('user');
    expect(await redirect(AppRoutes.emailAuth), AppRoutes.profileSetup);
    current = const SessionAuthenticated(UserEntity(id: 'user', name: 'Test'));
    expect(await redirect(AppRoutes.profileSetup), invite);
    expect(await redirect(invite), isNull);
    // Consumed invites must not hijack subsequent navigation or sign-ins.
    expect(await redirect(AppRoutes.home), isNull);
    expect(await redirect(AppRoutes.welcome), AppRoutes.home);
  });

  test('iOS invitations link to the existing App Store listing', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(Env.downloadUrl, 'https://apps.apple.com/app/id1668432103');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(Env.downloadUrl, Env.androidDownloadUrl);
  });
}
