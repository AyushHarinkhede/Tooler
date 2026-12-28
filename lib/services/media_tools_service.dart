import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PickedMediaResult {
  final bool ok;
  final bool cancelled;
  final String? name;
  final String? mimeType;
  final String? uri;
  final Uint8List? bytes;
  final String? error;

  const PickedMediaResult({
    required this.ok,
    this.cancelled = false,
    this.name,
    this.mimeType,
    this.uri,
    this.bytes,
    this.error,
  });
}

class OcrTextBlock {
  final String text;
  final List<String> lines;
  final List<String> words;

  const OcrTextBlock({
    required this.text,
    this.lines = const [],
    this.words = const [],
  });
}

class OcrResult {
  final bool ok;
  final String text;
  final int blockCount;
  final List<OcrTextBlock> blocks;
  final String? error;

  const OcrResult({
    required this.ok,
    this.text = '',
    this.blockCount = 0,
    this.blocks = const [],
    this.error,
  });
}

class WifiSignalSnapshot {
  final bool enabled;
  final bool connected;
  final int rssiDbm;
  final int qualityPercent;
  final int linkSpeedMbps;
  final int frequencyMhz;
  final String band;
  final String ssid;

  const WifiSignalSnapshot({
    this.enabled = false,
    this.connected = false,
    this.rssiDbm = -127,
    this.qualityPercent = 0,
    this.linkSpeedMbps = 0,
    this.frequencyMhz = 0,
    this.band = 'Unknown',
    this.ssid = '',
  });
}

class BleDeviceSignal {
  final String name;
  final String address;
  final int rssiDbm;

  const BleDeviceSignal({
    required this.name,
    required this.address,
    required this.rssiDbm,
  });
}

class BluetoothSignalSnapshot {
  final bool supported;
  final bool enabled;
  final bool permissionGranted;
  final List<Map<String, String>> pairedDevices;
  final List<BleDeviceSignal> bleDevices;

  const BluetoothSignalSnapshot({
    this.supported = false,
    this.enabled = false,
    this.permissionGranted = false,
    this.pairedDevices = const [],
    this.bleDevices = const [],
  });
}

class SignalMeterTelemetry {
  final WifiSignalSnapshot wifi;
  final BluetoothSignalSnapshot bluetooth;
  final DateTime timestamp;

  const SignalMeterTelemetry({
    required this.wifi,
    required this.bluetooth,
    required this.timestamp,
  });
}

/// Shared Flutter bridge to [ToolerMediaToolsEngine] for SAF file/image pickers,
/// camera capture, on-device OCR, and live Wi-Fi/BLE signal meter telemetry.
class MediaToolsService {
  static final MediaToolsService _instance = MediaToolsService._internal();
  factory MediaToolsService() => _instance;
  MediaToolsService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.tooler.tooler/media_tools');

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<PickedMediaResult> pickImage() async {
    if (!_isAndroid) {
      return const PickedMediaResult(
        ok: false,
        error: 'Image picker requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('pickImageBytes');
      return _parsePicked(raw);
    } catch (e) {
      return PickedMediaResult(ok: false, error: e.toString());
    }
  }

  Future<PickedMediaResult> captureImage() async {
    if (!_isAndroid) {
      return const PickedMediaResult(
        ok: false,
        error: 'Camera capture requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('captureImageBytes');
      return _parsePicked(raw);
    } catch (e) {
      return PickedMediaResult(ok: false, error: e.toString());
    }
  }

  Future<PickedMediaResult> pickFile({List<String> mimeTypes = const []}) async {
    if (!_isAndroid) {
      return const PickedMediaResult(
        ok: false,
        error: 'File picker requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('pickBinaryFile', {
        'mimeTypes': mimeTypes,
      });
      return _parsePicked(raw);
    } catch (e) {
      return PickedMediaResult(ok: false, error: e.toString());
    }
  }

  Future<({bool ok, bool cancelled, String? name, String? error})> saveFile({
    required String suggestedName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (!_isAndroid) {
      return (
        ok: false,
        cancelled: false,
        name: null,
        error: 'SAF save requires an Android device.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('saveBinaryFile', {
        'name': suggestedName,
        'mimeType': mimeType,
        'bytes': bytes,
      });
      if (raw is Map) {
        return (
          ok: raw['ok'] == true,
          cancelled: raw['cancelled'] == true,
          name: raw['name']?.toString(),
          error: raw['error']?.toString(),
        );
      }
    } catch (e) {
      return (ok: false, cancelled: false, name: null, error: e.toString());
    }
    return (ok: false, cancelled: false, name: null, error: 'Save failed');
  }

  Future<OcrResult> recognizeText(Uint8List imageBytes) async {
    if (!_isAndroid) {
      return const OcrResult(
        ok: false,
        error: 'On-device OCR runs on Android.',
      );
    }
    try {
      final raw = await _channel.invokeMethod('recognizeText', {
        'bytes': imageBytes,
      });
      if (raw is Map) {
        final rawBlocks = (raw['blocks'] as List?) ?? const [];
        final parsedBlocks = <OcrTextBlock>[];
        for (final entry in rawBlocks) {
          if (entry is Map) {
            final blockText = entry['text']?.toString() ?? '';
            final lines = ((entry['lines'] as List?) ?? const [])
                .map((e) => e.toString())
                .where((s) => s.trim().isNotEmpty)
                .toList();
            final words = ((entry['words'] as List?) ?? const [])
                .map((e) => e.toString())
                .where((s) => s.trim().isNotEmpty)
                .toList();
            if (blockText.trim().isNotEmpty) {
              parsedBlocks.add(
                OcrTextBlock(text: blockText, lines: lines, words: words),
              );
            }
          }
        }
        return OcrResult(
          ok: raw['ok'] == true,
          text: raw['text']?.toString() ?? '',
          blockCount: (raw['blockCount'] as num?)?.toInt() ?? parsedBlocks.length,
          blocks: parsedBlocks,
          error: raw['error']?.toString(),
        );
      }
    } catch (e) {
      return OcrResult(ok: false, error: e.toString());
    }
    return const OcrResult(ok: false, error: 'OCR failed');
  }

  Future<SignalMeterTelemetry> getSignalTelemetry() async {
    try {
      final raw = await _channel.invokeMethod('getSignalTelemetry');
      if (raw is Map) {
        final w = (raw['wifi'] as Map?) ?? const {};
        final b = (raw['bluetooth'] as Map?) ?? const {};
        final pairedRaw = (b['paired'] as List?) ?? const [];
        final bleRaw = (b['bleDevices'] as List?) ?? const [];
        return SignalMeterTelemetry(
          wifi: WifiSignalSnapshot(
            enabled: w['enabled'] == true,
            connected: w['connected'] == true,
            rssiDbm: (w['rssiDbm'] as num?)?.toInt() ?? -127,
            qualityPercent: (w['qualityPercent'] as num?)?.toInt() ?? 0,
            linkSpeedMbps: (w['linkSpeedMbps'] as num?)?.toInt() ?? 0,
            frequencyMhz: (w['frequencyMhz'] as num?)?.toInt() ?? 0,
            band: w['band']?.toString() ?? 'Unknown',
            ssid: w['ssid']?.toString() ?? '',
          ),
          bluetooth: BluetoothSignalSnapshot(
            supported: b['supported'] == true,
            enabled: b['enabled'] == true,
            permissionGranted: b['permissionGranted'] == true,
            pairedDevices: pairedRaw
                .whereType<Map>()
                .map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString())))
                .toList(),
            bleDevices: bleRaw
                .whereType<Map>()
                .map(
                  (m) => BleDeviceSignal(
                    name: m['name']?.toString() ?? 'BLE Device',
                    address: m['address']?.toString() ?? '',
                    rssiDbm: (m['rssiDbm'] as num?)?.toInt() ?? -100,
                  ),
                )
                .toList()
              ..sort((a, b) => b.rssiDbm.compareTo(a.rssiDbm)),
          ),
          timestamp: DateTime.fromMillisecondsSinceEpoch(
            (raw['timestampMs'] as num?)?.toInt() ??
                DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
    } catch (_) {}
    return SignalMeterTelemetry(
      wifi: const WifiSignalSnapshot(),
      bluetooth: const BluetoothSignalSnapshot(),
      timestamp: DateTime.now(),
    );
  }

  Future<bool> startBleScan() async {
    try {
      return (await _channel.invokeMethod<bool>('startBleScan')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopBleScan() async {
    try {
      await _channel.invokeMethod('stopBleScan');
    } catch (_) {}
  }

  PickedMediaResult _parsePicked(dynamic raw) {
    if (raw is Map) {
      final rawBytes = raw['bytes'];
      return PickedMediaResult(
        ok: raw['ok'] == true,
        cancelled: raw['cancelled'] == true,
        name: raw['name']?.toString(),
        mimeType: raw['mimeType']?.toString(),
        uri: raw['uri']?.toString(),
        bytes: rawBytes is Uint8List ? rawBytes : null,
        error: raw['error']?.toString(),
      );
    }
    return const PickedMediaResult(ok: false, error: 'No response from picker');
  }
}
