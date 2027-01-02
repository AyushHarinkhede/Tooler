import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppUpdateStatus {
  idle,
  checking,
  downloading,
  verifying,
  replacing,
  ready,
  installing,
  needsPermission,
  error,
}

class AppWhatsNewInfo {
  final String previousVersionName;
  final int previousVersionCode;
  final String versionName;
  final int versionCode;
  final List<String> highlights;
  final String publishedAt;
  final int publishedEpochMs;

  const AppWhatsNewInfo({
    required this.previousVersionName,
    required this.previousVersionCode,
    required this.versionName,
    required this.versionCode,
    required this.highlights,
    this.publishedAt = '',
    this.publishedEpochMs = -1,
  });

  String get publishedRelativeLabel => AppUpdateService.formatPublishedRelative(
        publishedAt,
        epochMs: publishedEpochMs,
      );
}

class AppUpdateService extends ChangeNotifier {
  static final AppUpdateService _instance = AppUpdateService._internal();
  factory AppUpdateService() => _instance;
  AppUpdateService._internal();

  static const MethodChannel _methodChannel =
      MethodChannel('com.tooler.tooler/app_updater');
  static const EventChannel _eventChannel =
      EventChannel('com.tooler.tooler/app_updater_events');

  static const String githubRepoUrl =
      'https://github.com/AyushHarinkhede/Tooler';
  static const String _prefLastSyncDayKey = 'tooler_last_update_sync_day';
  static const String _prefLastSeenVersionNameKey =
      'tooler_last_seen_version_name_v1';
  static const String _prefLastSeenVersionCodeKey =
      'tooler_last_seen_version_code_v1';
  static const String _prefPendingNotesCodeKey =
      'tooler_pending_release_notes_code_v1';
  static const String _prefPendingNotesTextKey =
      'tooler_pending_release_notes_text_v1';
  static const String _prefPendingPublishedCodeKey =
      'tooler_pending_published_code_v1';
  static const String _prefPendingPublishedTextKey =
      'tooler_pending_published_text_v1';
  static const String _prefPendingPublishedEpochKey =
      'tooler_pending_published_epoch_v1';
  static const String _prefAutoDownloadWifiOnlyKey =
      'tooler_auto_download_wifi_only_v1';

  /// Bundled display fallback matching pubspec.yaml (used strictly for UI
  /// display before PackageManager responds or in offline/headless contexts;
  /// update comparison logic always uses the live OS version fields).
  static const String fallbackVersionName = '1.0.80';
  static const int fallbackVersionCode = 43019;

  static const Map<int, String> _bundledReleaseNotes = {
    43019:
        'Weather tool upgraded with Open-Meteo DEM elevation API, MSL vs. ground surface pressure, Sea Level & Elevation spectrum card (before Activities & Allergies) with Rel. O2 and water boiling point chips, Lunar Phase bar moved right after Allergies, smooth Activities expand/collapse animations, region-aware Popular Cities (India: Nagpur -> metros -> Balaghat; Global: New Delhi -> Mumbai -> major cities), and offline cache preservation; Calculator backend fixed to match Google percentage semantics (1900-50% = 950) with hardened Dart & Kotlin parsing and region-aware Easter eggs (7/18); App Data Tamper Protection upgraded with native ToolerAppShield (FLAG_SECURE anti-screenshot/screen-record/Recents block, ContentCapture/Autofill exclusion, tapjacking guard, live Floating Calc FLAG_SECURE, hardened backup rules, RSA caption removed); Privacy Policy & Terms expanded and tightened with shield details across Settings & Welcome onboarding; and Tooler.html refreshed with 13 side-by-side iPhone Pro showcase frames for all 34 tools.',
    43018:
        'Added guided step-by-step Display over other apps setup (Android 13+ Restricted Settings walkthrough, English & Hindi copy, safe Settings intent fallbacks, live permission check, resume support, and Settings entry); removed Character Studio and added Finance Kit (offline GST, Loan EMI with yearly amortization, SIP/Step-Up SIP/FD/RD, Discount, and Split Bill calculators); and fixed app version display across Settings, About Developer, and Update App.',
    43017:
        'Fixed the Android Display over other apps permission guide for APK-installed apps: open Tooler App Info first to allow restricted settings, then return to Android\'s overlay permission page; clarified that Android controls this permission and alarms and timers work without it.',
    43016:
        'Matched Restart hold gauge and Battery widget to the 260-degree tick-marked SmoothRadialGauge with live UI-themed temperature inner arc; fixed BATTERY header truncation; added Currency Converter toggle to Number Clock widget; simplified 3-step Floating Window guide; themed Donate QR & PAY button, swapped ₹70/₹140 tiers without MOST LOVED badge, and linked GitHub Sponsors checkout; upgraded Step Counter to 24/7 background tracking with multi-sensor accelerometer/gyroscope anti-shake filtering; fixed updater compatibility for older builds (v1.0.70/v1.0.71) with clear signing-key reinstall guidance and automatic Update popup on Home; and refreshed README with transparent vector logos.',
    43015:
        'Fixed Android overlay permission flow (limiting Restricted Settings prompt to Android 15+); refined Home pull-to-refresh to a clean icon-and-tick badge; fixed Weather sun SVG clipping; upgraded OCR Scanner with per-word chips, entity detection, and Formatted/Words/Edit tabs; upgraded Color Picker with live Camera2 color sampling; sharpened all 8 Android home screen widgets with high-resolution lossless PNG rendering; refined Clock widget Day/Date aperture windows, sky phases, and counterweight tail cap; reordered Widget Studio with Edit above ratios, independent per-widget App/Device theme toggles, Battery dual-arc half-circle gauge, shortened Add button, and removed placement banner; upgraded Settings Home Layout with drag-and-drop tools, zero row captions, Digital/Analog Home Clock options, and Weather/Steps/Currency toggles; unified Welcome onboarding with single top progress bar, animated palette slider, Sounds & Alerts toggles, and scroll progress ring; converted Restart (red label, dual-arc half-circle 5s hold gauge) and About Developer into popup hover pages; and added a location-synced Donate support page with GitHub Sponsor, Coming soon on Play Store card, rounded-dot QR popup, and installed payment app sync.',
    43014:
        'Relative update publish timestamps (just now, min/hour/day/week/month/year ago); Home clock bar remembers your last Currency Converter pair; Weather pill opens in hover sheet with cleaner floating pull-to-refresh pill; 3-step Android 13+ Restricted Settings unlock guide for Floating Calculator overlay; clean 2x4 Widget Studio (pure names with fixed ratios or Free Size, locked fixed ratios on home screen); edge-to-edge resizable Circular Clock with Edit Dial options (Ticks, Dots, 123, Roman I-XII, Day/Date windows at 3 o\'clock or 12 & 6, Day/Night Sun/Moon phase); Tally Counter icon cleanup without 2x2 badge; and new live 2x2 Battery widget.',
    43013:
        'Clean Home screen (simplified \'Search tools\' hint, removed Recently Used/Customize strip & category chips); caption-free Settings with Play Protect label removed; upgraded App Data Tamper Protection backend to per-install HMAC-SHA256 across 10 stores with audit/re-seal; enhanced Data Protection & Backup (.tooler) moved exclusively under Security & Data Shield with background isolate crypto, envelope inspection, passphrase strength meter, restore preview, Replace/Merge mode, and integrity shield card; and About Developer contact links (Email, GitHub, LinkedIn, Instagram).',
    43012:
        'Fixed updater stale-APK bug so updates always pull the matching release build with real new features; live backend Published date/time from GitHub Releases & update.json (with local timezone); interactive floating PiP Basic Calculator over other apps (drag, tap/pinch-out to expand, resize grips, bottom X close target, synced theme & state); live online/offline/update status on Home Settings SVG toggle knobs; Clock card bounce overshoot fix; WCAG contrast & weather/update UI polish; and 48dp onboarding consent target.',
    43011:
        'Interactive floating PiP Basic Calculator window over other apps (top drag bar, tap/pinch-out to expand, corner resize grips, bottom drag-to-close X target, synced theme & state), live online/offline/update status on the Home Settings SVG toggle knobs (green/red/blue), Clock card top bounce overshoot fix keeping bouncy scroll physics, WCAG onColor contrast & weather/update UI polish, and 48dp onboarding consent target.',
    43010:
        'Home pull-to-refresh for Weather, AQI, Steps & Currency rates, safer top bar & Clock card bounce settling, Material You half-circle update progress gauge fix, post-update What\'s New notice, Published date/time info line, Auto-download over Wi-Fi toggle, and AGP 9.1.1 CI build fix.',
    43009:
        'Home pull-to-refresh for Weather, AQI, Steps & Currency rates, safer top bar & Clock card bounce settling, Material You half-circle update progress gauge fix, post-update What\'s New notice, published date/time info, and auto-download over Wi-Fi toggle.',
    43008:
        'Smoother UI pacing & scroll animations, redesigned 5-step Welcome onboarding & Home layout, realistic Clone call dialer & message alerts, more IR Remote brand logos with tactile animations, accurate rated battery mAh telemetry, deeper Security scan & junk cleanup, and the encrypted Secure Folder vault.',
  };

  static const Map<int, String> _bundledPublishedAt = {
    43019: '02 Jan 2027, 05:25 AM IST',
    43018: '31 Dec 2026, 02:19 AM IST',
    43017: '29 Dec 2026, 12:05 PM IST',
    43016: '29 Dec 2026, 11:45 AM IST',
    43015: '28 Dec 2026, 03:50 PM IST',
    43014: '28 Dec 2026, 06:05 AM IST',
    43013: '27 Dec 2026, 02:18 PM IST',
    43012: '26 Dec 2026, 01:15 PM IST',
    43011: '26 Dec 2026, 05:31 AM IST',
    43010: '25 Dec 2026, 02:29 PM IST',
    43009: '25 Dec 2026, 04:22 AM IST',
  };

  static const String _defaultUpgradeHighlights =
      'Matched Restart & Battery 260-degree gauges; Clock widget Currency Converter toggle; simplified Floating Window guide; themed Donate QR & GitHub Sponsors checkout; 24/7 anti-shake Step Counter; automatic Home Update popup & older-build updater fixes; and refreshed README with transparent logos.';

  StreamSubscription<dynamic>? _eventSub;
  Future<bool>? _dailySyncFuture;
  DateTime? _activeSyncDate;

  AppUpdateStatus _status = AppUpdateStatus.idle;
  double _progress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = -1;
  int _speedBytesPerSec = 0;
  int _etaSeconds = -1;
  String _message = '';
  String _errorCode = '';
  String _apkPath = '';

  String _currentVersionName = '';
  int _currentVersionCode = 0;
  String _remoteVersionName = '';
  int _remoteVersionCode = 0;
  String _releaseNotes = '';
  int _notesVersionCode = 0;
  String _publishedAt = '';
  int _publishedEpochMs = -1;
  int _publishedVersionCode = 0;
  bool _autoDownloadWifiOnly = true;
  bool _wifiPrefLoaded = false;
  int _localApkBytes = -1;
  String _localApkSource = '';
  bool _localUpgradeReady = false;
  bool _isSavingToFiles = false;
  String _lastSavedFilesLocation = '';
  String _commitSha = '';
  String _sourceLabel = 'Official Build';
  bool _hasCheckedRemote = false;
  bool _isCheckingRemote = false;
  bool _updateAvailable = false;

  AppUpdateStatus get status => _status;
  double get progress => _progress;
  int get receivedBytes => _receivedBytes;
  int get totalBytes => _totalBytes;
  int get localApkBytes => _localApkBytes;
  String get localApkSource => _localApkSource;
  bool get localUpgradeReady => _localUpgradeReady;
  bool get isSavingToFiles => _isSavingToFiles;
  String get lastSavedFilesLocation => _lastSavedFilesLocation;
  int get effectiveTotalBytes =>
      _totalBytes > 0 ? _totalBytes : _localApkBytes;
  int get speedBytesPerSec => _speedBytesPerSec;
  int get etaSeconds => _etaSeconds;
  String get message => _message;
  String get errorCode => _errorCode;
  bool get isSignatureMismatch => _errorCode == 'signature_mismatch';
  String get apkPath => _apkPath;

  String get currentVersionName => _currentVersionName;
  int get currentVersionCode => _currentVersionCode;
  String get displayVersionName =>
      _currentVersionName.isNotEmpty ? _currentVersionName : fallbackVersionName;
  int get displayVersionCode =>
      _currentVersionCode > 0 ? _currentVersionCode : fallbackVersionCode;
  String get displayVersionLabel =>
      'v$displayVersionName ($displayVersionCode)';
  String get remoteVersionName => _remoteVersionName;
  int get remoteVersionCode => _remoteVersionCode;
  String get releaseNotes =>
      _notesVersionCode == _remoteVersionCode &&
              _remoteVersionCode >= _currentVersionCode
          ? _releaseNotes
          : '';
  String get publishedAt =>
      _publishedVersionCode == _remoteVersionCode &&
              _remoteVersionCode >= _currentVersionCode
          ? _publishedAt
          : '';
  int get publishedEpochMs =>
      _publishedVersionCode == _remoteVersionCode &&
              _remoteVersionCode >= _currentVersionCode
          ? _publishedEpochMs
          : -1;
  String get publishedRelativeLabel => formatPublishedRelative(
        publishedAt,
        epochMs: publishedEpochMs,
      );
  bool get autoDownloadWifiOnly => _autoDownloadWifiOnly;
  String get commitSha => _commitSha;
  String get sourceLabel => _sourceLabel;
  bool get hasCheckedRemote => _hasCheckedRemote;
  bool get isCheckingRemote => _isCheckingRemote;
  bool get updateAvailable => _updateAvailable;

  int get percent => (_progress * 100.0).round().clamp(0, 100);

  bool get isBusy =>
      _status == AppUpdateStatus.checking ||
      _status == AppUpdateStatus.downloading ||
      _status == AppUpdateStatus.verifying ||
      _status == AppUpdateStatus.replacing;

  Future<void> loadAutoDownloadWifiPreference() async {
    if (_wifiPrefLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_prefAutoDownloadWifiOnlyKey)) {
        _autoDownloadWifiOnly =
            prefs.getBool(_prefAutoDownloadWifiOnlyKey) ?? true;
      } else {
        _autoDownloadWifiOnly = true;
      }
      _wifiPrefLoaded = true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setAutoDownloadWifiOnly(bool enabled) async {
    _autoDownloadWifiOnly = enabled;
    _wifiPrefLoaded = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoDownloadWifiOnlyKey, enabled);
    } catch (_) {}
  }

  Future<bool> isOnUnmeteredWifi() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('isOnUnmeteredWifi');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  void ensureListening() {
    if (_eventSub != null) return;
    try {
      _eventSub = _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          if (event is! Map) return;
          _applyEvent(event);
        },
        onError: (_) {},
      );
    } catch (_) {
      // EventChannel unavailable in headless environments
    }
  }

  void _applyEvent(Map<dynamic, dynamic> event) {
    final rawStatus = (event['status'] as String?) ?? 'idle';
    _status = _parseStatus(rawStatus);
    _progress =
        ((event['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
    _receivedBytes = (event['receivedBytes'] as num?)?.toInt() ?? 0;
    final incomingTotal = (event['totalBytes'] as num?)?.toInt() ?? -1;
    if (incomingTotal > 0 || rawStatus == 'idle') {
      _totalBytes = incomingTotal;
    }
    _speedBytesPerSec = (event['speedBytesPerSec'] as num?)?.toInt() ?? 0;
    _etaSeconds = (event['etaSeconds'] as num?)?.toInt() ?? -1;
    _message = _sanitizeUiMessage((event['message'] as String?) ?? '');
    final incomingErrorCode = (event['errorCode'] as String?)?.trim() ?? '';
    if (_status == AppUpdateStatus.error) {
      _errorCode = incomingErrorCode;
    } else {
      _errorCode = '';
    }
    _apkPath = (event['apkPath'] as String?) ?? _apkPath;

    final curName = event['currentVersionName'] as String?;
    if (curName != null && curName.isNotEmpty) _currentVersionName = curName;
    final curCode = (event['currentVersionCode'] as num?)?.toInt();
    if (curCode != null && curCode > 0) _currentVersionCode = curCode;

    final remName = event['remoteVersionName'] as String?;
    if (remName != null && remName.isNotEmpty) {
      _remoteVersionName = remName;
      _hasCheckedRemote = true;
    }
    final remCode = (event['remoteVersionCode'] as num?)?.toInt();
    if (remCode != null && remCode > 0) {
      _remoteVersionCode = remCode;
    }
    final pubAt = event['publishedAt'] as String?;
    final pubEpoch = (event['publishedEpochMs'] as num?)?.toInt() ?? -1;
    if (pubAt != null && pubAt.trim().isNotEmpty) {
      _publishedAt = pubAt.trim();
      _publishedEpochMs = pubEpoch > 0 ? pubEpoch : -1;
      if (_remoteVersionCode > 0) _publishedVersionCode = _remoteVersionCode;
    } else if (pubEpoch > 0) {
      _publishedEpochMs = pubEpoch;
      if (_remoteVersionCode > 0) _publishedVersionCode = _remoteVersionCode;
    }
    final sha = event['commitSha'] as String?;
    if (sha != null && sha.isNotEmpty) _commitSha = sha;
    final src = event['sourceLabel'] as String?;
    if (src != null && src.isNotEmpty) _sourceLabel = src;
    final savedLoc = event['savedFilesLocation'] as String?;
    if (savedLoc != null && savedLoc.isNotEmpty) {
      _lastSavedFilesLocation = savedLoc;
    }

    if (_remoteVersionCode > 0 || _remoteVersionName.isNotEmpty) {
      _updateAvailable = _remoteVersionCode > 0
          ? _remoteVersionCode > _currentVersionCode
          : _remoteVersionName != _currentVersionName;
    }
    notifyListeners();
  }

  AppUpdateStatus _parseStatus(String raw) {
    switch (raw) {
      case 'checking':
        return AppUpdateStatus.checking;
      case 'downloading':
        return AppUpdateStatus.downloading;
      case 'verifying':
        return AppUpdateStatus.verifying;
      case 'replacing':
        return AppUpdateStatus.replacing;
      case 'ready':
        return AppUpdateStatus.ready;
      case 'installing':
        return AppUpdateStatus.installing;
      case 'needs_permission':
        return AppUpdateStatus.needsPermission;
      case 'error':
        return AppUpdateStatus.error;
      default:
        return AppUpdateStatus.idle;
    }
  }

  /// Queries local package version and optionally checks remote GitHub repo
  /// for remote Tooler.apk version + byte size without downloading the binary.
  Future<void> checkForUpdate({bool fetchRemote = true}) async {
    ensureListening();
    try {
      final info = await _methodChannel.invokeMethod<dynamic>('getCurrentVersionInfo');
      if (info is Map) {
        _currentVersionName =
            (info['versionName'] as String?) ?? _currentVersionName;
        _currentVersionCode =
            (info['versionCode'] as num?)?.toInt() ?? _currentVersionCode;
        final cachedRemoteBytes =
            (info['remoteTotalBytes'] as num?)?.toInt() ?? -1;
        if (cachedRemoteBytes > 0 && _totalBytes <= 0) {
          _totalBytes = cachedRemoteBytes;
        }
        final localBytes = (info['localApkBytes'] as num?)?.toInt() ?? -1;
        if (localBytes > 0) _localApkBytes = localBytes;
        final localSrc = info['localApkSource'] as String? ?? '';
        if (localSrc.isNotEmpty) _localApkSource = localSrc;
        final savedLoc = info['savedFilesLocation'] as String? ?? '';
        if (savedLoc.isNotEmpty) {
          _lastSavedFilesLocation = savedLoc;
        } else if (localSrc.startsWith('Downloads')) {
          _lastSavedFilesLocation = localSrc;
        }
        _localUpgradeReady = info['localUpgradeReady'] as bool? ?? false;
        final cachedRemoteName = info['remoteVersionName'] as String? ?? '';
        if (cachedRemoteName.isNotEmpty) {
          _remoteVersionName = cachedRemoteName;
        }
        final cachedRemoteCode =
            (info['remoteVersionCode'] as num?)?.toInt() ?? 0;
        if (cachedRemoteCode > 0) {
          _remoteVersionCode = cachedRemoteCode;
        }
        final cachedPublished = (info['publishedAt'] as String?)?.trim() ?? '';
        final cachedPublishedEpoch =
            (info['publishedEpochMs'] as num?)?.toInt() ?? -1;
        if ((cachedPublished.isNotEmpty || cachedPublishedEpoch > 0) &&
            cachedRemoteCode > 0) {
          if (cachedPublished.isNotEmpty) _publishedAt = cachedPublished;
          _publishedEpochMs =
              cachedPublishedEpoch > 0 ? cachedPublishedEpoch : -1;
          _publishedVersionCode = cachedRemoteCode;
        }
        final cachedSha = info['commitSha'] as String? ?? '';
        if (cachedSha.isNotEmpty) _commitSha = cachedSha;
      }
    } catch (_) {}

    if (!fetchRemote || isBusy || _isCheckingRemote) {
      notifyListeners();
      return;
    }

    _isCheckingRemote = true;
    _hasCheckedRemote = false;
    notifyListeners();
    try {
      final meta = await _methodChannel.invokeMethod<dynamic>('checkForUpdate');
      if (meta is Map && meta['ok'] == true) {
        _currentVersionName =
            (meta['currentVersionName'] as String?) ?? _currentVersionName;
        _currentVersionCode =
            (meta['currentVersionCode'] as num?)?.toInt() ?? _currentVersionCode;
        _remoteVersionName = (meta['remoteVersionName'] as String?) ?? '';
        _remoteVersionCode = (meta['remoteVersionCode'] as num?)?.toInt() ?? 0;
        _notesVersionCode = _remoteVersionCode;
        _releaseNotes = (meta['releaseNotes'] as String?)?.trim() ?? '';
        _publishedVersionCode = _remoteVersionCode;
        _publishedAt = (meta['publishedAt'] as String?)?.trim() ?? '';
        final metaEpoch = (meta['publishedEpochMs'] as num?)?.toInt() ?? -1;
        _publishedEpochMs = metaEpoch > 0 ? metaEpoch : -1;
        _hasCheckedRemote =
            _remoteVersionCode > 0 || _remoteVersionName.isNotEmpty;
        final bytes = (meta['totalBytes'] as num?)?.toInt() ?? -1;
        if (bytes > 0) _totalBytes = bytes;
        final localBytes = (meta['localApkBytes'] as num?)?.toInt() ?? -1;
        if (localBytes > 0) _localApkBytes = localBytes;
        final localSrc = meta['localApkSource'] as String? ?? '';
        if (localSrc.isNotEmpty) _localApkSource = localSrc;
        final savedLoc = meta['savedFilesLocation'] as String? ?? '';
        if (savedLoc.isNotEmpty) {
          _lastSavedFilesLocation = savedLoc;
        } else if (localSrc.startsWith('Downloads')) {
          _lastSavedFilesLocation = localSrc;
        }
        _commitSha = (meta['commitSha'] as String?) ?? _commitSha;
        _sourceLabel = (meta['sourceLabel'] as String?) ?? _sourceLabel;
        _updateAvailable = _remoteVersionCode > 0
            ? _remoteVersionCode > _currentVersionCode
            : _hasCheckedRemote && meta['updateAvailable'] == true;
        if (_remoteVersionCode > 0 && _releaseNotes.isNotEmpty) {
          await _persistPendingReleaseNotes(_remoteVersionCode, _releaseNotes);
        }
        if (_remoteVersionCode > 0 &&
            (_publishedAt.isNotEmpty || _publishedEpochMs > 0)) {
          await _persistPendingPublishedAt(
            _remoteVersionCode,
            _publishedAt,
            epochMs: _publishedEpochMs,
          );
        }
        if (_hasCheckedRemote) {
          await _persistSyncDay(_activeSyncDate ?? DateTime.now());
        }
      } else if (meta is Map) {
        final localBytes = (meta['localApkBytes'] as num?)?.toInt() ?? -1;
        if (localBytes > 0) _localApkBytes = localBytes;
        final localSrc = meta['localApkSource'] as String? ?? '';
        if (localSrc.isNotEmpty) _localApkSource = localSrc;
      }
    } catch (_) {
      // Offline / headless test fallback: fail quietly during passive metadata check
    } finally {
      _isCheckingRemote = false;
      notifyListeners();
    }
  }

  static String _formatDayKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _persistSyncDay(DateTime dt) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefLastSyncDayKey, _formatDayKey(dt));
    } catch (_) {
      // Safe fallback if SharedPreferences unavailable
    }
  }

  Future<void> _persistPendingReleaseNotes(int versionCode, String notes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefPendingNotesCodeKey, versionCode);
      await prefs.setString(_prefPendingNotesTextKey, notes.trim());
    } catch (_) {}
  }

  Future<void> _persistPendingPublishedAt(
    int versionCode,
    String publishedAt, {
    int epochMs = -1,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefPendingPublishedCodeKey, versionCode);
      await prefs.setString(_prefPendingPublishedTextKey, publishedAt.trim());
      if (epochMs > 0) {
        await prefs.setInt(_prefPendingPublishedEpochKey, epochMs);
      } else {
        await prefs.remove(_prefPendingPublishedEpochKey);
      }
    } catch (_) {}
  }

  /// Splits plain-text release notes into concise, user-facing bullet highlights.
  static List<String> parseReleaseHighlights(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return const <String>[];

    final Iterable<String> parts;
    if (cleaned.contains('\n')) {
      parts = cleaned.split('\n');
    } else if (cleaned.contains(';')) {
      parts = cleaned.split(';');
    } else if (cleaned.contains(',')) {
      parts = cleaned.split(RegExp(r',\s+'));
    } else {
      parts = <String>[cleaned];
    }

    final highlights = <String>[];
    for (final part in parts) {
      var item = part.trim().replaceFirst(RegExp(r'^[-*•]\s*'), '');
      item = item.replaceFirst(RegExp(r'^and\s+', caseSensitive: false), '');
      item = item.replaceFirst(RegExp(r'[.]+$'), '').trim();
      if (item.isEmpty) continue;
      final formatted = item[0].toUpperCase() + item.substring(1);
      highlights.add(formatted);
      if (highlights.length >= 8) break;
    }
    return highlights;
  }

  /// Detects if the installed Tooler version changed upward from the last
  /// acknowledged version. First-run installs silently record the current
  /// version so existing tests and fresh onboarding users are never interrupted.
  Future<AppWhatsNewInfo?> checkForPostUpdateWhatsNew() async {
    if (_currentVersionCode <= 0 && _currentVersionName.isEmpty) {
      await checkForUpdate(fetchRemote: false);
    }
    if (_currentVersionCode <= 0 && _currentVersionName.isEmpty) {
      return null;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final int? lastCode = prefs.getInt(_prefLastSeenVersionCodeKey);
      final String lastName = prefs.getString(_prefLastSeenVersionNameKey) ?? '';

      if ((lastCode == null || lastCode <= 0) && lastName.isEmpty) {
        await prefs.setInt(_prefLastSeenVersionCodeKey, _currentVersionCode);
        await prefs.setString(_prefLastSeenVersionNameKey, _currentVersionName);
        return null;
      }

      final bool codeUpgraded = lastCode != null &&
          lastCode > 0 &&
          _currentVersionCode > 0 &&
          _currentVersionCode > lastCode;
      final bool nameUpgraded =
          (lastCode == null || lastCode <= 0 || _currentVersionCode == lastCode) &&
              lastName.isNotEmpty &&
              _currentVersionName.isNotEmpty &&
              _currentVersionName != lastName;

      if (!codeUpgraded && !nameUpgraded) {
        return null;
      }

      String rawNotes = '';
      final int? savedNotesCode = prefs.getInt(_prefPendingNotesCodeKey);
      final String savedNotesText =
          prefs.getString(_prefPendingNotesTextKey)?.trim() ?? '';
      if (savedNotesCode != null &&
          savedNotesCode == _currentVersionCode &&
          savedNotesText.isNotEmpty) {
        rawNotes = savedNotesText;
      } else if (_notesVersionCode == _currentVersionCode &&
          _releaseNotes.isNotEmpty) {
        rawNotes = _releaseNotes;
      } else {
        rawNotes = _bundledReleaseNotes[_currentVersionCode] ??
            _defaultUpgradeHighlights;
      }

      String resolvedPublished = '';
      int resolvedPublishedEpochMs = -1;
      final int? savedPubCode = prefs.getInt(_prefPendingPublishedCodeKey);
      final String savedPubText =
          prefs.getString(_prefPendingPublishedTextKey)?.trim() ?? '';
      final int savedPubEpoch = prefs.getInt(_prefPendingPublishedEpochKey) ?? -1;
      if (savedPubCode != null &&
          savedPubCode == _currentVersionCode &&
          (savedPubText.isNotEmpty || savedPubEpoch > 0)) {
        resolvedPublished = savedPubText;
        resolvedPublishedEpochMs = savedPubEpoch > 0 ? savedPubEpoch : -1;
      } else if (_publishedVersionCode == _currentVersionCode &&
          (_publishedAt.isNotEmpty || _publishedEpochMs > 0)) {
        resolvedPublished = _publishedAt;
        resolvedPublishedEpochMs =
            _publishedEpochMs > 0 ? _publishedEpochMs : -1;
      } else {
        resolvedPublished = _bundledPublishedAt[_currentVersionCode] ?? '';
      }

      final highlights = parseReleaseHighlights(rawNotes);
      return AppWhatsNewInfo(
        previousVersionName: lastName,
        previousVersionCode: lastCode ?? 0,
        versionName: _currentVersionName,
        versionCode: _currentVersionCode,
        highlights: highlights.isNotEmpty
            ? highlights
            : parseReleaseHighlights(_defaultUpgradeHighlights),
        publishedAt: resolvedPublished,
        publishedEpochMs: resolvedPublishedEpochMs,
      );
    } catch (_) {
      return null;
    }
  }

  /// Persists the newly seen version so the What's New notice will not
  /// re-appear until the next app update.
  Future<void> acknowledgeWhatsNew(AppWhatsNewInfo info) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefLastSeenVersionCodeKey, info.versionCode);
      await prefs.setString(_prefLastSeenVersionNameKey, info.versionName);
      if (prefs.getInt(_prefPendingNotesCodeKey) == info.versionCode) {
        await prefs.remove(_prefPendingNotesCodeKey);
        await prefs.remove(_prefPendingNotesTextKey);
      }
      if (prefs.getInt(_prefPendingPublishedCodeKey) == info.versionCode) {
        await prefs.remove(_prefPendingPublishedCodeKey);
        await prefs.remove(_prefPendingPublishedTextKey);
        await prefs.remove(_prefPendingPublishedEpochKey);
      }
    } catch (_) {}
  }

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static const Map<String, int> _tzOffsetMinutes = {
    'UTC': 0,
    'GMT': 0,
    'WET': 0,
    'WEST': 60,
    'BST': 60,
    'CET': 60,
    'CEST': 120,
    'EET': 120,
    'EEST': 180,
    'MSK': 180,
    'GST': 240,
    'PKT': 300,
    'IST': 330,
    'NPT': 345,
    'BDT': 360,
    'ICT': 420,
    'SGT': 480,
    'HKT': 480,
    'CST': -360,
    'CDT': -300,
    'JST': 540,
    'KST': 540,
    'AWST': 480,
    'ACST': 570,
    'AEST': 600,
    'AEDT': 660,
    'NZST': 720,
    'NZDT': 780,
    'BRT': -180,
    'EST': -300,
    'EDT': -240,
    'MST': -420,
    'MDT': -360,
    'PST': -480,
    'PDT': -420,
  };

  /// Parses ISO-8601 timestamps or formatted release timestamps like
  /// `"27 Dec 2026, 02:18 PM IST"` into a UTC [DateTime].
  static DateTime? parsePublishedDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso.toUtc();

    final match = RegExp(
      r'^(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})(?:,\s*(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(AM|PM)?(?:\s+([A-Za-z0-9:+\-]+))?)?$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;

    final int? day = int.tryParse(match.group(1) ?? '');
    final String monthKey = (match.group(2) ?? '').toLowerCase();
    final int? month = _monthMap[monthKey.length >= 3 ? monthKey.substring(0, 3) : monthKey];
    final int? year = int.tryParse(match.group(3) ?? '');
    if (day == null || month == null || year == null || day < 1 || day > 31) {
      return null;
    }

    int hour = int.tryParse(match.group(4) ?? '0') ?? 0;
    final int minute = int.tryParse(match.group(5) ?? '0') ?? 0;
    final int second = int.tryParse(match.group(6) ?? '0') ?? 0;
    final String amPm = (match.group(7) ?? '').toUpperCase();
    if (amPm == 'PM' && hour < 12) hour += 12;
    if (amPm == 'AM' && hour == 12) hour = 0;

    final String tzRaw = (match.group(8) ?? '').trim().toUpperCase();
    final int? offsetMinutes = _resolveTzOffsetMinutes(tzRaw);
    if (offsetMinutes != null) {
      return DateTime.utc(year, month, day, hour, minute, second)
          .subtract(Duration(minutes: offsetMinutes));
    }
    return DateTime(year, month, day, hour, minute, second).toUtc();
  }

  static int? _resolveTzOffsetMinutes(String tzRaw) {
    if (tzRaw.isEmpty) return null;
    final known = _tzOffsetMinutes[tzRaw];
    if (known != null) return known;
    final offsetMatch = RegExp(
      r'^(?:GMT|UTC)?([+-])(\d{1,2})(?::?(\d{2}))?$',
    ).firstMatch(tzRaw);
    if (offsetMatch != null) {
      final int sign = offsetMatch.group(1) == '-' ? -1 : 1;
      final int h = int.tryParse(offsetMatch.group(2) ?? '0') ?? 0;
      final int m = int.tryParse(offsetMatch.group(3) ?? '0') ?? 0;
      return sign * (h * 60 + m);
    }
    return null;
  }

  /// Formats a release publish timestamp as concise relative age
  /// (`just now`, `1 min ago`, `2 hours ago`, `1 day ago`, `2 weeks ago`,
  /// `1 month ago`, `1 year ago`) with zero date, clock time, or GMT suffix.
  static String formatPublishedRelative(
    String raw, {
    int epochMs = -1,
    DateTime? now,
  }) {
    final DateTime? target = epochMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true)
        : parsePublishedDate(raw);
    if (target == null) return '';

    final DateTime reference = (now ?? DateTime.now()).toUtc();
    final Duration diff = reference.difference(target.toUtc());
    if (diff.isNegative || diff.inSeconds < 60) {
      return 'just now';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} min ago';
    }
    if (diff.inHours < 24) {
      final int h = diff.inHours;
      return '$h ${h == 1 ? 'hour' : 'hours'} ago';
    }
    if (diff.inDays < 7) {
      final int d = diff.inDays;
      return '$d ${d == 1 ? 'day' : 'days'} ago';
    }
    if (diff.inDays < 30) {
      final int w = diff.inDays ~/ 7;
      return '$w ${w == 1 ? 'week' : 'weeks'} ago';
    }
    if (diff.inDays < 365) {
      final int mo = diff.inDays ~/ 30;
      return '$mo ${mo == 1 ? 'month' : 'months'} ago';
    }
    final int y = diff.inDays ~/ 365;
    return '$y ${y == 1 ? 'year' : 'years'} ago';
  }

  /// Syncs GitHub update state at most ONCE per calendar day on app open.
  /// Returns true only when the remote APK is strictly newer than the
  /// currently installed APK so HomeScreen can present the update hover page.
  Future<bool> syncOncePerDayIfNeeded({DateTime? now}) {
    if (_dailySyncFuture != null) return _dailySyncFuture!;
    final effectiveNow = now ?? DateTime.now();
    _activeSyncDate = effectiveNow;
    final future = _runDailySync(effectiveNow);
    _dailySyncFuture = future;
    future.whenComplete(() {
      if (identical(_dailySyncFuture, future)) {
        _dailySyncFuture = null;
      }
      _activeSyncDate = null;
    });
    return future;
  }

  Future<bool> _runDailySync(DateTime now) async {
    if (isBusy) return false;
    if (_updateAvailable) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastDay = prefs.getString(_prefLastSyncDayKey);
      if (lastDay == _formatDayKey(now)) {
        return false;
      }
    } catch (_) {
      return false;
    }

    _hasCheckedRemote = false;
    await checkForUpdate(fetchRemote: true);
    if (!_hasCheckedRemote) return false;
    return _updateAvailable;
  }

  Future<bool> startUpdate() async {
    ensureListening();
    _status = AppUpdateStatus.checking;
    _progress = 0.02;
    _receivedBytes = 0;
    _speedBytesPerSec = 0;
    _etaSeconds = -1;
    _errorCode = '';
    _message = 'Checking for latest update...';
    notifyListeners();

    try {
      final res = await _methodChannel.invokeMethod<bool>('startUpdate');
      return res ?? true;
    } on MissingPluginException {
      _status = AppUpdateStatus.error;
      _progress = 0.0;
      _message = 'Android native updater is only supported on Android devices.';
      notifyListeners();
      return false;
    } catch (e) {
      _status = AppUpdateStatus.error;
      _progress = 0.0;
      _message = _sanitizeUiMessage('Failed to start update: $e');
      notifyListeners();
      return false;
    }
  }

  Future<bool> cancelUpdate() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('cancelUpdate');
      if (ok == true) {
        _status = AppUpdateStatus.idle;
        _progress = 0.0;
        _receivedBytes = 0;
        _speedBytesPerSec = 0;
        _etaSeconds = -1;
        _message = 'Download canceled.';
        notifyListeners();
      }
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> launchPendingInstall() async {
    ensureListening();
    try {
      final ok =
          await _methodChannel.invokeMethod<bool>('launchPendingInstall');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> saveApkToFiles() async {
    if (_isSavingToFiles) return null;
    ensureListening();
    _isSavingToFiles = true;
    notifyListeners();
    try {
      final res = await _methodChannel.invokeMethod<dynamic>('saveApkToFiles');
      if (res is Map && res['ok'] == true) {
        final loc = res['savedLocation']?.toString() ?? '';
        if (loc.isNotEmpty) {
          _lastSavedFilesLocation = loc;
          _localApkSource = res['localApkSource']?.toString() ?? loc;
        }
        final bytes = (res['localApkBytes'] as num?)?.toInt() ?? -1;
        if (bytes > 0) _localApkBytes = bytes;
        return loc;
      }
      if (res is Map && (res['error']?.toString().isNotEmpty ?? false)) {
        _status = AppUpdateStatus.error;
        _message = _sanitizeUiMessage(res['error'].toString());
      }
    } catch (_) {
    } finally {
      _isSavingToFiles = false;
      notifyListeners();
    }
    return null;
  }

  Future<bool> syncAndInstallFromFiles() async {
    ensureListening();
    try {
      final ok =
          await _methodChannel.invokeMethod<bool>('syncAndInstallFromFiles');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('openInstallPermissionSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> canInstallUnknownPackages() async {
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('canInstallUnknownPackages');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes >= 1000 * 1000 * 1000) {
      return '${(bytes / 1000000000).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1000 * 1000) {
      return '${(bytes / 1000000).toStringAsFixed(2)} MB';
    }
    if (bytes >= 1000) {
      return '${(bytes / 1000).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  String formatTotalApkSize() => formatBytes(effectiveTotalBytes);

  String formatLocalApkSize() => formatBytes(_localApkBytes);

  String formatBytesProgress() {
    if (_status == AppUpdateStatus.downloading && _totalBytes > 0) {
      final recMb = (_receivedBytes / 1000000).toStringAsFixed(2);
      final totMb = (_totalBytes / 1000000).toStringAsFixed(2);
      return '$recMb / $totMb MB';
    }
    if (_receivedBytes <= 0) {
      return _totalBytes > 0 ? formatBytes(_totalBytes) : '';
    }
    final recMb = (_receivedBytes / 1000000).toStringAsFixed(2);
    if (_totalBytes > 0) {
      final totMb = (_totalBytes / 1000000).toStringAsFixed(2);
      return '$recMb / $totMb MB';
    }
    return '$recMb MB';
  }

  String formatSpeedOnly() {
    if (_status != AppUpdateStatus.downloading) return '';
    if (_speedBytesPerSec >= 1000 * 1000) {
      return '${(_speedBytesPerSec / 1000000).toStringAsFixed(1)} MB/s';
    }
    if (_speedBytesPerSec > 0) {
      return '${formatBytes(_speedBytesPerSec)}/s';
    }
    return '';
  }

  String formatSpeedAndEta() {
    if (_status != AppUpdateStatus.downloading) return '';
    final speedStr = formatSpeedOnly();
    final etaStr = _etaSeconds > 0
        ? (_etaSeconds >= 60
            ? '~${(_etaSeconds / 60).ceil()}m left'
            : '~${_etaSeconds}s left')
        : '';
    if (speedStr.isNotEmpty && etaStr.isNotEmpty) return '$speedStr • $etaStr';
    return speedStr.isNotEmpty ? speedStr : etaStr;
  }

  static String _sanitizeUiMessage(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    if (lower.contains('github') ||
        lower.contains('githubusercontent') ||
        lower.contains('ayushharinkhede') ||
        lower.contains('http://') ||
        lower.contains('https://')) {
      if (lower.contains('host') ||
          lower.contains('connect') ||
          lower.contains('timeout') ||
          lower.contains('reach')) {
        return 'Update server unreachable. Check your internet and try again.';
      }
      return 'Unable to fetch update package. Please retry.';
    }
    return trimmed;
  }

  @visibleForTesting
  void resetForTest() {
    _eventSub?.cancel();
    _eventSub = null;
    _dailySyncFuture = null;
    _activeSyncDate = null;
    _status = AppUpdateStatus.idle;
    _progress = 0.0;
    _receivedBytes = 0;
    _totalBytes = -1;
    _speedBytesPerSec = 0;
    _etaSeconds = -1;
    _message = '';
    _errorCode = '';
    _apkPath = '';
    _currentVersionName = '';
    _currentVersionCode = 0;
    _remoteVersionName = '';
    _remoteVersionCode = 0;
    _releaseNotes = '';
    _notesVersionCode = 0;
    _publishedAt = '';
    _publishedEpochMs = -1;
    _publishedVersionCode = 0;
    _autoDownloadWifiOnly = true;
    _wifiPrefLoaded = false;
    _localApkBytes = -1;
    _localApkSource = '';
    _localUpgradeReady = false;
    _isSavingToFiles = false;
    _lastSavedFilesLocation = '';
    _commitSha = '';
    _sourceLabel = 'Official Build';
    _hasCheckedRemote = false;
    _isCheckingRemote = false;
    _updateAvailable = false;
    notifyListeners();
  }
}
