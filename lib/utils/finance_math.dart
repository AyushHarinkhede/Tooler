import 'dart:math' as math;

/// Pure offline financial calculation engine for Tooler's Finance Kit tool.
/// Covers GST, Loan EMI (+ yearly amortization schedule), SIP / Step-Up SIP,
/// Fixed Deposit (FD), Recurring Deposit (RD), Discount, and Split Bill.
class FinanceMath {
  FinanceMath._();

  static const List<double> commonGstRates = [5, 12, 18, 28];
  static const List<double> commonDiscountRates = [5, 10, 15, 20, 25, 30, 50];
  static const List<double> commonTipRates = [0, 5, 10, 15, 20];

  /// Formats a numeric value using Indian digit grouping when [currencySymbol]
  /// is '₹' (e.g. 12,34,567.50) and standard 3-digit grouping otherwise.
  static String formatMoney(
    double value, {
    String currencySymbol = '₹',
    int decimals = 2,
    bool trimTrailingZeros = true,
  }) {
    if (value.isNaN || value.isInfinite) return '${currencySymbol}0';
    final bool isNegative = value < 0;
    final double absVal = value.abs();
    final String fixed = absVal.toStringAsFixed(decimals);
    final List<String> parts = fixed.split('.');
    final String intPart = parts[0];
    String fracPart = parts.length > 1 ? parts[1] : '';

    if (trimTrailingZeros && fracPart.isNotEmpty) {
      fracPart = fracPart.replaceFirst(RegExp(r'0+$'), '');
    }

    final String grouped =
        currencySymbol == '₹' ? _groupIndian(intPart) : _groupWestern(intPart);
    final String sign = isNegative ? '-' : '';
    final String suffix = fracPart.isNotEmpty ? '.$fracPart' : '';
    return '$sign$currencySymbol$grouped$suffix';
  }

  /// Short readable label for large values (e.g. ₹12.4L, ₹1.2Cr, $24.5K).
  static String formatCompact(
    double value, {
    String currencySymbol = '₹',
  }) {
    if (value.isNaN || value.isInfinite) return '${currencySymbol}0';
    final bool isNegative = value < 0;
    final double absVal = value.abs();
    final String sign = isNegative ? '-' : '';

    if (currencySymbol == '₹') {
      if (absVal >= 1e7) {
        return '$sign$currencySymbol${(absVal / 1e7).toStringAsFixed(2)}Cr';
      }
      if (absVal >= 1e5) {
        return '$sign$currencySymbol${(absVal / 1e5).toStringAsFixed(2)}L';
      }
      if (absVal >= 1e3) {
        return '$sign$currencySymbol${(absVal / 1e3).toStringAsFixed(1)}K';
      }
      return formatMoney(value, currencySymbol: currencySymbol, decimals: 0);
    }

    if (absVal >= 1e9) {
      return '$sign$currencySymbol${(absVal / 1e9).toStringAsFixed(2)}B';
    }
    if (absVal >= 1e6) {
      return '$sign$currencySymbol${(absVal / 1e6).toStringAsFixed(2)}M';
    }
    if (absVal >= 1e3) {
      return '$sign$currencySymbol${(absVal / 1e3).toStringAsFixed(1)}K';
    }
    return formatMoney(value, currencySymbol: currencySymbol, decimals: 0);
  }

  static String _groupIndian(String digits) {
    if (digits.length <= 3) return digits;
    final String last3 = digits.substring(digits.length - 3);
    String rest = digits.substring(0, digits.length - 3);
    final List<String> groups = [];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    return '${groups.join(',')},$last3';
  }

  static String _groupWestern(String digits) {
    if (digits.length <= 3) return digits;
    final StringBuffer buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final int rem = digits.length - i;
      buf.write(digits[i]);
      if (rem > 1 && rem % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  // ---------------------------------------------------------------------------
  // 1. GST CALCULATOR
  // ---------------------------------------------------------------------------
  static GstResult calculateGst({
    required double amount,
    required double ratePercent,
    required bool isInclusive,
    required bool isInterstate,
  }) {
    final double safeAmount = math.max(0.0, amount);
    final double safeRate = math.max(0.0, ratePercent);
    final double baseAmount;
    final double gstAmount;
    final double totalAmount;

    if (isInclusive) {
      baseAmount = safeAmount / (1.0 + safeRate / 100.0);
      gstAmount = safeAmount - baseAmount;
      totalAmount = safeAmount;
    } else {
      baseAmount = safeAmount;
      gstAmount = safeAmount * (safeRate / 100.0);
      totalAmount = baseAmount + gstAmount;
    }

    return GstResult(
      baseAmount: baseAmount,
      gstAmount: gstAmount,
      totalAmount: totalAmount,
      ratePercent: safeRate,
      cgst: isInterstate ? 0.0 : gstAmount / 2.0,
      sgst: isInterstate ? 0.0 : gstAmount / 2.0,
      igst: isInterstate ? gstAmount : 0.0,
      isInclusive: isInclusive,
      isInterstate: isInterstate,
    );
  }

  // ---------------------------------------------------------------------------
  // 2. LOAN EMI CALCULATOR + YEARLY AMORTIZATION
  // ---------------------------------------------------------------------------
  static EmiResult calculateEmi({
    required double principal,
    required double annualRatePercent,
    required int totalMonths,
  }) {
    final double safePrincipal = math.max(0.0, principal);
    final double safeRate = math.max(0.0, annualRatePercent);
    final int safeMonths = math.max(1, totalMonths);
    final double monthlyRate = safeRate / 12.0 / 100.0;

    final double monthlyEmi;
    if (safePrincipal == 0) {
      monthlyEmi = 0;
    } else if (monthlyRate == 0) {
      monthlyEmi = safePrincipal / safeMonths;
    } else {
      final double factor = math.pow(1.0 + monthlyRate, safeMonths).toDouble();
      monthlyEmi = safePrincipal * monthlyRate * factor / (factor - 1.0);
    }

    final List<AmortizationYearRow> schedule = [];
    double balance = safePrincipal;
    double yearPrincipal = 0;
    double yearInterest = 0;

    for (int m = 1; m <= safeMonths; m++) {
      final double interestForMonth = balance * monthlyRate;
      double principalForMonth = monthlyEmi - interestForMonth;
      if (principalForMonth > balance || m == safeMonths) {
        principalForMonth = balance;
      }
      balance = math.max(0.0, balance - principalForMonth);
      yearPrincipal += principalForMonth;
      yearInterest += interestForMonth;

      if (m % 12 == 0 || m == safeMonths) {
        final int yearNum = ((m - 1) ~/ 12) + 1;
        schedule.add(
          AmortizationYearRow(
            year: yearNum,
            principalPaid: yearPrincipal,
            interestPaid: yearInterest,
            closingBalance: balance,
          ),
        );
        yearPrincipal = 0;
        yearInterest = 0;
      }
    }

    final double totalPayment = monthlyEmi * safeMonths;
    final double totalInterest = math.max(0.0, totalPayment - safePrincipal);

    return EmiResult(
      principal: safePrincipal,
      monthlyEmi: monthlyEmi,
      totalInterest: totalInterest,
      totalPayment: totalPayment,
      totalMonths: safeMonths,
      schedule: schedule,
    );
  }

  // ---------------------------------------------------------------------------
  // 3. SIP / STEP-UP SIP / FD / RD
  // ---------------------------------------------------------------------------
  static InvestmentResult calculateSip({
    required double monthlyAmount,
    required double annualReturnPercent,
    required int years,
    double annualStepUpPercent = 0.0,
  }) {
    final double safeMonthly = math.max(0.0, monthlyAmount);
    final double safeReturn = math.max(0.0, annualReturnPercent);
    final int safeYears = math.max(1, years);
    final double safeStepUp = math.max(0.0, annualStepUpPercent) / 100.0;
    final double monthlyRate = safeReturn / 12.0 / 100.0;

    double currentSip = safeMonthly;
    double invested = 0.0;
    double corpus = 0.0;

    for (int y = 0; y < safeYears; y++) {
      for (int m = 0; m < 12; m++) {
        // Annuity-due style (invested at start of each month, standard in Indian SIP tools)
        invested += currentSip;
        corpus = (corpus + currentSip) * (1.0 + monthlyRate);
      }
      if (safeStepUp > 0) {
        currentSip *= (1.0 + safeStepUp);
      }
    }

    final double returns = math.max(0.0, corpus - invested);
    return InvestmentResult(
      invested: invested,
      estimatedReturns: returns,
      maturityValue: invested + returns,
    );
  }

  static InvestmentResult calculateFd({
    required double principal,
    required double annualRatePercent,
    required double years,
    int compoundingPerYear = 4, // Quarterly default (Indian bank standard)
  }) {
    final double safePrincipal = math.max(0.0, principal);
    final double safeRate = math.max(0.0, annualRatePercent) / 100.0;
    final double safeYears = math.max(0.0, years);
    final int n = math.max(1, compoundingPerYear);

    final double maturity =
        safePrincipal * math.pow(1.0 + safeRate / n, n * safeYears).toDouble();
    final double interest = math.max(0.0, maturity - safePrincipal);
    return InvestmentResult(
      invested: safePrincipal,
      estimatedReturns: interest,
      maturityValue: maturity,
    );
  }

  static InvestmentResult calculateRd({
    required double monthlyDeposit,
    required double annualRatePercent,
    required int totalMonths,
  }) {
    final double safeDeposit = math.max(0.0, monthlyDeposit);
    final double safeRate = math.max(0.0, annualRatePercent) / 100.0;
    final int safeMonths = math.max(1, totalMonths);
    final double invested = safeDeposit * safeMonths;

    // Quarterly compounding for each monthly installment (standard Indian bank RD formula)
    double maturity = 0.0;
    for (int i = 0; i < safeMonths; i++) {
      final double remainingYears = (safeMonths - i) / 12.0;
      maturity +=
          safeDeposit * math.pow(1.0 + safeRate / 4.0, 4.0 * remainingYears).toDouble();
    }
    final double interest = math.max(0.0, maturity - invested);
    return InvestmentResult(
      invested: invested,
      estimatedReturns: interest,
      maturityValue: maturity,
    );
  }

  // ---------------------------------------------------------------------------
  // 4. DISCOUNT CALCULATOR (with optional stacked extra discount + tax)
  // ---------------------------------------------------------------------------
  static DiscountResult calculateDiscount({
    required double originalPrice,
    required double discountPercent,
    double extraDiscountPercent = 0.0,
    double taxPercent = 0.0,
  }) {
    final double safePrice = math.max(0.0, originalPrice);
    final double d1 = discountPercent.clamp(0.0, 100.0);
    final double d2 = extraDiscountPercent.clamp(0.0, 100.0);
    final double safeTax = math.max(0.0, taxPercent);

    final double afterFirst = safePrice * (1.0 - d1 / 100.0);
    final double afterSecond = afterFirst * (1.0 - d2 / 100.0);
    final double totalSaved = math.max(0.0, safePrice - afterSecond);
    final double taxAmount = afterSecond * (safeTax / 100.0);
    final double finalPrice = afterSecond + taxAmount;
    final double effectivePercent =
        safePrice > 0 ? (totalSaved / safePrice) * 100.0 : 0.0;

    return DiscountResult(
      originalPrice: safePrice,
      subtotalAfterDiscount: afterSecond,
      totalSaved: totalSaved,
      taxAmount: taxAmount,
      finalPrice: finalPrice,
      effectiveDiscountPercent: effectivePercent,
    );
  }

  // ---------------------------------------------------------------------------
  // 5. SPLIT BILL & TIP CALCULATOR
  // ---------------------------------------------------------------------------
  static SplitBillResult calculateSplitBill({
    required double billAmount,
    required double tipPercent,
    required int peopleCount,
    bool roundUpPerPerson = false,
  }) {
    final double safeBill = math.max(0.0, billAmount);
    final double safeTipPercent = math.max(0.0, tipPercent);
    final int safePeople = math.max(1, peopleCount);

    final double tipAmount = safeBill * (safeTipPercent / 100.0);
    final double grandTotal = safeBill + tipAmount;
    final double rawPerPerson = grandTotal / safePeople;
    final double perPerson =
        roundUpPerPerson ? rawPerPerson.ceilToDouble() : rawPerPerson;
    final double adjustedTotal = perPerson * safePeople;

    return SplitBillResult(
      billAmount: safeBill,
      tipAmount: tipAmount,
      grandTotal: roundUpPerPerson ? adjustedTotal : grandTotal,
      perPerson: perPerson,
      billPerPerson: safeBill / safePeople,
      tipPerPerson: tipAmount / safePeople,
      peopleCount: safePeople,
      roundUpDifference:
          roundUpPerPerson ? math.max(0.0, adjustedTotal - grandTotal) : 0.0,
    );
  }
}

class GstResult {
  final double baseAmount;
  final double gstAmount;
  final double totalAmount;
  final double ratePercent;
  final double cgst;
  final double sgst;
  final double igst;
  final bool isInclusive;
  final bool isInterstate;

  const GstResult({
    required this.baseAmount,
    required this.gstAmount,
    required this.totalAmount,
    required this.ratePercent,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.isInclusive,
    required this.isInterstate,
  });
}

class AmortizationYearRow {
  final int year;
  final double principalPaid;
  final double interestPaid;
  final double closingBalance;

  const AmortizationYearRow({
    required this.year,
    required this.principalPaid,
    required this.interestPaid,
    required this.closingBalance,
  });
}

class EmiResult {
  final double principal;
  final double monthlyEmi;
  final double totalInterest;
  final double totalPayment;
  final int totalMonths;
  final List<AmortizationYearRow> schedule;

  const EmiResult({
    required this.principal,
    required this.monthlyEmi,
    required this.totalInterest,
    required this.totalPayment,
    required this.totalMonths,
    required this.schedule,
  });
}

class InvestmentResult {
  final double invested;
  final double estimatedReturns;
  final double maturityValue;

  const InvestmentResult({
    required this.invested,
    required this.estimatedReturns,
    required this.maturityValue,
  });
}

class DiscountResult {
  final double originalPrice;
  final double subtotalAfterDiscount;
  final double totalSaved;
  final double taxAmount;
  final double finalPrice;
  final double effectiveDiscountPercent;

  const DiscountResult({
    required this.originalPrice,
    required this.subtotalAfterDiscount,
    required this.totalSaved,
    required this.taxAmount,
    required this.finalPrice,
    required this.effectiveDiscountPercent,
  });
}

class SplitBillResult {
  final double billAmount;
  final double tipAmount;
  final double grandTotal;
  final double perPerson;
  final double billPerPerson;
  final double tipPerPerson;
  final int peopleCount;
  final double roundUpDifference;

  const SplitBillResult({
    required this.billAmount,
    required this.tipAmount,
    required this.grandTotal,
    required this.perPerson,
    required this.billPerPerson,
    required this.tipPerPerson,
    required this.peopleCount,
    required this.roundUpDifference,
  });
}
