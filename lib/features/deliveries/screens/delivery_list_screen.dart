import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/labels/status_label.dart';
import '../../../core/utils/vn_time.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../router/app_router.dart';
import '../data/delivery_labels.dart';
import '../data/delivery_models.dart';
import '../providers/delivery_providers.dart';

/// The three lists of the driver, after FE_GUIDE_FLOW_2 §D1.
enum DeliveryTab {
  /// The store has sent the trip out: the driver can start it.
  pending('Cần giao'),

  /// Assigned, to be redelivered or partly delivered: waiting for the store to press "Xuất phát".
  waiting('Chờ xuất phát'),
  done('Đã giao');

  const DeliveryTab(this.label);

  final String label;

  static DeliveryTab fromName(String? name) => values.firstWhere((t) => t.name == name, orElse: () => pending);
}

/// The statuses a "waiting" trip can have, one chip each because the server filters by one status at a time.
const _waitingStatuses = [
  (DeliveryStatus.assigned, 'Đã phân công'),
  (DeliveryStatus.retryPending, 'Chờ giao lại'),
  (DeliveryStatus.partiallyDelivered, 'Giao một phần'),
];

class DeliveryListScreen extends ConsumerStatefulWidget {
  const DeliveryListScreen({super.key, this.initialTab = DeliveryTab.pending});

  final DeliveryTab initialTab;

  @override
  ConsumerState<DeliveryListScreen> createState() => _DeliveryListScreenState();
}

class _DeliveryListScreenState extends ConsumerState<DeliveryListScreen> {
  static const _searchDelay = Duration(milliseconds: 400);

  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  Timer? _debounce;
  late DeliveryTab _tab = widget.initialTab;
  String _waitingStatus = DeliveryStatus.assigned;
  String _search = '';

  String get _status => switch (_tab) {
        DeliveryTab.pending => DeliveryStatus.outForDelivery,
        DeliveryTab.waiting => _waitingStatus,
        DeliveryTab.done => DeliveryStatus.delivered,
      };

  DeliveryQuery get _query => DeliveryQuery(status: _status, search: _search);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.extentAfter < 400) {
        ref.read(deliveryListProvider(_query).notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(_searchDelay, () {
      if (mounted && text.trim() != _search) setState(() => _search = text.trim());
    });
  }

  Future<void> _refresh() async {
    ref.invalidate(deliveryCountsProvider);
    ref.invalidate(deliveryListProvider(_query));
    try {
      await ref.read(deliveryListProvider(_query).future);
    } catch (_) {
      // The list shows its own error; the pull-to-refresh spinner just ends.
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(deliveryListProvider(_query));
    final counts = ref.watch(deliveryCountsProvider).valueOrNull;

    int? tabCount(DeliveryTab tab) => switch (tab) {
          DeliveryTab.pending => counts?.outForDelivery,
          DeliveryTab.waiting => counts?.waitingToDispatch,
          DeliveryTab.done => null,
        };

    int? waitingCount(String status) => switch (status) {
          DeliveryStatus.assigned => counts?.assigned,
          DeliveryStatus.retryPending => counts?.retryPending,
          DeliveryStatus.partiallyDelivered => counts?.partiallyDelivered,
          _ => null,
        };

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Đơn giao')),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    for (final tab in DeliveryTab.values) ...[
                      // Wider for the longer label, so "Chờ xuất phát" and its count are not cut off.
                      Expanded(
                        flex: tab.label.length + 4,
                        child: _Pill(
                          label: tab.label,
                          count: tabCount(tab),
                          selected: tab == _tab,
                          onTap: () => setState(() => _tab = tab),
                        ),
                      ),
                      if (tab != DeliveryTab.values.last) const SizedBox(width: 8),
                    ],
                  ],
                ),
                if (_tab == DeliveryTab.waiting) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (status, label) in _waitingStatuses) ...[
                          _Pill(
                            label: label,
                            count: waitingCount(status),
                            selected: status == _waitingStatus,
                            compact: true,
                            onTap: () => setState(() => _waitingStatus = status),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Tìm mã phiếu, mã đơn, tên hoặc số điện thoại người nhận',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              _debounce?.cancel();
                              setState(() => _search = '');
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (_tab == DeliveryTab.waiting)
            Container(
              width: double.infinity,
              color: AppColors.statusWarningSurface,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Các chuyến này chờ cửa hàng bấm Xuất phát. Khi đó chúng chuyển sang mục "Cần giao".',
                style: AppTextStyles.caption.copyWith(color: AppColors.statusWarning),
              ),
            ),
          Expanded(
            child: list.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ErrorRetryView(error: error, onRetry: () => ref.invalidate(deliveryListProvider(_query))),
              data: (state) {
                if (state.items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 320,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.local_shipping_outlined, size: 48, color: AppColors.textMuted),
                                const SizedBox(height: 12),
                                Text(
                                  _search.isEmpty ? 'Không có phiếu giao nào trong mục này' : 'Không tìm thấy phiếu giao phù hợp',
                                  style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.separated(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: state.items.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      if (index == state.items.length) {
                        return _Footer(
                          loading: state.loadingMore,
                          error: state.moreError?.message,
                          onRetry: () => ref.read(deliveryListProvider(_query).notifier).loadMore(),
                        );
                      }
                      final item = state.items[index];
                      return DeliveryCard(delivery: item, onTap: () => context.push(AppRoutes.deliveryDetailPath(item.id)));
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap, this.count, this.compact = false});

  final String label;
  final int? count;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : AppColors.textSecondary;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 8, vertical: compact ? 7 : 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryDark : Colors.white,
          border: Border.all(color: selected ? AppColors.primaryDark : AppColors.borderSubtle),
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(color: foreground, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected ? Colors.white.withValues(alpha: 0.25) : AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: foreground)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One delivery slip in the list.
class DeliveryCard extends StatelessWidget {
  const DeliveryCard({super.key, required this.delivery, this.onTap});

  final DeliveryListItem delivery;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final status = labelOf(deliveryStatusLabels, delivery.status);
    final when = delivery.status == DeliveryStatus.delivered && delivery.completedAt != null
        ? 'Đã giao: ${formatVnDateTime(delivery.completedAt)}'
        : delivery.scheduledAt != null
            ? 'Hẹn giao: ${formatVnDateTime(delivery.scheduledAt)}'
            : 'Chưa hẹn giờ';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(delivery.deliveryNumber, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700))),
                const SizedBox(width: 8),
                StatusBadge(status),
              ],
            ),
            const SizedBox(height: 10),
            _Line(icon: Icons.person_outline, text: delivery.recipientName ?? 'Chưa có tên người nhận'),
            if (delivery.province != null && delivery.province!.isNotEmpty) ...[
              const SizedBox(height: 4),
              _Line(icon: Icons.place_outlined, text: delivery.province!),
            ],
            const SizedBox(height: 4),
            _Line(icon: Icons.schedule, text: when),
            const SizedBox(height: 8),
            Text(
              '${delivery.itemCount} mặt hàng · Đơn ${delivery.orderNumber}',
              style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.textMuted),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary))),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.loading, required this.error, required this.onRetry});

  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Text(error!, textAlign: TextAlign.center, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
            TextButton(onPressed: onRetry, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
