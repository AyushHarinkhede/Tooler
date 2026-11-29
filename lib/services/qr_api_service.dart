import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QrContentType {
  link,
  upi,
  wifi,
  contact,
  event,
  email,
  phone,
  sms,
  geo,
  product,
  text,
}

extension QrContentTypeX on QrContentType {
  String get label {
    switch (this) {
      case QrContentType.link:
        return 'Website / URL';
      case QrContentType.upi:
        return 'UPI Payment';
      case QrContentType.wifi:
        return 'Wi-Fi Network';
      case QrContentType.contact:
        return 'Contact Card';
      case QrContentType.event:
        return 'Calendar Event';
      case QrContentType.email:
        return 'Email Address';
      case QrContentType.phone:
        return 'Phone Number';
      case QrContentType.sms:
        return 'SMS Message';
      case QrContentType.geo:
        return 'Map Location';
      case QrContentType.product:
        return 'Product Barcode';
      case QrContentType.text:
        return 'Text / Payload';
    }
  }

  String get shortTag {
    switch (this) {
      case QrContentType.link:
        return 'LINK';
      case QrContentType.upi:
        return 'UPI';
      case QrContentType.wifi:
        return 'WI-FI';
      case QrContentType.contact:
        return 'CONTACT';
      case QrContentType.event:
        return 'EVENT';
      case QrContentType.email:
        return 'EMAIL';
      case QrContentType.phone:
        return 'PHONE';
      case QrContentType.sms:
        return 'SMS';
      case QrContentType.geo:
        return 'MAP';
      case QrContentType.product:
        return 'PRODUCT';
      case QrContentType.text:
        return 'TEXT';
    }
  }
}

class QrParsedResult {
  final String rawValue;
  final String format;
  final QrContentType type;
  final String title;
  final String subtitle;
  final String? actionUrl;
  final Map<String, String> fields;
  final DateTime scannedAt;

  const QrParsedResult({
    required this.rawValue,
    required this.format,
    required this.type,
    required this.title,
    required this.subtitle,
    this.actionUrl,
    this.fields = const {},
    required this.scannedAt,
  });

  bool get canOpenInBrowser =>
      actionUrl != null &&
      (actionUrl!.startsWith('https://') || actionUrl!.startsWith('http://'));

  String get webSearchUrl =>
      'https://www.google.com/search?q=${Uri.encodeComponent(rawValue)}';

  Map<String, dynamic> toJson() => {
        'rawValue': rawValue,
        'format': format,
        'type': type.name,
        'title': title,
        'subtitle': subtitle,
        'actionUrl': actionUrl,
        'fields': fields,
        'scannedAt': scannedAt.toIso8601String(),
      };

  factory QrParsedResult.fromJson(Map<String, dynamic> json) {
    final typeStr = (json['type'] ?? 'text').toString();
    final type = QrContentType.values.firstWhere(
      (e) => e.name == typeStr,
      orElse: () => QrContentType.text,
    );
    final rawFields = json['fields'];
    final mapFields = <String, String>{};
    if (rawFields is Map) {
      rawFields.forEach((k, v) {
        mapFields[k.toString()] = v?.toString() ?? '';
      });
    }
    return QrParsedResult(
      rawValue: json['rawValue']?.toString() ?? '',
      format: json['format']?.toString() ?? 'QR_CODE',
      type: type,
      title: json['title']?.toString() ?? 'QR Code',
      subtitle: json['subtitle']?.toString() ?? '',
      actionUrl: json['actionUrl']?.toString(),
      fields: mapFields,
      scannedAt: DateTime.tryParse(json['scannedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class QrApiEnrichment {
  final bool onlineChecked;
  final bool reachable;
  final bool isHttps;
  final bool redirected;
  final String resolvedUrl;
  final String? pageTitle;
  final String? host;
  final String? faviconUrl;
  final String? productName;
  final String? productBrand;
  final String? statusSummary;
  final int? httpStatus;
  final bool webhookDelivered;
  final String sourceApi;

  const QrApiEnrichment({
    required this.onlineChecked,
    this.reachable = false,
    this.isHttps = false,
    this.redirected = false,
    this.resolvedUrl = '',
    this.pageTitle,
    this.host,
    this.faviconUrl,
    this.productName,
    this.productBrand,
    this.statusSummary,
    this.httpStatus,
    this.webhookDelivered = false,
    this.sourceApi = '',
  });
}

class QrApiConfig {
  final bool autoPushToBrowser;
  final bool openInsideToolerBrowser;
  final bool onlineEnrichEnabled;
  final bool resolveRedirectsEnabled;
  final bool cloudDecodeFallbackEnabled;
  final bool continuousScanMode;
  final String searchEngineUrl;
  final String customWebhookUrl;

  const QrApiConfig({
    this.autoPushToBrowser = true,
    this.openInsideToolerBrowser = true,
    this.onlineEnrichEnabled = true,
    this.resolveRedirectsEnabled = true,
    this.cloudDecodeFallbackEnabled = true,
    this.continuousScanMode = false,
    this.searchEngineUrl = 'https://www.google.com/search?q=',
    this.customWebhookUrl = '',
  });

  QrApiConfig copyWith({
    bool? autoPushToBrowser,
    bool? openInsideToolerBrowser,
    bool? onlineEnrichEnabled,
    bool? resolveRedirectsEnabled,
    bool? cloudDecodeFallbackEnabled,
    bool? continuousScanMode,
    String? searchEngineUrl,
    String? customWebhookUrl,
  }) {
    return QrApiConfig(
      autoPushToBrowser: autoPushToBrowser ?? this.autoPushToBrowser,
      openInsideToolerBrowser:
          openInsideToolerBrowser ?? this.openInsideToolerBrowser,
      onlineEnrichEnabled: onlineEnrichEnabled ?? this.onlineEnrichEnabled,
      resolveRedirectsEnabled:
          resolveRedirectsEnabled ?? this.resolveRedirectsEnabled,
      cloudDecodeFallbackEnabled:
          cloudDecodeFallbackEnabled ?? this.cloudDecodeFallbackEnabled,
      continuousScanMode: continuousScanMode ?? this.continuousScanMode,
      searchEngineUrl: searchEngineUrl ?? this.searchEngineUrl,
      customWebhookUrl: customWebhookUrl ?? this.customWebhookUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoPushToBrowser': autoPushToBrowser,
        'openInsideToolerBrowser': openInsideToolerBrowser,
        'onlineEnrichEnabled': onlineEnrichEnabled,
        'resolveRedirectsEnabled': resolveRedirectsEnabled,
        'cloudDecodeFallbackEnabled': cloudDecodeFallbackEnabled,
        'continuousScanMode': continuousScanMode,
        'searchEngineUrl': searchEngineUrl,
        'customWebhookUrl': customWebhookUrl,
      };

  factory QrApiConfig.fromJson(Map<String, dynamic> json) {
    return QrApiConfig(
      autoPushToBrowser: json['autoPushToBrowser'] != false,
      openInsideToolerBrowser: json['openInsideToolerBrowser'] != false,
      onlineEnrichEnabled: json['onlineEnrichEnabled'] != false,
      resolveRedirectsEnabled: json['resolveRedirectsEnabled'] != false,
      cloudDecodeFallbackEnabled: json['cloudDecodeFallbackEnabled'] != false,
      continuousScanMode: json['continuousScanMode'] == true,
      searchEngineUrl:
          (json['searchEngineUrl']?.toString().isNotEmpty ?? false)
              ? json['searchEngineUrl'].toString()
              : 'https://www.google.com/search?q=',
      customWebhookUrl: json['customWebhookUrl']?.toString() ?? '',
    );
  }
}

class QrPayloadParser {
  static final RegExp _domainRegex = RegExp(
    r'^(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(?:[/?#:].*)?$',
  );
  static final RegExp _barcodeDigitsRegex = RegExp(r'^\d{8}$|^\d{12,14}$');
  static final RegExp _phoneRegex = RegExp(r'^\+?[\d\s\-().]{7,18}$');

  static QrParsedResult parse(
    String rawInput, {
    String format = 'QR_CODE',
    DateTime? timestamp,
  }) {
    final raw = rawInput.trim();
    final lower = raw.toLowerCase();
    final now = timestamp ?? DateTime.now();

    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final uri = Uri.tryParse(raw);
      final host = uri?.host.isNotEmpty == true ? uri!.host : raw;
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.link,
        title: host,
        subtitle: raw,
        actionUrl: raw,
        fields: {'url': raw, 'host': host},
        scannedAt: now,
      );
    }

    if (lower.startsWith('upi://pay')) {
      final uri = Uri.tryParse(raw);
      final qp = uri?.queryParameters ?? const {};
      final pa = qp['pa'] ?? '';
      final pn = qp['pn'] ?? '';
      final am = qp['am'] ?? '';
      final tn = qp['tn'] ?? '';
      final amountPart = am.isNotEmpty ? '₹$am · ' : '';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.upi,
        title: pn.isNotEmpty ? pn : (pa.isNotEmpty ? pa : 'UPI Payment'),
        subtitle: '$amountPart${pa.isNotEmpty ? pa : raw}',
        actionUrl: raw,
        fields: {
          if (pa.isNotEmpty) 'UPI ID': pa,
          if (pn.isNotEmpty) 'Payee': pn,
          if (am.isNotEmpty) 'Amount': '₹$am',
          if (tn.isNotEmpty) 'Note': tn,
        },
        scannedAt: now,
      );
    }

    if (raw.toUpperCase().startsWith('WIFI:')) {
      final ssid = _extractWifiTag(raw, 'S');
      final sec = _extractWifiTag(raw, 'T');
      final pass = _extractWifiTag(raw, 'P');
      final hid = _extractWifiTag(raw, 'H');
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.wifi,
        title: ssid.isNotEmpty ? ssid : 'Wi-Fi Network',
        subtitle:
            'Security: ${sec.isEmpty ? "Open" : sec}${pass.isNotEmpty ? " · Password saved" : ""}',
        fields: {
          'SSID': ssid,
          'Security': sec.isEmpty ? 'Open' : sec,
          if (pass.isNotEmpty) 'Password': pass,
          if (hid.isNotEmpty) 'Hidden': hid,
        },
        scannedAt: now,
      );
    }

    if (lower.startsWith('begin:vcard') || lower.startsWith('mecard:')) {
      final fields = _parseContactFields(raw);
      final name = fields['Name'] ?? 'Contact Card';
      final detail = fields['Phone'] ?? fields['Email'] ?? fields['Org'] ?? raw;
      final website = fields['Website'];
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.contact,
        title: name,
        subtitle: detail,
        actionUrl: (website != null && website.isNotEmpty) ? website : null,
        fields: fields,
        scannedAt: now,
      );
    }

    if (lower.startsWith('begin:vevent') || lower.contains('begin:vevent')) {
      final summary = _extractVCardLine(raw, 'SUMMARY');
      final location = _extractVCardLine(raw, 'LOCATION');
      final dtStart = _extractVCardLine(raw, 'DTSTART');
      final dtEnd = _extractVCardLine(raw, 'DTEND');
      final desc = _extractVCardLine(raw, 'DESCRIPTION');
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.event,
        title: summary.isNotEmpty ? summary : 'Calendar Event',
        subtitle: [location, dtStart]
            .where((e) => e.isNotEmpty)
            .join(' · ')
            .ifEmpty(raw),
        fields: {
          if (summary.isNotEmpty) 'Title': summary,
          if (location.isNotEmpty) 'Location': location,
          if (dtStart.isNotEmpty) 'Start': dtStart,
          if (dtEnd.isNotEmpty) 'End': dtEnd,
          if (desc.isNotEmpty) 'Notes': desc,
        },
        scannedAt: now,
      );
    }

    if (lower.startsWith('mailto:')) {
      final email = raw.substring(7).split('?').first;
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.email,
        title: email.isNotEmpty ? email : 'Email',
        subtitle: raw,
        actionUrl: raw,
        fields: {'Email': email},
        scannedAt: now,
      );
    }

    if (lower.startsWith('tel:')) {
      final numStr = raw.substring(4);
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.phone,
        title: numStr,
        subtitle: 'Tap to call in Phone dialer',
        actionUrl: raw,
        fields: {'Phone': numStr},
        scannedAt: now,
      );
    }

    if (lower.startsWith('smsto:') || lower.startsWith('sms:')) {
      final parts = raw.split(':');
      final phone = parts.length > 1 ? parts[1] : raw;
      final body = parts.length > 2 ? parts.sublist(2).join(':') : '';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.sms,
        title: phone,
        subtitle: body.isNotEmpty ? body : 'SMS recipient',
        actionUrl: raw.startsWith('smsto:') ? 'sms:$phone' : raw,
        fields: {
          'Phone': phone,
          if (body.isNotEmpty) 'Message': body,
        },
        scannedAt: now,
      );
    }

    if (lower.startsWith('geo:')) {
      final coords = raw.substring(4).split('?').first;
      final mapsUrl = 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(coords)}';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.geo,
        title: 'Location ($coords)',
        subtitle: mapsUrl,
        actionUrl: mapsUrl,
        fields: {'Coordinates': coords},
        scannedAt: now,
      );
    }

    if (_domainRegex.hasMatch(raw) && !raw.contains(' ')) {
      final normalized = 'https://$raw';
      final uri = Uri.tryParse(normalized);
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.link,
        title: uri?.host ?? raw,
        subtitle: normalized,
        actionUrl: normalized,
        fields: {'url': normalized, 'host': uri?.host ?? raw},
        scannedAt: now,
      );
    }

    if (format != 'QR_CODE' && _barcodeDigitsRegex.hasMatch(raw)) {
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.product,
        title: 'Barcode $raw',
        subtitle: 'Format: $format · Ready for online lookup',
        actionUrl: 'https://www.google.com/search?q=${Uri.encodeComponent(raw)}',
        fields: {'Barcode': raw, 'Format': format},
        scannedAt: now,
      );
    }

    // Any arbitrary custom URI scheme (e.g. whatsapp://, instagram://, bitcoin:, etc.)
    final customScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+\-.]{1,15}://.+');
    if (customScheme.hasMatch(raw)) {
      final scheme = raw.split('://').first.toUpperCase();
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.link,
        title: '$scheme Deep Link',
        subtitle: raw,
        actionUrl: raw,
        fields: {'URI': raw, 'Scheme': scheme},
        scannedAt: now,
      );
    }

    if (_phoneRegex.hasMatch(raw) && raw.replaceAll(RegExp(r'\D'), '').length >= 7) {
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.phone,
        title: raw,
        subtitle: 'Tap to dial number',
        actionUrl: 'tel:${raw.replaceAll(RegExp(r'\s+'), '')}',
        fields: {'Phone': raw},
        scannedAt: now,
      );
    }

    return QrParsedResult(
      rawValue: raw,
      format: format,
      type: QrContentType.text,
      title: raw.length > 42 ? '${raw.substring(0, 42)}...' : raw,
      subtitle: raw,
      actionUrl: 'https://www.google.com/search?q=${Uri.encodeComponent(raw)}',
      fields: {'Content': raw, 'Format': format},
      scannedAt: now,
    );
  }

  static String _extractWifiTag(String raw, String key) {
    final m = RegExp('(?:^|;)$key:((?:\\\\.|[^;])*)', caseSensitive: false)
        .firstMatch(raw);
    if (m == null) return '';
    return (m.group(1) ?? '')
        .replaceAll(r'\;', ';')
        .replaceAll(r'\,', ',')
        .replaceAll(r'\:', ':')
        .replaceAll(r'\\', r'\');
  }

  static String _extractVCardLine(String raw, String field) {
    final lines = raw.split(RegExp(r'\r?\n'));
    final prefix = '${field.toUpperCase()}:';
    final prefixWithParams = '${field.toUpperCase()};';
    for (final line in lines) {
      final upper = line.toUpperCase();
      if (upper.startsWith(prefix)) {
        return line.substring(prefix.length).trim();
      }
      if (upper.startsWith(prefixWithParams)) {
        final colonIdx = line.indexOf(':');
        if (colonIdx >= 0 && colonIdx + 1 < line.length) {
          return line.substring(colonIdx + 1).trim();
        }
      }
    }
    return '';
  }

  static Map<String, String> _parseContactFields(String raw) {
    if (raw.toLowerCase().startsWith('mecard:')) {
      final n = _extractWifiTag(raw.substring(7), 'N').replaceAll(',', ' ').trim();
      final tel = _extractWifiTag(raw.substring(7), 'TEL');
      final email = _extractWifiTag(raw.substring(7), 'EMAIL');
      final url = _extractWifiTag(raw.substring(7), 'URL');
      return {
        if (n.isNotEmpty) 'Name': n,
        if (tel.isNotEmpty) 'Phone': tel,
        if (email.isNotEmpty) 'Email': email,
        if (url.isNotEmpty) 'Website': url,
      };
    }
    final fn = _extractVCardLine(raw, 'FN');
    final n = _extractVCardLine(raw, 'N').replaceAll(';', ' ').trim();
    final tel = _extractVCardLine(raw, 'TEL');
    final email = _extractVCardLine(raw, 'EMAIL');
    final org = _extractVCardLine(raw, 'ORG');
    final url = _extractVCardLine(raw, 'URL');
    return {
      if ((fn.isNotEmpty ? fn : n).isNotEmpty) 'Name': fn.isNotEmpty ? fn : n,
      if (tel.isNotEmpty) 'Phone': tel,
      if (email.isNotEmpty) 'Email': email,
      if (org.isNotEmpty) 'Org': org,
      if (url.isNotEmpty) 'Website': url,
    };
  }
}

class QrPayloadBuilder {
  static String buildLink(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        trimmed.contains('://')) {
      return trimmed;
    }
    return 'https://$trimmed';
  }

  static String buildText(String input) => input.trim();

  static String buildWifi({
    required String ssid,
    String security = 'WPA',
    String password = '',
    bool hidden = false,
  }) {
    final cleanSsid = ssid.trim();
    if (cleanSsid.isEmpty) return '';
    String esc(String v) => v
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll(':', r'\:');
    final enc = security == 'None' ? 'nopass' : security;
    final passPart = enc == 'nopass' ? '' : ';P:${esc(password)}';
    final hiddenPart = hidden ? ';H:true' : '';
    return 'WIFI:T:$enc;S:${esc(cleanSsid)}$passPart$hiddenPart;;';
  }

  static String buildContact({
    required String name,
    String phone = '',
    String email = '',
    String org = '',
    String website = '',
  }) {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanEmail = email.trim();
    final cleanOrg = org.trim();
    final cleanWeb = website.trim();
    if (cleanName.isEmpty && cleanPhone.isEmpty && cleanEmail.isEmpty) {
      return '';
    }
    final buf = StringBuffer()
      ..writeln('BEGIN:VCARD')
      ..writeln('VERSION:3.0');
    if (cleanName.isNotEmpty) {
      buf.writeln('FN:$cleanName');
      buf.writeln('N:$cleanName;;;;');
    }
    if (cleanPhone.isNotEmpty) buf.writeln('TEL;TYPE=CELL:$cleanPhone');
    if (cleanEmail.isNotEmpty) buf.writeln('EMAIL:$cleanEmail');
    if (cleanOrg.isNotEmpty) buf.writeln('ORG:$cleanOrg');
    if (cleanWeb.isNotEmpty) buf.writeln('URL:${buildLink(cleanWeb)}');
    buf.write('END:VCARD');
    return buf.toString();
  }

  static String buildUpi({
    required String upiId,
    String payeeName = '',
    String amount = '',
    String note = '',
  }) {
    final vpa = upiId.trim();
    if (vpa.isEmpty) return '';
    final params = <String, String>{
      'pa': vpa,
      if (payeeName.trim().isNotEmpty) 'pn': payeeName.trim(),
      if (amount.trim().isNotEmpty) 'am': amount.trim(),
      'cu': 'INR',
      if (note.trim().isNotEmpty) 'tn': note.trim(),
    };
    return Uri(scheme: 'upi', host: 'pay', queryParameters: params).toString();
  }

  static String buildEvent({
    required String title,
    String location = '',
    DateTime? start,
    DateTime? end,
    String description = '',
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return '';
    String fmtUtc(DateTime dt) {
      final u = dt.toUtc();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}00Z';
    }

    final startDt = start ?? DateTime.now().add(const Duration(hours: 1));
    final endDt = end ?? startDt.add(const Duration(hours: 1));
    final buf = StringBuffer()
      ..writeln('BEGIN:VEVENT')
      ..writeln('SUMMARY:$cleanTitle')
      ..writeln('DTSTART:${fmtUtc(startDt)}')
      ..writeln('DTEND:${fmtUtc(endDt)}');
    if (location.trim().isNotEmpty) {
      buf.writeln('LOCATION:${location.trim()}');
    }
    if (description.trim().isNotEmpty) {
      buf.writeln('DESCRIPTION:${description.trim()}');
    }
    buf.write('END:VEVENT');
    return buf.toString();
  }
}

class QrApiService {
  QrApiService._internal();
  static final QrApiService _instance = QrApiService._internal();
  factory QrApiService() => _instance;

  static const String _prefsConfigKey = 'tooler_qr_api_config_v1';
  static const String _prefsHistoryKey = 'tooler_qr_scan_history_v1';

  @visibleForTesting
  Future<({int statusCode, String finalUrl, String body})> Function(Uri uri)?
      httpGetOverride;

  Future<QrApiConfig> loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsConfigKey);
      if (raw != null && raw.isNotEmpty) {
        return QrApiConfig.fromJson(Map<String, dynamic>.from(jsonDecode(raw)));
      }
    } catch (_) {}
    return const QrApiConfig();
  }

  Future<void> saveConfig(QrApiConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsConfigKey, jsonEncode(config.toJson()));
    } catch (_) {}
  }

  Future<List<QrParsedResult>> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsHistoryKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        return list
            .whereType<Map>()
            .map((e) => QrParsedResult.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveHistory(List<QrParsedResult> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = items.take(60).map((e) => e.toJson()).toList();
      await prefs.setString(_prefsHistoryKey, jsonEncode(trimmed));
    } catch (_) {}
  }

  /// Resolves the immediate destination URL or search URL for any QR code.
  String resolveDirectPushUrl(QrParsedResult parsed, QrApiConfig config) {
    if (parsed.type == QrContentType.link ||
        parsed.type == QrContentType.geo ||
        parsed.type == QrContentType.upi ||
        parsed.type == QrContentType.phone ||
        parsed.type == QrContentType.email ||
        parsed.type == QrContentType.sms) {
      return parsed.actionUrl ?? parsed.rawValue;
    }
    final base = config.searchEngineUrl.trim().isNotEmpty
        ? config.searchEngineUrl.trim()
        : 'https://www.google.com/search?q=';
    return '$base${Uri.encodeComponent(parsed.rawValue)}';
  }

  /// Live internet API enrichment:
  /// 1. Resolves redirects & page title + favicon for URLs (with Microlink fallback)
  /// 2. Looks up product details via OpenFoodFacts API for EAN/UPC barcodes
  /// 3. Dispatches scanned payload to user's custom webhook API if configured
  Future<QrApiEnrichment> enrichScannedPayload(
    QrParsedResult parsed,
    QrApiConfig config,
  ) async {
    bool webhookOk = false;
    if (config.customWebhookUrl.trim().isNotEmpty) {
      webhookOk = await _notifyCustomWebhook(parsed, config.customWebhookUrl.trim());
    }

    if (!config.onlineEnrichEnabled) {
      return QrApiEnrichment(
        onlineChecked: false,
        resolvedUrl: parsed.actionUrl ?? parsed.rawValue,
        webhookDelivered: webhookOk,
      );
    }

    if (parsed.type == QrContentType.link && parsed.canOpenInBrowser) {
      return _enrichWebUrl(parsed.actionUrl!, config, webhookOk);
    }

    if (parsed.type == QrContentType.product) {
      return _enrichProductBarcode(parsed.rawValue, webhookOk);
    }

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: true,
      resolvedUrl: resolveDirectPushUrl(parsed, config),
      webhookDelivered: webhookOk,
      statusSummary: webhookOk
          ? 'Synced with custom API'
          : 'Parsed locally · Ready for action',
      sourceApi: webhookOk ? 'Custom Webhook API' : 'Tooler Parser',
    );
  }

  Future<QrApiEnrichment> _enrichWebUrl(
    String rawUrl,
    QrApiConfig config,
    bool webhookOk,
  ) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) {
      return QrApiEnrichment(
        onlineChecked: false,
        resolvedUrl: rawUrl,
        webhookDelivered: webhookOk,
      );
    }

    String resolvedUrl = rawUrl;
    int statusCode = 0;
    String title = '';
    bool reachable = false;

    if (config.resolveRedirectsEnabled) {
      try {
        final res = await _httpGetWithRedirects(uri);
        statusCode = res.statusCode;
        resolvedUrl = res.finalUrl;
        reachable = statusCode >= 200 && statusCode < 400;
        title = _extractHtmlTitle(res.body);
      } catch (_) {}
    }

    if (title.isEmpty) {
      try {
        final metaUri = Uri.parse(
          'https://api.microlink.io/?url=${Uri.encodeComponent(resolvedUrl)}',
        );
        final res = await _httpGetWithRedirects(metaUri);
        if (res.statusCode == 200 && res.body.isNotEmpty) {
          final json = jsonDecode(res.body);
          if (json is Map && json['data'] is Map) {
            final data = json['data'] as Map;
            final t = data['title']?.toString().trim() ?? '';
            final canonicalUrl = data['url']?.toString().trim() ?? '';
            if (t.isNotEmpty) title = t;
            if (canonicalUrl.startsWith('http')) resolvedUrl = canonicalUrl;
            reachable = true;
          }
        }
      } catch (_) {}
    }

    final finalUri = Uri.tryParse(resolvedUrl) ?? uri;
    final host = finalUri.host;
    final isHttps = finalUri.scheme.toLowerCase() == 'https';
    final redirected = resolvedUrl != rawUrl;
    final faviconUrl = host.isNotEmpty
        ? 'https://www.google.com/s2/favicons?domain=${Uri.encodeComponent(host)}&sz=64'
        : null;

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: reachable,
      isHttps: isHttps,
      redirected: redirected,
      resolvedUrl: resolvedUrl,
      pageTitle: title.isNotEmpty ? title : null,
      host: host.isNotEmpty ? host : null,
      faviconUrl: faviconUrl,
      httpStatus: statusCode > 0 ? statusCode : null,
      webhookDelivered: webhookOk,
      statusSummary: reachable
          ? '${isHttps ? "HTTPS Verified" : "HTTP Site"}${redirected ? " · Redirect Resolved" : ""}'
          : 'Live link ready to open in browser',
      sourceApi: title.isNotEmpty ? 'HTTP Live + Microlink API' : 'Live URL Resolver',
    );
  }

  Future<QrApiEnrichment> _enrichProductBarcode(
    String barcode,
    bool webhookOk,
  ) async {
    try {
      final apiUri = Uri.parse(
        'https://world.openfoodfacts.org/api/v2/product/${Uri.encodeComponent(barcode)}.json',
      );
      final res = await _httpGetWithRedirects(apiUri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final json = jsonDecode(res.body);
        if (json is Map && json['status'] == 1 && json['product'] is Map) {
          final prod = json['product'] as Map;
          final name = prod['product_name']?.toString().trim() ?? '';
          final brand = prod['brands']?.toString().trim() ?? '';
          if (name.isNotEmpty || brand.isNotEmpty) {
            return QrApiEnrichment(
              onlineChecked: true,
              reachable: true,
              resolvedUrl:
                  'https://www.google.com/search?q=${Uri.encodeComponent("$brand $name $barcode".trim())}',
              productName: name.isNotEmpty ? name : null,
              productBrand: brand.isNotEmpty ? brand : null,
              statusSummary: 'Product verified via OpenFoodFacts API',
              webhookDelivered: webhookOk,
              sourceApi: 'OpenFoodFacts v2 API',
            );
          }
        }
      }
    } catch (_) {}

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: false,
      resolvedUrl: 'https://www.google.com/search?q=${Uri.encodeComponent(barcode)}',
      statusSummary: 'Ready for Web Search',
      webhookDelivered: webhookOk,
      sourceApi: 'Web Search Fallback',
    );
  }

  Future<bool> _notifyCustomWebhook(QrParsedResult parsed, String endpoint) async {
    try {
      final resolvedEndpoint = endpoint.contains('{qr}')
          ? endpoint.replaceAll('{qr}', Uri.encodeComponent(parsed.rawValue))
          : endpoint;
      final uri = Uri.tryParse(resolvedEndpoint);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        return false;
      }
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      try {
        final req = endpoint.contains('{qr}')
            ? await client.getUrl(uri)
            : await client.postUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, 'ToolerQR/1.0');
        if (!endpoint.contains('{qr}')) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(parsed.toJson()));
        }
        final resp = await req.close().timeout(const Duration(seconds: 4));
        await resp.drain<void>();
        return resp.statusCode >= 200 && resp.statusCode < 400;
      } finally {
        client.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Cloud fallback decoder using QRServer public read API when a blurred gallery image fails locally.
  Future<QrParsedResult?> decodeImageViaQrServerApi(File imageFile) async {
    try {
      if (!await imageFile.exists()) return null;
      final bytes = await imageFile.readAsBytes();
      if (bytes.isEmpty) return null;

      final boundary = '----ToolerQrBoundary${DateTime.now().millisecondsSinceEpoch}';
      final header = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="qr.png"\r\n'
        'Content-Type: image/png\r\n\r\n',
      );
      final footer = utf8.encode('\r\n--$boundary--\r\n');

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client
            .postUrl(Uri.parse('https://api.qrserver.com/v1/read-qr-code/'));
        req.headers.set(
          HttpHeaders.contentTypeHeader,
          'multipart/form-data; boundary=$boundary',
        );
        req.add(header);
        req.add(bytes);
        req.add(footer);
        final resp = await req.close().timeout(const Duration(seconds: 10));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode == 200 && body.isNotEmpty) {
          final parsed = jsonDecode(body);
          if (parsed is List && parsed.isNotEmpty && parsed.first is Map) {
            final symbols = (parsed.first as Map)['symbol'];
            if (symbols is List && symbols.isNotEmpty && symbols.first is Map) {
              final data = (symbols.first as Map)['data']?.toString().trim() ?? '';
              if (data.isNotEmpty) {
                return QrPayloadParser.parse(data, format: 'CLOUD_QR_API');
              }
            }
          }
        }
      } finally {
        client.close();
      }
    } catch (_) {}
    return null;
  }

  /// Builds a shareable QRServer cloud image URL for the generated payload.
  String buildCloudQrImageApiUrl(
    String payload, {
    int size = 512,
    String hexColor = '000000',
    String hexBgColor = 'FFFFFF',
  }) {
    final c = hexColor.replaceAll('#', '');
    final bg = hexBgColor.replaceAll('#', '');
    return 'https://api.qrserver.com/v1/create-qr-code/'
        '?size=${size}x$size&color=$c&bgcolor=$bg&data=${Uri.encodeComponent(payload)}';
  }

  Future<({int statusCode, String finalUrl, String body})> _httpGetWithRedirects(
    Uri uri,
  ) async {
    if (httpGetOverride != null) {
      return httpGetOverride!(uri);
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      var current = uri;
      for (int hop = 0; hop < 5; hop++) {
        final req = await client.getUrl(current);
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'Mozilla/5.0 (Linux; Android 14; Tooler) AppleWebKit/537.36',
        );
        final resp = await req.close().timeout(const Duration(seconds: 5));
        if (resp.isRedirect ||
            resp.statusCode == 301 ||
            resp.statusCode == 302 ||
            resp.statusCode == 303 ||
            resp.statusCode == 307 ||
            resp.statusCode == 308) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>();
          if (loc != null && loc.isNotEmpty) {
            current = current.resolve(loc);
            continue;
          }
        }
        final chunks = <int>[];
        await for (final c in resp) {
          chunks.addAll(c);
          if (chunks.length >= 65536) break;
        }
        final body = utf8.decode(chunks, allowMalformed: true);
        return (
          statusCode: resp.statusCode,
          finalUrl: current.toString(),
          body: body,
        );
      }
      return (statusCode: 200, finalUrl: current.toString(), body: '');
    } finally {
      client.close();
    }
  }

  String _extractHtmlTitle(String html) {
    if (html.isEmpty) return '';
    final m = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (m == null) return '';
    return (m.group(1) ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
