import 'dart:math' as math;

/// Result of parsing and evaluating an inline unit conversion query inside Home search.
class UnitConversionResult {
  final String category;
  final double inputValue;
  final String fromLabel;
  final double outputValue;
  final String toLabel;
  final String expressionText;
  final String formattedResult;

  const UnitConversionResult({
    required this.category,
    required this.inputValue,
    required this.fromLabel,
    required this.outputValue,
    required this.toLabel,
    required this.expressionText,
    required this.formattedResult,
  });

  String get fullDisplay => '$expressionText = $formattedResult';
}

enum _UnitCategory {
  length('Length'),
  mass('Mass'),
  temperature('Temperature'),
  data('Data'),
  speed('Speed'),
  volume('Volume'),
  area('Area'),
  time('Time');

  final String label;
  const _UnitCategory(this.label);
}

class _UnitDef {
  final _UnitCategory category;
  final String canonical;
  final String display;
  final double factorToBase; // unused for temperature

  const _UnitDef(this.category, this.canonical, this.display, this.factorToBase);
}

/// Pure-Dart global command/search unit converter matching `ConvertersScreen` units
/// (including binary 1024-based data units).
abstract final class UnitSearchConverter {
  static final RegExp _explicitPattern = RegExp(
    r'^\s*([+-]?\d+(?:[.,]\d+)?)\s*([a-zA-Z°²/]+(?:\s+[a-zA-Z²]+)?)\s+(?:to|in|as|=|->|→)\s*([a-zA-Z°²/]+(?:\s+[a-zA-Z²]+)?)\s*$',
    caseSensitive: false,
  );

  static final RegExp _singleUnitPattern = RegExp(
    r'^\s*([+-]?\d+(?:[.,]\d+)?)\s*([a-zA-Z°²/]+)\s*(?:=|\?)?\s*$',
    caseSensitive: false,
  );

  static const Map<String, String> _defaultTargets = {
    'km': 'mi',
    'mi': 'km',
    'm': 'ft',
    'cm': 'in',
    'mm': 'in',
    'in': 'cm',
    'ft': 'm',
    'yd': 'm',
    'kg': 'lb',
    'g': 'oz',
    'mg': 'g',
    'oz': 'g',
    'lb': 'kg',
    't': 'lb',
    'c': 'f',
    'f': 'c',
    'k': 'c',
    'b': 'kb',
    'kb': 'mb',
    'mb': 'gb',
    'gb': 'mb',
    'tb': 'gb',
    'km/h': 'mph',
    'mph': 'km/h',
    'm/s': 'km/h',
    'kn': 'km/h',
    'l': 'gal',
    'ml': 'floz',
    'gal': 'l',
    'cup': 'ml',
    'floz': 'ml',
    'sqm': 'sqft',
    'sqft': 'sqm',
    'sqkm': 'acre',
    'acre': 'ha',
    'ha': 'acre',
    'ms': 's',
    's': 'min',
    'min': 'h',
    'h': 'min',
    'd': 'h',
    'wk': 'd',
  };

  static const List<_UnitDef> _defs = [
    // Length (base: meters)
    _UnitDef(_UnitCategory.length, 'mm', 'mm', 0.001),
    _UnitDef(_UnitCategory.length, 'cm', 'cm', 0.01),
    _UnitDef(_UnitCategory.length, 'm', 'm', 1.0),
    _UnitDef(_UnitCategory.length, 'km', 'km', 1000.0),
    _UnitDef(_UnitCategory.length, 'in', 'in', 0.0254),
    _UnitDef(_UnitCategory.length, 'ft', 'ft', 0.3048),
    _UnitDef(_UnitCategory.length, 'yd', 'yd', 0.9144),
    _UnitDef(_UnitCategory.length, 'mi', 'mi', 1609.344),

    // Mass (base: grams)
    _UnitDef(_UnitCategory.mass, 'mg', 'mg', 0.001),
    _UnitDef(_UnitCategory.mass, 'g', 'g', 1.0),
    _UnitDef(_UnitCategory.mass, 'kg', 'kg', 1000.0),
    _UnitDef(_UnitCategory.mass, 't', 't', 1000000.0),
    _UnitDef(_UnitCategory.mass, 'oz', 'oz', 28.349523125),
    _UnitDef(_UnitCategory.mass, 'lb', 'lb', 453.59237),

    // Temperature (handled explicitly)
    _UnitDef(_UnitCategory.temperature, 'c', '°C', 1.0),
    _UnitDef(_UnitCategory.temperature, 'f', '°F', 1.0),
    _UnitDef(_UnitCategory.temperature, 'k', 'K', 1.0),

    // Data (binary 1024-based to match ConvertersScreen)
    _UnitDef(_UnitCategory.data, 'b', 'B', 1.0),
    _UnitDef(_UnitCategory.data, 'kb', 'KB', 1024.0),
    _UnitDef(_UnitCategory.data, 'mb', 'MB', 1048576.0),
    _UnitDef(_UnitCategory.data, 'gb', 'GB', 1073741824.0),
    _UnitDef(_UnitCategory.data, 'tb', 'TB', 1099511627776.0),

    // Speed (base: m/s)
    _UnitDef(_UnitCategory.speed, 'm/s', 'm/s', 1.0),
    _UnitDef(_UnitCategory.speed, 'km/h', 'km/h', 1.0 / 3.6),
    _UnitDef(_UnitCategory.speed, 'mph', 'mph', 0.44704),
    _UnitDef(_UnitCategory.speed, 'kn', 'knots', 0.5144444444),

    // Volume (base: liters)
    _UnitDef(_UnitCategory.volume, 'ml', 'mL', 0.001),
    _UnitDef(_UnitCategory.volume, 'l', 'L', 1.0),
    _UnitDef(_UnitCategory.volume, 'gal', 'gal', 3.785411784),
    _UnitDef(_UnitCategory.volume, 'cup', 'cups', 0.2365882365),
    _UnitDef(_UnitCategory.volume, 'floz', 'fl oz', 0.0295735295625),

    // Area (base: square meters)
    _UnitDef(_UnitCategory.area, 'sqm', 'm²', 1.0),
    _UnitDef(_UnitCategory.area, 'sqkm', 'km²', 1000000.0),
    _UnitDef(_UnitCategory.area, 'sqft', 'ft²', 0.09290304),
    _UnitDef(_UnitCategory.area, 'acre', 'acres', 4046.8564224),
    _UnitDef(_UnitCategory.area, 'ha', 'ha', 10000.0),

    // Time (base: seconds)
    _UnitDef(_UnitCategory.time, 'ms', 'ms', 0.001),
    _UnitDef(_UnitCategory.time, 's', 's', 1.0),
    _UnitDef(_UnitCategory.time, 'min', 'min', 60.0),
    _UnitDef(_UnitCategory.time, 'h', 'hr', 3600.0),
    _UnitDef(_UnitCategory.time, 'd', 'days', 86400.0),
    _UnitDef(_UnitCategory.time, 'wk', 'weeks', 604800.0),
  ];

  static const Map<String, String> _aliases = {
    'mm': 'mm',
    'millimeter': 'mm',
    'millimeters': 'mm',
    'millimetre': 'mm',
    'millimetres': 'mm',
    'cm': 'cm',
    'centimeter': 'cm',
    'centimeters': 'cm',
    'centimetre': 'cm',
    'centimetres': 'cm',
    'm': 'm',
    'meter': 'm',
    'meters': 'm',
    'metre': 'm',
    'metres': 'm',
    'km': 'km',
    'kilometer': 'km',
    'kilometers': 'km',
    'kilometre': 'km',
    'kilometres': 'km',
    'in': 'in',
    'inch': 'in',
    'inches': 'in',
    'ft': 'ft',
    'foot': 'ft',
    'feet': 'ft',
    'yd': 'yd',
    'yard': 'yd',
    'yards': 'yd',
    'mi': 'mi',
    'mile': 'mi',
    'miles': 'mi',
    'mg': 'mg',
    'milligram': 'mg',
    'milligrams': 'mg',
    'g': 'g',
    'gram': 'g',
    'grams': 'g',
    'kg': 'kg',
    'kilogram': 'kg',
    'kilograms': 'kg',
    'kgs': 'kg',
    't': 't',
    'ton': 't',
    'tons': 't',
    'tonne': 't',
    'tonnes': 't',
    'oz': 'oz',
    'ounce': 'oz',
    'ounces': 'oz',
    'lb': 'lb',
    'lbs': 'lb',
    'pound': 'lb',
    'pounds': 'lb',
    'c': 'c',
    '°c': 'c',
    'degc': 'c',
    'celsius': 'c',
    'centigrade': 'c',
    'f': 'f',
    '°f': 'f',
    'degf': 'f',
    'fahrenheit': 'f',
    'k': 'k',
    'kelvin': 'k',
    'b': 'b',
    'byte': 'b',
    'bytes': 'b',
    'kb': 'kb',
    'kilobyte': 'kb',
    'kilobytes': 'kb',
    'mb': 'mb',
    'megabyte': 'mb',
    'megabytes': 'mb',
    'gb': 'gb',
    'gigabyte': 'gb',
    'gigabytes': 'gb',
    'tb': 'tb',
    'terabyte': 'tb',
    'terabytes': 'tb',
    'm/s': 'm/s',
    'mps': 'm/s',
    'km/h': 'km/h',
    'kmh': 'km/h',
    'kph': 'km/h',
    'km/hr': 'km/h',
    'mph': 'mph',
    'mi/h': 'mph',
    'kn': 'kn',
    'knot': 'kn',
    'knots': 'kn',
    'ml': 'ml',
    'milliliter': 'ml',
    'milliliters': 'ml',
    'millilitre': 'ml',
    'millilitres': 'ml',
    'l': 'l',
    'liter': 'l',
    'liters': 'l',
    'litre': 'l',
    'litres': 'l',
    'gal': 'gal',
    'gallon': 'gal',
    'gallons': 'gal',
    'cup': 'cup',
    'cups': 'cup',
    'floz': 'floz',
    'fl oz': 'floz',
    'sqm': 'sqm',
    'm2': 'sqm',
    'm²': 'sqm',
    'sq m': 'sqm',
    'sqkm': 'sqkm',
    'km2': 'sqkm',
    'km²': 'sqkm',
    'sq km': 'sqkm',
    'sqft': 'sqft',
    'ft2': 'sqft',
    'ft²': 'sqft',
    'sq ft': 'sqft',
    'acre': 'acre',
    'acres': 'acre',
    'ha': 'ha',
    'hectare': 'ha',
    'hectares': 'ha',
    'ms': 'ms',
    'msec': 'ms',
    'millisecond': 'ms',
    'milliseconds': 'ms',
    's': 's',
    'sec': 's',
    'secs': 's',
    'second': 's',
    'seconds': 's',
    'min': 'min',
    'mins': 'min',
    'minute': 'min',
    'minutes': 'min',
    'h': 'h',
    'hr': 'h',
    'hrs': 'h',
    'hour': 'h',
    'hours': 'h',
    'd': 'd',
    'day': 'd',
    'days': 'd',
    'wk': 'wk',
    'wks': 'wk',
    'week': 'wk',
    'weeks': 'wk',
  };

  static final Map<String, _UnitDef> _byCanonical = {
    for (final d in _defs) d.canonical: d,
  };

  static _UnitDef? _resolve(String rawToken) {
    final normalized = rawToken.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final canonical = _aliases[normalized];
    if (canonical == null) return null;
    return _byCanonical[canonical];
  }

  /// Parses queries like `"5 km to mi"`, `"72°f to c"`, `"2 gb in mb"`, or `"10 kg"`.
  static UnitConversionResult? tryConvert(String rawQuery) {
    final q = rawQuery.trim();
    if (q.isEmpty) return null;

    final explicit = _explicitPattern.firstMatch(q);
    if (explicit != null) {
      final valueStr = explicit.group(1)!.replaceAll(',', '.');
      final value = double.tryParse(valueStr);
      final from = _resolve(explicit.group(2)!);
      final to = _resolve(explicit.group(3)!);
      if (value != null && from != null && to != null && from.category == to.category) {
        return _compute(value, from, to);
      }
      return null;
    }

    // Require an explicit number + recognized unit token (length >= 2 or temperature symbol)
    // so short queries like "1" or "5m" still convert sensibly without hijacking normal tool searches.
    final single = _singleUnitPattern.firstMatch(q);
    if (single != null) {
      final rawUnit = single.group(2)!;
      final valueStr = single.group(1)!.replaceAll(',', '.');
      final value = double.tryParse(valueStr);
      final from = _resolve(rawUnit);
      if (value == null || from == null) return null;
      final targetCanonical = _defaultTargets[from.canonical];
      if (targetCanonical == null) return null;
      final to = _byCanonical[targetCanonical];
      if (to == null) return null;
      return _compute(value, from, to);
    }

    return null;
  }

  static UnitConversionResult _compute(double input, _UnitDef from, _UnitDef to) {
    double out;
    if (from.category == _UnitCategory.temperature) {
      double celsius;
      switch (from.canonical) {
        case 'c':
          celsius = input;
          break;
        case 'f':
          celsius = (input - 32.0) * 5.0 / 9.0;
          break;
        default:
          celsius = input - 273.15;
          break;
      }
      switch (to.canonical) {
        case 'c':
          out = celsius;
          break;
        case 'f':
          out = (celsius * 9.0 / 5.0) + 32.0;
          break;
        default:
          out = celsius + 273.15;
          break;
      }
    } else {
      final base = input * from.factorToBase;
      out = base / to.factorToBase;
    }

    final String inText = '${_formatNumber(input)} ${from.display}';
    final String outText = '${_formatNumber(out)} ${to.display}';
    return UnitConversionResult(
      category: from.category.label,
      inputValue: input,
      fromLabel: from.display,
      outputValue: out,
      toLabel: to.display,
      expressionText: inText,
      formattedResult: outText,
    );
  }

  static String _formatNumber(double value) {
    if (value.isNaN || value.isInfinite) return '—';
    final double abs = value.abs();
    if (abs == 0.0) return '0';
    if (abs >= 1e9 || (abs > 0 && abs < 1e-4)) {
      return value.toStringAsExponential(3).replaceAll(RegExp(r'\.?0+e'), 'e');
    }
    final int decimals = abs >= 100
        ? 2
        : (abs >= 1 ? 3 : 4);
    final double factor = math.pow(10, decimals).toDouble();
    final double rounded = (value * factor).roundToDouble() / factor;
    var text = rounded.toStringAsFixed(decimals);
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    if (text == '-0') return '0';
    return text;
  }
}
