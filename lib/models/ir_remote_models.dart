import 'dart:convert';

enum IrDeviceCategory {
  tv,
  ac,
  stb,
  fan,
  audio,
  projector,
  cameraLight,
}

extension IrDeviceCategoryX on IrDeviceCategory {
  String get key => name;

  String get label {
    switch (this) {
      case IrDeviceCategory.tv:
        return 'TV & Smart Display';
      case IrDeviceCategory.ac:
        return 'Air Conditioner';
      case IrDeviceCategory.stb:
        return 'Set-Top Box / DTH';
      case IrDeviceCategory.fan:
        return 'Fan & Cooler';
      case IrDeviceCategory.audio:
        return 'Soundbar & Audio';
      case IrDeviceCategory.projector:
        return 'Projector';
      case IrDeviceCategory.cameraLight:
        return 'LED & Camera';
    }
  }

  String get shortLabel {
    switch (this) {
      case IrDeviceCategory.tv:
        return 'TV';
      case IrDeviceCategory.ac:
        return 'AC';
      case IrDeviceCategory.stb:
        return 'STB';
      case IrDeviceCategory.fan:
        return 'Fan';
      case IrDeviceCategory.audio:
        return 'Audio';
      case IrDeviceCategory.projector:
        return 'Projector';
      case IrDeviceCategory.cameraLight:
        return 'LED/Cam';
    }
  }

  static IrDeviceCategory fromKey(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final v in IrDeviceCategory.values) {
      if (v.name.toLowerCase() == norm ||
          v.shortLabel.toLowerCase() == norm) {
        return v;
      }
    }
    if (norm.contains('climate') ||
        norm.contains('air') ||
        norm.contains('ac')) {
      return IrDeviceCategory.ac;
    }
    if (norm.contains('cable') ||
        norm.contains('sat') ||
        norm.contains('dth') ||
        norm.contains('set_top') ||
        norm.contains('stb')) {
      return IrDeviceCategory.stb;
    }
    if (norm.contains('fan') || norm.contains('cooler')) {
      return IrDeviceCategory.fan;
    }
    if (norm.contains('audio') ||
        norm.contains('receiver') ||
        norm.contains('speaker') ||
        norm.contains('sound') ||
        norm.contains('amp')) {
      return IrDeviceCategory.audio;
    }
    if (norm.contains('projector')) {
      return IrDeviceCategory.projector;
    }
    if (norm.contains('led') ||
        norm.contains('light') ||
        norm.contains('camera')) {
      return IrDeviceCategory.cameraLight;
    }
    return IrDeviceCategory.tv;
  }
}

enum IrRelayMode {
  hardwareOnly,
  hardwareAndApi,
  apiBridgeFallback,
}

extension IrRelayModeX on IrRelayMode {
  String get label {
    switch (this) {
      case IrRelayMode.hardwareOnly:
        return 'Phone IR Hardware Only';
      case IrRelayMode.hardwareAndApi:
        return 'Phone IR + API Webhook';
      case IrRelayMode.apiBridgeFallback:
        return 'Auto (IR Sensor or Wi-Fi API)';
    }
  }

  String get shortLabel {
    switch (this) {
      case IrRelayMode.hardwareOnly:
        return 'HW Only';
      case IrRelayMode.hardwareAndApi:
        return 'HW + API';
      case IrRelayMode.apiBridgeFallback:
        return 'Auto Sync';
    }
  }

  static IrRelayMode fromKey(String? raw) {
    for (final m in IrRelayMode.values) {
      if (m.name == raw) return m;
    }
    return IrRelayMode.apiBridgeFallback;
  }
}

class IrCarrierRange {
  final int minHz;
  final int maxHz;

  const IrCarrierRange({required this.minHz, required this.maxHz});

  String get label => '${(minHz / 1000).round()}–${(maxHz / 1000).round()} kHz';
}

class IrOtgDevice {
  final String deviceName;
  final String productName;
  final String manufacturerName;
  final int vendorId;
  final int productId;
  final bool hasPermission;
  final bool isLikelyIr;

  const IrOtgDevice({
    required this.deviceName,
    required this.productName,
    this.manufacturerName = 'USB OTG',
    this.vendorId = 0,
    this.productId = 0,
    this.hasPermission = false,
    this.isLikelyIr = false,
  });

  String get vidPidHex =>
      '${vendorId.toRadixString(16).padLeft(4, '0').toUpperCase()}:${productId.toRadixString(16).padLeft(4, '0').toUpperCase()}';

  factory IrOtgDevice.fromMap(Map<Object?, Object?> map) {
    return IrOtgDevice(
      deviceName: map['deviceName']?.toString() ?? '',
      productName: map['productName']?.toString() ?? 'USB OTG Device',
      manufacturerName: map['manufacturerName']?.toString() ?? 'USB OTG',
      vendorId: _toInt(map['vendorId']),
      productId: _toInt(map['productId']),
      hasPermission: map['hasPermission'] == true,
      isLikelyIr: map['isLikelyIr'] == true,
    );
  }
}

class IrHardwareStatus {
  final bool hasIrEmitter;
  final bool hasBuiltInIr;
  final bool hasOtgDongle;
  final bool hasOtgAttached;
  final String activeSource; // 'built_in' | 'otg_usb' | 'none'
  final List<IrOtgDevice> otgDevices;
  final String selectedOtgDeviceName;
  final bool hasSystemFeature;
  final bool synced;
  final bool permissionGranted;
  final List<IrCarrierRange> carrierRanges;
  final String carrierSummary;
  final String deviceManufacturer;
  final String deviceModel;
  final String hardwareChipset;
  final String statusMessage;
  final DateTime? syncedAt;

  const IrHardwareStatus({
    this.hasIrEmitter = false,
    this.hasBuiltInIr = false,
    this.hasOtgDongle = false,
    this.hasOtgAttached = false,
    this.activeSource = 'none',
    this.otgDevices = const [],
    this.selectedOtgDeviceName = '',
    this.hasSystemFeature = false,
    this.synced = false,
    this.permissionGranted = false,
    this.carrierRanges = const [],
    this.carrierSummary = 'Not scanned yet',
    this.deviceManufacturer = '',
    this.deviceModel = '',
    this.hardwareChipset = '',
    this.statusMessage = 'Tap Sync Sensor to detect built-in IR blaster',
    this.syncedAt,
  });

  factory IrHardwareStatus.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const IrHardwareStatus();
    final rawRanges = map['carrierRanges'];
    final ranges = <IrCarrierRange>[];
    if (rawRanges is List) {
      for (final item in rawRanges) {
        if (item is Map) {
          final minHz = _toInt(item['minHz']);
          final maxHz = _toInt(item['maxHz']);
          if (minHz > 0 && maxHz >= minHz) {
            ranges.add(IrCarrierRange(minHz: minHz, maxHz: maxHz));
          }
        }
      }
    }
    final rawOtg = map['otgDevices'];
    final otgList = <IrOtgDevice>[];
    if (rawOtg is List) {
      for (final item in rawOtg) {
        if (item is Map) {
          otgList.add(IrOtgDevice.fromMap(item));
        }
      }
    }
    final hasIr = map['hasIrEmitter'] == true;
    final hasOtg = map['hasOtgDongle'] == true;
    final hasBuiltIn = map.containsKey('hasBuiltInIr')
        ? map['hasBuiltInIr'] == true
        : (hasIr && !hasOtg);

    return IrHardwareStatus(
      hasIrEmitter: hasIr,
      hasBuiltInIr: hasBuiltIn,
      hasOtgDongle: hasOtg,
      hasOtgAttached: map['hasOtgAttached'] == true || otgList.isNotEmpty,
      activeSource: map['activeSource']?.toString() ??
          (hasBuiltIn ? 'built_in' : (hasOtg ? 'otg_usb' : 'none')),
      otgDevices: otgList,
      selectedOtgDeviceName: map['selectedOtgDeviceName']?.toString() ?? '',
      hasSystemFeature: map['hasSystemFeature'] == true,
      synced: map['synced'] == true,
      permissionGranted: map['permissionGranted'] == true,
      carrierRanges: ranges,
      carrierSummary: map['carrierSummary']?.toString() ?? 'Unavailable',
      deviceManufacturer: map['deviceManufacturer']?.toString() ?? '',
      deviceModel: map['deviceModel']?.toString() ?? '',
      hardwareChipset: map['hardwareChipset']?.toString() ?? '',
      statusMessage: map['statusMessage']?.toString() ?? '',
      syncedAt: DateTime.tryParse(map['syncedAtIso']?.toString() ?? ''),
    );
  }
}

class IrSignalButton {
  final String id;
  final String label;
  final String role;
  final String txMode; // 'protocol' | 'raw' | 'pronto' | 'ac_state'
  final String protocol;
  final int carrierHz;
  final int address;
  final int subdevice;
  final int command;
  final String hexCode;
  final String addressHex;
  final String commandHex;
  final String prontoHex;
  final List<int> rawPattern;

  const IrSignalButton({
    required this.id,
    required this.label,
    required this.role,
    this.txMode = 'protocol',
    this.protocol = 'NEC',
    this.carrierHz = 38000,
    this.address = 0,
    this.subdevice = -1,
    this.command = 0,
    this.hexCode = '',
    this.addressHex = '',
    this.commandHex = '',
    this.prontoHex = '',
    this.rawPattern = const [],
  });

  String get displayCode {
    if (hexCode.isNotEmpty) return hexCode;
    if (addressHex.isNotEmpty || commandHex.isNotEmpty) {
      return '${addressHex.trim()} / ${commandHex.trim()}';
    }
    if (prontoHex.isNotEmpty) return 'Pronto (${prontoHex.split(RegExp(r"\s+")).length}w)';
    if (rawPattern.isNotEmpty) return 'RAW (${rawPattern.length}p)';
    return '0x${address.toRadixString(16).toUpperCase()}:0x${command.toRadixString(16).toUpperCase()}';
  }

  Map<String, dynamic> toNativeTxPayload({int repeatCount = 1}) => {
        'buttonLabel': label,
        'txMode': txMode,
        'protocol': protocol,
        'carrierHz': carrierHz,
        'address': address,
        'subdevice': subdevice,
        'command': command,
        'hexCode': hexCode,
        'addressHex': addressHex,
        'commandHex': commandHex,
        'prontoHex': prontoHex,
        'pattern': rawPattern,
        'repeatCount': repeatCount,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'role': role,
        'txMode': txMode,
        'protocol': protocol,
        'carrierHz': carrierHz,
        'address': address,
        'subdevice': subdevice,
        'command': command,
        'hexCode': hexCode,
        'addressHex': addressHex,
        'commandHex': commandHex,
        'prontoHex': prontoHex,
        'rawPattern': rawPattern,
      };

  factory IrSignalButton.fromJson(Map<String, dynamic> json) {
    final rawPat = (json['rawPattern'] as List<dynamic>? ?? const [])
        .map((e) => _toInt(e))
        .where((v) => v > 0)
        .toList();
    return IrSignalButton(
      id: json['id']?.toString() ?? 'btn_${json['label'] ?? 'cmd'}',
      label: json['label']?.toString() ?? 'Key',
      role: json['role']?.toString() ?? 'custom',
      txMode: json['txMode']?.toString() ?? 'protocol',
      protocol: json['protocol']?.toString() ?? 'NEC',
      carrierHz: _toInt(json['carrierHz'], fallback: 38000),
      address: _toInt(json['address']),
      subdevice: _toInt(json['subdevice'], fallback: -1),
      command: _toInt(json['command']),
      hexCode: json['hexCode']?.toString() ?? '',
      addressHex: json['addressHex']?.toString() ?? '',
      commandHex: json['commandHex']?.toString() ?? '',
      prontoHex: json['prontoHex']?.toString() ?? '',
      rawPattern: rawPat,
    );
  }
}

class IrRemoteProfile {
  final String id;
  final String brand;
  final String modelName;
  final IrDeviceCategory category;
  final int profileIndex;
  final String source; // 'built_in' | 'irdb_cloud' | 'flipper_cloud' | 'custom_import'
  final String acFamily; // 'COOLIX' | 'LG_AC' | 'GREE' | ''
  final String? remotePath;
  final List<IrSignalButton> buttons;

  const IrRemoteProfile({
    required this.id,
    required this.brand,
    required this.modelName,
    required this.category,
    this.profileIndex = 1,
    this.source = 'built_in',
    this.acFamily = '',
    this.remotePath,
    required this.buttons,
  });

  IrSignalButton? buttonForRole(String role) {
    final target = role.toLowerCase();
    for (final b in buttons) {
      if (b.role.toLowerCase() == target) return b;
    }
    return null;
  }

  String get primaryProtocol {
    if (buttons.isNotEmpty) return buttons.first.protocol;
    if (acFamily.isNotEmpty) return acFamily;
    return 'NEC';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand,
        'modelName': modelName,
        'category': category.key,
        'profileIndex': profileIndex,
        'source': source,
        'acFamily': acFamily,
        'remotePath': remotePath,
        'buttons': buttons.map((b) => b.toJson()).toList(),
      };

  factory IrRemoteProfile.fromJson(Map<String, dynamic> json) {
    final rawButtons = json['buttons'] as List<dynamic>? ?? const [];
    return IrRemoteProfile(
      id: json['id']?.toString() ?? 'profile_${DateTime.now().millisecondsSinceEpoch}',
      brand: json['brand']?.toString() ?? 'Generic',
      modelName: json['modelName']?.toString() ?? 'Universal Profile',
      category: IrDeviceCategoryX.fromKey(json['category']?.toString()),
      profileIndex: _toInt(json['profileIndex'], fallback: 1),
      source: json['source']?.toString() ?? 'built_in',
      acFamily: json['acFamily']?.toString() ?? '',
      remotePath: json['remotePath']?.toString(),
      buttons: rawButtons
          .whereType<Map>()
          .map((m) => IrSignalButton.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }
}

class IrAcState {
  final bool power;
  final int tempC;
  final String mode; // 'cool' | 'auto' | 'dry' | 'fan' | 'heat'
  final String fan; // 'auto' | 'low' | 'mid' | 'high' | 'turbo'
  final bool swing;
  final bool eco;
  final bool sleep;

  const IrAcState({
    this.power = true,
    this.tempC = 24,
    this.mode = 'cool',
    this.fan = 'auto',
    this.swing = false,
    this.eco = false,
    this.sleep = false,
  });

  IrAcState copyWith({
    bool? power,
    int? tempC,
    String? mode,
    String? fan,
    bool? swing,
    bool? eco,
    bool? sleep,
  }) {
    return IrAcState(
      power: power ?? this.power,
      tempC: (tempC ?? this.tempC).clamp(16, 30),
      mode: mode ?? this.mode,
      fan: fan ?? this.fan,
      swing: swing ?? this.swing,
      eco: eco ?? this.eco,
      sleep: sleep ?? this.sleep,
    );
  }

  Map<String, dynamic> toJson() => {
        'power': power,
        'tempC': tempC,
        'mode': mode,
        'fan': fan,
        'swing': swing,
        'eco': eco,
        'sleep': sleep,
      };

  factory IrAcState.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const IrAcState();
    return IrAcState(
      power: json['power'] != false,
      tempC: _toInt(json['tempC'], fallback: 24).clamp(16, 30),
      mode: json['mode']?.toString() ?? 'cool',
      fan: json['fan']?.toString() ?? 'auto',
      swing: json['swing'] == true,
      eco: json['eco'] == true,
      sleep: json['sleep'] == true,
    );
  }
}

class SavedIrRemote {
  final String id;
  final String roomLabel;
  final String customTitle;
  final IrRemoteProfile profile;
  final IrAcState acState;
  final DateTime createdAt;
  final DateTime lastUsedAt;
  final int blastCount;

  const SavedIrRemote({
    required this.id,
    this.roomLabel = 'Living Room',
    this.customTitle = '',
    required this.profile,
    this.acState = const IrAcState(),
    required this.createdAt,
    required this.lastUsedAt,
    this.blastCount = 0,
  });

  String get displayTitle =>
      customTitle.trim().isNotEmpty ? customTitle.trim() : '${profile.brand} ${profile.category.shortLabel}';

  SavedIrRemote copyWith({
    String? roomLabel,
    String? customTitle,
    IrRemoteProfile? profile,
    IrAcState? acState,
    DateTime? lastUsedAt,
    int? blastCount,
  }) {
    return SavedIrRemote(
      id: id,
      roomLabel: roomLabel ?? this.roomLabel,
      customTitle: customTitle ?? this.customTitle,
      profile: profile ?? this.profile,
      acState: acState ?? this.acState,
      createdAt: createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      blastCount: blastCount ?? this.blastCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomLabel': roomLabel,
        'customTitle': customTitle,
        'profile': profile.toJson(),
        'acState': acState.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'lastUsedAt': lastUsedAt.toIso8601String(),
        'blastCount': blastCount,
      };

  factory SavedIrRemote.fromJson(Map<String, dynamic> json) {
    final profMap = json['profile'] is Map
        ? Map<String, dynamic>.from(json['profile'] as Map)
        : <String, dynamic>{};
    final acMap = json['acState'] is Map
        ? Map<String, dynamic>.from(json['acState'] as Map)
        : null;
    return SavedIrRemote(
      id: json['id']?.toString() ?? 'saved_${DateTime.now().millisecondsSinceEpoch}',
      roomLabel: json['roomLabel']?.toString() ?? 'Living Room',
      customTitle: json['customTitle']?.toString() ?? '',
      profile: IrRemoteProfile.fromJson(profMap),
      acState: IrAcState.fromJson(acMap),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      lastUsedAt: DateTime.tryParse(json['lastUsedAt']?.toString() ?? '') ?? DateTime.now(),
      blastCount: _toInt(json['blastCount']),
    );
  }
}

class IrTransmitResult {
  final bool ok;
  final bool transmitted;
  final bool hardwareUsed;
  final String hardwareType; // 'built_in' | 'otg_usb' | 'none'
  final bool apiDispatched;
  final int? apiStatusCode;
  final String? apiResponsePreview;
  final int carrierHz;
  final int pulseCount;
  final int totalDurationMs;
  final int txLatencyMs;
  final String protocol;
  final String hexCode;
  final String buttonLabel;
  final List<int> patternPreview;
  final String? error;

  const IrTransmitResult({
    required this.ok,
    this.transmitted = false,
    this.hardwareUsed = false,
    this.hardwareType = 'none',
    this.apiDispatched = false,
    this.apiStatusCode,
    this.apiResponsePreview,
    this.carrierHz = 38000,
    this.pulseCount = 0,
    this.totalDurationMs = 0,
    this.txLatencyMs = 0,
    this.protocol = 'NEC',
    this.hexCode = '',
    this.buttonLabel = '',
    this.patternPreview = const [],
    this.error,
  });

  factory IrTransmitResult.fromMap(
    Map<Object?, Object?>? map, {
    bool apiDispatched = false,
    int? apiStatusCode,
    String? apiResponsePreview,
  }) {
    if (map == null) {
      return IrTransmitResult(
        ok: apiDispatched,
        transmitted: apiDispatched,
        apiDispatched: apiDispatched,
        apiStatusCode: apiStatusCode,
        apiResponsePreview: apiResponsePreview,
        error: apiDispatched ? null : 'IR engine did not return a response',
      );
    }
    final rawPrev = (map['patternPreview'] as List?)
            ?.map((e) => _toInt(e))
            .where((v) => v > 0)
            .toList() ??
        const <int>[];
    final hwTx = map['transmitted'] == true;
    return IrTransmitResult(
      ok: (map['ok'] == true) || apiDispatched,
      transmitted: hwTx || apiDispatched,
      hardwareUsed: map['hardwareUsed'] == true,
      hardwareType: map['hardwareType']?.toString() ??
          (map['hardwareUsed'] == true ? 'built_in' : 'none'),
      apiDispatched: apiDispatched,
      apiStatusCode: apiStatusCode,
      apiResponsePreview: apiResponsePreview,
      carrierHz: _toInt(map['carrierHz'], fallback: 38000),
      pulseCount: _toInt(map['pulseCount']),
      totalDurationMs: _toInt(map['totalDurationMs']),
      txLatencyMs: _toInt(map['txLatencyMs']),
      protocol: map['protocol']?.toString() ?? 'NEC',
      hexCode: map['hexCode']?.toString() ?? '',
      buttonLabel: map['buttonLabel']?.toString() ?? '',
      patternPreview: rawPrev,
      error: (hwTx || apiDispatched) ? null : map['error']?.toString(),
    );
  }
}

class IrBackendConfig {
  final bool cloudIrdbEnabled;
  final bool flipperCloudEnabled;
  final String customApiUrl;
  final String customApiMethod; // 'POST' | 'GET'
  final String customApiKey;
  final IrRelayMode relayMode;
  final bool hapticOnSend;
  final int repeatBoost;

  const IrBackendConfig({
    this.cloudIrdbEnabled = true,
    this.flipperCloudEnabled = true,
    this.customApiUrl = '',
    this.customApiMethod = 'POST',
    this.customApiKey = '',
    this.relayMode = IrRelayMode.apiBridgeFallback,
    this.hapticOnSend = true,
    this.repeatBoost = 1,
  });

  bool get hasCustomApi => customApiUrl.trim().isNotEmpty;

  int get activeEngineCount {
    int count = 1; // Built-in Multi-Protocol Native Engine is always active
    if (cloudIrdbEnabled) count++;
    if (flipperCloudEnabled) count++;
    if (hasCustomApi) count++;
    return count;
  }

  IrBackendConfig copyWith({
    bool? cloudIrdbEnabled,
    bool? flipperCloudEnabled,
    String? customApiUrl,
    String? customApiMethod,
    String? customApiKey,
    IrRelayMode? relayMode,
    bool? hapticOnSend,
    int? repeatBoost,
  }) {
    return IrBackendConfig(
      cloudIrdbEnabled: cloudIrdbEnabled ?? this.cloudIrdbEnabled,
      flipperCloudEnabled: flipperCloudEnabled ?? this.flipperCloudEnabled,
      customApiUrl: customApiUrl ?? this.customApiUrl,
      customApiMethod: customApiMethod ?? this.customApiMethod,
      customApiKey: customApiKey ?? this.customApiKey,
      relayMode: relayMode ?? this.relayMode,
      hapticOnSend: hapticOnSend ?? this.hapticOnSend,
      repeatBoost: (repeatBoost ?? this.repeatBoost).clamp(1, 3),
    );
  }

  Map<String, dynamic> toJson() => {
        'cloudIrdbEnabled': cloudIrdbEnabled,
        'flipperCloudEnabled': flipperCloudEnabled,
        'customApiUrl': customApiUrl,
        'customApiMethod': customApiMethod,
        'customApiKey': customApiKey,
        'relayMode': relayMode.name,
        'hapticOnSend': hapticOnSend,
        'repeatBoost': repeatBoost,
      };

  factory IrBackendConfig.fromJson(Map<String, dynamic> json) {
    return IrBackendConfig(
      cloudIrdbEnabled: json['cloudIrdbEnabled'] != false,
      flipperCloudEnabled: json['flipperCloudEnabled'] != false,
      customApiUrl: json['customApiUrl']?.toString() ?? '',
      customApiMethod:
          json['customApiMethod']?.toString().toUpperCase() == 'GET' ? 'GET' : 'POST',
      customApiKey: json['customApiKey']?.toString() ?? '',
      relayMode: IrRelayModeX.fromKey(json['relayMode']?.toString()),
      hapticOnSend: json['hapticOnSend'] != false,
      repeatBoost: _toInt(json['repeatBoost'], fallback: 1).clamp(1, 3),
    );
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class IrCloudEntry {
  final String id;
  final String brand;
  final IrDeviceCategory category;
  final String deviceTypeLabel;
  final String path;
  final String source; // 'irdb' | 'flipper'
  final String title;

  const IrCloudEntry({
    required this.id,
    required this.brand,
    required this.category,
    required this.deviceTypeLabel,
    required this.path,
    required this.source,
    required this.title,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand,
        'category': category.key,
        'deviceTypeLabel': deviceTypeLabel,
        'path': path,
        'source': source,
        'title': title,
      };

  factory IrCloudEntry.fromJson(Map<String, dynamic> json) {
    return IrCloudEntry(
      id: json['id']?.toString() ?? '',
      brand: json['brand']?.toString() ?? '',
      category: IrDeviceCategoryX.fromKey(json['category']?.toString()),
      deviceTypeLabel: json['deviceTypeLabel']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
      source: json['source']?.toString() ?? 'irdb',
      title: json['title']?.toString() ?? '',
    );
  }
}

int _toInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}
