import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/models/radar_sensor.dart';
import 'package:radar_vig/models/srtm_terrain.dart';
import 'package:radar_vig/models/visibility_diagram.dart';
import 'package:radar_vig/services/visibility_calculator.dart';

Uint8List _flatHgt() {
  final bytes = Uint8List(3 * 3 * 2);
  final data = ByteData.sublistView(bytes);
  for (var offset = 0; offset < bytes.length; offset += 2) {
    data.setInt16(offset, 0, Endian.big);
  }
  return bytes;
}

String _tileName(int south, int west) {
  final latitudeName =
      '${south >= 0 ? 'N' : 'S'}${south.abs().toString().padLeft(2, '0')}';
  final longitudeName =
      '${west >= 0 ? 'E' : 'W'}${west.abs().toString().padLeft(3, '0')}';
  return '$latitudeName$longitudeName.hgt';
}

SrtmTerrain _syntheticGrid(int elevation) {
  final tiles = <SrtmHgtTile>[];
  for (var south = -5; south <= 5; south++) {
    for (var west = -5; west <= 5; west++) {
      const size = 121;
      final bytes = Uint8List(size * size * 2);
      final data = ByteData.sublistView(bytes);
      for (var offset = 0; offset < bytes.length; offset += 2) {
        data.setInt16(offset, elevation, Endian.big);
      }
      tiles.add(SrtmHgtTile.fromBytes(_tileName(south, west), bytes));
    }
  }
  return SrtmTerrain(tiles);
}

Future<SrtmTerrain> _loadRealTerrainAround({
  required double latitude,
  required double longitude,
  required double rangeNm,
}) async {
  final latitudeDegrees = rangeNm * 1852 / 6371008.8 * 180 / math.pi;
  final cosine = math.cos(latitude * math.pi / 180).abs();
  final longitudeDegrees =
      rangeNm * 1852 / (6371008.8 * math.max(cosine, 0.01)) * 180 / math.pi;
  final minimumLatitude = (latitude - latitudeDegrees).floor();
  final maximumLatitude = (latitude + latitudeDegrees).ceil();
  final minimumLongitude = (longitude - longitudeDegrees).floor();
  final maximumLongitude = (longitude + longitudeDegrees).ceil();
  final terrainDirectory = Directory('${Directory.current.path}/relevo');
  final tiles = <SrtmHgtTile>[];

  await for (final entity in terrainDirectory.list(followLinks: false)) {
    if (entity is! File || !entity.path.endsWith('.hgt')) continue;
    final name = entity.uri.pathSegments.last;
    final match = RegExp(
      r'^([NS])(\d{2})([EW])(\d{3})\.hgt$',
      caseSensitive: false,
    ).firstMatch(name);
    if (match == null) continue;

    final tileLatitude = int.parse(match.group(2)!);
    final tileSouth = match.group(1)!.toUpperCase() == 'S'
        ? -tileLatitude
        : tileLatitude;
    final tileLongitude = int.parse(match.group(4)!);
    final tileWest = match.group(3)!.toUpperCase() == 'W'
        ? -tileLongitude
        : tileLongitude;
    if (tileSouth < minimumLatitude - 1 ||
        tileSouth > maximumLatitude ||
        tileWest < minimumLongitude - 1 ||
        tileWest > maximumLongitude) {
      continue;
    }

    tiles.add(SrtmHgtTile.fromBytes(name, await entity.readAsBytes()));
  }

  return SrtmTerrain(tiles);
}

RadarSensor _radar(String key) {
  final parts = key.split('/');
  return RadarSensor(
    key: key,
    sac: int.parse(parts[0]),
    sic: int.parse(parts[1]),
    position: const LatLng(0.5, 0.5),
    antennaHeightAboveGroundMeters: 100,
    color: Colors.cyan,
  );
}

void main() {
  test(
    'colors the coverage by the number of radars with line of sight',
    () async {
      final terrain = SrtmTerrain([
        SrtmHgtTile.fromBytes('N00E000.hgt', _flatHgt()),
      ]);

      final diagram = await VisibilityCalculator.calculate(
        radars: [_radar('1/1'), _radar('1/2'), _radar('1/3')],
        terrain: terrain,
        maximumRangeNm: 0.05,
        mode: VisibilityTargetMode.elevationAngle,
        targetValue: 0,
      );

      final raster = img.decodePng(diagram.pngBytes)!;
      var yellowCoveragePixels = 0;
      for (final pixel in raster) {
        if (pixel.r > 200 && pixel.g > 150 && pixel.b < 100 && pixel.a > 0) {
          yellowCoveragePixels++;
        }
      }

      expect(diagram.radarKeys, ['1/1', '1/2', '1/3']);
      expect(diagram.mode, VisibilityTargetMode.elevationAngle);
      expect(yellowCoveragePixels, greaterThan(0));
    },
  );

  test('requires terrain data at every selected radar site', () async {
    final terrain = SrtmTerrain([
      SrtmHgtTile.fromBytes('N00E000.hgt', _flatHgt()),
    ]);
    final radar = _radar('1/1')..updatePosition(const LatLng(10.5, 10.5));

    await expectLater(
      VisibilityCalculator.calculate(
        radars: [radar],
        terrain: terrain,
        maximumRangeNm: 1,
        mode: VisibilityTargetMode.flightLevel,
        targetValue: 100,
      ),
      throwsStateError,
    );
  });

  test('terrain ridges block low-level visibility behind them', () async {
    final bytes = Uint8List(11 * 11 * 2);
    final data = ByteData.sublistView(bytes);
    for (var row = 0; row < 11; row++) {
      for (var column = 0; column < 11; column++) {
        data.setInt16(
          (row * 11 + column) * 2,
          column == 6 ? 1000 : 0,
          Endian.big,
        );
      }
    }
    final terrain = SrtmTerrain([SrtmHgtTile.fromBytes('N00E000.hgt', bytes)]);

    final diagram = await VisibilityCalculator.calculate(
      radars: [_radar('1/1')],
      terrain: terrain,
      maximumRangeNm: 20,
      mode: VisibilityTargetMode.flightLevel,
      targetValue: 0,
    );

    final raster = img.decodePng(diagram.pngBytes)!;
    final obstructionLongitude = 0.75;
    final centerX =
        ((obstructionLongitude - diagram.bounds.west) /
                (diagram.bounds.east - diagram.bounds.west) *
                raster.width)
            .floor();
    final centerY = (raster.height / 2).floor();
    final behindRidge = raster.getPixel(centerX, centerY);

    expect(behindRidge.a, 0);
  });

  test(
    'narrow ridges between whole-degree rays block terrain behind them',
    () async {
      const sampleCount = 1201;
      const radarLatitude = 0.5;
      const radarLongitude = 0.5;
      const ridgeColumn = 602;
      final bytes = Uint8List(sampleCount * sampleCount * 2);
      final data = ByteData.sublistView(bytes);
      for (var row = 497; row <= 509; row++) {
        data.setInt16((row * sampleCount + ridgeColumn) * 2, 1200, Endian.big);
      }
      final terrain = SrtmTerrain([
        SrtmHgtTile.fromBytes('N00E000.hgt', bytes),
      ]);
      final radar = _radar('1/1')
        ..updatePosition(const LatLng(radarLatitude, radarLongitude));
      const targetDistanceMeters = 15000.0;
      const targetAzimuthDegrees = 0.8;
      final targetAzimuth = targetAzimuthDegrees * math.pi / 180;
      final targetLatitude =
          radarLatitude +
          math.cos(targetAzimuth) *
              targetDistanceMeters /
              6371008.8 *
              180 /
              math.pi;
      final targetLongitude =
          radarLongitude +
          math.sin(targetAzimuth) *
              targetDistanceMeters /
              (6371008.8 * math.cos(radarLatitude * math.pi / 180)) *
              180 /
              math.pi;

      final diagram = await VisibilityCalculator.calculate(
        radars: [radar],
        terrain: terrain,
        maximumRangeNm: 12,
        mode: VisibilityTargetMode.flightLevel,
        targetValue: 0,
      );

      final raster = img.decodePng(diagram.pngBytes)!;
      final bounds = diagram.bounds;
      double projectY(double latitude) =>
          math.log(math.tan(math.pi / 4 + latitude * math.pi / 360));
      final x =
          ((targetLongitude - bounds.west) /
                  (bounds.east - bounds.west) *
                  raster.width)
              .floor()
              .clamp(0, raster.width - 1);
      final y =
          ((projectY(bounds.north) - projectY(targetLatitude)) /
                  (projectY(bounds.north) - projectY(bounds.south)) *
                  raster.height)
              .floor()
              .clamp(0, raster.height - 1);

      expect(raster.getPixel(x, y).a, 0);
    },
  );

  test(
    'a blocked flight-level radial stays blocked at farther ranges',
    () async {
      const sampleCount = 1201;
      Uint8List flatTile() => Uint8List(sampleCount * sampleCount * 2);

      final firstTileBytes = flatTile();
      final firstTileData = ByteData.sublistView(firstTileBytes);
      for (var row = 478; row <= 482; row++) {
        firstTileData.setInt16((row * sampleCount + 600) * 2, 150, Endian.big);
      }

      final terrain = SrtmTerrain([
        SrtmHgtTile.fromBytes('N00E000.hgt', firstTileBytes),
        SrtmHgtTile.fromBytes('N01E000.hgt', flatTile()),
        SrtmHgtTile.fromBytes('N02E000.hgt', flatTile()),
      ]);
      final radar = _radar('1/1')..updatePosition(const LatLng(0.5, 0.5));

      final diagram = await VisibilityCalculator.calculate(
        radars: [radar],
        terrain: terrain,
        maximumRangeNm: 100,
        mode: VisibilityTargetMode.flightLevel,
        targetValue: 0,
      );

      final raster = img.decodePng(diagram.pngBytes)!;
      final targetLatitude = 0.5 + 170000 / 6371008.8 * 180 / math.pi;
      final bounds = diagram.bounds;
      double projectY(double latitude) =>
          math.log(math.tan(math.pi / 4 + latitude * math.pi / 360));
      final x =
          ((0.5 - bounds.west) / (bounds.east - bounds.west) * raster.width)
              .floor()
              .clamp(0, raster.width - 1);
      final y =
          ((projectY(bounds.north) - projectY(targetLatitude)) /
                  (projectY(bounds.north) - projectY(bounds.south)) *
                  raster.height)
              .floor()
              .clamp(0, raster.height - 1);

      expect(raster.getPixel(x, y).a, 0);
    },
  );

  test('elevation-angle ridges hide every area farther behind them', () async {
    const sampleCount = 11;
    final bytes = Uint8List(sampleCount * sampleCount * 2);
    final data = ByteData.sublistView(bytes);
    for (var row = 0; row < sampleCount; row++) {
      for (var column = 0; column < sampleCount; column++) {
        data.setInt16(
          (row * sampleCount + column) * 2,
          column == 6 ? 1000 : 0,
          Endian.big,
        );
      }
    }
    final terrain = SrtmTerrain([SrtmHgtTile.fromBytes('N00E000.hgt', bytes)]);
    final radar = _radar('1/1')..updatePosition(const LatLng(0.5, 0.5));

    final diagram = await VisibilityCalculator.calculate(
      radars: [radar],
      terrain: terrain,
      maximumRangeNm: 20,
      mode: VisibilityTargetMode.elevationAngle,
      targetValue: 0,
    );

    final raster = img.decodePng(diagram.pngBytes)!;
    final bounds = diagram.bounds;
    final x =
        ((0.65 - bounds.west) / (bounds.east - bounds.west) * raster.width)
            .floor();
    final y = raster.height ~/ 2;

    expect(raster.getPixel(x, y).a, 0);
  });

  test(
    'broad radial battery covers 360 degrees and 0 through 250 NM',
    () async {
      final terrain = _syntheticGrid(100);
      final radar = _radar('1/1')..updatePosition(const LatLng(0.5, 0.5));

      final diagram = await VisibilityCalculator.calculate(
        radars: [radar],
        terrain: terrain,
        maximumRangeNm: 250,
        mode: VisibilityTargetMode.elevationAngle,
        targetValue: 10,
      );

      final raster = img.decodePng(diagram.pngBytes)!;
      for (var azimuthDegrees = 0; azimuthDegrees < 360; azimuthDegrees++) {
        final azimuthRadians = azimuthDegrees * math.pi / 180;
        for (var distanceNm = 1; distanceNm <= 249; distanceNm++) {
          final distanceMeters = distanceNm * 1852.0;
          final latitude =
              radar.position.latitude +
              math.cos(azimuthRadians) *
                  distanceMeters /
                  6371008.8 *
                  180 /
                  math.pi;
          final longitude =
              radar.position.longitude +
              math.sin(azimuthRadians) *
                  distanceMeters /
                  (6371008.8 *
                      math.cos(radar.position.latitude * math.pi / 180)) *
                  180 /
                  math.pi;

          if (latitude < diagram.bounds.south ||
              latitude > diagram.bounds.north ||
              longitude < diagram.bounds.west ||
              longitude > diagram.bounds.east) {
            continue;
          }

          final x =
              ((longitude - diagram.bounds.west) /
                      (diagram.bounds.east - diagram.bounds.west) *
                      raster.width)
                  .floor()
                  .clamp(0, raster.width - 1);
          double projectY(double value) =>
              math.log(math.tan(math.pi / 4 + value * math.pi / 360));
          final y =
              ((projectY(diagram.bounds.north) - projectY(latitude)) /
                      (projectY(diagram.bounds.north) -
                          projectY(diagram.bounds.south)) *
                      raster.height)
                  .floor()
                  .clamp(0, raster.height - 1);

          expect(
            raster.getPixel(x, y).a,
            greaterThan(0),
            reason: 'sem obstáculo em $azimuthDegrees° a $distanceNm NM',
          );
        }
      }
    },
  );

  test(
    'broad radial battery hides points behind a circular obstacle',
    () async {
      const sampleCount = 121;
      final tiles = <SrtmHgtTile>[];
      for (var south = -5; south <= 5; south++) {
        for (var west = -5; west <= 5; west++) {
          final bytes = Uint8List(sampleCount * sampleCount * 2);
          final data = ByteData.sublistView(bytes);
          for (var row = 0; row < sampleCount; row++) {
            for (var column = 0; column < sampleCount; column++) {
              final latitude = south + 1 - row / (sampleCount - 1);
              final longitude = west + column / (sampleCount - 1);
              final northDistance =
                  (latitude - 0.5) * math.pi / 180 * 6371008.8;
              final eastDistance =
                  (longitude - 0.5) *
                  math.pi /
                  180 *
                  6371008.8 *
                  math.cos(0.5 * math.pi / 180);
              final distance = math.sqrt(
                northDistance * northDistance + eastDistance * eastDistance,
              );
              data.setInt16(
                (row * sampleCount + column) * 2,
                distance >= 12000 && distance <= 16000 ? 5000 : 100,
                Endian.big,
              );
            }
          }
          tiles.add(SrtmHgtTile.fromBytes(_tileName(south, west), bytes));
        }
      }
      final terrain = SrtmTerrain(tiles);
      final radar = _radar('1/1')..updatePosition(const LatLng(0.5, 0.5));

      final diagram = await VisibilityCalculator.calculate(
        radars: [radar],
        terrain: terrain,
        maximumRangeNm: 250,
        mode: VisibilityTargetMode.elevationAngle,
        targetValue: 0,
      );

      final raster = img.decodePng(diagram.pngBytes)!;
      for (var azimuthDegrees = 0; azimuthDegrees < 360; azimuthDegrees++) {
        final azimuthRadians = azimuthDegrees * math.pi / 180;
        for (var distanceNm = 12; distanceNm <= 250; distanceNm++) {
          final distanceMeters = distanceNm * 1852.0;
          if (distanceMeters < 16000) continue;

          final latitude =
              radar.position.latitude +
              math.cos(azimuthRadians) *
                  distanceMeters /
                  6371008.8 *
                  180 /
                  math.pi;
          final longitude =
              radar.position.longitude +
              math.sin(azimuthRadians) *
                  distanceMeters /
                  (6371008.8 *
                      math.cos(radar.position.latitude * math.pi / 180)) *
                  180 /
                  math.pi;

          final x =
              ((longitude - diagram.bounds.west) /
                      (diagram.bounds.east - diagram.bounds.west) *
                      raster.width)
                  .floor()
                  .clamp(0, raster.width - 1);
          double projectY(double value) =>
              math.log(math.tan(math.pi / 4 + value * math.pi / 360));
          final y =
              ((projectY(diagram.bounds.north) - projectY(latitude)) /
                      (projectY(diagram.bounds.north) -
                          projectY(diagram.bounds.south)) *
                      raster.height)
                  .floor()
                  .clamp(0, raster.height - 1);

          expect(
            raster.getPixel(x, y).a,
            0,
            reason: 'sombra em $azimuthDegrees° a $distanceNm NM',
          );
        }
      }
    },
  );

  late SrtmTerrain realTerrain;
  setUpAll(() async {
    realTerrain = await _loadRealTerrainAround(
      latitude: -23.449064,
      longitude: -46.481731,
      rangeNm: 250,
    );
  });

  for (final flightLevel in [25, 50, 100]) {
    test(
      'real terrain FL $flightLevel has no visible area behind radial obstacles',
      () async {
        final radar = _radar('232/224')
          ..updatePosition(const LatLng(-23.449064, -46.481731));

        final visibility = await VisibilityCalculator.calculateRadarVisibility(
          radar: radar,
          terrain: realTerrain,
          maximumRangeNm: 250,
          mode: VisibilityTargetMode.flightLevel,
          targetValue: flightLevel.toDouble(),
        );

        var radialViolations = 0;
        for (var azimuthDegrees = 0; azimuthDegrees < 360; azimuthDegrees++) {
          var radialBlocked = false;
          for (var distanceNm = 1; distanceNm < 250; distanceNm++) {
            final azimuthBin = azimuthDegrees * 4;
            final rangeBin = (distanceNm / 250 * 512).floor().clamp(0, 511);
            final visible = visibility.isVisibleInBin(azimuthBin, rangeBin);

            if (radialBlocked && visible) {
              radialViolations++;
              expect(
                visible,
                isFalse,
                reason:
                    'FL$flightLevel reaparece em $azimuthDegrees° '
                    'a $distanceNm NM',
              );
              break;
            }
            if (!visible) radialBlocked = true;
          }
        }
        expect(radialViolations, 0);
      },
    );
  }
}
