import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_labels.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_detail_providers.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_providers.dart';
import 'package:delivery_mobile/features/deliveries/screens/attempt_complete_screen.dart';
import 'package:delivery_mobile/features/deliveries/screens/delivery_detail_screen.dart';
import 'package:delivery_mobile/features/deliveries/screens/incident_report_screen.dart';
import 'package:delivery_mobile/features/deliveries/widgets/delivery_mini_map.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_detail_fixtures.dart';
import '../../support/delivery_fixtures.dart';
import '../../support/map_fakes.dart';
import '../../support/photo_fakes.dart';
import '../../support/session_fakes.dart';
import 'delivery_attempt_logic_test.dart' show runningDelivery, runningDeliveryCarrying;

void main() {
  late FakeDeliveryRepository repo;
  late FakeProofPhotoService camera;

  setUp(() {
    repo = FakeDeliveryRepository();
    repo.details['d-1'] = runningDelivery();
    camera = FakeProofPhotoService();
  });

  Future<GoRouter> pump(WidgetTester tester, {String start = '/deliveries/d-1'}) async {
    // A phone screen (411 x 914), like the drivers' phones, rather than the default 800 x 600 test window.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: AppRoutes.deliveryDetail, builder: (_, state) => DeliveryDetailScreen(deliveryId: state.pathParameters['id']!)),
        GoRoute(
          path: AppRoutes.deliveryComplete,
          builder: (_, state) => AttemptCompleteScreen(
            deliveryId: state.pathParameters['id']!,
            outcome: AttemptOutcome.fromName(state.uri.queryParameters['outcome']) ?? AttemptOutcome.full,
          ),
        ),
        GoRoute(path: AppRoutes.deliveryIncident, builder: (_, state) => IncidentReportScreen(deliveryId: state.pathParameters['id']!)),
        GoRoute(path: AppRoutes.deliveries, builder: (_, __) => const Scaffold(body: Text('LIST'))),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deliveryRepositoryProvider.overrideWithValue(repo),
          deliveryClockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 8, 20, 30)),
          proofPhotoServiceProvider.overrideWithValue(camera),
          urlOpenerProvider.overrideWithValue((uri) async => true),
          sessionUserIdProvider.overrideWith(() => TestUserId('u1')),
          mapTileProviderProvider.overrideWithValue(BlankTileProvider()),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  /// Opens the detail, then the form for [outcome] the way the driver does.
  Future<void> openForm(WidgetTester tester, AttemptOutcome outcome) async {
    await pump(tester);
    final button = switch (outcome) {
      AttemptOutcome.full => 'Giao hết',
      AttemptOutcome.partial => 'Một phần',
      AttemptOutcome.failed => 'Không giao được',
      AttemptOutcome.refused => 'Không đổi hàng',
    };
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
  }

  Finder submit(String label) => find.widgetWithText(ElevatedButton, label);

  bool enabled(WidgetTester tester, Finder button) => tester.widget<ElevatedButton>(button).onPressed != null;

  /// Taps a reason tile, scrolled clear of the submit bar first.
  Future<void> pickReason(WidgetTester tester, String reason) async {
    await Scrollable.ensureVisible(tester.element(find.text(reason)), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text(reason));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String field, String option) async {
    await tester.tap(find.text(field));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  group('the running attempt on the slip', () {
    testWidgets('offers the four things a driver can do', (tester) async {
      await pump(tester);

      expect(find.text('Đang giao (lần 1).'), findsOneWidget);
      for (final label in ['Báo sự cố', 'Không giao được', 'Một phần', 'Giao hết']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Bắt đầu chuyến giao'), findsNothing);
    });

    testWidgets('a trip carrying a single pack offers no "part": only all of it, or none', (tester) async {
      repo.details['d-1'] = runningDeliveryCarrying({'a-npk': 50});
      await pump(tester);

      expect(find.text('Giao hết'), findsOneWidget);
      expect(find.text('Không giao được'), findsOneWidget);
      expect(find.byKey(const Key('finish-second')), findsNothing);
      expect(find.text('Một phần'), findsNothing);
    });

    testWidgets('two packs, even of different lines, can still be split', (tester) async {
      repo.details['d-1'] = runningDeliveryCarrying({'a-npk': 50, 'a-t1': 20});
      await pump(tester);

      expect(find.text('Một phần'), findsOneWidget);
    });

    testWidgets('each button opens its own form', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Giao hết'));
      await tester.pumpAndSettle();
      expect(find.text('Giao thành công toàn bộ'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Một phần'));
      await tester.pumpAndSettle();
      expect(find.text('Giao một phần'), findsWidgets);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Không giao được'));
      await tester.pumpAndSettle();
      expect(find.text('LÝ DO KHÔNG GIAO ĐƯỢC *'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Báo sự cố'));
      await tester.pumpAndSettle();
      expect(find.text('Báo cáo sự cố'), findsOneWidget);
    });
  });

  group('everything delivered', () {
    testWidgets('lists what is carried, in packs, and waits for the receiver and the photo', (tester) async {
      await openForm(tester, AttemptOutcome.full);

      expect(find.text('Phân NPK'), findsOneWidget);
      expect(find.text('2 Bao 50kg'), findsOneWidget);
      expect(find.text('5 Thùng'), findsOneWidget);
      expect(find.text('Nhập tên người nhận.'), findsOneWidget);
      expect(enabled(tester, submit('Xác nhận đã giao')), isFalse);
      expect(find.text('LÝ DO PHẦN CHƯA GIAO *'), findsNothing, reason: 'a full delivery needs no reason');
      expect(find.byKey(const ValueKey('reason-CUSTOMER_ABSENT')), findsNothing);
    });

    testWidgets('names what is missing as the driver fills the form in', (tester) async {
      await openForm(tester, AttemptOutcome.full);

      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'Nguyễn Văn An');
      await tester.pump();
      expect(find.text('Chụp ảnh bằng chứng giao hàng.'), findsOneWidget);
      expect(enabled(tester, submit('Xác nhận đã giao')), isFalse);

      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(camera.takes, 1);
      expect(find.text('Chụp ảnh bằng chứng giao hàng.'), findsNothing);
      expect(enabled(tester, submit('Xác nhận đã giao')), isTrue);
    });

    testWidgets('uploads the photo, sends every lot, then returns to the slip showing it delivered', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        final done = detailOf(status: DeliveryStatus.delivered, attempts: [attemptOf(status: AttemptStatus.success, receiver: 'Nguyễn Văn An')]);
        repo.details[id] = done;
        return done;
      };
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), '  Nguyễn Văn An ');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(repo.uploads, hasLength(1));
      expect(repo.uploads.single.path, camera.next!.path);
      final sent = repo.completions.single;
      expect(sent.attemptId, 'att-1');
      expect(sent.request.receiverName, 'Nguyễn Văn An');
      expect(sent.request.proofImageUrl, 'https://files.example/delivery-proofs/1.jpg');
      expect(sent.request.items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-npk', 100), ('a-t1', 60), ('a-t2', 40)]);
      expect(find.text('Đã giao xong phiếu.'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Đã hoàn tất giao hàng cho phiếu này.'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Đã hoàn tất giao hàng cho phiếu này.'), findsOneWidget, reason: 'back on the slip, which now shows it delivered');
    });

    testWidgets('a failed upload says so, keeps the form, and the retry uploads again', (tester) async {
      repo.uploadError = const AppException(kind: AppErrorKind.server, message: 'Kho ảnh tạm gián đoạn, vui lòng thử lại sau.', statusCode: 503);
      repo.onComplete = (id, attemptId, request) async => detailOf(status: DeliveryStatus.delivered);
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(find.text('Kho ảnh tạm gián đoạn, vui lòng thử lại sau.'), findsOneWidget);
      expect(repo.completions, isEmpty, reason: 'nothing is sent without the photo');
      expect(find.text('Giao thành công toàn bộ'), findsOneWidget, reason: 'still on the form');
      expect(find.widgetWithText(TextField, 'An'), findsOneWidget, reason: 'what was typed is kept');

      repo.uploadError = null;
      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(repo.uploads, hasLength(2));
      expect(repo.completions, hasLength(1));
    });

    testWidgets('after a failure to complete, the retry reuses the photo that was already uploaded', (tester) async {
      var attempts = 0;
      repo.onComplete = (id, attemptId, request) async {
        attempts++;
        if (attempts == 1) {
          throw const AppException(kind: AppErrorKind.offline, message: 'Không có kết nối mạng.');
        }
        return detailOf(status: DeliveryStatus.delivered);
      };
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();
      expect(find.text('Không có kết nối mạng.'), findsOneWidget);

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(repo.uploads, hasLength(1), reason: 'uploads are limited per minute: the same photo is not sent twice');
      expect(repo.completions, hasLength(2));
      expect(repo.completions.last.request.proofImageUrl, repo.completions.first.request.proofImageUrl);
    });

    testWidgets('a retaken photo is uploaded afresh', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        throw const AppException(kind: AppErrorKind.offline, message: 'Không có kết nối mạng.');
      };
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      camera.next = fakePhoto('proof-2');
      await tester.tap(find.byTooltip('Chụp lại'));
      await tester.pumpAndSettle();
      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(repo.uploads.map((p) => p.path.endsWith('proof-1.jpg') || p.path.endsWith('proof-2.jpg')), [true, true]);
      expect(repo.uploads, hasLength(2));
    });

    testWidgets('removing the photo asks for one again', (tester) async {
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(enabled(tester, submit('Xác nhận đã giao')), isTrue);

      await tester.tap(find.byTooltip('Bỏ ảnh'));
      await tester.pumpAndSettle();

      expect(enabled(tester, submit('Xác nhận đã giao')), isFalse);
      expect(find.text('Chụp ảnh bằng chứng giao hàng.'), findsOneWidget);
    });

    testWidgets('the camera backing out changes nothing', (tester) async {
      camera.next = null;
      await openForm(tester, AttemptOutcome.full);

      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      expect(camera.takes, 1);
      expect(find.text('Chụp ảnh'), findsWidgets);
    });

    testWidgets('a photo that cannot be used says why', (tester) async {
      camera.takeError = const PhotoException('Chỉ nhận ảnh JPEG, PNG hoặc WebP.');
      await openForm(tester, AttemptOutcome.full);

      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      expect(find.text('Chỉ nhận ảnh JPEG, PNG hoặc WebP.'), findsOneWidget);
    });

    testWidgets('a photo taken just before Android closed the app comes back', (tester) async {
      camera.lost = fakePhoto('lost-1');
      await openForm(tester, AttemptOutcome.full);

      expect(find.text('Đã khôi phục ảnh vừa chụp trước đó.'), findsOneWidget);
      expect(find.byTooltip('Bỏ ảnh'), findsOneWidget, reason: 'the photo box shows a picture');
    });

    testWidgets('a trip that was cancelled meanwhile is read again and the form says the attempt is over', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        // The store cancelled the attempt: the slip no longer has a running one.
        repo.details[id] = detailOf(status: DeliveryStatus.cancelled, cancelReason: 'Cửa hàng hủy', attempts: [attemptOf(status: AttemptStatus.cancelled)]);
        throw const AppException(kind: AppErrorKind.businessRule, message: 'Lần giao này đã bị hủy.', statusCode: 422);
      };
      await openForm(tester, AttemptOutcome.full);
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      expect(find.textContaining('không còn chạy nữa'), findsOneWidget);
      await tester.tap(find.text('Quay lại phiếu giao'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Phiếu đã bị hủy — lý do: Cửa hàng hủy.'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Phiếu đã bị hủy — lý do: Cửa hàng hủy.'), findsOneWidget);
    });
  });

  group('part delivered', () {
    testWidgets('starts at zero and cannot go above what is carried, or below nothing', (tester) async {
      await openForm(tester, AttemptOutcome.partial);

      expect(find.text('Mang theo: 2 Bao 50kg'), findsOneWidget);
      expect(find.text('Mang theo: 5 Thùng'), findsOneWidget);
      expect(find.text('Nhập số lượng đã giao.'), findsOneWidget);

      final minus = find.byKey(const ValueKey('minus-l-npk'));
      final plus = find.byKey(const ValueKey('plus-l-npk'));
      expect(tester.widget<IconButton>(minus).onPressed, isNull, reason: 'cannot go below zero');
      await tester.tap(plus);
      await tester.pump();
      await tester.tap(plus);
      await tester.pump();
      expect(tester.widget<IconButton>(plus).onPressed, isNull, reason: 'both bags are delivered: no more to add');
      await tester.tap(minus);
      await tester.pump();
      expect(tester.widget<IconButton>(plus).onPressed, isNotNull);
    });

    testWidgets('needs the receiver, the photo and the reason for the rest', (tester) async {
      await openForm(tester, AttemptOutcome.partial);

      await tester.tap(find.byKey(const ValueKey('plus-l-npk')));
      await tester.pump();
      expect(find.text('Nhập tên người nhận.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.pump();
      expect(find.text('Chụp ảnh bằng chứng giao hàng.'), findsOneWidget);

      await tester.ensureVisible(find.text('Chụp ảnh'));
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(find.text('Chọn lý do cho phần chưa giao.'), findsOneWidget);

      await pickReason(tester, 'Khách vắng nhà');
      expect(enabled(tester, submit('Xác nhận đã giao')), isTrue);
    });

    testWidgets('sends the packs converted to base units, spread over the lots, with the reason', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        final partly = detailOf(status: DeliveryStatus.partiallyDelivered, attempts: [attemptOf(status: AttemptStatus.partialSuccess, receiver: 'An')]);
        repo.details[id] = partly;
        return partly;
      };
      await openForm(tester, AttemptOutcome.partial);
      await tester.tap(find.byKey(const ValueKey('plus-l-npk')));
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const ValueKey('plus-l-pest')));
        await tester.pump(); // one tap per frame, like a finger
      }
      await tester.enterText(find.widgetWithText(TextField, 'Tên người nhận *'), 'An');
      await tester.ensureVisible(find.text('Chụp ảnh'));
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      await pickReason(tester, 'Thời tiết xấu');

      await tester.tap(submit('Xác nhận đã giao'));
      await tester.pumpAndSettle();

      final request = repo.completions.single.request;
      expect(request.items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-npk', 50), ('a-t1', 60), ('a-t2', 20)]);
      expect(request.failureReasonCode, 'WEATHER');
      expect(find.text('Đã ghi nhận giao một phần. Cửa hàng sẽ xuất phát lại phần còn lại.'), findsOneWidget);
      expect(find.text('Chờ cửa hàng bấm Xuất phát. Sau đó bạn mới bắt đầu giao được.'), findsOneWidget);
    });

    testWidgets('counting every pack is refused and offers to switch to a full delivery', (tester) async {
      await openForm(tester, AttemptOutcome.partial);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byKey(const ValueKey('plus-l-npk')));
        await tester.pump();
      }
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('plus-l-pest')));
        await tester.pump();
      }

      expect(find.text('Đã giao đủ thì chọn Giao hết.'), findsOneWidget);
      expect(find.byKey(const Key('switch-to-full')), findsOneWidget);
      expect(enabled(tester, submit('Xác nhận đã giao')), isFalse, reason: 'a full delivery is not sent as a part');

      // One pack fewer is a real part again: the form goes on to ask for the receiver.
      await tester.tap(find.byKey(const ValueKey('minus-l-pest')));
      await tester.pump();
      expect(find.text('Đã giao đủ thì chọn Giao hết.'), findsNothing);
      expect(find.byKey(const Key('switch-to-full')), findsNothing);
      expect(find.text('Nhập tên người nhận.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('plus-l-pest')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('switch-to-full')));
      await tester.pumpAndSettle();

      expect(find.text('Giao thành công toàn bộ'), findsOneWidget, reason: 'now on the full delivery form');
      expect(find.text('LÝ DO PHẦN CHƯA GIAO *'), findsNothing);
      expect(repo.completions, isEmpty);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Đang giao (lần 1).'), findsOneWidget, reason: 'the switch replaced the form: back goes to the slip');
    });
  });

  group('nothing delivered', () {
    testWidgets('needs only the reason: no receiver, no photo, and it says nothing leaves the stock', (tester) async {
      await openForm(tester, AttemptOutcome.failed);

      expect(find.text('Tên người nhận *'), findsNothing);
      expect(find.text('Chụp ảnh'), findsNothing);
      expect(find.textContaining('Hàng đã bàn giao cần giữ để giao lại'), findsOneWidget);
      expect(find.text('Chọn lý do không giao được.'), findsOneWidget);
      expect(enabled(tester, submit('Ghi nhận không giao được')), isFalse);

      await pickReason(tester, 'Khách vắng nhà');
      expect(enabled(tester, submit('Ghi nhận không giao được')), isTrue);
    });

    testWidgets('sends no goods and no photo, and the slip goes back to waiting for the store', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        final retry = detailOf(status: DeliveryStatus.retryPending, attempts: [attemptOf(status: AttemptStatus.failed, failure: 'CUSTOMER_ABSENT')]);
        repo.details[id] = retry;
        return retry;
      };
      await openForm(tester, AttemptOutcome.failed);
      await pickReason(tester, 'Khách vắng nhà');
      await tester.enterText(find.widgetWithText(TextField, 'Ghi chú'), 'Gọi 3 lần không nghe máy');

      await tester.tap(submit('Ghi nhận không giao được'));
      await tester.pumpAndSettle();

      expect(repo.uploads, isEmpty, reason: 'a failed trip has no photo');
      final request = repo.completions.single.request;
      expect(request.items, isEmpty);
      expect(request.receiverName, isNull);
      expect(request.proofImageUrl, isNull);
      expect(request.failureReasonCode, 'CUSTOMER_ABSENT');
      expect(request.note, 'Gọi 3 lần không nghe máy');
      expect(find.text('Đã ghi nhận không giao được. Phiếu chờ cửa hàng xuất phát lại.'), findsOneWidget);
      expect(find.text('Chờ giao lại'), findsWidgets);
    });

    testWidgets('every reason is a tile, and a second tap on another one replaces the first', (tester) async {
      repo.onComplete = (id, attemptId, request) async => repo.details[id]!;
      await openForm(tester, AttemptOutcome.failed);

      for (final code in failureReasonLabels.keys) {
        expect(find.byKey(ValueKey('reason-$code')), findsOneWidget, reason: code);
      }
      await pickReason(tester, 'Khách vắng nhà');
      await pickReason(tester, 'Sự cố xe');
      expect(tester.getSemantics(find.byKey(const ValueKey('reason-VEHICLE_ISSUE'))), isSemantics(isSelected: true));
      expect(tester.getSemantics(find.byKey(const ValueKey('reason-CUSTOMER_ABSENT'))), isSemantics(isSelected: false));

      await tester.tap(submit('Ghi nhận không giao được'));
      await tester.pumpAndSettle();
      expect(repo.completions.single.request.failureReasonCode, 'VEHICLE_ISSUE');
    });

    testWidgets('the form names the trip and the attempt it ends', (tester) async {
      await openForm(tester, AttemptOutcome.full);

      expect(find.textContaining('· lần 1'), findsOneWidget);
    });

    testWidgets('a refusal by the server stays on the form with its message', (tester) async {
      repo.onComplete = (id, attemptId, request) async {
        throw const AppException(kind: AppErrorKind.validation, message: 'Thông tin chưa hợp lệ.', statusCode: 400);
      };
      await openForm(tester, AttemptOutcome.failed);
      await pickReason(tester, 'Khách vắng nhà');

      await tester.tap(submit('Ghi nhận không giao được'));
      await tester.pumpAndSettle();

      expect(find.text('Thông tin chưa hợp lệ.'), findsOneWidget);
      expect(find.text('Không giao được'), findsWidgets);
      expect(enabled(tester, submit('Ghi nhận không giao được')), isTrue, reason: 'the button is back, not stuck on a spinner');
    });
  });

  group('reporting an incident', () {
    Future<void> openIncident(WidgetTester tester) async {
      await pump(tester);
      await tester.tap(find.text('Báo sự cố'));
      await tester.pumpAndSettle();
    }

    testWidgets('needs a type and a description before it can be sent', (tester) async {
      await openIncident(tester);

      expect(find.text('Chọn loại sự cố.'), findsOneWidget);
      expect(enabled(tester, submit('Gửi báo cáo sự cố')), isFalse);

      await choose(tester, 'Loại sự cố *', 'Hàng hư hỏng');
      expect(find.text('Mô tả sự cố.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Mô tả chi tiết *'), 'Rách 1 bao trên đường');
      await tester.pump();
      expect(enabled(tester, submit('Gửi báo cáo sự cố')), isTrue);
    });

    testWidgets('sends the type, the description and the running attempt, then returns with a message', (tester) async {
      await openIncident(tester);
      await choose(tester, 'Loại sự cố *', 'Hàng hư hỏng');
      await tester.enterText(find.widgetWithText(TextField, 'Mô tả chi tiết *'), ' Rách 1 bao trên đường ');
      await tester.pump();

      await tester.tap(submit('Gửi báo cáo sự cố'));
      await tester.pumpAndSettle();

      final sent = repo.incidentReports.single;
      expect(sent.id, 'd-1');
      expect(sent.request.incidentType, 'DAMAGED');
      expect(sent.request.description, 'Rách 1 bao trên đường');
      expect(sent.request.deliveryAttemptId, 'att-1');
      expect(sent.request.allocationId, isNull);
      expect(repo.uploads, isEmpty);
      expect(find.text('Đã gửi báo cáo sự cố cho cửa hàng.'), findsOneWidget);
      expect(find.text('Đang giao (lần 1).'), findsOneWidget, reason: 'back on the slip');
      expect(repo.calls.where((c) => c['incidents'] == 'd-1'), hasLength(2), reason: 'the incidents are read again to show the new one');
    });

    testWidgets('names the lot and the quantity, and refuses more than the lot carries', (tester) async {
      await openIncident(tester);
      await choose(tester, 'Loại sự cố *', 'Hàng hư hỏng');
      await tester.enterText(find.widgetWithText(TextField, 'Mô tả chi tiết *'), 'Rách');
      await tester.pump();
      await tester.ensureVisible(find.text('Lô bị ảnh hưởng (nếu có)'));
      await choose(tester, 'Lô bị ảnh hưởng (nếu có)', 'Thuốc sâu · lô T2');

      await tester.enterText(find.widgetWithText(TextField, 'Số lượng bị ảnh hưởng (đơn vị nhỏ nhất) *'), '41');
      await tester.pump();
      expect(find.text('Số lượng phải lớn hơn 0 và không vượt quá 40 của lô.'), findsOneWidget);
      expect(enabled(tester, submit('Gửi báo cáo sự cố')), isFalse);

      await tester.enterText(find.widgetWithText(TextField, 'Số lượng bị ảnh hưởng (đơn vị nhỏ nhất) *'), '20');
      await tester.pump();
      await tester.tap(submit('Gửi báo cáo sự cố'));
      await tester.pumpAndSettle();

      final request = repo.incidentReports.single.request;
      expect(request.allocationId, 'a-t2');
      expect(request.affectedBaseQuantity, 20);
    });

    testWidgets('uploads the scene photo first and sends its address', (tester) async {
      await openIncident(tester);
      await choose(tester, 'Loại sự cố *', 'Khách từ chối nhận');
      await tester.enterText(find.widgetWithText(TextField, 'Mô tả chi tiết *'), 'Khách không nhận hàng');
      await tester.pump();
      await tester.ensureVisible(find.text('Chụp ảnh'));
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();

      await tester.tap(submit('Gửi báo cáo sự cố'));
      await tester.pumpAndSettle();

      expect(repo.uploads, hasLength(1));
      expect(repo.incidentReports.single.request.evidenceImageUrl, 'https://files.example/delivery-proofs/1.jpg');
    });

    testWidgets('a failure to send stays on the form with the message', (tester) async {
      repo.reportError = const AppException(kind: AppErrorKind.offline, message: 'Không có kết nối mạng.');
      await openIncident(tester);
      await choose(tester, 'Loại sự cố *', 'Sự cố xe');
      await tester.enterText(find.widgetWithText(TextField, 'Mô tả chi tiết *'), 'Xe thủng lốp');
      await tester.pump();

      await tester.tap(submit('Gửi báo cáo sự cố'));
      await tester.pumpAndSettle();

      expect(find.text('Không có kết nối mạng.'), findsOneWidget);
      expect(find.text('Báo cáo sự cố'), findsOneWidget);
      expect(enabled(tester, submit('Gửi báo cáo sự cố')), isTrue);
    });
  });
}
