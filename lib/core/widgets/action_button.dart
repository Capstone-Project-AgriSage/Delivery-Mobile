import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// What an [ActionButton] does: the main step forward, a step that ends badly, or a secondary choice.
enum ActionTone { primary, danger, neutral }

/// A large button the driver can hit with one thumb on the road (56 px high, full width of its slot).
/// [filled] buttons are [ElevatedButton]s, the others [OutlinedButton]s.
class ActionButton extends StatelessWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = ActionTone.primary,
    this.filled = true,
    this.busy = false,
    this.height = 56,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ActionTone tone;
  final bool filled;

  /// Shows a spinner in place of the icon and disables the button.
  final bool busy;
  final double height;

  Color get _color => switch (tone) {
        ActionTone.primary => AppColors.primary,
        ActionTone.danger => AppColors.statusError,
        ActionTone.neutral => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final text = Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis);
    const textStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.2);
    final leading = busy
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: filled ? Colors.white : _color),
          )
        : icon == null
            ? null
            : Icon(icon, size: 22);
    final pressed = busy ? null : onPressed;

    if (filled) {
      final style = ElevatedButton.styleFrom(
        backgroundColor: _color,
        foregroundColor: Colors.white,
        disabledBackgroundColor: _color.withValues(alpha: 0.35),
        disabledForegroundColor: Colors.white,
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: shape,
        textStyle: textStyle,
        elevation: 0,
      );
      return leading == null
          ? ElevatedButton(onPressed: pressed, style: style, child: text)
          : ElevatedButton.icon(onPressed: pressed, style: style, icon: leading, label: text);
    }

    final style = OutlinedButton.styleFrom(
      foregroundColor: _color,
      backgroundColor: AppColors.surface,
      minimumSize: Size(0, height),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      side: BorderSide(color: _color.withValues(alpha: 0.6), width: 1.4),
      shape: shape,
      textStyle: textStyle.copyWith(fontSize: 15),
    );
    return leading == null
        ? OutlinedButton(onPressed: pressed, style: style, child: text)
        : OutlinedButton.icon(onPressed: pressed, style: style, icon: leading, label: text);
  }
}
