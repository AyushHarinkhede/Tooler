import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../screens/currency_screen.dart';
import '../services/currency_rate_service.dart';
import '../services/pedometer_sensor_service.dart';
import '../services/sound_service.dart';
import '../services/weather_telemetry_service.dart';
import '../services/widget_service.dart';
import '../services/world_clock_service.dart';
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
  final bool showCurrency;
  final String dialMarkers; // 'ticks', 'dots', 'numbers', 'roman'
  final bool showDayWindow;
  final bool showDateWindow;
  final String windowPosition; // '3oclock' or '12_6'
  final bool showDayNightPhase;
  final Color cardBg;
  final Color bubbleBg;
  final Color primary;
  final Color ink;
  final Color border;
  final bool isDark;
  final double dialSize;
  final DateTime Function()? nowProvider;

  const ToolerClockWidgetPreview({
    super.key,
    required this.clockStyle,
    required this.showDate,
    required this.showWeather,
    required this.showSteps,
    this.showCurrency = true,
    this.dialMarkers = 'ticks',
    this.showDayWindow = false,
    this.showDateWindow = false,
    this.windowPosition = '3oclock',
    this.showDayNightPhase = false,
    required this.cardBg,
    required this.bubbleBg,
    required this.primary,
    required this.ink,
    required this.border,
    required this.isDark,
    this.dialSize = 192.0,
    this.nowProvider,
  });

  @override
  State<ToolerClockWidgetPreview> createState() =>
      _ToolerClockWidgetPreviewState();
}

class _ToolerClockWidgetPreviewState extends State<ToolerClockWidgetPreview> {
  Timer? _ticker;
  StreamSubscription<ClockBatteryState>? _batterySub;
  bool _isQuartzMode = false;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = widget.nowProvider?.call() ?? DateTime.now();
    _bindBatteryState();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      final next = widget.nowProvider?.call() ?? DateTime.now();
      if (widget.clockStyle == 'circular' || next.second != _now.second) {
        setState(() => _now = next);
      }
    });
  }

  void _bindBatteryState() {
    try {
      _batterySub = WorldClockService().batteryStateStream.listen(
        (state) {
          if (!mounted) return;
          if (_isQuartzMode != state.isQuartzMode) {
            setState(() => _isQuartzMode = state.isQuartzMode);
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
    WorldClockService().fetchBatteryState().then((state) {
      if (!mounted) return;
      if (_isQuartzMode != state.isQuartzMode) {
        setState(() => _isQuartzMode = state.isQuartzMode);
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _batterySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.clockStyle == 'circular') {
      return Container(
        key: const ValueKey<String>('clock_widget_preview_circular'),
        width: widget.dialSize,
        height: widget.dialSize,
        decoration: BoxDecoration(
          color: widget.cardBg,
          shape: BoxShape.circle,
          border: Border.all(
            color: widget.border,
            width: widget.dialSize < 130 ? 1.5 : 2.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: widget.isDark ? 0.34 : 0.09),
              blurRadius: widget.dialSize < 130 ? 10 : 18,
              offset: Offset(0, widget.dialSize < 130 ? 4 : 7),
            ),
          ],
        ),
        child: CustomPaint(
          painter: _WidgetCircularClockPainter(
            now: _now,
            dialMarkers: widget.dialMarkers,
            showDayWindow: widget.showDayWindow,
            showDateWindow: widget.showDateWindow,
            windowPosition: widget.windowPosition,
            showDayNightPhase: widget.showDayNightPhase,
            cardBg: widget.cardBg,
            bubbleBg: widget.bubbleBg,
            primary: widget.primary,
            ink: widget.ink,
            border: widget.border,
            isDark: widget.isDark,
            isQuartzMode: _isQuartzMode,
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
                          ? const Color(0xFF242733)
                          : widget.bubbleBg.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.border.withValues(alpha: 0.72),
                        width: 1.0,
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
                          ? const Color(0xFF242733)
                          : widget.bubbleBg.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.border.withValues(alpha: 0.72),
                        width: 1.0,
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

          // 5. Currency Converter Pill Toggle (below Steps, matches HomeScreen FX Pill)
          if (widget.showCurrency) ...[
            const SizedBox(height: 6),
            AnimatedBuilder(
              animation: CurrencyRateService(),
              builder: (context, _) {
                final fx = CurrencyRateService();
                final fromCode = fx.fromCurrency;
                final toCode = fx.toCurrency;
                final fromInfo = kCurrencies[fromCode];
                final toInfo = kCurrencies[toCode];
                final double pairRate = fx.rateFor(fromCode, toCode);
                final String rateText = (pairRate > 0 && pairRate < 0.1)
                    ? pairRate.toStringAsFixed(4)
                    : pairRate.toStringAsFixed(2);
                final bool symbolsDistinct = fromInfo != null &&
                    toInfo != null &&
                    (fromInfo.symbol != toInfo.symbol || fromCode == toCode);
                final String pairLabel = symbolsDistinct
                    ? '${fromInfo.symbol}1 = ${toInfo.symbol}$rateText'
                    : '1 $fromCode = $rateText $toCode';
                return FittedBox(
                  key: const ValueKey<String>('clock_widget_preview_currency'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: widget.isDark
                          ? const Color(0xFF242733)
                          : widget.bubbleBg.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.border.withValues(alpha: 0.72),
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.currency_exchange_rounded,
                          size: 13.5,
                          color: widget.primary,
                        ),
                        const SizedBox(width: 4.5),
                        Text(
                          pairLabel,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: widget.ink,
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

/// Horological full-circular clock painter supporting ticks, dots, Arabic numbers,
/// Roman numerals, recessed Day/Date windows (3 o'clock or 12 & 6), and a 6 o'clock
/// Day/Night phase indicator.
class _WidgetCircularClockPainter extends CustomPainter {
  final DateTime now;
  final String dialMarkers; // 'ticks', 'dots', 'numbers', 'roman'
  final bool showDayWindow;
  final bool showDateWindow;
  final String windowPosition; // '3oclock' or '12_6'
  final bool showDayNightPhase;
  final Color cardBg;
  final Color bubbleBg;
  final Color primary;
  final Color ink;
  final Color border;
  final bool isDark;
  final bool isQuartzMode;

  const _WidgetCircularClockPainter({
    required this.now,
    required this.dialMarkers,
    required this.showDayWindow,
    required this.showDateWindow,
    required this.windowPosition,
    required this.showDayNightPhase,
    required this.cardBg,
    required this.bubbleBg,
    required this.primary,
    required this.ink,
    required this.border,
    required this.isDark,
    this.isQuartzMode = false,
  });

  static double _computeSecondHandAngle(
    DateTime wallTime, {
    required bool isQuartzMode,
  }) {
    if (!isQuartzMode) {
      final double seconds = wallTime.second +
          wallTime.millisecond / 1000.0 +
          wallTime.microsecond / 1000000.0;
      return seconds * 6.0 * math.pi / 180.0;
    }

    final double ms = wallTime.millisecond + wallTime.microsecond / 1000.0;
    if (ms < 75.0) {
      final double t = (ms / 75.0).clamp(0.0, 1.0);
      final double eased = Curves.easeOutBack.transform(t);
      final double seconds = (wallTime.second - 1) + eased;
      return seconds * 6.0 * math.pi / 180.0;
    }
    return wallTime.second.toDouble() * 6.0 * math.pi / 180.0;
  }

  static const List<String> _romanNumerals = [
    'XII',
    'I',
    'II',
    'III',
    'IV',
    'V',
    'VI',
    'VII',
    'VIII',
    'IX',
    'X',
    'XI',
  ];

  static const List<String> _weekdaysShort = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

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

    _drawMarkers(canvas, center, radius);
    _drawWindowsAndPhase(canvas, center, radius);

    final s = (radius / 92.0).clamp(0.45, 1.8);

    // Hour hand
    final hourAngle =
        ((now.hour % 12) + now.minute / 60.0) * 30.0 * math.pi / 180.0;
    canvas.drawLine(
      center,
      Offset(
        center.dx + radius * 0.46 * math.sin(hourAngle),
        center.dy - radius * 0.46 * math.cos(hourAngle),
      ),
      Paint()
        ..color = ink
        ..strokeWidth = 4.2 * s
        ..strokeCap = StrokeCap.round,
    );

    // Minute hand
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
        ..strokeWidth = 2.8 * s
        ..strokeCap = StrokeCap.round,
    );

    // Second hand
    final secAngle = _computeSecondHandAngle(now, isQuartzMode: isQuartzMode);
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
        ..strokeWidth = 1.8 * s
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(
        center.dx - radius * 0.175 * math.sin(secAngle),
        center.dy + radius * 0.175 * math.cos(secAngle),
      ),
      2.6 * s,
      Paint()..color = primary,
    );

    canvas.drawCircle(center, 4.8 * s, Paint()..color = primary);
    canvas.drawCircle(center, 1.8 * s, Paint()..color = cardBg);
  }

  void _drawMarkers(Canvas canvas, Offset center, double radius) {
    if (dialMarkers == 'dots') {
      final cardinalDot = Paint()..color = primary;
      final hourDot = Paint()..color = ink.withValues(alpha: 0.72);
      final minuteDot = Paint()..color = ink.withValues(alpha: 0.22);
      final outerR = radius - 11.0;
      for (int i = 0; i < 60; i++) {
        final angle = (i * 6) * math.pi / 180.0;
        final pos = Offset(
          center.dx + outerR * math.sin(angle),
          center.dy - outerR * math.cos(angle),
        );
        if (i % 15 == 0) {
          canvas.drawCircle(pos, 4.1, cardinalDot);
        } else if (i % 5 == 0) {
          canvas.drawCircle(pos, 2.5, hourDot);
        } else {
          canvas.drawCircle(pos, 1.0, minuteDot);
        }
      }
      return;
    }

    if (dialMarkers == 'numbers' || dialMarkers == 'roman') {
      // Subtle minute ring ticks outside the numerals
      final outerTick = Paint()
        ..color = ink.withValues(alpha: 0.22)
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 60; i++) {
        if (i % 5 == 0) continue;
        final angle = (i * 6) * math.pi / 180.0;
        final oR = radius - 5.0;
        final iR = oR - 2.6;
        canvas.drawLine(
          Offset(center.dx + iR * math.sin(angle),
              center.dy - iR * math.cos(angle)),
          Offset(center.dx + oR * math.sin(angle),
              center.dy - oR * math.cos(angle)),
          outerTick,
        );
      }

      final textR = radius * 0.77;
      for (int i = 0; i < 12; i++) {
        final isCardinal = i % 3 == 0;
        final label = dialMarkers == 'roman'
            ? _romanNumerals[i]
            : (i == 0 ? '12' : '$i');
        final angle = (i * 30) * math.pi / 180.0;
        final fontSize = dialMarkers == 'roman'
            ? radius * (isCardinal ? 0.135 : 0.115)
            : radius * (isCardinal ? 0.15 : 0.125);
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontFamily: dialMarkers == 'roman' ? 'serif' : null,
              fontSize: fontSize,
              fontWeight: isCardinal ? FontWeight.w800 : FontWeight.w600,
              color: isCardinal ? primary : ink.withValues(alpha: 0.85),
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final x = center.dx + textR * math.sin(angle) - tp.width / 2;
        final y = center.dy - textR * math.cos(angle) - tp.height / 2;
        tp.paint(canvas, Offset(x, y));
      }
      return;
    }

    // Default: crisp ticks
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
  }

  void _drawWindowsAndPhase(Canvas canvas, Offset center, double radius) {
    final dayLabel = _weekdaysShort[(now.weekday - 1).clamp(0, 6)];
    final dateLabel = now.day.toString().padLeft(2, '0');
    final hasAnyWindow = showDayWindow || showDateWindow;

    if (hasAnyWindow) {
      if (windowPosition == '12_6') {
        if (showDayWindow) {
          _drawWindowPill(
            canvas,
            Offset(center.dx, center.dy - radius * 0.39),
            radius,
            dayLabel,
            null,
          );
        }
        if (showDateWindow) {
          final dateY = showDayNightPhase
              ? center.dy + radius * 0.28
              : center.dy + radius * 0.39;
          _drawWindowPill(
            canvas,
            Offset(center.dx, dateY),
            radius,
            dateLabel,
            null,
          );
        }
      } else {
        // 3 o'clock position
        if (showDayWindow && showDateWindow) {
          _drawWindowPill(
            canvas,
            Offset(center.dx + radius * 0.37, center.dy),
            radius,
            dayLabel,
            dateLabel,
          );
        } else {
          _drawWindowPill(
            canvas,
            Offset(center.dx + radius * 0.42, center.dy),
            radius,
            showDayWindow ? dayLabel : dateLabel,
            null,
          );
        }
      }
    }

    if (showDayNightPhase) {
      final stackedWithDate = showDateWindow && windowPosition == '12_6';
      final phaseCenter = Offset(
        center.dx,
        center.dy + radius * (stackedWithDate ? 0.50 : 0.41),
      );
      final phaseR = radius * (stackedWithDate ? 0.10 : 0.125);
      _drawDayNightPhase(canvas, phaseCenter, phaseR, now.hour);
    }
  }

  void _drawWindowPill(
    Canvas canvas,
    Offset center,
    double radius,
    String leftText,
    String? rightText,
  ) {
    final fontSize = radius * 0.112;
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.4,
      color: ink,
      height: 1.0,
    );
    final leftTp = TextPainter(
      text: TextSpan(text: leftText, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    TextPainter? rightTp;
    if (rightText != null) {
      rightTp = TextPainter(
        text: TextSpan(
          text: rightText,
          style: style.copyWith(color: primary),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }

    final padH = radius * 0.062;
    final gap = rightTp != null ? radius * 0.092 : 0.0;
    final width = leftTp.width + (rightTp?.width ?? 0) + gap + padH * 2;
    final height = radius * 0.175;
    final corner = Radius.circular(radius * 0.048);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: width, height: height),
      corner,
    );

    // Outer beveled recessed housing
    final bevelRect = RRect.fromRectAndRadius(
      rect.outerRect.inflate(radius * 0.012),
      Radius.circular(radius * 0.058),
    );
    canvas.drawRRect(
      bevelRect,
      Paint()
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.35)
            : Colors.black.withValues(alpha: 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final topFill = isDark ? const Color(0xFF181B24) : const Color(0xFFF5F6FA);
    final botFill = isDark ? const Color(0xFF252936) : cardBg;
    canvas.drawRRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topFill, botFill],
        ).createShader(rect.outerRect),
    );

    // Subtle tinted panel behind the date when Day & Date are paired
    final startX = center.dx - width / 2 + padH;
    if (rightTp != null) {
      final dividerX = startX + leftTp.width + gap / 2;
      canvas.save();
      canvas.clipRRect(rect);
      canvas.drawRect(
        Rect.fromLTRB(
          dividerX,
          rect.top,
          rect.right,
          rect.bottom,
        ),
        Paint()..color = primary.withValues(alpha: isDark ? 0.22 : 0.12),
      );
      canvas.restore();

      canvas.drawLine(
        Offset(dividerX, rect.top + height * 0.16),
        Offset(dividerX, rect.bottom - height * 0.16),
        Paint()
          ..color = border.withValues(alpha: 0.90)
          ..strokeWidth = 1.0,
      );
    }

    // Top inner aperture shadow
    canvas.drawLine(
      Offset(rect.left + radius * 0.03, rect.top + radius * 0.008),
      Offset(rect.right - radius * 0.03, rect.top + radius * 0.008),
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.42 : 0.14)
        ..strokeWidth = 1.2,
    );

    canvas.drawRRect(
      rect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    leftTp.paint(
      canvas,
      Offset(startX, center.dy - leftTp.height / 2),
    );

    if (rightTp != null) {
      rightTp.paint(
        canvas,
        Offset(startX + leftTp.width + gap, center.dy - rightTp.height / 2),
      );
    }
  }

  void _drawDayNightPhase(Canvas canvas, Offset center, double r, int hour) {
    final bool isDawn = hour >= 5 && hour <= 6;
    final bool isDusk = hour >= 17 && hour <= 18;
    final bool isDaytime = hour >= 7 && hour <= 16;

    final Color skyTop;
    final Color skyBot;
    final Color rimColor;
    if (isDawn) {
      skyTop = const Color(0xFF3B82F6);
      skyBot = const Color(0xFFFDBA74);
      rimColor = const Color(0xFFFB923C);
    } else if (isDaytime) {
      skyTop = const Color(0xFF0284C7);
      skyBot = const Color(0xFFBAE6FD);
      rimColor = const Color(0xFF38BDF8);
    } else if (isDusk) {
      skyTop = const Color(0xFF312E81);
      skyBot = const Color(0xFFFB7185);
      rimColor = const Color(0xFFF472B6);
    } else {
      skyTop = const Color(0xFF0B1120);
      skyBot = const Color(0xFF1E293B);
      rimColor = const Color(0xFF93C5FD);
    }

    // Outer metallic bezel ring
    canvas.drawCircle(
      center,
      r * 1.09,
      Paint()
        ..color = isDark
            ? Colors.white.withValues(alpha: 0.25)
            : Colors.black.withValues(alpha: 0.20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: r)),
    );

    final skyRect = Rect.fromCircle(center: center, radius: r);
    canvas.drawRect(
      skyRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skyTop, skyBot],
        ).createShader(skyRect),
    );

    if (isDaytime || isDawn || isDusk) {
      final sunCenter = Offset(
        center.dx,
        isDaytime ? center.dy - r * 0.14 : center.dy + r * 0.18,
      );
      final sunCol =
          isDaytime ? const Color(0xFFFDE047) : const Color(0xFFFEF08A);
      final haloCol =
          isDaytime ? const Color(0xFFF59E0B) : const Color(0xFFFB923C);
      canvas.drawCircle(
        sunCenter,
        r * 0.62,
        Paint()
          ..shader = RadialGradient(
            colors: [
              sunCol.withValues(alpha: 0.58),
              haloCol.withValues(alpha: 0.16),
              Colors.transparent,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: sunCenter, radius: r * 0.62)),
      );
      final rayPaint = Paint()
        ..color = sunCol.withValues(alpha: 0.88)
        ..strokeWidth = math.max(1.0, r * 0.095)
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        canvas.drawLine(
          Offset(sunCenter.dx + r * 0.34 * math.cos(a),
              sunCenter.dy + r * 0.34 * math.sin(a)),
          Offset(sunCenter.dx + r * 0.52 * math.cos(a),
              sunCenter.dy + r * 0.52 * math.sin(a)),
          rayPaint,
        );
      }
      canvas.drawCircle(sunCenter, r * 0.25, Paint()..color = sunCol);
    } else {
      final moonCenter = Offset(center.dx - r * 0.08, center.dy - r * 0.06);
      canvas.drawCircle(
        moonCenter,
        r * 0.65,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFDE68A).withValues(alpha: 0.38),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: moonCenter, radius: r * 0.65)),
      );
      // True carved crescent via saveLayer + BlendMode.clear
      canvas.saveLayer(skyRect, Paint());
      canvas.drawCircle(
        moonCenter,
        r * 0.38,
        Paint()..color = const Color(0xFFFEF3C7),
      );
      canvas.drawCircle(
        Offset(moonCenter.dx + r * 0.20, moonCenter.dy - r * 0.14),
        r * 0.32,
        Paint()..blendMode = BlendMode.clear,
      );
      canvas.restore();

      final starPaint = Paint()..color = const Color(0xFFE0F2FE);
      canvas.drawCircle(
        Offset(center.dx + r * 0.36, center.dy - r * 0.36),
        r * 0.075,
        starPaint,
      );
      canvas.drawCircle(
        Offset(center.dx + r * 0.50, center.dy - r * 0.04),
        r * 0.055,
        starPaint,
      );
      canvas.drawCircle(
        Offset(center.dx - r * 0.48, center.dy - r * 0.34),
        r * 0.05,
        starPaint,
      );
    }

    // Subtle curved horizon silhouette
    canvas.drawCircle(
      Offset(center.dx, center.dy + r * 1.48),
      r * 1.04,
      Paint()
        ..color = isDaytime
            ? const Color(0xFF0E7490).withValues(alpha: 0.47)
            : (isDawn || isDusk)
                ? const Color(0xFF1E1B4B).withValues(alpha: 0.59)
                : const Color(0xFF0F172A).withValues(alpha: 0.70),
    );

    canvas.restore();

    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = rimColor.withValues(alpha: 0.76)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _WidgetCircularClockPainter oldDelegate) {
    return oldDelegate.now.millisecond != now.millisecond ||
        oldDelegate.now.second != now.second ||
        oldDelegate.now.hour != now.hour ||
        oldDelegate.isQuartzMode != isQuartzMode ||
        oldDelegate.dialMarkers != dialMarkers ||
        oldDelegate.showDayWindow != showDayWindow ||
        oldDelegate.showDateWindow != showDateWindow ||
        oldDelegate.windowPosition != windowPosition ||
        oldDelegate.showDayNightPhase != showDayNightPhase ||
        oldDelegate.cardBg != cardBg ||
        oldDelegate.primary != primary;
  }
}

/// Shared Clock Widget customization controls:
/// - Full Circular vs Number style toggle
/// - Circular mode dial editor: markers (Ticks, Dots, 123, I-XII), Day window,
///   Date window, Window Position (3 o'clock vs 12 & 6), Day/Night phase at 6 o'clock
/// - Number mode sub-toggles in exact HomeScreen vertical order:
///   Day & Date -> Weather -> Steps
class ToolerClockWidgetControls extends StatelessWidget {
  final StationeryTheme theme;
  final String clockStyle;
  final bool showDate;
  final bool showWeather;
  final bool showSteps;
  final bool showCurrency;
  final String dialMarkers;
  final bool showDayWindow;
  final bool showDateWindow;
  final String windowPosition;
  final bool showDayNightPhase;
  final ValueChanged<String> onStyleChanged;
  final ValueChanged<bool> onShowDateChanged;
  final ValueChanged<bool> onShowWeatherChanged;
  final ValueChanged<bool> onShowStepsChanged;
  final ValueChanged<bool>? onShowCurrencyChanged;
  final ValueChanged<String>? onDialMarkersChanged;
  final ValueChanged<bool>? onShowDayWindowChanged;
  final ValueChanged<bool>? onShowDateWindowChanged;
  final ValueChanged<String>? onWindowPositionChanged;
  final ValueChanged<bool>? onShowDayNightPhaseChanged;

  const ToolerClockWidgetControls({
    super.key,
    required this.theme,
    required this.clockStyle,
    required this.showDate,
    required this.showWeather,
    required this.showSteps,
    this.showCurrency = true,
    this.dialMarkers = 'ticks',
    this.showDayWindow = false,
    this.showDateWindow = false,
    this.windowPosition = '3oclock',
    this.showDayNightPhase = false,
    required this.onStyleChanged,
    required this.onShowDateChanged,
    required this.onShowWeatherChanged,
    required this.onShowStepsChanged,
    this.onShowCurrencyChanged,
    this.onDialMarkersChanged,
    this.onShowDayWindowChanged,
    this.onShowDateWindowChanged,
    this.onWindowPositionChanged,
    this.onShowDayNightPhaseChanged,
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

        // 2a. When Full Circular is selected -> Edit Dial controls
        if (isCircular) ...[
          const SizedBox(height: 12),
          Container(
            key: const ValueKey<String>('clock_circular_edit_panel'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.border, width: 1.1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dial Style',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: theme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildMarkerChip(
                      key: const ValueKey<String>('clock_marker_ticks_btn'),
                      label: 'Ticks',
                      value: 'ticks',
                    ),
                    const SizedBox(width: 6),
                    _buildMarkerChip(
                      key: const ValueKey<String>('clock_marker_dots_btn'),
                      label: 'Dots',
                      value: 'dots',
                    ),
                    const SizedBox(width: 6),
                    _buildMarkerChip(
                      key: const ValueKey<String>('clock_marker_numbers_btn'),
                      label: '123',
                      value: 'numbers',
                    ),
                    const SizedBox(width: 6),
                    _buildMarkerChip(
                      key: const ValueKey<String>('clock_marker_roman_btn'),
                      label: 'I–XII',
                      value: 'roman',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_day_window'),
                  icon: Icons.today_rounded,
                  iconColor: theme.primary,
                  title: 'Day Window',
                  subtitle: 'Show weekday badge (e.g. MON)',
                  value: showDayWindow,
                  onChanged: (v) => onShowDayWindowChanged?.call(v),
                ),
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_date_window'),
                  icon: Icons.calendar_today_rounded,
                  iconColor: theme.primary,
                  title: 'Date Window',
                  subtitle: 'Show day number (e.g. 28)',
                  value: showDateWindow,
                  onChanged: (v) => onShowDateWindowChanged?.call(v),
                ),
                if (showDayWindow || showDateWindow) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Window Position',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: theme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: _buildPositionChip(
                                key: const ValueKey<String>(
                                    'clock_pos_3oclock_btn'),
                                label: "3 o'clock (Both)",
                                value: '3oclock',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildPositionChip(
                                key: const ValueKey<String>(
                                    'clock_pos_12_6_btn'),
                                label: "12 Day · 6 Date",
                                value: '12_6',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_day_night_phase'),
                  icon: Icons.brightness_6_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'Day / Night Phase',
                  subtitle: "Sun & Moon dial at 6 o'clock",
                  value: showDayNightPhase,
                  onChanged: (v) => onShowDayNightPhaseChanged?.call(v),
                ),
              ],
            ),
          ),
        ],

        // 2b. When Number Clock is selected -> Day & Date, Weather, Steps toggles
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
                Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                _buildToggleRow(
                  key: const ValueKey<String>('clock_toggle_currency'),
                  icon: Icons.currency_exchange_rounded,
                  iconColor: theme.primary,
                  title: 'Currency Converter',
                  subtitle: 'Live exchange rate pair',
                  value: showCurrency,
                  onChanged: (v) => onShowCurrencyChanged?.call(v),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMarkerChip({
    required Key key,
    required String label,
    required String value,
  }) {
    final selected = dialMarkers == value;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return Expanded(
      child: BouncyTap(
        key: key,
        onTap: () {
          SoundService().playClick();
          HapticFeedback.selectionClick();
          onDialMarkersChanged?.call(value);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? theme.primary : theme.cardBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? theme.primary : theme.border,
              width: 1.2,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: selected ? onPrimary : theme.text,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPositionChip({
    required Key key,
    required String label,
    required String value,
  }) {
    final selected = windowPosition == value;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return BouncyTap(
      key: key,
      onTap: () {
        SoundService().playClick();
        HapticFeedback.selectionClick();
        onWindowPositionChanged?.call(value);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.cardBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? theme.primary : theme.border,
            width: 1.2,
          ),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? onPrimary : theme.text,
            ),
          ),
        ),
      ),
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
  String _colorMode = WidgetService().colorModeFor('clock');
  WidgetSystemColors? _systemColors;
  String _clockStyle = WidgetService().clockStyle;
  bool _showDate = WidgetService().clockShowDate;
  bool _showWeather = WidgetService().clockShowWeather;
  bool _showSteps = WidgetService().clockShowSteps;
  bool _showCurrency = WidgetService().clockShowCurrency;
  String _dialMarkers = WidgetService().clockDialMarkers;
  bool _showDayWindow = WidgetService().clockShowDayWindow;
  bool _showDateWindow = WidgetService().clockShowDateWindow;
  String _windowPosition = WidgetService().clockWindowPosition;
  bool _showDayNightPhase = WidgetService().clockShowDayNightPhase;
  bool _isPlaced = false;
  String _pinState = ''; // 'added' | 'manual'
  bool _isPinning = false;

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  Future<void> _loadLatest() async {
    await WidgetService().loadPrefs();
    final sys = await WidgetService().getSystemColors(widget.theme);
    final placement = await WidgetService().getPlacementStatus();
    if (!mounted) return;
    setState(() {
      _colorMode = WidgetService().colorModeFor('clock');
      _systemColors = sys;
      _isPlaced = placement.isPlaced('clock');
      _clockStyle = WidgetService().clockStyle;
      _showDate = WidgetService().clockShowDate;
      _showWeather = WidgetService().clockShowWeather;
      _showSteps = WidgetService().clockShowSteps;
      _showCurrency = WidgetService().clockShowCurrency;
      _dialMarkers = WidgetService().clockDialMarkers;
      _showDayWindow = WidgetService().clockShowDayWindow;
      _showDateWindow = WidgetService().clockShowDateWindow;
      _windowPosition = WidgetService().clockWindowPosition;
      _showDayNightPhase = WidgetService().clockShowDayNightPhase;
    });
  }

  Future<void> _save({
    String? colorMode,
    String? clockStyle,
    bool? showDate,
    bool? showWeather,
    bool? showSteps,
    bool? showCurrency,
    String? dialMarkers,
    bool? showDayWindow,
    bool? showDateWindow,
    String? windowPosition,
    bool? showDayNightPhase,
  }) async {
    setState(() {
      if (colorMode != null) _colorMode = colorMode;
      if (clockStyle != null) _clockStyle = clockStyle;
      if (showDate != null) _showDate = showDate;
      if (showWeather != null) _showWeather = showWeather;
      if (showSteps != null) _showSteps = showSteps;
      if (showCurrency != null) _showCurrency = showCurrency;
      if (dialMarkers != null) _dialMarkers = dialMarkers;
      if (showDayWindow != null) _showDayWindow = showDayWindow;
      if (showDateWindow != null) _showDateWindow = showDateWindow;
      if (windowPosition != null) _windowPosition = windowPosition;
      if (showDayNightPhase != null) _showDayNightPhase = showDayNightPhase;
    });
    await WidgetService().saveConfig(
      theme: widget.theme,
      selectedRatio: 'clock',
      colorMode: colorMode,
      colorModeRatio: colorMode != null ? 'clock' : null,
      clockStyle: _clockStyle,
      clockShowDate: _showDate,
      clockShowWeather: _showWeather,
      clockShowSteps: _showSteps,
      clockShowCurrency: _showCurrency,
      clockDialMarkers: _dialMarkers,
      clockShowDayWindow: _showDayWindow,
      clockShowDateWindow: _showDateWindow,
      clockWindowPosition: _windowPosition,
      clockShowDayNightPhase: _showDayNightPhase,
    );
  }

  Future<void> _pinClockWidget() async {
    SoundService().playSpecialClick();
    HapticFeedback.mediumImpact();
    setState(() => _isPinning = true);
    await WidgetService().saveConfig(
      theme: widget.theme,
      selectedRatio: 'clock',
      colorMode: _colorMode,
      colorModeRatio: 'clock',
      clockStyle: _clockStyle,
      clockShowDate: _showDate,
      clockShowWeather: _showWeather,
      clockShowSteps: _showSteps,
      clockShowCurrency: _showCurrency,
      clockDialMarkers: _dialMarkers,
      clockShowDayWindow: _showDayWindow,
      clockShowDateWindow: _showDateWindow,
      clockWindowPosition: _windowPosition,
      clockShowDayNightPhase: _showDayNightPhase,
    );
    final ok = await WidgetService().pinWidgetToHomeScreen('clock', widget.theme);
    final placement = await WidgetService().getPlacementStatus();
    if (!mounted) return;
    setState(() {
      _isPinning = false;
      _isPlaced = placement.isPlaced('clock');
      _pinState = ok ? 'added' : 'manual';
    });
  }

  Widget _buildThemeChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = widget.theme;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return Expanded(
      child: BouncyTap(
        onTap: () {
          SoundService().playClick();
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? theme.primary : theme.bg,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? theme.primary : theme.border,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? onPrimary : theme.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? onPrimary : theme.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final mq = MediaQuery.of(context);
    final bool useSystem = _colorMode == 'system' && _systemColors != null;
    final Color pCardBg = useSystem ? _systemColors!.cardBg : theme.cardBg;
    final Color pBubble =
        useSystem ? _systemColors!.bubbleBg : theme.lavenderBubble;
    final Color pPrimary = useSystem ? _systemColors!.primary : theme.primary;
    final Color pInk = useSystem ? _systemColors!.ink : theme.text;
    final Color pBorder = useSystem ? _systemColors!.border : theme.border;
    final bool pIsDark = useSystem ? _systemColors!.isDark : theme.isDark;

    final bool isAdded = _isPlaced || _pinState == 'added';
    final bool isManual = _pinState == 'manual' && !isAdded;
    final Color ctaBg = isAdded
        ? const Color(0xFF10B981)
        : (isManual ? theme.bg : theme.primary);
    final Color ctaFg = isAdded
        ? Colors.white
        : (isManual ? theme.text : ToolerTokens.onColor(theme.primary));
    final String ctaLabel = isAdded
        ? 'Added'
        : (isManual ? 'Long-press Home' : 'Add');
    final IconData ctaIcon = isAdded
        ? Icons.check_circle_rounded
        : (isManual
            ? Icons.touch_app_rounded
            : Icons.add_to_home_screen_rounded);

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
                              showCurrency: _showCurrency,
                              dialMarkers: _dialMarkers,
                              showDayWindow: _showDayWindow,
                              showDateWindow: _showDateWindow,
                              windowPosition: _windowPosition,
                              showDayNightPhase: _showDayNightPhase,
                              cardBg: pCardBg,
                              bubbleBg: pBubble,
                              primary: pPrimary,
                              ink: pInk,
                              border: pBorder,
                              isDark: pIsDark,
                              nowProvider: widget.nowProvider,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _buildThemeChip(
                              label: 'App Theme',
                              icon: Icons.palette_rounded,
                              selected: _colorMode == 'app',
                              onTap: () => _save(colorMode: 'app'),
                            ),
                            const SizedBox(width: 8),
                            _buildThemeChip(
                              label: 'Device Theme',
                              icon: Icons.phone_android_rounded,
                              selected: _colorMode == 'system',
                              onTap: () => _save(colorMode: 'system'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ToolerClockWidgetControls(
                          theme: theme,
                          clockStyle: _clockStyle,
                          showDate: _showDate,
                          showWeather: _showWeather,
                          showSteps: _showSteps,
                          showCurrency: _showCurrency,
                          dialMarkers: _dialMarkers,
                          showDayWindow: _showDayWindow,
                          showDateWindow: _showDateWindow,
                          windowPosition: _windowPosition,
                          showDayNightPhase: _showDayNightPhase,
                          onStyleChanged: (v) => _save(clockStyle: v),
                          onShowDateChanged: (v) => _save(showDate: v),
                          onShowWeatherChanged: (v) => _save(showWeather: v),
                          onShowStepsChanged: (v) => _save(showSteps: v),
                          onShowCurrencyChanged: (v) => _save(showCurrency: v),
                          onDialMarkersChanged: (v) => _save(dialMarkers: v),
                          onShowDayWindowChanged: (v) =>
                              _save(showDayWindow: v),
                          onShowDateWindowChanged: (v) =>
                              _save(showDateWindow: v),
                          onWindowPositionChanged: (v) =>
                              _save(windowPosition: v),
                          onShowDayNightPhaseChanged: (v) =>
                              _save(showDayNightPhase: v),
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
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  height: 46,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: ctaBg,
                                    borderRadius: BorderRadius.circular(14),
                                    border: isManual
                                        ? Border.all(color: theme.border)
                                        : null,
                                  ),
                                  alignment: Alignment.center,
                                  child: _isPinning
                                      ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: ctaFg,
                                          ),
                                        )
                                      : FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                ctaIcon,
                                                size: 18,
                                                color: ctaFg,
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                ctaLabel,
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: ctaFg,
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
