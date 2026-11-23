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

  test(
      'NumberInspector computes Indian & International count names, Roman, Binary, reverse parsers, bases, primes & scripts',
      () {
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
    expect(lakh.intlScaleLabel, 'Hundred Thousand');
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

    // Reverse parsers for Binary and Roman direct input
    expect(NumberInspector.tryParseBinary('101010'), BigInt.from(42));
    expect(NumberInspector.tryParseBinary('0001 1000'), BigInt.from(24));
    expect(NumberInspector.tryParseBinary('-101'), BigInt.from(-5));
    expect(NumberInspector.tryParseBinary('102'), isNull);

    expect(NumberInspector.tryParseRoman('xlii'), BigInt.from(42));
    expect(NumberInspector.tryParseRoman('MCMXCIV'), BigInt.from(1994));
    expect(NumberInspector.tryParseRoman('MMXXVI'), BigInt.from(2026));
    expect(NumberInspector.tryParseRoman('IIII'), isNull);
    expect(NumberInspector.tryParseRoman('VV'), isNull);
  });

  testWidgets(
      'NumberScreen shows Count Name -> Roman -> Binary, Lakh/Crore & Million/Billion toggle, editable Binary/Roman inputs, and View More toggle',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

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

    final inputTop =
        tester.getTopLeft(find.byKey(const ValueKey('number_input_field'))).dy;
    final countTop = tester
        .getTopLeft(find.byKey(const ValueKey('number_count_name_card')))
        .dy;
    final romanTop =
        tester.getTopLeft(find.byKey(const ValueKey('number_roman_card'))).dy;
    final binaryTop =
        tester.getTopLeft(find.byKey(const ValueKey('number_binary_card'))).dy;

    expect(countTop, greaterThan(inputTop));
    expect(romanTop, greaterThan(countTop));
    expect(binaryTop, greaterThan(romanTop));

    expect(find.text('One Lakh'), findsOneWidget);
    expect(find.text('One Hundred Thousand'), findsOneWidget);
    final binaryField = tester.widget<TextField>(
      find.byKey(const ValueKey('number_binary_input')),
    );
    expect(binaryField.controller?.text, '0001 1000 0110 1010 0000');

    // Switch to Million / Billion (International system)
    await tester.tap(find.byKey(const ValueKey('number_system_intl')));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Hundred Thousand'), findsOneWidget);

    // Extra notations collapsed until View More is tapped
    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('number_view_more_btn')),
      220,
      scrollable: mainScrollable,
    );
    await tester.tap(find.byKey(const ValueKey('number_view_more_btn')));
    await tester.pump(const Duration(milliseconds: 280));
    expect(find.text('Bases & Notations'), findsOneWidget);
    expect(find.text('Mathematical Properties'), findsOneWidget);
    expect(find.text('Scripts, Signals & Codes'), findsOneWidget);

    // User types Binary directly -> syncs Decimal & Roman
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('number_binary_input')),
      -200,
      scrollable: mainScrollable,
    );
    await tester.enterText(
      find.byKey(const ValueKey('number_binary_input')),
      '101010',
    );
    await tester.pump(const Duration(milliseconds: 120));
    final decFieldAfterBin = tester.widget<TextField>(
      find.byKey(const ValueKey('number_input_field')),
    );
    final romanFieldAfterBin = tester.widget<TextField>(
      find.byKey(const ValueKey('number_roman_input')),
    );
    expect(decFieldAfterBin.controller?.text, '42');
    expect(romanFieldAfterBin.controller?.text, 'XLII');

    // User types Roman letters directly -> syncs Decimal & Binary
    await tester.enterText(
      find.byKey(const ValueKey('number_roman_input')),
      'MCMXCIV',
    );
    await tester.pump(const Duration(milliseconds: 120));
    final decFieldAfterRoman = tester.widget<TextField>(
      find.byKey(const ValueKey('number_input_field')),
    );
    expect(decFieldAfterRoman.controller?.text, '1994');
    expect(find.textContaining('1994'), findsWidgets);
  });
}
