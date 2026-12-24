import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/utils/vn_time.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../router/app_router.dart';
import '../../deliveries/data/delivery_repository.dart';
import '../../deliveries/data/delivery_rules.dart';
import '../../deliveries/data/proof_photo.dart';
import '../../deliveries/providers/delivery_detail_providers.dart';
import '../../deliveries/widgets/proof_photo_field.dart';
import '../data/return_pickup_models.dart';
import '../data/return_pickup_repository.dart';
import '../providers/return_pickup_providers.dart';

/// One return pickup (FLOW_4 §6a): where to go, whom to call, what to collect. The driver confirms with a photo of the
/// collected goods, or says why the goods could not be collected. The store then receives the goods at the counter.
class ReturnPickupScreen extends ConsumerStatefulWidget {
  const ReturnPickupScreen({super.key, required this.pickupId});

  final String pickupId;

  @override
  ConsumerState<ReturnPickupScreen> createState() => _ReturnPickupScreenState();
}

class _ReturnPickupScreenState extends ConsumerState<ReturnPickupScreen> {
  PickedPhoto? _photo;
  bool _busy = false;
  String? _error;

  Future<void> _takePhoto() async {
    try {
      final photo = await ref.read(proofPhotoServiceProvider).takePhoto();
      if (photo != null && mounted) setState(() => _photo = photo);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _pickedUp() async {
    final photo = _photo;
    if (photo == null) return;
    await _run(() async {
      final url = await ref.read(deliveryRepositoryProvider).uploadProofPhoto(photo);
      await ref.read(returnPickupRepositoryProvider).pickedUp(widget.pickupId, url);
    }, 'Đã ghi nhận lấy hàng. Mang hàng về cửa hàng để nhân viên nhận.');
  }

  Future<void> _fail() async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _FailReasonDialog());
    if (reason == null || reason.trim().isEmpty) return;
    await _run(() => ref.read(returnPickupRepositoryProvider).fail(widget.pickupId, reason.trim()), 'Đã báo cửa hàng chưa lấy được hàng.');
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(openReturnPickupsProvider);
      ref.invalidate(returnPickupDetailProvider(widget.pickupId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success)));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.deliveries);
      }
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(returnPickupDetailProvider(widget.pickupId));
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: Text(detail.valueOrNull?.summary.isExchange == true ? 'Lấy hàng đổi' : 'Lấy hàng trả')),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorRetryView(error: error, onRetry: () => ref.invalidate(returnPickupDetailProvider(widget.pickupId))),
        data: (pickup) => _body(context, pickup),
      ),
    );
  }

  Widget _body(BuildContext context, ReturnPickupDetail pickup) {
    final s = pickup.summary;
    final phone = telUri(s.contactPhone);
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
      children: [
        _Section(
          children: [
            Row(
              children: [
                Expanded(child: Text(s.returnNumber, style: AppTextStyles.h4)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(8)),
                  child: Text(ReturnPickupStatus.label(s.status), key: const Key('pickup_status'), style: AppTextStyles.labelSmall),
                ),
              ],
            ),
            Text('Đơn ${s.orderNumber} · ${s.customerName}', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            if (s.scheduledAt != null) ...[
              const SizedBox(height: 6),
              Text('Hẹn lấy lúc ${formatVnDateTime(s.scheduledAt)}', style: AppTextStyles.bodyMedium),
            ],
          ],
        ),
        _Section(
          title: 'Người giao hàng',
          children: [
            Text(s.contactName, style: AppTextStyles.bodyLarge),
            if (phone != null)
              TextButton.icon(
                key: const Key('pickup_call'),
                onPressed: () => ref.read(urlOpenerProvider)(phone),
                icon: const Icon(Icons.call),
                label: Text(s.contactPhone),
              ),
            Text(s.fullAddress, style: AppTextStyles.bodyMedium),
            if (pickup.note != null) ...[
              const SizedBox(height: 6),
              Text('Ghi chú: ${pickup.note}', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            ],
          ],
        ),
        _Section(
          title: 'Hàng cần lấy (${pickup.items.length} dòng)',
          children: [
            for (final item in pickup.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(item.productName, style: AppTextStyles.bodyMedium)),
                    Text(item.quantityText, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
        ),
        if (!pickup.isOpen)
          _Section(
            children: [
              if (pickup.pickedUpAt != null) Text('Đã lấy hàng lúc ${formatVnDateTime(pickup.pickedUpAt)}', style: AppTextStyles.bodyMedium),
              if (pickup.failureReason != null) Text('Không lấy được: ${pickup.failureReason}', style: AppTextStyles.bodyMedium),
              if (s.status == ReturnPickupStatus.cancelled) Text('Cửa hàng đã hủy việc lấy hàng này.', style: AppTextStyles.bodyMedium),
            ],
          )
        else ...[
          ProofPhotoField(
            label: 'Ảnh hàng đã lấy',
            required: true,
            photo: _photo,
            enabled: !_busy,
            onTake: _takePhoto,
            onRemove: () => setState(() => _photo = null),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, key: const Key('pickup_error'), style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('pickup_done'),
            onPressed: _busy || _photo == null ? null : _pickedUp,
            icon: const Icon(Icons.check),
            label: const Text('Đã lấy hàng'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('pickup_fail'),
            onPressed: _busy ? null : _fail,
            child: const Text('Không lấy được'),
          ),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(title!, style: AppTextStyles.labelLarge.copyWith(color: AppColors.textSecondary)),
              const SizedBox(height: 6),
            ],
            ...children,
          ],
        ),
      );
}

class _FailReasonDialog extends StatefulWidget {
  const _FailReasonDialog();

  @override
  State<_FailReasonDialog> createState() => _FailReasonDialogState();
}

class _FailReasonDialogState extends State<_FailReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Không lấy được hàng'),
        content: TextField(
          key: const Key('pickup_fail_reason'),
          controller: _controller,
          maxLength: 1000,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ví dụ: khách vắng nhà, hàng chưa sẵn sàng'),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Đóng')),
          FilledButton(
            key: const Key('pickup_fail_send'),
            onPressed: _controller.text.trim().isEmpty ? null : () => Navigator.of(context).pop(_controller.text.trim()),
            child: const Text('Báo cửa hàng'),
          ),
        ],
      );
}
