import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/stationery_theme.dart';
import '../services/tooler_input_service.dart';
import '../services/sound_service.dart';
import '../widgets_3d/bouncy_tap.dart';

/// ---------------------------------------------------------------------------
/// PURE NUMBER INSPECTION & MULTI-REPRESENTATION ENGINE
/// Computes Count Names (Indian & International), Place-Value Breakdown,
/// Roman Numerals (standard + vinculum overline), Binary/Octal/Hex/Base36,
/// Scientific Notation, Prime Factorization, Devanagari, Morse, Tally & Unicode.
/// ---------------------------------------------------------------------------
class NumberAnalysis {
  final BigInt value;
  final String scaleLabel;
  final String intlScaleLabel;
  final String indianFormatted;
  final String internationalFormatted;
  final String indianWords;
  final String internationalWords;
  final List<String> placeBreakdown;
  final List<String> intlPlaceBreakdown;
  final String roman;
  final String romanNote;
  final String binaryRaw;
  final String binaryGrouped;
  final int bitLength;
  final int popCount;
  final String octal;
  final String hexadecimal;
  final String base36;
  final String scientificNotation;
  final bool isEven;
  final String signLabel;
  final int digitCount;
  final int digitSum;
  final int digitalRoot;
  final bool isPalindrome;
  final String primeSummary;
  final String? exactRootSummary;
  final String ordinal;
  final String devanagari;
  final String morseCode;
  final String tallySummary;
  final String? unicodeCharSummary;

  const NumberAnalysis({
    required this.value,
    required this.scaleLabel,
    required this.intlScaleLabel,
    required this.indianFormatted,
    required this.internationalFormatted,
    required this.indianWords,
    required this.internationalWords,
    required this.placeBreakdown,
    required this.intlPlaceBreakdown,
    required this.roman,
    required this.romanNote,
    required this.binaryRaw,
    required this.binaryGrouped,
    required this.bitLength,
    required this.popCount,
    required this.octal,
    required this.hexadecimal,
    required this.base36,
    required this.scientificNotation,
    required this.isEven,
    required this.signLabel,
    required this.digitCount,
    required this.digitSum,
    required this.digitalRoot,
    required this.isPalindrome,
    required this.primeSummary,
    required this.exactRootSummary,
    required this.ordinal,
    required this.devanagari,
    required this.morseCode,
    required this.tallySummary,
    required this.unicodeCharSummary,
  });
}

class NumberInspector {
  static BigInt? tryParse(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s,_]'), '');
    if (cleaned.isEmpty || cleaned == '-' || cleaned == '+') return null;
    if (!RegExp(r'^[+-]?\d+$').hasMatch(cleaned)) return null;
    return BigInt.tryParse(cleaned);
  }

  static BigInt? tryParseBinary(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s,_]'), '');
    if (cleaned.isEmpty || cleaned == '-' || cleaned == '+') return null;
    final neg = cleaned.startsWith('-');
    final bits = (neg || cleaned.startsWith('+'))
        ? cleaned.substring(1)
        : cleaned;
    if (bits.isEmpty || !RegExp(r'^[01]+$').hasMatch(bits)) return null;
    final mag = BigInt.tryParse(bits, radix: 2);
    if (mag == null) return null;
    return neg && mag != BigInt.zero ? -mag : mag;
  }

  /// Parses classical Roman letters (I, V, X, L, C, D, M) case-insensitively.
  static BigInt? tryParseRoman(String raw) {
    final upper = raw.replaceAll(RegExp(r'[\s\u0304]'), '').toUpperCase();
    if (upper.isEmpty) return null;
    if (!RegExp(r'^[IVXLCDM]+$').hasMatch(upper)) return null;
    const values = {
      'I': 1,
      'V': 5,
      'X': 10,
      'L': 50,
      'C': 100,
      'D': 500,
      'M': 1000,
    };
    var total = 0;
    for (int i = 0; i < upper.length; i++) {
      final cur = values[upper[i]]!;
      final next = (i + 1 < upper.length) ? values[upper[i + 1]]! : 0;
      if (cur < next) {
        // Strict subtractive pairs: I before V/X, X before L/C, C before D/M
        final validSub = (cur == 1 && (next == 5 || next == 10)) ||
            (cur == 10 && (next == 50 || next == 100)) ||
            (cur == 100 && (next == 500 || next == 1000));
        if (!validSub) return null;
        total -= cur;
      } else {
        total += cur;
      }
    }
    if (total <= 0) return null;
    // Enforce canonical form up to 3,999 so invalid repeats like "VV" or "IIV" are rejected
    if (total <= 3999 && _encodeRomanChunk(total) != upper) return null;
    return BigInt.from(total);
  }

  static NumberAnalysis analyze(BigInt n) {
    final isNeg = n.isNegative;
    final absVal = n.abs();
    final digitsStr = absVal.toString();
    final signPrefix = isNeg ? '-' : '';

    final indianComma = '$signPrefix${_formatIndianDigits(digitsStr)}';
    final intlComma = '$signPrefix${_formatInternationalDigits(digitsStr)}';

    final indianWords =
        n == BigInt.zero ? 'Zero' : '${isNeg ? "Minus " : ""}${_toIndianWords(absVal)}';
    final intlWords =
        n == BigInt.zero ? 'Zero' : '${isNeg ? "Minus " : ""}${_toInternationalWords(absVal)}';

    final binRawAbs = absVal.toRadixString(2);
    final binGrouped = '$signPrefix${_groupBits(binRawAbs)}';
    final onesCount = binRawAbs.split('').where((c) => c == '1').length;

    final romanResult = _toRoman(n);

    final digitSum = digitsStr.codeUnits.fold<int>(0, (acc, c) => acc + (c - 48));
    final digitalRoot = n == BigInt.zero
        ? 0
        : (digitSum == 0 ? 0 : (1 + ((digitSum - 1) % 9)));
    final isPalin = !isNeg && digitsStr == digitsStr.split('').reversed.join();

    return NumberAnalysis(
      value: n,
      scaleLabel: _indianScaleLabel(absVal),
      intlScaleLabel: _intlScaleLabel(absVal),
      indianFormatted: indianComma,
      internationalFormatted: intlComma,
      indianWords: indianWords,
      internationalWords: intlWords,
      placeBreakdown: _buildIndianPlaceBreakdown(absVal),
      intlPlaceBreakdown: _buildIntlPlaceBreakdown(absVal),
      roman: romanResult.$1,
      romanNote: romanResult.$2,
      binaryRaw: '$signPrefix$binRawAbs',
      binaryGrouped: binGrouped,
      bitLength: n == BigInt.zero ? 1 : absVal.bitLength,
      popCount: onesCount,
      octal: '${signPrefix}0o${absVal.toRadixString(8)}',
      hexadecimal: '${signPrefix}0x${absVal.toRadixString(16).toUpperCase()}',
      base36: '$signPrefix${absVal.toRadixString(36).toUpperCase()}',
      scientificNotation: _toScientific(n),
      isEven: absVal.isEven,
      signLabel: n == BigInt.zero
          ? 'Zero'
          : (isNeg ? 'Negative' : 'Positive'),
      digitCount: digitsStr.length,
      digitSum: digitSum,
      digitalRoot: digitalRoot,
      isPalindrome: isPalin,
      primeSummary: _analyzePrimes(n),
      exactRootSummary: _analyzeRoots(n),
      ordinal: _toOrdinal(n),
      devanagari: _toDevanagari(indianComma),
      morseCode: _toMorse(n),
      tallySummary: _toTally(n),
      unicodeCharSummary: _toUnicodeInfo(n),
    );
  }

  static String _formatIndianDigits(String digits) {
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '${groups.join(',')},$lastThree';
  }

  static String _formatInternationalDigits(String digits) {
    if (digits.length <= 3) return digits;
    final groups = <String>[];
    var i = digits.length;
    while (i > 0) {
      final start = (i - 3) < 0 ? 0 : (i - 3);
      groups.insert(0, digits.substring(start, i));
      i = start;
    }
    return groups.join(',');
  }

  static String _indianScaleLabel(BigInt absVal) {
    if (absVal == BigInt.zero) return 'Zero (0)';
    final len = absVal.toString().length;
    if (len == 1) return 'Ones (Units)';
    if (len == 2) return 'Tens';
    if (len == 3) return 'Hundred';
    if (len == 4) return 'Thousand';
    if (len == 5) return 'Ten Thousand';
    if (len == 6) return 'Lakh';
    if (len == 7) return 'Ten Lakh • Million';
    if (len == 8) return 'Crore';
    if (len == 9) return 'Ten Crore';
    if (len == 10) return 'Arab • Billion';
    if (len == 11) return 'Ten Arab';
    if (len == 12) return 'Kharab';
    if (len == 13) return 'Ten Kharab • Trillion';
    if (len == 14) return 'Neel';
    if (len == 15) return 'Ten Neel';
    if (len == 16) return 'Padma';
    if (len == 17) return 'Ten Padma';
    if (len == 18) return 'Shankh';
    if (len == 19) return 'Ten Shankh';
    return '$len-Digit Number';
  }

  static const List<String> _ones = [
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];

  static const List<String> _tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];

  static String _underThousand(int n) {
    if (n == 0) return '';
    final parts = <String>[];
    final h = n ~/ 100;
    final rem = n % 100;
    if (h > 0) parts.add('${_ones[h]} Hundred');
    if (rem > 0) {
      if (rem < 20) {
        parts.add(_ones[rem]);
      } else {
        final t = _tens[rem ~/ 10];
        final o = rem % 10;
        parts.add(o > 0 ? '$t-${_ones[o]}' : t);
      }
    }
    return parts.join(' ');
  }

  static final List<(BigInt, String)> _indianScales = [
    (BigInt.parse('100000000000000000'), 'Shankh'),
    (BigInt.parse('1000000000000000'), 'Padma'),
    (BigInt.parse('10000000000000'), 'Neel'),
    (BigInt.parse('100000000000'), 'Kharab'),
    (BigInt.parse('1000000000'), 'Arab'),
    (BigInt.from(10000000), 'Crore'),
    (BigInt.from(100000), 'Lakh'),
    (BigInt.from(1000), 'Thousand'),
  ];

  static String _toIndianWords(BigInt absVal) {
    if (absVal == BigInt.zero) return 'Zero';
    final highest = BigInt.parse('10000000000000000000'); // 10^19
    if (absVal >= highest) {
      final shankhDiv = absVal ~/ _indianScales.first.$1;
      final rem = absVal % _indianScales.first.$1;
      final remStr = rem > BigInt.zero ? ' ${_toIndianWords(rem)}' : '';
      return '${_toInternationalWords(shankhDiv)} Shankh$remStr';
    }
    var remaining = absVal;
    final parts = <String>[];
    for (final (scale, name) in _indianScales) {
      if (remaining >= scale) {
        final chunk = (remaining ~/ scale).toInt();
        remaining = remaining % scale;
        if (chunk > 0) {
          parts.add('${_underThousand(chunk)} $name');
        }
      }
    }
    final tail = remaining.toInt();
    if (tail > 0) parts.add(_underThousand(tail));
    return parts.join(' ');
  }

  static final List<String> _intlScaleNames = [
    '',
    'Thousand',
    'Million',
    'Billion',
    'Trillion',
    'Quadrillion',
    'Quintillion',
    'Sextillion',
    'Septillion',
    'Octillion',
    'Nonillion',
    'Decillion',
  ];

  static String _toInternationalWords(BigInt absVal) {
    if (absVal == BigInt.zero) return 'Zero';
    final thousand = BigInt.from(1000);
    var rem = absVal;
    var scaleIdx = 0;
    final parts = <String>[];

    while (rem > BigInt.zero) {
      final chunk = (rem % thousand).toInt();
      rem = rem ~/ thousand;
      if (chunk > 0) {
        final chunkWords = _underThousand(chunk);
        if (scaleIdx == 0) {
          parts.insert(0, chunkWords);
        } else {
          final label = scaleIdx < _intlScaleNames.length
              ? _intlScaleNames[scaleIdx]
              : '×10^${scaleIdx * 3}';
          parts.insert(0, '$chunkWords $label');
        }
      }
      scaleIdx++;
    }
    return parts.join(' ');
  }

  static List<String> _buildIndianPlaceBreakdown(BigInt absVal) {
    if (absVal == BigInt.zero) return ['0 Units'];
    final digits = absVal.toString();
    if (digits.length > 18) {
      return ['${digits.length} decimal digits'];
    }
    var remaining = absVal;
    final result = <String>[];
    for (final (scale, name) in _indianScales) {
      if (remaining >= scale) {
        final chunk = (remaining ~/ scale).toInt();
        remaining = remaining % scale;
        if (chunk > 0) result.add('$chunk $name');
      }
    }
    final tail = remaining.toInt();
    final h = tail ~/ 100;
    final t = (tail % 100) ~/ 10;
    final o = tail % 10;
    if (h > 0) result.add('$h Hundred');
    if (t > 0) result.add('$t Ten');
    if (o > 0) result.add('$o One');
    return result;
  }

  static String _intlScaleLabel(BigInt absVal) {
    if (absVal == BigInt.zero) return 'Zero (0)';
    final len = absVal.toString().length;
    if (len == 1) return 'Ones (Units)';
    if (len == 2) return 'Tens';
    if (len == 3) return 'Hundred';
    if (len <= 6) return len == 4 ? 'Thousand' : (len == 5 ? 'Ten Thousand' : 'Hundred Thousand');
    if (len <= 9) return len == 7 ? 'Million' : (len == 8 ? 'Ten Million' : 'Hundred Million');
    if (len <= 12) return len == 10 ? 'Billion' : (len == 11 ? 'Ten Billion' : 'Hundred Billion');
    if (len <= 15) return len == 13 ? 'Trillion' : (len == 14 ? 'Ten Trillion' : 'Hundred Trillion');
    return '$len-Digit Number';
  }

  static List<String> _buildIntlPlaceBreakdown(BigInt absVal) {
    if (absVal == BigInt.zero) return ['0 Units'];
    final thousand = BigInt.from(1000);
    var rem = absVal;
    var scaleIdx = 0;
    final parts = <String>[];
    while (rem > BigInt.zero) {
      final chunk = (rem % thousand).toInt();
      rem = rem ~/ thousand;
      if (chunk > 0) {
        if (scaleIdx == 0) {
          final h = chunk ~/ 100;
          final t = (chunk % 100) ~/ 10;
          final o = chunk % 10;
          if (o > 0) parts.insert(0, '$o One');
          if (t > 0) parts.insert(0, '$t Ten');
          if (h > 0) parts.insert(0, '$h Hundred');
        } else {
          final label = scaleIdx < _intlScaleNames.length
              ? _intlScaleNames[scaleIdx]
              : '×10^${scaleIdx * 3}';
          parts.insert(0, '$chunk $label');
        }
      }
      scaleIdx++;
    }
    return parts;
  }

  static (String, String) _toRoman(BigInt n) {
    if (n == BigInt.zero) {
      return ('Nulla (None)', 'Classical Roman numerals have no symbol for 0');
    }
    if (n.isNegative) {
      return ('Unavailable', 'Roman numerals represent positive numbers only');
    }
    if (n >= BigInt.from(4000000)) {
      return ('Out of range', 'Supports 1–3,999,999 (standard + overline ×1,000)');
    }

    final intVal = n.toInt();
    if (intVal <= 3999) {
      return (_encodeRomanChunk(intVal), 'Standard subtractive Roman notation');
    }

    final thousands = intVal ~/ 1000;
    final remainder = intVal % 1000;
    final overlinePart = _encodeRomanChunk(thousands)
        .split('')
        .map((ch) => '$ch\u0304')
        .join();
    final remPart = remainder > 0 ? _encodeRomanChunk(remainder) : '';
    return (
      '$overlinePart$remPart',
      'Vinculum overline = ×1,000 ($thousands × 1,000)',
    );
  }

  static String _encodeRomanChunk(int value) {
    const map = [
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var v = value;
    final sb = StringBuffer();
    for (final (numVal, sym) in map) {
      while (v >= numVal) {
        sb.write(sym);
        v -= numVal;
      }
    }
    return sb.toString();
  }

  static String _groupBits(String bits) {
    final padLen = (4 - (bits.length % 4)) % 4;
    final padded = '${'0' * padLen}$bits';
    final groups = <String>[];
    for (var i = 0; i < padded.length; i += 4) {
      groups.add(padded.substring(i, i + 4));
    }
    return groups.join(' ');
  }

  static String _toSuperscript(int value) {
    const sup = {
      '0': '⁰',
      '1': '¹',
      '2': '²',
      '3': '³',
      '4': '⁴',
      '5': '⁵',
      '6': '⁶',
      '7': '⁷',
      '8': '⁸',
      '9': '⁹',
      '-': '⁻',
    };
    return value.toString().split('').map((c) => sup[c] ?? c).join();
  }

  static String _toScientific(BigInt n) {
    if (n == BigInt.zero) return '0 × 10⁰';
    final sign = n.isNegative ? '-' : '';
    final d = n.abs().toString();
    final exp = d.length - 1;
    if (d.length == 1) return '$sign$d × 10⁰';
    final fracRaw = d.substring(1, d.length > 5 ? 5 : d.length);
    final frac = fracRaw.replaceFirst(RegExp(r'0+$'), '');
    final mantissa = frac.isEmpty ? d[0] : '${d[0]}.$frac';
    return '$sign$mantissa × 10${_toSuperscript(exp)}';
  }

  static String _analyzePrimes(BigInt n) {
    if (n.isNegative) return 'Only defined for integers ≥ 2';
    if (n <= BigInt.one) return n == BigInt.zero ? 'Zero (neither prime nor composite)' : 'Unit (neither prime nor composite)';
    if (n > BigInt.parse('1000000000000')) {
      return 'Factorization capped at 10¹² for instant speed';
    }

    var rem = n.toInt();
    final factors = <String>[];
    int totalPrimeMultiplicity = 0;
    int count = 0;
    while (rem % 2 == 0) {
      count++;
      rem ~/= 2;
    }
    if (count > 0) {
      totalPrimeMultiplicity += count;
      factors.add(count == 1 ? '2' : '2${_toSuperscript(count)}');
    }

    var divisor = 3;
    while (divisor * divisor <= rem) {
      var pCount = 0;
      while (rem % divisor == 0) {
        pCount++;
        rem ~/= divisor;
      }
      if (pCount > 0) {
        totalPrimeMultiplicity += pCount;
        factors.add(pCount == 1 ? '$divisor' : '$divisor${_toSuperscript(pCount)}');
      }
      divisor += 2;
    }
    if (rem > 1) {
      totalPrimeMultiplicity += 1;
      factors.add('$rem');
    }

    if (totalPrimeMultiplicity == 1) {
      return 'Prime Number';
    }
    return 'Composite (${factors.join(' × ')})';
  }

  static String? _analyzeRoots(BigInt n) {
    if (n.isNegative) return null;
    if (n == BigInt.zero) return '√0 = 0, ∛0 = 0';
    final matches = <String>[];

    final sq = _exactIntRoot(n, 2);
    if (sq != null) matches.add('√ = $sq (Perfect Square)');

    final cb = _exactIntRoot(n, 3);
    if (cb != null) matches.add('∛ = $cb (Perfect Cube)');

    if (matches.isEmpty) return null;
    return matches.join(' • ');
  }

  static BigInt? _exactIntRoot(BigInt n, int k) {
    if (n < BigInt.zero) return null;
    if (n <= BigInt.one) return n;
    BigInt low = BigInt.one;
    BigInt high = n;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final pow = mid.pow(k);
      final cmp = pow.compareTo(n);
      if (cmp == 0) return mid;
      if (cmp < 0) {
        low = mid + BigInt.one;
      } else {
        high = mid - BigInt.one;
      }
    }
    return null;
  }

  static String _toOrdinal(BigInt n) {
    final absVal = n.abs();
    final mod100 = (absVal % BigInt.from(100)).toInt();
    final mod10 = (absVal % BigInt.from(10)).toInt();
    String suffix = 'th';
    if (mod100 < 11 || mod100 > 13) {
      if (mod10 == 1) suffix = 'st';
      if (mod10 == 2) suffix = 'nd';
      if (mod10 == 3) suffix = 'rd';
    }
    return '${_formatInternationalDigits(absVal.toString())}$suffix';
  }

  static String _toDevanagari(String formatted) {
    const map = {
      '0': '०',
      '1': '१',
      '2': '२',
      '3': '३',
      '4': '४',
      '5': '५',
      '6': '६',
      '7': '७',
      '8': '८',
      '9': '९',
    };
    return formatted.split('').map((c) => map[c] ?? c).join();
  }

  static String _toMorse(BigInt n) {
    const morse = {
      '0': '-----',
      '1': '.----',
      '2': '..---',
      '3': '...--',
      '4': '....-',
      '5': '.....',
      '6': '-....',
      '7': '--...',
      '8': '---..',
      '9': '----.',
      '-': '-....-',
    };
    final str = n.toString();
    final preview = str.length > 14 ? '${str.substring(0, 14)}...' : str;
    return preview.split('').map((c) => morse[c] ?? c).join(' ');
  }

  static String _toTally(BigInt n) {
    if (n <= BigInt.zero) return n == BigInt.zero ? 'None (0)' : 'Positive counts only';
    if (n > BigInt.from(50)) {
      final groups = n ~/ BigInt.from(5);
      final rem = (n % BigInt.from(5)).toInt();
      final remBar = '|' * rem;
      return '$groups × [卌]${remBar.isNotEmpty ? " + $remBar" : ""} ($n marks)';
    }
    final count = n.toInt();
    final fullGroups = count ~/ 5;
    final rem = count % 5;
    final parts = List<String>.filled(fullGroups, '||||/', growable: true);
    if (rem > 0) parts.add('|' * rem);
    return parts.join('  ');
  }

  static String? _toUnicodeInfo(BigInt n) {
    if (n < BigInt.zero || n > BigInt.from(0x10FFFF)) return null;
    final code = n.toInt();
    final hex = code.toRadixString(16).toUpperCase().padLeft(4, '0');
    if (code >= 0xD800 && code <= 0xDFFF) return 'U+$hex (UTF-16 Surrogate)';
    if (code < 32 || code == 127) {
      return 'U+$hex (ASCII Control #$code)';
    }
    return "U+$hex  ('${String.fromCharCode(code)}')";
  }
}

/// ---------------------------------------------------------------------------
/// NUMBER INSPECTOR SCREEN
/// Lets users enter any integer above and explore Count Names (Indian & Intl),
/// Roman Numerals, Binary, Octal/Hex/Base36, Scientific, Primes, Devanagari,
/// Morse Code, Tally Marks, and Unicode right below.
/// ---------------------------------------------------------------------------
class NumberScreen extends StatefulWidget {
  final StationeryTheme theme;

  const NumberScreen({super.key, required this.theme});

  @override
  State<NumberScreen> createState() => _NumberScreenState();
}

class _NumberScreenState extends State<NumberScreen> {
  final TextEditingController _controller = TextEditingController(text: '2026');
  final TextEditingController _romanController = TextEditingController();
  final TextEditingController _binaryController = TextEditingController();
  final FocusNode _decimalFocus = FocusNode();
  NumberAnalysis? _analysis;
  bool _useInternationalPrimary = false;
  bool _showMoreDetails = false;
  String? _romanError;
  String? _binaryError;

  static const List<(String, String)> _quickSamples = [
    ('10', 'Ten'),
    ('100', 'Hundred'),
    ('1000', 'Thousand'),
    ('100000', 'Lakh'),
    ('1000000', 'Million'),
    ('10000000', 'Crore'),
    ('1000000000', 'Billion'),
    ('2026', 'Year'),
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    _recompute(_controller.text);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    _decimalFocus.dispose();
    _controller.dispose();
    _romanController.dispose();
    _binaryController.dispose();
    super.dispose();
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    return ToolerKeyboardHelper.handleNumericControllerKey(
      context: context,
      event: event,
      controller: _controller,
      focusNode: _decimalFocus,
      allowDecimal: false,
      allowMinus: true,
      maxLength: 40,
      onChanged: () => _recompute(_controller.text),
    );
  }

  void _syncFieldsFromAnalysis(
    NumberAnalysis? data, {
    String? skipField,
  }) {
    if (skipField != 'decimal') {
      final decText = data?.value.toString() ?? '';
      if (_controller.text != decText) {
        _controller.text = decText;
        _controller.selection = TextSelection.collapsed(offset: decText.length);
      }
    }
    if (skipField != 'roman') {
      final romanText = (data != null &&
              data.value > BigInt.zero &&
              data.value < BigInt.from(4000000))
          ? data.roman
          : '';
      if (_romanController.text != romanText) {
        _romanController.text = romanText;
        _romanController.selection =
            TextSelection.collapsed(offset: romanText.length);
      }
      _romanError = null;
    }
    if (skipField != 'binary') {
      final binText = data?.binaryGrouped ?? '';
      if (_binaryController.text != binText) {
        _binaryController.text = binText;
        _binaryController.selection =
            TextSelection.collapsed(offset: binText.length);
      }
      _binaryError = null;
    }
  }

  void _recompute(String raw) {
    final parsed = NumberInspector.tryParse(raw);
    final data = parsed != null ? NumberInspector.analyze(parsed) : null;
    setState(() {
      _analysis = data;
      _syncFieldsFromAnalysis(data, skipField: 'decimal');
    });
  }

  void _onRomanChanged(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() => _romanError = null);
      return;
    }
    final parsed = NumberInspector.tryParseRoman(trimmed);
    if (parsed == null) {
      setState(() {
        _romanError = 'Enter valid Roman letters (I, V, X, L, C, D, M)';
      });
      return;
    }
    final data = NumberInspector.analyze(parsed);
    setState(() {
      _romanError = null;
      _analysis = data;
      _syncFieldsFromAnalysis(data, skipField: 'roman');
    });
  }

  void _onBinaryChanged(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() => _binaryError = null);
      return;
    }
    final parsed = NumberInspector.tryParseBinary(trimmed);
    if (parsed == null) {
      setState(() {
        _binaryError = 'Only 0 and 1 binary digits are allowed';
      });
      return;
    }
    final data = NumberInspector.analyze(parsed);
    setState(() {
      _binaryError = null;
      _analysis = data;
      _syncFieldsFromAnalysis(data, skipField: 'binary');
    });
  }

  void _setSample(String val) {
    SoundService().playClick();
    _controller.text = val;
    _controller.selection = TextSelection.collapsed(offset: val.length);
    _recompute(val);
  }

  void _stepBy(int delta) {
    SoundService().playClick();
    final current = NumberInspector.tryParse(_controller.text) ?? BigInt.zero;
    final next = (current + BigInt.from(delta)).toString();
    _controller.text = next;
    _controller.selection = TextSelection.collapsed(offset: next.length);
    _recompute(next);
  }

  Future<void> _copyText(String label, String value) async {
    SoundService().playTap();
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$label copied: $value',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: widget.theme.primary,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final data = _analysis;

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Top Number Entry Box + Stepper + Quick Examples
              _buildInputCard(theme, isDark, data),

              const SizedBox(height: 14),

              if (data == null)
                _buildEmptyInputCard(theme)
              else ...[
                // 2. Priority #1: Proper Count Name (Ten, Hundred, Thousand, Lakh / Million...)
                _buildCountNameCard(theme, isDark, data),

                const SizedBox(height: 12),

                // 3. Priority #2: Editable Roman Numeral Card (type Roman letters directly!)
                _buildEditableFormatCard(
                  theme: theme,
                  isDark: isDark,
                  cardKey: const ValueKey('number_roman_card'),
                  inputKey: const ValueKey('number_roman_input'),
                  icon: Icons.account_balance_rounded,
                  title: 'Roman Numeral',
                  controller: _romanController,
                  fallbackDisplay: data.roman,
                  hintText: 'Type Roman e.g. XIV, XLII, MMXXVI',
                  subtitle: data.romanNote,
                  errorText: _romanError,
                  copyValue: data.roman,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'[ivxlcdmIVXLCDM\s\u0304]'),
                    ),
                  ],
                  textCapitalization: TextCapitalization.characters,
                  onChanged: _onRomanChanged,
                ),

                const SizedBox(height: 12),

                // 4. Priority #3: Editable Binary (Base 2) Card (type 0/1 directly!)
                _buildEditableFormatCard(
                  theme: theme,
                  isDark: isDark,
                  cardKey: const ValueKey('number_binary_card'),
                  inputKey: const ValueKey('number_binary_input'),
                  icon: Icons.memory_rounded,
                  title: 'Binary (Base 2)',
                  controller: _binaryController,
                  fallbackDisplay: data.binaryGrouped,
                  hintText: 'Type Binary e.g. 1010 or -1101',
                  subtitle:
                      '${data.bitLength} ${data.bitLength == 1 ? "bit" : "bits"} • ${data.popCount} set ${data.popCount == 1 ? "bit" : "bits"} (Raw: ${data.binaryRaw})',
                  errorText: _binaryError,
                  copyValue: data.binaryGrouped,
                  monoValue: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(signed: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[01\s_\-\+]')),
                  ],
                  onChanged: _onBinaryChanged,
                ),

                const SizedBox(height: 12),

                // 5. View More Toggle + Collapsible Extra Notations
                _buildViewMoreToggle(theme),

                AnimatedCrossFade(
                  firstChild: const SizedBox.shrink(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildMoreFormatsCard(theme, isDark, data),
                        const SizedBox(height: 12),
                        _buildMathPropertiesCard(theme, isDark, data),
                        const SizedBox(height: 12),
                        _buildCulturalAndSignalCard(theme, isDark, data),
                      ],
                    ),
                  ),
                  crossFadeState: _showMoreDetails
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  duration: const Duration(milliseconds: 240),
                  sizeCurve: Curves.easeOutCubic,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputCard(
      StationeryTheme theme, bool isDark, NumberAnalysis? data) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'ENTER NUMBER',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                  color: theme.textSecondary,
                ),
              ),
              const Spacer(),
              if (data != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: theme.lavenderBubble,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${data.digitCount} ${data.digitCount == 1 ? "digit" : "digits"}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: theme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _stepBtn(theme, Icons.remove_rounded, () => _stepBy(-1)),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.border, width: 1.3),
                  ),
                  child: TextField(
                    key: const ValueKey('number_input_field'),
                    controller: _controller,
                    focusNode: _decimalFocus,
                    keyboardType:
                        const TextInputType.numberWithOptions(signed: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9,\-\s]')),
                    ],
                    textAlign: TextAlign.center,
                    onChanged: _recompute,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      hintText: '0',
                      hintStyle: GoogleFonts.plusJakartaSans(
                        color: theme.textSecondary,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      suffixIcon: _controller.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.clear_rounded,
                                  size: 18, color: theme.textSecondary),
                              onPressed: () {
                                _controller.clear();
                                _recompute('');
                              },
                            )
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _stepBtn(theme, Icons.add_rounded, () => _stepBy(1)),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: _quickSamples.map((entry) {
                final (raw, label) = entry;
                final isSelected =
                    (NumberInspector.tryParse(_controller.text)?.toString() ?? '') ==
                        raw;
                return Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: BouncyTap(
                    onTap: () => _setSample(raw),
                    scaleFraction: 0.94,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? theme.primary.withValues(alpha: 0.16)
                            : theme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected
                              ? theme.primary.withValues(alpha: 0.5)
                              : theme.border,
                        ),
                      ),
                      child: Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isSelected ? theme.primary : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBtn(StationeryTheme theme, IconData icon, VoidCallback onTap) {
    return BouncyTap(
      onTap: onTap,
      scaleFraction: 0.90,
      child: Container(
        width: 40,
        height: 46,
        decoration: BoxDecoration(
          color: theme.lavenderBubble,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Icon(icon, size: 20, color: theme.primary),
      ),
    );
  }

  Widget _buildEmptyInputCard(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Icon(Icons.tag_rounded, size: 34, color: theme.primary),
          const SizedBox(height: 10),
          Text(
            'Enter a valid whole number above',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'See its Count Name, Roman numeral, Binary, Hex, Primes & more instantly.',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountNameCard(
      StationeryTheme theme, bool isDark, NumberAnalysis data) {
    final activeScale =
        _useInternationalPrimary ? data.intlScaleLabel : data.scaleLabel;
    final activeBreakdown =
        _useInternationalPrimary ? data.intlPlaceBreakdown : data.placeBreakdown;
    final primaryLabel = _useInternationalPrimary
        ? 'International (${data.internationalFormatted})'
        : 'Indian (${data.indianFormatted})';
    final primaryWords = _useInternationalPrimary
        ? data.internationalWords
        : data.indianWords;
    final secondaryLabel = _useInternationalPrimary
        ? 'Indian (${data.indianFormatted})'
        : 'International (${data.internationalFormatted})';
    final secondaryWords = _useInternationalPrimary
        ? data.indianWords
        : data.internationalWords;

    return Container(
      key: const ValueKey('number_count_name_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: theme.primary.withValues(alpha: 0.45),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: theme.lavenderBubble,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.format_list_numbered_rounded,
                    size: 16, color: theme.primary),
              ),
              const SizedBox(width: 9),
              Text(
                'Count Name',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      activeScale,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Indian (Lakh / Crore) vs International (Million / Billion) Toggle
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: theme.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('number_system_indian'),
                    onTap: () {
                      if (_useInternationalPrimary) {
                        SoundService().playTap();
                        setState(() => _useInternationalPrimary = false);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: !_useInternationalPrimary
                            ? theme.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Lakh / Crore',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: !_useInternationalPrimary
                              ? Colors.white
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    key: const ValueKey('number_system_intl'),
                    onTap: () {
                      if (!_useInternationalPrimary) {
                        SoundService().playTap();
                        setState(() => _useInternationalPrimary = true);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: _useInternationalPrimary
                            ? theme.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Million / Billion',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: _useInternationalPrimary
                              ? Colors.white
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          _copyableLineBlock(
            theme: theme,
            label: primaryLabel,
            value: primaryWords,
            isFeatured: true,
          ),
          if (data.internationalWords != data.indianWords ||
              data.internationalFormatted != data.indianFormatted) ...[
            const SizedBox(height: 8),
            _copyableLineBlock(
              theme: theme,
              label: secondaryLabel,
              value: secondaryWords,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: activeBreakdown
                .map(
                  (part) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: theme.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.border),
                    ),
                    child: Text(
                      part,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.textSecondary,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _copyableLineBlock({
    required StationeryTheme theme,
    required String label,
    required String value,
    bool isFeatured = false,
  }) {
    return BouncyTap(
      onTap: () => _copyText(label, value),
      scaleFraction: 0.985,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.bg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: theme.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: isFeatured ? 16 : 13.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.copy_rounded, size: 15, color: theme.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildEditableFormatCard({
    required StationeryTheme theme,
    required bool isDark,
    required Key cardKey,
    required Key inputKey,
    required IconData icon,
    required String title,
    required TextEditingController controller,
    required String fallbackDisplay,
    required String hintText,
    required String subtitle,
    required String copyValue,
    required List<TextInputFormatter> inputFormatters,
    required ValueChanged<String> onChanged,
    String? errorText,
    bool monoValue = false,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization textCapitalization = TextCapitalization.none,
  }) {
    final bool hasEditable = controller.text.isNotEmpty || errorText != null;
    return Container(
      key: cardKey,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: errorText != null
              ? const Color(0xFFEF4444).withValues(alpha: 0.7)
              : theme.border,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: theme.primary),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: theme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'EDITABLE',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: theme.primary,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => _copyText(title, copyValue),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.copy_rounded,
                    size: 15, color: theme.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: theme.border),
            ),
            child: TextField(
              key: inputKey,
              controller: controller,
              keyboardType: keyboardType,
              textCapitalization: textCapitalization,
              inputFormatters: inputFormatters,
              onChanged: onChanged,
              maxLines: null,
              style: (monoValue
                      ? GoogleFonts.jetBrainsMono()
                      : GoogleFonts.plusJakartaSans())
                  .copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: monoValue ? 0.8 : 0.3,
                color: theme.text,
              ),
              decoration: InputDecoration(
                hintText: hasEditable ? hintText : fallbackDisplay,
                hintStyle: GoogleFonts.plusJakartaSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.textSecondary,
                ),
                border: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            errorText ?? subtitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: errorText != null ? FontWeight.w700 : FontWeight.w500,
              color: errorText != null
                  ? const Color(0xFFEF4444)
                  : theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewMoreToggle(StationeryTheme theme) {
    return BouncyTap(
      key: const ValueKey('number_view_more_btn'),
      onTap: () {
        SoundService().playClick();
        setState(() => _showMoreDetails = !_showMoreDetails);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _showMoreDetails
                ? theme.primary.withValues(alpha: 0.45)
                : theme.border,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _showMoreDetails
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: theme.primary,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                _showMoreDetails
                    ? 'Hide Extra Notations'
                    : 'View More Notations & Properties',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: theme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMoreFormatsCard(
      StationeryTheme theme, bool isDark, NumberAnalysis data) {
    final rows = [
      ('Octal (Base 8)', data.octal),
      ('Hexadecimal (Base 16)', data.hexadecimal),
      ('Base 36', data.base36),
      ('Scientific Notation', data.scientificNotation),
      ('Ordinal', data.ordinal),
    ];

    return _buildSectionListCard(
      theme: theme,
      isDark: isDark,
      icon: Icons.code_rounded,
      title: 'Bases & Notations',
      rows: rows,
    );
  }

  Widget _buildMathPropertiesCard(
      StationeryTheme theme, bool isDark, NumberAnalysis data) {
    final rows = [
      ('Sign & Parity', '${data.signLabel} • ${data.isEven ? "Even" : "Odd"}'),
      ('Prime Check', data.primeSummary),
      if (data.exactRootSummary != null) ('Exact Roots', data.exactRootSummary!),
      ('Digit Sum & Root', '${data.digitSum} (Digital Root ${data.digitalRoot})'),
      ('Palindrome', data.isPalindrome ? 'Yes (Symmetric)' : 'No'),
    ];

    return _buildSectionListCard(
      theme: theme,
      isDark: isDark,
      icon: Icons.functions_rounded,
      title: 'Mathematical Properties',
      rows: rows,
    );
  }

  Widget _buildCulturalAndSignalCard(
      StationeryTheme theme, bool isDark, NumberAnalysis data) {
    final rows = [
      ('Hindi / Devanagari', data.devanagari),
      ('Morse Code (ITU)', data.morseCode),
      ('Tally Marks', data.tallySummary),
      if (data.unicodeCharSummary != null)
        ('ASCII / Unicode', data.unicodeCharSummary!),
    ];

    return _buildSectionListCard(
      theme: theme,
      isDark: isDark,
      icon: Icons.translate_rounded,
      title: 'Scripts, Signals & Codes',
      rows: rows,
    );
  }

  Widget _buildSectionListCard({
    required StationeryTheme theme,
    required bool isDark,
    required IconData icon,
    required String title,
    required List<(String, String)> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: theme.primary),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...rows.map((row) {
            final (label, val) = row;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: BouncyTap(
                onTap: () => _copyText(label, val),
                scaleFraction: 0.99,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 112,
                        child: Text(
                          label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          val,
                          textAlign: TextAlign.right,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
