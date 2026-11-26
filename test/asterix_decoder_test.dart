import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radar_vig/models/cat34_north_snapshot.dart';
import 'package:radar_vig/services/asterix_decoder.dart';

void main() {
  test('decodes CAT 034 north marker fields 030, 041, 050, and 070', () {
    final rawBlock = [
      34, 0, 23, // CAT 034 block header
      0xFD, 0x80, // FSPEC: 010, 000, 030, 020, 041, 050, and 070
      1, 2, // I034/010: SAC/SIC
      1, // North marker message
      0, 6, 64, // I034/030: 12.5 seconds
      64, // I034/020: 90 degrees
      2, 128, // I034/041: 5-second rotation period
      0x9C, 0, 0x80, 0x20, 0x04, 0x80, // I034/050: COM, PSR, SSR, and MDS
      1, 0, 5, // I034/070: one no-detections count, value 5
    ];
    final record = AsterixDecoder.decodeDataBlock(Uint8List.fromList(rawBlock))
        .single;

    final snapshot = Cat34NorthSnapshot.fromRecord(record);

    expect(record['msgType'], 1);
    expect(record['sac'], 1);
    expect(record['sic'], 2);
    expect(record['azimuthDeg'], 90);
    expect(snapshot.timeOfDaySeconds, 12.5);
    expect(snapshot.antennaRotationPeriodSeconds, 5);
    expect(
      snapshot.systemConfigurationAndStatus['releasedForOperationalUse'],
      isTrue,
    );
    expect(snapshot.systemConfigurationAndStatus['timeSourceValid'], isTrue);
    expect(snapshot.systemConfigurationAndStatus['psrSelectedAntenna'], 2);
    expect(
      snapshot.systemConfigurationAndStatus['ssrChannelSelection'],
      'channelASelected',
    );
    expect(
      snapshot.systemConfigurationAndStatus['surveillanceCoordinateChannel'],
      2,
    );
    expect(snapshot.systemConfigurationAndStatus['dataLinkOverload'], isTrue);
    expect(snapshot.messageCounts, [
      isA<Cat34MessageCount>()
          .having((item) => item.type, 'type', 'noDetections')
          .having((item) => item.count, 'count', 5),
    ]);
  });

  test('decodes all ASTERIX blocks concatenated in one UDP datagram', () {
    final block = Uint8List.fromList([
      34,
      0,
      23,
      0xFD,
      0x80,
      1,
      2,
      1,
      0,
      6,
      64,
      64,
      2,
      128,
      0x9C,
      0,
      0x80,
      0x20,
      0x04,
      0x80,
      1,
      0,
      5,
    ]);
    final records = AsterixDecoder.decodeDatagram(
      Uint8List.fromList([...block, ...block]),
    );

    expect(records, hasLength(2));
    expect(records.map((record) => record['category']), everyElement(34));
  });
}
