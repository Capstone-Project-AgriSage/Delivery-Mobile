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
                  Row(
                    children: [
                      Expanded(child: _Line(visible: i > 0, done: i <= current)),
                      _Dot(done: i < current, active: i == current),
                      Expanded(child: _Line(visible: i < steps.length - 1, done: i < current)),
                    ],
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

  @override
  Widget build(BuildContext context) {
    final size = active ? 26.0 : 22.0;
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
  const _Line({required this.visible, required this.done});

  final bool visible;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 3,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: !visible ? Colors.transparent : (done ? AppColors.primary : AppColors.surfaceDim),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
