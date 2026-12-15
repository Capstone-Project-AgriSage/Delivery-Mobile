import 'dart:typed_data';

import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_detail_providers.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_providers.dart';
import 'package:delivery_mobile/features/deliveries/screens/attempt_complete_screen.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_detail_screen.dart';
import 'package:delivery_mobile/features/deliveries/widgets/delivery_mini_map.dart';
import 'package:delivery_mobile/features/deliveries/widgets/signature_pad.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/map_fakes.dart';
import '../../support/photo_fakes.dart';
import '../../support/session_fakes.dart';
import 'delivery_attempt_logic_test.dart' show runningDelivery, runningDeliveryCarrying;

// One-trip exchange at home (EXCHANGES.md, 2026-12-07): the delivery of the replacement is the exchange. The driver
// names the staff member who checked the old goods on the video call; the new goods go all at once or not at all.
DeliveryExchange _exchange({double cash = 0}) => DeliveryExchange.fromJson({
      'exchangeId': 'e-1',
      'returnNumber': 'RT-20261208-0001',
      'oldItems': [
        {'productName': 'Phân NPK 20-20-15', 'packagingName': 'Bao 25kg', 'quantity': 2},
      ],
      'cashAtDoor': cash,
      'deciders': [
        {'userId': 'u-owner', 'fullName': 'Chủ Cửa Hàng', 'role': 'STORE_OWNER'},
        {'userId': 'u-sales', 'fullName': 'Nhân Viên Bán', 'role': 'SALES_STAFF'},
      ],
    })!;

Delivery _withExchange(Delivery d, DeliveryExchange exchange) => Delivery(
      id: d.id,
      deliveryNumber: d.deliveryNumber,
      orderId: d.orderId,
      orderNumber: d.orderNumber,
      status: d.status,
      address: d.address,
      items: d.items,
      attempts: d.attempts,
      assignedTo: d.assignedTo,
      scheduledAt: d.scheduledAt,
      dispatchedAt: d.dispatchedAt,
      completedAt: d.completedAt,
      note: d.note,
      cancelReason: d.cancelReason,
      exchange: exchange,
    );

AttemptDraft _draft(AttemptOutcome outcome, {String? decider, String note = '', bool photo = true, bool exchange = true}) =>
    AttemptDraft(
      outcome: outcome,
      lines: carriedLines(runningDelivery()),
      packs: const {'l-npk': 1},
      receiverName: 'Nguyễn Văn An',
      hasPhoto: photo,
      failureReasonCode: outcome == AttemptOutcome.failed ? 'CUSTOMER_ABSENT' : null,
      note: note,
      isExchange: exchange,
      deciderId: decider,
    );

void main() {
  group('the one-trip exchange rules', () {
    test('reads the exchange of a delivery, and none on an ordinary one', () {
      final e = _exchange(cash: 120000);
      expect(e.oldItems.single.quantity, 2);
      expect(e.cashAtDoor, 120000);
      expect(e.deciders.first.roleLabel, 'Chủ cửa hàng');
      expect(e.deciders.last.roleLabel, 'Nhân viên bán hàng');
      expect(DeliveryExchange.fromJson(null), isNull);
    });

    test('"exchange done" needs who decided and sends it', () {
      expect(_draft(AttemptOutcome.full).problem, 'Chọn người đã kiểm tra hàng cũ qua video.');
      final json = _draft(AttemptOutcome.full, decider: 'u-sales').toRequest(proofImageUrl: 'https://p/1.jpg').toJson();
      expect(json['exchangeDecidedBy'], 'u-sales');
      expect(json['failureReasonCode'], isNull);
      expect((json['items'] as List).isNotEmpty, isTrue);
    });

    test('"not exchanged" needs who decided, why and a photo, and hands nothing over', () {
      expect(_draft(AttemptOutcome.refused).problem, 'Chọn người đã kiểm tra hàng cũ qua video.');
      expect(_draft(AttemptOutcome.refused, decider: 'u-owner').problem, 'Ghi lý do không nhận hàng cũ.');
      expect(_draft(AttemptOutcome.refused, decider: 'u-owner', note: 'Bao đã mở', photo: false).problem, 'Chụp ảnh hàng cũ.');
      final json = _draft(AttemptOutcome.refused, decider: 'u-owner', note: ' Bao đã mở ')
          .toRequest(proofImageUrl: 'https://p/old.jpg')
          .toJson();
      expect(json['items'], isEmpty);
      expect(json['failureReasonCode'], exchangeRefusedReason);
      expect(json['note'], 'Bao đã mở');
      expect(json['proofImageUrl'], 'https://p/old.jpg');
      expect(json['receiverName'], isNull);
      expect(json['exchangeDecidedBy'], 'u-owner');
    });

    test('an exchange is never partial, and a plain failure (customer absent) needs no decider', () {
      expect(_draft(AttemptOutcome.partial, decider: 'u-owner').problem, 'Đổi hàng phải giao đủ hoặc không đổi.');
      final failed = _draft(AttemptOutcome.failed);
      expect(failed.problem, isNull);
      expect(failed.toRequest().toJson().containsKey('exchangeDecidedBy'), isFalse);
    });

    test('an ordinary delivery sends no decider and cannot be "not exchanged"', () {
      final json = _draft(AttemptOutcome.full, exchange: false).toRequest(proofImageUrl: 'https://p/1.jpg').toJson();
      expect(json.containsKey('exchangeDecidedBy'), isFalse);
      expect(_draft(AttemptOutcome.refused, exchange: false, decider: 'u', note: 'x').problem, isNotNull);
    });
  });

  group('the exchange delivery screens', () {
    late FakeDeliveryRepository repo;
    late FakeProofPhotoService camera;

    setUp(() {
      repo = FakeDeliveryRepository();
      camera = FakeProofPhotoService();
    });

    Future<GoRouter> pump(WidgetTester tester, Delivery delivery, {AttemptOutcome? outcome}) async {
      repo.details['d-1'] = delivery;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/deliveries/d-1',
        routes: [
          GoRoute(
            path: AppRoutes.deliveryComplete,
            builder: (_, state) => AttemptCompleteScreen(
              deliveryId: state.pathParameters['id']!,
              outcome: AttemptOutcome.fromName(state.uri.queryParameters['outcome']) ?? AttemptOutcome.full,
            ),
          ),
          GoRoute(
            path: AppRoutes.deliveryDetail,
            builder: (_, state) => outcome == null
                ? DeliveryDetailScreen(deliveryId: state.pathParameters['id']!)
                : const Scaffold(body: Text('DETAIL')),
          ),
        ],
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          deliveryClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 8, 9)),
          proofPhotoServiceProvider.overrideWithValue(camera),
          urlOpenerProvider.overrideWithValue((uri) async => true),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
          mapTileProviderProvider.overrideWithValue(BlankTileProvider()),
          signaturePngProvider.overrideWithValue(
              (controller) async => controller.isEmpty ? null : Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ));
      await tester.pumpAndSettle();
      if (outcome != null) {
        // As the driver does: from the slip to the form, so the form can close back to the slip.
        router.push('/deliveries/d-1/complete?outcome=${outcome.name}');
        await tester.pumpAndSettle();
      }
      return router;
    }

    Finder scrollable() => find.byType(Scrollable).first;

    testWidgets('the slip lists the old goods and offers "exchange done" / "not exchanged", never a part', (tester) async {
      await pump(tester, _withExchange(runningDelivery(), _exchange(cash: 120000)));
      await tester.scrollUntilVisible(find.byKey(const Key('exchange-card')), 150, scrollable: scrollable());
      expect(find.text('Phân NPK 20-20-15'), findsWidgets);
      expect(find.byKey(const Key('exchange-cash')), findsOneWidget);
      expect(find.text('Đã đổi hàng'), findsOneWidget);
      expect(find.text('Không đổi hàng'), findsOneWidget);
      expect(find.text('Một phần'), findsNothing);
      expect(find.text('Không giao được'), findsOneWidget);
    });

    testWidgets('an exchange of a single pack still offers "not exchanged"', (tester) async {
      await pump(tester, _withExchange(runningDeliveryCarrying({'a-npk': 50}), _exchange()));
      expect(find.text('Đã đổi hàng'), findsOneWidget);
      expect(find.byKey(const Key('finish-second')), findsOneWidget);
      expect(find.text('Không đổi hàng'), findsOneWidget);
      expect(find.text('Một phần'), findsNothing);
    });

    testWidgets('"not exchanged" records who decided, why and a photo of the old goods', (tester) async {
      await pump(tester, _withExchange(runningDelivery(), _exchange()), outcome: AttemptOutcome.refused);
      Finder submit() => find.widgetWithText(ElevatedButton, 'Ghi nhận không đổi hàng');
      expect(tester.widget<ElevatedButton>(submit()).onPressed, isNull);
      expect(find.text('Chọn người đã kiểm tra hàng cũ qua video.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('decider-u-owner')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('refused-note')), 'Bao đã mở, hàng bị ẩm');
      await tester.scrollUntilVisible(find.text('Chụp ảnh'), 150, scrollable: scrollable());
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(submit()).onPressed, isNotNull);

      await tester.tap(submit());
      await tester.pumpAndSettle();
      expect(find.text('DETAIL'), findsOneWidget);
      final request = repo.completions.single.request;
      expect(request.items, isEmpty);
      expect(request.failureReasonCode, 'EXCHANGE_REFUSED');
      expect(request.exchangeDecidedBy, 'u-owner');
      expect(request.note, 'Bao đã mở, hàng bị ẩm');
      expect(request.proofImageUrl, isNotNull);
    });

    testWidgets('"exchange done" hands over everything, names who decided and the cash with a signature', (tester) async {
      await pump(tester, _withExchange(runningDelivery(), _exchange(cash: 120000)), outcome: AttemptOutcome.full);
      Finder submit() => find.widgetWithText(ElevatedButton, 'Xác nhận đã đổi hàng');
      expect(find.text('Đã đổi hàng'), findsOneWidget); // the title

      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'Nguyễn Văn An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(find.text('Chọn người đã kiểm tra hàng cũ qua video.'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const ValueKey('decider-u-sales')), 150, scrollable: scrollable());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('decider-u-sales')));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận đã đưa tiền hoàn cho khách.'), findsOneWidget);
      expect(find.textContaining('120.000'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('cash_handed_over')), 150, scrollable: scrollable());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cash_handed_over')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('signature_pad')), 150, scrollable: scrollable());
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const Key('signature_pad')), const Offset(140, 30));
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(submit()).onPressed, isNotNull);

      await tester.tap(submit());
      await tester.pumpAndSettle();
      final request = repo.completions.single.request;
      expect(request.exchangeDecidedBy, 'u-sales');
      expect(request.cashHandedOver, isTrue);
      expect(request.signatureImageUrl, isNotNull);
      expect(request.items, isNotEmpty);
    });
  });
}
