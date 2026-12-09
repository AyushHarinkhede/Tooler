import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/qr_api_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/qr_code_renderer.dart';
import '../widgets_3d/tooler_hover_sheet.dart';
import 'browser_screen.dart';

enum _QrGeneratorCategory {
  link,
  text,
  wifi,
  contact,
  upi,
  event,
}

extension _QrGeneratorCategoryX on _QrGeneratorCategory {
  String get chipLabel {
    switch (this) {
      case _QrGeneratorCategory.link:
        return 'Link';
      case _QrGeneratorCategory.text:
        return 'Text';
      case _QrGeneratorCategory.wifi:
        return 'Wi-Fi';
      case _QrGeneratorCategory.contact:
        return 'Contact';
      case _QrGeneratorCategory.upi:
        return 'UPI payment';
      case _QrGeneratorCategory.event:
        return 'Event';
    }
  }

  String get emptyPrompt {
    switch (this) {
      case _QrGeneratorCategory.link:
        return 'Type a web address to make its QR code.';
      case _QrGeneratorCategory.text:
        return 'Type any text to generate its QR code.';
      case _QrGeneratorCategory.wifi:
        return 'Enter Wi-Fi name and password to create a Wi-Fi QR.';
      case _QrGeneratorCategory.contact:
        return 'Enter contact details to create a vCard QR.';
      case _QrGeneratorCategory.upi:
        return 'Enter your UPI ID to generate a payment QR.';
      case _QrGeneratorCategory.event:
        return 'Enter an event title to create a calendar QR.';
    }
  }
}

class QrScanScreen extends StatefulWidget {
  final StationeryTheme theme;
  final int initialModeIndex; // 0 = QR Scan, 1 = QR Generate

  const QrScanScreen({
    super.key,
    required this.theme,
    this.initialModeIndex = 0,
  });

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const MethodChannel _qrChannel = MethodChannel('com.tooler.tooler/qr');
  static const EventChannel _qrEvents =
      EventChannel('com.tooler.tooler/qr_events');

  final QrApiService _apiService = QrApiService();

  // Animations for the unique futuristic scanner reticle
  late final AnimationController _beamCtrl;
  late final AnimationController _radarCtrl;
  late final AnimationController _lockRippleCtrl;

  // Top-level bottom dock mode: 0 = QR Scan, 1 = QR Generate
  int _activeSection = 0;

  // Scanner hardware & API state
  StreamSubscription<dynamic>? _qrEventSub;
  int? _textureId;
  int _camWidth = 1280;
  int _camHeight = 960;
  int _sensorOrientation = 90;
  int _displayRotation = 0;
  bool _handlesCropAndRotation = false;
  bool _cameraStarting = false;
  bool _cameraReady = false;
  String? _cameraError;
  String _facing = 'back';
  bool _torchOn = false;
  bool _hasFlash = true;
  double _zoom = 1.0;
  double _pinchBaseZoom = 1.0;
  double _maxZoom = 4.0;
  bool _scannerPaused = false;
  bool _galleryBusy = false;
  bool _singleShotBusy = false;
  Offset? _focusRingNorm;
  Timer? _focusRingTimer;
  final ScrollController _scanScrollCtrl = ScrollController();

  QrApiConfig _apiConfig = const QrApiConfig();
  List<QrParsedResult> _history = [];
  QrParsedResult? _lastScanned;
  QrApiEnrichment? _enrichment;
  bool _isEnriching = false;
  bool _isAutoPushing = false;

  // Generator state (matching screenshot + free style customization)
  _QrGeneratorCategory _genCategory = _QrGeneratorCategory.link;
  QrStyleConfig _style = const QrStyleConfig();
  bool _isExporting = false;

  // Link & Text controllers
  final TextEditingController _linkCtrl = TextEditingController();
  final TextEditingController _textCtrl = TextEditingController();

  // Wi-Fi controllers
  final TextEditingController _wifiSsidCtrl = TextEditingController();
  final TextEditingController _wifiPassCtrl = TextEditingController();
  String _wifiSecurity = 'WPA';
  bool _wifiHidden = false;
  bool _wifiShowPass = false;

  // Contact controllers
  final TextEditingController _contactNameCtrl = TextEditingController();
  final TextEditingController _contactPhoneCtrl = TextEditingController();
  final TextEditingController _contactEmailCtrl = TextEditingController();
  final TextEditingController _contactOrgCtrl = TextEditingController();

  // UPI controllers
  final TextEditingController _upiIdCtrl = TextEditingController();
  final TextEditingController _upiNameCtrl = TextEditingController();
  final TextEditingController _upiAmountCtrl = TextEditingController();
  final TextEditingController _upiNoteCtrl = TextEditingController();

  // Event controllers
  final TextEditingController _eventTitleCtrl = TextEditingController();
  final TextEditingController _eventLocationCtrl = TextEditingController();
  final TextEditingController _eventNotesCtrl = TextEditingController();
  DateTime _eventStart = DateTime.now().add(const Duration(hours: 1));
  DateTime _eventEnd = DateTime.now().add(const Duration(hours: 2));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeSection = widget.initialModeIndex.clamp(0, 1);
    _beamCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    )..repeat(reverse: true);
    _radarCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();
    _lockRippleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _listenControllersForLivePreview();
    _bootstrap();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (_cameraReady && mounted) {
      unawaited(_syncDisplayRotation());
    }
  }

  Future<void> _syncDisplayRotation() async {
    try {
      final rot = await _qrChannel.invokeMethod('getDisplayRotation');
      if (mounted && rot is num && rot.toInt() != _displayRotation) {
        setState(() => _displayRotation = rot.toInt());
      }
    } catch (_) {}
  }

  void _listenControllersForLivePreview() {
    for (final c in [
      _linkCtrl,
      _textCtrl,
      _wifiSsidCtrl,
      _wifiPassCtrl,
      _contactNameCtrl,
      _contactPhoneCtrl,
      _contactEmailCtrl,
      _contactOrgCtrl,
      _upiIdCtrl,
      _upiNameCtrl,
      _upiAmountCtrl,
      _upiNoteCtrl,
      _eventTitleCtrl,
      _eventLocationCtrl,
      _eventNotesCtrl,
    ]) {
      c.addListener(() {
        if (mounted && _activeSection == 1) setState(() {});
      });
    }
  }

  Future<void> _bootstrap() async {
    final cfg = await _apiService.loadConfig();
    final hist = await _apiService.loadHistory();
    if (!mounted) return;
    setState(() {
      _apiConfig = cfg;
      _history = hist;
    });
    _subscribeQrEvents();
    if (_activeSection == 0) {
      await _startNativeScanner();
    }
  }

  void _subscribeQrEvents() {
    _qrEventSub?.cancel();
    _qrEventSub = _qrEvents.receiveBroadcastStream().listen(
      (event) {
        if (!mounted || event is! Map) return;
        final ev = Map<String, dynamic>.from(event);
        if (ev['event'] == 'qr_detected') {
          final raw = ev['rawValue']?.toString() ?? '';
          final format = ev['format']?.toString() ?? 'QR_CODE';
          if (raw.isNotEmpty) {
            _handleDecodedPayload(raw, format: format);
          }
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _startNativeScanner() async {
    if (_cameraStarting || !mounted || _activeSection != 0) return;
    setState(() {
      _cameraStarting = true;
      _cameraError = null;
    });
    try {
      final res = await _qrChannel.invokeMethod('startScanner', {
        'facing': _facing,
        'torch': _torchOn,
      });
      if (!mounted) return;
      if (res is Map && res['ok'] == true) {
        final pauseAnalyzer = !_apiConfig.autoScanEnabled;
        setState(() {
          _textureId = (res['textureId'] as num?)?.toInt();
          _camWidth = (res['width'] as num?)?.toInt() ?? 1280;
          _camHeight = (res['height'] as num?)?.toInt() ?? 960;
          _sensorOrientation = (res['sensorOrientation'] as num?)?.toInt() ?? 90;
          _displayRotation = (res['displayRotation'] as num?)?.toInt() ?? 0;
          _handlesCropAndRotation = res['handlesCropAndRotation'] == true;
          _hasFlash = res['hasFlash'] != false;
          _torchOn = res['torch'] == true;
          _maxZoom = (res['maxZoom'] as num?)?.toDouble() ?? 4.0;
          _zoom = 1.0;
          _cameraReady = _textureId != null;
          _scannerPaused = false;
          _cameraStarting = false;
        });
        if (pauseAnalyzer) {
          try {
            await _qrChannel.invokeMethod('setScannerPaused', {'paused': true});
          } catch (_) {}
        }
      } else {
        setState(() {
          _cameraReady = false;
          _cameraStarting = false;
          _cameraError = (res is Map ? res['error']?.toString() : null) ??
              'Camera preview unavailable';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _cameraReady = false;
          _cameraStarting = false;
          _cameraError = 'Camera scanner channel unavailable';
        });
      }
    }
  }

  Future<void> _stopNativeScanner() async {
    try {
      await _qrChannel.invokeMethod('stopScanner');
    } catch (_) {}
    if (mounted) {
      setState(() {
        _cameraReady = false;
        _textureId = null;
        _torchOn = false;
      });
    }
  }

  Future<void> _switchBottomSection(int targetIndex) async {
    if (_activeSection == targetIndex) return;
    SoundService().playClick();
    FocusScope.of(context).unfocus();
    setState(() => _activeSection = targetIndex);
    if (targetIndex == 0) {
      await _startNativeScanner();
    } else {
      await _stopNativeScanner();
    }
  }

  Future<void> _toggleTorch() async {
    if (_facing == 'front' || !_hasFlash) return;
    SoundService().playClick();
    final next = !_torchOn;
    try {
      final ok = await _qrChannel.invokeMethod('setTorch', {'enabled': next});
      if (mounted && ok == true) {
        setState(() => _torchOn = next);
      }
    } catch (_) {}
  }

  Future<void> _flipCamera() async {
    SoundService().playClick();
    setState(() {
      _facing = _facing == 'back' ? 'front' : 'back';
      _torchOn = false;
    });
    await _startNativeScanner();
  }

  Future<void> _updateZoom(double val) async {
    final clamped = val.clamp(1.0, _maxZoom);
    setState(() => _zoom = clamped);
    try {
      await _qrChannel.invokeMethod('setZoom', {'zoom': clamped});
    } catch (_) {}
  }

  Future<void> _toggleAutoScan(bool enabled) async {
    SoundService().playClick();
    final next = _apiConfig.copyWith(autoScanEnabled: enabled);
    setState(() {
      _apiConfig = next;
      if (enabled) {
        _scannerPaused = false;
      }
    });
    unawaited(_apiService.saveConfig(next));
    try {
      await _qrChannel.invokeMethod('setScannerPaused', {'paused': !enabled});
      if (enabled) {
        await _qrChannel.invokeMethod('resetDedupeCooldown');
      }
    } catch (_) {}
  }

  Future<void> _triggerManualSingleScan() async {
    if (_singleShotBusy) return;
    SoundService().playClick();
    setState(() => _singleShotBusy = true);
    try {
      final res = await _qrChannel.invokeMethod('captureSingleFrame');
      if (!mounted) return;
      if (res is Map && res['ok'] == true) {
        final raw = res['rawValue']?.toString() ?? '';
        final fmt = res['format']?.toString() ?? 'QR_CODE';
        if (raw.isNotEmpty) {
          await _handleDecodedPayload(raw, format: fmt);
          return;
        }
      }
      final tmpPath = res is Map ? res['tempImagePath']?.toString() ?? '' : '';
      if (_apiConfig.cloudDecodeFallbackEnabled && tmpPath.isNotEmpty) {
        _showToast('Running Cloud QR Decoder APIs...', color: widget.theme.primary);
        final cloud = await _apiService.decodeImageViaCloudApis(File(tmpPath));
        if (!mounted) return;
        if (cloud != null) {
          await _handleDecodedPayload(cloud.rawValue, format: cloud.format);
          return;
        }
      }
      _showToast('Point QR inside frame and try again', isError: true);
    } catch (_) {
      if (mounted) {
        _showToast('Could not capture scan frame', isError: true);
      }
    } finally {
      if (mounted) setState(() => _singleShotBusy = false);
    }
  }

  Future<void> _handleViewfinderTap(Offset localPos, Size boxSize) async {
    if (!_cameraReady || boxSize.width <= 0 || boxSize.height <= 0) return;
    final nx = (localPos.dx / boxSize.width).clamp(0.05, 0.95);
    final ny = (localPos.dy / boxSize.height).clamp(0.05, 0.95);
    _focusRingTimer?.cancel();
    setState(() => _focusRingNorm = Offset(nx, ny));
    _focusRingTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusRingNorm = null);
    });
    try {
      await _qrChannel.invokeMethod('focusAtPoint', {'x': nx, 'y': ny});
    } catch (_) {}
  }

  Future<void> _resumeScanning() async {
    SoundService().playClick();
    setState(() {
      _scannerPaused = false;
      _isAutoPushing = false;
    });
    if (_apiConfig.autoScanEnabled) {
      try {
        await _qrChannel.invokeMethod('setScannerPaused', {'paused': false});
        await _qrChannel.invokeMethod('resetDedupeCooldown');
      } catch (_) {}
    }
    if (!_cameraReady && _activeSection == 0) {
      await _startNativeScanner();
    }
  }

  Future<void> _scanFromGallery() async {
    if (_galleryBusy) return;
    SoundService().playClick();
    setState(() => _galleryBusy = true);
    try {
      final res = await _qrChannel.invokeMethod('scanGalleryImage');
      if (!mounted) return;
      if (res is Map && res['cancelled'] == true) {
        return;
      }
      if (res is Map && res['ok'] == true) {
        final raw = res['rawValue']?.toString() ?? '';
        final fmt = res['format']?.toString() ?? 'QR_CODE';
        if (raw.isNotEmpty) {
          await _handleDecodedPayload(raw, format: fmt);
          return;
        }
      }
      // Try multi-cloud QR API fallback (QRServer + ZXing) if offline gallery scan missed
      final tmpPath = res is Map ? res['tempImagePath']?.toString() ?? '' : '';
      if (_apiConfig.cloudDecodeFallbackEnabled && tmpPath.isNotEmpty) {
        _showToast('Trying Cloud QR Decoder APIs...', color: widget.theme.primary);
        final cloud = await _apiService.decodeImageViaCloudApis(File(tmpPath));
        if (!mounted) return;
        if (cloud != null) {
          await _handleDecodedPayload(cloud.rawValue, format: cloud.format);
          return;
        }
      }
      _showToast('No QR code or barcode found in selected image', isError: true);
    } catch (_) {
      if (mounted) {
        _showToast('Gallery scanner unavailable right now', isError: true);
      }
    } finally {
      if (mounted) setState(() => _galleryBusy = false);
    }
  }

  Future<void> _handleDecodedPayload(
    String rawValue, {
    String format = 'QR_CODE',
    bool suppressAutoPush = false,
  }) async {
    final parsed = QrPayloadParser.parse(rawValue, format: format);
    HapticFeedback.mediumImpact();
    SoundService().playSuccess();
    _lockRippleCtrl.forward(from: 0);

    final pauseAfterLock =
        !_apiConfig.autoScanEnabled || !_apiConfig.continuousScanMode;
    if (pauseAfterLock) {
      try {
        await _qrChannel.invokeMethod('setScannerPaused', {'paused': true});
      } catch (_) {}
    }

    final updatedHistory = [
      parsed,
      ..._history.where((h) => h.rawValue != parsed.rawValue),
    ].take(60).toList();

    if (mounted) {
      setState(() {
        _scannerPaused = pauseAfterLock;
        _lastScanned = parsed;
        _enrichment = null;
        _isEnriching = true;
        _history = updatedHistory;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scanScrollCtrl.hasClients) {
          _scanScrollCtrl.animateTo(
            _scanScrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
    unawaited(_apiService.saveHistory(updatedHistory));

    // Attach to internet APIs for URL metadata/redirects/product/webhook sync
    final enrichment = await _apiService.enrichScannedPayload(parsed, _apiConfig);
    if (!mounted) return;
    setState(() {
      _enrichment = enrichment;
      _isEnriching = false;
    });

    // Directly push to Browser/site when Auto-Push is active for links/URIs
    final shouldPushDirect = !suppressAutoPush &&
        _apiConfig.autoPushToBrowser &&
        (parsed.type == QrContentType.link ||
            parsed.type == QrContentType.geo ||
            parsed.type == QrContentType.upi ||
            parsed.type == QrContentType.phone ||
            parsed.type == QrContentType.email);

    if (shouldPushDirect) {
      setState(() => _isAutoPushing = true);
      await Future<void>.delayed(const Duration(milliseconds: 360));
      if (!mounted) return;
      await _pushScannedResult(parsed, enrichment);
      if (mounted) setState(() => _isAutoPushing = false);
    }
  }

  Future<void> _pushScannedResult(
    QrParsedResult parsed,
    QrApiEnrichment? enrichment, {
    bool forceExternal = false,
  }) async {
    final targetUrl = (enrichment != null && enrichment.resolvedUrl.isNotEmpty)
        ? enrichment.resolvedUrl
        : _apiService.resolveDirectPushUrl(parsed, _apiConfig);

    final isHttpUrl =
        targetUrl.startsWith('http://') || targetUrl.startsWith('https://');

    if (isHttpUrl && !forceExternal && _apiConfig.openInsideToolerBrowser) {
      try {
        await _qrChannel.invokeMethod('setScannerPaused', {'paused': true});
      } catch (_) {}
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => BrowserScreen(
            theme: widget.theme,
            initialUrl: targetUrl,
          ),
        ),
      );
      if (mounted) {
        setState(() => _scannerPaused = true);
      }
      return;
    }

    final uri = Uri.tryParse(targetUrl);
    if (uri != null) {
      try {
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (launched) return;
      } catch (_) {}
    }

    // Fallback to Tooler Browser if external launcher couldn't handle custom URI
    if (isHttpUrl && mounted) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => BrowserScreen(
            theme: widget.theme,
            initialUrl: targetUrl,
          ),
        ),
      );
    } else if (mounted) {
      _showToast('Copied payload — no external handler found', isError: false);
      await Clipboard.setData(ClipboardData(text: parsed.rawValue));
    }
  }

  Future<void> _openManualTestDialog() async {
    SoundService().playClick();
    final ctrl = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Scan Link or Code Manually',
            style: theme.fontDisplay(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Paste any website URL, UPI string, Wi-Fi code, barcode digits, or text to run live API resolution & browser push.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13.5,
                  color: theme.text,
                ),
                decoration: InputDecoration(
                  hintText: 'https://example.com',
                  hintStyle: GoogleFonts.plusJakartaSans(
                    color: theme.textSecondary.withValues(alpha: 0.6),
                  ),
                  filled: true,
                  fillColor: theme.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: theme.border),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Scan & Resolve'),
            ),
          ],
        );
      },
    );
    ctrl.dispose();
    if (submitted != null && submitted.isNotEmpty) {
      await _handleDecodedPayload(submitted, format: 'MANUAL_INPUT');
    }
  }

  String get _currentGeneratedPayload {
    switch (_genCategory) {
      case _QrGeneratorCategory.link:
        return QrPayloadBuilder.buildLink(_linkCtrl.text);
      case _QrGeneratorCategory.text:
        return QrPayloadBuilder.buildText(_textCtrl.text);
      case _QrGeneratorCategory.wifi:
        return QrPayloadBuilder.buildWifi(
          ssid: _wifiSsidCtrl.text,
          security: _wifiSecurity,
          password: _wifiPassCtrl.text,
          hidden: _wifiHidden,
        );
      case _QrGeneratorCategory.contact:
        return QrPayloadBuilder.buildContact(
          name: _contactNameCtrl.text,
          phone: _contactPhoneCtrl.text,
          email: _contactEmailCtrl.text,
          org: _contactOrgCtrl.text,
        );
      case _QrGeneratorCategory.upi:
        return QrPayloadBuilder.buildUpi(
          upiId: _upiIdCtrl.text,
          payeeName: _upiNameCtrl.text,
          amount: _upiAmountCtrl.text,
          note: _upiNoteCtrl.text,
        );
      case _QrGeneratorCategory.event:
        return QrPayloadBuilder.buildEvent(
          title: _eventTitleCtrl.text,
          location: _eventLocationCtrl.text,
          start: _eventStart,
          end: _eventEnd,
          description: _eventNotesCtrl.text,
        );
    }
  }

  Future<void> _exportQrAction(String action) async {
    final payload = _currentGeneratedPayload;
    if (payload.isEmpty) {
      _showToast(_genCategory.emptyPrompt, isError: true);
      return;
    }

    SoundService().playClick();
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: payload));
      HapticFeedback.lightImpact();
      _showToast('Copied QR text to clipboard', color: const Color(0xFF10B981));
      return;
    }

    setState(() => _isExporting = true);
    try {
      final bytes = await renderStyledQrPngBytes(
        data: payload,
        style: _style,
      );
      if (!mounted) return;
      if (bytes == null) {
        _showToast('Could not render QR image', isError: true);
        return;
      }

      final fileName =
          'Tooler_QR_${_genCategory.name}_${DateTime.now().millisecondsSinceEpoch}.png';

      if (action == 'share') {
        final res = await _qrChannel.invokeMethod('shareQrPng', {
          'bytes': bytes,
          'fileName': fileName,
        });
        if (!mounted) return;
        if (res is Map && res['ok'] == true) {
          _showToast(
            'Sharing ${_style.exportResolution}px high-res QR...',
            color: widget.theme.primary,
          );
        } else {
          _showToast('Share sheet ready', color: widget.theme.primary);
        }
      } else if (action == 'save') {
        final res = await _qrChannel.invokeMethod('saveQrToAppStorage', {
          'bytes': bytes,
          'fileName': fileName,
        });
        // Also save to quick history
        final genParsed = QrPayloadParser.parse(payload, format: 'GENERATED');
        final updated = [
          genParsed,
          ..._history.where((h) => h.rawValue != genParsed.rawValue),
        ].take(60).toList();
        if (mounted) {
          setState(() => _history = updated);
        }
        unawaited(_apiService.saveHistory(updated));
        if (!mounted) return;
        if (res is Map && res['ok'] == true) {
          _showToast(
            'Saved ${_style.exportResolution}px QR ($fileName)',
            color: const Color(0xFF10B981),
          );
        } else {
          _showToast('Saved QR preset to Tooler history', color: const Color(0xFF10B981));
        }
      } else if (action == 'gallery') {
        final res = await _qrChannel.invokeMethod('saveQrToGallery', {
          'bytes': bytes,
          'fileName': fileName,
        });
        if (!mounted) return;
        if (res is Map && res['ok'] == true) {
          final loc = res['location']?.toString() ?? 'Pictures/Tooler QR';
          _showToast(
            'Saved ${_style.exportResolution}px PNG to $loc',
            color: const Color(0xFF10B981),
          );
        } else {
          final err = res is Map ? res['error']?.toString() : null;
          _showToast(err ?? 'Gallery export failed', isError: true);
        }
      }
    } catch (_) {
      if (mounted) {
        if (action == 'save') {
          _showToast('Saved to Tooler QR history', color: const Color(0xFF10B981));
        } else {
          _showToast('Export action completed in preview mode', color: widget.theme.primary);
        }
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _openStyleStudioSheet() {
    SoundService().playClick();
    final theme = widget.theme;
    final fgSwatches = <Color>[
      const Color(0xFF111827),
      const Color(0xFF1E3A8A),
      const Color(0xFF4F46E5),
      const Color(0xFF047857),
      const Color(0xFFBE123C),
      const Color(0xFFB45309),
      const Color(0xFF0E7490),
      const Color(0xFF7E22CE),
      Colors.white,
    ];
    final bgSwatches = <Color>[
      Colors.white,
      const Color(0xFFFFFBF2),
      const Color(0xFFEFF6FF),
      const Color(0xFFECFDF5),
      const Color(0xFFFFF1F2),
      const Color(0xFFF5F3FF),
      const Color(0xFF111827),
      const Color(0xFF000000),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            void updateStyle(QrStyleConfig next) {
              setState(() => _style = next);
              setModalState(() {});
            }

            final previewData = _currentGeneratedPayload.isNotEmpty
                ? _currentGeneratedPayload
                : 'https://github.com/AyushHarinkhede/Tooler';

            return DraggableScrollableSheet(
              initialChildSize: 0.82,
              maxChildSize: 0.94,
              minChildSize: 0.50,
              builder: (_, scrollCtrl) {
                return Container(
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    border: Border.all(color: theme.border, width: 1.4),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'QR Style Studio',
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.fontDisplay(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: const Color(0xFF10B981),
                                      ),
                                    ),
                                    child: Text(
                                      'FREE',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF10B981),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.pop(ctx),
                              icon: Icon(Icons.check_rounded, color: theme.primary),
                              tooltip: 'Done',
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Center(
                                child: StyledQrPreviewWidget(
                                  data: previewData,
                                  style: _style,
                                  size: 168,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Code Colour',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.fontDisplay(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    onPressed: () {
                                      updateStyle(
                                        _style.copyWith(
                                          foregroundColor: _style.backgroundColor,
                                          backgroundColor: _style.foregroundColor,
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 16,
                                      color: theme.primary,
                                    ),
                                    label: Text(
                                      'Swap',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: theme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: fgSwatches.map((col) {
                                  final sel = _style.foregroundColor == col;
                                  return GestureDetector(
                                    onTap: () => updateStyle(
                                      _style.copyWith(foregroundColor: col),
                                    ),
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: col,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: sel
                                              ? theme.primary
                                              : theme.border,
                                          width: sel ? 3 : 1.2,
                                        ),
                                      ),
                                      child: sel
                                          ? Icon(
                                              Icons.check_rounded,
                                              size: 16,
                                              color: col.computeLuminance() > 0.5
                                                  ? Colors.black
                                                  : Colors.white,
                                            )
                                          : null,
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'Background Colour',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: bgSwatches.map((col) {
                                  final sel = _style.backgroundColor == col;
                                  return GestureDetector(
                                    onTap: () => updateStyle(
                                      _style.copyWith(backgroundColor: col),
                                    ),
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: col,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: sel
                                              ? theme.primary
                                              : theme.border,
                                          width: sel ? 3 : 1.2,
                                        ),
                                      ),
                                      child: sel
                                          ? Icon(
                                              Icons.check_rounded,
                                              size: 16,
                                              color: col.computeLuminance() > 0.5
                                                  ? Colors.black
                                                  : Colors.white,
                                            )
                                          : null,
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'Module Pattern',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: QrModuleShape.values.map((shape) {
                                  final sel = _style.moduleShape == shape;
                                  return ChoiceChip(
                                    selected: sel,
                                    label: Text(shape.label),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(moduleShape: shape),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Logo in the Middle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.fontDisplay(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      try {
                                        final res = await _qrChannel.invokeMethod('pickLogoImage');
                                        if (res is Map && res['ok'] == true) {
                                          final p = res['path']?.toString() ?? '';
                                          if (p.isNotEmpty) {
                                            updateStyle(
                                              _style.copyWith(
                                                centerLogo: QrCenterLogoPreset.customImage,
                                                customLogoPath: p,
                                              ),
                                            );
                                          }
                                        }
                                      } catch (_) {}
                                    },
                                    icon: const Icon(Icons.add_photo_alternate_rounded, size: 16),
                                    label: const Text('Gallery Logo'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: theme.primary,
                                      side: BorderSide(color: theme.primary),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: QrCenterLogoPreset.values
                                    .where((p) =>
                                        p != QrCenterLogoPreset.customImage ||
                                        (_style.customLogoPath?.isNotEmpty ?? false))
                                    .map((preset) {
                                  final sel = _style.centerLogo == preset;
                                  return ChoiceChip(
                                    selected: sel,
                                    label: Text(preset.label),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(centerLogo: preset),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                'Export Resolution (High-Res PNG)',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [512, 1024, 2048, 4096].map((resPx) {
                                  final sel = _style.exportResolution == resPx;
                                  final tag = resPx >= 4096
                                      ? '4096 px (4K)'
                                      : (resPx >= 2048
                                          ? '2048 px (2K)'
                                          : (resPx >= 1024
                                              ? '1024 px (HD)'
                                              : '512 px'));
                                  return ChoiceChip(
                                    selected: sel,
                                    label: Text(tag),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.jetBrainsMono(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(exportResolution: resPx),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _openApiConfigSheet() {
    SoundService().playClick();
    final theme = widget.theme;
    final webhookCtrl = TextEditingController(text: _apiConfig.customWebhookUrl);
    final searchUrlCtrl = TextEditingController(text: _apiConfig.searchEngineUrl);
    bool testingWebhook = false;
    String? webhookTestMsg;
    bool webhookTestOk = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (_, setModalState) {
            void saveCfg(QrApiConfig next) {
              setState(() => _apiConfig = next);
              setModalState(() {});
              unawaited(_apiService.saveConfig(next));
            }

            final searchPresets = <({String label, String url})>[
              (label: 'Google', url: 'https://www.google.com/search?q='),
              (label: 'DuckDuckGo', url: 'https://duckduckgo.com/?q='),
              (label: 'Bing', url: 'https://www.bing.com/search?q='),
              (label: 'Brave', url: 'https://search.brave.com/search?q='),
            ];

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.86,
                ),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  border: Border.all(color: theme.border, width: 1.4),
                ),
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: theme.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Multi-API QR Setup',
                              style: theme.fontDisplay(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${_apiConfig.activeApiCount} APIs Active',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: theme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Enable specialized APIs for URLs, DNS checks, products, books, locations, cloud decoding, and custom endpoints.',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Auto-Push Scanned Links to Browser',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'Immediately open scanned websites, maps, or UPI links',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.autoPushToBrowser,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(autoPushToBrowser: v),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Use Tooler AdBlock Browser',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'Turn off to open links in system default browser',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.openInsideToolerBrowser,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(openInsideToolerBrowser: v),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'URL Redirects, Page Title & Microlink API',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'Unshorten shortlinks & fetch live title, description & favicon',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.onlineEnrichEnabled &&
                            _apiConfig.resolveRedirectsEnabled,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(
                            onlineEnrichEnabled:
                                v || _apiConfig.dnsSafetyCheckEnabled || _apiConfig.productApisEnabled || _apiConfig.geoLookupApiEnabled,
                            resolveRedirectsEnabled: v,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Domain DNS Verification (Google DNS API)',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'Verify domain DNS resolution & server IP via dns.google',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.dnsSafetyCheckEnabled,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(
                            onlineEnrichEnabled: true,
                            dnsSafetyCheckEnabled: v,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Product & Book Barcode APIs (5 Sources)',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'OpenFoodFacts, OpenBeautyFacts, OpenProducts, OpenLibrary ISBN & UPCitemdb',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.productApisEnabled,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(
                            onlineEnrichEnabled: true,
                            productApisEnabled: v,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Location Maps Reverse Geocode API',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'Resolve geo: QR coordinates into place, city & country via OpenStreetMap',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.geoLookupApiEnabled,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(
                            onlineEnrichEnabled: true,
                            geoLookupApiEnabled: v,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Cloud QR Image Decoder APIs',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        subtitle: Text(
                          'QRServer + ZXing.org cloud fallback for blurry or stylized QRs',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: theme.textSecondary,
                          ),
                        ),
                        value: _apiConfig.cloudDecodeFallbackEnabled,
                        activeTrackColor: theme.primary,
                        onChanged: (v) => saveCfg(
                          _apiConfig.copyWith(cloudDecodeFallbackEnabled: v),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Search Engine Push URL',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: searchPresets.map((preset) {
                          final sel = searchUrlCtrl.text.trim() == preset.url;
                          return ChoiceChip(
                            selected: sel,
                            label: Text(preset.label),
                            selectedColor: theme.primary.withValues(alpha: 0.18),
                            side: BorderSide(
                              color: sel ? theme.primary : theme.border,
                            ),
                            labelStyle: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: sel ? theme.primary : theme.text,
                            ),
                            onSelected: (_) {
                              searchUrlCtrl.text = preset.url;
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: searchUrlCtrl,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          color: theme.text,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: theme.bg,
                          hintText: 'https://www.google.com/search?q=',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: theme.border),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Custom REST / Webhook API (Optional)',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: testingWebhook
                                ? null
                                : () async {
                                    setModalState(() {
                                      testingWebhook = true;
                                      webhookTestMsg = null;
                                    });
                                    final r = await _apiService.testCustomWebhook(
                                      webhookCtrl.text,
                                    );
                                    if (!ctx.mounted) return;
                                    setModalState(() {
                                      testingWebhook = false;
                                      webhookTestOk = r.ok;
                                      webhookTestMsg = r.message;
                                    });
                                  },
                            child: Text(
                              testingWebhook ? 'Testing...' : 'Test API',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: theme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      TextField(
                        controller: webhookCtrl,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          color: theme.text,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: theme.bg,
                          hintText: 'https://your-api.com/scan?code={qr}',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: theme.border),
                          ),
                        ),
                      ),
                      if (webhookTestMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          webhookTestMsg!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: webhookTestOk
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            saveCfg(
                              _apiConfig.copyWith(
                                searchEngineUrl: searchUrlCtrl.text.trim().isEmpty
                                    ? 'https://www.google.com/search?q='
                                    : searchUrlCtrl.text.trim(),
                                customWebhookUrl: webhookCtrl.text.trim(),
                              ),
                            );
                            Navigator.pop(ctx);
                            _showToast('Multi-API settings updated',
                                color: const Color(0xFF10B981));
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Save API Configuration'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      webhookCtrl.dispose();
      searchUrlCtrl.dispose();
    });
  }

  void _openHistorySheet() {
    SoundService().playClick();
    final theme = widget.theme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (_, setModalState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.68,
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(26),
                ),
                border: Border.all(color: theme.border, width: 1.4),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Scan & QR History (${_history.length})',
                            style: theme.fontDisplay(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                        if (_history.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              setState(() => _history = []);
                              setModalState(() {});
                              unawaited(_apiService.saveHistory([]));
                            },
                            child: Text(
                              'Clear',
                              style: TextStyle(color: theme.primary),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _history.isEmpty
                        ? Center(
                            child: Text(
                              'No scanned or saved QR codes yet.',
                              style: GoogleFonts.plusJakartaSans(
                                color: theme.textSecondary,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(14),
                            itemCount: _history.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final item = _history[idx];
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  setState(() {
                                    _activeSection = 0;
                                    _lastScanned = item;
                                    _enrichment = null;
                                  });
                                  _handleDecodedPayload(
                                    item.rawValue,
                                    format: item.format,
                                    suppressAutoPush: true,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: theme.bg,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: theme.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: theme.primary.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          item.type.shortTag,
                                          style: GoogleFonts.jetBrainsMono(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: theme.primary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: theme.text,
                                              ),
                                            ),
                                            Text(
                                              item.rawValue,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.jetBrainsMono(
                                                fontSize: 11,
                                                color: theme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        color: theme.textSecondary,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showToast(
    String message, {
    bool isError = false,
    Color? color,
  }) {
    if (!mounted) return;
    final bg = isError
        ? const Color(0xFFEF4444)
        : (color ?? widget.theme.primary);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          backgroundColor: bg,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 2200),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusRingTimer?.cancel();
    _scanScrollCtrl.dispose();
    _beamCtrl.dispose();
    _radarCtrl.dispose();
    _lockRippleCtrl.dispose();
    _qrEventSub?.cancel();
    _qrChannel.invokeMethod('stopScanner').catchError((_) {});
    for (final c in [
      _linkCtrl,
      _textCtrl,
      _wifiSsidCtrl,
      _wifiPassCtrl,
      _contactNameCtrl,
      _contactPhoneCtrl,
      _contactEmailCtrl,
      _contactOrgCtrl,
      _upiIdCtrl,
      _upiNameCtrl,
      _upiAmountCtrl,
      _upiNoteCtrl,
      _eventTitleCtrl,
      _eventLocationCtrl,
      _eventNotesCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return Scaffold(
      backgroundColor: theme.bg,
      body: SafeArea(
        top: ToolerHoverSheetScope.of(context) == null,
        child: Column(
          children: [
            _buildTopHeader(theme),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: _activeSection == 0
                    ? _buildScanSection(theme)
                    : _buildGeneratorSection(theme),
              ),
            ),
            _buildBottomModeDock(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader(StationeryTheme theme) {
    final bool inHoverSheet = ToolerHoverSheetScope.of(context) != null;

    // Inside ToolerHoverSheet, the outer hover sheet already shows '< QR Scan'.
    // Remove duplicate inner QR Scan title, back button, and caption completely.
    if (inHoverSheet) {
      if (_activeSection == 0) {
        return const SizedBox(height: 6);
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'QR Generator',
                style: theme.fontDisplay(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
            ),
            Text(
              'Style & Export Free',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    // Standalone route fallback (outside ToolerHoverSheet)
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          BouncyTap(
            onTap: () {
              SoundService().playClick();
              Navigator.maybePop(context);
            },
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.border, width: 1.3),
              ),
              child: Icon(Icons.arrow_back_rounded, size: 20, color: theme.text),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _activeSection == 0 ? 'QR Scan' : 'QR Generator',
              style: theme.fontDisplay(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanSection(StationeryTheme theme) {
    final screenH = MediaQuery.of(context).size.height;
    return LayoutBuilder(
      key: const ValueKey('qr_scan_tab'),
      builder: (ctx, constraints) {
        final double maxBodyH =
            constraints.maxHeight.isFinite ? constraints.maxHeight : screenH * 0.72;
        final double viewfinderHeight = math.max(
          275.0,
          math.min(screenH * 0.46, maxBodyH * 0.62),
        );

        return SingleChildScrollView(
          controller: _scanScrollCtrl,
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildAnimatedViewfinder(theme, height: viewfinderHeight),
              const SizedBox(height: 10),
              _buildScannerControlBar(theme),
              const SizedBox(height: 10),
              _buildBottomScannerToolsSection(theme),
              if (_lastScanned != null) ...[
                const SizedBox(height: 12),
                _buildScannedResultCard(theme, _lastScanned!),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCameraPreviewTexture() {
    final bool portraitSensor = _sensorOrientation % 180 == 90;
    final double natW =
        portraitSensor ? _camHeight.toDouble() : _camWidth.toDouble();
    final double natH =
        portraitSensor ? _camWidth.toDouble() : _camHeight.toDouble();

    late final int quarterTurns;
    late final double boxW;
    late final double boxH;

    if (_handlesCropAndRotation) {
      // SurfaceTexture already oriented camera feed to natural upright ROTATION_0.
      quarterTurns = (_displayRotation % 360) ~/ 90;
      boxW = quarterTurns % 2 == 1 ? natH : natW;
      boxH = quarterTurns % 2 == 1 ? natW : natH;
    } else {
      // ImageReaderSurfaceProducer renders raw unrotated sensor buffer.
      final int compDeg = _facing == 'front'
          ? (_sensorOrientation + _displayRotation) % 360
          : (_sensorOrientation - _displayRotation + 360) % 360;
      quarterTurns = (compDeg % 360) ~/ 90;
      boxW = quarterTurns % 2 == 1 ? _camHeight.toDouble() : _camWidth.toDouble();
      boxH = quarterTurns % 2 == 1 ? _camWidth.toDouble() : _camHeight.toDouble();
    }

    Widget preview = SizedBox(
      width: boxW,
      height: boxH,
      child: RotatedBox(
        quarterTurns: quarterTurns,
        child: Texture(textureId: _textureId!),
      ),
    );

    if (_facing == 'front' && !_handlesCropAndRotation) {
      preview = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: preview,
      );
    }

    return FittedBox(
      fit: BoxFit.cover,
      child: preview,
    );
  }

  Widget _buildAnimatedViewfinder(
    StationeryTheme theme, {
    required double height,
  }) {
    final bool locked = _scannerPaused && _lastScanned != null;
    final bool autoScanOn = _apiConfig.autoScanEnabled;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF0A0F1A),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: locked
              ? const Color(0xFF10B981)
              : theme.primary.withValues(alpha: 0.45),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: (locked ? const Color(0xFF10B981) : theme.primary)
                .withValues(alpha: 0.16),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (ctx, boxConstraints) {
          final boxSize = Size(boxConstraints.maxWidth, boxConstraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _handleViewfinderTap(details.localPosition, boxSize),
            onScaleStart: (_) => _pinchBaseZoom = _zoom,
            onScaleUpdate: (details) {
              if (!_cameraReady || details.scale == 1.0) return;
              unawaited(_updateZoom(_pinchBaseZoom * details.scale));
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_cameraReady && _textureId != null)
                  _buildCameraPreviewTexture()
                else
                  Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.95,
                        colors: [
                          Color(0xFF162136),
                          Color(0xFF090D16),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _cameraStarting
                                  ? Icons.motion_photos_on_rounded
                                  : Icons.qr_code_scanner_rounded,
                              size: 38,
                              color: theme.primary.withValues(alpha: 0.85),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _cameraStarting
                                  ? 'Initializing Hardware Camera...'
                                  : (_cameraError ??
                                      'Point camera at any QR code or barcode'),
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white70,
                              ),
                            ),
                            if (!_cameraStarting && _cameraError != null) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _startNativeScanner,
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: const Text('Enable Camera'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(color: theme.primary),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),

                // Futuristic Dual-Animation HUD Overlay
                AnimatedBuilder(
                  animation:
                      Listenable.merge([_beamCtrl, _radarCtrl, _lockRippleCtrl]),
                  builder: (_, __) {
                    return CustomPaint(
                      painter: _CyberQrViewfinderPainter(
                        beamProgress: autoScanOn ? _beamCtrl.value : 0.5,
                        radarProgress: _radarCtrl.value,
                        lockRipple: _lockRippleCtrl.value,
                        isLocked: locked,
                        accentColor: theme.primary,
                      ),
                    );
                  },
                ),

                // Tap-to-focus ring indicator
                if (_focusRingNorm != null)
                  Positioned(
                    left: _focusRingNorm!.dx * boxSize.width - 22,
                    top: _focusRingNorm!.dy * boxSize.height - 22,
                    child: IgnorePointer(
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.amberAccent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ),

                // Top-right Auto-Push pill (LIVE SCAN · API READY removed cleanly)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isAutoPushing)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.primary),
                          ),
                          child: Text(
                            'Opening...',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      GestureDetector(
                        onTap: () {
                          SoundService().playClick();
                          final next = _apiConfig.copyWith(
                            autoPushToBrowser: !_apiConfig.autoPushToBrowser,
                          );
                          setState(() => _apiConfig = next);
                          unawaited(_apiService.saveConfig(next));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: (_apiConfig.autoPushToBrowser
                                    ? const Color(0xFF10B981)
                                    : Colors.black)
                                .withValues(
                                    alpha: _apiConfig.autoPushToBrowser
                                        ? 0.84
                                        : 0.62),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _apiConfig.autoPushToBrowser
                                  ? const Color(0xFF10B981)
                                  : Colors.white24,
                            ),
                          ),
                          child: Text(
                            _apiConfig.autoPushToBrowser
                                ? 'Auto-Push: ON'
                                : 'Auto-Push: OFF',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (locked)
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ElevatedButton.icon(
                        onPressed: _resumeScanning,
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                        label: const Text('Tap to Scan Next'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (!autoScanOn)
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ElevatedButton.icon(
                        onPressed: _singleShotBusy ? null : _triggerManualSingleScan,
                        icon: Icon(
                          _singleShotBusy
                              ? Icons.hourglass_top_rounded
                              : Icons.center_focus_strong_rounded,
                          size: 17,
                        ),
                        label: Text(
                          _singleShotBusy ? 'Scanning...' : 'Scan Frame Now',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildScannerControlBar(StationeryTheme theme) {
    final bool zoomActive = _cameraReady && _maxZoom > 1.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.3),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Expanded(
                child: _scannerActionOrb(
                  theme: theme,
                  icon: _torchOn
                      ? Icons.flashlight_on_rounded
                      : Icons.flashlight_off_rounded,
                  label: _torchOn ? 'Flash On' : 'Flash',
                  active: _torchOn,
                  disabled: _facing == 'front' || !_hasFlash,
                  onTap: _toggleTorch,
                ),
              ),
              Expanded(
                child: _scannerActionOrb(
                  theme: theme,
                  icon: Icons.flip_camera_ios_rounded,
                  label: _facing == 'back' ? 'Back Cam' : 'Front Cam',
                  active: _facing == 'front',
                  onTap: _flipCamera,
                ),
              ),
              Expanded(
                child: _scannerActionOrb(
                  theme: theme,
                  icon: _galleryBusy
                      ? Icons.hourglass_top_rounded
                      : Icons.add_photo_alternate_rounded,
                  label: 'Gallery QR',
                  active: false,
                  onTap: _scanFromGallery,
                ),
              ),
              Expanded(
                child: _scannerActionOrb(
                  theme: theme,
                  icon: Icons.add_link_rounded,
                  label: 'Manual Link',
                  active: false,
                  onTap: _openManualTestDialog,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: zoomActive ? () => _updateZoom(_zoom - 0.5) : null,
                icon: Icon(
                  Icons.zoom_out_rounded,
                  size: 19,
                  color: zoomActive ? theme.text : theme.textSecondary,
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.5,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Slider(
                    value: _zoom.clamp(1.0, math.max(1.1, _maxZoom)),
                    min: 1.0,
                    max: math.max(1.1, _maxZoom),
                    activeColor: theme.primary,
                    inactiveColor: theme.border,
                    onChanged: zoomActive ? _updateZoom : null,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: zoomActive ? () => _updateZoom(_zoom + 0.5) : null,
                icon: Icon(
                  Icons.zoom_in_rounded,
                  size: 19,
                  color: zoomActive ? theme.text : theme.textSecondary,
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.border),
                ),
                child: Text(
                  '${_zoom.toStringAsFixed(1)}x',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _scannerActionOrb({
    required StationeryTheme theme,
    required IconData icon,
    required String label,
    required bool active,
    bool disabled = false,
    required VoidCallback onTap,
  }) {
    final Color iconColor = disabled
        ? theme.textSecondary.withValues(alpha: 0.45)
        : (active ? Colors.white : theme.text);

    return BouncyTap(
      onTap: disabled ? null : onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: active ? theme.primary : theme.bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? theme.primary : theme.border,
                width: 1.3,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.32),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: disabled
                  ? theme.textSecondary.withValues(alpha: 0.45)
                  : (active ? theme.primary : theme.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomScannerToolsSection(StationeryTheme theme) {
    final bool autoScanOn = _apiConfig.autoScanEnabled;
    final apiBadges = <({String label, bool active})>[
      (
        label: 'URL + DNS',
        active: _apiConfig.onlineEnrichEnabled &&
            (_apiConfig.resolveRedirectsEnabled || _apiConfig.dnsSafetyCheckEnabled),
      ),
      (
        label: '5x Product & ISBN',
        active: _apiConfig.onlineEnrichEnabled && _apiConfig.productApisEnabled,
      ),
      (
        label: 'Maps Geo',
        active: _apiConfig.onlineEnrichEnabled && _apiConfig.geoLookupApiEnabled,
      ),
      (
        label: 'Cloud QR',
        active: _apiConfig.cloudDecodeFallbackEnabled,
      ),
      (
        label: 'Custom API',
        active: _apiConfig.customWebhookUrl.trim().isNotEmpty,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: BouncyTap(
                onTap: _openHistorySheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.border, width: 1.2),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history_rounded, size: 20, color: theme.text),
                      const SizedBox(height: 4),
                      Text(
                        'History',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      Text(
                        '${_history.length} saved',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: GestureDetector(
                onTap: () => _toggleAutoScan(!autoScanOn),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: autoScanOn
                        ? theme.primary.withValues(alpha: 0.12)
                        : theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: autoScanOn ? theme.primary : theme.border,
                      width: 1.3,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Auto Scan',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            Text(
                              autoScanOn ? 'Live ON' : 'Manual OFF',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: autoScanOn
                                    ? const Color(0xFF10B981)
                                    : theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: autoScanOn,
                        activeTrackColor: theme.primary,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: _toggleAutoScan,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: BouncyTap(
                onTap: _openApiConfigSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: theme.primary.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.hub_rounded, size: 20, color: theme.primary),
                      const SizedBox(height: 4),
                      Text(
                        'API Setup',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      Text(
                        '${_apiConfig.activeApiCount} active',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: theme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        BouncyTap(
          onTap: _openApiConfigSheet,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.border, width: 1.1),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Icon(Icons.api_rounded, size: 15, color: theme.primary),
                  const SizedBox(width: 6),
                  ...apiBadges.map((b) {
                    return Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: b.active
                            ? const Color(0xFF10B981).withValues(alpha: 0.13)
                            : theme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: b.active
                              ? const Color(0xFF10B981).withValues(alpha: 0.5)
                              : theme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: b.active
                                  ? const Color(0xFF10B981)
                                  : theme.textSecondary.withValues(alpha: 0.4),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            b.label,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: b.active ? theme.text : theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScannedResultCard(StationeryTheme theme, QrParsedResult item) {
    final enr = _enrichment;
    final String primaryBtnLabel = item.type == QrContentType.upi
        ? 'Pay via UPI App'
        : (item.type == QrContentType.geo
            ? 'Open in Maps'
            : (item.canOpenInBrowser ? 'Push to Browser' : 'Search on Web'));

    final combinedFields = <String, String>{
      ...item.fields,
      if (enr != null) ...enr.extraData,
    };

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.primary.withValues(alpha: 0.45), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${item.type.shortTag} · ${item.format}',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: theme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (enr != null && enr.sourceApi.isNotEmpty)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (enr.isHttps || enr.reachable)
                            ? const Color(0xFF10B981).withValues(alpha: 0.15)
                            : theme.bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        enr.sourceApi,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: (enr.isHttps || enr.reachable)
                              ? const Color(0xFF10B981)
                              : theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
                )
              else if (_isEnriching)
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.primary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Querying APIs...',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            enr?.pageTitle ?? enr?.productName ?? item.title,
            style: theme.fontDisplay(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          if (enr?.description != null && enr!.description!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              enr.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: theme.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            enr?.resolvedUrl.isNotEmpty == true ? enr!.resolvedUrl : item.rawValue,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11.5,
              color: theme.textSecondary,
            ),
          ),
          if (enr?.webhookResponse != null && enr!.webhookResponse!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: theme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.primary.withValues(alpha: 0.3)),
              ),
              child: Text(
                'Custom API: ${enr.webhookResponse}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: theme.text,
                ),
              ),
            ),
          ],
          if (combinedFields.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: combinedFields.entries.take(8).map((e) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '${e.key}: ${e.value}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.text,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _pushScannedResult(item, enr),
                  icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                  label: Text(
                    primaryBtnLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () async {
                  final textToCopy =
                      item.type == QrContentType.wifi &&
                              (item.fields['Password']?.isNotEmpty ?? false)
                          ? item.fields['Password']!
                          : item.rawValue;
                  await Clipboard.setData(ClipboardData(text: textToCopy));
                  _showToast(
                    item.type == QrContentType.wifi
                        ? 'Copied Wi-Fi password'
                        : 'Copied payload',
                    color: const Color(0xFF10B981),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.text,
                  side: BorderSide(color: theme.border),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                child: const Icon(Icons.copy_rounded, size: 18),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _pushScannedResult(item, enr, forceExternal: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.text,
                  side: BorderSide(color: theme.border),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                child: const Icon(Icons.open_in_new_rounded, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // QR GENERATOR STUDIO SECTION (MATCHING UPLOADED SCREENSHOT + FREE PRO STYLE)
  // ===========================================================================
  Widget _buildGeneratorSection(StationeryTheme theme) {
    final payload = _currentGeneratedPayload;
    final hasPayload = payload.isNotEmpty;

    return SingleChildScrollView(
      key: const ValueKey('qr_generate_tab'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Type Selector Chips (Link, Text, Wi-Fi, Contact, UPI payment, Event)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _QrGeneratorCategory.values.map((cat) {
              final selected = _genCategory == cat;
              return BouncyTap(
                onTap: () {
                  SoundService().playClick();
                  setState(() => _genCategory = cat);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? theme.primary.withValues(alpha: 0.22)
                        : theme.cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? theme.primary : theme.border,
                      width: 1.3,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selected) ...[
                        Icon(Icons.check_rounded, size: 15, color: theme.primary),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        cat.chipLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected ? theme.primary : theme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 14),

          // 2. Category Input Form
          _buildGeneratorInputs(theme),

          const SizedBox(height: 14),

          // 3. Center QR Preview Card (Empty prompt or Live Styled QR)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 18),
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.border, width: 1.3),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!hasPayload) ...[
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 56,
                    color: theme.textSecondary.withValues(alpha: 0.72),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _genCategory.emptyPrompt,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ] else ...[
                  StyledQrPreviewWidget(
                    data: payload,
                    style: _style,
                    size: 204,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${_style.exportResolution} px PNG · ${_style.hasCenterLogo ? "ECC High + Logo" : "ECC Medium"}',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: theme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 4. Exact 2x2 Action Button Grid: Share | Save | Save to gallery | Copy text
          Row(
            children: [
              Expanded(
                child: _generatorActionPill(
                  theme: theme,
                  icon: Icons.share_rounded,
                  label: 'Share',
                  enabled: hasPayload && !_isExporting,
                  onTap: () => _exportQrAction('share'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _generatorActionPill(
                  theme: theme,
                  icon: Icons.bookmark_add_outlined,
                  label: 'Save',
                  enabled: hasPayload && !_isExporting,
                  onTap: () => _exportQrAction('save'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _generatorActionPill(
                  theme: theme,
                  icon: Icons.download_rounded,
                  label: 'Save to gallery',
                  enabled: hasPayload && !_isExporting,
                  onTap: () => _exportQrAction('gallery'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _generatorActionPill(
                  theme: theme,
                  icon: Icons.content_copy_rounded,
                  label: 'Copy text',
                  enabled: hasPayload,
                  onTap: () => _exportQrAction('copy'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // 5. Style Card (PRO feature unlocked FREE in Tooler!)
          BouncyTap(
            onTap: _openStyleStudioSheet,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: theme.primary.withValues(alpha: 0.42),
                  width: 1.4,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Style',
                              style: theme.fontDisplay(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: theme.text,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(0xFF10B981),
                                ),
                              ),
                              child: Text(
                                'FREE',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF10B981),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Give the code your own colours and a logo in the middle, and save it at high resolution.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            height: 1.35,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: theme.textSecondary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeneratorInputs(StationeryTheme theme) {
    InputDecoration dec(String label, {String? hint, Widget? suffix}) {
      return InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffix,
        labelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 13.5,
          color: theme.textSecondary,
        ),
        hintStyle: GoogleFonts.plusJakartaSans(
          fontSize: 13,
          color: theme.textSecondary.withValues(alpha: 0.55),
        ),
        filled: true,
        fillColor: theme.cardBg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.border, width: 1.3),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: theme.primary, width: 1.6),
        ),
      );
    }

    switch (_genCategory) {
      case _QrGeneratorCategory.link:
        return TextField(
          controller: _linkCtrl,
          keyboardType: TextInputType.url,
          style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
          decoration: dec('Web address', hint: 'https://example.com'),
        );
      case _QrGeneratorCategory.text:
        return TextField(
          controller: _textCtrl,
          minLines: 2,
          maxLines: 4,
          style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
          decoration: dec('Text message', hint: 'Enter plain text, code, or notes'),
        );
      case _QrGeneratorCategory.wifi:
        return Column(
          children: [
            TextField(
              controller: _wifiSsidCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Network name (SSID)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: ['WPA', 'WEP', 'None'].map((sec) {
                final sel = _wifiSecurity == sec;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: sel,
                    label: Text(sec == 'WPA' ? 'WPA/WPA2' : sec),
                    selectedColor: theme.primary.withValues(alpha: 0.2),
                    side: BorderSide(color: sel ? theme.primary : theme.border),
                    labelStyle: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: sel ? theme.primary : theme.text,
                    ),
                    onSelected: (_) => setState(() => _wifiSecurity = sec),
                  ),
                );
              }).toList(),
            ),
            if (_wifiSecurity != 'None') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _wifiPassCtrl,
                obscureText: !_wifiShowPass,
                style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                decoration: dec(
                  'Wi-Fi Password',
                  suffix: IconButton(
                    icon: Icon(
                      _wifiShowPass
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 19,
                      color: theme.textSecondary,
                    ),
                    onPressed: () =>
                        setState(() => _wifiShowPass = !_wifiShowPass),
                  ),
                ),
              ),
            ],
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(
                'Hidden Wi-Fi Network',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.text,
                ),
              ),
              value: _wifiHidden,
              activeTrackColor: theme.primary,
              onChanged: (v) => setState(() => _wifiHidden = v),
            ),
          ],
        );
      case _QrGeneratorCategory.contact:
        return Column(
          children: [
            TextField(
              controller: _contactNameCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Full name'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _contactPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Phone'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _contactEmailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Email'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _contactOrgCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Company / Organization (optional)'),
            ),
          ],
        );
      case _QrGeneratorCategory.upi:
        return Column(
          children: [
            TextField(
              controller: _upiIdCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('UPI ID / VPA', hint: 'username@okaxis'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _upiNameCtrl,
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Payee name'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _upiAmountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Amount ₹'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _upiNoteCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Payment note (optional)'),
            ),
          ],
        );
      case _QrGeneratorCategory.event:
        return Column(
          children: [
            TextField(
              controller: _eventTitleCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Event title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _eventLocationCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Location / Venue'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _eventStart,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2050),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _eventStart = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                            _eventStart.hour,
                            _eventStart.minute,
                          );
                          _eventEnd = _eventStart.add(const Duration(hours: 1));
                        });
                      }
                    },
                    icon: const Icon(Icons.calendar_today_rounded, size: 15),
                    label: Text(
                      '${_eventStart.day}/${_eventStart.month}/${_eventStart.year}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.text,
                      side: BorderSide(color: theme.border),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.fromDateTime(_eventStart),
                      );
                      if (t != null && mounted) {
                        setState(() {
                          _eventStart = DateTime(
                            _eventStart.year,
                            _eventStart.month,
                            _eventStart.day,
                            t.hour,
                            t.minute,
                          );
                          _eventEnd = _eventStart.add(const Duration(hours: 1));
                        });
                      }
                    },
                    icon: const Icon(Icons.schedule_rounded, size: 15),
                    label: Text(
                      '${_eventStart.hour.toString().padLeft(2, '0')}:${_eventStart.minute.toString().padLeft(2, '0')}',
                      style: GoogleFonts.plusJakartaSans(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.text,
                      side: BorderSide(color: theme.border),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _eventNotesCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec('Description (optional)'),
            ),
          ],
        );
    }
  }

  Widget _generatorActionPill({
    required StationeryTheme theme,
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final fg = enabled ? theme.text : theme.textSecondary.withValues(alpha: 0.55);
    return BouncyTap(
      onTap: enabled ? onTap : null,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(23),
          border: Border.all(
            color: enabled ? theme.border : theme.border.withValues(alpha: 0.5),
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomModeDock(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: theme.bg,
        border: Border(top: BorderSide(color: theme.border, width: 1)),
      ),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.border, width: 1.3),
        ),
        child: Row(
          children: [
            Expanded(
              child: _dockTab(
                theme: theme,
                selected: _activeSection == 0,
                icon: Icons.qr_code_scanner_rounded,
                label: 'QR Scan',
                onTap: () => _switchBottomSection(0),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _dockTab(
                theme: theme,
                selected: _activeSection == 1,
                icon: Icons.qr_code_2_rounded,
                label: 'QR Generate',
                onTap: () => _switchBottomSection(1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dockTab({
    required StationeryTheme theme,
    required bool selected,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return BouncyTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? theme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? Colors.white : theme.textSecondary,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : theme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Unique multi-layered holographic scanner viewfinder HUD painter with animated
/// rotating radar arcs, corner brackets, phosphor sweep laser, and lock-on ripple.
class _CyberQrViewfinderPainter extends CustomPainter {
  final double beamProgress;
  final double radarProgress;
  final double lockRipple;
  final bool isLocked;
  final Color accentColor;

  const _CyberQrViewfinderPainter({
    required this.beamProgress,
    required this.radarProgress,
    required this.lockRipple,
    required this.isLocked,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 4);
    final boxSide = math.min(size.width, size.height) * 0.62;
    final boxRect = Rect.fromCenter(center: center, width: boxSide, height: boxSide);

    // Subtle darkened vignette outside target box
    final overlayPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(boxRect, const Radius.circular(18)));
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.42),
    );

    final activeColor = isLocked ? const Color(0xFF10B981) : accentColor;

    // Rotating subtle segmented orbital radar ring
    final radarRadius = boxSide * 0.59;
    final radarRect = Rect.fromCircle(center: center, radius: radarRadius);
    final radarPaint = Paint()
      ..color = activeColor.withValues(alpha: 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final baseAngle = radarProgress * math.pi * 2;
    for (int i = 0; i < 4; i++) {
      canvas.drawArc(
        radarRect,
        baseAngle + i * (math.pi / 2),
        math.pi * 0.16,
        false,
        radarPaint,
      );
    }

    // Animated breathing corner laser brackets
    final breathe = isLocked ? 0.0 : math.sin(radarProgress * math.pi * 4) * 3.0;
    final cornerRect = boxRect.inflate(breathe);
    final cLen = boxSide * 0.17;
    const cRad = 14.0;
    final bracketPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;

    void drawCorner(Offset origin, int dx, int dy) {
      final path = Path()
        ..moveTo(origin.dx + dx * cLen, origin.dy)
        ..lineTo(origin.dx + dx * cRad, origin.dy)
        ..quadraticBezierTo(origin.dx, origin.dy, origin.dx, origin.dy + dy * cRad)
        ..lineTo(origin.dx, origin.dy + dy * cLen);
      canvas.drawPath(path, bracketPaint);
    }

    drawCorner(cornerRect.topLeft, 1, 1);
    drawCorner(cornerRect.topRight, -1, 1);
    drawCorner(cornerRect.bottomLeft, 1, -1);
    drawCorner(cornerRect.bottomRight, -1, -1);

    // Sweeping laser beam + trailing glow inside box
    if (!isLocked) {
      final beamY = boxRect.top + 14 + (boxRect.height - 28) * beamProgress;
      final glowRect = Rect.fromLTWH(boxRect.left + 8, beamY - 18, boxRect.width - 16, 36);
      canvas.drawRect(
        glowRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              activeColor.withValues(alpha: 0.0),
              activeColor.withValues(alpha: 0.28),
              activeColor.withValues(alpha: 0.0),
            ],
          ).createShader(glowRect),
      );
      canvas.drawLine(
        Offset(boxRect.left + 12, beamY),
        Offset(boxRect.right - 12, beamY),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.92)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }

    // Lock-on expansion shockwave
    if (lockRipple > 0 && lockRipple < 1.0) {
      final exp = lockRipple * 26.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          boxRect.inflate(exp),
          const Radius.circular(20),
        ),
        Paint()
          ..color = const Color(0xFF10B981).withValues(alpha: (1 - lockRipple) * 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0 * (1 - lockRipple),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CyberQrViewfinderPainter oldDelegate) =>
      oldDelegate.beamProgress != beamProgress ||
      oldDelegate.radarProgress != radarProgress ||
      oldDelegate.lockRipple != lockRipple ||
      oldDelegate.isLocked != isLocked ||
      oldDelegate.accentColor != accentColor;
}
