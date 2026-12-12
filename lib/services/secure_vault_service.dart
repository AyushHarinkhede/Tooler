import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/secure_vault_models.dart';

class VaultItemsResult {
  final bool ok;
  final bool locked;
  final List<VaultItem> items;
  final Map<VaultCategory, int> counts;
  final Map<VaultCategory, int> bytesByCategory;
  final int totalBytes;

  const VaultItemsResult({
    required this.ok,
    this.locked = false,
    this.items = const [],
    this.counts = const {},
    this.bytesByCategory = const {},
    this.totalBytes = 0,
  });
}

/// Platform bridge to [ToolerSecureVaultEngine] (`AES-256-GCM`, Keystore, BiometricPrompt).
class SecureVaultService {
  static final SecureVaultService _instance = SecureVaultService._internal();
  factory SecureVaultService() => _instance;
  SecureVaultService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.tooler.tooler/secure_vault');
  static const EventChannel _eventsChannel =
      EventChannel('com.tooler.tooler/secure_vault_events');

  final StreamController<String> _lockedController =
      StreamController<String>.broadcast();
  final StreamController<VaultImportProgress> _importController =
      StreamController<VaultImportProgress>.broadcast();
  final StreamController<VaultMediaState> _mediaController =
      StreamController<VaultMediaState>.broadcast();

  final Map<String, Uint8List> _thumbCache = <String, Uint8List>{};
  final math.Random _rng = _createSecureRandom();
  StreamSubscription<dynamic>? _eventSub;

  static math.Random _createSecureRandom() {
    try {
      return math.Random.secure();
    } catch (_) {
      return math.Random();
    }
  }

  Stream<String> get onLockedStream => _lockedController.stream;
  Stream<VaultImportProgress> get importProgressStream =>
      _importController.stream;
  Stream<VaultMediaState> get mediaStateStream => _mediaController.stream;

  void ensureEventListener() {
    if (_eventSub != null) return;
    _eventSub = _eventsChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is! Map) return;
        final type = event['type']?.toString() ?? '';
        switch (type) {
          case 'locked':
            clearMemoryCaches();
            _lockedController.add(event['reason']?.toString() ?? 'locked');
            break;
          case 'importProgress':
            _importController.add(
              VaultImportProgress(
                current: (event['current'] as num?)?.toInt() ?? 0,
                total: (event['total'] as num?)?.toInt() ?? 1,
                name: event['name']?.toString() ?? 'Encrypting...',
                progress:
                    ((event['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
              ),
            );
            break;
          case 'mediaState':
            _mediaController.add(
              VaultMediaState(
                itemId: event['itemId']?.toString() ?? '',
                isPlaying: event['isPlaying'] == true,
                positionMs: (event['positionMs'] as num?)?.toInt() ?? 0,
                durationMs: (event['durationMs'] as num?)?.toInt() ?? 0,
                width: (event['width'] as num?)?.toInt() ?? 0,
                height: (event['height'] as num?)?.toInt() ?? 0,
                rotation: (event['rotation'] as num?)?.toInt() ?? 0,
                completed: event['completed'] == true,
              ),
            );
            break;
          case 'mediaError':
            _mediaController.add(
              VaultMediaState(
                itemId: event['itemId']?.toString() ?? '',
                isPlaying: false,
                positionMs: 0,
                durationMs: 0,
                error: event['error']?.toString() ?? 'Playback error',
              ),
            );
            break;
        }
      },
      onError: (_) {},
    );
  }

  void clearMemoryCaches() {
    for (final bytes in _thumbCache.values) {
      bytes.fillRange(0, bytes.length, 0);
    }
    _thumbCache.clear();
  }

  /// Generates 10 keypad digits `[1..9, 0]` when standard, or a cryptographically
  /// shuffled permutation that never leaves all digits in standard layout.
  List<int> generateKeypadDigits({required bool scramble}) {
    const standard = <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 0];
    if (!scramble) return List<int>.from(standard);

    final list = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
    for (int attempt = 0; attempt < 5; attempt++) {
      for (int i = list.length - 1; i > 0; i--) {
        final j = _rng.nextInt(i + 1);
        final tmp = list[i];
        list[i] = list[j];
        list[j] = tmp;
      }
      if (!listEquals(list, standard)) break;
    }
    return list;
  }

  Future<void> setScreenOpen(bool open) async {
    try {
      await _channel.invokeMethod('setScreenOpen', {'open': open});
    } catch (_) {}
  }

  Future<void> setWindowSecure(bool enabled) async {
    try {
      await _channel.invokeMethod('setWindowSecure', {'enabled': enabled});
    } catch (_) {}
  }

  Future<VaultStatus> getStatus() async {
    try {
      final res = await _channel.invokeMethod('getStatus');
      if (res is Map) return VaultStatus.fromMap(res);
    } catch (_) {}
    return const VaultStatus();
  }

  Future<Map<String, dynamic>> setupVault({
    required String pin,
    required int pinLength,
    required bool scrambleEnabled,
    required bool scrambleEveryTap,
    required bool biometricEnabled,
    required bool autoPromptBiometric,
  }) async {
    return _invokeMap('setupVault', {
      'pin': pin,
      'pinLength': pinLength,
      'scrambleEnabled': scrambleEnabled,
      'scrambleEveryTap': scrambleEveryTap,
      'biometricEnabled': biometricEnabled,
      'autoPromptBiometric': autoPromptBiometric,
    });
  }

  Future<Map<String, dynamic>> unlockWithPin(String pin) async {
    return _invokeMap('unlockWithPin', {'pin': pin});
  }

  Future<Map<String, dynamic>> authenticateBiometric() async {
    return _invokeMap('authenticateBiometric');
  }

  Future<void> lockNow({String reason = 'manual'}) async {
    clearMemoryCaches();
    try {
      await _channel.invokeMethod('lockNow', {'reason': reason});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> changePin({
    required String currentPin,
    required String newPin,
    required int newPinLength,
  }) async {
    return _invokeMap('changePin', {
      'currentPin': currentPin,
      'newPin': newPin,
      'newPinLength': newPinLength,
    });
  }

  Future<Map<String, dynamic>> updateSettings(
      Map<String, dynamic> args) async {
    return _invokeMap('updateSettings', args);
  }

  Future<Map<String, dynamic>> destroyVault() async {
    clearMemoryCaches();
    return _invokeMap('destroyVault');
  }

  Future<VaultItemsResult> listItems() async {
    final res = await _invokeMap('listItems');
    if (res['locked'] == true) {
      return const VaultItemsResult(ok: false, locked: true);
    }
    if (res['ok'] != true) {
      return const VaultItemsResult(ok: false);
    }

    final rawItems = res['items'];
    final items = <VaultItem>[];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is Map) items.add(VaultItem.fromMap(raw));
      }
    }

    final counts = <VaultCategory, int>{};
    final rawCounts = res['counts'];
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final cat = VaultCategory.fromKey(entry.key.toString());
        if (cat != VaultCategory.all) {
          counts[cat] = (entry.value as num?)?.toInt() ?? 0;
        }
      }
    }
    counts[VaultCategory.all] = items.length;

    final bytesByCat = <VaultCategory, int>{};
    final rawBytes = res['bytesByCategory'];
    if (rawBytes is Map) {
      for (final entry in rawBytes.entries) {
        final cat = VaultCategory.fromKey(entry.key.toString());
        if (cat != VaultCategory.all) {
          bytesByCat[cat] = (entry.value as num?)?.toInt() ?? 0;
        }
      }
    }
    final totalBytes = (res['totalBytes'] as num?)?.toInt() ??
        bytesByCat.values.fold<int>(0, (sum, v) => sum + v);
    bytesByCat[VaultCategory.all] = totalBytes;

    return VaultItemsResult(
      ok: true,
      items: items,
      counts: counts,
      bytesByCategory: bytesByCat,
      totalBytes: totalBytes,
    );
  }

  Future<bool?> toggleStar(String itemId) async {
    final res = await _invokeMap('toggleStar', {'itemId': itemId});
    if (res['ok'] == true && res['isStarred'] is bool) {
      return res['isStarred'] as bool;
    }
    return null;
  }

  Future<Map<String, dynamic>> renameItem(String itemId, String newName) async {
    return _invokeMap('renameItem', {'itemId': itemId, 'newName': newName});
  }

  Future<Map<String, dynamic>> pickFiles(String category) async {
    return _invokeMap('pickFiles', {'category': category});
  }

  Future<Map<String, dynamic>> importUris({
    required List<String> uris,
    required String category,
    required bool moveOriginal,
  }) async {
    return _invokeMap('importUris', {
      'uris': uris,
      'category': category,
      'moveOriginal': moveOriginal,
    });
  }

  Future<Map<String, dynamic>> createEncryptedNote({
    required String title,
    required String body,
    String extension = 'txt',
  }) async {
    return _invokeMap('createEncryptedNote', {
      'title': title,
      'body': body,
      'extension': extension,
    });
  }

  Future<List<VaultInstalledApp>> getInstalledApps() async {
    final res = await _invokeMap('getInstalledApps');
    if (res['ok'] != true) return const [];
    final raw = res['apps'];
    if (raw is! List) return const [];
    final apps = <VaultInstalledApp>[];
    for (final item in raw) {
      if (item is Map) apps.add(VaultInstalledApp.fromMap(item));
    }
    return apps;
  }

  Future<Map<String, dynamic>> importInstalledApps(
      List<String> packages) async {
    return _invokeMap('importInstalledApps', {'packages': packages});
  }

  Future<Map<String, dynamic>> launchVaultedApp(String packageName) async {
    return _invokeMap('launchVaultedApp', {'packageName': packageName});
  }

  Future<Map<String, dynamic>> promptUninstallPublicApp(
      String packageName) async {
    return _invokeMap('promptUninstallPublicApp', {'packageName': packageName});
  }

  Future<Map<String, dynamic>> installVaultedApk(String itemId) async {
    return _invokeMap('installVaultedApk', {'itemId': itemId});
  }

  Future<Uint8List?> getThumbnailBytes(String itemId) async {
    final cached = _thumbCache[itemId];
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final res =
          await _channel.invokeMethod('getThumbnailBytes', {'itemId': itemId});
      if (res is Uint8List && res.isNotEmpty) {
        if (_thumbCache.length > 160) {
          _thumbCache.remove(_thumbCache.keys.first);
        }
        _thumbCache[itemId] = res;
        return res;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> getDecryptedBytes(
    String itemId, {
    int maxBytes = 48 * 1024 * 1024,
  }) async {
    return _invokeMap('getDecryptedBytes', {
      'itemId': itemId,
      'maxBytes': maxBytes,
    });
  }

  Future<Map<String, dynamic>> renderPdfPage({
    required String itemId,
    required int pageIndex,
    int widthPx = 1080,
  }) async {
    return _invokeMap('renderPdfPage', {
      'itemId': itemId,
      'pageIndex': pageIndex,
      'widthPx': widthPx,
    });
  }

  Future<Map<String, dynamic>> openMediaPlayer({
    required String itemId,
    required bool isVideo,
  }) async {
    return _invokeMap('openMediaPlayer', {
      'itemId': itemId,
      'isVideo': isVideo,
    });
  }

  Future<Map<String, dynamic>> toggleMediaPlayPause() async {
    return _invokeMap('toggleMediaPlayPause');
  }

  Future<Map<String, dynamic>> seekMedia(int positionMs) async {
    return _invokeMap('seekMedia', {'positionMs': positionMs});
  }

  Future<Map<String, dynamic>> setMediaSpeed(double speed) async {
    return _invokeMap('setMediaSpeed', {'speed': speed});
  }

  Future<Map<String, dynamic>> setMediaMuted(bool muted) async {
    return _invokeMap('setMediaMuted', {'muted': muted});
  }

  Future<void> stopMediaPlayback() async {
    try {
      await _channel.invokeMethod('stopMediaPlayback');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> restoreItems(
    List<String> itemIds, {
    bool removeFromVault = true,
  }) async {
    return _invokeMap('restoreItems', {
      'itemIds': itemIds,
      'removeFromVault': removeFromVault,
    });
  }

  Future<Map<String, dynamic>> deleteItems(List<String> itemIds) async {
    for (final id in itemIds) {
      _thumbCache.remove(id);
    }
    return _invokeMap('deleteItems', {'itemIds': itemIds});
  }

  Future<Map<String, dynamic>> shareItem(String itemId) async {
    return _invokeMap('shareItem', {'itemId': itemId});
  }

  Future<Map<String, dynamic>> _invokeMap(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final raw = await _channel.invokeMethod(method, args);
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
      return {'ok': false, 'error': 'Unexpected native response'};
    } on PlatformException catch (e) {
      return {'ok': false, 'error': e.message ?? e.code};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }
}
