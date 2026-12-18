import 'package:delivery_mobile/features/deliveries/data/delivery_attempt_logic.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';
import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/delivery_detail_fixtures.dart';

/// Two lines. "Phân NPK": 3 bags of 50 base units, 100 carried now from lot L01 (2 bags). "Thuốc sâu": boxes of 20 base
/// units, 100 carried from two lots, 60 from T1 then 40 from T2 (5 boxes).
Delivery runningDelivery() {
  const npk = DeliveryLine(
    id: 'l-npk',
    orderItemId: 'oi-1',
    productName: 'Phân NPK',
    packagingName: 'Bao 50kg',
    plannedQuantity: 3,
    plannedBaseQuantity: 150,
    deliveredBaseQuantity: 50,
    remainingBaseQuantity: 100,
    status: 'PARTIALLY_DELIVERED',
    allocations: [
      DeliveryAllocation(
        id: 'a-npk',
        inventoryLotId: 'lot-1',
        lotNumber: 'L01',
        allocatedBaseQuantity: 150,
        deliveredBaseQuantity: 50,
        releasedBaseQuantity: 0,
        status: 'PARTIALLY_DELIVERED',
      ),
    ],
  );
  const pesticide = DeliveryLine(
    id: 'l-pest',
    orderItemId: 'oi-2',
    productName: 'Thuốc sâu',
    packagingName: 'Thùng',
    plannedQuantity: 5,
    plannedBaseQuantity: 100,
    deliveredBaseQuantity: 0,
    remainingBaseQuantity: 100,
    status: 'PENDING',
    allocations: [
      DeliveryAllocation(
        id: 'a-t1',
        inventoryLotId: 'lot-t1',
        lotNumber: 'T1',
        allocatedBaseQuantity: 60,
        deliveredBaseQuantity: 0,
        releasedBaseQuantity: 0,
        status: 'ALLOCATED',
      ),
      DeliveryAllocation(
        id: 'a-t2',
        inventoryLotId: 'lot-t2',
        lotNumber: 'T2',
        allocatedBaseQuantity: 40,
        deliveredBaseQuantity: 0,
        releasedBaseQuantity: 0,
        status: 'ALLOCATED',
      ),
    ],
  );
  return const Delivery(
    id: 'd-1',
    deliveryNumber: 'DL-1',
    orderId: 'o-1',
    orderNumber: 'OD-1',
    status: DeliveryStatus.outForDelivery,
    address: DeliveryAddress(),
    items: [npk, pesticide],
    attempts: [
      DeliveryAttempt(
        id: 'att-1',
        attemptNumber: 1,
        status: AttemptStatus.inProgress,
        items: [
          DeliveryAttemptItem(allocationId: 'a-npk', lotNumber: 'L01', attemptedBaseQuantity: 100, deliveredBaseQuantity: 0, failedBaseQuantity: 0),
          DeliveryAttemptItem(allocationId: 'a-t1', lotNumber: 'T1', attemptedBaseQuantity: 60, deliveredBaseQuantity: 0, failedBaseQuantity: 0),
          DeliveryAttemptItem(allocationId: 'a-t2', lotNumber: 'T2', attemptedBaseQuantity: 40, deliveredBaseQuantity: 0, failedBaseQuantity: 0),
        ],
      ),
    ],
  );
}

/// [runningDelivery] whose running attempt carries only [carried] base units per allocation id.
Delivery runningDeliveryCarrying(Map<String, int> carried) {
  final delivery = runningDelivery();
  final attempt = delivery.attempts.single;
  return Delivery(
    id: delivery.id,
    deliveryNumber: delivery.deliveryNumber,
    orderId: delivery.orderId,
    orderNumber: delivery.orderNumber,
    status: delivery.status,
    address: delivery.address,
    items: delivery.items,
    attempts: [
      DeliveryAttempt(
        id: attempt.id,
        attemptNumber: attempt.attemptNumber,
        status: attempt.status,
        items: [
          for (final item in attempt.items)
            if (carried.containsKey(item.allocationId))
              DeliveryAttemptItem(
                allocationId: item.allocationId,
                lotNumber: item.lotNumber,
                attemptedBaseQuantity: carried[item.allocationId]!,
                deliveredBaseQuantity: 0,
                failedBaseQuantity: 0,
              ),
        ],
      ),
    ],
  );
}

AttemptDraft draft(
  AttemptOutcome outcome, {
  Map<String, int> packs = const {},
  String receiver = '',
  bool photo = false,
  String? reason,
  String note = '',
  double codDue = 0,
  bool codConfirmed = false,
  String codAmount = '',
}) =>
    AttemptDraft(
      outcome: outcome,
      lines: carriedLines(runningDelivery()),
      packs: packs,
      receiverName: receiver,
      hasPhoto: photo,
      failureReasonCode: reason,
      note: note,
      codDue: codDue,
      codConfirmed: codConfirmed,
      codAmountText: codAmount,
    );

void main() {
  group('carriedLines', () {
    test('groups the running attempt back under its lines, with packs and lots in order', () {
      final lines = carriedLines(runningDelivery());

      expect(lines.map((l) => l.line.productName), ['Phân NPK', 'Thuốc sâu']);
      expect(lines[0].conversion, 50);
      expect(lines[0].attemptedBaseQuantity, 100);
      expect(lines[0].maxPacks, 2);
      expect(lines[1].conversion, 20);
      expect(lines[1].maxPacks, 5);
      expect(lines[1].allocations.map((a) => a.lotNumber), ['T1', 'T2']);
    });

    test('is empty when no attempt is running', () {
      expect(carriedLines(detailOf()), isEmpty);
      expect(carriedLines(detailOf(attempts: [attemptOf(status: AttemptStatus.success)])), isEmpty);
    });

    test('leaves out a line that carries nothing on this trip', () {
      final delivery = runningDelivery();
      final trimmed = Delivery(
        id: delivery.id,
        deliveryNumber: delivery.deliveryNumber,
        orderId: delivery.orderId,
        orderNumber: delivery.orderNumber,
        status: delivery.status,
        address: delivery.address,
        items: delivery.items,
        attempts: [
          DeliveryAttempt(
            id: 'att-1',
            attemptNumber: 1,
            status: AttemptStatus.inProgress,
            items: [delivery.attempts.single.items.first],
          ),
        ],
      );

      expect(carriedLines(trimmed).map((l) => l.line.productName), ['Phân NPK']);
    });
  });

  group('CarriedLine.spread', () {
    final pesticide = carriedLines(runningDelivery())[1];

    test('fills the lots in their listed order', () {
      final items = pesticide.spread(80);

      expect(items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-t1', 60), ('a-t2', 20)]);
    });

    test('a quantity inside the first lot leaves the next one at zero', () {
      expect(pesticide.spread(40).map((i) => i.deliveredBaseQuantity), [40, 0]);
    });

    test('never delivers more than a lot carries', () {
      expect(pesticide.spread(500).map((i) => i.deliveredBaseQuantity), [60, 40]);
    });
  });

  group('AttemptDraft: everything delivered', () {
    test('sends every lot as carried', () {
      final items = draft(AttemptOutcome.full).items;

      expect(items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-npk', 100), ('a-t1', 60), ('a-t2', 40)]);
    });

    test('asks for the receiver, then the photo', () {
      expect(draft(AttemptOutcome.full).problem, 'Nhập tên người nhận.');
      expect(draft(AttemptOutcome.full, receiver: '   ').problem, 'Nhập tên người nhận.', reason: 'blank is empty');
      expect(draft(AttemptOutcome.full, receiver: 'An').problem, 'Chụp ảnh bằng chứng giao hàng.');
      expect(draft(AttemptOutcome.full, receiver: 'An', photo: true).problem, isNull);
    });

    test('needs no reason', () {
      expect(draft(AttemptOutcome.full, receiver: 'An', photo: true).isValid, isTrue);
    });

    test('builds the request with the trimmed receiver and the uploaded photo address', () {
      final request = draft(AttemptOutcome.full, receiver: '  Nguyễn Văn An ', photo: true, note: ' Giao cho vợ ')
          .toRequest(proofImageUrl: 'https://files.example/p.jpg');

      expect(request.toJson(), {
        'items': [
          {'allocationId': 'a-npk', 'deliveredBaseQuantity': 100},
          {'allocationId': 'a-t1', 'deliveredBaseQuantity': 60},
          {'allocationId': 'a-t2', 'deliveredBaseQuantity': 40},
        ],
        'receiverName': 'Nguyễn Văn An',
        'proofImageUrl': 'https://files.example/p.jpg',
        'failureReasonCode': null,
        'note': 'Giao cho vợ',
      });
    });

    test('an attempt that carries nothing cannot be reported as delivered', () {
      const empty = AttemptDraft(outcome: AttemptOutcome.full, lines: [], receiverName: 'An', hasPhoto: true);

      expect(empty.problem, 'Lần giao này không mang hàng nào.');
    });
  });

  group('AttemptDraft: part delivered', () {
    test('counts packs, converts them to base units and spreads them over the lots', () {
      final items = draft(AttemptOutcome.partial, packs: {'l-npk': 1, 'l-pest': 4}).items;

      // 1 bag = 50 of L01; 4 boxes = 80: 60 from T1 then 20 from T2.
      expect(items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-npk', 50), ('a-t1', 60), ('a-t2', 20)]);
    });

    test('leaves out the lots that received nothing', () {
      final items = draft(AttemptOutcome.partial, packs: {'l-pest': 1}).items;

      expect(items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-t1', 20)]);
    });

    test('never counts more packs than were carried, or fewer than none', () {
      final items = draft(AttemptOutcome.partial, packs: {'l-npk': 99, 'l-pest': -3}).items;

      expect(items.map((i) => (i.allocationId, i.deliveredBaseQuantity)), [('a-npk', 100)]);
    });

    test('asks for a quantity, the receiver, the photo, then the reason for the rest', () {
      expect(draft(AttemptOutcome.partial).problem, 'Nhập số lượng đã giao.');
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 1}).problem, 'Nhập tên người nhận.');
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 1}, receiver: 'An').problem, 'Chụp ảnh bằng chứng giao hàng.');
      expect(
        draft(AttemptOutcome.partial, packs: {'l-npk': 1}, receiver: 'An', photo: true).problem,
        'Chọn lý do cho phần chưa giao.',
      );
      expect(
        draft(AttemptOutcome.partial, packs: {'l-npk': 1}, receiver: 'An', photo: true, reason: 'CUSTOMER_ABSENT').problem,
        isNull,
      );
    });

    test('the request carries the reason for the rest', () {
      final request = draft(AttemptOutcome.partial, packs: {'l-npk': 1}, receiver: 'An', photo: true, reason: 'WEATHER')
          .toRequest(proofImageUrl: 'https://files.example/p.jpg');

      expect(request.failureReasonCode, 'WEATHER');
      expect(request.items.single.deliveredBaseQuantity, 50);
    });

    test('counting every pack carried is a full delivery, not a part, and cannot be sent', () {
      final everything = draft(AttemptOutcome.partial,
          packs: {'l-npk': 2, 'l-pest': 5}, receiver: 'An', photo: true, reason: 'CUSTOMER_ABSENT');

      expect(everything.deliversEverything, isTrue);
      expect(everything.problem, deliveredEverythingProblem);
      expect(everything.problem, 'Đã giao đủ thì chọn Giao hết.');
      expect(everything.isValid, isFalse);
      expect(() => everything.toRequest(proofImageUrl: 'u'), throwsStateError);
    });

    test('says so before asking for the receiver or the reason', () {
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 2, 'l-pest': 5}).problem, deliveredEverythingProblem);
    });

    test('counts above what was carried are clamped, so they also add up to everything', () {
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 99, 'l-pest': 99}).problem, deliveredEverythingProblem);
    });

    test('one pack left behind on any line is a part', () {
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 2, 'l-pest': 4}).deliversEverything, isFalse);
      expect(draft(AttemptOutcome.partial, packs: {'l-npk': 1, 'l-pest': 5}).deliversEverything, isFalse);
      expect(
        draft(AttemptOutcome.partial, packs: {'l-npk': 2, 'l-pest': 4}, receiver: 'An', photo: true, reason: 'WEATHER').problem,
        isNull,
      );
    });

    test('only a partial delivery can deliver everything by mistake', () {
      expect(draft(AttemptOutcome.full).deliversEverything, isFalse);
      expect(draft(AttemptOutcome.failed, packs: {'l-npk': 2, 'l-pest': 5}).deliversEverything, isFalse);
      expect(const AttemptDraft(outcome: AttemptOutcome.partial, lines: []).deliversEverything, isFalse);
    });

    test('a trip carrying a single pack has nothing to split', () {
      final lines = carriedLines(runningDeliveryCarrying({'a-npk': 50}));
      final draft = AttemptDraft(outcome: AttemptOutcome.partial, lines: lines, packs: const {'l-npk': 1});

      expect(draft.problem, deliveredEverythingProblem);
      expect(AttemptDraft(outcome: AttemptOutcome.partial, lines: lines).problem, 'Nhập số lượng đã giao.');
    });
  });

  group('canDeliverPart', () {
    test('needs more than one pack over all the lines of the trip', () {
      expect(carriedPacks(carriedLines(runningDelivery())), 7);
      expect(canDeliverPart(carriedLines(runningDelivery())), isTrue);
      expect(canDeliverPart(carriedLines(runningDeliveryCarrying({'a-npk': 50}))), isFalse, reason: 'one bag');
      expect(canDeliverPart(carriedLines(runningDeliveryCarrying({'a-t1': 20}))), isFalse, reason: 'one box');
      expect(canDeliverPart(carriedLines(runningDeliveryCarrying({'a-npk': 50, 'a-t1': 20}))), isTrue, reason: 'two lines');
      expect(canDeliverPart(carriedLines(runningDeliveryCarrying({'a-t1': 20, 'a-t2': 20}))), isTrue, reason: 'two lots');
      expect(canDeliverPart(const []), isFalse);
    });
  });

  group('AttemptDraft: COD', () {
    test('a full delivery is held until the driver confirms the whole amount is collected', () {
      final unconfirmed = draft(AttemptOutcome.full, receiver: 'An', photo: true, codDue: 1250000);
      expect(unconfirmed.problem, 'Xác nhận đã thu đủ tiền COD trước khi giao hàng.');

      final request = draft(AttemptOutcome.full, receiver: 'An', photo: true, codDue: 1250000, codConfirmed: true)
          .toRequest(proofImageUrl: 'https://files.example/p.jpg');
      expect(request.toJson()['codCashCollected'], 1250000);
    });

    test('a partial delivery needs the amount collected, within what is due, then the confirmation', () {
      AttemptDraft partial({String amount = '', bool confirmed = false}) => draft(AttemptOutcome.partial,
          packs: {'l-npk': 1}, receiver: 'An', photo: true, reason: 'WEATHER', codDue: 500000, codAmount: amount, codConfirmed: confirmed);

      expect(partial().problem, 'Nhập số tiền COD đã thu.');
      expect(partial(amount: '600.000').problem, 'Số tiền COD không được vượt quá số cần thu.');
      expect(partial(amount: '200.000').problem, 'Xác nhận đã thu đủ tiền COD trước khi giao hàng.');
      expect(partial(amount: '200.000', confirmed: true).toRequest(proofImageUrl: 'u').codCashCollected, 200000);
    });

    test('a failed trip or an order that is not COD collects nothing', () {
      expect(draft(AttemptOutcome.failed, reason: 'CUSTOMER_ABSENT', codDue: 500000).toRequest().toJson().containsKey('codCashCollected'),
          isFalse);
      expect(draft(AttemptOutcome.full, receiver: 'An', photo: true).toRequest(proofImageUrl: 'u').toJson().containsKey('codCashCollected'),
          isFalse);
    });

    test('the payment of a delivery reads the COD figures', () {
      final payment = DeliveryPayment.fromJson({
        'settlementType': 'COD', 'orderTotal': 1250000, 'paidAmount': 0, 'deliveryValue': 1250000,
        'amountToCollect': 1250000, 'cashCollected': 0, 'cashRemitted': 0, 'codReconciliationStatus': 'NOT_COLLECTED',
      })!;
      expect(payment.collectsCash, isTrue);
      expect(payment.reconciliationLabel, 'Chưa thu');
      expect(DeliveryPayment.fromJson({'settlementType': 'FULL_PAYMENT', 'amountToCollect': 0})!.collectsCash, isFalse);
    });
  });

  group('AttemptDraft: nothing delivered', () {
    test('needs only a reason, and sends no goods, no receiver and no photo', () {
      expect(draft(AttemptOutcome.failed).problem, 'Chọn lý do không giao được.');

      final request = draft(AttemptOutcome.failed, reason: 'CUSTOMER_ABSENT', note: 'Gọi 3 lần không nghe').toRequest();

      expect(request.toJson(), {
        'items': <Object>[],
        'receiverName': null,
        'proofImageUrl': null,
        'failureReasonCode': 'CUSTOMER_ABSENT',
        'note': 'Gọi 3 lần không nghe',
      });
    });

    test('ignores a receiver and a photo that were filled in before the driver chose "not delivered"', () {
      final request = draft(AttemptOutcome.failed, receiver: 'An', photo: true, reason: 'OTHER').toRequest(proofImageUrl: 'https://x/p.jpg');

      expect(request.receiverName, isNull);
      expect(request.proofImageUrl, isNull);
    });
  });

  test('an incomplete form cannot become a request', () {
    expect(() => draft(AttemptOutcome.full).toRequest(), throwsStateError);
    expect(() => draft(AttemptOutcome.failed).toRequest(), throwsStateError);
  });

  group('AttemptOutcome', () {
    test('has the driver\'s titles and is read back from its name', () {
      expect(AttemptOutcome.full.title, 'Giao thành công toàn bộ');
      expect(AttemptOutcome.fromName('partial'), AttemptOutcome.partial);
      expect(AttemptOutcome.fromName('failed'), AttemptOutcome.failed);
      expect(AttemptOutcome.fromName('nonsense'), isNull);
      expect(AttemptOutcome.fromName(null), isNull);
    });
  });

  group('IncidentDraft', () {
    final lots = incidentLots(carriedLines(runningDelivery()));

    IncidentDraft incident({String? type, String text = '', String? lot, String affected = ''}) =>
        IncidentDraft(lots: lots, incidentType: type, description: text, allocationId: lot, affectedText: affected);

    test('offers one entry per lot carried, named by product and lot', () {
      expect(lots.map((l) => l.label), ['Phân NPK · lô L01', 'Thuốc sâu · lô T1', 'Thuốc sâu · lô T2']);
      expect(lots.map((l) => l.max), [100, 60, 40]);
    });

    test('needs a type and a description', () {
      expect(incident().problem, 'Chọn loại sự cố.');
      expect(incident(type: 'DAMAGED').problem, 'Mô tả sự cố.');
      expect(incident(type: 'DAMAGED', text: '   ').problem, 'Mô tả sự cố.');
      expect(incident(type: 'DAMAGED', text: 'Rách 1 bao').problem, isNull);
    });

    test('a quantity must be a positive whole number within what the lot carries', () {
      String? problem(String affected) => incident(type: 'DAMAGED', text: 'Rách', lot: 'a-t2', affected: affected).problem;

      expect(problem('10'), isNull);
      expect(problem('40'), isNull);
      expect(problem('41'), 'Số lượng phải lớn hơn 0 và không vượt quá 40 của lô.');
      expect(problem('0'), 'Số lượng phải lớn hơn 0 và không vượt quá 40 của lô.');
      expect(problem('-5'), 'Số lượng phải lớn hơn 0 và không vượt quá 40 của lô.');
      expect(problem('mười'), 'Số lượng phải lớn hơn 0 và không vượt quá 40 của lô.');
    });

    test('a quantity typed without a lot is ignored', () {
      final draft = incident(type: 'DAMAGED', text: 'Rách', affected: '999');

      expect(draft.problem, isNull);
      expect(draft.toRequest().toJson().containsKey('affectedBaseQuantity'), isFalse);
    });

    test('the request names the attempt, the lot, the quantity and the photo', () {
      final request = incident(type: 'DAMAGED', text: ' Rách 1 bao ', lot: 'a-npk', affected: '50')
          .toRequest(attemptId: 'att-1', evidenceImageUrl: 'https://files.example/e.jpg');

      expect(request.toJson(), {
        'incidentType': 'DAMAGED',
        'description': 'Rách 1 bao',
        'deliveryAttemptId': 'att-1',
        'allocationId': 'a-npk',
        'affectedBaseQuantity': 50,
        'evidenceImageUrl': 'https://files.example/e.jpg',
      });
    });

    test('with nothing optional the request carries only the type and the description', () {
      expect(incident(type: 'WEATHER', text: 'Mưa lớn').toRequest().toJson(), {'incidentType': 'WEATHER', 'description': 'Mưa lớn'});
    });

    test('an incomplete form cannot become a request', () {
      expect(() => incident().toRequest(), throwsStateError);
    });
  });

  group('detectImageType', () {
    test('knows a JPEG, a PNG and a WebP from their first bytes', () {
      expect(detectImageType([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0]), ImageType.jpeg);
      expect(detectImageType([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0]), ImageType.png);
      expect(detectImageType([0x52, 0x49, 0x46, 0x46, 1, 2, 3, 4, 0x57, 0x45, 0x42, 0x50]), ImageType.webp);
    });

    test('refuses anything else, and anything too short to tell', () {
      expect(detectImageType('GIF89a000000'.codeUnits), isNull);
      expect(detectImageType('%PDF-1.4 ....'.codeUnits), isNull);
      expect(detectImageType([0x52, 0x49, 0x46, 0x46, 1, 2, 3, 4, 0x41, 0x56, 0x49, 0x20]), isNull, reason: 'RIFF but AVI');
      expect(detectImageType([0xFF, 0xD8]), isNull);
      expect(detectImageType(const []), isNull);
    });

    test('gives each type its MIME type and file extension', () {
      expect((ImageType.jpeg.mimeType, ImageType.jpeg.extension), ('image/jpeg', 'jpg'));
      expect((ImageType.png.mimeType, ImageType.png.extension), ('image/png', 'png'));
      expect((ImageType.webp.mimeType, ImageType.webp.extension), ('image/webp', 'webp'));
    });
  });
}
