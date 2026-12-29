import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/alarm_screen.dart';
import 'package:tooler/screens/widget_settings_screen.dart';
import 'package:tooler/services/widget_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/tooler_clock_widget_preview.dart';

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
    WidgetService().resetForTest();
  });

  testWidgets(
      'Clock dial painter contains zero AUTOMATIC or QUARTZ words (expressed via second hand motion only)',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScreen(
          theme: darkTheme,
          nowProvider: () => DateTime(2026, 12, 4, 10, 15, 30, 500),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('AUTOMATIC'), findsNothing);
    expect(find.text('QUARTZ'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'WidgetSettingsScreen supports Clock widget with Full Circular vs Number Clock toggle and Day/Date -> Weather -> Steps toggles',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: WidgetSettingsScreen(theme: darkTheme),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // Scroll to Clock option and tap it
    final clockChoice = find.text('Clock');
    await tester.ensureVisible(clockChoice);
    await tester.tap(clockChoice);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    // Default Clock style is Full Circular -> sub-toggles hidden
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_circular')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_digital')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('clock_toggle_date')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('clock_toggle_weather')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('clock_toggle_steps')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('clock_toggle_currency')),
      findsNothing,
    );

    final mainScrollable = find.byType(Scrollable).first;
    final ctaFinder = find.text('Add');
    await tester.scrollUntilVisible(
      ctaFinder,
      250,
      scrollable: mainScrollable,
    );
    expect(ctaFinder, findsOneWidget);

    // Switch to Number Clock -> reveals Day & Date, Weather, Steps toggles & matching preview order
    final numberBtn =
        find.byKey(const ValueKey<String>('clock_style_digital_btn'));
    await tester.scrollUntilVisible(
      numberBtn,
      -250,
      scrollable: mainScrollable,
    );
    await tester.tap(numberBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    expect(WidgetService().clockStyle, 'digital');
    // Scroll back up to verify the live digital preview order
    final digitalPreview =
        find.byKey(const ValueKey<String>('clock_widget_preview_digital'));
    await tester.scrollUntilVisible(
      digitalPreview,
      -250,
      scrollable: mainScrollable,
    );
    expect(digitalPreview, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_date')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_weather')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_steps')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_currency')),
      findsOneWidget,
    );

    // Verify exact HomeScreen vertical order in preview: Date above Weather above Steps above Currency
    final dateTop = tester
        .getTopLeft(
            find.byKey(const ValueKey<String>('clock_widget_preview_date')))
        .dy;
    final weatherTop = tester
        .getTopLeft(
            find.byKey(const ValueKey<String>('clock_widget_preview_weather')))
        .dy;
    final stepsTop = tester
        .getTopLeft(
            find.byKey(const ValueKey<String>('clock_widget_preview_steps')))
        .dy;
    final currencyTop = tester
        .getTopLeft(
            find.byKey(const ValueKey<String>('clock_widget_preview_currency')))
        .dy;
    expect(dateTop, lessThan(weatherTop));
    expect(weatherTop, lessThan(stepsTop));
    expect(stepsTop, lessThan(currencyTop));

    // Verify each of the 4 switches toggles independently and updates persistence + preview
    final dateSwitch = find.byKey(const ValueKey<String>('clock_toggle_date'));
    await tester.scrollUntilVisible(
      dateSwitch,
      250,
      scrollable: mainScrollable,
    );
    await tester.ensureVisible(dateSwitch);
    await tester.pump();
    await tester.tap(dateSwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowDate, isFalse);

    final weatherSwitch =
        find.byKey(const ValueKey<String>('clock_toggle_weather'));
    await tester.scrollUntilVisible(
      weatherSwitch,
      150,
      scrollable: mainScrollable,
    );
    await tester.ensureVisible(weatherSwitch);
    await tester.pump();
    await tester.tap(weatherSwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowWeather, isFalse);

    final stepsSwitch = find.byKey(const ValueKey<String>('clock_toggle_steps'));
    await tester.scrollUntilVisible(
      stepsSwitch,
      150,
      scrollable: mainScrollable,
    );
    await tester.tap(stepsSwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowSteps, isFalse);

    final currencySwitch =
        find.byKey(const ValueKey<String>('clock_toggle_currency'));
    await tester.scrollUntilVisible(
      currencySwitch,
      150,
      scrollable: mainScrollable,
    );
    await tester.tap(currencySwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowCurrency, isFalse);

    // Scroll back up to preview and confirm Date, Weather, Steps & Currency rows are all hidden
    await tester.scrollUntilVisible(
      digitalPreview,
      -250,
      scrollable: mainScrollable,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_date')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_weather')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_steps')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_currency')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'ToolerClockWidgetSheet lets user toggle Full Circular vs Number directly from Clock section and pin widget',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fixedNow = DateTime(2026, 12, 4, 6, 30, 12);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => ToolerClockWidgetSheet.show(
                ctx,
                theme: darkTheme,
                nowProvider: () => fixedNow,
              ),
              child: const Text('Open Clock Widget'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Clock Widget'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey<String>('clock_widget_hover_sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_circular')),
      findsOneWidget,
    );

    // Toggle to Number Clock inside the sheet
    await tester.tap(
      find.byKey(const ValueKey<String>('clock_style_digital_btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    expect(find.text('Friday • 04 December 2026'), findsOneWidget);
    expect(find.text('06:30'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_weather')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_steps')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('clock_widget_preview_currency')),
      findsOneWidget,
    );

    // Close sheet cleanly
    await tester.tap(
      find.byKey(const ValueKey<String>('clock_widget_sheet_close_btn')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    expect(
      find.byKey(const ValueKey<String>('clock_widget_hover_sheet')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Circular Clock edit controls toggle Roman/numbers/dots, Day/Date windows, 12&6 position, and Day/Night phase',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final fixedNow = DateTime(2026, 12, 28, 21, 15, 0);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => ToolerClockWidgetSheet.show(
                ctx,
                theme: darkTheme,
                nowProvider: () => fixedNow,
              ),
              child: const Text('Open Clock Dial'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Clock Dial'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey<String>('clock_circular_edit_panel')),
      findsOneWidget,
    );
    // Position picker hidden until Day or Date window is enabled
    expect(find.byKey(const ValueKey<String>('clock_pos_3oclock_btn')), findsNothing);

    final romanBtn = find.byKey(const ValueKey<String>('clock_marker_roman_btn'));
    await tester.ensureVisible(romanBtn);
    await tester.tap(romanBtn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(WidgetService().clockDialMarkers, 'roman');

    final numBtn = find.byKey(const ValueKey<String>('clock_marker_numbers_btn'));
    await tester.ensureVisible(numBtn);
    await tester.tap(numBtn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(WidgetService().clockDialMarkers, 'numbers');

    final dotsBtn = find.byKey(const ValueKey<String>('clock_marker_dots_btn'));
    await tester.ensureVisible(dotsBtn);
    await tester.tap(dotsBtn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(WidgetService().clockDialMarkers, 'dots');

    final daySwitch = find.byKey(const ValueKey<String>('clock_toggle_day_window'));
    await tester.ensureVisible(daySwitch);
    await tester.tap(daySwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowDayWindow, isTrue);

    final dateSwitch = find.byKey(const ValueKey<String>('clock_toggle_date_window'));
    await tester.ensureVisible(dateSwitch);
    await tester.tap(dateSwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowDateWindow, isTrue);

    // Position picker now appears
    final pos126 = find.byKey(const ValueKey<String>('clock_pos_12_6_btn'));
    await tester.ensureVisible(pos126);
    await tester.tap(pos126);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockWindowPosition, '12_6');

    final phaseSwitch =
        find.byKey(const ValueKey<String>('clock_toggle_day_night_phase'));
    await tester.ensureVisible(phaseSwitch);
    await tester.tap(phaseSwitch);
    await tester.pump(const Duration(milliseconds: 120));
    expect(WidgetService().clockShowDayNightPhase, isTrue);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('WidgetService persists Clock widget toggles and circular dial prefs across reload', () async {
    final theme = darkTheme;
    await WidgetService().saveConfig(
      theme: theme,
      selectedRatio: 'clock',
      clockStyle: 'digital',
      clockShowDate: true,
      clockShowWeather: false,
      clockShowSteps: true,
      clockDialMarkers: 'roman',
      clockShowDayWindow: true,
      clockShowDateWindow: true,
      clockWindowPosition: '12_6',
      clockShowDayNightPhase: true,
    );

    WidgetService().resetForTest();
    expect(WidgetService().clockStyle, 'circular');
    expect(WidgetService().clockDialMarkers, 'ticks');
    expect(WidgetService().clockShowDayWindow, isFalse);
    expect(WidgetService().clockShowDateWindow, isFalse);
    expect(WidgetService().clockWindowPosition, '3oclock');
    expect(WidgetService().clockShowDayNightPhase, isFalse);

    await WidgetService().loadPrefs();
    expect(WidgetService().selectedRatio, 'clock');
    expect(WidgetService().clockStyle, 'digital');
    expect(WidgetService().clockShowDate, isTrue);
    expect(WidgetService().clockShowWeather, isFalse);
    expect(WidgetService().clockShowSteps, isTrue);
    expect(WidgetService().clockDialMarkers, 'roman');
    expect(WidgetService().clockShowDayWindow, isTrue);
    expect(WidgetService().clockShowDateWindow, isTrue);
    expect(WidgetService().clockWindowPosition, '12_6');
    expect(WidgetService().clockShowDayNightPhase, isTrue);

    await WidgetService().saveConfig(
      theme: theme,
      selectedRatio: 'clock',
      colorMode: 'system',
      colorModeRatio: 'clock',
      powerShowTemp: false,
      powerShowVoltage: true,
      powerShowStatus: false,
    );
    WidgetService().resetForTest();
    await WidgetService().loadPrefs();
    expect(WidgetService().colorModeFor('clock'), 'system');
    expect(WidgetService().colorModeFor('steps'), 'app');
    expect(WidgetService().colorModeFor('power'), 'app');
    expect(WidgetService().powerShowTemp, isFalse);
    expect(WidgetService().powerShowVoltage, isTrue);
    expect(WidgetService().powerShowStatus, isFalse);
  });
}
