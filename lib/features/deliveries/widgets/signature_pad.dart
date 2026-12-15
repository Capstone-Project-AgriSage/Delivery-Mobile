import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Turns the drawn signature into PNG bytes. A provider so widget tests can stand in for the engine's image export.
typedef SignaturePng = Future<Uint8List?> Function(SignatureController controller);

final signaturePngProvider = Provider<SignaturePng>((ref) => (controller) => controller.toPng());

/// Strokes of a signature, kept so the pad can repaint and export them. Each stroke is a list of points.
class SignatureController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];
  Size _size = Size.zero;

  List<List<Offset>> get strokes => List.unmodifiable(_strokes);
  bool get isEmpty => _strokes.every((stroke) => stroke.isEmpty);

  void _start(Offset point) {
    _strokes.add([point]);
    notifyListeners();
  }

  void _extend(Offset point) {
    if (_strokes.isEmpty) return;
    _strokes.last.add(point);
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  /// Strokes on a pad of [size] without a screen, for tests of the export.
  @visibleForTesting
  void debugDraw(Size size, List<List<Offset>> strokes) {
    _size = size;
    _strokes
      ..clear()
      ..addAll(strokes.map((stroke) => [...stroke]));
    notifyListeners();
  }

  /// The signature as a PNG on a white background, at [pixelRatio] times the pad's size; null while empty.
  Future<Uint8List?> toPng({double pixelRatio = 2}) async {
    if (isEmpty || _size.isEmpty) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    canvas.drawRect(Offset.zero & _size, Paint()..color = Colors.white);
    _paintStrokes(canvas, _strokes);
    final image = await recorder.endRecording()
        .toImage((_size.width * pixelRatio).ceil(), (_size.height * pixelRatio).ceil());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

void _paintStrokes(Canvas canvas, List<List<Offset>> strokes) {
  final pen = Paint()
    ..color = const Color(0xFF111827)
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final stroke in strokes) {
    if (stroke.length == 1) {
      canvas.drawCircle(stroke.first, 1.4, pen..style = PaintingStyle.fill);
      pen.style = PaintingStyle.stroke;
      continue;
    }
    final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
    for (final point in stroke.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, pen);
  }
}

/// The recipient signs with a finger (cash refund of an exchange at home). No package: a GestureDetector feeding a
/// CustomPainter, exported with a PictureRecorder.
class SignaturePad extends StatelessWidget {
  const SignaturePad({super.key, required this.controller, this.enabled = true, this.height = 160});

  final SignatureController controller;
  final bool enabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              controller._size = Size(constraints.maxWidth, height);
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: GestureDetector(
                    key: const Key('signature_pad'),
                    behavior: HitTestBehavior.opaque,
                    onPanStart: enabled ? (d) => controller._start(d.localPosition) : null,
                    onPanUpdate: enabled ? (d) => controller._extend(d.localPosition) : null,
                    child: ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) => CustomPaint(
                        painter: _SignaturePainter(controller.strokes),
                        child: controller.isEmpty
                            ? Center(child: Text('Người nhận ký vào đây', style: theme.textTheme.bodySmall))
                            : const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => TextButton.icon(
              key: const Key('signature_clear'),
              onPressed: enabled && !controller.isEmpty ? controller.clear : null,
              icon: const Icon(Icons.refresh),
              label: const Text('Ký lại'),
            ),
          ),
        ),
      ],
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) => _paintStrokes(canvas, strokes);

  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) => true;
}
