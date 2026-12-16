import 'package:flutter/material.dart';

import '../../theme/app_icon_registry.dart';

/// Squircle container widget rendering a vector icon from [AppIconRegistry].
///
/// Uses a tinted fill (12% opacity) and subtle border (25% opacity) matching
/// the Bento & Glass design specification (SRS Section 5.3).
class CategoryBadge extends StatelessWidget {
  final String iconKey;
  final Color baseColor;
  final double size;
  final double iconSize;

  const CategoryBadge({
    super.key,
    required this.iconKey,
    required this.baseColor,
    this.size = 42.0,
    this.iconSize = 20.0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: baseColor.withValues(alpha: 0.12),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(size * 0.32),
          side: BorderSide(
            color: baseColor.withValues(alpha: 0.25),
            width: 1.0,
          ),
        ),
      ),
      child: Center(
        child: Icon(
          AppIconRegistry.resolve(iconKey),
          size: iconSize,
          color: baseColor,
        ),
      ),
    );
  }
}
