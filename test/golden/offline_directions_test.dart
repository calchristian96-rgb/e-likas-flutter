// In-app walking directions and the offline map (0.6.1), rendered from a
// made-up road network (no emulator, no network). Refresh with:
//   flutter test --update-goldens test/golden/offline_directions_test.dart

import 'package:elikas_mobile/app/theme/app_theme.dart';
import 'package:elikas_mobile/features/barangay_status/data/barangay_outlines.dart';
import 'package:elikas_mobile/features/directions/domain/walking_route.dart';
import 'package:elikas_mobile/features/directions/presentation/directions_page.dart';
import 'package:elikas_mobile/features/directions/presentation/directions_providers.dart';
import 'package:elikas_mobile/features/directions/presentation/offline_map_providers.dart';
import 'package:elikas_mobile/features/directions/presentation/walk_text.dart';
import 'package:elikas_mobile/features/evacuation_centers/domain/entities/evacuation_center.dart';
import 'package:elikas_mobile/features/evacuation_centers/presentation/providers/evacuation_centers_provider.dart';
import 'package:elikas_mobile/features/home/presentation/providers/home_provider.dart';
import 'package:elikas_mobile/features/map/presentation/widgets/map_base_layer.dart';
import 'package:elikas_mobile/features/map/presentation/widgets/sheet_base_map.dart';
import 'package:elikas_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import '../helpers/road_fixtures.dart';
import '../helpers/sheet_fonts.dart';

const _start = LatLng(13.22027, 123.52); // 30 m north of node 0
const _here = DirectionsStart(point: _start, kind: DirectionsStartKind.gps);

EvacuationCenter _center(int id, String name, double lat, double lng) =>
    EvacuationCenter(
      id: id,
      name: name,
      type: 'school',
      address: 'Zone 3',
      barangay: 'Tuburan',
      barangayId: 40,
      latitude: lat,
      longitude: lng,
      capacityPersons: 200,
      currentOccupancy: 40,
      occupancyPercent: 20,
      status: 'active',
    );

final _centers = [
  // 40 m south of node 6.
  _center(1, 'Tuburan Elementary School', 13.21564, 123.522),
  // Pinned about 3 km east of every road: a wrong map location.
  _center(2, 'Abella Barangay Hall', 13.22, 123.555),
];

/// A barangay outline round the made-up network.
final _outlines = [
  const BarangayOutline(
    psgcCode: '0000000001',
    name: 'Tuburan',
    rings: [
      [
        LatLng(13.2225, 123.5185),
        LatLng(13.2225, 123.5255),
        LatLng(13.2145, 123.5255),
        LatLng(13.2145, 123.5185),
      ],
    ],
  ),
];

List<Override> _offline({
  bool withNetwork = true,
  DirectionsStart? start = _here,
  bool online = false,
}) => [
  connectivityStatusProvider.overrideWith((ref) => Stream.value(online)),
  basemapFileProvider.overrideWith((ref) async => null),
  roadNetworkProvider.overrideWith(
    (ref) async => withNetwork ? smallNetwork() : null,
  ),
  barangayOutlinesProvider.overrideWith((ref) async => _outlines),
  allEvacuationCentersProvider.overrideWith((ref) async => _centers),
  directionsStartProvider.overrideWith((ref) async => start),
];

Widget _app(Widget home, List<Override> overrides, {bool dark = false}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

Future<void> _pump(
  WidgetTester tester,
  Widget app, {
  double height = 915,
}) async {
  tester.view.physicalSize = Size(412, height) * 2;
  tester.view.devicePixelRatio = 2;
  tester.view.padding = const FakeViewPadding(top: 48, bottom: 32);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  setUpAll(loadSheetFonts);

  group('route view', () {
    testWidgets('golden: the walk to a center, offline', (tester) async {
      await _pump(tester, _app(const DirectionsPage(centerId: 1), _offline()));
      expect(find.text('ABOUT 10 MIN WALK'), findsOneWidget);
      expect(
        find.text(
          "Route from OpenStreetMap; follow the officials' instructions.",
        ),
        findsOneWidget,
      );
      expect(find.text(offlineMapAttribution), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/directions_route.png'),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('golden: the same walk at night', (tester) async {
      await _pump(
        tester,
        _app(const DirectionsPage(centerId: 1), _offline(), dark: true),
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/directions_route_dark.png'),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('distance, time and the short walks to and from the road', (
      tester,
    ) async {
      await _pump(tester, _app(const DirectionsPage(centerId: 1), _offline()));
      final network = smallNetwork();
      final plan =
          planWalk(network, _start, const LatLng(13.21564, 123.522))
              as WalkRoute;
      expect(plan.minutes, 10);
      expect(plan.totalMetres, closeTo(731, 5));
      expect(
        find.text(formatWalkDistance(plan.totalMetres).toUpperCase()),
        findsOneWidget,
      );
      expect(
        find.text('About 30 m to the road from where you start.'),
        findsOneWidget,
      );
      expect(
        find.text('About 40 m from the road to the center.'),
        findsOneWidget,
      );
      expect(find.text('Along Tuburan Road'), findsOneWidget);
      // The road part, its casing, and the two dotted walks.
      final lines = tester
          .widget<PolylineLayer>(find.byType(PolylineLayer).last)
          .polylines;
      expect(lines, hasLength(4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a wrong map location: the message and no route', (
      tester,
    ) async {
      await _pump(tester, _app(const DirectionsPage(centerId: 2), _offline()));
      expect(
        find.text("This center's map location looks wrong; ask the barangay."),
        findsOneWidget,
      );
      expect(find.textContaining('MIN WALK'), findsNothing);
      expect(find.textContaining('OpenStreetMap; follow'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no road network on the phone yet', (tester) async {
      await _pump(
        tester,
        _app(const DirectionsPage(centerId: 1), _offline(withNetwork: false)),
      );
      expect(
        find.textContaining('The road map is not on this phone yet'),
        findsOneWidget,
      );
      expect(find.textContaining('MIN WALK'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no location: asks for it, still names the wrong pin', (
      tester,
    ) async {
      await _pump(
        tester,
        _app(const DirectionsPage(centerId: 1), _offline(start: null)),
      );
      expect(
        find.text(
          'Turn on location to see the walking route from where you are.',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        _app(const DirectionsPage(centerId: 2), _offline(start: null)),
      );
      expect(
        find.text("This center's map location looks wrong; ask the barangay."),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('offline map', () {
    test('online: the usual tiles; offline: the basemap, else roads', () {
      expect(
        chooseBaseMapSource(online: true, hasBasemap: true),
        BaseMapSource.onlineTiles,
      );
      expect(
        chooseBaseMapSource(online: false, hasBasemap: true),
        BaseMapSource.offlineBasemap,
      );
      expect(
        chooseBaseMapSource(online: false, hasBasemap: false),
        BaseMapSource.roadsAndOutlines,
      );
    });

    testWidgets('golden: no basemap yet, roads and outlines on map paper', (
      tester,
    ) async {
      await _pump(
        tester,
        _app(
          Scaffold(
            body: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(13.2185, 123.522),
                initialZoom: 15.4,
              ),
              children: const [
                SheetBaseMap(),
                MapAttribution(baseLayer: MapBaseLayer.street),
              ],
            ),
          ),
          _offline(),
        ),
        height: 600,
      );
      expect(find.byType(RoadsAndOutlinesLayer), findsOneWidget);
      expect(find.byType(TileLayer), findsNothing);
      expect(find.text(offlineMapAttribution), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/offline_map_fallback.png'),
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('online: the tile layer, and the credit line still shows', (
      tester,
    ) async {
      await _pump(
        tester,
        _app(
          Scaffold(
            body: FlutterMap(
              options: const MapOptions(
                initialCenter: LatLng(13.2185, 123.522),
                initialZoom: 15,
              ),
              children: const [
                SheetBaseMap(),
                MapAttribution(baseLayer: MapBaseLayer.street),
              ],
            ),
          ),
          _offline(online: true),
        ),
        height: 600,
      );
      expect(find.byType(TileLayer), findsOneWidget);
      expect(find.byType(RoadsAndOutlinesLayer), findsNothing);
      expect(find.text(offlineMapAttribution), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
