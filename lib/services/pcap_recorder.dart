import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Grava datagramas UDP IPv4 recebidos em um arquivo PCAP clássico.
class PcapRecorder {
  IOSink? _sink;
  void Function(Object error, StackTrace stackTrace)? _onError;
  int _packetId = 0;
  int _packetCount = 0;

  bool get isRecording => _sink != null;
  int get packetCount => _packetCount;

  /// Cria o arquivo e escreve o cabeçalho global PCAP.
  Future<void> start({
    required String filePath,
    required void Function(Object error, StackTrace stackTrace) onError,
  }) async {
    if (_sink != null) {
      throw StateError('PCAP recording is already active.');
    }

    final sink = File(filePath).openWrite();
    _sink = sink;
    _onError = onError;
    _packetId = 0;
    _packetCount = 0;
    try {
      sink.add(_globalHeader());
      await sink.flush();
    } on FileSystemException catch (error, stackTrace) {
      _sink = null;
      _onError = null;
      await sink.close();
      Error.throwWithStackTrace(error, stackTrace);
    }

    unawaited(
      sink.done.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          if (identical(_sink, sink)) _sink = null;
          _onError?.call(error, stackTrace);
        },
      ),
    );
  }

  /// Acrescenta ao arquivo o datagrama e os endereços/portas capturados.
  void recordDatagram({
    required Datagram datagram,
    required InternetAddress localAddress,
    required int localPort,
  }) {
    final sink = _sink;
    if (sink == null) return;

    final packet = _ipv4UdpPacket(
      datagram: datagram,
      localAddress: localAddress,
      localPort: localPort,
    );
    final now = DateTime.now().toUtc();
    final timestampSeconds = now.millisecondsSinceEpoch ~/ 1000;
    final timestampMicroseconds =
        (now.millisecondsSinceEpoch % 1000) * 1000 + now.microsecond;

    final recordHeader = Uint8List(16);
    final recordView = ByteData.sublistView(recordHeader);
    recordView.setUint32(0, timestampSeconds, Endian.little);
    recordView.setUint32(4, timestampMicroseconds, Endian.little);
    recordView.setUint32(8, packet.length, Endian.little);
    recordView.setUint32(12, packet.length, Endian.little);

    sink
      ..add(recordHeader)
      ..add(packet);
    _packetCount++;
  }

  /// Fecha o arquivo e finaliza a gravação ativa.
  Future<void> stop() async {
    final sink = _sink;
    _sink = null;
    _onError = null;
    if (sink != null) await sink.close();
  }

  Uint8List _globalHeader() {
    final header = Uint8List(24);
    final view = ByteData.sublistView(header);
    view.setUint32(0, 0xa1b2c3d4, Endian.little);
    view.setUint16(4, 2, Endian.little);
    view.setUint16(6, 4, Endian.little);
    view.setUint32(16, 65535, Endian.little);
    view.setUint32(20, 101, Endian.little);
    return header;
  }

  Uint8List _ipv4UdpPacket({
    required Datagram datagram,
    required InternetAddress localAddress,
    required int localPort,
  }) {
    final sourceAddress = datagram.address.rawAddress;
    final destinationAddress = localAddress.rawAddress;
    if (sourceAddress.length != 4 || destinationAddress.length != 4) {
      throw const FormatException(
        'PCAP recording currently supports IPv4 UDP datagrams only.',
      );
    }

    final payload = datagram.data;
    final udpLength = 8 + payload.length;
    final ipLength = 20 + udpLength;
    if (ipLength > 65535) {
      throw const FormatException('UDP datagram exceeds the IPv4 size limit.');
    }

    final packet = Uint8List(ipLength);
    final view = ByteData.sublistView(packet);
    view.setUint8(0, 0x45);
    view.setUint16(2, ipLength, Endian.big);
    view.setUint16(4, _packetId, Endian.big);
    view.setUint16(6, 0x4000, Endian.big);
    view.setUint8(8, 64);
    view.setUint8(9, 17);
    packet.setRange(12, 16, sourceAddress);
    packet.setRange(16, 20, destinationAddress);
    view.setUint16(10, _ipv4HeaderChecksum(packet), Endian.big);
    _packetId = (_packetId + 1) & 0xffff;

    view.setUint16(20, datagram.port, Endian.big);
    view.setUint16(22, localPort, Endian.big);
    view.setUint16(24, udpLength, Endian.big);
    view.setUint16(26, 0, Endian.big);
    packet.setRange(28, packet.length, payload);
    return packet;
  }

  int _ipv4HeaderChecksum(Uint8List packet) {
    var sum = 0;
    for (var offset = 0; offset < 20; offset += 2) {
      if (offset == 10) continue;
      sum += (packet[offset] << 8) | packet[offset + 1];
    }
    while (sum > 0xffff) {
      sum = (sum & 0xffff) + (sum >> 16);
    }
    return (~sum) & 0xffff;
  }
}
