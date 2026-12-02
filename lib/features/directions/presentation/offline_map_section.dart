import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/sheet_tokens.dart';
import '../../../l10n/app_localizations.dart';
import 'offline_map_providers.dart';

/// Offline Data: whether the map of Ligao and the roads for walking
/// directions are on the phone, and a button to check for new ones.
class OfflineMapSection extends ConsumerWidget {
  const OfflineMapSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = SheetPalette.of(context);
    final basemap = ref.watch(basemapInfoProvider).value;
    final roads = ref.watch(roadNetworkProvider).value;
    final running = ref.watch(offlineMapSyncProvider);
    final body = theme.textTheme.bodyMedium?.copyWith(color: p.ink2);

    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: p.ink2),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: body)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.offlineMapTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        line(
          Icons.map_outlined,
          basemap == null
              ? l10n.offlineMapNotYet
              : l10n.offlineMapBasemapReady(basemap.version),
        ),
        line(
          Icons.directions_walk,
          roads == null
              ? l10n.offlineMapNotYet
              : l10n.offlineMapRoadsReady(roads.totalKm.toStringAsFixed(0)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: running
                ? null
                : () =>
                      ref.read(offlineMapSyncProvider.notifier).syncIfOnline(),
            icon: running
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : const Icon(Icons.sync, size: 18),
            label: Text(l10n.offlineMapUpdate),
          ),
        ),
      ],
    );
  }
}
