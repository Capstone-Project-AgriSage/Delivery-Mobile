import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:delivery_mobile/features/deliveries/providers/delivery_detail_providers.dart';
import 'package:delivery_mobile/features/return_pickups/data/return_pickup_models.dart';
import 'package:delivery_mobile/features/return_pickups/data/return_pickup_repository.dart';
import 'package:delivery_mobile/features/return_pickups/screens/return_pickup_screen.dart';
import 'package:delivery_mobile/features/return_pickups/widgets/return_pickups_card.dart';
import 'package:delivery_mobile/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/delivery_fixtures.dart';
import '../../support/photo_fakes.dart';
import '../../support/return_pickup_fakes.dart';

// Return pickup by delivery staff (FLOW_4 §6a): the driver sees the returned goods to collect, calls the customer,
// confirms with a photo or says why the goods could not be collected.
void main() {
  late FakeReturnPickupRepository pickups;
  late FakeDeliveryRepository deliveries;
  late FakeProofPhotoService camera;
  late List<Uri> opened;

  setUp(() {
    pickups = FakeReturnPickupRepository({'p-1': pickupJson()});
    deliveries = FakeDeliveryRepository();
    camera = FakeProofPhotoService();
    opened = [];
  });

  Future<GoRouter> pump(WidgetTester tester, {String start = '/return-pickups/p-1'}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Scaffold(body: ReturnPickupsCard())),
        GoRoute(path: AppRoutes.deliveries, builder: (_, __) => const Scaffold(body: Text('LIST'))),
        GoRoute(path: AppRoutes.returnPickup, builder: (_, state) => ReturnPickupScreen(pickupId: state.pathParameters['id']!)),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          returnPickupRepositoryProvider.overrideWithValue(pickups),
          deliveryRepositoryProvider.overrideWithValue(deliveries),
          proofPhotoServiceProvider.overrideWithValue(camera),
          urlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  test('a pickup line shows whole packages, or the base quantity when it is not a whole package', () {
    const whole = ReturnPickupItem(productName: 'Urê', sku: 'URE', packagingName: 'Bao 50kg', returnedBaseQuantity: 100, conversionToBase: 50);
    const part = ReturnPickupItem(productName: 'Urê', sku: 'URE', packagingName: 'Bao 50kg', returnedBaseQuantity: 75, conversionToBase: 50);
    expect(whole.quantityText, '2 Bao 50kg');
    expect(part.quantityText, '75 (đơn vị lẻ)');
    final detail = ReturnPickupDetail.fromJson(pickupJson());
    expect(detail.isOpen, isTrue);
    expect(detail.summary.fullAddress, 'Ấp Thới Thuận, Xã Thới Lai, Cần Thơ');
    expect(ReturnPickupDetail.fromJson(pickupJson(status: 'CANCELLED')).isOpen, isFalse);
  });

  testWidgets('the card lists the pickups still to do and opens one', (tester) async {
    pickups.pickups['p-2'] = pickupJson(id: 'p-2', status: 'PICKED_UP');
    await pump(tester, start: '/');
    expect(find.text('Hàng trả cần lấy (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('return_pickup_p-1')));
    await tester.pumpAndSettle();
    expect(find.byType(ReturnPickupScreen), findsOneWidget);
    expect(find.text('Filia 525SE'), findsOneWidget);
  });

  testWidgets('the card is hidden when there is nothing to collect', (tester) async {
    pickups.pickups.clear();
    await pump(tester, start: '/');
    expect(find.byKey(const Key('return_pickups_card')), findsNothing);
  });

  testWidgets('the driver calls the customer and confirms the pickup with a photo', (tester) async {
    await pump(tester);
    expect(find.text('2 Chai 100ml'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pickup_call')));
    expect(opened.single.toString(), 'tel:0918234567');

    // No photo, no confirmation.
    expect(tester.widget<FilledButton>(find.byKey(const Key('pickup_done'))).onPressed, isNull);
    await tester.tap(find.text('Chụp ảnh'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pickup_done')));
    await tester.pumpAndSettle();

    expect(deliveries.uploads, hasLength(1));
    expect(pickups.pickedUpCalls, [('p-1', 'https://files.example/delivery-proofs/1.jpg')]);
    expect(find.text('LIST'), findsOneWidget);
  });

  testWidgets('the last button stays above the system navigation bar', (tester) async {
    const navBar = 48.0;
    tester.view.padding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
    tester.view.viewPadding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
    addTearDown(tester.view.reset);
    await pump(tester);
    tester.view.physicalSize = const Size(400, 480) * tester.view.devicePixelRatio; // shorter than the page
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
    await tester.pumpAndSettle();

    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getRect(find.byKey(const Key('pickup_fail'))).bottom, lessThanOrEqualTo(screen - navBar));
  });

  testWidgets('the driver reports why the goods could not be collected', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('pickup_fail')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('pickup_fail_send'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('pickup_fail_reason')), 'Khách vắng nhà');
    await tester.pump();
    await tester.tap(find.byKey(const Key('pickup_fail_send')));
    await tester.pumpAndSettle();
    expect(pickups.failCalls, [('p-1', 'Khách vắng nhà')]);
    expect(pickups.pickedUpCalls, isEmpty);
  });

  testWidgets('a pickup the store cancelled shows no actions', (tester) async {
    pickups.pickups['p-1'] = pickupJson(status: 'CANCELLED');
    await pump(tester);
    expect(find.text('Cửa hàng đã hủy việc lấy hàng này.'), findsOneWidget);
    expect(find.byKey(const Key('pickup_done')), findsNothing);
    expect(find.byKey(const Key('pickup_fail')), findsNothing);
  });
}
