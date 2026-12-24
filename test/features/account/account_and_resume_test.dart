import 'package:delivery_mobile/app.dart';
import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/session/session_manager.dart';
import 'package:delivery_mobile/features/auth/data/auth_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/delivery_detail_fixtures.dart';
import '../../support/delivery_fixtures.dart';
import '../../support/fakes.dart';
import '../auth/auth_test.dart' show MockAuthRepository;

void main() {
  late SessionManager session;
  late FakeDeliveryRepository deliveries;
  late MockAuthRepository auth;

  setUp(() async {
    deliveries = FakeDeliveryRepository({
      DeliveryStatus.outForDelivery: [delivery(id: 'd-1', number: 'DL-0001')],
    });
    deliveries.details['d-1'] = detailOf();
    auth = MockAuthRepository();
    session = SessionManager(store: InMemoryTokenStore());
    await session.signIn(
      accessToken: 't',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      user: const SessionUser(id: 'u1', fullName: 'Lê Văn Tài', role: 'DELIVERY_STAFF', phoneNumber: '0912345678'),
    );
  });

  // The whole app, with the real router and the real resume handling.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionManagerProvider.overrideWithValue(session),
          deliveryRepositoryProvider.overrideWithValue(deliveries),
          authRepositoryProvider.overrideWithValue(auth),
        ],
        child: const DeliveryApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The driver leaves the app (to dial, to open a map) and comes back.
  Future<void> leaveAndReturn(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  testWidgets('the account page asks for light status bar icons on its dark header', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Tài khoản').last);
    await tester.pumpAndSettle();
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(find
        .ancestor(of: find.text('Đăng xuất'), matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>))
        .first);
    expect(region.value, SystemUiOverlayStyle.light);
  });

  group('coming back to the app', () {
    testWidgets('the overview reads its numbers again', (tester) async {
      await pumpApp(tester);
      expect(find.text('Bạn có 1 chuyến cần giao.'), findsOneWidget);

      // While the driver was away the store sent a second trip out.
      deliveries.byStatus[DeliveryStatus.outForDelivery] = [delivery(id: 'd-1'), delivery(id: 'd-2', number: 'DL-0002')];
      await leaveAndReturn(tester);

      expect(find.text('Bạn có 2 chuyến cần giao.'), findsOneWidget);
    });

    testWidgets('the delivery list reads the list again', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Đơn giao').last);
      await tester.pumpAndSettle();
      expect(find.text('DL-0001'), findsOneWidget);

      deliveries.byStatus[DeliveryStatus.outForDelivery] = [delivery(id: 'd-2', number: 'DL-0002')];
      await leaveAndReturn(tester);

      expect(find.text('DL-0002'), findsOneWidget);
      expect(find.text('DL-0001'), findsNothing);
    });

    testWidgets('an open slip reads itself again, so a trip the store cancelled shows as cancelled', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Đơn giao').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('DL-0001'));
      await tester.pumpAndSettle();
      expect(find.text('Bắt đầu chuyến giao'), findsOneWidget);

      deliveries.details['d-1'] = detailOf(status: DeliveryStatus.cancelled, cancelReason: 'Khách hủy đơn');
      await leaveAndReturn(tester);

      expect(find.text('Bắt đầu chuyến giao'), findsNothing);
      await tester.scrollUntilVisible(find.textContaining('Phiếu đã bị hủy'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Phiếu đã bị hủy — lý do: Khách hủy đơn.'), findsOneWidget);
    });

    testWidgets('a page nobody opened is not read just because the app came back', (tester) async {
      await pumpApp(tester);
      final before = deliveries.calls.where((c) => c['detail'] != null).length;

      await leaveAndReturn(tester);

      expect(deliveries.calls.where((c) => c['detail'] != null).length, before, reason: 'no slip is open: none is fetched');
    });

    testWidgets('once the driver is signed out nothing is fetched', (tester) async {
      await pumpApp(tester);
      await session.signOut();
      await tester.pumpAndSettle();
      final before = deliveries.calls.length;

      await leaveAndReturn(tester);

      expect(deliveries.calls.length, before);
      expect(find.text('Đăng nhập tài xế'), findsOneWidget);
    });
  });

  group('change password', () {
    Future<void> openForm(WidgetTester tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Tài khoản').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đổi mật khẩu'));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, {String current = 'matkhau-cu', String next = 'matkhau-moi-1', String? confirm}) async {
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), current);
      await tester.enterText(fields.at(1), next);
      await tester.enterText(fields.at(2), confirm ?? next);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Đổi mật khẩu'));
      await tester.pumpAndSettle();
    }

    void stubChange() => when(() => auth.changePassword(currentPassword: any(named: 'currentPassword'), newPassword: any(named: 'newPassword')))
        .thenAnswer((_) async {});

    testWidgets('a good change is sent, confirmed and returns to the account', (tester) async {
      stubChange();
      await openForm(tester);

      await fill(tester);

      verify(() => auth.changePassword(currentPassword: 'matkhau-cu', newPassword: 'matkhau-moi-1')).called(1);
      expect(find.text('Đã đổi mật khẩu.'), findsOneWidget);
      expect(find.text('Tài xế giao hàng'), findsOneWidget, reason: 'back on the account page');
      expect(session.isSignedIn, isTrue);
    });

    testWidgets('a wrong current password is shown on that field and the driver stays signed in', (tester) async {
      when(() => auth.changePassword(currentPassword: any(named: 'currentPassword'), newPassword: any(named: 'newPassword')))
          .thenThrow(const AppException(kind: AppErrorKind.unauthorized, message: 'Mật khẩu hiện tại chưa đúng.', statusCode: 401));
      await openForm(tester);

      await fill(tester);

      expect(find.text('Mật khẩu hiện tại chưa đúng.'), findsOneWidget);
      expect(find.text('Mật khẩu hiện tại'), findsOneWidget, reason: 'still on the form');
      expect(session.isSignedIn, isTrue, reason: 'a 401 here means the typed password is wrong, not that the session ended');
    });

    testWidgets('two different new passwords, a short one, and an unchanged one are caught before anything is sent', (tester) async {
      await openForm(tester);

      await fill(tester, confirm: 'khac-hoan-toan');
      expect(find.text('Hai mật khẩu chưa khớp'), findsOneWidget);

      await fill(tester, next: 'ngan', confirm: 'ngan');
      expect(find.text('Mật khẩu tối thiểu 8 ký tự'), findsOneWidget);

      await fill(tester, current: 'giong-nhau-1', next: 'giong-nhau-1');
      expect(find.text('Mật khẩu mới phải khác mật khẩu hiện tại'), findsOneWidget);

      verifyNever(() => auth.changePassword(currentPassword: any(named: 'currentPassword'), newPassword: any(named: 'newPassword')));
    });

    testWidgets('any other failure is shown on the form', (tester) async {
      when(() => auth.changePassword(currentPassword: any(named: 'currentPassword'), newPassword: any(named: 'newPassword')))
          .thenThrow(const AppException.offline());
      await openForm(tester);

      await fill(tester);

      expect(find.textContaining('kết nối'), findsOneWidget);
      expect(find.text('Mật khẩu hiện tại'), findsOneWidget);
    });
  });
}
