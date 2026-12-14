import 'dart:typed_data';

class SrtmHgtTile {
  final int southLatitude;
  final int westLongitude;
  final int sampleCount;
  final ByteData _data;

  SrtmHgtTile._({
    required this.southLatitude,
    required this.westLongitude,
    required this.sampleCount,
    required this._data,
  });

  factory SrtmHgtTile.fromBytes(String fileName, Uint8List bytes) {
    // Um arquivo HGT contém int16 big-endian em uma grade quadrada.
    // O nome do arquivo define o canto sul-oeste coberto pelo tile.
    final match = RegExp(
      r'^([NS])(\d{2})([EW])(\d{3})\.hgt$',
      caseSensitive: false,
    ).firstMatch(fileName);
    if (match == null) {
      throw FormatException('Nome de tile HGT inválido: $fileName');
    }

    final size = _squareRoot(bytes.length ~/ 2);
    if (bytes.length.isOdd || size < 2 || size * size * 2 != bytes.length) {
      throw FormatException('Tile HGT inválido ou incompleto: $fileName');
    }

    final latitude = int.parse(match.group(2)!);
    final longitude = int.parse(match.group(4)!);
    // SRTM 1-arc-second tiles are reduced to 3 arc-seconds to limit memory;
    // this matches the 90 m terrain sampling used by the visibility model.
    final downsampleFactor = switch (size) {
      3601 => 3,
      2401 => 2,
      _ => 1,
    };
    final sampleCount = (size - 1) ~/ downsampleFactor + 1;
    final samples = downsampleFactor == 1
        ? bytes
        : _downsample(bytes, size, sampleCount, downsampleFactor);

    return SrtmHgtTile._(
      southLatitude: match.group(1)!.toUpperCase() == 'S'
          ? -latitude
          : latitude,
      westLongitude: match.group(3)!.toUpperCase() == 'W'
          ? -longitude
          : longitude,
      sampleCount: sampleCount,
      data: ByteData.sublistView(samples),
    );
  }

  static Uint8List _downsample(
    Uint8List source,
    int sourceSize,
    int targetSize,
    int factor,
  ) {
    final sourceData = ByteData.sublistView(source);
    final target = Uint8List(targetSize * targetSize * 2);
    final targetData = ByteData.sublistView(target);
    for (var row = 0; row < targetSize; row++) {
      for (var column = 0; column < targetSize; column++) {
        final sourceOffset =
            ((row * factor) * sourceSize + column * factor) * 2;
        final targetOffset = (row * targetSize + column) * 2;
        targetData.setInt16(
          targetOffset,
          sourceData.getInt16(sourceOffset, Endian.big),
          Endian.big,
        );
      }
    }
    return target;
  }

  static int _squareRoot(int value) {
    var low = 0;
    var high = value;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final square = middle * middle;
      if (square == value) return middle;
      if (square < value) {
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return -1;
  }

  double? elevationAt(double latitude, double longitude) {
    final latitudeFraction = southLatitude + 1 - latitude;
    final longitudeFraction = longitude - westLongitude;
    if (latitudeFraction < 0 ||
        latitudeFraction > 1 ||
        longitudeFraction < 0 ||
        longitudeFraction > 1) {
      return null;
    }

    final row = latitudeFraction * (sampleCount - 1);
    final column = longitudeFraction * (sampleCount - 1);
    final northRow = row.floor().clamp(0, sampleCount - 1);
    final southRow = (northRow + 1).clamp(0, sampleCount - 1);
    final westColumn = column.floor().clamp(0, sampleCount - 1);
    final eastColumn = (westColumn + 1).clamp(0, sampleCount - 1);
    final rowFraction = row - northRow;
    final columnFraction = column - westColumn;

    int? read(int sampleRow, int sampleColumn) {
      final offset = (sampleRow * sampleCount + sampleColumn) * 2;
      final value = _data.getInt16(offset, Endian.big);
      return value == -32768 ? null : value;
    }

    final northWest = read(northRow, westColumn);
    final northEast = read(northRow, eastColumn);
    final southWest = read(southRow, westColumn);
    final southEast = read(southRow, eastColumn);
    if (northWest == null ||
        northEast == null ||
        southWest == null ||
        southEast == null) {
      return null;
    }

    final north = northWest + (northEast - northWest) * columnFraction;
    final south = southWest + (southEast - southWest) * columnFraction;
    return north + (south - north) * rowFraction;
  }
}

class SrtmTerrain {
  final Map<String, SrtmHgtTile> _tiles;

  SrtmTerrain(Iterable<SrtmHgtTile> tiles) : _tiles = {} {
    for (final tile in tiles) {
      final key = '${tile.southLatitude}/${tile.westLongitude}';
      if (_tiles.containsKey(key)) {
        throw ArgumentError('Tile HGT duplicado: $key.');
      }
      _tiles[key] = tile;
    }
    if (_tiles.isEmpty) {
      throw ArgumentError.value(
        tiles,
        'tiles',
        'Ao menos um tile HGT é exigido',
      );
    }
  }

  int get tileCount => _tiles.length;

  double? elevationAt(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }

    final south = latitude.floor();
    final west = longitude.floor();
    final southCandidates = latitude == south ? [south - 1, south] : [south];
    final westCandidates = longitude == west ? [west - 1, west] : [west];
    for (final tileSouth in southCandidates) {
      for (final tileWest in westCandidates) {
        final tile = _tiles['$tileSouth/$tileWest'];
        final elevation = tile?.elevationAt(latitude, longitude);
        if (elevation != null) return elevation;
      }
    }
    return null;
  }
}
