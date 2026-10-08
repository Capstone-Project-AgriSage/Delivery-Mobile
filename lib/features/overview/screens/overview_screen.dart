import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../router/app_router.dart';
import '../../deliveries/providers/delivery_providers.dart';
import '../../deliveries/screens/delivery_list_screen.dart';

/// The driver's start page: how many trips can be started, how many wait for the store, and today's appointments.
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(deliveryCountsProvider);
    try {
      await ref.read(deliveryCountsProvider.future);
    } catch (_) {
      // The page shows its own error.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(sessionUserProvider)?.fullName ?? '';
    final counts = ref.watch(deliveryCountsProvider);

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Tổng quan')),
      body: counts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorRetryView(error: error, onRetry: () => ref.invalidate(deliveryCountsProvider)),
        data: (data) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Text('Xin chào, $name', style: AppTextStyles.h3),
              const SizedBox(height: 4),
              Text(
                data.outForDelivery > 0
                    ? 'Bạn có ${data.outForDelivery} chuyến cần giao.'
                    : 'Hiện chưa có chuyến nào cần giao.',
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              _StatCard(
                icon: Icons.local_shipping_outlined,
                label: 'Chuyến cần giao',
                value: data.outForDelivery,
                hint: 'Cửa hàng đã xuất phát: bạn có thể bắt đầu giao.',
                tone: _Tone.primary,
                onTap: () => context.go('${AppRoutes.deliveries}?tab=${DeliveryTab.pending.name}'),
              ),
              const SizedBox(height: 12),
              _StatCard(
                icon: Icons.hourglass_bottom,
                label: 'Chờ cửa hàng xuất phát',
                value: data.waitingToDispatch,
                hint: 'Đã phân công, chờ giao lại hoặc đã giao một phần.',
                tone: _Tone.warning,
                onTap: () => context.go('${AppRoutes.deliveries}?tab=${DeliveryTab.waiting.name}'),
              ),
              const SizedBox(height: 12),
              _StatCard(
                icon: Icons.today_outlined,
                label: 'Hẹn giao hôm nay',
                value: data.scheduledToday,
                hint: 'Các chuyến có lịch hẹn hôm nay và chưa xong.',
                tone: _Tone.neutral,
                onTap: () => context.go(AppRoutes.deliveries),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Tone { primary, warning, neutral }

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int value;
  final String hint;
  final _Tone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      _Tone.primary => (AppColors.primaryLight, AppColors.primary),
      _Tone.warning => (AppColors.statusWarningSurface, AppColors.statusWarning),
      _Tone.neutral => (AppColors.surfaceSubtle, AppColors.textSecondary),
    };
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
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: foreground, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(hint, style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('$value', style: AppTextStyles.h2.copyWith(color: foreground)),
          ],
        ),
      ),
    );
  }
}
