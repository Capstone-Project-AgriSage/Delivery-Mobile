import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/paged.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/location_sample.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';

// Shapes follow DeliveryListItem in FLOW_2 §7.

DeliveryListItem delivery({
  String id = 'd-1',
  String number = 'DL-20261008-0001',
  String orderNumber = 'OD-20261008-0003',
  String status = DeliveryStatus.outForDelivery,
  String? recipient = 'Nguyễn Văn An',
  String? province = 'Cần Thơ',
  DateTime? scheduledAt,
  DateTime? completedAt,
  int itemCount = 2,
}) =>
    DeliveryListItem(
      id: id,
      deliveryNumber: number,
      orderId: 'o-$id',
      orderNumber: orderNumber,
      status: status,
      itemCount: itemCount,
      recipientName: recipient,
      province: province,
      scheduledAt: scheduledAt,
      completedAt: completedAt,
    );

Map<String, dynamic> deliveryListItemJson({String status = 'OUT_FOR_DELIVERY'}) => {
      'id': 'd-1',
      'deliveryNumber': 'DL-20261008-0001',
      'orderId': 'o-1',
      'orderNumber': 'OD-20261008-0003',
      'status': status,
      'assignedTo': {'userId': 'u-9', 'fullName': 'Lê Văn Tài'},
      'recipientName': 'Nguyễn Văn An',
      'province': 'Cần Thơ',
      'scheduledAt': '2026-10-09T01:30:00+00:00',
      'dispatchedAt': '2026-10-08T23:00:00+00:00',
      'completedAt': null,
      'itemCount': 2,
      'createdAt': '2026-10-08T10:00:00+00:00',
    };

/// A repository that answers from a table of deliveries per status and records every call.
class FakeDeliveryRepository implements DeliveryRepository {
  @override
  Future<String> createCodPayment(String id) async => 'https://example.test/pay';

  FakeDeliveryRepository([Map<String, List<DeliveryListItem>>? byStatus]) : byStatus = byStatus ?? {};

  /// The deliveries the "server" has for each status.
  final Map<String, List<DeliveryListItem>> byStatus;

  /// Set to make every call fail.
  Object? error;

  /// What the server would answer to a call that names no status (the appointment-day query of the overview).
  List<DeliveryListItem> everyStatus = const [];

  final calls = <Map<String, Object?>>[];

  /// The full deliveries the "server" has, by id (`GET /api/deliveries/{id}`); an id that is not here answers 404.
  final Map<String, Delivery> details = {};

  /// The incidents of each delivery. An id mapped to `null` makes that request fail.
  final Map<String, List<DeliveryIncident>?> incidentsById = {};

  /// What `POST /attempts` does besides being recorded (a test uses it to change `details`, or to fail).
  Future<void> Function(String id)? onStartAttempt;
  final startedAttempts = <String>[];

  /// Photos uploaded. Set [uploadError] to make the upload fail.
  final uploads = <PickedPhoto>[];
  Object? uploadError;

  /// Attempts completed, and what the "server" answers (by default the delivery as it is in [details]).
  final completions = <({String id, String attemptId, CompleteAttemptRequest request})>[];
  Future<Delivery> Function(String id, String attemptId, CompleteAttemptRequest request)? onComplete;

  /// Incidents reported. Set [reportError] to make the report fail.
  final incidentReports = <({String id, CreateIncidentRequest request})>[];
  Object? reportError;

  Iterable<Map<String, Object?>> callsFor(String status) => calls.where((c) => c['status'] == status);

  @override
  Future<Paged<DeliveryListItem>> list({
    String? status,
    String? search,
    String? fromDate,
    String? toDate,
    int page = 1,
    int pageSize = 20,
  }) async {
    calls.add({
      'status': status,
      'search': search,
      'fromDate': fromDate,
      'toDate': toDate,
      'page': page,
      'pageSize': pageSize,
    });
    if (error != null) throw error!;

    var all = status == null ? everyStatus : (byStatus[status] ?? const <DeliveryListItem>[]);
    final keyword = search?.trim().toLowerCase();
    if (keyword != null && keyword.isNotEmpty) {
      all = all
          .where((d) =>
              d.deliveryNumber.toLowerCase().contains(keyword) ||
              d.orderNumber.toLowerCase().contains(keyword) ||
              (d.recipientName ?? '').toLowerCase().contains(keyword))
          .toList();
    }
    final start = (page - 1) * pageSize;
    final items = start >= all.length ? <DeliveryListItem>[] : all.skip(start).take(pageSize).toList();
    return Paged(items: items, page: page, pageSize: pageSize, totalCount: all.length);
  }

  @override
  Future<Delivery> detail(String id) async {
    calls.add({'detail': id});
    if (error != null) throw error!;
    final found = details[id];
    if (found == null) {
      throw const AppException(kind: AppErrorKind.notFound, message: 'Không tìm thấy dữ liệu.', statusCode: 404);
    }
    return found;
  }

  @override
  Future<List<DeliveryIncident>> incidents(String id) async {
    calls.add({'incidents': id});
    final list = incidentsById[id];
    if (list == null && incidentsById.containsKey(id)) {
      throw const AppException(kind: AppErrorKind.server, message: 'Lỗi máy chủ.', statusCode: 500);
    }
    return list ?? const [];
  }

  @override
  Future<DeliveryAttempt> startAttempt(String id) async {
    calls.add({'startAttempt': id});
    startedAttempts.add(id);
    if (onStartAttempt != null) await onStartAttempt!(id);
    return const DeliveryAttempt(id: 'att-1', attemptNumber: 1, status: AttemptStatus.inProgress, items: []);
  }

  @override
  Future<Delivery> completeAttempt(String id, String attemptId, CompleteAttemptRequest request) async {
    calls.add({'complete': id});
    completions.add((id: id, attemptId: attemptId, request: request));
    if (onComplete != null) return onComplete!(id, attemptId, request);
    return details[id]!;
  }

  @override
  Future<DeliveryIncident> reportIncident(String id, CreateIncidentRequest request) async {
    calls.add({'report': id});
    incidentReports.add((id: id, request: request));
    if (reportError != null) throw reportError!;
    return DeliveryIncident(id: 'inc-new', incidentType: request.incidentType, description: request.description, status: IncidentStatus.open);
  }

  @override
  Future<String> uploadProofPhoto(PickedPhoto photo) async {
    calls.add({'upload': photo.path});
    uploads.add(photo);
    if (uploadError != null) throw uploadError!;
    return 'https://files.example/delivery-proofs/${uploads.length}.jpg';
  }

  /// Signatures uploaded for a cash refund (exchange at home), as PNG bytes.
  final signatures = <List<int>>[];

  @override
  Future<String> uploadSignature(List<int> pngBytes) async {
    calls.add({'uploadSignature': pngBytes.length});
    signatures.add(pngBytes);
    if (uploadError != null) throw uploadError!;
    return 'https://files.example/delivery-proofs/signature-${signatures.length}.png';
  }

  /// The route the "server" answers for an attempt id (`GET .../attempts/{attemptId}/locations`); none by default.
  final Map<String, List<LocationSample>> routes = {};

  @override
  Future<List<LocationSample>> route(String id, String attemptId) async {
    calls.add({'route': attemptId});
    return routes[attemptId] ?? const [];
  }

  /// Positions sent, one entry per call. Set [locationsError] to make the next sends fail.
  final sentLocations = <({String id, String attemptId, List<LocationSample> points})>[];
  Object? locationsError;

  @override
  Future<void> sendLocations(String id, String attemptId, List<LocationSample> points) async {
    calls.add({'locations': id});
    if (locationsError != null) throw locationsError!;
    sentLocations.add((id: id, attemptId: attemptId, points: points));
  }

  @override
  Future<int> count({required String status}) async => (await list(status: status, pageSize: 1)).totalCount;
}
