import 'package:delivery_mobile/core/network/problem_messages_vi.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_detail_providers.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_providers.dart';
import 'package:delivery_mobile/features/deliveries/screens/attempt_complete_screen.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_detail_screen.dart';
import 'package:delivery_mobile/features/deliveries/widgets/delivery_mini_map.dart';
import 'package:delivery_mobile/features/deliveries/widgets/signature_pad.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/map_fakes.dart';
import '../../support/photo_fakes.dart';
import '../../support/session_fakes.dart';

/// The trip tried on a phone on 2026-12-24: two packs of one product, 86.000 đ to collect.
Delivery twoPacks({
  double due = 86000,
  int delivered = 0,
  double value = 86000,
  int packs = 2,
  DeliveryExchange? exchange,
  String status = DeliveryStatus.outForDelivery,
  String attempt = AttemptStatus.inProgress,
}) =>
    Delivery(
      id: 'd-1',
      deliveryNumber: 'DL-1',
      orderId: 'o-1',
      orderNumber: 'OD-1',
      status: status,
      address: const DeliveryAddress(recipientName: 'Trần Văn Tài'),
      exchange: exchange,
      payment: DeliveryPayment(
        settlementType: exchange == null ? 'COD' : 'FULL_PAYMENT',
        orderTotal: value,
        paidAmount: 0,
        deliveryValue: value,
        amountToCollect: exchange == null ? due : 0,
        cashCollected: 0,
        cashRemitted: 0,
        reconciliationStatus: 'NOT_COLLECTED',
      ),
      items: [
        DeliveryLine(
          id: 'l-1',
          orderItemId: 'oi-1',
          productName: 'Acrobat MZ',
          packagingName: 'Gói 100 g',
          plannedQuantity: packs,
          plannedBaseQuantity: packs,
          deliveredBaseQuantity: delivered,
          remainingBaseQuantity: packs - delivered,
          status: 'PENDING',
          allocations: [
            DeliveryAllocation(
              id: 'a-1',
              inventoryLotId: 'lot-1',
              lotNumber: 'L1',
              allocatedBaseQuantity: packs,
              deliveredBaseQuantity: delivered,
              releasedBaseQuantity: 0,
              status: 'ALLOCATED',
            ),
          ],
        ),
      ],
      attempts: [
        DeliveryAttempt(id: 'att-1', attemptNumber: 1, status: attempt, items: [
          DeliveryAttemptItem(
              allocationId: 'a-1', lotNumber: 'L1', attemptedBaseQuantity: packs - delivered, deliveredBaseQuantity: 0, failedBaseQuantity: 0),
        ]),
      ],
    );

/// Two products on one slip: 2 boxes of 10 packs at 100.000 đ a box, and 3 bottles at 45.000 đ; 335.000 đ in all.
Delivery twoLines({double due = 335000, bool priced = true}) {
  DeliveryLine line(String n, String name, int quantity, int base, double price) => DeliveryLine.fromJson({
        'id': 'l-$n',
        'orderItemId': 'oi-$n',
        'productName': name,
        'packagingName': 'Quy cách $n',
        if (priced) 'unitPrice': price,
        'plannedQuantity': quantity,
        'plannedBaseQuantity': base,
        'deliveredBaseQuantity': 0,
        'remainingBaseQuantity': base,
        'status': 'PENDING',
        'allocations': [
          {'id': 'a-$n', 'inventoryLotId': 'lot-$n', 'lotNumber': 'L$n', 'allocatedBaseQuantity': base, 'status': 'ALLOCATED'},
        ],
      });
  DeliveryAttemptItem carried(String n, int base) => DeliveryAttemptItem(
      allocationId: 'a-$n', lotNumber: 'L$n', attemptedBaseQuantity: base, deliveredBaseQuantity: 0, failedBaseQuantity: 0);
  return Delivery(
    id: 'd-1',
    deliveryNumber: 'DL-1',
    orderId: 'o-1',
    orderNumber: 'OD-1',
    status: DeliveryStatus.outForDelivery,
    address: const DeliveryAddress(recipientName: 'Trần Văn Tài'),
    payment: DeliveryPayment(
      settlementType: 'COD',
      orderTotal: 335000,
      paidAmount: 335000 - due,
      deliveryValue: 335000,
      amountToCollect: due,
      cashCollected: 0,
      cashRemitted: 0,
      reconciliationStatus: 'NOT_COLLECTED',
    ),
    items: [line('1', 'Acrobat MZ', 2, 20, 100000), line('2', 'Anvil 5SC', 3, 3, 45000)],
    attempts: [
      DeliveryAttempt(id: 'att-1', attemptNumber: 1, status: AttemptStatus.inProgress, items: [carried('1', 20), carried('2', 3)]),
    ],
  );
}

DeliveryIncident incident(int? quantity, {String? lot = 'a-1', String status = IncidentStatus.open}) => DeliveryIncident(
    id: 'i-1', incidentType: 'DAMAGED', description: 'Ẩm hộp', status: status, allocationId: lot, affectedBaseQuantity: quantity);

const _exchange = DeliveryExchange(exchangeId: 'x-1', returnNumber: 'RT-1', cashAtDoor: 7000, deciders: [], oldItems: [
  ExchangeOldItem(productName: 'Hàng cũ', packagingName: 'Gói', quantity: 1),
]);

void main() {
  group('goods reported damaged', () {
    test('stay behind: less can be handed over, and the rest is a part', () {
      final lines = carriedLines(twoPacks(), [incident(1)]);
      expect(lines.single.maxPacks, 2);
      expect(lines.single.deliverablePacks, 1);
      expect(canDeliverPart(lines), isTrue);
      expect(hasReportedGoods(lines), isTrue);

      final all = AttemptDraft(outcome: AttemptOutcome.partial, lines: lines, packs: const {'l-1': 2});
      expect(all.items.single.deliveredBaseQuantity, 1, reason: 'never more than the sound packs');
      expect(all.deliversEverything, isFalse);
      expect(AttemptDraft(outcome: AttemptOutcome.full, lines: lines, receiverName: 'An', hasPhoto: true).problem, reportedGoodsProblem);
    });

    test('everything damaged leaves nothing to hand over', () {
      final lines = carriedLines(twoPacks(), [incident(2)]);
      expect(deliverablePacks(lines), 0);
      expect(canDeliverPart(lines), isFalse);
    });

    test('a resolved report, one without a lot or a quantity, and another lot change nothing', () {
      for (final other in [incident(1, status: IncidentStatus.resolved), incident(1, lot: null), incident(null), incident(1, lot: 'a-9')]) {
        expect(hasReportedGoods(carriedLines(twoPacks(), [other])), isFalse);
      }
    });

    test('the incident reads its lot, and the refusal of the server is in Vietnamese', () {
      expect(DeliveryIncident.fromJson({'id': 'i', 'allocationId': 'a-1', 'status': 'OPEN'}).allocationId, 'a-1');
      expect(
          translateProblemDetail('1 base units of that lot are reported damaged (open incident); at most 1 can be handed over.'),
          'Lô này có 1 đơn vị đã báo hư, chỉ giao được tối đa 1. Vui lòng giảm số lượng.');
      expect(
          translateProblemDetail('2 base units of that lot are reported damaged (open incident); at most 0 can be handed over.'),
          'Hàng của lô này đã báo hư nên không giao được. Vui lòng chọn Không giao được.');
    });
  });

  test('a named lot needs its quantity', () {
    final lots = incidentLots(carriedLines(twoPacks()));
    IncidentDraft draft(String quantity) =>
        IncidentDraft(lots: lots, incidentType: 'DAMAGED', description: 'Ẩm', allocationId: 'a-1', affectedText: quantity);
    expect(draft('').problem, 'Nhập số lượng bị ảnh hưởng của lô.');
    expect(draft('1').problem, isNull);
  });

  group('the cash of a partial delivery', () {
    test('is the value of the goods handed over', () {
      expect(codForDelivered(twoPacks(), {'l-1': 1}), 43000);
      expect(codForDelivered(twoPacks(), {'l-1': 2}), 86000);
      expect(codForDelivered(twoPacks(), {'l-1': 0}), 0);
    });

    test('counts what was paid before, and what an earlier trip delivered', () {
      expect(codForDelivered(twoPacks(due: 50000), {'l-1': 1}), 7000, reason: '36.000 prepaid');
      expect(codForDelivered(twoPacks(due: 30000), {'l-1': 1}), 0, reason: 'already covered');
      // 3 packs, 129.000 đ; one delivered and paid on an earlier trip, 86.000 đ still due.
      expect(codForDelivered(twoPacks(packs: 3, delivered: 1, value: 129000), {'l-1': 1}), 43000);
    });

    test('adds up the lines of a slip by their own prices', () {
      expect(codForDelivered(twoLines(), const {'l-1': 10, 'l-2': 2}), 190000, reason: '1 box and 2 bottles');
      expect(codForDelivered(twoLines(), const {'l-2': 1}), 45000, reason: 'the boxes stay behind');
      expect(codForDelivered(twoLines(), const {'l-1': 20, 'l-2': 3}), 335000);
      expect(codForDelivered(twoLines(), const {}), 0);
      expect(codForDelivered(twoLines(due: 235000), const {'l-1': 10, 'l-2': 2}), 90000, reason: '100.000 prepaid');
      expect(codForDelivered(twoLines(due: 235000), const {'l-2': 1}), 0, reason: 'already covered');
    });

    test('is not guessed for several lines when an older server sends no prices', () {
      expect(codForDelivered(twoLines(priced: false), const {'l-2': 1}), isNull);
    });

    test('caps the amount typed, and asks for none when nothing is due', () {
      AttemptDraft draft(double expected, String amount) => AttemptDraft(
          outcome: AttemptOutcome.partial,
          lines: carriedLines(twoPacks()),
          packs: const {'l-1': 1},
          receiverName: 'An',
          hasPhoto: true,
          failureReasonCode: 'DAMAGED',
          codDue: 86000,
          codExpected: expected,
          codConfirmed: true,
          codAmountText: amount);
      expect(draft(43000, '50000').problem, 'Số tiền COD không được vượt quá số cần thu.');
      expect(draft(43000, '43000').problem, isNull);
      expect(draft(0, '').problem, isNull);
      expect(draft(0, '').codAmount, isNull);
    });
  });

  group('on the phone', () {
    late FakeDeliveryRepository repo;

    Future<void> pump(WidgetTester tester, Delivery delivery, [List<DeliveryIncident> incidents = const []]) async {
      repo = FakeDeliveryRepository();
      repo.details['d-1'] = delivery;
      repo.incidentsById['d-1'] = incidents;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final router = GoRouter(initialLocation: '/deliveries/d-1', routes: [
        GoRoute(path: AppRoutes.deliveryDetail, builder: (_, s) => DeliveryDetailScreen(deliveryId: s.pathParameters['id']!)),
        GoRoute(
            path: AppRoutes.deliveryComplete,
            builder: (_, s) => AttemptCompleteScreen(
                deliveryId: s.pathParameters['id']!, outcome: AttemptOutcome.fromName(s.uri.queryParameters['outcome'])!)),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          deliveryClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 24, 6)),
          proofPhotoServiceProvider.overrideWithValue(FakeProofPhotoService()),
          urlOpenerProvider.overrideWithValue((uri) async => true),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
          mapTileProviderProvider.overrideWithValue(BlankTileProvider()),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('after a damage report the slip offers the rest only, with the right cash filled in', (tester) async {
      await pump(tester, twoPacks(), [incident(1)]);
      expect(find.text('Giao hết'), findsNothing);
      expect(find.text('Có hàng đã báo hư: chỉ giao phần còn lại.'), findsOneWidget);

      await tester.tap(find.text('Một phần'));
      await tester.pumpAndSettle();
      expect(find.textContaining('giao được 1 (đã báo hư)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plus-l-1')));
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('plus-l-1'))).onPressed, isNull);

      await tester.scrollUntilVisible(find.byKey(const Key('cod_confirmed')), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('cod_amount_due'))).data, contains('43.000'));
      expect(tester.widget<TextField>(find.byKey(const Key('cod_amount_input'))).controller!.text, '43000');
      expect(find.textContaining('Tôi đã thu 43.000'), findsOneWidget);
    });

    testWidgets('a slip of two products fills in the cash of what was counted, also when one goes back to none', (tester) async {
      await pump(tester, twoLines());
      await tester.tap(find.text('Một phần'));
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      Future<void> press(String key) async {
        await tester.scrollUntilVisible(find.byKey(ValueKey(key)), -150, scrollable: list);
        await tester.ensureVisible(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
      }

      Future<String> amount() async {
        await tester.scrollUntilVisible(find.byKey(const Key('cod_confirmed')), 150, scrollable: list);
        await tester.pumpAndSettle();
        return tester.widget<TextField>(find.byKey(const Key('cod_amount_input'))).controller!.text;
      }

      await press('plus-l-1');
      await press('plus-l-2');
      expect(await amount(), '145000');
      await press('minus-l-1');
      expect(await amount(), '45000');
      await press('minus-l-2');
      expect(await amount(), '');
    });

    testWidgets('an amount typed by the driver is kept, and a new quantity asks for the confirmation again', (tester) async {
      await pump(tester, twoPacks(packs: 3, value: 129000, due: 129000));
      await tester.tap(find.text('Một phần'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('plus-l-1')));
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const Key('cod_confirmed')), 150, scrollable: list);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('cod_amount_input')), '40000');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('cod_confirmed')));
      await tester.tap(find.byKey(const Key('cod_confirmed')));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('cod_confirmed'))).value, isTrue);

      await tester.scrollUntilVisible(find.byKey(const ValueKey('plus-l-1')), -150, scrollable: list);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('plus-l-1')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('cod_confirmed')), 150, scrollable: list);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('cod_amount_input'))).controller!.text, '40000');
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('cod_confirmed'))).value, isFalse);
    });

    testWidgets('damaged new goods of an exchange cannot be exchanged', (tester) async {
      await pump(tester, twoPacks(exchange: _exchange), [incident(1)]);
      expect(find.text('Đã đổi hàng'), findsNothing);
      expect(find.text('Hàng mới đã báo hư nên không đổi được.'), findsOneWidget);
      expect(find.text('Không giao được'), findsOneWidget);
    });

    testWidgets('a finished exchange reads as a record, not as instructions', (tester) async {
      await pump(tester, twoPacks(exchange: _exchange, status: DeliveryStatus.delivered, attempt: AttemptStatus.success));
      await tester.scrollUntilVisible(find.byKey(const Key('exchange-cash')), 150, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Đã đưa khách 7.000'), findsOneWidget);
      expect(find.textContaining('Khi đổi xong'), findsNothing);
      expect(find.textContaining('Gọi video'), findsNothing);
    });
  });

  testWidgets('a signature drawn up and down inside a scrolling form stays on the pad', (tester) async {
    final controller = SignatureController();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: ListView(controller: scroll, children: [
          const SizedBox(height: 200),
          SignaturePad(controller: controller),
          const SizedBox(height: 1500),
        ]),
      ),
    ));

    await tester.tap(find.byKey(const Key('signature_pad')));
    await tester.pump();
    expect(controller.isEmpty, isTrue, reason: 'a stray touch is not a signature');

    await tester.drag(find.byKey(const Key('signature_pad')), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(controller.isEmpty, isFalse);

    // The page still scrolls from outside the pad.
    await tester.dragFrom(const Offset(400, 50), const Offset(0, -40));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
  });
}
