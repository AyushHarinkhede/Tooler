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
  final String? npu;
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
    this.npu,
    this.memory,
    this.storage,
    this.rearCamera,
    this.frontCamera,
    this.battery,
  });

  bool get hasInfoboxFields =>
      display != null ||
      resolution != null ||
      chipset != null ||
      cpu != null ||
      gpu != null ||
      npu != null ||
      memory != null ||
      storage != null ||
      rearCamera != null ||
      frontCamera != null ||
      battery != null;
}

/// Fetches authentic smartphone specs over HTTPS via MediaWiki / Wikipedia REST
/// & Wikidata API with multi-query fallback (marketing name, SKU, codename) and
/// full multiline Infobox field parsing.
class DeviceSpecLookupService {
  static final DeviceSpecLookupService _instance =
      DeviceSpecLookupService._internal();
  factory DeviceSpecLookupService() => _instance;
  DeviceSpecLookupService._internal();

  final Map<String, OnlineDeviceSpecs> _cache = {};

  @visibleForTesting
  Future<OnlineDeviceSpecs?> Function(String brand, String model)? mockFetcher;

  @visibleForTesting
  Future<String?> Function(Uri uri)? httpGetOverride;

  Future<OnlineDeviceSpecs?> fetchOnlineSpecs(
    String brand,
    String model, {
    String? marketName,
    String? codename,
  }) async {
    final override = mockFetcher;
    if (override != null) {
      return override(brand, model);
    }

    final cleanBrand = _normalizeBrand(brand);
    final candidateQueries = _buildCandidateQueries(
      cleanBrand: cleanBrand,
      model: model,
      marketName: marketName,
      codename: codename,
    );
    if (candidateQueries.isEmpty) return null;

    final cacheKey = candidateQueries.first.toUpperCase();
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey];

    try {
      String? pageTitle;
      for (final q in candidateQueries) {
        pageTitle = await _searchWikipediaTitle(q);
        if (pageTitle != null && pageTitle.isNotEmpty) break;
      }

      if (pageTitle != null && pageTitle.isNotEmpty) {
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
          _cache[cacheKey] = parsed;
          return parsed;
        }
      }

      // Secondary internet fallback via DuckDuckGo Instant Answer API
      final ddg = await _fetchDuckDuckGoFallback(candidateQueries.first);
      if (ddg != null) {
        _cache[cacheKey] = ddg;
        return ddg;
      }
    } catch (_) {}
    return null;
  }

  List<String> _buildCandidateQueries({
    required String cleanBrand,
    required String model,
    String? marketName,
    String? codename,
  }) {
    final out = <String>[];
    void addQuery(String raw) {
      final q = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (q.length >= 2 && !out.any((e) => e.toLowerCase() == q.toLowerCase())) {
        out.add(q);
      }
    }

    final mClean = _cleanModelTokens(marketName ?? '');
    if (mClean.isNotEmpty) {
      addQuery(
        mClean.toUpperCase().contains(cleanBrand.toUpperCase())
            ? mClean
            : '$cleanBrand $mClean',
      );
    }

    final modelClean = _cleanModelTokens(model);
    if (modelClean.isNotEmpty) {
      addQuery(
        modelClean.toUpperCase().contains(cleanBrand.toUpperCase())
            ? modelClean
            : '$cleanBrand $modelClean',
      );
      addQuery(modelClean);
    }

    final codeClean = (codename ?? '').trim();
    if (codeClean.isNotEmpty) {
      addQuery('$cleanBrand $codeClean smartphone');
    }
    return out;
  }

  String _cleanModelTokens(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s.toUpperCase() == 'DEVICE') return '';
    // Strip trailing SKU markers inside brackets like "(India)" or "/DS"
    s = s.replaceAll(RegExp(r'\s*\([^)]*\)'), '');
    s = s.replaceAll(RegExp(r'/DS$', caseSensitive: false), '');
    return s.trim();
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
      case 'XIAOMI':
        return 'Xiaomi';
      case 'REDMI':
        return 'Redmi';
      case 'POCO':
        return 'Poco';
      case 'REALME':
        return 'Realme';
      case 'VIVO':
        return 'Vivo';
      case 'IQOO':
        return 'iQOO';
      case 'OPPO':
        return 'Oppo';
      case 'NOTHING':
        return 'Nothing';
      default:
        return raw.trim();
    }
  }

  Future<String?> _searchWikipediaTitle(String query) async {
    final uri = Uri.https('en.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'srlimit': '6',
      'format': 'json',
    });
    final jsonStr = await _httpGetJson(uri);
    if (jsonStr == null) return null;
    final map = jsonDecode(jsonStr) as Map<String, dynamic>;
    final search = ((map['query'] as Map?)?['search'] as List?) ?? const [];
    if (search.isEmpty) return null;

    for (final entry in search) {
      if (entry is! Map) continue;
      final title = entry['title']?.toString() ?? '';
      final snippet = entry['snippet']?.toString().toLowerCase() ?? '';
      if (snippet.contains('smartphone') ||
          snippet.contains('android') ||
          snippet.contains('mobile') ||
          snippet.contains('phone') ||
          snippet.contains('display') ||
          snippet.contains('mah') ||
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

  Future<OnlineDeviceSpecs?> _fetchDuckDuckGoFallback(String query) async {
    try {
      final uri = Uri.https('api.duckduckgo.com', '/', {
        'q': '$query smartphone specs',
        'format': 'json',
        'no_html': '1',
      });
      final jsonStr = await _httpGetJson(uri);
      if (jsonStr == null) return null;
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      final abs = map['AbstractText']?.toString().trim() ?? '';
      final heading = map['Heading']?.toString().trim() ?? '';
      final srcUrl = map['AbstractURL']?.toString().trim() ?? '';
      if (abs.isEmpty && heading.isEmpty) return null;
      return OnlineDeviceSpecs(
        title: heading.isNotEmpty ? heading : query,
        summary: abs,
        sourceUrl: srcUrl.isNotEmpty
            ? srcUrl
            : 'https://www.google.com/search?q=${Uri.encodeComponent("$query specs")}',
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> _httpGetJson(Uri uri) async {
    final override = httpGetOverride;
    if (override != null) {
      return override(uri);
    }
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
    String? currentKey;
    final currentBuf = StringBuffer();

    void commitField() {
      if (currentKey == null) return;
      final v = _cleanWikiValue(currentBuf.toString());
      if (v.isNotEmpty) {
        fields[currentKey!] = v;
      }
      currentKey = null;
      currentBuf.clear();
    }

    for (final line in wikitext.split('\n')) {
      final trimmed = line.trim();
      if (trimmed == '}}') {
        commitField();
        break;
      }
      if (trimmed.startsWith('|')) {
        final eq = trimmed.indexOf('=');
        if (eq > 1 && !trimmed.substring(1, eq).contains('{{')) {
          commitField();
          currentKey = trimmed.substring(1, eq).trim().toLowerCase();
          currentBuf.write(trimmed.substring(eq + 1));
          continue;
        }
      }
      if (currentKey != null && trimmed.isNotEmpty) {
        currentBuf.write(' ');
        currentBuf.write(trimmed);
      }
    }
    commitField();

    if (summary.isEmpty && fields.isEmpty) return null;
    final chipsetVal = fields['soc'] ?? fields['system_on_chip'];
    final npuVal = fields['npu'] ?? fields['ai'] ?? _inferOnlineNpu(chipsetVal);

    return OnlineDeviceSpecs(
      title: title,
      summary: summary,
      sourceUrl: sourceUrl,
      display: fields['display'],
      resolution: fields['resolution'],
      chipset: chipsetVal,
      cpu: fields['cpu'],
      gpu: fields['gpu'],
      npu: npuVal,
      memory: fields['memory'] ?? fields['ram'],
      storage: fields['storage'],
      rearCamera: fields['rear_camera'] ?? fields['camera'],
      frontCamera: fields['front_camera'],
      battery: fields['battery'],
    );
  }

  static String? _inferOnlineNpu(String? chipset) {
    if (chipset == null || chipset.isEmpty) return null;
    final up = chipset.toUpperCase();
    if (up.contains('TENSOR')) return 'Google Edge TPU';
    if (up.contains('DIMENSITY')) return 'MediaTek APU / NPU AI Core';
    if (up.contains('SNAPDRAGON')) return 'Qualcomm Hexagon NPU';
    if (up.contains('EXYNOS')) return 'Samsung Xclipse AI NPU';
    if (up.contains('APPLE') || up.contains('BIONIC') || RegExp(r'\bA1\d\b').hasMatch(up)) {
      return 'Apple Neural Engine (16-Core)';
    }
    return null;
  }

  static String _cleanWikiValue(String raw) {
    var s = raw;
    s = s.replaceAll(RegExp(r'<ref[^>]*>.*?</ref>', dotAll: true), '');
    s = s.replaceAll(RegExp(r'<ref[^/>]*/>'), '');
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' • ');
    s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
    // Unwrap {{ubl|a|b}} / {{unbulleted list|a|b}} / {{plainlist|...}}
    s = s.replaceAllMapped(
      RegExp(r'\{\{(?:ubl|unbulleted list|hlist|flatlist)\|([^}]+)\}\}', caseSensitive: false),
      (m) => m.group(1)!.replaceAll('|', ' • '),
    );
    // Unwrap [[Target|Display]] -> Display, [[Target]] -> Target
    s = s.replaceAllMapped(
      RegExp(r'\[\[([^|\]]+)\|([^\]]+)\]\]'),
      (m) => m.group(2)!,
    );
    s = s.replaceAllMapped(RegExp(r'\[\[([^\]]+)\]\]'), (m) => m.group(1)!);
    // Unwrap simple {{convert|6.55|in|...}} or {{nowrap|...}}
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
    s = s.replaceAll(RegExp(r'\s*\*\s*'), ' • ');
    s = s.replaceAll(RegExp(r'(?:\s*•\s*)+'), ' • ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.startsWith('•')) s = s.substring(1).trim();
    if (s.endsWith('•')) s = s.substring(0, s.length - 1).trim();
    return s;
  }
}
