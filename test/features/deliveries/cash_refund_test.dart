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
import 'package:delivery_mobile/features/deliveries/widgets/delivery_mini_map.dart';
import 'package:delivery_mobile/features/deliveries/widgets/signature_pad.dart';
import 'package:delivery_mobile/features/return_pickups/data/return_pickup_models.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/map_fakes.dart';
import '../../support/photo_fakes.dart';
import '../../support/session_fakes.dart';
import 'delivery_attempt_logic_test.dart' show runningDelivery;

// Exchange at home (EXCHANGES.md): the replacement's delivery may carry the store's cash refund, handed over with the
// goods and signed for by the recipient.
const _pending = CashRefund(refundNumber: 'RF-20261202-0002', amount: 555000, status: 'PENDING');

Delivery _withCash(Delivery d, CashRefund cash) => Delivery(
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
      cashRefund: cash,
    );

AttemptDraft _draft(AttemptOutcome outcome, {bool cashDue = true, bool given = false, bool signed = false}) => AttemptDraft(
      outcome: outcome,
      lines: carriedLines(runningDelivery()),
      packs: const {'l-npk': 1},
      receiverName: 'Nguyễn Văn An',
      hasPhoto: true,
      failureReasonCode: outcome == AttemptOutcome.full ? null : 'CUSTOMER_ABSENT',
      cashDue: cashDue,
      cashHandedOver: given,
      hasSignature: signed,
    );

void main() {
  group('the cash refund rules', () {
    test('a delivery with goods asks for the handover, then the signature, and sends both', () {
      expect(_draft(AttemptOutcome.full).problem, 'Xác nhận đã đưa tiền hoàn cho khách.');
      expect(_draft(AttemptOutcome.full, given: true).problem, 'Lấy chữ ký người nhận tiền.');
      final json = _draft(AttemptOutcome.partial, given: true, signed: true)
          .toRequest(proofImageUrl: 'https://p/1.jpg', signatureImageUrl: 'https://p/s.png')
          .toJson();
      expect(json['cashHandedOver'], true);
      expect(json['signatureImageUrl'], 'https://p/s.png');
    });

    test('a failed trip hands nothing over and an ordinary delivery sends no cash fields', () {
      final failed = _draft(AttemptOutcome.failed);
      expect(failed.problem, isNull);
      expect(failed.toRequest().toJson().containsKey('cashHandedOver'), isFalse);
      final ordinary = _draft(AttemptOutcome.full, cashDue: false).toRequest(proofImageUrl: 'https://p/1.jpg').toJson();
      expect(ordinary.containsKey('cashHandedOver'), isFalse);
      expect(ordinary.containsKey('signatureImageUrl'), isFalse);
    });

    test('the delivery reads its cash refund', () {
      expect(CashRefund.fromJson({'refundNumber': 'RF-1', 'amount': 555000, 'status': 'PENDING'})!.isPending, isTrue);
      expect(CashRefund.fromJson(null), isNull);
    });
  });

  group('the signature pad', () {
    testWidgets('draws with a finger and clears', (tester) async {
      final controller = SignatureController();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: SignaturePad(controller: controller))),
      ));
      expect(controller.isEmpty, isTrue);
      expect(find.text('Người nhận ký vào đây'), findsOneWidget);
      await tester.drag(find.byKey(const Key('signature_pad')), const Offset(120, 40));
      await tester.pump();
      expect(controller.isEmpty, isFalse);
      expect(find.text('Người nhận ký vào đây'), findsNothing);
      await tester.tap(find.byKey(const Key('signature_clear')));
      await tester.pump();
      expect(controller.isEmpty, isTrue);
    });

    // Real engine work (no fake clock): a plain test, not a widget test.
    test('exports the strokes as a PNG and nothing while empty', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final controller = SignatureController();
      expect(await controller.toPng(), isNull);
      controller.debugDraw(const Size(300, 120), [
        [const Offset(10, 60), const Offset(150, 20), const Offset(290, 100)],
        [const Offset(40, 40)],
      ]);
      final png = await controller.toPng();
      expect(png, isNotNull);
      expect(png!.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    });
  });

  group('completing a delivery that carries cash', () {
    late FakeDeliveryRepository repo;
    late FakeProofPhotoService camera;

    setUp(() {
      repo = FakeDeliveryRepository();
      repo.details['d-1'] = _withCash(runningDelivery(), _pending);
      camera = FakeProofPhotoService();
    });

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/deliveries/d-1',
        routes: [
          GoRoute(
            path: AppRoutes.deliveryComplete,
            builder: (_, state) => AttemptCompleteScreen(deliveryId: state.pathParameters['id']!, outcome: AttemptOutcome.full),
          ),
          GoRoute(path: AppRoutes.deliveryDetail, builder: (_, __) => const Scaffold(body: Text('DETAIL'))),
        ],
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          deliveryClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 2, 9)),
          proofPhotoServiceProvider.overrideWithValue(camera),
          urlOpenerProvider.overrideWithValue((uri) async => true),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
          mapTileProviderProvider.overrideWithValue(BlankTileProvider()),
          // The engine's image export does not run under the test clock: a fixed PNG header stands in for it.
          signaturePngProvider.overrideWithValue(
              (controller) async => controller.isEmpty ? null : Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ));
      await tester.pumpAndSettle();
      // As the driver does: from the slip to the form, so the form can close back to the slip.
      router.push('/deliveries/d-1/complete?outcome=full');
      await tester.pumpAndSettle();
    }

    Finder submit() => find.widgetWithText(ElevatedButton, 'Xác nhận đã giao');
    bool enabled(WidgetTester tester) => tester.widget<ElevatedButton>(submit()).onPressed != null;

    testWidgets('needs the handover and the signature, then uploads the signature with the request', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('cash_refund_amount')), findsOneWidget);
      expect(find.textContaining('555.000'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'Nguyễn Văn An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(enabled(tester), isFalse);
      expect(find.text('Xác nhận đã đưa tiền hoàn cho khách.'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('cash_handed_over')), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cash_handed_over')));
      await tester.pumpAndSettle();
      expect(find.text('Lấy chữ ký người nhận tiền.'), findsOneWidget);
      expect(enabled(tester), isFalse);

      await tester.scrollUntilVisible(find.byKey(const Key('signature_pad')), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      // At the end of the form (dragged by its margin, not by the pad), where a bar changing height would move the page.
      await tester.dragFrom(const Offset(4, 600), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(enabled(tester), isFalse);
      final pad = tester.getRect(find.byKey(const Key('signature_pad')));
      await tester.drag(find.byKey(const Key('signature_pad')), const Offset(30, -60));
      await tester.pumpAndSettle();
      expect(enabled(tester), isTrue);
      expect(tester.getRect(find.byKey(const Key('signature_pad'))), pad, reason: 'the pad stays under the finger');

      await tester.tap(submit());
      await tester.pumpAndSettle();

      expect(repo.signatures, hasLength(1));
      expect(repo.signatures.single, [0x89, 0x50, 0x4E, 0x47]);
      expect(find.text('DETAIL'), findsOneWidget);
      final request = repo.completions.single.request;
      expect(request.cashHandedOver, isTrue);
      expect(request.signatureImageUrl, 'https://files.example/delivery-proofs/signature-1.png');
    });
  });

  group('pickups of an exchange', () {
    test('are told apart from plain returns', () {
      final base = {
        'id': 'p-1', 'salesReturnId': 'r', 'returnNumber': 'RT-1', 'orderNumber': 'OD-1', 'status': 'ASSIGNED',
        'customerName': 'An', 'contactName': 'An', 'contactPhone': '0900', 'addressLine': 'Ấp 1', 'province': 'Cần Thơ',
        'itemCount': 1, 'assignedToName': 'Tài xế',
      };
      final exchange = ReturnPickupListItem.fromJson({...base, 'kind': 'EXCHANGE'});
      expect(exchange.isExchange, isTrue);
      expect(exchange.kindLabel, 'Đổi hàng');
      expect(ReturnPickupListItem.fromJson(base).isExchange, isFalse);
    });
  });
}
