import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/stationery_theme.dart';
import '../utils/screen_display_utils.dart';

/// Compact live DPI, PPI, Resolution & Aspect Ratio card for Sizer & Device Test.
class ScreenDpiAspectCard extends StatelessWidget {
  final StationeryTheme theme;
  final double? pixelsPerMmOverride;

  const ScreenDpiAspectCard({
    super.key,
    required this.theme,
    this.pixelsPerMmOverride,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final metrics = ScreenDisplayUtils.compute(
      logicalWidth: mq.size.width,
      logicalHeight: mq.size.height,
      devicePixelRatio: mq.devicePixelRatio,
      pixelsPerMmOverride: pixelsPerMmOverride,
    );

    return Container(
      key: const ValueKey('screen_dpi_aspect_card'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.border, width: 1.1),
      ),
      child: Row(
        children: [
          Icon(Icons.aspect_ratio_rounded, size: 17, color: theme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _metric(theme, 'PX', '${metrics.widthPx}×${metrics.heightPx}'),
                _metric(theme, 'DPI', '${metrics.effectiveDpi} ppi'),
                _metric(theme, 'RATIO', metrics.nearestPresetRatio),
                _metric(theme, 'DPR', '${metrics.devicePixelRatio.toStringAsFixed(2)}×'),
                _metric(theme, 'DIAG', '~${metrics.estimatedDiagonalInches.toStringAsFixed(1)}"'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(StationeryTheme theme, String label, String value) {
    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: theme.textSecondary,
            ),
          ),
          TextSpan(
            text: value,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
        ],
      ),
    );
  }
}
