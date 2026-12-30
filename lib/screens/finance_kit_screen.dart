import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/finance_math.dart';
import '../widgets_3d/bouncy_tap.dart';

enum FinanceTab { gst, emi, invest, discount, split }

enum InvestMode { sip, fd, rd }

/// Everyday offline Finance Kit replacing the unused Character Studio tool.
/// Bundles 5 practical calculators in one cohesive, theme-synced Tooler screen:
/// GST, Loan EMI (+ yearly schedule), SIP/FD/RD, Discount, and Split Bill.
class FinanceKitScreen extends StatefulWidget {
  final StationeryTheme theme;
  final FinanceTab initialTab;

  const FinanceKitScreen({
    super.key,
    required this.theme,
    this.initialTab = FinanceTab.gst,
  });

  @override
  State<FinanceKitScreen> createState() => _FinanceKitScreenState();
}

class _FinanceKitScreenState extends State<FinanceKitScreen> {
  static const String _prefTab = 'tooler_finance_kit_tab_v1';
  static const String _prefCurrency = 'tooler_finance_kit_currency_v1';
  static const List<String> _currencies = ['₹', '\$', '€', '£'];

  late FinanceTab _tab;
  String _currency = '₹';
  String? _copiedTag;

  // GST state
  final TextEditingController _gstAmountCtrl =
      TextEditingController(text: '1000');
  final TextEditingController _gstCustomRateCtrl = TextEditingController();
  double _gstRate = 18;
  bool _gstInclusive = false;
  bool _gstInterstate = false;

  // EMI state
  final TextEditingController _emiPrincipalCtrl =
      TextEditingController(text: '500000');
  final TextEditingController _emiRateCtrl =
      TextEditingController(text: '9.5');
  final TextEditingController _emiTenureCtrl =
      TextEditingController(text: '5');
  bool _emiInYears = true;
  bool _emiScheduleExpanded = false;

  // Invest (SIP / FD / RD) state
  InvestMode _investMode = InvestMode.sip;
  final TextEditingController _investAmountCtrl =
      TextEditingController(text: '5000');
  final TextEditingController _investRateCtrl =
      TextEditingController(text: '12');
  final TextEditingController _investYearsCtrl =
      TextEditingController(text: '10');
  final TextEditingController _sipStepUpCtrl = TextEditingController(text: '0');
  int _fdCompounding = 4; // Quarterly default

  // Discount state
  final TextEditingController _discPriceCtrl =
      TextEditingController(text: '2499');
  final TextEditingController _discCustomCtrl = TextEditingController();
  final TextEditingController _discExtraCtrl = TextEditingController(text: '0');
  final TextEditingController _discTaxCtrl = TextEditingController(text: '0');
  double _discRate = 20;

  // Split Bill state
  final TextEditingController _splitBillCtrl =
      TextEditingController(text: '1850');
  final TextEditingController _splitCustomTipCtrl = TextEditingController();
  double _splitTip = 10;
  int _splitPeople = 4;
  bool _splitRoundUp = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _restorePreferences();
  }

  Future<void> _restorePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCurrency = prefs.getString(_prefCurrency);
      final savedTab = prefs.getString(_prefTab);
      if (!mounted) return;
      setState(() {
        if (savedCurrency != null && _currencies.contains(savedCurrency)) {
          _currency = savedCurrency;
        }
        if (savedTab != null && widget.initialTab == FinanceTab.gst) {
          for (final t in FinanceTab.values) {
            if (t.name == savedTab) {
              _tab = t;
              break;
            }
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _persistPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefTab, _tab.name);
      await prefs.setString(_prefCurrency, _currency);
    } catch (_) {}
  }

  @override
  void dispose() {
    _gstAmountCtrl.dispose();
    _gstCustomRateCtrl.dispose();
    _emiPrincipalCtrl.dispose();
    _emiRateCtrl.dispose();
    _emiTenureCtrl.dispose();
    _investAmountCtrl.dispose();
    _investRateCtrl.dispose();
    _investYearsCtrl.dispose();
    _sipStepUpCtrl.dispose();
    _discPriceCtrl.dispose();
    _discCustomCtrl.dispose();
    _discExtraCtrl.dispose();
    _discTaxCtrl.dispose();
    _splitBillCtrl.dispose();
    _splitCustomTipCtrl.dispose();
    super.dispose();
  }

  double _parse(TextEditingController c, {double fallback = 0}) {
    final cleaned = c.text.replaceAll(',', '').trim();
    return double.tryParse(cleaned) ?? fallback;
  }

  String _fmt(double v, {int decimals = 2}) =>
      FinanceMath.formatMoney(v, currencySymbol: _currency, decimals: decimals);

  void _copySummary(String tag, String text) {
    SoundService().playSuccess();
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _copiedTag = tag);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$tag summary copied'),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && _copiedTag == tag) {
        setState(() => _copiedTag = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        MediaQuery.paddingOf(context).bottom + 28,
      ),
      children: [
        _buildTopControls(theme),
        const SizedBox(height: 14),
        switch (_tab) {
          FinanceTab.gst => _buildGstView(theme),
          FinanceTab.emi => _buildEmiView(theme),
          FinanceTab.invest => _buildInvestView(theme),
          FinanceTab.discount => _buildDiscountView(theme),
          FinanceTab.split => _buildSplitView(theme),
        },
      ],
    );
  }

  Widget _buildTopControls(StationeryTheme theme) {
    final tabs = <(FinanceTab, String, IconData)>[
      (FinanceTab.gst, 'GST', Icons.receipt_long_rounded),
      (FinanceTab.emi, 'EMI', Icons.account_balance_rounded),
      (FinanceTab.invest, 'SIP / FD', Icons.trending_up_rounded),
      (FinanceTab.discount, 'Discount', Icons.local_offer_rounded),
      (FinanceTab.split, 'Split Bill', Icons.group_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Offline Money Tools',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: _currencies.map((sym) {
                final selected = _currency == sym;
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: BouncyTap(
                    key: ValueKey('finance_currency_$sym'),
                    onTap: () {
                      SoundService().playTap();
                      setState(() => _currency = sym);
                      _persistPrefs();
                    },
                    child: Container(
                      width: 32,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? theme.primary : theme.cardBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? theme.primary : theme.border,
                        ),
                      ),
                      child: Text(
                        sym,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? ToolerTokens.onColor(theme.primary)
                              : theme.text,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: tabs.map((item) {
              final selected = _tab == item.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: BouncyTap(
                  key: ValueKey('finance_tab_${item.$1.name}'),
                  onTap: () {
                    SoundService().playClick();
                    setState(() => _tab = item.$1);
                    _persistPrefs();
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? theme.primary : theme.cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? theme.primary : theme.border,
                        width: 1.1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.$3,
                          size: 16,
                          color: selected
                              ? ToolerTokens.onColor(theme.primary)
                              : theme.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.$2,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: selected
                                ? ToolerTokens.onColor(theme.primary)
                                : theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 1. GST VIEW
  // ---------------------------------------------------------------------------
  Widget _buildGstView(StationeryTheme theme) {
    final amount = _parse(_gstAmountCtrl);
    final res = FinanceMath.calculateGst(
      amount: amount,
      ratePercent: _gstRate,
      isInclusive: _gstInclusive,
      isInterstate: _gstInterstate,
    );
    final rateLabel =
        _gstRate == _gstRate.roundToDouble() ? '${_gstRate.toInt()}%' : '$_gstRate%';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _resultHeroCard(
          theme: theme,
          label: _gstInclusive ? 'Final Total (Incl. GST)' : 'Final Total (+ GST)',
          primaryValue: _fmt(res.totalAmount),
          secondaryMetrics: [
            ('Base Price', _fmt(res.baseAmount)),
            ('GST ($rateLabel)', _fmt(res.gstAmount)),
            if (_gstInterstate)
              ('IGST ($rateLabel)', _fmt(res.igst))
            else ...[
              (
                'CGST (${_formatHalfRate(_gstRate)}%)',
                _fmt(res.cgst),
              ),
              (
                'SGST (${_formatHalfRate(_gstRate)}%)',
                _fmt(res.sgst),
              ),
            ],
          ],
          onCopy: () => _copySummary(
            'GST',
            'GST Summary ($rateLabel, ${_gstInclusive ? 'Inclusive' : 'Exclusive'})\n'
                'Base: ${_fmt(res.baseAmount)}\n'
                'GST: ${_fmt(res.gstAmount)}\n'
                '${_gstInterstate ? 'IGST: ${_fmt(res.igst)}' : 'CGST: ${_fmt(res.cgst)} | SGST: ${_fmt(res.sgst)}'}\n'
                'Total: ${_fmt(res.totalAmount)}',
          ),
          copyTag: 'GST',
        ),
        const SizedBox(height: 12),
        _inputCard(
          theme: theme,
          children: [
            _numberField(
              theme: theme,
              fieldKey: const ValueKey('finance_gst_amount_field'),
              label: _gstInclusive ? 'Amount (including GST)' : 'Base amount',
              controller: _gstAmountCtrl,
              prefix: _currency,
            ),
            const SizedBox(height: 12),
            _segmentedToggle(
              theme: theme,
              leftLabel: 'Add GST (+)',
              rightLabel: 'Remove GST (−)',
              isLeft: !_gstInclusive,
              onChanged: (isLeft) => setState(() => _gstInclusive = !isLeft),
            ),
            const SizedBox(height: 12),
            Text(
              'GST Rate Slab',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...FinanceMath.commonGstRates.map((rate) {
                  final active = _gstRate == rate && _gstCustomRateCtrl.text.isEmpty;
                  return _chipBtn(
                    theme: theme,
                    label: '${rate.toInt()}%',
                    active: active,
                    onTap: () {
                      SoundService().playTap();
                      _gstCustomRateCtrl.clear();
                      setState(() => _gstRate = rate);
                    },
                  );
                }),
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _gstCustomRateCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Custom',
                      suffixText: '%',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      filled: true,
                      fillColor: theme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.primary, width: 1.4),
                      ),
                    ),
                    onChanged: (val) {
                      final parsed = double.tryParse(val.trim());
                      if (parsed != null && parsed >= 0) {
                        setState(() => _gstRate = parsed.clamp(0, 100));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _segmentedToggle(
              theme: theme,
              leftLabel: 'CGST + SGST',
              rightLabel: 'IGST (Interstate)',
              isLeft: !_gstInterstate,
              onChanged: (isLeft) => setState(() => _gstInterstate = !isLeft),
            ),
          ],
        ),
      ],
    );
  }

  String _formatHalfRate(double rate) {
    final half = rate / 2.0;
    return half == half.roundToDouble()
        ? half.toInt().toString()
        : half.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }

  // ---------------------------------------------------------------------------
  // 2. EMI VIEW
  // ---------------------------------------------------------------------------
  Widget _buildEmiView(StationeryTheme theme) {
    final principal = _parse(_emiPrincipalCtrl);
    final rate = _parse(_emiRateCtrl);
    final tenureRaw = _parse(_emiTenureCtrl, fallback: 1);
    final totalMonths = _emiInYears
        ? math.max(1, (tenureRaw * 12).round())
        : math.max(1, tenureRaw.round());

    final res = FinanceMath.calculateEmi(
      principal: principal,
      annualRatePercent: rate,
      totalMonths: totalMonths,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _breakdownCard(
          theme: theme,
          title: 'Monthly EMI',
          heroValue: _fmt(res.monthlyEmi, decimals: 0),
          primaryLabel: 'Principal',
          primaryValue: res.principal,
          secondaryLabel: 'Total Interest',
          secondaryValue: res.totalInterest,
          totalLabel: 'Total Payable (${res.totalMonths} mo)',
          totalValue: res.totalPayment,
          copyTag: 'EMI',
          onCopy: () => _copySummary(
            'EMI',
            'Loan EMI Summary\n'
                'Principal: ${_fmt(res.principal, decimals: 0)}\n'
                'Rate: $rate% p.a. | Tenure: ${res.totalMonths} months\n'
                'Monthly EMI: ${_fmt(res.monthlyEmi, decimals: 0)}\n'
                'Total Interest: ${_fmt(res.totalInterest, decimals: 0)}\n'
                'Total Payable: ${_fmt(res.totalPayment, decimals: 0)}',
          ),
        ),
        const SizedBox(height: 12),
        _inputCard(
          theme: theme,
          children: [
            _numberField(
              theme: theme,
              fieldKey: const ValueKey('finance_emi_principal_field'),
              label: 'Loan amount',
              controller: _emiPrincipalCtrl,
              prefix: _currency,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: 'Interest rate (% p.a.)',
                    controller: _emiRateCtrl,
                    suffix: '%',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: _emiInYears ? 'Tenure (years)' : 'Tenure (months)',
                    controller: _emiTenureCtrl,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _segmentedToggle(
              theme: theme,
              leftLabel: 'Years',
              rightLabel: 'Months',
              isLeft: _emiInYears,
              onChanged: (isLeft) {
                if (isLeft == _emiInYears) return;
                final curr = _parse(_emiTenureCtrl, fallback: 1);
                final converted = isLeft
                    ? math.max(1, (curr / 12).round())
                    : math.max(1, (curr * 12).round());
                _emiTenureCtrl.text = converted.toString();
                setState(() => _emiInYears = isLeft);
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (res.schedule.isNotEmpty) _buildScheduleCard(theme, res),
      ],
    );
  }

  Widget _buildScheduleCard(StationeryTheme theme, EmiResult res) {
    return Container(
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              SoundService().playTap();
              setState(() => _emiScheduleExpanded = !_emiScheduleExpanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.calendar_view_month_rounded,
                      size: 18, color: theme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Yearly Amortization (${res.schedule.length} yr)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  Icon(
                    _emiScheduleExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: theme.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (_emiScheduleExpanded) ...[
            Divider(height: 1, color: theme.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      _schedHeader('Yr', flex: 1, theme: theme),
                      _schedHeader('Principal', flex: 3, theme: theme),
                      _schedHeader('Interest', flex: 3, theme: theme),
                      _schedHeader('Balance', flex: 3, theme: theme),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...res.schedule.map(
                    (row) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          _schedCell('${row.year}', flex: 1, theme: theme, bold: true),
                          _schedCell(
                            FinanceMath.formatCompact(row.principalPaid,
                                currencySymbol: _currency),
                            flex: 3,
                            theme: theme,
                          ),
                          _schedCell(
                            FinanceMath.formatCompact(row.interestPaid,
                                currencySymbol: _currency),
                            flex: 3,
                            theme: theme,
                          ),
                          _schedCell(
                            FinanceMath.formatCompact(row.closingBalance,
                                currencySymbol: _currency),
                            flex: 3,
                            theme: theme,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _schedHeader(String text,
      {required int flex, required StationeryTheme theme}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: flex == 1 ? TextAlign.left : TextAlign.right,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: theme.textSecondary,
        ),
      ),
    );
  }

  Widget _schedCell(
    String text, {
    required int flex,
    required StationeryTheme theme,
    bool bold = false,
  }) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: flex == 1 ? TextAlign.left : TextAlign.right,
        style: GoogleFonts.jetBrainsMono(
          fontSize: 11.2,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          color: theme.text,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. SIP / FD / RD VIEW
  // ---------------------------------------------------------------------------
  Widget _buildInvestView(StationeryTheme theme) {
    final amount = _parse(_investAmountCtrl);
    final rate = _parse(_investRateCtrl);
    final years = math.max(1.0, _parse(_investYearsCtrl, fallback: 1));
    final stepUp = _parse(_sipStepUpCtrl);

    final InvestmentResult res = switch (_investMode) {
      InvestMode.sip => FinanceMath.calculateSip(
          monthlyAmount: amount,
          annualReturnPercent: rate,
          years: years.round(),
          annualStepUpPercent: stepUp,
        ),
      InvestMode.fd => FinanceMath.calculateFd(
          principal: amount,
          annualRatePercent: rate,
          years: years,
          compoundingPerYear: _fdCompounding,
        ),
      InvestMode.rd => FinanceMath.calculateRd(
          monthlyDeposit: amount,
          annualRatePercent: rate,
          totalMonths: math.max(1, (years * 12).round()),
        ),
    };

    final String modeLabel = _investMode.name.toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _breakdownCard(
          theme: theme,
          title: '$modeLabel Maturity Value',
          heroValue: _fmt(res.maturityValue, decimals: 0),
          primaryLabel: 'Invested',
          primaryValue: res.invested,
          secondaryLabel: 'Est. Returns',
          secondaryValue: res.estimatedReturns,
          totalLabel: 'Growth',
          totalValue: res.maturityValue,
          showGrowthMultiple: res.invested > 0,
          copyTag: modeLabel,
          onCopy: () => _copySummary(
            modeLabel,
            '$modeLabel Estimate\n'
                'Invested: ${_fmt(res.invested, decimals: 0)}\n'
                'Returns: ${_fmt(res.estimatedReturns, decimals: 0)}\n'
                'Maturity Value: ${_fmt(res.maturityValue, decimals: 0)}\n'
                'Rate: $rate% p.a. | Time: $years yr',
          ),
        ),
        const SizedBox(height: 12),
        _inputCard(
          theme: theme,
          children: [
            Row(
              children: InvestMode.values.map((m) {
                final active = _investMode == m;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: m == InvestMode.rd ? 0 : 8),
                    child: BouncyTap(
                      key: ValueKey('finance_invest_${m.name}'),
                      onTap: () {
                        SoundService().playTap();
                        setState(() {
                          _investMode = m;
                          if (m == InvestMode.fd && _parse(_investAmountCtrl) < 10000) {
                            _investAmountCtrl.text = '100000';
                            _investRateCtrl.text = '7';
                            _investYearsCtrl.text = '5';
                          } else if (m == InvestMode.sip && _parse(_investAmountCtrl) >= 100000) {
                            _investAmountCtrl.text = '5000';
                            _investRateCtrl.text = '12';
                            _investYearsCtrl.text = '10';
                          } else if (m == InvestMode.rd && _parse(_investAmountCtrl) >= 100000) {
                            _investAmountCtrl.text = '5000';
                            _investRateCtrl.text = '6.8';
                            _investYearsCtrl.text = '5';
                          }
                        });
                      },
                      child: Container(
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active ? theme.primary : theme.bg,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: active ? theme.primary : theme.border,
                          ),
                        ),
                        child: Text(
                          m.name.toUpperCase(),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: active
                                ? ToolerTokens.onColor(theme.primary)
                                : theme.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _numberField(
              theme: theme,
              label: _investMode == InvestMode.fd
                  ? 'Deposit amount'
                  : 'Monthly investment',
              controller: _investAmountCtrl,
              prefix: _currency,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: 'Expected return (% p.a.)',
                    controller: _investRateCtrl,
                    suffix: '%',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: 'Time period (years)',
                    controller: _investYearsCtrl,
                  ),
                ),
              ],
            ),
            if (_investMode == InvestMode.sip) ...[
              const SizedBox(height: 10),
              _numberField(
                theme: theme,
                label: 'Annual step-up % (optional)',
                controller: _sipStepUpCtrl,
                suffix: '%',
              ),
            ],
            if (_investMode == InvestMode.fd) ...[
              const SizedBox(height: 12),
              Text(
                'Compounding Frequency',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  (12, 'Monthly'),
                  (4, 'Quarterly'),
                  (2, 'Half-yearly'),
                  (1, 'Yearly'),
                ].map((opt) {
                  return _chipBtn(
                    theme: theme,
                    label: opt.$2,
                    active: _fdCompounding == opt.$1,
                    onTap: () {
                      SoundService().playTap();
                      setState(() => _fdCompounding = opt.$1);
                    },
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. DISCOUNT VIEW
  // ---------------------------------------------------------------------------
  Widget _buildDiscountView(StationeryTheme theme) {
    final price = _parse(_discPriceCtrl);
    final extra = _parse(_discExtraCtrl);
    final tax = _parse(_discTaxCtrl);
    final res = FinanceMath.calculateDiscount(
      originalPrice: price,
      discountPercent: _discRate,
      extraDiscountPercent: extra,
      taxPercent: tax,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _resultHeroCard(
          theme: theme,
          label: 'You Pay',
          primaryValue: _fmt(res.finalPrice),
          secondaryMetrics: [
            ('You Save', _fmt(res.totalSaved)),
            (
              'Effective Off',
              '${res.effectiveDiscountPercent.toStringAsFixed(1)}%',
            ),
            if (tax > 0) ('Tax ($tax%)', _fmt(res.taxAmount)),
          ],
          onCopy: () => _copySummary(
            'Discount',
            'Discount Summary\n'
                'Original Price: ${_fmt(res.originalPrice)}\n'
                'You Save: ${_fmt(res.totalSaved)} (${res.effectiveDiscountPercent.toStringAsFixed(1)}%)\n'
                '${tax > 0 ? 'Tax: ${_fmt(res.taxAmount)}\n' : ''}'
                'Final Price: ${_fmt(res.finalPrice)}',
          ),
          copyTag: 'Discount',
        ),
        const SizedBox(height: 12),
        _inputCard(
          theme: theme,
          children: [
            _numberField(
              theme: theme,
              fieldKey: const ValueKey('finance_discount_price_field'),
              label: 'Original price',
              controller: _discPriceCtrl,
              prefix: _currency,
            ),
            const SizedBox(height: 12),
            Text(
              'Discount %',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...FinanceMath.commonDiscountRates.map((rate) {
                  final active = _discRate == rate && _discCustomCtrl.text.isEmpty;
                  return _chipBtn(
                    theme: theme,
                    label: '${rate.toInt()}%',
                    active: active,
                    onTap: () {
                      SoundService().playTap();
                      _discCustomCtrl.clear();
                      setState(() => _discRate = rate);
                    },
                  );
                }),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _discCustomCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Custom',
                      suffixText: '%',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      filled: true,
                      fillColor: theme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                    ),
                    onChanged: (val) {
                      final parsed = double.tryParse(val.trim());
                      if (parsed != null) {
                        setState(() => _discRate = parsed.clamp(0, 100));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: 'Extra coupon %',
                    controller: _discExtraCtrl,
                    suffix: '%',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _numberField(
                    theme: theme,
                    label: 'Tax / GST %',
                    controller: _discTaxCtrl,
                    suffix: '%',
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. SPLIT BILL VIEW
  // ---------------------------------------------------------------------------
  Widget _buildSplitView(StationeryTheme theme) {
    final bill = _parse(_splitBillCtrl);
    final res = FinanceMath.calculateSplitBill(
      billAmount: bill,
      tipPercent: _splitTip,
      peopleCount: _splitPeople,
      roundUpPerPerson: _splitRoundUp,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _resultHeroCard(
          theme: theme,
          label: 'Each Person Pays',
          primaryValue: _fmt(res.perPerson),
          secondaryMetrics: [
            ('Bill / person', _fmt(res.billPerPerson)),
            ('Tip total', _fmt(res.tipAmount)),
            ('Grand total', _fmt(res.grandTotal)),
            if (res.roundUpDifference > 0.009)
              ('Rounding +', _fmt(res.roundUpDifference)),
          ],
          onCopy: () => _copySummary(
            'Split Bill',
            'Split Bill (${res.peopleCount} people)\n'
                'Bill: ${_fmt(res.billAmount)} | Tip ($_splitTip%): ${_fmt(res.tipAmount)}\n'
                'Total: ${_fmt(res.grandTotal)}\n'
                'Per person: ${_fmt(res.perPerson)}',
          ),
          copyTag: 'Split Bill',
        ),
        const SizedBox(height: 12),
        _inputCard(
          theme: theme,
          children: [
            _numberField(
              theme: theme,
              fieldKey: const ValueKey('finance_split_bill_field'),
              label: 'Total bill amount',
              controller: _splitBillCtrl,
              prefix: _currency,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'People',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                ),
                _stepperBtn(
                  theme: theme,
                  icon: Icons.remove_rounded,
                  onTap: _splitPeople > 1
                      ? () {
                          SoundService().playTap();
                          setState(() => _splitPeople--);
                        }
                      : null,
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    '$_splitPeople',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
                _stepperBtn(
                  theme: theme,
                  key: const ValueKey('finance_split_plus_btn'),
                  icon: Icons.add_rounded,
                  onTap: _splitPeople < 100
                      ? () {
                          SoundService().playTap();
                          setState(() => _splitPeople++);
                        }
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Tip %',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...FinanceMath.commonTipRates.map((rate) {
                  final active =
                      _splitTip == rate && _splitCustomTipCtrl.text.isEmpty;
                  return _chipBtn(
                    theme: theme,
                    label: '${rate.toInt()}%',
                    active: active,
                    onTap: () {
                      SoundService().playTap();
                      _splitCustomTipCtrl.clear();
                      setState(() => _splitTip = rate);
                    },
                  );
                }),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _splitCustomTipCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Custom',
                      suffixText: '%',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      filled: true,
                      fillColor: theme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: BorderSide(color: theme.border),
                      ),
                    ),
                    onChanged: (val) {
                      final parsed = double.tryParse(val.trim());
                      if (parsed != null && parsed >= 0) {
                        setState(() => _splitTip = parsed.clamp(0, 100));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Round up per person',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                ),
                Switch.adaptive(
                  value: _splitRoundUp,
                  activeTrackColor: theme.primary,
                  onChanged: (v) {
                    SoundService().playTap();
                    setState(() => _splitRoundUp = v);
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SHARED UI BUILDING BLOCKS
  // ---------------------------------------------------------------------------
  Widget _resultHeroCard({
    required StationeryTheme theme,
    required String label,
    required String primaryValue,
    required List<(String, String)> secondaryMetrics,
    required VoidCallback onCopy,
    required String copyTag,
  }) {
    final copied = _copiedTag == copyTag;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.primary.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.textSecondary,
                  ),
                ),
              ),
              BouncyTap(
                key: const ValueKey('finance_copy_btn'),
                onTap: onCopy,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        copied ? Icons.check_rounded : Icons.copy_rounded,
                        size: 14,
                        color: copied ? const Color(0xFF10B981) : theme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        copied ? 'Copied' : 'Copy',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: copied ? const Color(0xFF10B981) : theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              primaryValue,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: theme.text,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: secondaryMetrics.map((m) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      m.$1,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      m.$2,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _breakdownCard({
    required StationeryTheme theme,
    required String title,
    required String heroValue,
    required String primaryLabel,
    required double primaryValue,
    required String secondaryLabel,
    required double secondaryValue,
    required String totalLabel,
    required double totalValue,
    required String copyTag,
    required VoidCallback onCopy,
    bool showGrowthMultiple = false,
  }) {
    final total = math.max(0.01, primaryValue + secondaryValue);
    final ratio = (secondaryValue / total).clamp(0.0, 1.0);
    final copied = _copiedTag == copyTag;
    const secondaryColor = Color(0xFF10B981);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.primary.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 90,
                height: 90,
                child: CustomPaint(
                  painter: _SplitDonutPainter(
                    primaryRatio: 1.0 - ratio,
                    primaryColor: theme.primary,
                    secondaryColor: secondaryColor,
                    trackColor: theme.border,
                  ),
                  child: Center(
                    child: Text(
                      '${(ratio * 100).round()}%',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                        BouncyTap(
                          onTap: onCopy,
                          child: Icon(
                            copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 17,
                            color: copied ? secondaryColor : theme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        heroValue,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _legendLine(
                      theme: theme,
                      dotColor: theme.primary,
                      label: primaryLabel,
                      value: _fmt(primaryValue, decimals: 0),
                    ),
                    const SizedBox(height: 4),
                    _legendLine(
                      theme: theme,
                      dotColor: secondaryColor,
                      label: secondaryLabel,
                      value: _fmt(secondaryValue, decimals: 0),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    showGrowthMultiple
                        ? 'Estimated Growth Multiple'
                        : totalLabel,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: theme.textSecondary,
                    ),
                  ),
                ),
                Text(
                  showGrowthMultiple
                      ? '${(totalValue / math.max(1.0, primaryValue)).toStringAsFixed(2)}×'
                      : _fmt(totalValue, decimals: 0),
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendLine({
    required StationeryTheme theme,
    required Color dotColor,
    required String label,
    required String value,
  }) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: theme.textSecondary,
            ),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.jetBrainsMono(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: theme.text,
          ),
        ),
      ],
    );
  }

  Widget _inputCard({
    required StationeryTheme theme,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _numberField({
    required StationeryTheme theme,
    Key? fieldKey,
    required String label,
    required TextEditingController controller,
    String? prefix,
    String? suffix,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: GoogleFonts.jetBrainsMono(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: theme.text,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: theme.textSecondary,
        ),
        prefixText: prefix != null ? '$prefix ' : null,
        prefixStyle: GoogleFonts.plusJakartaSans(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: theme.primary,
        ),
        suffixText: suffix,
        suffixStyle: GoogleFonts.plusJakartaSans(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: theme.textSecondary,
        ),
        filled: true,
        fillColor: theme.bg,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: theme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: theme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: theme.primary, width: 1.4),
        ),
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _segmentedToggle({
    required StationeryTheme theme,
    required String leftLabel,
    required String rightLabel,
    required bool isLeft,
    required ValueChanged<bool> onChanged,
  }) {
    Widget seg(String label, bool leftSide, bool selected) {
      return Expanded(
        child: GestureDetector(
          onTap: () {
            SoundService().playTap();
            onChanged(leftSide);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: selected ? theme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: selected
                    ? ToolerTokens.onColor(theme.primary)
                    : theme.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          seg(leftLabel, true, isLeft),
          seg(rightLabel, false, !isLeft),
        ],
      ),
    );
  }

  Widget _chipBtn({
    required StationeryTheme theme,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? theme.primary : theme.bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active ? theme.primary : theme.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: active ? ToolerTokens.onColor(theme.primary) : theme.text,
          ),
        ),
      ),
    );
  }

  Widget _stepperBtn({
    Key? key,
    required StationeryTheme theme,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return BouncyTap(
      key: key,
      onTap: onTap ?? () {},
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: onTap == null ? theme.bg : theme.lavenderCard,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: theme.border),
        ),
        child: Icon(
          icon,
          size: 20,
          color: onTap == null ? theme.textSecondary : theme.primary,
        ),
      ),
    );
  }
}

class _SplitDonutPainter extends CustomPainter {
  final double primaryRatio;
  final Color primaryColor;
  final Color secondaryColor;
  final Color trackColor;

  const _SplitDonutPainter({
    required this.primaryRatio,
    required this.primaryColor,
    required this.secondaryColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 10.0;
    final radius = math.min(size.width, size.height) / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);

    final double safePrimary = primaryRatio.clamp(0.0, 1.0);
    final double sweepPrimary = safePrimary * math.pi * 2;
    final double sweepSecondary = (1.0 - safePrimary) * math.pi * 2;

    if (sweepPrimary > 0.01) {
      final pPaint = Paint()
        ..color = primaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, -math.pi / 2, sweepPrimary, false, pPaint);
    }

    if (sweepSecondary > 0.01) {
      final sPaint = Paint()
        ..color = secondaryColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(
        rect,
        -math.pi / 2 + sweepPrimary,
        sweepSecondary,
        false,
        sPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SplitDonutPainter oldDelegate) {
    return oldDelegate.primaryRatio != primaryRatio ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.trackColor != trackColor;
  }
}
