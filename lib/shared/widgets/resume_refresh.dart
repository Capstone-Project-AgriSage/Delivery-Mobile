import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_provider.dart';
import '../../features/deliveries/providers/delivery_detail_providers.dart';
import '../../features/deliveries/providers/delivery_providers.dart';
import '../../features/deliveries/providers/location_tracker.dart';

/// Reads the deliveries again whenever the driver comes back to the app: from the phone dialler, from the map, from the
/// camera, or after a while in the pocket. The store may have sent a trip out, cancelled one or changed a lot in the
/// meantime, and the driver should not have to know to pull down.
class ResumeRefresh extends ConsumerStatefulWidget {
  const ResumeRefresh({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ResumeRefresh> createState() => _ResumeRefreshState();
}

class _ResumeRefreshState extends ConsumerState<ResumeRefresh> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A trip that was running when the app was closed shares its position again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(locationTrackerProvider.notifier).resume();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!ref.read(sessionManagerProvider).isSignedIn) return;

    // Only what somebody has opened is refreshed (invalidating a provider nobody read would start it for nothing), and
    // what is on screen keeps showing its old content until the new one arrives.
    if (ref.exists(deliveryCountsProvider)) ref.invalidate(deliveryCountsProvider);
    ref.invalidate(deliveryListProvider);
    ref.invalidate(deliveryDetailProvider);
    // Back from the settings after allowing the location, or after the app was in the background for long.
    ref.read(locationTrackerProvider.notifier).resume();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
