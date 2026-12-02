import 'package:elikas_mobile/features/directions/domain/road_network.dart';

/// A small made-up road network near Ligao's poblacion, in the API's
/// `format: 1` shape (backend docs/road-network.md).
///
///     0 ---- 1 ---- 2        (0-1-2: a main road, "Rizal St.")
///     |             |
///     3 ---- 4 ---- 5        (3-4-5: a local road; 4-5 one-way for cars)
///            |
///            6               (4-6: a footpath)
///
/// Nodes sit on a grid about 220 m apart (0.002 degrees). Edge 1-2 is
/// drawn with a bend and is five times as long as the straight line (a road
/// that loops round a hill), so 0 -> 2 is shorter via 3-4-5.
Map<String, dynamic> smallNetworkJson() {
  const scale = 100000;
  int u(double deg) => (deg * scale).round();
  const lat0 = 13.2200;
  const lng0 = 123.5200;
  const step = 0.002;
  final coords = <List<double>>[
    [lat0, lng0], // 0
    [lat0, lng0 + step], // 1
    [lat0, lng0 + 2 * step], // 2
    [lat0 - step, lng0], // 3
    [lat0 - step, lng0 + step], // 4
    [lat0 - step, lng0 + 2 * step], // 5
    [lat0 - 2 * step, lng0 + step], // 6
  ];
  double m(int a, int b) =>
      haversineMetres(coords[a][0], coords[a][1], coords[b][0], coords[b][1]);
  return {
    'format': 1,
    'version': 'test0001',
    'area': 'Test',
    'bbox': [13.21, 123.51, 13.23, 123.53],
    'attribution': '© OpenStreetMap contributors, ODbL',
    'scale': scale,
    'counts': {'nodes': 7, 'edges': 7, 'km': 1.6},
    'nodes': [
      for (final c in coords) ...[u(c[0]), u(c[1])],
    ],
    'edges': [
      [0, 1, m(0, 1).round(), 0, 0, 0, <int>[]],
      // A bend north of the straight line: five times as long.
      [
        1,
        2,
        (m(1, 2) * 5).round(),
        0,
        0,
        0,
        [u(0.0015), u(0.001)],
      ],
      [0, 3, m(0, 3).round(), 0, 1, null, <int>[]],
      [3, 4, m(3, 4).round(), 0, 1, 1, <int>[]],
      // One-way for vehicles from 4 to 5; people walk it both ways.
      [4, 5, m(4, 5).round(), 1, 1, 1, <int>[]],
      [5, 2, m(5, 2).round(), 0, 1, null, <int>[]],
      [4, 6, m(4, 6).round(), 0, 2, null, <int>[]],
    ],
    'names': ['Rizal St.', 'Tuburan Road'],
  };
}

RoadNetwork smallNetwork() => RoadNetwork.parse(smallNetworkJson());
