import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_repository.dart';
import '../data/location_sample.dart';

/// The map background; tests replace it with blank tiles so a map never reaches the network.
final mapTileProviderProvider = Provider<TileProvider>((ref) => NetworkTileProvider());

/// The route of the running attempt (FLOW_2 §9a), read again by the map while it is shown.
final attemptRouteProvider = FutureProvider.autoDispose
    .family<List<LocationSample>, ({String deliveryId, String attemptId})>(
        (ref, key) => ref.watch(deliveryRepositoryProvider).route(key.deliveryId, key.attemptId));

/// A small map on the delivery slip: the address (red) and, while the driver's attempt runs, where the driver is
/// (green) and the way they came (blue). Hidden when there is nothing to place on it.
///
/// Like every AgriSage map it stays in the store's region: the Mekong Delta and Ho Chi Minh City, never zoomed out past
/// a province, and no tile outside it is loaded, so OpenStreetMap's disputed island labels never show (FLOW_2 §9a).
class DeliveryMiniMap extends ConsumerStatefulWidget {
  const DeliveryMiniMap({super.key, required this.delivery});

  final Delivery delivery;

  static const refreshEvery = Duration(seconds: 15);
  static final storeRegion = LatLngBounds(const LatLng(8.3, 103.8), const LatLng(11.8, 107.2));
  static const minMapZoom = 9.0;

  @override
  ConsumerState<DeliveryMiniMap> createState() => _DeliveryMiniMapState();
}

class _DeliveryMiniMapState extends ConsumerState<DeliveryMiniMap> {
  Timer? _timer;

  ({String deliveryId, String attemptId})? get _key {
    final attempt = widget.delivery.activeAttempt;
    return attempt == null ? null : (deliveryId: widget.delivery.id, attemptId: attempt.id);
  }

  @override
  void initState() {
    super.initState();
    // The route is read again only while an attempt runs and the slip is on screen.
    _timer = Timer.periodic(DeliveryMiniMap.refreshEvery, (_) {
      final key = _key;
      if (key != null) ref.invalidate(attemptRouteProvider(key));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    final route =
        key == null ? const <LocationSample>[] : (ref.watch(attemptRouteProvider(key)).valueOrNull ?? const []);
    final address = widget.delivery.address;
    final destination = address.hasCoordinates ? LatLng(address.latitude!, address.longitude!) : null;
    final line = [for (final p in route) LatLng(p.latitude, p.longitude)];
    final driver = line.isEmpty ? null : line.last;
    if (destination == null && driver == null) return const SizedBox.shrink();

    final points = [if (driver != null) driver, if (destination != null) destination, ...line];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        key: const Key('delivery-mini-map'),
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: 190,
          child: Stack(
            children: [
              FlutterMap(
                // A new camera once the first position arrives.
                key: ValueKey('mini-map-${driver != null}'),
                options: MapOptions(
                  initialCenter: points.first,
                  initialZoom: 15,
                  initialCameraFit: points.length < 2
                      ? null
                      : CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(36), maxZoom: 16),
                  minZoom: DeliveryMiniMap.minMapZoom,
                  cameraConstraint: CameraConstraint.contain(bounds: DeliveryMiniMap.storeRegion),
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'vn.agrisage.delivery',
                    tileBounds: DeliveryMiniMap.storeRegion,
                    tileProvider: ref.watch(mapTileProviderProvider),
                  ),
                  if (line.length > 1)
                    PolylineLayer(polylines: [Polyline(points: line, color: const Color(0xFF2563EB), strokeWidth: 4)]),
                  CircleLayer(circles: [
                    if (destination != null)
                      CircleMarker(
                        point: destination,
                        radius: 8,
                        color: const Color(0xFFEF4444),
                        borderColor: const Color(0xFF991B1B),
                        borderStrokeWidth: 2,
                      ),
                    if (driver != null)
                      CircleMarker(
                        point: driver,
                        radius: 9,
                        color: const Color(0xFF22C55E),
                        borderColor: const Color(0xFF166534),
                        borderStrokeWidth: 2.5,
                      ),
                  ]),
                  const SimpleAttributionWidget(source: Text('OpenStreetMap')),
                ],
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (driver != null) ...[
                        const _Legend(color: Color(0xFF22C55E), label: 'Bạn'),
                        const SizedBox(width: 10),
                      ],
                      if (destination != null) const _Legend(color: Color(0xFFEF4444), label: 'Điểm giao'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }
}
