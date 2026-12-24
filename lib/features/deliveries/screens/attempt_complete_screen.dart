import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/action_button.dart';
import '../../../core/widgets/section_card.dart';
import '../../../router/app_router.dart';
import '../data/delivery_attempt_logic.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_labels.dart';
import '../data/delivery_models.dart';
import '../data/delivery_repository.dart';
import '../data/proof_photo.dart';
import '../providers/delivery_detail_providers.dart';
import '../widgets/proof_photo_field.dart';
import '../widgets/signature_pad.dart';

/// Ends the running attempt: everything delivered, part of it, or nothing. A delivery needs the receiver's name and a
/// photo; a partial one also says why the rest stayed; a failed one needs only the reason (and moves no stock).
class AttemptCompleteScreen extends ConsumerStatefulWidget {
  const AttemptCompleteScreen({super.key, required this.deliveryId, required this.outcome});

  final String deliveryId;
  final AttemptOutcome outcome;

  @override
  ConsumerState<AttemptCompleteScreen> createState() => _AttemptCompleteScreenState();
}

class _AttemptCompleteScreenState extends ConsumerState<AttemptCompleteScreen> {
  final _receiver = TextEditingController();
  final _note = TextEditingController();
  final Map<String, int> _packs = {};
  String? _reason;
  PickedPhoto? _photo;

  /// The address the server gave the photo, kept so a second try after a failure does not upload it again (uploads are
  /// limited per minute).
  String? _uploadedUrl;
  String? _uploadedPath;

  bool _busy = false;
  String? _error;

  /// Exchange at home: the cash refund handed over with the goods, signed for by the recipient.
  final _signature = SignatureController();
  bool _cashGiven = false;

  /// One-trip exchange: who checked the old goods on the video call.
  String? _deciderId;

  /// COD order: the cash collected at the door (typed on a partial delivery) and the driver's confirmation.
  final _codAmount = TextEditingController();

  /// The driver typed the amount themselves: it is no longer filled in from the quantities.
  bool _codTyped = false;
  bool _codConfirmed = false;

  bool get _refused => widget.outcome == AttemptOutcome.refused;

  bool get _needsPhoto => widget.outcome != AttemptOutcome.failed;

  @override
  void initState() {
    super.initState();
    _signature.addListener(_onSigned);
    if (_needsPhoto) WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  void _onSigned() => setState(() {});

  @override
  void dispose() {
    _signature.removeListener(_onSigned);
    _signature.dispose();
    _receiver.dispose();
    _note.dispose();
    _codAmount.dispose();
    super.dispose();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Android may have closed the app while the camera was open; the picture is still there.
  Future<void> _recoverLostPhoto() async {
    final photo = await ref.read(proofPhotoServiceProvider).recoverLostPhoto();
    if (photo == null || !mounted || _photo != null) return;
    setState(() => _photo = photo);
    _say('Đã khôi phục ảnh vừa chụp trước đó.');
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ref.read(proofPhotoServiceProvider).takePhoto();
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PhotoException catch (error) {
      if (mounted) _say(error.message);
    }
  }

  /// The cash due for the packs counted so far on a partial delivery; null when it cannot be worked out.
  double? _codExpected(Delivery delivery, List<CarriedLine> lines) => widget.outcome != AttemptOutcome.partial
      ? null
      : codForDelivered(delivery, lines.fold(0, (sum, line) => sum + (_packs[line.line.id] ?? 0) * line.conversion));

  void _setPacks(Delivery delivery, List<CarriedLine> lines, String lineId, int value) => setState(() {
        _packs[lineId] = value;
        // Another quantity is another amount: the driver confirms the cash again.
        _codConfirmed = false;
        final expected = _codExpected(delivery, lines);
        if (expected != null && !_codTyped) _codAmount.text = value > 0 && expected > 0 ? expected.toStringAsFixed(0) : '';
      });

  AttemptDraft _draft(Delivery delivery, List<CarriedLine> lines) => AttemptDraft(
        outcome: widget.outcome,
        lines: lines,
        packs: _packs,
        receiverName: _receiver.text,
        hasPhoto: _photo != null,
        failureReasonCode: _reason,
        note: _note.text,
        cashDue: _cashDue(delivery) != null,
        cashHandedOver: _cashGiven,
        hasSignature: !_signature.isEmpty,
        isExchange: delivery.exchange != null,
        deciderId: _deciderId,
        codDue: delivery.payment?.collectsCash == true ? delivery.payment!.amountToCollect : 0,
        codExpected: _codExpected(delivery, lines),
        codConfirmed: _codConfirmed,
        codAmountText: _codAmount.text,
      );

  /// The cash the driver hands over with the goods and the words for it: the store's refund of an exchange at home.
  static ({double amount, String text})? _cashDue(Delivery delivery) {
    if (delivery.exchange case final exchange? when exchange.cashAtDoor > 0) {
      return (amount: exchange.cashAtDoor, text: 'hoàn tiền đổi hàng, ${exchange.returnNumber}');
    }
    if (delivery.cashRefund case final cash? when cash.isPending) {
      return (amount: cash.amount, text: 'hoàn tiền đổi hàng, ${cash.refundNumber}');
    }
    return null;
  }

  String _title(Delivery? delivery) => delivery?.exchange != null && widget.outcome == AttemptOutcome.full
      ? 'Đã đổi hàng'
      : widget.outcome.title;

  String _doneMessage(Delivery delivery, String status) => switch (status) {
        _ when _refused => 'Đã ghi nhận không đổi hàng. Mang hàng mới về cửa hàng.',
        DeliveryStatus.delivered when delivery.exchange != null => 'Đã đổi hàng xong.',
        DeliveryStatus.delivered => 'Đã giao xong phiếu.',
        DeliveryStatus.partiallyDelivered => 'Đã ghi nhận giao một phần. Cửa hàng sẽ xuất phát lại phần còn lại.',
        _ => 'Đã ghi nhận không giao được. Phiếu chờ cửa hàng xuất phát lại.',
      };

  Future<void> _submit(Delivery delivery, List<CarriedLine> lines) async {
    final attempt = delivery.activeAttempt;
    final draft = _draft(delivery, lines);
    if (_busy || attempt == null || !draft.isValid) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final controller = ref.read(deliveryDetailProvider(widget.deliveryId).notifier);
    try {
      String? proofUrl;
      final photo = _photo;
      if (_needsPhoto && photo != null) {
        if (_uploadedUrl == null || _uploadedPath != photo.path) {
          _uploadedUrl = await ref.read(deliveryRepositoryProvider).uploadProofPhoto(photo);
          _uploadedPath = photo.path;
        }
        proofUrl = _uploadedUrl;
      }
      String? signatureUrl;
      if (draft.handsOverCash) {
        final png = await ref.read(signaturePngProvider)(_signature);
        if (png == null) throw const AppException(kind: AppErrorKind.unknown, message: 'Lấy chữ ký người nhận tiền.');
        signatureUrl = await ref.read(deliveryRepositoryProvider).uploadSignature(png);
      }
      final updated = await controller.completeAttempt(
        attempt.id,
        draft.toRequest(proofImageUrl: proofUrl, signatureImageUrl: signatureUrl),
      );
      if (!mounted) return;
      _say(_doneMessage(delivery, updated.status));
      context.pop();
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
      // The delivery changed under the driver's feet (the store cancelled the trip, the attempt was closed): read it
      // again; the screen then says the attempt is over.
      if (error.kind == AppErrorKind.notFound || error.kind == AppErrorKind.conflict || error.kind == AppErrorKind.businessRule) {
        await controller.reload();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _payCod(Delivery delivery) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final url = await ref.read(deliveryRepositoryProvider).createCodPayment(delivery.id);
      final uri = Uri.tryParse(url);
      if (uri == null || !['http', 'https'].contains(uri.scheme) || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        if (mounted) _say('Không mở được liên kết thanh toán.');
      }
    } on AppException catch (error) {
      if (mounted) _say(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(deliveryDetailProvider(widget.deliveryId));
    final delivery = detail.valueOrNull?.delivery;

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: Text(_title(delivery))),
      body: delivery == null
          ? const Center(child: CircularProgressIndicator())
          : delivery.activeAttempt == null
              ? _AttemptOver(onBack: () => context.pop())
              : _form(delivery, detail.requireValue.incidents),
      bottomNavigationBar: delivery == null || delivery.activeAttempt == null ? null : _submitBar(delivery, detail.requireValue.incidents),
    );
  }

  Widget _form(Delivery delivery, List<DeliveryIncident> incidents) {
    final lines = carriedLines(delivery, incidents);
    final failed = widget.outcome == AttemptOutcome.failed;
    final partial = widget.outcome == AttemptOutcome.partial;
    final exchange = delivery.exchange;
    final cash = _cashDue(delivery);
    final codPayment = !failed && delivery.payment?.collectsCash == true ? delivery.payment : null;
    var step = 0;

    if (_refused) return _refusedForm(delivery, exchange);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _TripBanner(delivery: delivery),
        const SizedBox(height: 12),
        // The required parts are numbered steps, done top to bottom; the note is optional and has no number.
        if (!failed) ...[
          SectionCard(
            step: ++step,
            title: 'Hàng đã giao',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partial ? 'Nhập số lượng thực tế đã giao cho từng mặt hàng.' : 'Bạn xác nhận đã giao đủ số hàng mang theo:',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                for (final line in lines) ...[
                  if (partial)
                    _PackRow(
                      line: line,
                      value: _packs[line.line.id] ?? 0,
                      onChanged: (value) => _setPacks(delivery, lines, line.line.id, value),
                    )
                  else
                    _CarriedRow(line: line),
                  if (line != lines.last) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            step: ++step,
            title: 'Người nhận và ảnh bằng chứng',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _receiver,
                  onChanged: (_) => setState(() {}),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Tên người nhận *',
                    hintText: 'Nhập tên người nhận hàng',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 16),
                ProofPhotoField(
                  label: 'Ảnh bằng chứng giao hàng',
                  required: true,
                  photo: _photo,
                  enabled: !_busy,
                  onTake: _takePhoto,
                  onRemove: () => setState(() {
                    _photo = null;
                    _uploadedUrl = null;
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (exchange != null && widget.outcome == AttemptOutcome.full) ...[
            SectionCard(
              step: ++step,
              title: 'Hàng cũ đã nhận',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _OldItems(exchange: exchange),
                  const SizedBox(height: 12),
                  _DeciderPicker(
                    deciders: exchange.deciders,
                    selected: _deciderId,
                    enabled: !_busy,
                    onSelected: (id) => setState(() => _deciderId = id),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (cash != null) ...[
            SectionCard(
              step: ++step,
              title: 'Tiền hoàn cho khách',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đưa khách ${formatVnd(cash.amount)} tiền mặt (${cash.text}).',
                    key: const Key('cash_refund_amount'),
                    style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
                  ),
                  // A ListTile paints on the nearest Material: give it its own above the card's coloured box.
                  Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      key: const Key('cash_handed_over'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _cashGiven,
                      onChanged: _busy ? null : (value) => setState(() => _cashGiven = value ?? false),
                      title: const Text('Đã đưa đủ tiền cho người nhận'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('Chữ ký người nhận *', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                  const SizedBox(height: 6),
                  SignaturePad(controller: _signature, enabled: !_busy),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
        if (codPayment != null) ...[
          TextButton(
            onPressed: _busy ? null : () => _payCod(delivery),
            child: const Text('Khách chuyển khoản trực tiếp về cửa hàng (payOS)'),
          ),
          TextButton(
            onPressed: _busy ? null : () => ref.read(deliveryDetailProvider(widget.deliveryId).notifier).reload(),
            child: const Text('Cập nhật kết quả thanh toán từ hệ thống'),
          ),
          SectionCard(
            step: ++step,
            title: 'Thu tiền COD',
            child: _CodCollect(
              payment: codPayment,
              partial: partial,
              expected: _codExpected(delivery, lines),
              amount: _codAmount,
              confirmed: _codConfirmed,
              enabled: !_busy,
              onAmountChanged: () => setState(() => _codTyped = _codAmount.text.trim().isNotEmpty),
              onConfirmed: (value) => setState(() => _codConfirmed = value),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (widget.outcome != AttemptOutcome.full) ...[
          SectionCard(
            step: ++step,
            title: failed ? 'Lý do không giao được *' : 'Lý do phần chưa giao *',
            child: _ReasonPicker(
              selected: _reason,
              enabled: !_busy,
              onSelected: (code) => setState(() => _reason = code),
            ),
          ),
          const SizedBox(height: 12),
        ],
        SectionCard(
          child: TextField(
            controller: _note,
            onChanged: (_) => setState(() {}),
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Ghi chú',
              hintText: failed ? 'Mô tả thêm tình huống...' : 'VD: Giao cho người thân...',
              alignLabelWithHint: true,
            ),
          ),
        ),
        if (failed) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 18, color: AppColors.statusWarning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Hàng đã bàn giao cần giữ để giao lại hoặc kiểm nhận khi trả về kho. Phiếu chuyển sang "Chờ giao lại" và cửa hàng sẽ xuất phát lại khi hẹn được khách.',
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  /// "Not exchanged": the staff member on the call did not accept the old goods. Nothing is handed over; who decided,
  /// why, and a photo of the old goods are recorded, and the new goods go back to the store.
  Widget _refusedForm(Delivery delivery, DeliveryExchange? exchange) {
    var step = 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _TripBanner(delivery: delivery),
        const SizedBox(height: 12),
        if (exchange != null) ...[
          SectionCard(
            step: ++step,
            title: 'Hàng cũ đã kiểm tra',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _OldItems(exchange: exchange),
                const SizedBox(height: 12),
                _DeciderPicker(
                  deciders: exchange.deciders,
                  selected: _deciderId,
                  enabled: !_busy,
                  onSelected: (id) => setState(() => _deciderId = id),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        SectionCard(
          step: ++step,
          title: 'Lý do và ảnh hàng cũ',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('refused-note'),
                controller: _note,
                onChanged: (_) => setState(() {}),
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Lý do không đổi hàng *',
                  hintText: 'VD: Bao đã mở, hàng bị ẩm...',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 16),
              ProofPhotoField(
                label: 'Ảnh hàng cũ',
                required: true,
                photo: _photo,
                enabled: !_busy,
                onTake: _takePhoto,
                onRemove: () => setState(() {
                  _photo = null;
                  _uploadedUrl = null;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(12)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 18, color: AppColors.statusWarning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Không giao hàng mới, không nhận hàng cũ. Mang hàng mới về cửa hàng; phiếu giao và yêu cầu đổi hàng sẽ bị hủy.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _submitBar(Delivery delivery, List<DeliveryIncident> incidents) {
    final lines = carriedLines(delivery, incidents);
    final draft = _draft(delivery, lines);
    final failed = widget.outcome == AttemptOutcome.failed;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [BoxShadow(color: Color(0x1A000000), blurRadius: 16, offset: Offset(0, -4))],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // What went wrong sits next to the button, where the driver is looking, not at the end of a long form.
              if (_error != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.statusErrorSurface, borderRadius: BorderRadius.circular(10)),
                  child: Text(_error!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
                )
              else if (draft.problem != null && !_busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, size: 16, color: AppColors.statusWarning),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(draft.problem!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                      ),
                      // Everything was counted as delivered: that is a full delivery, one tap away.
                      if (draft.deliversEverything)
                        TextButton(
                          key: const Key('switch-to-full'),
                          onPressed: () =>
                              context.pushReplacement(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.full)),
                          child: const Text('Chuyển sang Giao hết'),
                        ),
                    ],
                  ),
                )
              // The bar keeps its height when the form becomes complete: with a signature that happens on the first
              // stroke, and a bar that shrinks would move the pad under the finger.
              else if (draft.handsOverCash)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_outline, size: 16, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('Đã đủ thông tin.', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                      ),
                    ],
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: ActionButton(
                  label: _refused
                      ? 'Ghi nhận không đổi hàng'
                      : failed
                          ? 'Ghi nhận không giao được'
                          : delivery.exchange != null
                              ? 'Xác nhận đã đổi hàng'
                              : 'Xác nhận đã giao',
                  icon: failed || _refused ? Icons.event_repeat : Icons.check_circle_outline,
                  tone: failed || _refused ? ActionTone.danger : ActionTone.primary,
                  busy: _busy,
                  onPressed: draft.isValid ? () => _submit(delivery, lines) : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The old goods of a one-trip exchange, in the packs the Farmer bought.
class _OldItems extends StatelessWidget {
  const _OldItems({required this.exchange});

  final DeliveryExchange exchange;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final item in exchange.oldItems)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                const Icon(Icons.assignment_return_outlined, size: 20, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(child: Text(item.productName, style: AppTextStyles.bodyMedium)),
                const SizedBox(width: 8),
                Text('${item.quantity} ${item.packagingName}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The store owner or sales staff member who checked the old goods on the video call: the record of the decision.
class _DeciderPicker extends StatelessWidget {
  const _DeciderPicker({required this.deciders, required this.selected, required this.enabled, required this.onSelected});

  final List<ExchangeDecider> deciders;
  final String? selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Người kiểm tra qua video *', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        if (deciders.isEmpty)
          Text('Cửa hàng chưa có chủ cửa hàng hoặc nhân viên bán hàng nào. Gọi cửa hàng để được hỗ trợ.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError))
        else
          // A ListTile paints on the nearest Material: give it its own above the card's coloured box.
          Material(
            type: MaterialType.transparency,
            child: RadioGroup<String>(
              groupValue: selected,
              onChanged: (value) {
                if (enabled && value != null) onSelected(value);
              },
              child: Column(
                children: [
                  for (final d in deciders)
                    RadioListTile<String>(
                      key: ValueKey('decider-${d.userId}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      enabled: enabled,
                      value: d.userId,
                      title: Text(d.fullName),
                      subtitle: Text(d.roleLabel),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Which trip and which attempt this form ends, so the driver never closes the wrong one.
/// COD: the cash to collect at the door, big, and the driver's word that it is in hand. The goods are handed over only
/// after this is ticked. On a partial delivery the driver types the cash collected for the goods actually handed over.
class _CodCollect extends StatelessWidget {
  const _CodCollect({
    required this.payment,
    required this.partial,
    required this.expected,
    required this.amount,
    required this.confirmed,
    required this.enabled,
    required this.onAmountChanged,
    required this.onConfirmed,
  });

  final DeliveryPayment payment;
  final bool partial;

  /// Partial delivery: the cash due for the goods handed over, when the app can work it out.
  final double? expected;
  final TextEditingController amount;
  final bool confirmed;
  final bool enabled;
  final VoidCallback onAmountChanged;
  final ValueChanged<bool> onConfirmed;

  @override
  Widget build(BuildContext context) {
    final whole = payment.amountToCollect;
    final due = expected ?? whole;
    final typed = amount.text.replaceAll(RegExp(r'[^0-9]'), '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  !partial
                      ? 'Số tiền cần thu của khách'
                      : expected == null
                          ? 'Cần thu tối đa (cả chuyến)'
                          : 'Cần thu cho phần đã giao',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
              const SizedBox(height: 2),
              Text(
                formatVnd(due),
                key: const Key('cod_amount_due'),
                style: AppTextStyles.bodyLarge.copyWith(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.statusWarning),
              ),
              if (expected != null)
                Text('Cả chuyến: ${formatVnd(whole)}', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            ],
          ),
        ),
        if (partial) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('cod_amount_input'),
            controller: amount,
            enabled: enabled,
            keyboardType: TextInputType.number,
            onChanged: (_) => onAmountChanged(),
            decoration: const InputDecoration(
              labelText: 'Số tiền đã thu thực tế (đ) *',
              hintText: 'Tiền của phần hàng đã giao',
              prefixIcon: Icon(Icons.payments_outlined),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Chỉ thu tiền cho phần hàng đã giao. Cửa hàng sẽ đối chiếu; thu thiếu sẽ được ghi thành sự cố.',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
          ),
        ],
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            key: const Key('cod_confirmed'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: confirmed,
            onChanged: enabled ? (value) => onConfirmed(value ?? false) : null,
            title: Text(!partial
                ? 'Tôi đã thu đủ ${formatVnd(whole)} tiền mặt'
                : typed.isEmpty
                    ? 'Tôi đã thu đủ số tiền trên bằng tiền mặt'
                    : 'Tôi đã thu ${formatVnd(double.parse(typed))} tiền mặt'),
          ),
        ),
      ],
    );
  }
}

class _TripBanner extends StatelessWidget {
  const _TripBanner({required this.delivery});

  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final attempt = delivery.activeAttempt!;
    final address = delivery.address.fullAddress;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
            child: const Icon(Icons.local_shipping, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${delivery.deliveryNumber} · lần ${attempt.attemptNumber}',
                  style: AppTextStyles.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  delivery.address.recipientName ?? 'Chưa có tên người nhận',
                  style: AppTextStyles.bodyLarge.copyWith(fontWeight: FontWeight.w700),
                ),
                if (address.isNotEmpty)
                  Text(address, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The reasons as large tiles, two per row: one tap, no menu to open on the road.
class _ReasonPicker extends StatelessWidget {
  const _ReasonPicker({required this.selected, required this.enabled, required this.onSelected});

  final String? selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  static const _icons = <String, IconData>{
    'CUSTOMER_ABSENT': Icons.person_off_outlined,
    'UNREACHABLE': Icons.phone_disabled_outlined,
    'CUSTOMER_REFUSED': Icons.do_not_disturb_alt_outlined,
    'DAMAGED': Icons.broken_image_outlined,
    'WEATHER': Icons.thunderstorm_outlined,
    'VEHICLE_ISSUE': Icons.two_wheeler,
    'ADDRESS_ISSUE': Icons.wrong_location_outlined,
    'OTHER': Icons.more_horiz,
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in failureReasonLabels.entries)
              SizedBox(
                width: width,
                child: _ReasonTile(
                  key: ValueKey('reason-${entry.key}'),
                  label: entry.value,
                  icon: _icons[entry.key] ?? Icons.more_horiz,
                  selected: entry.key == selected,
                  onTap: enabled ? () => onSelected(entry.key) : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReasonTile extends StatelessWidget {
  const _ReasonTile({super.key, required this.label, required this.icon, required this.selected, required this.onTap});

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primaryDark : AppColors.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.primaryLight : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? AppColors.primary : AppColors.borderSubtle, width: selected ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(selected ? Icons.check_circle : icon, size: 20, color: selected ? AppColors.primary : color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: selected ? AppColors.primaryDark : AppColors.textPrimary,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line the whole attempt delivered, in the packs the driver counts.
class _CarriedRow extends StatelessWidget {
  const _CarriedRow({required this.line});

  final CarriedLine line;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Icon(Icons.check_circle, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(line.line.productName, style: AppTextStyles.bodyMedium)),
          const SizedBox(width: 8),
          Text('${line.maxPacks} ${line.line.packagingName}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// One line of a partial delivery: how many packs actually arrived, between 0 and what was carried.
class _PackRow extends StatelessWidget {
  const _PackRow({required this.line, required this.value, required this.onChanged});

  final CarriedLine line;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final id = line.line.id;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.line.productName, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  line.reportedBaseQuantity > 0
                      ? 'Mang theo: ${line.maxPacks} ${line.line.packagingName} · giao được ${line.deliverablePacks} (đã báo hư)'
                      : 'Mang theo: ${line.maxPacks} ${line.line.packagingName}',
                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('minus-$id'),
            tooltip: 'Giảm',
            iconSize: 34,
            color: AppColors.primary,
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle),
          ),
          SizedBox(
            width: 36,
            child: Text('$value', textAlign: TextAlign.center, style: AppTextStyles.h3),
          ),
          IconButton(
            key: ValueKey('plus-$id'),
            tooltip: 'Tăng',
            iconSize: 34,
            color: AppColors.primary,
            onPressed: value < line.deliverablePacks ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_circle),
          ),
        ],
      ),
    );
  }
}

/// The attempt is no longer running (someone else ended it, or the store cancelled the trip).
class _AttemptOver extends StatelessWidget {
  const _AttemptOver({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              'Lần giao này không còn chạy nữa. Phiếu đã được cập nhật, bạn quay lại để xem.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onBack, child: const Text('Quay lại phiếu giao')),
          ],
        ),
      ),
    );
  }
}
