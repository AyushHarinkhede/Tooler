import 'package:flutter/material.dart';

import '../theme/stationery_theme.dart';

/// Top-level vault categories matching Android native `ToolerSecureVaultEngine`.
enum VaultCategory {
  all,
  photos,
  videos,
  audio,
  documents,
  apps;

  String get key {
    switch (this) {
      case VaultCategory.all:
        return 'all';
      case VaultCategory.photos:
        return 'photos';
      case VaultCategory.videos:
        return 'videos';
      case VaultCategory.audio:
        return 'audio';
      case VaultCategory.documents:
        return 'documents';
      case VaultCategory.apps:
        return 'apps';
    }
  }

  String get shortLabel {
    switch (this) {
      case VaultCategory.all:
        return 'All';
      case VaultCategory.photos:
        return 'Photos';
      case VaultCategory.videos:
        return 'Videos';
      case VaultCategory.audio:
        return 'Audio';
      case VaultCategory.documents:
        return 'Docs';
      case VaultCategory.apps:
        return 'Apps';
    }
  }

  String get label {
    switch (this) {
      case VaultCategory.all:
        return 'All Files';
      case VaultCategory.photos:
        return 'Photos';
      case VaultCategory.videos:
        return 'Videos';
      case VaultCategory.audio:
        return 'Audio';
      case VaultCategory.documents:
        return 'Documents';
      case VaultCategory.apps:
        return 'Apps & APKs';
    }
  }

  String get emptyTitle {
    switch (this) {
      case VaultCategory.all:
        return 'Your Encrypted Vault is Empty';
      case VaultCategory.photos:
        return 'No Private Photos Locked Yet';
      case VaultCategory.videos:
        return 'No Private Videos Locked Yet';
      case VaultCategory.audio:
        return 'No Encrypted Audio Locked Yet';
      case VaultCategory.documents:
        return 'No Private Documents Yet';
      case VaultCategory.apps:
        return 'No Vaulted Apps or APKs Yet';
    }
  }

  String get emptySubtitle {
    switch (this) {
      case VaultCategory.all:
        return 'Tap + Add to Vault below to lock Photos, Videos, Audio, Documents or Apps with AES-256-GCM hardware encryption.';
      case VaultCategory.photos:
        return 'Hide sensitive images inside AES-256 chunks with optional gallery removal.';
      case VaultCategory.videos:
        return 'Stream private videos directly inside Secure Folder without touching disk.';
      case VaultCategory.audio:
        return 'Keep voice memos, recordings and audio tracks sealed in encrypted chunks.';
      case VaultCategory.documents:
        return 'Store confidential PDFs, IDs, spreadsheets or create encrypted secret notes.';
      case VaultCategory.apps:
        return 'Backup installed APK packages in vault storage or hide public app copies.';
    }
  }

  Color accentColor(StationeryTheme theme) {
    switch (this) {
      case VaultCategory.all:
        return theme.primary;
      case VaultCategory.photos:
        return const Color(0xFF0EA5E9);
      case VaultCategory.videos:
        return const Color(0xFFF43F5E);
      case VaultCategory.audio:
        return const Color(0xFF8B5CF6);
      case VaultCategory.documents:
        return const Color(0xFFF59E0B);
      case VaultCategory.apps:
        return const Color(0xFF10B981);
    }
  }

  static VaultCategory fromKey(String? key) {
    switch ((key ?? '').toLowerCase()) {
      case 'photos':
        return VaultCategory.photos;
      case 'videos':
        return VaultCategory.videos;
      case 'audio':
        return VaultCategory.audio;
      case 'documents':
        return VaultCategory.documents;
      case 'apps':
        return VaultCategory.apps;
      default:
        return VaultCategory.all;
    }
  }
}

/// Visual lock states driven by [SecureVaultCoreArt].
enum VaultArtState {
  setup,
  locked,
  unlocking,
  unlocked,
  error,
}

class VaultIntruderEvent {
  final int timestampMs;
  final String method;
  final int attemptNumber;

  const VaultIntruderEvent({
    required this.timestampMs,
    required this.method,
    required this.attemptNumber,
  });

  factory VaultIntruderEvent.fromMap(Map<dynamic, dynamic> map) {
    return VaultIntruderEvent(
      timestampMs: (map['timestampMs'] as num?)?.toInt() ?? 0,
      method: map['method']?.toString() ?? 'PIN',
      attemptNumber: (map['attemptNumber'] as num?)?.toInt() ?? 1,
    );
  }

  String get formattedTimestamp {
    if (timestampMs <= 0) return 'Unknown time';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }
}

class VaultStatus {
  final bool isSetup;
  final bool isUnlocked;
  final int pinLength;
  final bool scrambleEnabled;
  final bool scrambleEveryTap;
  final bool biometricEnabled;
  final bool autoPromptBiometric;
  final int autoLockSeconds;
  final bool windowSecureEnabled;
  final bool shakeToLockEnabled;
  final int failedAttempts;
  final int lockoutRemainingSec;
  final int intruderCount;
  final List<VaultIntruderEvent> intruderEvents;
  final bool biometricAvailable;
  final bool biometricEnrolled;
  final String biometricLabel;

  const VaultStatus({
    this.isSetup = false,
    this.isUnlocked = false,
    this.pinLength = 4,
    this.scrambleEnabled = true,
    this.scrambleEveryTap = false,
    this.biometricEnabled = false,
    this.autoPromptBiometric = true,
    this.autoLockSeconds = 0,
    this.windowSecureEnabled = true,
    this.shakeToLockEnabled = false,
    this.failedAttempts = 0,
    this.lockoutRemainingSec = 0,
    this.intruderCount = 0,
    this.intruderEvents = const [],
    this.biometricAvailable = false,
    this.biometricEnrolled = false,
    this.biometricLabel = 'Fingerprint',
  });

  factory VaultStatus.fromMap(Map<dynamic, dynamic> map) {
    final rawEvents = map['intruderEvents'];
    final events = <VaultIntruderEvent>[];
    if (rawEvents is List) {
      for (final e in rawEvents) {
        if (e is Map) {
          events.add(VaultIntruderEvent.fromMap(e));
        }
      }
    }
    return VaultStatus(
      isSetup: map['isSetup'] == true,
      isUnlocked: map['isUnlocked'] == true,
      pinLength: ((map['pinLength'] as num?)?.toInt() ?? 4).clamp(4, 8),
      scrambleEnabled: map['scrambleEnabled'] ?? true,
      scrambleEveryTap: map['scrambleEveryTap'] == true,
      biometricEnabled: map['biometricEnabled'] == true,
      autoPromptBiometric: map['autoPromptBiometric'] ?? true,
      autoLockSeconds: (map['autoLockSeconds'] as num?)?.toInt() ?? 0,
      windowSecureEnabled: map['windowSecureEnabled'] ?? true,
      shakeToLockEnabled: map['shakeToLockEnabled'] == true,
      failedAttempts: (map['failedAttempts'] as num?)?.toInt() ?? 0,
      lockoutRemainingSec: (map['lockoutRemainingSec'] as num?)?.toInt() ?? 0,
      intruderCount: (map['intruderCount'] as num?)?.toInt() ?? events.length,
      intruderEvents: events,
      biometricAvailable: map['biometricAvailable'] == true,
      biometricEnrolled: map['biometricEnrolled'] == true,
      biometricLabel: map['biometricLabel']?.toString() ?? 'Fingerprint',
    );
  }
}

class VaultItem {
  final String id;
  final String displayName;
  final VaultCategory category;
  final String mimeType;
  final String extension;
  final int sizeBytes;
  final int durationMs;
  final int width;
  final int height;
  final int rotation;
  final String packageName;
  final String appVersion;
  final bool isInstalledOnDevice;
  final bool hasThumbnail;
  final bool isStarred;
  final int createdAtMs;
  final String notePreview;

  const VaultItem({
    required this.id,
    required this.displayName,
    required this.category,
    this.mimeType = 'application/octet-stream',
    this.extension = '',
    this.sizeBytes = 0,
    this.durationMs = 0,
    this.width = 0,
    this.height = 0,
    this.rotation = 0,
    this.packageName = '',
    this.appVersion = '',
    this.isInstalledOnDevice = false,
    this.hasThumbnail = false,
    this.isStarred = false,
    this.createdAtMs = 0,
    this.notePreview = '',
  });

  factory VaultItem.fromMap(Map<dynamic, dynamic> map) {
    return VaultItem(
      id: map['id']?.toString() ?? '',
      displayName: map['displayName']?.toString() ?? 'Untitled',
      category: VaultCategory.fromKey(map['category']?.toString()),
      mimeType: map['mimeType']?.toString() ?? 'application/octet-stream',
      extension: map['extension']?.toString() ?? '',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      rotation: (map['rotation'] as num?)?.toInt() ?? 0,
      packageName: map['packageName']?.toString() ?? '',
      appVersion: map['appVersion']?.toString() ?? '',
      isInstalledOnDevice: map['isInstalledOnDevice'] == true,
      hasThumbnail: map['hasThumbnail'] == true,
      isStarred: map['isStarred'] == true,
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      notePreview: map['notePreview']?.toString() ?? '',
    );
  }

  VaultItem copyWith({
    String? displayName,
    bool? isStarred,
    bool? isInstalledOnDevice,
  }) {
    return VaultItem(
      id: id,
      displayName: displayName ?? this.displayName,
      category: category,
      mimeType: mimeType,
      extension: extension,
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      width: width,
      height: height,
      rotation: rotation,
      packageName: packageName,
      appVersion: appVersion,
      isInstalledOnDevice: isInstalledOnDevice ?? this.isInstalledOnDevice,
      hasThumbnail: hasThumbnail,
      isStarred: isStarred ?? this.isStarred,
      createdAtMs: createdAtMs,
      notePreview: notePreview,
    );
  }

  bool get isPdf =>
      extension.toLowerCase() == 'pdf' ||
      mimeType.toLowerCase().contains('pdf');

  bool get isTextLike =>
      mimeType.toLowerCase().startsWith('text/') ||
      const {
        'txt',
        'md',
        'json',
        'csv',
        'log',
        'xml',
        'yaml',
        'yml',
        'ini',
        'conf',
      }.contains(extension.toLowerCase());

  String get formattedSize => formatBytes(sizeBytes);

  String get formattedDuration {
    if (durationMs <= 0) return '00:00';
    final totalSec = (durationMs / 1000).floor();
    final hours = totalSec ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    String p(int v) => v.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:${p(mins)}:${p(secs)}';
    return '${p(mins)}:${p(secs)}';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class VaultImportProgress {
  final int current;
  final int total;
  final String name;
  final double progress;

  const VaultImportProgress({
    required this.current,
    required this.total,
    required this.name,
    required this.progress,
  });
}

class VaultInstalledApp {
  final String packageName;
  final String appName;
  final String versionName;
  final int sizeBytes;
  final List<int>? iconBytes;

  const VaultInstalledApp({
    required this.packageName,
    required this.appName,
    required this.versionName,
    required this.sizeBytes,
    this.iconBytes,
  });

  factory VaultInstalledApp.fromMap(Map<dynamic, dynamic> map) {
    final rawIcon = map['iconBytes'];
    return VaultInstalledApp(
      packageName: map['packageName']?.toString() ?? '',
      appName: map['appName']?.toString() ?? '',
      versionName: map['versionName']?.toString() ?? '1.0',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      iconBytes: rawIcon is List<int> ? rawIcon : null,
    );
  }

  String get formattedSize => VaultItem.formatBytes(sizeBytes);
}

class VaultMediaState {
  final String itemId;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final int width;
  final int height;
  final int rotation;
  final bool completed;
  final String? error;

  const VaultMediaState({
    required this.itemId,
    required this.isPlaying,
    required this.positionMs,
    required this.durationMs,
    this.width = 0,
    this.height = 0,
    this.rotation = 0,
    this.completed = false,
    this.error,
  });
}
