import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// Ligao City's walkable roads, as the web backend serves them at
/// `GET /api/v1/public/road-network` (backend docs/road-network.md,
/// `format: 1`). Kept on the phone so directions work with no internet.
///
/// Nodes are only where roads meet or end; an edge's bends are its
/// [edgePoints]. Stored in typed arrays (about 8,500 nodes and 10,000
/// edges for Ligao) with a compact adjacency list for routing.
class RoadNetwork {
  RoadNetwork._({
    required this.version,
    required this.attribution,
    required this.scale,
    required this.lat,
    required this.lng,
    required this.edgeFrom,
    required this.edgeTo,
    required this.edgeMetres,
    required this.edgeClass,
    required this.edgeName,
    required this.edgeShape,
    required this.names,
    required this.totalKm,
  }) : _adjStart = Int32List(lat.length + 1),
       _adjEdge = Int32List(edgeFrom.length * 2) {
    _buildAdjacency();
  }

  /// The network's version (the API's ETag, without quotes).
  final String version;
  final String attribution;
  final int scale;

  /// Node latitudes and longitudes in degrees.
  final Float64List lat;
  final Float64List lng;

  final Int32List edgeFrom;
  final Int32List edgeTo;

  /// Length along the road, in metres.
  final Float64List edgeMetres;

  /// 0 main road, 1 local road, 2 path or footway.
  final Uint8List edgeClass;

  /// Index into [names], or -1.
  final Int32List edgeName;

  /// The bends between `from` and `to` as `[dlat, dlng, ...]` in
  /// 1/[scale] degrees from the `from` node; empty for a straight edge.
  final List<Int32List> edgeShape;
  final List<String> names;
  final double totalKm;

  final Int32List _adjStart;
  final Int32List _adjEdge;

  int get nodeCount => lat.length;
  int get edgeCount => edgeFrom.length;

  LatLng nodePoint(int node) => LatLng(lat[node], lng[node]);

  /// The edges touching [node] (both directions: people walk one-way
  /// streets both ways, so `oneway` is never read).
  Iterable<int> edgesAt(int node) sync* {
    for (var i = _adjStart[node]; i < _adjStart[node + 1]; i++) {
      yield _adjEdge[i];
    }
  }

  /// The node at the other end of [edge] from [node].
  int otherEnd(int edge, int node) =>
      edgeFrom[edge] == node ? edgeTo[edge] : edgeFrom[edge];

  String? edgeStreetName(int edge) {
    final i = edgeName[edge];
    return i < 0 || i >= names.length ? null : names[i];
  }

  /// [edge] drawn from its `from` node through each bend to its `to`
  /// node, or the other way round when [forward] is false.
  List<LatLng> edgePoints(int edge, {bool forward = true}) {
    final from = edgeFrom[edge];
    final shape = edgeShape[edge];
    final baseLat = lat[from];
    final baseLng = lng[from];
    final points = <LatLng>[LatLng(baseLat, baseLng)];
    for (var i = 0; i + 1 < shape.length; i += 2) {
      points.add(
        LatLng(baseLat + shape[i] / scale, baseLng + shape[i + 1] / scale),
      );
    }
    points.add(nodePoint(edgeTo[edge]));
    return forward ? points : points.reversed.toList();
  }

  /// The node nearest to a point (straight-line), and how far it is.
  /// Throws a [StateError] on a network with no nodes.
  NearestNode nearestNode(LatLng point) {
    if (nodeCount == 0) throw StateError('The road network has no nodes.');
    // A cheap planar distance picks the candidate; haversine measures it.
    final cosLat = math.cos(point.latitude * math.pi / 180);
    var best = 0;
    var bestScore = double.infinity;
    for (var i = 0; i < nodeCount; i++) {
      final dy = lat[i] - point.latitude;
      final dx = (lng[i] - point.longitude) * cosLat;
      final score = dx * dx + dy * dy;
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return NearestNode(
      node: best,
      metres: haversineMetres(
        point.latitude,
        point.longitude,
        lat[best],
        lng[best],
      ),
    );
  }

  void _buildAdjacency() {
    final degree = Int32List(nodeCount);
    for (var e = 0; e < edgeCount; e++) {
      degree[edgeFrom[e]]++;
      if (edgeTo[e] != edgeFrom[e]) degree[edgeTo[e]]++;
    }
    for (var n = 0; n < nodeCount; n++) {
      _adjStart[n + 1] = _adjStart[n] + degree[n];
    }
    final fill = Int32List.fromList(_adjStart.sublist(0, nodeCount));
    for (var e = 0; e < edgeCount; e++) {
      _adjEdge[fill[edgeFrom[e]]++] = e;
      if (edgeTo[e] != edgeFrom[e]) _adjEdge[fill[edgeTo[e]]++] = e;
    }
  }

  /// Parses the API's JSON text. Throws a [FormatException] when it is
  /// not a `format: 1` road network.
  static RoadNetwork parseString(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The road network is not a JSON object.');
    }
    return parse(decoded);
  }

  /// Parses the decoded API answer (backend docs/road-network.md).
  static RoadNetwork parse(Map<String, dynamic> json) {
    if (json['format'] != 1) {
      throw FormatException(
        'Unsupported road network format: ${json['format']}.',
      );
    }
    final version = json['version'];
    if (version is! String || version.isEmpty) {
      throw const FormatException('The road network has no version.');
    }
    final scale = (json['scale'] as num?)?.toInt() ?? 100000;
    if (scale <= 0) throw const FormatException('Bad road network scale.');

    final rawNodes = json['nodes'];
    if (rawNodes is! List || rawNodes.length.isOdd) {
      throw const FormatException('Road network nodes must be lat/lng pairs.');
    }
    final nodeCount = rawNodes.length ~/ 2;
    final lat = Float64List(nodeCount);
    final lng = Float64List(nodeCount);
    for (var i = 0; i < nodeCount; i++) {
      lat[i] = (rawNodes[2 * i] as num) / scale;
      lng[i] = (rawNodes[2 * i + 1] as num) / scale;
    }

    final rawEdges = json['edges'];
    if (rawEdges is! List) {
      throw const FormatException('The road network has no edges.');
    }
    final edgeCount = rawEdges.length;
    final from = Int32List(edgeCount);
    final to = Int32List(edgeCount);
    final metres = Float64List(edgeCount);
    final cls = Uint8List(edgeCount);
    final name = Int32List(edgeCount);
    final shapes = List<Int32List>.filled(edgeCount, Int32List(0));
    for (var e = 0; e < edgeCount; e++) {
      final edge = rawEdges[e];
      if (edge is! List || edge.length < 3) {
        throw FormatException('Road network edge $e is malformed.');
      }
      final a = (edge[0] as num).toInt();
      final b = (edge[1] as num).toInt();
      if (a < 0 || a >= nodeCount || b < 0 || b >= nodeCount) {
        throw FormatException('Road network edge $e points past the nodes.');
      }
      from[e] = a;
      to[e] = b;
      metres[e] = (edge[2] as num).toDouble();
      cls[e] = edge.length > 4 ? ((edge[4] as num?)?.toInt() ?? 1) : 1;
      name[e] = edge.length > 5 ? ((edge[5] as num?)?.toInt() ?? -1) : -1;
      final shape = edge.length > 6 ? edge[6] : null;
      if (shape is List && shape.length >= 2) {
        shapes[e] = Int32List.fromList([
          for (final v in shape) (v as num).toInt(),
        ]);
      }
    }

    final counts = json['counts'];
    var km = counts is Map ? (counts['km'] as num?)?.toDouble() : null;
    if (km == null) {
      var sum = 0.0;
      for (final m in metres) {
        sum += m;
      }
      km = sum / 1000;
    }

    return RoadNetwork._(
      version: version,
      attribution:
          json['attribution'] as String? ??
          '© OpenStreetMap contributors, ODbL',
      scale: scale,
      lat: lat,
      lng: lng,
      edgeFrom: from,
      edgeTo: to,
      edgeMetres: metres,
      edgeClass: cls,
      edgeName: name,
      edgeShape: shapes,
      names: [
        for (final n in (json['names'] as List? ?? const [])) n.toString(),
      ],
      totalKm: km,
    );
  }
}

class NearestNode {
  const NearestNode({required this.node, required this.metres});

  final int node;

  /// Straight-line distance from the point to the node.
  final double metres;
}

const _earthRadiusMetres = 6371008.8;

/// Great-circle distance in metres.
double haversineMetres(double lat1, double lng1, double lat2, double lng2) {
  const rad = math.pi / 180;
  final dLat = (lat2 - lat1) * rad;
  final dLng = (lng2 - lng1) * rad;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * rad) *
          math.cos(lat2 * rad) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * _earthRadiusMetres * math.asin(math.min(1, math.sqrt(a)));
}
