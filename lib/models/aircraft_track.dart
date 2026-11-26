import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'radar_power_sample.dart';

/// Estado visual e dados de uma pista CAT048 associada a um sensor.
class AircraftTrack {
  final String id;
  final String label;
  final String? icao;
  final String? callsign;
  final String? squawk;
  final int? trackNumber;
  final int? sac;
  final int? sic;
  final String radarKey;
  final Color radarColor;
  final LatLng position;
  final double rhoNm;
  final double thetaDeg;
  final double heading;
  final double? speedKt;
  final double flightLevel;
  final bool hasFlightLevel;
  final double? ssrPlotRunlengthKm;
  final int? ssrReplyCount;
  final int? ssrAmplitudeDbm;
  final double? psrPlotRunlengthKm;
  final int? psrAmplitudeDbm;
  final double? psrSsrRangeDifferenceNm;
  final double? psrSsrAzimuthDifferenceDeg;
  final bool? isPsrOnly;
  final bool? hasPsrDetection;
  final bool? hasSsrDetection;
  final bool? hasCombinedDetection;
  final List<RadarPowerSample> powerHistory;
  final bool? mode3ACodeValidated;
  final bool? mode3ACodeGarbled;
  final int mode3ACodeDetectionCount;
  final int mode3AGarbledDetectionCount;
  final DateTime? lastSeen;
  final int lastUpdateRotation;

  AircraftTrack({
    required this.id,
    required this.label,
    this.icao,
    this.callsign,
    this.squawk,
    this.trackNumber,
    this.sac,
    this.sic,
    required this.radarKey,
    required this.radarColor,
    required this.position,
    required this.rhoNm,
    required this.thetaDeg,
    required this.heading,
    this.speedKt,
    required this.flightLevel,
    this.hasFlightLevel = false,
    this.ssrPlotRunlengthKm,
    this.ssrReplyCount,
    this.ssrAmplitudeDbm,
    this.psrPlotRunlengthKm,
    this.psrAmplitudeDbm,
    this.psrSsrRangeDifferenceNm,
    this.psrSsrAzimuthDifferenceDeg,
    this.isPsrOnly,
    this.hasPsrDetection,
    this.hasSsrDetection,
    this.hasCombinedDetection,
    this.powerHistory = const [],
    this.mode3ACodeValidated,
    this.mode3ACodeGarbled,
    this.mode3ACodeDetectionCount = 0,
    this.mode3AGarbledDetectionCount = 0,
    required this.lastSeen,
    required this.lastUpdateRotation,
  });
}
