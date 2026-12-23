import 'dart:typed_data';

import 'scheduler.dart';

/// Only bounded raster covers enter Flutter's native decoders. The header is
/// checked independently of server MIME so HTML, SVG and giant declared
/// canvases never reach the image widget. Native decoder still checks body.
void validatePluginImage(Uint8List bytes, String? contentType) {
  final mime = contentType?.split(';').first.trim().toLowerCase();
  int width = 0, height = 0;
  final data = ByteData.sublistView(bytes);
  bool signature(int offset, List<int> values) =>
      bytes.length >= offset + values.length &&
      List.generate(
        values.length,
        (i) => bytes[offset + i] == values[i],
      ).every((v) => v);
  int le24(int offset) =>
      bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16);
  switch (mime) {
    case 'image/png':
      if (bytes.length >= 33 &&
          signature(0, [137, 80, 78, 71, 13, 10, 26, 10]) &&
          signature(12, [73, 72, 68, 82])) {
        width = data.getUint32(16);
        height = data.getUint32(20);
      }
      break;
    case 'image/gif':
      if (bytes.length >= 13 &&
          (signature(0, [71, 73, 70, 56, 55, 97]) ||
              signature(0, [71, 73, 70, 56, 57, 97]))) {
        width = data.getUint16(6, Endian.little);
        height = data.getUint16(8, Endian.little);
      }
      break;
    case 'image/jpeg':
      if (signature(0, [255, 216])) {
        var i = 2;
        while (i + 3 < bytes.length) {
          if (bytes[i++] != 255) break;
          while (i < bytes.length && bytes[i] == 255) {
            i++;
          }
          if (i + 2 >= bytes.length) break;
          final marker = bytes[i++];
          if (marker == 0xd9 || marker == 0xda || marker == 0) break;
          final length = data.getUint16(i);
          if (length < 2 || i + length > bytes.length) break;
          if (const {
                0xc0,
                0xc1,
                0xc2,
                0xc3,
                0xc5,
                0xc6,
                0xc7,
                0xc9,
                0xca,
                0xcb,
                0xcd,
                0xce,
                0xcf,
              }.contains(marker) &&
              length >= 8) {
            height = data.getUint16(i + 3);
            width = data.getUint16(i + 5);
            break;
          }
          i += length;
        }
      }
      break;
    case 'image/webp':
      if (bytes.length >= 25 &&
          signature(0, [82, 73, 70, 70]) &&
          signature(8, [87, 69, 66, 80])) {
        if (bytes.length >= 30 && signature(12, [86, 80, 56, 88])) {
          width = le24(24) + 1;
          height = le24(27) + 1;
        } else if (bytes.length >= 30 &&
            signature(12, [86, 80, 56, 32]) &&
            signature(23, [157, 1, 42])) {
          width = data.getUint16(26, Endian.little) & 0x3fff;
          height = data.getUint16(28, Endian.little) & 0x3fff;
        } else if (signature(12, [86, 80, 56, 76]) && bytes[20] == 0x2f) {
          final packed = data.getUint32(21, Endian.little);
          width = (packed & 0x3fff) + 1;
          height = ((packed >> 14) & 0x3fff) + 1;
        }
      }
      break;
  }
  if (width <= 0 ||
      height <= 0 ||
      width > 4096 ||
      height > 4096 ||
      width * height > 8 * 1024 * 1024) {
    throw const PluginFailure(PluginFailureKind.invalid, '图片格式或尺寸不受支持');
  }
}
