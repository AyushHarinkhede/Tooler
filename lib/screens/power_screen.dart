import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/stationery_theme.dart';
import '../services/device_spec_lookup_service.dart';
import '../services/sound_service.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/brand_svg_logos.dart';
import '../widgets_3d/smooth_radial_gauge.dart';
import 'browser_screen.dart';

/// ---------------------------------------------------------------------------
/// TOOLER HARDWARE POWER & CHARGING TELEMETRY SCREEN (V2 IMPROVED)
/// Real-time collaboration with device hardware sensors & power subsystems:
/// - Exact Device Brand & Model direct readout with codename resolution
/// - Official Vector SVG Brand Logos with exact brand colors
/// - Factory Battery Capacity (mAh) with dedicated multi-cell SVG icon
/// - Live Battery Level (%) with dynamic wave-filling SVG battery icon
/// - Real-time Wattage (W), Amperes (A/mA), and High-Precision Voltage (V)
/// - Rated Charger Capacity vs Real-Time Delivered Output (W)
/// - Backlit LED segmented cable, protocol & thermal status bars
/// - Circular thermal gauge with interactive °C / °F unit toggle
/// - High-precision CC-CV charging curve and battery depletion prediction
/// ---------------------------------------------------------------------------

class PowerScreen extends StatefulWidget {
  final StationeryTheme theme;

  const PowerScreen({super.key, required this.theme});

  @override
  State<PowerScreen> createState() => _PowerScreenState();
}

class _PowerScreenState extends State<PowerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const MethodChannel _powerChannel = MethodChannel('com.tooler.tooler/power_telemetry');

  Timer? _refreshTimer;
  late final AnimationController _pulseController;
  bool _isAppResumed = true;

  // Hardware Telemetry State
  String _brand = 'ANDROID';
  String _model = 'DEVICE';
  int _percentage = 50;
  bool _isCharging = false;
  bool _isFull = false;
  String _plugType = 'UNPLUGGED';
  double _voltageV = 4.15;
  double _temperatureC = 33.5;
  String _health = 'Good';
  String _technology = 'Li-poly';
  int _capacityMah = 0;
  int _currentCapacityMah = 0;
  int _capacityLossMah = 0;
  String _capacitySource = 'Detecting Hardware...';
  String _batteryChemistry = 'Li-Polymer (Li-poly)';
  int _batteryHealthPercent = 100;
  int _cycleCount = -1;
  String _cycleSource = 'Unavailable';
  bool _cyclesEstimated = false;
  int _claimedCycles = 800;
  int _cyclesRemaining = -1;
  double _currentMa = 0.0;
  double _averageCurrentMa = 0.0;
  double _deliveredWatts = 0.0;
  double _inputWatts = 0.0;
  double _efficiencyPercent = -1.0;
  bool _isCurrentEstimated = false;
  bool _onlineBatteryLookupDone = false;
  int _nativeChargeTimeMs = -1;
  int _maxSupportedWatts = 0;
  String _fastChargeProtocol = 'Standard Charge';
  bool _isDualCell = false;
  bool _userOverrodeChargerRating = false;

  // Real-time Charger Hardware & Protocol Identification State
  String _chargerBrand = 'None';
  String _chargerProtocol = 'Discharging';
  String _chargerTechnology = 'Battery Discharge';
  int _cableRatedWatts = 60;
  String _brickSource = 'Unplugged';

  // Temperature unit preference (tap to toggle °C / °F)
  bool _isFahrenheit = false;

  // Configurable / Auto-detected Charger Rated Wattage
  int _chargerRatedWatts = 0;

  bool _isLoading = true;

  void _syncPulseAndPolling() {
    final bool shouldPulse = mounted && _isAppResumed && _isCharging;
    if (shouldPulse) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.value = 0.0;
    }

    if (mounted && _isAppResumed) {
      _refreshTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isAppResumed) {
          _fetchHardwareTelemetry(silent: true);
        }
      });
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    _fetchHardwareTelemetry();
    _syncPulseAndPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppResumed = state == AppLifecycleState.resumed;
    if (_isAppResumed && mounted) {
      _fetchHardwareTelemetry(silent: true);
    }
    _syncPulseAndPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _fetchHardwareTelemetry({bool silent = false}) async {
    try {
      final res = await _powerChannel.invokeMethod<Map<dynamic, dynamic>>('getPowerTelemetry');
      if (res != null && mounted) {
        final newIsCharging = res['isCharging'] as bool? ?? false;
        final newPct = (res['percentage'] as num?)?.toInt() ?? 50;
        final newWatts = (res['deliveredWatts'] as num?)?.toDouble() ?? 0.0;
        final nativeMaxWatts = (res['maxSupportedWatts'] as num?)?.toInt() ?? 0;
        final nativeFastCharge = res['fastChargeProtocol'] as String? ?? 'Standard Charge';
        final isDualCell = res['isDualCell'] as bool? ?? false;

        final chargerBrand = res['chargerBrand'] as String? ?? (newIsCharging ? 'Adapter' : 'None');
        final chargerProtocol = res['chargerProtocol'] as String? ?? (newIsCharging ? nativeFastCharge : 'Discharging');
        final chargerTech = res['chargerTechnology'] as String? ?? (newIsCharging ? nativeFastCharge : 'Battery Discharge');
        final cableWatts = (res['cableMaxWatts'] as num?)?.toInt() ?? (nativeMaxWatts >= 65 ? 100 : 60);
        final negotiatedWatts = (res['negotiatedChargerWatts'] as num?)?.toInt() ?? 0;
        final brickSource = res['brickSource'] as String? ?? (newIsCharging ? 'Hardware + Software' : 'Unplugged');

        // Auto-negotiate rated charger brick capacity based on HW V*I + SW efficiency curve
        int detectedRated = _chargerRatedWatts;
        if (!_userOverrodeChargerRating) {
          if (!newIsCharging) {
            detectedRated = 0;
          } else if (negotiatedWatts > 0) {
            detectedRated = negotiatedWatts;
          } else {
            final est = newWatts / 0.86;
            if (est > 110) {
              detectedRated = 120;
            } else if (est > 90) {
              detectedRated = 100;
            } else if (est > 75) {
              detectedRated = 80;
            } else if (est > 60) {
              detectedRated = 68;
            } else if (est > 40) {
              detectedRated = 45;
            } else if (est > 28) {
              detectedRated = 33;
            } else if (est > 20) {
              detectedRated = 25;
            } else if (est > 14) {
              detectedRated = 18;
            } else {
              detectedRated = nativeMaxWatts > 0 ? nativeMaxWatts : 10;
            }
          }
        }

        // Haptic feedback on plug/unplug event transition
        if (!silent && newIsCharging != _isCharging) {
          SoundService().playTap();
        }

        final resolvedBrand = (res['brand'] as String? ?? 'ANDROID').toUpperCase();
        final resolvedModel = (res['model'] as String? ?? 'DEVICE').toUpperCase();
        final resolvedMarketName = res['marketName'] as String?;
        final resolvedDeviceCode = res['device'] as String?;
        final rawCapMah = (res['capacityMah'] as num?)?.toInt() ??
            (res['designCapacityMah'] as num?)?.toInt() ??
            0;
        final resolvedCapMah = rawCapMah > 0 ? rawCapMah : 5000;
        final resolvedCurrentCapMah = (res['currentCapacityMah'] as num?)?.toInt() ?? resolvedCapMah;
        final resolvedCapSource = res['capacitySource'] as String? ??
            'OEM Design Rated (Kernel Restricted)';
        final resolvedCurrentMa = (res['currentMa'] as num?)?.toDouble() ?? 0.0;
        final resolvedAvgMa = (res['averageCurrentMa'] as num?)?.toDouble() ?? resolvedCurrentMa;

        setState(() {
          _brand = resolvedBrand;
          _model = resolvedModel;
          _percentage = newPct.clamp(0, 100);
          _isCharging = newIsCharging;
          _isFull = res['isFull'] as bool? ?? false;
          _plugType = res['plugType'] as String? ?? 'UNPLUGGED';
          _voltageV = (res['voltageV'] as num?)?.toDouble() ?? 4.15;
          _temperatureC = (res['temperatureC'] as num?)?.toDouble() ?? 33.5;
          _health = res['health'] as String? ?? 'Good';
          _technology = res['technology'] as String? ?? (isDualCell ? 'Li-poly (Dual-Cell)' : 'Li-poly');
          _capacityMah = resolvedCapMah;
          _currentCapacityMah = resolvedCurrentCapMah;
          _capacityLossMah = (res['capacityLossMah'] as num?)?.toInt() ??
              (_capacityMah - _currentCapacityMah).clamp(0, _capacityMah);
          _capacitySource = resolvedCapSource;
          _batteryChemistry = res['batteryChemistry'] as String? ?? _technology;
          _batteryHealthPercent = (res['batteryHealthPercent'] as num?)?.toInt() ??
              (_capacityMah > 0
                  ? ((_currentCapacityMah / _capacityMah) * 100).round().clamp(50, 100)
                  : 100);
          _cycleCount = (res['cycleCount'] as num?)?.toInt() ?? -1;
          _cycleSource = res['cycleSource'] as String? ??
              (_cycleCount >= 0 ? 'Hardware Cycle Counter' : 'Unavailable');
          _cyclesEstimated = res['cyclesEstimated'] as bool? ?? false;
          _claimedCycles = (res['claimedCycles'] as num?)?.toInt() ?? 800;
          _cyclesRemaining = (res['cyclesRemaining'] as num?)?.toInt() ??
              (_cycleCount >= 0 ? (_claimedCycles - _cycleCount).clamp(0, _claimedCycles) : -1);
          _currentMa = resolvedCurrentMa;
          _averageCurrentMa = resolvedAvgMa;
          _deliveredWatts = newWatts;
          _inputWatts = (res['inputWatts'] as num?)?.toDouble() ?? 0.0;
          _efficiencyPercent = (res['efficiencyPercent'] as num?)?.toDouble() ?? -1.0;
          _isCurrentEstimated = res['isCurrentEstimated'] as bool? ?? false;
          _nativeChargeTimeMs = (res['nativeChargeTimeMs'] as num?)?.toInt() ?? -1;
          _maxSupportedWatts = nativeMaxWatts;
          _fastChargeProtocol = nativeFastCharge;
          _isDualCell = isDualCell;
          _cableRatedWatts = cableWatts;
          _brickSource = brickSource;
          if (!_userOverrodeChargerRating) {
            _chargerRatedWatts = detectedRated;
            _chargerBrand = chargerBrand;
            _chargerProtocol = chargerProtocol;
            _chargerTechnology = chargerTech;
          }
          _isLoading = false;
        });
        _syncPulseAndPolling();

        // Final online safety net ONLY when all local hardware capacity probes were locked
        if (!_onlineBatteryLookupDone &&
            resolvedCapSource == 'Generic Fallback (Hardware Locked)') {
          _onlineBatteryLookupDone = true;
          _tryOnlineBatteryCapacityFallback(
            resolvedBrand,
            resolvedModel,
            marketName: resolvedMarketName,
            codename: resolvedDeviceCode,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          if (_capacityMah <= 0) {
            _capacityMah = 5000;
            _currentCapacityMah = 5000;
            _capacitySource = 'Telemetry Unavailable';
          }
          _isLoading = false;
        });
        _syncPulseAndPolling();
      }
    }
  }

  Future<void> _tryOnlineBatteryCapacityFallback(
    String brand,
    String model, {
    String? marketName,
    String? codename,
  }) async {
    try {
      final specs = await DeviceSpecLookupService().fetchOnlineSpecs(
        brand,
        model,
        marketName: marketName,
        codename: codename,
      );
      final batteryStr = specs?.battery;
      if (batteryStr == null || batteryStr.isEmpty || !mounted) return;
      final match = RegExp(r'(\d[\d,]{3,4})\s*mAh', caseSensitive: false).firstMatch(batteryStr);
      if (match == null) return;
      final parsedMah = int.tryParse(match.group(1)!.replaceAll(',', ''));
      if (parsedMah == null || parsedMah < 1500 || parsedMah > 25000) return;

      if (mounted && _capacitySource == 'Generic Fallback (Hardware Locked)') {
        setState(() {
          _capacityMah = parsedMah;
          final healthRatio = (_batteryHealthPercent.clamp(50, 100) / 100.0);
          _currentCapacityMah = (parsedMah * healthRatio).round();
          _capacityLossMah = (_capacityMah - _currentCapacityMah).clamp(0, _capacityMah);
          _capacitySource = 'Online Device Datasheet';
        });
      }
    } catch (_) {}
  }

  /// Calculates precise time remaining:
  /// - If charging: Uses Android computeChargeTimeRemaining or high-accuracy CC-CV curve.
  /// - If discharging: Calculates based on effective battery capacity and real discharge rate.
  Map<String, String> _calculateAccurateTime() {
    final effectiveCapMah = _currentCapacityMah > 0
        ? _currentCapacityMah
        : (_capacityMah > 0 ? _capacityMah : 5000);
    final remainingPercent = (100 - _percentage).clamp(0, 100);
    final remainingMah = ((remainingPercent / 100.0) * effectiveCapMah).round();

    if (_isFull || _percentage >= 100) {
      return {
        'headline': 'Battery Fully Charged',
        'sub': '$effectiveCapMah mAh Full • BMS Float Trickle • $_chargerTechnology',
        'time': '100% Full',
        'eta': 'Protected 100%',
      };
    }

    if (_isCharging) {
      int minutesRemaining;
      if (_nativeChargeTimeMs > 60000) {
        minutesRemaining = (_nativeChargeTimeMs / 60000).round();
      } else {
        // High-precision Li-ion CC-CV charging curve scaled to real brick/live current
        final ratedWatts = math.max(
          5.0,
          _chargerRatedWatts > 0
              ? _chargerRatedWatts.toDouble()
              : math.max(_deliveredWatts, 10.0),
        );
        final ratedCcMa = (ratedWatts * 0.78 / 4.2) * 1000.0;
        final double estimatedCcCurrentMa;
        if (ratedWatts <= 12.0) {
          estimatedCcCurrentMa = _currentMa >= 150.0 && _percentage < 80
              ? math.min(2500.0, math.max(250.0, _currentMa))
              : math.max(450.0, ratedCcMa);
        } else {
          final blended = _currentMa >= 400.0 && _percentage < 80
              ? (_currentMa * 0.55 + ratedCcMa * 0.45)
              : ratedCcMa;
          estimatedCcCurrentMa = math.min(12000.0, math.max(900.0, blended));
        }

        if (_percentage < 80) {
          final ccMah = ((80 - _percentage) / 100.0) * effectiveCapMah;
          final cvMah = (20 / 100.0) * effectiveCapMah;
          final t1Hours = ccMah / estimatedCcCurrentMa;
          final t2Hours = cvMah / (estimatedCcCurrentMa * 0.45);
          minutesRemaining = math.max(2, ((t1Hours + t2Hours) * 60).round());
        } else {
          // Stage 2: CV (Constant Voltage) taper 80% -> 100%
          final cvRemainingMah = remainingMah.toDouble();
          final tHours = cvRemainingMah / (estimatedCcCurrentMa * 0.38);
          minutesRemaining = math.max(2, (tHours * 60).round());
        }
      }

      final now = DateTime.now();
      final finishTime = now.add(Duration(minutes: minutesRemaining));
      final etaTimeStr =
          '${finishTime.hour.toString().padLeft(2, '0')}:${finishTime.minute.toString().padLeft(2, '0')}';

      final hours = minutesRemaining ~/ 60;
      final mins = minutesRemaining % 60;
      final timeStr = hours > 0 ? '${hours}h ${mins}m' : '${mins}m';

      final subStr = 'Need ~$remainingMah mAh • Ingesting ${_deliveredWatts.toStringAsFixed(1)}W • $_chargerProtocol';

      return {
        'headline': 'Time to Full Charge',
        'time': timeStr,
        'sub': subStr,
        'eta': 'Full at ~$etaTimeStr',
      };
    } else {
      // Discharging Battery Life using real hardware average/instant drain rate
      final remainingEnergyMah = (_percentage / 100.0) * effectiveCapMah;
      final rawDrainMa = _averageCurrentMa >= 60.0
          ? _averageCurrentMa
          : (_currentMa >= 60.0 ? _currentMa : 340.0);
      final screenOnDrainMa = rawDrainMa.clamp(180.0, 2200.0);
      final mixedDrainMa = (screenOnDrainMa * 0.76).clamp(150.0, 1400.0);
      final hoursRemaining = remainingEnergyMah / mixedDrainMa;
      final totalMinutes = (hoursRemaining * 60).round();

      final hours = totalMinutes ~/ 60;
      final mins = totalMinutes % 60;
      final timeStr = hours > 0 ? '${hours}h ${mins}m' : '${mins}m';

      final now = DateTime.now();
      final depletionTime = now.add(Duration(minutes: totalMinutes));
      final etaTimeStr =
          '${depletionTime.hour.toString().padLeft(2, '0')}:${depletionTime.minute.toString().padLeft(2, '0')}';

      return {
        'headline': 'Remaining Battery Life',
        'time': timeStr,
        'sub': 'Mixed daily use: ~${hours}h ${mins}m • Screen-on continuous: ~${(remainingEnergyMah / screenOnDrainMa).toStringAsFixed(1)}h',
        'eta': 'Until ~$etaTimeStr',
      };
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final timeData = _calculateAccurateTime();

    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        child: _isLoading
            ? Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: theme.primary,
                ),
              )
            : SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Independent Unboxed Half-Circle Voltage Gauge + Amperes/Watts & Brick Row
                    _buildChargingTelemetryCard(theme),

                    const SizedBox(height: 16),

                    // 2. Direct Phone Brand Name & Model Header Badge (Tap for hardware specs)
                    _buildDeviceHeader(theme),

                    const SizedBox(height: 16),

                    // 3. Dual Paired Cards: Battery Capacity (mAh) + Dynamic Filling Battery Level (%)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Battery Capacity in mAh with dedicated large multi-cell SVG icon
                        Expanded(
                          child: _buildCapacityCard(theme),
                        ),
                        const SizedBox(width: 12),
                        // Right: Battery % with dynamic wave-filling SVG icon matching exact percent
                        Expanded(
                          child: _buildBatteryLevelCard(theme),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // 4. Two-Column Row: Cable Mini Segmented Bars + Circular Temperature Gauge
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Cable & Protocol Backlit Segmented Status Bars
                        Expanded(
                          flex: 11,
                          child: _buildCableStatusCard(theme),
                        ),
                        const SizedBox(width: 12),
                        // Right: Small Circular Temperature Meter (Tap to toggle °C / °F)
                        Expanded(
                          flex: 9,
                          child: _buildTemperatureCard(theme),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // 5. Accurate Calculated Time Remaining Card
                    _buildAccurateTimeCard(theme, timeData),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
      ),
    );
  }

  // ===========================================================================
  // SECTION BUILDERS
  // ===========================================================================

  /// 1. Direct Device Brand Name & Model Header
  Widget _buildDeviceHeader(StationeryTheme theme) {
    return BouncyTap(
      key: const ValueKey('power_brand_card'),
      onTap: _showHardwareSpecSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Row(
          children: [
            // Official Hardware Brand SVG Vector Logo (Clean edge-to-edge without border box)
            BrandLogoWidget(
              brand: _brand,
              model: _model,
              size: 46,
              borderRadius: 13,
              showBorder: false,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Brand Name & Model directly without fussy filler text
                  Text(
                    '$_brand • $_model',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: theme.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _isCharging
                              ? const Color(0xFF10B981)
                              : (_percentage > 20 ? theme.primary : const Color(0xFFF43F5E)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '$_technology • $_health • ${_voltageV.toStringAsFixed(2)}V',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Live Refresh Indicator
            BouncyTap(
              onTap: () {
                SoundService().playTap();
                _fetchHardwareTelemetry();
              },
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.bg,
                  shape: BoxShape.circle,
                  border: Border.all(color: theme.border),
                ),
                child: Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: theme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 2. Battery Capacity Card (mAh) with Dedicated Large SVG Icon
  Widget _buildCapacityCard(StationeryTheme theme) {
    return BouncyTap(
      key: const ValueKey('power_capacity_card'),
      onTap: _showBatteryHealthSheet,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Large Custom SVG Capacity Cell Icon
            SizedBox(
              width: 72,
              height: 72,
              child: CustomPaint(
                painter: _CapacityCellSvgPainter(
                  strokeColor: theme.text,
                  accentColor: theme.primary,
                  fillColor: theme.primary.withValues(alpha: 0.15),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Bold mAh Value
            Text(
              _capacityMah > 0 ? _formatNumber(_capacityMah) : '--',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: theme.text,
              ),
            ),
            Text(
              'mAh',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: theme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _isCharging && !_isFull
                  ? '~${(((100 - _percentage) / 100.0) * (_currentCapacityMah > 0 ? _currentCapacityMah : _capacityMah)).round()} mAh needed'
                  : 'NOW ${_formatNumber(_currentCapacityMah)} • $_batteryHealthPercent%',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: theme.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  /// 3. Battery Level Card (%) with Dynamic-Filling Large SVG Icon
  Widget _buildBatteryLevelCard(StationeryTheme theme) {
    final isLow = _percentage <= 20;
    final stateColor = _isCharging
        ? const Color(0xFF10B981)
        : (isLow ? const Color(0xFFF43F5E) : theme.primary);

    return BouncyTap(
      onTap: () {
        SoundService().playTap();
        _fetchHardwareTelemetry();
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Large Dynamic Filling Battery SVG Icon
            SizedBox(
              width: 72,
              height: 72,
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return CustomPaint(
                    painter: _DynamicBatteryFillSvgPainter(
                      percentage: _percentage,
                      isCharging: _isCharging,
                      strokeColor: theme.text,
                      fillColor: stateColor,
                      pulseAlpha: _isCharging ? _pulseController.value : 0.0,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            // Bold Percentage Readout
            Text(
              '$_percentage%',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: theme.text,
              ),
            ),
            Text(
              _isCharging
                  ? (_isFull ? '100% FULL' : 'CHARGING • $_plugType')
                  : 'BATTERY',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: stateColor,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: stateColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _isCharging
                    ? (_isFull
                        ? '$_chargerProtocol (Float)'
                        : (_chargerRatedWatts > 0
                            ? '$_chargerProtocol • ${_chargerRatedWatts}W'
                            : _chargerProtocol))
                    : (_currentMa >= 1000
                        ? 'Discharging • ${(_currentMa / 1000.0).toStringAsFixed(2)}A'
                        : 'Discharging • ${_currentMa.round()}mA${_isCurrentEstimated ? " (Est)" : ""}'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: stateColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 1. Unboxed Independent Half-Circle Voltage Gauge + Amperes/Watts & Charging Brick Row
  Widget _buildChargingTelemetryCard(StationeryTheme theme) {
    final ampsDelivered = _currentMa / 1000.0;
    final wattsDelivered =
        _isCharging ? _deliveredWatts : (_voltageV * ampsDelivered);
    final Color gaugeColor =
        _isCharging ? const Color(0xFF10B981) : theme.primary;
    final double voltageProgress = (_voltageV <= 5.5
            ? (_voltageV / 5.0)
            : (_voltageV <= 10.5 ? (_voltageV / 10.0) : (_voltageV / 20.0)))
        .clamp(0.04, 1.0);
    final bool hasBrickData = _isCharging || _userOverrodeChargerRating;

    return Column(
      children: [
        // Completely Independent Unboxed Half-Circle Voltage Bar (Zero Container / Zero Border)
        Center(
          child: SmoothRadialGauge(
            size: 264,
            progress: voltageProgress,
            gaugeColor: gaugeColor,
            primaryColor: theme.primary,
            trackColor: theme.border.withValues(
              alpha: theme.isDark ? 0.45 : 0.65,
            ),
            endBenchmarkColor: const Color(0xFF10B981),
            smoothDamping: true,
            enableAutoPeakHold: true,
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isCharging
                      ? Icons.bolt_rounded
                      : Icons.electric_bolt_rounded,
                  size: 24,
                  color: gaugeColor,
                ),
                const SizedBox(height: 2),
                Text(
                  _voltageV.toStringAsFixed(2),
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 44,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                    color: theme.text,
                  ),
                ),
                Text(
                  'V',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: gaugeColor,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Side-by-Side Row: Left = Amperes & Watts, Right = Small Charging Brick Container
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left: Ampere & Watt Readout
              Expanded(
                flex: 11,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _isCharging
                          ? theme.primary.withValues(alpha: 0.35)
                          : theme.border,
                      width: 1.2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Flexible(
                                  child: Text(
                                    ampsDelivered.toStringAsFixed(2),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'A',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: theme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isCurrentEstimated ? 'Ampere (Est)' : 'Ampere',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 30,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        color: theme.border,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Flexible(
                                  child: Text(
                                    wattsDelivered.toStringAsFixed(1),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'W',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: gaugeColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isCurrentEstimated ? 'Watt (Est)' : 'Watt',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 10),

              // Right: Small Charging Brick Container (Hardware + Software Calculated Brick Wattage)
              Expanded(
                flex: 9,
                child: BouncyTap(
                  onTap: _showChargerRatingPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: hasBrickData
                            ? gaugeColor.withValues(alpha: 0.4)
                            : theme.border,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 34,
                          height: 34,
                          child: CustomPaint(
                            painter: _ChargingBrickSvgPainter(
                              strokeColor: theme.text,
                              accentColor: gaugeColor,
                              fillColor: gaugeColor.withValues(alpha: 0.14),
                              isCharging: _isCharging,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                hasBrickData && _chargerRatedWatts > 0
                                    ? '${_chargerRatedWatts}W'
                                    : '-- W',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: hasBrickData && _chargerRatedWatts > 0
                                      ? theme.text
                                      : theme.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 1),
                              Text(
                                hasBrickData && _chargerRatedWatts > 0
                                    ? 'Brick • $_chargerBrandLabel'
                                    : 'No Brick',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: theme.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String get _chargerBrandLabel {
    if (!_isCharging && !_userOverrodeChargerRating) return 'None';
    final b = _chargerBrand.toLowerCase();
    if (b.contains('moto')) return 'TurboPower';
    if (b.contains('sam')) return 'SFC';
    if (b.contains('one') || b.contains('oppo') || b.contains('realme')) {
      return 'SuperVOOC';
    }
    if (b.contains('xiao') || b.contains('redmi') || b.contains('poco')) {
      return 'HyperCharge';
    }
    if (b.contains('vivo') || b.contains('iqoo')) return 'FlashCharge';
    if (b.contains('apple')) return 'Apple PD';
    if (b.contains('google')) return 'Pixel PPS';
    if (b.contains('gan') || b.contains('pd')) return 'USB-PD';
    if (b.contains('qualcomm') || b.contains('qc')) return 'QC 3.0';
    if (b.contains('pc')) return 'USB Host';
    if (b.contains('standard')) return 'USB 5V';
    if (b.contains('qi')) return 'Qi';
    return _chargerBrand.split(' ').first;
  }

  /// 5. Cable & Protocol Mini Segmented Status Bars Card
  Widget _buildCableStatusCard(StationeryTheme theme) {
    final ampsDelivered = _currentMa / 1000.0;
    final wattsDelivered = _isCharging ? _deliveredWatts : (_voltageV * ampsDelivered);
    final chargerDisplay = _isCharging
        ? '${_chargerRatedWatts > 0 ? "${_chargerRatedWatts}W" : "Active"} ($_chargerBrandLabel)'
        : 'Unplugged';
    final cableDisplay = _isCharging
        ? '${_cableRatedWatts}W • ${wattsDelivered.toStringAsFixed(1)}W'
        : 'Disconnected';
    final phoneIngestDisplay = _isCharging
        ? (_maxSupportedWatts > 0
            ? '${_maxSupportedWatts}W Max • ${wattsDelivered.toStringAsFixed(1)}W'
            : '${wattsDelivered.toStringAsFixed(1)}W Live')
        : '${ampsDelivered.toStringAsFixed(2)}A Drain';
    final protocolStr = _isCharging
        ? (_isFull || _percentage >= 100 ? 'TRICKLE FLOAT' : _chargerProtocol.toUpperCase())
        : 'BATTERY DISCHARGE';
    final thermalStatus = _temperatureC > 45 ? 'Elevated' : (_temperatureC > 38 ? 'Warm' : 'Optimal');
    final efficiencyStr = _isCharging
        ? (_efficiencyPercent > 0
            ? '${_efficiencyPercent.toStringAsFixed(1)}% (VBUS→Cell)'
            : (_isFull ? 'Float Trickle' : 'Sync Buck'))
        : 'Direct BMS';

    final int chargerSegs = !_isCharging
        ? 0
        : (_chargerRatedWatts >= 65
            ? 5
            : (_chargerRatedWatts >= 30 ? 4 : (_chargerRatedWatts >= 15 ? 3 : 2)));
    final int cableSegs = !_isCharging
        ? 0
        : (_isFull ? 2 : (wattsDelivered >= 30 ? 5 : (wattsDelivered >= 15 ? 4 : 3)));
    final int ingestSegs = !_isCharging
        ? (ampsDelivered * 2.5).ceil().clamp(1, 5)
        : (_isFull ? 1 : (wattsDelivered >= 25 ? 5 : (wattsDelivered >= 12 ? 4 : 3)));
    final int protocolSegs = !_isCharging
        ? 1
        : (_isFull ? 2 : (_chargerRatedWatts >= 25 ? 5 : 3));
    final int impedanceSegs = !_isCharging ? 1 : (_isFull ? 3 : 4);
    final int thermalSegs = _temperatureC > 45 ? 2 : (_temperatureC > 42 ? 3 : 5);
    final int efficiencySegs = !_isCharging
        ? 5
        : (_efficiencyPercent > 0
            ? (_efficiencyPercent >= 90 ? 5 : (_efficiencyPercent >= 82 ? 4 : 3))
            : 5);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cable_rounded, size: 16, color: theme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'CABLE & LINK',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSegmentRow('Charger', chargerDisplay, chargerSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Cable Link', cableDisplay, cableSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Phone Ingest', phoneIngestDisplay, ingestSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Protocol', protocolStr, protocolSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Path Status', _isCharging ? 'Low-Drop Sync' : 'BMS Standby', impedanceSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Thermal', thermalStatus, thermalSegs, 5, theme),
          const SizedBox(height: 8),
          _buildSegmentRow('Efficiency', efficiencyStr, efficiencySegs, 5, theme),
        ],
      ),
    );
  }

  Widget _buildSegmentRow(
    String label,
    String value,
    int activeSegments,
    int totalSegments,
    StationeryTheme theme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: theme.text,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: List.generate(totalSegments, (idx) {
            final isActive = idx < activeSegments;
            return Expanded(
              child: Container(
                height: 4,
                margin: EdgeInsets.only(right: idx < totalSegments - 1 ? 3 : 0),
                decoration: BoxDecoration(
                  color: isActive
                      ? (_isCharging ? const Color(0xFF10B981) : theme.primary)
                      : theme.border,
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: isActive
                      ? [
                          BoxShadow(
                            color: (_isCharging ? const Color(0xFF10B981) : theme.primary).withValues(alpha: 0.35),
                            blurRadius: 2,
                            spreadRadius: 0.5,
                          ),
                        ]
                      : null,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  /// 6. Phone / System Temperature Small Circular Gauge (Tap to toggle °C / °F)
  Widget _buildTemperatureCard(StationeryTheme theme) {
    final tempC = _temperatureC;
    final displayTemp = _isFahrenheit ? (tempC * 9.0 / 5.0 + 32.0) : tempC;
    final unit = _isFahrenheit ? '°F' : '°C';

    final isWarm = tempC > 40.0;
    final isHot = tempC > 45.0;
    final tempColor = isHot
        ? const Color(0xFFF43F5E)
        : (isWarm ? const Color(0xFFF59E0B) : const Color(0xFF10B981));

    return BouncyTap(
      onTap: () {
        SoundService().playTap();
        setState(() {
          _isFahrenheit = !_isFahrenheit;
        });
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.thermostat_rounded, size: 16, color: tempColor),
                const SizedBox(width: 4),
                Text(
                  'TEMP',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Circular Ring Meter
            SizedBox(
              width: 80,
              height: 80,
              child: CustomPaint(
                painter: _TemperatureRingPainter(
                  temperatureC: tempC,
                  color: tempColor,
                  trackColor: theme.border,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayTemp.toStringAsFixed(1),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: theme.text,
                        ),
                      ),
                      Text(
                        unit,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isHot ? 'High' : (isWarm ? 'Warm' : 'Optimal'),
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tempColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 7. Accurate Calculated Time Remaining Card
  Widget _buildAccurateTimeCard(StationeryTheme theme, Map<String, String> timeData) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  timeData['headline']!.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: theme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.bg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.border),
                ),
                child: Text(
                  timeData['eta']!,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _isCharging ? const Color(0xFF10B981) : theme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            timeData['time']!,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 36,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.0,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            timeData['sub']!,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // INTERACTION HELPERS
  // ===========================================================================

  void _showBatteryHealthSheet() {
    SoundService().playClick();
    final theme = widget.theme;
    final healthPct = _batteryHealthPercent.clamp(1, 100);
    final Color healthColor = healthPct >= 88
        ? const Color(0xFF10B981)
        : (healthPct >= 75 ? const Color(0xFFF59E0B) : const Color(0xFFF43F5E));

    final bool hasCycles = _cycleCount >= 0;
    final int cyclesCrossed = hasCycles ? _cycleCount : 0;
    final int remainingCycles = _cyclesRemaining >= 0
        ? _cyclesRemaining
        : (hasCycles ? (_claimedCycles - cyclesCrossed).clamp(0, _claimedCycles) : -1);
    final double cycleFraction =
        (_claimedCycles > 0 && hasCycles) ? (cyclesCrossed / _claimedCycles).clamp(0.0, 1.0) : 0.0;
    final String chemLower = _batteryChemistry.toLowerCase();
    final String activeChemKey = chemLower.contains('si') && chemLower.contains('carb')
        ? 'sic'
        : (chemLower.contains('li-ion') || chemLower.contains('lithium-ion')
            ? 'liion'
            : 'lipoly');
    final double retainedFraction = _capacityMah > 0
        ? (_currentCapacityMah / _capacityMah).clamp(0.0, 1.0)
        : 1.0;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            key: const ValueKey('power_battery_health_sheet'),
            width: 356,
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            margin: const EdgeInsets.symmetric(horizontal: 18),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: theme.border, width: 1.3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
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
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: healthColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.battery_charging_full_rounded,
                            size: 20, color: healthColor),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Battery Capacity & Cycles',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              _batteryChemistry,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: theme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded,
                            size: 20, color: theme.textSecondary),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Compact App-Style Half-Circle Gauge: Battery Health % + Cycle Progress
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                    decoration: BoxDecoration(
                      color: theme.bg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.border),
                    ),
                    child: Column(
                      children: [
                        _HalfCircleBatteryGauge(
                          key: const ValueKey('power_half_circle_gauge'),
                          healthFraction: (healthPct / 100.0).clamp(0.05, 1.0),
                          cycleFraction: cycleFraction,
                          healthColor: healthColor,
                          cycleColor: theme.primary,
                          trackColor: theme.border.withValues(alpha: 0.55),
                          healthPct: healthPct,
                          textColor: theme.text,
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: theme.cardBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.border),
                          ),
                          child: Text(
                            hasCycles
                                ? '$cyclesCrossed / $_claimedCycles Cycles'
                                : 'Claimed $_claimedCycles Cycles',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: theme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _miniCycleStat(
                                theme,
                                label: _cyclesEstimated ? 'Est. Crossed' : 'Crossed',
                                value: hasCycles ? '$cyclesCrossed' : 'Locked',
                                accent: theme.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniCycleStat(
                                theme,
                                label: 'Claimed',
                                value: '$_claimedCycles',
                                accent: theme.text,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _miniCycleStat(
                                theme,
                                label: 'Remaining',
                                value: remainingCycles >= 0
                                    ? '$remainingCycles cycles'
                                    : '—',
                                accent: healthColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Brand Claim vs Current Remaining Full Capacity (mAh)
                  Row(
                    children: [
                      Expanded(
                        child: _healthMetricBox(
                          theme,
                          title: 'Brand Claim',
                          value: '${_formatNumber(_capacityMah)} mAh',
                          sub: 'Original Design',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _healthMetricBox(
                          theme,
                          title: 'Remaining Now',
                          value: '${_formatNumber(_currentCapacityMah)} mAh',
                          sub: _capacityLossMah > 0
                              ? '-$_capacityLossMah mAh wear'
                              : 'Full capacity intact',
                          accent: healthColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: retainedFraction,
                      minHeight: 7,
                      backgroundColor: theme.border,
                      color: healthColor,
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Battery Chemistry / Technology Selector Badge
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.bg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: theme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Battery Chemistry & Tech',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _chemBadge(
                                theme,
                                label: 'Li-Poly',
                                active: activeChemKey == 'lipoly',
                                color: healthColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _chemBadge(
                                theme,
                                label: 'Li-Ion',
                                active: activeChemKey == 'liion',
                                color: healthColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _chemBadge(
                                theme,
                                label: 'Silicon-Carbon',
                                active: activeChemKey == 'sic',
                                color: healthColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          activeChemKey == 'sic'
                              ? 'High-density Silicon-Carbon (Si/C) anode delivers higher mAh in slim form factors.'
                              : (activeChemKey == 'liion'
                                  ? 'Classic Lithium-Ion cell engineered for stable voltage curve and wide thermal tolerance.'
                                  : 'Lightweight Lithium Polymer pouch cell built for fast-charge thermal efficiency.'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            height: 1.35,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Detailed Lifecycle Specs
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: theme.bg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: theme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSpecRow(
                          'User Cycles Crossed',
                          hasCycles
                              ? '$cyclesCrossed cycles${_cyclesEstimated ? " (Est.)" : ""}'
                              : 'Not exposed by kernel',
                        ),
                        _buildSpecRow(
                          'OEM Claimed Lifespan',
                          '$_claimedCycles cycles (to 80%)',
                        ),
                        if (remainingCycles >= 0)
                          _buildSpecRow(
                            'Cycles Left Before 80%',
                            '$remainingCycles cycles',
                          ),
                        _buildSpecRow('Chemistry / Tech', _batteryChemistry),
                        _buildSpecRow(
                          'Cell Structure',
                          _isDualCell ? 'Dual-Cell Architecture' : 'Single-Cell Pack',
                        ),
                        _buildSpecRow('Capacity Source', _capacitySource),
                        _buildSpecRow('Cycle Source', _cycleSource),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniCycleStat(
    StationeryTheme theme, {
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chemBadge(
    StationeryTheme theme, {
    required String label,
    required bool active,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: 0.16) : theme.cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? color : theme.border,
          width: active ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (active) ...[
            Icon(Icons.check_circle_rounded, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? color : theme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _healthMetricBox(
    StationeryTheme theme, {
    required String title,
    required String value,
    required String sub,
    Color? accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent?.withValues(alpha: 0.4) ?? theme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: accent ?? theme.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  void _showHardwareSpecSheet() {
    SoundService().playClick();
    final brandInfo = BrandSvgLogos.getBrandInfo(_brand, _model);

    Map<String, dynamic>? hwSpecs;
    OnlineDeviceSpecs? onlineSpecs;
    bool loadingHw = true;
    bool loadingOnline = true;
    bool startedFetch = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            if (!startedFetch) {
              startedFetch = true;
              _powerChannel
                  .invokeMapMethod<dynamic, dynamic>('getDeviceHardwareSpecs')
                  .then((raw) {
                final mapped = raw != null ? Map<String, dynamic>.from(raw) : null;
                if (ctx.mounted) {
                  setSheetState(() {
                    hwSpecs = mapped;
                    loadingHw = false;
                  });
                }
                return DeviceSpecLookupService().fetchOnlineSpecs(
                  _brand,
                  _model,
                  marketName: mapped?['marketName']?.toString(),
                  codename: mapped?['deviceCodename']?.toString(),
                );
              }).then((specs) {
                if (ctx.mounted) {
                  setSheetState(() {
                    onlineSpecs = specs;
                    loadingOnline = false;
                  });
                }
              }).catchError((_) {
                if (ctx.mounted) {
                  setSheetState(() {
                    loadingHw = false;
                    loadingOnline = false;
                  });
                }
              });
            }

            final theme = widget.theme;
            final hw = hwSpecs ?? const <String, dynamic>{};

            return SafeArea(
              child: Container(
                key: const ValueKey('power_device_specs_sheet'),
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.86,
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          BrandLogoWidget(
                            brand: _brand,
                            model: _model,
                            size: 48,
                            borderRadius: 14,
                            showBorder: false,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$_brand • $_model',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  hw['chipset']?.toString().isNotEmpty == true
                                      ? hw['chipset'].toString()
                                      : 'Full Hardware & Internet Specs',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: brandInfo.primaryColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // 1. Live Android Hardware Sections (Display, Camera, RAM/Storage, SoC/CPU/GPU/NPU)
                      if (loadingHw)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Reading Android hardware subsystem...',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (hw.isNotEmpty) ...[
                        _specSectionHeader(theme, Icons.phone_android_rounded, 'Display & Color'),
                        _buildSpecRow('Screen Size', hw['screenSizeInches']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Resolution', hw['resolution']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Pixel Density', hw['density']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Refresh Rate', hw['refreshRate']?.toString() ?? '60Hz'),
                        _buildSpecRow('HDR & Gamut', hw['hdrWideColor']?.toString() ?? 'sRGB'),

                        const SizedBox(height: 10),
                        _specSectionHeader(theme, Icons.camera_alt_rounded, 'Camera Optics (Camera2)'),
                        _buildSpecRow('Rear Camera(s)', hw['backCamera']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Front Camera', hw['frontCamera']?.toString() ?? 'Unavailable'),

                        const SizedBox(height: 10),
                        _specSectionHeader(theme, Icons.memory_rounded, 'Memory & Silicon'),
                        _buildSpecRow('RAM Memory', hw['ramSummary']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Storage', hw['storageSummary']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('Chipset (SoC)', hw['chipset']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('CPU & Cores', hw['cpu']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('GPU Graphics', hw['gpu']?.toString() ?? 'Unavailable'),
                        _buildSpecRow('NPU / TPU AI', hw['npuTpu']?.toString() ?? 'Unavailable'),
                        if ((hw['androidVersion']?.toString() ?? '').isNotEmpty)
                          _buildSpecRow('Android OS', hw['androidVersion'].toString()),
                      ],

                      const SizedBox(height: 12),

                      // 2. Real Online Device Database Card (Wikipedia / Internet)
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: theme.bg,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: theme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.public_rounded,
                                    size: 16, color: theme.primary),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    loadingOnline
                                        ? 'Fetching Online Device Specs...'
                                        : (onlineSpecs != null
                                            ? 'Internet Datasheet • ${onlineSpecs!.title}'
                                            : 'Online Lookup Offline / Unavailable'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: theme.text,
                                    ),
                                  ),
                                ),
                                if (onlineSpecs != null)
                                  TextButton(
                                    onPressed: () {
                                      final url = Uri.tryParse(onlineSpecs!.sourceUrl);
                                      if (url != null) {
                                        launchUrl(url,
                                            mode: LaunchMode.externalApplication);
                                      }
                                    },
                                    child: Text(
                                      'Source',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: theme.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (loadingOnline)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: LinearProgressIndicator(
                                  minHeight: 3,
                                  color: theme.primary,
                                  backgroundColor: theme.border,
                                ),
                              )
                            else if (onlineSpecs != null) ...[
                              if (onlineSpecs!.summary.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  onlineSpecs!.summary,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    height: 1.4,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              if (onlineSpecs!.display != null)
                                _buildSpecRow('Listed Display', onlineSpecs!.display!),
                              if (onlineSpecs!.resolution != null)
                                _buildSpecRow('Listed Resolution', onlineSpecs!.resolution!),
                              if (onlineSpecs!.chipset != null)
                                _buildSpecRow('Listed SoC', onlineSpecs!.chipset!),
                              if (onlineSpecs!.cpu != null)
                                _buildSpecRow('Listed CPU', onlineSpecs!.cpu!),
                              if (onlineSpecs!.gpu != null)
                                _buildSpecRow('Listed GPU', onlineSpecs!.gpu!),
                              if (onlineSpecs!.npu != null)
                                _buildSpecRow('Listed NPU / AI', onlineSpecs!.npu!),
                              if (onlineSpecs!.memory != null)
                                _buildSpecRow('Listed RAM', onlineSpecs!.memory!),
                              if (onlineSpecs!.storage != null)
                                _buildSpecRow('Listed Storage', onlineSpecs!.storage!),
                              if (onlineSpecs!.rearCamera != null)
                                _buildSpecRow('Listed Rear Cam', onlineSpecs!.rearCamera!),
                              if (onlineSpecs!.frontCamera != null)
                                _buildSpecRow('Listed Front Cam', onlineSpecs!.frontCamera!),
                              if (onlineSpecs!.battery != null)
                                _buildSpecRow('Listed Battery', onlineSpecs!.battery!),
                            ] else
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'All hardware specs above are live directly from your device sensors, Camera2 API & Android Display/CPU subsystems.',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                            if (!loadingOnline) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () {
                                    final targetModel = (hw['marketName']?.toString().isNotEmpty == true)
                                        ? hw['marketName'].toString()
                                        : _model;
                                    final q = Uri.encodeComponent('$_brand $targetModel full specifications');
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => BrowserScreen(
                                          theme: theme,
                                          initialUrl: 'https://www.google.com/search?q=$q',
                                        ),
                                      ),
                                    );
                                  },
                                  icon: Icon(Icons.open_in_browser_rounded, size: 15, color: theme.primary),
                                  label: Text(
                                    'Search Full Web Datasheet',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: theme.primary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),

                      // 3. Live Power & Charging Telemetry
                      _specSectionHeader(theme, Icons.bolt_rounded, 'Power & Charging'),
                      _buildSpecRow('Factory Design', '${_formatNumber(_capacityMah)} mAh • $_batteryChemistry'),
                      _buildSpecRow('Remaining Capacity', '${_formatNumber(_currentCapacityMah)} mAh ($_batteryHealthPercent%)'),
                      _buildSpecRow('Fast Charge Tech', _fastChargeProtocol),
                      _buildSpecRow(
                        'Max Hardware Input',
                        _maxSupportedWatts > 0 ? '${_maxSupportedWatts}W Supported' : 'Standard USB Profile',
                      ),
                      _buildSpecRow('Connected Charger', _isCharging ? '$_chargerBrand • ${_chargerRatedWatts}W' : 'Unplugged'),
                      _buildSpecRow('Brick Detection', _brickSource),
                      _buildSpecRow('Cable Rating', '${_cableRatedWatts}W E-Marker'),
                      _buildSpecRow('Voltage / Current', '${_voltageV.toStringAsFixed(2)} V • ${_currentMa.toStringAsFixed(0)} mA'),
                      _buildSpecRow('Delivered Power', '${_deliveredWatts.toStringAsFixed(1)} W'),
                      if (_isCharging && _inputWatts > 0)
                        _buildSpecRow('VBUS Input Power', '${_inputWatts.toStringAsFixed(1)} W'),
                      if (_isCharging && _efficiencyPercent > 0)
                        _buildSpecRow('Conversion Eff.', '${_efficiencyPercent.toStringAsFixed(1)}%'),
                      _buildSpecRow('Temperature', '${_temperatureC.toStringAsFixed(1)} °C'),
                      if (_cycleCount > 0)
                        _buildSpecRow('Charge Cycles', '$_cycleCount / $_claimedCycles cycles'),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _specSectionHeader(StationeryTheme theme, IconData icon, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, top: 2),
      child: Row(
        children: [
          Icon(icon, size: 15, color: theme.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: theme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpecRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: widget.theme.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: widget.theme.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showChargerRatingPicker() {
    SoundService().playClick();
    const presets = <_ChargerPreset>[
      // Motorola
      _ChargerPreset(
        title: 'Motorola TurboPower 125W',
        subtitle: 'Dual-Cell GaN Ultra Protocol (20V @ 6.25A)',
        brand: 'Motorola',
        protocol: 'TurboPower 125W',
        technology: 'TurboPower 125W (OEM Authentic)',
        watts: 125,
      ),
      _ChargerPreset(
        title: 'Motorola TurboPower 68W',
        subtitle: 'BMS High-Current Direct Link (11V @ 6.2A)',
        brand: 'Motorola',
        protocol: 'TurboPower 68W',
        technology: 'TurboPower 68W (OEM Authentic)',
        watts: 68,
      ),
      _ChargerPreset(
        title: 'Motorola TurboPower 33W',
        subtitle: 'Turbo Quick Handshake (11V @ 3A)',
        brand: 'Motorola',
        protocol: 'TurboPower 33W',
        technology: 'TurboPower 33W (OEM Authentic)',
        watts: 33,
      ),
      _ChargerPreset(
        title: 'Motorola TurboPower 30W',
        subtitle: 'Fast Charging Adapter (10V @ 3A)',
        brand: 'Motorola',
        protocol: 'TurboPower 30W',
        technology: 'TurboPower 30W (OEM Authentic)',
        watts: 30,
      ),

      // Samsung
      _ChargerPreset(
        title: 'Samsung Super Fast Charging 2.0 (45W)',
        subtitle: 'USB-PD 3.0 PPS (10V @ 4.5A / 15V @ 3A)',
        brand: 'Samsung',
        protocol: 'Super Fast Charging 2.0',
        technology: 'Samsung SFC 2.0 (USB-PD PPS 45W)',
        watts: 45,
      ),
      _ChargerPreset(
        title: 'Samsung Super Fast Charging (25W)',
        subtitle: 'USB-PD 3.0 PPS (9V @ 2.77A)',
        brand: 'Samsung',
        protocol: 'Super Fast Charging',
        technology: 'Samsung SFC (USB-PD PPS 25W)',
        watts: 25,
      ),
      _ChargerPreset(
        title: 'Samsung Adaptive Fast Charging (15W)',
        subtitle: 'AFC Standard Profile (9V @ 1.67A)',
        brand: 'Samsung',
        protocol: 'Adaptive Fast Charging',
        technology: 'Samsung AFC (15W)',
        watts: 15,
      ),

      // OnePlus / Oppo / Realme
      _ChargerPreset(
        title: 'SUPERVOOC 150W Endurance',
        subtitle: 'Direct Low-Voltage High-Current (20V @ 7.5A)',
        brand: 'OnePlus / Oppo',
        protocol: 'SUPERVOOC 150W',
        technology: 'SUPERVOOC 150W Flash Charge',
        watts: 150,
      ),
      _ChargerPreset(
        title: 'SUPERVOOC 100W Dual-Cell',
        subtitle: 'Dual Battery Rapid Charge (11V @ 9.1A)',
        brand: 'OnePlus / Oppo',
        protocol: 'SUPERVOOC 100W',
        technology: 'SUPERVOOC 100W Flash Charge',
        watts: 100,
      ),
      _ChargerPreset(
        title: 'SUPERVOOC 80W Flash Charge',
        subtitle: 'Direct Rapid Protocol (11V @ 7.3A)',
        brand: 'OnePlus / Oppo',
        protocol: 'SUPERVOOC 80W',
        technology: 'SUPERVOOC 80W Flash Charge',
        watts: 80,
      ),
      _ChargerPreset(
        title: 'SUPERVOOC 67W / Warp Charge 65',
        subtitle: 'High-Efficiency Direct Charge (11V @ 6.1A)',
        brand: 'OnePlus / Oppo',
        protocol: 'SUPERVOOC 67W',
        technology: 'SUPERVOOC 67W Flash Charge',
        watts: 67,
      ),

      // Xiaomi / Redmi / POCO
      _ChargerPreset(
        title: 'Xiaomi HyperCharge 120W',
        subtitle: 'Surge P1 Dual Charge Pumps (20V @ 6A)',
        brand: 'Xiaomi',
        protocol: 'HyperCharge 120W',
        technology: 'Xiaomi HyperCharge 120W (OEM)',
        watts: 120,
      ),
      _ChargerPreset(
        title: 'Xiaomi HyperCharge 90W',
        subtitle: 'Ultra Rapid Link (20V @ 4.5A)',
        brand: 'Xiaomi',
        protocol: 'HyperCharge 90W',
        technology: 'Xiaomi HyperCharge 90W (OEM)',
        watts: 90,
      ),
      _ChargerPreset(
        title: 'Xiaomi Mi Turbo Charge 67W',
        subtitle: 'High-Density Turbo Protocol (11V @ 6.1A)',
        brand: 'Xiaomi',
        protocol: 'Turbo Charge 67W',
        technology: 'Xiaomi Mi Turbo Charge 67W',
        watts: 67,
      ),
      _ChargerPreset(
        title: 'Xiaomi Mi Turbo Charge 33W',
        subtitle: 'Standard Turbo Handshake (11V @ 3A)',
        brand: 'Xiaomi',
        protocol: 'Turbo Charge 33W',
        technology: 'Xiaomi Mi Turbo Charge 33W',
        watts: 33,
      ),

      // Vivo & iQOO
      _ChargerPreset(
        title: 'vivo FlashCharge 120W',
        subtitle: 'Ultra Fast Dual-Cell Pump (20V @ 6A)',
        brand: 'Vivo / iQOO',
        protocol: 'FlashCharge 120W',
        technology: 'vivo FlashCharge 120W (OEM)',
        watts: 120,
      ),
      _ChargerPreset(
        title: 'vivo FlashCharge 80W',
        subtitle: 'Rapid Direct Charge (11V @ 7.3A)',
        brand: 'Vivo / iQOO',
        protocol: 'FlashCharge 80W',
        technology: 'vivo FlashCharge 80W (OEM)',
        watts: 80,
      ),
      _ChargerPreset(
        title: 'vivo FlashCharge 44W',
        subtitle: 'FlashCharge Standard (11V @ 4A)',
        brand: 'Vivo / iQOO',
        protocol: 'FlashCharge 44W',
        technology: 'vivo FlashCharge 44W (OEM)',
        watts: 44,
      ),

      // Apple
      _ChargerPreset(
        title: 'Apple 30W USB-PD Adapter',
        subtitle: 'USB-C Power Delivery (20V @ 1.5A / 15V @ 2A)',
        brand: 'Apple',
        protocol: 'Apple USB-PD (30W)',
        technology: 'Apple USB-PD Fast Charge (30W)',
        watts: 30,
      ),
      _ChargerPreset(
        title: 'Apple 20W USB-PD Adapter',
        subtitle: 'Official iPhone Fast Charge (9V @ 2.22A)',
        brand: 'Apple',
        protocol: 'Apple USB-PD (20W)',
        technology: 'Apple 20W USB-PD Adapter',
        watts: 20,
      ),

      // Google Pixel
      _ChargerPreset(
        title: 'Google Pixel 37W PPS Charger',
        subtitle: 'USB Power Delivery 3.0 PPS (21V @ 2.25A)',
        brand: 'Google',
        protocol: 'Google USB-PD PPS',
        technology: 'Google 37W USB-PD 3.0 PPS',
        watts: 37,
      ),
      _ChargerPreset(
        title: 'Google Pixel 30W USB-PD',
        subtitle: 'Standard Pixel PPS Profile (20V @ 1.5A)',
        brand: 'Google',
        protocol: 'Google USB-PD PPS',
        technology: 'Google 30W USB-PD 3.0 PPS',
        watts: 30,
      ),

      // Universal GaN USB-PD PPS (Third-Party)
      _ChargerPreset(
        title: 'Universal GaN USB-PD PPS 100W',
        subtitle: 'Multi-Protocol GaN Adapter (Anker / Ugreen / Baseus)',
        brand: 'Universal GaN',
        protocol: 'USB-PD 3.0 PPS (100W)',
        technology: 'USB-PD 3.0 PPS (Universal GaN 100W)',
        watts: 100,
      ),
      _ChargerPreset(
        title: 'Universal GaN USB-PD PPS 65W',
        subtitle: 'Standard Laptop/Mobile GaN (20V @ 3.25A)',
        brand: 'Universal GaN',
        protocol: 'USB-PD 3.0 PPS (65W)',
        technology: 'USB-PD 3.0 PPS (Universal GaN 65W)',
        watts: 65,
      ),
      _ChargerPreset(
        title: 'Universal GaN USB-PD PPS 45W',
        subtitle: 'Compact PPS Multi-Device (15V @ 3A / 20V @ 2.25A)',
        brand: 'Universal GaN',
        protocol: 'USB-PD 3.0 PPS (45W)',
        technology: 'USB-PD 3.0 PPS (Universal GaN 45W)',
        watts: 45,
      ),
      _ChargerPreset(
        title: 'Universal USB-PD 30W Adapter',
        subtitle: 'Compact USB-C Fast Charger (9V @ 3A)',
        brand: 'Universal PD',
        protocol: 'USB-PD 30W',
        technology: 'USB-PD 30W Fast Charger',
        watts: 30,
      ),
      _ChargerPreset(
        title: 'Qualcomm Quick Charge 3.0 (18W)',
        subtitle: 'QC 3.0 Dynamic Voltage (9V @ 2A / 12V @ 1.5A)',
        brand: 'Qualcomm QC',
        protocol: 'Quick Charge 3.0',
        technology: 'Qualcomm Quick Charge 3.0 (18W)',
        watts: 18,
      ),
      _ChargerPreset(
        title: 'Standard 5V / 2A USB (10W)',
        subtitle: 'Standard Wall Adapter (DCP 5V @ 2.0A)',
        brand: 'Standard USB',
        protocol: 'Standard 10W DCP',
        technology: 'Standard 5V/2A (10W USB)',
        watts: 10,
      ),
      _ChargerPreset(
        title: 'PC USB Host Port (5W)',
        subtitle: 'Computer / Laptop USB Port (5V @ 0.5A - 0.9A)',
        brand: 'PC USB',
        protocol: 'USB Host (5W)',
        technology: 'PC USB 2.0/3.0 (5V 0.5A - 0.9A)',
        watts: 5,
      ),
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.theme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.78,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Charger & Protocol Calibration',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: widget.theme.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Active: ${_chargerRatedWatts}W • $_chargerProtocol',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Auto-Detect Reset Pill Button
                BouncyTap(
                  onTap: () {
                    SoundService().playTap();
                    setState(() {
                      _userOverrodeChargerRating = false;
                    });
                    _fetchHardwareTelemetry();
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: widget.theme.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: widget.theme.primary.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 16, color: widget.theme.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Reset to Hardware Auto-Detect',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: widget.theme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    itemCount: presets.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final p = presets[idx];
                      final isSelected = p.watts == _chargerRatedWatts && p.protocol == _chargerProtocol;
                      return BouncyTap(
                        onTap: () {
                          SoundService().playTap();
                          setState(() {
                            _chargerRatedWatts = p.watts;
                            _chargerBrand = p.brand;
                            _chargerProtocol = p.protocol;
                            _chargerTechnology = p.technology;
                            _cableRatedWatts = p.watts >= 65 ? 100 : 60;
                            _userOverrodeChargerRating = true;
                          });
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? widget.theme.primary.withValues(alpha: 0.12)
                                : widget.theme.bg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? widget.theme.primary
                                  : widget.theme.border,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? widget.theme.primary
                                      : widget.theme.cardBg,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: isSelected ? widget.theme.primary : widget.theme.border,
                                  ),
                                ),
                                child: Text(
                                  '${p.watts}W',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: isSelected ? Colors.white : widget.theme.text,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.title,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: widget.theme.text,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      p.subtitle,
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w500,
                                        color: widget.theme.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                Icon(Icons.check_circle_rounded, size: 18, color: widget.theme.primary),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatNumber(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }
}

class _ChargerPreset {
  final String title;
  final String subtitle;
  final String brand;
  final String protocol;
  final String technology;
  final int watts;

  const _ChargerPreset({
    required this.title,
    required this.subtitle,
    required this.brand,
    required this.protocol,
    required this.technology,
    required this.watts,
  });
}

// =============================================================================
// VECTOR SVG PAINTERS
// =============================================================================

/// Minimal Vector SVG Charging Brick (Power Adapter) Icon
class _ChargingBrickSvgPainter extends CustomPainter {
  final Color strokeColor;
  final Color accentColor;
  final Color fillColor;
  final bool isCharging;

  _ChargingBrickSvgPainter({
    required this.strokeColor,
    required this.accentColor,
    required this.fillColor,
    required this.isCharging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final accentStroke = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final accentFill = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    // Top AC prongs
    canvas.drawLine(
      Offset(w * 0.36, h * 0.12),
      Offset(w * 0.36, h * 0.27),
      strokePaint,
    );
    canvas.drawLine(
      Offset(w * 0.64, h * 0.12),
      Offset(w * 0.64, h * 0.27),
      strokePaint,
    );

    // Brick body
    final brickRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.20, h * 0.27, w * 0.60, h * 0.56),
      Radius.circular(w * 0.14),
    );
    canvas.drawRRect(brickRect, fillPaint);
    canvas.drawRRect(brickRect, strokePaint);

    // Bottom USB-C cable strain collar
    final collar = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.41, h * 0.83, w * 0.18, h * 0.08),
      Radius.circular(w * 0.03),
    );
    canvas.drawRRect(collar, strokePaint);

    if (isCharging) {
      final bolt = Path()
        ..moveTo(w * 0.53, h * 0.37)
        ..lineTo(w * 0.41, h * 0.56)
        ..lineTo(w * 0.50, h * 0.56)
        ..lineTo(w * 0.47, h * 0.72)
        ..lineTo(w * 0.59, h * 0.52)
        ..lineTo(w * 0.50, h * 0.52)
        ..close();
      canvas.drawPath(bolt, accentFill);
    } else {
      // Subtle USB-C port line
      canvas.drawLine(
        Offset(w * 0.42, h * 0.55),
        Offset(w * 0.58, h * 0.55),
        accentStroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChargingBrickSvgPainter old) =>
      old.strokeColor != strokeColor ||
      old.accentColor != accentColor ||
      old.fillColor != fillColor ||
      old.isCharging != isCharging;
}

/// Large Battery Capacity (mAh) Multi-Cell Vector SVG Icon
class _CapacityCellSvgPainter extends CustomPainter {
  final Color strokeColor;
  final Color accentColor;
  final Color fillColor;

  _CapacityCellSvgPainter({
    required this.strokeColor,
    required this.accentColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final p = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final accentPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    // Dual-cell battery architecture layout
    // Cell 1 (Left)
    final cell1 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.16, h * 0.24, w * 0.30, h * 0.60),
      Radius.circular(w * 0.08),
    );
    canvas.drawRRect(cell1, fillPaint);
    canvas.drawRRect(cell1, p);

    // Terminal nipple 1
    final nipple1 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.26, h * 0.16, w * 0.10, h * 0.08),
      Radius.circular(w * 0.02),
    );
    canvas.drawRRect(nipple1, p);

    // Cell 2 (Right)
    final cell2 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.54, h * 0.24, w * 0.30, h * 0.60),
      Radius.circular(w * 0.08),
    );
    canvas.drawRRect(cell2, fillPaint);
    canvas.drawRRect(cell2, p);

    // Terminal nipple 2
    final nipple2 = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.64, h * 0.16, w * 0.10, h * 0.08),
      Radius.circular(w * 0.02),
    );
    canvas.drawRRect(nipple2, p);

    // Connecting Parallel Bus Bar
    canvas.drawLine(Offset(w * 0.31, h * 0.16), Offset(w * 0.69, h * 0.16), accentPaint);
    canvas.drawCircle(Offset(w * 0.50, h * 0.16), 2.5, Paint()..color = accentColor);

    // Internal chemical matrix grids
    canvas.drawLine(Offset(w * 0.22, h * 0.42), Offset(w * 0.40, h * 0.42), accentPaint);
    canvas.drawLine(Offset(w * 0.22, h * 0.54), Offset(w * 0.40, h * 0.54), accentPaint);
    canvas.drawLine(Offset(w * 0.22, h * 0.66), Offset(w * 0.40, h * 0.66), accentPaint);

    canvas.drawLine(Offset(w * 0.60, h * 0.42), Offset(w * 0.78, h * 0.42), accentPaint);
    canvas.drawLine(Offset(w * 0.60, h * 0.54), Offset(w * 0.78, h * 0.54), accentPaint);
    canvas.drawLine(Offset(w * 0.60, h * 0.66), Offset(w * 0.78, h * 0.66), accentPaint);
  }

  @override
  bool shouldRepaint(covariant _CapacityCellSvgPainter old) =>
      old.strokeColor != strokeColor ||
      old.accentColor != accentColor ||
      old.fillColor != fillColor;
}

/// Dynamic Filling Battery Level (%) Vector SVG Icon
/// Fills dynamically according to the exact percentage (0% to 100%) with wave meniscus
class _DynamicBatteryFillSvgPainter extends CustomPainter {
  final int percentage;
  final bool isCharging;
  final Color strokeColor;
  final Color fillColor;
  final double pulseAlpha;

  _DynamicBatteryFillSvgPainter({
    required this.percentage,
    required this.isCharging,
    required this.strokeColor,
    required this.fillColor,
    required this.pulseAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final p = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Vertical Battery Casing
    final outerRect = Rect.fromLTWH(w * 0.24, h * 0.20, w * 0.52, h * 0.68);
    final outerRRect = RRect.fromRectAndRadius(outerRect, Radius.circular(w * 0.12));

    // Terminal nipple on top
    final nipple = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.41, h * 0.12, w * 0.18, h * 0.08),
      Radius.circular(w * 0.03),
    );
    canvas.drawRRect(nipple, p);

    // Draw outer casing
    canvas.drawRRect(outerRRect, p);

    // Clip inner region to draw the dynamic fill level exactly
    const innerPadding = 3.5;
    final innerRect = Rect.fromLTWH(
      outerRect.left + innerPadding,
      outerRect.top + innerPadding,
      outerRect.width - (innerPadding * 2),
      outerRect.height - (innerPadding * 2),
    );
    final innerRRect = RRect.fromRectAndRadius(
      innerRect,
      Radius.circular(w * 0.09),
    );

    canvas.save();
    canvas.clipRRect(innerRRect);

    // Dynamic filling from bottom up with liquid meniscus wave
    final fillFraction = (percentage.clamp(0, 100) / 100.0);
    final fillHeight = innerRect.height * fillFraction;
    final fillTop = innerRect.bottom - fillHeight;

    if (fillHeight > 0) {
      final fillPath = Path();
      fillPath.moveTo(innerRect.left, innerRect.bottom);
      fillPath.lineTo(innerRect.right, innerRect.bottom);
      fillPath.lineTo(innerRect.right, fillTop);

      // Smooth liquid meniscus wave curve
      final waveOffset = isCharging ? (1.5 * math.sin(pulseAlpha * math.pi)) : 0.0;
      fillPath.quadraticBezierTo(
        innerRect.left + (innerRect.width * 0.5),
        fillTop - waveOffset,
        innerRect.left,
        fillTop,
      );
      fillPath.close();

      final fillPaint = Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill;
      canvas.drawPath(fillPath, fillPaint);

      // Soft energy glow when charging
      if (isCharging) {
        final glowPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.20 + (pulseAlpha * 0.18))
          ..style = PaintingStyle.fill;
        canvas.drawPath(fillPath, glowPaint);
      }
    }

    // Subtle level reference ticks at 25%, 50%, 75%
    final tickPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (int step = 1; step <= 3; step++) {
      final y = innerRect.bottom - (innerRect.height * (step * 0.25));
      canvas.drawLine(Offset(innerRect.right - 4, y), Offset(innerRect.right, y), tickPaint);
    }

    canvas.restore();

    // If charging, draw bold centered lightning bolt
    if (isCharging) {
      final boltPaint = Paint()
        ..color = strokeColor
        ..style = PaintingStyle.fill;
      final boltStroke = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;

      final bolt = Path()
        ..moveTo(w * 0.52, h * 0.34)
        ..lineTo(w * 0.38, h * 0.53)
        ..lineTo(w * 0.49, h * 0.53)
        ..lineTo(w * 0.45, h * 0.72)
        ..lineTo(w * 0.62, h * 0.50)
        ..lineTo(w * 0.51, h * 0.50)
        ..close();

      canvas.drawPath(bolt, boltPaint);
      canvas.drawPath(bolt, boltStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _DynamicBatteryFillSvgPainter old) =>
      old.percentage != percentage ||
      old.isCharging != isCharging ||
      old.strokeColor != strokeColor ||
      old.fillColor != fillColor ||
      old.pulseAlpha != pulseAlpha;
}

/// Circular Temperature Ring Gauge Painter
class _TemperatureRingPainter extends CustomPainter {
  final double temperatureC;
  final Color color;
  final Color trackColor;

  _TemperatureRingPainter({
    required this.temperatureC,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 6;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    // 270 degree sweep from 135 deg (bottom-left) to 405 deg (bottom-right)
    const startAngle = (135 * math.pi) / 180;
    const totalSweep = (270 * math.pi) / 180;

    // Draw background track
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      totalSweep,
      false,
      trackPaint,
    );

    // Temperature mapping: 15°C -> 0.0, 50°C -> 1.0
    final fraction = ((temperatureC - 15.0) / 35.0).clamp(0.0, 1.0);
    final activeSweep = totalSweep * fraction;

    if (activeSweep > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        activeSweep,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TemperatureRingPainter old) =>
      old.temperatureC != temperatureC ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Compact 180-degree semi-circular dual-arc meter showing Battery Health %
/// on the outer arch and Charging Cycles Crossed vs Claimed on the inner arch.
class _HalfCircleBatteryGauge extends StatelessWidget {
  final double healthFraction;
  final double cycleFraction;
  final Color healthColor;
  final Color cycleColor;
  final Color trackColor;
  final int healthPct;
  final Color textColor;

  const _HalfCircleBatteryGauge({
    super.key,
    required this.healthFraction,
    required this.cycleFraction,
    required this.healthColor,
    required this.cycleColor,
    required this.trackColor,
    required this.healthPct,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 224,
      height: 122,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (_, anim, __) {
                return CustomPaint(
                  painter: _HalfCircleBatteryGaugePainter(
                    healthFraction: (healthFraction * anim).clamp(0.0, 1.0),
                    cycleFraction: (cycleFraction * anim).clamp(0.0, 1.0),
                    healthColor: healthColor,
                    cycleColor: cycleColor,
                    trackColor: trackColor,
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$healthPct%',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: textColor,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'BATTERY HEALTH',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: healthColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HalfCircleBatteryGaugePainter extends CustomPainter {
  final double healthFraction;
  final double cycleFraction;
  final Color healthColor;
  final Color cycleColor;
  final Color trackColor;

  const _HalfCircleBatteryGaugePainter({
    required this.healthFraction,
    required this.cycleFraction,
    required this.healthColor,
    required this.cycleColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 12);
    final outerRadius = math.min(size.width / 2 - 14, size.height - 22);
    final innerRadius = outerRadius - 17;

    const startAngle = math.pi;
    const fullHalfSweep = math.pi;

    // 1. Outer Health Track & Active Arc
    final outerTrackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerRadius),
      startAngle,
      fullHalfSweep,
      false,
      outerTrackPaint,
    );

    if (healthFraction > 0) {
      final outerActivePaint = Paint()
        ..color = healthColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round;
      final healthSweep = fullHalfSweep * healthFraction.clamp(0.0, 1.0);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        startAngle,
        healthSweep,
        false,
        outerActivePaint,
      );

      final tipAngle = startAngle + healthSweep;
      final tip = Offset(
        center.dx + outerRadius * math.cos(tipAngle),
        center.dy + outerRadius * math.sin(tipAngle),
      );
      canvas.drawCircle(tip, 6.5, Paint()..color = healthColor.withValues(alpha: 0.3));
      canvas.drawCircle(tip, 3.8, Paint()..color = Colors.white);
    }

    // 2. Inner Concentric Cycle Progress Track & Active Arc
    final innerTrackPaint = Paint()
      ..color = trackColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: innerRadius),
      startAngle,
      fullHalfSweep,
      false,
      innerTrackPaint,
    );

    if (cycleFraction > 0) {
      final innerActivePaint = Paint()
        ..color = cycleColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: innerRadius),
        startAngle,
        fullHalfSweep * cycleFraction.clamp(0.0, 1.0),
        false,
        innerActivePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfCircleBatteryGaugePainter old) =>
      old.healthFraction != healthFraction ||
      old.cycleFraction != cycleFraction ||
      old.healthColor != healthColor ||
      old.cycleColor != cycleColor ||
      old.trackColor != trackColor;
}
