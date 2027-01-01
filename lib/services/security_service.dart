import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snapshot returned by [StorageService.verifyAndResealAll].
class IntegrityAuditReport {
  final bool protectionEnabled;
  final int checkedStores;
  final int upgradedStores;
  final int resealedStores;
  final List<String> tamperedStores;
  final DateTime checkedAt;

  const IntegrityAuditReport({
    required this.protectionEnabled,
    required this.checkedStores,
    required this.upgradedStores,
    required this.resealedStores,
    required this.tamperedStores,
    required this.checkedAt,
  });

  bool get isHealthy => tamperedStores.isEmpty;
  String get algorithmLabel => 'HMAC-SHA256';
}

/// ---------------------------------------------------------------------------
/// TOOLER DATA PROTECTION & INTEGRITY SECURITY SERVICE
/// ---------------------------------------------------------------------------
/// Features:
/// 1. Real RFC 2104 HMAC-SHA256 per-store integrity authentication with a
///    per-install 256-bit cryptographically random key (`Random.secure()`).
/// 2. Domain-separated namespaces prevent cross-store ciphertext/data swaps.
/// 3. Constant-time digest comparison mitigates timing side channels.
/// 4. Transparent backward-compatible upgrade from legacy 64-bit FNV-1a tags.
/// 5. Tamper event telemetry & audit timestamps for Security & Data Shield.
/// 6. Sandboxed storage path validation & clipboard sanitization helpers.
/// ---------------------------------------------------------------------------
class SecurityService {
  static final SecurityService _instance = SecurityService._internal();
  factory SecurityService() => _instance;
  SecurityService._internal();

  static const String keyTamperProtection = 'tooler_tamper_protection_enabled';
  static const String keyIntegrityMasterKey = 'tooler_integrity_master_key_v2';
  static const String _hmacPrefix = 'hmac256:';
  static const String _legacySalt = 'Tooler_Ayush_SecureKey_2026';
  static const MethodChannel _securityChannel =
      MethodChannel('com.tooler.tooler/security_scan');

  bool tamperProtectionEnabled = true;
  Uint8List? _masterKey;
  final Set<String> _tamperedStores = <String>{};
  int _tamperEventsCount = 0;
  DateTime? lastIntegrityCheckAt;
  Map<String, dynamic>? lastShieldStatus;

  List<String> get tamperedStores => List.unmodifiable(_tamperedStores);
  int get tamperEventsCount => _tamperEventsCount;

  /// Loads persisted tamper-protection flag, per-install 256-bit HMAC key,
  /// and synchronizes the native Android privacy & screenshot shield.
  Future<void> ensureInitialized([SharedPreferences? prefsOverride]) async {
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    tamperProtectionEnabled = prefs.getBool(keyTamperProtection) ?? true;
    await syncAppShieldNative(tamperProtectionEnabled);

    final storedKeyB64 = prefs.getString(keyIntegrityMasterKey);
    if (storedKeyB64 != null && storedKeyB64.isNotEmpty) {
      try {
        final decoded = base64Decode(storedKeyB64);
        if (decoded.length == 32) {
          _masterKey = decoded;
          return;
        }
      } catch (_) {
        // Regenerate key below if corrupted.
      }
    }

    final generated = _generateRandomKey(32);
    _masterKey = generated;
    await prefs.setString(keyIntegrityMasterKey, base64Encode(generated));
  }

  /// Syncs cached state directly with [prefs] (handles external test resets).
  Future<Uint8List> _resolveKey(SharedPreferences prefs) async {
    final storedKeyB64 = prefs.getString(keyIntegrityMasterKey);
    if (storedKeyB64 != null && storedKeyB64.isNotEmpty) {
      try {
        final decoded = base64Decode(storedKeyB64);
        if (decoded.length == 32) {
          _masterKey = decoded;
          return decoded;
        }
      } catch (_) {}
    }
    final generated = _generateRandomKey(32);
    _masterKey = generated;
    await prefs.setString(keyIntegrityMasterKey, base64Encode(generated));
    return generated;
  }

  /// Ensures key & protection preference are hydrated from [prefs].
  Future<void> syncFromPrefs(SharedPreferences prefs) async {
    tamperProtectionEnabled = prefs.getBool(keyTamperProtection) ?? true;
    await _resolveKey(prefs);
  }

  /// Applies [enabled] to the native Android privacy & screenshot shield
  /// (`FLAG_SECURE`, Recents block, ContentCapture & Autofill exclusion,
  /// and live floating calculator window protection).
  Future<void> syncAppShieldNative(bool enabled) async {
    try {
      final res = await _securityChannel.invokeMethod<dynamic>(
        'setAppShieldEnabled',
        <String, dynamic>{'enabled': enabled},
      );
      if (res is Map) {
        lastShieldStatus = Map<String, dynamic>.from(
          res.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {
      // Safe fallback on non-Android or headless widget tests.
    }
  }

  /// Updates the in-memory flag and syncs the native shield immediately.
  Future<void> setAppShieldEnabled(bool enabled) async {
    tamperProtectionEnabled = enabled;
    await syncAppShieldNative(enabled);
  }

  /// Queries live native shield & runtime integrity telemetry from Android.
  Future<Map<String, dynamic>?> getAppShieldStatus() async {
    try {
      final res = await _securityChannel.invokeMethod<dynamic>('getAppShieldStatus');
      if (res is Map) {
        final mapped = Map<String, dynamic>.from(
          res.map((k, v) => MapEntry(k.toString(), v)),
        );
        lastShieldStatus = mapped;
        return mapped;
      }
    } catch (_) {}
    return null;
  }

  /// Copies explicit user-requested text while marking Android 13+ clipboard
  /// previews and keyboard suggestions as sensitive when [sensitive] is true.
  Future<void> copyProtectedText(
    String text, {
    String label = 'Tooler',
    bool sensitive = true,
  }) async {
    if (sensitive) {
      try {
        final ok = await _securityChannel.invokeMethod<bool>(
          'copySensitiveText',
          <String, dynamic>{'label': label, 'text': text},
        );
        if (ok == true) return;
      } catch (_) {}
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  static Uint8List _generateRandomKey(int length) {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => rng.nextInt(256)));
  }

  /// Clears in-memory tamper alerts (e.g., after clean restore or reset).
  void clearTamperAlerts([String? namespace]) {
    if (namespace == null) {
      _tamperedStores.clear();
      _tamperEventsCount = 0;
    } else {
      _tamperedStores.remove(namespace);
    }
  }

  void _recordTamper(String namespace) {
    _tamperedStores.add(namespace);
    _tamperEventsCount++;
  }

  /// Returns true when [storedChecksum] is absent or uses legacy FNV-1a format.
  bool needsChecksumUpgrade(String? storedChecksum) {
    return storedChecksum == null ||
        storedChecksum.isEmpty ||
        !storedChecksum.startsWith(_hmacPrefix);
  }

  /// Generates a domain-separated RFC 2104 HMAC-SHA256 integrity tag.
  String generateIntegrityChecksum(
    String content, {
    String namespace = 'default',
  }) {
    final key = _masterKey ?? Uint8List.fromList(utf8.encode(_legacySalt));
    final message = Uint8List.fromList(utf8.encode('$namespace|$content'));
    final mac = hmacSha256(key, message);
    return '$_hmacPrefix${_toHex(mac)}';
  }

  /// Legacy 64-bit FNV-1a tag retained solely for seamless migration of older data.
  String _legacyFnv1aChecksum(String content) {
    const int fnvPrime = 0x100000001b3;
    const int fnvOffsetBasis = 0xcbf29ce484222325;

    final bytes = utf8.encode(content + _legacySalt);
    int hash = fnvOffsetBasis;

    for (final b in bytes) {
      hash ^= b;
      hash = (hash * fnvPrime) & 0xFFFFFFFFFFFFFFFF;
    }

    final hexHash = hash.toRadixString(16).padLeft(16, '0');
    final secondary =
        (hash ^ 0x5A5A5A5A5A5A5A5A).toRadixString(16).padLeft(16, '0');
    return '$hexHash$secondary';
  }

  /// Verifies stored content authenticity using constant-time HMAC-SHA256 comparison.
  ///
  /// Null/empty checksums pass through so native Android widget providers that edit
  /// tasks or counters directly (and clear checksums) are seamlessly re-sealed on read.
  bool verifyIntegrity({
    required String content,
    required String? storedChecksum,
    String namespace = 'default',
  }) {
    if (!tamperProtectionEnabled ||
        storedChecksum == null ||
        storedChecksum.isEmpty) {
      return true;
    }

    if (storedChecksum.startsWith(_hmacPrefix)) {
      final expected = generateIntegrityChecksum(content, namespace: namespace);
      final ok = constantTimeEqualsStrings(expected, storedChecksum);
      if (!ok) {
        _recordTamper(namespace);
      }
      return ok;
    }

    // Legacy FNV-1a backward-compatibility check; caller upgrades tag on success.
    final legacyExpected = _legacyFnv1aChecksum(content);
    final ok = constantTimeEqualsStrings(legacyExpected, storedChecksum);
    if (!ok) {
      _recordTamper(namespace);
    }
    return ok;
  }

  /// Constant-time comparison for byte slices.
  static bool constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Constant-time comparison for ASCII/UTF-8 strings.
  static bool constantTimeEqualsStrings(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _toHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (final b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  /// Sanitizes sensitive in-memory string buffers.
  void sanitizeMemoryBuffer(StringBuffer buffer) {
    buffer.clear();
  }

  /// Verifies sandboxed directory safety against traversal, encoded bypasses,
  /// null-byte injection, and privileged system path prefixes.
  bool isSandboxedPath(String path) {
    final normalized = path.toLowerCase();
    if (path.isEmpty ||
        path.contains('\u0000') ||
        path.contains('..') ||
        path.contains('\\') ||
        normalized.contains('%2e') ||
        normalized.contains('%2f') ||
        normalized.contains('%5c') ||
        normalized.contains('/system/') ||
        normalized.contains('/root/') ||
        normalized.contains('/proc/') ||
        normalized.contains('/data/local/')) {
      return false;
    }
    return true;
  }

  /// Clears clipboard if containing sensitive tool output.
  Future<void> clearSensitiveClipboard() async {
    try {
      await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {}
  }

  /// Resets in-memory state (used by unit tests).
  void resetForTest() {
    tamperProtectionEnabled = true;
    _masterKey = null;
    _tamperedStores.clear();
    _tamperEventsCount = 0;
    lastIntegrityCheckAt = null;
    lastShieldStatus = null;
  }

  // -------------------------------------------------------------------------
  // FIPS 180-4 SHA-256
  // -------------------------------------------------------------------------
  static const List<int> _sha256K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr32(int x, int n) =>
      ((x & 0xFFFFFFFF) >> n) | ((x << (32 - n)) & 0xFFFFFFFF);

  static Uint8List sha256(Uint8List input) {
    final bitLen = input.length * 8;
    final padLen = ((56 - (input.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(input.length + 1 + padLen + 8);
    padded.setAll(0, input);
    padded[input.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padded.length - 8, (bitLen ~/ 0x100000000) & 0xFFFFFFFF, Endian.big);
    bd.setUint32(padded.length - 4, bitLen & 0xFFFFFFFF, Endian.big);

    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < padded.length; offset += 64) {
      for (int i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4, Endian.big);
      }
      for (int i = 16; i < 64; i++) {
        final s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (int i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    outBd.setUint32(0, h0, Endian.big);
    outBd.setUint32(4, h1, Endian.big);
    outBd.setUint32(8, h2, Endian.big);
    outBd.setUint32(12, h3, Endian.big);
    outBd.setUint32(16, h4, Endian.big);
    outBd.setUint32(20, h5, Endian.big);
    outBd.setUint32(24, h6, Endian.big);
    outBd.setUint32(28, h7, Endian.big);
    return out;
  }

  // -------------------------------------------------------------------------
  // RFC 2104 HMAC-SHA256
  // -------------------------------------------------------------------------
  static Uint8List hmacSha256(Uint8List key, Uint8List message) {
    final k = Uint8List(64);
    if (key.length > 64) {
      k.setAll(0, sha256(key));
    } else {
      k.setAll(0, key);
    }
    final inner = Uint8List(64 + message.length);
    final outer = Uint8List(64 + 32);
    for (int i = 0; i < 64; i++) {
      inner[i] = k[i] ^ 0x36;
      outer[i] = k[i] ^ 0x5c;
    }
    inner.setAll(64, message);
    outer.setAll(64, sha256(inner));
    return sha256(outer);
  }
}
