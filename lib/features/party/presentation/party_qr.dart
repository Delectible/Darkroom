import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

/// A QR code for [data], black on white with its quiet zone.
class PartyQr extends StatelessWidget {
  const PartyQr({super.key, required this.data, this.size = 200});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final image = QrImage(QrCode(payload: QrPayload.fromString(data)));
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .06),
      decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(12)),
      child: CustomPaint(painter: _QrPainter(image), size: Size.square(size)),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final n = image.moduleCount;
    final cell = size.width / n;
    final paint = Paint()
      ..color = const Color(0xFF111111)
      ..isAntiAlias = false;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (image.isDark(r, c)) {
          // (a hair over a cell, so no seams show between neighbours)
          canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell + .5, cell + .5), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.image, image);
}
