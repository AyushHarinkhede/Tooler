import 'package:flutter/services.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Snapshot of device battery percentage and Low Power / Battery Saver state
/// used to switch the analog clock second hand between continuous mechanical
/// sweep (normal, > 20%) and 1Hz quartz tick (<= 20% or power saver active).
class ClockBatteryState {
  final int percentage;
  final bool isPowerSaveMode;
  final bool isCharging;

  const ClockBatteryState({
    required this.percentage,
    required this.isPowerSaveMode,
    required this.isCharging,
  });

  bool get isQuartzMode => isPowerSaveMode || percentage <= 20;
}

class WorldClockCity {
  final String city;
  final String country;
  final String timeZoneId;
  final List<String> aliases;

  const WorldClockCity({
    required this.city,
    required this.country,
    required this.timeZoneId,
    this.aliases = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': timeZoneId,
        'city': city,
        'country': country,
        'timeZoneId': timeZoneId,
      };

  factory WorldClockCity.fromJson(Map<String, dynamic> json) {
    final tzId = json['timeZoneId']?.toString() ?? 'UTC';
    final fallbackCity = tzId.split('/').last.replaceAll('_', ' ');
    return WorldClockCity(
      city: json['city']?.toString() ?? fallbackCity,
      country: json['country']?.toString() ?? tzId.split('/').first.replaceAll('_', ' '),
      timeZoneId: tzId,
    );
  }
}

class ClockTimeSnapshot {
  final DateTime wallTime;
  final Duration offsetFromUtc;
  final String zoneAbbr;
  final String utcOffsetLabel;
  final String relativeToLocalLabel;
  final String dayRelationLabel;

  const ClockTimeSnapshot({
    required this.wallTime,
    required this.offsetFromUtc,
    required this.zoneAbbr,
    required this.utcOffsetLabel,
    required this.relativeToLocalLabel,
    required this.dayRelationLabel,
  });
}

class WorldClockService {
  static final WorldClockService _instance = WorldClockService._internal();
  factory WorldClockService() => _instance;
  WorldClockService._internal();

  static const MethodChannel _powerChannel =
      MethodChannel('com.tooler.tooler/power_telemetry');
  static const EventChannel _clockBatteryEventChannel =
      EventChannel('com.tooler.tooler/clock_battery_events');

  bool _tzInitialized = false;

  void ensureTimeZonesInitialized() {
    if (_tzInitialized && tz.timeZoneDatabase.locations.isNotEmpty) return;
    try {
      tz_data.initializeTimeZones();
      _tzInitialized = true;
    } catch (_) {}
  }

  ClockBatteryState? parseBatteryStateMap(dynamic raw) {
    if (raw is! Map) return null;
    final pctRaw = raw['percentage'];
    final pct = pctRaw is num ? pctRaw.toInt().clamp(0, 100) : 100;
    final powerSave = raw['isPowerSaveMode'] == true;
    final charging = raw['isCharging'] == true;
    return ClockBatteryState(
      percentage: pct,
      isPowerSaveMode: powerSave,
      isCharging: charging,
    );
  }

  /// Streams instant Android Battery Saver & percentage changes when available.
  Stream<ClockBatteryState> get batteryStateStream {
    return _clockBatteryEventChannel
        .receiveBroadcastStream()
        .map(parseBatteryStateMap)
        .where((s) => s != null)
        .cast<ClockBatteryState>();
  }

  /// Queries lightweight battery percentage and Low Power Mode state from Android.
  Future<ClockBatteryState> fetchBatteryState() async {
    try {
      final raw = await _powerChannel.invokeMethod<dynamic>('getClockBatteryState');
      final parsed = parseBatteryStateMap(raw);
      if (parsed != null) return parsed;
    } catch (_) {}
    return const ClockBatteryState(
      percentage: 100,
      isPowerSaveMode: false,
      isCharging: false,
    );
  }

  ClockTimeSnapshot resolveTime(String? timeZoneId, DateTime utcNow) {
    final localNow = utcNow.toLocal();

    if (timeZoneId == null || timeZoneId.isEmpty) {
      final offset = localNow.timeZoneOffset;
      return ClockTimeSnapshot(
        wallTime: localNow,
        offsetFromUtc: offset,
        zoneAbbr: localNow.timeZoneName,
        utcOffsetLabel: _formatUtcOffset(offset),
        relativeToLocalLabel: 'Device Time',
        dayRelationLabel: 'Today',
      );
    }

    ensureTimeZonesInitialized();
    try {
      final loc = tz.getLocation(timeZoneId);
      final tzNow = tz.TZDateTime.from(utcNow, loc);
      final wall = DateTime(
        tzNow.year,
        tzNow.month,
        tzNow.day,
        tzNow.hour,
        tzNow.minute,
        tzNow.second,
        tzNow.millisecond,
        tzNow.microsecond,
      );
      final offset = Duration(milliseconds: tzNow.timeZone.offset);
      final diffMinutes = offset.inMinutes - localNow.timeZoneOffset.inMinutes;

      final localDay = DateTime(localNow.year, localNow.month, localNow.day);
      final targetDay = DateTime(wall.year, wall.month, wall.day);
      final dayDelta = targetDay.difference(localDay).inDays;
      final dayLabel = switch (dayDelta) {
        > 0 => 'Tomorrow',
        < 0 => 'Yesterday',
        _ => 'Today',
      };

      return ClockTimeSnapshot(
        wallTime: wall,
        offsetFromUtc: offset,
        zoneAbbr: tzNow.timeZoneName,
        utcOffsetLabel: _formatUtcOffset(offset),
        relativeToLocalLabel: _formatRelativeDiff(diffMinutes),
        dayRelationLabel: dayLabel,
      );
    } catch (_) {
      final offset = localNow.timeZoneOffset;
      return ClockTimeSnapshot(
        wallTime: localNow,
        offsetFromUtc: offset,
        zoneAbbr: localNow.timeZoneName,
        utcOffsetLabel: _formatUtcOffset(offset),
        relativeToLocalLabel: 'Device Time',
        dayRelationLabel: 'Today',
      );
    }
  }

  String _formatUtcOffset(Duration offset) {
    final sign = offset.isNegative ? '-' : '+';
    final absMin = offset.inMinutes.abs();
    final h = (absMin ~/ 60).toString().padLeft(2, '0');
    final m = (absMin % 60).toString().padLeft(2, '0');
    return 'UTC$sign$h:$m';
  }

  String _formatRelativeDiff(int diffMinutes) {
    if (diffMinutes == 0) return 'Same time';
    final sign = diffMinutes > 0 ? '+' : '-';
    final absMin = diffMinutes.abs();
    final h = absMin ~/ 60;
    final m = absMin % 60;
    if (h > 0 && m > 0) return '$sign${h}h ${m}m';
    if (h > 0) return '$sign${h}h';
    return '$sign${m}m';
  }

  static const List<String> kRegionFilters = [
    'All',
    'Popular',
    'Asia',
    'Europe',
    'Americas',
    'Pacific',
    'Africa',
  ];

  bool _matchesRegion(String timeZoneId, String region) {
    switch (region) {
      case 'Asia':
        return timeZoneId.startsWith('Asia/');
      case 'Europe':
        return timeZoneId.startsWith('Europe/');
      case 'Americas':
        return timeZoneId.startsWith('America/');
      case 'Pacific':
        return timeZoneId.startsWith('Australia/') ||
            timeZoneId.startsWith('Pacific/');
      case 'Africa':
        return timeZoneId.startsWith('Africa/');
      default:
        return true;
    }
  }

  List<WorldClockCity> searchCities(String query, {String region = 'All'}) {
    ensureTimeZonesInitialized();
    final q = query.trim().toLowerCase();
    final results = <WorldClockCity>[];
    final seenTz = <String>{};

    // Match curated popular cities first (handles India, USA, UK, aliases like San Francisco/Beijing)
    for (final city in kPopularWorldCities) {
      if (region != 'All' &&
          region != 'Popular' &&
          !_matchesRegion(city.timeZoneId, region)) {
        continue;
      }
      final matches = q.isEmpty ||
          city.city.toLowerCase().contains(q) ||
          city.country.toLowerCase().contains(q) ||
          city.timeZoneId.toLowerCase().contains(q) ||
          city.aliases.any((a) => a.toLowerCase().contains(q));
      if (matches) {
        results.add(city);
        seenTz.add(city.timeZoneId);
      }
    }

    if (region == 'Popular' || (q.isEmpty && region == 'All')) {
      return results;
    }

    // Search full IANA timezone database so any city/country in the selected region or query is selectable
    for (final tzId in tz.timeZoneDatabase.locations.keys) {
      if (seenTz.contains(tzId)) continue;
      if (tzId.startsWith('Etc/') || !tzId.contains('/')) continue;
      if (!_matchesRegion(tzId, region)) continue;
      final parts = tzId.split('/');
      final cityName = parts.last.replaceAll('_', ' ');
      final regionName =
          parts.sublist(0, parts.length - 1).join(' / ').replaceAll('_', ' ');
      if (q.isEmpty ||
          tzId.toLowerCase().contains(q) ||
          cityName.toLowerCase().contains(q) ||
          regionName.toLowerCase().contains(q)) {
        results.add(WorldClockCity(
          city: cityName,
          country: regionName,
          timeZoneId: tzId,
        ));
        seenTz.add(tzId);
        if (results.length >= 60) break;
      }
    }

    return results;
  }

  static const List<WorldClockCity> kPopularWorldCities = [
    WorldClockCity(city: 'New York', country: 'United States', timeZoneId: 'America/New_York', aliases: ['nyc', 'usa', 'est', 'edt']),
    WorldClockCity(city: 'London', country: 'United Kingdom', timeZoneId: 'Europe/London', aliases: ['uk', 'britain', 'gmt', 'bst']),
    WorldClockCity(city: 'Tokyo', country: 'Japan', timeZoneId: 'Asia/Tokyo', aliases: ['jst']),
    WorldClockCity(city: 'Dubai', country: 'United Arab Emirates', timeZoneId: 'Asia/Dubai', aliases: ['uae', 'abu dhabi', 'gst']),
    WorldClockCity(city: 'Singapore', country: 'Singapore', timeZoneId: 'Asia/Singapore', aliases: ['sgt']),
    WorldClockCity(city: 'Paris', country: 'France', timeZoneId: 'Europe/Paris', aliases: ['cet']),
    WorldClockCity(city: 'Sydney', country: 'Australia', timeZoneId: 'Australia/Sydney', aliases: ['aest']),
    WorldClockCity(city: 'Los Angeles', country: 'United States', timeZoneId: 'America/Los_Angeles', aliases: ['san francisco', 'california', 'pst', 'pdt']),
    WorldClockCity(city: 'New Delhi', country: 'India', timeZoneId: 'Asia/Kolkata', aliases: ['delhi', 'mumbai', 'bengaluru', 'kolkata', 'ist']),
    WorldClockCity(city: 'Zurich', country: 'Switzerland', timeZoneId: 'Europe/Zurich', aliases: ['geneva', 'swiss']),
    WorldClockCity(city: 'Berlin', country: 'Germany', timeZoneId: 'Europe/Berlin', aliases: ['frankfurt', 'munich']),
    WorldClockCity(city: 'Toronto', country: 'Canada', timeZoneId: 'America/Toronto', aliases: ['ottawa', 'montreal']),
    WorldClockCity(city: 'Chicago', country: 'United States', timeZoneId: 'America/Chicago', aliases: ['texas', 'dallas', 'cst']),
    WorldClockCity(city: 'Hong Kong', country: 'China SAR', timeZoneId: 'Asia/Hong_Kong', aliases: ['hkt']),
    WorldClockCity(city: 'Seoul', country: 'South Korea', timeZoneId: 'Asia/Seoul', aliases: ['kst', 'korea']),
    WorldClockCity(city: 'Shanghai', country: 'China', timeZoneId: 'Asia/Shanghai', aliases: ['beijing', 'shenzhen']),
    WorldClockCity(city: 'Bangkok', country: 'Thailand', timeZoneId: 'Asia/Bangkok'),
    WorldClockCity(city: 'Riyadh', country: 'Saudi Arabia', timeZoneId: 'Asia/Riyadh', aliases: ['jeddah']),
    WorldClockCity(city: 'Doha', country: 'Qatar', timeZoneId: 'Asia/Qatar'),
    WorldClockCity(city: 'Istanbul', country: 'Turkey', timeZoneId: 'Europe/Istanbul'),
    WorldClockCity(city: 'Cairo', country: 'Egypt', timeZoneId: 'Africa/Cairo'),
    WorldClockCity(city: 'Johannesburg', country: 'South Africa', timeZoneId: 'Africa/Johannesburg', aliases: ['cape town']),
    WorldClockCity(city: 'Nairobi', country: 'Kenya', timeZoneId: 'Africa/Nairobi'),
    WorldClockCity(city: 'Amsterdam', country: 'Netherlands', timeZoneId: 'Europe/Amsterdam'),
    WorldClockCity(city: 'Rome', country: 'Italy', timeZoneId: 'Europe/Rome', aliases: ['milan']),
    WorldClockCity(city: 'Madrid', country: 'Spain', timeZoneId: 'Europe/Madrid', aliases: ['barcelona']),
    WorldClockCity(city: 'Moscow', country: 'Russia', timeZoneId: 'Europe/Moscow'),
    WorldClockCity(city: 'Karachi', country: 'Pakistan', timeZoneId: 'Asia/Karachi', aliases: ['lahore', 'islamabad']),
    WorldClockCity(city: 'Dhaka', country: 'Bangladesh', timeZoneId: 'Asia/Dhaka'),
    WorldClockCity(city: 'Kathmandu', country: 'Nepal', timeZoneId: 'Asia/Kathmandu'),
    WorldClockCity(city: 'Colombo', country: 'Sri Lanka', timeZoneId: 'Asia/Colombo'),
    WorldClockCity(city: 'Kuala Lumpur', country: 'Malaysia', timeZoneId: 'Asia/Kuala_Lumpur'),
    WorldClockCity(city: 'Jakarta', country: 'Indonesia', timeZoneId: 'Asia/Jakarta'),
    WorldClockCity(city: 'Manila', country: 'Philippines', timeZoneId: 'Asia/Manila'),
    WorldClockCity(city: 'Taipei', country: 'Taiwan', timeZoneId: 'Asia/Taipei'),
    WorldClockCity(city: 'Auckland', country: 'New Zealand', timeZoneId: 'Pacific/Auckland'),
    WorldClockCity(city: 'Vancouver', country: 'Canada', timeZoneId: 'America/Vancouver'),
    WorldClockCity(city: 'Sao Paulo', country: 'Brazil', timeZoneId: 'America/Sao_Paulo', aliases: ['rio', 'brazil']),
    WorldClockCity(city: 'Buenos Aires', country: 'Argentina', timeZoneId: 'America/Argentina/Buenos_Aires'),
    WorldClockCity(city: 'Mexico City', country: 'Mexico', timeZoneId: 'America/Mexico_City'),
    WorldClockCity(city: 'Honolulu', country: 'United States', timeZoneId: 'Pacific/Honolulu', aliases: ['hawaii']),
  ];
}
