import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/utils/math_evaluator.dart';

void main() {
  group('MathEvaluator', () {
    test('evaluates basic arithmetic with BODMAS precedence', () {
      expect(MathEvaluator.evaluateToMinorUnits('(12.50 * 2) + 4.50'), 2950);
      expect(MathEvaluator.evaluateToMinorUnits('10 + 5 × 2'), 2000);
      expect(MathEvaluator.evaluateToMinorUnits('100 ÷ 4 - 5.25'), 1975);
      expect(MathEvaluator.evaluateToMinorUnits('-15.50 + 20'), 450);
    });

    test('supports empty expressions and decimalPlaces parameter', () {
      expect(MathEvaluator.evaluateToMinorUnits('   '), 0);
      expect(MathEvaluator.evaluateToMinorUnits('125', decimalPlaces: 0), 125);
      expect(
        MathEvaluator.evaluateToMinorUnits('1.234', decimalPlaces: 3),
        1234,
      );
      expect(
        MathEvaluator.evaluateToMinorUnits('12,50 + 2,50', decimalSeparator: ','),
        1500,
      );
    });

    test('throws UnsupportedError on division by zero', () {
      expect(
        () => MathEvaluator.evaluateToMinorUnits('50 / 0'),
        throwsUnsupportedError,
      );
      expect(
        () => MathEvaluator.evaluateToMinorUnits('50 ÷ (2 - 2)'),
        throwsUnsupportedError,
      );
    });

    test('throws FormatException on invalid syntax', () {
      expect(
        () => MathEvaluator.evaluateToMinorUnits('(10 + 5'),
        throwsFormatException,
      );
      expect(
        () => MathEvaluator.evaluateToMinorUnits('12.3.4'),
        throwsFormatException,
      );
      expect(
        () => MathEvaluator.evaluateToMinorUnits('10 + '),
        throwsFormatException,
      );
    });

    test('tryEvaluateToMinorUnits returns null on invalid input', () {
      expect(MathEvaluator.tryEvaluateToMinorUnits('10 + '), isNull);
      expect(MathEvaluator.tryEvaluateToMinorUnits('10 / 0'), isNull);
      expect(MathEvaluator.tryEvaluateToMinorUnits('10 + 2.50'), 1250);
    });
  });
}
