import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';

/// Custom 4x4 inline calculator keypad replacing the OS soft keyboard for
/// rapid financial entry (SRS FR-01).
class MathKeypad extends StatelessWidget {
  final String decimalSeparator;
  final ValueChanged<String> onInput;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  const MathKeypad({
    super.key,
    this.decimalSeparator = '.',
    required this.onInput,
    required this.onBackspace,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final rows = [
      ['7', '8', '9', '÷'],
      ['4', '5', '6', '×'],
      ['1', '2', '3', '-'],
      [decimalSeparator, '0', 'BACKSPACE', '+'],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 8),
                Expanded(
                  child: _KeypadButton(
                    token: rows[r][c],
                    onTap: () {
                      final token = rows[r][c];
                      if (token == 'BACKSPACE') {
                        HapticFeedback.selectionClick();
                        onBackspace();
                      } else {
                        HapticFeedback.lightImpact();
                        onInput(token);
                      }
                    },
                    onLongPress: rows[r][c] == 'BACKSPACE'
                        ? () {
                            HapticFeedback.mediumImpact();
                            onClear();
                          }
                        : null,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _KeypadButton extends StatelessWidget {
  final String token;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _KeypadButton({
    required this.token,
    required this.onTap,
    this.onLongPress,
  });

  bool get _isOperator =>
      token == '+' || token == '-' || token == '×' || token == '÷';

  bool get _isBackspace => token == 'BACKSPACE';

  @override
  Widget build(BuildContext context) {
    final colors = context.finColors;

    final bgColor = _isOperator
        ? colors.brandPrimary.withValues(alpha: 0.12)
        : colors.surfaceCardSubtle;

    final fgColor = _isOperator
        ? colors.brandPrimary
        : _isBackspace
            ? colors.textSecondary
            : colors.textPrimary;

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: _isOperator
              ? colors.brandPrimary.withValues(alpha: 0.25)
              : colors.strokeSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          height: 50,
          child: Center(
            child: _isBackspace
                ? Icon(LucideIcons.delete, size: 20, color: fgColor)
                : Text(
                    token,
                    style: AppTheme.tabularCurrency(
                      fontSize: _isOperator ? 20 : 19,
                      fontWeight:
                          _isOperator ? FontWeight.w700 : FontWeight.w600,
                      color: fgColor,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
