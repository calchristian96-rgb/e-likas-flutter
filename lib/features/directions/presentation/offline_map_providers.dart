import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/env/env.dart';
import '../../../core/network/dio_factory.dart';
import '../../barangay_status/data/barangay_outlines.dart';
import '../data/offline_map_store.dart';
import '../domain/road_network.dart';

/// The site root (`https://e-likasligao.online/`) from the API base URL
/// (`https://e-likasligao.online/api/v1/`), for the static `/data` files.
String siteRootFromApiBase(String apiBase) {
  final uri = Uri.parse(apiBase);
  final path = uri.path.replaceFirst(RegExp(r'api/v\d+/?$'), '');
  return uri.replace(path: path.isEmpty ? '/' : path).toString();
}

final offlineMapStoreProvider = Provider<OfflineMapStore>(
  (ref) => OfflineMapStore(
    directory: () async {
      final base = await getApplicationSupportDirectory();
      return Directory('${base.path}${Platform.pathSeparator}offline_map');
    },
    dio: buildDio(),
    siteRoot: siteRootFromApiBase(Env.apiBaseUrl),
  ),
);

/// The road network saved on the phone (parsed off the UI thread), or
/// null before the first download.
final roadNetworkProvider = FutureProvider<RoadNetwork?>((ref) async {
  final text = await ref.watch(offlineMapStoreProvider).readRoadNetworkJson();
  if (text == null) return null;
  try {
    return await Isolate.run(() => RoadNetwork.parseString(text));
  } catch (_) {
    return null;
  }
});

/// The saved basemap's local file, or null before the first good
/// download.
final basemapFileProvider = FutureProvider<File?>(
  (ref) => ref.watch(offlineMapStoreProvider).basemapFile(),
);

/// Checks the road network, the basemap and the barangay outlines when
/// the phone is online: at start and each time it comes back online.
/// One check at a time; a 304 or the same version costs one small
/// request. What changed is re-read.
class OfflineMapSync extends Notifier<bool> {
  @override
  bool build() => false;

  /// True while a check runs.
  bool get running => state;

  Future<void> syncIfOnline() async {
    if (state) return;
    state = true;
    try {
      final online = await ref.read(connectivityServiceProvider).hasConnection;
      if (!online) return;
      final store = ref.read(offlineMapStoreProvider);
      // The road network first: it is what directions need.
      if (await store.syncRoadNetwork() == OfflineFileSync.updated) {
        ref.invalidate(roadNetworkProvider);
      }
      if (await store.syncOutlines() == OfflineFileSync.updated) {
        ref.invalidate(barangayOutlinesProvider);
      }
      if (await store.syncBasemap() == OfflineFileSync.updated) {
        ref.invalidate(basemapFileProvider);
      }
    } catch (_) {
      // Never interrupts the app; tried again next time it is online.
    } finally {
      if (ref.mounted) state = false;
    }
  }
}

final offlineMapSyncProvider = NotifierProvider<OfflineMapSync, bool>(
  OfflineMapSync.new,
);

/// The saved basemap's details (null until a good copy is on the phone).
final basemapInfoProvider = FutureProvider<BasemapInfo?>((ref) async {
  final file = await ref.watch(basemapFileProvider.future);
  if (file == null) return null;
  return ref.read(offlineMapStoreProvider).basemapInfo();
});
