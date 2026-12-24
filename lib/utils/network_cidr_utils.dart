class Ipv4SubnetResult {
  final String inputCidr;
  final int prefixLength;
  final String networkAddress;
  final String broadcastAddress;
  final String subnetMask;
  final String wildcardMask;
  final String firstUsable;
  final String lastUsable;
  final int totalAddresses;
  final int usableHosts;
  final String ipClass;
  final bool isPrivate;
  final String binaryMask;

  const Ipv4SubnetResult({
    required this.inputCidr,
    required this.prefixLength,
    required this.networkAddress,
    required this.broadcastAddress,
    required this.subnetMask,
    required this.wildcardMask,
    required this.firstUsable,
    required this.lastUsable,
    required this.totalAddresses,
    required this.usableHosts,
    required this.ipClass,
    required this.isPrivate,
    required this.binaryMask,
  });
}

class Ipv6SubnetResult {
  final String inputCidr;
  final int prefixLength;
  final String expandedAddress;
  final String compressedAddress;
  final String networkStart;
  final String networkEnd;
  final String addressCountText;
  final String scope;

  const Ipv6SubnetResult({
    required this.inputCidr,
    required this.prefixLength,
    required this.expandedAddress,
    required this.compressedAddress,
    required this.networkStart,
    required this.networkEnd,
    required this.addressCountText,
    required this.scope,
  });
}

/// Pure-Dart IPv4 & IPv6 CIDR / Subnet calculator.
abstract final class NetworkCidrUtils {
  static Ipv4SubnetResult? calculateIpv4(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    final parts = trimmed.split('/');
    if (parts.length != 2) return null;
    final prefix = int.tryParse(parts[1].trim());
    if (prefix == null || prefix < 0 || prefix > 32) return null;

    final octets = parts[0].trim().split('.');
    if (octets.length != 4) return null;
    final parsed = <int>[];
    for (final o in octets) {
      final v = int.tryParse(o);
      if (v == null || v < 0 || v > 255) return null;
      parsed.add(v);
    }

    final ipInt = (parsed[0] << 24) |
        (parsed[1] << 16) |
        (parsed[2] << 8) |
        parsed[3];
    final maskInt = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    final wildcardInt = (~maskInt) & 0xFFFFFFFF;
    final networkInt = ipInt & maskInt;
    final broadcastInt = networkInt | wildcardInt;

    final total = 1 << (32 - prefix);
    final usable = prefix == 32
        ? 1
        : prefix == 31
            ? 2
            : (total - 2).clamp(0, total);
    final firstInt = prefix >= 31 ? networkInt : networkInt + 1;
    final lastInt = prefix >= 31 ? broadcastInt : broadcastInt - 1;

    final firstOctet = (networkInt >> 24) & 0xFF;
    final secondOctet = (networkInt >> 16) & 0xFF;
    final ipClass = firstOctet <= 127
        ? 'A'
        : firstOctet <= 191
            ? 'B'
            : firstOctet <= 223
                ? 'C'
                : firstOctet <= 239
                    ? 'D (Multicast)'
                    : 'E (Experimental)';
    final isPrivate = firstOctet == 10 ||
        (firstOctet == 172 && secondOctet >= 16 && secondOctet <= 31) ||
        (firstOctet == 192 && secondOctet == 168);

    return Ipv4SubnetResult(
      inputCidr: '${_fmtIpv4(ipInt)}/$prefix',
      prefixLength: prefix,
      networkAddress: _fmtIpv4(networkInt),
      broadcastAddress: _fmtIpv4(broadcastInt),
      subnetMask: _fmtIpv4(maskInt),
      wildcardMask: _fmtIpv4(wildcardInt),
      firstUsable: _fmtIpv4(firstInt),
      lastUsable: _fmtIpv4(lastInt),
      totalAddresses: total,
      usableHosts: usable,
      ipClass: ipClass,
      isPrivate: isPrivate,
      binaryMask: [
        ((maskInt >> 24) & 0xFF).toRadixString(2).padLeft(8, '0'),
        ((maskInt >> 16) & 0xFF).toRadixString(2).padLeft(8, '0'),
        ((maskInt >> 8) & 0xFF).toRadixString(2).padLeft(8, '0'),
        (maskInt & 0xFF).toRadixString(2).padLeft(8, '0'),
      ].join('.'),
    );
  }

  static Ipv6SubnetResult? calculateIpv6(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    final parts = trimmed.split('/');
    if (parts.length != 2) return null;
    final prefix = int.tryParse(parts[1].trim());
    if (prefix == null || prefix < 0 || prefix > 128) return null;

    final groups = _parseIpv6Groups(parts[0].trim());
    if (groups == null) return null;

    final addr = _groupsToBigInt(groups);
    final hostBits = 128 - prefix;
    final allOnes = (BigInt.one << 128) - BigInt.one;
    final mask = hostBits == 128
        ? BigInt.zero
        : (allOnes << hostBits) & allOnes;
    final network = addr & mask;
    final end = network | ((BigInt.one << hostBits) - BigInt.one);

    final netGroups = _bigIntToGroups(network);
    final endGroups = _bigIntToGroups(end);

    final scope = _classifyIpv6Scope(netGroups);
    final countText = hostBits == 0
        ? '1'
        : hostBits <= 20
            ? (BigInt.one << hostBits).toString()
            : '2^$hostBits (${_approxBigCount(hostBits)})';

    return Ipv6SubnetResult(
      inputCidr: '${_compressIpv6(groups)}/$prefix',
      prefixLength: prefix,
      expandedAddress: _expandIpv6(groups),
      compressedAddress: _compressIpv6(groups),
      networkStart: _expandIpv6(netGroups),
      networkEnd: _expandIpv6(endGroups),
      addressCountText: countText,
      scope: scope,
    );
  }

  static String _fmtIpv4(int v) =>
      '${(v >> 24) & 0xFF}.${(v >> 16) & 0xFF}.${(v >> 8) & 0xFF}.${v & 0xFF}';

  static List<int>? _parseIpv6Groups(String raw) {
    if (raw.contains(':::')) return null;
    final halves = raw.split('::');
    if (halves.length > 2) return null;

    List<int>? parsePart(String p) {
      if (p.isEmpty) return <int>[];
      final tokens = p.split(':');
      final out = <int>[];
      for (final t in tokens) {
        if (t.isEmpty || t.length > 4) return null;
        final val = int.tryParse(t, radix: 16);
        if (val == null || val < 0 || val > 0xFFFF) return null;
        out.add(val);
      }
      return out;
    }

    if (halves.length == 1) {
      final groups = parsePart(halves[0]);
      if (groups == null || groups.length != 8) return null;
      return groups;
    }

    final left = parsePart(halves[0]);
    final right = parsePart(halves[1]);
    if (left == null || right == null) return null;
    final missing = 8 - left.length - right.length;
    if (missing < 1) return null;
    return [...left, ...List<int>.filled(missing, 0), ...right];
  }

  static BigInt _groupsToBigInt(List<int> groups) {
    var acc = BigInt.zero;
    for (final g in groups) {
      acc = (acc << 16) | BigInt.from(g);
    }
    return acc;
  }

  static List<int> _bigIntToGroups(BigInt val) {
    final groups = List<int>.filled(8, 0);
    var cur = val;
    for (int i = 7; i >= 0; i--) {
      groups[i] = (cur & BigInt.from(0xFFFF)).toInt();
      cur = cur >> 16;
    }
    return groups;
  }

  static String _expandIpv6(List<int> groups) =>
      groups.map((g) => g.toRadixString(16).padLeft(4, '0')).join(':');

  static String _compressIpv6(List<int> groups) {
    int bestStart = -1;
    int bestLen = 0;
    int curStart = -1;
    int curLen = 0;
    for (int i = 0; i < groups.length; i++) {
      if (groups[i] == 0) {
        if (curStart == -1) curStart = i;
        curLen++;
        if (curLen > bestLen) {
          bestStart = curStart;
          bestLen = curLen;
        }
      } else {
        curStart = -1;
        curLen = 0;
      }
    }
    if (bestLen < 2) {
      return groups.map((g) => g.toRadixString(16)).join(':');
    }
    final left = groups.sublist(0, bestStart).map((g) => g.toRadixString(16)).join(':');
    final right = groups
        .sublist(bestStart + bestLen)
        .map((g) => g.toRadixString(16))
        .join(':');
    return '$left::$right';
  }

  static String _classifyIpv6Scope(List<int> g) {
    if (g.every((x) => x == 0)) return 'Unspecified (::/128)';
    if (g.sublist(0, 7).every((x) => x == 0) && g[7] == 1) return 'Loopback (::1)';
    if ((g[0] & 0xFFC0) == 0xFE80) return 'Link-Local (fe80::/10)';
    if ((g[0] & 0xFE00) == 0xFC00) return 'Unique Local (fc00::/7)';
    if ((g[0] & 0xFF00) == 0xFF00) return 'Multicast (ff00::/8)';
    if ((g[0] & 0xE000) == 0x2000) return 'Global Unicast (2000::/3)';
    return 'Reserved / Special';
  }

  static String _approxBigCount(int hostBits) {
    if (hostBits >= 64) {
      final subnets64 = BigInt.one << (hostBits - 64);
      if (hostBits == 64) return '1 × /64';
      return '$subnets64 × /64';
    }
    return (BigInt.one << hostBits).toString();
  }
}
