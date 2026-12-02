import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';

import '../../app_update/domain/apk_hash.dart';
import '../../barangay_status/data/barangay_outlines.dart';
import '../domain/road_network.dart';

/// What one download check did.
enum OfflineFileSync {
  /// A new copy was saved.
  updated,

  /// The copy on the phone is current (304, or the same version).
  unchanged,

  /// No answer, or a bad file: the old copy (if any) is kept.
  failed,
}

/// The basemap file's details from `/data/ligao-basemap.json`.
class BasemapInfo {
  const BasemapInfo({
    required this.version,
    required this.sizeBytes,
    required this.sha256,
    this.attribution,
  });

  final String version;
  final int sizeBytes;
  final String sha256;
  final String? attribution;

  static BasemapInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final version = raw['version'];
    final size = raw['size_bytes'];
    final sha = raw['sha256'];
    if (version is! String || size is! num || sha is! String) return null;
    return BasemapInfo(
      version: version,
      sizeBytes: size.toInt(),
      sha256: sha,
      attribution: raw['attribution'] as String?,
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'size_bytes': sizeBytes,
    'sha256': sha256,
    'attribution': attribution,
  };
}

/// Keeps Ligao's offline map on the phone: the road network (for
/// walking directions), the Protomaps basemap (the map with no
/// internet) and the barangay outlines (backend docs/road-network.md).
///
/// Each is downloaded once and again only when it changes: the road
/// network with `If-None-Match` (304 = current), the basemap when the
/// `version` in its JSON changes (checked for size and SHA-256 before
/// it replaces the old copy), the outlines with their ETag. Never
/// bulk-downloads OpenStreetMap tiles (the OSM tile policy forbids it).
class OfflineMapStore {
  OfflineMapStore({
    required Future<Directory> Function() directory,
    required Dio dio,
    required String siteRoot,
  }) : _directory = directory,
       _dio = dio,
       _siteRoot = siteRoot.endsWith('/') ? siteRoot : '$siteRoot/';

  final Future<Directory> Function() _directory;
  final Dio _dio;
  final String _siteRoot;

  static const roadNetworkPath = 'public/road-network';
  static const _roadFile = 'road-network.json';
  static const _basemapFile = 'ligao-basemap.pmtiles';
  static const _outlinesFile = 'ligao-barangay-boundaries.geojson';
  static const _manifestFile = 'offline-map.json';

  String get basemapInfoUrl => '${_siteRoot}data/ligao-basemap.json';
  String get basemapUrl => '${_siteRoot}data/ligao-basemap.pmtiles';
  String get outlinesUrl =>
      '${_siteRoot}data/ligao-barangay-boundaries.geojson';

  Future<File> _file(String name) async {
    final dir = await _directory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<Map<String, dynamic>> _readManifest() async {
    try {
      final f = await _file(_manifestFile);
      if (!await f.exists()) return {};
      final decoded = jsonDecode(await f.readAsString());
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeManifest(Map<String, dynamic> manifest) async {
    final f = await _file(_manifestFile);
    final tmp = File('${f.path}.part');
    await tmp.writeAsString(jsonEncode(manifest), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> _updateManifest(
    void Function(Map<String, dynamic>) change,
  ) async {
    final m = await _readManifest();
    change(m);
    await _writeManifest(m);
  }

  // ---------------------------------------------------------------
  // Road network
  // ---------------------------------------------------------------

  /// The saved road network's JSON text, or null before the first
  /// download.
  Future<String?> readRoadNetworkJson() async {
    try {
      final f = await _file(_roadFile);
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> roadNetworkVersion() async =>
      (await _readManifest())['road_network_version'] as String?;

  Future<OfflineFileSync> syncRoadNetwork() async {
    try {
      final file = await _file(_roadFile);
      final have = await file.exists() ? await roadNetworkVersion() : null;
      final response = await _dio.get<List<int>>(
        roadNetworkPath,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {if (have != null) 'If-None-Match': '"$have"'},
          validateStatus: (s) => s == 200 || s == 304,
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      if (response.statusCode == 304) return OfflineFileSync.unchanged;
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return OfflineFileSync.failed;
      final text = utf8.decode(bytes);
      // Parsed before it replaces the old copy: a broken answer never
      // leaves the phone without directions.
      final version = await Isolate.run(
        () => RoadNetwork.parseString(text).version,
      );
      if (version == have) return OfflineFileSync.unchanged;
      final tmp = File('${file.path}.part');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(file.path);
      await _updateManifest((m) => m['road_network_version'] = version);
      return OfflineFileSync.updated;
    } catch (_) {
      return OfflineFileSync.failed;
    }
  }

  // ---------------------------------------------------------------
  // Basemap
  // ---------------------------------------------------------------

  /// The saved basemap, or null before the first good download.
  Future<File?> basemapFile() async {
    try {
      final info = await basemapInfo();
      final f = await _file(_basemapFile);
      if (info == null || !await f.exists()) return null;
      if (await f.length() != info.sizeBytes) return null;
      return f;
    } catch (_) {
      return null;
    }
  }

  Future<BasemapInfo?> basemapInfo() async =>
      BasemapInfo.fromJson((await _readManifest())['basemap']);

  Future<OfflineFileSync> syncBasemap() async {
    try {
      final response = await _dio.get<Object>(
        basemapInfoUrl,
        options: Options(responseType: ResponseType.json),
      );
      var data = response.data;
      if (data is String) data = jsonDecode(data);
      final remote = BasemapInfo.fromJson(data);
      if (remote == null) return OfflineFileSync.failed;

      final have = await basemapInfo();
      final current = await basemapFile();
      if (current != null &&
          have != null &&
          have.version == remote.version &&
          have.sha256.toLowerCase() == remote.sha256.toLowerCase()) {
        return OfflineFileSync.unchanged;
      }

      final file = await _file(_basemapFile);
      final tmp = File('${file.path}.part');
      if (await tmp.exists()) await tmp.delete();
      await _dio.download(
        basemapUrl,
        tmp.path,
        options: Options(receiveTimeout: const Duration(seconds: 60)),
      );
      final size = await tmp.length();
      final sha = await sha256OfFile(tmp);
      if (size != remote.sizeBytes || !sha256Matches(sha, remote.sha256)) {
        await tmp.delete();
        return OfflineFileSync.failed;
      }
      await tmp.rename(file.path);
      await _updateManifest((m) => m['basemap'] = remote.toJson());
      return OfflineFileSync.updated;
    } catch (_) {
      return OfflineFileSync.failed;
    }
  }

  // ---------------------------------------------------------------
  // Barangay outlines
  // ---------------------------------------------------------------

  /// The downloaded outlines' GeoJSON text, or null (the app then uses
  /// the copy bundled with it).
  Future<String?> readOutlines() async {
    try {
      final f = await _file(_outlinesFile);
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<OfflineFileSync> syncOutlines() async {
    try {
      final file = await _file(_outlinesFile);
      final etag = await file.exists()
          ? (await _readManifest())['outlines_etag'] as String?
          : null;
      final response = await _dio.get<List<int>>(
        outlinesUrl,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'If-None-Match': ?etag},
          validateStatus: (s) => s == 200 || s == 304,
        ),
      );
      if (response.statusCode == 304) return OfflineFileSync.unchanged;
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return OfflineFileSync.failed;
      final text = utf8.decode(bytes);
      if (parseBarangayOutlines(text).isEmpty) return OfflineFileSync.failed;
      final tmp = File('${file.path}.part');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(file.path);
      final newTag = response.headers.value('etag');
      await _updateManifest((m) => m['outlines_etag'] = newTag);
      return OfflineFileSync.updated;
    } catch (_) {
      return OfflineFileSync.failed;
    }
  }

  /// Total bytes of the offline map files on the phone.
  Future<int> sizeOnPhone() async {
    var total = 0;
    for (final name in [_roadFile, _basemapFile, _outlinesFile]) {
      try {
        final f = await _file(name);
        if (await f.exists()) total += await f.length();
      } catch (_) {}
    }
    return total;
  }
}
