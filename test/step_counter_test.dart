import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/step_counter_screen.dart';
import 'package:tooler/services/pedometer_sensor_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final theme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PedometerSensorService().resetForTest();
  });

  tearDown(() {
    PedometerSensorService().resetForTest();
  });

  test('formatDateKey and normalizeDateKey always produce zero-padded yyyy-MM-dd', () {
    expect(
      PedometerSensorService.formatDateKey(DateTime(2026, 4, 5)),
      '2026-04-05',
    );
    expect(PedometerSensorService.normalizeDateKey('2026-4-5'), '2026-04-05');
    expect(PedometerSensorService.normalizeDateKey('2026-04-05'), '2026-04-05');
    expect(
      PedometerSensorService.normalizeDateKey('2026-4-5T00:00:00.000Z'),
      '2026-04-05',
    );
    expect(PedometerSensorService.normalizeDateKey(''), isNull);
  });

  test('checkDayRollover preserves steps when upgrading unpadded date key for today', () async {
    SharedPreferences.setMockInitialValues({
      'tooler_steps_today_count_v2': 1450,
      'tooler_steps_active_seconds_v2': 980,
      'tooler_steps_last_active_date_v2': '2026-4-5',
    });

    final service = PedometerSensorService();
    service.resetForTest(todaySteps: 1450, activeSeconds: 980);

    await service.checkDayRollover(nowOverride: DateTime(2026, 4, 5, 14, 30));

    expect(service.todaySteps, 1450);
    expect(service.historyRecords, isEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('tooler_steps_last_active_date_v2'), '2026-04-05');
  });

  test('checkDayRollover archives previous day and resets steps on real date change', () async {
    SharedPreferences.setMockInitialValues({
      'tooler_steps_today_count_v2': 2400,
      'tooler_steps_active_seconds_v2': 1500,
      'tooler_steps_last_active_date_v2': '2026-04-04',
    });

    final service = PedometerSensorService();
    service.resetForTest(todaySteps: 2400, activeSeconds: 1500);

    await service.checkDayRollover(nowOverride: DateTime(2026, 4, 5, 8, 0));

    expect(service.todaySteps, 0);
    expect(service.activeSeconds, 0);
    expect(service.historyRecords.length, 1);
    expect(service.historyRecords.first.steps, 2400);
    expect(
      PedometerSensorService.formatDateKey(service.historyRecords.first.date),
      '2026-04-04',
    );
  });

  test('applyNativeTelemetry updates steps, activity state, and emits on stepStream', () async {
    final service = PedometerSensorService();
    final emitted = <int>[];
    final sub = service.stepStream.listen(emitted.add);

    service.applyNativeTelemetry({
      'todaySteps': 312,
      'activeSeconds': 210,
      'avgSpeedKmh': 4.8,
      'isHardwareSynced': true,
      'isWalking': true,
      'isVehicle': false,
      'activity': 'Brisk Walk',
    });

    await pumpEventQueue();
    await sub.cancel();

    expect(service.todaySteps, 312);
    expect(service.activeSeconds, 210);
    expect(service.currentSpeedKmh, 4.8);
    expect(service.isHardwareSynced, isTrue);
    expect(service.isWalkingNow, isTrue);
    expect(service.currentActivity, 'Brisk Walk');
    expect(emitted, contains(312));
  });

  testWidgets('StepCounterScreen renders live step dial and permission warning when denied', (tester) async {
    final service = PedometerSensorService();
    service.resetForTest(
      todaySteps: 4250,
      hasPermission: false,
      hasStepSensor: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StepCounterScreen(theme: theme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('4,250'), findsOneWidget);
    expect(
      find.textContaining('Physical activity permission required to count steps'),
      findsOneWidget,
    );

    service.applyNativeTelemetry({
      'todaySteps': 4265,
      'activeSeconds': 1800,
      'avgSpeedKmh': 4.6,
      'isHardwareSynced': true,
      'isWalking': true,
      'isVehicle': false,
      'activity': 'Walking',
    });
    await tester.pumpAndSettle();

    expect(find.text('4,265'), findsOneWidget);

    // Advance past walking inactivity timeout so no pending timers remain on teardown
    await tester.pump(const Duration(seconds: 5));
    expect(service.isWalkingNow, isFalse);
  });
}
