import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/services/preferences_service.dart';

import '../models/aircraft_track.dart';
import '../models/cat34_north_snapshot.dart';
import '../models/radar_plot.dart';
import '../models/radar_power_sample.dart';
import '../models/radar_sensor.dart';
import '../models/weather_vector.dart';

/// Mantém o estado do radar e converte registros ASTERIX em dados visuais.
///
/// A tela observa as alterações por meio de [ChangeNotifier]. Os horários das
/// pistas e plots são derivados do Time of Day recebido, não do relógio local.
class RadarController extends ChangeNotifier {
  static const _maxPowerHistorySamples = 60;

  final Map<String, RadarSensor> radars = {};
  final Map<String, AircraftTrack> tracks = {};
  final List<RadarPlot> plots = [];
  final List<WeatherVector> weatherVectors = [];

  final List<Color> _radarPalette = const [
    Colors.redAccent,
    Colors.orangeAccent,
    Colors.purpleAccent,
    Colors.tealAccent,
    Colors.pinkAccent,
    Colors.limeAccent,
  ];

  final void Function(RadarSensor sensor, bool isFirstRadar)?
  onRadarPositionChanged;
  final bool Function() isFilePaused;

  LatLng radarCenter;
  RadarPreferences preferences = RadarPreferences();
  String? selectedRadarKeyForManualEdit;
  bool autoPositionRadar = true;
  int cat008Records = 0;
  int cat008Vectors = 0;
  Timer? _cleanupTimer;

  RadarController({
    required this.radarCenter,
    required this.isFilePaused,
    this.onRadarPositionChanged,
  }) {
    _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (isFilePaused()) return;
      _removeExpiredData();
    });
  }

  RadarSensor getOrCreateRadar(int? sac, int? sic) {
    final sArea = sac ?? 0;
    final sId = sic ?? 0;
    final key = '$sArea/$sId';
    final sensor = radars.putIfAbsent(
      key,
      () => RadarSensor(
        key: key,
        sac: sArea,
        sic: sId,
        position: radarCenter,
        antennaHeightAboveGroundMeters:
            preferences.radarAntennaHeightsAboveGroundMeters[key] ?? 0,
        color: _radarPalette[radars.length % _radarPalette.length],
      ),
    );
    selectedRadarKeyForManualEdit ??= key;
    return sensor;
  }

  void loadPreferences(RadarPreferences value) {
    preferences = value;
    value.radarPositions.forEach((key, position) {
      final parts = key.split('/');
      final sac = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
      final sic = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      getOrCreateRadar(sac, sic).updatePosition(position);
    });
    value.radarAntennaHeightsAboveGroundMeters.forEach((key, height) {
      final parts = key.split('/');
      if (parts.length != 2) return;
      final sensor = getOrCreateRadar(
        int.tryParse(parts[0]),
        int.tryParse(parts[1]),
      );
      sensor.antennaHeightAboveGroundMeters = height;
    });
    if (radars.isNotEmpty) {
      selectedRadarKeyForManualEdit ??= radars.values.first.key;
      radarCenter = radars.values.first.position;
    }
    notifyListeners();
  }

  void setRadarPosition(LatLng position) {
    radarCenter = position;
    final key = selectedRadarKeyForManualEdit;
    if (key != null && radars.containsKey(key)) {
      radars[key]!.updatePosition(position);
      preferences.radarPositions[key] = position;
    }
    clearVisualData(notify: false);
    notifyListeners();
  }

  Future<void> savePreferences() => PreferencesService.save(preferences);

  void clearVisualData({bool notify = true}) {
    tracks.clear();
    plots.clear();
    weatherVectors.clear();
    cat008Records = 0;
    cat008Vectors = 0;
    if (notify) notifyListeners();
  }

  void resetDataTimes() {
    for (final sensor in radars.values) {
      sensor
        ..lastServiceTodSeconds = null
        ..lastSectorTime = null
        ..resetDataTime();
    }
  }

  /// Processa um registro decodificado e atualiza o sensor e as pistas.
  ///
  /// Retorna `false` quando a categoria não é exibida ou quando faltam dados
  /// necessários para posicionar o registro.
  bool processRecord(Map<String, dynamic> record) {
    final category = record['category'] as int;
    if (category == -1) return false;

    final sensor = getOrCreateRadar(record['sac'], record['sic']);
    final todSeconds = (record['todSeconds'] as num?)?.toDouble();
    final recordTime = sensor.timeForRecord(todSeconds);

    switch (category) {
      case 34:
        _processCat34(record, sensor, recordTime);
      case 48:
        if (record.containsKey('rhoNm') &&
            record.containsKey('thetaDeg') &&
            sensor.isVisible) {
          _processCat48(record, sensor, recordTime);
        } else {
          return false;
        }
      case 8:
        if (sensor.isVisible) {
          _processCat08(record, sensor, recordTime);
        } else {
          return false;
        }
      default:
        return false;
    }

    notifyListeners();
    return true;
  }

  void _processCat34(
    Map<String, dynamic> record,
    RadarSensor sensor,
    DateTime? recordTime,
  ) {
    if (autoPositionRadar &&
        record.containsKey('radarLat') &&
        record.containsKey('radarLon')) {
      final double newLat = record['radarLat'];
      final double newLon = record['radarLon'];
      if (newLat.abs() <= 90 && newLon.abs() <= 180) {
        final moved =
            (newLat - sensor.position.latitude).abs() > 0.001 ||
            (newLon - sensor.position.longitude).abs() > 0.001;
        if (moved) {
          final wasFirstRadar = radars.length == 1;
          sensor.updatePosition(LatLng(newLat, newLon));
          preferences.radarPositions[sensor.key] = sensor.position;
          PreferencesService.save(preferences);
          onRadarPositionChanged?.call(sensor, wasFirstRadar);
        }
      }
    }

    if (record.containsKey('azimuthErrorDeg')) {
      sensor.collimationErrorDeg = record['azimuthErrorDeg'];
    }
    if (record.containsKey('azimuthDeg')) {
      final oldAzimuth = sensor.azimuthDeg;
      final newAzimuth =
          (record['azimuthDeg'] + sensor.collimationErrorDeg) % 360.0;

      if (!(oldAzimuth < 20.0 && newAzimuth > 330.0) &&
          recordTime != null &&
          sensor.lastSectorTime != null) {
        var delta = newAzimuth - oldAzimuth;
        if (delta < 0) delta += 360.0;
        final elapsed =
            recordTime.difference(sensor.lastSectorTime!).inMilliseconds /
            1000.0;
        if (delta > 1.0 && delta < 90.0 && elapsed > 0.02) {
          sensor.angularVelocityDegPerSec =
              (sensor.angularVelocityDegPerSec * 0.7) +
              ((delta / elapsed) * 0.3);
        }
      }
      if (recordTime != null) sensor.lastSectorTime = recordTime;
      sensor.azimuthDeg = newAzimuth;
    }

    final msgType = (record['msgType'] as num?)?.toInt();
    if (msgType == 1) {
      sensor.rotationCount++;
      sensor.lastNorthMessage = Cat34NorthSnapshot.fromRecord(record);
      final rotationPeriod = (record['rotationPeriodSec'] as num?)?.toDouble();
      if (rotationPeriod != null && rotationPeriod > 0) {
        sensor.rotationPeriodSec = rotationPeriod;
      }
      weatherVectors.removeWhere(
        (vector) =>
            vector.radarKey == sensor.key &&
            sensor.rotationCount - vector.createdRotation >= 6,
      );
    }
  }

  void _processCat48(
    Map<String, dynamic> record,
    RadarSensor sensor,
    DateTime? recordTime,
  ) {
    final position = sensor.converter.polarToLatLng(
      record['rhoNm'],
      record['thetaDeg'],
    );
    final hasIcao =
        record['icao'] != null && record['icao'].toString().isNotEmpty;
    final hasTrack = record['trackNumber'] != null;

    if (!hasIcao && !hasTrack) {
      final plotTheta = (record['thetaDeg'] ?? 0.0).toDouble();
      final plotRho = (record['rhoNm'] ?? 0.0).toDouble();
      final plotInfo = '${sensor.key} | ${record['squawk'] ?? 'PSR'}';

      bool isNear(RadarPlot plot) {
        if (plot.radarKey != sensor.key) return false;
        var deltaAzimuth = (plot.thetaDeg - plotTheta).abs();
        if (deltaAzimuth > 180) deltaAzimuth = 360 - deltaAzimuth;
        return deltaAzimuth <= 2.0 && (plot.rhoNm - plotRho).abs() <= 0.5;
      }

      RadarPlot? matched;
      var bestScore = double.infinity;
      for (final plot in plots) {
        if (!isNear(plot)) continue;
        var deltaAzimuth = (plot.thetaDeg - plotTheta).abs();
        if (deltaAzimuth > 180) deltaAzimuth = 360 - deltaAzimuth;
        final score = deltaAzimuth + (plot.rhoNm - plotRho).abs();
        if (score < bestScore) {
          bestScore = score;
          matched = plot;
        }
      }

      if (matched != null) {
        matched
          ..position = position
          ..thetaDeg = plotTheta
          ..rhoNm = plotRho
          ..info = plotInfo
          ..createdAt = recordTime
          ..lastUpdateRotation = sensor.rotationCount;
        plots.removeWhere((plot) => !identical(plot, matched) && isNear(plot));
      } else {
        plots.add(
          RadarPlot(
            position: position,
            thetaDeg: plotTheta,
            rhoNm: plotRho,
            info: plotInfo,
            radarColor: sensor.color,
            radarKey: sensor.key,
            createdAt: recordTime,
            lastUpdateRotation: sensor.rotationCount,
          ),
        );
        final added = plots.last;
        plots.removeWhere((plot) => !identical(plot, added) && isNear(plot));
      }
      return;
    }

    final id = hasIcao
        ? 'ICAO_${record['icao']}'
        : 'TRK_${sensor.key}_${record['trackNumber']}';
    final label =
        record['callsign'] != null && record['callsign'].toString().isNotEmpty
        ? record['callsign']
        : (record['squawk'] ??
              (hasIcao ? record['icao'] : 'T${record['trackNumber']}'));

    if (hasIcao && hasTrack) {
      tracks.remove('TRK_${sensor.key}_${record['trackNumber']}');
    }

    final previousTrack = tracks[id];
    final previousRadarTrack = previousTrack?.radarKey == sensor.key
        ? previousTrack
        : null;
    final flightLevel = (record['flightLevel'] as num?)?.toDouble();
    final ssrAmplitudeDbm = (record['ssrAmplitudeDbm'] as num?)?.toInt();
    final psrAmplitudeDbm = (record['psrAmplitudeDbm'] as num?)?.toInt();
    final powerHistory = List<RadarPowerSample>.of(
      previousRadarTrack?.powerHistory ?? const [],
    );
    if (ssrAmplitudeDbm != null || psrAmplitudeDbm != null) {
      powerHistory.add(
        RadarPowerSample(
          ssrAmplitudeDbm: ssrAmplitudeDbm,
          psrAmplitudeDbm: psrAmplitudeDbm,
        ),
      );
      if (powerHistory.length > _maxPowerHistorySamples) {
        powerHistory.removeRange(
          0,
          powerHistory.length - _maxPowerHistorySamples,
        );
      }
    }

    final mode3ACodeGarbled = record['mode3ACodeGarbled'] as bool?;
    final mode3ACodeValidated = record['mode3ACodeValidated'] as bool?;
    final hasMode3ACodeDetection = mode3ACodeGarbled != null;

    tracks[id] = AircraftTrack(
      id: id,
      label: label,
      icao: record['icao']?.toString(),
      callsign: record['callsign']?.toString(),
      squawk: record['squawk']?.toString() ?? previousRadarTrack?.squawk,
      trackNumber: record['trackNumber'],
      sac: sensor.sac,
      sic: sensor.sic,
      radarKey: sensor.key,
      radarColor: sensor.color,
      position: position,
      rhoNm: (record['rhoNm'] ?? 0.0).toDouble(),
      thetaDeg: (record['thetaDeg'] ?? 0.0).toDouble(),
      heading: (record['headingDeg'] ?? record['thetaDeg'] ?? 0.0).toDouble(),
      speedKt: (record['speedKt'] as num?)?.toDouble(),
      flightLevel: flightLevel ?? previousRadarTrack?.flightLevel ?? 0.0,
      hasFlightLevel:
          flightLevel != null || previousRadarTrack?.hasFlightLevel == true,
      ssrPlotRunlengthKm:
          (record['ssrPlotRunlengthKm'] as num?)?.toDouble() ??
          previousRadarTrack?.ssrPlotRunlengthKm,
      ssrReplyCount:
          (record['ssrReplyCount'] as num?)?.toInt() ??
          previousRadarTrack?.ssrReplyCount,
      ssrAmplitudeDbm: ssrAmplitudeDbm ?? previousRadarTrack?.ssrAmplitudeDbm,
      psrPlotRunlengthKm:
          (record['psrPlotRunlengthKm'] as num?)?.toDouble() ??
          previousRadarTrack?.psrPlotRunlengthKm,
      psrAmplitudeDbm: psrAmplitudeDbm ?? previousRadarTrack?.psrAmplitudeDbm,
      psrSsrRangeDifferenceNm:
          (record['psrSsrRangeDifferenceNm'] as num?)?.toDouble() ??
          previousRadarTrack?.psrSsrRangeDifferenceNm,
      psrSsrAzimuthDifferenceDeg:
          (record['psrSsrAzimuthDifferenceDeg'] as num?)?.toDouble() ??
          previousRadarTrack?.psrSsrAzimuthDifferenceDeg,
      isPsrOnly: record['isPsrOnly'] as bool? ?? previousRadarTrack?.isPsrOnly,
      hasPsrDetection:
          record['hasPsrDetection'] as bool? ??
          previousRadarTrack?.hasPsrDetection,
      hasSsrDetection:
          record['hasSsrDetection'] as bool? ??
          previousRadarTrack?.hasSsrDetection,
      hasCombinedDetection:
          record['hasCombinedDetection'] as bool? ??
          previousRadarTrack?.hasCombinedDetection,
      powerHistory: powerHistory,
      mode3ACodeValidated:
          mode3ACodeValidated ?? previousRadarTrack?.mode3ACodeValidated,
      mode3ACodeGarbled:
          mode3ACodeGarbled ?? previousRadarTrack?.mode3ACodeGarbled,
      mode3ACodeDetectionCount:
          (previousRadarTrack?.mode3ACodeDetectionCount ?? 0) +
          (hasMode3ACodeDetection ? 1 : 0),
      mode3AGarbledDetectionCount:
          (previousRadarTrack?.mode3AGarbledDetectionCount ?? 0) +
          (mode3ACodeGarbled == true ? 1 : 0),
      lastSeen: recordTime,
      lastUpdateRotation: sensor.rotationCount,
    );
  }

  void _processCat08(
    Map<String, dynamic> record,
    RadarSensor sensor,
    DateTime? recordTime,
  ) {
    final msgType = (record['msgType'] as num?)?.toInt();
    final isSop = record['isSop'] == true || msgType == 254;
    final vectors = (record['vectors'] as List?) ?? const [];
    final intensity = (record['intensity'] as num?)?.toInt() ?? 2;
    final shadingNorth90 = record['shadingNorth90'] == true;

    if (isSop) {
      weatherVectors.removeWhere((vector) => vector.radarKey == sensor.key);
      cat008Vectors = weatherVectors.length;
    }
    if (vectors.isEmpty) return;

    cat008Records++;
    final first = vectors.first;
    final firstType = first is Map ? first['type'] as String? : null;

    if (firstType == 'contour') {
      final points = vectors
          .whereType<Map>()
          .where((vector) => vector['x'] != null && vector['y'] != null)
          .map(
            (vector) => sensor.converter.cartesianToLatLng(
              (vector['x'] as num).toDouble(),
              (vector['y'] as num).toDouble(),
            ),
          )
          .toList();
      if (points.length >= 2) {
        weatherVectors.add(
          WeatherVector(
            points,
            intensity,
            recordTime,
            shadingNorth90: shadingNorth90,
            isContour: true,
            radarKey: sensor.key,
            createdRotation: sensor.rotationCount,
          ),
        );
        cat008Vectors += points.length;
      }
      return;
    }

    if (firstType == 'cartesian' || firstType == 'point') {
      final distance = const Distance();
      final orientation = shadingNorth90 ? 90.0 : 0.0;
      for (final vector in vectors.whereType<Map>()) {
        final type = vector['type'];
        if (type != 'cartesian' && type != 'point') continue;
        if (vector['x'] == null || vector['y'] == null) continue;

        final start = sensor.converter.cartesianToLatLng(
          (vector['x'] as num).toDouble(),
          (vector['y'] as num).toDouble(),
        );
        final lengthNm = (vector['length'] as num?)?.toDouble() ?? 0.0;
        final LatLng firstPoint;
        final LatLng secondPoint;
        if (lengthNm > 0) {
          firstPoint = start;
          secondPoint = distance.offset(start, lengthNm * 1852.0, orientation);
        } else {
          final bearing = distance.bearing(sensor.position, start);
          firstPoint = distance.offset(start, 250, bearing);
          secondPoint = distance.offset(start, 250, (bearing + 180) % 360);
        }
        weatherVectors.add(
          WeatherVector(
            [firstPoint, secondPoint],
            intensity,
            recordTime,
            shadingNorth90: shadingNorth90,
            radarKey: sensor.key,
            createdRotation: sensor.rotationCount,
          ),
        );
        cat008Vectors++;
      }
      return;
    }

    for (final vector in vectors) {
      if (vector is! Map) continue;
      final type = vector['type'];
      if (type == 'polar') {
        if (vector['startRho'] == null ||
            vector['endRho'] == null ||
            vector['theta'] == null) {
          continue;
        }
        final firstPoint = sensor.converter.polarToLatLng(
          (vector['startRho'] as num).toDouble(),
          (vector['theta'] as num).toDouble(),
        );
        final secondPoint = sensor.converter.polarToLatLng(
          (vector['endRho'] as num).toDouble(),
          (vector['theta'] as num).toDouble(),
        );
        _addWeatherSegment(
          [firstPoint, secondPoint],
          intensity,
          shadingNorth90,
          sensor,
          recordTime,
        );
      } else if (type == 'segment') {
        if (vector['x1'] == null ||
            vector['y1'] == null ||
            vector['x2'] == null ||
            vector['y2'] == null) {
          continue;
        }
        final firstPoint = sensor.converter.cartesianToLatLng(
          (vector['x1'] as num).toDouble(),
          (vector['y1'] as num).toDouble(),
        );
        final secondPoint = sensor.converter.cartesianToLatLng(
          (vector['x2'] as num).toDouble(),
          (vector['y2'] as num).toDouble(),
        );
        _addWeatherSegment(
          [firstPoint, secondPoint],
          intensity,
          shadingNorth90,
          sensor,
          recordTime,
        );
      }
    }
  }

  void _addWeatherSegment(
    List<LatLng> points,
    int intensity,
    bool shadingNorth90,
    RadarSensor sensor,
    DateTime? recordTime,
  ) {
    weatherVectors.add(
      WeatherVector(
        points,
        intensity,
        recordTime,
        shadingNorth90: shadingNorth90,
        radarKey: sensor.key,
        createdRotation: sensor.rotationCount,
      ),
    );
    cat008Vectors++;
  }

  void _removeExpiredData() {
    for (final sensor in radars.values) {
      final latestDataTime = sensor.latestDataTime;
      if (latestDataTime == null) continue;
      final ageLimit = sensor.rotationPeriodSec ?? 4.0;
      tracks.removeWhere(
        (_, track) =>
            track.radarKey == sensor.key &&
            track.lastSeen != null &&
            latestDataTime.difference(track.lastSeen!).inSeconds >= ageLimit,
      );
      plots.removeWhere(
        (plot) =>
            plot.radarKey == sensor.key &&
            plot.createdAt != null &&
            latestDataTime.difference(plot.createdAt!).inSeconds >= ageLimit,
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _cleanupTimer?.cancel();
    super.dispose();
  }
}
