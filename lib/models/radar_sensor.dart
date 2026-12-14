import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/geo_converter.dart';
import 'cat34_north_snapshot.dart';

/// Estado de um sensor identificado pelo par SAC/SIC.
class RadarSensor {
  final String key;
  final int sac;
  final int sic;
  LatLng position;
  RadarGeoConverter converter;
  double azimuthDeg;
  double angularVelocityDegPerSec;
  double collimationErrorDeg;
  double antennaHeightAboveGroundMeters;
  DateTime? lastSectorTime;
  double? lastServiceTodSeconds;
  double? rotationPeriodSec;
  double? _lastTodSeconds;
  int _timeOfDayDayOffset = 0;
  DateTime? latestDataTime;
  bool isVisible;
  Color color;
  int rotationCount;
  Cat34NorthSnapshot? lastNorthMessage;

  RadarSensor({
    required this.key,
    required this.sac,
    required this.sic,
    required this.position,
    this.azimuthDeg = 0.0,
    this.angularVelocityDegPerSec = 36.0,
    this.collimationErrorDeg = 0.0,
    this.antennaHeightAboveGroundMeters = 0.0,
    this.lastSectorTime,
    this.lastServiceTodSeconds,
    this.rotationPeriodSec,
    this.isVisible = true,
    required this.color,
    this.rotationCount = 0,
    this.lastNorthMessage,
  }) : converter = RadarGeoConverter(position);

  /// Constrói um horário relativo a partir do Time of Day da mensagem.
  ///
  /// A virada de meia-noite é tratada por sensor; horários atrasados não
  /// retrocedem o instante mais recente conhecido.
  DateTime? timeForRecord(double? todSeconds) {
    if (todSeconds == null ||
        !todSeconds.isFinite ||
        todSeconds < 0 ||
        todSeconds >= Duration.secondsPerDay) {
      return latestDataTime;
    }

    var dayOffset = _timeOfDayDayOffset;
    final previousTod = _lastTodSeconds;
    var advancesClock = previousTod == null || todSeconds >= previousTod;

    if (previousTod != null) {
      if (previousTod >= 18 * 60 * 60 && todSeconds < 6 * 60 * 60) {
        dayOffset++;
        _timeOfDayDayOffset = dayOffset;
        advancesClock = true;
      } else if (_timeOfDayDayOffset > 0 &&
          previousTod < 6 * 60 * 60 &&
          todSeconds >= 18 * 60 * 60) {
        dayOffset--;
        advancesClock = false;
      } else if (todSeconds < previousTod) {
        advancesClock = false;
      }
    }

    if (advancesClock) _lastTodSeconds = todSeconds;

    final timestamp = DateTime.utc(
      2000,
    ).add(Duration(days: dayOffset, milliseconds: (todSeconds * 1000).round()));
    if (latestDataTime == null || timestamp.isAfter(latestDataTime!)) {
      latestDataTime = timestamp;
    }
    return timestamp;
  }

  void resetDataTime() {
    _lastTodSeconds = null;
    _timeOfDayDayOffset = 0;
    latestDataTime = null;
  }

  void updatePosition(LatLng newPos) {
    position = newPos;
    converter = RadarGeoConverter(newPos);
  }

  bool isNewerServiceMessage(double? incomingTod) {
    if (incomingTod == null) return true;

    if (lastServiceTodSeconds == null) {
      lastServiceTodSeconds = incomingTod;
      return true;
    }

    final double diff = incomingTod - lastServiceTodSeconds!;
    if (diff >= 0) {
      lastServiceTodSeconds = incomingTod;
      return true;
    }

    if (diff < -43200.0) {
      lastServiceTodSeconds = incomingTod;
      return true;
    }

    return false;
  }
}
