import 'package:latlong2/latlong.dart';

import '../../evacuation_centers/domain/entities/evacuation_center.dart';
import 'road_network.dart';
import 'walking_route.dart';

/// [centers] (already filtered to places a resident may go) ordered by
/// the walk there along the roads, nearest first, each carrying its
/// [EvacuationCenter.walkingMeters]: the straight-line nearest can be
/// across a river. Centers whose walk is not known (a wrong map
/// location, or no network yet) follow, by straight-line distance.
/// Without a [network] the order is the straight-line one.
List<EvacuationCenter> rankByWalking(
  List<EvacuationCenter> centers, {
  required RoadNetwork? network,
  required LatLng from,
}) {
  final plotted = [
    for (final c in centers)
      if (c.hasCoordinates) c,
  ];
  if (network == null || network.nodeCount == 0 || plotted.isEmpty) {
    return centers;
  }
  final walks = walkingMetresTo(network, from, [
    for (final c in plotted) LatLng(c.latitude!, c.longitude!),
  ]);
  final known = <EvacuationCenter>[];
  final unknown = <EvacuationCenter>[];
  for (var i = 0; i < plotted.length; i++) {
    final w = walks[i];
    if (w == null) {
      unknown.add(plotted[i].copyWithWalking(null));
    } else {
      known.add(plotted[i].copyWithWalking(w));
    }
  }
  known.sort((a, b) => a.walkingMeters!.compareTo(b.walkingMeters!));
  int straight(EvacuationCenter a, EvacuationCenter b) =>
      (a.distanceMeters ?? double.infinity).compareTo(
        b.distanceMeters ?? double.infinity,
      );
  unknown.sort(straight);
  return [...known, ...unknown];
}
