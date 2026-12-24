import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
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

  /// A lone dot is a stray touch, not a signature: at least one stroke must have moved.
  bool get isEmpty => _strokes.every((stroke) => stroke.length < 2);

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

/// A drag that belongs to the pad from the first touch. The pad sits in a scrolling form: an ordinary drag would lose
/// every stroke that starts upwards or downwards to the scroll, and the pad would stay empty.
class _InkRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// The recipient signs with a finger (cash refund of an exchange at home). No package: a gesture recognizer feeding a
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
                  child: RawGestureDetector(
                    key: const Key('signature_pad'),
                    behavior: HitTestBehavior.opaque,
                    gestures: {
                      if (enabled)
                        _InkRecognizer: GestureRecognizerFactoryWithHandlers<_InkRecognizer>(
                          _InkRecognizer.new,
                          (recognizer) => recognizer
                            ..onStart = ((d) => controller._start(d.localPosition))
                            ..onUpdate = ((d) => controller._extend(d.localPosition)),
                        ),
                    },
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
