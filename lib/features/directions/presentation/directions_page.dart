import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../app/theme/sheet_tokens.dart';
import '../../../core/constants/ligao_city_location.dart';
import '../../../core/error/friendly_error.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/map_sheet.dart';
import '../../../l10n/app_localizations.dart';
import '../../barangay_status/presentation/resident_area.dart';
import '../../evacuation_centers/presentation/widgets/center_status_display.dart';
import '../../map/presentation/widgets/map_base_layer.dart';
import '../../map/presentation/widgets/sheet_base_map.dart';
import '../domain/walking_route.dart';
import 'directions_providers.dart';
import 'walk_text.dart';

/// Walking directions to one evacuation center, inside the app and with
/// no internet once the road network is on the phone (backend
/// docs/road-network.md). Replaces handing the trip to Google Maps.
class DirectionsPage extends ConsumerWidget {
  const DirectionsPage({super.key, required this.centerId});

  final int centerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(directionsProvider(centerId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.directionsTitle)),
      body: view.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: ErrorState(
            message: friendlyLoadError(l10n, l10n.couldNotLoadMapData, error),
            icon: Icons.directions_walk,
            onRetry: () => ref.invalidate(directionsProvider(centerId)),
          ),
        ),
        data: (v) => v == null
            ? Center(
                child: ErrorState(
                  message: l10n.invalidCenterLink,
                  icon: Icons.directions_walk,
                ),
              )
            : DirectionsBody(view: v),
      ),
    );
  }
}

/// The map over the summary (public so a golden test can render it
/// directly).
class DirectionsBody extends ConsumerWidget {
  const DirectionsBody({super.key, required this.view});

  final DirectionsView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mapHeight = constraints.maxHeight * 0.52;
        return Column(
          children: [
            SizedBox(
              height: mapHeight,
              child: _RouteMap(view: view),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: _RouteSummary(view: view),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RouteMap extends StatelessWidget {
  const _RouteMap({required this.view});

  final DirectionsView view;

  @override
  Widget build(BuildContext context) {
    final p = SheetPalette.of(context);
    final night = Theme.of(context).brightness == Brightness.dark;
    final center = view.center;
    final plan = view.plan;
    final route = plan is WalkRoute ? plan : null;
    final pinOk = center.hasCoordinates && plan is! CenterPinLooksWrong;
    final target = pinOk ? LatLng(center.latitude!, center.longitude!) : null;
    final start = view.start;

    final fitPoints = <LatLng>[
      if (route != null) ...route.points,
      if (route == null && target != null) target,
      if (route == null && start != null && plan is! StartFarFromRoads)
        start.point,
    ];
    final casing = night ? Sheet.nightGround : Sheet.paper;
    // Sienna on paper; its night step on the ink ground (7.4:1).
    final line = night ? Sheet.nightSiennaText : Sheet.sienna;

    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: p.rule, width: Sheet.frame),
        ),
      ),
      child: FlutterMap(
        options: MapOptions(
          initialCenter: fitPoints.isNotEmpty
              ? fitPoints.first
              : const LatLng(
                  LigaoCityLocation.latitude,
                  LigaoCityLocation.longitude,
                ),
          initialZoom: fitPoints.length == 1 ? 16 : 13,
          initialCameraFit: fitPoints.length > 1
              ? CameraFit.coordinates(
                  coordinates: fitPoints,
                  // Clear of the credit line along the bottom.
                  padding: const EdgeInsets.fromLTRB(48, 40, 48, 72),
                  maxZoom: 17,
                )
              : null,
          backgroundColor: night ? Sheet.nightFold : Sheet.paper2,
        ),
        children: [
          const SheetBaseMap(),
          if (route != null)
            PolylineLayer(
              polylines: [
                // The walks to and from the road: dotted.
                Polyline(
                  points: [route.start, route.roadPoints.first],
                  color: line,
                  strokeWidth: 3,
                  pattern: const StrokePattern.dotted(),
                ),
                Polyline(
                  points: [route.roadPoints.last, route.center],
                  color: line,
                  strokeWidth: 3,
                  pattern: const StrokePattern.dotted(),
                ),
                // Along the road: sienna on a paper casing.
                Polyline(
                  points: route.roadPoints,
                  color: casing,
                  strokeWidth: 9,
                ),
                Polyline(points: route.roadPoints, color: line, strokeWidth: 5),
              ],
            ),
          MarkerLayer(
            markers: [
              if (start != null && (route != null || plan == null))
                Marker(
                  point: start.point,
                  width: 22,
                  height: 22,
                  child: _StartDot(gps: start.kind == DirectionsStartKind.gps),
                ),
              if (target != null)
                Marker(
                  point: target,
                  width: 40,
                  height: 40,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Sheet.paper,
                      border: Border.all(color: Sheet.ink, width: 2),
                    ),
                    child: CenterSymbol(
                      status: center.status,
                      size: 26,
                      stroke: Sheet.ink,
                      semanticLabel: center.name,
                    ),
                  ),
                ),
            ],
          ),
          const MapAttribution(
            baseLayer: MapBaseLayer.street,
            withRoadData: true,
          ),
        ],
      ),
    );
  }
}

/// "You are here" (signal yellow, ringed in ink); the middle of the
/// picked barangay is a plain paper dot instead.
class _StartDot extends StatelessWidget {
  const _StartDot({required this.gps});

  final bool gps;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: gps ? Sheet.signal : Sheet.paper,
      border: Border.all(color: Sheet.ink, width: 2.5),
    ),
  );
}

class _RouteSummary extends ConsumerWidget {
  const _RouteSummary({required this.view});

  final DirectionsView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = SheetPalette.of(context);
    final center = view.center;
    final plan = view.plan;
    final start = view.start;
    final body = theme.textTheme.bodyMedium?.copyWith(color: p.ink2);

    final children = <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: SheetTitle(center.name, size: 26)),
          const SizedBox(width: 8),
          CenterStateTag(
            status: center.status,
            label: localizedCenterStatus(context, center.status),
          ),
        ],
      ),
      if (center.displayLocation.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(center.displayLocation, style: body),
      ],
      const SizedBox(height: 16),
    ];

    final note = _noRouteMessage(l10n, view);
    if (plan is WalkRoute) {
      children.addAll([
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              formatWalkDistance(plan.totalMetres).toUpperCase(),
              style: SheetText.title(p.ink, size: 40),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                l10n.directionsWalkTime(plan.minutes).toUpperCase(),
                style: SheetText.label(
                  p.ink,
                  size: 17,
                ).copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (start != null)
          Text(
            start.kind == DirectionsStartKind.gps
                ? l10n.directionsFromGps
                : l10n.directionsFromBarangay(start.barangayName ?? ''),
            style: body,
          ),
        if (plan.toRoadMetres >= 10) ...[
          const SizedBox(height: 4),
          Text(l10n.directionsToRoad(plan.toRoadMetres.round()), style: body),
        ],
        if (plan.fromRoadMetres >= 10) ...[
          const SizedBox(height: 4),
          Text(
            l10n.directionsFromRoad(plan.fromRoadMetres.round()),
            style: body,
          ),
        ],
        if (plan.streetNames.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            l10n.directionsAlong(plan.streetNames.take(4).join(', ')),
            style: body,
          ),
        ],
        const SizedBox(height: 14),
        SheetCaption(l10n.directionsOsmNote),
      ]);
    } else if (note != null) {
      children.add(
        SheetNote(
          icon: plan is CenterPinLooksWrong
              ? Icons.wrong_location_outlined
              : Icons.info_outline,
          message: note,
          advisory: plan is CenterPinLooksWrong,
        ),
      );
    }

    final askLocation =
        start == null || start.kind == DirectionsStartKind.barangay;
    children.addAll([
      const SizedBox(height: 18),
      if (askLocation && view.network != null && center.hasCoordinates)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton.icon(
            onPressed: () => ref.invalidate(residentPositionProvider),
            icon: const Icon(Icons.my_location, size: 18),
            label: Text(l10n.refreshLocation),
          ),
        ),
      OutlinedButton.icon(
        onPressed: () => context.push('/centers/${center.id}'),
        icon: const Icon(Icons.info_outline, size: 18),
        label: Text(l10n.centerDetailsTitle),
      ),
    ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Why there is no route, or null when there is one (or nothing to say).
String? _noRouteMessage(AppLocalizations l10n, DirectionsView view) {
  final plan = view.plan;
  if (!view.center.hasCoordinates) return l10n.directionsNoLocation;
  if (plan is CenterPinLooksWrong) return l10n.directionsWrongPin;
  if (view.network == null) return l10n.directionsNoRoadData;
  if (plan is StartFarFromRoads) {
    return l10n.directionsStartFar(
      (plan.metresFromRoad / 1000).toStringAsFixed(0),
    );
  }
  if (plan is NoRoadConnection) return l10n.directionsNoConnection;
  if (view.start == null) return l10n.directionsNoStart;
  return null;
}
