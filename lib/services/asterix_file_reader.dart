import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'asterix_decoder.dart';

/// Reproduz arquivos de blocos ASTERIX ou capturas PCAP com payload UDP.
class AsterixFilePlayer {
  bool _isPlaying = false;
  bool _isPaused = false;
  double speedMultiplier = 1.0;

  Uint8List? _fileBytes;
  bool _isPcap = false;
  Endian _pcapEndian = Endian.little;
  int _networkType = 1;

  // Lista de índices (offsets em bytes) onde cada pacote/bloco começa
  final List<int> _packetOffsets = [];
  int _currentIndex = 0;

  bool get isPlaying => _isPlaying;
  bool get isPaused => _isPaused;
  int get totalPackets => _packetOffsets.length;
  int get currentPacketIndex => _currentIndex;

  double get progress => _packetOffsets.isEmpty
      ? 0.0
      : (_currentIndex / _packetOffsets.length).clamp(0.0, 1.0);

  void pause() {
    if (_isPlaying) _isPaused = true;
  }

  void resume() {
    if (_isPlaying) _isPaused = false;
  }

  void stop() {
    _isPlaying = false;
    _isPaused = false;
  }

  /// Pula para uma porcentagem (0.0 a 1.0) da gravação
  void seekTo(double normalizedProgress) {
    if (_packetOffsets.isEmpty) return;
    final target =
        (normalizedProgress.clamp(0.0, 1.0) * (_packetOffsets.length - 1))
            .round();
    _currentIndex = target;
  }

  /// Carrega o arquivo, indexa os pacotes e emite os registros em sequência,
  /// atualizando o progresso.
  ///
  /// A reprodução pode ser pausada, retomada, interrompida ou reposicionada
  /// enquanto o stream está ativo.
  Stream<Map<String, dynamic>> playFile(String filePath) async* {
    final file = File(filePath);
    if (!await file.exists()) return;

    yield* playBytes(await file.readAsBytes());
  }

  /// Reproduz bytes já carregados, inclusive arquivos selecionados no browser.
  Stream<Map<String, dynamic>> playBytes(Uint8List bytes) async* {
    _fileBytes = bytes;
    if (_fileBytes!.length < 4) return;

    _indexPackets();
    if (_packetOffsets.isEmpty) return;

    _isPlaying = true;
    _isPaused = false;
    _currentIndex = 0;

    while (_isPlaying && _currentIndex < _packetOffsets.length) {
      await _waitIfPaused();
      if (!_isPlaying) break;

      final int indexToRead = _currentIndex;
      _currentIndex++;

      final records = _decodePacketAt(indexToRead);
      for (final rec in records) {
        if (!_isPlaying) break;
        rec['_progress'] = progress;
        rec['_packetIndex'] = indexToRead + 1;
        rec['_totalPackets'] = _packetOffsets.length;
        yield rec;
      }

      // Emite atualização de progresso mesmo se o pacote não gerou registro visual
      if (records.isEmpty) {
        yield {
          'category': -1,
          '_progress': progress,
          '_packetIndex': indexToRead + 1,
          '_totalPackets': _packetOffsets.length,
        };
      }

      await _applyDelay();
    }

    _isPlaying = false;
    _isPaused = false;
  }

  /// Mapeia a posição exata de cada quadro PCAP ou bloco ASTERIX para permitir Seek instantâneo
  void _indexPackets() {
    _packetOffsets.clear();
    final bytes = _fileBytes!;
    final view = ByteData.sublistView(bytes);
    final int magic = view.getUint32(0, Endian.little);

    if (magic == 0xa1b2c3d4 ||
        magic == 0xd4c3b2a1 ||
        magic == 0xa1b23c4d ||
        magic == 0x4d3cb2a1) {
      _isPcap = true;
      if (bytes.length < 24) return;
      _pcapEndian = (magic == 0xa1b2c3d4 || magic == 0xa1b23c4d)
          ? Endian.little
          : Endian.big;
      _networkType = view.getUint32(20, _pcapEndian);

      int cursor = 24;
      while (cursor + 16 <= bytes.length) {
        final int inclLen = view.getUint32(cursor + 8, _pcapEndian);
        if (cursor + 16 + inclLen > bytes.length) break;
        _packetOffsets.add(cursor);
        cursor += 16 + inclLen;
      }
    } else {
      _isPcap = false;
      int cursor = 0;
      while (cursor + 3 <= bytes.length) {
        final int length = view.getUint16(cursor + 1, Endian.big);
        if (length < 3 || cursor + length > bytes.length) break;
        _packetOffsets.add(cursor);
        cursor += length;
      }
    }
  }

  /// Decodifica um único pacote indexado
  List<Map<String, dynamic>> _decodePacketAt(int index) {
    final bytes = _fileBytes!;
    final view = ByteData.sublistView(bytes);
    final int offset = _packetOffsets[index];

    if (!_isPcap) {
      final int length = view.getUint16(offset + 1, Endian.big);
      final Uint8List block = bytes.sublist(offset, offset + length);
      return AsterixDecoder.decodeDataBlock(block);
    }

    final int inclLen = view.getUint32(offset + 8, _pcapEndian);
    final Uint8List frame = bytes.sublist(offset + 16, offset + 16 + inclLen);
    final Uint8List? udpPayload = _extractUdpPayload(frame, _networkType);

    if (udpPayload == null || udpPayload.length < 3) return [];

    final List<Map<String, dynamic>> allRecords = [];
    int blockOffset = 0;
    while (blockOffset + 3 <= udpPayload.length) {
      final blockView = ByteData.sublistView(udpPayload, blockOffset);
      final int blockLen = blockView.getUint16(1, Endian.big);

      if (blockLen < 3 || blockOffset + blockLen > udpPayload.length) break;

      final Uint8List asterixBlock = udpPayload.sublist(
        blockOffset,
        blockOffset + blockLen,
      );
      blockOffset += blockLen;

      allRecords.addAll(AsterixDecoder.decodeDataBlock(asterixBlock));
    }
    return allRecords;
  }

  Uint8List? _extractUdpPayload(Uint8List frame, int networkType) {
    final frameView = ByteData.sublistView(frame);
    int ipOffset = 0;

    if (networkType == 1) {
      // Ethernet II (14 bytes) - EtherType fica nos bytes 12 e 13
      if (frame.length < 14) return null;
      int etherType = frameView.getUint16(12, Endian.big);
      ipOffset = 14;

      // Suporte a Tag VLAN 802.1Q (0x8100) - EtherType real fica nos bytes 16 e 17
      if (etherType == 0x8100) {
        if (frame.length < 18) return null;
        etherType = frameView.getUint16(16, Endian.big);
        ipOffset = 18;
      }

      // Verifica se é IPv4 (0x0800)
      if (etherType != 0x0800) return null;
    } else if (networkType == 113) {
      // Linux Cooked Capture (SLL - 16 bytes) - Protocolo fica nos bytes 14 e 15
      if (frame.length < 16) return null;
      int proto = frameView.getUint16(14, Endian.big);
      if (proto != 0x0800) return null;
      ipOffset = 16;
    } else if (networkType == 101) {
      // Raw IP (sem cabeçalho Ethernet)
      ipOffset = 0;
    } else {
      return null;
    }

    // Validação do cabeçalho IPv4
    if (frame.length < ipOffset + 20) return null;
    int versionAndIhl = frameView.getUint8(ipOffset);
    int version = (versionAndIhl >> 4) & 0x0F;
    if (version != 4) return null;

    int ihlBytes = (versionAndIhl & 0x0F) * 4;
    int protocol = frameView.getUint8(ipOffset + 9);

    // Protocolo 17 = UDP
    if (protocol != 17) return null;

    int udpOffset = ipOffset + ihlBytes;
    if (frame.length < udpOffset + 8) return null;

    int payloadOffset = udpOffset + 8;
    if (payloadOffset >= frame.length) return null;

    return frame.sublist(payloadOffset);
  }

  Future<void> _waitIfPaused() async {
    while (_isPaused && _isPlaying) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _applyDelay() async {
    int delayMs = (40 / speedMultiplier).round().clamp(1, 500);
    await Future.delayed(Duration(milliseconds: delayMs));
  }
}
