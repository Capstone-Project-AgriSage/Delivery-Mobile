import '../../../core/labels/status_label.dart';
import 'delivery_detail_models.dart';
import 'delivery_models.dart';

// The driver's words for the delivery enums, from Management-Webs/src/utils/deliveryLabels.ts. They differ from the
// farmer's: for a driver ASSIGNED is "Chờ xuất phát" (the store has not sent the trip out yet).

const deliveryStatusLabels = <String, StatusLabel>{
  DeliveryStatus.draft: StatusLabel('Lưu nháp', LabelTone.neutral),
  DeliveryStatus.assigned: StatusLabel('Chờ xuất phát', LabelTone.pending),
  DeliveryStatus.outForDelivery: StatusLabel('Đang giao', LabelTone.progress),
  DeliveryStatus.partiallyDelivered: StatusLabel('Đã giao một phần', LabelTone.pending),
  DeliveryStatus.retryPending: StatusLabel('Chờ giao lại', LabelTone.danger),
  DeliveryStatus.delivered: StatusLabel('Đã giao', LabelTone.success),
  DeliveryStatus.cancelled: StatusLabel('Đã hủy', LabelTone.neutral),
};

const attemptStatusLabels = <String, StatusLabel>{
  AttemptStatus.inProgress: StatusLabel('Đang giao', LabelTone.progress),
  AttemptStatus.success: StatusLabel('Thành công', LabelTone.success),
  AttemptStatus.partialSuccess: StatusLabel('Giao một phần', LabelTone.pending),
  AttemptStatus.failed: StatusLabel('Giao thất bại', LabelTone.danger),
  AttemptStatus.cancelled: StatusLabel('Đã hủy', LabelTone.neutral),
};

const incidentStatusLabels = <String, StatusLabel>{
  IncidentStatus.open: StatusLabel('Chờ cửa hàng xử lý', LabelTone.pending),
  IncidentStatus.resolved: StatusLabel('Đã xử lý', LabelTone.success),
};

/// Why a trip failed, and the type of an incident (the server uses the same codes for both).
const failureReasonLabels = <String, String>{
  'CUSTOMER_ABSENT': 'Khách vắng nhà',
  'UNREACHABLE': 'Không liên lạc được',
  'CUSTOMER_REFUSED': 'Khách từ chối nhận',
  'DAMAGED': 'Hàng hư hỏng',
  'WEATHER': 'Thời tiết xấu',
  'VEHICLE_ISSUE': 'Sự cố xe',
  'ADDRESS_ISSUE': 'Sai / khó tìm địa chỉ',
  'OTHER': 'Lý do khác',
};

/// Every reason an attempt can end with, for showing past attempts: the driver's choices plus the refused exchange
/// (set by the "Không đổi hàng" form, never picked from the list).
const attemptReasonLabels = <String, String>{
  ...failureReasonLabels,
  'EXCHANGE_REFUSED': 'Không đổi hàng (hàng cũ không đạt)',
};

/// How the store settled an incident.
const resolutionLabels = <String, String>{
  'RETRY_DELIVERY': 'Giao lại',
  'REPLACE_GOODS': 'Đổi hàng',
  'RETURN_TO_STORE': 'Mang về kho',
  'WRITE_OFF': 'Hủy hàng',
  'CANCEL_REMAINDER': 'Hủy phần còn lại',
  'NO_ACTION': 'Không cần xử lý',
  'OTHER': 'Khác',
};

/// A code the app does not know shows as itself; nothing at all shows as a dash.
String textLabelOf(Map<String, String> labels, String? code) {
  if (code == null || code.isEmpty) return '—';
  return labels[code] ?? code;
}
