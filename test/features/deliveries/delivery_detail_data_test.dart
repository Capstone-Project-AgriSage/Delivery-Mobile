import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_labels.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_rules.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import '../../support/delivery_detail_fixtures.dart';

void main() {
  group('Delivery', () {
    final delivery = Delivery.fromJson(deliveryDetailJson());

    test('reads the header, the driver and the address with its coordinates', () {
      expect(delivery.deliveryNumber, 'DL-20261008-0001');
      expect(delivery.status, DeliveryStatus.outForDelivery);
      expect(delivery.assignedTo?.fullName, 'Lê Văn Tài');
      expect(delivery.note, 'Giao buổi sáng');
      expect(delivery.address.recipientPhone, '0912345678');
      expect(delivery.address.fullAddress, 'Ấp 2, Thới Lai, Cần Thơ', reason: 'the ward is missing and is skipped');
      expect(delivery.address.hasCoordinates, isTrue);
      expect(delivery.address.latitude, closeTo(10.0452, 1e-9));
    });

    test('reads a line with its lots, and converts what is left into bags', () {
      final line = delivery.items.single;

      expect(line.productName, 'Phân NPK 16-16-8');
      expect(line.plannedQuantity, 3);
      expect(line.conversionToBase, 50, reason: '150 base units in 3 bags');
      expect(line.remainingBaseQuantity, 100);
      expect(line.remainingQuantity, 2, reason: '100 base units are 2 bags');
      expect(line.allocations.single.lotNumber, 'L01');
      expect(line.allocations.single.expiryDate, DateTime.utc(2027, 1, 31));
    });

    test('a lot the store swapped out is history, not a lot to carry', () {
      final line = detailOf().items.single;

      expect(line.allocations, hasLength(2));
      expect(line.activeAllocations.map((a) => a.lotNumber), ['L01']);
      expect(line.allocations.last.isReleased, isTrue);
      expect(line.allocations.last.openBaseQuantity, 0);
    });

    test('a line with no planned quantity does not divide by zero', () {
      const line = DeliveryLine(
        id: 'l',
        orderItemId: 'oi',
        productName: 'X',
        packagingName: 'Gói',
        plannedQuantity: 0,
        plannedBaseQuantity: 0,
        deliveredBaseQuantity: 0,
        remainingBaseQuantity: 7,
        status: 'PENDING',
        allocations: [],
      );

      expect(line.conversionToBase, 1);
      expect(line.remainingQuantity, 7);
    });

    test('reads the attempts and finds the one that is running', () {
      expect(delivery.attempts, hasLength(2));
      final first = delivery.attempts.first;
      expect(first.status, AttemptStatus.partialSuccess);
      expect(first.receiverName, 'Nguyễn Văn An');
      expect(first.proofImageUrl, 'https://files.example/delivery-proofs/2026/10/a.jpg');
      expect(first.failureReasonCode, 'CUSTOMER_ABSENT');
      expect(first.items.single.failedBaseQuantity, 100);
      expect(delivery.activeAttempt?.attemptNumber, 2);
    });

    test('with no running attempt there is no active attempt', () {
      expect(detailOf(attempts: [attemptOf(status: AttemptStatus.failed)]).activeAttempt, isNull);
    });

    test('a delivery with nothing but the required fields still reads', () {
      final bare = Delivery.fromJson({'id': 'd', 'deliveryNumber': 'DL', 'status': 'ASSIGNED'});

      expect(bare.items, isEmpty);
      expect(bare.attempts, isEmpty);
      expect(bare.address.fullAddress, '');
      expect(bare.assignedTo, isNull);
    });
  });

  group('DeliveryIncident', () {
    test('reads an incident and whether it is still open', () {
      final incident = DeliveryIncident.fromJson({
        'id': 'i-1',
        'incidentType': 'DAMAGED',
        'description': 'Rách 1 bao',
        'status': 'OPEN',
        'affectedBaseQuantity': 10,
        'reportedAt': '2026-10-08T04:00:00+00:00',
      });

      expect(incident.isOpen, isTrue);
      expect(incident.affectedBaseQuantity, 10);
      expect(incident.reportedAt, DateTime.utc(2026, 10, 8, 4));
      expect(incidentOf(status: IncidentStatus.resolved).isOpen, isFalse);
    });
  });

  group('labels', () {
    test('attempt statuses and failure reasons are in the driver\'s Vietnamese', () {
      expect(labelOf2(AttemptStatus.failed), 'Giao thất bại');
      expect(textLabelOf(failureReasonLabels, 'CUSTOMER_ABSENT'), 'Khách vắng nhà');
      expect(textLabelOf(resolutionLabels, 'RETURN_TO_STORE'), 'Mang về kho');
    });

    test('an unknown code shows as itself and a missing one as a dash', () {
      expect(textLabelOf(failureReasonLabels, 'NEW_REASON'), 'NEW_REASON');
      expect(textLabelOf(failureReasonLabels, null), '—');
    });
  });

  group('actionFor', () {
    DeliveryAction of(String status, {List<DeliveryAttempt> attempts = const []}) =>
        actionFor(detailOf(status: status, attempts: attempts));

    test('a trip the store sent out can be started', () {
      expect(of(DeliveryStatus.outForDelivery), DeliveryAction.start);
    });

    test('a trip that came back (a failed or partial attempt) can be started again once the store sent it out', () {
      expect(of(DeliveryStatus.outForDelivery, attempts: [attemptOf(status: AttemptStatus.failed)]), DeliveryAction.start);
    });

    test('assigned, to be redelivered and partly delivered trips wait for the store', () {
      for (final status in [DeliveryStatus.assigned, DeliveryStatus.retryPending, DeliveryStatus.partiallyDelivered]) {
        expect(of(status), DeliveryAction.waitForStore, reason: status);
      }
    });

    test('a running attempt means the driver finishes it', () {
      expect(of(DeliveryStatus.outForDelivery, attempts: [attemptOf(status: AttemptStatus.inProgress)]), DeliveryAction.finish);
    });

    test('a running attempt wins over whatever the status says', () {
      expect(of(DeliveryStatus.assigned, attempts: [attemptOf(status: AttemptStatus.inProgress)]), DeliveryAction.finish);
    });

    test('a finished, cancelled or draft delivery has nothing to do', () {
      for (final status in [DeliveryStatus.delivered, DeliveryStatus.cancelled, DeliveryStatus.draft, 'SOMETHING_NEW']) {
        expect(of(status), DeliveryAction.none, reason: status);
      }
    });
  });

  group('telUri', () {
    test('keeps digits and a leading plus, drops spaces and dots', () {
      expect(telUri('0912 345.678').toString(), 'tel:0912345678');
      expect(telUri('+84 912 345 678').toString(), 'tel:+84912345678');
    });

    test('is null with no number', () {
      expect(telUri(null), isNull);
      expect(telUri('  '), isNull);
      expect(telUri('không có'), isNull);
    });
  });

  group('mapsUri', () {
    test('opens exactly on the saved coordinates', () {
      final uri = mapsUri(const DeliveryAddress(latitude: 10.0452, longitude: 105.7469, addressLine: 'Ấp 2'))!;

      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/search/');
      expect(uri.queryParameters, {'api': '1', 'query': '10.0452,105.7469'});
    });

    test('otherwise searches the written address', () {
      final uri = mapsUri(const DeliveryAddress(addressLine: 'Ấp 2', district: 'Thới Lai', province: 'Cần Thơ'))!;

      expect(uri.queryParameters['query'], 'Ấp 2, Thới Lai, Cần Thơ');
    });

    test('is null when the delivery has neither', () {
      expect(mapsUri(const DeliveryAddress()), isNull);
    });
  });

  group('DeliveryRepository', () {
    late DioAdapter adapter;
    late DeliveryRepository repo;

    setUp(() {
      final dio = Dio(BaseOptions(baseUrl: 'http://test'));
      adapter = DioAdapter(dio: dio);
      dio.httpClientAdapter = adapter;
      repo = DeliveryRepository(dio);
    });

    test('detail reads the full delivery', () async {
      adapter.onGet('/api/deliveries/d-1', (server) => server.reply(200, deliveryDetailJson()));

      final delivery = await repo.detail('d-1');

      expect(delivery.items, hasLength(1));
      expect(delivery.attempts, hasLength(2));
    });

    test('incidents reads the list', () async {
      adapter.onGet(
        '/api/deliveries/d-1/incidents',
        (server) => server.reply(200, [
          {'id': 'i-1', 'incidentType': 'DAMAGED', 'description': 'Rách 1 bao', 'status': 'OPEN'},
        ]),
      );

      final incidents = await repo.incidents('d-1');

      expect(incidents.single.description, 'Rách 1 bao');
    });

    test('startAttempt posts an empty body, which means "carry everything"', () async {
      adapter.onPost(
        '/api/deliveries/d-1/attempts',
        (server) => server.reply(201, {'id': 'att-3', 'attemptNumber': 3, 'status': 'IN_PROGRESS', 'items': []}),
        data: <String, dynamic>{},
      );

      final attempt = await repo.startAttempt('d-1');

      expect(attempt.attemptNumber, 3);
      expect(attempt.isInProgress, isTrue);
    });
  });
}

String labelOf2(String attemptStatus) => attemptStatusLabels[attemptStatus]!.label;
