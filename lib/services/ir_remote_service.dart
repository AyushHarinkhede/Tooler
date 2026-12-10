import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ir_remote_models.dart';
import 'storage_service.dart';

typedef IrHttpFetcher = Future<({int statusCode, String body})> Function(
  Uri uri, {
  String method,
  Map<String, String>? headers,
  String? body,
});

/// ---------------------------------------------------------------------------
/// TOOLER IR REMOTE HARDWARE + MULTI-SOURCE CLOUD IRDB & API BACKEND SERVICE
/// ---------------------------------------------------------------------------
/// 1. Native Android ConsumerIrManager hardware detection, sync & transmission
/// 2. Cloud IRDB CDN API (`probonopd/irdb` on jsDelivr) with local index cache
/// 3. Flipper-IRDB GitHub API (`Lucaslhm/Flipper-IRDB`) .ir parser (parsed + raw)
/// 4. Custom REST / Wi-Fi IR Bridge API dispatcher (ESPHome / Tasmota / Webhook)
/// 5. Universal Code Importer (Flipper .ir, Pronto Hex, IRDB CSV, JSON, Hex)
class IrRemoteService {
  static final IrRemoteService _instance = IrRemoteService._internal();
  factory IrRemoteService() => _instance;
  IrRemoteService._internal();

  static const MethodChannel _channel = MethodChannel('com.tooler.tooler/ir_remote');
  static const EventChannel _eventsChannel =
      EventChannel('com.tooler.tooler/ir_remote_events');

  static const String _keyCloudIndexCache = 'tooler_ir_cloud_index_v1';
  static const String _keyCloudIndexSyncedMs = 'tooler_ir_cloud_index_ts_v1';
  static const String _keyProfileCachePrefix = 'tooler_ir_profile_cache_v1_';

  static const String irdbIndexUrl =
      'https://cdn.jsdelivr.net/gh/probonopd/irdb@master/codes/index';
  static const String irdbRawBaseUrl =
      'https://cdn.jsdelivr.net/gh/probonopd/irdb@master';
  static const String flipperContentsApiBase =
      'https://api.github.com/repos/Lucaslhm/Flipper-IRDB/contents';
  static const String flipperRawBaseUrl =
      'https://raw.githubusercontent.com/Lucaslhm/Flipper-IRDB/main';

  @visibleForTesting
  IrHttpFetcher? testHttpFetcher;

  IrHardwareStatus _lastHardwareStatus = const IrHardwareStatus();
  IrHardwareStatus get lastHardwareStatus => _lastHardwareStatus;

  List<IrCloudEntry> _cloudIndex = const [];
  List<IrCloudEntry> get cloudIndex => _cloudIndex;
  DateTime? _cloudIndexSyncedAt;
  DateTime? get cloudIndexSyncedAt => _cloudIndexSyncedAt;

  @visibleForTesting
  void resetForTest() {
    _lastHardwareStatus = const IrHardwareStatus();
    _cloudIndex = const [];
    _cloudIndexSyncedAt = null;
    testHttpFetcher = null;
  }

  Stream<Map<String, dynamic>> get hardwareEvents {
    return _eventsChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => Map<String, dynamic>.from(event as Map));
  }

  // =========================================================================
  // 1. NATIVE HARDWARE SENSOR SYNC & SELF-TEST
  // =========================================================================

  Future<IrHardwareStatus> syncHardware() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('syncIrHardware');
      _lastHardwareStatus = IrHardwareStatus.fromMap(raw);
      return _lastHardwareStatus;
    } on MissingPluginException {
      _lastHardwareStatus = const IrHardwareStatus(
        hasIrEmitter: false,
        synced: false,
        carrierSummary: 'Android IR hardware channel unavailable here',
        statusMessage:
            'Hardware IR Blaster requires an Android device with ConsumerIrManager. You can still configure a Wi-Fi IR Bridge API or test waveforms.',
      );
      return _lastHardwareStatus;
    } on PlatformException catch (e) {
      _lastHardwareStatus = IrHardwareStatus(
        hasIrEmitter: false,
        synced: false,
        statusMessage: e.message ?? 'Failed to probe IR sensor',
      );
      return _lastHardwareStatus;
    }
  }

  Future<List<IrOtgDevice>> scanOtgDevices() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('scanOtgDevices');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(IrOtgDevice.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<IrHardwareStatus> selectOtgDevice(String? deviceName) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'selectOtgDevice',
        {'deviceName': deviceName ?? ''},
      );
      _lastHardwareStatus = IrHardwareStatus.fromMap(raw);
      return _lastHardwareStatus;
    } catch (_) {
      return _lastHardwareStatus;
    }
  }

  Future<({bool granted, String deviceName, String productName, String? error})>
      requestOtgPermission(String deviceName) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'requestOtgPermission',
        {'deviceName': deviceName},
      );
      final granted = raw?['granted'] == true;
      if (granted) {
        await syncHardware();
      }
      return (
        granted: granted,
        deviceName: raw?['deviceName']?.toString() ?? deviceName,
        productName: raw?['productName']?.toString() ?? 'USB OTG IR Dongle',
        error: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return (
        granted: false,
        deviceName: deviceName,
        productName: 'USB OTG IR Dongle',
        error: 'USB OTG permission requires an Android device',
      );
    } on PlatformException catch (e) {
      return (
        granted: false,
        deviceName: deviceName,
        productName: 'USB OTG IR Dongle',
        error: e.message,
      );
    }
  }

  Future<({bool ok, int latencyMs, String detail})> runHardwareSelfTest() async {
    try {
      final raw =
          await _channel.invokeMethod<Map<Object?, Object?>>('runHardwareSelfTest');
      return (
        ok: raw?['ok'] == true,
        latencyMs: _toInt(raw?['latencyMs']),
        detail: raw?['detail']?.toString() ?? 'Self-test complete',
      );
    } on MissingPluginException {
      return (
        ok: false,
        latencyMs: 0,
        detail: 'Native IR hardware unavailable on this runtime',
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        latencyMs: 0,
        detail: e.message ?? 'IR hardware test failed',
      );
    }
  }

  // =========================================================================
  // 1B. WI-FI & BLUETOOTH REMOTE CONTROL CHANNELS
  // =========================================================================

  Future<IrWifiStatus> getWifiStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getWifiStatus');
      return IrWifiStatus.fromMap(raw);
    } catch (_) {
      return const IrWifiStatus();
    }
  }

  Future<bool> openWifiSettings() async {
    try {
      return (await _channel.invokeMethod<bool>('openWifiSettings')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<IrWifiDevice>> discoverWifiDevices() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('discoverWifiDevices');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(IrWifiDevice.fromJson)
          .where((d) => d.ip.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<({bool ok, String? token, String? detail, String? error})> sendWifiCommand({
    required IrWifiDevice device,
    required String brand,
    required String category,
    required String role,
    required String buttonLabel,
    required String irProtocol,
    required String hexCode,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'sendWifiCommand',
        {
          'ip': device.ip,
          'port': device.port,
          'protocolType': device.protocolType,
          'token': device.token,
          'customPath': device.customPath,
          'brand': brand,
          'category': category,
          'role': role,
          'buttonLabel': buttonLabel,
          'irProtocol': irProtocol,
          'hexCode': hexCode,
        },
      );
      return (
        ok: raw?['ok'] == true,
        token: raw?['token']?.toString(),
        detail: raw?['detail']?.toString(),
        error: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return (
        ok: false,
        token: null,
        detail: null,
        error: 'Wi-Fi native channel unavailable here',
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        token: null,
        detail: null,
        error: e.message ?? 'Wi-Fi command failed',
      );
    }
  }

  Future<IrBluetoothStatus> getBluetoothStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getBluetoothStatus');
      return IrBluetoothStatus.fromMap(raw);
    } catch (_) {
      return const IrBluetoothStatus();
    }
  }

  Future<bool> requestBluetoothPermissions() async {
    try {
      return (await _channel.invokeMethod<bool>('requestBluetoothPermissions')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openBluetoothSettings() async {
    try {
      return (await _channel.invokeMethod<bool>('openBluetoothSettings')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<List<IrBluetoothDevice>> scanBluetoothDevices() async {
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('scanBluetoothDevices');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(IrBluetoothDevice.fromMap)
          .where((d) => d.address.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<({bool ok, String activeMode, String connectedAddress, String connectedName, String? error})>
      connectBluetoothDevice(String address, {String mode = 'hid'}) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'connectBluetoothDevice',
        {'address': address, 'mode': mode},
      );
      return (
        ok: raw?['ok'] == true,
        activeMode: raw?['activeMode']?.toString() ?? mode,
        connectedAddress: raw?['connectedAddress']?.toString() ?? address,
        connectedName: raw?['connectedName']?.toString() ?? '',
        error: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return (
        ok: false,
        activeMode: 'none',
        connectedAddress: '',
        connectedName: '',
        error: 'Bluetooth native channel unavailable here',
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        activeMode: 'none',
        connectedAddress: '',
        connectedName: '',
        error: e.message ?? 'Bluetooth connect failed',
      );
    }
  }

  Future<IrBluetoothStatus> disconnectBluetoothDevice() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('disconnectBluetoothDevice');
      return IrBluetoothStatus.fromMap(raw);
    } catch (_) {
      return const IrBluetoothStatus();
    }
  }

  Future<({bool ok, String? mode, String? detail, String? error})> sendBluetoothCommand({
    required String role,
    required String buttonLabel,
    required String mode,
    required String irProtocol,
    required String hexCode,
    required int carrierHz,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'sendBluetoothCommand',
        {
          'role': role,
          'buttonLabel': buttonLabel,
          'mode': mode,
          'irProtocol': irProtocol,
          'hexCode': hexCode,
          'carrierHz': carrierHz,
        },
      );
      return (
        ok: raw?['ok'] == true,
        mode: raw?['mode']?.toString(),
        detail: raw?['detail']?.toString(),
        error: raw?['error']?.toString(),
      );
    } on MissingPluginException {
      return (
        ok: false,
        mode: null,
        detail: null,
        error: 'Bluetooth native channel unavailable here',
      );
    } on PlatformException catch (e) {
      return (
        ok: false,
        mode: null,
        detail: null,
        error: e.message ?? 'Bluetooth command failed',
      );
    }
  }

  // =========================================================================
  // 2. SIGNAL TRANSMISSION (IR HARDWARE + WI-FI + BLUETOOTH + CUSTOM API)
  // =========================================================================

  Future<IrTransmitResult> transmitButton({
    required IrRemoteProfile profile,
    required IrSignalButton button,
    required IrBackendConfig config,
  }) async {
    final payload = button.toNativeTxPayload(repeatCount: config.repeatBoost);
    return _dispatchTransmit(
      nativePayload: payload,
      brand: profile.brand,
      category: profile.category.shortLabel,
      role: button.role,
      buttonLabel: button.label,
      protocol: button.protocol,
      hexCode: button.displayCode,
      carrierHz: button.carrierHz,
      rawPattern: button.rawPattern,
      config: config,
    );
  }

  Future<IrTransmitResult> transmitAcState({
    required IrRemoteProfile profile,
    required IrAcState acState,
    required String actionLabel,
    required IrBackendConfig config,
  }) async {
    final payload = <String, dynamic>{
      'txMode': 'ac_state',
      'buttonLabel': actionLabel,
      'brand': profile.brand,
      'acFamily': profile.acFamily,
      'power': acState.power,
      'tempC': acState.tempC,
      'mode': acState.mode,
      'fan': acState.fan,
      'swing': acState.swing,
      'eco': acState.eco,
      'sleep': acState.sleep,
      'repeatCount': config.repeatBoost,
    };
    final summaryHex =
        '${acState.power ? "ON" : "OFF"}·${acState.tempC}C·${acState.mode.toUpperCase()}·${acState.fan.toUpperCase()}';
    return _dispatchTransmit(
      nativePayload: payload,
      brand: profile.brand,
      category: 'AC',
      role: actionLabel.toLowerCase().contains('power') ? 'power' : 'custom',
      buttonLabel: actionLabel,
      protocol: profile.acFamily.isNotEmpty ? profile.acFamily : 'Coolix-AC',
      hexCode: summaryHex,
      carrierHz: 38000,
      rawPattern: const [],
      config: config,
    );
  }

  Future<IrTransmitResult> _dispatchTransmit({
    required Map<String, dynamic> nativePayload,
    required String brand,
    required String category,
    required String role,
    required String buttonLabel,
    required String protocol,
    required String hexCode,
    required int carrierHz,
    required List<int> rawPattern,
    required IrBackendConfig config,
  }) async {
    final transport = config.controlTransport;
    Map<Object?, Object?>? nativeRaw;
    bool hwTransmitted = false;

    final bool tryIrHardware =
        transport == IrControlTransport.auto ||
            transport == IrControlTransport.irBlaster;

    if (tryIrHardware) {
      try {
        nativeRaw = await _channel.invokeMethod<Map<Object?, Object?>>(
          'transmitSignal',
          nativePayload,
        );
      } on MissingPluginException {
        nativeRaw = {
          'ok': false,
          'transmitted': false,
          'hardwareUsed': false,
          'carrierHz': carrierHz,
          'protocol': protocol,
          'hexCode': hexCode,
          'buttonLabel': buttonLabel,
          'error': 'Hardware IR emitter unavailable in this environment',
        };
      } on PlatformException catch (e) {
        nativeRaw = {
          'ok': false,
          'transmitted': false,
          'hardwareUsed': false,
          'carrierHz': carrierHz,
          'protocol': protocol,
          'hexCode': hexCode,
          'buttonLabel': buttonLabel,
          'error': e.message ?? 'IR transmission error',
        };
      }
      hwTransmitted = nativeRaw?['transmitted'] == true;
    } else {
      nativeRaw = {
        'ok': false,
        'transmitted': false,
        'hardwareUsed': false,
        'carrierHz': carrierHz,
        'protocol': protocol,
        'hexCode': hexCode,
        'buttonLabel': buttonLabel,
      };
    }

    bool wifiDispatched = false;
    bool bluetoothDispatched = false;
    String? transportDetail;
    String? wirelessError;

    // Wi-Fi Direct / Smart TV / LAN Bridge dispatch
    final activeWifi = config.activeWifiDevice;
    final bool shouldTryWifi = activeWifi != null &&
        (transport == IrControlTransport.wifi ||
            (transport == IrControlTransport.auto && !hwTransmitted));
    if (shouldTryWifi) {
      final wRes = await sendWifiCommand(
        device: activeWifi,
        brand: brand,
        category: category,
        role: role,
        buttonLabel: buttonLabel,
        irProtocol: nativeRaw?['protocol']?.toString() ?? protocol,
        hexCode: nativeRaw?['hexCode']?.toString() ?? hexCode,
      );
      wifiDispatched = wRes.ok;
      transportDetail = wRes.detail;
      if (!wRes.ok) wirelessError = wRes.error;
      // Persist issued pairing token (Samsung / LG) automatically
      final newToken = wRes.token?.trim() ?? '';
      if (wRes.ok && newToken.isNotEmpty && newToken != activeWifi.token) {
        final updatedDevices = config.savedWifiDevices
            .map((d) => d.id == activeWifi.id ? d.copyWith(token: newToken) : d)
            .toList();
        unawaited(
          saveBackendConfig(config.copyWith(savedWifiDevices: updatedDevices)),
        );
      }
    } else if (transport == IrControlTransport.wifi && activeWifi == null) {
      wirelessError = 'Select or add a Wi-Fi device first';
    }

    // Bluetooth HID / SPP / BLE / Audio AVRCP dispatch
    final bool shouldTryBt = transport == IrControlTransport.bluetooth ||
        (transport == IrControlTransport.auto &&
            !hwTransmitted &&
            !wifiDispatched &&
            config.hasActiveBluetoothDevice);
    if (shouldTryBt) {
      final bRes = await sendBluetoothCommand(
        role: role,
        buttonLabel: buttonLabel,
        mode: config.bluetoothMode,
        irProtocol: nativeRaw?['protocol']?.toString() ?? protocol,
        hexCode: nativeRaw?['hexCode']?.toString() ?? hexCode,
        carrierHz: carrierHz,
      );
      bluetoothDispatched = bRes.ok;
      transportDetail ??= bRes.detail;
      if (!bRes.ok) wirelessError ??= bRes.error;
    }

    // Custom REST / Webhook API Bridge dispatch
    bool apiDispatched = false;
    int? apiStatusCode;
    String? apiPreview;

    final bool anyLocalSuccess =
        hwTransmitted || wifiDispatched || bluetoothDispatched;
    final bool shouldCallApi = config.hasCustomApi &&
        (transport == IrControlTransport.api ||
            config.relayMode == IrRelayMode.hardwareAndApi ||
            (config.relayMode == IrRelayMode.apiBridgeFallback &&
                !anyLocalSuccess));

    if (shouldCallApi) {
      final apiRes = await _dispatchCustomApi(
        config: config,
        brand: brand,
        category: category,
        buttonLabel: buttonLabel,
        protocol: nativeRaw?['protocol']?.toString() ?? protocol,
        hexCode: nativeRaw?['hexCode']?.toString() ?? hexCode,
        carrierHz: _toInt(nativeRaw?['carrierHz'], fallback: carrierHz),
        rawPattern: rawPattern,
        nativePayload: nativePayload,
      );
      apiDispatched = apiRes.ok;
      apiStatusCode = apiRes.statusCode;
      apiPreview = apiRes.preview;
    }

    return IrTransmitResult.fromMap(
      nativeRaw,
      wifiDispatched: wifiDispatched,
      bluetoothDispatched: bluetoothDispatched,
      apiDispatched: apiDispatched,
      apiStatusCode: apiStatusCode,
      apiResponsePreview: apiPreview,
      transportDetail: transportDetail,
      wirelessError: wirelessError,
    );
  }

  // =========================================================================
  // 3. PERSISTENCE (SAVED REMOTES + BACKEND CONFIG)
  // =========================================================================

  Future<List<SavedIrRemote>> loadSavedRemotes() async {
    final raw = await StorageService().loadIrSavedRemotes();
    return raw.map(SavedIrRemote.fromJson).toList();
  }

  Future<void> saveRemotes(List<SavedIrRemote> remotes) async {
    await StorageService()
        .saveIrSavedRemotes(remotes.map((r) => r.toJson()).toList());
  }

  Future<IrBackendConfig> loadBackendConfig() async {
    final raw = await StorageService().loadIrBackendConfig();
    if (raw == null) return const IrBackendConfig();
    return IrBackendConfig.fromJson(raw);
  }

  Future<void> saveBackendConfig(IrBackendConfig config) async {
    await StorageService().saveIrBackendConfig(config.toJson());
  }

  // =========================================================================
  // 4. CLOUD IRDB REST/CDN BACKEND (`probonopd/irdb`)
  // =========================================================================

  Future<({bool ok, int totalEntries, bool fromCache, String message})>
      syncCloudIrdbIndex({bool forceRefresh = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!forceRefresh) {
        final cached = prefs.getString(_keyCloudIndexCache);
        final ts = prefs.getInt(_keyCloudIndexSyncedMs) ?? 0;
        final ageMs = DateTime.now().millisecondsSinceEpoch - ts;
        if (cached != null &&
            cached.isNotEmpty &&
            ageMs < const Duration(days: 7).inMilliseconds) {
          final parsed = parseIrdbIndexText(cached);
          if (parsed.isNotEmpty) {
            _cloudIndex = parsed;
            _cloudIndexSyncedAt = DateTime.fromMillisecondsSinceEpoch(ts);
            return (
              ok: true,
              totalEntries: parsed.length,
              fromCache: true,
              message: 'Loaded ${parsed.length} IRDB devices from offline cache',
            );
          }
        }
      }

      final res = await _httpRequest(Uri.parse(irdbIndexUrl));
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final parsed = parseIrdbIndexText(res.body);
        if (parsed.isNotEmpty) {
          _cloudIndex = parsed;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          _cloudIndexSyncedAt = DateTime.fromMillisecondsSinceEpoch(nowMs);
          await prefs.setString(_keyCloudIndexCache, res.body);
          await prefs.setInt(_keyCloudIndexSyncedMs, nowMs);
          return (
            ok: true,
            totalEntries: parsed.length,
            fromCache: false,
            message: 'Synced ${parsed.length} global IRDB profiles via jsDelivr API',
          );
        }
      }
      return (
        ok: false,
        totalEntries: _cloudIndex.length,
        fromCache: false,
        message: 'Cloud IRDB HTTP ${res.statusCode}',
      );
    } catch (e) {
      return (
        ok: false,
        totalEntries: _cloudIndex.length,
        fromCache: false,
        message: 'Cloud IRDB sync failed: $e',
      );
    }
  }

  List<IrCloudEntry> searchCloudIndex(
    String query, {
    IrDeviceCategory? category,
    int limit = 50,
  }) {
    final q = query.trim().toLowerCase();
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final matches = <IrCloudEntry>[];

    for (final entry in _cloudIndex) {
      if (category != null && entry.category != category) continue;
      if (tokens.isEmpty) {
        matches.add(entry);
      } else {
        final hay =
            '${entry.brand} ${entry.deviceTypeLabel} ${entry.title}'.toLowerCase();
        if (tokens.every(hay.contains)) {
          matches.add(entry);
        }
      }
      if (matches.length >= limit) break;
    }
    return matches;
  }

  Future<IrRemoteProfile?> fetchCloudIrdbProfile(IrCloudEntry entry) async {
    final cacheKey = '$_keyProfileCachePrefix${entry.path.hashCode}';
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(cacheKey);
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map) {
          return IrRemoteProfile.fromJson(Map<String, dynamic>.from(decoded));
        }
      }

      final cleanPath = entry.path.startsWith('/') ? entry.path.substring(1) : entry.path;
      final uri = Uri.https(
        'cdn.jsdelivr.net',
        '/gh/probonopd/irdb@master/$cleanPath',
      );
      final res = await _httpRequest(uri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final buttons = parseIrdbCsvContent(res.body);
        if (buttons.isEmpty) return null;
        final profile = IrRemoteProfile(
          id: 'irdb_${entry.path.hashCode}',
          brand: entry.brand,
          modelName: '${entry.brand} ${entry.deviceTypeLabel} (${entry.title})',
          category: entry.category,
          source: 'irdb_cloud',
          remotePath: entry.path,
          buttons: buttons,
        );
        await prefs.setString(cacheKey, jsonEncode(profile.toJson()));
        return profile;
      }
    } catch (_) {}
    return null;
  }

  // =========================================================================
  // 5. FLIPPER-IRDB GITHUB API (`Lucaslhm/Flipper-IRDB`)
  // =========================================================================

  static String flipperFolderForCategory(IrDeviceCategory category) {
    switch (category) {
      case IrDeviceCategory.tv:
        return 'TVs';
      case IrDeviceCategory.ac:
        return 'ACs';
      case IrDeviceCategory.stb:
        return 'Cable_Boxes';
      case IrDeviceCategory.fan:
        return 'Fans';
      case IrDeviceCategory.audio:
        return 'Audio_and_Video_Receivers';
      case IrDeviceCategory.projector:
        return 'Projectors';
      case IrDeviceCategory.cameraLight:
        return 'LEDs';
    }
  }

  Future<List<IrCloudEntry>> searchFlipperCloud({
    required String brandQuery,
    required IrDeviceCategory category,
    int limit = 25,
  }) async {
    final q = brandQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final folder = flipperFolderForCategory(category);
    final entries = <IrCloudEntry>[];

    try {
      final listUri = Uri.parse('$flipperContentsApiBase/$folder');
      final res = await _httpRequest(
        listUri,
        headers: const {'Accept': 'application/vnd.github.v3+json'},
      );
      if (res.statusCode != 200 || res.body.isEmpty) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is! List) return const [];

      final matchingDirs = decoded.whereType<Map>().where((item) {
        final name = item['name']?.toString() ?? '';
        return item['type'] == 'dir' && name.toLowerCase().contains(q);
      }).take(3);

      for (final dir in matchingDirs) {
        final dirName = dir['name']?.toString() ?? '';
        final dirUri = Uri.parse(
          '$flipperContentsApiBase/$folder/${Uri.encodeComponent(dirName)}',
        );
        final subRes = await _httpRequest(
          dirUri,
          headers: const {'Accept': 'application/vnd.github.v3+json'},
        );
        if (subRes.statusCode != 200 || subRes.body.isEmpty) continue;
        final files = jsonDecode(subRes.body);
        if (files is! List) continue;
        for (final f in files.whereType<Map>()) {
          final fileName = f['name']?.toString() ?? '';
          final path = f['path']?.toString() ?? '';
          if (fileName.toLowerCase().endsWith('.ir') && path.isNotEmpty) {
            entries.add(
              IrCloudEntry(
                id: 'flipper_${path.hashCode}',
                brand: dirName.replaceAll('_', ' '),
                category: category,
                deviceTypeLabel: folder.replaceAll('_', ' '),
                path: path,
                source: 'flipper',
                title: fileName.replaceAll('.ir', '').replaceAll('_', ' '),
              ),
            );
            if (entries.length >= limit) return entries;
          }
        }
      }
    } catch (_) {}
    return entries;
  }

  Future<IrRemoteProfile?> fetchFlipperIrProfile(IrCloudEntry entry) async {
    final cacheKey = '$_keyProfileCachePrefix${entry.path.hashCode}';
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(cacheKey);
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map) {
          return IrRemoteProfile.fromJson(Map<String, dynamic>.from(decoded));
        }
      }

      final cleanPath = entry.path.startsWith('/') ? entry.path.substring(1) : entry.path;
      final uri = Uri.https(
        'raw.githubusercontent.com',
        '/Lucaslhm/Flipper-IRDB/main/$cleanPath',
      );
      final res = await _httpRequest(uri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final buttons = parseFlipperIrContent(res.body);
        if (buttons.isEmpty) return null;
        final profile = IrRemoteProfile(
          id: 'flipper_${entry.path.hashCode}',
          brand: entry.brand,
          modelName: '${entry.brand} ${entry.title} (Flipper IRDB)',
          category: entry.category,
          source: 'flipper_cloud',
          remotePath: entry.path,
          buttons: buttons,
        );
        await prefs.setString(cacheKey, jsonEncode(profile.toJson()));
        return profile;
      }
    } catch (_) {}
    return null;
  }

  Future<void> clearCloudCache() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().toList();
    for (final k in keys) {
      if (k == _keyCloudIndexCache ||
          k == _keyCloudIndexSyncedMs ||
          k.startsWith(_keyProfileCachePrefix)) {
        await prefs.remove(k);
      }
    }
    _cloudIndex = const [];
    _cloudIndexSyncedAt = null;
  }

  // =========================================================================
  // 6. PARSERS & UNIVERSAL CUSTOM IMPORT (IRDB CSV, FLIPPER .IR, PRONTO, HEX)
  // =========================================================================

  static List<IrCloudEntry> parseIrdbIndexText(String rawText) {
    final lines = const LineSplitter().convert(rawText);
    final out = <IrCloudEntry>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('codes/')) continue;
      final parts = trimmed.split('/');
      if (parts.length < 4) continue;
      final brand = parts[1].trim();
      final devType = parts[2].trim();
      final fileName = parts.sublist(3).join('/').replaceAll('.csv', '');
      out.add(
        IrCloudEntry(
          id: 'irdb_${trimmed.hashCode}',
          brand: brand,
          category: IrDeviceCategoryX.fromKey(devType),
          deviceTypeLabel: devType,
          path: trimmed,
          source: 'irdb',
          title: 'Code $fileName',
        ),
      );
    }
    return out;
  }

  static List<IrSignalButton> parseIrdbCsvContent(String csvText) {
    final lines = const LineSplitter().convert(csvText);
    final buttons = <IrSignalButton>[];
    final seenIds = <String>{};

    for (var i = 0; i < lines.length; i++) {
      final rawLine = lines[i].trim();
      if (rawLine.isEmpty || rawLine.startsWith('#')) continue;
      final cols = _splitCsvLine(rawLine);
      if (cols.length < 5) continue;
      if (i == 0 && cols[0].toLowerCase().contains('functionname')) continue;

      final fnName = cols[0].trim();
      final protocol = cols[1].trim();
      final device = int.tryParse(cols[2].trim()) ?? 0;
      final subdevice = int.tryParse(cols[3].trim()) ?? -1;
      final function = int.tryParse(cols[4].trim()) ?? 0;
      if (fnName.isEmpty) continue;

      final role = inferButtonRole(fnName);
      var id = '${role}_${device}_$function';
      if (!seenIds.add(id)) {
        id = '${id}_$i';
      }

      buttons.add(
        IrSignalButton(
          id: id,
          label: fnName,
          role: role,
          txMode: 'protocol',
          protocol: protocol.isNotEmpty ? protocol : 'NEC',
          carrierHz: _carrierForProtocol(protocol),
          address: device,
          subdevice: subdevice,
          command: function,
          hexCode:
              '${protocol.toUpperCase()}:$device${subdevice >= 0 ? ",$subdevice" : ""}:$function',
        ),
      );
    }
    return buttons;
  }

  static List<IrSignalButton> parseFlipperIrContent(String irText) {
    final lines = const LineSplitter().convert(irText);
    final buttons = <IrSignalButton>[];

    String name = '';
    String type = '';
    String protocol = '';
    String addressHex = '';
    String commandHex = '';
    int frequency = 38000;
    String rawData = '';

    void flushBlock() {
      if (name.isEmpty) return;
      final role = inferButtonRole(name);
      final idx = buttons.length;
      if (type == 'raw' && rawData.isNotEmpty) {
        final pattern = rawData
            .trim()
            .split(RegExp(r'\s+'))
            .map((e) => int.tryParse(e) ?? 0)
            .where((v) => v > 0)
            .toList();
        if (pattern.length >= 4) {
          buttons.add(
            IrSignalButton(
              id: '${role}_raw_$idx',
              label: name,
              role: role,
              txMode: 'raw',
              protocol: 'RAW',
              carrierHz: frequency > 0 ? frequency : 38000,
              hexCode: 'RAW(${pattern.length}p)',
              rawPattern: pattern,
            ),
          );
        }
      } else if (type == 'parsed' && protocol.isNotEmpty) {
        buttons.add(
          IrSignalButton(
            id: '${role}_parsed_$idx',
            label: name,
            role: role,
            txMode: 'protocol',
            protocol: protocol,
            carrierHz: _carrierForProtocol(protocol),
            addressHex: addressHex,
            commandHex: commandHex,
            hexCode: '${addressHex.trim()} / ${commandHex.trim()}',
          ),
        );
      }
      name = '';
      type = '';
      protocol = '';
      addressHex = '';
      commandHex = '';
      frequency = 38000;
      rawData = '';
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) {
        if (name.isNotEmpty && type.isNotEmpty) flushBlock();
        continue;
      }
      final sep = line.indexOf(':');
      if (sep <= 0) continue;
      final key = line.substring(0, sep).trim().toLowerCase();
      final val = line.substring(sep + 1).trim();

      switch (key) {
        case 'name':
          if (name.isNotEmpty) flushBlock();
          name = val;
          break;
        case 'type':
          type = val.toLowerCase();
          break;
        case 'protocol':
          protocol = val;
          break;
        case 'address':
          addressHex = val;
          break;
        case 'command':
          commandHex = val;
          break;
        case 'frequency':
          frequency = int.tryParse(val) ?? 38000;
          break;
        case 'data':
          rawData = val;
          break;
      }
    }
    flushBlock();
    return buttons;
  }

  static IrRemoteProfile? parseCustomImport({
    required String brand,
    required String modelName,
    required IrDeviceCategory category,
    required String rawPayload,
  }) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) return null;

    // 1. JSON IrRemoteProfile or map
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          if (decoded['buttons'] is List) {
            return IrRemoteProfile.fromJson(decoded);
          }
          final btns = <IrSignalButton>[];
          decoded.forEach((k, v) {
            final valStr = v?.toString().trim() ?? '';
            if (valStr.startsWith('0000 ')) {
              btns.add(
                IrSignalButton(
                  id: 'imp_${btns.length}',
                  label: k,
                  role: inferButtonRole(k),
                  txMode: 'pronto',
                  protocol: 'Pronto',
                  prontoHex: valStr,
                ),
              );
            } else if (valStr.isNotEmpty) {
              btns.add(
                IrSignalButton(
                  id: 'imp_${btns.length}',
                  label: k,
                  role: inferButtonRole(k),
                  txMode: 'protocol',
                  protocol: 'NEC',
                  hexCode: valStr,
                ),
              );
            }
          });
          if (btns.isNotEmpty) {
            return IrRemoteProfile(
              id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
              brand: brand,
              modelName: modelName,
              category: category,
              source: 'custom_import',
              buttons: btns,
            );
          }
        }
      } catch (_) {}
    }

    // 2. Flipper .ir snippet
    if (trimmed.contains('type: parsed') || trimmed.contains('type: raw')) {
      final btns = parseFlipperIrContent(trimmed);
      if (btns.isNotEmpty) {
        return IrRemoteProfile(
          id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
          brand: brand,
          modelName: modelName,
          category: category,
          source: 'custom_import',
          buttons: btns,
        );
      }
    }

    // 3. IRDB CSV snippet
    if (trimmed.contains(',') &&
        (trimmed.toLowerCase().contains('nec') ||
            trimmed.toLowerCase().contains('samsung') ||
            trimmed.toLowerCase().contains('sony') ||
            trimmed.toLowerCase().contains('rc5') ||
            trimmed.toLowerCase().contains('functionname'))) {
      final btns = parseIrdbCsvContent(trimmed);
      if (btns.isNotEmpty) {
        return IrRemoteProfile(
          id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
          brand: brand,
          modelName: modelName,
          category: category,
          source: 'custom_import',
          buttons: btns,
        );
      }
    }

    // 4. Pronto Hex (0000 ...) or labeled lines (`Power: 0x20DF10EF` or `Power: 0000 ...`)
    final lines = const LineSplitter().convert(trimmed);
    final customButtons = <IrSignalButton>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      String label = 'Key ${customButtons.length + 1}';
      String code = line;
      final colonIdx = line.indexOf(':');
      if (colonIdx > 0 && !line.startsWith('0000')) {
        label = line.substring(0, colonIdx).trim();
        code = line.substring(colonIdx + 1).trim();
      }
      if (code.startsWith('0000 ')) {
        customButtons.add(
          IrSignalButton(
            id: 'pronto_$i',
            label: label == 'Key ${customButtons.length + 1}' ? 'Power / Custom' : label,
            role: inferButtonRole(label),
            txMode: 'pronto',
            protocol: 'Pronto',
            prontoHex: code,
          ),
        );
      } else if (RegExp(r'^(0x)?[0-9a-fA-F]{4,8}$').hasMatch(code)) {
        customButtons.add(
          IrSignalButton(
            id: 'hex_$i',
            label: label == 'Key ${customButtons.length + 1}' ? 'Power' : label,
            role: inferButtonRole(label),
            txMode: 'protocol',
            protocol: 'NEC',
            hexCode: code.startsWith('0x') ? code : '0x$code',
          ),
        );
      }
    }
    if (customButtons.isEmpty) return null;
    return IrRemoteProfile(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      brand: brand,
      modelName: modelName,
      category: category,
      source: 'custom_import',
      buttons: customButtons,
    );
  }

  static String inferButtonRole(String rawLabel) {
    final s = rawLabel.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    if (s == 'power' ||
        s == 'pwr' ||
        s == 'key_power' ||
        s == 'power_toggle' ||
        s == 'standby' ||
        s == 'on_off') {
      return 'power';
    }
    if (s.contains('mute')) return 'mute';
    if (s.contains('vol') && (s.contains('up') || s.contains('plus') || s.endsWith('_'))) {
      return s.contains('down') || s.contains('min') ? 'vol_down' : 'vol_up';
    }
    if (rawLabel.contains('+') && rawLabel.toLowerCase().contains('vol')) return 'vol_up';
    if (rawLabel.contains('-') && rawLabel.toLowerCase().contains('vol')) return 'vol_down';
    if (s == 'vol_down' || s == 'volume_down' || s == 'vol_minus') return 'vol_down';
    if (s == 'vol_up' || s == 'volume_up' || s == 'vol_plus') return 'vol_up';
    if (rawLabel.contains('+') && rawLabel.toLowerCase().contains('ch')) return 'ch_up';
    if (rawLabel.contains('-') && rawLabel.toLowerCase().contains('ch')) return 'ch_down';
    if (s == 'ch_up' || s == 'channel_up' || s == 'prog_up') return 'ch_up';
    if (s == 'ch_down' || s == 'channel_down' || s == 'prog_down') return 'ch_down';
    if (s == 'up' || s == 'nav_up' || s == 'cursor_up' || s == 'key_up') return 'up';
    if (s == 'down' || s == 'nav_down' || s == 'cursor_down' || s == 'key_down') return 'down';
    if (s == 'left' || s == 'nav_left' || s == 'cursor_left' || s == 'key_left') return 'left';
    if (s == 'right' || s == 'nav_right' || s == 'cursor_right' || s == 'key_right') return 'right';
    if (s == 'ok' || s == 'select' || s == 'enter' || s == 'center') return 'ok';
    if (s == 'back' || s == 'return') return 'back';
    if (s == 'home' || s == 'smart') return 'home';
    if (s == 'menu' || s == 'guide' || s == 'settings') return 'menu';
    if (s == 'input' || s == 'source' || s == 'av' || s == 'hdmi') return 'input';
    if (s == 'exit') return 'exit';
    if (s == 'play' || s == 'play_pause') return 'play';
    if (s == 'pause') return 'pause';
    if (s == 'prev' || s == 'previous' || s == 'rewind') return 'prev';
    if (s == 'next' || s == 'fast_forward' || s == 'ff') return 'next';
    for (int d = 0; d <= 9; d++) {
      if (s == '$d' || s == 'num_$d' || s == 'digit_$d' || s == 'key_$d') {
        return 'num_$d';
      }
    }
    return 'custom';
  }

  // =========================================================================
  // 7. CUSTOM REST / WI-FI IR BRIDGE API BACKEND DISPATCH & TESTER
  // =========================================================================

  Future<({bool ok, int? statusCode, String preview})> testCustomApiEndpoint(
    IrBackendConfig config,
  ) async {
    return _dispatchCustomApi(
      config: config,
      brand: 'ToolerPing',
      category: 'Diagnostic',
      buttonLabel: 'PING',
      protocol: 'NEC',
      hexCode: '0x00FF00FF',
      carrierHz: 38000,
      rawPattern: const [9000, 4500, 560, 560],
      nativePayload: const {'ping': true, 'source': 'ToolerIR'},
    );
  }

  Future<({bool ok, int? statusCode, String preview})> _dispatchCustomApi({
    required IrBackendConfig config,
    required String brand,
    required String category,
    required String buttonLabel,
    required String protocol,
    required String hexCode,
    required int carrierHz,
    required List<int> rawPattern,
    required Map<String, dynamic> nativePayload,
  }) async {
    final rawUrl = config.customApiUrl.trim();
    if (rawUrl.isEmpty) {
      return (ok: false, statusCode: null, preview: 'No API endpoint configured');
    }

    final resolved = rawUrl
        .replaceAll('{brand}', Uri.encodeComponent(brand))
        .replaceAll('{category}', Uri.encodeComponent(category))
        .replaceAll('{button}', Uri.encodeComponent(buttonLabel))
        .replaceAll('{protocol}', Uri.encodeComponent(protocol))
        .replaceAll('{hex}', Uri.encodeComponent(hexCode))
        .replaceAll('{freq}', carrierHz.toString())
        .replaceAll('{address}', (nativePayload['address'] ?? 0).toString())
        .replaceAll('{command}', (nativePayload['command'] ?? 0).toString());

    final uri = Uri.tryParse(resolved);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return (ok: false, statusCode: null, preview: 'Invalid API URL');
    }

    final headers = <String, String>{
      'User-Agent': 'ToolerIR/1.0',
      'Accept': 'application/json, text/plain, */*',
    };
    final key = config.customApiKey.trim();
    if (key.isNotEmpty) {
      headers['Authorization'] = key.startsWith('Bearer ') ? key : 'Bearer $key';
      headers['X-API-Key'] = key;
    }

    final usePost = config.customApiMethod.toUpperCase() == 'POST';
    final jsonBody = usePost
        ? jsonEncode({
            'brand': brand,
            'category': category,
            'button': buttonLabel,
            'protocol': protocol,
            'hexCode': hexCode,
            'carrierHz': carrierHz,
            if (rawPattern.isNotEmpty) 'rawPattern': rawPattern,
            'payload': nativePayload,
            'timestamp': DateTime.now().toIso8601String(),
          })
        : null;

    try {
      final res = await _httpRequest(
        uri,
        method: usePost ? 'POST' : 'GET',
        headers: headers,
        body: jsonBody,
      );
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      final cleanBody = res.body.replaceAll(RegExp(r'\s+'), ' ').trim();
      final preview = cleanBody.length > 100
          ? '${cleanBody.substring(0, 100)}...'
          : (cleanBody.isEmpty ? 'HTTP ${res.statusCode}' : cleanBody);
      return (ok: ok, statusCode: res.statusCode, preview: preview);
    } catch (e) {
      final errStr = e.toString();
      if (uri.isScheme('http') &&
          errStr.toLowerCase().contains('cleartext')) {
        return (
          ok: false,
          statusCode: null,
          preview:
              'Android blocks plain HTTP by policy; use an HTTPS endpoint or HTTPS local reverse proxy.',
        );
      }
      return (ok: false, statusCode: null, preview: errStr);
    }
  }

  Future<({int statusCode, String body})> _httpRequest(
    Uri uri, {
    String method = 'GET',
    Map<String, String>? headers,
    String? body,
  }) async {
    final override = testHttpFetcher;
    if (override != null) {
      return override(uri, method: method, headers: headers, body: body);
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final req = method == 'POST'
          ? await client.postUrl(uri)
          : await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'ToolerIR/1.0');
      headers?.forEach((k, v) => req.headers.set(k, v));
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final chunks = <int>[];
      await for (final chunk in resp) {
        chunks.addAll(chunk);
        if (chunks.length > 2 * 1024 * 1024) break;
      }
      return (
        statusCode: resp.statusCode,
        body: utf8.decode(chunks, allowMalformed: true),
      );
    } finally {
      client.close(force: true);
    }
  }

  static List<String> _splitCsvLine(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (ch == ',' && !inQuotes) {
        out.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    out.add(buf.toString());
    return out;
  }

  static int _carrierForProtocol(String protocol) {
    final p = protocol.trim().toUpperCase();
    if (p.startsWith('SIRC') || p.startsWith('SONY')) return 40000;
    if (p.startsWith('RC5') || p.startsWith('RC6')) return 36000;
    if (p.startsWith('KASEIKYO') || p.startsWith('PANASONIC')) return 37000;
    return 38000;
  }

  static int _toInt(Object? raw, {int fallback = 0}) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    return int.tryParse(raw?.toString() ?? '') ?? fallback;
  }
}
