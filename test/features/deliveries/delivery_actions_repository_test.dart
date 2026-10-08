import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart' as mock;

import '../../support/delivery_detail_fixtures.dart';

/// Records the request and answers with a fixed body, so a multipart upload can be inspected.
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.status, this.body);

  final int status;
  final Map<String, dynamic> body;
  RequestOptions? seen;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen = options;
    // Read the body to the end, as a real adapter does: that is what closes the photo file again.
    await requestStream?.drain<void>();
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('completing an attempt and reporting an incident', () {
    late mock.DioAdapter adapter;
    late DeliveryRepository repo;

    setUp(() {
      final dio = Dio(BaseOptions(baseUrl: 'http://test'));
      adapter = mock.DioAdapter(dio: dio);
      dio.httpClientAdapter = adapter;
      repo = DeliveryRepository(dio);
    });

    test('completeAttempt posts the items, the receiver, the photo address and the reason, and reads the new slip', () async {
      adapter.onPost(
        '/api/deliveries/d-1/attempts/att-1/complete',
        (server) => server.reply(200, {...deliveryDetailJson(), 'status': 'DELIVERED'}),
        data: {
          'items': [
            {'allocationId': 'a-1', 'deliveredBaseQuantity': 100},
          ],
          'receiverName': 'Nguyễn Văn An',
          'proofImageUrl': 'https://files.example/delivery-proofs/1.jpg',
          'failureReasonCode': null,
          'note': null,
        },
      );

      final updated = await repo.completeAttempt(
        'd-1',
        'att-1',
        const CompleteAttemptRequest(
          items: [DeliveredItem(allocationId: 'a-1', deliveredBaseQuantity: 100)],
          receiverName: 'Nguyễn Văn An',
          proofImageUrl: 'https://files.example/delivery-proofs/1.jpg',
        ),
      );

      expect(updated.status, DeliveryStatus.delivered);
    });

    test('a failed trip is posted with an empty item list and its reason', () async {
      adapter.onPost(
        '/api/deliveries/d-1/attempts/att-1/complete',
        (server) => server.reply(200, {...deliveryDetailJson(), 'status': 'RETRY_PENDING'}),
        data: {
          'items': <Object>[],
          'receiverName': null,
          'proofImageUrl': null,
          'failureReasonCode': 'CUSTOMER_ABSENT',
          'note': 'Gọi 3 lần',
        },
      );

      final updated = await repo.completeAttempt(
        'd-1',
        'att-1',
        const CompleteAttemptRequest(items: [], failureReasonCode: 'CUSTOMER_ABSENT', note: 'Gọi 3 lần'),
      );

      expect(updated.status, DeliveryStatus.retryPending);
    });

    test('a refusal of the server arrives as an exception with its Vietnamese message', () async {
      adapter.onPost(
        '/api/deliveries/d-1/attempts/att-1/complete',
        (server) => server.reply(422, {
          'title': 'Unprocessable Entity',
          'status': 422,
          'detail': 'Delivered quantity exceeds the attempted quantity.',
        }),
        data: mock.Matchers.any,
      );

      await expectLater(
        repo.completeAttempt('d-1', 'att-1', const CompleteAttemptRequest(items: [])),
        throwsA(isA<AppException>().having((e) => e.kind, 'kind', AppErrorKind.businessRule)),
      );
    });

    test('reportIncident posts only what the driver filled in', () async {
      adapter.onPost(
        '/api/deliveries/d-1/incidents',
        (server) => server.reply(201, {'id': 'i-1', 'incidentType': 'DAMAGED', 'description': 'Rách 1 bao', 'status': 'OPEN'}),
        data: {
          'incidentType': 'DAMAGED',
          'description': 'Rách 1 bao',
          'deliveryAttemptId': 'att-1',
          'allocationId': 'a-1',
          'affectedBaseQuantity': 50,
        },
      );

      final incident = await repo.reportIncident(
        'd-1',
        const CreateIncidentRequest(
          incidentType: 'DAMAGED',
          description: 'Rách 1 bao',
          deliveryAttemptId: 'att-1',
          allocationId: 'a-1',
          affectedBaseQuantity: 50,
        ),
      );

      expect(incident.isOpen, isTrue);
      expect(incident.description, 'Rách 1 bao');
    });
  });

  group('uploadProofPhoto', () {
    late Directory dir;
    late File file;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('proof-test');
      file = File('${dir.path}/photo.jpg');
      await file.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6, 7, 8]);
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    PickedPhoto picked() => PickedPhoto(path: file.path, sizeBytes: 12, type: ImageType.jpeg);

    DeliveryRepository repoWith(HttpClientAdapter adapter) {
      final dio = Dio(BaseOptions(baseUrl: 'http://test'));
      dio.httpClientAdapter = adapter;
      return DeliveryRepository(dio);
    }

    test('sends a multipart form with one field "file" and returns the address the server gives', () async {
      final adapter = _RecordingAdapter(201, {
        'url': 'https://files.example/delivery-proofs/2026/10/abc.jpg',
        'storageKey': 'delivery-proofs/2026/10/abc.jpg',
        'sizeBytes': 12,
      });

      final url = await repoWith(adapter).uploadProofPhoto(picked());

      expect(url, 'https://files.example/delivery-proofs/2026/10/abc.jpg');
      expect(adapter.seen!.path, '/api/files/delivery-proofs');
      expect(adapter.seen!.method, 'POST');
      final form = adapter.seen!.data as FormData;
      expect(form.files, hasLength(1));
      expect(form.files.single.key, 'file');
      expect(form.files.single.value.filename, 'proof.jpg');
      expect(form.files.single.value.contentType.toString(), 'image/jpeg');
    });

    test('names a PNG and a WebP by what they are', () async {
      final adapter = _RecordingAdapter(201, {'url': 'https://files.example/a.png'});
      final repo = repoWith(adapter);

      await repo.uploadProofPhoto(PickedPhoto(path: file.path, sizeBytes: 12, type: ImageType.png));
      var form = adapter.seen!.data as FormData;
      expect((form.files.single.value.filename, form.files.single.value.contentType.toString()), ('proof.png', 'image/png'));

      await repo.uploadProofPhoto(PickedPhoto(path: file.path, sizeBytes: 12, type: ImageType.webp));
      form = adapter.seen!.data as FormData;
      expect((form.files.single.value.filename, form.files.single.value.contentType.toString()), ('proof.webp', 'image/webp'));
    });

    test('an answer without an address is an error, not an empty address', () async {
      final adapter = _RecordingAdapter(201, {'storageKey': 'x'});

      await expectLater(repoWith(adapter).uploadProofPhoto(picked()), throwsA(isA<AppException>()));
    });

    test('the storage being down arrives as a server error with a message', () async {
      final adapter = _RecordingAdapter(503, {'title': 'Service Unavailable', 'status': 503, 'detail': 'Storage unavailable.'});

      await expectLater(
        repoWith(adapter).uploadProofPhoto(picked()),
        throwsA(isA<AppException>().having((e) => e.kind, 'kind', AppErrorKind.server)),
      );
    });
  });
}
