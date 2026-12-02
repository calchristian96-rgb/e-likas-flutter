import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import '../../../../app/theme/sheet_tokens.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../../../barangay_status/data/barangay_outlines.dart';
import '../../../directions/domain/road_network.dart';
import '../../../directions/presentation/offline_map_providers.dart';
import 'basemap_style.dart';
import 'map_base_layer.dart';

/// Which map is drawn under everything else.
enum BaseMapSource {
  /// The usual online tiles (street or satellite).
  onlineTiles,

  /// The Ligao basemap file on the phone (Protomaps vector tiles).
  offlineBasemap,

  /// No internet and no basemap yet: the road network's edges and the
  /// barangay outlines, drawn on map paper.
  roadsAndOutlines,
}

/// Online: the current tile layer. Offline: the basemap file when it is
/// on the phone, else the road network and barangay outlines.
/// Satellite imagery is online only, like before.
BaseMapSource chooseBaseMapSource({
  required bool online,
  required bool hasBasemap,
}) {
  if (online) return BaseMapSource.onlineTiles;
  return hasBasemap
      ? BaseMapSource.offlineBasemap
      : BaseMapSource.roadsAndOutlines;
}

/// The attribution every map with Ligao's offline data shows.
const offlineMapAttribution =
    '© OpenStreetMap contributors, Natural Earth; Protomaps';

/// The PMTiles archive, opened once and re-opened when a new basemap
/// replaces the file; the old one is closed.
final _basemapProviderFor = FutureProvider.autoDispose
    .family<VectorTileProvider?, String>((ref, path) async {
      // A new download (same path) invalidates this.
      ref.watch(basemapFileProvider);
      try {
        final provider = await PmTilesVectorTileProvider.fromSource(path);
        ref.onDispose(() => provider.archive.close());
        return provider;
      } catch (_) {
        return null;
      }
    });

/// The base map layer for the resident map, the directions map and the
/// staff location picker. Put it first in `FlutterMap.children`.
class SheetBaseMap extends ConsumerWidget {
  const SheetBaseMap({super.key, this.baseLayer = MapBaseLayer.street});

  final MapBaseLayer baseLayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(connectivityStatusProvider).value ?? false;
    final basemap = ref.watch(basemapFileProvider).value;
    final source = chooseBaseMapSource(
      online: online,
      hasBasemap: basemap != null,
    );
    switch (source) {
      case BaseMapSource.onlineTiles:
        return mapBaseTileLayer(baseLayer);
      case BaseMapSource.offlineBasemap:
        return OfflineBasemapLayer(file: basemap!);
      case BaseMapSource.roadsAndOutlines:
        return const RoadsAndOutlinesLayer();
    }
  }
}

/// The basemap file drawn in the Map Sheet palette (night version in
/// dark mode). Zoom 15 is the most detailed level; it is drawn larger
/// beyond that. Falls back to the roads and outlines if the file cannot
/// be opened.
class OfflineBasemapLayer extends ConsumerWidget {
  const OfflineBasemapLayer({super.key, required this.file});

  final File file;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.watch(_basemapProviderFor(file.path));
    final tiles = provider.value;
    if (provider.isLoading) return const SizedBox.shrink();
    if (tiles == null) return const RoadsAndOutlinesLayer();
    final night = Theme.of(context).brightness == Brightness.dark;
    return VectorTileLayer(
      key: ValueKey('basemap-${file.path}-$night'),
      theme: basemapTheme(night: night),
      tileProviders: TileProviders({basemapSource: tiles}),
      maximumZoom: 19,
    );
  }
}

/// No basemap yet: the walkable roads (main roads thicker) and the
/// barangay outlines, so the map is never empty offline.
class RoadsAndOutlinesLayer extends ConsumerWidget {
  const RoadsAndOutlinesLayer({super.key, this.network, this.outlines});

  /// For a test render; otherwise read from the providers.
  final RoadNetwork? network;
  final List<BarangayOutline>? outlines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roads = network ?? ref.watch(roadNetworkProvider).value;
    final rings = outlines ?? ref.watch(barangayOutlinesProvider).value;
    final night = Theme.of(context).brightness == Brightness.dark;
    final ground = night ? Sheet.nightGround : Sheet.paper;
    final outline = night ? Sheet.nightRule : Sheet.ink3;
    final mainRoad = night ? Sheet.nightText2 : Sheet.ink2;
    final localRoad = night ? Sheet.nightText3 : Sheet.ink3;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: ground),
        if (rings != null && rings.isNotEmpty)
          PolygonLayer(
            simplificationTolerance: 0.5,
            polygons: [
              for (final o in rings)
                if (o.rings.isNotEmpty)
                  Polygon(
                    points: o.rings.first,
                    color: Colors.transparent,
                    borderColor: outline,
                    borderStrokeWidth: 1,
                    pattern: StrokePattern.dashed(segments: const [6, 4]),
                  ),
            ],
          ),
        if (roads != null)
          PolylineLayer(
            simplificationTolerance: 0.4,
            polylines: roadNetworkPolylines(
              roads,
              mainRoad: mainRoad,
              localRoad: localRoad,
            ),
          ),
      ],
    );
  }
}

final _polylineCache = Expando<Map<int, List<Polyline>>>();

/// Every edge of [network] as a line: main roads thicker, paths
/// thinnest. Built once per network and colour pair (about 10,000
/// lines for Ligao).
List<Polyline> roadNetworkPolylines(
  RoadNetwork network, {
  required Color mainRoad,
  required Color localRoad,
}) {
  final cache = _polylineCache[network] ??= {};
  return cache[Object.hash(mainRoad, localRoad)] ??= [
    for (var e = 0; e < network.edgeCount; e++)
      Polyline(
        points: network.edgePoints(e),
        color: network.edgeClass[e] == 0 ? mainRoad : localRoad,
        strokeWidth: switch (network.edgeClass[e]) {
          0 => 2.4,
          1 => 1.2,
          _ => 0.7,
        },
      ),
  ];
}
