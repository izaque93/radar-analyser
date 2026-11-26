import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radar_vig/services/asterix_file_reader.dart';
import 'package:radar_vig/services/pcap_recorder.dart';

void main() {
  test('writes readable IPv4 UDP PCAP packets for ASTERIX playback', () async {
    final directory = await Directory.systemTemp.createTemp('radar-pcap-test');
    addTearDown(() => directory.delete(recursive: true));
    final filePath = '${directory.path}\\capture.pcap';
    final recorder = PcapRecorder();
    final errors = <Object>[];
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

    await recorder.start(
      filePath: filePath,
      onError: (error, _) => errors.add(error),
    );
    recorder.recordDatagram(
      datagram: Datagram(block, InternetAddress('192.0.2.10'), 40000),
      localAddress: InternetAddress('147.196.5.99'),
      localPort: 20110,
    );
    await recorder.stop();

    final bytes = await File(filePath).readAsBytes();
    final view = ByteData.sublistView(bytes);
    expect(view.getUint32(20, Endian.little), 101);
    expect(view.getUint32(32, Endian.little), 20 + 8 + block.length);
    expect(view.getUint32(36, Endian.little), 20 + 8 + block.length);

    final ipPacket = Uint8List.sublistView(bytes, 40);
    final ipView = ByteData.sublistView(ipPacket);
    expect(ipView.getUint8(0), 0x45);
    expect(ipView.getUint8(9), 17);
    var ipHeaderSum = 0;
    for (var offset = 0; offset < 20; offset += 2) {
      ipHeaderSum += (ipPacket[offset] << 8) | ipPacket[offset + 1];
    }
    while (ipHeaderSum > 0xffff) {
      ipHeaderSum = (ipHeaderSum & 0xffff) + (ipHeaderSum >> 16);
    }
    expect(ipHeaderSum, 0xffff);
    expect(
      InternetAddress.fromRawAddress(ipPacket.sublist(12, 16)).address,
      '192.0.2.10',
    );
    expect(
      InternetAddress.fromRawAddress(ipPacket.sublist(16, 20)).address,
      '147.196.5.99',
    );
    expect(ipView.getUint16(20, Endian.big), 40000);
    expect(ipView.getUint16(22, Endian.big), 20110);
    expect(ipPacket.sublist(28), block);

    final playback = AsterixFilePlayer()..speedMultiplier = 10;
    final records = await playback.playFile(filePath).toList();
    expect(records.single['category'], 34);
    expect(records.single['sac'], 1);
    expect(records.single['sic'], 2);

    final browserPlayback = AsterixFilePlayer()..speedMultiplier = 10;
    final browserRecords = await browserPlayback.playBytes(bytes).toList();
    expect(browserRecords.single['category'], 34);
    expect(browserRecords.single['sac'], 1);
    expect(browserRecords.single['sic'], 2);
    expect(errors, isEmpty);
  });
}
