import 'package:delivery_mobile/core/labels/status_label.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_labels.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import '../../support/delivery_fixtures.dart';

void main() {
  group('DeliveryListItem', () {
    test('reads every field of a list row', () {
      final item = DeliveryListItem.fromJson(deliveryListItemJson());

      expect(item.id, 'd-1');
      expect(item.deliveryNumber, 'DL-20261008-0001');
      expect(item.orderNumber, 'OD-20261008-0003');
      expect(item.status, DeliveryStatus.outForDelivery);
      expect(item.assignedTo?.fullName, 'Lê Văn Tài');
      expect(item.recipientName, 'Nguyễn Văn An');
      expect(item.province, 'Cần Thơ');
      expect(item.scheduledAt, DateTime.utc(2026, 10, 9, 1, 30));
      expect(item.completedAt, isNull);
      expect(item.itemCount, 2);
    });

    test('a row with only the required fields still reads', () {
      final item = DeliveryListItem.fromJson({'id': 'd-2', 'deliveryNumber': 'DL-2', 'status': 'ASSIGNED'});

      expect(item.assignedTo, isNull);
      expect(item.recipientName, isNull);
      expect(item.scheduledAt, isNull);
      expect(item.itemCount, 0);
    });

    test('delivered and cancelled are the closed statuses', () {
      expect(DeliveryStatus.isClosed(DeliveryStatus.delivered), isTrue);
      expect(DeliveryStatus.isClosed(DeliveryStatus.cancelled), isTrue);
      for (final open in [
        DeliveryStatus.draft,
        DeliveryStatus.assigned,
        DeliveryStatus.outForDelivery,
        DeliveryStatus.partiallyDelivered,
        DeliveryStatus.retryPending,
      ]) {
        expect(DeliveryStatus.isClosed(open), isFalse, reason: open);
      }
    });
  });

  group('labels', () {
    test('use the driver wording: ASSIGNED is "Chờ xuất phát"', () {
      expect(labelOf(deliveryStatusLabels, DeliveryStatus.assigned).label, 'Chờ xuất phát');
      expect(labelOf(deliveryStatusLabels, DeliveryStatus.outForDelivery).label, 'Đang giao');
      expect(labelOf(deliveryStatusLabels, DeliveryStatus.retryPending).label, 'Chờ giao lại');
      expect(labelOf(deliveryStatusLabels, DeliveryStatus.partiallyDelivered).label, 'Đã giao một phần');
      expect(labelOf(deliveryStatusLabels, DeliveryStatus.delivered).label, 'Đã giao');
    });

    test('a status the app does not know shows as its own code', () {
      expect(labelOf(deliveryStatusLabels, 'ON_THE_MOON').label, 'ON_THE_MOON');
    });
  });

  group('DeliveryRepository', () {
    late Dio dio;
    late DioAdapter adapter;
    late DeliveryRepository repo;

    setUp(() {
      dio = Dio(BaseOptions(baseUrl: 'http://test'));
      adapter = DioAdapter(dio: dio);
      dio.httpClientAdapter = adapter;
      repo = DeliveryRepository(dio);
    });

    Map<String, dynamic> page(List<Map<String, dynamic>> items, {int total = 1}) =>
        {'items': items, 'page': 1, 'pageSize': 20, 'totalCount': total};

    test('list sends one status, the search text and the paging', () async {
      adapter.onGet(
        '/api/deliveries',
        (server) => server.reply(200, page([deliveryListItemJson()])),
        queryParameters: {'status': 'OUT_FOR_DELIVERY', 'search': 'Tài', 'page': 2, 'pageSize': 20},
      );

      final result = await repo.list(status: DeliveryStatus.outForDelivery, search: ' Tài ', page: 2);

      expect(result.items.single.deliveryNumber, 'DL-20261008-0001');
      expect(result.totalCount, 1);
    });

    test('list leaves out a blank search and a missing status', () async {
      adapter.onGet(
        '/api/deliveries',
        (server) => server.reply(200, page([])),
        queryParameters: {'page': 1, 'pageSize': 20},
      );

      final result = await repo.list(search: '   ');

      expect(result.items, isEmpty);
    });

    test('list sends the appointment-day filter as yyyy-MM-dd', () async {
      adapter.onGet(
        '/api/deliveries',
        (server) => server.reply(200, page([deliveryListItemJson()])),
        queryParameters: {'fromDate': '2026-10-09', 'toDate': '2026-10-09', 'page': 1, 'pageSize': 100},
      );

      final result = await repo.list(fromDate: '2026-10-09', toDate: '2026-10-09', pageSize: 100);

      expect(result.items, hasLength(1));
    });

    test('count reads totalCount from a page of one row', () async {
      adapter.onGet(
        '/api/deliveries',
        (server) => server.reply(200, {'items': [deliveryListItemJson()], 'page': 1, 'pageSize': 1, 'totalCount': 7}),
        queryParameters: {'status': 'ASSIGNED', 'page': 1, 'pageSize': 1},
      );

      expect(await repo.count(status: DeliveryStatus.assigned), 7);
    });
  });
}
