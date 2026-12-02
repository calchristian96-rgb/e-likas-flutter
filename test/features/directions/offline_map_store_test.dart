import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:elikas_mobile/features/directions/data/offline_map_store.dart';
import 'package:elikas_mobile/features/directions/presentation/offline_map_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/road_fixtures.dart';

/// Answers each request from [handler], recording what was asked.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _bytes(
  List<int> body, {
  int status = 200,
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromBytes(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['application/octet-stream'],
    ...headers,
  },
);

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('offmap'));
  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  OfflineMapStore storeWith(_FakeAdapter adapter) => OfflineMapStore(
    directory: () async => dir,
    dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..httpClientAdapter = adapter,
    siteRoot: 'https://example.test/',
  );

  test('the site root comes from the API base URL', () {
    expect(
      siteRootFromApiBase('https://e-likasligao.online/api/v1/'),
      'https://e-likasligao.online/',
    );
    expect(
      siteRootFromApiBase('http://10.0.2.2:8000/api/v1/'),
      'http://10.0.2.2:8000/',
    );
  });

  group('road network', () {
    final networkJson = utf8.encode(jsonEncode(smallNetworkJson()));

    test(
      'downloads once, then sends If-None-Match and keeps it on 304',
      () async {
        final adapter = _FakeAdapter((o) {
          if (o.headers['If-None-Match'] == '"test0001"') {
            return _bytes(const [], status: 304);
          }
          return _bytes(networkJson);
        });
        final store = storeWith(adapter);
        expect(await store.readRoadNetworkJson(), isNull);

        expect(await store.syncRoadNetwork(), OfflineFileSync.updated);
        expect(adapter.requests.single.path, OfflineMapStore.roadNetworkPath);
        expect(adapter.requests.single.headers['If-None-Match'], isNull);
        expect(await store.roadNetworkVersion(), 'test0001');
        expect(await store.readRoadNetworkJson(), isNotNull);

        expect(await store.syncRoadNetwork(), OfflineFileSync.unchanged);
        expect(adapter.requests.last.headers['If-None-Match'], '"test0001"');
      },
    );

    test('a broken answer never replaces the saved copy', () async {
      var broken = false;
      final store = storeWith(
        _FakeAdapter(
          (o) => broken
              ? _bytes(utf8.encode('{"format":9}'))
              : _bytes(networkJson),
        ),
      );
      await store.syncRoadNetwork();
      broken = true;
      expect(await store.syncRoadNetwork(), OfflineFileSync.failed);
      expect(await store.roadNetworkVersion(), 'test0001');
      expect(await store.readRoadNetworkJson(), contains('"test0001"'));
    });

    test('no answer: failed, nothing saved', () async {
      final store = storeWith(
        _FakeAdapter(
          (o) => throw DioException.connectionError(
            requestOptions: o,
            reason: 'offline',
          ),
        ),
      );
      expect(await store.syncRoadNetwork(), OfflineFileSync.failed);
      expect(await store.readRoadNetworkJson(), isNull);
    });
  });

  group('basemap', () {
    final tiles = List<int>.generate(4096, (i) => i % 251);
    Map<String, Object> info(String version, {List<int>? bytes, int? size}) => {
      'version': version,
      'size_bytes': size ?? (bytes ?? tiles).length,
      'sha256': sha256.convert(bytes ?? tiles).toString(),
      'attribution': '© OpenStreetMap contributors (ODbL), Natural Earth',
    };

    test(
      'checks size and SHA-256, and downloads again only on a new version',
      () async {
        var meta = info('20261202');
        final adapter = _FakeAdapter(
          (o) => o.uri.path.endsWith('.json') ? _json(meta) : _bytes(tiles),
        );
        final store = storeWith(adapter);
        expect(await store.basemapFile(), isNull);

        expect(await store.syncBasemap(), OfflineFileSync.updated);
        final file = await store.basemapFile();
        expect(file, isNotNull);
        expect(await file!.readAsBytes(), tiles);
        expect((await store.basemapInfo())!.version, '20261202');

        final downloads = adapter.requests.where(
          (r) => r.uri.path.endsWith('.pmtiles'),
        );
        expect(downloads, hasLength(1));
        expect(await store.syncBasemap(), OfflineFileSync.unchanged);
        expect(
          adapter.requests.where((r) => r.uri.path.endsWith('.pmtiles')),
          hasLength(1),
          reason: 'same version: no second download',
        );

        meta = info('20261215');
        expect(await store.syncBasemap(), OfflineFileSync.updated);
        expect((await store.basemapInfo())!.version, '20261215');
      },
    );

    test('a wrong SHA-256 or size is thrown away', () async {
      final store = storeWith(
        _FakeAdapter(
          (o) => o.uri.path.endsWith('.json')
              ? _json(info('20261202', bytes: [1, 2, 3], size: tiles.length))
              : _bytes(tiles),
        ),
      );
      expect(await store.syncBasemap(), OfflineFileSync.failed);
      expect(await store.basemapFile(), isNull);
      expect(
        dir.listSync().whereType<File>().where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
    });
  });

  group('barangay outlines', () {
    const geojson = {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {'psgc_code': '0500000001', 'name': 'Tuburan'},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [
              [
                [123.51, 13.21],
                [123.53, 13.21],
                [123.53, 13.23],
                [123.51, 13.21],
              ],
            ],
          },
        },
      ],
    };

    test('saves them with their ETag and asks with it next time', () async {
      final adapter = _FakeAdapter((o) {
        if (o.headers['If-None-Match'] == '"abc"') {
          return _bytes(const [], status: 304);
        }
        return _bytes(
          utf8.encode(jsonEncode(geojson)),
          headers: {
            'etag': ['"abc"'],
          },
        );
      });
      final store = storeWith(adapter);
      expect(await store.syncOutlines(), OfflineFileSync.updated);
      expect(await store.readOutlines(), contains('Tuburan'));
      expect(await store.syncOutlines(), OfflineFileSync.unchanged);
    });
  });
}
