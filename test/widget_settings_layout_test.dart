import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/widget_settings_screen.dart';
import 'package:tooler/services/widget_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WidgetService().resetForTest();
  });

  for (final isDark in [false, true]) {
    testWidgets(
      'WidgetSettingsScreen renders all 8 widget previews without overflow on narrow screen (isDark=$isDark)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final theme = StationeryTheme.custom(
          isDark: isDark,
          accent: ToolerAccent.lilac,
        );

        await tester.pumpWidget(
          MaterialApp(home: WidgetSettingsScreen(theme: theme)),
        );
        await tester.pump(const Duration(milliseconds: 150));

        final ratioLabels = [
          'Quick Bar',
          'Tasks & Notes',
          'Steps',
          'Tally Counter',
          'Clock',
          'Weather',
          'Battery',
          'Shortcut Icon',
        ];

        final mainScrollable = find.byType(Scrollable).first;
        Future<void> scrollToTop() async {
          final state = tester.state<ScrollableState>(mainScrollable);
          state.position.jumpTo(0);
          await tester.pump();
        }

        Future<void> tapTile(String label) async {
          await scrollToTop();
          final target = find.text(label);
          if (target.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              target,
              140,
              scrollable: mainScrollable,
            );
          }
          final lastTarget = target.last;
          await Scrollable.ensureVisible(
            tester.element(lastTarget),
            alignment: 0.5,
          );
          await tester.pump();
          await tester.tap(lastTarget);
          await tester.pump(const Duration(milliseconds: 220));
        }

        for (final label in ratioLabels) {
          await tapTile(label);
          expect(tester.takeException(), isNull, reason: 'Overflow for $label');
        }

        // Verify Battery preview card renders cleanly with full BATTERY header
        await tapTile('Battery');
        await scrollToTop();
        expect(
          find.byKey(const ValueKey<String>('battery_widget_preview_card')),
          findsOneWidget,
        );
        expect(find.text('BATTERY'), findsOneWidget);

        // Confirm Edit card appears ABOVE Widget Ratio & Type in the same frame
        final editBatteryFinder = find.text('Edit Battery');
        final ratioTitleFinder = find.text('Widget Ratio & Type');
        await scrollToTop();
        await tester.scrollUntilVisible(editBatteryFinder, 140, scrollable: mainScrollable);
        await Scrollable.ensureVisible(tester.element(editBatteryFinder), alignment: 0.05);
        await tester.pumpAndSettle();
        if (ratioTitleFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(ratioTitleFinder, 140, scrollable: mainScrollable);
          await tester.pumpAndSettle();
        }
        expect(
          tester.getTopLeft(editBatteryFinder).dy,
          lessThan(tester.getTopLeft(ratioTitleFinder).dy),
        );

        // Toggle Battery visibility switches cleanly
        for (final keyStr in const [
          'power_toggle_status',
          'power_toggle_temp',
          'power_toggle_voltage',
        ]) {
          final sw = find.byKey(ValueKey<String>(keyStr));
          await scrollToTop();
          await tester.scrollUntilVisible(sw, 140, scrollable: mainScrollable);
          await tester.ensureVisible(sw);
          await tester.pump();
          await tester.tap(sw);
          await tester.pump(const Duration(milliseconds: 120));
        }
        expect(WidgetService().powerShowStatus, isFalse);
        expect(WidgetService().powerShowTemp, isFalse);
        expect(WidgetService().powerShowVoltage, isFalse);
        await scrollToTop();
        expect(find.text('BATTERY'), findsOneWidget);

        // Verify pure ratio / Free Size subtitles and zero removed captions
        await scrollToTop();
        await tester.scrollUntilVisible(
          ratioTitleFinder,
          140,
          scrollable: mainScrollable,
        );
        final freeSizeFinder = find.text('Free Size');
        await tester.scrollUntilVisible(
          find.text('Clock').last,
          140,
          scrollable: mainScrollable,
        );
        expect(freeSizeFinder, findsNWidgets(2));
        expect(find.text('Resizable List'), findsNothing);
        expect(find.text('Fitness Pedometer'), findsNothing);
        expect(find.text('Counter & Ginti'), findsNothing);
        expect(find.text('Circular or Number'), findsNothing);
        expect(find.text('Quick Shortcut'), findsNothing);
        expect(find.text('Temp, AQI & Wind'), findsNothing);
        expect(find.byIcon(Icons.exposure_plus_1_rounded), findsNothing);

        // Switch to Tally Counter and confirm preview has no 2x2 badge
        await tapTile('Tally Counter');
        expect(find.byIcon(Icons.exposure_plus_1_rounded), findsNothing);
        expect(find.text('2×2'), findsNWidgets(2)); // Only selector subtitles (Tally & Battery)

        // Toggle Device Theme for Steps only and verify Clock stays on App Theme
        await tapTile('Steps');
        final sysChoice = find.text('Device Theme');
        await scrollToTop();
        await tester.scrollUntilVisible(
          sysChoice,
          140,
          scrollable: mainScrollable,
        );
        await Scrollable.ensureVisible(
          tester.element(sysChoice),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(sysChoice);
        await tester.pump(const Duration(milliseconds: 200));
        expect(WidgetService().colorModeFor('steps'), 'system');
        expect(WidgetService().colorModeFor('clock'), 'app');
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}
