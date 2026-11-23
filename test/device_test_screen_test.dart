import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tooler/screens/device_test_screen.dart';
import 'package:tooler/services/device_test_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel('com.tooler.tooler/device_test');
  const eventChannel = EventChannel('com.tooler.tooler/device_test_events');
  const eventMethodChannel = MethodChannel('com.tooler.tooler/device_test_events');

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventMethodChannel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventMethodChannel, null);
  });

  Future<void> emitSensorEvent(
    WidgetTester tester,
    Map<String, dynamic> event,
  ) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      eventChannel.name,
      const StandardMethodCodec().encodeSuccessEnvelope(event),
      (_) {},
    );
    await tester.pump();
  }

  test('DeviceTestService data models parse hardware payloads accurately', () {
    final caps = DeviceCapabilities.fromMap({
      'activeRefreshHz': 120,
      'supportedRefreshHz': [60, 90, 120],
      'resolution': '1080 × 2400',
      'hasFlash': true,
      'backCameraCount': 2,
      'frontCameraCount': 1,
      'hasEarpiece': true,
      'hasVibrator': true,
      'hasAmplitudeControl': true,
      'hasFingerprint': true,
      'hasFaceHardware': false,
      'isFoldable': true,
      'hasNfc': true,
      'hasIr': false,
      'hasAmbientTemp': false,
      'hasLightSensor': true,
      'hasGyro': true,
      'hasAccel': true,
    });

    expect(caps.activeRefreshHz, 120);
    expect(caps.supportedRefreshHz, [60, 90, 120]);
    expect(caps.isFoldable, isTrue);
    expect(caps.hasNfc, isTrue);
    expect(caps.hasIr, isFalse);

    final audit = SensorAuditItem.fromMap({
      'id': 'nfc',
      'name': 'NFC',
      'category': 'Connectivity',
      'available': true,
      'working': true,
      'verifiedLive': true,
      'detail': 'NFC adapter enabled & ready',
    });
    expect(audit.id, 'nfc');
    expect(audit.available, isTrue);
    expect(audit.working, isTrue);
  });

  testWidgets(
      'DeviceTestScreen hides foldable section on standard phones, runs speaker/flash/cam/biometric/haptics, screen tests, live gyro, and full Start sensor audit',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final recordedCalls = <String>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      recordedCalls.add(call.method);
      switch (call.method) {
        case 'getHardwareCapabilities':
          return <String, dynamic>{
            'activeRefreshHz': 120,
            'supportedRefreshHz': [60, 120],
            'resolution': '1080 × 2400',
            'hasFlash': true,
            'backCameraCount': 2,
            'frontCameraCount': 1,
            'hasEarpiece': true,
            'hasVibrator': true,
            'hasAmplitudeControl': true,
            'hasFingerprint': true,
            'hasFaceHardware': true,
            'isFoldable': false,
            'hasNfc': true,
            'hasIr': false,
            'hasAmbientTemp': false,
            'hasLightSensor': true,
            'hasGyro': true,
            'hasAccel': true,
          };
        case 'playSpeakerTone':
          final target = (call.arguments as Map)['target'] as String;
          return <String, dynamic>{
            'ok': true,
            'target': target,
            'frequencyHz': target == 'earpiece' ? 740 : 1046,
            'secondFrequencyHz': target == 'earpiece' ? 1108 : 1568,
          };
        case 'stopSpeakerTone':
          return true;
        case 'setFlashMode':
          final mode = (call.arguments as Map)['mode'] as String;
          return <String, dynamic>{'ok': true, 'mode': mode};
        case 'openCameraPreview':
          final facing = (call.arguments as Map)['facing'] as String;
          return <String, dynamic>{
            'ok': false,
            'facing': facing,
            'textureId': -1,
            'sensorMp': facing == 'back' ? '50.0 MP' : '32.0 MP',
            'error': 'Camera preview verified cleanly in test harness ($facing)',
          };
        case 'closeCameraPreview':
          return true;
        case 'testBiometric':
          final kind = (call.arguments as Map)['kind'] as String;
          return <String, dynamic>{
            'ok': true,
            'available': true,
            'enrolled': true,
            'passed': true,
            'detail': '$kind hardware verified cleanly',
          };
        case 'testVibration':
          final pattern = (call.arguments as Map)['pattern'] as String;
          return <String, dynamic>{
            'ok': true,
            'hasVibrator': true,
            'hasAmplitudeControl': true,
            'pattern': pattern,
            'detail': 'Haptic pulse triggered ($pattern)',
          };
        case 'startLiveSensorStream':
          final kind = (call.arguments as Map)['kind'] as String;
          return <String, dynamic>{
            'ok': true,
            'sensorName': 'Bosch $kind Sensor',
          };
        case 'stopLiveSensorStream':
          return true;
        case 'stopAll':
          return true;
        case 'runFullSensorAudit':
          return <Map<String, dynamic>>[
            {
              'id': 'gyro',
              'name': 'Gyroscope',
              'category': 'Motion',
              'available': true,
              'working': true,
              'verifiedLive': true,
              'detail': 'Bosch BMI260 • Active',
            },
            {
              'id': 'accel',
              'name': 'Accelerometer',
              'category': 'Motion',
              'available': true,
              'working': true,
              'verifiedLive': true,
              'detail': 'BMI260 Accel • Active',
            },
            {
              'id': 'gps',
              'name': 'GPS / GNSS',
              'category': 'Location',
              'available': true,
              'working': true,
              'verifiedLive': false,
              'detail': 'GPS provider enabled',
            },
            {
              'id': 'bluetooth',
              'name': 'Bluetooth / BLE',
              'category': 'Connectivity',
              'available': true,
              'working': true,
              'verifiedLive': false,
              'detail': 'BT radio ON • BLE ready',
            },
            {
              'id': 'wifi',
              'name': 'Wi-Fi Radio',
              'category': 'Connectivity',
              'available': true,
              'working': true,
              'verifiedLive': false,
              'detail': 'Wi-Fi ON',
            },
            {
              'id': 'nfc',
              'name': 'NFC',
              'category': 'Connectivity',
              'available': true,
              'working': true,
              'verifiedLive': false,
              'detail': 'NFC adapter enabled & ready',
            },
            {
              'id': 'ir',
              'name': 'IR Blaster / Sensor',
              'category': 'Hardware',
              'available': false,
              'working': false,
              'verifiedLive': false,
              'detail': 'No infrared emitter present',
            },
            {
              'id': 'temp',
              'name': 'Ambient Temperature Sensor',
              'category': 'Environment',
              'available': false,
              'working': false,
              'verifiedLive': false,
              'detail': 'No ambient air sensor • Battery thermistor: 32.5°C',
            },
            {
              'id': 'light',
              'name': 'Light Sensor',
              'category': 'Environment',
              'available': true,
              'working': true,
              'verifiedLive': true,
              'detail': '310.0 lx • Working',
            },
          ];
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: DeviceTestScreen(theme: darkTheme),
      ),
    );
    await tester.pumpAndSettle();

    // Foldable UI must stay hidden when isFoldable == false
    expect(find.byKey(const ValueKey('dt_fold_section')), findsNothing);
    expect(find.text('Test Fold Angle'), findsNothing);

    // Speakers: Main Speaker & Earpiece play random frequencies
    await tester.tap(find.byKey(const ValueKey('dt_btn_speaker_main')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1046 Hz + 1568 Hz'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dt_btn_speaker_earpiece')));
    await tester.pumpAndSettle();
    expect(find.textContaining('740 Hz + 1108 Hz'), findsOneWidget);

    // Flashlight patterns: Blink & SOS
    await tester.ensureVisible(find.byKey(const ValueKey('dt_flash_blink')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_flash_blink')));
    await tester.pumpAndSettle();
    expect(find.text('Flash mode active: BLINK'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dt_flash_sos')));
    await tester.pumpAndSettle();
    expect(find.text('Flash mode active: SOS'), findsOneWidget);

    // Camera Back modal opens & closes cleanly
    await tester.ensureVisible(find.byKey(const ValueKey('dt_btn_cam_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_btn_cam_back')));
    await tester.pumpAndSettle();
    expect(find.text('50.0 MP'), findsOneWidget);
    await tester.tap(find.text('Mark OK'));
    await tester.pumpAndSettle();
    expect(recordedCalls, contains('openCameraPreview'));
    expect(recordedCalls, contains('closeCameraPreview'));

    // Fingerprint & Face Lock biometrics
    await tester.tap(find.byKey(const ValueKey('dt_btn_fingerprint')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('fingerprint hardware verified cleanly'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('dt_btn_face')));
    await tester.pumpAndSettle();
    expect(find.textContaining('face hardware verified cleanly'), findsOneWidget);

    // Haptics motor Sweep
    await tester.ensureVisible(find.byKey(const ValueKey('dt_vib_sweep')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_vib_sweep')));
    await tester.pumpAndSettle();
    expect(find.text('Haptic pulse triggered (sweep)'), findsOneWidget);

    // Live Gyroscope sample stream
    await tester.ensureVisible(find.byKey(const ValueKey('dt_live_gyro')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_live_gyro')));
    await tester.pumpAndSettle();
    await emitSensorEvent(tester, {
      'kind': 'gyro',
      'values': [0.15, -0.42, 1.08],
      'timestampMs': 1000,
    });
    expect(find.textContaining('X: 0.15  Y: -0.42  Z: 1.08'), findsOneWidget);

    // Full Sensor Audit via Start button
    await tester.ensureVisible(find.byKey(const ValueKey('dt_start_audit_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_start_audit_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dt_audit_row_nfc')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_ir')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_temp')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_light')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_gps')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_bluetooth')), findsOneWidget);
    expect(find.byKey(const ValueKey('dt_audit_row_wifi')), findsOneWidget);
    expect(find.text('Not Present'), findsNWidgets(2));
    expect(find.text('7/7 present OK'), findsOneWidget);

    // Screen Tests: Dead Pixel tap cycle & Refresh Rate Scroll page
    await tester.ensureVisible(find.byKey(const ValueKey('dt_btn_screen_pixels')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_btn_screen_pixels')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Red (#FF0000)'), findsOneWidget);
    await tester.tapAt(const Offset(100, 100));
    await tester.pumpAndSettle();
    expect(find.textContaining('Green (#00FF00)'), findsOneWidget);
    await tester.tap(find.text('Passed'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dt_btn_screen_refresh')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Refresh Rate Scroll Test'), findsOneWidget);
    expect(find.textContaining('Claimed: 120Hz'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dt_refresh_pass_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'DeviceTestScreen reveals Foldable Hinge test ONLY when isFoldable == true',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == 'getHardwareCapabilities') {
        return <String, dynamic>{
          'activeRefreshHz': 120,
          'supportedRefreshHz': [60, 120],
          'resolution': '1812 × 2176',
          'isFoldable': true,
        };
      }
      if (call.method == 'startLiveSensorStream') {
        return <String, dynamic>{
          'ok': true,
          'sensorName': 'Fold Hinge Angle',
        };
      }
      return true;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: DeviceTestScreen(theme: darkTheme),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dt_fold_section')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('dt_btn_fold_test')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dt_btn_fold_test')));
    await tester.pumpAndSettle();

    await emitSensorEvent(tester, {
      'kind': 'hinge',
      'values': [135.5],
      'timestampMs': 2000,
    });
    expect(find.text('Angle: 135.5°'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
