import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/sheet_tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../data/volcano_status_repository.dart';
import '../domain/barangay_status.dart';
import 'barangay_status_providers.dart';

/// What the live strip has to say, or null on a calm day.
class LiveStatusNews {
  const LiveStatusNews({
    this.orderedBarangays = 0,
    this.eventName,
    this.updatedAt,
    this.mayonLevel,
    this.mayonMeaning,
  });

  /// Barangays under a preemptive or forced evacuation order.
  final int orderedBarangays;
  final String? eventName;

  /// When the saved copy was last synced (null when it is live).
  final DateTime? updatedAt;

  /// Mayon's PHIVOLCS alert level when it is 1 or higher, else null.
  final int? mayonLevel;

  /// PHIVOLCS's wording for [mayonLevel], e.g. "Low-level unrest".
  final String? mayonMeaning;

  bool get hasOrder => orderedBarangays > 0;
}

/// The strip's news (The Band Is Live Rule, backend DESIGN.md): an
/// evacuation order in any barangay, from the barangay board the app
/// already loads, or Mayon at Alert Level 1 or higher, from
/// `/public/volcano-status` (saved for offline). Null when neither.
final liveStatusNewsProvider = Provider<LiveStatusNews?>((ref) {
  final board = ref.watch(barangayStatusBoardProvider).value;
  final volcano = ref.watch(volcanoStatusProvider).value;
  final ordered = board == null || !board.hasOpenEvent
      ? 0
      : board.barangays
            .where(
              (b) =>
                  b.status == BarangayStatusKey.preemptiveEvacuation ||
                  b.status == BarangayStatusKey.forcedEvacuation,
            )
            .length;
  final mayon = volcano != null && volcano.alertLevel >= 1 ? volcano : null;
  if (ordered == 0 && mayon == null) return null;
  DateTime? updatedAt;
  if (ordered > 0 && board!.isFromCache) {
    updatedAt = board.lastSyncedAt;
  } else if (ordered == 0) {
    updatedAt = mayon?.savedAt;
  }
  return LiveStatusNews(
    orderedBarangays: ordered,
    eventName: ordered > 0 ? board!.eventName : null,
    updatedAt: updatedAt,
    mayonLevel: mayon?.alertLevel,
    mayonMeaning: mayon?.meaning,
  );
});

/// The live status strip: bulletin navy across the top of the resident
/// app, only when there is news (The Band Is Live Rule). Calm days show
/// nothing at all. Taps through to the map.
class BulletinStrip extends ConsumerWidget {
  const BulletinStrip({super.key, this.news});

  /// For a test render; otherwise read from [liveStatusNewsProvider].
  final LiveStatusNews? news;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = news ?? ref.watch(liveStatusNewsProvider);
    if (n == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final title = l10n.situationEvacuationOrdered.toUpperCase();
    final event = n.eventName;
    final updated = n.updatedAt;
    final mayonLevel = n.mayonLevel;
    const bandText = TextStyle(
      fontFamily: Sheet.bodyFont,
      fontSize: 14,
      height: 1.35,
      color: Sheet.bulletinText,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Material(
          color: Sheet.bulletin,
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: () => context.go('/map'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(
                  children: [
                    if (n.hasOrder) ...[
                      // The band's status dot (the web's #F87171).
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF87171),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (n.hasOrder) ...[
                            Text(
                              event == null ? title : '$title · $event',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: SheetText.label(Colors.white, size: 16)
                                  .copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.4,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n.situationEvacuatingBarangays(
                                n.orderedBarangays,
                              ),
                              style: bandText,
                            ),
                          ],
                          if (mayonLevel != null) ...[
                            if (n.hasOrder) const SizedBox(height: 6),
                            MayonLevelChip(level: mayonLevel),
                            if ((n.mayonMeaning ?? '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(n.mayonMeaning!, style: bandText),
                            ],
                          ],
                          if (updated != null)
                            Text(
                              '${l10n.freshnessLastUpdatedVerb} '
                              '${DateFormat('MMM d, h:mm a').format(updated)}',
                              style: bandText,
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round signal-yellow chip with Mayon's alert level (DESIGN.md
/// `mayon-level-chip`: signal fill, bulletin navy text, 28 px tall).
class MayonLevelChip extends StatelessWidget {
  const MayonLevelChip({super.key, required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context).mayonAlertLevel(level);
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: const ShapeDecoration(
        color: Sheet.signal,
        shape: StadiumBorder(),
      ),
      child: Text(
        text.toUpperCase(),
        semanticsLabel: text,
        style: SheetText.label(
          Sheet.bulletin,
          size: 15,
        ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2),
      ),
    );
  }
}
