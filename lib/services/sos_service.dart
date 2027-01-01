import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Action channel for each emergency directory bar.
enum SosContactActionType {
  phone,
  website,
  email,
}

/// Visual flash / screen blink modes (Continuous is always the first option).
enum SosFlashPattern {
  continuous,
  sos,
  help,
  danger,
}

extension SosFlashPatternX on SosFlashPattern {
  String get key {
    switch (this) {
      case SosFlashPattern.continuous:
        return 'continuous';
      case SosFlashPattern.sos:
        return 'sos';
      case SosFlashPattern.help:
        return 'help';
      case SosFlashPattern.danger:
        return 'danger';
    }
  }

  String get label {
    switch (this) {
      case SosFlashPattern.continuous:
        return 'Continuous';
      case SosFlashPattern.sos:
        return 'SOS';
      case SosFlashPattern.help:
        return 'HELP';
      case SosFlashPattern.danger:
        return 'DANGER';
    }
  }

  String get morseNotation {
    switch (this) {
      case SosFlashPattern.continuous:
        return 'Steady Blink';
      case SosFlashPattern.sos:
        return '... --- ...';
      case SosFlashPattern.help:
        return '.... . .-.. .--.';
      case SosFlashPattern.danger:
        return '-.. .- -. --. . .-.';
    }
  }

  static SosFlashPattern fromKey(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'sos':
        return SosFlashPattern.sos;
      case 'help':
        return SosFlashPattern.help;
      case 'danger':
        return SosFlashPattern.danger;
      default:
        return SosFlashPattern.continuous;
    }
  }
}

/// Single emergency service or cyber cell bar entry.
class SosContactEntry {
  final String id;
  final String name;
  final String value;
  final SosContactActionType actionType;
  final String subtitle;
  final bool isCyberCell;
  final bool isUsGlobalFallback;

  const SosContactEntry({
    required this.id,
    required this.name,
    required this.value,
    required this.actionType,
    this.subtitle = '',
    this.isCyberCell = false,
    this.isUsGlobalFallback = false,
  });

  Uri? buildLaunchUri() {
    switch (actionType) {
      case SosContactActionType.phone:
        final cleaned = value.replaceAll(RegExp(r'[^\d+*#]'), '');
        if (cleaned.isEmpty) return null;
        return Uri(scheme: 'tel', path: cleaned);
      case SosContactActionType.website:
        return Uri.tryParse(value);
      case SosContactActionType.email:
        return Uri(
          scheme: 'mailto',
          path: value,
          queryParameters: const {'subject': 'Cyber Crime / Emergency Incident Report'},
        );
    }
  }
}

/// Complete country emergency profile.
class SosCountryProfile {
  final String countryCode;
  final String countryName;
  final List<SosContactEntry> contacts;

  const SosCountryProfile({
    required this.countryCode,
    required this.countryName,
    required this.contacts,
  });
}

/// Cached first-open location & country snapshot.
class SosLocationSnapshot {
  final String countryCode;
  final String countryName;
  final String city;
  final String address;
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final String source;
  final DateTime syncedAt;

  const SosLocationSnapshot({
    required this.countryCode,
    required this.countryName,
    this.city = '',
    this.address = '',
    this.latitude = 0.0,
    this.longitude = 0.0,
    this.accuracyMeters = 0.0,
    this.source = 'cached',
    required this.syncedAt,
  });

  Map<String, dynamic> toJson() => {
        'countryCode': countryCode,
        'countryName': countryName,
        'city': city,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
        'accuracyMeters': accuracyMeters,
        'source': source,
        'syncedAt': syncedAt.toIso8601String(),
      };

  factory SosLocationSnapshot.fromJson(Map<String, dynamic> json) {
    return SosLocationSnapshot(
      countryCode: (json['countryCode']?.toString() ?? 'IN').toUpperCase(),
      countryName: json['countryName']?.toString() ?? 'India',
      city: json['city']?.toString() ?? '',
      address: json['address']?.toString() ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      accuracyMeters: (json['accuracyMeters'] as num?)?.toDouble() ?? 0.0,
      source: json['source']?.toString() ?? 'cached',
      syncedAt: DateTime.tryParse(json['syncedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Persistent user configuration for SOS behavior.
class SosSettings {
  final bool screenGlowEnabled;
  final bool sirenScreenFlashEnabled;
  final bool sirenTorchSosEnabled;
  final int holdDurationSeconds;
  final bool flashModeEnabled;
  final SosFlashPattern flashPattern;
  final bool flashModeScreenBlink;
  final bool autoDownloadLocationTxt;

  const SosSettings({
    this.screenGlowEnabled = true,
    this.sirenScreenFlashEnabled = true,
    this.sirenTorchSosEnabled = true,
    this.holdDurationSeconds = 2,
    this.flashModeEnabled = false,
    this.flashPattern = SosFlashPattern.continuous,
    this.flashModeScreenBlink = true,
    this.autoDownloadLocationTxt = true,
  });

  SosSettings copyWith({
    bool? screenGlowEnabled,
    bool? sirenScreenFlashEnabled,
    bool? sirenTorchSosEnabled,
    int? holdDurationSeconds,
    bool? flashModeEnabled,
    SosFlashPattern? flashPattern,
    bool? flashModeScreenBlink,
    bool? autoDownloadLocationTxt,
  }) {
    return SosSettings(
      screenGlowEnabled: screenGlowEnabled ?? this.screenGlowEnabled,
      sirenScreenFlashEnabled:
          sirenScreenFlashEnabled ?? this.sirenScreenFlashEnabled,
      sirenTorchSosEnabled: sirenTorchSosEnabled ?? this.sirenTorchSosEnabled,
      holdDurationSeconds: holdDurationSeconds ?? this.holdDurationSeconds,
      flashModeEnabled: flashModeEnabled ?? this.flashModeEnabled,
      flashPattern: flashPattern ?? this.flashPattern,
      flashModeScreenBlink: flashModeScreenBlink ?? this.flashModeScreenBlink,
      autoDownloadLocationTxt:
          autoDownloadLocationTxt ?? this.autoDownloadLocationTxt,
    );
  }

  Map<String, dynamic> toJson() => {
        'screenGlowEnabled': screenGlowEnabled,
        'sirenScreenFlashEnabled': sirenScreenFlashEnabled,
        'sirenTorchSosEnabled': sirenTorchSosEnabled,
        'holdDurationSeconds': holdDurationSeconds,
        'flashModeEnabled': flashModeEnabled,
        'flashPattern': flashPattern.key,
        'flashModeScreenBlink': flashModeScreenBlink,
        'autoDownloadLocationTxt': autoDownloadLocationTxt,
      };

  factory SosSettings.fromJson(Map<String, dynamic> json) {
    final hold = (json['holdDurationSeconds'] as num?)?.toInt() ?? 2;
    return SosSettings(
      screenGlowEnabled: json['screenGlowEnabled'] != false,
      sirenScreenFlashEnabled: json['sirenScreenFlashEnabled'] != false,
      sirenTorchSosEnabled: json['sirenTorchSosEnabled'] != false,
      holdDurationSeconds: hold.clamp(1, 10),
      flashModeEnabled: json['flashModeEnabled'] == true,
      flashPattern: SosFlashPatternX.fromKey(json['flashPattern']?.toString()),
      flashModeScreenBlink: json['flashModeScreenBlink'] != false,
      autoDownloadLocationTxt: json['autoDownloadLocationTxt'] != false,
    );
  }
}

/// Synchronized Morse & Continuous blink segment used by both UI display blink
/// and hardware flash patterns.
class SosBlinkSegment {
  final bool on;
  final int durationMs;

  const SosBlinkSegment(this.on, this.durationMs);
}

/// Manages first-open country detection cache, global emergency + cyber cell
/// directories, siren & Morse flash hardware controls, and auto TXT export.
class SosService {
  static final SosService _instance = SosService._internal();
  factory SosService() => _instance;
  SosService._internal();

  static const MethodChannel _channel = MethodChannel('com.tooler.tooler/sos');

  static const String _prefInitialSyncDone = 'sos_initial_sync_done_v1';
  static const String _prefCachedSnapshot = 'sos_cached_snapshot_v1';
  static const String _prefSettings = 'sos_settings_v1';

  SosLocationSnapshot? _cachedSnapshot;
  Future<SosLocationSnapshot>? _inFlightSync;

  /// Latest cached device location/country snapshot, if already synced.
  SosLocationSnapshot? get cachedSnapshot => _cachedSnapshot;

  @visibleForTesting
  Future<bool> Function(Uri uri)? uriLauncherOverride;

  @visibleForTesting
  Future<Map<String, dynamic>?> Function()? ipGeoLookupOverride;

  @visibleForTesting
  void resetCacheForTest() {
    _cachedSnapshot = null;
    _inFlightSync = null;
  }

  static const Map<String, String> _morseTable = {
    'S': '...',
    'O': '---',
    'H': '....',
    'E': '.',
    'L': '.-..',
    'P': '.--.',
    'D': '-..',
    'A': '.-',
    'N': '-.',
    'G': '--.',
    'R': '.-.',
  };

  /// Produces synchronized blink/pause intervals matching ToolerSosEngine.kt.
  static List<SosBlinkSegment> buildBlinkSegments(SosFlashPattern pattern) {
    if (pattern == SosFlashPattern.continuous) {
      return const [
        SosBlinkSegment(true, 160),
        SosBlinkSegment(false, 160),
      ];
    }

    final word = pattern.label; // 'SOS', 'HELP', 'DANGER'
    const dotMs = 170;
    const dashMs = 510;
    const intraGapMs = 170;
    const charGapMs = 480;
    const wordPauseMs = 1100;

    final out = <SosBlinkSegment>[];
    for (int i = 0; i < word.length; i++) {
      final code = _morseTable[word[i]];
      if (code == null) continue;
      for (int j = 0; j < code.length; j++) {
        out.add(SosBlinkSegment(true, code[j] == '-' ? dashMs : dotMs));
        if (j < code.length - 1) {
          out.add(const SosBlinkSegment(false, intraGapMs));
        }
      }
      if (i < word.length - 1) {
        out.add(const SosBlinkSegment(false, charGapMs));
      }
    }
    out.add(const SosBlinkSegment(false, wordPauseMs));
    return out;
  }

  /// Syncs device country & location **only on the very first open**.
  /// Subsequent opens return the persisted snapshot without re-syncing.
  Future<SosLocationSnapshot> syncOnceIfNeeded() async {
    if (_cachedSnapshot != null) return _cachedSnapshot!;
    if (_inFlightSync != null) return _inFlightSync!;

    final future = _performSyncOnceIfNeeded();
    _inFlightSync = future;
    try {
      return await future;
    } finally {
      _inFlightSync = null;
    }
  }

  Future<SosLocationSnapshot> _performSyncOnceIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final alreadySynced = prefs.getBool(_prefInitialSyncDone) ?? false;
      final rawSnapshot = prefs.getString(_prefCachedSnapshot);

      if (alreadySynced && rawSnapshot != null && rawSnapshot.isNotEmpty) {
        final decoded = jsonDecode(rawSnapshot) as Map<String, dynamic>;
        final snap = SosLocationSnapshot.fromJson(decoded);
        _cachedSnapshot = snap;
        return snap;
      }
    } catch (_) {}

    return _resolveAndPersistSnapshot();
  }

  /// Explicitly refreshes location & country (or switches country manually).
  Future<SosLocationSnapshot> forceRefreshLocation({
    String? overrideCountryCode,
    String? overrideCountryName,
  }) async {
    if (overrideCountryCode != null && overrideCountryCode.trim().isNotEmpty) {
      final code = overrideCountryCode.trim().toUpperCase();
      final name = (overrideCountryName != null &&
              overrideCountryName.trim().isNotEmpty)
          ? overrideCountryName.trim()
          : (countryNames[code] ?? code);
      final prev = _cachedSnapshot;
      final snap = SosLocationSnapshot(
        countryCode: code,
        countryName: name,
        city: prev?.city ?? '',
        address: prev?.address ?? '',
        latitude: prev?.latitude ?? 0.0,
        longitude: prev?.longitude ?? 0.0,
        accuracyMeters: prev?.accuracyMeters ?? 0.0,
        source: 'manual',
        syncedAt: DateTime.now(),
      );
      await _persistSnapshot(snap);
      return snap;
    }
    return _resolveAndPersistSnapshot();
  }

  Future<SosLocationSnapshot> _resolveAndPersistSnapshot() async {
    String countryCode = '';
    String countryName = '';
    String city = '';
    String address = '';
    double lat = 0.0;
    double lon = 0.0;
    double acc = 0.0;
    String source = 'locale';

    // 1. Native Android GPS / Telephony / Locale resolver
    try {
      final nativeMap = await _channel
          .invokeMethod<Map<Object?, Object?>>('resolveCountryAndLocation')
          .timeout(const Duration(seconds: 4));
      if (nativeMap != null) {
        countryCode =
            (nativeMap['countryCode']?.toString() ?? '').trim().toUpperCase();
        countryName = (nativeMap['countryName']?.toString() ?? '').trim();
        city = (nativeMap['city']?.toString() ?? '').trim();
        address = (nativeMap['address']?.toString() ?? '').trim();
        lat = (nativeMap['latitude'] as num?)?.toDouble() ?? 0.0;
        lon = (nativeMap['longitude'] as num?)?.toDouble() ?? 0.0;
        acc = (nativeMap['accuracyMeters'] as num?)?.toDouble() ?? 0.0;
        source = (nativeMap['source']?.toString() ?? 'native').trim();
      }
    } catch (_) {}

    // 2. If coordinates/country still missing or generic locale only, try quick IP geolocation once
    if ((countryCode.isEmpty || (source == 'locale' && lat == 0.0)) &&
        ipGeoLookupOverride != null) {
      try {
        final ipData = await ipGeoLookupOverride!();
        if (ipData != null) {
          final ipCc =
              (ipData['country_code']?.toString() ?? '').trim().toUpperCase();
          if (ipCc.length == 2) {
            countryCode = ipCc;
            countryName =
                (ipData['country']?.toString() ?? '').trim().isNotEmpty
                    ? ipData['country'].toString().trim()
                    : (countryNames[ipCc] ?? ipCc);
            city = (ipData['city']?.toString() ?? city).trim();
            lat = (ipData['latitude'] as num?)?.toDouble() ?? lat;
            lon = (ipData['longitude'] as num?)?.toDouble() ?? lon;
            source = 'ip_geo';
          }
        }
      } catch (_) {}
    } else if (countryCode.isEmpty || (source == 'locale' && lat == 0.0)) {
      try {
        final ipData = await _fetchQuickIpGeo();
        if (ipData != null) {
          final ipCc =
              (ipData['country_code']?.toString() ?? '').trim().toUpperCase();
          if (ipCc.length == 2) {
            countryCode = ipCc;
            countryName =
                (ipData['country']?.toString() ?? '').trim().isNotEmpty
                    ? ipData['country'].toString().trim()
                    : (countryNames[ipCc] ?? ipCc);
            city = (ipData['city']?.toString() ?? city).trim();
            lat = (ipData['latitude'] as num?)?.toDouble() ?? lat;
            lon = (ipData['longitude'] as num?)?.toDouble() ?? lon;
            source = 'ip_geo';
          }
        }
      } catch (_) {}
    }

    if (countryCode.isEmpty) {
      final localeCc = PlatformDispatcher.instance.locale.countryCode
              ?.trim()
              .toUpperCase() ??
          '';
      countryCode = localeCc.length == 2 ? localeCc : 'IN';
    }
    if (countryName.isEmpty) {
      countryName = countryNames[countryCode] ?? countryCode;
    }

    final snap = SosLocationSnapshot(
      countryCode: countryCode,
      countryName: countryName,
      city: city,
      address: address,
      latitude: lat,
      longitude: lon,
      accuracyMeters: acc,
      source: source,
      syncedAt: DateTime.now(),
    );

    await _persistSnapshot(snap);
    return snap;
  }

  Future<Map<String, dynamic>?> _fetchQuickIpGeo() async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
      final req = await client
          .getUrl(Uri.parse('https://ipwho.is/'))
          .timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        final body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 3));
        final jsonMap = jsonDecode(body);
        if (jsonMap is Map<String, dynamic> && jsonMap['success'] == true) {
          return jsonMap;
        }
      }
    } catch (_) {
    } finally {
      client?.close(force: true);
    }
    return null;
  }

  Future<void> _persistSnapshot(SosLocationSnapshot snap) async {
    _cachedSnapshot = snap;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefInitialSyncDone, true);
      await prefs.setString(_prefCachedSnapshot, jsonEncode(snap.toJson()));
    } catch (_) {}
  }

  Future<SosSettings> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefSettings);
      if (raw != null && raw.isNotEmpty) {
        return SosSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    return const SosSettings();
  }

  Future<void> saveSettings(SosSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSettings, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  // ===========================================================================
  // NATIVE SIREN / TORCH / AUTO-DOWNLOAD TXT REPORT CONTROLS
  // ===========================================================================

  Future<bool> startSiren({required bool flashSos}) async {
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'startSiren',
        {'flashSos': flashSos},
      );
      return res?['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopAllSosOutputs() async {
    try {
      await _channel.invokeMethod<bool>('stopAllSosOutputs');
    } catch (_) {}
  }

  Future<({bool ok, String? error})> startFlashPattern(
    SosFlashPattern pattern,
  ) async {
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'startFlashPattern',
        {'pattern': pattern.key},
      );
      return (
        ok: res?['ok'] == true,
        error: res?['error']?.toString(),
      );
    } catch (e) {
      return (ok: false, error: e.toString());
    }
  }

  Future<void> stopFlashPattern() async {
    try {
      await _channel.invokeMethod<bool>('stopFlashPattern');
    } catch (_) {}
  }

  /// Captures the latest location snapshot and writes a plain-text emergency
  /// report to the device's Downloads/Tooler_SOS folder.
  Future<({bool ok, String savedPath, String fileName, String? error})>
      downloadLastLocationTxt({
    required SosLocationSnapshot fallbackSnapshot,
    required String triggerModeLabel,
  }) async {
    SosLocationSnapshot latest = fallbackSnapshot;

    // Best-effort quick update of GPS last-known coords without delaying SOS UX
    try {
      final nativeMap = await _channel
          .invokeMethod<Map<Object?, Object?>>('resolveCountryAndLocation')
          .timeout(const Duration(milliseconds: 900));
      if (nativeMap != null) {
        final lat = (nativeMap['latitude'] as num?)?.toDouble() ?? 0.0;
        final lon = (nativeMap['longitude'] as num?)?.toDouble() ?? 0.0;
        final cc = (nativeMap['countryCode']?.toString() ?? '').trim();
        if (lat != 0.0 && lon != 0.0) {
          latest = SosLocationSnapshot(
            countryCode: cc.isNotEmpty ? cc.toUpperCase() : latest.countryCode,
            countryName: (nativeMap['countryName']?.toString() ?? '').trim().isNotEmpty
                ? nativeMap['countryName'].toString().trim()
                : latest.countryName,
            city: (nativeMap['city']?.toString() ?? '').trim().isNotEmpty
                ? nativeMap['city'].toString().trim()
                : latest.city,
            address: (nativeMap['address']?.toString() ?? '').trim().isNotEmpty
                ? nativeMap['address'].toString().trim()
                : latest.address,
            latitude: lat,
            longitude: lon,
            accuracyMeters:
                (nativeMap['accuracyMeters'] as num?)?.toDouble() ?? 0.0,
            source: nativeMap['source']?.toString() ?? 'gps',
            syncedAt: DateTime.now(),
          );
          await _persistSnapshot(latest);
        }
      }
    } catch (_) {}

    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final fileName = 'SOS_Location_$stamp.txt';

    final hasCoords = latest.latitude != 0.0 || latest.longitude != 0.0;
    final coordsStr = hasCoords
        ? '${latest.latitude.toStringAsFixed(6)}, ${latest.longitude.toStringAsFixed(6)}'
        : 'Unavailable (GPS fix not recorded yet)';
    final mapsLink = hasCoords
        ? 'https://maps.google.com/?q=${latest.latitude.toStringAsFixed(6)},${latest.longitude.toStringAsFixed(6)}'
        : 'N/A';

    final profile = buildDirectoryForCountry(latest.countryCode);
    final emergencyLines = profile.contacts
        .take(4)
        .map((c) => '  - ${c.name}: ${c.value}')
        .join('\n');

    final report = '''
=== TOOLER SOS EMERGENCY LOCATION REPORT ===
Triggered At : ${now.toLocal()} (${now.toUtc().toIso8601String()})
Trigger Mode : $triggerModeLabel
Country      : ${profile.countryName} (${profile.countryCode})
City / Area  : ${latest.city.isNotEmpty ? latest.city : 'Not resolved'}
Address      : ${latest.address.isNotEmpty ? latest.address : 'Not resolved'}
Coordinates  : $coordsStr
Accuracy (m) : ${latest.accuracyMeters > 0 ? latest.accuracyMeters.toStringAsFixed(1) : 'Unknown'}
Maps Link    : $mapsLink

Local Emergency Quick Reference:
$emergencyLines
  - US Emergency (International Reference): 911
============================================
''';

    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'saveLocationReportTxt',
        {
          'fileName': fileName,
          'content': report,
        },
      );
      if (res?['ok'] == true) {
        return (
          ok: true,
          savedPath: res?['savedPath']?.toString() ?? 'Downloads/Tooler_SOS/$fileName',
          fileName: res?['fileName']?.toString() ?? fileName,
          error: null,
        );
      }
      return (
        ok: false,
        savedPath: '',
        fileName: fileName,
        error: res?['error']?.toString() ?? 'Could not save location file',
      );
    } on MissingPluginException {
      return (
        ok: false,
        savedPath: '',
        fileName: fileName,
        error: 'Native storage exporter unavailable',
      );
    } catch (e) {
      return (
        ok: false,
        savedPath: '',
        fileName: fileName,
        error: e.toString(),
      );
    }
  }

  /// Launches Phone dialer, Browser website, or Email client cleanly.
  Future<bool> launchContactEntry(SosContactEntry entry) async {
    final uri = entry.buildLaunchUri();
    if (uri == null) return false;
    if (uriLauncherOverride != null) {
      return uriLauncherOverride!(uri);
    }
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  // ===========================================================================
  // GLOBAL COUNTRY EMERGENCY + CYBER CELL DIRECTORY (US 911 ALWAYS AT BOTTOM)
  // ===========================================================================

  static const Map<String, String> countryNames = {
    'IN': 'India',
    'US': 'United States',
    'GB': 'United Kingdom',
    'CA': 'Canada',
    'AU': 'Australia',
    'SG': 'Singapore',
    'AE': 'United Arab Emirates',
    'SA': 'Saudi Arabia',
    'DE': 'Germany',
    'FR': 'France',
    'JP': 'Japan',
    'KR': 'South Korea',
    'NP': 'Nepal',
    'BD': 'Bangladesh',
    'LK': 'Sri Lanka',
    'PK': 'Pakistan',
    'MY': 'Malaysia',
    'ID': 'Indonesia',
    'ZA': 'South Africa',
    'BR': 'Brazil',
    'MX': 'Mexico',
  };

  static const SosContactEntry _usGlobal911Footer = SosContactEntry(
    id: 'us_global_911',
    name: 'US Emergency (Global 911)',
    value: '911',
    actionType: SosContactActionType.phone,
    subtitle: 'United States Emergency • International GSM 911 Reference',
    isUsGlobalFallback: true,
  );

  /// Builds the full emergency + cyber cell bar list for [countryCode] and
  /// always places US Emergency (`911`) at the very bottom.
  static SosCountryProfile buildDirectoryForCountry(String countryCode) {
    final code = countryCode.trim().toUpperCase();
    final name = countryNames[code] ?? (code.isNotEmpty ? code : 'International');
    final items = <SosContactEntry>[];

    switch (code) {
      case 'IN':
        items.addAll(const [
          SosContactEntry(
            id: 'in_112',
            name: 'National Emergency (All-in-One)',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Medical unified helpline',
          ),
          SosContactEntry(
            id: 'in_police',
            name: 'Police Control Room',
            value: '100',
            actionType: SosContactActionType.phone,
            subtitle: 'Immediate local police dispatch',
          ),
          SosContactEntry(
            id: 'in_fire',
            name: 'Fire Brigade',
            value: '101',
            actionType: SosContactActionType.phone,
            subtitle: 'Fire & rescue services',
          ),
          SosContactEntry(
            id: 'in_ambulance',
            name: 'Ambulance / Medical',
            value: '102',
            actionType: SosContactActionType.phone,
            subtitle: 'Emergency medical transport',
          ),
          SosContactEntry(
            id: 'in_disaster',
            name: 'EMRI / Disaster Emergency',
            value: '108',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 critical medical & accident rescue',
          ),
          SosContactEntry(
            id: 'in_women',
            name: 'Women Helpline',
            value: '1091',
            actionType: SosContactActionType.phone,
            subtitle: 'National women safety support',
          ),
          SosContactEntry(
            id: 'in_child',
            name: 'Childline Emergency',
            value: '1098',
            actionType: SosContactActionType.phone,
            subtitle: 'Child protection & distress line',
          ),
          SosContactEntry(
            id: 'in_cyber_1930',
            name: 'Cyber Crime Helpline',
            value: '1930',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 Online Fraud & Cyber Crime Freeze Line',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'in_cyber_web',
            name: 'National Cyber Crime Portal',
            value: 'https://cybercrime.gov.in',
            actionType: SosContactActionType.website,
            subtitle: 'Official Govt of India Cyber Cell reporting site',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'in_cert_email',
            name: 'CERT-In Cyber Cell Email',
            value: 'incident@cert-in.org.in',
            actionType: SosContactActionType.email,
            subtitle: 'Direct Indian Cyber Incident Response email',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'in_cert_tollfree',
            name: 'CERT-In Toll-Free Desk',
            value: '1800-11-4949',
            actionType: SosContactActionType.phone,
            subtitle: 'Cyber security incident telephone helpdesk',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'US':
        items.addAll(const [
          SosContactEntry(
            id: 'us_911',
            name: 'Emergency (Police / Fire / Medical)',
            value: '911',
            actionType: SosContactActionType.phone,
            subtitle: 'United States immediate emergency dispatch',
          ),
          SosContactEntry(
            id: 'us_988',
            name: 'Suicide & Crisis Lifeline',
            value: '988',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 Mental Health & Crisis Support',
          ),
          SosContactEntry(
            id: 'us_fbi_cyber',
            name: 'FBI Cyber Tip Helpline',
            value: '1-800-225-5324',
            actionType: SosContactActionType.phone,
            subtitle: '1-800-CALL-FBI Federal Tip Line',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'us_ic3_web',
            name: 'FBI IC3 Cyber Crime Portal',
            value: 'https://www.ic3.gov',
            actionType: SosContactActionType.website,
            subtitle: 'Internet Crime Complaint Center',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'us_ftc_web',
            name: 'FTC ReportFraud Portal',
            value: 'https://reportfraud.ftc.gov',
            actionType: SosContactActionType.website,
            subtitle: 'Online scam & identity theft reporting',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'GB':
        items.addAll(const [
          SosContactEntry(
            id: 'gb_999',
            name: 'UK Emergency Services',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire, Ambulance & Coastguard',
          ),
          SosContactEntry(
            id: 'gb_112',
            name: 'Mobile / EU Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'Alternative UK GSM emergency line',
          ),
          SosContactEntry(
            id: 'gb_111',
            name: 'NHS Urgent Medical Advice',
            value: '111',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 Medical Non-Emergency triage',
          ),
          SosContactEntry(
            id: 'gb_101',
            name: 'Police Non-Emergency',
            value: '101',
            actionType: SosContactActionType.phone,
            subtitle: 'Report non-urgent crimes to local police',
          ),
          SosContactEntry(
            id: 'gb_action_fraud_tel',
            name: 'Action Fraud Cyber Helpline',
            value: '0300 123 2040',
            actionType: SosContactActionType.phone,
            subtitle: 'UK National Fraud & Cyber Crime Centre',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'gb_report_web',
            name: 'Report Fraud UK Portal',
            value: 'https://www.reportfraud.police.uk',
            actionType: SosContactActionType.website,
            subtitle: 'Official UK Cyber & Fraud reporting website',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'gb_ncsc_email',
            name: 'NCSC Phishing Cyber Email',
            value: 'report@phishing.gov.uk',
            actionType: SosContactActionType.email,
            subtitle: 'UK National Cyber Security Centre reporting mail',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'CA':
        items.addAll(const [
          SosContactEntry(
            id: 'ca_911',
            name: 'Emergency Services',
            value: '911',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Ambulance across Canada',
          ),
          SosContactEntry(
            id: 'ca_988',
            name: 'Suicide Crisis Helpline',
            value: '988',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 National Crisis Support',
          ),
          SosContactEntry(
            id: 'ca_cafc_tel',
            name: 'Anti-Fraud & Cyber Helpline',
            value: '1-888-495-8501',
            actionType: SosContactActionType.phone,
            subtitle: 'Canadian Anti-Fraud Centre',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'ca_cyber_web',
            name: 'Canadian Cyber Security Portal',
            value: 'https://www.cyber.gc.ca',
            actionType: SosContactActionType.website,
            subtitle: 'Official Cyber Centre reporting portal',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'ca_cyber_email',
            name: 'Cyber Centre Contact Email',
            value: 'contact@cyber.gc.ca',
            actionType: SosContactActionType.email,
            subtitle: 'Canadian Centre for Cyber Security email',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'AU':
        items.addAll(const [
          SosContactEntry(
            id: 'au_000',
            name: 'Triple Zero Emergency',
            value: '000',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Ambulance emergency',
          ),
          SosContactEntry(
            id: 'au_112',
            name: 'Mobile GSM Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'International mobile emergency number',
          ),
          SosContactEntry(
            id: 'au_cyber_tel',
            name: 'Australian Cyber Hotline',
            value: '1300 292 371',
            actionType: SosContactActionType.phone,
            subtitle: '24x7 ACSC Cyber Incident Helpline',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'au_cyber_web',
            name: 'ACSC ReportCyber Portal',
            value: 'https://www.cyber.gov.au',
            actionType: SosContactActionType.website,
            subtitle: 'Official Australian cyber crime reporting',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'SG':
        items.addAll(const [
          SosContactEntry(
            id: 'sg_police',
            name: 'Singapore Police Emergency',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Immediate police dispatch',
          ),
          SosContactEntry(
            id: 'sg_scdf',
            name: 'Fire & Ambulance (SCDF)',
            value: '995',
            actionType: SosContactActionType.phone,
            subtitle: 'Emergency medical & fire rescue',
          ),
          SosContactEntry(
            id: 'sg_scam_tel',
            name: 'Anti-Scam Helpline',
            value: '1800-722-6688',
            actionType: SosContactActionType.phone,
            subtitle: 'Singapore Anti-Scam & Cyber Fraud line',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'sg_police_web',
            name: 'Singapore Police Portal',
            value: 'https://www.police.gov.sg',
            actionType: SosContactActionType.website,
            subtitle: 'Online police & scam reporting',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'AE':
        items.addAll(const [
          SosContactEntry(
            id: 'ae_police',
            name: 'Police Emergency',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Immediate UAE police assistance',
          ),
          SosContactEntry(
            id: 'ae_amb',
            name: 'Ambulance',
            value: '998',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical emergency services',
          ),
          SosContactEntry(
            id: 'ae_fire',
            name: 'Civil Defence / Fire',
            value: '997',
            actionType: SosContactActionType.phone,
            subtitle: 'Fire & rescue services',
          ),
          SosContactEntry(
            id: 'ae_ecrime',
            name: 'Dubai Police eCrime Portal',
            value: 'https://www.dubaipolice.gov.ae',
            actionType: SosContactActionType.website,
            subtitle: 'Cyber crime reporting service',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'SA':
        items.addAll(const [
          SosContactEntry(
            id: 'sa_911',
            name: 'Unified Emergency',
            value: '911',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Medical (major regions)',
          ),
          SosContactEntry(
            id: 'sa_police',
            name: 'Police',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Kingdom police control room',
          ),
          SosContactEntry(
            id: 'sa_amb',
            name: 'Red Crescent Ambulance',
            value: '997',
            actionType: SosContactActionType.phone,
            subtitle: 'Emergency medical dispatch',
          ),
          SosContactEntry(
            id: 'sa_fire',
            name: 'Civil Defense / Fire',
            value: '998',
            actionType: SosContactActionType.phone,
            subtitle: 'Fire & rescue',
          ),
        ]);
        break;

      case 'DE':
        items.addAll(const [
          SosContactEntry(
            id: 'de_112',
            name: 'Fire & Medical Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'European Union unified rescue line',
          ),
          SosContactEntry(
            id: 'de_110',
            name: 'Police (Polizei)',
            value: '110',
            actionType: SosContactActionType.phone,
            subtitle: 'Direct German police dispatch',
          ),
          SosContactEntry(
            id: 'de_bsi',
            name: 'BSI Cyber Security Portal',
            value: 'https://www.bsi.bund.de',
            actionType: SosContactActionType.website,
            subtitle: 'Federal Office for Information Security',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'FR':
        items.addAll(const [
          SosContactEntry(
            id: 'fr_112',
            name: 'European Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'Unified emergency helpline',
          ),
          SosContactEntry(
            id: 'fr_17',
            name: 'Police Emergency',
            value: '17',
            actionType: SosContactActionType.phone,
            subtitle: 'Police Secours',
          ),
          SosContactEntry(
            id: 'fr_15',
            name: 'Medical Emergency (SAMU)',
            value: '15',
            actionType: SosContactActionType.phone,
            subtitle: 'Emergency ambulance service',
          ),
          SosContactEntry(
            id: 'fr_18',
            name: 'Fire & Rescue (Pompiers)',
            value: '18',
            actionType: SosContactActionType.phone,
            subtitle: 'Fire & civil rescue',
          ),
          SosContactEntry(
            id: 'fr_cyber',
            name: 'Cybermalveillance Portal',
            value: 'https://www.cybermalveillance.gouv.fr',
            actionType: SosContactActionType.website,
            subtitle: 'French national cyber assistance portal',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'JP':
        items.addAll(const [
          SosContactEntry(
            id: 'jp_110',
            name: 'Police Emergency',
            value: '110',
            actionType: SosContactActionType.phone,
            subtitle: 'Immediate police dispatch in Japan',
          ),
          SosContactEntry(
            id: 'jp_119',
            name: 'Fire & Ambulance',
            value: '119',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical & fire emergency',
          ),
          SosContactEntry(
            id: 'jp_118',
            name: 'Maritime / Coast Guard',
            value: '118',
            actionType: SosContactActionType.phone,
            subtitle: 'Sea rescue helpline',
          ),
          SosContactEntry(
            id: 'jp_npa',
            name: 'NPA Cyber Crime Portal',
            value: 'https://www.npa.go.jp',
            actionType: SosContactActionType.website,
            subtitle: 'National Police Agency portal',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'KR':
        items.addAll(const [
          SosContactEntry(
            id: 'kr_112',
            name: 'Police Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'National Police Agency dispatch',
          ),
          SosContactEntry(
            id: 'kr_119',
            name: 'Fire & Ambulance',
            value: '119',
            actionType: SosContactActionType.phone,
            subtitle: '119 Rescue & Medical',
          ),
          SosContactEntry(
            id: 'kr_118',
            name: 'KISA Cyber Security Helpline',
            value: '118',
            actionType: SosContactActionType.phone,
            subtitle: 'Korea Internet & Security Agency cyber desk',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'NP':
        items.addAll(const [
          SosContactEntry(
            id: 'np_100',
            name: 'Nepal Police Emergency',
            value: '100',
            actionType: SosContactActionType.phone,
            subtitle: 'Immediate police response',
          ),
          SosContactEntry(
            id: 'np_101',
            name: 'Fire Brigade',
            value: '101',
            actionType: SosContactActionType.phone,
            subtitle: 'Fire rescue',
          ),
          SosContactEntry(
            id: 'np_102',
            name: 'Ambulance',
            value: '102',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical ambulance',
          ),
          SosContactEntry(
            id: 'np_cyber',
            name: 'Nepal Police Cyber Bureau',
            value: 'https://cyberbureau.nepalpolice.gov.np',
            actionType: SosContactActionType.website,
            subtitle: 'Official Cyber Crime reporting site',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'BD':
        items.addAll(const [
          SosContactEntry(
            id: 'bd_999',
            name: 'National Emergency Service',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Ambulance across Bangladesh',
          ),
        ]);
        break;

      case 'LK':
        items.addAll(const [
          SosContactEntry(
            id: 'lk_119',
            name: 'Police Emergency',
            value: '119',
            actionType: SosContactActionType.phone,
            subtitle: 'Sri Lanka Police emergency',
          ),
          SosContactEntry(
            id: 'lk_1990',
            name: 'Suwa Seriya Ambulance',
            value: '1990',
            actionType: SosContactActionType.phone,
            subtitle: 'Free emergency ambulance service',
          ),
          SosContactEntry(
            id: 'lk_cert',
            name: 'Sri Lanka CERT Portal',
            value: 'https://www.slcert.gov.lk',
            actionType: SosContactActionType.website,
            subtitle: 'Official cyber incident reporting',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'PK':
        items.addAll(const [
          SosContactEntry(
            id: 'pk_15',
            name: 'Police Emergency',
            value: '15',
            actionType: SosContactActionType.phone,
            subtitle: 'Emergency police dispatch',
          ),
          SosContactEntry(
            id: 'pk_1122',
            name: 'Rescue 1122 (Medical & Fire)',
            value: '1122',
            actionType: SosContactActionType.phone,
            subtitle: 'Ambulance, fire & disaster rescue',
          ),
          SosContactEntry(
            id: 'pk_1991',
            name: 'FIA Cyber Crime Helpline',
            value: '1991',
            actionType: SosContactActionType.phone,
            subtitle: 'Cyber crime reporting line',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'MY':
        items.addAll(const [
          SosContactEntry(
            id: 'my_999',
            name: 'MERS 999 Emergency',
            value: '999',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Ambulance',
          ),
          SosContactEntry(
            id: 'my_997',
            name: 'NSRC Scam Helpline',
            value: '997',
            actionType: SosContactActionType.phone,
            subtitle: 'National Scam Response Centre',
            isCyberCell: true,
          ),
          SosContactEntry(
            id: 'my_cert',
            name: 'MyCERT Cyber Portal',
            value: 'https://www.mycert.org.my',
            actionType: SosContactActionType.website,
            subtitle: 'CyberSecurity Malaysia incident portal',
            isCyberCell: true,
          ),
        ]);
        break;

      case 'ID':
        items.addAll(const [
          SosContactEntry(
            id: 'id_112',
            name: 'National Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'Unified Indonesian emergency dispatch',
          ),
          SosContactEntry(
            id: 'id_110',
            name: 'Police',
            value: '110',
            actionType: SosContactActionType.phone,
            subtitle: 'National Police hotline',
          ),
          SosContactEntry(
            id: 'id_118',
            name: 'Ambulance',
            value: '118',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical emergency',
          ),
        ]);
        break;

      case 'ZA':
        items.addAll(const [
          SosContactEntry(
            id: 'za_10111',
            name: 'Police Flying Squad',
            value: '10111',
            actionType: SosContactActionType.phone,
            subtitle: 'South African Police Service emergency',
          ),
          SosContactEntry(
            id: 'za_10177',
            name: 'Ambulance & Fire',
            value: '10177',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical & fire emergency',
          ),
          SosContactEntry(
            id: 'za_112',
            name: 'Mobile GSM Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'All-network emergency line',
          ),
        ]);
        break;

      case 'BR':
        items.addAll(const [
          SosContactEntry(
            id: 'br_190',
            name: 'Military Police',
            value: '190',
            actionType: SosContactActionType.phone,
            subtitle: 'Police emergency across Brazil',
          ),
          SosContactEntry(
            id: 'br_192',
            name: 'SAMU Ambulance',
            value: '192',
            actionType: SosContactActionType.phone,
            subtitle: 'Medical rescue',
          ),
          SosContactEntry(
            id: 'br_193',
            name: 'Fire Department',
            value: '193',
            actionType: SosContactActionType.phone,
            subtitle: 'Corpo de Bombeiros',
          ),
        ]);
        break;

      case 'MX':
        items.addAll(const [
          SosContactEntry(
            id: 'mx_911',
            name: 'National Emergency',
            value: '911',
            actionType: SosContactActionType.phone,
            subtitle: 'Police, Fire & Medical across Mexico',
          ),
        ]);
        break;

      default:
        items.addAll(const [
          SosContactEntry(
            id: 'intl_112',
            name: 'International GSM Emergency',
            value: '112',
            actionType: SosContactActionType.phone,
            subtitle: 'Standard mobile emergency number in most countries',
          ),
        ]);
        break;
    }

    // ALWAYS keep US Emergency (911) at the very bottom of the list regardless of location
    items.add(_usGlobal911Footer);

    return SosCountryProfile(
      countryCode: code.isNotEmpty ? code : 'INTL',
      countryName: name,
      contacts: List<SosContactEntry>.unmodifiable(items),
    );
  }
}
