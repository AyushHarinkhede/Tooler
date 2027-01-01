import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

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

class _EvalAtom {
  final double value;
  final bool isPurePercent;

  const _EvalAtom(this.value, {this.isPurePercent = false});
}

/// Shared pure-Dart math evaluation, region detection, and Easter egg logic
/// used by [CalculatorScreen] and Home Screen inline search suggestions.
abstract final class CalculatorMath {
  static final RegExp _calcFuncPattern = RegExp(
    r'asin|acos|atan|sqrt|sin|cos|tan|ln|log',
    caseSensitive: false,
  );

  static final RegExp _implicitMulPattern = RegExp(
    r'(\d|\)|π|%|!|(?<![\d.])e(?![+-]?\d))\s*(\(|π|e(?![+-]?\d)|sin|cos|tan|asin|acos|atan|sqrt|ln|log)',
  );

  static final RegExp _afterPostfixDigitPattern = RegExp(
    r'(\)|π|%|!)(\d|\.)',
  );

  static final RegExp _standaloneEulerPattern = RegExp(
    r'(?<![\d.a-zA-Z])e(?![a-zA-Z]|[\d]|[+-]\d)',
  );

  /// Formats a numeric value using Calculator's display rules while avoiding
  /// floating-point noise, `-0`, and silent rounding of tiny numbers to `0`.
  static String formatNumber(double val) {
    if (val.isInfinite || val.isNaN) return 'Error';
    if (val == 0.0) return '0';

    final double absVal = val.abs();
    if (absVal >= 1e14 || (absVal > 0 && absVal < 1e-9)) {
      String exp = val.toStringAsExponential(8);
      exp = exp.replaceFirstMapped(
        RegExp(r'(\.\d*?[1-9])0+(e)'),
        (m) => '${m.group(1)}${m.group(2)}',
      );
      exp = exp.replaceFirst(RegExp(r'\.0+(e)'), 'e');
      return exp == '-0' ? '0' : exp;
    }

    if ((val - val.roundToDouble()).abs() < 1e-11 && absVal < 1e14) {
      final int rounded = val.round();
      return rounded == 0 ? '0' : rounded.toString();
    }

    String str = val.toStringAsFixed(10);
    str = str.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    if (str == '-0' || str.isEmpty) return '0';
    return str;
  }

  /// Normalizes calculator symbols, commas, whitespace, and auto-closes parens.
  static String _normalizeForParsing(String expr) {
    String clean = expr
        .replaceAll(',', '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-')
        .trim();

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
    clean = clean.replaceAllMapped(
      _afterPostfixDigitPattern,
      (m) => '${m.group(1)}*${m.group(2)}',
    );
    // Replace only π and standalone Euler constant `e` (never scientific notation `1e-7`).
    clean = clean.replaceAll('π', '(${math.pi})');
    clean = clean.replaceAllMapped(
      _standaloneEulerPattern,
      (_) => '(${math.e})',
    );
    return clean;
  }

  /// Evaluates a Calculator expression (using DEG or RAD mode) and returns the
  /// formatted result string, `'Cannot divide by 0'`, `'Error'`, or `null` if incomplete.
  static String? evaluateExpression(String expr, {bool isRad = false}) {
    if (expr.isEmpty || expr == '0') return null;

    final String clean = _normalizeForParsing(expr);
    if (clean.isEmpty) return null;

    try {
      final double val = parseMath(clean, isRad: isRad);
      if (val.isInfinite || val.isNaN) {
        return 'Error';
      }
      return formatNumber(val);
    } on UnsupportedError {
      return 'Cannot divide by 0';
    } on FormatException {
      return null;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('Divide by zero')) {
        return 'Cannot divide by 0';
      }
      if (msg.contains('Invalid') || msg.contains('Factorial out of range') || msg.contains('Undefined')) {
        return 'Error';
      }
      return null;
    }
  }

  /// Recursive-descent math expression parser supporting:
  /// - `+`, `-`, `*`, `/`, `^` (right-associative), `!` (integer factorial), parentheses
  /// - Consumer-calculator `%` semantics matching Google/Samsung/iOS calculators:
  ///   * `1900 - 50%` => `950` (`1900 - 1900 * 0.5`)
  ///   * `1900 + 50%` => `2850` (`1900 + 1900 * 0.5`)
  ///   * `2000 - 10% - 10%` => `1620` (sequential chained discount)
  ///   * `50%` => `0.5`, `200 * 50%` => `100`, `200 / 50%` => `400`
  ///   * `100 + 2 * 50%` => `101`, `100 + 10% * 2` => `100.2`
  ///   * `100 - (50%)` => `99.5`
  /// - Scientific notation literals (`1.5e-7`, `2E+10`)
  /// - Degree/radian trig functions with exact zero-snapping & `tan(90°)` guard
  static double parseMath(String str, {bool isRad = false}) {
    final String input = str.replaceAll(',', '').replaceAll('−', '-');
    int pos = -1;
    int ch = -1;

    void nextChar() {
      ch = (++pos < input.length) ? input.codeUnitAt(pos) : -1;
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

    bool isDigit(int c) => c >= 48 && c <= 57;

    late double Function() parseExpression;

    double snapTrigZero(double v) => v.abs() < 1e-12 ? 0.0 : v;

    _EvalAtom parseFactor() {
      if (eat(43)) {
        final inner = parseFactor();
        return _EvalAtom(inner.value, isPurePercent: false);
      }
      if (eat(45)) {
        final inner = parseFactor();
        return _EvalAtom(-inner.value, isPurePercent: false);
      }

      double x;
      bool isPurePercent = false;
      final int startPos = pos;

      if (eat(40)) {
        x = parseExpression();
        if (!eat(41)) {
          throw const FormatException('Missing closing parenthesis');
        }
      } else if (isDigit(ch) || ch == 46) {
        bool hasDot = false;
        while (isDigit(ch) || ch == 46) {
          if (ch == 46) {
            if (hasDot) throw const FormatException('Multiple decimal points');
            hasDot = true;
          }
          nextChar();
        }
        // Optional scientific notation exponent (e.g. `1.5e-7`, `2E+10`)
        if (ch == 101 || ch == 69) {
          final int savedPos = pos;
          final int savedCh = ch;
          nextChar();
          if (ch == 43 || ch == 45) {
            nextChar();
          }
          if (isDigit(ch)) {
            while (isDigit(ch)) {
              nextChar();
            }
          } else {
            // Rewind when `e` is Euler's constant (e.g. `2e`) rather than exponent
            pos = savedPos;
            ch = savedCh;
          }
        }
        final String numSlice = input.substring(startPos, pos);
        if (numSlice == '.' || numSlice.isEmpty) {
          throw const FormatException('Invalid number');
        }
        x = double.parse(numSlice);
      } else if (ch >= 97 && ch <= 122) {
        while (ch >= 97 && ch <= 122) {
          nextChar();
        }
        final String func = input.substring(startPos, pos);
        if (func == 'e') {
          x = math.e;
        } else {
          final double arg = parseFactor().value;
          if (func == 'sqrt') {
            if (arg < 0) throw Exception('Invalid root');
            x = math.sqrt(arg);
          } else if (func == 'sin') {
            x = isRad ? math.sin(arg) : snapTrigZero(math.sin(arg * math.pi / 180.0));
          } else if (func == 'cos') {
            x = isRad ? math.cos(arg) : snapTrigZero(math.cos(arg * math.pi / 180.0));
          } else if (func == 'tan') {
            if (!isRad && ((arg - 90.0) % 180.0).abs() < 1e-10) {
              throw Exception('Undefined tan');
            }
            if (isRad && math.cos(arg).abs() < 1e-12) {
              throw Exception('Undefined tan');
            }
            x = isRad ? math.tan(arg) : snapTrigZero(math.tan(arg * math.pi / 180.0));
          } else if (func == 'asin') {
            if (arg < -1.0 || arg > 1.0) throw Exception('Invalid asin domain');
            x = math.asin(arg);
            if (!isRad) x = snapTrigZero(x * 180.0 / math.pi);
          } else if (func == 'acos') {
            if (arg < -1.0 || arg > 1.0) throw Exception('Invalid acos domain');
            x = math.acos(arg);
            if (!isRad) x = snapTrigZero(x * 180.0 / math.pi);
          } else if (func == 'atan') {
            x = math.atan(arg);
            if (!isRad) x = snapTrigZero(x * 180.0 / math.pi);
          } else if (func == 'ln') {
            if (arg <= 0) throw Exception('Invalid ln');
            x = math.log(arg);
          } else if (func == 'log') {
            if (arg <= 0) throw Exception('Invalid log');
            x = math.log(arg) / math.ln10;
          } else {
            throw const FormatException('Unknown function');
          }
        }
      } else {
        throw const FormatException('Unexpected character');
      }

      // Postfix `%` and `!` before `^` so `50%^2 == 0.25` and `2^50% == sqrt(2)`.
      while (true) {
        if (eat(37)) {
          x /= 100.0;
          isPurePercent = true;
        } else if (eat(33)) {
          if (x.isNaN || x.isInfinite || x < 0 || (x - x.roundToDouble()).abs() > 1e-12) {
            throw Exception('Invalid factorial');
          }
          final int n = x.round();
          if (n > 170) throw Exception('Factorial out of range');
          double fact = 1;
          for (int i = 2; i <= n; i++) {
            fact *= i;
          }
          x = fact;
          isPurePercent = false;
        } else {
          break;
        }
      }

      if (eat(94)) {
        final double exp = parseFactor().value;
        x = math.pow(x, exp).toDouble();
        if (x.isNaN || x.isInfinite) {
          throw Exception('Invalid power');
        }
        isPurePercent = false;
      }

      // Allow trailing `%` after exponent as well (e.g. `2^3%` => `8%`? Wait: `2^(3%)` already handled above).
      return _EvalAtom(x, isPurePercent: isPurePercent);
    }

    _EvalAtom parseTerm() {
      _EvalAtom left = parseFactor();
      for (;;) {
        if (eat(42)) {
          final double rhs = parseFactor().value;
          left = _EvalAtom(left.value * rhs, isPurePercent: false);
        } else if (eat(47)) {
          final double denom = parseFactor().value;
          if (denom == 0.0) throw Exception('Divide by zero');
          left = _EvalAtom(left.value / denom, isPurePercent: false);
        } else {
          return left;
        }
      }
    }

    parseExpression = () {
      double x = parseTerm().value;
      for (;;) {
        if (eat(43)) {
          final _EvalAtom rhs = parseTerm();
          x += rhs.isPurePercent ? (x * rhs.value) : rhs.value;
        } else if (eat(45)) {
          final _EvalAtom rhs = parseTerm();
          x -= rhs.isPurePercent ? (x * rhs.value) : rhs.value;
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
      throw const FormatException('Trailing unexpected character');
    }
    return result;
  }

  /// Determines whether the user is in the India region for regional Easter eggs.
  ///
  /// Precedence (offline-safe, zero network calls):
  /// 1. Explicit [countryCode] (e.g. from Tooler's cached SOS location snapshot).
  /// 2. Device locale country code (e.g. `en_IN` -> `true`, `es_AR` -> `false`).
  /// 3. IST timezone offset (`+05:30` = 330 min) fallback for Indian devices
  ///    running `en_US` or region-less `en` (excluding explicit Sri Lanka `LK`).
  static bool isIndiaRegion({
    String? countryCode,
    String? localeName,
    Duration? timeZoneOffset,
  }) {
    final String explicitCc = (countryCode ?? '').trim().toUpperCase();
    if (explicitCc.length == 2) {
      return explicitCc == 'IN';
    }

    String resolvedCc = '';
    if (localeName != null && localeName.trim().isNotEmpty) {
      final parts = localeName.trim().split(RegExp(r'[_-]'));
      if (parts.length >= 2 && parts.last.length == 2) {
        resolvedCc = parts.last.toUpperCase();
      }
    } else {
      try {
        resolvedCc =
            PlatformDispatcher.instance.locale.countryCode?.trim().toUpperCase() ?? '';
      } catch (_) {}
    }

    if (resolvedCc == 'IN') return true;

    final int offsetMinutes =
        (timeZoneOffset ?? DateTime.now().timeZoneOffset).inMinutes;
    if (offsetMinutes == 330 && resolvedCc != 'LK') {
      return true;
    }

    return false;
  }

  /// Returns a concise, UI-friendly Easter egg caption for Basic Calculator results.
  ///
  /// Supports regional legends (`7` & `18` map to MS Dhoni / Virat Kohli in India,
  /// and Cristiano Ronaldo / Lionel Messi outside India) plus classic math, pop-culture,
  /// and number Easter eggs. Kept compact (≤ 26 chars) for the existing single-line badge.
  static String? detectEasterEgg(
    String expr,
    String result, {
    bool isIndia = true,
  }) {
    final String cleanRes = result.replaceAll('=', '').trim();
    final String cleanExpr = expr.replaceAll(' ', '');

    // 0÷0 is displayed directly in the main answer area, never in the bottom badge.
    if (cleanExpr == '0÷0' ||
        cleanExpr == '0/0' ||
        cleanRes.contains('ChatBot')) {
      return null;
    }

    if (cleanExpr.startsWith('1+') || cleanRes.contains('Never Settle')) {
      return 'Never Settle';
    }

    // Region-aware sports legends requested for #7 and #18 (plus #10 / #45)
    if (cleanRes == '7') {
      return isIndia ? 'Thala #7 for a reason' : 'CR7 • Siuuu!';
    }
    if (cleanRes == '18') {
      return isIndia ? 'King Kohli #18' : 'Lionel Messi • G.O.A.T.';
    }
    if (cleanRes == '10') {
      return isIndia ? 'God of Cricket #10' : 'The Iconic #10';
    }
    if (cleanRes == '45' && isIndia) {
      return 'Hitman #45 • Ro-Hit!';
    }

    // India-specific iconic cricket & heritage milestones
    if (isIndia) {
      switch (cleanRes) {
        case '183':
          return 'Kohli 183* • Classic';
        case '200':
          return 'Double Century!';
        case '264':
          return 'Hitman 264* • Record';
        case '1947':
          return 'Jai Hind • 1947';
        case '1983':
          return 'World Champs 1983';
        case '2007':
          return 'T20 Champs 2007';
        case '2011':
          return 'World Champs 2011';
        case '2024':
          return 'T20 World Champs!';
        case '108':
          return 'Shubh 108';
      }
    }

    switch (cleanRes) {
      case '0':
      case '0.0':
        return 'Nothing';
      case '4':
      case '13':
        return 'Unlucky';
      case '42':
        return 'Answer to Life';
      case '67':
        return 'Six Seven';
      case '69':
        return 'Nice';
      case '99':
        return 'So Close to 100!';
      case '100':
        return 'Century';
      case '108':
        return 'Sacred 108';
      case '112':
        return 'Emergency Call';
      case '123':
        return 'Easy as 1-2-3';
      case '143':
        return 'I Love You';
      case '200':
        return 'HTTP 200: All OK';
      case '300':
        return 'This is Sparta!';
      case '360':
        return 'Full Circle';
      case '365':
        return 'One Full Year';
      case '403':
        return 'Access Forbidden';
      case '404':
        return 'Error 404: Not Found';
      case '500':
        return 'Server Error 500';
      case '666':
        return 'Spooky Number';
      case '777':
        return 'Lucky 777';
      case '808':
        return 'Booming 808';
      case '911':
        return 'Emergency Call';
      case '999':
        return 'Maxed Out';
      case '1000':
        return 'Grand Milestone';
      case '1024':
        return '1 Kilobyte';
      case '1111':
        return 'Make a Wish!';
      case '1234':
        return 'Weak Password!';
      case '12345':
        return "Don't Use This PIN";
      case '1337':
        return 'Elite Hacker';
      case '1729':
        return 'Ramanujan Number';
      case '2026':
        return 'Era 2026';
      case '2027':
        return 'Hello 2027!';
      case '3000':
        return 'I love you 3000';
      case '6174':
        return "Kaprekar's Constant";
    }

    if (cleanRes == '111' ||
        cleanRes == '222' ||
        cleanRes == '333' ||
        cleanRes == '444' ||
        cleanRes == '555' ||
        cleanRes == '888') {
      return 'Triple Digits!';
    }
    if (cleanRes == '3.14' || cleanRes.startsWith('3.14159')) {
      return 'Pi Day';
    }
    if (cleanRes.startsWith('2.71828')) {
      return "Euler's Number e";
    }
    if (cleanRes.startsWith('1.61803')) {
      return 'Golden Ratio φ';
    }

    final d = double.tryParse(cleanRes);
    if (d != null && d > 0 && d <= 10 && d == d.roundToDouble()) {
      return "It's easy";
    }

    return null;
  }

  /// Normalizes a search-bar math query into Calculator's native expression form.
  static String? normalizeSearchExpression(String rawQuery) {
    String trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return null;

    // Allow users typing trailing `=` (e.g. `25+75=`) while rejecting bare `=`.
    trimmed = trimmed.replaceFirst(RegExp(r'=+$'), '').trim();
    if (trimmed.isEmpty || trimmed.contains('=')) return null;

    // Normalize whitespace, commas, unicode minus, and map `*` / `/` / `pi`.
    String compact = trimmed
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(',', '')
        .replaceAll('−', '-')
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
      r'asin|acos|atan|sqrt|sin|cos|tan|ln|log|\^|!|\(|\)|π|(?<![\d.])e',
      caseSensitive: false,
    ).hasMatch(expr);
  }
}
