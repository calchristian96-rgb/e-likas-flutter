import 'package:vector_tile_renderer/vector_tile_renderer.dart';

/// The Ligao basemap (Protomaps Basemap v4 vector tiles) drawn as the
/// "Ligao Map Sheet" (backend DESIGN.md): map paper and ink, vegetation
/// tint, hydro-blue water; and a night version for dark mode on the ink
/// ground. A small style of our own built on the Protomaps layer names
/// (the Protomaps themes are CC0), so no sprites or glyphs are fetched:
/// labels use the app's bundled fonts.
///
/// Sienna stays the one action colour and is never used for roads.
class BasemapPalette {
  const BasemapPalette({
    required this.background,
    required this.earth,
    required this.veg,
    required this.vegSoft,
    required this.water,
    required this.waterLine,
    required this.building,
    required this.roadMajor,
    required this.roadMajorCasing,
    required this.roadMinor,
    required this.roadMinorCasing,
    required this.path,
    required this.rail,
    required this.boundary,
    required this.placeText,
    required this.roadText,
    required this.waterText,
    required this.halo,
  });

  final String background;
  final String earth;
  final String veg;
  final String vegSoft;
  final String water;
  final String waterLine;
  final String building;
  final String roadMajor;
  final String roadMajorCasing;
  final String roadMinor;
  final String roadMinorCasing;
  final String path;
  final String rail;
  final String boundary;
  final String placeText;
  final String roadText;
  final String waterText;
  final String halo;

  /// Map paper (#F3F5EF), ink (#17241D), veg (#D6E6C6), hydro (#22689F).
  static const light = BasemapPalette(
    background: '#E8ECE2',
    earth: '#F3F5EF',
    veg: '#D6E6C6',
    vegSoft: '#E2ECD8',
    water: '#B7D2E8',
    waterLine: '#22689F',
    building: '#DCE3D3',
    roadMajor: '#FFFFFF',
    roadMajorCasing: '#46564C',
    roadMinor: '#FFFFFF',
    roadMinorCasing: '#A9B5AC',
    path: '#6B7A70',
    rail: '#6B7A70',
    boundary: '#6B7A70',
    placeText: '#17241D',
    roadText: '#46564C',
    waterText: '#22689F',
    halo: '#F3F5EF',
  );

  /// The night sheet: ink ground (#17241D), paper text.
  static const night = BasemapPalette(
    background: '#101A14',
    earth: '#17241D',
    veg: '#203528',
    vegSoft: '#1C2E23',
    water: '#163752',
    waterLine: '#8CBDE3',
    building: '#24352C',
    roadMajor: '#46564C',
    roadMajorCasing: '#0B120E',
    roadMinor: '#33463B',
    roadMinorCasing: '#101A14',
    path: '#93A398',
    rail: '#93A398',
    boundary: '#93A398',
    placeText: '#F3F5EF',
    roadText: '#C4CEC6',
    waterText: '#8CBDE3',
    halo: '#17241D',
  );
}

/// Source name the tile provider is registered under.
const basemapSource = 'protomaps';

List<Object> _zoomWidth(List<num> stops) => [
  'interpolate',
  ['exponential', 1.6],
  ['zoom'],
  ...stops,
];

const _notTunnel = [
  ['!has', 'is_tunnel'],
];

const _nameField = [
  'coalesce',
  ['get', 'name:en'],
  ['get', 'name'],
];

/// The MapLibre-style JSON for [p] (exposed for tests).
Map<String, Object> basemapStyleJson(BasemapPalette p) => {
  'version': 8,
  'sources': {
    basemapSource: {'type': 'vector'},
  },
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': p.background},
    },
    {
      'id': 'earth',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'earth',
      'paint': {'fill-color': p.earth},
    },
    {
      'id': 'landuse_green',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'landuse',
      'filter': [
        'in',
        'kind',
        'park',
        'forest',
        'wood',
        'nature_reserve',
        'protected_area',
        'national_park',
        'cemetery',
        'golf_course',
        'village_green',
        'playground',
      ],
      'paint': {'fill-color': p.veg},
    },
    {
      'id': 'landuse_soft',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'landuse',
      'filter': [
        'in',
        'kind',
        'scrub',
        'grassland',
        'grass',
        'farmland',
        'meadow',
        'orchard',
      ],
      'paint': {'fill-color': p.vegSoft},
    },
    {
      'id': 'landcover',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'landcover',
      'filter': ['in', 'kind', 'forest', 'grassland', 'farmland', 'scrub'],
      'paint': {'fill-color': p.vegSoft, 'fill-opacity': 0.6},
    },
    {
      'id': 'water',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'water',
      'filter': [
        '==',
        ['geometry-type'],
        'Polygon',
      ],
      'paint': {'fill-color': p.water},
    },
    {
      'id': 'water_river',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'water',
      'minzoom': 9,
      'filter': ['in', 'kind', 'river', 'canal'],
      'paint': {
        'line-color': p.waterLine,
        'line-width': _zoomWidth([9, 0.4, 13, 1.2, 18, 8]),
      },
    },
    {
      'id': 'water_stream',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'water',
      'minzoom': 13,
      'filter': ['in', 'kind', 'stream', 'drain', 'ditch'],
      'paint': {'line-color': p.waterLine, 'line-width': 0.6},
    },
    {
      'id': 'buildings',
      'type': 'fill',
      'source': basemapSource,
      'source-layer': 'buildings',
      'minzoom': 14,
      'paint': {'fill-color': p.building},
    },
    {
      'id': 'roads_path',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 14,
      'filter': [
        'all',
        ..._notTunnel,
        ['in', 'kind', 'path', 'other'],
      ],
      'paint': {
        'line-color': p.path,
        'line-dasharray': [2, 1.5],
        'line-width': _zoomWidth([14, 0.6, 18, 2]),
      },
    },
    {
      'id': 'roads_minor_casing',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 13,
      'filter': ['==', 'kind', 'minor_road'],
      'paint': {
        'line-color': p.roadMinorCasing,
        'line-width': _zoomWidth([13, 1.2, 15, 3.4, 18, 13]),
      },
    },
    {
      'id': 'roads_minor',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 11,
      'filter': ['==', 'kind', 'minor_road'],
      'paint': {
        'line-color': p.roadMinor,
        'line-width': _zoomWidth([11, 0.4, 13, 0.8, 15, 2.2, 18, 11]),
      },
    },
    {
      'id': 'roads_major_casing',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 9,
      'filter': ['in', 'kind', 'major_road', 'highway'],
      'paint': {
        'line-color': p.roadMajorCasing,
        'line-width': _zoomWidth([9, 1, 12, 2.6, 15, 5, 18, 16]),
      },
    },
    {
      'id': 'roads_major',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 6,
      'filter': ['in', 'kind', 'major_road', 'highway'],
      'paint': {
        'line-color': p.roadMajor,
        'line-width': _zoomWidth([6, 0.5, 12, 1.6, 15, 3.4, 18, 13]),
      },
    },
    {
      'id': 'roads_rail',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 11,
      'filter': ['==', 'kind', 'rail'],
      'paint': {
        'line-color': p.rail,
        'line-dasharray': [3, 2],
        'line-width': 1,
      },
    },
    {
      'id': 'boundaries',
      'type': 'line',
      'source': basemapSource,
      'source-layer': 'boundaries',
      'paint': {
        'line-color': p.boundary,
        'line-width': 0.8,
        'line-dasharray': [4, 2],
      },
    },
    {
      'id': 'water_label',
      'type': 'symbol',
      'source': basemapSource,
      'source-layer': 'water',
      'minzoom': 13,
      'filter': ['in', 'kind', 'river', 'stream', 'lake', 'water'],
      'layout': {
        'symbol-placement': 'line',
        'text-font': ['SourceSerif4'],
        'text-field': _nameField,
        'text-size': 12,
      },
      'paint': {
        'text-color': p.waterText,
        'text-halo-color': p.halo,
        'text-halo-width': 1.5,
      },
    },
    {
      'id': 'roads_label',
      'type': 'symbol',
      'source': basemapSource,
      'source-layer': 'roads',
      'minzoom': 14,
      'filter': ['in', 'kind', 'highway', 'major_road', 'minor_road'],
      'layout': {
        'symbol-placement': 'line',
        'text-font': ['PublicSans'],
        'text-field': _nameField,
        'text-size': 11,
      },
      'paint': {
        'text-color': p.roadText,
        'text-halo-color': p.halo,
        'text-halo-width': 1.5,
      },
    },
    {
      'id': 'places_neighbourhood',
      'type': 'symbol',
      'source': basemapSource,
      'source-layer': 'places',
      'minzoom': 13,
      'filter': ['in', 'kind', 'neighbourhood', 'macrohood'],
      'layout': {
        'text-font': ['BarlowCondensed'],
        'text-field': _nameField,
        'text-size': 12,
        'text-transform': 'uppercase',
        'text-letter-spacing': 0.1,
      },
      'paint': {
        'text-color': p.roadText,
        'text-halo-color': p.halo,
        'text-halo-width': 1.5,
      },
    },
    {
      'id': 'places_locality',
      'type': 'symbol',
      'source': basemapSource,
      'source-layer': 'places',
      'filter': ['==', 'kind', 'locality'],
      'layout': {
        'text-font': ['BarlowCondensed'],
        'text-field': _nameField,
        'text-size': [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          12,
          15,
          17,
        ],
        'text-transform': 'uppercase',
        'text-letter-spacing': 0.12,
      },
      'paint': {
        'text-color': p.placeText,
        'text-halo-color': p.halo,
        'text-halo-width': 2,
      },
    },
  ],
};

final _themes = <bool, Theme>{};

/// The Map Sheet basemap theme, light or [night]; built once each.
Theme basemapTheme({required bool night}) => _themes.putIfAbsent(
  night,
  () => ThemeReader().read(
    basemapStyleJson(night ? BasemapPalette.night : BasemapPalette.light),
  ),
);
