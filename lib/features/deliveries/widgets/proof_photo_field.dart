import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../data/proof_photo.dart';

/// The photo box of a form: a big "take a photo" button, then the picture with a way to retake or drop it.
class ProofPhotoField extends StatelessWidget {
  const ProofPhotoField({
    super.key,
    required this.label,
    required this.photo,
    required this.onTake,
    required this.onRemove,
    this.required = false,
    this.enabled = true,
  });

  final String label;
  final bool required;
  final PickedPhoto? photo;
  final VoidCallback onTake;
  final VoidCallback onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final picked = photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            children: [if (required) const TextSpan(text: ' *', style: TextStyle(color: AppColors.statusError))],
          ),
          style: AppTextStyles.labelLarge.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 6),
        if (picked == null)
          InkWell(
            onTap: enabled ? onTake : null,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 110,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.borderStrong, width: 1.5),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_a_photo_outlined, size: 32, color: AppColors.primary),
                  const SizedBox(height: 6),
                  Text('Chụp ảnh', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          )
        else
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(picked.path),
                  height: 200,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 200,
                    color: AppColors.surfaceSubtle,
                    alignment: Alignment.center,
                    child: Text('Ảnh đã chụp', style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary)),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  children: [
                    _RoundButton(icon: Icons.refresh, tooltip: 'Chụp lại', onTap: enabled ? onTake : null),
                    const SizedBox(width: 8),
                    _RoundButton(icon: Icons.close, tooltip: 'Bỏ ảnh', onTap: enabled ? onRemove : null),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 20, color: Colors.white)),
        ),
      ),
    );
  }
}
