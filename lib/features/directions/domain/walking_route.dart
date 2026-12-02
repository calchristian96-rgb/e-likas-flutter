import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'road_network.dart';

/// Walking pace: about 4 km/h (backend docs/road-network.md).
const walkingMetresPerMinute = 75.0;

/// A center farther than this from every road node has a wrong map
/// location: no route is drawn to it.
const wrongPinMetres = 2000.0;

/// Whole minutes on foot for [metres], rounded up (0 only for 0 m).
int walkingMinutes(double metres) =>
    metres <= 0 ? 0 : (metres / walkingMetresPerMinute).ceil();

/// A path along the roads between two nodes.
class RoadPath {
  const RoadPath({
    required this.nodes,
    required this.edges,
    required this.metres,
  });

  /// From the start node to the goal node.
  final List<int> nodes;

  /// `edges[i]` joins `nodes[i]` and `nodes[i + 1]`.
  final List<int> edges;
  final double metres;
}

/// A* from [start] to [goal] over every edge in both directions
/// (`oneway` is for vehicles: people walk it both ways). Cost is the
/// edge's metres; the heuristic is the straight-line (haversine)
/// distance to [goal]. Null when [goal] cannot be reached.
RoadPath? shortestRoadPath(RoadNetwork network, int start, int goal) {
  final n = network.nodeCount;
  if (start < 0 || start >= n || goal < 0 || goal >= n) return null;
  if (start == goal) {
    return RoadPath(nodes: [start], edges: const [], metres: 0);
  }
  final goalLat = network.lat[goal];
  final goalLng = network.lng[goal];
  // Edge lengths are whole metres: a hair under the straight line keeps
  // the heuristic from ever overestimating.
  double h(int node) =>
      haversineMetres(network.lat[node], network.lng[node], goalLat, goalLng) *
      0.999;

  final g = Float64List(n)..fillRange(0, n, double.infinity);
  final viaEdge = Int32List(n)..fillRange(0, n, -1);
  final closed = Uint8List(n);
  final open = _MinHeap();
  g[start] = 0;
  open.push(h(start), start);

  while (open.isNotEmpty) {
    final node = open.pop();
    if (closed[node] == 1) continue;
    if (node == goal) break;
    closed[node] = 1;
    final gNode = g[node];
    for (final edge in network.edgesAt(node)) {
      final next = network.otherEnd(edge, node);
      if (closed[next] == 1) continue;
      final tentative = gNode + network.edgeMetres[edge];
      if (tentative < g[next]) {
        g[next] = tentative;
        viaEdge[next] = edge;
        open.push(tentative + h(next), next);
      }
    }
  }
  if (g[goal] == double.infinity) return null;

  final nodes = <int>[goal];
  final edges = <int>[];
  var node = goal;
  while (node != start) {
    final edge = viaEdge[node];
    edges.add(edge);
    node = network.otherEnd(edge, node);
    nodes.add(node);
  }
  return RoadPath(
    nodes: nodes.reversed.toList(),
    edges: edges.reversed.toList(),
    metres: g[goal],
  );
}

/// Road distance from [start] to each of [targets] (Dijkstra, stopping
/// once every target is settled). Unreachable targets are left out.
Map<int, double> roadDistancesFrom(
  RoadNetwork network,
  int start,
  Set<int> targets,
) {
  final n = network.nodeCount;
  final result = <int, double>{};
  if (start < 0 || start >= n || targets.isEmpty) return result;
  final remaining = {...targets};
  final dist = Float64List(n)..fillRange(0, n, double.infinity);
  final closed = Uint8List(n);
  final open = _MinHeap();
  dist[start] = 0;
  open.push(0, start);
  while (open.isNotEmpty && remaining.isNotEmpty) {
    final node = open.pop();
    if (closed[node] == 1) continue;
    closed[node] = 1;
    if (remaining.remove(node)) result[node] = dist[node];
    for (final edge in network.edgesAt(node)) {
      final next = network.otherEnd(edge, node);
      if (closed[next] == 1) continue;
      final d = dist[node] + network.edgeMetres[edge];
      if (d < dist[next]) {
        dist[next] = d;
        open.push(d, next);
      }
    }
  }
  return result;
}

/// What the app can say about walking from one point to a center.
sealed class WalkPlan {
  const WalkPlan();
}

/// A route along the roads.
class WalkRoute extends WalkPlan {
  const WalkRoute({
    required this.start,
    required this.center,
    required this.roadPoints,
    required this.roadPath,
    required this.roadMetres,
    required this.toRoadMetres,
    required this.fromRoadMetres,
    required this.streetNames,
  });

  final LatLng start;
  final LatLng center;

  /// The road part to draw: from the start's road node along each
  /// edge's shape to the center's road node.
  final List<LatLng> roadPoints;
  final RoadPath roadPath;
  final double roadMetres;

  /// Straight walk from the start to the nearest road node.
  final double toRoadMetres;

  /// Straight walk from the center's nearest road node to the center.
  final double fromRoadMetres;

  /// Named roads along the way, in order, each once.
  final List<String> streetNames;

  /// The whole line: start, the road part, the center.
  List<LatLng> get points => _withoutRepeats([start, ...roadPoints, center]);

  double get totalMetres => toRoadMetres + roadMetres + fromRoadMetres;
  int get minutes => walkingMinutes(totalMetres);
}

/// The center is more than [wrongPinMetres] from every road node: its
/// map location is wrong, so no route.
class CenterPinLooksWrong extends WalkPlan {
  const CenterPinLooksWrong(this.metresFromRoad);

  final double metresFromRoad;
}

/// The start is more than [wrongPinMetres] from every road node (the
/// phone is outside Ligao).
class StartFarFromRoads extends WalkPlan {
  const StartFarFromRoads(this.metresFromRoad);

  final double metresFromRoad;
}

/// The two road nodes are not connected (cannot happen with the
/// backend's network, which keeps only its largest connected part).
class NoRoadConnection extends WalkPlan {
  const NoRoadConnection();
}

/// Snaps [start] and [center] to their nearest road nodes and finds the
/// shortest walk between them.
WalkPlan planWalk(RoadNetwork network, LatLng start, LatLng center) {
  final goal = network.nearestNode(center);
  if (goal.metres > wrongPinMetres) return CenterPinLooksWrong(goal.metres);
  final from = network.nearestNode(start);
  if (from.metres > wrongPinMetres) return StartFarFromRoads(from.metres);
  final path = shortestRoadPath(network, from.node, goal.node);
  if (path == null) return const NoRoadConnection();

  final points = <LatLng>[];
  final names = <String>[];
  for (var i = 0; i < path.edges.length; i++) {
    final edge = path.edges[i];
    final forward = network.edgeFrom[edge] == path.nodes[i];
    final edgePoints = network.edgePoints(edge, forward: forward);
    points.addAll(edgePoints);
    final name = network.edgeStreetName(edge);
    if (name != null) names.add(name);
  }
  if (path.edges.isEmpty) points.add(network.nodePoint(from.node));

  return WalkRoute(
    start: start,
    center: center,
    roadPoints: _withoutRepeats(points),
    roadPath: path,
    roadMetres: path.metres,
    toRoadMetres: from.metres,
    fromRoadMetres: goal.metres,
    streetNames: names.toSet().toList(),
  );
}

/// The walking distance (to the road, along it, and to the center) from
/// [start] to each of [targets], in the same order; null for a target
/// with a wrong map location. All null when [start] is far from every
/// road (then rank by straight line instead).
List<double?> walkingMetresTo(
  RoadNetwork network,
  LatLng start,
  List<LatLng> targets,
) {
  final none = List<double?>.filled(targets.length, null);
  if (targets.isEmpty || network.nodeCount == 0) return none;
  final from = network.nearestNode(start);
  if (from.metres > wrongPinMetres) return none;
  final snapped = [for (final t in targets) network.nearestNode(t)];
  final distances = roadDistancesFrom(network, from.node, {
    for (final s in snapped)
      if (s.metres <= wrongPinMetres) s.node,
  });
  return [
    for (final s in snapped)
      if (s.metres > wrongPinMetres || !distances.containsKey(s.node))
        null
      else
        from.metres + distances[s.node]! + s.metres,
  ];
}

List<LatLng> _withoutRepeats(List<LatLng> points) {
  final out = <LatLng>[];
  for (final p in points) {
    if (out.isEmpty ||
        out.last.latitude != p.latitude ||
        out.last.longitude != p.longitude) {
      out.add(p);
    }
  }
  return out;
}

/// A binary min-heap of (priority, node).
class _MinHeap {
  final _priority = <double>[];
  final _node = <int>[];

  bool get isNotEmpty => _node.isNotEmpty;

  void push(double priority, int node) {
    _priority.add(priority);
    _node.add(node);
    var i = _node.length - 1;
    while (i > 0) {
      final parent = (i - 1) >> 1;
      if (_priority[parent] <= _priority[i]) break;
      _swap(i, parent);
      i = parent;
    }
  }

  int pop() {
    final top = _node[0];
    final lastP = _priority.removeLast();
    final lastN = _node.removeLast();
    if (_node.isNotEmpty) {
      _priority[0] = lastP;
      _node[0] = lastN;
      var i = 0;
      final size = _node.length;
      while (true) {
        final l = 2 * i + 1;
        final r = l + 1;
        var smallest = i;
        if (l < size && _priority[l] < _priority[smallest]) smallest = l;
        if (r < size && _priority[r] < _priority[smallest]) smallest = r;
        if (smallest == i) break;
        _swap(i, smallest);
        i = smallest;
      }
    }
    return top;
  }

  void _swap(int a, int b) {
    final p = _priority[a];
    _priority[a] = _priority[b];
    _priority[b] = p;
    final n = _node[a];
    _node[a] = _node[b];
    _node[b] = n;
  }
}
