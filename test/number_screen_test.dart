import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tooler/screens/number_screen.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  test('NumberInspector computes Indian & International count names, Roman, Binary, bases, primes & scripts', () {
    final ten = NumberInspector.analyze(BigInt.from(10));
    expect(ten.scaleLabel, 'Tens');
    expect(ten.indianWords, 'Ten');
    expect(ten.roman, 'X');
    expect(ten.binaryRaw, '1010');

    final hundred = NumberInspector.analyze(BigInt.from(100));
    expect(hundred.scaleLabel, 'Hundred');
    expect(hundred.indianWords, 'One Hundred');
    expect(hundred.roman, 'C');
    expect(hundred.exactRootSummary, contains('√ = 10'));

    final thousand = NumberInspector.analyze(BigInt.from(1000));
    expect(thousand.scaleLabel, 'Thousand');
    expect(thousand.indianWords, 'One Thousand');
    expect(thousand.roman, 'M');
    expect(thousand.binaryRaw, '1111101000');

    final lakh = NumberInspector.analyze(BigInt.from(100000));
    expect(lakh.scaleLabel, 'Lakh');
    expect(lakh.indianFormatted, '1,00,000');
    expect(lakh.indianWords, 'One Lakh');
    expect(lakh.internationalWords, 'One Hundred Thousand');
    expect(lakh.roman, 'C\u0304');
    expect(lakh.hexadecimal, '0x186A0');
    expect(lakh.devanagari, '१,००,०००');

    final powerOfTwo = NumberInspector.analyze(BigInt.from(2048));
    expect(powerOfTwo.primeSummary, 'Composite (2¹¹)');

    final prime = NumberInspector.analyze(BigInt.from(17));
    expect(prime.primeSummary, 'Prime Number');
    expect(prime.ordinal, '17th');

    final zero = NumberInspector.analyze(BigInt.zero);
    expect(zero.indianWords, 'Zero');
    expect(zero.roman, contains('Nulla'));
  });

  testWidgets('NumberScreen shows Count Name -> Roman -> Binary -> extra notations ordered below input', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NumberScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    await tester.enterText(
      find.byKey(const ValueKey('number_input_field')),
      '100000',
    );
    await tester.pump(const Duration(milliseconds: 100));

    final inputTop = tester.getTopLeft(find.byKey(const ValueKey('number_input_field'))).dy;
    final countTop = tester.getTopLeft(find.byKey(const ValueKey('number_count_name_card'))).dy;
    final romanTop = tester.getTopLeft(find.byKey(const ValueKey('number_roman_card'))).dy;
    final binaryTop = tester.getTopLeft(find.byKey(const ValueKey('number_binary_card'))).dy;

    expect(countTop, greaterThan(inputTop));
    expect(romanTop, greaterThan(countTop));
    expect(binaryTop, greaterThan(romanTop));

    expect(find.text('One Lakh'), findsOneWidget);
    expect(find.text('One Hundred Thousand'), findsOneWidget);
    expect(find.text('0001 1000 0110 1010 0000'), findsOneWidget);
    expect(find.text('Bases & Notations'), findsOneWidget);
    expect(find.text('Mathematical Properties'), findsOneWidget);
    expect(find.text('Scripts, Signals & Codes'), findsOneWidget);
  });
}
