import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/position_source.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_detail_providers.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_providers.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_detail_screen.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_list_screen.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/delivery_detail_fixtures.dart';
import '../../support/delivery_fixtures.dart';
import '../../support/location_fakes.dart';
import '../../support/session_fakes.dart';

void main() {
  late FakeDeliveryRepository repo;
  late List<Uri> opened;
  late bool openerWorks;
  late FakePositionSource gps;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gps = FakePositionSource();
    repo = FakeDeliveryRepository();
    repo.details['d-1'] = detailOf();
    opened = [];
    openerWorks = true;
  });

  /// [settle] false is for screens with a picture that is still loading: its spinner never lets `pumpAndSettle` finish.
  Future<GoRouter> pump(WidgetTester tester, {String start = '/deliveries/d-1', bool settle = true}) async {
    Future<void> frames() async {
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
    }

    final router = GoRouter(
      initialLocation: '/deliveries',
      routes: [
        GoRoute(path: AppRoutes.deliveries, builder: (_, __) => const DeliveryListScreen()),
        GoRoute(path: AppRoutes.deliveryDetail, builder: (_, state) => DeliveryDetailScreen(deliveryId: state.pathParameters['id']!)),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          deliveryClockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 8, 20, 30)),
          urlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return openerWorks;
          }),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
          positionSourceProvider.overrideWithValue(gps),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await frames();
    if (start != '/deliveries') {
      router.push(start);
      await frames();
    }
    return router;
  }

  group('the slip', () {
    testWidgets('shows the header, the recipient and the address', (tester) async {
      repo.details['d-1'] = detailOf(note: 'Giao buổi sáng, gọi trước 15 phút', scheduledAt: DateTime.utc(2026, 10, 9, 1, 30));
      await pump(tester);

      expect(find.text('DL-20261008-0001'), findsWidgets);
      expect(find.text('Đang giao'), findsOneWidget);
      expect(find.textContaining('Đơn gốc: OD-20261008-0003 · Hẹn giao: 08:30 09/10/2026'), findsOneWidget);
      expect(find.text('Nguyễn Văn An'), findsOneWidget);
      expect(find.text('0912 345 678'), findsOneWidget);
      expect(find.text('Ấp 2, Xã Thới Đông, Thới Lai, Cần Thơ'), findsOneWidget);
      expect(find.text('Giao buổi sáng, gọi trước 15 phút'), findsOneWidget);
    });

    testWidgets('lists the goods with what is left in bags, and only the lot in use with its expiry date', (tester) async {
      await pump(tester);

      expect(find.text('Phân NPK 16-16-8'), findsOneWidget);
      expect(find.text('3 Bao 50kg'), findsOneWidget);
      expect(find.text('Còn phải giao: 2 Bao 50kg'), findsOneWidget);
      expect(find.text('Lô L01 · HSD 31/01/2027'), findsOneWidget);
      expect(find.textContaining('OLD9'), findsNothing, reason: 'a swapped-out lot is not carried');
    });

    testWidgets('the phone button dials the cleaned number', (tester) async {
      await pump(tester);

      await tester.tap(find.text('0912 345 678'));
      await tester.pumpAndSettle();

      expect(opened.single.toString(), 'tel:0912345678');
    });

    testWidgets('the map button opens a map on the written address when there are no coordinates', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Mở bản đồ'));
      await tester.pumpAndSettle();

      expect(opened.single.host, 'www.google.com');
      expect(opened.single.queryParameters['query'], 'Ấp 2, Xã Thới Đông, Thới Lai, Cần Thơ');
    });

    testWidgets('the map opens on the coordinates when the farmer saved them', (tester) async {
      repo.details['d-1'] = detailOf(
        address: const DeliveryAddress(recipientName: 'An', addressLine: 'Ấp 2', latitude: 10.0452, longitude: 105.7469),
      );
      await pump(tester);

      await tester.tap(find.text('Mở bản đồ'));
      await tester.pumpAndSettle();

      expect(opened.single.queryParameters['query'], '10.0452,105.7469');
    });

    testWidgets('with no address and no phone there is no map button and no call button', (tester) async {
      repo.details['d-1'] = detailOf(address: const DeliveryAddress(recipientName: 'An'));
      await pump(tester);

      expect(find.text('Mở bản đồ'), findsNothing);
      expect(find.byIcon(Icons.phone_outlined), findsNothing);
    });

    testWidgets('says so when no app can open the link', (tester) async {
      openerWorks = false;
      await pump(tester);

      await tester.tap(find.text('Mở bản đồ'));
      await tester.pumpAndSettle();

      expect(find.text('Không mở được bản đồ.'), findsOneWidget);
    });
  });

  group('history', () {
    testWidgets('lists the earlier attempts with their outcome, receiver and reason', (tester) async {
      repo.details['d-1'] = detailOf(
        attempts: [
          attemptOf(number: 1, status: AttemptStatus.failed, failure: 'CUSTOMER_ABSENT', note: 'Gọi không nghe máy'),
          attemptOf(number: 2, status: AttemptStatus.partialSuccess, receiver: 'Trần Thị Bình'),
        ],
      );
      await pump(tester);
      await tester.scrollUntilVisible(find.text('Lần 2'), 300, scrollable: find.byType(Scrollable).first);

      expect(find.text('Lần 1'), findsOneWidget);
      expect(find.text('Giao thất bại'), findsOneWidget);
      expect(find.text('Khách vắng nhà'), findsOneWidget);
      expect(find.text('Gọi không nghe máy'), findsOneWidget);
      expect(find.text('Giao một phần'), findsOneWidget);
      expect(find.text('Người nhận: Trần Thị Bình'), findsOneWidget);
    });

    testWidgets('shows the proof photo of an attempt as a picture that can be opened', (tester) async {
      repo.details['d-1'] = detailOf(
        attempts: [attemptOf(number: 1, status: AttemptStatus.success, receiver: 'An', proof: 'https://files.example/delivery-proofs/a.jpg')],
      );
      await pump(tester, settle: false);
      await tester.scrollUntilVisible(find.byType(ProofPhoto), 300, scrollable: find.byType(Scrollable).first);

      // A screen reader hears what the picture is.
      expect(
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Ảnh bằng chứng lần 1' && w.properties.image == true),
        findsOneWidget,
      );

      await tester.ensureVisible(find.byType(ProofPhoto));
      await tester.pump();
      await tester.tap(find.byType(ProofPhoto));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Dialog), findsOneWidget, reason: 'a tap shows it large');
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('has no history section when nothing was attempted', (tester) async {
      await pump(tester);

      expect(find.text('LỊCH SỬ CÁC LẦN GIAO'), findsNothing);
    });

    testWidgets('shows the reported incidents and how the store settled them', (tester) async {
      repo.incidentsById['d-1'] = [
        incidentOf(),
        incidentOf(status: IncidentStatus.resolved, type: 'CUSTOMER_REFUSED', resolution: 'RETURN_TO_STORE', note: 'Mang bao về kho'),
      ];
      await pump(tester);
      await tester.scrollUntilVisible(find.text('SỰ CỐ ĐÃ BÁO'), 300, scrollable: find.byType(Scrollable).first);

      expect(find.text('Hàng hư hỏng'), findsOneWidget);
      expect(find.text('Chờ cửa hàng xử lý'), findsOneWidget);
      expect(find.text('Khách từ chối nhận'), findsOneWidget);
      expect(find.text('Đã xử lý'), findsOneWidget);
      expect(find.text('Cửa hàng xử lý: Mang về kho — Mang bao về kho'), findsOneWidget);
    });

    testWidgets('still opens when the incidents cannot be read, and says so', (tester) async {
      repo.incidentsById['d-1'] = null;
      await pump(tester);
      await tester.scrollUntilVisible(find.text('SỰ CỐ ĐÃ BÁO'), 300, scrollable: find.byType(Scrollable).first);

      expect(find.text('Phân NPK 16-16-8'), findsOneWidget);
      expect(find.textContaining('Chưa đọc được danh sách sự cố'), findsOneWidget);
    });
  });

  group('the action bar', () {
    testWidgets('a trip the store sent out has "Bắt đầu chuyến giao"', (tester) async {
      await pump(tester);

      expect(find.text('Bắt đầu chuyến giao'), findsOneWidget);
      expect(find.textContaining('Chờ cửa hàng bấm Xuất phát'), findsNothing);
    });

    testWidgets('after an earlier attempt the button says "Bắt đầu giao lại"', (tester) async {
      repo.details['d-1'] = detailOf(attempts: [attemptOf(status: AttemptStatus.failed, failure: 'CUSTOMER_ABSENT')]);
      await pump(tester);

      expect(find.text('Bắt đầu giao lại'), findsOneWidget);
    });

    testWidgets('starting an attempt asks the server, reads the slip again and shows the running attempt', (tester) async {
      repo.onStartAttempt = (id) async {
        repo.details[id] = detailOf(attempts: [attemptOf(number: 1, status: AttemptStatus.inProgress)]);
      };
      await pump(tester);

      await tester.tap(find.text('Bắt đầu chuyến giao'));
      await tester.pumpAndSettle();

      expect(repo.startedAttempts, ['d-1']);
      expect(repo.calls.where((c) => c['detail'] == 'd-1'), hasLength(2), reason: 'once to open, once after the start');
      expect(find.text('Đã bắt đầu giao.'), findsOneWidget);
      expect(find.text('Đang giao (lần 1).'), findsOneWidget);
      expect(find.text('Bắt đầu chuyến giao'), findsNothing);
    });

    testWidgets('a start the server refuses is said out loud, and the slip is read again', (tester) async {
      repo.onStartAttempt = (id) async {
        throw const AppException(kind: AppErrorKind.businessRule, message: 'Phiếu giao này đã có lần giao đang chạy.', statusCode: 422);
      };
      await pump(tester);

      await tester.tap(find.text('Bắt đầu chuyến giao'));
      await tester.pumpAndSettle();

      expect(find.text('Phiếu giao này đã có lần giao đang chạy.'), findsOneWidget);
      expect(repo.calls.where((c) => c['detail'] == 'd-1'), hasLength(2), reason: 'reloaded to show what is true now');
      expect(find.text('Bắt đầu chuyến giao'), findsOneWidget, reason: 'the button is back, not stuck on a spinner');
    });

    testWidgets('a trip that waits for the store has no button, only the reason', (tester) async {
      for (final status in [DeliveryStatus.assigned, DeliveryStatus.retryPending, DeliveryStatus.partiallyDelivered]) {
        repo.details['d-1'] = detailOf(status: status);
        await pump(tester);

        expect(find.textContaining('Chờ cửa hàng bấm Xuất phát'), findsOneWidget, reason: status);
        expect(find.byType(ElevatedButton), findsNothing, reason: status);
      }
    });

    testWidgets('a delivered slip says it is done and offers nothing', (tester) async {
      repo.details['d-1'] = detailOf(status: DeliveryStatus.delivered);
      await pump(tester);

      expect(find.text('Đã hoàn tất giao hàng cho phiếu này.'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('a cancelled slip shows the reason', (tester) async {
      repo.details['d-1'] = detailOf(status: DeliveryStatus.cancelled, cancelReason: 'Khách hủy đơn');
      await pump(tester);

      expect(find.text('Phiếu đã bị hủy — lý do: Khách hủy đơn.'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing);
    });
  });

  group('sharing the position', () {
    testWidgets("the driver's own running attempt says the store and the customer see them", (tester) async {
      repo.details['d-1'] = detailOf(attempts: [attemptOf(status: AttemptStatus.inProgress, by: 'u1')]);
      await pump(tester, settle: false);

      expect(find.byKey(const Key('location-sharing')), findsOneWidget);
      expect(find.text('Đang chia sẻ vị trí với cửa hàng và khách'), findsOneWidget);
      expect(gps.watches, 1);
    });

    testWidgets('without permission the driver reads why and can allow it, and still delivers', (tester) async {
      gps = FakePositionSource(access: LocationAccess.denied, afterRequest: LocationAccess.granted);
      repo.details['d-1'] = detailOf(attempts: [attemptOf(status: AttemptStatus.inProgress, by: 'u1')]);
      await pump(tester, settle: false);

      expect(find.byKey(const Key('location-off')), findsOneWidget);
      expect(find.text('Giao thành công'), findsOneWidget, reason: 'delivering never depends on the position');
      expect(gps.requests, 0, reason: 'opening the slip never asks');

      await tester.tap(find.text('Cho phép'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(gps.requests, 1);
      expect(find.byKey(const Key('location-sharing')), findsOneWidget);
    });

    testWidgets("another staff member's attempt is not shared from this phone", (tester) async {
      repo.details['d-1'] = detailOf(attempts: [attemptOf(status: AttemptStatus.inProgress, by: 'someone-else')]);
      await pump(tester, settle: false);

      expect(find.byKey(const Key('location-sharing')), findsNothing);
      expect(find.byKey(const Key('location-off')), findsNothing);
      expect(gps.watches, 0);
    });
  });

  group('opening and leaving', () {
    testWidgets('a card of the list opens its slip, and back returns to the list', (tester) async {
      repo.byStatus[DeliveryStatus.outForDelivery] = [delivery(id: 'd-1', number: 'DL-20261008-0001')];
      await pump(tester, start: '/deliveries');

      await tester.tap(find.text('DL-20261008-0001'));
      await tester.pumpAndSettle();
      expect(find.text('Hàng cần giao'.toUpperCase()), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Đơn giao'), findsWidgets);
      expect(find.text('Hàng cần giao'.toUpperCase()), findsNothing);
    });

    testWidgets('a slip that is not the driver\'s says so and offers the way back', (tester) async {
      await pump(tester, start: '/deliveries/someone-elses');

      expect(find.textContaining('không được phân công cho bạn'), findsOneWidget);
      await tester.tap(find.text('Quay lại danh sách'));
      await tester.pumpAndSettle();
      expect(find.text('Đơn giao'), findsWidgets);
    });

    testWidgets('a failure to load shows "Thử lại", and retrying shows the slip', (tester) async {
      repo.error = const AppException.offline();
      await pump(tester);
      expect(find.text('Thử lại'), findsOneWidget);

      repo.error = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(find.text('Phân NPK 16-16-8'), findsOneWidget);
    });

    testWidgets('pulling down reads the slip again', (tester) async {
      await pump(tester);
      expect(repo.calls.where((c) => c['detail'] == 'd-1'), hasLength(1));

      await tester.fling(find.byType(ListView).first, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(repo.calls.where((c) => c['detail'] == 'd-1'), hasLength(2));
    });
  });
}
