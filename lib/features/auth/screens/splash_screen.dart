import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/error_retry_view.dart';
import '../providers/auth_providers.dart';

/// Shows the logo while the app restores the sign-in. The router moves on once the session is known; with no network
/// the screen offers "Thử lại" right here.
class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bootstrap = ref.watch(sessionBootstrapProvider);

    return Scaffold(
      backgroundColor: AppColors.primary,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                      child: const Icon(Icons.local_shipping_outlined, size: 52, color: AppColors.primary),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'AgriSage',
                      style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Giao hàng',
                      style: TextStyle(fontSize: 14, color: Colors.white.withValues(alpha: 0.8)),
                    ),
                  ],
                ),
              ),
            ),
            // A fixed-height area under the logo: a spinner while the session is checked, or the error to retry.
            SizedBox(
              height: 260,
              child: bootstrap.hasError
                  ? ErrorRetryView(
                      error: bootstrap.error!,
                      light: true,
                      onRetry: () => ref.invalidate(sessionBootstrapProvider),
                    )
                  : const Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
