import 'dart:typed_data';

import 'package:asterix/asterix.dart' as ast;

/// Converte blocos ASTERIX ou datagramas contendo blocos concatenados em
/// registros normalizados consumidos pelo controlador do radar.
class AsterixDecoder {
  static final ast.AsterixDecoder _libDecoder = ast.AsterixDecoder();
  // CAT008 scaling factor f (I008/100, bits-24/20), per source SAC/SIC. Spec: f is parameter of SOP message.
  static final Map<String, int> _cat008ScalingFactor = {};

  static int _cat008F(int? sac, int? sic) =>
      _cat008ScalingFactor['${sac ?? -1}/${sic ?? -1}'] ?? 0;

  static List<int> _readFspec(Uint8List data, int startIndex) {
    List<int> fspecBytes = [];
    int index = startIndex;
    while (index < data.length) {
      int byte = data[index];
      fspecBytes.add(byte);
      index++;
      if ((byte & 0x01) == 0) break; // Bit FX == 0 encerra o FSPEC
    }
    return fspecBytes;
  }

  static bool _isPresent(List<int> fspec, int frn) {
    int byteIndex = (frn - 1) ~/ 7;
    if (byteIndex >= fspec.length) return false;
    int bitPosition = 7 - ((frn - 1) % 7);
    return (fspec[byteIndex] & (1 << bitPosition)) != 0;
  }

  static List<Map<String, dynamic>> _decodeCat34(
    ByteData view,
    Uint8List raw,
    int maxLen,
  ) {
    final records = <Map<String, dynamic>>[];
    var offset = 3;

    while (offset < maxLen) {
      final recordStart = offset;
      final fspec = _readFspec(raw, offset);
      if (fspec.isEmpty) break;
      offset += fspec.length;
      if (offset > maxLen) break;

      bool canRead(int count) =>
          offset + count <= maxLen && offset + count <= raw.length;
      int readByte() => view.getUint8(offset++);
      int readUint16() {
        final value = view.getUint16(offset, Endian.big);
        offset += 2;
        return value;
      }

      int readUint24() {
        final value =
            (view.getUint8(offset) << 16) |
            (view.getUint8(offset + 1) << 8) |
            view.getUint8(offset + 2);
        offset += 3;
        return value;
      }

      bool skipFxItem() {
        while (canRead(1)) {
          if ((readByte() & 0x01) == 0) return true;
        }
        return false;
      }

      final data = <String, dynamic>{'category': 34};
      var valid = true;
      for (var frn = 1; frn <= 14 && valid; frn++) {
        if (!_isPresent(fspec, frn)) continue;

        switch (frn) {
          case 1:
            if (!canRead(2)) {
              valid = false;
              break;
            }
            data['sac'] = readByte();
            data['sic'] = readByte();
          case 2:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            data['msgType'] = readByte();
          case 3:
            if (!canRead(3)) {
              valid = false;
              break;
            }
            data['todSeconds'] = readUint24() / 128.0;
          case 4:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            data['azimuthDeg'] = readByte() * (360.0 / 256.0);
          case 5:
            if (!canRead(2)) {
              valid = false;
              break;
            }
            data['rotationPeriodSec'] = readUint16() / 128.0;
          case 6:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            final flags = readByte();
            final hasCom = (flags & 0x80) != 0;
            final hasPsr = (flags & 0x10) != 0;
            final hasSsr = (flags & 0x08) != 0;
            final hasMds = (flags & 0x04) != 0;
            final hasExtension = (flags & 0x01) != 0;
            if (hasExtension && !skipFxItem()) {
              valid = false;
              break;
            }

            final status = <String, Object?>{};
            void addStatus(String name, Object? value) {
              if (value != null) status[name] = value;
            }

            if (hasCom) {
              if (!canRead(1)) {
                valid = false;
                break;
              }
              final value = readByte();
              addStatus('releasedForOperationalUse', (value & 0x80) == 0);
              addStatus('rdpChain', (value & 0x40) != 0 ? 2 : 1);
              addStatus('rdpChainResetOrRestart', (value & 0x20) != 0);
              addStatus('rdpOverload', (value & 0x10) != 0);
              addStatus('transmissionOverload', (value & 0x08) != 0);
              addStatus('monitoringSystemDisconnected', (value & 0x04) != 0);
              addStatus('timeSourceValid', (value & 0x02) == 0);
            }
            if (hasPsr || hasSsr || hasMds) {
              if (!canRead(
                (hasPsr ? 1 : 0) + (hasSsr ? 1 : 0) + (hasMds ? 2 : 0),
              )) {
                valid = false;
                break;
              }
              if (hasPsr) {
                final value = readByte();
                addStatus('psrSelectedAntenna', (value & 0x80) != 0 ? 2 : 1);
                addStatus(
                  'psrChannelSelection',
                  _enumName(
                    ast.PsrChannelSelectionStatus.values,
                    (value >> 5) & 0x03,
                  ),
                );
                addStatus('psrOverload', (value & 0x10) != 0);
                addStatus(
                  'psrMonitoringSystemDisconnected',
                  (value & 0x08) != 0,
                );
              }
              if (hasSsr) {
                final value = readByte();
                addStatus('ssrSelectedAntenna', (value & 0x80) != 0 ? 2 : 1);
                addStatus(
                  'ssrChannelSelection',
                  _enumName(
                    ast.SsrOrMdsChannelSelectionStatus.values,
                    (value >> 5) & 0x03,
                  ),
                );
                addStatus('ssrOverload', (value & 0x10) != 0);
                addStatus(
                  'ssrMonitoringSystemDisconnected',
                  (value & 0x08) != 0,
                );
              }
              if (hasMds) {
                final value = readByte();
                addStatus('mdsSelectedAntenna', (value & 0x80) != 0 ? 2 : 1);
                addStatus(
                  'mdsChannelSelection',
                  _enumName(
                    ast.SsrOrMdsChannelSelectionStatus.values,
                    (value >> 5) & 0x03,
                  ),
                );
                addStatus('mdsOverload', (value & 0x10) != 0);
                addStatus(
                  'mdsMonitoringSystemDisconnected',
                  (value & 0x08) != 0,
                );
                addStatus(
                  'surveillanceCoordinateChannel',
                  (value & 0x04) != 0 ? 2 : 1,
                );
                addStatus('dataLinkChannel', (value & 0x02) != 0 ? 2 : 1);
                addStatus(
                  'surveillanceCoordinateOverload',
                  (value & 0x01) != 0,
                );
                addStatus('dataLinkOverload', (readByte() & 0x80) != 0);
              }
            }
            if (status.isNotEmpty) {
              data['systemConfigurationAndStatus'] = status;
            }
          case 7:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            final flags = readByte();
            final hasExtension = (flags & 0x01) != 0;
            if (hasExtension && !skipFxItem()) {
              valid = false;
              break;
            }
            final optionalBytes =
                ((flags & 0x80) != 0 ? 1 : 0) +
                ((flags & 0x10) != 0 ? 1 : 0) +
                ((flags & 0x08) != 0 ? 1 : 0) +
                ((flags & 0x04) != 0 ? 1 : 0);
            if (!canRead(optionalBytes)) {
              valid = false;
              break;
            }
            offset += optionalBytes;
          case 8:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            final count = readByte();
            if (!canRead(count * 2)) {
              valid = false;
              break;
            }
            final messageCounts = <Map<String, Object>>[];
            for (var index = 0; index < count; index++) {
              final first = readByte();
              final rawType = (first >> 3) & 0x1F;
              final type = rawType < ast.CountType.values.length
                  ? ast.CountType.values[rawType].name
                  : 'unknown';
              messageCounts.add({
                'type': type,
                'count': ((first & 0x07) << 8) | readByte(),
              });
            }
            data['messageCounts'] = messageCounts;
          case 9:
            if (!canRead(8)) {
              valid = false;
              break;
            }
            offset += 8;
          case 10:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            offset++;
          case 11:
            if (!canRead(8)) {
              valid = false;
              break;
            }
            data['radarHeightM'] = readUint16();
            data['radarLat'] = readUint24() * 2.145767 / 100000;
            data['radarLon'] = readUint24() * 2.145767 / 100000;
          case 12:
            if (!canRead(2)) {
              valid = false;
              break;
            }
            data['azimuthErrorDeg'] = readByte().toSigned(8) / 128.0;
            readByte();
          case 13:
          case 14:
            if (!canRead(1)) {
              valid = false;
              break;
            }
            final itemLength = readByte();
            if (itemLength == 0 || !canRead(itemLength - 1)) {
              valid = false;
              break;
            }
            offset += itemLength - 1;
        }
      }

      if (!valid || offset <= recordStart) break;
      records.add(data);
    }

    return records;
  }

  static String _enumName<T extends Enum>(List<T> values, int index) {
    return index < values.length ? values[index].name : 'unknown';
  }

  /// Pula um campo de tamanho variÃ¡vel com bit de extensÃ£o FX (bit 0)
  static int _skipFxField(Uint8List raw, int offset) {
    while (offset < raw.length && (raw[offset] & 0x01) != 0) {
      offset++;
    }
    return offset + 1;
  }

  /// Decodifica um bloco ASTERIX inteiro, que pode conter um ou mais registros
  /// da mesma categoria.
  ///
  /// As categorias suportadas pelo aplicativo são CAT034, CAT048 e CAT008.
  static List<Map<String, dynamic>> decodeDataBlock(Uint8List block) {
    List<Map<String, dynamic>> records = [];
    if (block.length < 3) return records;

    final view = ByteData.sublistView(block);
    int category = view.getUint8(0);
    int totalLength = view.getUint16(1, Endian.big);

    if (totalLength < 3 || block.length < totalLength) return records;

    if (category == 34) {
      return _decodeCat34(view, block, totalLength);
    }

    // CAT 48 uses the external `asterix` package; CAT 8 is decoded locally.
    if (category == 48) {
      try {
        final packet = block.sublist(0, totalLength);
        final decoded = _libDecoder.fromBinary(packet);
        records.addAll(_recordsFromLibDecoded(decoded, category));
      } catch (_) {
        // Se a biblioteca falhar, nÃ£o quebra o fluxo; retorna vazio para o bloco.
      }
      return records;
    }

    int offset = 3;
    while (offset < totalLength) {
      final int recordStart = offset;
      try {
        List<int> fspec = _readFspec(block, offset);
        if (fspec.isEmpty) break;
        offset += fspec.length;
        if (offset > totalLength) break;

        Map<String, dynamic> result;
        if (category == 8) {
          result = _parseCat008(view, block, fspec, offset, totalLength);
        } else {
          break;
        }

        final int nextOffset = (result['nextOffset'] as int?) ?? offset;
        if (nextOffset <= recordStart || nextOffset > totalLength) break;
        offset = nextOffset;

        final data = result['data'];
        if (data is Map<String, dynamic>) {
          records.add(data);
        }
      } catch (_) {
        // Ignora registro truncado/malformado e preserva os jÃ¡ decodificados
        break;
      }
    }
    return records;
  }

  /// Decodifica todos os blocos ASTERIX concatenados em um datagrama.
  static List<Map<String, dynamic>> decodeDatagram(Uint8List datagram) {
    final records = <Map<String, dynamic>>[];
    var offset = 0;

    while (offset + 3 <= datagram.length) {
      final view = ByteData.sublistView(datagram, offset);
      final blockLength = view.getUint16(1, Endian.big);
      if (blockLength < 3 || offset + blockLength > datagram.length) break;

      records.addAll(
        decodeDataBlock(datagram.sublist(offset, offset + blockLength)),
      );
      offset += blockLength;
    }

    return records;
  }

  static List<Map<String, dynamic>> _recordsFromLibDecoded(
    dynamic decoded,
    int category,
  ) {
    final out = <Map<String, dynamic>>[];
    dynamic current = decoded;
    while (current != null) {
      if (category == 48 && current is ast.Asterix48) {
        out.add(_mapCat48(current));
        current = current.next;
      } else {
        break;
      }
    }
    return out;
  }

  static Map<String, dynamic> _mapCat48(ast.Asterix48 rec) {
    final data = <String, dynamic>{
      'category': 48,
      'sac': rec.sac,
      'sic': rec.sic,
    };
    if (rec.detectionType != null) {
      final detectionType = rec.detectionType!;
      final hasPsr = const {
        ast.DetectionType.singlePSRdetection,
        ast.DetectionType.ssrPSRDetection,
        ast.DetectionType.modeSAllCallPSR,
        ast.DetectionType.modeSRollCallPSR,
      }.contains(detectionType);
      final hasSsr = const {
        ast.DetectionType.singleSSRDetection,
        ast.DetectionType.ssrPSRDetection,
        ast.DetectionType.singleModeSAllCall,
        ast.DetectionType.singleModeSRollCall,
        ast.DetectionType.modeSAllCallPSR,
        ast.DetectionType.modeSRollCallPSR,
      }.contains(detectionType);
      data['isPsrOnly'] = detectionType == ast.DetectionType.singlePSRdetection;
      data['hasPsrDetection'] = hasPsr;
      data['hasSsrDetection'] = hasSsr;
      data['hasCombinedDetection'] =
          detectionType == ast.DetectionType.ssrPSRDetection ||
          detectionType == ast.DetectionType.modeSAllCallPSR ||
          detectionType == ast.DetectionType.modeSRollCallPSR;
    }
    if (rec.timeOfDay != null) data['todSeconds'] = rec.timeOfDay;
    if (rec.rho != null) data['rhoNm'] = rec.rho;
    if (rec.theta != null) data['thetaDeg'] = rec.theta;
    if (rec.mode3ACode != null && rec.mode3ACode!.isNotEmpty) {
      data['squawk'] = rec.mode3ACode;
    }
    if (rec.mode3ACodeValidated != null) {
      data['mode3ACodeValidated'] = rec.mode3ACodeValidated;
    }
    if (rec.mode3ACodeGarbled != null) {
      data['mode3ACodeGarbled'] = rec.mode3ACodeGarbled;
    }
    if (rec.flightLevel != null) data['flightLevel'] = rec.flightLevel;
    if (rec.aircraftMSAddress != null) {
      data['icao'] = rec.aircraftMSAddress!
          .toRadixString(16)
          .toUpperCase()
          .padLeft(6, '0');
    }
    final callsign = rec.aircraftIdentification?.trim();
    if (callsign != null && callsign.isNotEmpty) {
      data['callsign'] = callsign;
    }
    if (rec.trackNumber != null) data['trackNumber'] = rec.trackNumber;
    if (rec.trackGroundSpeed != null) {
      // Biblioteca fornece velocidade em NM/s; a aplicaÃ§Ã£o consome nÃ³s (kt).
      data['speedKt'] = rec.trackGroundSpeed! * 3600.0;
    }
    if (rec.trackHeading != null) data['headingDeg'] = rec.trackHeading;
    if (rec.ssrPlotRunlength != null) {
      data['ssrPlotRunlengthKm'] = rec.ssrPlotRunlength;
    }
    if (rec.numberOfReceivedMssrReplies != null) {
      data['ssrReplyCount'] = rec.numberOfReceivedMssrReplies;
    }
    if (rec.amplitudeOfMssrReply != null) {
      data['ssrAmplitudeDbm'] = rec.amplitudeOfMssrReply;
    }
    if (rec.primaryPlotRunlength != null) {
      data['psrPlotRunlengthKm'] = rec.primaryPlotRunlength;
    }
    if (rec.amplitudeOfprimaryPlot != null) {
      data['psrAmplitudeDbm'] = rec.amplitudeOfprimaryPlot;
    }
    if (rec.differenceInRangeBetweenPsrAndSsrplot != null) {
      data['psrSsrRangeDifferenceNm'] =
          rec.differenceInRangeBetweenPsrAndSsrplot;
    }
    if (rec.differenceInAzimuthBetweenPsrAndSsrplot != null) {
      data['psrSsrAzimuthDifferenceDeg'] =
          rec.differenceInAzimuthBetweenPsrAndSsrplot;
    }
    return data;
  }

  static Map<String, dynamic> _parseCat008(
    ByteData view,
    Uint8List raw,
    List<int> fspec,
    int offset,
    int maxLen,
  ) {
    Map<String, dynamic> data = {
      'category': 8,
      'vectors': <Map<String, dynamic>>[],
    };
    int intensity = 2;
    final List<Map<String, dynamic>> allVectors = [];

    bool canRead(int bytes) =>
        offset + bytes <= maxLen && offset + bytes <= raw.length;
    // 2^(p+f) as double, p can be -6 or -7
    double scalePow(int p, int f) {
      final int e = p + f;
      if (e >= 0) return (1 << e).toDouble();
      return 1.0 / (1 << -e);
    }

    int? sac = data['sac'] as int?;
    int? sic = data['sic'] as int?;

    // FRN 1: I008/010 Data Source Identifier (SAC/SIC - 2 bytes)
    if (_isPresent(fspec, 1) && canRead(2)) {
      sac = view.getUint8(offset);
      sic = view.getUint8(offset + 1);
      data['sac'] = sac;
      data['sic'] = sic;
      offset += 2;
    } else if (_isPresent(fspec, 1)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    int f = _cat008F(sac, sic);

    // FRN 2: I008/000 Message Type (1 byte). 1=polar,2=cart start/length,3=contour,4=cart start/end,254=SOP,255=EOP
    if (_isPresent(fspec, 2) && canRead(1)) {
      final int msgType = view.getUint8(offset);
      data['msgType'] = msgType;
      data['isSop'] = msgType == 254;
      data['isEop'] = msgType == 255;
      offset += 1;
    } else if (_isPresent(fspec, 2)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 3: I008/020 Vector Qualifier (1+ bytes FX)
    if (_isPresent(fspec, 3) && canRead(1)) {
      int vq = view.getUint8(offset);
      // I008/020 (CAT008): ORG(b8), I(b7-b5, 0-7), S(b4, 0=0°/N, 1=90° wrt North), TST(b3), ER(b2), FX(b1)
      final int org = (vq >> 7) & 0x01;
      intensity = (vq >> 4) & 0x07;
      final bool shadingNorth90 = ((vq >> 3) & 0x01) == 1;
      data['org'] = org;
      data['intensity'] = intensity;
      data['shadingNorth90'] = shadingNorth90;
      offset = _skipFxField(raw, offset);
    } else if (_isPresent(fspec, 3)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // Pré-leitura de I008/100 (FRN9) para obter f antes de decodificar campos de distância.
    if (_isPresent(fspec, 9)) {
      int scan = offset;
      bool scanOk = true;
      int scanFrn(int frn, int sizeIfPresent) {
        if (!scanOk) return scan;
        if (_isPresent(fspec, frn)) {
          if (scan + sizeIfPresent > maxLen ||
              scan + sizeIfPresent > raw.length) {
            scanOk = false;
            return scan;
          }
          scan += sizeIfPresent;
        }
        return scan;
      }

      // FRN4: REP + n*6 or n*3 (036)
      if (_isPresent(fspec, 4) && scanOk) {
        if (scan + 1 <= maxLen) {
          final rep = raw[scan];
          scan += 1;
          if (scan + rep * 6 <= maxLen) {
            scan += rep * 6;
          } else if (scan + rep * 3 <= maxLen) {
            scan += rep * 3;
          } else {
            scanOk = false;
          }
        } else {
          scanOk = false;
        }
      }
      // FRN5: REP + n*4 (034)
      if (_isPresent(fspec, 5) && scanOk) {
        if (scan + 1 <= maxLen) {
          final rep = raw[scan];
          scan += 1;
          if (scan + rep * 4 <= maxLen) {
            scan += rep * 4;
          } else {
            scanOk = false;
          }
        } else {
          scanOk = false;
        }
      }
      scanFrn(6, 2); // I008/040
      // FRN7: REP + n*4 or n*2 (050)
      if (_isPresent(fspec, 7) && scanOk) {
        if (scan + 1 <= maxLen) {
          final rep = raw[scan];
          scan += 1;
          if (scan + rep * 4 <= maxLen) {
            scan += rep * 4;
          } else if (scan + rep * 2 <= maxLen) {
            scan += rep * 2;
          } else {
            scanOk = false;
          }
        } else {
          scanOk = false;
        }
      }
      scanFrn(8, 3); // I008/090
      if (scanOk &&
          _isPresent(fspec, 9) &&
          scan + 3 <= maxLen &&
          scan + 3 <= raw.length) {
        final int b1 = view.getUint8(scan);
        int fRaw = (b1 >> 3) & 0x1F;
        if ((fRaw & 0x10) != 0) fRaw -= 0x20;
        f = fRaw;
        data['scalingFactorF'] = f;
        if (sac != null && sic != null) {
          _cat008ScalingFactor['$sac/$sic'] = f;
        }
      }
    }

    // FRN 4 (standard UAP): I008/036 Sequence of Cartesian Vectors in SPF Notation (REP + 3*n: X,Y,Length; LSB 2^(-6+f) NM)
    // Tolerância: alguns feeds usam 6 bytes (X,Y int16 + Length uint16). Compatibilidade com feed atual: prioriza 6*n quando couber.
    if (_isPresent(fspec, 4) && canRead(1)) {
      int rep = view.getUint8(offset);
      offset += 1;
      final double lsb = scalePow(-6, f);
      if (canRead(rep * 6)) {
        for (int i = 0; i < rep && canRead(6); i++) {
          final double x = view.getInt16(offset, Endian.big) * lsb;
          final double y = view.getInt16(offset + 2, Endian.big) * lsb;
          final double length = view.getUint16(offset + 4, Endian.big) * lsb;
          allVectors.add({
            'type': 'cartesian',
            'x': x,
            'y': y,
            'length': length,
          });
          offset += 6;
        }
      } else if (canRead(rep * 3)) {
        for (int i = 0; i < rep && canRead(3); i++) {
          final int xRaw = view.getInt8(offset);
          final int yRaw = view.getInt8(offset + 1);
          final int lenRaw = view.getUint8(offset + 2);
          allVectors.add({
            'type': 'cartesian',
            'x': xRaw * lsb,
            'y': yRaw * lsb,
            'length': lenRaw * lsb,
          });
          offset += 3;
        }
      } else {
        return {'data': data, 'nextOffset': maxLen};
      }
    } else if (_isPresent(fspec, 4)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 5 (standard UAP): I008/034 Sequence of Polar Vectors in SPF Notation (REP + 4*n: start,end,azimuth; LSB range 2^(-7+f) NM)
    if (_isPresent(fspec, 5) && canRead(1)) {
      int rep = view.getUint8(offset);
      offset += 1;
      final double rangeLsb = scalePow(-7, f);
      for (int i = 0; i < rep && canRead(4); i++) {
        final double startRho = view.getUint8(offset) * rangeLsb;
        final double endRho = view.getUint8(offset + 1) * rangeLsb;
        final double theta =
            view.getUint16(offset + 2, Endian.big) * (360.0 / 65536.0);
        allVectors.add({
          'type': 'polar',
          'startRho': startRho,
          'endRho': endRho,
          'theta': theta,
        });
        offset += 4;
      }
    } else if (_isPresent(fspec, 5)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 6 (standard UAP): I008/040 Contour Identifier (2 bytes)
    if (_isPresent(fspec, 6) && canRead(2)) {
      data['contourId'] = view.getUint16(offset, Endian.big);
      offset += 2;
    } else if (_isPresent(fspec, 6)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 7 (standard UAP): I008/050 Sequence of Contour Points in SPF Notation (REP + 2*n: X,Y int8; LSB 2^(-6+f) NM)
    // Tolerância: alguns feeds usam 4 bytes por ponto (int16/64). Preferimos 4*n quando couber (compatibilidade anterior).
    if (_isPresent(fspec, 7) && canRead(1)) {
      int rep = view.getUint8(offset);
      offset += 1;
      final List<Map<String, dynamic>> contour = [];
      final double lsb = scalePow(-6, f);
      if (canRead(rep * 4)) {
        for (int i = 0; i < rep && canRead(4); i++) {
          final double x = view.getInt16(offset, Endian.big) * lsb;
          final double y = view.getInt16(offset + 2, Endian.big) * lsb;
          contour.add({'type': 'contour', 'x': x, 'y': y});
          offset += 4;
        }
      } else if (canRead(rep * 2)) {
        for (int i = 0; i < rep && canRead(2); i++) {
          final double x = view.getInt8(offset) * lsb;
          final double y = view.getInt8(offset + 1) * lsb;
          contour.add({'type': 'contour', 'x': x, 'y': y});
          offset += 2;
        }
      } else {
        return {'data': data, 'nextOffset': maxLen};
      }
      if (contour.isNotEmpty) {
        data['vectors'] = contour;
      }
    } else if (_isPresent(fspec, 7)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 8 (standard UAP): I008/090 Time of Day (3 bytes, LSB 1/128s)
    if (_isPresent(fspec, 8) && canRead(3)) {
      data['todSeconds'] =
          view.getUint8(offset) * 65536 +
          view.getUint8(offset + 1) * 256 +
          view.getUint8(offset + 2);
      data['todSeconds'] = (data['todSeconds'] as int) / 128.0;
      offset += 3;
    } else if (_isPresent(fspec, 8)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 9 (standard UAP): I008/100 Processing Status (3+ bytes, FX). bits-24/20 = f (2's complement, bit-24 sign)
    if (_isPresent(fspec, 9) && canRead(3)) {
      final int b1 = view.getUint8(offset);
      final int b3 = view.getUint8(offset + 2);
      int fRaw =
          (b1 >> 3) & 0x1F; // bits 24..20 of first 3-octet part => b1 bits 7..3
      if ((fRaw & 0x10) != 0) fRaw -= 0x20; // 5-bit two's complement
      f = fRaw;
      data['scalingFactorF'] = f;
      if (sac != null && sic != null) {
        _cat008ScalingFactor['$sac/$sic'] = f;
      }
      // skip variable-length FX extents starting at first part (FX is bit 1 of octet 3, i.e. b3 bit0)
      offset += 3;
      int fxByte = b3;
      while ((fxByte & 0x01) != 0) {
        if (!canRead(1)) return {'data': data, 'nextOffset': maxLen};
        fxByte = view.getUint8(offset);
        offset += 1;
      }
    } else if (_isPresent(fspec, 9)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 10 (standard UAP): I008/110 Station Configuration Status (1+ bytes FX)
    if (_isPresent(fspec, 10) && canRead(1)) {
      offset = _skipFxField(raw, offset);
    } else if (_isPresent(fspec, 10)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 11 (standard UAP): I008/120 Total Number of Items Constituting One Weather Picture (2 bytes)
    if (_isPresent(fspec, 11) && canRead(2)) {
      data['totalItems'] = view.getUint16(offset, Endian.big);
      offset += 2;
    } else if (_isPresent(fspec, 11)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 12 (standard UAP): I008/038 Sequence of Weather Vectors in SPF Notation (REP + 4*n: X1,Y1,X2,Y2; LSB 2^(-6+f) NM)
    if (_isPresent(fspec, 12) && canRead(1)) {
      int rep = view.getUint8(offset);
      offset += 1;
      final double lsb = scalePow(-6, f);
      for (int i = 0; i < rep && canRead(4); i++) {
        final double x1 = view.getInt8(offset) * lsb;
        final double y1 = view.getInt8(offset + 1) * lsb;
        final double x2 = view.getInt8(offset + 2) * lsb;
        final double y2 = view.getInt8(offset + 3) * lsb;
        allVectors.add({
          'type': 'segment',
          'x1': x1,
          'y1': y1,
          'x2': x2,
          'y2': y2,
        });
        offset += 4;
      }
    } else if (_isPresent(fspec, 12)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 13: SP - Special Purpose Field (1 byte length + data)
    if (_isPresent(fspec, 13) && canRead(1)) {
      int spLen = view.getUint8(offset);
      offset += 1;
      if (!canRead(spLen)) return {'data': data, 'nextOffset': maxLen};
      offset += spLen;
    } else if (_isPresent(fspec, 13)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    // FRN 14: RE - Reserved Expansion Field (1 byte length + data)
    if (_isPresent(fspec, 14) && canRead(1)) {
      int reLen = view.getUint8(offset);
      offset += 1;
      if (!canRead(reLen)) return {'data': data, 'nextOffset': maxLen};
      offset += reLen;
    } else if (_isPresent(fspec, 14)) {
      return {'data': data, 'nextOffset': maxLen};
    }

    if (data['vectors'] is List &&
        (data['vectors'] as List).isEmpty &&
        allVectors.isNotEmpty) {
      data['vectors'] = allVectors;
    }

    return {'data': data, 'nextOffset': offset};
  }
}
