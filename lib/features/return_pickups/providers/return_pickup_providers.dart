import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/return_pickup_models.dart';
import '../data/return_pickup_repository.dart';

/// The pickups still to do (ASSIGNED), shown above the delivery list.
final openReturnPickupsProvider = FutureProvider.autoDispose<List<ReturnPickupListItem>>((ref) async {
  final page = await ref.watch(returnPickupRepositoryProvider).list(status: ReturnPickupStatus.assigned);
  return page.items;
});

final returnPickupDetailProvider =
    FutureProvider.autoDispose.family<ReturnPickupDetail, String>((ref, id) => ref.watch(returnPickupRepositoryProvider).detail(id));
