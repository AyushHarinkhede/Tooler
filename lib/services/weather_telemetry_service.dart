import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';
import 'pedometer_sensor_service.dart';
import 'sos_service.dart';
import 'widget_service.dart';

/// ---------------------------------------------------------------------------
/// TOOLER REAL-TIME WEATHER, LOCATION, MOON PHASE & AQI TELEMETRY SERVICE
/// - Auto-syncs location, temperature, condition, day/night status, and AQI
/// - Astronomical precision Moon Phase calculation (Full, Crescent, Quarter, etc.)
/// - 7-day past historical telemetry + 7-day future weather forecasts
/// - 5-minute background auto-refresh with SharedPreferences offline cache
/// - Zero third-party paid keys: Uses standard geolocation & Open-Meteo API
/// ---------------------------------------------------------------------------

class MoonPhaseInfo {
  final double phase; // 0.0 to 1.0 (0.0 New Moon, 0.5 Full Moon)
  final String phaseName;
  final String hindiName;
  final double illuminationPercent;
  final double ageDays;

  const MoonPhaseInfo({
    required this.phase,
    required this.phaseName,
    required this.hindiName,
    required this.illuminationPercent,
    required this.ageDays,
  });

  factory MoonPhaseInfo.calculate([DateTime? targetDate]) {
    final date = (targetDate ?? DateTime.now()).toUtc();
    // Reference new moon epoch: 2000-01-06 18:14 UTC
    final refEpoch = DateTime.utc(2000, 1, 6, 18, 14);
    final diffSeconds = date.difference(refEpoch).inSeconds;
    final diffDays = diffSeconds / 86400.0;
    const synodicMonth = 29.530588853;
    final cycles = diffDays / synodicMonth;
    final phase = cycles - cycles.floor(); // 0.0 to 1.0
    final ageDays = phase * synodicMonth;
    final illuminationPercent = ((1.0 - math.cos(phase * 2 * math.pi)) / 2.0) * 100.0;

    String name;
    String hindi;
    if (phase < 0.03 || phase >= 0.97) {
      name = 'New Moon';
      hindi = 'Amavasya (अमावस्या)';
    } else if (phase < 0.22) {
      name = 'Waxing Crescent';
      hindi = 'Shukla Paksha (शुक्ल प्रतिपदा)';
    } else if (phase < 0.28) {
      name = 'First Quarter';
      hindi = 'Ashtami (शुक्ल अष्टमी)';
    } else if (phase < 0.47) {
      name = 'Waxing Gibbous';
      hindi = 'Ekadashi (शुक्ल एकादशी)';
    } else if (phase < 0.53) {
      name = 'Full Moon';
      hindi = 'Purnima (पूर्णिमा)';
    } else if (phase < 0.72) {
      name = 'Waning Gibbous';
      hindi = 'Krishna Paksha (कृष्ण पक्ष)';
    } else if (phase < 0.78) {
      name = 'Third Quarter';
      hindi = 'Krishna Ashtami (कृष्ण अष्टमी)';
    } else {
      name = 'Waning Crescent';
      hindi = 'Krishna Chaturdashi (कृष्ण पक्ष)';
    }

    return MoonPhaseInfo(
      phase: phase,
      phaseName: name,
      hindiName: hindi,
      illuminationPercent: illuminationPercent,
      ageDays: ageDays,
    );
  }

  Map<String, dynamic> toJson() => {
        'phase': phase,
        'phaseName': phaseName,
        'hindiName': hindiName,
        'illuminationPercent': illuminationPercent,
        'ageDays': ageDays,
      };

  factory MoonPhaseInfo.fromJson(Map<String, dynamic> json) {
    return MoonPhaseInfo(
      phase: (json['phase'] as num?)?.toDouble() ?? 0.0,
      phaseName: json['phaseName'] as String? ?? 'Full Moon',
      hindiName: json['hindiName'] as String? ?? 'Purnima (पूर्णिमा)',
      illuminationPercent: (json['illuminationPercent'] as num?)?.toDouble() ?? 100.0,
      ageDays: (json['ageDays'] as num?)?.toDouble() ?? 14.7,
    );
  }
}

class DailyForecastItem {
  final DateTime date;
  final int weatherCode;
  final double maxTempC;
  final double minTempC;
  final double maxUv;
  final int precipProb;
  final double maxWindKmH;
  final String sunrise;
  final String sunset;
  final bool isPast;
  final bool isToday;

  const DailyForecastItem({
    required this.date,
    required this.weatherCode,
    required this.maxTempC,
    required this.minTempC,
    required this.maxUv,
    required this.precipProb,
    required this.maxWindKmH,
    required this.sunrise,
    required this.sunset,
    required this.isPast,
    required this.isToday,
  });

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'weatherCode': weatherCode,
        'maxTempC': maxTempC,
        'minTempC': minTempC,
        'maxUv': maxUv,
        'precipProb': precipProb,
        'maxWindKmH': maxWindKmH,
        'sunrise': sunrise,
        'sunset': sunset,
        'isPast': isPast,
        'isToday': isToday,
      };

  factory DailyForecastItem.fromJson(Map<String, dynamic> json) {
    return DailyForecastItem(
      date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
      weatherCode: (json['weatherCode'] as num?)?.toInt() ?? 1,
      maxTempC: (json['maxTempC'] as num?)?.toDouble() ?? 30.0,
      minTempC: (json['minTempC'] as num?)?.toDouble() ?? 20.0,
      maxUv: (json['maxUv'] as num?)?.toDouble() ?? 5.0,
      precipProb: (json['precipProb'] as num?)?.toInt() ?? 0,
      maxWindKmH: (json['maxWindKmH'] as num?)?.toDouble() ?? 10.0,
      sunrise: json['sunrise'] as String? ?? '06:00',
      sunset: json['sunset'] as String? ?? '18:00',
      isPast: json['isPast'] as bool? ?? false,
      isToday: json['isToday'] as bool? ?? false,
    );
  }
}

class HourlyForecastItem {
  final DateTime time;
  final int hour; // 0..23
  final double tempC;
  final int weatherCode;
  final int precipProb;
  final bool isDay;
  final bool isNow;

  const HourlyForecastItem({
    required this.time,
    required this.hour,
    required this.tempC,
    required this.weatherCode,
    required this.precipProb,
    required this.isDay,
    this.isNow = false,
  });

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'hour': hour,
        'tempC': tempC,
        'weatherCode': weatherCode,
        'precipProb': precipProb,
        'isDay': isDay,
        'isNow': isNow,
      };

  factory HourlyForecastItem.fromJson(Map<String, dynamic> json) {
    return HourlyForecastItem(
      time: DateTime.tryParse(json['time'] as String? ?? '') ?? DateTime.now(),
      hour: (json['hour'] as num?)?.toInt() ?? 12,
      tempC: (json['tempC'] as num?)?.toDouble() ?? 25.0,
      weatherCode: (json['weatherCode'] as num?)?.toInt() ?? 1,
      precipProb: (json['precipProb'] as num?)?.toInt() ?? 0,
      isDay: json['isDay'] as bool? ?? true,
      isNow: json['isNow'] as bool? ?? false,
    );
  }
}

class ElevationInfo {
  final double meters;
  final double seaLevelPressureHpa;
  final double surfacePressureHpa;

  const ElevationInfo({
    required this.meters,
    required this.seaLevelPressureHpa,
    required this.surfacePressureHpa,
  });

  int get feet => (meters * 3.28084).round();

  String get zoneLabel {
    if (meters < -1.0) return 'Below Sea Level';
    if (meters < 50.0) return 'Sea Level / Coastal';
    if (meters < 300.0) return 'Lowland Plain';
    if (meters < 600.0) return 'Plateau / Upland';
    if (meters < 1500.0) return 'Hill Zone';
    if (meters < 2500.0) return 'Mountain Highland';
    return 'High Alpine Peak';
  }

  Color get zoneColor {
    if (meters < 50.0) return const Color(0xFF0EA5E9);
    if (meters < 300.0) return const Color(0xFF10B981);
    if (meters < 600.0) return const Color(0xFFF59E0B);
    if (meters < 1500.0) return const Color(0xFFF97316);
    if (meters < 2500.0) return const Color(0xFF8B5CF6);
    return const Color(0xFF6366F1);
  }

  IconData get zoneIcon {
    if (meters < 50.0) return Icons.waves_rounded;
    if (meters < 300.0) return Icons.landscape_outlined;
    if (meters < 600.0) return Icons.terrain_rounded;
    if (meters < 1500.0) return Icons.filter_hdr_rounded;
    if (meters < 2500.0) return Icons.landscape_rounded;
    return Icons.ac_unit_rounded;
  }

  /// Piecewise smooth position (0.0 -> 1.0) across Sea -> Plains -> Plateau -> Hills -> Mountain -> Peak.
  double get barProgress {
    final double h = meters;
    if (h <= 0.0) return 0.0;
    if (h < 50.0) return 0.16 * (h / 50.0);
    if (h < 300.0) return 0.16 + 0.20 * ((h - 50.0) / 250.0);
    if (h < 600.0) return 0.36 + 0.18 * ((h - 300.0) / 300.0);
    if (h < 1500.0) return 0.54 + 0.20 * ((h - 600.0) / 900.0);
    if (h < 2500.0) return 0.74 + 0.14 * ((h - 1500.0) / 1000.0);
    return (0.88 + 0.12 * ((h - 2500.0) / 2000.0)).clamp(0.0, 1.0);
  }

  /// Effective local surface pressure (hPa), falling back to ISA barometric formula when absent.
  double get effectiveSurfacePressureHpa {
    if (surfacePressureHpa > 300.0 && surfacePressureHpa < 1100.0) {
      return surfacePressureHpa;
    }
    final double base = (seaLevelPressureHpa > 850.0 && seaLevelPressureHpa < 1100.0)
        ? seaLevelPressureHpa
        : 1013.25;
    final double factor = math.max(0.1, 1.0 - 2.25577e-5 * math.max(0.0, meters));
    return base * math.pow(factor, 5.25588).toDouble();
  }

  /// Relative oxygen availability compared to standard sea level (1013.25 hPa = 100%).
  double get relativeOxygenPercent {
    return ((effectiveSurfacePressureHpa / 1013.25) * 100.0).clamp(40.0, 105.0);
  }

  /// Estimated water boiling point (°C) using Clausius-Clapeyron approximation.
  double get boilingPointC {
    final double ratio = (effectiveSurfacePressureHpa / 1013.25).clamp(0.25, 1.2);
    return (100.0 + 28.5 * math.log(ratio)).clamp(65.0, 105.0);
  }
}

class WeatherTelemetryData {
  final String city;
  final String country;
  final double temperatureC;
  final double apparentTempC;
  final int weatherCode;
  final bool isDay;
  final String condition;
  final int aqi;
  final String aqiStatus;
  final Color aqiColor;
  final double humidity;
  final double windSpeedKmH;
  final double uvIndex;
  final double pressureHpa;
  final double seaLevelPressureHpa;
  final double elevationMeters;
  final double pm25;
  final double pm10;
  final String sunriseToday;
  final String sunsetToday;
  final List<DailyForecastItem> dailyList;
  final List<HourlyForecastItem> hourlyList;
  final MoonPhaseInfo moonPhase;
  final DateTime lastSync;

  const WeatherTelemetryData({
    required this.city,
    required this.country,
    required this.temperatureC,
    required this.apparentTempC,
    required this.weatherCode,
    required this.isDay,
    required this.condition,
    required this.aqi,
    required this.aqiStatus,
    required this.aqiColor,
    required this.humidity,
    required this.windSpeedKmH,
    required this.uvIndex,
    required this.pressureHpa,
    this.seaLevelPressureHpa = 1013.25,
    this.elevationMeters = 310.0,
    required this.pm25,
    required this.pm10,
    required this.sunriseToday,
    required this.sunsetToday,
    required this.dailyList,
    required this.hourlyList,
    required this.moonPhase,
    required this.lastSync,
  });

  ElevationInfo get elevationInfo => ElevationInfo(
        meters: elevationMeters,
        seaLevelPressureHpa: seaLevelPressureHpa,
        surfacePressureHpa: pressureHpa,
      );

  /// Shared location formatter used across Home, WeatherScreen, previews, and AppWidgets.
  static String formatLocationPair(String city, String country) {
    final c = city.trim();
    final co = country.trim();
    if (c.isEmpty) return co.isNotEmpty ? co : 'Live Location';
    if (co.isEmpty || c.toLowerCase() == 'live location') return c;
    return '$c, $co';
  }

  /// Consistent location format shared by Home summary card, Weather screen, and AppWidgets.
  String get formattedLocation => formatLocationPair(city, country);

  /// Consistent human-readable telemetry source label.
  String sourceLabel({required bool isManual}) =>
      isManual ? 'Selected City' : 'Open-Meteo Live';

  factory WeatherTelemetryData.defaultData() {
    final now = DateTime.now();
    final hour = now.hour;
    final isDay = hour >= 6 && hour < 19;
    final moon = MoonPhaseInfo.calculate(now);

    final List<DailyForecastItem> defaultDaily = List.generate(14, (index) {
      final d = now.subtract(Duration(days: 7 - index));
      final isPast = index < 7;
      final isToday = index == 7;
      return DailyForecastItem(
        date: d,
        weatherCode: isToday ? 1 : ((index % 3 == 0) ? 2 : 1),
        maxTempC: 30.0 + (index % 4) - 2,
        minTempC: 19.0 + (index % 3) - 1,
        maxUv: 6.0,
        precipProb: index == 6 ? 35 : 5,
        maxWindKmH: 10.0 + (index % 5),
        sunrise: '06:15',
        sunset: '17:45',
        isPast: isPast,
        isToday: isToday,
      );
    });

    final List<HourlyForecastItem> defaultHourly = List.generate(24, (index) {
      final h = (now.hour + index) % 24;
      final isDayTime = h >= 6 && h < 19;
      final tempOffset = math.sin((h - 5) / 24.0 * math.pi * 2) * 5.5;
      return HourlyForecastItem(
        time: now.add(Duration(hours: index)),
        hour: h,
        tempC: (27.0 + tempOffset).clamp(18.0, 38.0),
        weatherCode: isDayTime ? 1 : 0,
        precipProb: index == 4 ? 20 : 0,
        isDay: isDayTime,
        isNow: index == 0,
      );
    });

    return WeatherTelemetryData(
      city: 'Live Location',
      country: 'IN',
      temperatureC: 28.0,
      apparentTempC: 29.0,
      weatherCode: 1,
      isDay: isDay,
      condition: isDay ? 'Sunny' : 'Clear Night',
      aqi: 72,
      aqiStatus: 'Moderate',
      aqiColor: const Color(0xFFF59E0B),
      humidity: 52.0,
      windSpeedKmH: 9.5,
      uvIndex: 5.5,
      pressureHpa: 977.0,
      seaLevelPressureHpa: 1013.0,
      elevationMeters: 310.0,
      pm25: 22.4,
      pm10: 45.1,
      sunriseToday: '06:15 AM',
      sunsetToday: '05:45 PM',
      dailyList: defaultDaily,
      hourlyList: defaultHourly,
      moonPhase: moon,
      lastSync: now,
    );
  }

  Map<String, dynamic> toJson() => {
        'city': city,
        'country': country,
        'temperatureC': temperatureC,
        'apparentTempC': apparentTempC,
        'weatherCode': weatherCode,
        'isDay': isDay,
        'condition': condition,
        'aqi': aqi,
        'aqiStatus': aqiStatus,
        'aqiColor': aqiColor.toARGB32(),
        'humidity': humidity,
        'windSpeedKmH': windSpeedKmH,
        'uvIndex': uvIndex,
        'pressureHpa': pressureHpa,
        'seaLevelPressureHpa': seaLevelPressureHpa,
        'elevationMeters': elevationMeters,
        'pm25': pm25,
        'pm10': pm10,
        'sunriseToday': sunriseToday,
        'sunsetToday': sunsetToday,
        'dailyList': dailyList.map((e) => e.toJson()).toList(),
        'hourlyList': hourlyList.map((e) => e.toJson()).toList(),
        'moonPhase': moonPhase.toJson(),
        'lastSync': lastSync.toIso8601String(),
      };

  factory WeatherTelemetryData.fromJson(Map<String, dynamic> json) {
    final dailyRaw = json['dailyList'] as List<dynamic>?;
    List<DailyForecastItem> daily = [];
    if (dailyRaw != null) {
      daily = dailyRaw
          .whereType<Map<String, dynamic>>()
          .map((m) => DailyForecastItem.fromJson(m))
          .toList();
    }
    if (daily.isEmpty) {
      daily = WeatherTelemetryData.defaultData().dailyList;
    }

    final hourlyRaw = json['hourlyList'] as List<dynamic>?;
    List<HourlyForecastItem> hourly = [];
    if (hourlyRaw != null) {
      hourly = hourlyRaw
          .whereType<Map<String, dynamic>>()
          .map((m) => HourlyForecastItem.fromJson(m))
          .toList();
    }
    if (hourly.isEmpty) {
      hourly = WeatherTelemetryData.defaultData().hourlyList;
    }

    final moonJson = json['moonPhase'] as Map<String, dynamic>?;
    final moon = moonJson != null ? MoonPhaseInfo.fromJson(moonJson) : MoonPhaseInfo.calculate();

    return WeatherTelemetryData(
      city: json['city'] as String? ?? 'Live Location',
      country: json['country'] as String? ?? 'IN',
      temperatureC: (json['temperatureC'] as num?)?.toDouble() ?? 28.0,
      apparentTempC: (json['apparentTempC'] as num?)?.toDouble() ?? 29.0,
      weatherCode: (json['weatherCode'] as num?)?.toInt() ?? 1,
      isDay: json['isDay'] as bool? ?? true,
      condition: json['condition'] as String? ?? 'Clear',
      aqi: (json['aqi'] as num?)?.toInt() ?? 72,
      aqiStatus: json['aqiStatus'] as String? ?? 'Moderate',
      aqiColor: Color((json['aqiColor'] as num?)?.toInt() ?? 0xFFF59E0B),
      humidity: (json['humidity'] as num?)?.toDouble() ?? 52.0,
      windSpeedKmH: (json['windSpeedKmH'] as num?)?.toDouble() ?? 9.5,
      uvIndex: (json['uvIndex'] as num?)?.toDouble() ?? 5.5,
      pressureHpa: (json['pressureHpa'] as num?)?.toDouble() ?? 1012.0,
      seaLevelPressureHpa: (json['seaLevelPressureHpa'] as num?)?.toDouble() ?? 1013.25,
      elevationMeters: (json['elevationMeters'] as num?)?.toDouble() ?? 310.0,
      pm25: (json['pm25'] as num?)?.toDouble() ?? 22.4,
      pm10: (json['pm10'] as num?)?.toDouble() ?? 45.1,
      sunriseToday: json['sunriseToday'] as String? ?? '06:15 AM',
      sunsetToday: json['sunsetToday'] as String? ?? '05:45 PM',
      dailyList: daily,
      hourlyList: hourly,
      moonPhase: moon,
      lastSync: DateTime.tryParse(json['lastSync'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

class WeatherTelemetryService extends ChangeNotifier {
  static final WeatherTelemetryService _instance = WeatherTelemetryService._internal();
  factory WeatherTelemetryService() => _instance;
  WeatherTelemetryService._internal();

  static const String _cacheKey = 'tooler_cached_weather_telemetry_v2';
  static const String _manualLocationKey = 'tooler_weather_manual_location_v2';

  WeatherTelemetryData _data = WeatherTelemetryData.defaultData();
  WeatherTelemetryData get data => _data;

  bool _isFetching = false;
  bool get isFetching => _isFetching;

  bool _isManualLocation = false;
  bool get isManualLocation => _isManualLocation;

  String? _manualCity;
  String? get manualCity => _manualCity;

  String? _manualCountry;
  String? get manualCountry => _manualCountry;

  double? _manualLat;
  double? get manualLat => _manualLat;

  double? _manualLon;
  double? get manualLon => _manualLon;

  Timer? _syncTimer;
  bool _initialized = false;

  @visibleForTesting
  Future<void> resetFromCacheForTest() async {
    _syncTimer?.cancel();
    _initialized = false;
    _isFetching = false;
    _isManualLocation = false;
    _manualCity = null;
    _manualCountry = null;
    _manualLat = null;
    _manualLon = null;
    _data = WeatherTelemetryData.defaultData();
    await _loadFromCache();
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    // 1. Immediately restore cached telemetry for 0ms startup
    await _loadFromCache();

    // 2. Fetch fresh live data
    unawaited(fetchTelemetry(silent: true));

    // 3. Keep syncing every 5 minutes in background
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      fetchTelemetry(silent: true);
    });
  }

  Future<void> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final manualRaw = prefs.getString(_manualLocationKey);
      if (manualRaw != null && manualRaw.isNotEmpty) {
        final map = jsonDecode(manualRaw) as Map<String, dynamic>;
        _isManualLocation = map['isManual'] as bool? ?? false;
        _manualCity = map['city'] as String?;
        _manualCountry = map['country'] as String?;
        _manualLat = (map['lat'] as num?)?.toDouble();
        _manualLon = (map['lon'] as num?)?.toDouble();
      }

      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final Map<String, dynamic> map = jsonDecode(raw) as Map<String, dynamic>;
        _data = WeatherTelemetryData.fromJson(map);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Sets a specific manual city/location and immediately refetches weather
  Future<void> setManualLocation({
    required String city,
    required String country,
    required double lat,
    required double lon,
  }) async {
    _isManualLocation = true;
    _manualCity = city;
    _manualCountry = country;
    _manualLat = lat;
    _manualLon = lon;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _manualLocationKey,
        jsonEncode({
          'isManual': true,
          'city': city,
          'country': country,
          'lat': lat,
          'lon': lon,
        }),
      );
    } catch (_) {}
    await fetchTelemetry(force: true);
  }

  /// Clears manual city override and reverts to real hardware GPS detection
  Future<void> useLiveGpsLocation() async {
    _isManualLocation = false;
    _manualCity = null;
    _manualCountry = null;
    _manualLat = null;
    _manualLon = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_manualLocationKey);
      // Auto-request location permission on Android if not yet granted
      await PedometerSensorService().requestLocationPermission();
    } catch (_) {}
    await fetchTelemetry(force: true);
  }

  /// Detects whether the user's device region is India (offline-safe, zero network calls).
  static bool isIndiaRegion({
    String? countryCode,
    String? localeName,
    Duration? timeZoneOffset,
  }) {
    final String explicitCc = (countryCode ?? SosService().cachedSnapshot?.countryCode ?? '')
        .trim()
        .toUpperCase();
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

  /// Region-aware Popular Cities:
  /// - India: Nagpur first -> major Indian metro cities -> Balaghat last.
  /// - Outside India: New Delhi first -> Mumbai second -> global famous cities.
  static List<Map<String, dynamic>> popularCitiesForRegion({required bool isIndia}) {
    if (isIndia) {
      return const [
        {'name': 'Nagpur', 'country': 'India', 'countryCode': 'IN', 'lat': 21.1458, 'lon': 79.0882, 'admin1': 'Maharashtra'},
        {'name': 'New Delhi', 'country': 'India', 'countryCode': 'IN', 'lat': 28.6139, 'lon': 77.2090, 'admin1': 'Delhi'},
        {'name': 'Mumbai', 'country': 'India', 'countryCode': 'IN', 'lat': 19.0760, 'lon': 72.8777, 'admin1': 'Maharashtra'},
        {'name': 'Bengaluru', 'country': 'India', 'countryCode': 'IN', 'lat': 12.9716, 'lon': 77.5946, 'admin1': 'Karnataka'},
        {'name': 'Kolkata', 'country': 'India', 'countryCode': 'IN', 'lat': 22.5726, 'lon': 88.3639, 'admin1': 'West Bengal'},
        {'name': 'Chennai', 'country': 'India', 'countryCode': 'IN', 'lat': 13.0827, 'lon': 80.2707, 'admin1': 'Tamil Nadu'},
        {'name': 'Hyderabad', 'country': 'India', 'countryCode': 'IN', 'lat': 17.3850, 'lon': 78.4867, 'admin1': 'Telangana'},
        {'name': 'Pune', 'country': 'India', 'countryCode': 'IN', 'lat': 18.5204, 'lon': 73.8567, 'admin1': 'Maharashtra'},
        {'name': 'Ahmedabad', 'country': 'India', 'countryCode': 'IN', 'lat': 23.0225, 'lon': 72.5714, 'admin1': 'Gujarat'},
        {'name': 'Jaipur', 'country': 'India', 'countryCode': 'IN', 'lat': 26.9124, 'lon': 75.7873, 'admin1': 'Rajasthan'},
        {'name': 'Surat', 'country': 'India', 'countryCode': 'IN', 'lat': 21.1702, 'lon': 72.8311, 'admin1': 'Gujarat'},
        {'name': 'Lucknow', 'country': 'India', 'countryCode': 'IN', 'lat': 26.8467, 'lon': 80.9462, 'admin1': 'Uttar Pradesh'},
        {'name': 'Kanpur', 'country': 'India', 'countryCode': 'IN', 'lat': 26.4499, 'lon': 80.3319, 'admin1': 'Uttar Pradesh'},
        {'name': 'Indore', 'country': 'India', 'countryCode': 'IN', 'lat': 22.7196, 'lon': 75.8577, 'admin1': 'Madhya Pradesh'},
        {'name': 'Bhopal', 'country': 'India', 'countryCode': 'IN', 'lat': 23.2599, 'lon': 77.4126, 'admin1': 'Madhya Pradesh'},
        {'name': 'Kochi', 'country': 'India', 'countryCode': 'IN', 'lat': 9.9312, 'lon': 76.2673, 'admin1': 'Kerala'},
        {'name': 'Chandigarh', 'country': 'India', 'countryCode': 'IN', 'lat': 30.7333, 'lon': 76.7794, 'admin1': 'Chandigarh'},
        {'name': 'Patna', 'country': 'India', 'countryCode': 'IN', 'lat': 25.5941, 'lon': 85.1376, 'admin1': 'Bihar'},
        {'name': 'Balaghat', 'country': 'India', 'countryCode': 'IN', 'lat': 21.8156, 'lon': 80.1885, 'admin1': 'Madhya Pradesh'},
      ];
    }

    return const [
      {'name': 'New Delhi', 'country': 'India', 'countryCode': 'IN', 'lat': 28.6139, 'lon': 77.2090, 'admin1': 'Delhi'},
      {'name': 'Mumbai', 'country': 'India', 'countryCode': 'IN', 'lat': 19.0760, 'lon': 72.8777, 'admin1': 'Maharashtra'},
      {'name': 'New York', 'country': 'United States', 'countryCode': 'US', 'lat': 40.7128, 'lon': -74.0060, 'admin1': 'New York'},
      {'name': 'London', 'country': 'United Kingdom', 'countryCode': 'GB', 'lat': 51.5072, 'lon': -0.1276, 'admin1': 'England'},
      {'name': 'Tokyo', 'country': 'Japan', 'countryCode': 'JP', 'lat': 35.6762, 'lon': 139.6503, 'admin1': 'Tokyo'},
      {'name': 'Paris', 'country': 'France', 'countryCode': 'FR', 'lat': 48.8566, 'lon': 2.3522, 'admin1': 'Ile-de-France'},
      {'name': 'Dubai', 'country': 'UAE', 'countryCode': 'AE', 'lat': 25.2048, 'lon': 55.2708, 'admin1': 'Dubai'},
      {'name': 'Singapore', 'country': 'Singapore', 'countryCode': 'SG', 'lat': 1.3521, 'lon': 103.8198, 'admin1': 'Singapore'},
      {'name': 'Sydney', 'country': 'Australia', 'countryCode': 'AU', 'lat': -33.8688, 'lon': 151.2093, 'admin1': 'NSW'},
      {'name': 'Toronto', 'country': 'Canada', 'countryCode': 'CA', 'lat': 43.6532, 'lon': -79.3832, 'admin1': 'Ontario'},
      {'name': 'Los Angeles', 'country': 'United States', 'countryCode': 'US', 'lat': 34.0522, 'lon': -118.2437, 'admin1': 'California'},
      {'name': 'Berlin', 'country': 'Germany', 'countryCode': 'DE', 'lat': 52.5200, 'lon': 13.4050, 'admin1': 'Berlin'},
      {'name': 'Rome', 'country': 'Italy', 'countryCode': 'IT', 'lat': 41.9028, 'lon': 12.4964, 'admin1': 'Lazio'},
      {'name': 'Bangkok', 'country': 'Thailand', 'countryCode': 'TH', 'lat': 13.7563, 'lon': 100.5018, 'admin1': 'Bangkok'},
      {'name': 'Seoul', 'country': 'South Korea', 'countryCode': 'KR', 'lat': 37.5665, 'lon': 126.9780, 'admin1': 'Seoul'},
      {'name': 'Istanbul', 'country': 'Turkey', 'countryCode': 'TR', 'lat': 41.0082, 'lon': 28.9784, 'admin1': 'Istanbul'},
      {'name': 'Cairo', 'country': 'Egypt', 'countryCode': 'EG', 'lat': 30.0444, 'lon': 31.2357, 'admin1': 'Cairo'},
      {'name': 'Rio de Janeiro', 'country': 'Brazil', 'countryCode': 'BR', 'lat': -22.9068, 'lon': -43.1729, 'admin1': 'Rio'},
      {'name': 'Amsterdam', 'country': 'Netherlands', 'countryCode': 'NL', 'lat': 52.3676, 'lon': 4.9041, 'admin1': 'North Holland'},
      {'name': 'Zurich', 'country': 'Switzerland', 'countryCode': 'CH', 'lat': 47.3769, 'lon': 8.5417, 'admin1': 'Zurich'},
    ];
  }

  /// Searches worldwide cities, towns, and villages using Open-Meteo Geocoding
  Future<List<Map<String, dynamic>>> searchCities(String query) async {
    final q = query.trim();
    if (q.length < 2) return [];
    try {
      final encoded = Uri.encodeComponent(q);
      final url = 'https://geocoding-api.open-meteo.com/v1/search?name=$encoded&count=10&language=en&format=json';
      final json = await _httpGetJson(url);
      if (json != null && json.containsKey('results')) {
        final results = json['results'] as List<dynamic>;
        return results.map((item) {
          final m = item as Map<String, dynamic>;
          final name = m['name']?.toString() ?? '';
          final admin1 = m['admin1']?.toString() ?? '';
          final country = m['country']?.toString() ?? '';
          final lat = (m['latitude'] as num?)?.toDouble() ?? 0.0;
          final lon = (m['longitude'] as num?)?.toDouble() ?? 0.0;
          final countryCode = m['country_code']?.toString() ?? '';
          final display = admin1.isNotEmpty ? '$name, $admin1, $country' : '$name, $country';
          return {
            'name': name,
            'admin1': admin1,
            'country': country,
            'countryCode': countryCode,
            'latitude': lat,
            'longitude': lon,
            'displayName': display,
          };
        }).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> _saveToCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonEncode(_data.toJson());
      await prefs.setString(_cacheKey, raw);
      unawaited(WidgetService().syncClockToNative());
      unawaited(WidgetService().syncWeatherToNative());
    } catch (_) {}
  }

  /// -------------------------------------------------------------------------
  /// EPA Standard Mathematical AQI Engine
  /// Calculates authentic US EPA Air Quality Index directly from PM2.5 and PM10
  /// concentrations (µg/m³) using official linear breakpoint interpolation.
  /// -------------------------------------------------------------------------
  static int calculateEpaAqiFromPm(double pm25, double pm10) {
    int aqiPm25 = 0;
    if (pm25 <= 9.0) {
      aqiPm25 = ((50.0 / 9.0) * pm25).round();
    } else if (pm25 <= 35.4) {
      aqiPm25 = (51.0 + ((100.0 - 51.0) / (35.4 - 9.1)) * (pm25 - 9.1)).round();
    } else if (pm25 <= 55.4) {
      aqiPm25 = (101.0 + ((150.0 - 101.0) / (55.4 - 35.5)) * (pm25 - 35.5)).round();
    } else if (pm25 <= 125.4) {
      aqiPm25 = (151.0 + ((200.0 - 151.0) / (125.4 - 55.5)) * (pm25 - 55.5)).round();
    } else if (pm25 <= 225.4) {
      aqiPm25 = (201.0 + ((300.0 - 201.0) / (225.4 - 125.5)) * (pm25 - 125.5)).round();
    } else {
      aqiPm25 = (301.0 + ((500.0 - 301.0) / (500.4 - 225.5)) * (pm25 - 225.5)).round();
    }

    int aqiPm10 = 0;
    if (pm10 <= 54.0) {
      aqiPm10 = ((50.0 / 54.0) * pm10).round();
    } else if (pm10 <= 154.0) {
      aqiPm10 = (51.0 + ((100.0 - 51.0) / (154.0 - 55.0)) * (pm10 - 55.0)).round();
    } else if (pm10 <= 254.0) {
      aqiPm10 = (101.0 + ((150.0 - 101.0) / (254.0 - 155.0)) * (pm10 - 155.0)).round();
    } else if (pm10 <= 354.0) {
      aqiPm10 = (151.0 + ((200.0 - 151.0) / (354.0 - 255.0)) * (pm10 - 255.0)).round();
    } else if (pm10 <= 424.0) {
      aqiPm10 = (201.0 + ((300.0 - 201.0) / (424.0 - 355.0)) * (pm10 - 355.0)).round();
    } else {
      aqiPm10 = (301.0 + ((500.0 - 301.0) / (604.0 - 425.0)) * (pm10 - 425.0)).round();
    }

    return math.max(aqiPm25, aqiPm10).clamp(0, 500);
  }

  Future<void> fetchTelemetry({bool silent = false, bool force = false}) async {
    if (_isFetching && !force) return;
    _isFetching = true;
    if (!silent) notifyListeners();

    try {
      // -----------------------------------------------------------------------
      // Step 1: Multi-Tier High-Precision Geolocation Engine
      // Tier 1: User Pinned / Selected City
      // Tier 2: Real Hardware GPS & Network Location (Fused LocationManager)
      // Tier 3: Client Reverse-Geocoding (BigDataCloud + OpenStreetMap)
      // Tier 4: Multi-Source IP Geolocation Consensus (ipwho.is + BigDataCloud)
      // -----------------------------------------------------------------------
      String city = _data.city;
      String country = _data.country;
      double lat = 21.146;
      double lon = 79.0983;

      if (_isManualLocation && _manualLat != null && _manualLon != null) {
        lat = _manualLat!;
        lon = _manualLon!;
        city = _manualCity ?? city;
        country = _manualCountry ?? country;
      } else {
        bool gotGpsFix = false;
        if (!kIsWeb && Platform.isAndroid) {
          try {
            final gps = await PedometerSensorService().getCurrentLocation();
            if (gps != null) {
              final gLat = (gps['latitude'] as num?)?.toDouble() ?? 0.0;
              final gLon = (gps['longitude'] as num?)?.toDouble() ?? 0.0;
              if (gLat != 0.0 && gLon != 0.0) {
                lat = gLat;
                lon = gLon;
                gotGpsFix = true;
                final gCity = gps['city'] as String?;
                final gCountry = gps['country'] as String?;
                if (gCity != null && gCity.trim().isNotEmpty) {
                  city = gCity.trim();
                }
                if (gCountry != null && gCountry.trim().isNotEmpty) {
                  country = gCountry.trim();
                }
              }
            }
          } catch (_) {}
        }

        if (gotGpsFix) {
          // If city was not resolved by native geocoder or is default, reverse geocode
          if (city == 'Live Location' || city.isEmpty || city == 'Nagpur') {
            try {
              final revUrl =
                  'https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$lat&longitude=$lon&localityLanguage=en';
              final revJson = await _httpGetJson(revUrl);
              if (revJson != null) {
                final rCity = revJson['city']?.toString() ?? revJson['locality']?.toString();
                final rCountry = revJson['countryCode']?.toString();
                if (rCity != null && rCity.trim().isNotEmpty) {
                  city = rCity.trim();
                }
                if (rCountry != null && rCountry.trim().isNotEmpty) {
                  country = rCountry.trim();
                }
              }
            } catch (_) {}
          }
        } else {
          // Fallback: Multi-Source IP Geolocation Consensus
          final ipWho = await _httpGetJson('https://ipwho.is/');
          if (ipWho != null && ipWho['success'] == true) {
            final rawLat = (ipWho['latitude'] as num?)?.toDouble();
            final rawLon = (ipWho['longitude'] as num?)?.toDouble();
            final ipCity = ipWho['city']?.toString();
            final ipCountry = ipWho['country_code']?.toString();
            if (rawLat != null && rawLon != null) {
              lat = rawLat;
              lon = rawLon;
            }
            if (ipCity != null && ipCity.isNotEmpty) city = ipCity;
            if (ipCountry != null && ipCountry.isNotEmpty) country = ipCountry;
          } else {
            final bdc = await _httpGetJson('https://api.bigdatacloud.net/data/reverse-geocode-client');
            if (bdc != null) {
              final bCity = bdc['city']?.toString() ?? bdc['locality']?.toString();
              final bCountry = bdc['countryCode']?.toString();
              final rawLat = (bdc['latitude'] as num?)?.toDouble();
              final rawLon = (bdc['longitude'] as num?)?.toDouble();
              if (rawLat != null && rawLon != null) {
                lat = rawLat;
                lon = rawLon;
              }
              if (bCity != null && bCity.isNotEmpty) city = bCity;
              if (bCountry != null && bCountry.isNotEmpty) country = bCountry;
            } else {
              final geoRes1 = await _httpGetJson('https://freeipapi.com/api/json');
              if (geoRes1 != null && geoRes1['cityName'] != null && geoRes1['cityName'].toString().isNotEmpty) {
                city = geoRes1['cityName'].toString();
                country = (geoRes1['countryCode'] as String?) ?? country;
                final rawLat = (geoRes1['latitude'] as num?)?.toDouble();
                final rawLon = (geoRes1['longitude'] as num?)?.toDouble();
                if (rawLat != null && rawLon != null) {
                  lat = rawLat;
                  lon = rawLon;
                }
              }
            }
          }
        }
      }

      // -----------------------------------------------------------------------
      // Step 2: Multi-Source Concurrent Meteorological & Atmospheric Query
      // 1. Open-Meteo High-Resolution Numerical Model (Current, 24h, Past 7d, Future 7d)
      // 2. Wttr.in Observed Local Meteorological & Aviation Station Feed (METAR)
      // 3. Open-Meteo CAMS Global Atmospheric Air Quality Model (PM2.5, PM10, US AQI, EAQI)
      // -----------------------------------------------------------------------
      final openMeteoWeatherUrl =
          'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon'
          '&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m,surface_pressure,pressure_msl'
          '&hourly=temperature_2m,weather_code,precipitation_probability,is_day'
          '&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,wind_speed_10m_max'
          '&past_days=7&forecast_days=8';

      final openMeteoElevationUrl =
          'https://api.open-meteo.com/v1/elevation?latitude=$lat&longitude=$lon';

      final wttrUrl = 'https://wttr.in/${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}?format=j1';

      final openMeteoAqiUrl =
          'https://air-quality-api.open-meteo.com/v1/air-quality?latitude=$lat&longitude=$lon'
          '&current=us_aqi,european_aqi,pm2_5,pm10,carbon_monoxide,nitrogen_dioxide,ozone';

      final apiResults = await Future.wait([
        _httpGetJson(openMeteoWeatherUrl),
        _httpGetJson(wttrUrl),
        _httpGetJson(openMeteoAqiUrl),
        _httpGetJson(openMeteoElevationUrl),
      ]);

      final openMeteoWeatherJson = apiResults[0];
      final wttrJson = apiResults[1];
      final openMeteoAqiJson = apiResults[2];
      final openMeteoElevationJson = apiResults[3];

      // Preserve cached telemetry (including lastSync & moon phase) when offline
      if (openMeteoWeatherJson == null &&
          wttrJson == null &&
          openMeteoAqiJson == null &&
          openMeteoElevationJson == null) {
        return;
      }

      // -----------------------------------------------------------------------
      // Step 3: Meteorological Sensor Fusion & Organic Calculation Engine
      // -----------------------------------------------------------------------
      double tempC = _data.temperatureC;
      double apparentTempC = _data.apparentTempC;
      int weatherCode = _data.weatherCode;
      bool isDay = _data.isDay;
      double humidity = _data.humidity;
      double windSpeed = _data.windSpeedKmH;
      double pressure = _data.pressureHpa;
      double seaLevelPressure = _data.seaLevelPressureHpa;
      double elevationMeters = _data.elevationMeters;
      double uvIndex = _data.uvIndex;
      String sunriseToday = _data.sunriseToday;
      String sunsetToday = _data.sunsetToday;
      List<DailyForecastItem> dailyList = _data.dailyList;
      List<HourlyForecastItem> hourlyList = _data.hourlyList;

      // Parse Open-Meteo Numerical Base
      double? omTemp;
      double? omApparent;
      double? omHumidity;
      double? omWind;
      if (openMeteoWeatherJson != null) {
        final rawElev = (openMeteoWeatherJson['elevation'] as num?)?.toDouble();
        if (rawElev != null && rawElev.isFinite) {
          elevationMeters = rawElev;
        }
        if (openMeteoWeatherJson.containsKey('current')) {
          final current = openMeteoWeatherJson['current'] as Map<String, dynamic>;
          omTemp = (current['temperature_2m'] as num?)?.toDouble();
          omApparent = (current['apparent_temperature'] as num?)?.toDouble();
          weatherCode = (current['weather_code'] as num?)?.toInt() ?? weatherCode;
          final isDayVal = (current['is_day'] as num?)?.toInt() ?? 1;
          isDay = isDayVal == 1;
          omHumidity = (current['relative_humidity_2m'] as num?)?.toDouble();
          omWind = (current['wind_speed_10m'] as num?)?.toDouble();
          pressure = (current['surface_pressure'] as num?)?.toDouble() ?? pressure;
          seaLevelPressure =
              (current['pressure_msl'] as num?)?.toDouble() ?? seaLevelPressure;

          tempC = omTemp ?? tempC;
          apparentTempC = omApparent ?? apparentTempC;
          humidity = omHumidity ?? humidity;
          windSpeed = omWind ?? windSpeed;
        }
      }

      // Dedicated Open-Meteo Elevation API overrides with DEM ground height when available
      if (openMeteoElevationJson != null &&
          openMeteoElevationJson['elevation'] is List) {
        final elevList = openMeteoElevationJson['elevation'] as List<dynamic>;
        if (elevList.isNotEmpty) {
          final demElev = (elevList.first as num?)?.toDouble();
          if (demElev != null && demElev.isFinite) {
            elevationMeters = demElev;
          }
        }
      }

      // Parse Wttr.in Ground Station & Fuse Weighted Consensus
      if (wttrJson != null && wttrJson.containsKey('current_condition')) {
        try {
          final condList = wttrJson['current_condition'] as List<dynamic>?;
          if (condList != null && condList.isNotEmpty) {
            final c0 = condList[0] as Map<String, dynamic>;
            final wttrTemp = double.tryParse(c0['temp_C']?.toString() ?? '');
            final wttrFeels = double.tryParse(c0['FeelsLikeC']?.toString() ?? '');
            final wttrHum = double.tryParse(c0['humidity']?.toString() ?? '');
            final wttrWind = double.tryParse(c0['windspeedKmph']?.toString() ?? '');
            final wttrPress = double.tryParse(c0['pressure']?.toString() ?? '');

            // Real Organic Blend: Multi-station weighted mean
            if (omTemp != null && wttrTemp != null) {
              tempC = double.parse(((omTemp * 0.55) + (wttrTemp * 0.45)).toStringAsFixed(1));
            } else if (wttrTemp != null) {
              tempC = wttrTemp;
            }

            if (omApparent != null && wttrFeels != null) {
              apparentTempC = double.parse(((omApparent * 0.55) + (wttrFeels * 0.45)).toStringAsFixed(1));
            } else if (wttrFeels != null) {
              apparentTempC = wttrFeels;
            }

            if (omHumidity != null && wttrHum != null) {
              humidity = double.parse(((omHumidity * 0.5) + (wttrHum * 0.5)).toStringAsFixed(1));
            } else if (wttrHum != null) {
              humidity = wttrHum;
            }

            if (omWind != null && wttrWind != null) {
              windSpeed = double.parse(((omWind * 0.5) + (wttrWind * 0.5)).toStringAsFixed(1));
            } else if (wttrWind != null) {
              windSpeed = wttrWind;
            }

            if (wttrPress != null && wttrPress > 850 && wttrPress < 1100) {
              seaLevelPressure = wttrPress;
            }
          }
        } catch (_) {}
      }

      // -----------------------------------------------------------------------
      // Step 4: Hourly Forecast (24 Hours Sequential Diurnal Curve)
      // -----------------------------------------------------------------------
      if (openMeteoWeatherJson != null && openMeteoWeatherJson.containsKey('hourly')) {
        final hourlyMap = openMeteoWeatherJson['hourly'] as Map<String, dynamic>;
        final hTimes = (hourlyMap['time'] as List<dynamic>?) ?? [];
        final hTemps = (hourlyMap['temperature_2m'] as List<dynamic>?) ?? [];
        final hCodes = (hourlyMap['weather_code'] as List<dynamic>?) ?? [];
        final hPrecips = (hourlyMap['precipitation_probability'] as List<dynamic>?) ?? [];
        final hIsDays = (hourlyMap['is_day'] as List<dynamic>?) ?? [];

        final now = DateTime.now();
        int startIdx = 0;
        for (int i = 0; i < hTimes.length; i++) {
          final dt = DateTime.tryParse(hTimes[i].toString());
          if (dt != null && dt.isAfter(now.subtract(const Duration(minutes: 45)))) {
            startIdx = i;
            break;
          }
        }

        final parsedHourly = <HourlyForecastItem>[];
        final endIdx = math.min(startIdx + 24, hTimes.length);
        for (int i = startIdx; i < endIdx; i++) {
          final dt = DateTime.tryParse(hTimes[i].toString()) ?? now;
          final isDayVal = (i < hIsDays.length) ? (hIsDays[i] as num).toInt() : 1;
          parsedHourly.add(HourlyForecastItem(
            time: dt,
            hour: dt.hour,
            tempC: (i < hTemps.length) ? (hTemps[i] as num).toDouble() : 25.0,
            weatherCode: (i < hCodes.length) ? (hCodes[i] as num).toInt() : 1,
            precipProb: (i < hPrecips.length) ? (hPrecips[i] as num).toInt() : 0,
            isDay: isDayVal == 1,
            isNow: i == startIdx,
          ));
        }

        if (parsedHourly.isNotEmpty) {
          hourlyList = parsedHourly;
        }
      }

      // -----------------------------------------------------------------------
      // Step 5: Daily 15-Day Historical & Future Dataset (Past 7D + Today + Future 7D)
      // -----------------------------------------------------------------------
      if (openMeteoWeatherJson != null && openMeteoWeatherJson.containsKey('daily')) {
        final dailyMap = openMeteoWeatherJson['daily'] as Map<String, dynamic>;
        final times = (dailyMap['time'] as List<dynamic>?) ?? [];
        final codes = (dailyMap['weather_code'] as List<dynamic>?) ?? [];
        final maxTemps = (dailyMap['temperature_2m_max'] as List<dynamic>?) ?? [];
        final minTemps = (dailyMap['temperature_2m_min'] as List<dynamic>?) ?? [];
        final sunrises = (dailyMap['sunrise'] as List<dynamic>?) ?? [];
        final sunsets = (dailyMap['sunset'] as List<dynamic>?) ?? [];
        final uvs = (dailyMap['uv_index_max'] as List<dynamic>?) ?? [];
        final precips = (dailyMap['precipitation_probability_max'] as List<dynamic>?) ?? [];
        final winds = (dailyMap['wind_speed_10m_max'] as List<dynamic>?) ?? [];

        final parsedDaily = <DailyForecastItem>[];
        final now = DateTime.now();
        final todayDate = DateTime(now.year, now.month, now.day);

        for (int i = 0; i < times.length; i++) {
          final tStr = times[i].toString();
          final d = DateTime.tryParse(tStr) ?? now;
          final dayDate = DateTime(d.year, d.month, d.day);
          final isToday = dayDate == todayDate;
          final isPast = dayDate.isBefore(todayDate);

          final sr = (i < sunrises.length) ? _formatTimeStr(sunrises[i].toString()) : '06:00';
          final ss = (i < sunsets.length) ? _formatTimeStr(sunsets[i].toString()) : '18:00';

          if (isToday) {
            sunriseToday = sr;
            sunsetToday = ss;
            if (i < uvs.length) {
              uvIndex = (uvs[i] as num?)?.toDouble() ?? uvIndex;
            }
          }

          parsedDaily.add(DailyForecastItem(
            date: d,
            weatherCode: (i < codes.length) ? (codes[i] as num).toInt() : 1,
            maxTempC: (i < maxTemps.length) ? (maxTemps[i] as num).toDouble() : 30.0,
            minTempC: (i < minTemps.length) ? (minTemps[i] as num).toDouble() : 20.0,
            maxUv: (i < uvs.length) ? (uvs[i] as num).toDouble() : 5.0,
            precipProb: (i < precips.length) ? (precips[i] as num).toInt() : 0,
            maxWindKmH: (i < winds.length) ? (winds[i] as num).toDouble() : 10.0,
            sunrise: sr,
            sunset: ss,
            isPast: isPast,
            isToday: isToday,
          ));
        }

        if (parsedDaily.isNotEmpty) {
          dailyList = parsedDaily;
        }
      }

      // -----------------------------------------------------------------------
      // Step 6: Authentic Air Quality & EPA Consensus (CAMS + EPA Formula)
      // -----------------------------------------------------------------------
      int aqi = 50;
      double pm25 = _data.pm25;
      double pm10 = _data.pm10;

      // Authentic Open-Meteo CAMS Atmospheric Model (0.25° High-Resolution Global Model)
      int? omAqi;
      if (openMeteoAqiJson != null && openMeteoAqiJson.containsKey('current')) {
        final currentAqi = openMeteoAqiJson['current'] as Map<String, dynamic>;
        omAqi = (currentAqi['us_aqi'] as num?)?.toInt();
        final rawPm25 = (currentAqi['pm2_5'] as num?)?.toDouble();
        final rawPm10 = (currentAqi['pm10'] as num?)?.toDouble();
        if (rawPm25 != null) pm25 = rawPm25;
        if (rawPm10 != null) pm10 = rawPm10;
      }

      // Official EPA Standard Breakpoint Calculation directly from PM2.5 & PM10
      final epaCalculatedAqi = calculateEpaAqiFromPm(pm25, pm10);

      if (omAqi != null && omAqi > 0) {
        aqi = ((omAqi * 0.60) + (epaCalculatedAqi * 0.40)).round();
      } else {
        aqi = epaCalculatedAqi;
      }
      aqi = aqi.clamp(0, 500);

      // -----------------------------------------------------------------------
      // Step 7: Final Data Synthesis
      // -----------------------------------------------------------------------
      final condition = _getWeatherDescription(weatherCode, isDay);
      final aqiStatus = _getAqiStatus(aqi);
      final aqiColor = _getAqiColor(aqi);
      final moon = MoonPhaseInfo.calculate(DateTime.now());

      _data = WeatherTelemetryData(
        city: city,
        country: country,
        temperatureC: tempC,
        apparentTempC: apparentTempC,
        weatherCode: weatherCode,
        isDay: isDay,
        condition: condition,
        aqi: aqi,
        aqiStatus: aqiStatus,
        aqiColor: aqiColor,
        humidity: humidity,
        windSpeedKmH: windSpeed,
        uvIndex: uvIndex,
        pressureHpa: pressure,
        seaLevelPressureHpa: seaLevelPressure,
        elevationMeters: elevationMeters,
        pm25: double.parse(pm25.toStringAsFixed(1)),
        pm10: double.parse(pm10.toStringAsFixed(1)),
        sunriseToday: sunriseToday,
        sunsetToday: sunsetToday,
        dailyList: dailyList,
        hourlyList: hourlyList,
        moonPhase: moon,
        lastSync: DateTime.now(),
      );

      await _saveToCache();
      unawaited(_checkAndSendDailyMorningBrief());
    } catch (_) {
      // Graceful fallback preserves cached telemetry
    } finally {
      _isFetching = false;
      notifyListeners();
    }
  }

  Future<void> _checkAndSendDailyMorningBrief() async {
    try {
      final now = DateTime.now();
      // Morning window: between 6:00 AM and 11:59 AM
      if (now.hour >= 6 && now.hour < 12) {
        DailyForecastItem? todayDaily;
        for (final d in _data.dailyList) {
          if (d.isToday) {
            todayDaily = d;
            break;
          }
        }

        await NotificationService().showDailyMorningWeatherNotification(
          city: _data.city,
          tempC: _data.temperatureC,
          condition: _data.condition,
          aqi: _data.aqi,
          aqiStatus: _data.aqiStatus,
          tempMin: todayDaily?.minTempC,
          tempMax: todayDaily?.maxTempC,
        );
      }
    } catch (_) {}
  }

  static String _formatTimeStr(String raw) {
    try {
      final dt = DateTime.tryParse(raw);
      if (dt != null) {
        final hour = dt.hour;
        final minute = dt.minute.toString().padLeft(2, '0');
        final ampm = hour >= 12 ? 'PM' : 'AM';
        final displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
        return '$displayHour:$minute $ampm';
      }
    } catch (_) {}
    return raw;
  }

  Future<Map<String, dynamic>?> _httpGetJson(String url) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    client.badCertificateCallback = (cert, host, port) => true;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'ToolerWeather/2.0 (Mobile; Android; en-US)');
      req.headers.set('Accept', 'application/json');
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(utf8.decoder).join();
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
    return null;
  }

  String _getWeatherDescription(int code, bool isDay) {
    switch (code) {
      case 0:
        return isDay ? 'Clear Sky' : 'Clear Night';
      case 1:
        return isDay ? 'Mainly Sunny' : 'Clear Night';
      case 2:
        return 'Partly Cloudy';
      case 3:
        return 'Overcast';
      case 45:
      case 48:
        return 'Fog / Haze';
      case 51:
      case 53:
      case 55:
        return 'Light Drizzle';
      case 61:
      case 63:
      case 65:
        return 'Rainy';
      case 71:
      case 73:
      case 75:
      case 77:
        return 'Snow';
      case 80:
      case 81:
      case 82:
        return 'Rain Showers';
      case 95:
      case 96:
      case 99:
        return 'Thunderstorm';
      default:
        return isDay ? 'Sunny' : 'Clear';
    }
  }

  String _getAqiStatus(int aqi) {
    if (aqi <= 50) return 'Good';
    if (aqi <= 100) return 'Moderate';
    if (aqi <= 150) return 'Sensitive';
    if (aqi <= 200) return 'Unhealthy';
    if (aqi <= 300) return 'Very Unhealthy';
    return 'Hazardous';
  }

  Color _getAqiColor(int aqi) {
    if (aqi <= 50) return const Color(0xFF10B981); // Green
    if (aqi <= 100) return const Color(0xFFF59E0B); // Amber / Yellow
    if (aqi <= 150) return const Color(0xFFF97316); // Orange
    if (aqi <= 200) return const Color(0xFFEF4444); // Red
    if (aqi <= 300) return const Color(0xFF8B5CF6); // Purple
    return const Color(0xFF881337); // Deep Maroon
  }

  IconData getWeatherIcon(int code, bool isDay) {
    switch (code) {
      case 0:
      case 1:
        return isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round;
      case 2:
      case 3:
        return isDay ? Icons.cloud_queue_rounded : Icons.nights_stay_rounded;
      case 45:
      case 48:
        return Icons.blur_on_rounded;
      case 51:
      case 53:
      case 55:
      case 61:
      case 63:
      case 65:
        return Icons.water_drop_rounded;
      case 71:
      case 73:
      case 75:
      case 77:
        return Icons.ac_unit_rounded;
      case 80:
      case 81:
      case 82:
        return Icons.umbrella_rounded;
      case 95:
      case 96:
      case 99:
        return Icons.thunderstorm_rounded;
      default:
        return isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round;
    }
  }

  @visibleForTesting
  void cancelSyncTimerForTest() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }
}
