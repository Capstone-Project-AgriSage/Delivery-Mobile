import 'package:delivery_mobile/features/return_pickups/data/return_pickup_repository.dart';
import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_providers.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_list_screen.dart';
import 'package:delivery_mobile/features/overview/screens/overview_screen.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/return_pickup_fakes.dart';
import '../../support/session_fakes.dart';

void main() {
  late FakeDeliveryRepository repo;

  // 2026-10-08 20:30 UTC is already 03:30 on the 9th in Vietnam: "today" must be the Vietnamese date.
  final clock = DateTime.utc(2026, 10, 8, 20, 30);

  setUp(() {
    repo = FakeDeliveryRepository({
      DeliveryStatus.outForDelivery: [
        delivery(id: 'd-1', number: 'DL-0001', recipient: 'Nguyễn Văn An', scheduledAt: DateTime.utc(2026, 10, 9, 1, 30)),
        delivery(id: 'd-2', number: 'DL-0002', recipient: 'Trần Thị Bình', province: 'Hậu Giang'),
      ],
      DeliveryStatus.assigned: [delivery(id: 'd-3', number: 'DL-0003', status: DeliveryStatus.assigned, recipient: 'Phạm Văn Cường')],
      DeliveryStatus.retryPending: [
        delivery(id: 'd-4', number: 'DL-0004', status: DeliveryStatus.retryPending, recipient: 'Lê Thị Dung'),
        delivery(id: 'd-5', number: 'DL-0005', status: DeliveryStatus.retryPending, recipient: 'Võ Văn Em'),
      ],
      DeliveryStatus.delivered: [
        delivery(id: 'd-6', number: 'DL-0006', status: DeliveryStatus.delivered, recipient: 'Đặng Văn Phúc', completedAt: DateTime.utc(2026, 10, 7, 3, 0)),
      ],
    });
    repo.everyStatus = [
      delivery(id: 'd-1', status: DeliveryStatus.outForDelivery),
      delivery(id: 'd-3', status: DeliveryStatus.assigned),
      delivery(id: 'd-7', status: DeliveryStatus.delivered),
      delivery(id: 'd-8', status: DeliveryStatus.cancelled),
    ];
  });

  Future<GoRouter> pump(WidgetTester tester, {String start = '/', Widget? home, FakeReturnPickupRepository? pickups}) async {
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/', builder: (_, __) => home ?? const OverviewScreen()),
        GoRoute(
          path: AppRoutes.deliveries,
          builder: (_, state) => DeliveryListScreen(initialTab: DeliveryTab.fromName(state.uri.queryParameters['tab'])),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          // The return pickups card above the list (FLOW_4 §6a) reads its own repository.
          returnPickupRepositoryProvider.overrideWithValue(pickups ?? FakeReturnPickupRepository()),
          deliveryClockProvider.overrideWithValue(() => clock),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  group('delivery list', () {
    testWidgets('opens on "Cần giao" and shows the trips the store has sent out', (tester) async {
      await pump(tester, start: AppRoutes.deliveries);

      expect(repo.callsFor(DeliveryStatus.outForDelivery).where((c) => c['pageSize'] == 20), hasLength(1));
      expect(find.text('DL-0001'), findsOneWidget);
      expect(find.text('Nguyễn Văn An'), findsOneWidget);
      expect(find.text('Cần Thơ'), findsWidgets);
      expect(find.textContaining('Hẹn giao: 08:30 09/10/2026'), findsOneWidget, reason: 'the appointment shown in Vietnam time');
      expect(find.text('Chưa hẹn giờ'), findsOneWidget);
      expect(find.text('2 mặt hàng · Đơn OD-20261008-0003'), findsWidgets);
      expect(find.text('Đang giao'), findsWidgets);
    });

    testWidgets('"Chờ xuất phát" starts on the assigned trips and explains the wait', (tester) async {
      await pump(tester, start: '${AppRoutes.deliveries}?tab=waiting');

      expect(find.text('DL-0003'), findsOneWidget);
      expect(find.textContaining('chờ cửa hàng bấm Xuất phát'), findsOneWidget);
      expect(find.text('Chờ xuất phát'), findsWidgets);
    });

    testWidgets('each chip under "Chờ xuất phát" asks the server for that one status', (tester) async {
      await pump(tester, start: '${AppRoutes.deliveries}?tab=waiting');

      await tester.tap(find.widgetWithText(GestureDetector, 'Chờ giao lại').last);
      await tester.pumpAndSettle();
      expect(find.text('DL-0004'), findsOneWidget);
      expect(find.text('DL-0005'), findsOneWidget);
      expect(find.text('DL-0003'), findsNothing);

      await tester.tap(find.text('Giao một phần'));
      await tester.pumpAndSettle();
      expect(find.text('Không có phiếu giao nào trong mục này'), findsOneWidget);
      expect(repo.callsFor(DeliveryStatus.partiallyDelivered).where((c) => c['pageSize'] == 20), hasLength(1));
    });

    testWidgets('"Đã giao" shows the finishing time', (tester) async {
      await pump(tester, start: '${AppRoutes.deliveries}?tab=done');

      expect(find.text('DL-0006'), findsOneWidget);
      expect(find.textContaining('Đã giao: 10:00 07/10/2026'), findsOneWidget);
    });

    testWidgets('the tab and chip labels carry the counts', (tester) async {
      await pump(tester, start: '${AppRoutes.deliveries}?tab=waiting');

      // Out for delivery 2; waiting 1 assigned + 2 retry + 0 partial = 3.
      expect(find.descendant(of: find.widgetWithText(GestureDetector, 'Cần giao'), matching: find.text('2')), findsOneWidget);
      expect(find.descendant(of: find.widgetWithText(GestureDetector, 'Chờ xuất phát').first, matching: find.text('3')), findsOneWidget);
      expect(find.descendant(of: find.widgetWithText(GestureDetector, 'Chờ giao lại'), matching: find.text('2')), findsOneWidget);
    });

    testWidgets('typing in the search box asks the server once, after a pause', (tester) async {
      await pump(tester, start: AppRoutes.deliveries);

      await tester.enterText(find.byType(TextField), 'Trần');
      await tester.pump(const Duration(milliseconds: 200));
      expect(repo.calls.where((c) => c['search'] == 'Trần'), isEmpty, reason: 'still typing');

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(repo.calls.where((c) => c['search'] == 'Trần'), hasLength(1));
      expect(find.text('DL-0002'), findsOneWidget);
      expect(find.text('DL-0001'), findsNothing);
    });

    testWidgets('a search with no match says so, and clearing it brings the list back', (tester) async {
      await pump(tester, start: AppRoutes.deliveries);

      await tester.enterText(find.byType(TextField), 'không có ai tên vậy');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy phiếu giao phù hợp'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('DL-0001'), findsOneWidget);
    });

    testWidgets('an empty tab says there is nothing in it', (tester) async {
      repo.byStatus[DeliveryStatus.outForDelivery] = [];
      await pump(tester, start: AppRoutes.deliveries);

      expect(find.text('Không có phiếu giao nào trong mục này'), findsOneWidget);
    });

    testWidgets('scrolling to the end loads the next page', (tester) async {
      repo.byStatus[DeliveryStatus.outForDelivery] = [
        for (var i = 1; i <= 25; i++) delivery(id: 'p-$i', number: 'DL-P${i.toString().padLeft(2, '0')}'),
      ];
      await pump(tester, start: AppRoutes.deliveries);
      expect(repo.callsFor(DeliveryStatus.outForDelivery).where((c) => c['page'] == 2), isEmpty);

      await tester.scrollUntilVisible(find.text('DL-P20'), 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();

      expect(repo.callsFor(DeliveryStatus.outForDelivery).where((c) => c['page'] == 2), hasLength(1));
      await tester.scrollUntilVisible(find.text('DL-P25'), 300, scrollable: find.byType(Scrollable).last);
      expect(find.text('DL-P25'), findsOneWidget);
    });

    testWidgets('a failure shows the message with "Thử lại", and retrying reloads', (tester) async {
      repo.error = const AppException.offline();
      await pump(tester, start: AppRoutes.deliveries);
      expect(find.text('Thử lại'), findsOneWidget);

      repo.error = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.text('DL-0001'), findsOneWidget);
    });
  });

  group('overview', () {
    testWidgets('shows the three numbers', (tester) async {
      await pump(tester);

      expect(find.text('Chuyến cần giao'), findsOneWidget);
      expect(find.text('Chờ cửa hàng xuất phát'), findsOneWidget);
      expect(find.text('Hẹn giao hôm nay'), findsOneWidget);
      expect(find.text('Bạn có 2 chuyến cần giao.'), findsOneWidget);
      // 2 out, 3 waiting (1 + 2 + 0), 2 scheduled today that are not delivered or cancelled.
      expect(find.text('2'), findsNWidgets(2));
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('"today" is the Vietnamese date, not the phone\'s', (tester) async {
      await pump(tester);

      final today = repo.calls.firstWhere((c) => c['status'] == null);
      expect(today['fromDate'], '2026-10-09');
      expect(today['toDate'], '2026-10-09');
      expect(today['pageSize'], 100);
    });

    testWidgets('counts every status with a page of one row, not by downloading the lists', (tester) async {
      await pump(tester);

      for (final status in [
        DeliveryStatus.outForDelivery,
        DeliveryStatus.assigned,
        DeliveryStatus.retryPending,
        DeliveryStatus.partiallyDelivered,
      ]) {
        expect(repo.callsFor(status).single['pageSize'], 1, reason: status);
      }
    });

    // The goods to collect sit on the start page too, so they are not missed on the deliveries tab.
    testWidgets('lists the goods to collect and counts them in the greeting', (tester) async {
      await pump(tester, pickups: FakeReturnPickupRepository({'p-1': pickupJson()}));

      expect(find.byKey(const Key('return_pickups_card')), findsOneWidget);
      expect(find.text('Hàng trả cần lấy (1)'), findsOneWidget);
      expect(find.text('Bạn có 2 chuyến cần giao và 1 hàng trả cần lấy.'), findsOneWidget);
    });

    testWidgets('an exchange pickup is named in the card title', (tester) async {
      await pump(tester, pickups: FakeReturnPickupRepository({'p-1': pickupJson()..['kind'] = 'EXCHANGE'}));

      expect(find.text('Hàng trả, đổi cần lấy (1)'), findsOneWidget);
      expect(find.byKey(const Key('pickup_exchange_p-1')), findsOneWidget);
    });

    testWidgets('only goods to collect: the greeting says so', (tester) async {
      repo.byStatus.clear();
      repo.everyStatus = const [];
      await pump(tester, pickups: FakeReturnPickupRepository({'p-1': pickupJson()}));

      expect(find.text('Bạn có 1 hàng trả cần lấy.'), findsOneWidget);
    });

    testWidgets('says so when there is nothing to deliver, with no button to press', (tester) async {
      repo.byStatus.clear();
      repo.everyStatus = const [];
      await pump(tester);

      expect(find.text('Hiện chưa có chuyến nào cần giao.'), findsOneWidget);
      expect(find.text('Xem chuyến cần giao'), findsNothing);
    });

    testWidgets("the top shows the date in Vietnam, not the phone's", (tester) async {
      await pump(tester);

      // 20:30 UTC on Thursday the 8th is 03:30 on Friday the 9th in Vietnam.
      expect(find.text('Thứ Sáu, 09/10/2026'), findsOneWidget);
    });

    test('greets the driver as "tài xế", without repeating it when the name already ends in it', () {
      expect(OverviewScreen.greeting('Lê Văn Tài'), 'Xin chào tài xế Lê Văn Tài');
      expect(OverviewScreen.greeting('TEST-L2-10051924 Tài xế'), 'Xin chào tài xế TEST-L2-10051924');
      expect(OverviewScreen.greeting(''), 'Xin chào tài xế');
    });

    testWidgets('the big button opens the trips to deliver', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Xem chuyến cần giao'));
      await tester.pumpAndSettle();

      expect(find.text('DL-0001'), findsOneWidget);
      expect(find.text('DL-0002'), findsOneWidget);
    });

    testWidgets('a card opens the matching tab of the list', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Chờ cửa hàng xuất phát'));
      await tester.pumpAndSettle();

      expect(find.text('DL-0003'), findsOneWidget, reason: 'the waiting tab, on its first chip');
      expect(find.textContaining('chờ cửa hàng bấm Xuất phát'), findsOneWidget);
    });

    testWidgets('a failure shows "Thử lại" and retrying loads the numbers', (tester) async {
      repo.error = const AppException.offline();
      await pump(tester);
      expect(find.text('Thử lại'), findsOneWidget);

      repo.error = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.text('Chuyến cần giao'), findsOneWidget);
    });
  });
}
