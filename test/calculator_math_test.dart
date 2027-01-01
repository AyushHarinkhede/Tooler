import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/calculator_screen.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/utils/calculator_math.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SosService().resetCacheForTest();
  });

  group('CalculatorMath percentage & arithmetic backend', () {
    test('matches Google Calculator percentage semantics', () {
      expect(CalculatorMath.evaluateExpression('1900-50%'), '950');
      expect(CalculatorMath.evaluateExpression('1,900-50%'), '950');
      expect(CalculatorMath.evaluateExpression('1900+50%'), '2850');
      expect(CalculatorMath.evaluateExpression('1000+18%'), '1180');
      expect(CalculatorMath.evaluateExpression('1000-18%'), '820');
      expect(CalculatorMath.evaluateExpression('2000-10%-10%'), '1620');
      expect(CalculatorMath.evaluateExpression('500+10%+20%'), '660');
      expect(CalculatorMath.evaluateExpression('50%'), '0.5');
      expect(CalculatorMath.evaluateExpression('200×50%'), '100');
      expect(CalculatorMath.evaluateExpression('200÷50%'), '400');
      expect(CalculatorMath.evaluateExpression('100+2×50%'), '101');
      expect(CalculatorMath.evaluateExpression('100+10%×2'), '100.2');
      expect(CalculatorMath.evaluateExpression('(100+50)-10%'), '135');
      expect(CalculatorMath.evaluateExpression('100-(50%)'), '99.5');
      expect(CalculatorMath.evaluateExpression('50%+50%'), '0.75');
      expect(CalculatorMath.evaluateExpression('50%+10'), '10.5');
      expect(CalculatorMath.evaluateExpression('200%-100%'), '0');
      expect(CalculatorMath.evaluateExpression('100-50%%'), '99.5');
      expect(CalculatorMath.evaluateExpression('50%^2'), '0.25');
      expect(
        double.parse(CalculatorMath.evaluateExpression('2^50%')!),
        closeTo(1.4142135624, 1e-8),
      );
      expect(CalculatorMath.evaluateExpression('50%2'), '1');
      expect(CalculatorMath.tryEvaluateSearch('1900-50%')?.answer, '950');
    });

    test('handles precision, scientific notation, trig, factorials, and errors cleanly', () {
      expect(CalculatorMath.evaluateExpression('0.1+0.2'), '0.3');
      expect(CalculatorMath.evaluateExpression('1e-5+1e-5'), '0.00002');
      expect(CalculatorMath.evaluateExpression('1.5e+3+500'), '2000');
      expect(CalculatorMath.evaluateExpression('1÷1000000000'), '0.000000001');
      expect(CalculatorMath.evaluateExpression('1÷10000000000'), '1e-10');
      expect(
        double.parse(CalculatorMath.evaluateExpression('e+1')!),
        closeTo(3.7182818285, 1e-8),
      );
      expect(
        double.parse(CalculatorMath.evaluateExpression('2e')!),
        closeTo(5.4365636569, 1e-8),
      );
      expect(CalculatorMath.evaluateExpression('sin(180)'), '0');
      expect(CalculatorMath.evaluateExpression('cos(90)'), '0');
      expect(CalculatorMath.evaluateExpression('tan(90)'), 'Error');
      expect(CalculatorMath.evaluateExpression('asin(2)'), 'Error');
      expect(CalculatorMath.evaluateExpression('sqrt(-4)'), 'Error');
      expect(CalculatorMath.evaluateExpression('5÷0'), 'Cannot divide by 0');
      expect(CalculatorMath.evaluateExpression('0!'), '1');
      expect(CalculatorMath.evaluateExpression('5!'), '120');
      expect(CalculatorMath.evaluateExpression('3.5!'), 'Error');
      expect(CalculatorMath.evaluateExpression('2^3^2'), '512');
      expect(CalculatorMath.evaluateExpression('-2^2'), '-4');
      expect(CalculatorMath.evaluateExpression('(2+3)(4+5)'), '45');
      expect(CalculatorMath.evaluateExpression('1900−50%'), '950');
      expect(CalculatorMath.evaluateExpression('0×-5'), '0');
    });
  });

  group('Region-aware & expanded Calculator Easter eggs', () {
    test('detects India vs outside India region accurately', () {
      expect(
        CalculatorMath.isIndiaRegion(
          countryCode: 'IN',
          localeName: 'en_US',
          timeZoneOffset: const Duration(hours: -5),
        ),
        isTrue,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          countryCode: 'US',
          localeName: 'en_IN',
          timeZoneOffset: const Duration(hours: 5, minutes: 30),
        ),
        isFalse,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          localeName: 'en_IN',
          timeZoneOffset: const Duration(hours: 0),
        ),
        isTrue,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          localeName: 'en_US',
          timeZoneOffset: const Duration(hours: 5, minutes: 30),
        ),
        isTrue,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          localeName: 'en_US',
          timeZoneOffset: const Duration(hours: -5),
        ),
        isFalse,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          localeName: 'pt_PT',
          timeZoneOffset: Duration.zero,
        ),
        isFalse,
      );
      expect(
        CalculatorMath.isIndiaRegion(
          localeName: 'si_LK',
          timeZoneOffset: const Duration(hours: 5, minutes: 30),
        ),
        isFalse,
      );
    });

    test('maps 7 and 18 differently for India vs outside India', () {
      expect(CalculatorMath.detectEasterEgg('14-7=', '7', isIndia: true), 'Thala #7 for a reason');
      expect(CalculatorMath.detectEasterEgg('9+9=', '18', isIndia: true), 'King Kohli #18');
      expect(CalculatorMath.detectEasterEgg('5+5=', '10', isIndia: true), 'God of Cricket #10');
      expect(CalculatorMath.detectEasterEgg('40+5=', '45', isIndia: true), 'Hitman #45 • Ro-Hit!');
      expect(CalculatorMath.detectEasterEgg('1947=', '1947', isIndia: true), 'Jai Hind • 1947');

      expect(CalculatorMath.detectEasterEgg('14-7=', '7', isIndia: false), 'CR7 • Siuuu!');
      expect(CalculatorMath.detectEasterEgg('9+9=', '18', isIndia: false), 'Lionel Messi • G.O.A.T.');
      expect(CalculatorMath.detectEasterEgg('5+5=', '10', isIndia: false), 'The Iconic #10');
      expect(CalculatorMath.detectEasterEgg('200=', '200', isIndia: false), 'HTTP 200: All OK');
    });

    test('includes math, tech, and preserved classic Easter eggs', () {
      expect(CalculatorMath.detectEasterEgg('1+', '1', isIndia: true), 'Never Settle');
      expect(CalculatorMath.detectEasterEgg('0÷0', 'Ask your ChatBot', isIndia: true), isNull);
      expect(CalculatorMath.detectEasterEgg('1729=', '1729', isIndia: true), 'Ramanujan Number');
      expect(CalculatorMath.detectEasterEgg('6174=', '6174', isIndia: false), "Kaprekar's Constant");
      expect(CalculatorMath.detectEasterEgg('1024=', '1024', isIndia: false), '1 Kilobyte');
      expect(CalculatorMath.detectEasterEgg('404=', '404', isIndia: false), 'Error 404: Not Found');
      expect(CalculatorMath.detectEasterEgg('1337=', '1337', isIndia: false), 'Elite Hacker');
      expect(CalculatorMath.detectEasterEgg('3000=', '3000', isIndia: true), 'I love you 3000');
      expect(CalculatorMath.detectEasterEgg('3.14159=', '3.14159', isIndia: true), 'Pi Day');
      expect(CalculatorMath.detectEasterEgg('0=', '0', isIndia: true), 'Nothing');
    });
  });

  group('CalculatorScreen backend integration', () {
    Future<void> tapKey(WidgetTester tester, String label) async {
      await tester.tap(find.byKey(ValueKey<String>('calc_key_$label')));
      await tester.pump(const Duration(milliseconds: 30));
    }

    testWidgets('1900-50% evaluates to 950 and ± toggles binary sign cleanly',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(home: CalculatorScreen(theme: testTheme)));
      await tester.pumpAndSettle();

      for (final k in ['1', '9', '0', '0', '-', '5', '0', '%']) {
        await tapKey(tester, k);
      }
      await tester.pumpAndSettle();
      expect(find.text('= 950'), findsOneWidget);

      await tapKey(tester, '=');
      await tester.pumpAndSettle();
      expect(find.text('1900-50% ='), findsOneWidget);

      // Binary sign toggle fix: 100-50 -> ± -> 100+50 (= 150) instead of 10050
      await tapKey(tester, 'C');
      for (final k in ['1', '0', '0', '-', '5', '0', '±']) {
        await tapKey(tester, k);
      }
      await tester.pumpAndSettle();
      expect(find.text('= 150'), findsOneWidget);
    });

    testWidgets('shows region-aware Dhoni/Kohli (IN) vs Ronaldo/Messi (US) Easter eggs',
        (WidgetTester tester) async {
      // India cached snapshot
      SharedPreferences.setMockInitialValues({
        'sos_cached_snapshot_v1': '{"countryCode":"IN","countryName":"India"}',
      });
      await tester.pumpWidget(MaterialApp(home: CalculatorScreen(theme: testTheme)));
      await tester.pumpAndSettle();

      await tapKey(tester, '1');
      await tapKey(tester, '4');
      await tapKey(tester, '-');
      await tapKey(tester, '7');
      await tapKey(tester, '=');
      await tester.pumpAndSettle();
      expect(find.text('Thala #7 for a reason'), findsOneWidget);

      await tapKey(tester, 'C');
      await tapKey(tester, '9');
      await tapKey(tester, '+');
      await tapKey(tester, '9');
      await tapKey(tester, '=');
      await tester.pumpAndSettle();
      expect(find.text('King Kohli #18'), findsOneWidget);

      // Remount with outside-India (US) cached snapshot
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      SharedPreferences.setMockInitialValues({
        'sos_cached_snapshot_v1': '{"countryCode":"US","countryName":"United States"}',
      });
      await tester.pumpWidget(MaterialApp(home: CalculatorScreen(theme: testTheme)));
      await tester.pumpAndSettle();

      await tapKey(tester, '1');
      await tapKey(tester, '4');
      await tapKey(tester, '-');
      await tapKey(tester, '7');
      await tapKey(tester, '=');
      await tester.pumpAndSettle();
      expect(find.text('CR7 • Siuuu!'), findsOneWidget);

      await tapKey(tester, 'C');
      await tapKey(tester, '9');
      await tapKey(tester, '+');
      await tapKey(tester, '9');
      await tapKey(tester, '=');
      await tester.pumpAndSettle();
      expect(find.text('Lionel Messi • G.O.A.T.'), findsOneWidget);
    });

    testWidgets('Programmer mode evaluates chained multi-operator expressions',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(home: CalculatorScreen(theme: testTheme)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Prog'));
      await tester.pumpAndSettle();

      await tapKey(tester, '5');
      await tapKey(tester, '+');
      await tapKey(tester, '3');
      await tapKey(tester, '+');
      await tapKey(tester, '2');
      await tapKey(tester, '=');
      await tester.pumpAndSettle();

      expect(find.text('1010'), findsOneWidget);
      expect(find.text('A'), findsWidgets);
    });
  });
}
