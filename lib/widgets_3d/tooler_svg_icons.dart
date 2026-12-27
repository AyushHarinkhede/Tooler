import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// UI-matched stationery vector icon variants replacing legacy emoji glyphs.
enum ToolerSvgKind {
  faceCool,
  faceDizzy,
  faceHappy,
  faceFocus,
  crown,
  century,
  sparkle,
  medal,
  pin,
  hourglass,
  checkCircle,
  arrowLeft,
  arrowRight,
  arrowUp,
  arrowDown,
  skipNext,
  heart,
  star,
  trophy,
  cloudDownload,
  packageBox,
  speedMeter,
  shieldCheck,
  brandMail,
  brandGithub,
  brandLinkedin,
  brandInstagram,
}

/// Crisp vector SVG icon widget tinted dynamically to match Tooler's active theme.
class ToolerSvgIcon extends StatelessWidget {
  final ToolerSvgKind kind;
  final double size;
  final Color color;

  const ToolerSvgIcon({
    super.key,
    required this.kind,
    this.size = 16,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _rawSvgFor(kind),
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  static String _rawSvgFor(ToolerSvgKind kind) {
    switch (kind) {
      case ToolerSvgKind.faceCool:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><path d="M5.5 9.5h5v2.5a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2V9.5z" fill="currentColor"/><path d="M13.5 9.5h5v2.5a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2V9.5z" fill="currentColor"/><path d="M10.5 10.5h3"/><path d="M8.5 16c1.2 1.3 5.8 1.3 7 0"/></svg>''';
      case ToolerSvgKind.faceDizzy:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><path d="M7.5 8.5l2.5 2.5m0-2.5L7.5 11"/><path d="M14 8.5l2.5 2.5m0-2.5L14 11"/><path d="M8.5 16.5c1.5-1.5 5.5-1.5 7 0"/></svg>''';
      case ToolerSvgKind.faceHappy:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><circle cx="9" cy="10" r="1" fill="currentColor"/><circle cx="15" cy="10" r="1" fill="currentColor"/><path d="M8 14.5c1.2 1.8 6.8 1.8 8 0"/></svg>''';
      case ToolerSvgKind.faceFocus:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><circle cx="9" cy="10" r="1.2" fill="currentColor"/><circle cx="15" cy="10" r="1.2" fill="currentColor"/><path d="M7 7.5h3.5M14 15.5h-4"/></svg>''';
      case ToolerSvgKind.crown:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 18h18l-1.5-10-4.5 4-3-6-3 6-4.5-4z"/><path d="M4 21h16"/></svg>''';
      case ToolerSvgKind.century:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><path d="M6.5 9.5v5M10.5 9.5a2 2.5 0 1 0 0 5a2 2.5 0 1 0 0-5zM16.5 9.5a2 2.5 0 1 0 0 5a2 2.5 0 1 0 0-5z"/></svg>''';
      case ToolerSvgKind.sparkle:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l2.2 6.8L21 12l-6.8 2.2L12 21l-2.2-6.8L3 12l6.8-2.2z"/></svg>''';
      case ToolerSvgKind.medal:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="14" r="6"/><path d="M8.5 3h7L13 8.5h-2z"/></svg>''';
      case ToolerSvgKind.pin:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21s-6-5.2-6-10.5a6 6 0 1 1 12 0C18 15.8 12 21 12 21z"/><circle cx="12" cy="10.5" r="2.2"/></svg>''';
      case ToolerSvgKind.hourglass:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 3h12M6 21h12M7.5 3v4.5L12 12l4.5-4.5V3M7.5 21v-4.5L12 12l4.5 4.5V21"/></svg>''';
      case ToolerSvgKind.checkCircle:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><path d="M8.5 12.2l2.4 2.4 4.8-5.2"/></svg>''';
      case ToolerSvgKind.arrowLeft:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><path d="M19 12H5m6-6l-6 6 6 6"/></svg>''';
      case ToolerSvgKind.arrowRight:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12h14m-6-6l6 6-6 6"/></svg>''';
      case ToolerSvgKind.arrowUp:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><path d="M12 19V5m-6 6l6-6 6 6"/></svg>''';
      case ToolerSvgKind.arrowDown:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><path d="M12 5v14m-6-6l6 6 6-6"/></svg>''';
      case ToolerSvgKind.skipNext:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M5 5l10 7-10 7V5z" fill="currentColor"/><path d="M19 5v14"/></svg>''';
      case ToolerSvgKind.heart:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20.2C7 16.4 3.5 13.1 3.5 8.8A4.8 4.8 0 0 1 12 6a4.8 4.8 0 0 1 8.5 2.8c0 4.3-3.5 7.6-8.5 11.4z" fill="currentColor"/></svg>''';
      case ToolerSvgKind.star:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l2.8 5.7 6.2.9-4.5 4.4 1.1 6.2L12 17.3 6.4 20.2l1.1-6.2L3 9.6l6.2-.9z" fill="currentColor"/></svg>''';
      case ToolerSvgKind.trophy:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 4h10v5a5 5 0 0 1-10 0V4z"/><path d="M7 6H4v2a3 3 0 0 0 3 3M17 6h3v2a3 3 0 0 1-3 3M12 14v5M8 20h8"/></svg>''';
      case ToolerSvgKind.cloudDownload:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 18a4.5 4.5 0 0 1-.4-9A6 6 0 0 1 18.2 10.5a3.5 3.5 0 0 1-.2 7"/><path d="M12 11v8m-3-3l3 3 3-3"/></svg>''';
      case ToolerSvgKind.packageBox:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l8 4.5v9L12 21l-8-4.5v-9L12 3z"/><path d="M12 12l8-4.5M12 12v9M12 12L4 7.5M16 5.25l-8 4.5"/></svg>''';
      case ToolerSvgKind.speedMeter:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 16.5a8.5 8.5 0 1 1 15 0"/><path d="M12 15l4-4"/><circle cx="12" cy="15" r="1.5" fill="currentColor"/></svg>''';
      case ToolerSvgKind.shieldCheck:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7 3v5c0 4.8-3 8.8-7 10-4-1.2-7-5.2-7-10V6l7-3z"/><path d="M9 12l2.2 2.2 4-4.2"/></svg>''';
      case ToolerSvgKind.brandMail:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="5" width="18" height="14" rx="2.5"/><path d="M3.5 7l8.5 6 8.5-6"/></svg>''';
      case ToolerSvgKind.brandGithub:
        return '''<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.53 1.032 1.53 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0 1 12 6.844a9.59 9.59 0 0 1 2.504.337c1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.02 10.02 0 0 0 22 12.017C22 6.484 17.522 2 12 2z"/></svg>''';
      case ToolerSvgKind.brandLinkedin:
        return '''<svg viewBox="0 0 24 24" fill="currentColor"><path d="M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h14m-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93h2.75M6.88 8.56a1.68 1.68 0 0 0 1.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 0 0-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37h2.77z"/></svg>''';
      case ToolerSvgKind.brandInstagram:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.4" cy="6.6" r="1" fill="currentColor" stroke="none"/></svg>''';
    }
  }
}

/// Crisp vector country/region SVG flag widget replacing Unicode flag emojis.
class CountryFlagSvg extends StatelessWidget {
  final String code;
  final double width;
  final double height;
  final double borderRadius;

  const CountryFlagSvg({
    super.key,
    required this.code,
    this.width = 20,
    this.height = 14,
    this.borderRadius = 3.5,
  });

  @override
  Widget build(BuildContext context) {
    final norm = code.trim().toUpperCase().split('_').first;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SvgPicture.string(
        svgForCountry(norm),
        width: width,
        height: height,
        fit: BoxFit.cover,
      ),
    );
  }

  static String _h3(String c1, String c2, String c3) =>
      '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="7" fill="$c1"/><rect y="6.6" width="30" height="7" fill="$c2"/><rect y="13.3" width="30" height="6.7" fill="$c3"/></svg>''';

  static String _v3(String c1, String c2, String c3) =>
      '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="10.2" height="20" fill="$c1"/><rect x="10" width="10.2" height="20" fill="$c2"/><rect x="20" width="10" height="20" fill="$c3"/></svg>''';

  static String _h2(String c1, String c2) =>
      '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="10" fill="$c1"/><rect y="10" width="30" height="10" fill="$c2"/></svg>''';

  static String _nordic(String bg, String cross, [String? inner]) =>
      '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="$bg"/><rect x="8" width="5" height="20" fill="$cross"/><rect y="7.5" width="30" height="5" fill="$cross"/>${inner != null ? '<rect x="9.3" width="2.4" height="20" fill="$inner"/><rect y="8.8" width="30" height="2.4" fill="$inner"/>' : ''}</svg>''';

  static String svgForCountry(String iso) {
    switch (iso) {
      case 'IN':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="6.7" fill="#FF9933"/><rect y="6.7" width="30" height="6.7" fill="#FFFFFF"/><rect y="13.3" width="30" height="6.7" fill="#138808"/><circle cx="15" cy="10" r="2.4" fill="none" stroke="#000080" stroke-width="0.9"/><circle cx="15" cy="10" r="0.6" fill="#000080"/></svg>''';
      case 'US':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#B22234"/><rect y="2.8" width="30" height="2.6" fill="#FFFFFF"/><rect y="8.2" width="30" height="2.6" fill="#FFFFFF"/><rect y="13.6" width="30" height="2.6" fill="#FFFFFF"/><rect width="13.5" height="10.8" fill="#3C3B6E"/><circle cx="3.5" cy="3" r="0.8" fill="#FFFFFF"/><circle cx="7" cy="3" r="0.8" fill="#FFFFFF"/><circle cx="10.5" cy="3" r="0.8" fill="#FFFFFF"/><circle cx="5.2" cy="5.5" r="0.8" fill="#FFFFFF"/><circle cx="8.8" cy="5.5" r="0.8" fill="#FFFFFF"/><circle cx="3.5" cy="8" r="0.8" fill="#FFFFFF"/><circle cx="7" cy="8" r="0.8" fill="#FFFFFF"/><circle cx="10.5" cy="8" r="0.8" fill="#FFFFFF"/></svg>''';
      case 'GB':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#012169"/><path d="M0 0L30 20M30 0L0 20" stroke="#FFFFFF" stroke-width="3.6"/><path d="M0 0L30 20M30 0L0 20" stroke="#C8102E" stroke-width="1.8"/><rect x="12.2" width="5.6" height="20" fill="#FFFFFF"/><rect y="7.2" width="30" height="5.6" fill="#FFFFFF"/><rect x="13.2" width="3.6" height="20" fill="#C8102E"/><rect y="8.2" width="30" height="3.6" fill="#C8102E"/></svg>''';
      case 'EU':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#003399"/><circle cx="15" cy="4.2" r="0.9" fill="#FFCC00"/><circle cx="19" cy="5.7" r="0.9" fill="#FFCC00"/><circle cx="20.6" cy="10" r="0.9" fill="#FFCC00"/><circle cx="19" cy="14.3" r="0.9" fill="#FFCC00"/><circle cx="15" cy="15.8" r="0.9" fill="#FFCC00"/><circle cx="11" cy="14.3" r="0.9" fill="#FFCC00"/><circle cx="9.4" cy="10" r="0.9" fill="#FFCC00"/><circle cx="11" cy="5.7" r="0.9" fill="#FFCC00"/></svg>''';
      case 'CA':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#FF0000"/><rect x="7.5" width="15" height="20" fill="#FFFFFF"/><path d="M15 4.2l1.2 3.2 2.5-.6-.8 2.4 1.8.8-2.4 1.2.4 2.2-2.7-1v3.2h-.1-1v-3.2l-2.6 1 .4-2.2-2.4-1.2 1.8-.8-.8-2.4 2.5.6z" fill="#FF0000"/></svg>''';
      case 'AU':
      case 'NZ':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#00008B"/><rect width="13.5" height="10" fill="#012169"/><rect x="5.5" width="2.5" height="10" fill="#FFFFFF"/><rect y="3.8" width="13.5" height="2.4" fill="#FFFFFF"/><rect x="6" width="1.5" height="10" fill="#C8102E"/><rect y="4.3" width="13.5" height="1.4" fill="#C8102E"/><circle cx="22" cy="5" r="1.2" fill="#FFFFFF"/><circle cx="25.5" cy="9" r="1.1" fill="#FFFFFF"/><circle cx="21" cy="11.5" r="1.1" fill="#FFFFFF"/><circle cx="23" cy="15.5" r="1.2" fill="#FFFFFF"/></svg>''';
      case 'JP':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#FFFFFF"/><circle cx="15" cy="10" r="5.5" fill="#BC002D"/></svg>''';
      case 'KR':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#FFFFFF"/><path d="M15 5a5 5 0 0 1 0 10a2.5 2.5 0 0 0 0-5a2.5 2.5 0 0 1 0-5z" fill="#CD2E3A"/><path d="M15 15a5 5 0 0 1 0-10a2.5 2.5 0 0 1 0 5a2.5 2.5 0 0 0 0 5z" fill="#0047A0"/><rect x="4" y="4" width="3.5" height="1.2" fill="#111111"/><rect x="22.5" y="14.8" width="3.5" height="1.2" fill="#111111"/></svg>''';
      case 'SG':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="10" fill="#EF3340"/><rect y="10" width="30" height="10" fill="#FFFFFF"/><circle cx="7.5" cy="5" r="3" fill="#FFFFFF"/><circle cx="8.8" cy="5" r="2.5" fill="#EF3340"/></svg>''';
      case 'BD':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#006A4E"/><circle cx="13.5" cy="10" r="5.2" fill="#F42A41"/></svg>''';
      case 'NP':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#003893"/><path d="M5 1.5L22 9.5H12L23 18.5H5z" fill="#DC143C" stroke="#FFFFFF" stroke-width="1.2"/></svg>''';
      case 'LK':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#FFBE29"/><rect x="1.5" y="1.5" width="4.5" height="17" fill="#00534E"/><rect x="6" y="1.5" width="4.5" height="17" fill="#EB7400"/><rect x="12" y="2" width="16" height="16" fill="#8D153A"/></svg>''';
      case 'AE':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect x="7" width="23" height="6.7" fill="#00732F"/><rect x="7" y="6.7" width="23" height="6.7" fill="#FFFFFF"/><rect x="7" y="13.3" width="23" height="6.7" fill="#000000"/><rect width="7.5" height="20" fill="#FF0000"/></svg>''';
      case 'SA':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#006C35"/><rect x="7" y="12.5" width="16" height="1.6" fill="#FFFFFF"/><rect x="9" y="6.5" width="12" height="3" rx="1" fill="#FFFFFF"/></svg>''';
      case 'QA':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#8D1B3D"/><path d="M0 0h9l3 2.5-3 2.5 3 2.5-3 2.5 3 2.5-3 2.5 3 2.5-3 2.5H0z" fill="#FFFFFF"/></svg>''';
      case 'TR':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#E30A17"/><circle cx="11.5" cy="10" r="4.5" fill="#FFFFFF"/><circle cx="12.8" cy="10" r="3.6" fill="#E30A17"/><circle cx="18.2" cy="10" r="1.5" fill="#FFFFFF"/></svg>''';
      case 'EG':
        return _h3('#CE1126', '#FFFFFF', '#000000');
      case 'DE':
        return _h3('#000000', '#DD0000', '#FFCE00');
      case 'AT':
        return _h3('#ED2939', '#FFFFFF', '#ED2939');
      case 'NL':
        return _h3('#AE1C28', '#FFFFFF', '#21468B');
      case 'RU':
        return _h3('#FFFFFF', '#0039A6', '#D52B1E');
      case 'AR':
        return _h3('#74ACDF', '#FFFFFF', '#74ACDF');
      case 'CO':
        return _h3('#FCD116', '#003893', '#CE1126');
      case 'TH':
        return _h3('#A51931', '#FFFFFF', '#2D2A4A');
      case 'ID':
        return _h2('#FF0000', '#FFFFFF');
      case 'PL':
        return _h2('#FFFFFF', '#DC143C');
      case 'FR':
        return _v3('#0055A4', '#FFFFFF', '#EF4135');
      case 'IT':
        return _v3('#009246', '#FFFFFF', '#CE2B37');
      case 'IE':
        return _v3('#169B62', '#FFFFFF', '#FF883E');
      case 'MX':
        return _v3('#006847', '#FFFFFF', '#CE1126');
      case 'NG':
        return _v3('#008751', '#FFFFFF', '#008751');
      case 'ES':
        return _h3('#AA151B', '#F1BF00', '#AA151B');
      case 'CH':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#FF0000"/><rect x="13" y="4" width="4" height="12" fill="#FFFFFF"/><rect x="9" y="8" width="12" height="4" fill="#FFFFFF"/></svg>''';
      case 'SE':
        return _nordic('#006AA7', '#FECC02');
      case 'NO':
        return _nordic('#BA0C2F', '#FFFFFF', '#00205B');
      case 'GR':
        return _h3('#0D5EAF', '#FFFFFF', '#0D5EAF');
      case 'MY':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#CC0001"/><rect y="3.5" width="30" height="3" fill="#FFFFFF"/><rect y="9.5" width="30" height="3" fill="#FFFFFF"/><rect y="15.5" width="30" height="3" fill="#FFFFFF"/><rect width="14" height="11" fill="#010066"/><circle cx="7" cy="5.5" r="3" fill="#FFCC00"/><circle cx="8.2" cy="5.5" r="2.4" fill="#010066"/></svg>''';
      case 'PH':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="10" fill="#0038A8"/><rect y="10" width="30" height="10" fill="#CE1126"/><path d="M0 0L13 10L0 20z" fill="#FFFFFF"/><circle cx="4.8" cy="10" r="2.2" fill="#FCD116"/></svg>''';
      case 'VN':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#DA251D"/><path d="M15 4.2l1.6 4.4h4.6l-3.7 2.7 1.4 4.4L15 13l-3.9 2.7 1.4-4.4-3.7-2.7h4.6z" fill="#FFFF00"/></svg>''';
      case 'BR':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#009C3B"/><path d="M15 2.5L26.5 10L15 17.5L3.5 10z" fill="#FFDF00"/><circle cx="15" cy="10" r="3.8" fill="#002776"/></svg>''';
      case 'CL':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="10" fill="#FFFFFF"/><rect y="10" width="30" height="10" fill="#D52B1E"/><rect width="11" height="10" fill="#0039A6"/><circle cx="5.5" cy="5" r="2.1" fill="#FFFFFF"/></svg>''';
      case 'ZA':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="10" fill="#E03C31"/><rect y="10" width="30" height="10" fill="#001489"/><path d="M0 2L14 10L0 18z" fill="#007749"/><path d="M0 5L8 10L0 15z" fill="#000000"/></svg>''';
      case 'KE':
        return _h3('#000000', '#BB0000', '#006600');
      case 'MA':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#C1272D"/><circle cx="15" cy="10" r="3.6" fill="none" stroke="#006233" stroke-width="1.3"/></svg>''';
      case 'GH':
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="6.7" fill="#CF0921"/><rect y="6.7" width="30" height="6.7" fill="#FCD116"/><rect y="13.3" width="30" height="6.7" fill="#006B3F"/><circle cx="15" cy="10" r="2" fill="#000000"/></svg>''';
      default:
        return '''<svg viewBox="0 0 30 20" xmlns="http://www.w3.org/2000/svg"><rect width="30" height="20" fill="#334155"/><circle cx="15" cy="10" r="6" fill="none" stroke="#94A3B8" stroke-width="1.4"/><line x1="9" y1="10" x2="21" y2="10" stroke="#94A3B8" stroke-width="1.2"/></svg>''';
    }
  }
}

/// Custom vector SVG icon vocabulary for Special Periodic Elements & Alloys.
enum SpecialPropertySvgKind {
  liquidDrop,
  thermalExpand,
  rustShield,
  airWaterBarrier,
  featherLight,
  ionBattery,
  resistorBlocked,
  tensileTough,
  thermalFlame,
  magnetOff,
  anodizePrism,
  radiationGlow,
  shapeMemory,
  magnetWave,
  turbineShield,
  superconductorLoop,
  denseCube,
  reactiveSpark,
}

/// Renders a crisp custom vector SVG icon for periodic element properties,
/// dynamically tinted with the element's characteristic metallic or family color.
class SpecialPropertySvgIcon extends StatelessWidget {
  final SpecialPropertySvgKind kind;
  final double size;
  final Color color;

  const SpecialPropertySvgIcon({
    super.key,
    required this.kind,
    this.size = 18,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      rawSvgFor(kind),
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  static String rawSvgFor(SpecialPropertySvgKind kind) {
    switch (kind) {
      case SpecialPropertySvgKind.liquidDrop:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2.6C12 2.6 5.6 10 5.6 14.4a6.4 6.4 0 0 0 12.8 0C18.4 10 12 2.6 12 2.6z"/><path d="M9.4 14.8a2.8 2.8 0 0 0 2.6 2.6"/></svg>''';
      case SpecialPropertySvgKind.thermalExpand:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M10 14.5V5a2 2 0 1 1 4 0v9.5a3.5 3.5 0 1 1-4 0z"/><circle cx="12" cy="17.2" r="1.4" fill="currentColor"/><path d="M4.5 9.5L2 12l2.5 2.5M19.5 9.5L22 12l-2.5 2.5"/></svg>''';
      case SpecialPropertySvgKind.rustShield:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2.5l7.5 3.2v5.8c0 4.9-3.2 8.9-7.5 10-4.3-1.1-7.5-5.1-7.5-10V5.7L12 2.5z"/><path d="M8.8 12.2l2.2 2.2 4.3-4.6"/></svg>''';
      case SpecialPropertySvgKind.airWaterBarrier:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l6.5 2.8v4.8c0 4.1-2.6 7.4-6.5 8.6"/><path d="M5.5 10.5c1.5-1.2 3.2-1.2 4.7 0"/><path d="M4.5 15.5c2 0 2.5-1.8 4-1.8s2 1.8 4 1.8"/><line x1="3.5" y1="20.5" x2="20.5" y2="3.5"/></svg>''';
      case SpecialPropertySvgKind.featherLight:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M20.2 3.8a5.4 5.4 0 0 0-7.6 0L5.2 11.2c-1.1 1.1-1.7 2.6-1.7 4.1V19h3.7c1.5 0 3-.6 4.1-1.7l7.4-7.4a5.4 5.4 0 0 0 1.5-6.1z"/><path d="M3.5 20.5L15 9"/><path d="M10.5 14H15.5"/></svg>''';
      case SpecialPropertySvgKind.ionBattery:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="6.5" width="16" height="11" rx="2.5"/><path d="M19 10v4h2v-4h-2z" fill="currentColor"/><path d="M11.6 9l-2.3 3.4h2.5L10.4 15.4"/></svg>''';
      case SpecialPropertySvgKind.resistorBlocked:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 12h3.5l1.6-4 2.6 8 2.6-8 2.6 8 1.6-4H22"/><line x1="4" y1="4" x2="20" y2="20"/></svg>''';
      case SpecialPropertySvgKind.tensileTough:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="6.5,4.5 17.5,4.5 21.5,9.5 12,19.5 2.5,9.5"/><path d="M2.5 9.5h19M8.5 4.5l3.5 15 3.5-15"/></svg>''';
      case SpecialPropertySvgKind.thermalFlame:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12.4 2.6c.4 3-1.4 4.8-2.6 6.1-1.3 1.4-2.8 2.9-2.8 5.5a5.2 5.2 0 0 0 10.4 0c0-2.6-1.4-4.7-2.6-6.2-.5 1.3-1.5 1.9-2.2 1.9.7-2 .7-4.7-.2-7.3z"/><path d="M9.6 15.2a2.5 2.5 0 0 0 4.8 0"/></svg>''';
      case SpecialPropertySvgKind.magnetOff:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6.5 4.5v7.2a5.5 5.5 0 0 0 11 0V4.5"/><path d="M4.5 8h4M15.5 8h4"/><line x1="4" y1="20" x2="20" y2="4"/></svg>''';
      case SpecialPropertySvgKind.anodizePrism:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="10.5,4.5 3.5,18.5 17.5,18.5"/><path d="M15.5 10.5l5.5-2M16.5 13.5l5 0M17.5 16.5l4.5 2"/></svg>''';
      case SpecialPropertySvgKind.radiationGlow:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="2" fill="currentColor"/><path d="M12 6.5a5.5 5.5 0 0 1 4.8 2.8l-2.6 1.5"/><path d="M16.8 14.7A5.5 5.5 0 0 1 12 17.5v-3"/><path d="M7.2 14.7a5.5 5.5 0 0 1 0-5.4l2.6 1.5"/><circle cx="12" cy="12" r="9.5" stroke-dasharray="2.5 3"/></svg>''';
      case SpecialPropertySvgKind.shapeMemory:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 14c1.5-5 4.5-5 6 0s4.5 5 6 0c1-3.3 2.8-4.4 4-3.3"/><path d="M18 6l2.5 4.5L16 11"/><path d="M5 7a8 8 0 0 1 13.5-1.5"/></svg>''';
      case SpecialPropertySvgKind.magnetWave:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 7v5.5a4 4 0 0 0 8 0V7"/><path d="M16.5 7.5a5.5 5.5 0 0 1 0 9"/><path d="M19.5 5a9 9 0 0 1 0 14"/></svg>''';
      case SpecialPropertySvgKind.turbineShield:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="2.2"/><path d="M12 9.8V4.2M14 13l4.6 2.8M10 13L5.4 15.8"/></svg>''';
      case SpecialPropertySvgKind.superconductorLoop:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18.2 8.5a4 4 0 0 1 0 7c-2.6 2.1-5.8-1.4-6.2-3.5-.4-2.1-3.6-5.6-6.2-3.5a4 4 0 0 0 0 7c2.6 2.1 5.8-1.4 6.2-3.5.4-2.1 3.6-5.6 6.2-3.5z"/></svg>''';
      case SpecialPropertySvgKind.denseCube:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7.5 4.2v9.6L12 21l-7.5-4.2V7.2L12 3z"/><path d="M12 12l7.5-4.8M12 12v9M12 12L4.5 7.2"/></svg>''';
      case SpecialPropertySvgKind.reactiveSpark:
        return '''<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M13 2.8L6.2 13h5.3l-1 8.2L17.8 11h-5.3L13 2.8z"/><path d="M4.2 6.5l1.8 1M19.8 16.5l-1.8-1"/></svg>''';
    }
  }
}

/// Home top-bar Settings SVG icon (3 horizontal lines with staggered toggle knobs)
/// where ONLY the 3 toggle buttons reflect status:
/// - Blue when an app update is available
/// - Green when the device is online
/// - Red when the device is offline
class SettingsStatusSvgIcon extends StatelessWidget {
  final double size;
  final Color lineColor;
  final bool isDark;
  final bool? isOnline;
  final bool hasUpdate;

  const SettingsStatusSvgIcon({
    super.key,
    this.size = 20,
    required this.lineColor,
    required this.isDark,
    this.isOnline,
    this.hasUpdate = false,
  });

  static Color resolveKnobColor({
    required Color fallbackColor,
    required bool isDark,
    required bool? isOnline,
    required bool hasUpdate,
  }) {
    if (hasUpdate) {
      return isDark ? const Color(0xFF3B82F6) : const Color(0xFF2563EB);
    }
    if (isOnline == true) {
      return isDark ? const Color(0xFF22C55E) : const Color(0xFF16A34A);
    }
    if (isOnline == false) {
      return isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626);
    }
    return fallbackColor;
  }

  static String _toHex(Color color) {
    final argb = color.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0');
    return '#$rgb';
  }

  static String buildSvg({
    required Color lineColor,
    required Color knobColor,
  }) {
    final lineHex = _toHex(lineColor);
    final knobHex = _toHex(knobColor);
    final lineOpacity =
        lineColor.a < 1.0 ? ' stroke-opacity="${lineColor.a.toStringAsFixed(3)}"' : '';
    final knobOpacity =
        knobColor.a < 1.0 ? ' fill-opacity="${knobColor.a.toStringAsFixed(3)}"' : '';
    return '<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">'
        '<line x1="2.5" y1="5.5" x2="4.7" y2="5.5" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<line x1="12.3" y1="5.5" x2="21.5" y2="5.5" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<line x1="2.5" y1="12" x2="11.7" y2="12" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<line x1="19.3" y1="12" x2="21.5" y2="12" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<line x1="2.5" y1="18.5" x2="6.7" y2="18.5" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<line x1="14.3" y1="18.5" x2="21.5" y2="18.5" stroke="$lineHex"$lineOpacity stroke-width="2" stroke-linecap="round"/>'
        '<circle cx="8.5" cy="5.5" r="2.6" fill="$knobHex"$knobOpacity/>'
        '<circle cx="15.5" cy="12" r="2.6" fill="$knobHex"$knobOpacity/>'
        '<circle cx="10.5" cy="18.5" r="2.6" fill="$knobHex"$knobOpacity/>'
        '</svg>';
  }

  @override
  Widget build(BuildContext context) {
    final Color targetKnob = resolveKnobColor(
      fallbackColor: lineColor,
      isDark: isDark,
      isOnline: isOnline,
      hasUpdate: hasUpdate,
    );
    final String semanticsLabel = hasUpdate
        ? 'Settings, update available'
        : isOnline == true
            ? 'Settings, online'
            : isOnline == false
                ? 'Settings, offline'
                : 'Settings';

    return Semantics(
      label: semanticsLabel,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(begin: targetKnob, end: targetKnob),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, animatedColor, _) {
          return SvgPicture.string(
            buildSvg(
              lineColor: lineColor,
              knobColor: animatedColor ?? targetKnob,
            ),
            width: size,
            height: size,
          );
        },
      ),
    );
  }
}

