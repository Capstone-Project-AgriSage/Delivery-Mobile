import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/labels/status_label.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/vn_time.dart';
import '../../../core/widgets/action_button.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/step_progress.dart';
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
import '../widgets/delivery_mini_map.dart';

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
            // Without the action bar the list runs under the system navigation bar, so it leaves that space itself.
            padding: EdgeInsets.fromLTRB(16, 16, 16,
                16 + (_bottomBar(data) == null ? MediaQuery.paddingOf(context).bottom : 0)),
            children: [
              DeliveryMiniMap(delivery: data.delivery),
              _Header(delivery: data.delivery),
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
              const SizedBox(height: 12),
              _Recipient(
                delivery: data.delivery,
                onCall: () => _open(telUri(data.delivery.address.recipientPhone), failure: 'Không mở được ứng dụng gọi điện.'),
                onMap: () => _open(mapsUri(data.delivery.address), failure: 'Không mở được bản đồ.'),
              ),
              if (data.delivery.payment case final payment? when payment.isCod) ...[
                const SizedBox(height: 12),
                _CodCard(payment: payment),
              ],
              const SizedBox(height: 12),
              _Items(delivery: data.delivery),
              if (data.delivery.exchange case final exchange?) ...[
                const SizedBox(height: 12),
                _ExchangeCard(exchange: exchange, done: data.delivery.status == DeliveryStatus.delivered),
              ],
              if (data.delivery.attempts.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Attempts(attempts: data.delivery.attempts),
              ],
              if (data.incidents.isNotEmpty || data.incidentsFailed) ...[
                const SizedBox(height: 12),
                _Incidents(incidents: data.incidents, failed: data.incidentsFailed),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: detail.valueOrNull == null ? null : _bottomBar(detail.requireValue),
    );
  }

  Widget? _bottomBar(DeliveryDetail detail) {
    final delivery = detail.delivery;
    final lines = carriedLines(delivery, detail.incidents);
    // Goods reported damaged cannot be handed over, so "everything" is no longer an answer.
    final reported = hasReportedGoods(lines);
    final exchange = delivery.exchange != null;
    final content = switch (actionFor(delivery)) {
      DeliveryAction.none => null,
      DeliveryAction.waitForStore => const _Notice(
          icon: Icons.hourglass_top,
          text: 'Chờ cửa hàng bấm Xuất phát. Sau đó bạn mới bắt đầu giao được.',
        ),
      DeliveryAction.start => SizedBox(
          width: double.infinity,
          child: ActionButton(
            label: delivery.attempts.isEmpty ? 'Bắt đầu chuyến giao' : 'Bắt đầu giao lại',
            icon: Icons.local_shipping_outlined,
            busy: _busy,
            onPressed: () => _act(ref.read(deliveryDetailProvider(widget.deliveryId).notifier).startAttempt, done: 'Đã bắt đầu giao.'),
          ),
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
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700),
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
            const SizedBox(height: 8),
            if (reported)
              Padding(
                key: const Key('reported-goods'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  exchange
                      ? 'Hàng mới đã báo hư nên không đổi được.'
                      : canDeliverPart(lines)
                          ? 'Có hàng đã báo hư: chỉ giao phần còn lại.'
                          : 'Hàng mang theo đã báo hư nên không giao được.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning, fontWeight: FontWeight.w700),
                ),
              )
            else ...[
              SizedBox(
                width: double.infinity,
                child: ActionButton(
                  key: const Key('finish-full'),
                  label: exchange ? 'Đã đổi hàng' : 'Giao hết',
                  icon: exchange ? Icons.swap_horiz : Icons.check_circle_outline,
                  onPressed: () => context.push(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.full)),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                // One pack (or none) cannot be split: the driver hands it over or not, so "a part" is not offered.
                if (exchange || canDeliverPart(lines)) ...[
                  Expanded(
                    child: ActionButton(
                      key: const Key('finish-second'),
                      label: delivery.exchange == null ? 'Một phần' : 'Không đổi hàng',
                      filled: false,
                      tone: ActionTone.neutral,
                      height: 50,
                      // An exchange goes all at once or not at all: its second choice is "not exchanged", never a part.
                      onPressed: () => context.push(AppRoutes.deliveryCompletePath(
                          delivery.id, delivery.exchange == null ? AttemptOutcome.partial : AttemptOutcome.refused)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: ActionButton(
                    label: 'Không giao được',
                    filled: false,
                    tone: ActionTone.danger,
                    height: 50,
                    onPressed: () => context.push(AppRoutes.deliveryCompletePath(delivery.id, AttemptOutcome.failed)),
                  ),
                ),
              ],
            ),
          ],
        ),
    };
    if (content == null) return null;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [BoxShadow(color: Color(0x1A000000), blurRadius: 16, offset: Offset(0, -4))],
      ),
      child: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), child: content)),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.icon, this.count, this.collapsible = false});

  final String? title;
  final Widget child;
  final IconData? icon;
  final int? count;
  final bool collapsible;

  @override
  Widget build(BuildContext context) =>
      SectionCard(title: title, icon: icon, count: count, collapsible: collapsible, child: child);
}

class _Header extends StatelessWidget {
  const _Header({required this.delivery});

  final Delivery delivery;

  static const _steps = ['Phân công', 'Xuất phát', 'Đang giao', 'Hoàn tất'];

  /// Where the trip is: the step being done or waited for (every step done once delivered).
  static int? stepOf(Delivery delivery) => switch (delivery.status) {
        DeliveryStatus.draft => 0,
        DeliveryStatus.assigned || DeliveryStatus.retryPending || DeliveryStatus.partiallyDelivered => 1,
        DeliveryStatus.outForDelivery => 2,
        DeliveryStatus.delivered => _steps.length,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final status = labelOf(deliveryStatusLabels, delivery.status);
    final step = stepOf(delivery);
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
          if (step != null) ...[
            const SizedBox(height: 16),
            StepProgress(key: const Key('delivery-progress'), steps: _steps, current: step),
          ],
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
      icon: Icons.person_pin_circle_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(address.recipientName ?? '—', style: AppTextStyles.h4),
                    if (phone != null) ...[
                      const SizedBox(height: 2),
                      InkWell(
                        onTap: onCall,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            phone,
                            style: AppTextStyles.bodyMedium.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (phone != null)
                // A big round button: calling the customer is the most frequent action on the road.
                Material(
                  color: AppColors.primary,
                  shape: const CircleBorder(),
                  child: IconButton(
                    key: const Key('call-recipient'),
                    tooltip: 'Gọi người nhận',
                    onPressed: onCall,
                    iconSize: 26,
                    padding: const EdgeInsets.all(12),
                    icon: const Icon(Icons.phone, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.place, size: 18, color: AppColors.statusError)),
                const SizedBox(width: 8),
                Expanded(child: Text(text.isEmpty ? '—' : text, style: AppTextStyles.bodyMedium)),
              ],
            ),
          ),
          if (mapsUri(address) != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onMap,
                icon: const Icon(Icons.directions, size: 20),
                label: const Text('Mở bản đồ'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
          if (delivery.note != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(10)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.sticky_note_2_outlined, size: 18, color: AppColors.statusWarning),
                  const SizedBox(width: 8),
                  Expanded(child: Text(delivery.note!, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textPrimary))),
                ],
              ),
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
      icon: Icons.inventory_2_outlined,
      count: delivery.items.length,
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

/// COD order: how much cash to collect at the door, and what is already collected and handed in.
class _CodCard extends StatelessWidget {
  const _CodCard({required this.payment});

  final DeliveryPayment payment;

  @override
  Widget build(BuildContext context) {
    final due = payment.amountToCollect;
    Widget row(String label, double value, {Key? key, bool strong = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(child: Text(label, style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary))),
              Text(formatVnd(value),
                  key: key, style: AppTextStyles.bodyMedium.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
            ],
          ),
        );
    return _Card(
      title: 'Thanh toán khi nhận hàng (COD)',
      icon: Icons.payments_outlined,
      child: Column(
        key: const Key('cod-card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: due > 0 ? AppColors.statusWarningSurface : AppColors.statusSuccessSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(due > 0 ? 'Cần thu của khách' : 'Không cần thu thêm',
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                const SizedBox(height: 2),
                Text(
                  formatVnd(due),
                  key: const Key('cod-due'),
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: due > 0 ? AppColors.statusWarning : AppColors.statusSuccess,
                  ),
                ),
                if (due > 0) ...[
                  const SizedBox(height: 4),
                  Text('Thu đủ tiền mặt rồi mới giao hàng.',
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          row('Tổng tiền đơn hàng', payment.orderTotal),
          row('Đã thanh toán', payment.paidAmount),
          row('Giá trị hàng chuyến này', payment.deliveryValue),
          if (payment.cashCollected > 0) ...[
            row('Đã thu chuyến này', payment.cashCollected, key: const Key('cod-collected'), strong: true),
            row('Đã nộp về cửa hàng', payment.cashRemitted),
          ],
          const SizedBox(height: 2),
          Text('Đối soát: ${payment.reconciliationLabel}', style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

/// One-trip exchange at home: the old goods to take back and how the check works, so the driver knows before knocking.
class _ExchangeCard extends StatelessWidget {
  const _ExchangeCard({required this.exchange, required this.done});

  final DeliveryExchange exchange;

  /// The exchange took place: the card is a record now, no longer instructions.
  final bool done;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: done ? 'Đổi hàng — hàng cũ đã nhận lại' : 'Đổi hàng — hàng cũ cần nhận lại',
      icon: Icons.swap_horiz,
      count: exchange.oldItems.length,
      child: Column(
        key: const Key('exchange-card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in exchange.oldItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text(item.productName, style: AppTextStyles.bodyMedium)),
                  const SizedBox(width: 8),
                  Text('${item.quantity} ${item.packagingName}', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          if (!done) ...[
            const SizedBox(height: 4),
            Text(
              'Gọi video cho chủ cửa hàng hoặc nhân viên bán hàng để kiểm tra hàng cũ. Đạt hết thì giao hàng mới và nhận hàng cũ; '
              'có món không đạt thì không đổi và mang hàng mới về.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (exchange.cashAtDoor > 0) ...[
            const SizedBox(height: 6),
            Text(
              done
                  ? 'Đã đưa khách ${formatVnd(exchange.cashAtDoor)} tiền mặt, có chữ ký.'
                  : 'Khi đổi xong: đưa khách ${formatVnd(exchange.cashAtDoor)} tiền mặt và lấy chữ ký.',
              key: const Key('exchange-cash'),
              style: AppTextStyles.bodySmall
                  .copyWith(color: done ? AppColors.textSecondary : AppColors.statusWarning, fontWeight: FontWeight.w700),
            ),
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
      icon: Icons.history,
      count: attempts.length,
      collapsible: true,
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
              textLabelOf(attemptReasonLabels, attempt.failureReasonCode),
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
      icon: Icons.report_gmailerrorred_outlined,
      count: failed ? null : incidents.length,
      collapsible: true,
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
