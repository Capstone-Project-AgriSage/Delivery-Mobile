import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/session/session_manager.dart';
import 'package:delivery_mobile/core/storage/token_store.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/auth/data/auth_repository.dart';
import 'package:delivery_mobile/features/auth/providers/auth_providers.dart';
import 'package:delivery_mobile/features/auth/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fakes.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

SessionUser user(String role) => SessionUser(id: 'u1', fullName: 'Lê Văn Tài', role: role, phoneNumber: '0912345678');

AuthResult result(String role) => AuthResult(
      accessToken: 'tok',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 5)),
      user: user(role),
    );

void main() {
  late MockAuthRepository repo;
  late InMemoryTokenStore store;
  late ProviderContainer container;

  setUp(() {
    repo = MockAuthRepository();
    store = InMemoryTokenStore();
    container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      tokenStoreProvider.overrideWithValue(store),
    ]);
    addTearDown(container.dispose);
  });

  SessionManager session() => container.read(sessionManagerProvider);

  void stubLogin(String role) => when(() => repo.login(identifier: any(named: 'identifier'), password: any(named: 'password')))
      .thenAnswer((_) async => result(role));

  group('AuthController', () {
    test('a delivery driver who signs in gets a session', () async {
      stubLogin('DELIVERY_STAFF');

      final ok = await container.read(authControllerProvider.notifier).login(identifier: ' 0912345678 ', password: 'pw');

      expect(ok, isTrue);
      expect(session().isSignedIn, isTrue);
      expect(store.stored?.accessToken, 'tok');
      verify(() => repo.login(identifier: '0912345678', password: 'pw')).called(1); // the identifier is trimmed
    });

    for (final role in ['FARMER', 'SALES_STAFF', 'OWNER']) {
      test('an account with the role $role is refused and never stored', () async {
        stubLogin(role);

        final ok = await container.read(authControllerProvider.notifier).login(identifier: 'x', password: 'pw');

        expect(ok, isFalse);
        expect((container.read(authControllerProvider).error as AppException).kind, AppErrorKind.wrongRole);
        expect(session().isSignedIn, isFalse);
        expect(store.writes, 0);
      });
    }

    test('a wrong password shows the server message', () async {
      when(() => repo.login(identifier: any(named: 'identifier'), password: any(named: 'password'))).thenThrow(
        const AppException(kind: AppErrorKind.unauthorized, message: 'Số điện thoại/email hoặc mật khẩu chưa đúng.', statusCode: 401),
      );

      final ok = await container.read(authControllerProvider.notifier).login(identifier: 'a', password: 'b');

      expect(ok, isFalse);
      expect(messageOf(container.read(authControllerProvider).error!), 'Số điện thoại/email hoặc mật khẩu chưa đúng.');
    });

    test('logout empties the session and the stored token', () async {
      stubLogin('DELIVERY_STAFF');
      await container.read(authControllerProvider.notifier).login(identifier: 'x', password: 'pw');

      await container.read(authControllerProvider.notifier).logout();

      expect(session().isSignedIn, isFalse);
      expect(store.stored, isNull);
    });
  });

  group('session bootstrap', () {
    Future<void> bootstrap() => container.read(sessionBootstrapProvider.future);

    test('with no stored token the driver is signed out', () async {
      await bootstrap();

      expect(session().status, SessionStatus.signedOut);
      verifyNever(() => repo.me());
    });

    test('a stored token for a driver restores the session', () async {
      store.stored = StoredSession(accessToken: 'tok', expiresAt: DateTime.now().toUtc().add(const Duration(hours: 5)));
      when(() => repo.me()).thenAnswer((_) async => user('DELIVERY_STAFF'));

      await bootstrap();

      expect(session().isSignedIn, isTrue);
      expect(session().user?.fullName, 'Lê Văn Tài');
    });

    test('a stored token that belongs to another role is dropped with a message', () async {
      store.stored = StoredSession(accessToken: 'tok', expiresAt: DateTime.now().toUtc().add(const Duration(hours: 5)));
      when(() => repo.me()).thenAnswer((_) async => user('FARMER'));

      await bootstrap();

      expect(session().isSignedIn, isFalse);
      expect(session().message, contains('tài xế'));
      expect(store.stored, isNull);
    });

    test('with no network the failure is thrown so the splash can offer a retry', () async {
      store.stored = StoredSession(accessToken: 'tok', expiresAt: DateTime.now().toUtc().add(const Duration(hours: 5)));
      when(() => repo.me()).thenThrow(const AppException.offline());

      await expectLater(bootstrap(), throwsA(isA<AppException>()));
      expect(session().hasStoredToken, isTrue, reason: 'the token is kept for the retry');
    });
  });

  group('login screen', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            tokenStoreProvider.overrideWithValue(store),
          ],
          child: MaterialApp(theme: AppTheme.light, home: const LoginScreen()),
        ),
      );
    }

    testWidgets('asks for both fields before it calls the server', (tester) async {
      await pump(tester);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Đăng nhập'));
      await tester.pump();

      expect(find.text('Vui lòng nhập email hoặc số điện thoại'), findsOneWidget);
      expect(find.text('Vui lòng nhập mật khẩu'), findsOneWidget);
      verifyNever(() => repo.login(identifier: any(named: 'identifier'), password: any(named: 'password')));
    });

    testWidgets('tells the driver to ask the store when the password is lost, and offers no sign-up', (tester) async {
      await pump(tester);

      expect(find.textContaining('liên hệ cửa hàng'), findsOneWidget);
      expect(find.textContaining('Đăng ký'), findsNothing);
    });

    testWidgets('a farmer account is refused with the driver-app message', (tester) async {
      stubLogin('FARMER');
      await pump(tester);

      await tester.enterText(find.byType(TextFormField).at(0), '0912345678');
      await tester.enterText(find.byType(TextFormField).at(1), 'matkhau123');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Đăng nhập'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ứng dụng Giao hàng'), findsOneWidget);
      expect(find.text('Đăng nhập tài xế'), findsOneWidget);
    });

    testWidgets('shows why the driver was signed out', (tester) async {
      final signedOut = SessionManager(store: store);
      await signedOut.rejectRestored(message: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            sessionManagerProvider.overrideWithValue(signedOut),
          ],
          child: MaterialApp(theme: AppTheme.light, home: const LoginScreen()),
        ),
      );

      expect(find.textContaining('hết hạn'), findsOneWidget);
    });
  });
}
