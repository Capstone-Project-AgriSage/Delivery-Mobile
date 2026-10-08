import '../../../core/labels/status_label.dart';
import 'delivery_models.dart';

// The driver's words for the delivery statuses, from Management-Webs/src/utils/deliveryLabels.ts. They differ from the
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
