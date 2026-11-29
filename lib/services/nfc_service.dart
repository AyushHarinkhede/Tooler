import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class NfcHardwareStatus {
  final bool supported;
  final bool enabled;
  final bool hceSupported;
  final bool secureNfcEnabled;
  final bool readerActive;
  final String mode;

  const NfcHardwareStatus({
    this.supported = false,
    this.enabled = false,
    this.hceSupported = false,
    this.secureNfcEnabled = false,
    this.readerActive = false,
    this.mode = 'read',
  });

  factory NfcHardwareStatus.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const NfcHardwareStatus();
    return NfcHardwareStatus(
      supported: map['supported'] as bool? ?? false,
      enabled: map['enabled'] as bool? ?? false,
      hceSupported: map['hceSupported'] as bool? ?? false,
      secureNfcEnabled: map['secureNfcEnabled'] as bool? ?? false,
      readerActive: map['readerActive'] as bool? ?? false,
      mode: map['mode'] as String? ?? 'read',
    );
  }
}

class NfcRecordItem {
  final String id;
  final String kind; // text, url, wifi, vcard, tel, sms, email, location, app, custom_uri, tooler_task, mime, unknown
  final String title;
  final String value;
  final String tnf;
  final String typeStr;
  final int byteLength;
  final String payloadHex;
  final String? actionUri;
  final Map<String, String> extras;

  const NfcRecordItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.value,
    this.tnf = 'Well Known (0x01)',
    this.typeStr = '',
    this.byteLength = 0,
    this.payloadHex = '',
    this.actionUri,
    this.extras = const {},
  });

  /// Client-side NDEF byte length estimate for offline/test UI responsiveness.
  int estimatedBytes() {
    if (byteLength > 0) return byteLength;
    switch (kind) {
      case 'text':
        return 7 + utf8.encode(value).length;
      case 'url':
      case 'custom_uri':
      case 'tooler_task':
        return 5 + utf8.encode(value).length;
      case 'tel':
        return 5 + utf8.encode('tel:$value').length;
      case 'sms':
        final b = extras['body'] ?? '';
        return 5 + utf8.encode(b.isEmpty ? 'sms:$value' : 'sms:$value?body=$b').length;
      case 'email':
        final s = extras['subject'] ?? '';
        final b = extras['body'] ?? '';
        return 6 + utf8.encode('mailto:$value?subject=$s&body=$b').length;
      case 'location':
        return 8 + utf8.encode('${extras['lat'] ?? ''},${extras['lng'] ?? ''}').length;
      case 'app':
        return 19 + utf8.encode(value).length;
      case 'wifi':
        final ssid = extras['ssid'] ?? value;
        final pwd = extras['password'] ?? '';
        return 52 + utf8.encode(ssid).length + utf8.encode(pwd).length;
      case 'vcard':
        final card = extras['rawVcard'] ?? buildVcardString(extras);
        return 14 + utf8.encode(card).length;
      default:
        return 6 + utf8.encode(value).length;
    }
  }

  static String buildVcardString(Map<String, String> f) {
    final lines = <String>[
      'BEGIN:VCARD',
      'VERSION:3.0',
      'FN:${(f['name'] ?? '').trim()}',
      if ((f['org'] ?? '').trim().isNotEmpty) 'ORG:${f['org']!.trim()}',
      if ((f['role'] ?? '').trim().isNotEmpty) 'TITLE:${f['role']!.trim()}',
      if ((f['phone'] ?? '').trim().isNotEmpty) 'TEL;TYPE=CELL:${f['phone']!.trim()}',
      if ((f['email'] ?? '').trim().isNotEmpty) 'EMAIL:${f['email']!.trim()}',
      if ((f['website'] ?? '').trim().isNotEmpty) 'URL:${f['website']!.trim()}',
      if ((f['note'] ?? '').trim().isNotEmpty) 'NOTE:${f['note']!.trim()}',
      'END:VCARD',
    ];
    return lines.join('\n');
  }

  Map<String, dynamic> toNativeMap() => {
        'id': id,
        'kind': kind,
        'title': title,
        'value': value,
        'extras': extras,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'value': value,
        'tnf': tnf,
        'typeStr': typeStr,
        'byteLength': estimatedBytes(),
        'payloadHex': payloadHex,
        'actionUri': actionUri,
        'extras': extras,
      };

  factory NfcRecordItem.fromMap(Map<dynamic, dynamic> map, [int fallbackIdx = 0]) {
    final rawExtras = map['extras'];
    final extrasMap = <String, String>{};
    if (rawExtras is Map) {
      rawExtras.forEach((k, v) {
        extrasMap[k.toString()] = v?.toString() ?? '';
      });
    }
    return NfcRecordItem(
      id: map['id']?.toString() ?? 'rec_${DateTime.now().microsecondsSinceEpoch}_$fallbackIdx',
      kind: map['kind']?.toString() ?? 'text',
      title: map['title']?.toString() ?? 'Record ${fallbackIdx + 1}',
      value: map['value']?.toString() ?? '',
      tnf: map['tnf']?.toString() ?? 'Well Known (0x01)',
      typeStr: map['typeStr']?.toString() ?? '',
      byteLength: (map['byteLength'] as num?)?.toInt() ?? 0,
      payloadHex: map['payloadHex']?.toString() ?? '',
      actionUri: map['actionUri']?.toString(),
      extras: extrasMap,
    );
  }
}

class NfcMemoryPage {
  final String addr;
  final String label;
  final String hex;
  final String ascii;

  const NfcMemoryPage({
    required this.addr,
    required this.label,
    required this.hex,
    required this.ascii,
  });

  factory NfcMemoryPage.fromMap(Map<dynamic, dynamic> map) => NfcMemoryPage(
        addr: map['addr']?.toString() ?? '00',
        label: map['label']?.toString() ?? 'DATA',
        hex: map['hex']?.toString() ?? '--',
        ascii: map['ascii']?.toString() ?? '',
      );
}

class NfcTagData {
  final String uidHex;
  final String tagType;
  final String chipModel;
  final List<String> technologies;
  final String atqa;
  final String sak;
  final bool? passwordProtected;
  final String memoryInfo;
  final int memoryBytes;
  final int pageCount;
  final int pageSize;
  final String dataFormat;
  final int ndefSize;
  final int ndefMaxSize;
  final bool isWritable;
  final bool canMakeReadOnly;
  final List<NfcRecordItem> records;
  final List<NfcMemoryPage> memoryPages;
  final DateTime scannedAt;

  const NfcTagData({
    required this.uidHex,
    required this.tagType,
    required this.chipModel,
    required this.technologies,
    required this.atqa,
    required this.sak,
    this.passwordProtected,
    required this.memoryInfo,
    required this.memoryBytes,
    required this.pageCount,
    required this.pageSize,
    required this.dataFormat,
    required this.ndefSize,
    required this.ndefMaxSize,
    required this.isWritable,
    required this.canMakeReadOnly,
    required this.records,
    this.memoryPages = const [],
    required this.scannedAt,
  });

  factory NfcTagData.fromMap(Map<dynamic, dynamic> map) {
    final rawTech = map['technologies'] as List<dynamic>? ?? const [];
    final rawRecords = map['records'] as List<dynamic>? ?? const [];
    final rawPages = map['memoryPages'] as List<dynamic>? ?? const [];

    return NfcTagData(
      uidHex: map['uidHex']?.toString() ?? '--',
      tagType: map['tagType']?.toString() ?? 'ISO 14443',
      chipModel: map['chipModel']?.toString() ?? 'Generic NFC Tag',
      technologies: rawTech.map((e) => e.toString()).toList(),
      atqa: map['atqa']?.toString() ?? '--',
      sak: map['sak']?.toString() ?? '--',
      passwordProtected: map['passwordProtected'] as bool?,
      memoryInfo: map['memoryInfo']?.toString() ?? 'Unavailable',
      memoryBytes: (map['memoryBytes'] as num?)?.toInt() ?? 0,
      pageCount: (map['pageCount'] as num?)?.toInt() ?? 0,
      pageSize: (map['pageSize'] as num?)?.toInt() ?? 4,
      dataFormat: map['dataFormat']?.toString() ?? 'NFC Forum Type 2',
      ndefSize: (map['ndefSize'] as num?)?.toInt() ?? 0,
      ndefMaxSize: (map['ndefMaxSize'] as num?)?.toInt() ?? 0,
      isWritable: map['isWritable'] as bool? ?? false,
      canMakeReadOnly: map['canMakeReadOnly'] as bool? ?? false,
      records: List.generate(
        rawRecords.length,
        (i) => NfcRecordItem.fromMap(rawRecords[i] as Map<dynamic, dynamic>, i),
      ),
      memoryPages: rawPages
          .whereType<Map<dynamic, dynamic>>()
          .map(NfcMemoryPage.fromMap)
          .toList(),
      scannedAt: DateTime.tryParse(map['scannedAtIso']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'uidHex': uidHex,
        'tagType': tagType,
        'chipModel': chipModel,
        'technologies': technologies,
        'atqa': atqa,
        'sak': sak,
        'passwordProtected': passwordProtected,
        'memoryInfo': memoryInfo,
        'memoryBytes': memoryBytes,
        'pageCount': pageCount,
        'pageSize': pageSize,
        'dataFormat': dataFormat,
        'ndefSize': ndefSize,
        'ndefMaxSize': ndefMaxSize,
        'isWritable': isWritable,
        'canMakeReadOnly': canMakeReadOnly,
        'records': records.map((r) => r.toJson()).toList(),
        'scannedAtIso': scannedAt.toIso8601String(),
      };
}

class SavedNfcMessage {
  final String id;
  final String name;
  final NfcRecordItem record;
  final DateTime createdAt;

  const SavedNfcMessage({
    required this.id,
    required this.name,
    required this.record,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'record': record.toJson(),
        'createdAtIso': createdAt.toIso8601String(),
      };

  factory SavedNfcMessage.fromJson(Map<String, dynamic> json) => SavedNfcMessage(
        id: json['id']?.toString() ?? 'saved_${DateTime.now().microsecondsSinceEpoch}',
        name: json['name']?.toString() ?? 'Saved NFC Message',
        record: NfcRecordItem.fromMap(
          (json['record'] as Map<dynamic, dynamic>?) ?? const {},
        ),
        createdAt: DateTime.tryParse(json['createdAtIso']?.toString() ?? '') ?? DateTime.now(),
      );
}

class NfcTaskAction {
  final String id;
  final String kind; // condition_scan_count, open_url, copy_text, wifi_settings, launch_tool, sound_alert
  final String title;
  final String subtitle;
  final Map<String, String> params;

  const NfcTaskAction({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.params = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'subtitle': subtitle,
        'params': params,
      };

  factory NfcTaskAction.fromJson(Map<String, dynamic> json) {
    final pRaw = json['params'];
    final p = <String, String>{};
    if (pRaw is Map) {
      pRaw.forEach((k, v) => p[k.toString()] = v?.toString() ?? '');
    }
    return NfcTaskAction(
      id: json['id']?.toString() ?? 'act_${DateTime.now().microsecondsSinceEpoch}',
      kind: json['kind']?.toString() ?? 'open_url',
      title: json['title']?.toString() ?? 'Task Action',
      subtitle: json['subtitle']?.toString() ?? '',
      params: p,
    );
  }
}

class NfcTaskProfile {
  final String id;
  final String name;
  final String? boundUidHex;
  final int scanCount;
  final List<NfcTaskAction> actions;

  const NfcTaskProfile({
    required this.id,
    required this.name,
    this.boundUidHex,
    this.scanCount = 0,
    required this.actions,
  });

  NfcTaskProfile copyWith({
    String? name,
    String? boundUidHex,
    int? scanCount,
    List<NfcTaskAction>? actions,
  }) =>
      NfcTaskProfile(
        id: id,
        name: name ?? this.name,
        boundUidHex: boundUidHex ?? this.boundUidHex,
        scanCount: scanCount ?? this.scanCount,
        actions: actions ?? this.actions,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'boundUidHex': boundUidHex,
        'scanCount': scanCount,
        'actions': actions.map((a) => a.toJson()).toList(),
      };

  factory NfcTaskProfile.fromJson(Map<String, dynamic> json) {
    final aRaw = json['actions'] as List<dynamic>? ?? const [];
    return NfcTaskProfile(
      id: json['id']?.toString() ?? 'task_${DateTime.now().microsecondsSinceEpoch}',
      name: json['name']?.toString() ?? 'NFC Automation',
      boundUidHex: json['boundUidHex']?.toString(),
      scanCount: (json['scanCount'] as num?)?.toInt() ?? 0,
      actions: aRaw
          .whereType<Map>()
          .map((e) => NfcTaskAction.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class NfcService {
  static final NfcService _instance = NfcService._internal();
  factory NfcService() => _instance;
  NfcService._internal();

  static const MethodChannel _channel = MethodChannel('com.tooler.tooler/nfc');
  static const EventChannel _eventsChannel = EventChannel('com.tooler.tooler/nfc_events');

  Stream<Map<String, dynamic>>? _broadcastEvents;

  Stream<Map<String, dynamic>> get events {
    _broadcastEvents ??= _eventsChannel
        .receiveBroadcastStream()
        .map((e) => Map<String, dynamic>.from(e as Map));
    return _broadcastEvents!;
  }

  Future<NfcHardwareStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('getNfcStatus');
      if (raw is Map) {
        return NfcHardwareStatus.fromMap(raw);
      }
    } catch (_) {}
    return const NfcHardwareStatus();
  }

  Future<bool> openNfcSettings() async {
    try {
      final res = await _channel.invokeMethod<bool>('openNfcSettings');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> consumePendingNfcLaunch() async {
    try {
      return await _channel.invokeMethod<String>('consumePendingNfcLaunch');
    } catch (_) {
      return null;
    }
  }

  Future<int> estimateNdefBytes(List<NfcRecordItem> records) async {
    final localFallback =
        records.fold<int>(0, (sum, rec) => sum + rec.estimatedBytes());
    try {
      final res = await _channel.invokeMethod<int>('estimateNdefBytes', {
        'records': records.map((r) => r.toNativeMap()).toList(),
      });
      return res ?? localFallback;
    } catch (_) {
      return localFallback;
    }
  }

  Future<Map<String, dynamic>> startSession({
    required String mode,
    List<NfcRecordItem> records = const [],
    String password = '',
    String oldPassword = '',
    String commandHex = '',
    String dumpHex = '',
  }) async {
    try {
      final res = await _channel.invokeMethod<dynamic>('startSession', {
        'mode': mode,
        'records': records.map((r) => r.toNativeMap()).toList(),
        'password': password,
        'oldPassword': oldPassword,
        'commandHex': commandHex,
        'dumpHex': dumpHex,
      });
      if (res is Map) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
    return {'ok': false, 'error': 'NFC service unavailable'};
  }

  Future<void> stopSession() async {
    try {
      await _channel.invokeMethod('stopSession');
    } catch (_) {}
  }

  /// Launches a decoded NDEF URI / tel / sms / email / geo record cleanly.
  Future<bool> executeRecordAction(NfcRecordItem record) async {
    final uriStr = record.actionUri ??
        (record.kind == 'url' ? record.value : null) ??
        (record.kind == 'tel' ? 'tel:${record.value}' : null) ??
        (record.kind == 'email' ? 'mailto:${record.value}' : null);
    if (uriStr == null || uriStr.isEmpty) return false;
    try {
      final uri = Uri.parse(uriStr);
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
