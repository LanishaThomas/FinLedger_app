/// Deterministic recursive-descent arithmetic expression evaluator.
///
/// Supports addition (`+`), subtraction (`-`), multiplication (`*` / `×`),
/// division (`/` / `÷`), parentheses, unary `+`/`-`, and decimal numbers.
/// Follows standard BODMAS/PEMDAS operator precedence and scales the final
/// evaluated result directly to integer minor units (e.g., paise/cents).
class MathEvaluator {
  MathEvaluator._();

  /// Evaluates [expression] into a minor-unit integer for [decimalPlaces].
  ///
  /// Throws [FormatException] on invalid syntax or unbalanced parentheses.
  /// Throws [UnsupportedError] on division by zero or non-finite output.
  static int evaluateToMinorUnits(
    String expression, {
    int decimalPlaces = 2,
    String decimalSeparator = '.',
  }) {
    if (decimalPlaces < 0 || decimalPlaces > 6) {
      throw RangeError.range(decimalPlaces, 0, 6, 'decimalPlaces');
    }

    var sanitized = expression
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll(' ', '');

    if (decimalSeparator != '.') {
      sanitized = sanitized.replaceAll(decimalSeparator, '.');
    }

    if (sanitized.isEmpty) return 0;

    final parser = _Parser(sanitized);
    final double result = parser.parse();

    if (result.isInfinite || result.isNaN) {
      throw UnsupportedError('Division by zero or invalid math operation.');
    }

    var multiplier = 1;
    for (var i = 0; i < decimalPlaces; i++) {
      multiplier *= 10;
    }

    return (result * multiplier).round();
  }

  /// Attempts to evaluate [expression] to minor units, returning `null` if
  /// the expression is currently incomplete, malformed, or divides by zero.
  static int? tryEvaluateToMinorUnits(
    String expression, {
    int decimalPlaces = 2,
    String decimalSeparator = '.',
  }) {
    try {
      return evaluateToMinorUnits(
        expression,
        decimalPlaces: decimalPlaces,
        decimalSeparator: decimalSeparator,
      );
    } on FormatException {
      return null;
    } on UnsupportedError {
      return null;
    }
  }
}

class _Parser {
  final String text;
  int pos = 0;
  int ch = -1;

  _Parser(this.text) {
    _nextChar();
  }

  void _nextChar() {
    pos++;
    ch = (pos <= text.length) ? text.codeUnitAt(pos - 1) : -1;
  }

  bool _eat(int charToEat) {
    while (ch == 32) {
      _nextChar();
    }
    if (ch == charToEat) {
      _nextChar();
      return true;
    }
    return false;
  }

  double parse() {
    final double x = _parseExpression();
    if (pos <= text.length) {
      throw FormatException(
        'Unexpected character: ${String.fromCharCode(ch)} at pos $pos',
      );
    }
    return x;
  }

  // Expression = Term | Expression `+` Term | Expression `-` Term
  double _parseExpression() {
    double x = _parseTerm();
    while (true) {
      if (_eat(43)) {
        // '+'
        x += _parseTerm();
      } else if (_eat(45)) {
        // '-'
        x -= _parseTerm();
      } else {
        return x;
      }
    }
  }

  // Term = Factor | Term `*` Factor | Term `/` Factor
  double _parseTerm() {
    double x = _parseFactor();
    while (true) {
      if (_eat(42)) {
        // '*'
        x *= _parseFactor();
      } else if (_eat(47)) {
        // '/'
        final double divisor = _parseFactor();
        if (divisor == 0) {
          throw UnsupportedError('Division by zero');
        }
        x /= divisor;
      } else {
        return x;
      }
    }
  }

  // Factor = `+` Factor | `-` Factor | `(` Expression `)` | Number
  double _parseFactor() {
    if (_eat(43)) return _parseFactor(); // Unary plus
    if (_eat(45)) return -_parseFactor(); // Unary minus

    final double x;
    final int startPos = pos;

    if (_eat(40)) {
      // '('
      x = _parseExpression();
      if (!_eat(41)) {
        throw const FormatException('Missing closing parenthesis.');
      }
    } else if ((ch >= 48 && ch <= 57) || ch == 46) {
      // '0'-'9' or '.'
      var dotCount = 0;
      var digitCount = 0;
      while ((ch >= 48 && ch <= 57) || ch == 46) {
        if (ch == 46) {
          dotCount++;
          if (dotCount > 1) {
            throw FormatException('Invalid number format at pos $pos');
          }
        } else {
          digitCount++;
        }
        _nextChar();
      }
      if (digitCount == 0) {
        throw FormatException('Invalid standalone decimal point at pos $startPos');
      }
      x = double.parse(text.substring(startPos - 1, pos - 1));
    } else {
      throw FormatException(
        'Unexpected character: ${ch == -1 ? "EOF" : String.fromCharCode(ch)}',
      );
    }

    return x;
  }
}
