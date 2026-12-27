import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/models/calc_history_model.dart';
import 'package:tooler/models/calendar_event_model.dart';
import 'package:tooler/models/counter_model.dart';
import 'package:tooler/models/task_model.dart';
import 'package:tooler/services/backup_service.dart';
import 'package:tooler/services/security_service.dart';
import 'package:tooler/services/storage_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Cryptographic primitives (official test vectors)', () {
    test('FIPS 180-4 SHA-256("abc")', () {
      final digest = BackupService.sha256(Uint8List.fromList(utf8.encode('abc')));
      expect(
        _hex(digest),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('RFC 4231 HMAC-SHA256 Test Case 2', () {
      final key = Uint8List.fromList(utf8.encode('Jefe'));
      final data = Uint8List.fromList(utf8.encode('what do ya want for nothing?'));
      final mac = BackupService.hmacSha256(key, data);
      expect(
        _hex(mac),
        '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
      );
    });

    test('RFC 8439 section 2.3.2 ChaCha20 block function', () {
      final key = Uint8List.fromList(List.generate(32, (i) => i));
      final nonce = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x09,
        0x00, 0x00, 0x00, 0x4a,
        0x00, 0x00, 0x00, 0x00,
      ]);
      final block = BackupService.chacha20Block(key, 1, nonce);
      expect(
        _hex(Uint8List.sublistView(block, 0, 16)),
        '10f1e7e4d13b5915500fdd1fa32071c4',
      );
      expect(
        _hex(Uint8List.sublistView(block, 48, 64)),
        'b5129cd1de164eb9cbd083e8a2503c4e',
      );
    });
  });

  group('BackupService encrypt/decrypt & StorageService round-trip', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('rejects wrong passphrase and tampered ciphertext', () {
      final plain = Uint8List.fromList(utf8.encode('{"secret":"tooler"}'));
      final env = BackupService.encryptBytes(
        plain,
        'correct-horse',
        iterations: 100,
      );

      expect(
        String.fromCharCodes(BackupService.decryptBytes(env, 'correct-horse')),
        '{"secret":"tooler"}',
      );
      expect(
        () => BackupService.decryptBytes(env, 'wrong-horse'),
        throwsA(isA<BackupException>()),
      );

      final map = Map<String, dynamic>.from(jsonDecode(env) as Map);
      final ct = base64Decode(map['ciphertext'] as String);
      ct[0] ^= 0x01;
      map['ciphertext'] = base64Encode(ct);
      expect(
        () => BackupService.decryptBytes(jsonEncode(map), 'correct-horse'),
        throwsA(isA<BackupException>()),
      );
    });

    test('round-trips records and layout preferences cleanly', () async {
      final storage = StorageService();
      final backup = BackupService(storage: storage);

      await storage.saveTasks([
        TaskItem(id: 101, text: 'Pack notes', completed: false),
      ]);
      await storage.saveCounters([
        CounterItem(id: 201, name: 'Coffee', value: 4),
      ]);
      await storage.saveCalendarEvents([
        CalendarEventModel(
          id: 'ev1',
          title: 'Demo day',
          note: 'Bring slides',
          date: DateTime(2026, 12, 24),
        ),
      ]);
      await storage.saveCalcHistory([
        CalcHistoryItem(expression: '2+2', result: '4'),
      ]);
      await storage.saveTheme(true, ToolerAccent.sky, useMaterialYou: false);
      await storage.saveSoundEnabled(false);
      await storage.saveHapticsEnabled(true);
      await storage.saveToolOrder(['weather', 'calc', 'calendar']);
      await storage.saveHiddenToolIds(['radio']);
      await storage.savePinnedToolIds(['weather']);

      final created = await backup.createEncryptedBackup(
        'my-pass-123',
        iterations: 100,
      );
      expect(created.summary.totalItems, 4);

      // Wipe preferences completely
      SharedPreferences.setMockInitialValues({});
      expect(await storage.loadTasks(), isEmpty);
      expect(await storage.loadCounters(), isEmpty);

      final restored = await backup.restoreEncryptedBackup(
        created.payload,
        'my-pass-123',
      );
      expect(restored.taskCount, 1);
      expect(restored.counterCount, 1);
      expect(restored.calendarEventCount, 1);
      expect(restored.calcHistoryCount, 1);

      expect((await storage.loadTasks()).single.text, 'Pack notes');
      expect((await storage.loadCounters()).single.value, 4);
      expect((await storage.loadCalendarEvents()).single.title, 'Demo day');
      expect((await storage.loadCalcHistory()).single.result, '4');
      final restoredTheme = await storage.loadTheme();
      expect(restoredTheme.isDark, isTrue);
      expect(restoredTheme.accentPalette, ToolerAccent.sky);
      expect(restoredTheme.useMaterialYou, isFalse);
      expect(await storage.loadSoundEnabled(), isFalse);
      expect(await storage.loadHapticsEnabled(), isTrue);
      expect(await storage.loadToolOrder(), ['weather', 'calc', 'calendar']);
      expect(await storage.loadHiddenToolIds(), ['radio']);
      expect(await storage.loadPinnedToolIds(), ['weather']);
    });

    test('SecurityService uses domain-separated HMAC-SHA256, upgrades legacy tags, and detects tampering', () async {
      final storage = StorageService();
      final sec = SecurityService();
      sec.resetForTest();
      await sec.ensureInitialized();

      await storage.saveTasks([
        TaskItem(id: 1, text: 'Pay bills', completed: false),
      ]);
      await storage.saveAlarms([
        {'id': 'a1', 'label': 'Morning', 'hour': 7, 'minute': 0},
      ]);

      final prefs = await SharedPreferences.getInstance();
      final taskTag = prefs.getString(StorageService.keyTasksChecksum)!;
      final alarmTag = prefs.getString(StorageService.keyAlarmsChecksum)!;
      expect(taskTag.startsWith('hmac256:'), isTrue);
      expect(alarmTag.startsWith('hmac256:'), isTrue);

      // Domain separation: swapping tag from tasks to counters must fail
      final rawTasks = prefs.getString(StorageService.keyTasks)!;
      expect(
        sec.verifyIntegrity(
          content: rawTasks,
          storedChecksum: taskTag,
          namespace: 'tasks',
        ),
        isTrue,
      );
      expect(
        sec.verifyIntegrity(
          content: rawTasks,
          storedChecksum: taskTag,
          namespace: 'counters',
        ),
        isFalse,
      );
      expect(sec.tamperedStores, contains('counters'));

      // Tampering alarm JSON is detected on load and audit
      sec.clearTamperAlerts();
      await prefs.setString(
        StorageService.keyAlarms,
        jsonEncode([{'id': 'a1', 'label': 'TAMPERED', 'hour': 9, 'minute': 0}]),
      );
      expect(await storage.loadAlarms(), isEmpty);
      expect(sec.tamperedStores, contains('alarms'));

      // Restore clean alarm & verify missing checksum resealing (widget edit compat)
      sec.clearTamperAlerts();
      await prefs.remove(StorageService.keyAlarmsChecksum);
      final report = await storage.verifyAndResealAll();
      expect(report.isHealthy, isTrue);
      expect(report.resealedStores, 1);
      expect(prefs.getString(StorageService.keyAlarmsChecksum), startsWith('hmac256:'));

      // clearAllData clears checksums too so fresh saves stay clean
      await storage.clearAllData();
      expect(prefs.getString(StorageService.keyTasksChecksum), isNull);
      expect(prefs.getString(StorageService.keyCountersChecksum), isNull);
    });

    test('BackupService inspects headers, scores passphrases, previews, and merges backups', () async {
      final storage = StorageService();
      final backup = BackupService(storage: storage);

      expect(BackupService.scorePassphrase('12').score, 0);
      expect(BackupService.scorePassphrase('Str0ng!Pass#2026').score, 4);

      await storage.saveTasks([
        TaskItem(id: 10, text: 'Backup task', completed: false),
      ]);
      await storage.saveAlarms([
        {'id': 'al_1', 'label': 'Study'},
      ]);
      final created = await backup.createEncryptedBackup(
        'vault-pass-99',
        iterations: 50,
      );

      final info = BackupService.inspectEnvelope(created.payload);
      expect(info.isValid, isTrue);
      expect(info.cipherLabel, 'AES-256-GCM');
      expect(BackupService.inspectEnvelope('not-json').isValid, isFalse);

      final preview = await backup.previewEncryptedBackup(
        created.payload,
        'vault-pass-99',
      );
      expect(preview.taskCount, 1);
      expect(preview.alarmCount, 1);
      expect(preview.schemaVersion, 3);

      // Existing local task & alarm remain when restoring with merge: true
      await storage.saveTasks([
        TaskItem(id: 20, text: 'Existing local task', completed: false),
      ]);
      await storage.saveAlarms([
        {'id': 'al_2', 'label': 'Gym'},
      ]);
      await backup.restoreEncryptedBackup(
        created.payload,
        'vault-pass-99',
        merge: true,
      );

      final mergedTasks = await storage.loadTasks();
      expect(mergedTasks.map((t) => t.id).toSet(), {10, 20});
      final mergedAlarms = await storage.loadAlarms();
      expect(mergedAlarms.map((a) => a['id']).toSet(), {'al_1', 'al_2'});
    });
  });
}
