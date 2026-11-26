import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:radar_vig/controllers/radar_controller.dart';
import 'package:radar_vig/services/asterix_decoder.dart';

void main() {
  test('decodes CAT 048/130 and retains values on later updates', () {
    final blockWithCharacteristics = Uint8List.fromList([
      48,
      0,
      24,
      0xBB,
      0x10,
      1,
      2,
      0x20,
      0,
      1,
      0,
      0,
      0,
      0,
      0xFE,
      10,
      5,
      0xD0,
      20,
      0xC4,
      0x80,
      0x20,
      0,
      42,
    ]);
    final record = AsterixDecoder.decodeDataBlock(blockWithCharacteristics)
        .single;

    expect(record['ssrPlotRunlengthKm'], closeTo(0.44, 1e-10));
    expect(record['ssrReplyCount'], 5);
    expect(record['ssrAmplitudeDbm'], -48);
    expect(record['psrPlotRunlengthKm'], closeTo(0.88, 1e-10));
    expect(record['psrAmplitudeDbm'], -60);
    expect(record['psrSsrRangeDifferenceNm'], closeTo(-0.5, 1e-10));
    expect(record['psrSsrAzimuthDifferenceDeg'], closeTo(0.703125, 1e-10));
    expect(record['mode3ACodeValidated'], isTrue);
    expect(record['mode3ACodeGarbled'], isFalse);
    expect(record['isPsrOnly'], isTrue);
    expect(record['hasPsrDetection'], isTrue);
    expect(record['hasSsrDetection'], isFalse);
    expect(record['hasCombinedDetection'], isFalse);

    final combinedDetectionBlock = Uint8List.fromList(blockWithCharacteristics)
      ..[7] = 0x60;
    final combinedDetectionRecord = AsterixDecoder.decodeDataBlock(
      combinedDetectionBlock,
    ).single;
    expect(combinedDetectionRecord['isPsrOnly'], isFalse);
    expect(combinedDetectionRecord['hasPsrDetection'], isTrue);
    expect(combinedDetectionRecord['hasSsrDetection'], isTrue);
    expect(combinedDetectionRecord['hasCombinedDetection'], isTrue);

    final controller = RadarController(
      radarCenter: const LatLng(0, 0),
      isFilePaused: () => false,
    );
    try {
      controller.processRecord(record);
      var track = controller.tracks['TRK_1/2_42']!;
      expect(track.ssrAmplitudeDbm, -48);
      expect(track.psrAmplitudeDbm, -60);
      expect(track.ssrReplyCount, 5);
      expect(track.psrSsrRangeDifferenceNm, closeTo(-0.5, 1e-10));
      expect(track.powerHistory, hasLength(1));
      expect(track.mode3ACodeValidated, isTrue);
      expect(track.mode3ACodeGarbled, isFalse);
      expect(track.isPsrOnly, isTrue);
      expect(track.hasPsrDetection, isTrue);
      expect(track.hasSsrDetection, isFalse);
      expect(track.mode3ACodeDetectionCount, 1);
      expect(track.mode3AGarbledDetectionCount, 0);

      final garbledRecordBlock = Uint8List.fromList([
        48,
        0,
        15,
        0x99,
        0x10,
        1,
        2,
        0,
        1,
        0,
        0,
        0x40,
        0,
        0,
        42,
      ]);
      controller.processRecord(
        AsterixDecoder.decodeDataBlock(garbledRecordBlock).single,
      );
      track = controller.tracks['TRK_1/2_42']!;
      expect(track.mode3ACodeGarbled, isTrue);
      expect(track.mode3ACodeDetectionCount, 2);
      expect(track.mode3AGarbledDetectionCount, 1);

      final blockWithoutCharacteristics = Uint8List.fromList([
        48,
        0,
        13,
        0x91,
        0x10,
        1,
        2,
        0,
        1,
        0,
        0,
        0,
        42,
      ]);
      controller.processRecord(
        AsterixDecoder.decodeDataBlock(blockWithoutCharacteristics).single,
      );

      track = controller.tracks['TRK_1/2_42']!;
      expect(track.ssrAmplitudeDbm, -48);
      expect(track.psrAmplitudeDbm, -60);
      expect(track.ssrReplyCount, 5);
      expect(track.mode3ACodeGarbled, isTrue);
      expect(track.mode3ACodeDetectionCount, 2);

      final powerOnlyRecord = Map<String, dynamic>.from(record)
        ..remove('mode3ACodeValidated')
        ..remove('mode3ACodeGarbled');
      for (var index = 0; index < 70; index++) {
        controller.processRecord({
          ...powerOnlyRecord,
          'ssrAmplitudeDbm': index,
          'psrAmplitudeDbm': null,
        });
      }

      track = controller.tracks['TRK_1/2_42']!;
      expect(track.powerHistory, hasLength(60));
      expect(track.powerHistory.first.ssrAmplitudeDbm, 10);
      expect(track.powerHistory.last.ssrAmplitudeDbm, 69);
    } finally {
      controller.dispose();
    }
  });
}
