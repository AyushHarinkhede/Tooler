import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;

class OnlineDeviceSpecs {
  final String title;
  final String summary;
  final String sourceUrl;
  final String? display;
  final String? resolution;
  final String? chipset;
  final String? cpu;
  final String? gpu;
  final String? memory;
  final String? storage;
  final String? rearCamera;
  final String? frontCamera;
  final String? battery;

  const OnlineDeviceSpecs({
    required this.title,
    required this.summary,
    required this.sourceUrl,
    this.display,
    this.resolution,
    this.chipset,
    this.cpu,
    this.gpu,
    this.memory,
    this.storage,
    this.rearCamera,
    this.frontCamera,
    this.battery,
  });

  bool get hasInfoboxFields =>
      display != null ||
      chipset != null ||
      cpu != null ||
      gpu != null ||
      memory != null ||
      storage != null ||
      rearCamera != null ||
      frontCamera != null ||
      battery != null;
}

/// Fetches authentic smartphone specs over HTTPS via MediaWiki / Wikipedia REST
/// (zero Cloudflare/CAPTCHA blocks) and extracts Infobox hardware fields cleanly.
class DeviceSpecLookupService {
  static final DeviceSpecLookupService _instance =
      DeviceSpecLookupService._internal();
  factory DeviceSpecLookupService() => _instance;
  DeviceSpecLookupService._internal();

  final Map<String, OnlineDeviceSpecs> _cache = {};

  @visibleForTesting
  Future<OnlineDeviceSpecs?> Function(String brand, String model)? mockFetcher;

  Future<OnlineDeviceSpecs?> fetchOnlineSpecs(
    String brand,
    String model,
  ) async {
    final override = mockFetcher;
    if (override != null) {
      return override(brand, model);
    }

    final cleanBrand = _normalizeBrand(brand);
    final cleanModel = model.trim();
    final key = '$cleanBrand|$cleanModel'.toUpperCase();
    if (_cache.containsKey(key)) return _cache[key];

    final query = cleanModel.toUpperCase().contains(cleanBrand.toUpperCase())
        ? cleanModel
        : '$cleanBrand $cleanModel';

    try {
      final pageTitle = await _searchWikipediaTitle(query);
      if (pageTitle == null || pageTitle.isEmpty) return null;

      final summaryFut = _fetchRestSummary(pageTitle);
      final wikitextFut = _fetchLeadWikitext(pageTitle);
      final results = await Future.wait<dynamic>([summaryFut, wikitextFut]);

      final summaryData = results[0] as (String, String)?;
      final wikitext = results[1] as String?;

      final parsed = parseWikitextInfobox(
        title: pageTitle,
        summary: summaryData?.$1 ?? '',
        sourceUrl: summaryData?.$2 ??
            'https://en.wikipedia.org/wiki/${Uri.encodeComponent(pageTitle.replaceAll(' ', '_'))}',
        wikitext: wikitext ?? '',
      );
      if (parsed != null) {
        _cache[key] = parsed;
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  String _normalizeBrand(String raw) {
    final up = raw.trim().toUpperCase();
    switch (up) {
      case 'MOTOROLA':
        return 'Motorola';
      case 'SAMSUNG':
        return 'Samsung Galaxy';
      case 'ONEPLUS':
        return 'OnePlus';
      case 'GOOGLE':
        return 'Google';
      case 'APPLE':
        return 'Apple';
      default:
        return raw.trim();
    }
  }

  Future<String?> _searchWikipediaTitle(String query) async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'srlimit': '5',
      'format': 'json',
    });
    final jsonStr = await _httpGetJson(uri);
    if (jsonStr == null) return null;
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    final search = ((map['query'] as Map?)?['search'] as List?) ?? const [];
    if (search.isEmpty) return null;

    // Prefer pages likely describing smartphones / mobile series
    for (final entry in search) {
      if (entry is! Map) continue;
      final title = entry['title']?.toString() ?? '';
      final snippet = entry['snippet']?.toString().toLowerCase() ?? '';
      if (snippet.contains('smartphone') ||
          snippet.contains('android') ||
          snippet.contains('mobile') ||
          snippet.contains('phone') ||
          title.toLowerCase().contains(query.toLowerCase())) {
        return title;
      }
    }
    return (search.first as Map)['title']?.toString();
  }

  Future<(String, String)?> _fetchRestSummary(String title) async {
    final encoded = Uri.encodeComponent(title.replaceAll(' ', '_'));
    final uri =
        Uri.parse('https://en.wikipedia.org/api/rest_v1/page/summary/$encoded');
    final jsonStr = await _httpGetJson(uri);
    if (jsonStr == null) return null;
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    final extract = map['extract']?.toString() ?? '';
    final contentUrls = map['content_urls'] as Map?;
    final mobileUrl =
        ((contentUrls?['desktop'] as Map?)?['page'] as String?) ??
            'https://en.wikipedia.org/wiki/$encoded';
    return (extract, mobileUrl);
  }

  Future<String?> _fetchLeadWikitext(String title) async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'prop': 'revisions',
      'rvprop': 'content',
      'rvslots': 'main',
      'rvsection': '0',
      'titles': title,
      'format': 'json',
    });
    final jsonStr = await _httpGetJson(uri);
    if (jsonStr == null) return null;
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    final pages = (map['query'] as Map?)?['pages'] as Map?;
    if (pages == null || pages.isEmpty) return null;
    final page = pages.values.first as Map?;
    final revs = page?['revisions'] as List?;
    if (revs == null || revs.isEmpty) return null;
    final slots = (revs.first as Map)['slots'] as Map?;
    return (slots?['main'] as Map?)?['*']?.toString();
  }

  Future<String?> _httpGetJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
      req.headers.set(HttpHeaders.userAgentHeader, 'ToolerAndroidApp/1.0');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  static OnlineDeviceSpecs? parseWikitextInfobox({
    required String title,
    required String summary,
    required String sourceUrl,
    required String wikitext,
  }) {
    final fields = <String, String>{};
    for (final line in wikitext.split('\n')) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('|')) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 1) continue;
      final k = trimmed.substring(1, eq).trim().toLowerCase();
      final v = _cleanWikiValue(trimmed.substring(eq + 1));
      if (v.isNotEmpty) {
        fields[k] = v;
      }
    }

    if (summary.isEmpty && fields.isEmpty) return null;
    return OnlineDeviceSpecs(
      title: title,
      summary: summary,
      sourceUrl: sourceUrl,
      display: fields['display'],
      resolution: fields['resolution'],
      chipset: fields['soc'] ?? fields['system_on_chip'],
      cpu: fields['cpu'],
      gpu: fields['gpu'],
      memory: fields['memory'] ?? fields['ram'],
      storage: fields['storage'],
      rearCamera: fields['rear_camera'] ?? fields['camera'],
      frontCamera: fields['front_camera'],
      battery: fields['battery'],
    );
  }

  static String _cleanWikiValue(String raw) {
    var s = raw;
    s = s.replaceAll(RegExp(r'<ref[^>]*>.*?</ref>', dotAll: true), '');
    s = s.replaceAll(RegExp(r'<ref[^/>]*/>'), '');
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' • ');
    s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
    // Unwrap [[Target|Display]] -> Display, [[Target]] -> Target
    s = s.replaceAllMapped(
      RegExp(r'\[\[([^|\]]+)\|([^\]]+)\]\]'),
      (m) => m.group(2)!,
    );
    s = s.replaceAllMapped(RegExp(r'\[\[([^\]]+)\]\]'), (m) => m.group(1)!);
    // Unwrap simple {{convert|6.55|in|...}} or {{nowrap|...}} or {{ubl|...}}
    s = s.replaceAllMapped(
      RegExp(r'\{\{convert\|([^|]+)\|([^|]+)\|[^}]*\}\}'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\{\{(?:nowrap|small|cvt)\|([^}]+)\}\}'),
      (m) => m.group(1)!.replaceAll('|', ' '),
    );
    s = s.replaceAll(RegExp(r'\{\{[^{}]*\}\}'), ' ');
    s = s.replaceAll(RegExp(r"'''?"), '');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.startsWith('*')) s = s.substring(1).trim();
    return s;
  }
}
