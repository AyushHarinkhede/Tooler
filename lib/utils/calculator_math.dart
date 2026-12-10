import 'dart:math' as math;

/// Result of evaluating a live mathematical expression typed into Home Search.
class SearchCalcSuggestion {
  /// Expression normalized for display and handoff into Calculator (e.g. `12×8`).
  final String expression;

  /// Formatted computed answer without a leading `= `.
  final String answer;

  const SearchCalcSuggestion({
    required this.expression,
    required this.answer,
  });
}

/// Shared pure-Dart math evaluation and search-query analysis used by both
/// [CalculatorScreen] and Home Screen inline search calculation suggestions.
abstract final class CalculatorMath {
  static final RegExp _calcFuncPattern = RegExp(
    r'asin|acos|atan|sqrt|sin|cos|tan|ln|log',
    caseSensitive: false,
  );

  static final RegExp _implicitMulPattern = RegExp(
    r'(\d|\)|π|e)\s*(\(|π|e|sin|cos|tan|asin|acos|atan|sqrt|ln|log)',
  );

  /// Formats a numeric value using Calculator's display rules.
  static String formatNumber(double val) {
    if (val.isInfinite || val.isNaN) return 'Error';
    if (val == val.roundToDouble() && val.abs() < 1e14) {
      return val.toInt().toString();
    }
    String str = val.toStringAsFixed(8);
    str = str.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    return str;
  }

  /// Evaluates a Calculator expression (using DEG or RAD mode) and returns the
  /// formatted result string, `'Cannot divide by 0'`, or `null` if incomplete.
  static String? evaluateExpression(String expr, {bool isRad = false}) {
    if (expr.isEmpty || expr == '0') return null;

    String clean = expr.replaceAll('×', '*').replaceAll('÷', '/');

    int openCount = 0;
    int closeCount = 0;
    for (int i = 0; i < clean.length; i++) {
      if (clean[i] == '(') openCount++;
      if (clean[i] == ')') closeCount++;
    }
    if (openCount > closeCount) {
      clean += ')' * (openCount - closeCount);
    }

    clean = clean.replaceAllMapped(
      _implicitMulPattern,
      (m) => '${m.group(1)}*${m.group(2)}',
    );
    clean = clean
        .replaceAll('π', math.pi.toString())
        .replaceAll('e', math.e.toString());

    try {
      final double val = parseMath(clean, isRad: isRad);
      if (val.isInfinite || val.isNaN) {
        return 'Cannot divide by 0';
      }
      return formatNumber(val);
    } catch (e) {
      if (e.toString().contains('Divide by zero')) {
        return 'Cannot divide by 0';
      }
      return null;
    }
  }

  /// Recursive-descent math expression parser supporting `+`, `-`, `*`, `/`,
  /// `%`, `^`, `!`, parentheses, and scientific functions.
  static double parseMath(String str, {bool isRad = false}) {
    int pos = -1;
    int ch = -1;

    void nextChar() {
      ch = (++pos < str.length) ? str.codeUnitAt(pos) : -1;
    }

    bool eat(int charToEat) {
      while (ch == 32) {
        nextChar();
      }
      if (ch == charToEat) {
        nextChar();
        return true;
      }
      return false;
    }

    late double Function() parseExpression;

    double parseFactor() {
      if (eat(43)) return parseFactor(); // +
      if (eat(45)) return -parseFactor(); // -

      double x;
      final int startPos = pos;
      if (eat(40)) {
        x = parseExpression();
        if (!eat(41)) {
          throw const FormatException('Missing closing parenthesis');
        }
      } else if ((ch >= 48 && ch <= 57) || ch == 46) {
        while ((ch >= 48 && ch <= 57) || ch == 46) {
          nextChar();
        }
        x = double.parse(str.substring(startPos, pos));
      } else if (ch >= 97 && ch <= 122) {
        while (ch >= 97 && ch <= 122) {
          nextChar();
        }
        final String func = str.substring(startPos, pos);
        x = parseFactor();

        if (func == 'sqrt') {
          if (x < 0) throw Exception('Invalid root');
          x = math.sqrt(x);
        } else if (func == 'sin') {
          x = isRad ? math.sin(x) : math.sin(x * math.pi / 180.0);
        } else if (func == 'cos') {
          x = isRad ? math.cos(x) : math.cos(x * math.pi / 180.0);
        } else if (func == 'tan') {
          x = isRad ? math.tan(x) : math.tan(x * math.pi / 180.0);
        } else if (func == 'asin') {
          x = math.asin(x);
          if (!isRad) x = x * 180.0 / math.pi;
        } else if (func == 'acos') {
          x = math.acos(x);
          if (!isRad) x = x * 180.0 / math.pi;
        } else if (func == 'atan') {
          x = math.atan(x);
          if (!isRad) x = x * 180.0 / math.pi;
        } else if (func == 'ln') {
          if (x <= 0) throw Exception('Invalid ln');
          x = math.log(x);
        } else if (func == 'log') {
          if (x <= 0) throw Exception('Invalid log');
          x = math.log(x) / math.ln10;
        } else {
          throw Exception('Unknown function: $func');
        }
      } else {
        throw Exception('Unexpected char: $ch');
      }

      if (eat(94)) {
        x = math.pow(x, parseFactor()).toDouble();
      }

      if (eat(33)) {
        final int n = x.toInt();
        if (n < 0 || n > 170) throw Exception('Factorial out of range');
        double fact = 1;
        for (int i = 2; i <= n; i++) {
          fact *= i;
        }
        x = fact;
      }

      return x;
    }

    double parseTerm() {
      double x = parseFactor();
      for (;;) {
        if (eat(42)) {
          x *= parseFactor();
        } else if (eat(47)) {
          final double denom = parseFactor();
          if (denom == 0) throw Exception('Divide by zero');
          x /= denom;
        } else if (eat(37)) {
          x = x / 100.0;
        } else {
          return x;
        }
      }
    }

    parseExpression = () {
      double x = parseTerm();
      for (;;) {
        if (eat(43)) {
          x += parseTerm();
        } else if (eat(45)) {
          x -= parseTerm();
        } else {
          return x;
        }
      }
    };

    nextChar();
    final double result = parseExpression();
    while (ch == 32) {
      nextChar();
    }
    if (ch != -1) {
      throw Exception('Trailing unexpected char: $ch');
    }
    return result;
  }

  /// Normalizes a search-bar math query into Calculator's native expression form.
  static String? normalizeSearchExpression(String rawQuery) {
    String trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return null;

    // Allow users typing trailing `=` (e.g. `25+75=`) while rejecting bare `=`.
    trimmed = trimmed.replaceFirst(RegExp(r'=+$'), '').trim();
    if (trimmed.isEmpty || trimmed.contains('=')) return null;

    // Normalize whitespace, lowercase known math keywords, and map `*` / `/` / `pi`.
    String compact = trimmed
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('*', '×')
        .replaceAll('/', '÷');
    compact = compact.replaceAllMapped(
      _calcFuncPattern,
      (m) => m.group(0)!.toLowerCase(),
    );
    compact = compact.replaceAllMapped(
      RegExp(r'\bpi\b|(?<=\d|[×÷+\-^(])pi(?![a-z])', caseSensitive: false),
      (_) => 'π',
    );
    return compact;
  }

  /// Returns true when [rawQuery] contains only valid calculator characters,
  /// has at least one digit, and includes an arithmetic operator or function.
  static bool isSearchMathCandidate(String rawQuery) {
    final normalized = normalizeSearchExpression(rawQuery);
    if (normalized == null || normalized.isEmpty) return false;

    // Must contain at least one digit so plain text queries like `log` or `tan` never trigger.
    if (!RegExp(r'\d').hasMatch(normalized)) return false;

    // Strip valid functions and constants; everything remaining must be digits/operators/parens.
    final stripped = normalized
        .replaceAll(_calcFuncPattern, '')
        .replaceAll('π', '')
        .replaceAll('e', '');
    if (RegExp(r'[^0-9.+\-×÷%^!()]').hasMatch(stripped)) {
      return false;
    }

    final bool hasBinaryOp = RegExp(
      r'(?:[\dπe%!\)])[+\-×÷^]',
      caseSensitive: false,
    ).hasMatch(normalized);
    final bool hasPostfixOp = RegExp(r'[%!]').hasMatch(normalized);
    final bool hasFunctionCall = RegExp(
      r'(?:asin|acos|atan|sqrt|sin|cos|tan|ln|log)\(',
    ).hasMatch(normalized);
    final bool hasImplicitGroupMul = RegExp(r'(?:\d|\))\(').hasMatch(normalized);

    return hasBinaryOp || hasPostfixOp || hasFunctionCall || hasImplicitGroupMul;
  }

  /// Evaluates [rawQuery] when it forms a complete, valid math expression in the
  /// Home Search bar, returning the normalized question and live answer.
  static SearchCalcSuggestion? tryEvaluateSearch(String rawQuery) {
    if (!isSearchMathCandidate(rawQuery)) return null;
    final normalized = normalizeSearchExpression(rawQuery);
    if (normalized == null) return null;

    final String? res = evaluateExpression(normalized);
    if (res == null ||
        res == 'Error' ||
        res.startsWith('Cannot') ||
        res == normalized) {
      return null;
    }

    return SearchCalcSuggestion(
      expression: normalized,
      answer: res,
    );
  }

  /// Whether [expr] uses scientific functions/operators absent from Basic mode.
  static bool requiresScientificMode(String expr) {
    return RegExp(
      r'asin|acos|atan|sqrt|sin|cos|tan|ln|log|\^|!|\(|\)|π|e',
      caseSensitive: false,
    ).hasMatch(expr);
  }
}
