import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/currency_rate_service.dart';
import '../services/sound_service.dart';
import '../services/weather_telemetry_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'tooler_hover_sheet.dart';
import 'tooler_svg_icons.dart';

/// Location-synced currency descriptor for display and center QR symbol.
class _LocaleCurrency {
  final String code;
  final String symbol;
  final int decimals;

  const _LocaleCurrency({
    required this.code,
    required this.symbol,
    this.decimals = 2,
  });
}

class _DonationTier {
  final String id;
  final String label;
  final IconData icon;
  final int inrAmount;
  final bool featured;

  const _DonationTier({
    required this.id,
    required this.label,
    required this.icon,
    required this.inrAmount,
    this.featured = false,
  });
}

class _InstalledPayApp {
  final String name;
  final String packageName;
  final Uint8List? iconBytes;

  const _InstalledPayApp({
    required this.name,
    required this.packageName,
    this.iconBytes,
  });
}

/// Oto-Music-inspired Support / Donate hover page adapted to Tooler's theme,
/// featuring Play Store placeholder, GitHub Sponsor, location-synced currency
/// tiers, styled rounded-module QR sheet, and installed banking/UPI app sync.
class DonateSupportSheet extends StatefulWidget {
  final StationeryTheme theme;

  const DonateSupportSheet({
    super.key,
    required this.theme,
  });

  static Future<void> show(
    BuildContext context, {
    required StationeryTheme theme,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: 'Donate',
      subtitle: '',
      tag: 'Support',
      theme: theme,
      child: DonateSupportSheet(theme: theme),
    );
  }

  /// Private backend payment target (never rendered directly in UI).
  static const String _backendPayee = 'aayushharinkhede@sbi';
  static const String _githubSponsorUrl =
      'https://github.com/sponsors/AyushHarinkhede';

  static String _buildPaymentUri({
    required int inrAmount,
    required String note,
  }) {
    return Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': _backendPayee,
        'pn': 'Tooler',
        'am': inrAmount.toString(),
        'cu': 'INR',
        'tn': note,
      },
    ).toString();
  }

  static const List<_DonationTier> _tiers = [
    _DonationTier(
      id: 'coffee',
      label: 'Buy me a cup of coffee',
      icon: Icons.coffee_rounded,
      inrAmount: 140,
      featured: true,
    ),
    _DonationTier(
      id: 'love',
      label: 'Your love',
      icon: Icons.favorite_border_rounded,
      inrAmount: 70,
    ),
    _DonationTier(
      id: 'movie',
      label: 'Buy me a movie ticket',
      icon: Icons.confirmation_number_outlined,
      inrAmount: 340,
    ),
    _DonationTier(
      id: 'pizza',
      label: 'Buy me a pizza',
      icon: Icons.local_pizza_outlined,
      inrAmount: 690,
    ),
    _DonationTier(
      id: 'meal',
      label: 'Buy me a meal',
      icon: Icons.fastfood_outlined,
      inrAmount: 1100,
    ),
  ];

  static _LocaleCurrency _currencyForCountry(String countryCode) {
    switch (countryCode.trim().toUpperCase()) {
      case 'US':
      case 'PR':
      case 'EC':
        return const _LocaleCurrency(code: 'USD', symbol: '\$');
      case 'GB':
      case 'UK':
        return const _LocaleCurrency(code: 'GBP', symbol: '£');
      case 'DE':
      case 'FR':
      case 'IT':
      case 'ES':
      case 'NL':
      case 'BE':
      case 'AT':
      case 'PT':
      case 'IE':
      case 'FI':
      case 'GR':
      case 'SK':
      case 'SI':
      case 'LT':
      case 'LV':
      case 'EE':
      case 'LU':
      case 'MT':
      case 'CY':
      case 'HR':
        return const _LocaleCurrency(code: 'EUR', symbol: '€');
      case 'JP':
        return const _LocaleCurrency(code: 'JPY', symbol: '¥', decimals: 0);
      case 'CN':
        return const _LocaleCurrency(code: 'CNY', symbol: '¥');
      case 'KR':
        return const _LocaleCurrency(code: 'KRW', symbol: '₩', decimals: 0);
      case 'CA':
        return const _LocaleCurrency(code: 'CAD', symbol: 'C\$');
      case 'AU':
        return const _LocaleCurrency(code: 'AUD', symbol: 'A\$');
      case 'NZ':
        return const _LocaleCurrency(code: 'NZD', symbol: 'NZ\$');
      case 'SG':
        return const _LocaleCurrency(code: 'SGD', symbol: 'S\$');
      case 'HK':
        return const _LocaleCurrency(code: 'HKD', symbol: 'HK\$');
      case 'AE':
        return const _LocaleCurrency(code: 'AED', symbol: 'AED ');
      case 'SA':
        return const _LocaleCurrency(code: 'SAR', symbol: 'SAR ');
      case 'CH':
        return const _LocaleCurrency(code: 'CHF', symbol: 'CHF ');
      case 'BR':
        return const _LocaleCurrency(code: 'BRL', symbol: 'R\$');
      case 'MX':
        return const _LocaleCurrency(code: 'MXN', symbol: 'MX\$');
      case 'ZA':
        return const _LocaleCurrency(code: 'ZAR', symbol: 'R');
      case 'ID':
        return const _LocaleCurrency(code: 'IDR', symbol: 'Rp', decimals: 0);
      case 'MY':
        return const _LocaleCurrency(code: 'MYR', symbol: 'RM');
      case 'TH':
        return const _LocaleCurrency(code: 'THB', symbol: '฿');
      case 'PH':
        return const _LocaleCurrency(code: 'PHP', symbol: '₱');
      case 'VN':
        return const _LocaleCurrency(code: 'VND', symbol: '₫', decimals: 0);
      case 'BD':
        return const _LocaleCurrency(code: 'BDT', symbol: '৳', decimals: 0);
      case 'PK':
        return const _LocaleCurrency(code: 'PKR', symbol: 'Rs ', decimals: 0);
      case 'LK':
        return const _LocaleCurrency(code: 'LKR', symbol: 'Rs ', decimals: 0);
      case 'NP':
        return const _LocaleCurrency(code: 'NPR', symbol: 'Rs ', decimals: 0);
      case 'RU':
        return const _LocaleCurrency(code: 'RUB', symbol: '₽', decimals: 0);
      case 'TR':
        return const _LocaleCurrency(code: 'TRY', symbol: '₺');
      case 'SE':
      case 'NO':
      case 'DK':
        return const _LocaleCurrency(code: 'EUR', symbol: '€');
      case 'IN':
      default:
        return const _LocaleCurrency(code: 'INR', symbol: '₹');
    }
  }

  static String _formatAmount(_LocaleCurrency currency, int inrAmount) {
    final double converted = currency.code == 'INR'
        ? inrAmount.toDouble()
        : inrAmount * CurrencyRateService().rateFor('INR', currency.code);
    final double safeVal =
        converted.isFinite && converted > 0 ? converted : inrAmount.toDouble();
    final fmt = currency.decimals == 0
        ? NumberFormat('#,##0')
        : NumberFormat('#,##0.00');
    return '${currency.symbol}${fmt.format(safeVal)}';
  }

  @override
  State<DonateSupportSheet> createState() => _DonateSupportSheetState();
}

class _DonateSupportSheetState extends State<DonateSupportSheet> {
  void _showPlayStoreComingSoon() {
    SoundService().playClick();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: theme.border, width: 1.2),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: theme.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.star_rounded,
                  size: 30,
                  color: theme.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Coming soon on Play Store',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                SoundService().playClick();
                Navigator.of(ctx).pop();
              },
              child: Text(
                'OK',
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w800,
                  color: theme.primary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openGithubSponsor() async {
    SoundService().playSpecialClick();
    final uri = Uri.parse(DonateSupportSheet._githubSponsorUrl);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open GitHub Sponsors.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open GitHub Sponsors.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _openTierQr(_DonationTier tier, _LocaleCurrency currency) {
    SoundService().playSpecialClick();
    _DonateQrHoverSheet.show(
      context,
      theme: widget.theme,
      tier: tier,
      currency: currency,
      displayAmount: DonateSupportSheet._formatAmount(currency, tier.inrAmount),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return AnimatedBuilder(
      animation: Listenable.merge([
        WeatherTelemetryService(),
        CurrencyRateService(),
      ]),
      builder: (context, _) {
        final country = WeatherTelemetryService().data.country;
        final currency = DonateSupportSheet._currencyForCountry(country);
        final featuredTier = DonateSupportSheet._tiers.first;
        final gridTiers = DonateSupportSheet._tiers.sublist(1);
        final onPrimary = ToolerTokens.onColor(theme.primary);

        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            // Hero Card (Oto Music style in Tooler theme colors)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: theme.isDark
                      ? [
                          theme.lavenderCard,
                          Color.lerp(theme.cardBg, theme.primary, 0.14) ??
                              theme.cardBg,
                        ]
                      : [
                          theme.cardBg,
                          theme.primary.withValues(alpha: 0.12),
                        ],
                ),
                border: Border.all(
                  color: theme.primary.withValues(alpha: 0.25),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: theme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: theme.primary.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.favorite_rounded,
                          size: 30,
                          color: onPrimary,
                        ),
                      ),
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 20,
                        color: theme.primary.withValues(alpha: 0.72),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  RichText(
                    text: TextSpan(
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: theme.text,
                        height: 1.15,
                      ),
                      children: [
                        const TextSpan(text: 'Thank you for using '),
                        TextSpan(
                          text: 'Tooler',
                          style: TextStyle(color: theme.primary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "It's made by one person, in spare hours. A tip, or a kind review, keeps it going. Either means the world.",
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Rate 5 stars card (Coming soon on Play Store)
            BouncyTap(
              key: const ValueKey('donate_rate_playstore_btn'),
              onTap: _showPlayStoreComingSoon,
              scaleFraction: 0.98,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: theme.border, width: 1.15),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: theme.lavenderCard,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.star_rounded,
                        size: 22,
                        color: theme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Rate 5 stars, it's free",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List.generate(
                              5,
                              (_) => Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Icon(
                                  Icons.star_rounded,
                                  size: 13,
                                  color: theme.primary.withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: theme.textSecondary,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Featured MOST LOVED wide pill card (Coffee)
            BouncyTap(
              key: ValueKey('donate_tier_${featuredTier.id}'),
              onTap: () => _openTierQr(featuredTier, currency),
              scaleFraction: 0.97,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                decoration: BoxDecoration(
                  color: theme.isDark
                      ? Color.lerp(theme.lavenderCard, theme.primary, 0.22)
                      : Color.lerp(theme.lavenderBubble, theme.primary, 0.16),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.45),
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: theme.primary.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        featuredTier.icon,
                        size: 24,
                        color: theme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'MOST LOVED',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: onPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            featuredTier.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      DonateSupportSheet._formatAmount(
                        currency,
                        featuredTier.inrAmount,
                      ),
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // 2x2 Grid of Support Tiers
            for (int i = 0; i < gridTiers.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildTierCard(
                      theme: theme,
                      tier: gridTiers[i],
                      currency: currency,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildTierCard(
                      theme: theme,
                      tier: gridTiers[i + 1],
                      currency: currency,
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 12),

            // GitHub Sponsors button
            BouncyTap(
              key: const ValueKey('donate_github_sponsor_btn'),
              onTap: _openGithubSponsor,
              scaleFraction: 0.98,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.35),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ToolerSvgIcon(
                      kind: ToolerSvgKind.brandGithub,
                      size: 20,
                      color: theme.text,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Sponsor on GitHub',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: theme.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.favorite_rounded,
                      size: 16,
                      color: theme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTierCard({
    required StationeryTheme theme,
    required _DonationTier tier,
    required _LocaleCurrency currency,
  }) {
    return BouncyTap(
      key: ValueKey('donate_tier_${tier.id}'),
      onTap: () => _openTierQr(tier, currency),
      scaleFraction: 0.96,
      child: Container(
        constraints: const BoxConstraints(minHeight: 126),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: theme.border, width: 1.15),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: theme.lavenderCard,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(tier.icon, size: 20, color: theme.primary),
            ),
            const SizedBox(height: 16),
            Text(
              tier.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DonateSupportSheet._formatAmount(currency, tier.inrAmount),
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// QR payment hover sheet matching the uploaded rounded-pill-dot QR reference,
/// with dynamic currency symbol badge, PAY pill button, and synced installed
/// banking/payment apps launcher row (zero raw payee ID or bank name in UI).
class _DonateQrHoverSheet extends StatefulWidget {
  final StationeryTheme theme;
  final _DonationTier tier;
  final _LocaleCurrency currency;
  final String displayAmount;

  const _DonateQrHoverSheet({
    required this.theme,
    required this.tier,
    required this.currency,
    required this.displayAmount,
  });

  static Future<void> show(
    BuildContext context, {
    required StationeryTheme theme,
    required _DonationTier tier,
    required _LocaleCurrency currency,
    required String displayAmount,
  }) {
    return ToolerHoverSheet.show<void>(
      context: context,
      title: 'Tooler',
      subtitle: '',
      tag: 'Support',
      theme: theme,
      child: _DonateQrHoverSheet(
        theme: theme,
        tier: tier,
        currency: currency,
        displayAmount: displayAmount,
      ),
    );
  }

  @override
  State<_DonateQrHoverSheet> createState() => _DonateQrHoverSheetState();
}

class _DonateQrHoverSheetState extends State<_DonateQrHoverSheet> {
  static const MethodChannel _paymentsChannel =
      MethodChannel('com.tooler.tooler/payments');

  List<_InstalledPayApp> _apps = const [];
  bool _loadingApps = true;

  String get _paymentUri => DonateSupportSheet._buildPaymentUri(
        inrAmount: widget.tier.inrAmount,
        note: 'Support Tooler',
      );

  @override
  void initState() {
    super.initState();
    _loadInstalledApps();
  }

  Future<void> _loadInstalledApps() async {
    if (kIsWeb || !Platform.isAndroid) {
      if (mounted) setState(() => _loadingApps = false);
      return;
    }
    try {
      final raw = await _paymentsChannel
          .invokeMethod<List<dynamic>>('getInstalledUpiApps');
      final list = <_InstalledPayApp>[];
      if (raw != null) {
        for (final item in raw) {
          if (item is Map) {
            final name = item['name']?.toString() ?? '';
            final pkg = item['packageName']?.toString() ?? '';
            final iconB64 = item['iconBase64']?.toString();
            Uint8List? iconBytes;
            if (iconB64 != null && iconB64.isNotEmpty) {
              try {
                iconBytes = base64Decode(iconB64);
              } catch (_) {}
            }
            if (name.isNotEmpty && pkg.isNotEmpty) {
              list.add(_InstalledPayApp(
                name: name,
                packageName: pkg,
                iconBytes: iconBytes,
              ));
            }
          }
        }
      }
      if (mounted) {
        setState(() {
          _apps = list;
          _loadingApps = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingApps = false);
    }
  }

  Future<void> _launchPayment({String? packageName}) async {
    SoundService().playSpecialClick();
    HapticFeedback.mediumImpact();
    bool launched = false;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _paymentsChannel.invokeMethod<bool>(
          'launchUpiIntent',
          {
            'uri': _paymentUri,
            'packageName': packageName,
          },
        );
        launched = res == true;
      } catch (_) {}
    }
    if (!launched) {
      try {
        launched = await launchUrl(
          Uri.parse(_paymentUri),
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {}
    }
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No supported payment app found on this device.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final symbolBadge = widget.currency.symbol.trim().length <= 2
        ? widget.currency.symbol.trim()
        : widget.currency.code;
    const darkInk = Color(0xFF0F172A);

    QrImage? qrImage;
    try {
      final code = QrCode(
        payload: QrPayload.fromString(_paymentUri),
        errorCorrectLevel: QrErrorCorrectLevel.high,
      );
      qrImage = QrImage(code);
    } catch (_) {}

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      children: [
        Center(
          child: Column(
            children: [
              Text(
                widget.tier.label,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.displayAmount,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: theme.primary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // White rounded QR card matching the uploaded design
        Center(
          child: Container(
            key: const ValueKey('donate_qr_card'),
            width: 268,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: theme.primary.withValues(alpha: 0.25),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: theme.isDark ? 0.42 : 0.10),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 228,
                  height: 228,
                  child: qrImage != null
                      ? CustomPaint(
                          painter: _StyledDonateQrPainter(
                            qrImage: qrImage,
                            inkColor: darkInk,
                            centerBadgeText: symbolBadge,
                          ),
                        )
                      : const Center(
                          child: Icon(
                            Icons.qr_code_2_rounded,
                            size: 160,
                            color: darkInk,
                          ),
                        ),
                ),
                const SizedBox(height: 16),
                BouncyTap(
                  key: const ValueKey('donate_qr_pay_btn'),
                  onTap: () => _launchPayment(),
                  scaleFraction: 0.96,
                  child: Container(
                    width: 150,
                    height: 42,
                    decoration: BoxDecoration(
                      color: darkInk,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'PAY',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 22),

        // Synced installed banking / payment apps section
        if (_loadingApps)
          Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: theme.primary,
              ),
            ),
          )
        else if (_apps.isNotEmpty) ...[
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: _apps.map((app) {
              return BouncyTap(
                key: ValueKey('donate_app_${app.packageName}'),
                onTap: () => _launchPayment(packageName: app.packageName),
                scaleFraction: 0.92,
                child: SizedBox(
                  width: 72,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: theme.border, width: 1.1),
                        ),
                        child: app.iconBytes != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  app.iconBytes!,
                                  fit: BoxFit.contain,
                                ),
                              )
                            : Icon(
                                Icons.account_balance_wallet_rounded,
                                size: 24,
                                color: theme.primary,
                              ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        app.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

/// Custom QR painter replicating the sleek rounded-eye, horizontal pill-bar,
/// circular-dot aesthetic from the Tooler reference QR with a center currency badge.
class _StyledDonateQrPainter extends CustomPainter {
  final QrImage qrImage;
  final Color inkColor;
  final String centerBadgeText;

  const _StyledDonateQrPainter({
    required this.qrImage,
    required this.inkColor,
    required this.centerBadgeText,
  });

  bool _isFinder(int r, int c, int n) {
    final topLeft = r < 7 && c < 7;
    final topRight = r < 7 && c >= n - 7;
    final botLeft = r >= n - 7 && c < 7;
    return topLeft || topRight || botLeft;
  }

  bool _isCenterCutout(int r, int c, int n) {
    final half = n / 2.0;
    final pad = n * 0.145;
    return (r + 0.5 - half).abs() < pad && (c + 0.5 - half).abs() < pad;
  }

  void _drawFinderEye(Canvas canvas, double x, double y, double cell) {
    final outerSize = cell * 7;
    final outerPaint = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = cell * 1.02;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          x + cell * 0.51,
          y + cell * 0.51,
          outerSize - cell * 1.02,
          outerSize - cell * 1.02,
        ),
        Radius.circular(cell * 1.5),
      ),
      outerPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x + cell * 2.0, y + cell * 2.0, cell * 3.0, cell * 3.0),
        Radius.circular(cell * 0.8),
      ),
      Paint()..color = inkColor,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = qrImage.moduleCount;
    final cell = size.width / n;
    final paint = Paint()
      ..color = inkColor
      ..style = PaintingStyle.fill;

    // 1. Rounded finder eyes
    _drawFinderEye(canvas, 0, 0, cell);
    _drawFinderEye(canvas, (n - 7) * cell, 0, cell);
    _drawFinderEye(canvas, 0, (n - 7) * cell, cell);

    // 2. Data modules: horizontal pill runs & circular isolated dots
    for (int r = 0; r < n; r++) {
      int c = 0;
      while (c < n) {
        if (_isFinder(r, c, n) ||
            _isCenterCutout(r, c, n) ||
            !qrImage.isDark(r, c)) {
          c++;
          continue;
        }
        int runEnd = c;
        while (runEnd + 1 < n &&
            !_isFinder(r, runEnd + 1, n) &&
            !_isCenterCutout(r, runEnd + 1, n) &&
            qrImage.isDark(r, runEnd + 1)) {
          runEnd++;
        }
        final runLen = runEnd - c + 1;
        final insetY = cell * 0.14;
        final h = cell - insetY * 2;
        if (runLen == 1) {
          canvas.drawCircle(
            Offset((c + 0.5) * cell, (r + 0.5) * cell),
            h * 0.48,
            paint,
          );
        } else {
          final rect = Rect.fromLTWH(
            c * cell + cell * 0.08,
            r * cell + insetY,
            runLen * cell - cell * 0.16,
            h,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(h / 2)),
            paint,
          );
        }
        c = runEnd + 1;
      }
    }

    // 3. Center rounded-square badge with live currency symbol
    final badgeSize = size.width * 0.23;
    final badgeRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: badgeSize,
      height: badgeSize,
    );
    final outerFrame = badgeRect.inflate(size.width * 0.032);
    canvas.drawRRect(
      RRect.fromRectAndRadius(outerFrame, Radius.circular(badgeSize * 0.34)),
      Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(outerFrame, Radius.circular(badgeSize * 0.34)),
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badgeRect, Radius.circular(badgeSize * 0.28)),
      Paint()..color = inkColor,
    );

    final fontScale = centerBadgeText.length <= 1
        ? 0.58
        : (centerBadgeText.length == 2 ? 0.42 : 0.30);
    final tp = TextPainter(
      text: TextSpan(
        text: centerBadgeText,
        style: GoogleFonts.plusJakartaSans(
          fontSize: math.max(10, badgeSize * fontScale),
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        badgeRect.center.dx - tp.width / 2,
        badgeRect.center.dy - tp.height / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _StyledDonateQrPainter old) =>
      old.qrImage != qrImage ||
      old.inkColor != inkColor ||
      old.centerBadgeText != centerBadgeText;
}
