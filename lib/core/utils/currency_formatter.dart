/// Currency formatting configuration for ISO 4217 currencies.
class CurrencyConfig {
  final String code;
  final String symbol;
  final int decimalPlaces;
  final bool symbolOnLeft;
  final bool spaceBetweenAmountAndSymbol;
  final String decimalSeparator;
  final String thousandSeparator;

  const CurrencyConfig({
    required this.code,
    required this.symbol,
    this.decimalPlaces = 2,
    this.symbolOnLeft = true,
    this.spaceBetweenAmountAndSymbol = false,
    this.decimalSeparator = '.',
    this.thousandSeparator = ',',
  });

  static const CurrencyConfig usd = CurrencyConfig(
    code: 'USD',
    symbol: r'$',
    decimalPlaces: 2,
  );

  static const CurrencyConfig inr = CurrencyConfig(
    code: 'INR',
    symbol: '₹',
    decimalPlaces: 2,
  );

  static const CurrencyConfig eur = CurrencyConfig(
    code: 'EUR',
    symbol: '€',
    decimalPlaces: 2,
    decimalSeparator: ',',
    thousandSeparator: '.',
  );

  static const CurrencyConfig gbp = CurrencyConfig(
    code: 'GBP',
    symbol: '£',
    decimalPlaces: 2,
  );

  static const CurrencyConfig jpy = CurrencyConfig(
    code: 'JPY',
    symbol: '¥',
    decimalPlaces: 0,
  );

  static const List<CurrencyConfig> presets = [
    usd,
    inr,
    eur,
    gbp,
    jpy,
  ];

  static CurrencyConfig byCode(String code) {
    final normalized = code.toUpperCase();
    for (final preset in presets) {
      if (preset.code == normalized) return preset;
    }
    return CurrencyConfig(code: normalized, symbol: normalized);
  }
}

/// Terminal UI presentation formatter for minor-unit integer currency values.
///
/// Scales stored 64-bit integer minor units (e.g., Cents, Paise) using pure
/// integer division and modulo arithmetic to avoid IEEE-754 rounding drift.
class CurrencyFormatter {
  CurrencyFormatter._();

  /// Formats [amountMinor] according to [config].
  ///
  /// When [showPositiveSign] is true, strictly positive amounts are prefixed
  /// with `+`. Negative amounts are always prefixed with `-`.
  static String format(
    int amountMinor, {
    CurrencyConfig config = CurrencyConfig.usd,
    bool showPositiveSign = false,
  }) {
    final isNegative = amountMinor < 0;
    final absMinor = amountMinor.abs();
    final factor = _pow10(config.decimalPlaces);

    final wholePart = absMinor ~/ factor;
    final fractionPart = absMinor % factor;

    final groupedWhole = _groupThousands(
      wholePart.toString(),
      config.thousandSeparator,
    );

    final numberBody = config.decimalPlaces > 0
        ? '$groupedWhole${config.decimalSeparator}'
            '${fractionPart.toString().padLeft(config.decimalPlaces, '0')}'
        : groupedWhole;

    final gap = config.spaceBetweenAmountAndSymbol ? ' ' : '';
    final formattedValue = config.symbolOnLeft
        ? '${config.symbol}$gap$numberBody'
        : '$numberBody$gap${config.symbol}';

    if (isNegative) {
      return '-$formattedValue';
    }
    if (showPositiveSign && amountMinor > 0) {
      return '+$formattedValue';
    }
    return formattedValue;
  }

  /// Formats a signed ledger delta (e.g. `+$1,779.50` or `-$42.50`).
  static String formatSignedDelta(
    int amountMinor, {
    CurrencyConfig config = CurrencyConfig.usd,
  }) {
    return format(
      amountMinor,
      config: config,
      showPositiveSign: true,
    );
  }

  /// Returns an ungrouped decimal string (e.g. `29.50`) suitable for search
  /// matching, calculator pre-fill, and RFC 4180 CSV export.
  static String toMajorDecimalString(
    int amountMinor, {
    int decimalPlaces = 2,
    String decimalSeparator = '.',
  }) {
    final isNegative = amountMinor < 0;
    final absMinor = amountMinor.abs();
    final factor = _pow10(decimalPlaces);

    final wholePart = absMinor ~/ factor;
    final fractionPart = absMinor % factor;

    final body = decimalPlaces > 0
        ? '$wholePart$decimalSeparator'
            '${fractionPart.toString().padLeft(decimalPlaces, '0')}'
        : '$wholePart';

    return isNegative ? '-$body' : body;
  }

  static int _pow10(int exponent) {
    var result = 1;
    for (var i = 0; i < exponent; i++) {
      result *= 10;
    }
    return result;
  }

  static String _groupThousands(String digits, String separator) {
    if (separator.isEmpty || digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final len = digits.length;
    for (var i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write(separator);
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
