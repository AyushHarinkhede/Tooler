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
      'WidgetSettingsScreen renders all 6 widget previews without overflow on narrow screen (isDark=$isDark)',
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
          '4 × 1 Bar',
          'Tasks & Notes',
          'Steps 3×2',
          'Tally 2×2',
          'Clock',
          '1 × 1 Icon',
        ];

        for (final label in ratioLabels) {
          final target = find.text(label).last;
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pump(const Duration(milliseconds: 220));
          expect(tester.takeException(), isNull, reason: 'Overflow for $label');
        }

        // Toggle Device System color mode while viewing Steps 3x2 to verify contrast & layout
        final stepsChip = find.text('Steps 3×2').last;
        await tester.ensureVisible(stepsChip);
        await tester.scrollUntilVisible(
          stepsChip,
          -120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, 120));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(stepsChip);
        await tester.pump(const Duration(milliseconds: 150));

        final sysChoice = find.text('Device System');
        await tester.ensureVisible(sysChoice);
        await tester.tap(sysChoice);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}
