import 'package:delivery_mobile/core/theme/app_theme.dart';
import 'package:delivery_mobile/core/widgets/step_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const steps = ['Phân công', 'Xuất phát', 'Đang giao', 'Hoàn tất'];

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: StepProgress(steps: steps, current: 2))),
      ));

  testWidgets('the active (bigger) step does not push its label lower: all labels share one baseline', (tester) async {
    await pump(tester);
    final tops = [for (final s in steps) tester.getTopLeft(find.text(s)).dy];
    expect(tops.toSet().length, 1, reason: 'label tops: $tops');
  });

  testWidgets('every dot is centred on the same horizontal line', (tester) async {
    await pump(tester);
    final dots = find.descendant(
        of: find.byType(StepProgress),
        matching: find.byWidgetPredicate((w) =>
            w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).shape == BoxShape.circle &&
            w.constraints?.maxWidth != 8));
    final centres = [for (final e in dots.evaluate()) tester.getCenter(find.byWidget(e.widget)).dy];
    expect(centres.length, steps.length);
    expect(centres.toSet().length, 1, reason: 'dot centres: $centres');
  });
}
