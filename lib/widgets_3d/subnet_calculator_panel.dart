import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../utils/network_cidr_utils.dart';
import 'bouncy_tap.dart';

/// Subnet / CIDR & IPv4/IPv6 Calculator panel embedded inside Speed Test.
class SubnetCalculatorCard extends StatefulWidget {
  final StationeryTheme theme;

  const SubnetCalculatorCard({super.key, required this.theme});

  @override
  State<SubnetCalculatorCard> createState() => _SubnetCalculatorCardState();
}

class _SubnetCalculatorCardState extends State<SubnetCalculatorCard> {
  final TextEditingController _inputCtrl =
      TextEditingController(text: '192.168.1.0/24');
  bool _isIpv6 = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  void _switchMode(bool ipv6) {
    SoundService().playTap();
    setState(() {
      _isIpv6 = ipv6;
      _inputCtrl.text = ipv6 ? '2001:db8:abcd::/64' : '192.168.1.0/24';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final v4 = !_isIpv6 ? NetworkCidrUtils.calculateIpv4(_inputCtrl.text) : null;
    final v6 = _isIpv6 ? NetworkCidrUtils.calculateIpv6(_inputCtrl.text) : null;

    return Container(
      key: const ValueKey('subnet_cidr_card'),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.lan_rounded, color: theme.primary, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Subnet / CIDR Calculator',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ),
              _pill(theme, 'IPv4', !_isIpv6, () => _switchMode(false)),
              const SizedBox(width: 6),
              _pill(theme, 'IPv6', _isIpv6, () => _switchMode(true)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: theme.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.border),
            ),
            child: TextField(
              controller: _inputCtrl,
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: _isIpv6 ? '2001:db8::/64' : '192.168.1.0/24',
                suffixIcon: IconButton(
                  icon: Icon(Icons.copy_rounded, size: 17, color: theme.primary),
                  onPressed: () {
                    final summary = v4 != null
                        ? '${v4.inputCidr}\nNet: ${v4.networkAddress}\nMask: ${v4.subnetMask}\nRange: ${v4.firstUsable} - ${v4.lastUsable}\nBroadcast: ${v4.broadcastAddress}\nUsable: ${v4.usableHosts}'
                        : v6 != null
                            ? '${v6.inputCidr}\nExpanded: ${v6.expandedAddress}\nStart: ${v6.networkStart}\nEnd: ${v6.networkEnd}\nAddresses: ${v6.addressCountText}'
                            : '';
                    if (summary.isNotEmpty) {
                      Clipboard.setData(ClipboardData(text: summary));
                      SoundService().playTap();
                    }
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (!_isIpv6 && v4 != null) ...[
            _kv(theme, 'Network', v4.networkAddress),
            _kv(theme, 'Broadcast', v4.broadcastAddress),
            _kv(theme, 'Netmask', v4.subnetMask),
            _kv(theme, 'Wildcard', v4.wildcardMask),
            _kv(theme, 'Usable Range', '${v4.firstUsable} – ${v4.lastUsable}'),
            _kv(theme, 'Usable / Total', '${v4.usableHosts} / ${v4.totalAddresses}'),
            _kv(theme, 'Class / Scope', 'Class ${v4.ipClass} • ${v4.isPrivate ? 'Private (RFC1918)' : 'Public'}'),
            _kv(theme, 'Binary Mask', v4.binaryMask),
          ] else if (_isIpv6 && v6 != null) ...[
            _kv(theme, 'Compressed', v6.compressedAddress),
            _kv(theme, 'Expanded', v6.expandedAddress),
            _kv(theme, 'Range Start', v6.networkStart),
            _kv(theme, 'Range End', v6.networkEnd),
            _kv(theme, 'Addresses', v6.addressCountText),
            _kv(theme, 'Scope', v6.scope),
          ] else
            Text(
              _isIpv6
                  ? 'Enter a valid IPv6 prefix (e.g. 2001:db8::/64).'
                  : 'Enter a valid IPv4 CIDR (e.g. 10.0.0.0/16).',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: const Color(0xFFF43F5E),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(StationeryTheme theme, String label, bool active, VoidCallback onTap) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? theme.primary : theme.lavenderCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? theme.primary : theme.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.jetBrainsMono(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: active ? ToolerTokens.onColor(theme.primary) : theme.text,
          ),
        ),
      ),
    );
  }

  Widget _kv(StationeryTheme theme, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              k,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              v,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
