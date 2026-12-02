import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../domain/entities/evacuation_center.dart';

/// Get Directions for one center: the walking route inside the app
/// (`DirectionsPage`), worked out on the phone from the road network and
/// working with no internet once that is saved. Nothing is handed to
/// Google Maps any more.
Future<void> openCenterDirections(
  BuildContext context,
  EvacuationCenter center,
) => context.push('/centers/${center.id}/directions');
