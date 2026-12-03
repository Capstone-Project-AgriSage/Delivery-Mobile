import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/vn_time.dart';
import '../../../router/app_router.dart';
import '../providers/return_pickup_providers.dart';

/// "Hàng trả cần lấy": the returned goods the store asked this driver to collect (FLOW_4 §6a). Nothing is shown when
/// there are none, or when the list cannot be read (the deliveries below still work).
class ReturnPickupsCard extends ConsumerWidget {
  const ReturnPickupsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pickups = ref.watch(openReturnPickupsProvider).valueOrNull ?? const [];
    if (pickups.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('return_pickups_card'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.statusWarningSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.statusWarning.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.assignment_return_outlined, size: 20, color: AppColors.statusWarning),
              const SizedBox(width: 6),
              Text(pickups.any((p) => p.isExchange) ? 'Hàng trả, đổi cần lấy (${pickups.length})' : 'Hàng trả cần lấy (${pickups.length})',
                  style: AppTextStyles.labelLarge.copyWith(color: AppColors.statusWarning)),
            ],
          ),
          const SizedBox(height: 8),
          for (final pickup in pickups)
            InkWell(
              key: Key('return_pickup_${pickup.id}'),
              onTap: () => context.push(AppRoutes.returnPickupPath(pickup.id)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${pickup.contactName} · ${pickup.itemCount} dòng hàng', style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                          if (pickup.isExchange)
                            Text('Đổi hàng: cửa hàng sẽ giao hàng mới sau', key: Key('pickup_exchange_${pickup.id}'),
                                style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
                          Text(pickup.fullAddress, style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
                          if (pickup.scheduledAt != null)
                            Text('Hẹn ${formatVnDateTime(pickup.scheduledAt)}', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.textMuted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
