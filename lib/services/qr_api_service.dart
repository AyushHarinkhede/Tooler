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
  crypto,
  jsonData,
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
        return 'Product / ISBN Barcode';
      case QrContentType.crypto:
        return 'Crypto / Wallet';
      case QrContentType.jsonData:
        return 'Structured Data / Token';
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
      case QrContentType.crypto:
        return 'CRYPTO';
      case QrContentType.jsonData:
        return 'DATA';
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
  final String? description;
  final String? imageUrl;
  final String? dnsIp;
  final String? safetyBadge;
  final String? webhookResponse;
  final Map<String, String> extraData;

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
    this.description,
    this.imageUrl,
    this.dnsIp,
    this.safetyBadge,
    this.webhookResponse,
    this.extraData = const {},
  });
}

class QrApiConfig {
  final bool autoScanEnabled;
  final bool autoPushToBrowser;
  final bool openInsideToolerBrowser;
  final bool onlineEnrichEnabled;
  final bool resolveRedirectsEnabled;
  final bool dnsSafetyCheckEnabled;
  final bool productApisEnabled;
  final bool geoLookupApiEnabled;
  final bool cloudDecodeFallbackEnabled;
  final bool continuousScanMode;
  final String searchEngineUrl;
  final String customWebhookUrl;

  const QrApiConfig({
    this.autoScanEnabled = true,
    this.autoPushToBrowser = true,
    this.openInsideToolerBrowser = true,
    this.onlineEnrichEnabled = true,
    this.resolveRedirectsEnabled = true,
    this.dnsSafetyCheckEnabled = true,
    this.productApisEnabled = true,
    this.geoLookupApiEnabled = true,
    this.cloudDecodeFallbackEnabled = true,
    this.continuousScanMode = false,
    this.searchEngineUrl = 'https://www.google.com/search?q=',
    this.customWebhookUrl = '',
  });

  int get activeApiCount {
    int count = 0;
    if (onlineEnrichEnabled && resolveRedirectsEnabled) count++;
    if (onlineEnrichEnabled && dnsSafetyCheckEnabled) count++;
    if (onlineEnrichEnabled && productApisEnabled) count++;
    if (onlineEnrichEnabled && geoLookupApiEnabled) count++;
    if (cloudDecodeFallbackEnabled) count++;
    if (customWebhookUrl.trim().isNotEmpty) count++;
    return count;
  }

  QrApiConfig copyWith({
    bool? autoScanEnabled,
    bool? autoPushToBrowser,
    bool? openInsideToolerBrowser,
    bool? onlineEnrichEnabled,
    bool? resolveRedirectsEnabled,
    bool? dnsSafetyCheckEnabled,
    bool? productApisEnabled,
    bool? geoLookupApiEnabled,
    bool? cloudDecodeFallbackEnabled,
    bool? continuousScanMode,
    String? searchEngineUrl,
    String? customWebhookUrl,
  }) {
    return QrApiConfig(
      autoScanEnabled: autoScanEnabled ?? this.autoScanEnabled,
      autoPushToBrowser: autoPushToBrowser ?? this.autoPushToBrowser,
      openInsideToolerBrowser:
          openInsideToolerBrowser ?? this.openInsideToolerBrowser,
      onlineEnrichEnabled: onlineEnrichEnabled ?? this.onlineEnrichEnabled,
      resolveRedirectsEnabled:
          resolveRedirectsEnabled ?? this.resolveRedirectsEnabled,
      dnsSafetyCheckEnabled:
          dnsSafetyCheckEnabled ?? this.dnsSafetyCheckEnabled,
      productApisEnabled: productApisEnabled ?? this.productApisEnabled,
      geoLookupApiEnabled: geoLookupApiEnabled ?? this.geoLookupApiEnabled,
      cloudDecodeFallbackEnabled:
          cloudDecodeFallbackEnabled ?? this.cloudDecodeFallbackEnabled,
      continuousScanMode: continuousScanMode ?? this.continuousScanMode,
      searchEngineUrl: searchEngineUrl ?? this.searchEngineUrl,
      customWebhookUrl: customWebhookUrl ?? this.customWebhookUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoScanEnabled': autoScanEnabled,
        'autoPushToBrowser': autoPushToBrowser,
        'openInsideToolerBrowser': openInsideToolerBrowser,
        'onlineEnrichEnabled': onlineEnrichEnabled,
        'resolveRedirectsEnabled': resolveRedirectsEnabled,
        'dnsSafetyCheckEnabled': dnsSafetyCheckEnabled,
        'productApisEnabled': productApisEnabled,
        'geoLookupApiEnabled': geoLookupApiEnabled,
        'cloudDecodeFallbackEnabled': cloudDecodeFallbackEnabled,
        'continuousScanMode': continuousScanMode,
        'searchEngineUrl': searchEngineUrl,
        'customWebhookUrl': customWebhookUrl,
      };

  factory QrApiConfig.fromJson(Map<String, dynamic> json) {
    return QrApiConfig(
      autoScanEnabled: json['autoScanEnabled'] != false,
      autoPushToBrowser: json['autoPushToBrowser'] != false,
      openInsideToolerBrowser: json['openInsideToolerBrowser'] != false,
      onlineEnrichEnabled: json['onlineEnrichEnabled'] != false,
      resolveRedirectsEnabled: json['resolveRedirectsEnabled'] != false,
      dnsSafetyCheckEnabled: json['dnsSafetyCheckEnabled'] != false,
      productApisEnabled: json['productApisEnabled'] != false,
      geoLookupApiEnabled: json['geoLookupApiEnabled'] != false,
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
  static final RegExp _isbn13Regex = RegExp(r'^97[89]\d{10}$');
  static final RegExp _phoneRegex = RegExp(r'^\+?[\d\s\-().]{7,18}$');
  static final RegExp _evmAddressRegex = RegExp(r'^0x[a-fA-F0-9]{40}$');
  static final RegExp _jwtRegex =
      RegExp(r'^eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*$');

  static const Map<String, String> _upiPspHandles = {
    'okaxis': 'Google Pay · Axis Bank',
    'okicici': 'Google Pay · ICICI Bank',
    'oksbi': 'Google Pay · SBI',
    'okhdfcbank': 'Google Pay · HDFC Bank',
    'ybl': 'PhonePe · Yes Bank',
    'ibl': 'PhonePe · IndusInd Bank',
    'axl': 'PhonePe · Axis Bank',
    'paytm': 'Paytm Payments',
    'ptyes': 'Paytm · Yes Bank',
    'ptaxis': 'Paytm · Axis Bank',
    'pthdfc': 'Paytm · HDFC Bank',
    'ptsbi': 'Paytm · SBI',
    'upi': 'BHIM UPI',
    'apl': 'Amazon Pay',
    'rapl': 'Amazon Pay · RBL',
    'icici': 'ICICI iMobile',
    'sbi': 'SBI Pay',
    'hdfcbank': 'HDFC PayZapp',
    'fam': 'FamPay',
    'jio': 'JioPay',
    'airtel': 'Airtel Payments Bank',
  };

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
      final mc = qp['mc'] ?? '';
      final tr = qp['tr'] ?? '';
      final handle = pa.contains('@') ? pa.split('@').last.toLowerCase() : '';
      final pspName = _upiPspHandles[handle];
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
          if (pspName != null) 'Provider': pspName,
          if (am.isNotEmpty) 'Amount': '₹$am',
          if (tn.isNotEmpty) 'Note': tn,
          if (mc.isNotEmpty) 'Merchant Code': mc,
          if (tr.isNotEmpty) 'Ref ID': tr,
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
      final parsedUri = Uri.tryParse(raw);
      final email = (parsedUri != null && parsedUri.path.isNotEmpty)
          ? parsedUri.path
          : raw.substring(7).split('?').first;
      final subject = parsedUri?.queryParameters['subject'] ?? '';
      final body = parsedUri?.queryParameters['body'] ?? '';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.email,
        title: email.isNotEmpty ? email : 'Email',
        subtitle: subject.isNotEmpty ? subject : raw,
        actionUrl: raw,
        fields: {
          'Email': email,
          if (subject.isNotEmpty) 'Subject': subject,
          if (body.isNotEmpty) 'Body': body,
        },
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
      String phone;
      String body = '';
      if (lower.startsWith('sms:') && raw.contains('?')) {
        final uri = Uri.tryParse(raw);
        phone = uri?.path ?? raw.substring(4).split('?').first;
        body = uri?.queryParameters['body'] ?? '';
      } else {
        final parts = raw.split(':');
        phone = parts.length > 1 ? parts[1] : raw;
        body = parts.length > 2 ? parts.sublist(2).join(':') : '';
      }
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
      final qIdx = raw.indexOf('?');
      final coords = (qIdx > 4 ? raw.substring(4, qIdx) : raw.substring(4));
      final parts = coords.split(',');
      final lat = parts.isNotEmpty ? parts[0].trim() : '';
      final lon = parts.length > 1 ? parts[1].trim() : '';
      final parsedGeoUri = Uri.tryParse(raw);
      final qLabel = parsedGeoUri?.queryParameters['q'] ?? '';
      String label = '';
      if (qLabel.contains('(') && qLabel.endsWith(')')) {
        label = qLabel.substring(qLabel.indexOf('(') + 1, qLabel.length - 1);
      }
      final mapsUrl =
          'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(coords)}';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.geo,
        title: label.isNotEmpty ? label : 'Location ($coords)',
        subtitle: mapsUrl,
        actionUrl: mapsUrl,
        fields: {
          'Coordinates': coords,
          if (lat.isNotEmpty) 'Latitude': lat,
          if (lon.isNotEmpty) 'Longitude': lon,
          if (label.isNotEmpty) 'Label': label,
        },
        scannedAt: now,
      );
    }

    if (lower.startsWith('bitcoin:') ||
        lower.startsWith('ethereum:') ||
        lower.startsWith('solana:') ||
        lower.startsWith('litecoin:') ||
        lower.startsWith('tron:') ||
        _evmAddressRegex.hasMatch(raw)) {
      final isEvm = _evmAddressRegex.hasMatch(raw);
      final network = isEvm
          ? 'ETHEREUM / EVM'
          : raw.split(':').first.toUpperCase();
      final uri = isEvm ? null : Uri.tryParse(raw);
      final address = isEvm
          ? raw
          : (uri?.path.isNotEmpty == true
              ? uri!.path
              : raw.substring(raw.indexOf(':') + 1).split('?').first);
      final amount = uri?.queryParameters['amount'] ??
          uri?.queryParameters['value'] ??
          '';
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.crypto,
        title: '$network Wallet',
        subtitle: address,
        actionUrl: isEvm
            ? 'https://etherscan.io/address/$address'
            : raw,
        fields: {
          'Network': network,
          'Address': address,
          if (amount.isNotEmpty) 'Amount': amount,
        },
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

    if ((format != 'QR_CODE' && _barcodeDigitsRegex.hasMatch(raw)) ||
        _isbn13Regex.hasMatch(raw)) {
      return QrParsedResult(
        rawValue: raw,
        format: format,
        type: QrContentType.product,
        title: _isbn13Regex.hasMatch(raw) ? 'ISBN $raw' : 'Barcode $raw',
        subtitle: 'Format: $format · Multi-API lookup ready',
        actionUrl: 'https://www.google.com/search?q=${Uri.encodeComponent(raw)}',
        fields: {'Barcode': raw, 'Format': format},
        scannedAt: now,
      );
    }

    if (raw.startsWith('{') && raw.endsWith('}')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final fields = <String, String>{};
          decoded.forEach((k, v) {
            if (fields.length < 8 && v != null) {
              fields[k.toString()] = v.toString();
            }
          });
          final title = (decoded['name'] ??
                  decoded['title'] ??
                  decoded['id'] ??
                  decoded['type'] ??
                  'JSON Payload')
              .toString();
          return QrParsedResult(
            rawValue: raw,
            format: format,
            type: QrContentType.jsonData,
            title: title,
            subtitle: '${decoded.length} JSON fields decoded',
            fields: fields,
            scannedAt: now,
          );
        }
      } catch (_) {}
    }

    if (_jwtRegex.hasMatch(raw)) {
      try {
        final parts = raw.split('.');
        final norm = base64Url.normalize(parts[1]);
        final claims = jsonDecode(utf8.decode(base64Url.decode(norm)));
        if (claims is Map) {
          final fields = <String, String>{};
          claims.forEach((k, v) {
            if (fields.length < 8 && v != null) {
              fields[k.toString()] = v.toString();
            }
          });
          return QrParsedResult(
            rawValue: raw,
            format: format,
            type: QrContentType.jsonData,
            title: (claims['sub'] ?? claims['iss'] ?? 'JWT Token').toString(),
            subtitle: 'Decoded JWT (${claims.length} claims)',
            fields: fields,
            scannedAt: now,
          );
        }
      } catch (_) {}
    }

    // Any arbitrary custom URI scheme (e.g. whatsapp://, instagram://, etc.)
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

  /// Builds a WhatsApp click-to-chat deep link (`https://wa.me/<digits>?text=...`).
  static String buildWhatsApp({
    required String phone,
    String message = '',
  }) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    final msg = message.trim();
    if (msg.isEmpty) return 'https://wa.me/$digits';
    return 'https://wa.me/$digits?text=${Uri.encodeComponent(msg)}';
  }

  /// Builds a direct dialer `tel:` QR payload.
  static String buildPhone(String phone) {
    final clean = phone.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (clean.isEmpty) return '';
    return clean.toLowerCase().startsWith('tel:') ? clean : 'tel:$clean';
  }

  /// Builds a standard `smsto:<number>:<message>` SMS QR payload.
  static String buildSms({
    required String phone,
    String message = '',
  }) {
    final clean = phone.trim();
    if (clean.isEmpty) return '';
    final msg = message.trim();
    return msg.isEmpty ? 'smsto:$clean' : 'smsto:$clean:$msg';
  }

  /// Builds an RFC-6068 `mailto:` QR payload with percent-encoded parameters.
  static String buildEmail({
    required String email,
    String subject = '',
    String body = '',
  }) {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) return '';
    final params = <String>[];
    if (subject.trim().isNotEmpty) {
      params.add('subject=${Uri.encodeComponent(subject.trim())}');
    }
    if (body.trim().isNotEmpty) {
      params.add('body=${Uri.encodeComponent(body.trim())}');
    }
    if (params.isEmpty) return 'mailto:$cleanEmail';
    return 'mailto:$cleanEmail?${params.join('&')}';
  }

  /// Builds a `geo:lat,lng` payload or Google Maps place query when only a label is supplied.
  static String buildLocation({
    required String latitude,
    required String longitude,
    String label = '',
  }) {
    final lat = latitude.trim();
    final lon = longitude.trim();
    final cleanLabel = label.trim();
    if (lat.isNotEmpty && lon.isNotEmpty) {
      if (cleanLabel.isEmpty) return 'geo:$lat,$lon';
      return 'geo:$lat,$lon?q=$lat,$lon(${Uri.encodeComponent(cleanLabel)})';
    }
    if (cleanLabel.isNotEmpty) {
      return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(cleanLabel)}';
    }
    return '';
  }

  /// Builds a canonical social profile URL from platform + handle/username.
  static String buildSocial({
    required String platform,
    required String handle,
  }) {
    final raw = handle.trim();
    if (raw.isEmpty) return '';
    final lower = raw.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return raw;
    }
    final noAt = raw.startsWith('@') ? raw.substring(1).trim() : raw;
    if (noAt.isEmpty) return '';
    switch (platform) {
      case 'Instagram':
        return 'https://instagram.com/$noAt';
      case 'YouTube':
        return 'https://youtube.com/${raw.startsWith('@') ? raw : '@$noAt'}';
      case 'X / Twitter':
        return 'https://x.com/$noAt';
      case 'LinkedIn':
        return 'https://linkedin.com/in/$noAt';
      case 'GitHub':
        return 'https://github.com/$noAt';
      case 'Telegram':
        return 'https://t.me/$noAt';
      case 'Facebook':
        return 'https://facebook.com/$noAt';
      case 'Spotify':
        return 'https://open.spotify.com/search/${Uri.encodeComponent(noAt)}';
      default:
        return buildLink(raw);
    }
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

  /// Multi-API internet enrichment:
  /// 1. URLs: HTTP redirect unshortener + HTML meta/title + Microlink + Google DNS-over-HTTPS
  /// 2. Barcodes/ISBN: OpenFoodFacts -> OpenBeautyFacts -> OpenProductsFacts -> OpenLibrary -> UPCitemdb
  /// 3. Geo coordinates: OpenStreetMap Nominatim reverse geocode
  /// 4. Custom REST/Webhook API: dispatches payload & extracts response JSON/text
  Future<QrApiEnrichment> enrichScannedPayload(
    QrParsedResult parsed,
    QrApiConfig config,
  ) async {
    ({bool ok, String? responsePreview, Map<String, String> responseFields})
        webhookResult = (ok: false, responsePreview: null, responseFields: {});
    if (config.customWebhookUrl.trim().isNotEmpty) {
      webhookResult =
          await _notifyCustomWebhook(parsed, config.customWebhookUrl.trim());
    }

    if (!config.onlineEnrichEnabled) {
      return QrApiEnrichment(
        onlineChecked: false,
        resolvedUrl: parsed.actionUrl ?? parsed.rawValue,
        webhookDelivered: webhookResult.ok,
        webhookResponse: webhookResult.responsePreview,
        extraData: webhookResult.responseFields,
      );
    }

    if (parsed.type == QrContentType.link && parsed.canOpenInBrowser) {
      return _enrichWebUrl(parsed.actionUrl!, config, webhookResult);
    }

    if (parsed.type == QrContentType.product && config.productApisEnabled) {
      return _enrichProductBarcode(parsed.rawValue, webhookResult);
    }

    if (parsed.type == QrContentType.geo && config.geoLookupApiEnabled) {
      return _enrichGeoLocation(parsed, config, webhookResult);
    }

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: true,
      resolvedUrl: resolveDirectPushUrl(parsed, config),
      webhookDelivered: webhookResult.ok,
      webhookResponse: webhookResult.responsePreview,
      extraData: webhookResult.responseFields,
      statusSummary: webhookResult.ok
          ? 'Synced with Custom API'
          : 'Parsed locally · Ready for action',
      sourceApi: webhookResult.ok ? 'Custom Webhook API' : 'Tooler Parser',
    );
  }

  Future<QrApiEnrichment> _enrichWebUrl(
    String rawUrl,
    QrApiConfig config,
    ({bool ok, String? responsePreview, Map<String, String> responseFields})
        webhookResult,
  ) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) {
      return QrApiEnrichment(
        onlineChecked: false,
        resolvedUrl: rawUrl,
        webhookDelivered: webhookResult.ok,
        webhookResponse: webhookResult.responsePreview,
        extraData: webhookResult.responseFields,
      );
    }

    String resolvedUrl = rawUrl;
    int statusCode = 0;
    String title = '';
    String description = '';
    String imageUrl = '';
    bool reachable = false;

    if (config.resolveRedirectsEnabled) {
      try {
        final res = await _httpGetWithRedirects(uri);
        statusCode = res.statusCode;
        resolvedUrl = res.finalUrl;
        reachable = statusCode >= 200 && statusCode < 400;
        title = _extractHtmlTitle(res.body);
        description = _extractHtmlMetaDescription(res.body);
      } catch (_) {}
    }

    if (title.isEmpty || description.isEmpty) {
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
            final desc = data['description']?.toString().trim() ?? '';
            final canonicalUrl = data['url']?.toString().trim() ?? '';
            final imgObj = data['image'];
            final img = imgObj is Map ? imgObj['url']?.toString().trim() ?? '' : '';
            if (title.isEmpty && t.isNotEmpty) title = t;
            if (description.isEmpty && desc.isNotEmpty) description = desc;
            if (imageUrl.isEmpty && img.startsWith('http')) imageUrl = img;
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

    String dnsIp = '';
    if (config.dnsSafetyCheckEnabled && host.isNotEmpty) {
      try {
        final dnsUri = Uri.parse(
          'https://dns.google/resolve?name=${Uri.encodeComponent(host)}&type=A',
        );
        final dnsRes = await _httpGetWithRedirects(dnsUri);
        if (dnsRes.statusCode == 200 && dnsRes.body.isNotEmpty) {
          final json = jsonDecode(dnsRes.body);
          if (json is Map && json['Answer'] is List) {
            for (final ans in (json['Answer'] as List)) {
              if (ans is Map && (ans['type'] == 1 || ans['type'] == 28)) {
                final data = ans['data']?.toString().trim() ?? '';
                if (data.isNotEmpty) {
                  dnsIp = data;
                  break;
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    final extraData = <String, String>{
      ...webhookResult.responseFields,
      if (host.isNotEmpty) 'Domain': host,
      if (statusCode > 0) 'HTTP': '$statusCode',
      if (dnsIp.isNotEmpty) 'DNS IP': dnsIp,
      if (redirected) 'Redirect': 'Unshortened',
    };

    final safetyBadge = isHttps
        ? (dnsIp.isNotEmpty ? 'HTTPS + DNS Verified' : 'HTTPS Secure')
        : 'HTTP Unencrypted';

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
      webhookDelivered: webhookResult.ok,
      webhookResponse: webhookResult.responsePreview,
      description: description.isNotEmpty ? description : null,
      imageUrl: imageUrl.isNotEmpty ? imageUrl : null,
      dnsIp: dnsIp.isNotEmpty ? dnsIp : null,
      safetyBadge: safetyBadge,
      extraData: extraData,
      statusSummary: reachable
          ? '${isHttps ? "HTTPS Verified" : "HTTP Site"}${redirected ? " · Redirect Resolved" : ""}'
          : 'Live link ready to open in browser',
      sourceApi: [
        if (title.isNotEmpty) 'HTTP + Microlink API' else 'URL Resolver',
        if (dnsIp.isNotEmpty) 'Google DNS API',
        if (webhookResult.ok) 'Custom API',
      ].join(' · '),
    );
  }

  Future<QrApiEnrichment> _enrichProductBarcode(
    String barcode,
    ({bool ok, String? responsePreview, Map<String, String> responseFields})
        webhookResult,
  ) async {
    // 1. Bookland ISBN-13 (978/979) goes straight to OpenLibrary Books API first
    final bool isBooklandIsbn =
        barcode.length == 13 && (barcode.startsWith('978') || barcode.startsWith('979'));
    if (isBooklandIsbn) {
      final bookMatch = await _lookupOpenLibraryIsbn(barcode, webhookResult);
      if (bookMatch != null) return bookMatch;
    }

    final openFactApis = <({String host, String label})>[
      (host: 'world.openfoodfacts.org', label: 'OpenFoodFacts v2 API'),
      (host: 'world.openbeautyfacts.org', label: 'OpenBeautyFacts v2 API'),
      (host: 'world.openproductsfacts.org', label: 'OpenProductsFacts v2 API'),
    ];

    for (final api in openFactApis) {
      try {
        final apiUri = Uri.parse(
          'https://${api.host}/api/v2/product/${Uri.encodeComponent(barcode)}.json',
        );
        final res = await _httpGetWithRedirects(apiUri);
        if (res.statusCode == 200 && res.body.isNotEmpty) {
          final json = jsonDecode(res.body);
          if (json is Map && json['status'] == 1 && json['product'] is Map) {
            final prod = json['product'] as Map;
            final name = (prod['product_name'] ??
                    prod['product_name_en'] ??
                    prod['generic_name'] ??
                    '')
                .toString()
                .trim();
            final brand = prod['brands']?.toString().trim() ?? '';
            final qty = prod['quantity']?.toString().trim() ?? '';
            final grade =
                prod['nutriscore_grade']?.toString().trim().toUpperCase() ?? '';
            final category = prod['categories']?.toString().split(',').first.trim() ?? '';
            final img = prod['image_front_small_url']?.toString().trim() ??
                prod['image_url']?.toString().trim() ??
                '';

            if (name.isNotEmpty || brand.isNotEmpty) {
              final extra = <String, String>{
                ...webhookResult.responseFields,
                if (brand.isNotEmpty) 'Brand': brand,
                if (qty.isNotEmpty) 'Pack': qty,
                if (category.isNotEmpty) 'Category': category,
                if (grade.isNotEmpty) 'Nutri-Score': grade,
              };
              return QrApiEnrichment(
                onlineChecked: true,
                reachable: true,
                resolvedUrl:
                    'https://www.google.com/search?q=${Uri.encodeComponent("$brand $name $barcode".trim())}',
                productName: name.isNotEmpty ? name : null,
                productBrand: brand.isNotEmpty ? brand : null,
                description: [brand, qty, category]
                    .where((e) => e.isNotEmpty)
                    .join(' · ')
                    .nullIfEmpty,
                imageUrl: img.startsWith('http') ? img : null,
                safetyBadge: 'Product Verified',
                extraData: extra,
                statusSummary: 'Product verified via ${api.label}',
                webhookDelivered: webhookResult.ok,
                webhookResponse: webhookResult.responsePreview,
                sourceApi: api.label,
              );
            }
          }
        }
      } catch (_) {}
    }

    // Book ISBN-10 fallback lookup via OpenLibrary API
    if (!isBooklandIsbn && barcode.length == 10) {
      final bookMatch = await _lookupOpenLibraryIsbn(barcode, webhookResult);
      if (bookMatch != null) return bookMatch;
    }

    // General retail product lookup via UPCitemdb Trial API
    try {
      final upcUri = Uri.parse(
        'https://api.upcitemdb.com/prod/trial/lookup?upc=${Uri.encodeComponent(barcode)}',
      );
      final res = await _httpGetWithRedirects(upcUri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final json = jsonDecode(res.body);
        if (json is Map && json['items'] is List && (json['items'] as List).isNotEmpty) {
          final first = (json['items'] as List).first;
          if (first is Map) {
            final title = first['title']?.toString().trim() ?? '';
            final brand = first['brand']?.toString().trim() ?? '';
            final category = first['category']?.toString().trim() ?? '';
            final imgs = first['images'] is List ? first['images'] as List : const [];
            final img = imgs.isNotEmpty ? imgs.first.toString() : '';
            if (title.isNotEmpty) {
              return QrApiEnrichment(
                onlineChecked: true,
                reachable: true,
                resolvedUrl:
                    'https://www.google.com/search?q=${Uri.encodeComponent("$brand $title $barcode".trim())}',
                productName: title,
                productBrand: brand.isNotEmpty ? brand : null,
                description: [brand, category]
                    .where((e) => e.isNotEmpty)
                    .join(' · ')
                    .nullIfEmpty,
                imageUrl: img.startsWith('http') ? img : null,
                safetyBadge: 'Retail Barcode Matched',
                extraData: {
                  ...webhookResult.responseFields,
                  if (brand.isNotEmpty) 'Brand': brand,
                  if (category.isNotEmpty) 'Category': category,
                },
                statusSummary: 'Product verified via UPCitemdb API',
                webhookDelivered: webhookResult.ok,
                webhookResponse: webhookResult.responsePreview,
                sourceApi: 'UPCitemdb API',
              );
            }
          }
        }
      }
    } catch (_) {}

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: false,
      resolvedUrl: 'https://www.google.com/search?q=${Uri.encodeComponent(barcode)}',
      statusSummary: 'Ready for Web Search',
      webhookDelivered: webhookResult.ok,
      webhookResponse: webhookResult.responsePreview,
      extraData: webhookResult.responseFields,
      sourceApi: 'Web Search Fallback',
    );
  }

  Future<QrApiEnrichment> _enrichGeoLocation(
    QrParsedResult parsed,
    QrApiConfig config,
    ({bool ok, String? responsePreview, Map<String, String> responseFields})
        webhookResult,
  ) async {
    final lat = parsed.fields['Latitude'] ?? '';
    final lon = parsed.fields['Longitude'] ?? '';
    if (lat.isNotEmpty && lon.isNotEmpty) {
      try {
        final geoUri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${Uri.encodeComponent(lat)}&lon=${Uri.encodeComponent(lon)}',
        );
        final res = await _httpGetWithRedirects(geoUri);
        if (res.statusCode == 200 && res.body.isNotEmpty) {
          final json = jsonDecode(res.body);
          if (json is Map) {
            final displayName = json['display_name']?.toString().trim() ?? '';
            final addr = json['address'] is Map ? json['address'] as Map : const {};
            final city = (addr['city'] ?? addr['town'] ?? addr['village'] ?? '')
                .toString()
                .trim();
            final state = addr['state']?.toString().trim() ?? '';
            final country = addr['country']?.toString().trim() ?? '';
            if (displayName.isNotEmpty) {
              return QrApiEnrichment(
                onlineChecked: true,
                reachable: true,
                isHttps: true,
                resolvedUrl: parsed.actionUrl ?? resolveDirectPushUrl(parsed, config),
                pageTitle: city.isNotEmpty ? '$city${state.isNotEmpty ? ", $state" : ""}' : displayName,
                description: displayName,
                safetyBadge: 'Location Resolved',
                extraData: {
                  ...webhookResult.responseFields,
                  if (city.isNotEmpty) 'City': city,
                  if (state.isNotEmpty) 'State': state,
                  if (country.isNotEmpty) 'Country': country,
                },
                statusSummary: 'Place resolved via OpenStreetMap API',
                webhookDelivered: webhookResult.ok,
                webhookResponse: webhookResult.responsePreview,
                sourceApi: 'OpenStreetMap Nominatim API',
              );
            }
          }
        }
      } catch (_) {}
    }

    return QrApiEnrichment(
      onlineChecked: true,
      reachable: true,
      resolvedUrl: parsed.actionUrl ?? resolveDirectPushUrl(parsed, config),
      webhookDelivered: webhookResult.ok,
      webhookResponse: webhookResult.responsePreview,
      extraData: webhookResult.responseFields,
      statusSummary: 'Coordinates ready for Maps',
      sourceApi: 'Geo Coordinate Parser',
    );
  }

  Future<({bool ok, String? responsePreview, Map<String, String> responseFields})>
      _notifyCustomWebhook(QrParsedResult parsed, String endpoint) async {
    try {
      final resolvedEndpoint = endpoint.contains('{qr}')
          ? endpoint.replaceAll('{qr}', Uri.encodeComponent(parsed.rawValue))
          : endpoint;
      final uri = Uri.tryParse(resolvedEndpoint);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        return (ok: false, responsePreview: null, responseFields: <String, String>{});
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
        final chunks = <int>[];
        await for (final c in resp) {
          chunks.addAll(c);
          if (chunks.length >= 16384) break;
        }
        final body = utf8.decode(chunks, allowMalformed: true).trim();
        final ok = resp.statusCode >= 200 && resp.statusCode < 400;
        final extraFields = <String, String>{};
        String? preview;
        if (body.isNotEmpty) {
          try {
            final decoded = jsonDecode(body);
            if (decoded is Map) {
              decoded.forEach((k, v) {
                if (extraFields.length < 4 && v != null && v is! Map && v is! List) {
                  extraFields['API · $k'] = v.toString();
                }
              });
              preview = (decoded['message'] ??
                      decoded['status'] ??
                      decoded['title'] ??
                      body)
                  .toString();
            } else {
              preview = body;
            }
          } catch (_) {
            preview = body;
          }
          if (preview.length > 140) {
            preview = '${preview.substring(0, 140)}...';
          }
        }
        return (ok: ok, responsePreview: preview, responseFields: extraFields);
      } finally {
        client.close();
      }
    } catch (_) {
      return (ok: false, responsePreview: null, responseFields: <String, String>{});
    }
  }

  Future<QrApiEnrichment?> _lookupOpenLibraryIsbn(
    String barcode,
    ({bool ok, String? responsePreview, Map<String, String> responseFields})
        webhookResult,
  ) async {
    try {
      final isbnKey = 'ISBN:$barcode';
      final bookUri = Uri.parse(
        'https://openlibrary.org/api/books?bibkeys=${Uri.encodeComponent(isbnKey)}&format=json&jscmd=data',
      );
      final res = await _httpGetWithRedirects(bookUri);
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final json = jsonDecode(res.body);
        if (json is Map && json[isbnKey] is Map) {
          final book = json[isbnKey] as Map;
          final title = book['title']?.toString().trim() ?? '';
          final authorsList = book['authors'] is List
              ? (book['authors'] as List)
                  .whereType<Map>()
                  .map((a) => a['name']?.toString().trim() ?? '')
                  .where((s) => s.isNotEmpty)
                  .toList()
              : <String>[];
          final authors = authorsList.join(', ');
          final publishers = book['publishers'] is List
              ? (book['publishers'] as List)
                  .whereType<Map>()
                  .map((p) => p['name']?.toString().trim() ?? '')
                  .where((s) => s.isNotEmpty)
                  .join(', ')
              : '';
          final pages = book['number_of_pages']?.toString().trim() ?? '';
          final infoUrl = book['url']?.toString().trim() ?? '';
          final coverObj = book['cover'];
          final cover = coverObj is Map
              ? (coverObj['medium'] ?? coverObj['small'] ?? '').toString()
              : '';

          if (title.isNotEmpty) {
            return QrApiEnrichment(
              onlineChecked: true,
              reachable: true,
              resolvedUrl: infoUrl.startsWith('http')
                  ? infoUrl
                  : 'https://www.google.com/search?q=${Uri.encodeComponent("$title $barcode")}',
              productName: title,
              productBrand: authors.isNotEmpty ? authors : null,
              description: [authors, publishers, if (pages.isNotEmpty) '$pages pages']
                  .where((e) => e.isNotEmpty)
                  .join(' · ')
                  .nullIfEmpty,
              imageUrl: cover.startsWith('http') ? cover : null,
              safetyBadge: 'ISBN Book Matched',
              extraData: {
                ...webhookResult.responseFields,
                if (authors.isNotEmpty) 'Author': authors,
                if (publishers.isNotEmpty) 'Publisher': publishers,
                if (pages.isNotEmpty) 'Pages': pages,
              },
              statusSummary: 'Book verified via OpenLibrary API',
              webhookDelivered: webhookResult.ok,
              webhookResponse: webhookResult.responsePreview,
              sourceApi: 'OpenLibrary Books API',
            );
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<({bool ok, String message})> testCustomWebhook(String endpoint) async {
    final trimmed = endpoint.trim();
    if (trimmed.isEmpty) {
      return (ok: false, message: 'Enter an HTTPS API URL first');
    }
    final dummy = QrParsedResult(
      rawValue: 'https://tooler.app/test',
      format: 'QR_CODE',
      type: QrContentType.link,
      title: 'Tooler API Test',
      subtitle: 'https://tooler.app/test',
      actionUrl: 'https://tooler.app/test',
      scannedAt: DateTime.now(),
    );
    final res = await _notifyCustomWebhook(dummy, trimmed);
    if (res.ok) {
      return (
        ok: true,
        message: res.responsePreview != null
            ? 'Connected (${res.responsePreview})'
            : 'Custom API responded HTTP 2xx'
      );
    }
    return (ok: false, message: 'Could not reach custom API endpoint');
  }

  /// Multi-cloud fallback image decoder (QRServer API -> ZXing.org Cloud Decoder).
  Future<QrParsedResult?> decodeImageViaCloudApis(File imageFile) async {
    final qrServer = await decodeImageViaQrServerApi(imageFile);
    if (qrServer != null) return qrServer;
    return decodeImageViaZxingCloudApi(imageFile);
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
                return QrPayloadParser.parse(data, format: 'QRSERVER_CLOUD_API');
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

  /// Secondary cloud fallback decoder via ZXing.org online multi-format decoder.
  Future<QrParsedResult?> decodeImageViaZxingCloudApi(File imageFile) async {
    try {
      if (!await imageFile.exists()) return null;
      final bytes = await imageFile.readAsBytes();
      if (bytes.isEmpty) return null;

      final boundary = '----ToolerZxingBoundary${DateTime.now().millisecondsSinceEpoch}';
      final header = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="f"; filename="qr.png"\r\n'
        'Content-Type: image/png\r\n\r\n',
      );
      final footer = utf8.encode('\r\n--$boundary--\r\n');

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.postUrl(Uri.parse('https://zxing.org/w/decode'));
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
          final preMatch = RegExp(
            r'Raw text</td><td><pre>(.*?)</pre>',
            caseSensitive: false,
            dotAll: true,
          ).firstMatch(body);
          if (preMatch != null) {
            final raw = _decodeHtmlEntities(preMatch.group(1) ?? '').trim();
            if (raw.isNotEmpty) {
              return QrPayloadParser.parse(raw, format: 'ZXING_CLOUD_API');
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
          'ToolerQR/1.0 (+https://tooler.app)',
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
    return _decodeHtmlEntities(m.group(1) ?? '');
  }

  String _extractHtmlMetaDescription(String html) {
    if (html.isEmpty) return '';
    final m = RegExp(
      r'<meta[^>]+(?:name|property)=["\x27](?:description|og:description)["\x27][^>]+content=["\x27]([^"\x27]+)["\x27]',
      caseSensitive: false,
    ).firstMatch(html);
    if (m == null) return '';
    return _decodeHtmlEntities(m.group(1) ?? '');
  }

  String _decodeHtmlEntities(String raw) {
    return raw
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
  String? get nullIfEmpty => isEmpty ? null : this;
}
