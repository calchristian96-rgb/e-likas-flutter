import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/error/result.dart';
import '../../barangay_status/data/barangay_outlines.dart';
import '../../barangay_status/domain/barangay_status.dart';
import '../../barangay_status/presentation/barangay_status_providers.dart';
import '../../barangay_status/presentation/resident_area.dart';
import '../../evacuation_centers/domain/entities/evacuation_center.dart';
import '../../evacuation_centers/presentation/providers/evacuation_centers_provider.dart';
import '../domain/road_network.dart';
import '../domain/walking_route.dart';
import 'offline_map_providers.dart';

/// Where a walking route starts.
enum DirectionsStartKind {
  /// The phone's location.
  gps,

  /// No location: the middle of the barangay the resident picked.
  barangay,
}

class DirectionsStart {
  const DirectionsStart({
    required this.point,
    required this.kind,
    this.barangayName,
  });

  final LatLng point;
  final DirectionsStartKind kind;
  final String? barangayName;
}

/// The area-weighted middle of a ring (the plain average of its points
/// for a degenerate one).
LatLng ringCentroid(List<LatLng> ring) {
  if (ring.isEmpty) throw ArgumentError('An empty ring has no middle.');
  var area = 0.0;
  var cx = 0.0;
  var cy = 0.0;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[j];
    final b = ring[i];
    final cross = a.longitude * b.latitude - b.longitude * a.latitude;
    area += cross;
    cx += (a.longitude + b.longitude) * cross;
    cy += (a.latitude + b.latitude) * cross;
  }
  if (area.abs() < 1e-12) {
    var lat = 0.0;
    var lng = 0.0;
    for (final p in ring) {
      lat += p.latitude;
      lng += p.longitude;
    }
    return LatLng(lat / ring.length, lng / ring.length);
  }
  area /= 2;
  return LatLng(cy / (6 * area), cx / (6 * area));
}

String _plainName(String s) =>
    s.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim().toLowerCase();

/// The start of a route: the phone's location, else the middle of the
/// barangay the resident picked, else null (ask for the location).
final directionsStartProvider = FutureProvider<DirectionsStart?>((ref) async {
  final position = await ref.watch(residentPositionProvider.future);
  if (position is Success<LatLng>) {
    return DirectionsStart(
      point: position.value,
      kind: DirectionsStartKind.gps,
    );
  }
  final own = ref.watch(residentBarangayProvider);
  if (own == null) return null;
  final outlines = await ref.watch(barangayOutlinesProvider.future);
  BarangayStatusBoard? board;
  try {
    board = await ref.watch(barangayStatusBoardProvider.future);
  } catch (_) {
    // Offline with nothing saved: matched by name below.
  }
  final psgc = board?.byId(own.id)?.psgcCode;
  BarangayOutline? outline;
  for (final o in outlines) {
    if ((psgc != null && o.psgcCode == psgc) ||
        _plainName(o.name) == _plainName(own.name)) {
      outline = o;
      break;
    }
  }
  if (outline == null || outline.rings.isEmpty) return null;
  return DirectionsStart(
    point: ringCentroid(outline.rings.first),
    kind: DirectionsStartKind.barangay,
    barangayName: own.name,
  );
});

/// Everything the directions screen shows for one center.
class DirectionsView {
  const DirectionsView({
    required this.center,
    this.start,
    this.network,
    this.plan,
  });

  final EvacuationCenter center;
  final DirectionsStart? start;

  /// Null before the road network was ever downloaded.
  final RoadNetwork? network;

  /// Null when there is nothing to plan (no network, no map location,
  /// or no start and the center's pin looks fine).
  final WalkPlan? plan;
}

/// Works out the walk to [DirectionsView.center] on the phone (a few
/// milliseconds for Ligao), with no internet once the network is saved.
DirectionsView buildDirectionsView({
  required EvacuationCenter center,
  required RoadNetwork? network,
  required DirectionsStart? start,
}) {
  WalkPlan? plan;
  if (network != null && network.nodeCount > 0 && center.hasCoordinates) {
    final target = LatLng(center.latitude!, center.longitude!);
    if (start != null) {
      plan = planWalk(network, start.point, target);
    } else {
      final snapped = network.nearestNode(target);
      if (snapped.metres > wrongPinMetres) {
        plan = CenterPinLooksWrong(snapped.metres);
      }
    }
  }
  return DirectionsView(
    center: center,
    start: start,
    network: network,
    plan: plan,
  );
}

/// The directions for one center; null when no center has that id.
final directionsProvider = FutureProvider.autoDispose
    .family<DirectionsView?, int>((ref, centerId) async {
      final center = await ref.watch(centerByIdProvider(centerId).future);
      if (center == null) return null;
      RoadNetwork? network;
      try {
        network = await ref.watch(roadNetworkProvider.future);
      } catch (_) {}
      DirectionsStart? start;
      try {
        start = await ref.watch(directionsStartProvider.future);
      } catch (_) {}
      return buildDirectionsView(
        center: center,
        network: network,
        start: start,
      );
    });
