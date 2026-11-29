import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tooler/screens/speed_test_screen.dart';
import 'package:tooler/services/network_speed_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel networkChannel =
      MethodChannel('com.tooler.tooler/network_speed');

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(networkChannel, null);
  });

  test('CellularTelemetry never fabricates fake Jio/5G/cell/tower defaults when empty', () {
    final empty = CellularTelemetry.fromMap(const {});
    expect(empty.carrier, 'Unavailable');
    expect(empty.simOperator, 'Unavailable');
    expect(empty.networkType, 'Unavailable');
    expect(empty.is5G, isFalse);
    expect(empty.bandName, isNull);
    expect(empty.cid, isNull);
    expect(empty.pci, isNull);
    expect(empty.tac, isNull);
    expect(empty.rsrp, isNull);
    expect(empty.timingAdvance, isNull);
    expect(empty.estimatedTowerDistanceMeters, isNull);
  });

  testWidgets('SpeedTestScreen shows Force 5G only when 5G hardware is supported, and accurate tower/carrier info',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(networkChannel, (MethodCall call) async {
      if (call.method == 'getNetworkTelemetry') {
        return <String, dynamic>{
          'connectionType': 'CELLULAR',
          'isConnected': true,
          'isVpnActive': false,
          'hasLocationPermission': true,
          'hasPhoneStatePermission': true,
          'isLocationEnabled': true,
          'capabilities': {
            'supportsCellular': true,
            'supports5G': true,
            'supports4G': true,
            'supports3G': true,
            'supports2G': true,
            'maxSupportedGen': '5G',
            'lockTargetCode': 'NR_ONLY',
            'source': 'Modem RAF Bitmask',
          },
          'wifi': {'isWifiActive': false},
          'cellular': {
            'carrier': 'Airtel',
            'simOperator': 'Airtel',
            'simSlot': 'SIM 1',
            'mccMnc': '404-45',
            'isRoaming': false,
            'hasSim': true,
            'networkType': '5G NR (SA)',
            'is5G': true,
            'is4G': true,
            'is3G': false,
            'nrState': 'CONNECTED (SA)',
            'bandName': 'n78 (3500 MHz) · 640000',
            'arfcn': 640000,
            'cid': '52428801',
            'enbOrGnbId': 3200,
            'pci': 142,
            'tac': 10203,
            'rsrp': -82,
            'rsrq': -9,
            'sinr': 21.0,
            'timingAdvance': 5,
            'estimatedTowerDistanceMeters': 391,
            'distanceSource': 'Modem Timing Advance (TA=5)',
            'towerProximity': 'Near Serving Tower (~391m)',
            'neighborCellCount': 4,
          },
        };
      }
      return true;
    });

    await tester.pumpWidget(MaterialApp(home: SpeedTestScreen(theme: darkTheme)));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Force 5G'), findsOneWidget);
    expect(find.byKey(const ValueKey('mode_tile_5g')), findsOneWidget);
    expect(find.text('Airtel'), findsOneWidget);
    expect(find.text('Airtel (SIM 1)'), findsOneWidget);
    expect(find.text('404-45'), findsOneWidget);
    expect(find.text('391'), findsOneWidget);
    expect(find.text('m (via TA)'), findsOneWidget);
    expect(find.text('4 CELLS'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SpeedTestScreen hides 5G option on 4G-only device and shows Force 4G instead',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(networkChannel, (MethodCall call) async {
      if (call.method == 'getNetworkTelemetry') {
        return <String, dynamic>{
          'connectionType': 'CELLULAR',
          'isConnected': true,
          'hasLocationPermission': false,
          'hasPhoneStatePermission': true,
          'isLocationEnabled': true,
          'capabilities': {
            'supportsCellular': true,
            'supports5G': false,
            'supports4G': true,
            'supports3G': true,
            'supports2G': true,
            'maxSupportedGen': '4G',
            'lockTargetCode': 'LTE_ONLY',
            'source': 'Modem RAF Bitmask',
          },
          'wifi': {'isWifiActive': false},
          'cellular': {
            'carrier': 'Vodafone IN',
            'simOperator': 'Vi',
            'hasSim': true,
            'networkType': '4G LTE',
            'is5G': false,
            'is4G': true,
            'nrState': 'NOT SUPPORTED',
            'distanceSource': 'Grant Location Permission',
            'towerProximity': 'Location Permission Required',
            'neighborCellCount': 0,
          },
        };
      }
      return true;
    });

    await tester.pumpWidget(MaterialApp(home: SpeedTestScreen(theme: darkTheme)));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Force 5G'), findsNothing);
    expect(find.byKey(const ValueKey('mode_tile_5g')), findsNothing);
    expect(find.text('Force 4G'), findsOneWidget);
    expect(find.byKey(const ValueKey('mode_tile_4g')), findsOneWidget);
    expect(find.text('4G Only (No 5G)'), findsOneWidget);
    expect(find.text('GRANT'), findsOneWidget);
    // Must never show old fabricated fallbacks
    expect(find.text('Jio True5G'), findsNothing);
    expect(find.text('312'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SpeedTestScreen hides 5G and 4G on 3G-only device and shows Force 3G instead',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(networkChannel, (MethodCall call) async {
      if (call.method == 'getNetworkTelemetry') {
        return <String, dynamic>{
          'connectionType': 'CELLULAR',
          'isConnected': true,
          'hasLocationPermission': true,
          'hasPhoneStatePermission': true,
          'isLocationEnabled': true,
          'capabilities': {
            'supportsCellular': true,
            'supports5G': false,
            'supports4G': false,
            'supports3G': true,
            'supports2G': true,
            'maxSupportedGen': '3G',
            'lockTargetCode': 'WCDMA_ONLY',
            'source': 'Device Radio Profile',
          },
          'wifi': {'isWifiActive': false},
          'cellular': {
            'carrier': 'BSNL',
            'simOperator': 'BSNL Mobile',
            'hasSim': true,
            'networkType': '3G HSPA+',
            'is5G': false,
            'is4G': false,
            'is3G': true,
            'nrState': 'NOT SUPPORTED',
            'bandName': 'UMTS Band 1 (2100 MHz)',
            'arfcn': 10688,
            'rsrp': -91,
            'distanceSource': 'Modem TA Not Reported',
            'towerProximity': 'Good / Mid Signal (-91 dBm)',
            'neighborCellCount': 2,
          },
        };
      }
      return true;
    });

    await tester.pumpWidget(MaterialApp(home: SpeedTestScreen(theme: darkTheme)));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Force 5G'), findsNothing);
    expect(find.text('Force 4G'), findsNothing);
    expect(find.byKey(const ValueKey('mode_tile_5g')), findsNothing);
    expect(find.byKey(const ValueKey('mode_tile_4g')), findsNothing);
    expect(find.text('Force 3G'), findsOneWidget);
    expect(find.byKey(const ValueKey('mode_tile_3g')), findsOneWidget);
    expect(find.text('3G Only (No 5G)'), findsOneWidget);
    expect(find.text('UMTS Band 1 (2100 MHz)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
