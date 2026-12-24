import 'dart:convert';
import 'dart:typed_data';

class MetadataField {
  final String group;
  final String key;
  final String value;
  final bool isSensitive;

  const MetadataField({
    required this.group,
    required this.key,
    required this.value,
    this.isSensitive = false,
  });
}

class ImageMetadataReport {
  final String format;
  final int totalBytes;
  final int? width;
  final int? height;
  final bool hasExif;
  final bool hasGps;
  final bool hasXmpOrIptc;
  final bool hasCommentsOrText;
  final List<MetadataField> fields;
  final List<String> removableSegments;

  const ImageMetadataReport({
    required this.format,
    required this.totalBytes,
    this.width,
    this.height,
    this.hasExif = false,
    this.hasGps = false,
    this.hasXmpOrIptc = false,
    this.hasCommentsOrText = false,
    this.fields = const [],
    this.removableSegments = const [],
  });

  bool get hasRemovableMetadata =>
      hasExif || hasGps || hasXmpOrIptc || hasCommentsOrText || removableSegments.isNotEmpty;
}

class StripMetadataResult {
  final Uint8List cleanedBytes;
  final int removedBytes;
  final List<String> removedSegments;
  final String format;

  const StripMetadataResult({
    required this.cleanedBytes,
    required this.removedBytes,
    required this.removedSegments,
    required this.format,
  });
}

/// Pure-Dart JPEG & PNG metadata viewer and lossless EXIF/XMP/IPTC/text stripper.
abstract final class ExifMetadataUtils {
  static bool isJpeg(Uint8List bytes) =>
      bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;

  static bool isPng(Uint8List bytes) =>
      bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;

  static ImageMetadataReport inspect(Uint8List bytes) {
    if (isJpeg(bytes)) return _inspectJpeg(bytes);
    if (isPng(bytes)) return _inspectPng(bytes);
    return ImageMetadataReport(
      format: 'Binary / Unknown',
      totalBytes: bytes.length,
      fields: [
        MetadataField(
          group: 'File',
          key: 'Size',
          value: '${bytes.length} bytes',
        ),
      ],
    );
  }

  /// Strips EXIF (APP1), IPTC (APP13), ICC/APP2-APP15 (except APP0 JFIF), COM,
  /// and PNG eXIf/tEXt/iTXt/zTXt/tIME chunks while preserving pixel payload.
  static StripMetadataResult stripMetadata(Uint8List bytes) {
    if (isJpeg(bytes)) return _stripJpeg(bytes);
    if (isPng(bytes)) return _stripPng(bytes);
    return StripMetadataResult(
      cleanedBytes: Uint8List.fromList(bytes),
      removedBytes: 0,
      removedSegments: const [],
      format: 'Unknown',
    );
  }

  static ImageMetadataReport _inspectJpeg(Uint8List bytes) {
    final fields = <MetadataField>[];
    final removable = <String>[];
    bool hasExif = false;
    bool hasGps = false;
    bool hasXmpOrIptc = false;
    bool hasComments = false;
    int? width;
    int? height;

    int i = 2;
    while (i + 1 < bytes.length) {
      if (bytes[i] != 0xFF) break;
      while (i < bytes.length && bytes[i] == 0xFF) {
        i++;
      }
      if (i >= bytes.length) break;
      final marker = bytes[i++];
      if (marker == 0xD9 || marker == 0xDA) break; // EOI or SOS (image stream starts)
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
      if (i + 2 > bytes.length) break;
      final segLen = (bytes[i] << 8) | bytes[i + 1];
      if (segLen < 2 || i + segLen > bytes.length) break;
      final payloadStart = i + 2;
      final payloadEnd = i + segLen;
      final payload = Uint8List.sublistView(bytes, payloadStart, payloadEnd);

      if ((marker == 0xC0 || marker == 0xC1 || marker == 0xC2) && payload.length >= 5) {
        height = (payload[1] << 8) | payload[2];
        width = (payload[3] << 8) | payload[4];
      } else if (marker == 0xE1) {
        if (payload.length >= 6 && _asciiStartsWith(payload, 'Exif\x00\x00')) {
          hasExif = true;
          removable.add('APP1 (EXIF • ${payload.length} B)');
          final tiff = Uint8List.sublistView(payload, 6);
          final parsed = _parseTiffExif(tiff);
          hasGps = parsed.hasGps;
          fields.addAll(parsed.fields);
        } else if (payload.length >= 29 &&
            _asciiStartsWith(payload, 'http://ns.adobe.com/xap/1.0/')) {
          hasXmpOrIptc = true;
          removable.add('APP1 (XMP • ${payload.length} B)');
          fields.add(
            MetadataField(
              group: 'XMP',
              key: 'Adobe XMP Packet',
              value: '${payload.length} bytes embedded',
              isSensitive: true,
            ),
          );
        } else {
          removable.add('APP1 (${payload.length} B)');
        }
      } else if (marker == 0xED) {
        hasXmpOrIptc = true;
        removable.add('APP13 (IPTC/Photoshop • ${payload.length} B)');
        fields.add(
          MetadataField(
            group: 'IPTC',
            key: 'Photoshop / IPTC',
            value: '${payload.length} bytes embedded',
            isSensitive: true,
          ),
        );
      } else if (marker == 0xFE) {
        hasComments = true;
        removable.add('COM (Comment • ${payload.length} B)');
        final text = utf8.decode(payload, allowMalformed: true).trim();
        if (text.isNotEmpty) {
          fields.add(
            MetadataField(
              group: 'Comment',
              key: 'JPEG COM',
              value: text.length > 120 ? '${text.substring(0, 120)}…' : text,
              isSensitive: true,
            ),
          );
        }
      } else if (marker >= 0xE2 && marker <= 0xEF) {
        removable.add('APP${marker - 0xE0} (${payload.length} B)');
      }

      i = payloadEnd;
    }

    if (width != null && height != null) {
      fields.insert(
        0,
        MetadataField(
          group: 'Image',
          key: 'Dimensions',
          value: '$width × $height px',
        ),
      );
    }
    fields.insert(
      0,
      MetadataField(
        group: 'Image',
        key: 'Format',
        value: 'JPEG (${bytes.length} bytes)',
      ),
    );

    return ImageMetadataReport(
      format: 'JPEG',
      totalBytes: bytes.length,
      width: width,
      height: height,
      hasExif: hasExif,
      hasGps: hasGps,
      hasXmpOrIptc: hasXmpOrIptc,
      hasCommentsOrText: hasComments,
      fields: fields,
      removableSegments: removable,
    );
  }

  static StripMetadataResult _stripJpeg(Uint8List bytes) {
    final out = BytesBuilder(copy: false);
    final removedSegments = <String>[];
    out.addByte(0xFF);
    out.addByte(0xD8);

    int i = 2;
    while (i + 1 < bytes.length) {
      if (bytes[i] != 0xFF) {
        out.add(Uint8List.sublistView(bytes, i));
        break;
      }
      final markerStart = i;
      while (i < bytes.length && bytes[i] == 0xFF) {
        i++;
      }
      if (i >= bytes.length) break;
      final marker = bytes[i++];
      if (marker == 0xDA || marker == 0xD9) {
        out.add(Uint8List.sublistView(bytes, markerStart));
        break;
      }
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        out.add(Uint8List.sublistView(bytes, markerStart, i));
        continue;
      }
      if (i + 2 > bytes.length) {
        out.add(Uint8List.sublistView(bytes, markerStart));
        break;
      }
      final segLen = (bytes[i] << 8) | bytes[i + 1];
      if (segLen < 2 || i + segLen > bytes.length) {
        out.add(Uint8List.sublistView(bytes, markerStart));
        break;
      }
      final segEnd = i + segLen;

      final shouldDrop = (marker == 0xE1) || // APP1 EXIF/XMP
          (marker >= 0xE2 && marker <= 0xEF) || // APP2..APP15 incl IPTC/APP13
          marker == 0xFE; // COM comment

      if (shouldDrop) {
        final label = marker == 0xFE
            ? 'COM'
            : marker == 0xE1
                ? 'APP1/EXIF'
                : marker == 0xED
                    ? 'APP13/IPTC'
                    : 'APP${marker - 0xE0}';
        removedSegments.add('$label (${segEnd - markerStart} B)');
      } else {
        out.add(Uint8List.sublistView(bytes, markerStart, segEnd));
      }
      i = segEnd;
    }

    final cleaned = out.toBytes();
    final removed = (bytes.length - cleaned.length).clamp(0, bytes.length);
    return StripMetadataResult(
      cleanedBytes: cleaned,
      removedBytes: removed,
      removedSegments: removedSegments,
      format: 'JPEG',
    );
  }

  static ImageMetadataReport _inspectPng(Uint8List bytes) {
    final fields = <MetadataField>[];
    final removable = <String>[];
    bool hasExif = false;
    bool hasGps = false;
    bool hasXmp = false;
    bool hasText = false;
    int? width;
    int? height;

    int offset = 8;
    while (offset + 12 <= bytes.length) {
      final bd = ByteData.sublistView(bytes, offset, offset + 4);
      final len = bd.getUint32(0, Endian.big);
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      final dataStart = offset + 8;
      final dataEnd = dataStart + len;
      if (dataEnd + 4 > bytes.length) break;
      final data = Uint8List.sublistView(bytes, dataStart, dataEnd);

      if (type == 'IHDR' && len >= 8) {
        final ihdr = ByteData.sublistView(data);
        width = ihdr.getUint32(0, Endian.big);
        height = ihdr.getUint32(4, Endian.big);
      } else if (type == 'eXIf') {
        hasExif = true;
        removable.add('eXIf ($len B)');
        final parsed = _parseTiffExif(data);
        hasGps = parsed.hasGps;
        fields.addAll(parsed.fields);
      } else if (type == 'tEXt' || type == 'iTXt' || type == 'zTXt') {
        hasText = true;
        if (type == 'iTXt' &&
            utf8.decode(data, allowMalformed: true).contains('XML:com.adobe.xmp')) {
          hasXmp = true;
        }
        removable.add('$type ($len B)');
        final nul = data.indexOf(0);
        final key = nul > 0 ? utf8.decode(data.sublist(0, nul), allowMalformed: true) : type;
        final rawVal = nul >= 0 && nul + 1 < data.length
            ? utf8.decode(data.sublist(nul + 1), allowMalformed: true).replaceAll('\x00', ' ')
            : 'Compressed / binary ($len B)';
        fields.add(
          MetadataField(
            group: 'PNG Text',
            key: key,
            value: rawVal.length > 100 ? '${rawVal.substring(0, 100)}…' : rawVal,
            isSensitive: true,
          ),
        );
      } else if (type == 'tIME') {
        hasText = true;
        removable.add('tIME ($len B)');
        if (data.length >= 7) {
          final year = (data[0] << 8) | data[1];
          fields.add(
            MetadataField(
              group: 'PNG Time',
              key: 'Last Modified',
              value:
                  '$year-${data[2].toString().padLeft(2, '0')}-${data[3].toString().padLeft(2, '0')} '
                  '${data[4].toString().padLeft(2, '0')}:${data[5].toString().padLeft(2, '0')}:${data[6].toString().padLeft(2, '0')}',
              isSensitive: true,
            ),
          );
        }
      }

      offset = dataEnd + 4;
      if (type == 'IEND') break;
    }

    if (width != null && height != null) {
      fields.insert(
        0,
        MetadataField(
          group: 'Image',
          key: 'Dimensions',
          value: '$width × $height px',
        ),
      );
    }
    fields.insert(
      0,
      MetadataField(
        group: 'Image',
        key: 'Format',
        value: 'PNG (${bytes.length} bytes)',
      ),
    );

    return ImageMetadataReport(
      format: 'PNG',
      totalBytes: bytes.length,
      width: width,
      height: height,
      hasExif: hasExif,
      hasGps: hasGps,
      hasXmpOrIptc: hasXmp,
      hasCommentsOrText: hasText,
      fields: fields,
      removableSegments: removable,
    );
  }

  static StripMetadataResult _stripPng(Uint8List bytes) {
    final out = BytesBuilder(copy: false);
    final removedSegments = <String>[];
    out.add(Uint8List.sublistView(bytes, 0, 8));

    const dropChunks = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};
    int offset = 8;
    while (offset + 12 <= bytes.length) {
      final bd = ByteData.sublistView(bytes, offset, offset + 4);
      final len = bd.getUint32(0, Endian.big);
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      final chunkEnd = offset + 12 + len;
      if (chunkEnd > bytes.length) {
        out.add(Uint8List.sublistView(bytes, offset));
        break;
      }
      if (dropChunks.contains(type)) {
        removedSegments.add('$type (${len + 12} B)');
      } else {
        out.add(Uint8List.sublistView(bytes, offset, chunkEnd));
      }
      offset = chunkEnd;
      if (type == 'IEND') break;
    }

    final cleaned = out.toBytes();
    return StripMetadataResult(
      cleanedBytes: cleaned,
      removedBytes: (bytes.length - cleaned.length).clamp(0, bytes.length),
      removedSegments: removedSegments,
      format: 'PNG',
    );
  }

  static ({List<MetadataField> fields, bool hasGps}) _parseTiffExif(Uint8List tiff) {
    final fields = <MetadataField>[];
    bool hasGps = false;
    if (tiff.length < 8) return (fields: fields, hasGps: false);

    final isLittle = tiff[0] == 0x49 && tiff[1] == 0x49;
    final isBig = tiff[0] == 0x4D && tiff[1] == 0x4D;
    if (!isLittle && !isBig) return (fields: fields, hasGps: false);

    final endian = isLittle ? Endian.little : Endian.big;
    final bd = ByteData.sublistView(tiff);
    final magic = bd.getUint16(2, endian);
    if (magic != 0x002A) return (fields: fields, hasGps: false);

    final ifdOffset = bd.getUint32(4, endian);
    if (ifdOffset + 2 > tiff.length) return (fields: fields, hasGps: false);

    const tagNames = <int, String>{
      0x010F: 'Camera Make',
      0x0110: 'Camera Model',
      0x0112: 'Orientation',
      0x0131: 'Software',
      0x0132: 'Date / Time',
      0x013B: 'Artist',
      0x8298: 'Copyright',
      0x8769: 'Exif Sub-IFD',
      0x8825: 'GPS IFD',
    };

    final count = bd.getUint16(ifdOffset, endian);
    for (int idx = 0; idx < count; idx++) {
      final entryOffset = ifdOffset + 2 + idx * 12;
      if (entryOffset + 12 > tiff.length) break;
      final tag = bd.getUint16(entryOffset, endian);
      final type = bd.getUint16(entryOffset + 2, endian);
      final numValues = bd.getUint32(entryOffset + 4, endian);

      if (tag == 0x8825) {
        hasGps = true;
        fields.add(
          const MetadataField(
            group: 'GPS',
            key: 'GPS Location Block',
            value: 'Present — strip before sharing',
            isSensitive: true,
          ),
        );
        continue;
      }

      final name = tagNames[tag];
      if (name == null || tag == 0x8769) continue;

      String value = '';
      if (type == 2 && numValues > 0) {
        // ASCII string
        final strOffset = numValues <= 4
            ? entryOffset + 8
            : bd.getUint32(entryOffset + 8, endian);
        if (strOffset + numValues <= tiff.length) {
          value = utf8
              .decode(
                Uint8List.sublistView(tiff, strOffset, strOffset + numValues),
                allowMalformed: true,
              )
              .replaceAll('\x00', '')
              .trim();
        }
      } else if (type == 3 && numValues >= 1) {
        final shortVal = bd.getUint16(entryOffset + 8, endian);
        value = '$shortVal';
      }

      if (value.isNotEmpty) {
        fields.add(
          MetadataField(
            group: 'EXIF',
            key: name,
            value: value,
            isSensitive: tag == 0x0132 || tag == 0x013B || tag == 0x010F || tag == 0x0110,
          ),
        );
      }
    }

    return (fields: fields, hasGps: hasGps);
  }

  static bool _asciiStartsWith(Uint8List bytes, String prefix) {
    if (bytes.length < prefix.length) return false;
    for (int i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix.codeUnitAt(i)) return false;
    }
    return true;
  }
}
