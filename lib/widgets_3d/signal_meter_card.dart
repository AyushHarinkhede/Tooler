import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/media_tools_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';

/// Live Wi-Fi & Bluetooth RSSI Signal Meter card integrated inside Device Test.
class SignalMeterCard extends StatefulWidget {
  final StationeryTheme theme;

  const SignalMeterCard({super.key, required this.theme});

  @override
  State<SignalMeterCard> createState() => _SignalMeterCardState();
}

class _SignalMeterCardState extends State<SignalMeterCard> {
  final MediaToolsService _service = MediaToolsService();
  SignalMeterTelemetry _telemetry = SignalMeterTelemetry(
    wifi: const WifiSignalSnapshot(),
    bluetooth: const BluetoothSignalSnapshot(),
    timestamp: DateTime.now(),
  );
  Timer? _pollTimer;
  bool _scanningBle = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_scanningBle) _service.stopBleScan();
    super.dispose();
  }

  Future<void> _refresh() async {
    final snap = await _service.getSignalTelemetry();
    if (mounted) {
      setState(() => _telemetry = snap);
    }
  }

  Future<void> _toggleBleScan() async {
    SoundService().playClick();
    if (_scanningBle) {
      await _service.stopBleScan();
      if (mounted) setState(() => _scanningBle = false);
      return;
    }
    final started = await _service.startBleScan();
    if (mounted) {
      setState(() => _scanningBle = started);
      if (started) {
        Future.delayed(const Duration(seconds: 12), () {
          if (mounted) setState(() => _scanningBle = false);
        });
      }
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final wifi = _telemetry.wifi;
    final bt = _telemetry.bluetooth;
    final quality = (wifi.qualityPercent / 100.0).clamp(0.0, 1.0);
    final wifiColor = wifi.connected
        ? (wifi.rssiDbm >= -60
            ? const Color(0xFF10B981)
            : wifi.rssiDbm >= -75
                ? const Color(0xFFF59E0B)
                : const Color(0xFFF43F5E))
        : theme.textSecondary;

    return Container(
      key: const ValueKey('connectivity_signal_meter_card'),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.network_wifi_rounded, color: theme.primary, size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Wi-Fi & Bluetooth Signal Meter',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                    Text(
                      'Live RSSI (dBm), band, link speed & BLE scan',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        color: theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _refresh,
                icon: Icon(Icons.refresh_rounded, size: 18, color: theme.primary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Wi-Fi block
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.wifi_rounded, size: 16, color: wifiColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        wifi.connected
                            ? (wifi.ssid.isNotEmpty ? wifi.ssid : 'Connected Wi-Fi')
                            : (wifi.enabled ? 'Wi-Fi Enabled (Not Connected)' : 'Wi-Fi Off / Unavailable'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                    Text(
                      wifi.connected ? '${wifi.rssiDbm} dBm' : '-- dBm',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: wifiColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: quality,
                    minHeight: 7,
                    backgroundColor: theme.border.withValues(alpha: 0.4),
                    color: wifiColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Band: ${wifi.band} • ${wifi.frequencyMhz} MHz • Link: ${wifi.linkSpeedMbps} Mbps • Quality: ${wifi.qualityPercent}%',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Bluetooth block
          Row(
            children: [
              Icon(Icons.bluetooth_rounded, size: 16, color: theme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bt.supported
                      ? (bt.enabled ? 'Bluetooth Active (${bt.pairedDevices.length} paired)' : 'Bluetooth Off')
                      : 'Bluetooth status unavailable here',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
              ),
              BouncyTap(
                onTap: _toggleBleScan,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _scanningBle
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                        : theme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _scanningBle ? const Color(0xFFF59E0B) : theme.primary,
                    ),
                  ),
                  child: Text(
                    _scanningBle ? 'Stop Scan' : 'Scan BLE',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: _scanningBle ? const Color(0xFFF59E0B) : theme.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (bt.bleDevices.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final d in bt.bleDevices.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        d.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          color: theme.text,
                        ),
                      ),
                    ),
                    Text(
                      '${d.rssiDbm} dBm',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
