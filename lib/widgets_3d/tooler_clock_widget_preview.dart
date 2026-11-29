import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/pedometer_sensor_service.dart';
import '../services/sound_service.dart';
import '../services/weather_telemetry_service.dart';
import '../services/widget_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';

/// ---------------------------------------------------------------------------
/// TOOLER CLOCK HOME SCREEN WIDGET — LIVE PREVIEW, TOGGLES & HOVER SHEET
/// ---------------------------------------------------------------------------
/// Supports two user-selectable widget styles:
/// 1) 'circular' : Pure Full-Circular Analog Clock Watch Face
/// 2) 'digital'  : Number Clock matching Tooler's HomeScreen Hero Card layout
///                 (Time + Day & Date toggle + Weather toggle + Steps toggle)
/// ---------------------------------------------------------------------------

class ToolerClockWidgetPreview extends StatefulWidget {
  final String clockStyle; // 'circular' or 'digital'
  final bool showDate;
  final bool showWeather;
  final bool showSteps;
  final Color cardBg;
  final Color bubbleBg;
  final Color primary;
  final Color ink;
  final Color border;
  final bool isDark;
  final DateTime Function()? nowProvider;

  const ToolerClockWidgetPreview({
    super.key,
    required this.clockStyle,
    required this.showDate,
    required this.showWeather,
    required this.showSteps,
    required this.cardBg,
    required this.bubbleBg,
    required this.primary,
    required this.ink,
    required this.border,
    required this.isDark,
    this.nowProvider,
  });

  @override
  State<ToolerClockWidgetPreview> createState() =>
      _ToolerClockWidgetPreviewState();
}

class _ToolerClockWidgetPreviewState extends State<ToolerClockWidgetPreview> {
  Timer? _ticker;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = widget.nowProvider?.call() ?? DateTime.now();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      final next = widget.nowProvider?.call() ?? DateTime.now();
      if (widget.clockStyle == 'circular' || next.second != _now.second) {
        setState(() => _now = next);
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.clockStyle == 'circular') {
      return Container(
        key: const ValueKey<String>('clock_widget_preview_circular'),
        width: 176,
        height: 176,
        decoration: BoxDecoration(
          color: widget.cardBg,
          shape: BoxShape.circle,
          border: Border.all(color: widget.border, width: 2.0),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: widget.isDark ? 0.38 : 0.10),
              blurRadius: 18,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: CustomPaint(
          painter: _WidgetCircularClockPainter(
            now: _now,
            cardBg: widget.cardBg,
            bubbleBg: widget.bubbleBg,
            primary: widget.primary,
            ink: widget.ink,
            border: widget.border,
            isDark: widget.isDark,
          ),
        ),
      );
    }

    final secondaryText = widget.ink.withValues(alpha: 0.65);

    return Container(
      key: const ValueKey<String>('clock_widget_preview_digital'),
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: widget.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widget.isDark ? 0.35 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Live Real-Time Number Clock (matches HomeScreen Hero Clock)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  DateFormat('hh:mm').format(_now),
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.1,
                    color: widget.ink,
                    height: 1.0,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        opacity: _now.second % 2 == 0 ? 1.0 : 0.4,
                        child: Text(
                          ':',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: widget.primary,
                          ),
                        ),
                      ),
                      Text(
                        DateFormat('ss').format(_now),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: widget.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      DateFormat('a').format(_now),
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: widget.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Day & Date Toggle (exact HomeScreen format)
          if (widget.showDate) ...[
            const SizedBox(height: 5),
            Text(
              DateFormat('EEEE • dd MMMM yyyy').format(_now),
              key: const ValueKey<String>('clock_widget_preview_date'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: secondaryText,
              ),
            ),
          ],

          // 3. Weather Pill Toggle (below Day & Date, matches HomeScreen Weather Pill)
          if (widget.showWeather) ...[
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: WeatherTelemetryService(),
              builder: (context, _) {
                final weather = WeatherTelemetryService().data;
                return FittedBox(
                  key: const ValueKey<String>('clock_widget_preview_weather'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? const Color(0xFF1E1E22)
                          : widget.bubbleBg.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: widget.border.withValues(alpha: 0.65),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          WeatherTelemetryService().getWeatherIcon(
                            weather.weatherCode,
                            weather.isDay,
                          ),
                          size: 14,
                          color: weather.isDay
                              ? const Color(0xFFF59E0B)
                              : widget.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${weather.temperatureC.round()}°C',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: widget.ink,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('•',
                            style: TextStyle(fontSize: 10, color: secondaryText)),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Text(
                            weather.city,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: widget.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('•',
                            style: TextStyle(fontSize: 10, color: secondaryText)),
                        const SizedBox(width: 4),
                        Text(
                          'AQI ${weather.aqi}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: weather.aqiColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],

          // 4. Steps Pill Toggle (below Weather, matches HomeScreen Steps Pill)
          if (widget.showSteps) ...[
            const SizedBox(height: 6),
            Builder(
              builder: (context) {
                final ped = PedometerSensorService();
                return FittedBox(
                  key: const ValueKey<String>('clock_widget_preview_steps'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? const Color(0xFF1E1E22)
                          : widget.bubbleBg.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: widget.border.withValues(alpha: 0.65),
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.directions_walk_rounded,
                          size: 14,
                          color: Color(0xFF10B981),
                        ),
                        const SizedBox(width: 3.5),
                        Text(
                          NumberFormat('#,###').format(ped.todaySteps),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: widget.ink,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('•',
                            style: TextStyle(fontSize: 10, color: secondaryText)),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.straighten_rounded,
                          size: 12.5,
                          color: Color(0xFF3B82F6),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${ped.distanceKm.toStringAsFixed(1)}km',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: widget.ink,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('•',
                            style: TextStyle(fontSize: 10, color: secondaryText)),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 11.5,
                          color: Color(0xFFF97316),
                        ),
                        const SizedBox(width: 2.5),
                        Text(
                          '${ped.caloriesKcal} kcal',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFF97316),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Pure horological full-circular clock painter (hands express sweep without dial text).
class _WidgetCircularClockPainter extends CustomPainter {
  final DateTime now;
  final Color cardBg;
  final Color bubbleBg;
  final Color primary;
  final Color ink;
  final Color border;
  final bool isDark;

  const _WidgetCircularClockPainter({
    required this.now,
    required this.cardBg,
    required this.bubbleBg,
    required this.primary,
    required this.ink,
    required this.border,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;

    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            cardBg,
            Color.lerp(cardBg, bubbleBg, 0.42) ?? bubbleBg,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    final cardinalPaint = Paint()
      ..color = primary
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final hourTickPaint = Paint()
      ..color = ink.withValues(alpha: 0.72)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final minorTickPaint = Paint()
      ..color = ink.withValues(alpha: 0.25)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 60; i++) {
      final isCardinal = i % 15 == 0;
      final isHour = i % 5 == 0;
      final angle = (i * 6) * math.pi / 180.0;
      final outerR = radius - 6.5;
      final tickLen = isCardinal ? 11.0 : (isHour ? 7.5 : 3.4);
      final innerR = outerR - tickLen;
      canvas.drawLine(
        Offset(center.dx + innerR * math.sin(angle),
            center.dy - innerR * math.cos(angle)),
        Offset(center.dx + outerR * math.sin(angle),
            center.dy - outerR * math.cos(angle)),
        isCardinal
            ? cardinalPaint
            : (isHour ? hourTickPaint : minorTickPaint),
      );
    }

    final hourAngle = ((now.hour % 12) + now.minute / 60.0) * 30.0 * math.pi / 180.0;
    canvas.drawLine(
      center,
      Offset(
        center.dx + radius * 0.46 * math.sin(hourAngle),
        center.dy - radius * 0.46 * math.cos(hourAngle),
      ),
      Paint()
        ..color = ink
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round,
    );

    final minAngle =
        (now.minute + (now.second + now.millisecond / 1000.0) / 60.0) *
            6.0 *
            math.pi /
            180.0;
    canvas.drawLine(
      center,
      Offset(
        center.dx + radius * 0.68 * math.sin(minAngle),
        center.dy - radius * 0.68 * math.cos(minAngle),
      ),
      Paint()
        ..color = ink
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round,
    );

    final secAngle =
        (now.second + now.millisecond / 1000.0) * 6.0 * math.pi / 180.0;
    canvas.drawLine(
      Offset(
        center.dx - radius * 0.22 * math.sin(secAngle),
        center.dy + radius * 0.22 * math.cos(secAngle),
      ),
      Offset(
        center.dx + radius * 0.80 * math.sin(secAngle),
        center.dy - radius * 0.80 * math.cos(secAngle),
      ),
      Paint()
        ..color = primary
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(center, 4.8, Paint()..color = primary);
    canvas.drawCircle(center, 1.8, Paint()..color = cardBg);
  }

  @override
  bool shouldRepaint(covariant _WidgetCircularClockPainter oldDelegate) {
    return oldDelegate.now.millisecond != now.millisecond ||
        oldDelegate.now.second != now.second ||
        oldDelegate.cardBg != cardBg ||
        oldDelegate.primary != primary;
  }
}

/// Shared Clock Widget customization controls:
/// - Full Circular vs Number style toggle
/// - Number mode sub-toggles in exact HomeScreen vertical order:
///   Day & Date -> Weather -> Steps
class ToolerClockWidgetControls extends StatelessWidget {
  final StationeryTheme theme;
  final String clockStyle;
  final bool showDate;
  final bool showWeather;
  final bool showSteps;
  final ValueChanged<String> onStyleChanged;
  final ValueChanged<bool> onShowDateChanged;
  final ValueChanged<bool> onShowWeatherChanged;
  final ValueChanged<bool> onShowStepsChanged;

  const ToolerClockWidgetControls({
    super.key,
    required this.theme,
    required this.clockStyle,
    required this.showDate,
    required this.showWeather,
    required this.showSteps,
    required this.onStyleChanged,
    required this.onShowDateChanged,
    required this.onShowWeatherChanged,
    required this.onShowStepsChanged,
  });

  @override
  Widget build(BuildContext context) {
    final bool isCircular = clockStyle == 'circular';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Full Circular vs Number Toggle
        Row(
          children: [
            Expanded(
              child: _buildStyleButton(
                key: const ValueKey<String>('clock_style_circular_btn'),
                label: 'Full Circular',
                subtitle: 'Analog dial',
                icon: Icons.watch_later_outlined,
                selected: isCircular,
                onTap: () => onStyleChanged('circular'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildStyleButton(
                key: const ValueKey<String>('clock_style_digital_btn'),
                label: 'Number Clock',
                subtitle: 'Home screen card',
                icon: Icons.pin_outlined,
                selected: !isCircular,
                onTap: () => onStyleChanged('digital'),
              ),
            ),
          ],
        ),

        // 2. When Number Clock is selected -> Day & Date, Weather, Steps toggles
        if (!isCircular) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.border, width: 1.1),
            ),
            child: Column(
              children: [
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_date'),
                  icon: Icons.calendar_today_rounded,
                  iconColor: theme.primary,
                  title: 'Day & Date',
                  subtitle: 'Weekday, date & year',
                  value: showDate,
                  onChanged: onShowDateChanged,
                ),
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_weather'),
                  icon: Icons.wb_sunny_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'Weather',
                  subtitle: 'Temperature, city & live AQI',
                  value: showWeather,
                  onChanged: onShowWeatherChanged,
                ),
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_steps'),
                  icon: Icons.directions_walk_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: 'Steps',
                  subtitle: 'Steps, distance & calories',
                  value: showSteps,
                  onChanged: onShowStepsChanged,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStyleButton({
    required Key key,
    required String label,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      key: key,
      onTap: () {
        SoundService().playClick();
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.bg,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected ? theme.primary : theme.border,
            width: 1.3,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: selected ? Colors.white : theme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : theme.text,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? Colors.white.withValues(alpha: 0.85)
                          : theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required Key key,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            key: key,
            value: value,
            activeTrackColor: theme.primary.withValues(alpha: 0.45),
            activeThumbColor: theme.primary,
            onChanged: (v) {
              SoundService().playClick();
              HapticFeedback.selectionClick();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }
}

/// Hover modal directly opened from the Clock section so users can configure
/// & pin the Home Screen Clock Widget without leaving Clock.
class ToolerClockWidgetSheet extends StatefulWidget {
  final StationeryTheme theme;
  final VoidCallback? onOpenWidgetStudio;
  final DateTime Function()? nowProvider;

  const ToolerClockWidgetSheet({
    super.key,
    required this.theme,
    this.onOpenWidgetStudio,
    this.nowProvider,
  });

  static Future<void> show(
    BuildContext context, {
    required StationeryTheme theme,
    VoidCallback? onOpenWidgetStudio,
    DateTime Function()? nowProvider,
  }) {
    SoundService().playClick();
    HapticFeedback.lightImpact();
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss Clock Widget Sheet',
      barrierColor: Colors.black.withValues(alpha: theme.isDark ? 0.56 : 0.34),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, anim, secAnim) {
        return ToolerClockWidgetSheet(
          theme: theme,
          onOpenWidgetStudio: onOpenWidgetStudio,
          nowProvider: nowProvider,
        );
      },
      transitionBuilder: (ctx, anim, secAnim, child) {
        final slideAnim = Tween<Offset>(
          begin: const Offset(0.0, 0.14),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ));
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: slideAnim,
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<ToolerClockWidgetSheet> createState() => _ToolerClockWidgetSheetState();
}

class _ToolerClockWidgetSheetState extends State<ToolerClockWidgetSheet> {
  String _clockStyle = WidgetService().clockStyle;
  bool _showDate = WidgetService().clockShowDate;
  bool _showWeather = WidgetService().clockShowWeather;
  bool _showSteps = WidgetService().clockShowSteps;
  bool _isPinning = false;

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  Future<void> _loadLatest() async {
    await WidgetService().loadPrefs();
    if (!mounted) return;
    setState(() {
      _clockStyle = WidgetService().clockStyle;
      _showDate = WidgetService().clockShowDate;
      _showWeather = WidgetService().clockShowWeather;
      _showSteps = WidgetService().clockShowSteps;
    });
  }

  Future<void> _save({
    String? clockStyle,
    bool? showDate,
    bool? showWeather,
    bool? showSteps,
  }) async {
    setState(() {
      if (clockStyle != null) _clockStyle = clockStyle;
      if (showDate != null) _showDate = showDate;
      if (showWeather != null) _showWeather = showWeather;
      if (showSteps != null) _showSteps = showSteps;
    });
    await WidgetService().saveConfig(
      theme: widget.theme,
      selectedRatio: 'clock',
      clockStyle: _clockStyle,
      clockShowDate: _showDate,
      clockShowWeather: _showWeather,
      clockShowSteps: _showSteps,
    );
  }

  Future<void> _pinClockWidget() async {
    SoundService().playSpecialClick();
    HapticFeedback.mediumImpact();
    setState(() => _isPinning = true);
    await WidgetService().saveConfig(
      theme: widget.theme,
      selectedRatio: 'clock',
      clockStyle: _clockStyle,
      clockShowDate: _showDate,
      clockShowWeather: _showWeather,
      clockShowSteps: _showSteps,
    );
    final ok = await WidgetService().pinWidgetToHomeScreen('clock', widget.theme);
    if (!mounted) return;
    setState(() => _isPinning = false);
    Navigator.of(context).maybePop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Tap "Add" to place Tooler Clock Widget on your Home Screen!'
              : 'Long-press your Home Screen → Widgets → Tooler Clock to place it.',
          style: GoogleFonts.plusJakartaSans(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: widget.theme.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final mq = MediaQuery.of(context);

    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, mq.padding.bottom + 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: mq.size.height * 0.82,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  key: const ValueKey<String>('clock_widget_hover_sheet'),
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                  decoration: BoxDecoration(
                    color: (theme.isDark ? const Color(0xFF16161B) : theme.cardBg)
                        .withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.42),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black
                            .withValues(alpha: theme.isDark ? 0.50 : 0.18),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: theme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.widgets_rounded,
                                size: 18,
                                color: theme.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Clock Home Widget',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                  ),
                                  Text(
                                    _clockStyle == 'circular'
                                        ? 'Full circular live watch dial'
                                        : 'Number clock with home telemetry',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: theme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            BouncyTap(
                              key: const ValueKey<String>(
                                  'clock_widget_sheet_close_btn'),
                              onTap: () => Navigator.of(context).maybePop(),
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: theme.bg,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: theme.border),
                                ),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: theme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 16),
                          decoration: BoxDecoration(
                            color: theme.bg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.border),
                          ),
                          child: Center(
                            child: ToolerClockWidgetPreview(
                              clockStyle: _clockStyle,
                              showDate: _showDate,
                              showWeather: _showWeather,
                              showSteps: _showSteps,
                              cardBg: theme.cardBg,
                              bubbleBg: theme.lavenderBubble,
                              primary: theme.primary,
                              ink: theme.text,
                              border: theme.border,
                              isDark: theme.isDark,
                              nowProvider: widget.nowProvider,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        ToolerClockWidgetControls(
                          theme: theme,
                          clockStyle: _clockStyle,
                          showDate: _showDate,
                          showWeather: _showWeather,
                          showSteps: _showSteps,
                          onStyleChanged: (v) => _save(clockStyle: v),
                          onShowDateChanged: (v) => _save(showDate: v),
                          onShowWeatherChanged: (v) => _save(showWeather: v),
                          onShowStepsChanged: (v) => _save(showSteps: v),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            if (widget.onOpenWidgetStudio != null) ...[
                              Expanded(
                                flex: 2,
                                child: BouncyTap(
                                  key: const ValueKey<String>(
                                      'clock_widget_open_studio_btn'),
                                  onTap: () {
                                    Navigator.of(context).maybePop();
                                    widget.onOpenWidgetStudio?.call();
                                  },
                                  child: Container(
                                    height: 46,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: theme.bg,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: theme.border),
                                    ),
                                    alignment: Alignment.center,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        'More Styles',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              flex: 5,
                              child: BouncyTap(
                                key: const ValueKey<String>(
                                    'clock_widget_pin_btn'),
                                onTap: _isPinning ? null : _pinClockWidget,
                                child: Container(
                                  height: 46,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: theme.primary,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  alignment: Alignment.center,
                                  child: _isPinning
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.add_to_home_screen_rounded,
                                                size: 18,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                'Add Clock to Home',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
