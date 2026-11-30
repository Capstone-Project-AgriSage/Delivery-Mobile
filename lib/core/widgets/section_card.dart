import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';

/// A white rounded block with an optional upper-case title, a leading icon or step number, and an optional count.
/// [collapsible] blocks open and close on a tap of their title; they start open unless [initiallyExpanded] is false.
class SectionCard extends StatefulWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.step,
    this.count,
    this.collapsible = false,
    this.initiallyExpanded = true,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final String? title;
  final IconData? icon;

  /// A step number shown in a green circle instead of the icon (forms done in order).
  final int? step;
  final int? count;
  final bool collapsible;
  final bool initiallyExpanded;
  final EdgeInsetsGeometry padding;

  @override
  State<SectionCard> createState() => _SectionCardState();
}

class _SectionCardState extends State<SectionCard> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final header = title == null
        ? null
        : Row(
            children: [
              if (widget.step != null)
                Container(
                  width: 24,
                  height: 24,
                  margin: const EdgeInsets.only(right: 10),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                  child: Text('${widget.step}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                )
              else if (widget.icon != null) ...[
                Icon(widget.icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: AppTextStyles.labelSmall.copyWith(color: AppColors.textSecondary, letterSpacing: 0.6),
                ),
              ),
              if (widget.count != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(10)),
                  child: Text('${widget.count}', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700)),
                ),
              if (widget.collapsible) ...[
                const SizedBox(width: 4),
                Icon(_open ? Icons.expand_less : Icons.expand_more, color: AppColors.textMuted),
              ],
            ],
          );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderSubtle),
        boxShadow: const [BoxShadow(color: Color(0x0D1B5E20), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Padding(
        padding: widget.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (header != null)
              widget.collapsible
                  ? InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _open = !_open),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: header),
                    )
                  : header,
            if (header != null && (_open || !widget.collapsible)) const SizedBox(height: 12),
            if (_open || !widget.collapsible) widget.child,
          ],
        ),
      ),
    );
  }
}
