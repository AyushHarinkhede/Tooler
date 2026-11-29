enum CloneCallUiStyle {
  google,
  apple,
  samsung,
  tooler,
}

extension CloneCallUiStyleX on CloneCallUiStyle {
  String get key {
    switch (this) {
      case CloneCallUiStyle.google:
        return 'google';
      case CloneCallUiStyle.apple:
        return 'apple';
      case CloneCallUiStyle.samsung:
        return 'samsung';
      case CloneCallUiStyle.tooler:
        return 'tooler';
    }
  }

  String get displayName {
    switch (this) {
      case CloneCallUiStyle.google:
        return 'Google Dialer';
      case CloneCallUiStyle.apple:
        return 'Apple iOS';
      case CloneCallUiStyle.samsung:
        return 'Samsung One UI';
      case CloneCallUiStyle.tooler:
        return 'Tooler App UI';
    }
  }

  String get shortLabel {
    switch (this) {
      case CloneCallUiStyle.google:
        return 'Google';
      case CloneCallUiStyle.apple:
        return 'Apple';
      case CloneCallUiStyle.samsung:
        return 'Samsung';
      case CloneCallUiStyle.tooler:
        return 'Tooler';
    }
  }

  String get subtitle {
    switch (this) {
      case CloneCallUiStyle.google:
        return 'Material 3 Pill Call UI';
      case CloneCallUiStyle.apple:
        return 'iPhone Slide to Answer';
      case CloneCallUiStyle.samsung:
        return 'One UI Dual Drag Rings';
      case CloneCallUiStyle.tooler:
        return 'Stationery Notebook Style';
    }
  }

  static CloneCallUiStyle fromKey(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'apple':
        return CloneCallUiStyle.apple;
      case 'samsung':
        return CloneCallUiStyle.samsung;
      case 'tooler':
        return CloneCallUiStyle.tooler;
      default:
        return CloneCallUiStyle.google;
    }
  }
}

enum CloneCallDeliveryMode {
  smart,
  alwaysFullscreen,
  alwaysPopup,
}

extension CloneCallDeliveryModeX on CloneCallDeliveryMode {
  String get key {
    switch (this) {
      case CloneCallDeliveryMode.smart:
        return 'smart';
      case CloneCallDeliveryMode.alwaysFullscreen:
        return 'always_fullscreen';
      case CloneCallDeliveryMode.alwaysPopup:
        return 'always_popup';
    }
  }

  String get label {
    switch (this) {
      case CloneCallDeliveryMode.smart:
        return 'Smart Auto';
      case CloneCallDeliveryMode.alwaysFullscreen:
        return 'Always Full';
      case CloneCallDeliveryMode.alwaysPopup:
        return 'Popup Only';
    }
  }

  String get description {
    switch (this) {
      case CloneCallDeliveryMode.smart:
        return 'Lock/Home Screen: Full Screen · App Open: Popup (tap opens Full Screen)';
      case CloneCallDeliveryMode.alwaysFullscreen:
        return 'Full Screen automatically even over open apps (requires Display over apps)';
      case CloneCallDeliveryMode.alwaysPopup:
        return 'Heads-up incoming call banner; tapping notification opens Full Screen';
    }
  }

  static CloneCallDeliveryMode fromKey(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'always_fullscreen':
        return CloneCallDeliveryMode.alwaysFullscreen;
      case 'always_popup':
        return CloneCallDeliveryMode.alwaysPopup;
      default:
        return CloneCallDeliveryMode.smart;
    }
  }
}

enum CloneMessageDeliveryMode {
  smart,
  popupTapFullscreen,
  notificationOnly,
}

extension CloneMessageDeliveryModeX on CloneMessageDeliveryMode {
  String get key {
    switch (this) {
      case CloneMessageDeliveryMode.smart:
        return 'smart';
      case CloneMessageDeliveryMode.popupTapFullscreen:
        return 'popup_tap_fullscreen';
      case CloneMessageDeliveryMode.notificationOnly:
        return 'notification_only';
    }
  }

  String get label {
    switch (this) {
      case CloneMessageDeliveryMode.smart:
        return 'Smart Auto';
      case CloneMessageDeliveryMode.popupTapFullscreen:
        return 'Popup -> Full';
      case CloneMessageDeliveryMode.notificationOnly:
        return 'Notif Only';
    }
  }

  String get description {
    switch (this) {
      case CloneMessageDeliveryMode.smart:
        return 'Lock/Home Screen: Full Screen + Notif · App Open: Popup (tap opens Full Screen)';
      case CloneMessageDeliveryMode.popupTapFullscreen:
        return 'Always arrives as notification popup; tapping opens Full Screen message UI';
      case CloneMessageDeliveryMode.notificationOnly:
        return 'Notification only with Mark as read & inline Reply; tapping never opens screen';
    }
  }

  static CloneMessageDeliveryMode fromKey(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'popup_tap_fullscreen':
        return CloneMessageDeliveryMode.popupTapFullscreen;
      case 'notification_only':
        return CloneMessageDeliveryMode.notificationOnly;
      default:
        return CloneMessageDeliveryMode.smart;
    }
  }
}

enum CloneThemePreference { auto, light, dark }

extension CloneThemePreferenceX on CloneThemePreference {
  String get key {
    switch (this) {
      case CloneThemePreference.auto:
        return 'auto';
      case CloneThemePreference.light:
        return 'light';
      case CloneThemePreference.dark:
        return 'dark';
    }
  }

  String get label {
    switch (this) {
      case CloneThemePreference.auto:
        return 'Auto';
      case CloneThemePreference.light:
        return 'Light';
      case CloneThemePreference.dark:
        return 'Dark';
    }
  }

  static CloneThemePreference fromKey(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'light':
        return CloneThemePreference.light;
      case 'dark':
        return CloneThemePreference.dark;
      default:
        return CloneThemePreference.auto;
    }
  }
}

String normalizeCloneThemeMode(String? raw) {
  return CloneThemePreferenceX.fromKey(raw).key;
}

class CloneProfile {
  final String id;
  final String name;
  final String phoneNumber;
  final String subtitle;
  final String dpPath;
  final String bgPath;
  final CloneCallUiStyle preferredUi;
  final String themeMode;
  final String ringtoneKey;
  final String ringtoneTitle;
  final String customRingtonePath;
  final String accentHex;
  final int createdAtMs;

  const CloneProfile({
    required this.id,
    required this.name,
    required this.phoneNumber,
    this.subtitle = 'Mobile',
    this.dpPath = '',
    this.bgPath = '',
    this.preferredUi = CloneCallUiStyle.google,
    this.themeMode = 'auto',
    this.ringtoneKey = 'system_ringtone',
    this.ringtoneTitle = 'Phone Ringtone',
    this.customRingtonePath = '',
    this.accentHex = '#6366F1',
    required this.createdAtMs,
  });

  CloneProfile copyWith({
    String? id,
    String? name,
    String? phoneNumber,
    String? subtitle,
    String? dpPath,
    String? bgPath,
    CloneCallUiStyle? preferredUi,
    String? themeMode,
    String? ringtoneKey,
    String? ringtoneTitle,
    String? customRingtonePath,
    String? accentHex,
    int? createdAtMs,
  }) {
    return CloneProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      subtitle: subtitle ?? this.subtitle,
      dpPath: dpPath ?? this.dpPath,
      bgPath: bgPath ?? this.bgPath,
      preferredUi: preferredUi ?? this.preferredUi,
      themeMode: normalizeCloneThemeMode(themeMode ?? this.themeMode),
      ringtoneKey: ringtoneKey ?? this.ringtoneKey,
      ringtoneTitle: ringtoneTitle ?? this.ringtoneTitle,
      customRingtonePath: customRingtonePath ?? this.customRingtonePath,
      accentHex: accentHex ?? this.accentHex,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phoneNumber': phoneNumber,
        'subtitle': subtitle,
        'dpPath': dpPath,
        'bgPath': bgPath,
        'preferredUi': preferredUi.key,
        'themeMode': normalizeCloneThemeMode(themeMode),
        'ringtoneKey': ringtoneKey,
        'ringtoneTitle': ringtoneTitle,
        'customRingtonePath': customRingtonePath,
        'accentHex': accentHex,
        'createdAtMs': createdAtMs,
      };

  factory CloneProfile.fromJson(Map<String, dynamic> json) {
    return CloneProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unknown',
      phoneNumber: json['phoneNumber']?.toString() ?? '+91 98765 43210',
      subtitle: json['subtitle']?.toString() ?? 'Mobile',
      dpPath: json['dpPath']?.toString() ?? '',
      bgPath: json['bgPath']?.toString() ?? '',
      preferredUi: CloneCallUiStyleX.fromKey(json['preferredUi']?.toString()),
      themeMode: normalizeCloneThemeMode(json['themeMode']?.toString()),
      ringtoneKey: json['ringtoneKey']?.toString() ?? 'system_ringtone',
      ringtoneTitle: json['ringtoneTitle']?.toString() ?? 'Phone Ringtone',
      customRingtonePath: json['customRingtonePath']?.toString() ?? '',
      accentHex: json['accentHex']?.toString() ?? '#6366F1',
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class CloneScheduledCall {
  final String id;
  final String profileId;
  final String callerName;
  final String callerNumber;
  final String callerSubtitle;
  final String dpPath;
  final String bgPath;
  final CloneCallUiStyle uiStyle;
  final CloneCallDeliveryMode deliveryMode;
  final String themeMode;
  final String ringtoneKey;
  final String ringtoneTitle;
  final String customRingtonePath;
  final bool sound;
  final bool vibrate;
  final String accentHex;
  final int scheduledAtMs;
  final String status; // pending | triggered | answered | declined | ended | missed | cancelled
  final String extraNote;

  const CloneScheduledCall({
    required this.id,
    required this.profileId,
    required this.callerName,
    required this.callerNumber,
    this.callerSubtitle = 'Mobile',
    this.dpPath = '',
    this.bgPath = '',
    this.uiStyle = CloneCallUiStyle.google,
    this.deliveryMode = CloneCallDeliveryMode.smart,
    this.themeMode = 'auto',
    this.ringtoneKey = 'system_ringtone',
    this.ringtoneTitle = 'Phone Ringtone',
    this.customRingtonePath = '',
    this.sound = true,
    this.vibrate = true,
    this.accentHex = '#6366F1',
    required this.scheduledAtMs,
    this.status = 'pending',
    this.extraNote = '',
  });

  bool get isPending => status == 'pending';

  CloneScheduledCall copyWith({
    String? id,
    String? profileId,
    String? callerName,
    String? callerNumber,
    String? callerSubtitle,
    String? dpPath,
    String? bgPath,
    CloneCallUiStyle? uiStyle,
    CloneCallDeliveryMode? deliveryMode,
    String? themeMode,
    String? ringtoneKey,
    String? ringtoneTitle,
    String? customRingtonePath,
    bool? sound,
    bool? vibrate,
    String? accentHex,
    int? scheduledAtMs,
    String? status,
    String? extraNote,
  }) {
    return CloneScheduledCall(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      callerName: callerName ?? this.callerName,
      callerNumber: callerNumber ?? this.callerNumber,
      callerSubtitle: callerSubtitle ?? this.callerSubtitle,
      dpPath: dpPath ?? this.dpPath,
      bgPath: bgPath ?? this.bgPath,
      uiStyle: uiStyle ?? this.uiStyle,
      deliveryMode: deliveryMode ?? this.deliveryMode,
      themeMode: normalizeCloneThemeMode(themeMode ?? this.themeMode),
      ringtoneKey: ringtoneKey ?? this.ringtoneKey,
      ringtoneTitle: ringtoneTitle ?? this.ringtoneTitle,
      customRingtonePath: customRingtonePath ?? this.customRingtonePath,
      sound: sound ?? this.sound,
      vibrate: vibrate ?? this.vibrate,
      accentHex: accentHex ?? this.accentHex,
      scheduledAtMs: scheduledAtMs ?? this.scheduledAtMs,
      status: status ?? this.status,
      extraNote: extraNote ?? this.extraNote,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'callerName': callerName,
        'callerNumber': callerNumber,
        'callerSubtitle': callerSubtitle,
        'dpPath': dpPath,
        'bgPath': bgPath,
        'uiStyle': uiStyle.key,
        'deliveryMode': deliveryMode.key,
        'themeMode': normalizeCloneThemeMode(themeMode),
        'ringtoneKey': ringtoneKey,
        'ringtoneTitle': ringtoneTitle,
        'customRingtonePath': customRingtonePath,
        'sound': sound,
        'vibrate': vibrate,
        'accentHex': accentHex,
        'scheduledAtMs': scheduledAtMs,
        'status': status,
        'extraNote': extraNote,
      };

  factory CloneScheduledCall.fromJson(Map<String, dynamic> json) {
    return CloneScheduledCall(
      id: json['id']?.toString() ?? '',
      profileId: json['profileId']?.toString() ?? '',
      callerName: json['callerName']?.toString() ?? 'Unknown',
      callerNumber: json['callerNumber']?.toString() ?? '+91 98765 43210',
      callerSubtitle: json['callerSubtitle']?.toString() ?? 'Mobile',
      dpPath: json['dpPath']?.toString() ?? '',
      bgPath: json['bgPath']?.toString() ?? '',
      uiStyle: CloneCallUiStyleX.fromKey(json['uiStyle']?.toString()),
      deliveryMode: CloneCallDeliveryModeX.fromKey(json['deliveryMode']?.toString()),
      themeMode: normalizeCloneThemeMode(json['themeMode']?.toString()),
      ringtoneKey: json['ringtoneKey']?.toString() ?? 'system_ringtone',
      ringtoneTitle: json['ringtoneTitle']?.toString() ?? 'Phone Ringtone',
      customRingtonePath: json['customRingtonePath']?.toString() ?? '',
      sound: json['sound'] as bool? ?? true,
      vibrate: json['vibrate'] as bool? ?? true,
      accentHex: json['accentHex']?.toString() ?? '#6366F1',
      scheduledAtMs: (json['scheduledAtMs'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? 'pending',
      extraNote: json['extraNote']?.toString() ?? '',
    );
  }
}

class CloneScheduledMessage {
  final String id;
  final String profileId;
  final String senderName;
  final String senderNumber;
  final String dpPath;
  final String messageBody;
  final String appLabel;
  final CloneCallUiStyle uiStyle;
  final CloneMessageDeliveryMode deliveryMode;
  final String themeMode;
  final bool sound;
  final bool vibrate;
  final String accentHex;
  final int scheduledAtMs;
  final String status; // pending | delivered | read | replied | cancelled
  final String replyText;

  const CloneScheduledMessage({
    required this.id,
    required this.profileId,
    required this.senderName,
    required this.senderNumber,
    this.dpPath = '',
    required this.messageBody,
    this.appLabel = 'Messages',
    this.uiStyle = CloneCallUiStyle.google,
    this.deliveryMode = CloneMessageDeliveryMode.smart,
    this.themeMode = 'auto',
    this.sound = true,
    this.vibrate = true,
    this.accentHex = '#3B82F6',
    required this.scheduledAtMs,
    this.status = 'pending',
    this.replyText = '',
  });

  bool get isPending => status == 'pending';

  CloneScheduledMessage copyWith({
    String? id,
    String? profileId,
    String? senderName,
    String? senderNumber,
    String? dpPath,
    String? messageBody,
    String? appLabel,
    CloneCallUiStyle? uiStyle,
    CloneMessageDeliveryMode? deliveryMode,
    String? themeMode,
    bool? sound,
    bool? vibrate,
    String? accentHex,
    int? scheduledAtMs,
    String? status,
    String? replyText,
  }) {
    return CloneScheduledMessage(
      id: id ?? this.id,
      profileId: profileId ?? this.profileId,
      senderName: senderName ?? this.senderName,
      senderNumber: senderNumber ?? this.senderNumber,
      dpPath: dpPath ?? this.dpPath,
      messageBody: messageBody ?? this.messageBody,
      appLabel: appLabel ?? this.appLabel,
      uiStyle: uiStyle ?? this.uiStyle,
      deliveryMode: deliveryMode ?? this.deliveryMode,
      themeMode: normalizeCloneThemeMode(themeMode ?? this.themeMode),
      sound: sound ?? this.sound,
      vibrate: vibrate ?? this.vibrate,
      accentHex: accentHex ?? this.accentHex,
      scheduledAtMs: scheduledAtMs ?? this.scheduledAtMs,
      status: status ?? this.status,
      replyText: replyText ?? this.replyText,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'senderName': senderName,
        'senderNumber': senderNumber,
        'dpPath': dpPath,
        'messageBody': messageBody,
        'appLabel': appLabel,
        'uiStyle': uiStyle.key,
        'deliveryMode': deliveryMode.key,
        'themeMode': normalizeCloneThemeMode(themeMode),
        'sound': sound,
        'vibrate': vibrate,
        'accentHex': accentHex,
        'scheduledAtMs': scheduledAtMs,
        'status': status,
        'replyText': replyText,
      };

  factory CloneScheduledMessage.fromJson(Map<String, dynamic> json) {
    return CloneScheduledMessage(
      id: json['id']?.toString() ?? '',
      profileId: json['profileId']?.toString() ?? '',
      senderName: json['senderName']?.toString() ?? 'Unknown',
      senderNumber: json['senderNumber']?.toString() ?? '+91 98765 43210',
      dpPath: json['dpPath']?.toString() ?? '',
      messageBody: json['messageBody']?.toString() ?? '',
      appLabel: json['appLabel']?.toString() ?? 'Messages',
      uiStyle: CloneCallUiStyleX.fromKey(json['uiStyle']?.toString()),
      deliveryMode: CloneMessageDeliveryModeX.fromKey(json['deliveryMode']?.toString()),
      themeMode: normalizeCloneThemeMode(json['themeMode']?.toString()),
      sound: json['sound'] as bool? ?? true,
      vibrate: json['vibrate'] as bool? ?? true,
      accentHex: json['accentHex']?.toString() ?? '#3B82F6',
      scheduledAtMs: (json['scheduledAtMs'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? 'pending',
      replyText: json['replyText']?.toString() ?? '',
    );
  }
}
