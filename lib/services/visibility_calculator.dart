import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';

import '../models/radar_sensor.dart';
import '../models/srtm_terrain.dart';
import '../models/visibility_diagram.dart';

/// Calcula visibilidade de radar sobre relevos SRTM e gera o raster do mapa.
///
/// A cobertura é calculada em raios azimutais. Para cada radial, mantém-se o
/// maior ângulo do relevo encontrado; após a primeira obstrução, a distância
/// posterior da mesma radial permanece bloqueada.
class VisibilityCalculator {
  static const double _earthRadiusMeters = 6371008.8;
  static const double _effectiveEarthRadiusFactor = 4 / 3;
  static const double _metersPerNauticalMile = 1852;
  static const double _azimuthStepDegrees = 0.25;
  static const int _radialBins = 512;
  static const int _rasterLongestSide = 2048;

  static Future<RadarVisibility> calculateRadarVisibility({
    required RadarSensor radar,
    required SrtmTerrain terrain,
    required double maximumRangeNm,
    required VisibilityTargetMode mode,
    required double targetValue,
  }) async {
    return _calculateRadar(
      radar,
      terrain,
      maximumRangeNm * _metersPerNauticalMile,
      mode,
      targetValue,
      0,
      1,
      null,
    );
  }

  static bool isVisibleAt(
    double latitude,
    double longitude,
    RadarVisibility visibility,
    double maximumRangeMeters,
  ) => _isVisibleAt(latitude, longitude, visibility, maximumRangeMeters);

  static Future<VisibilityDiagram> calculate({
    required List<RadarSensor> radars,
    required SrtmTerrain terrain,
    required double maximumRangeNm,
    required VisibilityTargetMode mode,
    required double targetValue,
    void Function(double progress)? onProgress,
  }) async {
    if (radars.isEmpty) {
      throw ArgumentError('Selecione ao menos um radar.');
    }
    if (!maximumRangeNm.isFinite ||
        maximumRangeNm <= 0 ||
        maximumRangeNm > 250) {
      throw ArgumentError.value(maximumRangeNm, 'maximumRangeNm');
    }
    if (!targetValue.isFinite ||
        (mode == VisibilityTargetMode.flightLevel &&
            (targetValue < 0 || targetValue > 600)) ||
        (mode == VisibilityTargetMode.elevationAngle &&
            (targetValue < -5 || targetValue > 45))) {
      throw ArgumentError.value(targetValue, 'targetValue');
    }

    final maximumRangeMeters = maximumRangeNm * _metersPerNauticalMile;
    final visibilityByRadar = <RadarVisibility>[];
    for (var index = 0; index < radars.length; index++) {
      visibilityByRadar.add(
        await _calculateRadar(
          radars[index],
          terrain,
          maximumRangeMeters,
          mode,
          targetValue,
          index / radars.length * 0.8,
          0.8 / radars.length,
          onProgress,
        ),
      );
    }

    final bounds = _calculateBounds(radars, maximumRangeMeters);
    final projectedWest = _projectX(bounds.west);
    final projectedEast = _projectX(bounds.east);
    final projectedNorth = _projectY(bounds.north);
    final projectedSouth = _projectY(bounds.south);
    final aspectRatio =
        (projectedEast - projectedWest) / (projectedNorth - projectedSouth);
    final width = aspectRatio >= 1
        ? _rasterLongestSide
        : (_rasterLongestSide * aspectRatio).round().clamp(
            1,
            _rasterLongestSide,
          );
    final height = aspectRatio >= 1
        ? (_rasterLongestSide / aspectRatio).round().clamp(
            1,
            _rasterLongestSide,
          )
        : _rasterLongestSide;

    final raster = img.Image(width: width, height: height, numChannels: 4);
    for (var y = 0; y < height; y++) {
      final projectedY =
          projectedNorth +
          (y + 0.5) / height * (projectedSouth - projectedNorth);
      final latitude = _unprojectY(projectedY);
      for (var x = 0; x < width; x++) {
        final longitude =
            bounds.west + (x + 0.5) / width * (bounds.east - bounds.west);
        var visibleRadarCount = 0;
        for (final visibility in visibilityByRadar) {
          if (_isVisibleAt(
            latitude,
            longitude,
            visibility,
            maximumRangeMeters,
          )) {
            visibleRadarCount++;
          }
        }

        final color = _coverageColor(visibleRadarCount);
        raster.setPixelRgba(x, y, color.$1, color.$2, color.$3, color.$4);
      }
      if (y % 16 == 15) {
        onProgress?.call(0.8 + (y + 1) / height * 0.2);
        await Future<void>.delayed(Duration.zero);
      }
    }

    return VisibilityDiagram(
      bounds: LatLngBounds(
        LatLng(bounds.south, bounds.west),
        LatLng(bounds.north, bounds.east),
      ),
      pngBytes: Uint8List.fromList(img.encodePng(raster)),
      radarKeys: radars.map((radar) => radar.key).toList(growable: false),
      mode: mode,
      targetValue: targetValue,
      maximumRangeNm: maximumRangeNm,
    );
  }

  static Future<RadarVisibility> _calculateRadar(
    RadarSensor radar,
    SrtmTerrain terrain,
    double maximumRangeMeters,
    VisibilityTargetMode mode,
    double targetValue,
    double progressStart,
    double progressSpan,
    void Function(double progress)? onProgress,
  ) async {
    if (!radar.antennaHeightAboveGroundMeters.isFinite ||
        radar.antennaHeightAboveGroundMeters < 0) {
      throw ArgumentError.value(
        radar.antennaHeightAboveGroundMeters,
        'antennaHeightAboveGroundMeters',
      );
    }
    if (radar.position.latitude.abs() > 85) {
      throw StateError('A análise não é suportada acima das latitudes de 85°.');
    }
    final radarGroundElevation = terrain.elevationAt(
      radar.position.latitude,
      radar.position.longitude,
    );
    if (radarGroundElevation == null) {
      throw StateError(
        'O relevo do radar ${radar.key} não está coberto pelos tiles HGT '
        'selecionados.',
      );
    }

    final radarAltitude =
        radarGroundElevation + radar.antennaHeightAboveGroundMeters;
    final azimuthCount = (360 / _azimuthStepDegrees).round();
    final visible = Uint8List(azimuthCount * _radialBins);
    final sampleCount = (maximumRangeMeters / 90).ceil();
    final effectiveEarthRadius =
        _earthRadiusMeters * _effectiveEarthRadiusFactor;
    final latitudeRadians = radar.position.latitude * math.pi / 180;
    final longitudeCosine = math.cos(latitudeRadians);
    if (longitudeCosine.abs() < 0.01) {
      throw StateError('A análise não é suportada próxima aos polos.');
    }

    for (var azimuthIndex = 0; azimuthIndex < azimuthCount; azimuthIndex++) {
      final azimuthRadians = azimuthIndex * _azimuthStepDegrees * math.pi / 180;
      final northComponent = math.cos(azimuthRadians);
      final eastComponent = math.sin(azimuthRadians);
      var maximumTerrainAngle = -math.pi / 2;
      var nextRangeBin = 0;
      final maximumTerrainAnglePerBin = Float32List(_radialBins);
      for (var bin = 0; bin < _radialBins; bin++) {
        maximumTerrainAnglePerBin[bin] = -math.pi / 2;
      }

      // Percorre a radial da antena até o alcance máximo. Cada amostra HGT
      // aumenta o maior obstáculo angular observado nessa direção.
      for (var sampleIndex = 1; sampleIndex <= sampleCount; sampleIndex++) {
        final distance = math.min(sampleIndex * 90.0, maximumRangeMeters);
        final sampleLatitude =
            radar.position.latitude +
            northComponent * distance / _earthRadiusMeters * 180 / math.pi;
        final sampleLongitude =
            radar.position.longitude +
            eastComponent *
                distance /
                (_earthRadiusMeters * longitudeCosine) *
                180 /
                math.pi;
        final terrainElevation = terrain.elevationAt(
          sampleLatitude,
          sampleLongitude,
        );
        if (terrainElevation == null) {
          maximumTerrainAngle = math.pi / 2;
        } else {
          final terrainAngle = math.atan2(
            terrainElevation -
                radarAltitude +
                distance * distance / (2 * effectiveEarthRadius),
            distance,
          );
          if (terrainAngle > maximumTerrainAngle) {
            maximumTerrainAngle = terrainAngle;
          }
        }

        while (nextRangeBin < _radialBins &&
            (nextRangeBin + 0.5) * maximumRangeMeters / _radialBins <=
                distance) {
          maximumTerrainAnglePerBin[nextRangeBin] = maximumTerrainAngle;
          nextRangeBin++;
        }
      }

      for (var bin = nextRangeBin; bin < _radialBins; bin++) {
        maximumTerrainAnglePerBin[bin] = maximumTerrainAngle;
      }

      var radialBlocked = false;
      for (var bin = 0; bin < _radialBins; bin++) {
        final targetDistance = (bin + 0.5) * maximumRangeMeters / _radialBins;
        final targetAngle = mode == VisibilityTargetMode.elevationAngle
            ? targetValue * math.pi / 180
            : math.atan2(
                targetValue * 100 * 0.3048 -
                    radarAltitude +
                    targetDistance *
                        targetDistance /
                        (2 * effectiveEarthRadius),
                targetDistance,
              );
        if (!radialBlocked && targetAngle >= maximumTerrainAnglePerBin[bin]) {
          visible[azimuthIndex * _radialBins + bin] = 1;
        } else {
          // Sombria persistente: uma vez bloqueada, a radial não reaparece.
          radialBlocked = true;
          visible[azimuthIndex * _radialBins + bin] = 0;
        }
      }

      if (azimuthIndex % 10 == 9 || azimuthIndex == azimuthCount - 1) {
        onProgress?.call(
          progressStart + (azimuthIndex + 1) / azimuthCount * progressSpan,
        );
      }
      if (azimuthIndex % 4 == 3) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    return RadarVisibility(radar, visible);
  }

  static bool _isVisibleAt(
    double latitude,
    double longitude,
    RadarVisibility visibility,
    double maximumRangeMeters,
  ) {
    final radar = visibility.radar;
    final latitudeRadians = radar.position.latitude * math.pi / 180;
    final deltaLongitude = _wrappedLongitudeDifference(
      longitude,
      radar.position.longitude,
    );
    final east =
        deltaLongitude *
        math.pi /
        180 *
        _earthRadiusMeters *
        math.cos(latitudeRadians);
    final north =
        (latitude - radar.position.latitude) *
        math.pi /
        180 *
        _earthRadiusMeters;
    final distance = math.sqrt(east * east + north * north);
    if (distance > maximumRangeMeters || distance == 0) return false;

    var azimuth = math.atan2(east, north) * 180 / math.pi;
    if (azimuth < 0) azimuth += 360;
    final azimuthIndex = (azimuth / _azimuthStepDegrees).floor().clamp(
      0,
      (360 / _azimuthStepDegrees).round() - 1,
    );
    final rangeIndex = (distance / maximumRangeMeters * _radialBins)
        .floor()
        .clamp(0, _radialBins - 1);
    return visibility.visible[azimuthIndex * _radialBins + rangeIndex] == 1;
  }

  static LatLngBounds _calculateBounds(
    List<RadarSensor> radars,
    double rangeMeters,
  ) {
    var west = double.infinity;
    var east = -double.infinity;
    var south = double.infinity;
    var north = -double.infinity;
    for (final radar in radars) {
      final latitudeDelta = rangeMeters / _earthRadiusMeters * 180 / math.pi;
      final cosine = math.cos(radar.position.latitude * math.pi / 180).abs();
      final longitudeDelta =
          rangeMeters /
          (_earthRadiusMeters * math.max(cosine, 0.01)) *
          180 /
          math.pi;
      west = math.min(west, radar.position.longitude - longitudeDelta);
      east = math.max(east, radar.position.longitude + longitudeDelta);
      south = math.min(south, radar.position.latitude - latitudeDelta);
      north = math.max(north, radar.position.latitude + latitudeDelta);
    }

    south = math.max(south, -85);
    north = math.min(north, 85);
    west = math.max(west, -180);
    east = math.min(east, 180);
    return LatLngBounds(LatLng(south, west), LatLng(north, east));
  }

  static double _projectX(double longitude) =>
      _earthRadiusMeters * longitude * math.pi / 180;

  static double _projectY(double latitude) =>
      _earthRadiusMeters *
      math.log(math.tan(math.pi / 4 + latitude * math.pi / 360));

  static double _unprojectY(double projectedY) =>
      (2 * math.atan(math.exp(projectedY / _earthRadiusMeters)) - math.pi / 2) *
      180 /
      math.pi;

  static double _wrappedLongitudeDifference(double first, double second) {
    var difference = first - second;
    if (difference > 180) difference -= 360;
    if (difference < -180) difference += 360;
    return difference;
  }

  static (int, int, int, int) _coverageColor(int count) =>
      VisibilityDiagram.coverageColors[count.clamp(
        0,
        VisibilityDiagram.coverageColors.length - 1,
      )];
}

class RadarVisibility {
  final RadarSensor radar;
  final Uint8List visible;

  const RadarVisibility(this.radar, this.visible);

  bool isVisibleInBin(int azimuthIndex, int rangeIndex) =>
      visible[azimuthIndex * VisibilityCalculator._radialBins + rangeIndex] ==
      1;
}
