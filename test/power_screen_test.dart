import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tooler/screens/power_screen.dart';
import 'package:tooler/services/device_spec_lookup_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/smooth_radial_gauge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const powerChannel = MethodChannel('com.tooler.tooler/power_telemetry');
  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    DeviceSpecLookupService().mockFetcher = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(powerChannel, null);
  });

  test('DeviceSpecLookupService parses MediaWiki Infobox smartphone specs cleanly', () {
    final parsed = DeviceSpecLookupService.parseWikitextInfobox(
      title: 'Motorola Edge 40 Neo',
      summary: 'Android smartphone manufactured by Motorola Mobility.',
      sourceUrl: 'https://en.wikipedia.org/wiki/Motorola_Edge_40_Neo',
      wikitext: '''
| display = {{convert|6.55|in|mm}} P-OLED, 144 Hz
| resolution = 2400 × 1080
| soc = [[MediaTek Dimensity|MediaTek Dimensity 7030]]
| cpu = Octa-core (2×2.5 GHz & 6×2.0 GHz)
| gpu = [[Mali (processor)|Mali-G610 MC3]]
| memory = 8 / 12 GB [[LPDDR4X]]
| storage = 128 / 256 GB
| rear_camera = 50 MP (wide) + 13 MP (ultrawide)
| front_camera = 32 MP
| battery = 5000 mAh
''',
    );

    expect(parsed, isNotNull);
    expect(parsed!.title, 'Motorola Edge 40 Neo');
    expect(parsed.display, contains('P-OLED'));
    expect(parsed.chipset, 'MediaTek Dimensity 7030');
    expect(parsed.gpu, 'Mali-G610 MC3');
    expect(parsed.npu, 'MediaTek APU / NPU AI Core');
    expect(parsed.rearCamera, contains('50 MP'));
    expect(parsed.frontCamera, '32 MP');
    expect(parsed.battery, '5000 mAh');

    // Multiline infobox camera & display list parsing
    final multiline = DeviceSpecLookupService.parseWikitextInfobox(
      title: 'Test Flagship 5G',
      summary: 'A flagship Android smartphone.',
      sourceUrl: 'https://en.wikipedia.org/wiki/Test_Flagship_5G',
      wikitext: '''
| display = 6.78 in AMOLED<br>
144 Hz, HDR10+, Wide Color
| resolution = 1260 × 2800 px (453 ppi)
| soc = Qualcomm Snapdragon 8 Elite
| camera =
* 50 MP, f/1.6, OIS
* 50 MP (ultrawide)
| front_camera = 32 MP, f/2.0
''',
    );
    expect(multiline, isNotNull);
    expect(multiline!.display, contains('144 Hz'));
    expect(multiline.resolution, contains('453 ppi'));
    expect(multiline.npu, 'Qualcomm Hexagon NPU');
    expect(multiline.rearCamera, contains('50 MP, f/1.6, OIS'));
    expect(multiline.rearCamera, contains('ultrawide'));
  });

  testWidgets(
      'PowerScreen puts unboxed voltage SmoothRadialGauge at top with amps, watts, and brick container above brand and battery cards, and opens Battery Health & Device Specs hover sheets',
      (WidgetTester tester) async {
    DeviceSpecLookupService().mockFetcher = (brand, model) async =>
        const OnlineDeviceSpecs(
          title: 'Motorola Edge 40 Neo',
          summary: 'The Motorola Edge 40 Neo is a 5G Android smartphone with P-OLED 144Hz display.',
          sourceUrl: 'https://en.wikipedia.org/wiki/Motorola_Edge_40_Neo',
          display: '6.55 in P-OLED, 144Hz',
          chipset: 'MediaTek Dimensity 7030',
          cpu: 'Octa-core 2.5 GHz',
          gpu: 'Mali-G610 MC3',
          memory: '12 GB RAM',
          storage: '256 GB UFS',
          rearCamera: '50 MP + 13 MP',
          frontCamera: '32 MP',
          battery: '5000 mAh 68W',
        );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(powerChannel, (MethodCall call) async {
      if (call.method == 'getPowerTelemetry') {
        return <String, dynamic>{
          'brand': 'MOTOROLA',
          'model': 'EDGE 40 NEO',
          'percentage': 100,
          'isCharging': true,
          'isFull': true,
          'plugType': 'AC',
          'voltageV': 4.47,
          'temperatureC': 38.0,
          'health': 'Good',
          'technology': 'Li-poly',
          'capacityMah': 5000,
          'currentCapacityMah': 4720,
          'capacityLossMah': 280,
          'capacitySource': 'Kernel BMS Fuel Gauge',
          'batteryChemistry': 'Li-Polymer (Li-poly)',
          'batteryHealthPercent': 94,
          'cycleCount': 142,
          'claimedCycles': 800,
          'cyclesRemaining': 658,
          'currentMa': 270.0,
          'deliveredWatts': 1.2,
          'chargingMode': 'TRICKLE FLOAT PROTECTION',
          'nativeChargeTimeMs': -1,
          'maxSupportedWatts': 68,
          'fastChargeProtocol': 'TurboPower 68W',
          'isDualCell': true,
          'chargerBrand': 'MOTOROLA',
          'chargerProtocol': 'TurboPower 68W',
          'chargerTechnology': 'TurboPower 68W (OEM Authentic)',
          'isOemConfirmed': true,
          'negotiatedChargerWatts': 68,
          'brickSource': 'Hardware V×I Negotiation',
          'cableMaxWatts': 100,
        };
      }
      if (call.method == 'getDeviceHardwareSpecs') {
        return <String, dynamic>{
          'screenSizeInches': '6.55"',
          'resolution': '1080 × 2400 px',
          'density': '402 dpi (xxhdpi)',
          'refreshRate': 'Up to 144Hz (144/120/90/60Hz • Active 120Hz)',
          'hdrWideColor': 'HDR10+ • Wide Color (DCI-P3)',
          'backCamera': '50 MP f/1.8, OIS + 13 MP f/2.2',
          'frontCamera': '32 MP f/2.4',
          'ramSummary': '12 GB RAM (11.2 GB total • 4.1 GB free)',
          'storageSummary': '256 GB Total • 118.4 GB Free',
          'chipset': 'MediaTek Dimensity 7030 (6nm)',
          'cpu': '8 Cores (2×2.50 GHz + 6×2.00 GHz)',
          'gpu': 'ARM Mali-G610 MC3',
          'npuTpu': 'MediaTek APU 550 AI NPU (Android NNAPI)',
          'androidVersion': '15 (API 35)',
        };
      }
      return null;
    });

    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: PowerScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 200));

    // Unboxed top voltage gauge
    final gaugeFinder = find.byType(SmoothRadialGauge);
    expect(gaugeFinder, findsOneWidget);
    final gauge = tester.widget<SmoothRadialGauge>(gaugeFinder);
    expect(gauge.size, 264.0);
    expect(gauge.smoothDamping, isTrue);

    expect(find.text('4.47'), findsOneWidget);
    expect(find.text('V'), findsOneWidget);

    // Removed legacy words and safety/delivering captions from the top gauge section
    expect(find.text('CHARGING OUTPUT'), findsNothing);
    expect(find.text('POWER OUTPUT'), findsNothing);
    expect(find.text('FLOAT TRICKLE PROTECTION'), findsNothing);
    expect(find.textContaining('Delivering'), findsNothing);
    expect(find.textContaining('Current safely throttled'), findsNothing);

    // Ampere, Watt, and Charging Brick container
    expect(find.text('0.27'), findsOneWidget);
    expect(find.text('Ampere'), findsOneWidget);
    expect(find.text('1.2'), findsOneWidget);
    expect(find.text('Watt'), findsOneWidget);
    expect(find.text('68W'), findsOneWidget);
    expect(find.text('Brick • TurboPower'), findsOneWidget);

    // Brand and mAh / % sections below
    expect(find.text('MOTOROLA • EDGE 40 NEO'), findsOneWidget);
    expect(find.text('5,000'), findsOneWidget);
    expect(find.text('mAh'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    // Verify top-to-bottom vertical ordering
    final gaugeY = tester.getTopLeft(gaugeFinder).dy;
    final brickY = tester.getTopLeft(find.text('68W')).dy;
    final brandY = tester.getTopLeft(find.text('MOTOROLA • EDGE 40 NEO')).dy;
    final mahY = tester.getTopLeft(find.text('5,000')).dy;

    expect(gaugeY, lessThan(brickY));
    expect(brickY, lessThan(brandY));
    expect(brandY, lessThan(mahY));

    // Tap mAh container -> opens Battery Capacity & Cycles hover sheet with half-circle gauge
    await tester.tap(find.byKey(const ValueKey('power_capacity_card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey('power_battery_health_sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('power_half_circle_gauge')),
      findsOneWidget,
    );
    expect(find.text('94%'), findsOneWidget);
    expect(find.text('BATTERY HEALTH'), findsOneWidget);
    expect(find.text('Li-Poly'), findsOneWidget);
    expect(find.text('Li-Ion'), findsOneWidget);
    expect(find.text('Silicon-Carbon'), findsOneWidget);
    expect(find.text('Li-Polymer (Li-poly)'), findsWidgets);
    expect(find.text('5,000 mAh'), findsOneWidget);
    expect(find.text('4,720 mAh'), findsOneWidget);
    expect(find.text('142 / 800 Cycles'), findsOneWidget);
    expect(find.text('142'), findsOneWidget);
    expect(find.text('800'), findsOneWidget);
    expect(find.text('658 cycles'), findsWidgets);

    // Close Battery Health hover dialog
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pump(const Duration(milliseconds: 280));

    // Tap Brand header -> opens Full Device Specs + Internet Datasheet hover sheet
    await tester.tap(find.byKey(const ValueKey('power_brand_card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      find.byKey(const ValueKey('power_device_specs_sheet')),
      findsOneWidget,
    );
    expect(find.text('6.55"'), findsOneWidget);
    expect(find.text('1080 × 2400 px'), findsOneWidget);
    expect(find.text('402 dpi (xxhdpi)'), findsOneWidget);
    expect(find.text('HDR10+ • Wide Color (DCI-P3)'), findsOneWidget);
    expect(find.text('50 MP f/1.8, OIS + 13 MP f/2.2'), findsOneWidget);
    expect(find.text('32 MP f/2.4'), findsWidgets);
    expect(find.text('256 GB Total • 118.4 GB Free'), findsOneWidget);
    expect(find.text('MediaTek Dimensity 7030 (6nm)'), findsWidgets);
    expect(find.text('ARM Mali-G610 MC3'), findsOneWidget);
    expect(find.text('MediaTek APU 550 AI NPU (Android NNAPI)'), findsOneWidget);
    expect(find.text('Internet Datasheet • Motorola Edge 40 Neo'), findsOneWidget);

    // Clean teardown before disposing timer/ticker
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
