import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/location_sample.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart' as mock;

// FLOW_2 §9a: POST /api/deliveries/{id}/attempts/{attemptId}/locations.
void main() {
  late mock.DioAdapter adapter;
  late DeliveryRepository repo;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://test'));
    adapter = mock.DioAdapter(dio: dio);
    dio.httpClientAdapter = adapter;
    repo = DeliveryRepository(dio);
  });

  final points = [
    LocationSample(latitude: 10.0452101, longitude: 105.7469201, accuracyMeters: 12.5, recordedAt: DateTime.utc(2026, 11, 27, 3, 10, 20)),
    LocationSample(latitude: 10.05, longitude: 105.75, recordedAt: DateTime.utc(2026, 11, 27, 3, 10, 40)),
  ];

  test('sends the points of the running attempt in UTC', () async {
    adapter.onPost(
      '/api/deliveries/d-1/attempts/att-1/locations',
      (server) => server.reply(200, {'accepted': 2, 'ignored': 0}),
      data: {
        'points': [
          {'latitude': 10.0452101, 'longitude': 105.7469201, 'accuracyMeters': 12.5, 'recordedAt': '2026-11-27T03:10:20.000Z'},
          {'latitude': 10.05, 'longitude': 105.75, 'accuracyMeters': null, 'recordedAt': '2026-11-27T03:10:40.000Z'},
        ],
      },
    );

    await repo.sendLocations('d-1', 'att-1', points);
  });

  test('an attempt that has ended comes back as a 422 the tracker stops on', () async {
    adapter.onPost(
      '/api/deliveries/d-1/attempts/att-1/locations',
      (server) => server.reply(422, {'title': 'Business rule violated.', 'detail': 'Delivery attempt #1 is SUCCESS.'}),
      data: mock.Matchers.any,
    );

    final error = await repo.sendLocations('d-1', 'att-1', points).then<AppException?>((_) => null, onError: (Object e) => e as AppException);
    expect(error?.statusCode, 422);
  });
}
