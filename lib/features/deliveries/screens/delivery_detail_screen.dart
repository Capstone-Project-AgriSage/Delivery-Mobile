import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/labels/status_label.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/utils/vn_time.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../router/app_router.dart';
import '../data/delivery_attempt_logic.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_labels.dart';
import '../data/delivery_models.dart';
import '../data/delivery_rules.dart';
import '../data/position_source.dart';
import '../providers/delivery_detail_providers.dart';
import '../providers/location_tracker.dart';

/// One delivery slip: who and where, what to carry (with lots and expiry dates), what happened on earlier attempts, and
/// the one thing the driver can do next.
class DeliveryDetailScreen extends ConsumerStatefulWidget {
  const DeliveryDetailScreen({super.key, required this.deliveryId});

  final String deliveryId;

  @override
  ConsumerState<DeliveryDetailScreen> createState() => _DeliveryDetailScreenState();
}

class _DeliveryDetailScreenState extends ConsumerState<DeliveryDetailScreen> {
  bool _busy = false;

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.deliveries);
    }
  }

  Future<void> _open(Uri? uri, {required String failure}) async {
    if (uri == null) return;
    final opened = await ref.read(urlOpenerProvider)(uri);
    if (!opened && mounted) _say(failure);
  }

  /// Runs an action on the delivery. A failure is said out loud; when the delivery has changed under the driver's feet
  /// (the store cancelled it, it is no longer theirs) the screen reads it again so it shows what is true now.
  Future<void> _act(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    final controller = ref.read(deliveryDetailProvider(widget.deliveryId).notifier);
    try {
      await action();
      if (mounted && done != null) _say(done);
    } on AppException catch (error) {
      if (!mounted) return;
      _say(error.message);
      if (error.kind == AppErrorKind.notFound || error.kind == AppErrorKind.conflict || error.kind == AppErrorKind.businessRule) {
        await controller.reload();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(deliveryDetailProvider(widget.deliveryId));

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: _back),
        title: Text(detail.valueOrNull?.delivery.deliveryNumber ?? 'Chi tiết phiếu giao'),
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => error is AppException && error.kind == AppErrorKind.notFound
            ? _NotFound(onBack: _back)
            : ErrorRetryView(error: error, onRetry: () => ref.invalidate(deliveryDetailProvider(widget.deliveryId))),
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.read(deliveryDetailProvider(widget.deliveryId).notifier).reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _Header(delivery: data.delivery),
              const SizedBox(height: 12),
              _Recipient(
                delivery: data.delivery,
                onCall: () => _open(telUri(data.delivery.address.recipientPhone), failure: 'Không mở được ứng dụng gọi điện.'),
                onMap: () => _open(mapsUri(data.delivery.address), failure: 'Không mở được bản đồ.'),
              ),
              const SizedBox(height: 12),
              _Items(delivery: data.delivery),
              if (data.delivery.payment != null) ...[
                const SizedBox(height: 12),
                _Notice(icon: Icons.payments_outlined, text: data.delivery.payment!.isCod
                    ? 'COD cần thu: ${data.delivery.payment!.amountToCollect.toStringAsFixed(0)} đ · Đã thanh toán ${data.delivery.payment!.paidAmount.toStringAsFixed(0)} đ'
                    : data.delivery.payment!.settlementType == 'CREDIT' ? 'Mua chịu · Không thu tiền khi giao hàng' : 'Thanh toán trước · Không thu tiền khi giao hàng'),
              ],
              if (data.delivery.attempts.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Attempts(attempts: data.delivery.attempts),
              ],
              if (data.incidents.isNotEmpty || data.incidentsFailed) ...[
                const SizedBox(height: 12),
                _Incidents(incidents: data.incidents, failed: data.incidentsFailed),
              ],
              if (data.delivery.status == DeliveryStatus.delivered) ...[
                const SizedBox(height: 12),
                const _Notice(icon: Icons.check_circle_outline, text: 'Đã hoàn tất giao hàng cho phiếu này.', success: true),
              ],
              if (data.delivery.status == DeliveryStatus.cancelled) ...[
                const SizedBox(height: 12),
                _Notice(
                  icon: Icons.cancel_outlined,
                  text: 'Phiếu đã bị hủy${data.delivery.cancelReason == null ? '' : ' — lý do: ${data.delivery.cancelReason}'}.',
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: detail.valueOrNull == null ? null : _bottomBar(detail.requireValue.delivery),
    );
  }

  Widget? _bottomBar(Delivery delivery) {
    final content = switch (actionFor(delivery)) {
      DeliveryAction.none => null,
      DeliveryAction.waitForStore => const _Notice(
          icon: Icons.hourglass_top,
          text: 'Chờ cửa hàng bấm Xuất phát. Sau đó bạn mới bắt đầu giao được.',
        ),
      DeliveryAction.start => ElevatedButton.icon(
          onPressed: _busy ? null : () => _act(ref.read(deliveryDetailProvider(widget.deliveryId).notifier).startAttempt, done: 'Đã bắt đầu giao.'),
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.local_shipping_outlined),
          label: Text(delivery.attempts.isEmpty ? 'Bắt đầu chuyến giao' : 'Bắt đầu giao lại'),
        ),
      DeliveryAction.finish => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.local_shipping, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đang giao (lần ${delivery.activeAttempt!.attemptNumber}).',
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => context.push(AppRoutes.deliveryIncidentPath(delivery.id)),
                  icon: const Icon(Icons.warning_amber_rounded, size: 18),
                  label: const Text('Báo sự cố'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.statusWarning),
                ),
              ],
            ),
            _LocationSharing(attemptId: delivery.activeAttempt!.id),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => context.push(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.failed)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      foregroundColor: AppColors.statusError,
                      side: const BorderSide(color: AppColors.statusError),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    child: const Text('Không giao được', textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => context.push(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.partial)),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), padding: const EdgeInsets.symmetric(horizontal: 4)),
                    child: const Text('Một phần'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => context.push(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.full)),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 50), padding: const EdgeInsets.symmetric(horizontal: 4)),
                    child: Text(delivery.payment?.isCod == true ? 'Đã giao & thu tiền' : 'Giao thành công'),
                  ),
                ),
              ],
            ),
          ],
        ),
    };
    if (content == null) return null;
    return Container(
      decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.borderSubtle))),
      child: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: content)),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!.toUpperCase(), style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary)),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.delivery});

  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    final status = labelOf(deliveryStatusLabels, delivery.status);
    return _Card(
      title: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(delivery.deliveryNumber, style: AppTextStyles.h4)),
              const SizedBox(width: 8),
              StatusBadge(status),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Đơn gốc: ${delivery.orderNumber} · Hẹn giao: ${delivery.scheduledAt == null ? 'chưa hẹn giờ' : formatVnDateTime(delivery.scheduledAt)}',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Recipient extends StatelessWidget {
  const _Recipient({required this.delivery, required this.onCall, required this.onMap});

  final Delivery delivery;
  final VoidCallback onCall;
  final VoidCallback onMap;

  @override
  Widget build(BuildContext context) {
    final address = delivery.address;
    final phone = address.recipientPhone;
    final text = address.fullAddress;

    return _Card(
      title: 'Người nhận',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  address.recipientName ?? '—',
                  style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (phone != null)
                TextButton.icon(
                  onPressed: onCall,
                  icon: const Icon(Icons.phone_outlined, size: 18),
                  label: Text(phone),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.place_outlined, size: 18, color: AppColors.textMuted)),
              const SizedBox(width: 6),
              Expanded(child: Text(text.isEmpty ? '—' : text, style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary))),
            ],
          ),
          if (mapsUri(address) != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onMap,
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Mở bản đồ'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            ),
          ],
          if (delivery.note != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(8)),
              child: Text(delivery.note!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Items extends StatelessWidget {
  const _Items({required this.delivery});

  final Delivery delivery;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Hàng cần giao',
      child: Column(
        children: [
          for (var i = 0; i < delivery.items.length; i++) ...[
            if (i > 0) const Divider(height: 20),
            _ItemRow(line: delivery.items[i]),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.line});

  final DeliveryLine line;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(line.productName, style: AppTextStyles.bodyMedium)),
            const SizedBox(width: 8),
            Text('${line.plannedQuantity} ${line.packagingName}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Còn phải giao: ${line.remainingQuantity} ${line.packagingName}',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        for (final lot in line.activeAllocations)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Lô ${lot.lotNumber ?? '—'} · HSD ${formatVnDate(lot.expiryDate)}',
              style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}

class _Attempts extends StatelessWidget {
  const _Attempts({required this.attempts});

  final List<DeliveryAttempt> attempts;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Lịch sử các lần giao',
      child: Column(
        children: [
          for (var i = 0; i < attempts.length; i++) ...[
            if (i > 0) const Divider(height: 24),
            _AttemptRow(attempt: attempts[i]),
          ],
        ],
      ),
    );
  }
}

class _AttemptRow extends StatelessWidget {
  const _AttemptRow({required this.attempt});

  final DeliveryAttempt attempt;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text('Lần ${attempt.attemptNumber}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            StatusBadge(labelOf(attemptStatusLabels, attempt.status)),
          ],
        ),
        const SizedBox(height: 4),
        Text(formatVnDateTime(attempt.startedAt), style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
        if (attempt.receiverName != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Người nhận: ${attempt.receiverName}', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          ),
        if (attempt.failureReasonCode != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              textLabelOf(failureReasonLabels, attempt.failureReasonCode),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError),
            ),
          ),
        if (attempt.note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(attempt.note!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          ),
        if (attempt.proofImageUrl != null) ...[
          const SizedBox(height: 8),
          ProofPhoto(url: attempt.proofImageUrl!, label: 'Ảnh bằng chứng lần ${attempt.attemptNumber}'),
        ],
      ],
    );
  }
}

class _Incidents extends StatelessWidget {
  const _Incidents({required this.incidents, required this.failed});

  final List<DeliveryIncident> incidents;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: 'Sự cố đã báo',
      child: failed
          ? Text('Chưa đọc được danh sách sự cố. Kéo xuống để tải lại.', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary))
          : Column(
              children: [
                for (var i = 0; i < incidents.length; i++) ...[
                  if (i > 0) const Divider(height: 24),
                  _IncidentRow(incident: incidents[i]),
                ],
              ],
            ),
    );
  }
}

class _IncidentRow extends StatelessWidget {
  const _IncidentRow({required this.incident});

  final DeliveryIncident incident;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                textLabelOf(failureReasonLabels, incident.incidentType),
                style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            StatusBadge(labelOf(incidentStatusLabels, incident.status)),
          ],
        ),
        const SizedBox(height: 4),
        Text(incident.description, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
        if (incident.reportedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(formatVnDateTime(incident.reportedAt), style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
          ),
        if (!incident.isOpen && incident.resolutionType != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Cửa hàng xử lý: ${textLabelOf(resolutionLabels, incident.resolutionType)}${incident.resolutionNote == null ? '' : ' — ${incident.resolutionNote}'}',
              style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
            ),
          ),
        if (incident.evidenceImageUrl != null) ...[
          const SizedBox(height: 8),
          ProofPhoto(url: incident.evidenceImageUrl!, label: 'Ảnh sự cố'),
        ],
      ],
    );
  }
}

/// A proof photo as a thumbnail; a tap shows it full screen.
class ProofPhoto extends StatelessWidget {
  const ProofPhoto({super.key, required this.url, required this.label});

  final String url;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      image: true,
      child: GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: Stack(
              children: [
                InteractiveViewer(child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain)),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ),
              ],
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CachedNetworkImage(
            imageUrl: url,
            height: 180,
            width: double.infinity,
            fit: BoxFit.cover,
            placeholder: (_, __) => const SizedBox(height: 180, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
            errorWidget: (_, __, ___) => Container(
              height: 80,
              color: AppColors.surfaceSubtle,
              alignment: Alignment.center,
              child: Text('Không tải được ảnh', style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether the store and the customer can see the driver on the map during this attempt (FLOW_2 §9a). Delivering never
/// depends on it: without the permission the driver goes on and only reads why nobody sees them.
class _LocationSharing extends ConsumerWidget {
  const _LocationSharing({required this.attemptId});

  final String attemptId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracking = ref.watch(locationTrackerProvider);
    if (tracking.attemptId != attemptId || tracking.access == null) return const SizedBox.shrink();

    if (tracking.isSharing) {
      return Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 2),
        child: Row(
          children: [
            const Icon(Icons.my_location, size: 16, color: AppColors.statusSuccess),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Đang chia sẻ vị trí với cửa hàng và khách',
                key: const Key('location-sharing'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusSuccess),
              ),
            ),
          ],
        ),
      );
    }

    final text = tracking.access == LocationAccess.serviceOff
        ? 'GPS đang tắt nên cửa hàng và khách không thấy bạn trên bản đồ.'
        : 'Chưa cho phép vị trí nên cửa hàng và khách không thấy bạn trên bản đồ.';
    return Container(
      key: const Key('location-off'),
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          const Icon(Icons.location_off_outlined, size: 18, color: AppColors.statusWarning),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning))),
          TextButton(
            onPressed: () => ref.read(locationTrackerProvider.notifier).allow(),
            style: TextButton.styleFrom(foregroundColor: AppColors.statusWarning),
            child: Text(tracking.access == LocationAccess.serviceOff ? 'Bật GPS' : 'Cho phép'),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.success = false});

  final IconData icon;
  final String text;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final color = success ? AppColors.primary : AppColors.statusWarning;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: success ? AppColors.primaryLight : AppColors.statusWarningSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: color))),
        ],
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              'Không tìm thấy phiếu giao này, hoặc phiếu không được phân công cho bạn.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onBack, child: const Text('Quay lại danh sách')),
          ],
        ),
      ),
    );
  }
}
