import 'package:flutter/widgets.dart';

import '../../../l10n/app_localizations.dart';
import '../../evacuation_centers/domain/entities/evacuation_center.dart';
import '../domain/walking_route.dart';

/// "850 m" or "1.4 km".
String formatWalkDistance(double metres) => metres < 1000
    ? '${metres.round()} m'
    : '${(metres / 1000).toStringAsFixed(1)} km';

/// "1.4 km walk · 19 min" when the walk along the roads is known,
/// else "1.2 km away" (straight line), else null.
String? centerDistanceText(BuildContext context, EvacuationCenter center) {
  final l10n = AppLocalizations.of(context);
  final walk = center.walkingMeters;
  if (walk != null) {
    return l10n.walkDistanceSummary(
      formatWalkDistance(walk),
      walkingMinutes(walk),
    );
  }
  final straight = center.distanceMeters;
  if (straight == null) return null;
  return straight < 1000
      ? l10n.distanceMetersAway(straight.round())
      : l10n.distanceKmAway((straight / 1000).toStringAsFixed(1));
}
