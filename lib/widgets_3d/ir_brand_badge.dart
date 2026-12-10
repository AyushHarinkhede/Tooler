import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import 'brand_svg_logos.dart';

/// ---------------------------------------------------------------------------
/// CURATED HOME APPLIANCE & CONSUMER ELECTRONICS BRAND BADGES FOR IR REMOTE
/// ---------------------------------------------------------------------------
/// Uses authentic official SVG logos from [BrandSvgLogos] where available,
/// and brand-accurate color palettes + clean monograms/vector emblems for all
/// 55+ TV, AC, Set-Top Box, Fan, Audio, Projector, LED & Camera brands.
/// ---------------------------------------------------------------------------

class IrBrandStyle {
  final Color bg;
  final Color fg;
  final String monogram;
  final IconData? emblem;
  final String? svgOverride;
  final bool isRainbow;

  const IrBrandStyle({
    required this.bg,
    this.fg = Colors.white,
    required this.monogram,
    this.emblem,
    this.svgOverride,
    this.isRainbow = false,
  });
}

class IrBrandBadge extends StatelessWidget {
  final String brand;
  final double size;
  final double borderRadius;

  const IrBrandBadge({
    super.key,
    required this.brand,
    this.size = 36,
    this.borderRadius = 11,
  });

  static IrBrandStyle styleForBrand(String rawBrand) {
    final b = rawBrand.trim().toLowerCase();

    // Brands with full official SVG assets in BrandSvgLogos
    if (b.startsWith('samsung')) {
      return const IrBrandStyle(
        bg: Color(0xFF1428A0),
        monogram: 'S',
        svgOverride: BrandSvgLogos.samsungSvg,
      );
    }
    if (b == 'lg' || b.startsWith('lg ')) {
      return const IrBrandStyle(
        bg: Color(0xFFA50034),
        monogram: 'LG',
        svgOverride: BrandSvgLogos.lgSvg,
      );
    }
    if (b.startsWith('sony')) {
      return const IrBrandStyle(
        bg: Color(0xFF111111),
        monogram: 'SONY',
        svgOverride: BrandSvgLogos.sonySvg,
      );
    }
    if (b.contains('xiaomi') || b.contains('redmi') || b == 'mi') {
      return const IrBrandStyle(
        bg: Color(0xFFFF6900),
        monogram: 'mi',
        svgOverride: BrandSvgLogos.xiaomiSvg,
      );
    }
    if (b.startsWith('oneplus')) {
      return const IrBrandStyle(
        bg: Color(0xFFF5010C),
        monogram: '1+',
        svgOverride: BrandSvgLogos.oneplusSvg,
      );
    }
    if (b.startsWith('realme')) {
      return const IrBrandStyle(
        bg: Color(0xFFFFC915),
        fg: Color(0xFF111111),
        monogram: 'r',
        svgOverride: BrandSvgLogos.realmeSvg,
      );
    }
    if (b.contains('apple')) {
      return const IrBrandStyle(
        bg: Color(0xFF1A1A1F),
        monogram: '',
        svgOverride: BrandSvgLogos.appleSvg,
      );
    }
    if (b.contains('motorola')) {
      return const IrBrandStyle(
        bg: Color(0xFF001435),
        monogram: 'M',
        svgOverride: BrandSvgLogos.motorolaSvg,
      );
    }
    if (b.contains('nokia')) {
      return const IrBrandStyle(
        bg: Color(0xFF124191),
        monogram: 'N',
        svgOverride: BrandSvgLogos.nokiaSvg,
      );
    }

    // TV & Display Brands
    if (b.contains('tcl')) {
      return const IrBrandStyle(bg: Color(0xFFE30613), monogram: 'TCL');
    }
    if (b.contains('hisense')) {
      return const IrBrandStyle(bg: Color(0xFF00AAA6), monogram: 'Hi');
    }
    if (b.contains('panasonic')) {
      return const IrBrandStyle(bg: Color(0xFF005BAC), monogram: 'P');
    }
    if (b.contains('philips')) {
      return const IrBrandStyle(bg: Color(0xFF0B5ED7), monogram: 'PH');
    }
    if (b == 'vu' || b.startsWith('vu ')) {
      return const IrBrandStyle(bg: Color(0xFF1E293B), monogram: 'Vu');
    }
    if (b.contains('haier')) {
      return const IrBrandStyle(bg: Color(0xFF005596), monogram: 'Ha');
    }
    if (b.contains('toshiba')) {
      return const IrBrandStyle(bg: Color(0xFFE60012), monogram: 'T');
    }
    if (b.contains('sharp')) {
      return const IrBrandStyle(bg: Color(0xFFD9001B), monogram: 'SH');
    }
    if (b.contains('onida')) {
      return const IrBrandStyle(bg: Color(0xFFE11D48), monogram: 'ON');
    }
    if (b.contains('kodak')) {
      return const IrBrandStyle(
        bg: Color(0xFFFAB700),
        fg: Color(0xFF111111),
        monogram: 'K',
      );
    }
    if (b.contains('acer')) {
      return const IrBrandStyle(bg: Color(0xFF83B81A), monogram: 'ac');
    }
    if (b.contains('bpl') || b.contains('sansui')) {
      return const IrBrandStyle(bg: Color(0xFF2563EB), monogram: 'BPL');
    }
    if (b.contains('micromax') || b.contains('videocon')) {
      return const IrBrandStyle(bg: Color(0xFFF97316), monogram: 'MM');
    }

    // AC & Climate Brands
    if (b.contains('daikin')) {
      return const IrBrandStyle(bg: Color(0xFF0097E0), monogram: 'DK');
    }
    if (b.contains('voltas')) {
      return const IrBrandStyle(bg: Color(0xFF005BAA), monogram: 'V');
    }
    if (b.contains('blue star')) {
      return const IrBrandStyle(bg: Color(0xFF004B8D), monogram: 'BS');
    }
    if (b.contains('lloyd')) {
      return const IrBrandStyle(bg: Color(0xFFD92D20), monogram: 'LL');
    }
    if (b.contains('carrier')) {
      return const IrBrandStyle(bg: Color(0xFF00338D), monogram: 'Cr');
    }
    if (b.contains('hitachi')) {
      return const IrBrandStyle(bg: Color(0xFFCC0000), monogram: 'HT');
    }
    if (b.contains('whirlpool')) {
      return const IrBrandStyle(
        bg: Color(0xFFF5A623),
        fg: Color(0xFF111111),
        monogram: 'WP',
      );
    }
    if (b.contains('godrej')) {
      return const IrBrandStyle(bg: Color(0xFF8B2671), monogram: 'G');
    }
    if (b.contains('o general')) {
      return const IrBrandStyle(bg: Color(0xFF0F766E), monogram: 'OG');
    }
    if (b.contains('mitsubishi')) {
      return const IrBrandStyle(bg: Color(0xFFE60012), monogram: 'ME');
    }
    if (b.contains('gree')) {
      return const IrBrandStyle(bg: Color(0xFF0284C7), monogram: 'GR');
    }
    if (b.contains('midea')) {
      return const IrBrandStyle(bg: Color(0xFF0092D8), monogram: 'Md');
    }
    if (b.contains('ifb') || b.contains('croma')) {
      return const IrBrandStyle(bg: Color(0xFF0F9D8A), monogram: 'IFB');
    }

    // Set-Top Box / DTH Brands
    if (b.contains('tata')) {
      return const IrBrandStyle(bg: Color(0xFFE20074), monogram: 'TP');
    }
    if (b.contains('airtel')) {
      return const IrBrandStyle(bg: Color(0xFFE40000), monogram: 'A');
    }
    if (b.contains('dish')) {
      return const IrBrandStyle(bg: Color(0xFFF58220), monogram: 'DT');
    }
    if (b.contains('d2h')) {
      return const IrBrandStyle(bg: Color(0xFF7C3AED), monogram: 'd2h');
    }
    if (b.contains('sun direct')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'SUN',
      );
    }
    if (b.contains('jio')) {
      return const IrBrandStyle(bg: Color(0xFF0A2885), monogram: 'Jio');
    }
    if (b.contains('den') || b.contains('hathway') || b.contains('gtpl')) {
      return const IrBrandStyle(bg: Color(0xFF0284C7), monogram: 'STB');
    }
    if (b.contains('free dish')) {
      return const IrBrandStyle(bg: Color(0xFF15803D), monogram: 'DD');
    }

    // Fan & Cooler Brands
    if (b.contains('atomberg')) {
      return const IrBrandStyle(bg: Color(0xFF0F172A), monogram: 'At');
    }
    if (b.contains('orient')) {
      return const IrBrandStyle(bg: Color(0xFFF97316), monogram: 'OR');
    }
    if (b.contains('crompton')) {
      return const IrBrandStyle(bg: Color(0xFF0369A1), monogram: 'CR');
    }
    if (b.contains('havells')) {
      return const IrBrandStyle(bg: Color(0xFFE31E24), monogram: 'HV');
    }
    if (b.contains('usha') || b.contains('bajaj') || b.contains('luminous')) {
      return const IrBrandStyle(bg: Color(0xFFDC2626), monogram: 'UB');
    }
    if (b.contains('symphony') || b.contains('kenstar')) {
      return const IrBrandStyle(bg: Color(0xFF0891B2), monogram: 'SY');
    }
    if (b.contains('dyson')) {
      return const IrBrandStyle(bg: Color(0xFF6D28D9), monogram: 'dy');
    }

    // Audio & Soundbar Brands
    if (b.contains('jbl')) {
      return const IrBrandStyle(bg: Color(0xFFFF3300), monogram: 'JBL');
    }
    if (b.contains('boat') || b.contains('zebronics')) {
      return const IrBrandStyle(bg: Color(0xFFED1C24), monogram: 'bA');
    }
    if (b.contains('bose')) {
      return const IrBrandStyle(bg: Color(0xFF18181B), monogram: 'BOSE');
    }
    if (b.contains('yamaha') || b.contains('denon')) {
      return const IrBrandStyle(bg: Color(0xFF4B1D77), monogram: 'YM');
    }

    // Projector Brands
    if (b.contains('epson')) {
      return const IrBrandStyle(bg: Color(0xFF003399), monogram: 'EP');
    }
    if (b.contains('benq')) {
      return const IrBrandStyle(bg: Color(0xFF68217A), monogram: 'BQ');
    }
    if (b.contains('optoma') || b.contains('viewsonic')) {
      return const IrBrandStyle(bg: Color(0xFFEA580C), monogram: 'OP');
    }
    if (b.contains('wanbo') || b.contains('xgimi') || b.contains('portronics')) {
      return const IrBrandStyle(bg: Color(0xFF334155), monogram: 'PJ');
    }

    // LED & Camera Brands
    if (b.contains('rgb')) {
      return const IrBrandStyle(
        bg: Color(0xFFEC4899),
        monogram: 'RGB',
        emblem: Icons.light_mode_rounded,
        isRainbow: true,
      );
    }
    if (b.contains('syska') || b.contains('wipro') || b.contains('halonix')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'LED',
        emblem: Icons.lightbulb_rounded,
      );
    }
    if (b.contains('canon')) {
      return const IrBrandStyle(bg: Color(0xFFBC0024), monogram: 'C');
    }
    if (b.contains('nikon')) {
      return const IrBrandStyle(
        bg: Color(0xFFFFD100),
        fg: Color(0xFF111111),
        monogram: 'N',
      );
    }

    final clean = rawBrand.trim();
    final letter = clean.isEmpty ? 'R' : clean.characters.first.toUpperCase();
    return IrBrandStyle(bg: const Color(0xFF4F46E5), monogram: letter);
  }

  @override
  Widget build(BuildContext context) {
    final style = styleForBrand(brand);

    if (style.svgOverride != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: style.bg.withValues(alpha: 0.22),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: SvgPicture.string(
            style.svgOverride!,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    final mono = style.monogram;
    final fontSize = mono.length >= 4
        ? size * 0.25
        : (mono.length == 3
            ? size * 0.29
            : (mono.length == 2 ? size * 0.36 : size * 0.44));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: style.isRainbow
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFEF4444),
                  Color(0xFFF59E0B),
                  Color(0xFF10B981),
                  Color(0xFF3B82F6),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  style.bg,
                  Color.lerp(style.bg, Colors.black, 0.20) ?? style.bg,
                ],
              ),
        boxShadow: [
          BoxShadow(
            color: style.bg.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: style.emblem != null
          ? Icon(style.emblem, size: size * 0.54, color: style.fg)
          : Text(
              mono,
              maxLines: 1,
              style: GoogleFonts.plusJakartaSans(
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: style.fg,
              ),
            ),
    );
  }
}
