import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../theme/stationery_theme.dart';
import '../services/currency_rate_service.dart';
import '../services/tooler_input_service.dart';
import '../theme/notebook_painter.dart';
import '../services/sound_service.dart';

/// ---------------------------------------------------------------------------
/// TOOLER REAL-TIME CURRENCY CONVERTER
/// ---------------------------------------------------------------------------
/// Features:
/// 1. Real-Time Exchange Rates API:
///    - Live rates from open.er-api.com with zero API key required
///    - Background automatic updates whenever data/internet is active
/// 2. Offline Price Memory / Persistence:
///    - Caches real-time rates and timestamp in SharedPreferences
///    - Works offline seamlessly using remembered prices
/// 3. Transparent Last Update Info:
///    - Displays "Last updated: <date/time>" in small font with live status
/// 4. Pure Currency Names & Vector SVG Badges:
///    - Shows Currency Name (e.g., "US Dollar", "Indian Rupee") — no country names
///    - Elegant SVG-styled squircle symbol badges ($, ₹, €, £, ¥, etc.)
/// ---------------------------------------------------------------------------

class CurrencyInfo {
  final String code;
  final String name;
  final String symbol;

  const CurrencyInfo({
    required this.code,
    required this.name,
    required this.symbol,
  });
}

const Map<String, CurrencyInfo> kCurrencies = {
  'USD': CurrencyInfo(code: 'USD', name: 'US Dollar', symbol: r'$'),
  'INR': CurrencyInfo(code: 'INR', name: 'Indian Rupee', symbol: '₹'),
  'EUR': CurrencyInfo(code: 'EUR', name: 'Euro', symbol: '€'),
  'GBP': CurrencyInfo(code: 'GBP', name: 'British Pound', symbol: '£'),
  'JPY': CurrencyInfo(code: 'JPY', name: 'Japanese Yen', symbol: '¥'),
  'AED': CurrencyInfo(code: 'AED', name: 'UAE Dirham', symbol: 'د.إ'),
  'SAR': CurrencyInfo(code: 'SAR', name: 'Saudi Riyal', symbol: '﷼'),
  'CAD': CurrencyInfo(code: 'CAD', name: 'Canadian Dollar', symbol: r'C$'),
  'AUD': CurrencyInfo(code: 'AUD', name: 'Australian Dollar', symbol: r'A$'),
  'CHF': CurrencyInfo(code: 'CHF', name: 'Swiss Franc', symbol: 'Fr'),
  'SGD': CurrencyInfo(code: 'SGD', name: 'Singapore Dollar', symbol: r'S$'),
  'CNY': CurrencyInfo(code: 'CNY', name: 'Chinese Yuan', symbol: '¥'),
  'NZD': CurrencyInfo(code: 'NZD', name: 'New Zealand Dollar', symbol: r'NZ$'),
  'KWD': CurrencyInfo(code: 'KWD', name: 'Kuwaiti Dinar', symbol: 'KD'),
  'QAR': CurrencyInfo(code: 'QAR', name: 'Qatari Riyal', symbol: 'QR'),
  'OMR': CurrencyInfo(code: 'OMR', name: 'Omani Rial', symbol: 'RO'),
  'BHD': CurrencyInfo(code: 'BHD', name: 'Bahraini Dinar', symbol: 'BD'),
  'KRW': CurrencyInfo(code: 'KRW', name: 'South Korean Won', symbol: '₩'),
  'BRL': CurrencyInfo(code: 'BRL', name: 'Brazilian Real', symbol: r'R$'),
  'TRY': CurrencyInfo(code: 'TRY', name: 'Turkish Lira', symbol: '₺'),
  'RUB': CurrencyInfo(code: 'RUB', name: 'Russian Ruble', symbol: '₽'),
  'ZAR': CurrencyInfo(code: 'ZAR', name: 'South African Rand', symbol: 'R'),
  'THB': CurrencyInfo(code: 'THB', name: 'Thai Baht', symbol: '฿'),
  'MYR': CurrencyInfo(code: 'MYR', name: 'Malaysian Ringgit', symbol: 'RM'),
  'IDR': CurrencyInfo(code: 'IDR', name: 'Indonesian Rupiah', symbol: 'Rp'),
  'PKR': CurrencyInfo(code: 'PKR', name: 'Pakistani Rupee', symbol: 'Rs'),
  'BDT': CurrencyInfo(code: 'BDT', name: 'Bangladeshi Taka', symbol: '৳'),
  'PHP': CurrencyInfo(code: 'PHP', name: 'Philippine Peso', symbol: '₱'),
  'VND': CurrencyInfo(code: 'VND', name: 'Vietnamese Dong', symbol: '₫'),
  'EGP': CurrencyInfo(code: 'EGP', name: 'Egyptian Pound', symbol: r'E£'),
  'MXN': CurrencyInfo(code: 'MXN', name: 'Mexican Peso', symbol: r'Mex$'),
  'HKD': CurrencyInfo(code: 'HKD', name: 'Hong Kong Dollar', symbol: r'HK$'),
};

class CurrencyScreen extends StatefulWidget {
  final StationeryTheme theme;
  const CurrencyScreen({super.key, required this.theme});

  @override
  State<CurrencyScreen> createState() => _CurrencyScreenState();
}

class _CurrencyScreenState extends State<CurrencyScreen> {
  final TextEditingController _amountCtrl = TextEditingController(text: '100');
  final FocusNode _amountFocus = FocusNode();
  final CurrencyRateService _fxService = CurrencyRateService();
  late String _fromCurrency;
  late String _toCurrency;
  double _convertedAmount = 0.0;

  Map<String, double> get _rates => _fxService.rates;
  bool get _isFetchingRates => _fxService.isFetching;

  @override
  void initState() {
    super.initState();
    _fromCurrency = _fxService.fromCurrency;
    _toCurrency = _fxService.toCurrency;
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    _fxService.addListener(_onFxServiceUpdated);
    _convertedAmount = _computeConvertedAmount();
    _loadCachedExchangeRates().then((_) {
      if (!mounted) return;
      _fromCurrency = _fxService.fromCurrency;
      _toCurrency = _fxService.toCurrency;
      _calculate();
      // If internet/data is active, automatically fetch real-time rates
      _fetchLiveExchangeRates(showFeedback: false);
    });
  }

  void _onFxServiceUpdated() {
    if (!mounted) return;
    _fromCurrency = _fxService.fromCurrency;
    _toCurrency = _fxService.toCurrency;
    _calculate();
  }

  @override
  void dispose() {
    _fxService.removeListener(_onFxServiceUpdated);
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    _amountFocus.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    return ToolerKeyboardHelper.handleNumericControllerKey(
      context: context,
      event: event,
      controller: _amountCtrl,
      focusNode: _amountFocus,
      allowDecimal: true,
      allowMinus: false,
      onChanged: _calculate,
    );
  }

  // --- PERSISTENCE: LOAD CACHED RATES ---
  Future<void> _loadCachedExchangeRates() async {
    await _fxService.loadCachedRates();
  }

  // --- REAL-TIME EXCHANGE RATES API ---
  Future<void> _fetchLiveExchangeRates({bool showFeedback = false}) async {
    final bool updated = await _fxService.refreshLiveRates(force: showFeedback);
    if (!mounted) return;
    _calculate();
    if (!showFeedback) return;

    if (updated) {
      SoundService().playClick();
      HapticFeedback.lightImpact();
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Text(
                "Real-time exchange rates updated!",
                style: GoogleFonts.plusJakartaSans(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF2ED573),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Offline mode: Using cached exchange rates ($lastUpdateLabel)",
            style: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 13),
          ),
          backgroundColor: Colors.grey.shade800,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  double _computeConvertedAmount() {
    final double? amount = double.tryParse(_amountCtrl.text);
    if (amount == null) {
      return 0.0;
    }

    final double fromRate = _rates[_fromCurrency] ?? 1.0;
    final double toRate = _rates[_toCurrency] ?? 1.0;

    // Convert from source to USD then USD to target
    final inUsd = amount / fromRate;
    return inUsd * toRate;
  }

  void _calculate() {
    final double result = _computeConvertedAmount();
    setState(() {
      _convertedAmount = result;
    });
  }

  void _swap() {
    SoundService().playClick();
    HapticFeedback.lightImpact();
    setState(() {
      final temp = _fromCurrency;
      _fromCurrency = _toCurrency;
      _toCurrency = temp;
      _convertedAmount = _computeConvertedAmount();
    });
    unawaited(
      _fxService.setSelectedPair(
        fromCurrency: _fromCurrency,
        toCurrency: _toCurrency,
      ),
    );
  }

  String get lastUpdateLabel => _fxService.lastUpdateLabel;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final double ratePerUnit = (_rates[_toCurrency] ?? 1.0) / (_rates[_fromCurrency] ?? 1.0);

    final fromInfo = kCurrencies[_fromCurrency] ??
        CurrencyInfo(code: _fromCurrency, name: _fromCurrency, symbol: _fromCurrency);
    final toInfo = kCurrencies[_toCurrency] ??
        CurrencyInfo(code: _toCurrency, name: _toCurrency, symbol: _toCurrency);

    return Scaffold(
      backgroundColor: theme.bg,
      body: Stack(
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: NotebookBackgroundPainter(mode: theme.mode),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. AMOUNT INPUT & CURRENCY PICKER CARD
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: theme.doodleCard(borderWidth: 2.5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Amount to Convert:",
                          style: theme.fontMono(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: theme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Amount Input Box
                        TextField(
                          controller: _amountCtrl,
                          focusNode: _amountFocus,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: GoogleFonts.spaceGrotesk(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                          onChanged: (_) => _calculate(),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: theme.bg,
                            prefixIcon: Padding(
                              padding: const EdgeInsets.only(left: 14, right: 10),
                              child: Text(
                                fromInfo.symbol,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: theme.primary,
                                ),
                              ),
                            ),
                            prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: theme.border, width: 2),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: theme.border, width: 2),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: theme.primary, width: 2.5),
                            ),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // From / Swap / To Currency Selection Row
                        Row(
                          children: [
                            // FROM CURRENCY BUTTON
                            Expanded(
                              child: _buildCurrencySelectorTile(
                                label: "From",
                                info: fromInfo,
                                onTap: () => _openCurrencyPicker(true),
                              ),
                            ),

                            // SWAP BUTTON
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: IconButton.filledTonal(
                                style: IconButton.styleFrom(
                                  backgroundColor: theme.primary.withValues(alpha: 0.15),
                                  shape: const CircleBorder(),
                                  padding: const EdgeInsets.all(12),
                                ),
                                icon: Icon(Icons.swap_horiz_rounded, size: 26, color: theme.primary),
                                tooltip: "Swap Currencies",
                                onPressed: _swap,
                              ),
                            ),

                            // TO CURRENCY BUTTON
                            Expanded(
                              child: _buildCurrencySelectorTile(
                                label: "To",
                                info: toInfo,
                                onTap: () => _openCurrencyPicker(false),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 2. CONVERTED RESULT DISPLAY CARD
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: theme.doodleCard(
                      color: theme.accent.withValues(alpha: 0.15),
                      borderWidth: 2.5,
                    ),
                    child: Column(
                      children: [
                        Text(
                          "EXCHANGE RESULT",
                          style: theme.fontMono(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: theme.textSecondary,
                          ),
                        ),

                        const SizedBox(height: 10),

                        // Formatted Converted Amount
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                toInfo.symbol,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  color: theme.primary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              SelectableText(
                                _formatAmount(_convertedAmount),
                                style: GoogleFonts.spaceGrotesk(
                                  fontSize: 38,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 8),

                        // Currency Name and Sign Badge (No country name)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CurrencySymbolBadge(
                              symbol: toInfo.symbol,
                              theme: theme,
                              size: 26,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              toInfo.name,
                              style: theme.fontDisplay(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: theme.primary,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 14),

                        // 1 Unit Exchange Rate Tag
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: theme.cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: theme.border, width: 1.5),
                          ),
                          child: Text(
                            "1 ${fromInfo.code} = ${ratePerUnit.toStringAsFixed(4)} ${toInfo.code}",
                            style: theme.fontMono(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: theme.text,
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),
                        Divider(color: theme.border.withValues(alpha: 0.6), height: 1),
                        const SizedBox(height: 10),

                        // LAST UPDATE TIMESTAMP & REFRESH BUTTON
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              "Last updated: $lastUpdateLabel",
                              style: theme.fontMono(
                                fontSize: 10,
                                color: theme.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            // Quick Refresh Icon Button
                            InkWell(
                              onTap: _isFetchingRates
                                  ? null
                                  : () => _fetchLiveExchangeRates(showFeedback: true),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: _isFetchingRates
                                    ? SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: theme.primary,
                                        ),
                                      )
                                    : Icon(
                                        Icons.sync_rounded,
                                        size: 15,
                                        color: theme.primary,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- CURRENCY SELECTOR BUTTON TILE ---
  Widget _buildCurrencySelectorTile({
    required String label,
    required CurrencyInfo info,
    required VoidCallback onTap,
  }) {
    final theme = widget.theme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.border, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.fontMono(
                fontSize: 10,
                color: theme.textSecondary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                // Currency Symbol Badge
                CurrencySymbolBadge(
                  symbol: info.symbol,
                  theme: theme,
                  size: 32,
                ),
                const SizedBox(width: 8),

                // Currency Code & Currency Name (NO country name)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.code,
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                      Text(
                        info.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.fontDisplay(
                          fontSize: 10,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: theme.textSecondary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- CURRENCY PICKER BOTTOM SHEET ---
  void _openCurrencyPicker(bool isFrom) {
    SoundService().playClick();
    String search = '';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final theme = widget.theme;
            final activeCode = isFrom ? _fromCurrency : _toCurrency;

            final filteredList = kCurrencies.values.where((c) {
              if (search.isEmpty) return true;
              final q = search.toLowerCase();
              return c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.72,
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border.all(color: theme.border, width: 1.5),
              ),
              child: Column(
                children: [
                  // Drag Handle
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),

                  // Header Title
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            isFrom ? "Select Source Currency" : "Select Target Currency",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.fontDisplay(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          "${filteredList.length} Currencies",
                          style: theme.fontMono(
                            fontSize: 11,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Search Bar
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: theme.border, width: 1.2),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 18, color: theme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: "Search by currency name or code...",
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(vertical: 10),
                              ),
                              style: theme.fontMono(fontSize: 13),
                              onChanged: (val) {
                                setModalState(() => search = val.trim());
                              },
                            ),
                          ),
                          if (search.isNotEmpty)
                            GestureDetector(
                              onTap: () => setModalState(() => search = ''),
                              child: Icon(Icons.cancel_rounded, size: 16, color: theme.textSecondary),
                            ),
                        ],
                      ),
                    ),
                  ),

                  Divider(color: theme.border),

                  // Currency List
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      itemCount: filteredList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (ctx, index) {
                        final item = filteredList[index];
                        final bool isSelected = item.code == activeCode;
                        final double rate = _rates[item.code] ?? 1.0;

                        return InkWell(
                          onTap: () {
                            SoundService().playClick();
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (isFrom) {
                                _fromCurrency = item.code;
                              } else {
                                _toCurrency = item.code;
                              }
                              _convertedAmount = _computeConvertedAmount();
                            });
                            unawaited(
                              _fxService.setSelectedPair(
                                fromCurrency: _fromCurrency,
                                toCurrency: _toCurrency,
                              ),
                            );
                            Navigator.pop(ctx);
                          },
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.primary.withValues(alpha: 0.12)
                                  : theme.cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected ? theme.primary : theme.border,
                                width: isSelected ? 1.8 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                // Symbol Badge
                                CurrencySymbolBadge(
                                  symbol: item.symbol,
                                  theme: theme,
                                  size: 38,
                                ),
                                const SizedBox(width: 12),

                                // Currency Name & Code (NO country name)
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: theme.fontDisplay(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: isSelected ? theme.primary : theme.text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        "${item.code} · Rate: ${rate.toStringAsFixed(2)} / USD",
                                        style: theme.fontMono(
                                          fontSize: 11,
                                          color: theme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Checkmark
                                if (isSelected)
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: theme.primary,
                                    size: 22,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _formatAmount(double val) {
    if (val >= 1000000) {
      return NumberFormat("#,##0.00").format(val);
    }
    return val.toStringAsFixed(2);
  }
}

/// ---------------------------------------------------------------------------
/// CURRENCY SYMBOL SVG-STYLED BADGE WITH UI TOUCH
/// ---------------------------------------------------------------------------
class CurrencySymbolBadge extends StatelessWidget {
  final String symbol;
  final StationeryTheme theme;
  final double size;

  const CurrencySymbolBadge({
    super.key,
    required this.symbol,
    required this.theme,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = theme.isDark;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark ? theme.cardBg : theme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(
          color: isDark ? theme.border : theme.primary.withValues(alpha: 0.35),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 4,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: Center(
        child: Text(
          symbol,
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(
            fontSize: size * 0.44,
            fontWeight: FontWeight.w800,
            color: theme.primary,
          ),
        ),
      ),
    );
  }
}
