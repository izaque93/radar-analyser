import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radar_vig/models/srtm_terrain.dart';

Uint8List _hgt(List<int> elevations) {
  final bytes = Uint8List(elevations.length * 2);
  final data = ByteData.sublistView(bytes);
  for (var index = 0; index < elevations.length; index++) {
    data.setInt16(index * 2, elevations[index], Endian.big);
  }
  return bytes;
}

void main() {
  test('reads SRTM signed elevations and interpolates between samples', () {
    final tile = SrtmHgtTile.fromBytes(
      'N00E000.hgt',
      _hgt([30, 40, 50, 20, 30, 40, 10, 20, 30]),
    );

    expect(tile.elevationAt(0.5, 0.5), 30);
    expect(tile.elevationAt(0.25, 0.25), 20);
    expect(tile.elevationAt(1.1, 0.5), isNull);
  });

  test('uses the neighboring tile at a shared tile edge', () {
    final westTile = SrtmHgtTile.fromBytes(
      'N00E000.hgt',
      _hgt([10, 20, 30, 40]),
    );
    final eastTile = SrtmHgtTile.fromBytes(
      'N00E001.hgt',
      _hgt([50, 60, 70, 80]),
    );
    final terrain = SrtmTerrain([westTile, eastTile]);

    expect(terrain.elevationAt(0.5, 1), 30);
  });

  test('rejects invalid HGT names and truncated sample data', () {
    expect(
      () => SrtmHgtTile.fromBytes('tile.hgt', _hgt([1, 2, 3, 4])),
      throwsFormatException,
    );
    expect(
      () => SrtmHgtTile.fromBytes('N00E000.hgt', Uint8List(7)),
      throwsFormatException,
    );
  });

  test('reduces one-arc-second SRTM tiles to 90 m sampling', () {
    final size = 3601;
    final bytes = Uint8List(size * size * 2);
    final source = ByteData.sublistView(bytes);
    source.setInt16((size * size - 1) * 2, 1234, Endian.big);

    final tile = SrtmHgtTile.fromBytes('N00E000.hgt', bytes);

    expect(tile.sampleCount, 1201);
    expect(tile.elevationAt(0, 1), 1234);
  });
}
