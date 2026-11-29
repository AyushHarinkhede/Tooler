import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  StreamSubscription<dynamic>? _eventSub;

  AppUpdateStatus _status = AppUpdateStatus.idle;
  double _progress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = -1;
  int _speedBytesPerSec = 0;
  int _etaSeconds = -1;
  String _message = '';
  String _apkPath = '';

  String _currentVersionName = '1.0.49';
  int _currentVersionCode = 40002;
  String _remoteVersionName = '';
  int _remoteVersionCode = 0;
  String _commitSha = '';
  String _sourceLabel = 'main/Tooler.apk';
  bool _hasCheckedRemote = false;
  bool _isCheckingRemote = false;
  bool _updateAvailable = false;

  AppUpdateStatus get status => _status;
  double get progress => _progress;
  int get receivedBytes => _receivedBytes;
  int get totalBytes => _totalBytes;
  int get speedBytesPerSec => _speedBytesPerSec;
  int get etaSeconds => _etaSeconds;
  String get message => _message;
  String get apkPath => _apkPath;

  String get currentVersionName => _currentVersionName;
  int get currentVersionCode => _currentVersionCode;
  String get remoteVersionName => _remoteVersionName;
  int get remoteVersionCode => _remoteVersionCode;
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
    _message = (event['message'] as String?) ?? '';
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
    final sha = event['commitSha'] as String?;
    if (sha != null && sha.isNotEmpty) _commitSha = sha;
    final src = event['sourceLabel'] as String?;
    if (src != null && src.isNotEmpty) _sourceLabel = src;

    if (_remoteVersionCode > 0 || _remoteVersionName.isNotEmpty) {
      if (_remoteVersionCode > 0 && _remoteVersionCode < _currentVersionCode) {
        _updateAvailable = false;
      } else {
        _updateAvailable = _remoteVersionCode > _currentVersionCode ||
            (_remoteVersionName.isNotEmpty &&
                _remoteVersionName != _currentVersionName);
      }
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
        final cachedRemoteName = info['remoteVersionName'] as String? ?? '';
        if (cachedRemoteName.isNotEmpty) {
          _remoteVersionName = cachedRemoteName;
        }
        final cachedRemoteCode =
            (info['remoteVersionCode'] as num?)?.toInt() ?? 0;
        if (cachedRemoteCode > 0) {
          _remoteVersionCode = cachedRemoteCode;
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
    notifyListeners();
    try {
      final meta = await _methodChannel.invokeMethod<dynamic>('checkForUpdate');
      if (meta is Map && meta['ok'] == true) {
        _hasCheckedRemote = true;
        _remoteVersionName =
            (meta['remoteVersionName'] as String?) ?? _remoteVersionName;
        _remoteVersionCode =
            (meta['remoteVersionCode'] as num?)?.toInt() ?? _remoteVersionCode;
        final bytes = (meta['totalBytes'] as num?)?.toInt() ?? -1;
        if (bytes > 0) _totalBytes = bytes;
        _commitSha = (meta['commitSha'] as String?) ?? _commitSha;
        _sourceLabel = (meta['sourceLabel'] as String?) ?? _sourceLabel;
        _updateAvailable = meta['updateAvailable'] as bool? ?? false;
      }
    } catch (_) {
      // Offline / headless test fallback: fail quietly during passive metadata check
    } finally {
      _isCheckingRemote = false;
      notifyListeners();
    }
  }

  Future<bool> startUpdate() async {
    ensureListening();
    _status = AppUpdateStatus.checking;
    _progress = 0.02;
    _receivedBytes = 0;
    _speedBytesPerSec = 0;
    _etaSeconds = -1;
    _message = 'Connecting to GitHub repository...';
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
      _message = 'Failed to start update: $e';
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

  String formatTotalApkSize() => formatBytes(_totalBytes);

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

  String formatSpeedAndEta() {
    if (_status != AppUpdateStatus.downloading) return '';
    final String speedStr;
    if (_speedBytesPerSec >= 1000 * 1000) {
      speedStr = '${(_speedBytesPerSec / 1000000).toStringAsFixed(1)} MB/s';
    } else if (_speedBytesPerSec > 0) {
      speedStr = '${formatBytes(_speedBytesPerSec)}/s';
    } else {
      speedStr = '';
    }
    final etaStr = _etaSeconds > 0
        ? (_etaSeconds >= 60
            ? '~${(_etaSeconds / 60).ceil()}m left'
            : '~${_etaSeconds}s left')
        : '';
    if (speedStr.isNotEmpty && etaStr.isNotEmpty) return '$speedStr • $etaStr';
    return speedStr.isNotEmpty ? speedStr : etaStr;
  }

  @visibleForTesting
  void resetForTest() {
    _eventSub?.cancel();
    _eventSub = null;
    _status = AppUpdateStatus.idle;
    _progress = 0.0;
    _receivedBytes = 0;
    _totalBytes = -1;
    _speedBytesPerSec = 0;
    _etaSeconds = -1;
    _message = '';
    _apkPath = '';
    _currentVersionName = '1.0.49';
    _currentVersionCode = 40002;
    _remoteVersionName = '';
    _remoteVersionCode = 0;
    _commitSha = '';
    _sourceLabel = 'main/Tooler.apk';
    _hasCheckedRemote = false;
    _isCheckingRemote = false;
    _updateAvailable = false;
    notifyListeners();
  }
}
