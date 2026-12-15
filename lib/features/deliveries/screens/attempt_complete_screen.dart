import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/app_exception.dart';
import '../data/delivery_attempt_logic.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_labels.dart';
import '../data/delivery_models.dart';
import '../data/delivery_repository.dart';
import '../data/proof_photo.dart';
import '../providers/delivery_detail_providers.dart';
import '../widgets/proof_photo_field.dart';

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
  final _codCash = TextEditingController(text: '0');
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

  bool get _needsPhoto => widget.outcome != AttemptOutcome.failed;

  @override
  void initState() {
    super.initState();
    if (_needsPhoto) WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  @override
  void dispose() {
    _codCash.dispose();
    _receiver.dispose();
    _note.dispose();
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

  AttemptDraft _draft(List<CarriedLine> lines) => AttemptDraft(
        outcome: widget.outcome,
        lines: lines,
        packs: _packs,
        receiverName: _receiver.text,
        hasPhoto: _photo != null,
        failureReasonCode: _reason,
        note: _note.text,
      );

  String _doneMessage(String status) => switch (status) {
        DeliveryStatus.delivered => 'Đã giao xong phiếu.',
        DeliveryStatus.partiallyDelivered => 'Đã ghi nhận giao một phần. Cửa hàng sẽ xuất phát lại phần còn lại.',
        _ => 'Đã ghi nhận không giao được. Phiếu chờ cửa hàng xuất phát lại.',
      };

  Future<void> _submit(Delivery delivery, List<CarriedLine> lines) async {
    final attempt = delivery.activeAttempt;
    final draft = _draft(lines);
    if (_busy || attempt == null || !draft.isValid) return;
    final cash = double.tryParse(_codCash.text) ?? -1;
    if (cash < 0 || cash > (delivery.payment?.amountToCollect ?? 0)) { _say('Tiền mặt không hợp lệ hoặc vượt số COD cần thu.'); return; }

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
      final updated = await controller.completeAttempt(attempt.id, draft.toRequest(proofImageUrl: proofUrl).withCodCash(widget.outcome == AttemptOutcome.failed ? 0 : cash));
      if (!mounted) return;
      _say(_doneMessage(updated.status));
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
    } on AppException catch (e) { if (mounted) _say(e.message); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(deliveryDetailProvider(widget.deliveryId));
    final delivery = detail.valueOrNull?.delivery;

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: Text(widget.outcome.title)),
      body: delivery == null
          ? const Center(child: CircularProgressIndicator())
          : delivery.activeAttempt == null
              ? _AttemptOver(onBack: () => context.pop())
              : _form(delivery),
      bottomNavigationBar: delivery == null || delivery.activeAttempt == null ? null : _submitBar(delivery),
    );
  }

  Widget _form(Delivery delivery) {
    final lines = carriedLines(delivery);
    final failed = widget.outcome == AttemptOutcome.failed;
    final partial = widget.outcome == AttemptOutcome.partial;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!failed && delivery.payment?.isCod == true) ...[
          Text('COD còn cần thu: ${delivery.payment!.amountToCollect.toStringAsFixed(0)} đ', style: AppTextStyles.bodyLarge),
          const SizedBox(height: 8),
          TextField(controller: _codCash, keyboardType: TextInputType.number, enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Tiền mặt thực tế đã thu'), onChanged: (_) => setState(() {})),
          TextButton(onPressed: _busy ? null : () => _payCod(delivery), child: const Text('Khách chuyển khoản trực tiếp về cửa hàng (payOS)')),
          TextButton(onPressed: _busy ? null : () => ref.read(deliveryDetailProvider(widget.deliveryId).notifier).reload(), child: const Text('Cập nhật kết quả thanh toán từ hệ thống')),
          const Text('Nếu khách chuyển khoản, để tiền mặt bằng 0. Thu thiếu hoặc giao thiếu: đơn tiếp tục chờ xử lý, không ghi thành mua chịu.'),
          const SizedBox(height: 16),
        ],
        if (!failed) ...[
          Text(
            partial ? 'Nhập số lượng thực tế đã giao cho từng mặt hàng.' : 'Bạn xác nhận đã giao đủ số hàng mang theo:',
            style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          for (final line in lines) ...[
            if (partial)
              _PackRow(
                line: line,
                value: _packs[line.line.id] ?? 0,
                onChanged: (value) => setState(() => _packs[line.line.id] = value),
              )
            else
              _CarriedRow(line: line),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _receiver,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Tên người nhận *', hintText: 'Nhập tên người nhận hàng'),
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
          const SizedBox(height: 16),
        ],
        if (widget.outcome != AttemptOutcome.full) ...[
          DropdownButtonFormField<String>(
            initialValue: _reason,
            isExpanded: true,
            decoration: InputDecoration(labelText: failed ? 'Lý do không giao được *' : 'Lý do phần chưa giao *'),
            items: [
              for (final entry in failureReasonLabels.entries) DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: _busy ? null : (value) => setState(() => _reason = value),
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _note,
          onChanged: (_) => setState(() {}),
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Ghi chú',
            hintText: failed ? 'Mô tả thêm tình huống...' : 'VD: Giao cho người thân...',
          ),
        ),
        if (failed) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
            child: Text(
              'Hàng đã bàn giao cần giữ để giao lại hoặc kiểm nhận khi trả về kho. Phiếu chuyển sang "Chờ giao lại" và cửa hàng sẽ xuất phát lại khi hẹn được khách.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _submitBar(Delivery delivery) {
    final lines = carriedLines(delivery);
    final draft = _draft(lines);
    final failed = widget.outcome == AttemptOutcome.failed;

    return Container(
      decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.borderSubtle))),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // What went wrong sits next to the button, where the driver is looking, not at the end of a long form.
              if (_error != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.statusErrorSurface, borderRadius: BorderRadius.circular(8)),
                  child: Text(_error!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
                )
              else if (draft.problem != null && !_busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(draft.problem!, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: draft.isValid && !_busy ? () => _submit(delivery, lines) : null,
                  style: failed ? ElevatedButton.styleFrom(backgroundColor: AppColors.statusError) : null,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Icon(failed ? Icons.event_repeat : Icons.check_circle_outline),
                  label: Text(failed ? 'Ghi nhận không giao được' : delivery.payment?.isCod == true ? 'Xác nhận đã giao & thu tiền' : 'Xác nhận giao thành công'),
                ),
              ),
            ],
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
    return Row(
      children: [
        Expanded(child: Text(line.line.productName, style: AppTextStyles.bodyMedium)),
        const SizedBox(width: 8),
        Text('${line.maxPacks} ${line.line.packagingName}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
      ],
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.line.productName, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  'Mang theo: ${line.maxPacks} ${line.line.packagingName}',
                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('minus-$id'),
            tooltip: 'Giảm',
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 32,
            child: Text('$value', textAlign: TextAlign.center, style: AppTextStyles.h4),
          ),
          IconButton(
            key: ValueKey('plus-$id'),
            tooltip: 'Tăng',
            onPressed: value < line.maxPacks ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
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
