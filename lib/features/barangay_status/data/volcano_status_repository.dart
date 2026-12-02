import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/network/api_client.dart';

/// Mayon's PHIVOLCS alert level as CSWDO entered it
/// (`GET /public/volcano-status`, backend apps-api-2026-11-25.md).
class VolcanoStatus {
  const VolcanoStatus({
    required this.alertLevel,
    required this.meaning,
    this.bulletinUrl,
    this.setAt,
    this.savedAt,
  });

  /// 0 (normal) to 5.
  final int alertLevel;

  /// PHIVOLCS's wording for the level, e.g. "Low-level unrest".
  final String meaning;
  final String? bulletinUrl;

  /// When CSWDO entered it.
  final DateTime? setAt;

  /// When this saved copy was fetched: null when it is live.
  final DateTime? savedAt;

  /// The `data` object of the API answer; null when no status was set.
  static VolcanoStatus? fromApi(Object? data) {
    if (data is! Map) return null;
    final status = data['status'];
    if (status is! Map) return null;
    final level = status['alert_level'];
    if (level is! num) return null;
    return VolcanoStatus(
      alertLevel: level.toInt(),
      meaning: status['meaning'] as String? ?? '',
      bulletinUrl: status['bulletin_url'] as String?,
      setAt: DateTime.tryParse(status['set_at'] as String? ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
    'alert_level': alertLevel,
    'meaning': meaning,
    'bulletin_url': bulletinUrl,
    'set_at': setAt?.toIso8601String(),
  };

  VolcanoStatus asSaved(DateTime at) => VolcanoStatus(
    alertLevel: alertLevel,
    meaning: meaning,
    bulletinUrl: bulletinUrl,
    setAt: setAt,
    savedAt: at,
  );
}

/// Network first, then the copy saved on this phone, so the strip still
/// shows Mayon's level offline.
class VolcanoStatusRepository {
  VolcanoStatusRepository(this._api, this._connectivity);

  final ApiClient _api;
  final ConnectivityService _connectivity;

  static const path = 'public/volcano-status';
  static const prefsKey = 'elikas.volcanoStatus.v1';

  Future<VolcanoStatus?> get() async {
    if (await _connectivity.hasConnection) {
      try {
        final response = await _api.get(path);
        final body = response.data;
        final data = body is Map ? body['data'] : null;
        final status = VolcanoStatus.fromApi(data);
        await _save(status);
        return status;
      } catch (_) {
        // The saved copy below.
      }
    }
    return _saved();
  }

  Future<void> _save(VolcanoStatus? status) async {
    final prefs = await SharedPreferences.getInstance();
    if (status == null) {
      await prefs.remove(prefsKey);
      return;
    }
    await prefs.setString(
      prefsKey,
      jsonEncode({
        'saved_at': DateTime.now().toUtc().toIso8601String(),
        'status': status.toJson(),
      }),
    );
  }

  Future<VolcanoStatus?> _saved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final status = VolcanoStatus.fromApi({'status': json['status']});
      final savedAt = DateTime.tryParse(json['saved_at'] as String? ?? '');
      return savedAt == null ? status : status?.asSaved(savedAt.toLocal());
    } catch (_) {
      return null;
    }
  }
}

final volcanoStatusRepositoryProvider = Provider<VolcanoStatusRepository>(
  (ref) => VolcanoStatusRepository(
    ref.watch(apiClientProvider),
    ref.watch(connectivityServiceProvider),
  ),
);

/// Mayon's alert level, or null when none was ever set (or none is
/// saved and the phone is offline). Refresh with `ref.invalidate`.
final volcanoStatusProvider = FutureProvider<VolcanoStatus?>(
  (ref) => ref.watch(volcanoStatusRepositoryProvider).get(),
);
