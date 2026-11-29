import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/nfc_reader_screen.dart';
import 'package:tooler/services/nfc_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final theme = StationeryTheme.custom(
    isDark: false,
    accent: ToolerAccent.rose,
  );

  const nfcChannel = MethodChannel('com.tooler.tooler/nfc');
  const nfcEventsChannel = EventChannel('com.tooler.tooler/nfc_events');
  const nativeSoundChannel = MethodChannel('com.tooler.tooler/native_sound');

  late Map<String, dynamic> mockStatus;
  late List<MethodCall> methodCalls;
  late Map<String, dynamic> Function(MethodCall call)? onStartSession;

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    methodCalls = [];
    onStartSession = null;
    mockStatus = {
      'supported': true,
      'enabled': true,
      'hceSupported': true,
      'secureNfcEnabled': false,
      'readerActive': false,
      'mode': 'read',
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nativeSoundChannel, (_) async => null);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nfcChannel, (call) async {
      methodCalls.add(call);
      switch (call.method) {
        case 'getNfcStatus':
          return mockStatus;
        case 'openNfcSettings':
          return true;
        case 'consumePendingNfcLaunch':
          return null;
        case 'estimateNdefBytes':
          final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
          final rawRecs = args['records'] as List<dynamic>? ?? const [];
          return rawRecs.fold<int>(0, (sum, raw) {
            final item = NfcRecordItem.fromMap(raw as Map<dynamic, dynamic>);
            return sum + item.estimatedBytes();
          });
        case 'startSession':
          if (onStartSession != null) return onStartSession!(call);
          return {'ok': true};
        case 'stopSession':
          return true;
        default:
          return null;
      }
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/nfc_events'),
      (_) async => null,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nativeSoundChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nfcChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/nfc_events'),
      null,
    );
  });

  Future<void> emitNfcEvent(
      WidgetTester tester, Map<String, dynamic> event) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      nfcEventsChannel.name,
      const StandardMethodCodec().encodeSuccessEnvelope(event),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> unmountNfcScreen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  group('NfcRecordItem & NfcTagData model tests', () {
    test('estimatedBytes calculates realistic NDEF byte footprints', () {
      const textRec = NfcRecordItem(
        id: '1',
        kind: 'text',
        title: 'Text',
        value: 'Hello NFC',
      );
      const urlRec = NfcRecordItem(
        id: '2',
        kind: 'url',
        title: 'URL',
        value: 'https://www.wakdev.com',
      );
      const wifiRec = NfcRecordItem(
        id: '3',
        kind: 'wifi',
        title: 'Wi-Fi',
        value: 'StudioNet',
        extras: {'ssid': 'StudioNet', 'password': 'pass1234', 'auth': 'WPA2'},
      );
      const appRec = NfcRecordItem(
        id: '4',
        kind: 'app',
        title: 'Application',
        value: 'com.tooler.tooler',
      );

      expect(textRec.estimatedBytes(), 16);
      expect(urlRec.estimatedBytes(), 27);
      expect(wifiRec.estimatedBytes(), 69);
      expect(appRec.estimatedBytes(), 36);
    });

    test('buildVcardString formats vCard 3.0 business card payload', () {
      final vcard = NfcRecordItem.buildVcardString({
        'name': 'Ayush Kumar',
        'org': 'Tooler Labs',
        'role': 'Engineer',
        'phone': '+919876543210',
        'email': 'ayush@tooler.app',
        'website': 'https://tooler.app',
      });

      expect(vcard, contains('BEGIN:VCARD'));
      expect(vcard, contains('VERSION:3.0'));
      expect(vcard, contains('FN:Ayush Kumar'));
      expect(vcard, contains('ORG:Tooler Labs'));
      expect(vcard, contains('TITLE:Engineer'));
      expect(vcard, contains('TEL;TYPE=CELL:+919876543210'));
      expect(vcard, contains('EMAIL:ayush@tooler.app'));
      expect(vcard, contains('URL:https://tooler.app'));
      expect(vcard, endsWith('END:VCARD'));
    });

    test('NfcTagData.fromMap parses tag hardware fields, records, and memory pages', () {
      final tag = NfcTagData.fromMap({
        'uidHex': '04:94:C2:E2:13:12:90',
        'tagType': 'ISO 14443-3A',
        'chipModel': 'NXP - NTAG213',
        'technologies': ['NfcA', 'MifareUltralight', 'Ndef'],
        'atqa': '0x0044',
        'sak': '0x00',
        'passwordProtected': false,
        'memoryInfo': '180 bytes : 45 pages (4 bytes each)',
        'memoryBytes': 180,
        'pageCount': 45,
        'pageSize': 4,
        'dataFormat': 'NFC Forum Type 2',
        'ndefSize': 15,
        'ndefMaxSize': 137,
        'isWritable': true,
        'canMakeReadOnly': true,
        'records': [
          {
            'id': 'r0',
            'kind': 'url',
            'title': 'URL',
            'value': 'https://www.wakdev.com',
            'tnf': 'Well Known (0x01)',
            'typeStr': 'U',
            'byteLength': 15,
            'payloadHex': '01 77 61 6B 64 65 76',
            'actionUri': 'https://www.wakdev.com',
          },
        ],
        'memoryPages': [
          {
            'addr': '00',
            'label': 'UID0 - UID2 / BCC0',
            'hex': '04:94:C2:DA',
            'ascii': '....',
          },
        ],
      });

      expect(tag.uidHex, '04:94:C2:E2:13:12:90');
      expect(tag.chipModel, 'NXP - NTAG213');
      expect(tag.technologies, ['NfcA', 'MifareUltralight', 'Ndef']);
      expect(tag.atqa, '0x0044');
      expect(tag.sak, '0x00');
      expect(tag.passwordProtected, false);
      expect(tag.ndefSize, 15);
      expect(tag.ndefMaxSize, 137);
      expect(tag.records.length, 1);
      expect(tag.records.first.value, 'https://www.wakdev.com');
      expect(tag.memoryPages.length, 1);
      expect(tag.memoryPages.first.addr, '00');
    });
  });

  group('NfcReaderScreen widget tests', () {
    testWidgets('shows unsupported hardware status and surfaces session errors cleanly',
        (tester) async {
      mockStatus = {
        'supported': false,
        'enabled': false,
        'hceSupported': false,
        'secureNfcEnabled': false,
      };
      onStartSession = (_) => {
            'ok': false,
            'error': 'NFC hardware not supported on this device',
          };

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      expect(find.text('NFC Hardware Unavailable'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nfc_read_tag_btn')));
      await tester.pumpAndSettle();

      expect(find.text('NFC hardware not supported on this device'), findsOneWidget);
      await unmountNfcScreen(tester);
    });

    testWidgets('shows NFC Off banner with working ENABLE settings button',
        (tester) async {
      mockStatus = {
        'supported': true,
        'enabled': false,
        'hceSupported': false,
        'secureNfcEnabled': false,
      };

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      expect(find.text('NFC Radio Is Turned Off'), findsOneWidget);
      await tester.tap(find.text('ENABLE'));
      await tester.pump();

      expect(
        methodCalls.any((c) => c.method == 'openNfcSettings'),
        isTrue,
      );
      await unmountNfcScreen(tester);
    });

    testWidgets('READ tab reads tag hardware specs, shows records, and opens record actions popup',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      expect(find.text('NFC Hardware Ready'), findsOneWidget);
      expect(find.text('No NFC Tag Scanned Yet'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nfc_read_tag_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('Hold back of phone near NFC tag'), findsOneWidget);
      expect(
        methodCalls.any((c) =>
            c.method == 'startSession' &&
            (c.arguments as Map)['mode'] == 'read'),
        isTrue,
      );

      await emitNfcEvent(tester, {
        'event': 'tag_read',
        'uidHex': '04:94:C2:E2:13:12:90',
        'tagType': 'ISO 14443-3A',
        'chipModel': 'NXP - NTAG213',
        'technologies': ['NfcA', 'MifareUltralight', 'Ndef'],
        'atqa': '0x0044',
        'sak': '0x00',
        'passwordProtected': false,
        'memoryInfo': '180 bytes : 45 pages (4 bytes each)',
        'memoryBytes': 180,
        'pageCount': 45,
        'pageSize': 4,
        'dataFormat': 'NFC Forum Type 2',
        'ndefSize': 15,
        'ndefMaxSize': 137,
        'isWritable': true,
        'canMakeReadOnly': true,
        'records': [
          {
            'id': 'r0',
            'kind': 'url',
            'title': 'URL',
            'value': 'https://www.wakdev.com',
            'tnf': 'Well Known (0x01)',
            'typeStr': 'U',
            'byteLength': 15,
            'payloadHex': '01 77 61 6B 64 65 76',
            'actionUri': 'https://www.wakdev.com',
          },
        ],
      });

      await tester.pumpAndSettle();

      expect(find.text('NXP - NTAG213'), findsOneWidget);
      expect(find.text('04:94:C2:E2:13:12:90'), findsOneWidget);
      expect(find.text('0x0044  •  SAK: 0x00'), findsOneWidget);
      expect(find.text('180 bytes : 45 pages (4 bytes each)'), findsOneWidget);
      expect(find.text('15 / 137 Bytes'), findsOneWidget);
      expect(find.text('https://www.wakdev.com'), findsOneWidget);

      await tester.tap(find.text('https://www.wakdev.com'));
      await tester.pumpAndSettle();

      expect(find.text('Record · URL'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('View details'), findsOneWidget);
      expect(find.text('Copy to clipboard'), findsOneWidget);
      expect(find.text('Save to Saved Messages'), findsOneWidget);

      await tester.tap(find.text('Save to Saved Messages'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nfc_tab_write')));
      await tester.pumpAndSettle();
      expect(find.text('Saved (1)'), findsOneWidget);
      await unmountNfcScreen(tester);
    });

    testWidgets('WRITE tab composes Web Link, Wi-Fi Card, and Business Card records and arms tag write',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nfc_tab_write')));
      await tester.pumpAndSettle();

      expect(find.text('Write / 0 Bytes'), findsOneWidget);

      // 1. Add Web Link via "Add a record"
      await tester.tap(find.byKey(const ValueKey('nfc_add_record_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Create NFC Message'), findsOneWidget);
      expect(find.text('Web Link'), findsOneWidget);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(find.text('Business Card'), findsWidgets);

      await tester.tap(find.text('Web Link'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'https://tooler.app');
      await tester.tap(find.text('Save Record'));
      await tester.pumpAndSettle();

      expect(find.text('https://tooler.app'), findsOneWidget);
      expect(find.text('Write / 0 Bytes'), findsNothing);

      // 2. Add Wi-Fi Card via quick chip
      await tester.tap(find.text('Wi-Fi Card'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Office5G');
      await tester.enterText(find.byType(TextField).at(1), 'pass5566');
      await tester.tap(find.text('Save Record'));
      await tester.pumpAndSettle();

      expect(find.text('Office5G (WPA2)'), findsOneWidget);

      // 3. Add Business Card via quick chip
      await tester.tap(find.text('Business Card').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Ayush Kumar');
      await tester.enterText(find.byType(TextField).at(1), '+919999999999');
      await tester.tap(find.text('Save Record'));
      await tester.pumpAndSettle();

      expect(find.text('Ayush Kumar'), findsOneWidget);

      // 4. Tap Write / XX Bytes and simulate successful write
      await tester.tap(find.byKey(const ValueKey('nfc_write_bytes_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('Write on NFC Tag'), findsOneWidget);
      expect(find.text('Approach an NFC Tag'), findsOneWidget);

      final writeCall = methodCalls.lastWhere((c) => c.method == 'startSession');
      final writeArgs = writeCall.arguments as Map<dynamic, dynamic>;
      expect(writeArgs['mode'], 'write');
      expect((writeArgs['records'] as List).length, 3);

      await emitNfcEvent(tester, {
        'event': 'write_success',
        'bytesWritten': 162,
        'uidHex': '04:AA:BB:CC:DD:EE:FF',
        'continuous': false,
        'cloneCount': 1,
      });
      await tester.pumpAndSettle();

      expect(find.text('Write on NFC Tag'), findsNothing);
      await unmountNfcScreen(tester);
    });

    testWidgets('OTHER tools tab shows lock warning, reads HEX memory dump, sets password, and runs APDU',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nfc_tab_other')));
      await tester.pumpAndSettle();

      expect(find.text('Copy tag'), findsOneWidget);
      expect(find.text('Copy to infinity!'), findsOneWidget);
      expect(find.text('Erase tag'), findsOneWidget);
      expect(find.text('Lock tag (Permanent Read-Only)'), findsOneWidget);
      expect(find.text('Read memory'), findsOneWidget);
      expect(find.text('Format memory'), findsOneWidget);
      expect(find.text('Set password (NTAG21x)'), findsOneWidget);
      expect(find.text('Remove password (NTAG21x)'), findsOneWidget);
      expect(find.text('Advanced NFC commands'), findsOneWidget);
      expect(find.text('Write raw HEX dump'), findsOneWidget);

      // Lock warning dialog check
      await tester.tap(find.byKey(const ValueKey('nfc_tool_lock_tag')));
      await tester.pumpAndSettle();
      expect(find.text('Lock Tag Permanently?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Read Memory -> HEX Sheet check
      await tester.tap(find.byKey(const ValueKey('nfc_tool_read_memory')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await emitNfcEvent(tester, {
        'event': 'memory_dump',
        'uidHex': '04:94:C2:E2:13:12:90',
        'tagType': 'ISO 14443-3A',
        'chipModel': 'NXP - NTAG213',
        'technologies': ['NfcA'],
        'atqa': '0x0044',
        'sak': '0x00',
        'memoryInfo': '180 bytes : 45 pages (4 bytes each)',
        'memoryBytes': 180,
        'pageCount': 45,
        'pageSize': 4,
        'dataFormat': 'NFC Forum Type 2',
        'ndefSize': 15,
        'ndefMaxSize': 137,
        'isWritable': true,
        'canMakeReadOnly': true,
        'memoryPages': [
          {
            'addr': '00',
            'label': 'UID0 - UID2 / BCC0',
            'hex': '04:94:C2:DA',
            'ascii': '....',
          },
          {
            'addr': '04',
            'label': 'DATA',
            'hex': '03:0F:D1:01',
            'ascii': '....',
          },
        ],
      });
      await tester.pumpAndSettle();

      expect(find.text('Read memory : HEX'), findsOneWidget);
      expect(find.text('Addr. 00 : UID0 - UID2 / BCC0'), findsOneWidget);
      expect(find.text('Addr. 04 : DATA'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Set Password dialog check
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('nfc_tool_set_password')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('nfc_tool_set_password')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '1234');
      await tester.tap(find.text('Program Key'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final pwdCall = methodCalls.lastWhere((c) => c.method == 'startSession');
      expect((pwdCall.arguments as Map)['mode'], 'set_password');
      expect((pwdCall.arguments as Map)['password'], '1234');

      // Dismiss approach modal before next action
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Advanced Commands APDU check
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('nfc_tool_advanced_cmds')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('nfc_tool_advanced_cmds')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to Tag'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await emitNfcEvent(tester, {
        'event': 'advanced_response',
        'tech': 'NfcA',
        'uidHex': '04:94:C2:E2:13:12:90',
        'txHex': '60',
        'rxHex': '00 04 04 02 01 00 0F 03',
        'durationMs': 11,
      });
      await tester.pumpAndSettle();

      expect(find.text('Tag Response'), findsOneWidget);
      expect(find.textContaining('00 04 04 02 01 00 0F 03'), findsWidgets);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      await unmountNfcScreen(tester);
    });

    testWidgets('TASKS tab creates conditional NFC automation and executes Test Run',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: NfcReaderScreen(theme: theme)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nfc_tab_tasks')));
      await tester.pumpAndSettle();

      expect(find.text('No NFC Tasks Created'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nfc_add_task_btn')));
      await tester.pumpAndSettle();

      expect(find.text('New NFC Task Flow'), findsOneWidget);
      await tester.tap(find.text('+ Copy Clipboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Task'));
      await tester.pumpAndSettle();

      expect(find.text('Desk Routine'), findsOneWidget);
      expect(find.text('Scans: 0'), findsOneWidget);

      await tester.tap(find.text('Test Run'));
      await tester.pumpAndSettle();

      expect(find.text('Scans: 1'), findsOneWidget);
      await unmountNfcScreen(tester);
    });
  });
}
