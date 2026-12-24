import 'delivery_detail_models.dart';

// The rules of finishing an attempt and reporting an incident (FE_GUIDE_FLOW_2 §D2 and §D3), kept free of any screen so
// they can be tested on their own. The server checks everything again; these rules make the form say what is missing
// before anything is sent.

/// One lot of a line that the running attempt carries.
class CarriedAllocation {
  const CarriedAllocation({
    required this.allocationId,
    required this.attemptedBaseQuantity,
    this.lotNumber,
    this.reportedBaseQuantity = 0,
  });

  final String allocationId;
  final String? lotNumber;
  final int attemptedBaseQuantity;

  /// Of [attemptedBaseQuantity], what an open incident reports as damaged: the server refuses to hand it over.
  final int reportedBaseQuantity;

  int get deliverableBaseQuantity => attemptedBaseQuantity - reportedBaseQuantity;
}

/// A product line of the delivery as the running attempt carries it, split over the lots in their listed order.
class CarriedLine {
  const CarriedLine({required this.line, required this.conversion, required this.allocations});

  final DeliveryLine line;

  /// Base units in one pack (bag, box), so the driver counts packs and the app counts base units.
  final int conversion;
  final List<CarriedAllocation> allocations;

  int get attemptedBaseQuantity => allocations.fold(0, (sum, a) => sum + a.attemptedBaseQuantity);

  int get reportedBaseQuantity => allocations.fold(0, (sum, a) => sum + a.reportedBaseQuantity);

  /// Whole packs the driver carries for this line.
  int get maxPacks => attemptedBaseQuantity ~/ conversion;

  /// Whole packs that can still be handed over: what is carried less what was reported damaged.
  int get deliverablePacks => (attemptedBaseQuantity - reportedBaseQuantity) ~/ conversion;

  /// Spreads a delivered base quantity over the lots in their listed order, never more than a lot can
  /// still hand over.
  List<DeliveredItem> spread(int baseQuantity) {
    var left = baseQuantity;
    final result = <DeliveredItem>[];
    for (final allocation in allocations) {
      final quantity = left < allocation.deliverableBaseQuantity ? left : allocation.deliverableBaseQuantity;
      left -= quantity;
      result.add(DeliveredItem(allocationId: allocation.allocationId, deliveredBaseQuantity: quantity));
    }
    return result;
  }
}

/// The lines the running attempt carries (empty when no attempt is running). A line with nothing on this trip is left out.
/// Goods named by an open incident of [incidents] are carried but cannot be handed over (the server's rule).
List<CarriedLine> carriedLines(Delivery delivery, [List<DeliveryIncident> incidents = const []]) {
  final attempt = delivery.activeAttempt;
  if (attempt == null) return const [];

  final lines = <CarriedLine>[];
  for (final line in delivery.items) {
    final byId = {for (final a in line.allocations) a.id: a};
    final allocations = [
      for (final item in attempt.items)
        if (byId.containsKey(item.allocationId) && item.attemptedBaseQuantity > 0)
          CarriedAllocation(
            allocationId: item.allocationId,
            lotNumber: item.lotNumber,
            attemptedBaseQuantity: item.attemptedBaseQuantity,
            reportedBaseQuantity: _reported(byId[item.allocationId]!, item.attemptedBaseQuantity, incidents),
          ),
    ];
    if (allocations.isEmpty) continue;
    final conversion = line.plannedQuantity > 0 ? _atLeastOne((line.plannedBaseQuantity / line.plannedQuantity).round()) : 1;
    lines.add(CarriedLine(line: line, conversion: conversion, allocations: allocations));
  }
  return lines;
}

/// How much of the [attempted] quantity of a lot must stay behind: the server allows at most what is undelivered less
/// what its open incidents report.
int _reported(DeliveryAllocation allocation, int attempted, List<DeliveryIncident> incidents) {
  final reported = incidents
      .where((i) => i.isOpen && i.allocationId == allocation.id)
      .fold(0, (sum, i) => sum + (i.affectedBaseQuantity ?? 0));
  if (reported <= 0) return 0;
  return (attempted - (allocation.openBaseQuantity - reported)).clamp(0, attempted);
}

int _atLeastOne(int value) => value < 1 ? 1 : value;

/// Whole packs the running attempt carries over all its lines.
int carriedPacks(List<CarriedLine> lines) => lines.fold(0, (sum, line) => sum + line.maxPacks);

/// Whole packs that can still be handed over, over all the lines.
int deliverablePacks(List<CarriedLine> lines) => lines.fold(0, (sum, line) => sum + line.deliverablePacks);

/// Some of the goods on this trip were reported damaged: "everything" can no longer be delivered.
bool hasReportedGoods(List<CarriedLine> lines) => lines.any((line) => line.reportedBaseQuantity > 0);

/// A part can only be delivered when the trip carries more than one pack: with one pack (or none) the driver either
/// hands it over or does not. After a damage report, whatever sound packs are left are a part.
bool canDeliverPart(List<CarriedLine> lines) =>
    hasReportedGoods(lines) ? deliverablePacks(lines) > 0 : carriedPacks(lines) > 1;

/// The cash to collect for a partial delivery: what is due for the trip less the value of the goods that stay behind.
/// [deliveredByLine] is the base quantity handed over per line id; a line left out stays behind whole.
/// An older server sends no price per line: the value of the trip is then enough for a delivery of a single line, and
/// with several lines this is null and the driver works it out from the order.
double? codForDelivered(Delivery delivery, Map<String, int> deliveredByLine) {
  final payment = delivery.payment;
  if (payment == null || !payment.collectsCash || delivery.items.isEmpty) return null;

  var staying = 0.0;
  for (final line in delivery.items) {
    final double basePrice;
    if (line.unitPrice case final price?) {
      basePrice = price / _atLeastOne(line.conversionToBase);
    } else {
      final whole = line.deliveredBaseQuantity + line.remainingBaseQuantity;
      if (delivery.items.length != 1 || whole <= 0) return null;
      basePrice = payment.deliveryValue / whole;
    }
    staying += basePrice * (line.remainingBaseQuantity - (deliveredByLine[line.id] ?? 0));
  }
  final due = payment.amountToCollect - staying;
  return due <= 0 ? 0 : due.roundToDouble();
}

/// What [AttemptDraft.problem] says when everything is reported as delivered although part of it was reported damaged.
const reportedGoodsProblem = 'Có hàng đã báo hư nên không giao hết được. Chọn Giao một phần hoặc Không giao được.';
const reportedExchangeProblem = 'Hàng mới đã báo hư nên không đổi được. Chọn Không giao được.';

/// What [AttemptDraft.problem] says when a "partial" delivery hands over everything the trip carries.
const deliveredEverythingProblem = 'Đã giao đủ thì chọn Giao hết.';

/// What the driver reports at the end of an attempt.
enum AttemptOutcome {
  full('Giao thành công toàn bộ'),
  partial('Giao một phần'),
  failed('Không giao được'),

  /// Only on the delivery of a one-trip exchange: the staff member on the video call did not accept the old goods, so
  /// nothing is exchanged and the new goods go back to the store (EXCHANGE_REFUSED).
  refused('Không đổi hàng');

  const AttemptOutcome(this.title);

  final String title;

  static AttemptOutcome? fromName(String? name) {
    for (final outcome in values) {
      if (outcome.name == name) return outcome;
    }
    return null;
  }
}

/// How much of one lot arrived.
class DeliveredItem {
  const DeliveredItem({required this.allocationId, required this.deliveredBaseQuantity});

  final String allocationId;
  final int deliveredBaseQuantity;

  Map<String, dynamic> toJson() => {'allocationId': allocationId, 'deliveredBaseQuantity': deliveredBaseQuantity};
}

/// `POST /api/deliveries/{id}/attempts/{attemptId}/complete`.
class CompleteAttemptRequest {
  const CompleteAttemptRequest({
    required this.items,
    this.receiverName,
    this.proofImageUrl,
    this.failureReasonCode,
    this.note,
    this.cashHandedOver,
    this.signatureImageUrl,
    this.exchangeDecidedBy,
    this.codCashCollected,
  });

  final List<DeliveredItem> items;

  /// COD order: the cash the driver collected at the door on this attempt.
  final double? codCashCollected;

  /// One-trip exchange: the store owner or sales staff member who checked the old goods on the video call.
  final String? exchangeDecidedBy;
  final String? receiverName;
  final String? proofImageUrl;
  final String? failureReasonCode;
  final String? note;

  /// Only for a delivery carrying a pending cash refund (exchange at home): the cash was handed over, signed for.
  final bool? cashHandedOver;
  final String? signatureImageUrl;

  Map<String, dynamic> toJson() => {
        'items': [for (final item in items) item.toJson()],
        'receiverName': receiverName,
        'proofImageUrl': proofImageUrl,
        'failureReasonCode': failureReasonCode,
        'note': note,
        if (cashHandedOver != null) 'cashHandedOver': cashHandedOver,
        if (signatureImageUrl != null) 'signatureImageUrl': signatureImageUrl,
        if (exchangeDecidedBy != null) 'exchangeDecidedBy': exchangeDecidedBy,
        if (codCashCollected != null) 'codCashCollected': codCashCollected,
      };
}

/// The reason code of a refused one-trip exchange.
const exchangeRefusedReason = 'EXCHANGE_REFUSED';

/// What the driver has filled in so far. It knows what is still missing ([problem]) and, once complete, how to become the
/// request. Nothing is sent for a form that has a problem.
class AttemptDraft {
  const AttemptDraft({
    required this.outcome,
    required this.lines,
    this.packs = const {},
    this.receiverName = '',
    this.hasPhoto = false,
    this.failureReasonCode,
    this.note = '',
    this.cashDue = false,
    this.cashHandedOver = false,
    this.hasSignature = false,
    this.isExchange = false,
    this.deciderId,
    this.codDue = 0,
    this.codExpected,
    this.codConfirmed = false,
    this.codAmountText = '',
  });

  /// COD order: the cash still to collect on this trip (`payment.amountToCollect`); 0 when nothing is to collect.
  final double codDue;

  /// Partial delivery: the cash due for the goods handed over ([codForDelivered]); null when it cannot be worked out.
  final double? codExpected;

  /// The driver ticked that the cash is in hand.
  final bool codConfirmed;

  /// Partial delivery of a COD order: the cash the driver typed (đồng). A full delivery collects exactly [codDue].
  final String codAmountText;

  /// Cash is collected with this form: a COD order and goods are handed over.
  bool get collectsCod =>
      codDue > 0 &&
      (outcome == AttemptOutcome.full || (outcome == AttemptOutcome.partial && codExpected != 0)) &&
      items.isNotEmpty;

  /// The cash this form reports as collected: all of [codDue] on a full delivery, what was typed on a partial one.
  double? get codAmount {
    if (!collectsCod) return null;
    if (outcome == AttemptOutcome.full) return codDue;
    final digits = codAmountText.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? null : double.parse(digits);
  }

  /// The delivery of a one-trip exchange at home: all the new goods or none, and the staff member who checked the old
  /// goods on the video call is named for both outcomes.
  final bool isExchange;
  final String? deciderId;

  bool get _needsDecider => isExchange && (outcome == AttemptOutcome.full || outcome == AttemptOutcome.refused);

  final AttemptOutcome outcome;
  final List<CarriedLine> lines;

  /// The delivery carries a pending cash refund (exchange at home): handed over with any goods, with a signature.
  final bool cashDue;
  final bool cashHandedOver;
  final bool hasSignature;

  /// The cash goes with this form: goods are handed over and the refund is still pending.
  bool get handsOverCash =>
      cashDue && outcome != AttemptOutcome.failed && outcome != AttemptOutcome.refused && items.isNotEmpty;

  /// Packs delivered per line (keyed by the line's id), for a partial delivery.
  final Map<String, int> packs;
  final String receiverName;
  final bool hasPhoto;
  final String? failureReasonCode;
  final String note;

  /// What arrived, per lot. Nothing for a trip that failed.
  List<DeliveredItem> get items {
    switch (outcome) {
      case AttemptOutcome.failed:
      case AttemptOutcome.refused:
        return const [];
      case AttemptOutcome.full:
        return [
          for (final line in lines)
            for (final a in line.allocations) DeliveredItem(allocationId: a.allocationId, deliveredBaseQuantity: a.attemptedBaseQuantity),
        ];
      case AttemptOutcome.partial:
        return [
          for (final line in lines)
            ...line.spread(_clampPacks(line) * line.conversion).where((item) => item.deliveredBaseQuantity > 0),
        ];
    }
  }

  int _clampPacks(CarriedLine line) {
    final entered = packs[line.line.id] ?? 0;
    if (entered < 0) return 0;
    return entered > line.deliverablePacks ? line.deliverablePacks : entered;
  }

  /// A partial delivery whose counts add up to everything the trip carries: that is a full delivery (the server records
  /// it as one), so the form asks for [AttemptOutcome.full] instead.
  bool get deliversEverything =>
      outcome == AttemptOutcome.partial && lines.isNotEmpty && !hasReportedGoods(lines) && lines.every((line) => _clampPacks(line) >= line.maxPacks);

  /// The first thing that stops the form from being sent, in words for the driver; null when it is complete.
  String? get problem {
    if (outcome == AttemptOutcome.refused) {
      if (!isExchange) return 'Chỉ dùng khi giao hàng đổi tại nhà.';
      if (_blank(deciderId)) return 'Chọn người đã kiểm tra hàng cũ qua video.';
      if (note.trim().isEmpty) return 'Ghi lý do không nhận hàng cũ.';
      if (!hasPhoto) return 'Chụp ảnh hàng cũ.';
      return null;
    }
    if (isExchange && outcome == AttemptOutcome.partial) return 'Đổi hàng phải giao đủ hoặc không đổi.';
    if (outcome == AttemptOutcome.failed) {
      return _blank(failureReasonCode) ? 'Chọn lý do không giao được.' : null;
    }
    if (items.isEmpty) {
      return outcome == AttemptOutcome.partial ? 'Nhập số lượng đã giao.' : 'Lần giao này không mang hàng nào.';
    }
    if (outcome == AttemptOutcome.full && hasReportedGoods(lines)) {
      return isExchange ? reportedExchangeProblem : reportedGoodsProblem;
    }
    // A part means something stays behind: at least one pack is not delivered on this trip.
    if (deliversEverything) return deliveredEverythingProblem;
    if (receiverName.trim().isEmpty) return 'Nhập tên người nhận.';
    if (!hasPhoto) return 'Chụp ảnh bằng chứng giao hàng.';
    if (_needsDecider && _blank(deciderId)) return 'Chọn người đã kiểm tra hàng cũ qua video.';
    if (outcome == AttemptOutcome.partial && _blank(failureReasonCode)) return 'Chọn lý do cho phần chưa giao.';
    if (handsOverCash && !cashHandedOver) return 'Xác nhận đã đưa tiền hoàn cho khách.';
    if (handsOverCash && !hasSignature) return 'Lấy chữ ký người nhận tiền.';
    if (collectsCod) {
      final amount = codAmount;
      if (amount == null || amount <= 0) return 'Nhập số tiền COD đã thu.';
      if (amount > (codExpected ?? codDue)) return 'Số tiền COD không được vượt quá số cần thu.';
      if (!codConfirmed) return 'Xác nhận đã thu đủ tiền COD trước khi giao hàng.';
    }
    return null;
  }

  bool get isValid => problem == null;

  /// The request for a complete form. A failed trip needs no receiver and no photo; a delivery needs both (the photo
  /// is uploaded first and [proofImageUrl] is the address the server gave it). With a cash refund the signature is
  /// uploaded too and [signatureImageUrl] is its address.
  CompleteAttemptRequest toRequest({String? proofImageUrl, String? signatureImageUrl}) {
    if (!isValid) throw StateError('The attempt form is not complete: $problem');
    final failed = outcome == AttemptOutcome.failed;
    final refused = outcome == AttemptOutcome.refused;
    return CompleteAttemptRequest(
      items: items,
      receiverName: failed || refused ? null : receiverName.trim(),
      // A refused exchange keeps the photo: it shows the old goods that were not accepted.
      proofImageUrl: failed ? null : proofImageUrl,
      failureReasonCode: refused ? exchangeRefusedReason : (_blank(failureReasonCode) ? null : failureReasonCode),
      note: note.trim().isEmpty ? null : note.trim(),
      cashHandedOver: handsOverCash ? true : null,
      signatureImageUrl: handsOverCash ? signatureImageUrl : null,
      exchangeDecidedBy: _needsDecider ? deciderId : null,
      codCashCollected: codAmount,
    );
  }
}

bool _blank(String? value) => value == null || value.trim().isEmpty;

/// A lot the driver can name when reporting an incident.
class IncidentLot {
  const IncidentLot({required this.allocationId, required this.label, required this.max});

  final String allocationId;
  final String label;

  /// Base units this lot carries on the running attempt: an incident cannot affect more than that.
  final int max;
}

List<IncidentLot> incidentLots(List<CarriedLine> lines) => [
      for (final line in lines)
        for (final a in line.allocations)
          IncidentLot(
            allocationId: a.allocationId,
            label: '${line.line.productName} · lô ${a.lotNumber ?? '—'}',
            max: a.attemptedBaseQuantity,
          ),
    ];

/// `POST /api/deliveries/{id}/incidents`.
class CreateIncidentRequest {
  const CreateIncidentRequest({
    required this.incidentType,
    required this.description,
    this.deliveryAttemptId,
    this.allocationId,
    this.affectedBaseQuantity,
    this.evidenceImageUrl,
  });

  final String incidentType;
  final String description;
  final String? deliveryAttemptId;
  final String? allocationId;
  final int? affectedBaseQuantity;
  final String? evidenceImageUrl;

  Map<String, dynamic> toJson() => {
        'incidentType': incidentType,
        'description': description,
        if (deliveryAttemptId != null) 'deliveryAttemptId': deliveryAttemptId,
        if (allocationId != null) 'allocationId': allocationId,
        if (affectedBaseQuantity != null) 'affectedBaseQuantity': affectedBaseQuantity,
        if (evidenceImageUrl != null) 'evidenceImageUrl': evidenceImageUrl,
      };
}

/// The incident form. The lot is optional; once a lot is named the quantity is needed, or the store and the delivery form
/// would count nothing as affected.
class IncidentDraft {
  const IncidentDraft({
    required this.lots,
    this.incidentType,
    this.description = '',
    this.allocationId,
    this.affectedText = '',
  });

  final List<IncidentLot> lots;
  final String? incidentType;
  final String description;
  final String? allocationId;

  /// What the driver typed for the quantity (base units).
  final String affectedText;

  IncidentLot? get selectedLot {
    for (final lot in lots) {
      if (lot.allocationId == allocationId) return lot;
    }
    return null;
  }

  /// The quantity typed, when there is a lot to attach it to and something was typed.
  int? get affectedBaseQuantity {
    if (selectedLot == null || affectedText.trim().isEmpty) return null;
    return int.tryParse(affectedText.trim());
  }

  String? get problem {
    if (_blank(incidentType)) return 'Chọn loại sự cố.';
    if (description.trim().isEmpty) return 'Mô tả sự cố.';
    final lot = selectedLot;
    if (lot != null) {
      if (affectedText.trim().isEmpty) return 'Nhập số lượng bị ảnh hưởng của lô.';
      final quantity = affectedBaseQuantity;
      if (quantity == null || quantity <= 0 || quantity > lot.max) {
        return 'Số lượng phải lớn hơn 0 và không vượt quá ${lot.max} của lô.';
      }
    }
    return null;
  }

  bool get isValid => problem == null;

  CreateIncidentRequest toRequest({String? attemptId, String? evidenceImageUrl}) {
    if (!isValid) throw StateError('The incident form is not complete: $problem');
    return CreateIncidentRequest(
      incidentType: incidentType!,
      description: description.trim(),
      deliveryAttemptId: attemptId,
      allocationId: selectedLot?.allocationId,
      affectedBaseQuantity: affectedBaseQuantity,
      evidenceImageUrl: evidenceImageUrl,
    );
  }
}
