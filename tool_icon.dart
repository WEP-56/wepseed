import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

// flutter test tool_icon.dart — original Wepseed orbit, in 1024-unit coordinates.
void main() {
  test('export launcher resources', () async {
    final path = Path()
      ..moveTo(226, 328)
      ..lineTo(339, 328)
      ..lineTo(480, 616)
      ..lineTo(398, 656)
      ..close()
      ..moveTo(443, 328)
      ..lineTo(548, 328)
      ..lineTo(692, 613)
      ..quadraticBezierTo(662, 643, 621, 670)
      ..close()
      ..moveTo(374, 295)
      ..cubicTo(484, 172, 676, 195, 751, 299)
      ..quadraticBezierTo(760, 311, 758, 328)
      ..cubicTo(666, 215, 511, 208, 412, 295)
      ..close()
      ..moveTo(710, 238)
      ..cubicTo(889, 112, 930, 331, 661, 511)
      ..cubicTo(797, 379, 855, 199, 710, 238)
      ..close()
      ..moveTo(288, 570)
      ..cubicTo(193, 801, 433, 681, 559, 606)
      ..cubicTo(348, 776, 136, 808, 288, 570)
      ..close()
      ..moveTo(446, 728)
      ..lineTo(480, 717)
      ..cubicTo(646, 773, 805, 614, 786, 433)
      ..lineTo(808, 414)
      ..cubicTo(845, 629, 642, 819, 446, 728)
      ..close();
    path.fillType = PathFillType.nonZero;
    final icons = <Uint8List>[];
    for (final size in [0, 1024, 256, 128, 64, 48, 32, 24, 16]) {
      final recorder = PictureRecorder();
      final c = Canvas(recorder)..scale(4);
      if (size != 0) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(0, 0, 1024, 1024),
            const Radius.circular(204),
          ),
          Paint()..color = const Color(0xff0a0a0a),
        );
      }
      c.translate(512, 512);
      c.scale(size == 0 ? 1 : 1.08);
      c.translate(-538, -478);
      c.drawPath(path, Paint()..color = const Color(0xffffffff));
      final picture = recorder.endRecording();
      final frame = picture.toImageSync(4096, 4096);
      final data = await frame.toByteData();
      final src = im.Image.fromBytes(
        width: 4096,
        height: 4096,
        bytes: data!.buffer,
        numChannels: 4,
      );
      frame.dispose();
      picture.dispose();
      final n = size == 0 ? 1024 : size;
      final out = im.copyResize(
        src,
        width: n,
        interpolation: im.Interpolation.average,
      );
      if (size == 0) {
        for (final p in out) {
          p.r = p.g = p.b = 255;
        }
      }
      final bytes = im.encodePng(out);
      if (size >= 1024 || size == 0) {
        File(
          'assets/icon/app_icon${size == 0 ? '_fg' : ''}.png',
        ).writeAsBytesSync(bytes);
      } else {
        icons.add(bytes);
      }
    }
    final header = ByteData(6 + 16 * icons.length)
      ..setUint16(2, 1, Endian.little)
      ..setUint16(4, icons.length, Endian.little);
    var offset = header.lengthInBytes;
    for (final (i, bytes) in icons.indexed) {
      final p = 6 + 16 * i;
      final n = im.decodePng(bytes)!.width;
      header
        ..setUint8(p, n)
        ..setUint8(p + 1, n)
        ..setUint16(p + 4, 1, Endian.little)
        ..setUint16(p + 6, 32, Endian.little)
        ..setUint32(p + 8, bytes.length, Endian.little)
        ..setUint32(p + 12, offset, Endian.little);
      offset += bytes.length;
    }
    File('windows/runner/resources/app_icon.ico').writeAsBytesSync([
      ...header.buffer.asUint8List(),
      ...icons.expand((b) => b),
    ]);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
