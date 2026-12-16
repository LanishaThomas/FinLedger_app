import 'package:flutter_test/flutter_test.dart';

import 'package:finledger/core/utils/currency_formatter.dart';

void main() {
  group('CurrencyFormatter', () {
    test('formats USD positive, negative, and zero minor units', () {
      expect(CurrencyFormatter.format(0), r'$0.00');
      expect(CurrencyFormatter.format(2950), r'$29.50');
      expect(CurrencyFormatter.format(-4250), r'-$42.50');
      expect(
        CurrencyFormatter.formatSignedDelta(177950),
        r'+$1,779.50',
      );
      expect(
        CurrencyFormatter.formatSignedDelta(-177950),
        r'-$1,779.50',
      );
      expect(CurrencyFormatter.formatSignedDelta(0), r'$0.00');
    });

    test('respects custom currency configs including 0-decimal JPY', () {
      expect(
        CurrencyFormatter.format(125000, config: CurrencyConfig.inr),
        '₹1,250.00',
      );
      expect(
        CurrencyFormatter.format(125000, config: CurrencyConfig.eur),
        '€1.250,00',
      );
      expect(
        CurrencyFormatter.format(1250, config: CurrencyConfig.jpy),
        '¥1,250',
      );
    });

    test('toMajorDecimalString outputs ungrouped decimal text', () {
      expect(CurrencyFormatter.toMajorDecimalString(2950), '29.50');
      expect(CurrencyFormatter.toMajorDecimalString(-5), '-0.05');
      expect(
        CurrencyFormatter.toMajorDecimalString(1500, decimalPlaces: 0),
        '1500',
      );
    });
  });
}
