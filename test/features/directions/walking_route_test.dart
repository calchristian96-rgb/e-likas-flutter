import 'package:elikas_mobile/features/directions/domain/road_network.dart';
import 'package:elikas_mobile/features/directions/domain/walking_rank.dart';
import 'package:elikas_mobile/features/directions/domain/walking_route.dart';
import 'package:elikas_mobile/features/evacuation_centers/domain/entities/evacuation_center.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import '../../helpers/road_fixtures.dart';

EvacuationCenter _center(int id, double lat, double lng, {double? straight}) =>
    EvacuationCenter(
      id: id,
      name: 'Center $id',
      type: 'school',
      latitude: lat,
      longitude: lng,
      capacityPersons: 100,
      status: 'active',
      distanceMeters: straight,
    );

void main() {
  late RoadNetwork n;
  setUp(() => n = smallNetwork());

  group('walking time at 75 m a minute, rounded up', () {
    test('minutes', () {
      expect(walkingMinutes(0), 0);
      expect(walkingMinutes(1), 1);
      expect(walkingMinutes(75), 1);
      expect(walkingMinutes(76), 2);
      expect(walkingMinutes(1500), 20);
      expect(walkingMinutes(13095), 175);
    });
  });

  group('A* shortest path', () {
    test('takes the shorter way, not the one with fewer roads', () {
      // 0-1-2 is two edges but 1-2 loops round a hill; 0-3-4-5-2 wins.
      final path = shortestRoadPath(n, 0, 2)!;
      expect(path.nodes, [0, 3, 4, 5, 2]);
      expect(path.edges, [2, 3, 4, 5]);
      final expected = [
        2,
        3,
        4,
        5,
      ].fold<double>(0, (sum, e) => sum + n.edgeMetres[e]);
      expect(path.metres, expected);
      expect(path.metres, lessThan(n.edgeMetres[0] + n.edgeMetres[1]));
    });

    test('walks a one-way street both ways (oneway is for vehicles)', () {
      final along = shortestRoadPath(n, 4, 5)!;
      final against = shortestRoadPath(n, 5, 4)!;
      expect(along.edges, [4]);
      expect(against.edges, [4]);
      expect(against.metres, along.metres);
    });

    test('the same distance in both directions', () {
      for (final (a, b) in [(0, 6), (2, 3), (1, 6)]) {
        expect(
          shortestRoadPath(n, a, b)!.metres,
          closeTo(shortestRoadPath(n, b, a)!.metres, 1e-9),
        );
      }
    });

    test('agrees with Dijkstra on every pair', () {
      for (var a = 0; a < n.nodeCount; a++) {
        final all = roadDistancesFrom(n, a, {
          for (var b = 0; b < n.nodeCount; b++) b,
        });
        for (var b = 0; b < n.nodeCount; b++) {
          expect(shortestRoadPath(n, a, b)!.metres, closeTo(all[b]!, 1e-9));
        }
      }
    });

    test('start = goal is a zero-length path', () {
      final path = shortestRoadPath(n, 3, 3)!;
      expect(path.nodes, [3]);
      expect(path.metres, 0);
    });

    test('null when the goal cannot be reached', () {
      final json = smallNetworkJson();
      // Node 7, joined to nothing.
      json['nodes'] = [...json['nodes'] as List, 1322000, 12353000];
      final lonely = RoadNetwork.parse(json);
      expect(shortestRoadPath(lonely, 0, 7), isNull);
    });
  });

  group('planWalk', () {
    test('snaps both ends to their nearest nodes and adds the short walks', () {
      // Start 30 m north of node 0; center 40 m south of node 6.
      const start = LatLng(13.22027, 123.52);
      const center = LatLng(13.21564, 123.522);
      final plan = planWalk(n, start, center);
      expect(plan, isA<WalkRoute>());
      final route = plan as WalkRoute;
      expect(route.roadPath.nodes, [0, 3, 4, 6]);
      expect(route.toRoadMetres, closeTo(30, 2));
      expect(route.fromRoadMetres, closeTo(40, 2));
      expect(
        route.totalMetres,
        route.toRoadMetres + route.roadMetres + route.fromRoadMetres,
      );
      expect(route.minutes, walkingMinutes(route.totalMetres));
      expect(route.points.first, start);
      expect(route.points.last, center);
      expect(route.roadPoints.first, n.nodePoint(0));
      expect(route.roadPoints.last, n.nodePoint(6));
      expect(route.streetNames, ['Tuburan Road']);
    });

    test('draws the route from the edge shapes, bends included', () {
      // Node 1 to node 2: the looping road (1084 m) is a little shorter
      // than going round by 1-0-3-4-5-2 (1095 m), so it is used, bend
      // and all.
      final route = planWalk(n, n.nodePoint(1), n.nodePoint(2)) as WalkRoute;
      expect(route.roadPath.edges, [1]);
      expect(route.roadPoints, n.edgePoints(1));
      expect(route.streetNames, ['Rizal St.']);
    });

    test('a center more than 2 km from every node: wrong pin, no route', () {
      // About 3.3 km east of node 2.
      final plan = planWalk(n, n.nodePoint(0), const LatLng(13.22, 123.555));
      expect(plan, isA<CenterPinLooksWrong>());
      expect((plan as CenterPinLooksWrong).metresFromRoad, greaterThan(2000));
    });

    test('a center 1.5 km from the road still gets a route', () {
      final plan = planWalk(n, n.nodePoint(0), const LatLng(13.2335, 123.524));
      expect(plan, isA<WalkRoute>());
      expect((plan as WalkRoute).fromRoadMetres, closeTo(1500, 30));
    });

    test('a start far outside Ligao: no route', () {
      final plan = planWalk(n, const LatLng(13.5, 123.9), n.nodePoint(2));
      expect(plan, isA<StartFarFromRoads>());
    });
  });

  group('nearest centers by walking distance', () {
    test('walkingMetresTo: road distance plus both short walks', () {
      final w = walkingMetresTo(n, n.nodePoint(0), [
        n.nodePoint(6),
        const LatLng(13.22, 123.555), // wrong pin
      ]);
      expect(w[0], closeTo(shortestRoadPath(n, 0, 6)!.metres, 1e-6));
      expect(w[1], isNull);
    });

    test('the straight-line nearest across the "river" ranks second', () {
      final from = n.nodePoint(1);
      // Node 2 is 217 m away in a straight line but 1084 m on foot (the
      // looping road); node 6 is 444 m away and 878 m on foot.
      final across = _center(1, n.lat[2], n.lng[2], straight: 217);
      final down = _center(2, n.lat[6], n.lng[6], straight: 444);
      final wrong = _center(3, 13.22, 123.555, straight: 3300);
      final ranked = rankByWalking(
        [across, down, wrong],
        network: n,
        from: from,
      );
      expect(ranked.map((c) => c.id), [2, 1, 3]);
      expect(ranked[0].walkingMeters, closeTo(878, 5));
      expect(ranked[1].walkingMeters, greaterThan(1000));
      expect(ranked[2].walkingMeters, isNull, reason: 'wrong pin: last');
    });

    test('no road network yet: the straight-line order is kept', () {
      final a = _center(1, 13.22, 123.52, straight: 100);
      final b = _center(2, 13.21, 123.52, straight: 200);
      expect(rankByWalking([a, b], network: null, from: n.nodePoint(0)), [
        a,
        b,
      ]);
    });
  });
}
