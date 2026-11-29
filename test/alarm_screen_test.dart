import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/alarm_screen.dart';
import 'package:tooler/screens/timer_screen.dart';
import 'package:tooler/theme/stationery_theme.dart';

Future<void> _settleUi(WidgetTester tester,
    {Duration duration = const Duration(milliseconds: 360)}) async {
  await tester.pump();
  await tester.pump(duration);
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'AlarmScreen removes duplicate inner header & long captions, places Add Alarm below clock, and opens hover pages',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Duplicate inner 'Alarm' header and fluffy captions must NOT appear
    expect(find.text('Missions, sleep cycles & wake'), findsNothing);
    expect(find.text('Interactive brain & motion wake-up challenges'),
        findsNothing);
    expect(find.textContaining('If you go to sleep now'), findsNothing);
    expect(find.text('90m REM math'), findsNothing);
    expect(find.text('One-tap alarm'), findsNothing);

    // Add Alarm button exists directly below the live clock card
    expect(find.text('Add Alarm'), findsOneWidget);

    // Zero random/default alarms are pre-set until user adds one
    expect(find.text('Active Alarms (0)'), findsOneWidget);
    expect(find.text('No alarms set'), findsOneWidget);
    expect(find.text('Morning Focus'), findsNothing);
    expect(find.text('Deep Work Sprint'), findsNothing);

    // Compact action buttons for the 3 features exist, while inline descriptions are NOT expanded
    expect(find.text('Wake-Up Missions'), findsOneWidget);
    expect(find.text('Sleep Cycle'), findsOneWidget);
    expect(find.text('Power Naps'), findsOneWidget);
    expect(find.text('Power Boost'), findsNothing);
    expect(find.text('Recommended'), findsNothing);

    // 1. Tap Wake-Up Missions -> opens Hover Page
    await tester.tap(find.text('Wake-Up Missions'));
    await _settleUi(tester);
    expect(find.text('Smooth Slide'), findsOneWidget);
    expect(find.text('Test'), findsWidgets);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await _settleUi(tester);

    // 2. Tap Sleep Cycle -> opens Sleep Cycle Calculator Hover Page
    await tester.tap(find.text('Sleep Cycle'));
    await _settleUi(tester);
    expect(find.text('Sleep Cycle Calculator'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await _settleUi(tester);

    // 3. Tap Power Naps -> opens Quick Power Naps Hover Page
    await tester.tap(find.text('Power Naps'));
    await _settleUi(tester);
    expect(find.text('Quick Power Naps'), findsOneWidget);
    expect(find.text('Power Boost'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await _settleUi(tester);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AlarmScreen supports Hover Add/Edit with wheel picker, multi-sounds, device audio import, delete button warning, and swipe-to-delete warning',
      (WidgetTester tester) async {
    const MethodChannel soundChannel =
        MethodChannel('com.tooler.tooler/native_sound');
    const MethodChannel alertsChannel =
        MethodChannel('com.tooler.tooler/alerts');
    final List<MethodCall> soundCalls = [];
    final List<MethodCall> alertCalls = [];

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      soundChannel,
      (MethodCall call) async {
        soundCalls.add(call);
        if (call.method == 'pickDeviceAudio') {
          return {
            'path': '/data/user/0/com.tooler.tooler/files/custom_alarm_sounds/wake_track.mp3',
            'name': 'wake_track',
            'fileName': 'wake_track.mp3',
          };
        }
        return true;
      },
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      alertsChannel,
      (MethodCall call) async {
        alertCalls.add(call);
        if (call.method == 'getAlertPermissionsStatus') {
          return {
            'canScheduleExactAlarms': true,
            'canUseFullScreenIntent': true,
            'canDrawOverlays': true,
            'notificationsEnabled': true,
            'batteryOptimizationIgnored': true,
            'sdkInt': 35,
          };
        }
        if (call.method == 'consumePendingMutations') {
          return {
            'dismissedOnceIds': <String>[],
            'timerActive': false,
            'timerTargetMs': 0,
            'timerLabel': '',
          };
        }
        return true;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Active Alarms (0)'), findsOneWidget);
    expect(alertCalls.any((c) => c.method == 'syncAlarms'), isTrue);

    // 1. Open Add Alarm Hover Page (below clock) and add First Alarm
    await tester.tap(find.text('Add Alarm'));
    await _settleUi(tester);

    expect(find.text('New Alarm'), findsOneWidget);
    expect(find.byType(ListWheelScrollView), findsNWidgets(2));
    expect(find.text('Classic Pulse'), findsWidgets);

    // Open sound selector tray & pick built-in + custom device audio
    await Scrollable.ensureVisible(
      tester.element(find.text('Classic Pulse').last),
      alignment: 0.4,
    );
    await _settleUi(tester);
    await tester.tap(find.text('Classic Pulse').last);
    await _settleUi(tester);
    expect(find.text('Crystal Chimes'), findsOneWidget);
    expect(find.text('Add Audio from Device'), findsOneWidget);

    // Import device audio
    await Scrollable.ensureVisible(
      tester.element(find.text('Add Audio from Device')),
      alignment: 0.3,
    );
    await _settleUi(tester);
    await tester.tap(find.text('Add Audio from Device'));
    await _settleUi(tester);

    expect(find.text('wake_track'), findsWidgets);
    expect(find.text('DEVICE'), findsOneWidget);

    // Save the first alarm
    await tester.tap(find.text('Save'));
    await _settleUi(tester);

    expect(find.text('Active Alarms (1)'), findsOneWidget);

    // Add a second alarm via Sleep Cycle hover page
    await tester.tap(find.text('Sleep Cycle'));
    await _settleUi(tester);
    await tester.tap(find.text('Recommended'));
    await _settleUi(tester);
    expect(find.text('Active Alarms (2)'), findsOneWidget);

    // 2. Tap delete button on card -> shows confirmation warning popup -> Cancel keeps it, Delete removes it
    final deleteButtons = find.byIcon(Icons.delete_outline_rounded);
    expect(deleteButtons, findsNWidgets(2));

    await Scrollable.ensureVisible(
      tester.element(deleteButtons.last),
      alignment: 0.5,
    );
    await _settleUi(tester);
    await tester.tap(deleteButtons.last);
    await _settleUi(tester);
    expect(find.text('Delete Alarm?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await _settleUi(tester);
    expect(find.text('Active Alarms (2)'), findsOneWidget);

    // 3. Swipe card horizontally -> shows red slide Delete & confirmation warning popup -> Delete removes it
    final dismissibleFinder = find.ancestor(
      of: find.byIcon(Icons.delete_outline_rounded).last,
      matching: find.byType(Dismissible),
    );
    await Scrollable.ensureVisible(
      tester.element(dismissibleFinder),
      alignment: 0.5,
    );
    await _settleUi(tester);
    await tester.drag(dismissibleFinder, const Offset(-500.0, 0.0));
    await _settleUi(tester);
    expect(find.text('Delete Alarm?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    await _settleUi(tester);
    expect(find.text('Active Alarms (1)'), findsOneWidget);

    // 4. Open Edit Alarm hover card -> has Delete Alarm button at bottom
    await Scrollable.ensureVisible(
      tester.element(find.text('Alarm').first),
      alignment: 0.3,
    );
    await _settleUi(tester);
    await tester.tap(find.text('Alarm').first);
    await _settleUi(tester);
    expect(find.text('Edit Alarm'), findsOneWidget);
    await Scrollable.ensureVisible(
      tester.element(find.text('Delete Alarm')),
      alignment: 0.5,
    );
    await _settleUi(tester);
    await tester.tap(find.text('Delete Alarm'));
    await _settleUi(tester);
    expect(find.text('Delete Alarm?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await _settleUi(tester);
    expect(find.text('Active Alarms (0)'), findsOneWidget);

    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(soundChannel, null);
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(alertsChannel, null);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Legacy auto-seeded default_1 & default_2 alarms are cleaned up once, while TimerScreen schedules and cancels native alerts',
      (WidgetTester tester) async {
    const MethodChannel alertsChannel =
        MethodChannel('com.tooler.tooler/alerts');
    final List<MethodCall> alertCalls = [];

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      alertsChannel,
      (MethodCall call) async {
        alertCalls.add(call);
        if (call.method == 'consumePendingMutations') {
          return {
            'dismissedOnceIds': <String>[],
            'timerActive': false,
            'timerTargetMs': 0,
            'timerLabel': '',
          };
        }
        return true;
      },
    );

    SharedPreferences.setMockInitialValues({
      'tooler_alarms':
          '[{"id":"default_1","hour":7,"minute":0,"label":"Morning Focus","isEnabled":true,"repeatDays":[1,2,3,4,5],"mission":"math"},'
              '{"id":"default_2","hour":8,"minute":30,"label":"Deep Work Sprint","isEnabled":false,"repeatDays":[1,2,3,4,5],"mission":"shake"}]',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Active Alarms (0)'), findsOneWidget);
    expect(find.text('Morning Focus'), findsNothing);
    expect(find.text('Deep Work Sprint'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    // Verify TimerScreen schedules native alert on Start and cancels on Pause
    SharedPreferences.setMockInitialValues({});
    alertCalls.clear();
    await tester.pumpWidget(
      MaterialApp(
        home: TimerScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(alertCalls.any((c) => c.method == 'scheduleTimer'), isTrue);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(alertCalls.any((c) => c.method == 'cancelTimer'), isTrue);

    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(alertsChannel, null);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Completed Once alarms are auto-removed while repeating daily alarms stay visible whether ON or OFF',
      (WidgetTester tester) async {
    final expiredEpoch =
        DateTime.now().subtract(const Duration(minutes: 5)).millisecondsSinceEpoch;

    SharedPreferences.setMockInitialValues({
      'tooler_alarms':
          '[{"id":"once_done","hour":2,"minute":0,"label":"Completed Once","isEnabled":true,"repeatDays":[],"mission":"math","mathDifficulty":1,"shakeTarget":20,"sound":true,"vibrate":true,"snoozeMinutes":5,"soundKey":"alarm","soundTitle":"Classic Pulse","targetEpochMs":$expiredEpoch},'
              '{"id":"daily_off","hour":6,"minute":30,"label":"Daily Disabled","isEnabled":false,"repeatDays":[1,2,3,4,5,6,7],"mission":"slide","mathDifficulty":1,"shakeTarget":20,"sound":true,"vibrate":true,"snoozeMinutes":5,"soundKey":"alarm_chime","soundTitle":"Crystal Chimes"}]',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    // Expired one-time alarm auto-removed; disabled daily alarm stays intact!
    expect(find.text('Completed Once'), findsNothing);
    expect(find.text('Daily Disabled'), findsOneWidget);
    expect(find.text('Active Alarms (1)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test(
      'AnalogClockPainter uses continuous Sweep above 20% normal and Quartz detent impulse + 1Hz lock when Quartz mode active',
      () {
    final tPulse = DateTime(2026, 11, 30, 12, 0, 10, 30);
    final tMid = DateTime(2026, 11, 30, 12, 0, 10, 500);
    final sweepAngle = AnalogClockPainter.secondHandAngle(tMid, isQuartzMode: false);
    final quartzPulse = AnalogClockPainter.secondHandAngle(tPulse, isQuartzMode: true);
    final quartzAngle = AnalogClockPainter.secondHandAngle(tMid, isQuartzMode: true);

    expect(sweepAngle, closeTo(10.5 * 6.0 * math.pi / 180.0, 1e-4));
    expect(quartzPulse, greaterThan(9.0 * 6.0 * math.pi / 180.0));
    expect(quartzAngle, closeTo(10.0 * 6.0 * math.pi / 180.0, 1e-6));
    expect(sweepAngle, greaterThan(quartzAngle));
  });

  testWidgets(
      'Clock switches Sweep vs Quartz via battery/power-saver telemetry and adds swipeable World Clocks via bordered + popup',
      (WidgetTester tester) async {
    const MethodChannel powerChannel =
        MethodChannel('com.tooler.tooler/power_telemetry');
    int mockPct = 75;
    bool mockPowerSave = false;

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      powerChannel,
      (MethodCall call) async {
        if (call.method == 'getClockBatteryState') {
          return {
            'percentage': mockPct,
            'isPowerSaveMode': mockPowerSave,
            'isCharging': false,
          };
        }
        return null;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(
          theme: darkTheme,
          nowProvider: () => DateTime(2026, 11, 30, 12, 0, 15, 500),
        ),
      ),
    );
    await _settleUi(tester);

    AnalogClockPainter currentPainter() {
      final cp = tester.widgetList<CustomPaint>(find.byType(CustomPaint))
          .firstWhere((w) => w.painter is AnalogClockPainter);
      return cp.painter! as AnalogClockPainter;
    }

    // 1. 75% & normal mode -> Sweep mode (isQuartzMode == false), zero dial label text
    expect(find.text('Local Time'), findsOneWidget);
    expect(find.text('AUTOMATIC'), findsNothing);
    expect(find.text('QUARTZ'), findsNothing);
    expect(currentPainter().isQuartzMode, isFalse);

    // 1b. Clock section includes Clock Widget shortcut button -> opens compact hover sheet
    await tester.tap(find.byKey(const ValueKey('clock_widget_btn_0')));
    await _settleUi(tester);
    expect(
      find.byKey(const ValueKey<String>('clock_widget_hover_sheet')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('clock_widget_sheet_close_btn')),
    );
    await _settleUi(tester);

    // 2. Tap bordered '+' icon in upper clock card -> opens Add World Clock hover popup -> Filter option & Search Tokyo -> add & slide to Tokyo
    await tester.tap(find.byKey(const ValueKey('clock_add_world_btn_0')));
    await _settleUi(tester);
    expect(find.text('Add World Clock'), findsOneWidget);
    expect(find.text('Asia'), findsOneWidget);
    await tester.tap(find.text('Asia'));
    await _settleUi(tester, duration: const Duration(milliseconds: 120));

    await tester.enterText(find.byType(TextField).last, 'Tokyo');
    await _settleUi(tester, duration: const Duration(milliseconds: 120));
    expect(find.text('Tokyo'), findsWidgets);
    expect(find.textContaining('Japan'), findsWidgets);

    await tester.tap(find.text('Tokyo').last);
    await _settleUi(tester, duration: const Duration(milliseconds: 560));
    expect(find.byKey(const ValueKey('clock_card_Asia/Tokyo')), findsOneWidget);

    // Swipe right back to Local Time
    await tester.drag(find.byType(PageView), const Offset(500.0, 0.0));
    await _settleUi(tester, duration: const Duration(milliseconds: 560));
    expect(find.byKey(const ValueKey('clock_card_local')), findsOneWidget);

    // Tap Tokyo city pill to slide back and verify remove world clock works
    await tester.tap(find.text('Tokyo').last);
    await _settleUi(tester, duration: const Duration(milliseconds: 560));
    await tester.tap(find.byKey(const ValueKey('clock_remove_world_Asia/Tokyo')));
    await _settleUi(tester, duration: const Duration(milliseconds: 420));
    expect(find.byKey(const ValueKey('clock_card_local')), findsOneWidget);

    // 3. Battery <= 20% triggers Quartz movement; Power Saver mode also triggers Quartz even at 85%
    mockPct = 20;
    mockPowerSave = false;
    await tester.pump(const Duration(seconds: 5));
    await _settleUi(tester, duration: const Duration(milliseconds: 120));
    expect(currentPainter().isQuartzMode, isTrue);

    mockPct = 85;
    mockPowerSave = true;
    await tester.pump(const Duration(seconds: 5));
    await _settleUi(tester, duration: const Duration(milliseconds: 120));
    expect(currentPainter().isQuartzMode, isTrue);

    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(powerChannel, null);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'AlarmScreen shows Android 13-15 Display over other apps Restricted Unlock guide with App Info (⋮) and dismiss option',
      (WidgetTester tester) async {
    const MethodChannel alertsChannel =
        MethodChannel('com.tooler.tooler/alerts');
    final List<String> invokedMethods = [];

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      alertsChannel,
      (MethodCall call) async {
        invokedMethods.add(call.method);
        if (call.method == 'getAlertPermissionsStatus') {
          return {
            'canScheduleExactAlarms': true,
            'canUseFullScreenIntent': true,
            'canDrawOverlays': false,
            'notificationsEnabled': true,
            'batteryOptimizationIgnored': true,
            'isRestrictedOverlayLikely': true,
            'sdkInt': 35,
          };
        }
        if (call.method == 'consumePendingMutations') {
          return {
            'dismissedOnceIds': <String>[],
            'timerActive': false,
            'timerTargetMs': 0,
            'timerLabel': '',
          };
        }
        return true;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(theme: darkTheme),
      ),
    );
    await _settleUi(tester);

    expect(find.text('Home-App Popup (Optional)'), findsOneWidget);
    expect(find.text('UNLOCK ⋮'), findsOneWidget);

    await tester.tap(find.text('UNLOCK ⋮'));
    await _settleUi(tester);

    expect(find.text('UNLOCK DISPLAY OVER OTHER APPS'), findsOneWidget);
    expect(find.text('Fix "App was denied access"'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('overlay_unlock_step1_btn')));
    await _settleUi(tester, duration: const Duration(milliseconds: 120));
    expect(invokedMethods, contains('requestOverlayPermission'));

    await tester.tap(find.byKey(const ValueKey('overlay_unlock_step2_btn')));
    await _settleUi(tester, duration: const Duration(milliseconds: 120));
    expect(invokedMethods, contains('openAppInfoSettings'));

    invokedMethods.clear();
    await tester.tap(find.byKey(const ValueKey('overlay_unlock_step3_btn')));
    await _settleUi(tester);
    expect(invokedMethods, contains('requestOverlayPermission'));
    expect(find.text('UNLOCK DISPLAY OVER OTHER APPS'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('overlay_banner_dismiss_btn')));
    await _settleUi(tester);
    expect(find.text('Home-App Popup (Optional)'), findsNothing);

    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(alertsChannel, null);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
