import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/data/ir_remote_catalog.dart';
import 'package:tooler/models/ir_remote_models.dart';
import 'package:tooler/screens/ir_remote_screen.dart';
import 'package:tooler/services/ir_remote_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const irMethodChannel = MethodChannel('com.tooler.tooler/ir_remote');
  const irEventMethodChannel = MethodChannel('com.tooler.tooler/ir_remote_events');

  final lightTheme = StationeryTheme.custom(
    isDark: false,
    accent: ToolerAccent.lilac,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    IrRemoteService().resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irEventMethodChannel, (_) async => null);
  });

  tearDown(() {
    IrRemoteService().resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irEventMethodChannel, null);
  });

  test('Catalog covers all 7 home device categories and major brands', () {
    for (final cat in IrDeviceCategory.values) {
      final brands = IrRemoteCatalog.brandsForCategory(cat);
      expect(brands, isNotEmpty, reason: 'Expected brands for ${cat.name}');
    }
    expect(
      IrRemoteCatalog.brandsForCategory(IrDeviceCategory.tv),
      containsAll(['Samsung', 'LG', 'Sony', 'Xiaomi / Mi / Redmi']),
    );
    expect(
      IrRemoteCatalog.brandsForCategory(IrDeviceCategory.ac),
      containsAll(['Daikin', 'Voltas', 'LG', 'Blue Star']),
    );
    expect(
      IrRemoteCatalog.brandsForCategory(IrDeviceCategory.stb),
      containsAll(['Tata Play (Tata Sky)', 'Airtel Digital TV']),
    );
    expect(
      IrRemoteCatalog.brandsForCategory(IrDeviceCategory.fan),
      contains('Atomberg'),
    );
  });

  test('Cloud IRDB, Flipper .ir, and Universal Custom Importer parse signals accurately', () {
    const sampleIndex = '''
codes/Samsung/TV/7,7.csv
codes/Sony/TV/1,-1.csv
codes/Daikin/AC/16,0.csv
''';
    final entries = IrRemoteService.parseIrdbIndexText(sampleIndex);
    expect(entries.length, 3);
    expect(entries[0].brand, 'Samsung');
    expect(entries[0].category, IrDeviceCategory.tv);
    expect(entries[2].category, IrDeviceCategory.ac);

    const sampleCsv = '''
functionname,protocol,device,subdevice,function
POWER,Samsung32,7,7,2
VOL+,Samsung32,7,7,7
MUTE,Samsung32,7,7,15
''';
    final csvButtons = IrRemoteService.parseIrdbCsvContent(sampleCsv);
    expect(csvButtons.length, 3);
    expect(csvButtons[0].role, 'power');
    expect(csvButtons[0].protocol, 'Samsung32');
    expect(csvButtons[0].address, 7);
    expect(csvButtons[0].command, 2);

    const sampleFlipper = '''
Filetype: IR signals file
Version: 1
#
name: Power
type: parsed
protocol: NEC
address: 04 00 00 00
command: 08 00 00 00
#
name: Custom_Pulse
type: raw
frequency: 38000
duty_cycle: 0.330000
data: 9000 4500 560 560 560 1690 560
''';
    final flipperButtons = IrRemoteService.parseFlipperIrContent(sampleFlipper);
    expect(flipperButtons.length, 2);
    expect(flipperButtons[0].role, 'power');
    expect(flipperButtons[0].addressHex, '04 00 00 00');
    expect(flipperButtons[1].txMode, 'raw');
    expect(flipperButtons[1].rawPattern, [9000, 4500, 560, 560, 560, 1690, 560]);

    final prontoProfile = IrRemoteService.parseCustomImport(
      brand: 'TestPronto',
      modelName: 'Custom',
      category: IrDeviceCategory.tv,
      rawPayload:
          'Power: 0000 006D 0002 0002 0156 00AB 0016 0016 0016 0041 0016 0600',
    );
    expect(prontoProfile, isNotNull);
    expect(prontoProfile!.buttons.first.txMode, 'pronto');
    expect(prontoProfile.buttons.first.role, 'power');
  });

  test('Cloud IRDB sync & download caches locally and custom API bridge dispatches', () async {
    final service = IrRemoteService();
    final requests = <Uri>[];
    service.testHttpFetcher = (uri, {method = 'GET', headers, body}) async {
      requests.add(uri);
      if (uri.toString() == IrRemoteService.irdbIndexUrl) {
        return (
          statusCode: 200,
          body: 'codes/Onkyo/Receiver/210,109.csv\ncodes/LG/TV/4,-1.csv\n',
        );
      }
      if (uri.toString().contains('210,109.csv')) {
        return (
          statusCode: 200,
          body: 'functionname,protocol,device,subdevice,function\nPOWER,NEC,210,109,4\n',
        );
      }
      if (uri.host == 'ir-bridge.example.com') {
        final decoded = jsonDecode(body ?? '{}') as Map<String, dynamic>;
        expect(decoded['brand'], 'Onkyo');
        expect(decoded['button'], 'POWER');
        return (statusCode: 200, body: '{"dispatched":true}');
      }
      return (statusCode: 404, body: '');
    };

    final syncRes = await service.syncCloudIrdbIndex(forceRefresh: true);
    expect(syncRes.ok, isTrue);
    expect(syncRes.totalEntries, 2);

    final matches = service.searchCloudIndex('Onkyo');
    expect(matches.length, 1);

    final profile = await service.fetchCloudIrdbProfile(matches.first);
    expect(profile, isNotNull);
    expect(profile!.buttons.length, 1);

    // Second fetch should hit SharedPreferences cache without network call
    final reqCountBeforeCache = requests.length;
    final cachedProfile = await service.fetchCloudIrdbProfile(matches.first);
    expect(cachedProfile, isNotNull);
    expect(requests.length, reqCountBeforeCache);

    // Dispatch button through custom API bridge fallback (no native IR in unit test)
    const cfg = IrBackendConfig(
      customApiUrl: 'https://ir-bridge.example.com/api/ir',
      relayMode: IrRelayMode.apiBridgeFallback,
    );
    final txRes = await service.transmitButton(
      profile: profile,
      button: profile.buttons.first,
      config: cfg,
    );
    expect(txRes.ok, isTrue);
    expect(txRes.apiDispatched, isTrue);
    expect(txRes.apiStatusCode, 200);
  });

  testWidgets(
      'IrRemoteScreen syncs IR hardware, transmits TV & AC signals, and pairs/saves remotes',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final txCalls = <Map<String, dynamic>>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'syncIrHardware':
          return <String, dynamic>{
            'hasIrEmitter': true,
            'hasSystemFeature': true,
            'synced': true,
            'permissionGranted': true,
            'carrierRanges': [
              {'minHz': 30000, 'maxHz': 60000},
            ],
            'carrierSummary': '30–60 kHz • 38 kHz Nominal',
            'deviceManufacturer': 'Xiaomi',
            'deviceModel': 'Redmi Note 13 Pro',
            'hardwareChipset': 'qcom',
            'statusMessage': 'IR Blaster synced on Xiaomi Redmi Note 13 Pro',
            'syncedAtIso': '2026-12-10T08:00:00.000Z',
          };
        case 'runHardwareSelfTest':
          return <String, dynamic>{
            'ok': true,
            'hasIrEmitter': true,
            'latencyMs': 11,
            'detail': 'Hardware IR LED fired 68 pulses at 38 kHz in 11ms',
          };
        case 'transmitSignal':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          txCalls.add(args);
          return <String, dynamic>{
            'ok': true,
            'transmitted': true,
            'hardwareUsed': true,
            'carrierHz': args['txMode'] == 'ac_state' ? 38000 : (args['carrierHz'] ?? 38000),
            'pulseCount': 68,
            'totalDurationMs': 67,
            'txLatencyMs': 9,
            'protocol': args['protocol'] ?? 'Samsung32',
            'hexCode': args['hexCode'] ?? '0x070702FD',
            'buttonLabel': args['buttonLabel'] ?? 'Power',
            'patternPreview': [4500, 4500, 560, 1690, 560, 560],
          };
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: IrRemoteScreen(theme: lightTheme),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Hardware IR Sensor sync banner is shown immediately
    expect(find.text('IR SENSOR SYNCED'), findsOneWidget);
    expect(find.textContaining('30–60 kHz'), findsOneWidget);

    // 2. Tap Power button -> transmits Samsung32 IR pulse
    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();
    expect(txCalls.length, 1);
    expect(txCalls.last['buttonLabel'], 'Power');
    expect(find.textContaining('Blasted "Power" via IR Sensor'), findsOneWidget);

    // 3. Re-sync & Self-test IR LED
    await tester.tap(find.byKey(const ValueKey('ir_sync_btn')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Hardware IR LED fired 68 pulses at 38 kHz in 11ms'),
      findsOneWidget,
    );

    // 4. Switch to Brands & Cloud tab, search Daikin AC, open AC remote & adjust temp
    await tester.tap(find.byKey(const ValueKey('ir_tab_brands')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ir_brand_search_field')),
      'Daikin',
    );
    await tester.pumpAndSettle();
    expect(find.text('Daikin (AC)'), findsNWidgets(2));

    await tester.tap(find.text('Daikin (AC)').first);
    await tester.pumpAndSettle();

    // AC remote LCD starts at 24°C; tap Temp + -> 25°C & dispatches stateful AC packet
    expect(find.text('24'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ir_ac_temp_up')));
    await tester.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    expect(txCalls.last['txMode'], 'ac_state');
    expect(txCalls.last['tempC'], 25);

    // 5. Switch to Pair Wizard tab, test power, and save remote
    await tester.tap(find.byKey(const ValueKey('ir_tab_wizard')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_wizard_test_power_btn')));
    await tester.pumpAndSettle();
    expect(find.text('It Responded! Save & Open Remote'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ir_wizard_save_btn')));
    await tester.pumpAndSettle();

    final saved = await IrRemoteService().loadSavedRemotes();
    expect(saved.length, 1);
    expect(saved.first.roomLabel, 'Living Room');
  });

  testWidgets(
      'IrRemoteScreen handles devices without built-in IR sensor and routes via HTTPS API Bridge',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final service = IrRemoteService();
    bool bridgeCalled = false;
    service.testHttpFetcher = (uri, {method = 'GET', headers, body}) async {
      if (uri.toString() == 'https://bridge.local.test/ir') {
        bridgeCalled = true;
        return (statusCode: 200, body: '{"status":"ok"}');
      }
      return (statusCode: 404, body: '');
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, (MethodCall call) async {
      if (call.method == 'syncIrHardware') {
        return <String, dynamic>{
          'hasIrEmitter': false,
          'hasSystemFeature': false,
          'synced': false,
          'permissionGranted': true,
          'carrierSummary': 'Unavailable',
          'deviceManufacturer': 'Google',
          'deviceModel': 'Pixel 9',
          'statusMessage':
              'No built-in IR sensor detected on Google Pixel 9. Use Wi-Fi IR Bridge API or Signal Preview mode.',
        };
      }
      if (call.method == 'transmitSignal') {
        return <String, dynamic>{
          'ok': false,
          'transmitted': false,
          'hardwareUsed': false,
          'carrierHz': 38000,
          'pulseCount': 68,
          'totalDurationMs': 67,
          'protocol': 'Samsung32',
          'hexCode': '0x070702FD',
          'buttonLabel': 'Power',
          'error': 'No built-in IR emitter on this phone',
        };
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: IrRemoteScreen(theme: lightTheme, service: service),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('NO BUILT-IN IR SENSOR'), findsOneWidget);

    // Open API Backend sheet and configure HTTPS IR bridge
    await tester.tap(find.byKey(const ValueKey('ir_backend_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ir_api_url_field')),
      'https://bridge.local.test/ir',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_api_save_btn')));
    await tester.pumpAndSettle();

    // Tap Power -> falls back cleanly to configured API Bridge
    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();

    expect(bridgeCalled, isTrue);
    expect(find.textContaining('Sent "Power" via API Bridge'), findsOneWidget);
  });
}
