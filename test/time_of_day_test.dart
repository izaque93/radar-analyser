import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:radar_vig/models/radar_sensor.dart';

void main() {
  RadarSensor createSensor() => RadarSensor(
    key: '1/2',
    sac: 1,
    sic: 2,
    position: const LatLng(0, 0),
    color: Colors.red,
  );

  test('maps Time of Day across midnight without using wall-clock time', () {
    final sensor = createSensor();

    final beforeMidnight = sensor.timeForRecord(86399)!;
    final afterMidnight = sensor.timeForRecord(1)!;

    expect(
      beforeMidnight,
      DateTime.utc(2000).add(const Duration(seconds: 86399)),
    );
    expect(
      afterMidnight.difference(beforeMidnight),
      const Duration(seconds: 2),
    );
  });

  test('keeps delayed pre-midnight data on the previous day', () {
    final sensor = createSensor();
    sensor.timeForRecord(86399);
    final afterMidnight = sensor.timeForRecord(1)!;

    final delayed = sensor.timeForRecord(86398)!;

    expect(delayed.isBefore(afterMidnight), isTrue);
    expect(sensor.latestDataTime, afterMidnight);
  });

  test('keeps forward progress when the data spans most of a day', () {
    final sensor = createSensor();
    sensor.timeForRecord(1);

    final beforeMidnight = sensor.timeForRecord(86399)!;
    final afterMidnight = sensor.timeForRecord(1)!;

    expect(
      afterMidnight.difference(beforeMidnight),
      const Duration(seconds: 2),
    );
  });

  test('uses the latest data timestamp when a record has no Time of Day', () {
    final sensor = createSensor();
    final timestamp = sensor.timeForRecord(1234.5);

    expect(sensor.timeForRecord(null), timestamp);
    expect(sensor.latestDataTime, timestamp);
  });

  test('does not move the radar clock backward for out-of-order data', () {
    final sensor = createSensor();
    final latest = sensor.timeForRecord(12 * 60 * 60)!;

    final older = sensor.timeForRecord(11 * 60 * 60)!;

    expect(older.isBefore(latest), isTrue);
    expect(sensor.latestDataTime, latest);
  });
}
