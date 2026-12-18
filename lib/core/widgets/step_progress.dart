import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';

/// Steps in a row, joined by a line: those before [current] are done (ticked), [current] is highlighted, the rest are
/// still to come. With [current] equal to the number of steps every step is done.
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.steps, required this.current});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tiến trình: ${current >= steps.length ? 'hoàn tất' : steps[current]}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: Column(
                children: [
                  // Every dot sits in the same 26 px slot, so the active (bigger) dot does not push its lines and label
                  // lower than the others; the lines meet between columns and leave a small gap next to each dot.
                  SizedBox(
                    height: _Dot.slot,
                    child: Row(
                      children: [
                        Expanded(child: _Line(visible: i > 0, done: i <= current, gapAtEnd: true)),
                        SizedBox(
                          width: _Dot.slot,
                          child: Center(child: _Dot(done: i < current, active: i == current)),
                        ),
                        Expanded(child: _Line(visible: i < steps.length - 1, done: i < current, gapAtEnd: false)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    steps[i],
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: AppTextStyles.caption.copyWith(
                      color: i <= current ? AppColors.textPrimary : AppColors.textMuted,
                      fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.done, required this.active});

  final bool done;
  final bool active;

  /// Height and width every dot is centred in (the active dot's size).
  static const slot = 26.0;

  @override
  Widget build(BuildContext context) {
    final size = active ? slot : 22.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? AppColors.primary : (active ? AppColors.surface : AppColors.surfaceSecondary),
        border: Border.all(
          color: done || active ? AppColors.primary : AppColors.borderStrong,
          width: active ? 3 : 1.5,
        ),
      ),
      child: done
          ? const Icon(Icons.check, size: 14, color: Colors.white)
          : active
              ? Center(
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.primary),
                  ),
                )
              : null,
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.visible, required this.done, required this.gapAtEnd});

  final bool visible;
  final bool done;

  /// The gap goes on the side next to the dot: the end of a left line, the start of a right line.
  final bool gapAtEnd;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 3,
      margin: gapAtEnd ? const EdgeInsets.only(right: 4) : const EdgeInsets.only(left: 4),
      decoration: BoxDecoration(
        color: !visible ? Colors.transparent : (done ? AppColors.primary : AppColors.surfaceDim),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
