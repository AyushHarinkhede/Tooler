import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/app_update_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';

/// Polished post-update "What's New" bottom sheet displayed once after
/// Tooler detects an upgrade from a previously stored app version.
class WhatsNewSheet extends StatelessWidget {
  final StationeryTheme theme;
  final AppWhatsNewInfo info;

  const WhatsNewSheet({
    super.key,
    required this.theme,
    required this.info,
  });

  static bool _isShowing = false;
  static bool get isShowing => _isShowing;

  @visibleForTesting
  static void resetForTest() {
    _isShowing = false;
  }

  static Future<void> show(
    BuildContext context, {
    required StationeryTheme theme,
    required AppWhatsNewInfo info,
  }) async {
    if (_isShowing) return;
    _isShowing = true;
    SoundService().playClick();
    if (SoundService().hapticsEnabled) {
      HapticFeedback.lightImpact();
    }

    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: theme.isDark ? 0.56 : 0.34),
        builder: (ctx) => WhatsNewSheet(theme: theme, info: info),
      );
    } finally {
      _isShowing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = theme.isDark;
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final String versionBadge = info.previousVersionName.isNotEmpty &&
            info.previousVersionName != info.versionName
        ? 'v${info.previousVersionName} → v${info.versionName}'
        : (info.versionName.isNotEmpty
            ? 'v${info.versionName}'
            : 'Build ${info.versionCode}');
    final Color primaryFg = ToolerTokens.onColor(theme.primary);

    return SafeArea(
      top: false,
      child: Container(
        key: const ValueKey<String>('whats_new_sheet'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          bottomInset > 0 ? 18 : 20,
        ),
        decoration: BoxDecoration(
          color: theme.bg,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: theme.border, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
              blurRadius: 24,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Grab handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: theme.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header Row
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.30),
                        width: 1.0,
                      ),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: theme.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "What's New",
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: theme.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tooler has been updated',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border, width: 1.0),
                    ),
                    child: Text(
                      versionBadge,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: theme.primary,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Highlights list
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.border, width: 1.1),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (info.publishedRelativeLabel.isNotEmpty) ...[
                          Row(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 13.5,
                                color: theme.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Published ${info.publishedRelativeLabel}',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Divider(
                              height: 1,
                              color: theme.border.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                        for (int i = 0; i < info.highlights.length; i++) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 16,
                                  color: theme.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  info.highlights[i],
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    height: 1.38,
                                    fontWeight: FontWeight.w600,
                                    color: theme.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (i != info.highlights.length - 1)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              child: Divider(
                                height: 1,
                                color: theme.border.withValues(alpha: 0.65),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Acknowledge / dismiss action
              BouncyTap(
                key: const ValueKey<String>('whats_new_dismiss_btn'),
                onTap: () {
                  SoundService().playSpecialClick();
                  if (SoundService().hapticsEnabled) {
                    HapticFeedback.lightImpact();
                  }
                  Navigator.of(context).maybePop();
                },
                scaleFraction: 0.97,
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Got it',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: primaryFg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
