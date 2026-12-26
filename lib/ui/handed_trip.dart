import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:trip_map/trip_map.dart';

/// Opens the trips that other apps hand over, on top of whatever is on screen.
class HandedTrip extends StatefulWidget {
  const new({required this.planner, required this.child, super.key});

  final Planner planner;
  final Widget child;

  @override
  State<HandedTrip> createState() => _HandedTripState();
}

class _HandedTripState extends State<HandedTrip> {
  // Android keeps the link of a trip until it is taken here.
  static const _channel = OptionalMethodChannel('osm_transit_planner/trip');

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((_) async => unawaited(_take()));
    unawaited(_take());
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _take() async {
    final link = await _channel.invokeMethod<String>('take');
    if (link == null || !mounted) return;
    final s = S.of(context);
    final route = TripRoute.read(link);
    if (route == null) {
      showError(context, s.noTripInLink);
      return;
    }
    Navigator.of(context).popUntil((page) => page.isFirst);
    await widget.planner.openRoute(route, language: s.language, pin: s.pin);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
