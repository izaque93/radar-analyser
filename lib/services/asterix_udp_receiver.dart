import 'dart:async';
import 'dart:io';

import 'asterix_decoder.dart';

/// Recebe datagramas UDP e encaminha seus registros ASTERIX decodificados.
class AsterixUdpReceiver {
  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;

  int? get localPort => _socket?.port;

  /// Abre o socket e começa a encaminhar datagramas e registros recebidos.
  ///
  /// Quando [networkInterface] é nula, o socket escuta em todas as interfaces
  /// IPv4. [multicastAddress] opcionalmente associa o socket a um grupo.
  Future<void> start({
    required int port,
    required void Function(List<Map<String, dynamic>> records) onRecords,
    required void Function(
      Datagram datagram,
      InternetAddress localAddress,
      int localPort,
    )
    onDatagram,
    required void Function(Object error, StackTrace stackTrace) onError,
    NetworkInterface? networkInterface,
    InternetAddress? multicastAddress,
  }) async {
    if (_socket != null) {
      throw StateError('UDP receiver is already listening.');
    }

    final interfaceAddress = networkInterface?.addresses
        .where((address) => address.type == InternetAddressType.IPv4)
        .firstOrNull;
    if (networkInterface != null && interfaceAddress == null) {
      throw StateError(
        'Interface ${networkInterface.name} has no IPv4 address.',
      );
    }

    final socket = await RawDatagramSocket.bind(
      interfaceAddress ?? InternetAddress.anyIPv4,
      port,
    );

    try {
      if (multicastAddress != null) {
        socket.joinMulticast(multicastAddress, networkInterface);
      }
    } catch (_) {
      socket.close();
      rethrow;
    }

    _socket = socket;
    _subscription = socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;

        while (true) {
          final datagram = socket.receive();
          if (datagram == null) break;

          onDatagram(datagram, socket.address, socket.port);
          final records = AsterixDecoder.decodeDatagram(datagram.data);
          if (records.isNotEmpty) onRecords(records);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        onError(error, stackTrace);
      },
    );
  }

  /// Cancela a leitura e fecha o socket UDP, se estiver ativo.
  Future<void> stop() async {
    final subscription = _subscription;
    final socket = _socket;
    _subscription = null;
    _socket = null;
    await subscription?.cancel();
    socket?.close();
  }
}
