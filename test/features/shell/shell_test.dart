import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/session/session_manager.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/fakes.dart';

void main() {
  late SessionManager session;
  late FakeDeliveryRepository deliveries;

  setUp(() async {
    deliveries = FakeDeliveryRepository({
      DeliveryStatus.outForDelivery: [delivery(number: 'DL-0001', recipient: 'Nguyễn Văn An')],
    });
    session = SessionManager(store: InMemoryTokenStore());
    await session.signIn(
      accessToken: 't',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      user: const SessionUser(id: 'u1', fullName: 'Lê Văn Tài', role: 'DELIVERY_STAFF', phoneNumber: '0912345678'),
    );
  });

  // The real router, with the real guard, on a signed-in session.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionManagerProvider.overrideWithValue(session),
          deliveryRepositoryProvider.overrideWithValue(deliveries),
        ],
        child: Consumer(
          builder: (context, ref, _) => MaterialApp.router(theme: AppTheme.light, routerConfig: ref.watch(appRouterProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a signed-in driver lands on the overview with the three tabs', (tester) async {
    await pumpApp(tester);

    expect(find.text('Xin chào tài xế Lê Văn Tài'), findsOneWidget);
    expect(find.text('Bạn có 1 chuyến cần giao.'), findsOneWidget);
    for (final tab in ['Tổng quan', 'Đơn giao', 'Tài khoản']) {
      expect(find.text(tab), findsWidgets, reason: tab);
    }
  });

  testWidgets('the tabs switch between the three pages', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Đơn giao').last);
    await tester.pumpAndSettle();
    expect(find.text('DL-0001'), findsOneWidget);
    expect(find.text('Nguyễn Văn An'), findsOneWidget);

    await tester.tap(find.text('Tài khoản').last);
    await tester.pumpAndSettle();
    expect(find.text('Lê Văn Tài'), findsOneWidget);
    expect(find.text('0912345678'), findsOneWidget);
    expect(find.text('Tài xế giao hàng'), findsOneWidget);
  });

  testWidgets('signing out asks first, then returns to the login screen', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Tài khoản').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    expect(find.text('Đăng xuất?'), findsOneWidget);

    // Staying keeps the session.
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    expect(session.isSignedIn, isTrue);

    await tester.tap(find.text('Đăng xuất'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Đăng xuất')));
    await tester.pumpAndSettle();

    expect(session.isSignedIn, isFalse);
    expect(find.text('Đăng nhập tài xế'), findsOneWidget);
  });

  testWidgets('a session that expires anywhere sends the driver back to the login screen', (tester) async {
    await pumpApp(tester);

    await session.expire();
    await tester.pumpAndSettle();

    expect(find.text('Đăng nhập tài xế'), findsOneWidget);
    expect(find.textContaining('hết hạn'), findsOneWidget);
  });
}
