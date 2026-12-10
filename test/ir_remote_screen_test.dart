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

    final reqCountBeforeCache = requests.length;
    final cachedProfile = await service.fetchCloudIrdbProfile(matches.first);
    expect(cachedProfile, isNotNull);
    expect(requests.length, reqCountBeforeCache);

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
      'Built-in IR device skips warning, directly shows options, controls TV/AC & saves remote',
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
            'hasBuiltInIr': true,
            'hasOtgDongle': false,
            'activeSource': 'built_in',
            'synced': true,
            'permissionGranted': true,
            'carrierSummary': '30–60 kHz',
            'deviceManufacturer': 'Xiaomi',
            'deviceModel': 'Redmi Note 13 Pro',
            'statusMessage': 'Built-in IR sensor synced on Xiaomi Redmi Note 13 Pro',
          };
        case 'transmitSignal':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          txCalls.add(args);
          return <String, dynamic>{
            'ok': true,
            'transmitted': true,
            'hardwareUsed': true,
            'hardwareType': 'built_in',
            'carrierHz': 38000,
            'pulseCount': 68,
            'totalDurationMs': 67,
            'txLatencyMs': 9,
            'protocol': args['protocol'] ?? 'Samsung32',
            'hexCode': args['hexCode'] ?? '0x070702FD',
            'buttonLabel': args['buttonLabel'] ?? 'Power',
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

    // Skips warning directly into Device & Brand Options (top OTG/API bar & captions removed)
    expect(find.byKey(const ValueKey('ir_warning_view')), findsNothing);
    expect(find.text('Choose Home Device'), findsOneWidget);
    expect(find.textContaining('IR Synced'), findsNothing);
    expect(find.text('OTG / Sync'), findsNothing);
    expect(find.textContaining('code sets'), findsNothing);
    expect(find.byKey(const ValueKey('ir_wifi_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('ir_bt_btn')), findsOneWidget);

    // Tap Samsung TV card -> opens Samsung TV Remote
    await tester.tap(find.text('Samsung').first);
    await tester.pumpAndSettle();

    // No instructional caption below remote when idle
    expect(find.textContaining('Point phone top'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pump(const Duration(milliseconds: 120));
    // Press feedback icon swap appears briefly when clicked
    expect(find.byIcon(Icons.bolt_rounded), findsAtLeastNWidgets(1));
    await tester.pumpAndSettle();
    expect(txCalls.length, 1);
    expect(txCalls.last['buttonLabel'], 'Power');
    expect(find.text('Sent "Power" via IR Sensor'), findsOneWidget);

    // Rocker VOL+ and D-Pad OK show pressed icon morph feedback on click
    await tester.tap(find.byKey(const ValueKey('ir_btn_vol_up')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byIcon(Icons.volume_up_rounded), findsAtLeastNWidgets(1));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_btn_ok')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byIcon(Icons.check_rounded), findsAtLeastNWidgets(1));
    await tester.pumpAndSettle();

    // Save remote
    await tester.tap(find.byKey(const ValueKey('ir_save_active_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ir_confirm_save_btn')));
    await tester.pumpAndSettle();

    final saved = await IrRemoteService().loadSavedRemotes();
    expect(saved.length, 1);
    expect(saved.first.profile.brand, 'Samsung');

    // Back to brand picker, select AC -> Daikin -> Temp +
    await tester.tap(find.byKey(const ValueKey('ir_back_to_brands_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_cat_ac')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Daikin').first);
    await tester.pumpAndSettle();

    expect(find.text('24'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ir_ac_temp_up')));
    await tester.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    expect(txCalls.last['txMode'], 'ac_state');
    expect(txCalls.last['tempC'], 25);
  });

  testWidgets(
      'No built-in IR shows simple warning, allows connecting USB OTG IR dongle, and blasts via OTG',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    bool otgPermGranted = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'syncIrHardware':
        case 'selectOtgDevice':
          return <String, dynamic>{
            'hasIrEmitter': otgPermGranted,
            'hasBuiltInIr': false,
            'hasOtgDongle': otgPermGranted,
            'hasOtgAttached': true,
            'activeSource': otgPermGranted ? 'otg_usb' : 'none',
            'synced': otgPermGranted,
            'otgDevices': [
              {
                'deviceName': '/dev/bus/usb/001/002',
                'productName': 'USB-C IR Blaster',
                'manufacturerName': 'ElkSmart',
                'vendorId': 0x045C,
                'productId': 0x0195,
                'hasPermission': otgPermGranted,
                'isLikelyIr': true,
              }
            ],
            'carrierSummary': otgPermGranted ? 'USB OTG IR • 38 kHz' : 'Unavailable',
            'statusMessage': otgPermGranted
                ? 'OTG IR dongle synced (USB-C IR Blaster)'
                : 'No built-in IR sensor detected on Google Pixel 9',
          };
        case 'requestOtgPermission':
          otgPermGranted = true;
          return <String, dynamic>{
            'ok': true,
            'granted': true,
            'deviceName': '/dev/bus/usb/001/002',
            'productName': 'USB-C IR Blaster',
          };
        case 'transmitSignal':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          return <String, dynamic>{
            'ok': true,
            'transmitted': true,
            'hardwareUsed': true,
            'hardwareType': 'otg_usb',
            'carrierHz': 38000,
            'pulseCount': 68,
            'totalDurationMs': 67,
            'txLatencyMs': 12,
            'protocol': args['protocol'] ?? 'Samsung32',
            'hexCode': '0x070702FD',
            'buttonLabel': args['buttonLabel'] ?? 'Power',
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

    // Upgraded warning shown + USB OTG Dongle + Wi-Fi + Bluetooth + API + Continue button
    expect(find.byKey(const ValueKey('ir_warning_view')), findsOneWidget);
    expect(find.text('No IR Sensor Found'), findsOneWidget);
    expect(find.text('USB-C IR Blaster'), findsOneWidget);
    expect(find.byKey(const ValueKey('ir_warning_wifi_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('ir_warning_bt_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('ir_warning_api_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('ir_warning_continue_btn')), findsOneWidget);

    // Connect OTG dongle -> transitions directly into main IR Remote options
    await tester.tap(find.byKey(const ValueKey('ir_otg_connect_btn_0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ir_warning_view')), findsNothing);
    expect(find.text('OTG IR Synced'), findsNothing);
    expect(find.text('Choose Home Device'), findsOneWidget);

    await tester.tap(find.text('Samsung').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();
    expect(find.text('Sent "Power" via OTG IR'), findsOneWidget);
  });

  testWidgets(
      'No IR sensor warning Continue button opens full IR Remote section and routes via HTTPS API Bridge',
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
          'hasBuiltInIr': false,
          'hasOtgDongle': false,
          'activeSource': 'none',
          'synced': false,
          'otgDevices': const [],
          'carrierSummary': 'Unavailable',
          'statusMessage': 'No built-in IR sensor detected on Google Pixel 9',
        };
      }
      if (call.method == 'transmitSignal') {
        return <String, dynamic>{
          'ok': false,
          'transmitted': false,
          'hardwareUsed': false,
          'hardwareType': 'none',
          'carrierHz': 38000,
          'pulseCount': 68,
          'totalDurationMs': 67,
          'protocol': 'Samsung32',
          'hexCode': '0x070702FD',
          'buttonLabel': 'Power',
          'error': 'No built-in or OTG IR emitter connected',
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

    expect(find.text('No IR Sensor Found'), findsOneWidget);

    // User taps Continue below warning
    await tester.tap(find.byKey(const ValueKey('ir_warning_continue_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Choose Home Device'), findsOneWidget);
    expect(find.text('No IR Sensor (Preview / API)'), findsNothing);

    // Open API settings & save HTTPS IR Bridge
    await tester.tap(find.byKey(const ValueKey('ir_backend_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ir_api_url_field')),
      'https://bridge.local.test/ir',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_api_save_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Samsung').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();

    expect(bridgeCalled, isTrue);
    expect(find.textContaining('Sent "Power" via API Bridge'), findsOneWidget);
  });

  testWidgets(
      'Wi-Fi Control discovers Smart TV & dispatches remote keys over Wi-Fi',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final wifiCalls = <Map<String, dynamic>>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'syncIrHardware':
          return <String, dynamic>{
            'hasIrEmitter': false,
            'hasBuiltInIr': false,
            'hasOtgDongle': false,
            'activeSource': 'none',
            'synced': false,
            'otgDevices': const [],
            'carrierSummary': 'Unavailable',
            'statusMessage': 'No built-in IR',
          };
        case 'getWifiStatus':
          return <String, dynamic>{
            'enabled': true,
            'connected': true,
            'ssid': 'HomeWiFi',
            'localIp': '192.168.1.25',
          };
        case 'discoverWifiDevices':
          return [
            <String, dynamic>{
              'id': 'wifi_192.168.1.50_8001',
              'name': 'Samsung QLED TV',
              'ip': '192.168.1.50',
              'port': 8001,
              'protocolType': 'samsung_ws',
              'reachable': true,
            }
          ];
        case 'sendWifiCommand':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          wifiCalls.add(args);
          return <String, dynamic>{
            'ok': true,
            'transport': 'wifi',
            'protocolType': 'samsung_ws',
            'buttonLabel': args['buttonLabel'] ?? 'Power',
            'token': 'tk_1234',
            'detail': 'KEY_POWER -> 192.168.1.50',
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

    // Tap Wi-Fi directly from warning gate -> opens ready screen & Wi-Fi sheet
    await tester.tap(find.byKey(const ValueKey('ir_warning_wifi_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_wifi_scan_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Samsung QLED TV'), findsOneWidget);

    await tester.tap(find.text('Use').first);
    await tester.pumpAndSettle();

    // Close bottom sheet
    Navigator.of(tester.element(find.text('Wi-Fi Remote Control'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Samsung').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();

    expect(wifiCalls.length, 1);
    expect(wifiCalls.last['ip'], '192.168.1.50');
    expect(wifiCalls.last['role'], 'power');
    expect(find.text('Sent "Power" via Wi-Fi'), findsOneWidget);
  });

  testWidgets(
      'Bluetooth Control pairs HID Smart TV & dispatches remote keys over Bluetooth',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final btCalls = <Map<String, dynamic>>[];
    bool btConnected = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(irMethodChannel, (MethodCall call) async {
      switch (call.method) {
        case 'syncIrHardware':
          return <String, dynamic>{
            'hasIrEmitter': false,
            'hasBuiltInIr': false,
            'hasOtgDongle': false,
            'activeSource': 'none',
            'synced': false,
            'otgDevices': const [],
            'carrierSummary': 'Unavailable',
            'statusMessage': 'No built-in IR',
          };
        case 'getBluetoothStatus':
          return <String, dynamic>{
            'supported': true,
            'enabled': true,
            'hasConnectPermission': true,
            'hasScanPermission': true,
            'hidProfileSupported': true,
            'activeMode': btConnected ? 'hid' : 'none',
            'connectedAddress': btConnected ? 'AA:BB:CC:11:22:33' : '',
            'connectedName': btConnected ? 'Google TV Box' : '',
            'bondedDevices': [
              {
                'name': 'Google TV Box',
                'address': 'AA:BB:CC:11:22:33',
                'category': 'Audio / TV',
                'isPaired': true,
                'isConnected': btConnected,
                'supportsHid': true,
                'supportsAudio': false,
              }
            ],
          };
        case 'scanBluetoothDevices':
          return [
            <String, dynamic>{
              'name': 'Google TV Box',
              'address': 'AA:BB:CC:11:22:33',
              'category': 'Audio / TV',
              'isPaired': true,
              'isConnected': btConnected,
              'supportsHid': true,
              'supportsAudio': false,
            }
          ];
        case 'connectBluetoothDevice':
          btConnected = true;
          return <String, dynamic>{
            'ok': true,
            'activeMode': 'hid',
            'connectedAddress': 'AA:BB:CC:11:22:33',
            'connectedName': 'Google TV Box',
          };
        case 'sendBluetoothCommand':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          btCalls.add(args);
          return <String, dynamic>{
            'ok': true,
            'transport': 'bluetooth',
            'mode': 'hid',
            'buttonLabel': args['buttonLabel'] ?? 'Power',
            'detail': 'BT HID -> Google TV Box',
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

    await tester.tap(find.byKey(const ValueKey('ir_warning_bt_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_bt_scan_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Google TV Box'), findsOneWidget);

    await tester.tap(find.text('Connect').first);
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.text('Bluetooth Control'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Samsung').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ir_btn_power')));
    await tester.pumpAndSettle();

    expect(btCalls.length, 1);
    expect(btCalls.last['role'], 'power');
    expect(find.text('Sent "Power" via Bluetooth'), findsOneWidget);
  });
}
