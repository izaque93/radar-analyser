import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radar_vig/services/asterix_udp_receiver.dart';

void main() {
  test('processes every queued UDP datagram', () async {
    final receiver = AsterixUdpReceiver();
    final sender = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final loopbackInterface =
        (await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLoopback: true,
        )).firstWhere(
          (networkInterface) => networkInterface.addresses.any(
            (address) =>
                address.address == InternetAddress.loopbackIPv4.address,
          ),
        );
    final receivedAll = Completer<void>();
    var receivedRecords = 0;
    var receivedDatagrams = 0;

    try {
      await receiver.start(
        port: 0,
        networkInterface: loopbackInterface,
        onDatagram: (_, _, _) => receivedDatagrams++,
        onRecords: (records) {
          receivedRecords += records.length;
          if (receivedRecords >= 3 && !receivedAll.isCompleted) {
            receivedAll.complete();
          }
        },
        onError: (error, stackTrace) {
          if (!receivedAll.isCompleted) {
            receivedAll.completeError(error, stackTrace);
          }
        },
      );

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
      for (var i = 0; i < 3; i++) {
        final deadline = DateTime.now().add(const Duration(seconds: 1));
        while (sender.send(
              block,
              InternetAddress.loopbackIPv4,
              receiver.localPort!,
            ) ==
            0) {
          if (DateTime.now().isAfter(deadline)) {
            fail('Could not send test datagram.');
          }
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }

      await receivedAll.future.timeout(const Duration(seconds: 3));
      expect(receivedRecords, 3);
      expect(receivedDatagrams, 3);
    } finally {
      await receiver.stop();
      sender.close();
    }
  });
}
