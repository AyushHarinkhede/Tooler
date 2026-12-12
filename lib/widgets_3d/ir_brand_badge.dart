import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import 'brand_svg_logos.dart';
import 'ir_brand_svg_logos.dart';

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
    if (b.contains('infinix')) {
      return const IrBrandStyle(
        bg: Color(0xFF00C269),
        monogram: 'IN',
        svgOverride: BrandSvgLogos.infinixSvg,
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
    if (b.contains('roku')) {
      return const IrBrandStyle(
        bg: Color(0xFF662D91),
        monogram: 'Rk',
        svgOverride: IrBrandSvgLogos.rokuSvg,
      );
    }
    if (b.contains('vizio')) {
      return const IrBrandStyle(
        bg: Color(0xFF111827),
        monogram: 'V',
        svgOverride: IrBrandSvgLogos.vizioSvg,
      );
    }
    if (b.contains('fire tv') || b.contains('amazon')) {
      return const IrBrandStyle(
        bg: Color(0xFF1E293B),
        monogram: 'FTV',
        svgOverride: IrBrandSvgLogos.fireTvSvg,
      );
    }

    // TV & Display Brands
    if (b.contains('tcl')) {
      return const IrBrandStyle(
        bg: Color(0xFFE30613),
        monogram: 'TCL',
        svgOverride: IrBrandSvgLogos.tclSvg,
      );
    }
    if (b.contains('hisense')) {
      return const IrBrandStyle(
        bg: Color(0xFF00AAA6),
        monogram: 'Hi',
        svgOverride: IrBrandSvgLogos.hisenseSvg,
      );
    }
    if (b.contains('panasonic')) {
      return const IrBrandStyle(
        bg: Color(0xFF005BAC),
        monogram: 'P',
        svgOverride: IrBrandSvgLogos.panasonicSvg,
      );
    }
    if (b.contains('philips')) {
      return const IrBrandStyle(
        bg: Color(0xFF0B5ED7),
        monogram: 'PH',
        svgOverride: IrBrandSvgLogos.philipsSvg,
      );
    }
    if (b == 'vu' || b.startsWith('vu ')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F172A),
        monogram: 'Vu',
        svgOverride: IrBrandSvgLogos.vuSvg,
      );
    }
    if (b.contains('haier')) {
      return const IrBrandStyle(
        bg: Color(0xFF005596),
        monogram: 'Ha',
        svgOverride: IrBrandSvgLogos.haierSvg,
      );
    }
    if (b.contains('toshiba')) {
      return const IrBrandStyle(
        bg: Color(0xFFE60012),
        monogram: 'T',
        svgOverride: IrBrandSvgLogos.toshibaSvg,
      );
    }
    if (b.contains('sharp')) {
      return const IrBrandStyle(
        bg: Color(0xFFD9001B),
        monogram: 'SH',
        svgOverride: IrBrandSvgLogos.sharpSvg,
      );
    }
    if (b.contains('onida')) {
      return const IrBrandStyle(
        bg: Color(0xFFE11D48),
        monogram: 'ON',
        svgOverride: IrBrandSvgLogos.onidaSvg,
      );
    }
    if (b.contains('kodak')) {
      return const IrBrandStyle(
        bg: Color(0xFFFAB700),
        fg: Color(0xFF111111),
        monogram: 'K',
        svgOverride: IrBrandSvgLogos.kodakSvg,
      );
    }
    if (b.contains('acer')) {
      return const IrBrandStyle(
        bg: Color(0xFF83B81A),
        monogram: 'ac',
        svgOverride: IrBrandSvgLogos.acerSvg,
      );
    }
    if (b.contains('bpl') || b.contains('sansui')) {
      return const IrBrandStyle(
        bg: Color(0xFF1D4ED8),
        monogram: 'BPL',
        svgOverride: IrBrandSvgLogos.bplSansuiSvg,
      );
    }
    if (b.contains('micromax') || b.contains('videocon')) {
      return const IrBrandStyle(
        bg: Color(0xFFF97316),
        monogram: 'MM',
        svgOverride: IrBrandSvgLogos.micromaxSvg,
      );
    }

    // AC & Climate Brands
    if (b.contains('daikin')) {
      return const IrBrandStyle(
        bg: Color(0xFF0097E0),
        monogram: 'DK',
        svgOverride: IrBrandSvgLogos.daikinSvg,
      );
    }
    if (b.contains('voltas')) {
      return const IrBrandStyle(
        bg: Color(0xFF005BAA),
        monogram: 'V',
        svgOverride: IrBrandSvgLogos.voltasSvg,
      );
    }
    if (b.contains('lg ac') || b.contains('lg air')) {
      return const IrBrandStyle(
        bg: Color(0xFFA50034),
        monogram: 'LG',
        svgOverride: IrBrandSvgLogos.lgAcSvg,
      );
    }
    if (b.contains('samsung ac') || b.contains('samsung air')) {
      return const IrBrandStyle(
        bg: Color(0xFF1428A0),
        monogram: 'SA',
        svgOverride: IrBrandSvgLogos.samsungAcSvg,
      );
    }
    if (b.contains('panasonic ac') || b.contains('panasonic air')) {
      return const IrBrandStyle(
        bg: Color(0xFF005BAC),
        monogram: 'PA',
        svgOverride: IrBrandSvgLogos.panasonicAcSvg,
      );
    }
    if (b.contains('philips ac') || b.contains('philips air')) {
      return const IrBrandStyle(
        bg: Color(0xFF0B5ED7),
        monogram: 'PH',
        svgOverride: IrBrandSvgLogos.philipsAcSvg,
      );
    }
    if (b.contains('sony ac') || b.contains('sony air')) {
      return const IrBrandStyle(
        bg: Color(0xFF111111),
        monogram: 'SY',
        svgOverride: IrBrandSvgLogos.sonyAcSvg,
      );
    }
    if (b.contains('xiaomi ac') || b.contains('mi ac')) {
      return const IrBrandStyle(
        bg: Color(0xFFFF6900),
        monogram: 'XA',
        svgOverride: IrBrandSvgLogos.xiaomiAcSvg,
      );
    }
    if (b.contains('realme ac') || b.contains('realme air')) {
      return const IrBrandStyle(
        bg: Color(0xFFFFC915),
        fg: Color(0xFF111111),
        monogram: 'RA',
        svgOverride: IrBrandSvgLogos.realmeAcSvg,
      );
    }
    if (b.contains('blue star')) {
      return const IrBrandStyle(
        bg: Color(0xFF004B8D),
        monogram: 'BS',
        svgOverride: IrBrandSvgLogos.blueStarSvg,
      );
    }
    if (b.contains('lloyd')) {
      return const IrBrandStyle(
        bg: Color(0xFFC8102E),
        monogram: 'LL',
        svgOverride: IrBrandSvgLogos.lloydSvg,
      );
    }
    if (b.contains('carrier')) {
      return const IrBrandStyle(
        bg: Color(0xFF00338D),
        monogram: 'Cr',
        svgOverride: IrBrandSvgLogos.carrierSvg,
      );
    }
    if (b.contains('hitachi')) {
      return const IrBrandStyle(
        bg: Color(0xFFCC0000),
        monogram: 'HT',
        svgOverride: IrBrandSvgLogos.hitachiSvg,
      );
    }
    if (b.contains('whirlpool')) {
      return const IrBrandStyle(
        bg: Color(0xFF1E293B),
        fg: Color(0xFFF5A623),
        monogram: 'WP',
        svgOverride: IrBrandSvgLogos.whirlpoolSvg,
      );
    }
    if (b.contains('godrej')) {
      return const IrBrandStyle(
        bg: Color(0xFF8B2671),
        monogram: 'G',
        svgOverride: IrBrandSvgLogos.godrejSvg,
      );
    }
    if (b.contains('o general')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F766E),
        monogram: 'OG',
        svgOverride: IrBrandSvgLogos.oGeneralSvg,
      );
    }
    if (b.contains('mitsubishi')) {
      return const IrBrandStyle(
        bg: Color(0xFF18181B),
        monogram: 'ME',
        svgOverride: IrBrandSvgLogos.mitsubishiSvg,
      );
    }
    if (b.contains('gree')) {
      return const IrBrandStyle(
        bg: Color(0xFF0284C7),
        monogram: 'GR',
        svgOverride: IrBrandSvgLogos.greeSvg,
      );
    }
    if (b.contains('midea')) {
      return const IrBrandStyle(
        bg: Color(0xFF0092D8),
        monogram: 'Md',
        svgOverride: IrBrandSvgLogos.mideaSvg,
      );
    }
    if (b.contains('ifb') || b.contains('croma')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F9D8A),
        monogram: 'IFB',
        svgOverride: IrBrandSvgLogos.ifbCromaSvg,
      );
    }
    if (b.contains('videocon')) {
      return const IrBrandStyle(
        bg: Color(0xFFF97316),
        monogram: 'VC',
        svgOverride: IrBrandSvgLogos.videoconSvg,
      );
    }

    // Set-Top Box / DTH Brands
    if (b.contains('tata')) {
      return const IrBrandStyle(
        bg: Color(0xFFE20074),
        monogram: 'TP',
        svgOverride: IrBrandSvgLogos.tataPlaySvg,
      );
    }
    if (b.contains('airtel')) {
      return const IrBrandStyle(
        bg: Color(0xFFE40000),
        monogram: 'A',
        svgOverride: IrBrandSvgLogos.airtelSvg,
      );
    }
    if (b.contains('dish')) {
      if (b.contains('free dish')) {
        return const IrBrandStyle(
          bg: Color(0xFF15803D),
          monogram: 'DD',
          svgOverride: IrBrandSvgLogos.ddFreeDishSvg,
        );
      }
      return const IrBrandStyle(
        bg: Color(0xFFF58220),
        monogram: 'DT',
        svgOverride: IrBrandSvgLogos.dishTvSvg,
      );
    }
    if (b.contains('d2h')) {
      return const IrBrandStyle(
        bg: Color(0xFF7C3AED),
        monogram: 'd2h',
        svgOverride: IrBrandSvgLogos.d2hSvg,
      );
    }
    if (b.contains('sun direct')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'SUN',
        svgOverride: IrBrandSvgLogos.sunDirectSvg,
      );
    }
    if (b.contains('jio')) {
      return const IrBrandStyle(
        bg: Color(0xFF0A2885),
        monogram: 'Jio',
        svgOverride: IrBrandSvgLogos.jioSvg,
      );
    }
    if (b.contains('den') || b.contains('hathway') || b.contains('gtpl')) {
      return const IrBrandStyle(
        bg: Color(0xFF0284C7),
        monogram: 'STB',
        svgOverride: IrBrandSvgLogos.cableStbSvg,
      );
    }
    if (b.contains('free dish')) {
      return const IrBrandStyle(
        bg: Color(0xFF15803D),
        monogram: 'DD',
        svgOverride: IrBrandSvgLogos.ddFreeDishSvg,
      );
    }

    // Fan & Cooler Brands
    if (b.contains('atomberg')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F172A),
        monogram: 'At',
        svgOverride: IrBrandSvgLogos.atombergSvg,
      );
    }
    if (b.contains('orient')) {
      return const IrBrandStyle(
        bg: Color(0xFFF97316),
        monogram: 'OR',
        svgOverride: IrBrandSvgLogos.orientSvg,
      );
    }
    if (b.contains('crompton')) {
      return const IrBrandStyle(
        bg: Color(0xFF0369A1),
        monogram: 'CR',
        svgOverride: IrBrandSvgLogos.cromptonSvg,
      );
    }
    if (b.contains('havells')) {
      return const IrBrandStyle(
        bg: Color(0xFFE31E24),
        monogram: 'HV',
        svgOverride: IrBrandSvgLogos.havellsSvg,
      );
    }
    if (b.contains('usha') || b.contains('bajaj') || b.contains('luminous')) {
      return const IrBrandStyle(
        bg: Color(0xFFDC2626),
        monogram: 'UB',
        svgOverride: IrBrandSvgLogos.ushaBajajSvg,
      );
    }
    if (b.contains('luminous')) {
      return const IrBrandStyle(
        bg: Color(0xFFDC2626),
        monogram: 'LM',
        svgOverride: IrBrandSvgLogos.luminousSvg,
      );
    }
    if (b.contains('symphony') || b.contains('kenstar')) {
      return const IrBrandStyle(
        bg: Color(0xFF0891B2),
        monogram: 'SY',
        svgOverride: IrBrandSvgLogos.symphonySvg,
      );
    }
    if (b.contains('kenstar')) {
      return const IrBrandStyle(
        bg: Color(0xFF0891B2),
        monogram: 'KS',
        svgOverride: IrBrandSvgLogos.kenstarSvg,
      );
    }
    if (b.contains('dyson')) {
      return const IrBrandStyle(
        bg: Color(0xFF5B21B6),
        monogram: 'dy',
        svgOverride: IrBrandSvgLogos.dysonSvg,
      );
    }

    // Audio & Soundbar Brands
    if (b.contains('jbl')) {
      return const IrBrandStyle(
        bg: Color(0xFFFF3300),
        monogram: 'JBL',
        svgOverride: IrBrandSvgLogos.jblSvg,
      );
    }
    if (b.contains('boat') || b.contains('zebronics')) {
      return const IrBrandStyle(
        bg: Color(0xFFE11D48),
        monogram: 'bA',
        svgOverride: IrBrandSvgLogos.boatSvg,
      );
    }
    if (b.contains('zebronics')) {
      return const IrBrandStyle(
        bg: Color(0xFFE11D48),
        monogram: 'ZB',
        svgOverride: IrBrandSvgLogos.zebronicsSvg,
      );
    }
    if (b.contains('bose')) {
      return const IrBrandStyle(
        bg: Color(0xFF18181B),
        monogram: 'BOSE',
        svgOverride: IrBrandSvgLogos.boseSvg,
      );
    }
    if (b.contains('sony audio') || b.contains('sony sound') || b.contains('sony ht')) {
      return const IrBrandStyle(
        bg: Color(0xFF111111),
        monogram: 'SONY',
        svgOverride: IrBrandSvgLogos.sonyAudioSvg,
      );
    }
    if (b.contains('samsung sound') || b.contains('samsung audio') || b.contains('samsung bar')) {
      return const IrBrandStyle(
        bg: Color(0xFF1428A0),
        monogram: 'SS',
        svgOverride: IrBrandSvgLogos.samsungSoundbarSvg,
      );
    }
    if (b.contains('yamaha') || b.contains('denon')) {
      return const IrBrandStyle(
        bg: Color(0xFF4B1D77),
        monogram: 'YM',
        svgOverride: IrBrandSvgLogos.yamahaSvg,
      );
    }
    if (b.contains('denon')) {
      return const IrBrandStyle(
        bg: Color(0xFF4B1D77),
        monogram: 'DN',
        svgOverride: IrBrandSvgLogos.denonSvg,
      );
    }
    if (b.contains('marshall')) {
      return const IrBrandStyle(
        bg: Color(0xFF18181B),
        monogram: 'M',
        svgOverride: IrBrandSvgLogos.marshallSvg,
      );
    }
    if (b.contains('onkyo') || b.contains('pioneer')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F172A),
        monogram: 'ONK',
        svgOverride: IrBrandSvgLogos.onkyoSvg,
      );
    }
    if (b.contains('pioneer')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F172A),
        monogram: 'PIO',
        svgOverride: IrBrandSvgLogos.pioneerSvg,
      );
    }

    // Projector Brands
    if (b.contains('epson')) {
      return const IrBrandStyle(
        bg: Color(0xFF003399),
        monogram: 'EP',
        svgOverride: IrBrandSvgLogos.epsonSvg,
      );
    }
    if (b.contains('benq')) {
      return const IrBrandStyle(
        bg: Color(0xFF68217A),
        monogram: 'BQ',
        svgOverride: IrBrandSvgLogos.benqSvg,
      );
    }
    if (b.contains('optoma') || b.contains('viewsonic')) {
      return const IrBrandStyle(
        bg: Color(0xFFEA580C),
        monogram: 'OP',
        svgOverride: IrBrandSvgLogos.optomaViewSonicSvg,
      );
    }
    if (b.contains('wanbo') || b.contains('xgimi') || b.contains('portronics')) {
      return const IrBrandStyle(
        bg: Color(0xFF334155),
        monogram: 'PJ',
        svgOverride: IrBrandSvgLogos.wanboProjectorSvg,
      );
    }
    if (b.contains('xgimi')) {
      return const IrBrandStyle(
        bg: Color(0xFF334155),
        monogram: 'XG',
        svgOverride: IrBrandSvgLogos.xgimiSvg,
      );
    }
    if (b.contains('portronics')) {
      return const IrBrandStyle(
        bg: Color(0xFF334155),
        monogram: 'PT',
        svgOverride: IrBrandSvgLogos.portronicsSvg,
      );
    }

    // LED & Camera Brands
    if (b.contains('rgb')) {
      return const IrBrandStyle(
        bg: Color(0xFFEC4899),
        monogram: 'RGB',
        svgOverride: IrBrandSvgLogos.rgbLedSvg,
        isRainbow: true,
      );
    }
    if (b.contains('syska')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'LED',
        svgOverride: IrBrandSvgLogos.syskaSvg,
      );
    }
    if (b.contains('wipro')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'LED',
        svgOverride: IrBrandSvgLogos.wiproSvg,
      );
    }
    if (b.contains('halonix')) {
      return const IrBrandStyle(
        bg: Color(0xFFF59E0B),
        fg: Color(0xFF111111),
        monogram: 'LED',
        svgOverride: IrBrandSvgLogos.halonixSvg,
      );
    }
    if (b.contains('canon')) {
      return const IrBrandStyle(
        bg: Color(0xFFBC0024),
        monogram: 'C',
        svgOverride: IrBrandSvgLogos.canonSvg,
      );
    }
    if (b.contains('nikon')) {
      return const IrBrandStyle(
        bg: Color(0xFFFFD100),
        fg: Color(0xFF111111),
        monogram: 'N',
        svgOverride: IrBrandSvgLogos.nikonSvg,
      );
    }
    if (b.contains('fuji')) {
      return const IrBrandStyle(
        bg: Color(0xFF0F172A),
        monogram: 'F',
        svgOverride: IrBrandSvgLogos.fujifilmSvg,
      );
    }
    if (b.contains('sony camera') || b.contains('sony alpha')) {
      return const IrBrandStyle(
        bg: Color(0xFF111111),
        monogram: 'SC',
        svgOverride: IrBrandSvgLogos.sonyCameraSvg,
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
