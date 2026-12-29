import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widget_service.dart';

/// Shared singleton service for live currency exchange rates & offline cache.
/// Uses the same SharedPreferences keys as [CurrencyScreen] so Home pull-to-refresh
/// and Currency Converter always stay synchronized.
class CurrencyRateService extends ChangeNotifier {
  static final CurrencyRateService _instance = CurrencyRateService._internal();
  factory CurrencyRateService() => _instance;
  CurrencyRateService._internal();

  static const String _prefRatesKey = 'tooler_cached_fx_rates';
  static const String _prefTimeKey = 'tooler_cached_fx_time';
  static const String _prefIsoKey = 'tooler_cached_fx_iso';
  static const String _prefFromCurrencyKey = 'tooler_fx_last_from_currency';
  static const String _prefToCurrencyKey = 'tooler_fx_last_to_currency';

  static const Map<String, double> defaultRates = {
    'USD': 1.0,
    'INR': 84.38,
    'EUR': 0.95,
    'GBP': 0.79,
    'JPY': 154.60,
    'AED': 3.67,
    'SAR': 3.75,
    'CAD': 1.40,
    'AUD': 1.54,
    'CHF': 0.88,
    'SGD': 1.34,
    'CNY': 7.24,
    'NZD': 1.70,
    'KWD': 0.31,
    'QAR': 3.64,
    'OMR': 0.38,
    'BHD': 0.38,
    'KRW': 1395.0,
    'BRL': 5.75,
    'TRY': 34.40,
    'RUB': 98.20,
    'ZAR': 18.10,
    'THB': 34.80,
    'MYR': 4.46,
    'IDR': 15850.0,
    'PKR': 278.20,
    'BDT': 119.50,
    'PHP': 58.70,
    'VND': 25380.0,
    'EGP': 49.30,
    'MXN': 20.40,
    'HKD': 7.78,
  };

  final Map<String, double> _rates = Map<String, double>.from(defaultRates);
  String _fromCurrency = 'USD';
  String _toCurrency = 'INR';
  bool _isFetching = false;
  bool _initialized = false;
  DateTime? _lastSyncTime;
  String _lastUpdatedText = 'Default rates';
  Future<bool>? _inFlightFetch;

  @visibleForTesting
  Future<Map<String, double>?> Function()? customFetcherForTest;

  Map<String, double> get rates => Map.unmodifiable(_rates);
  String get fromCurrency => _fromCurrency;
  String get toCurrency => _toCurrency;
  double get selectedRate => rateFor(_fromCurrency, _toCurrency);
  bool get isFetching => _isFetching;
  DateTime? get lastSyncTime => _lastSyncTime;
  String get lastUpdatedText => _lastUpdatedText;

  double rateFor(String fromCode, String toCode) {
    final fromRate = _rates[fromCode] ?? 1.0;
    final toRate = _rates[toCode] ?? 1.0;
    if (fromRate <= 0) return toRate;
    return toRate / fromRate;
  }

  Future<void> setSelectedPair({
    required String fromCurrency,
    required String toCurrency,
  }) async {
    final from = fromCurrency.trim().toUpperCase();
    final to = toCurrency.trim().toUpperCase();
    if (from.isEmpty || to.isEmpty) return;
    final bool changed = _fromCurrency != from || _toCurrency != to;
    _fromCurrency = from;
    _toCurrency = to;
    if (changed) notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefFromCurrencyKey, from);
      await prefs.setString(_prefToCurrencyKey, to);
      unawaited(WidgetService().syncClockToNative());
    } catch (e) {
      debugPrint('Error saving selected currency pair: $e');
    }
  }

  String get lastUpdateLabel {
    if (_lastSyncTime == null) {
      return _lastUpdatedText;
    }
    final now = DateTime.now();
    final isToday = _lastSyncTime!.year == now.year &&
        _lastSyncTime!.month == now.month &&
        _lastSyncTime!.day == now.day;
    if (isToday) {
      return DateFormat('hh:mm a').format(_lastSyncTime!);
    }
    return DateFormat('dd MMM yyyy').format(_lastSyncTime!);
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await loadCachedRates();
  }

  Future<void> loadCachedRates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      bool changed = false;

      final savedFrom =
          (prefs.getString(_prefFromCurrencyKey) ?? '').trim().toUpperCase();
      final savedTo =
          (prefs.getString(_prefToCurrencyKey) ?? '').trim().toUpperCase();
      if (savedFrom.isNotEmpty && _fromCurrency != savedFrom) {
        _fromCurrency = savedFrom;
        changed = true;
      }
      if (savedTo.isNotEmpty && _toCurrency != savedTo) {
        _toCurrency = savedTo;
        changed = true;
      }

      final cachedStr = prefs.getString(_prefRatesKey);
      final cachedTime = prefs.getString(_prefTimeKey);
      final cachedIso = prefs.getString(_prefIsoKey);

      if (cachedStr != null && cachedStr.isNotEmpty) {
        final decoded = jsonDecode(cachedStr);
        if (decoded is Map) {
          final map = <String, double>{};
          decoded.forEach((k, v) {
            if (v is num) map[k.toString()] = v.toDouble();
          });
          _rates.addAll(map);
          if (cachedIso != null) {
            _lastSyncTime = DateTime.tryParse(cachedIso);
          } else if (cachedTime != null) {
            try {
              _lastSyncTime =
                  DateFormat('dd MMM yyyy, hh:mm a').parse(cachedTime);
            } catch (_) {}
          }
          if (cachedTime != null && cachedTime.isNotEmpty) {
            _lastUpdatedText = cachedTime;
          }
          changed = true;
        }
      }

      if (changed) {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading cached rates: $e');
    }
  }

  Future<bool> refreshLiveRates({bool force = false}) {
    if (_inFlightFetch != null && !force) {
      return _inFlightFetch!;
    }
    final future = _performFetch();
    _inFlightFetch = future;
    future.whenComplete(() {
      if (identical(_inFlightFetch, future)) {
        _inFlightFetch = null;
      }
    });
    return future;
  }

  Future<bool> _performFetch() async {
    _isFetching = true;
    notifyListeners();

    try {
      Map<String, double>? newRates;
      if (customFetcherForTest != null) {
        newRates = await customFetcherForTest!();
      } else {
        final client = HttpClient();
        client.connectionTimeout = const Duration(seconds: 6);
        try {
          final request = await client
              .getUrl(Uri.parse('https://open.er-api.com/v6/latest/USD'));
          final response = await request.close();
          if (response.statusCode == 200) {
            final jsonString = await response.transform(utf8.decoder).join();
            final data = jsonDecode(jsonString);
            if (data is Map &&
                data['result'] == 'success' &&
                data['rates'] is Map) {
              final ratesMap = data['rates'] as Map;
              final parsed = <String, double>{};
              ratesMap.forEach((k, v) {
                if (v is num) parsed[k.toString()] = v.toDouble();
              });
              if (parsed.isNotEmpty) {
                newRates = parsed;
              }
            }
          }
        } finally {
          client.close(force: true);
        }
      }

      if (newRates != null && newRates.isNotEmpty) {
        final now = DateTime.now();
        final formattedTime = DateFormat('dd MMM yyyy, hh:mm a').format(now);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefRatesKey, jsonEncode(newRates));
        await prefs.setString(_prefTimeKey, formattedTime);
        await prefs.setString(_prefIsoKey, now.toIso8601String());

        _rates.addAll(newRates);
        _lastSyncTime = now;
        _lastUpdatedText = formattedTime;
        unawaited(WidgetService().syncClockToNative());
        return true;
      }
    } catch (e) {
      debugPrint('Failed to fetch live FX rates: $e');
    } finally {
      _isFetching = false;
      notifyListeners();
    }
    return false;
  }

  @visibleForTesting
  void resetForTest() {
    _initialized = false;
    _fromCurrency = 'USD';
    _toCurrency = 'INR';
    _isFetching = false;
    _inFlightFetch = null;
    customFetcherForTest = null;
    _rates
      ..clear()
      ..addAll(defaultRates);
    _lastSyncTime = null;
    _lastUpdatedText = 'Default rates';
    notifyListeners();
  }
}
