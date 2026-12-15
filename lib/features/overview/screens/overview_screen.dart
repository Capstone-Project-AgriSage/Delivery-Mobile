import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/utils/vn_time.dart';
import '../../../core/widgets/action_button.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../../../router/app_router.dart';
import '../../deliveries/providers/delivery_providers.dart';
import '../../deliveries/screens/delivery_list_screen.dart';
import '../../return_pickups/providers/return_pickup_providers.dart';
import '../../return_pickups/widgets/return_pickups_card.dart';

/// The driver's start page: how many trips can be started, how many wait for the store, and today's appointments.
/// A running trip sits on top, one tap away, then the goods to collect for returns and exchanges, so they are not
/// missed on the deliveries tab.
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  static const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'];

  /// `Thứ Sáu, 09/10/2026`: the date in Vietnam, whatever zone the phone is set to.
  static String todayLabel(DateTime now) => '${_weekdays[toVn(now).weekday - 1]}, ${formatVnDate(now)}';

  /// `Xin chào tài xế Lê Văn Tài`. A name that already ends in "Tài xế" (the test accounts are named so) is not
  /// doubled.
  static String greeting(String name) {
    final bare = name.trim().replaceFirst(RegExp(r'\s*tài xế$', caseSensitive: false, unicode: true), '').trim();
    return bare.isEmpty ? 'Xin chào tài xế' : 'Xin chào tài xế $bare';
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(deliveryCountsProvider);
    ref.invalidate(openReturnPickupsProvider);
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
    final toCollect = ref.watch(openReturnPickupsProvider).valueOrNull?.length ?? 0;
    final now = ref.watch(deliveryClockProvider)();
    void openTab(DeliveryTab tab) => context.go('${AppRoutes.deliveries}?tab=${tab.name}');

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Tổng quan'),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: AppTextStyles.h4.copyWith(color: Colors.white),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      body: counts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ErrorRetryView(error: error, onRetry: () => ref.invalidate(deliveryCountsProvider)),
        data: (data) => RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              _Hero(
                date: todayLabel(now),
                name: name,
                toDeliver: data.outForDelivery,
                toCollect: toCollect,
                onOpen: () => openTab(DeliveryTab.pending),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const RunningTripCard(),
                    const ReturnPickupsCard(),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _StatTile(
                              icon: Icons.hourglass_bottom,
                              label: 'Chờ cửa hàng xuất phát',
                              value: data.waitingToDispatch,
                              hint: 'Đã phân công, chờ giao lại hoặc đã giao một phần.',
                              foreground: AppColors.statusWarning,
                              background: AppColors.statusWarningSurface,
                              onTap: () => openTab(DeliveryTab.waiting),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _StatTile(
                              icon: Icons.today_outlined,
                              label: 'Hẹn giao hôm nay',
                              value: data.scheduledToday,
                              hint: 'Có lịch hẹn hôm nay và chưa xong.',
                              foreground: const Color(0xFF1565C0),
                              background: const Color(0xFFE3F2FD),
                              onTap: () => context.go(AppRoutes.deliveries),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The green top of the page: the date, the greeting, and the trips the driver can start now.
class _Hero extends StatelessWidget {
  const _Hero({required this.date, required this.name, required this.toDeliver, required this.onOpen, this.toCollect = 0});

  final String date;
  final String name;
  final int toDeliver;

  /// Return and exchange pickups assigned to the driver and not collected yet.
  final int toCollect;

  /// `Bạn có 2 chuyến cần giao và 1 hàng trả cần lấy.`
  static String summary(int toDeliver, int toCollect) {
    final parts = [
      if (toDeliver > 0) '$toDeliver chuyến cần giao',
      if (toCollect > 0) '$toCollect hàng trả cần lấy',
    ];
    return parts.isEmpty ? 'Hiện chưa có chuyến nào cần giao.' : 'Bạn có ${parts.join(' và ')}.';
  }
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.primaryDark, AppColors.primary],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            date,
            key: const Key('overview-date'),
            style: AppTextStyles.bodySmall.copyWith(color: Colors.white.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 4),
          Text(OverviewScreen.greeting(name), style: AppTextStyles.h3.copyWith(color: Colors.white)),
          const SizedBox(height: 4),
          Text(
            summary(toDeliver, toCollect),
            key: const Key('overview-summary'),
            style: AppTextStyles.bodyMedium.copyWith(color: Colors.white.withValues(alpha: 0.9)),
          ),
          const SizedBox(height: 16),
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(16)),
                          child: const Icon(Icons.local_shipping_outlined, color: AppColors.primary, size: 28),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Chuyến cần giao', style: AppTextStyles.bodyLarge.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(
                                'Cửa hàng đã xuất phát: bạn có thể bắt đầu giao.',
                                style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$toDeliver',
                          style: AppTextStyles.h1.copyWith(color: toDeliver > 0 ? AppColors.primary : AppColors.textMuted),
                        ),
                      ],
                    ),
                    if (toDeliver > 0) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ActionButton(
                          label: 'Xem chuyến cần giao',
                          icon: Icons.arrow_forward,
                          height: 50,
                          onPressed: onOpen,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A half-width count: icon, big number, label and what it means.
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.foreground,
    required this.background,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int value;
  final String hint;
  final Color foreground;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: foreground, size: 22),
                  ),
                  const Spacer(),
                  Text('$value', style: AppTextStyles.h2.copyWith(color: value > 0 ? foreground : AppColors.textMuted)),
                ],
              ),
              const SizedBox(height: 10),
              Text(label, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(hint, style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
