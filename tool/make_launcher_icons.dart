// Renders tool/launcher_icon.svg into the Android launcher icons (res/mipmap-*/ic_launcher*.png). The driver app has
// its own icon so it is not mistaken for the Farmer app on a phone that has both.
//
// Run it from the project root whenever the icon changes:
//   flutter test tool/make_launcher_icons.dart
//
// It is a "test" only because that is the way to get Flutter's renderer without a device. It lives outside test/ so
// `flutter test` does not run it with the suite.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

const _sizes = {
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};

/// Same colour as res/values/ic_launcher_background.xml.
const _background = Color(0xFFE65100);

void main() {
  testWidgets('render the launcher icons', (tester) async {
    final svg = File('tool/launcher_icon.svg').readAsStringSync();
    for (final entry in _sizes.entries) {
      final size = entry.value.toDouble();

      // Android 8+: the 108dp foreground layer, on a plain colour (mipmap-anydpi-v26/ic_launcher.xml).
      final layer = size * 108 / 48;
      await _render(
        tester,
        'mipmap-${entry.key}/ic_launcher_foreground.png',
        layer,
        SvgPicture.string(svg, width: layer, height: layer),
      );

      // Older Android: the 72dp a launcher shows of those 108, with its own rounded background.
      final full = size * 108 / 72;
      await _render(
        tester,
        'mipmap-${entry.key}/ic_launcher.png',
        size,
        ClipRRect(
          borderRadius: BorderRadius.circular(size * 0.22),
          child: ColoredBox(
            color: _background,
            child: OverflowBox(
              maxWidth: full,
              maxHeight: full,
              child: SvgPicture.string(svg, width: full, height: full),
            ),
          ),
        ),
      );
    }
  });
}

Future<void> _render(WidgetTester tester, String path, double size, Widget child) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(width: size, height: size, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final file = File('android/app/src/main/res/$path');
    await file.writeAsBytes(bytes.buffer.asUint8List());
    // ignore: avoid_print
    print('${file.path}: ${image.width}x${image.height}');
  });
}
