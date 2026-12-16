import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Calm, high-contrast Bento card container adhering to SRS Section 4.1.
class BentoCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;

  const BentoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: BorderSide(
        color: borderColor ?? colors.strokeSubtle,
        width: 1,
      ),
    );

    final content = Padding(padding: padding, child: child);

    return Container(
      margin: margin,
      child: Material(
        color: backgroundColor ?? colors.surfaceCard,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(onTap: onTap, child: content)
            : content,
      ),
    );
  }
}
