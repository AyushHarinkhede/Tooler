import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/finance_kit_screen.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/utils/finance_math.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final theme = StationeryTheme.custom(
    isDark: false,
    accent: ToolerAccent.lilac,
  );

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('FinanceMath unit tests', () {
    test('formats Indian and international currency groupings accurately', () {
      expect(FinanceMath.formatMoney(1234567.5), equals('₹12,34,567.5'));
      expect(FinanceMath.formatMoney(1000.00), equals('₹1,000'));
      expect(
        FinanceMath.formatMoney(1234567.5, currencySymbol: '\$'),
        equals('\$1,234,567.5'),
      );
      expect(FinanceMath.formatCompact(1250000), equals('₹12.50L'));
      expect(FinanceMath.formatCompact(25000000), equals('₹2.50Cr'));
      expect(
        FinanceMath.formatCompact(2500000, currencySymbol: '\$'),
        equals('\$2.50M'),
      );
    });

    test('computes exclusive and inclusive GST with CGST/SGST/IGST splits', () {
      final ex = FinanceMath.calculateGst(
        amount: 1000,
        ratePercent: 18,
        isInclusive: false,
        isInterstate: false,
      );
      expect(ex.baseAmount, closeTo(1000, 0.01));
      expect(ex.gstAmount, closeTo(180, 0.01));
      expect(ex.totalAmount, closeTo(1180, 0.01));
      expect(ex.cgst, closeTo(90, 0.01));
      expect(ex.sgst, closeTo(90, 0.01));
      expect(ex.igst, equals(0));

      final inc = FinanceMath.calculateGst(
        amount: 1180,
        ratePercent: 18,
        isInclusive: true,
        isInterstate: true,
      );
      expect(inc.baseAmount, closeTo(1000, 0.01));
      expect(inc.gstAmount, closeTo(180, 0.01));
      expect(inc.igst, closeTo(180, 0.01));
      expect(inc.cgst, equals(0));
    });

    test('computes Loan EMI, zero-interest case, and full amortization balance', () {
      final emi = FinanceMath.calculateEmi(
        principal: 100000,
        annualRatePercent: 12,
        totalMonths: 12,
      );
      expect(emi.monthlyEmi, closeTo(8884.88, 0.05));
      expect(emi.totalInterest, closeTo(6618.55, 0.5));
      expect(emi.schedule.length, equals(1));
      expect(emi.schedule.last.closingBalance, closeTo(0, 0.01));
      expect(emi.schedule.last.principalPaid, closeTo(100000, 0.01));

      final zeroRate = FinanceMath.calculateEmi(
        principal: 12000,
        annualRatePercent: 0,
        totalMonths: 12,
      );
      expect(zeroRate.monthlyEmi, closeTo(1000, 0.01));
      expect(zeroRate.totalInterest, equals(0));
    });

    test('computes SIP, Step-Up SIP, FD, and RD correctly', () {
      final sip = FinanceMath.calculateSip(
        monthlyAmount: 5000,
        annualReturnPercent: 12,
        years: 10,
      );
      expect(sip.invested, closeTo(600000, 0.01));
      expect(sip.maturityValue, greaterThan(1100000));

      final stepUp = FinanceMath.calculateSip(
        monthlyAmount: 5000,
        annualReturnPercent: 12,
        years: 10,
        annualStepUpPercent: 10,
      );
      expect(stepUp.invested, greaterThan(sip.invested));
      expect(stepUp.maturityValue, greaterThan(sip.maturityValue));

      final fd = FinanceMath.calculateFd(
        principal: 100000,
        annualRatePercent: 7,
        years: 5,
        compoundingPerYear: 4,
      );
      expect(fd.invested, equals(100000));
      expect(fd.maturityValue, closeTo(141477.82, 0.5));

      final rd = FinanceMath.calculateRd(
        monthlyDeposit: 5000,
        annualRatePercent: 7,
        totalMonths: 60,
      );
      expect(rd.invested, equals(300000));
      expect(rd.estimatedReturns, greaterThan(50000));
    });

    test('computes stacked discount with tax and split bill with round-up', () {
      final disc = FinanceMath.calculateDiscount(
        originalPrice: 2000,
        discountPercent: 20,
        extraDiscountPercent: 10,
        taxPercent: 18,
      );
      // 2000 -> 1600 -> 1440 (+18% tax = 1699.20)
      expect(disc.subtotalAfterDiscount, closeTo(1440, 0.01));
      expect(disc.totalSaved, closeTo(560, 0.01));
      expect(disc.effectiveDiscountPercent, closeTo(28, 0.01));
      expect(disc.finalPrice, closeTo(1699.20, 0.01));

      final split = FinanceMath.calculateSplitBill(
        billAmount: 1000,
        tipPercent: 10,
        peopleCount: 3,
        roundUpPerPerson: true,
      );
      // 1100 / 3 = 366.66 -> ceil = 367
      expect(split.perPerson, equals(367));
      expect(split.grandTotal, equals(1101));
      expect(split.roundUpDifference, closeTo(1, 0.01));
    });
  });

  group('FinanceKitScreen widget tests', () {
    testWidgets('navigates all 5 tabs, switches currency, updates split bill, and copies summary',
        (WidgetTester tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map?)?['text']?.toString();
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FinanceKitScreen(theme: theme)),
        ),
      );
      await tester.pumpAndSettle();

      // Default tab: GST (1000 + 18% = ₹1,180)
      expect(find.text('₹1,180'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance_copy_btn')));
      await tester.pump();
      expect(copiedText, contains('GST Summary'));

      // Switch currency to $
      await tester.tap(find.byKey(const ValueKey('finance_currency_\$')));
      await tester.pumpAndSettle();
      expect(find.text('\$1,180'), findsOneWidget);

      // EMI tab + expand yearly schedule
      await tester.tap(find.byKey(const ValueKey('finance_tab_emi')));
      await tester.pumpAndSettle();
      expect(find.text('Monthly EMI'), findsOneWidget);
      expect(find.textContaining('Yearly Amortization'), findsOneWidget);

      // SIP / FD / RD tab
      await tester.tap(find.byKey(const ValueKey('finance_tab_invest')));
      await tester.pumpAndSettle();
      expect(find.text('SIP Maturity Value'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance_invest_fd')));
      await tester.pumpAndSettle();
      expect(find.text('FD Maturity Value'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance_invest_rd')));
      await tester.pumpAndSettle();
      expect(find.text('RD Maturity Value'), findsOneWidget);

      // Discount tab
      final discountTab = find.byKey(const ValueKey('finance_tab_discount'));
      await tester.ensureVisible(discountTab);
      await tester.tap(discountTab);
      await tester.pumpAndSettle();
      expect(find.text('You Pay'), findsOneWidget);
      expect(find.text('You Save'), findsOneWidget);

      // Split Bill tab (1850 + 10% = 2035 / 4 = 508.75 -> tap + -> 5 people = 407)
      final splitTab = find.byKey(const ValueKey('finance_tab_split'));
      await tester.ensureVisible(splitTab);
      await tester.tap(splitTab);
      await tester.pumpAndSettle();
      expect(find.text('\$508.75'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('finance_split_plus_btn')));
      await tester.pumpAndSettle();
      expect(find.text('\$407'), findsOneWidget);
    });
  });
}
