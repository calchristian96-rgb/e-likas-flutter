import 'dart:convert';

import 'package:elikas_mobile/features/directions/domain/road_network.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import '../../helpers/road_fixtures.dart';

void main() {
  group('RoadNetwork.parse (format 1)', () {
    test('reads nodes in 1/scale degrees, edges, classes and names', () {
      final n = smallNetwork();
      expect(n.version, 'test0001');
      expect(n.nodeCount, 7);
      expect(n.edgeCount, 7);
      expect(n.lat[0], closeTo(13.22, 1e-9));
      expect(n.lng[2], closeTo(123.524, 1e-9));
      expect(n.edgeClass[0], 0, reason: 'main road');
      expect(n.edgeClass[6], 2, reason: 'footpath');
      expect(n.edgeStreetName(0), 'Rizal St.');
      expect(n.edgeStreetName(3), 'Tuburan Road');
      expect(n.edgeStreetName(2), isNull);
      expect(n.totalKm, 1.6);
    });

    test('parses the JSON text the API sends', () {
      final n = RoadNetwork.parseString(jsonEncode(smallNetworkJson()));
      expect(n.edgeCount, 7);
    });

    test('draws an edge through its bends, in either direction', () {
      final n = smallNetwork();
      final forward = n.edgePoints(1);
      expect(forward, hasLength(3));
      expect(forward.first, n.nodePoint(1));
      // The bend is a delta from the edge's from node.
      expect(forward[1].latitude, closeTo(13.22 + 0.0015, 1e-9));
      expect(forward[1].longitude, closeTo(123.522 + 0.001, 1e-9));
      expect(forward.last, n.nodePoint(2));
      expect(n.edgePoints(1, forward: false), forward.reversed.toList());
      expect(n.edgePoints(0), [n.nodePoint(0), n.nodePoint(1)]);
    });

    test('lists every edge at a node, both directions', () {
      final n = smallNetwork();
      expect(n.edgesAt(4).toSet(), {3, 4, 6});
      expect(n.edgesAt(5).toSet(), {4, 5}, reason: 'one-way 4->5 included');
      expect(n.otherEnd(4, 5), 4);
    });

    test('finds the nearest node and how far it is', () {
      final n = smallNetwork();
      final near = n.nearestNode(const LatLng(13.2201, 123.5221));
      expect(near.node, 1);
      expect(near.metres, closeTo(15, 3));
    });

    test('a missing edge class or name falls back safely', () {
      final json = smallNetworkJson();
      (json['edges'] as List)[0] = [0, 1, 216];
      final n = RoadNetwork.parse(json);
      expect(n.edgeClass[0], 1);
      expect(n.edgeStreetName(0), isNull);
      expect(n.edgePoints(0), hasLength(2));
    });

    test('rejects another format', () {
      final json = smallNetworkJson()..['format'] = 2;
      expect(() => RoadNetwork.parse(json), throwsFormatException);
    });

    test('rejects an edge that points past the nodes', () {
      final json = smallNetworkJson();
      (json['edges'] as List).add([0, 99, 10, 0, 1, null, <int>[]]);
      expect(() => RoadNetwork.parse(json), throwsFormatException);
    });

    test('rejects nodes that are not lat/lng pairs', () {
      final json = smallNetworkJson();
      json['nodes'] = [...json['nodes'] as List, 1];
      expect(() => RoadNetwork.parse(json), throwsFormatException);
    });

    test('rejects text that is not a road network', () {
      expect(() => RoadNetwork.parseString('[]'), throwsFormatException);
      expect(
        () => RoadNetwork.parseString('{"format":1}'),
        throwsFormatException,
      );
    });
  });

  test('haversine: about 111 km per degree of latitude', () {
    expect(haversineMetres(13, 123.5, 14, 123.5), closeTo(111195, 50));
    expect(haversineMetres(13.2, 123.5, 13.2, 123.5), 0);
  });
}
