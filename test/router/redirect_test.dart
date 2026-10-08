import 'package:delivery_mobile/core/session/session_manager.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter_test/flutter_test.dart';

String? redirect(SessionStatus status, String location, {String? from}) =>
    resolveRedirect(status: status, location: location, from: from);

void main() {
  group('while the stored token is being checked', () {
    test('every location is held on the splash', () {
      expect(redirect(SessionStatus.restoring, AppRoutes.deliveries), AppRoutes.splash);
      expect(redirect(SessionStatus.restoring, AppRoutes.login), AppRoutes.splash);
    });

    test('the splash stays where it is', () {
      expect(redirect(SessionStatus.restoring, AppRoutes.splash), isNull);
    });
  });

  group('signed out', () {
    test('the splash leads to the login screen (there is no onboarding or welcome page)', () {
      expect(redirect(SessionStatus.signedOut, AppRoutes.splash), AppRoutes.login);
    });

    test('the login screen is open', () {
      expect(redirect(SessionStatus.signedOut, AppRoutes.login), isNull);
    });

    test('any other screen sends the driver to log in and remembers where they were going', () {
      expect(
        redirect(SessionStatus.signedOut, '/deliveries'),
        '/login?from=${Uri.encodeComponent('/deliveries')}',
      );
    });
  });

  group('signed in', () {
    test('the app screens are open', () {
      for (final path in [AppRoutes.overview, AppRoutes.deliveries, AppRoutes.account, '/deliveries/abc']) {
        expect(redirect(SessionStatus.signedIn, path), isNull, reason: path);
      }
    });

    test('the splash and the login screen lead on to the overview', () {
      expect(redirect(SessionStatus.signedIn, AppRoutes.splash), AppRoutes.overview);
      expect(redirect(SessionStatus.signedIn, AppRoutes.login), AppRoutes.overview);
    });

    test('the login screen returns to where the driver was going', () {
      expect(redirect(SessionStatus.signedIn, AppRoutes.login, from: '/deliveries'), '/deliveries');
    });

    test('a return address that leaves the app, or loops back to a guest screen, is ignored', () {
      expect(redirect(SessionStatus.signedIn, AppRoutes.login, from: 'https://evil.example/x'), AppRoutes.overview);
      expect(redirect(SessionStatus.signedIn, AppRoutes.login, from: '//evil.example/x'), AppRoutes.overview);
      expect(redirect(SessionStatus.signedIn, AppRoutes.login, from: AppRoutes.login), AppRoutes.overview);
    });
  });
}
