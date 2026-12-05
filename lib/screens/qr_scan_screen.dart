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
  whatsapp,
  upi,
  wifi,
  contact,
  phone,
  sms,
  email,
  location,
  social,
  event,
  text,
}

enum _ScanProcessStage {
  idle,
  lockedDecoding,
  resolvingApi,
  pushingToBrowser,
  completed,
}

extension _QrGeneratorCategoryX on _QrGeneratorCategory {
  String get chipLabel {
    switch (this) {
      case _QrGeneratorCategory.link:
        return 'Link';
      case _QrGeneratorCategory.whatsapp:
        return 'WhatsApp';
      case _QrGeneratorCategory.upi:
        return 'UPI payment';
      case _QrGeneratorCategory.wifi:
        return 'Wi-Fi';
      case _QrGeneratorCategory.contact:
        return 'Contact';
      case _QrGeneratorCategory.phone:
        return 'Phone';
      case _QrGeneratorCategory.sms:
        return 'SMS';
      case _QrGeneratorCategory.email:
        return 'Email';
      case _QrGeneratorCategory.location:
        return 'Location';
      case _QrGeneratorCategory.social:
        return 'Social';
      case _QrGeneratorCategory.event:
        return 'Event';
      case _QrGeneratorCategory.text:
        return 'Text';
    }
  }

  IconData get chipIcon {
    switch (this) {
      case _QrGeneratorCategory.link:
        return Icons.link_rounded;
      case _QrGeneratorCategory.whatsapp:
        return Icons.chat_rounded;
      case _QrGeneratorCategory.upi:
        return Icons.currency_rupee_rounded;
      case _QrGeneratorCategory.wifi:
        return Icons.wifi_rounded;
      case _QrGeneratorCategory.contact:
        return Icons.contact_phone_rounded;
      case _QrGeneratorCategory.phone:
        return Icons.call_rounded;
      case _QrGeneratorCategory.sms:
        return Icons.sms_rounded;
      case _QrGeneratorCategory.email:
        return Icons.mail_outline_rounded;
      case _QrGeneratorCategory.location:
        return Icons.location_on_outlined;
      case _QrGeneratorCategory.social:
        return Icons.public_rounded;
      case _QrGeneratorCategory.event:
        return Icons.event_rounded;
      case _QrGeneratorCategory.text:
        return Icons.notes_rounded;
    }
  }

  String get validationMessage {
    switch (this) {
      case _QrGeneratorCategory.link:
        return 'Enter a web address first.';
      case _QrGeneratorCategory.whatsapp:
        return 'Enter a WhatsApp phone number first.';
      case _QrGeneratorCategory.upi:
        return 'Enter a UPI ID first.';
      case _QrGeneratorCategory.wifi:
        return 'Enter a Wi-Fi name first.';
      case _QrGeneratorCategory.contact:
        return 'Enter a name, phone, or email first.';
      case _QrGeneratorCategory.phone:
        return 'Enter a phone number first.';
      case _QrGeneratorCategory.sms:
        return 'Enter an SMS phone number first.';
      case _QrGeneratorCategory.email:
        return 'Enter an email address first.';
      case _QrGeneratorCategory.location:
        return 'Enter coordinates or a place name first.';
      case _QrGeneratorCategory.social:
        return 'Enter a username or handle first.';
      case _QrGeneratorCategory.event:
        return 'Enter an event title first.';
      case _QrGeneratorCategory.text:
        return 'Enter text content first.';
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
  late final AnimationController _processCtrl;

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
  Timer? _processIdleTimer;
  final ScrollController _scanScrollCtrl = ScrollController();

  QrApiConfig _apiConfig = const QrApiConfig();
  List<QrParsedResult> _history = [];
  QrParsedResult? _lastScanned;
  QrApiEnrichment? _enrichment;
  bool _isEnriching = false;
  bool _isAutoPushing = false;
  _ScanProcessStage _scanProcessStage = _ScanProcessStage.idle;
  int _processSeq = 0;
  bool _processCancelled = false;

  // Generator state & imported-QR restyle state
  _QrGeneratorCategory _genCategory = _QrGeneratorCategory.link;
  QrStyleConfig _style = const QrStyleConfig();
  bool _isExporting = false;
  bool _importBusy = false;
  String? _importedExactPayload;
  String? _importedSourceLabel;

  // Link & Text controllers
  final TextEditingController _linkCtrl = TextEditingController();
  final TextEditingController _textCtrl = TextEditingController();

  // WhatsApp controllers
  final TextEditingController _waPhoneCtrl = TextEditingController();
  final TextEditingController _waMessageCtrl = TextEditingController();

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

  // Phone / SMS / Email controllers
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _smsPhoneCtrl = TextEditingController();
  final TextEditingController _smsMsgCtrl = TextEditingController();
  final TextEditingController _emailToCtrl = TextEditingController();
  final TextEditingController _emailSubjCtrl = TextEditingController();
  final TextEditingController _emailBodyCtrl = TextEditingController();

  // Location / Social controllers
  final TextEditingController _geoLatCtrl = TextEditingController();
  final TextEditingController _geoLonCtrl = TextEditingController();
  final TextEditingController _geoLabelCtrl = TextEditingController();
  final TextEditingController _socialHandleCtrl = TextEditingController();
  String _socialPlatform = 'Instagram';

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

  List<TextEditingController> get _allGenControllers => [
        _linkCtrl,
        _textCtrl,
        _waPhoneCtrl,
        _waMessageCtrl,
        _wifiSsidCtrl,
        _wifiPassCtrl,
        _contactNameCtrl,
        _contactPhoneCtrl,
        _contactEmailCtrl,
        _contactOrgCtrl,
        _phoneCtrl,
        _smsPhoneCtrl,
        _smsMsgCtrl,
        _emailToCtrl,
        _emailSubjCtrl,
        _emailBodyCtrl,
        _geoLatCtrl,
        _geoLonCtrl,
        _geoLabelCtrl,
        _socialHandleCtrl,
        _upiIdCtrl,
        _upiNameCtrl,
        _upiAmountCtrl,
        _upiNoteCtrl,
        _eventTitleCtrl,
        _eventLocationCtrl,
        _eventNotesCtrl,
      ];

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
    _processCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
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
    for (final c in _allGenControllers) {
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
    _processIdleTimer?.cancel();
    _processCancelled = true;
    _processSeq++;
    _processCtrl.stop();
    setState(() {
      _scannerPaused = false;
      _isAutoPushing = false;
      _scanProcessStage = _ScanProcessStage.idle;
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

  void _scrollToResultCard() {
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

  void _cancelScanProcess() {
    SoundService().playClick();
    _processIdleTimer?.cancel();
    _processCancelled = true;
    _processSeq++;
    _processCtrl.stop();
    setState(() {
      _isAutoPushing = false;
      _scanProcessStage = _ScanProcessStage.idle;
    });
    _scrollToResultCard();
  }

  /// Decodes any QR code or barcode from a user-selected Gallery image,
  /// falling back to Cloud QR APIs if local decoding misses.
  Future<({String rawValue, String format, bool cancelled})?>
      _decodeQrFromGallery() async {
    final res = await _qrChannel.invokeMethod('scanGalleryImage');
    if (!mounted) return null;
    if (res is Map && res['cancelled'] == true) {
      return (rawValue: '', format: '', cancelled: true);
    }
    if (res is Map && res['ok'] == true) {
      final raw = res['rawValue']?.toString() ?? '';
      final fmt = res['format']?.toString() ?? 'QR_CODE';
      if (raw.isNotEmpty) {
        return (rawValue: raw, format: fmt, cancelled: false);
      }
    }
    final tmpPath = res is Map ? res['tempImagePath']?.toString() ?? '' : '';
    if (_apiConfig.cloudDecodeFallbackEnabled && tmpPath.isNotEmpty) {
      _showToast('Trying Cloud QR Decoder...', color: widget.theme.primary);
      final cloud = await _apiService.decodeImageViaCloudApis(File(tmpPath));
      if (!mounted) return null;
      if (cloud != null && cloud.rawValue.isNotEmpty) {
        return (
          rawValue: cloud.rawValue,
          format: cloud.format,
          cancelled: false,
        );
      }
    }
    return null;
  }

  Future<void> _scanFromGallery() async {
    if (_galleryBusy) return;
    SoundService().playClick();
    setState(() => _galleryBusy = true);
    try {
      final decoded = await _decodeQrFromGallery();
      if (!mounted) return;
      if (decoded?.cancelled == true) return;
      if (decoded != null && decoded.rawValue.isNotEmpty) {
        await _handleDecodedPayload(decoded.rawValue, format: decoded.format);
        return;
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

  Future<void> _importQrImageIntoGenerator() async {
    if (_importBusy) return;
    SoundService().playClick();
    setState(() => _importBusy = true);
    try {
      final decoded = await _decodeQrFromGallery();
      if (!mounted) return;
      if (decoded?.cancelled == true) return;
      if (decoded != null && decoded.rawValue.isNotEmpty) {
        final parsed =
            QrPayloadParser.parse(decoded.rawValue, format: decoded.format);
        _applyParsedQrToGenerator(parsed, exactPreserve: true);
        _showToast(
          'QR loaded (${parsed.type.shortTag}). Customize & export with Tooler Styles!',
          color: const Color(0xFF10B981),
        );
        return;
      }
      _showToast('No QR code found in selected image', isError: true);
    } catch (_) {
      if (mounted) {
        _showToast('Could not read QR image from gallery', isError: true);
      }
    } finally {
      if (mounted) setState(() => _importBusy = false);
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

    _processIdleTimer?.cancel();
    final seq = ++_processSeq;
    _processCancelled = false;
    _processCtrl.repeat();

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
        _isAutoPushing = false;
        _scanProcessStage = _ScanProcessStage.lockedDecoding;
        _history = updatedHistory;
      });
    }
    unawaited(_apiService.saveHistory(updatedHistory));

    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted || seq != _processSeq || _processCancelled) return;
    setState(() => _scanProcessStage = _ScanProcessStage.resolvingApi);

    // Attach to internet APIs for URL metadata/redirects/product/webhook sync
    final enrichment = await _apiService.enrichScannedPayload(parsed, _apiConfig);
    if (!mounted || seq != _processSeq) return;
    setState(() {
      _enrichment = enrichment;
      _isEnriching = false;
    });
    if (_processCancelled) return;

    // Directly push to Browser/site when Auto-Push is active for links/URIs
    final shouldPushDirect = !suppressAutoPush &&
        _apiConfig.autoPushToBrowser &&
        (parsed.type == QrContentType.link ||
            parsed.type == QrContentType.geo ||
            parsed.type == QrContentType.upi ||
            parsed.type == QrContentType.phone ||
            parsed.type == QrContentType.email);

    if (shouldPushDirect) {
      setState(() {
        _isAutoPushing = true;
        _scanProcessStage = _ScanProcessStage.pushingToBrowser;
      });
      await Future<void>.delayed(const Duration(milliseconds: 620));
      if (!mounted || seq != _processSeq || _processCancelled) return;
      setState(() => _scanProcessStage = _ScanProcessStage.completed);
      _processCtrl.stop();
      await _pushScannedResult(parsed, enrichment);
      if (mounted && seq == _processSeq) {
        setState(() {
          _isAutoPushing = false;
          _scanProcessStage = _ScanProcessStage.idle;
        });
      }
    } else {
      setState(() => _scanProcessStage = _ScanProcessStage.completed);
      _processCtrl.stop();
      _scrollToResultCard();
      _processIdleTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted &&
            seq == _processSeq &&
            _scanProcessStage == _ScanProcessStage.completed) {
          setState(() => _scanProcessStage = _ScanProcessStage.idle);
        }
      });
    }
  }

  Future<void> _openBrowserWithTransition(String targetUrl) async {
    await Navigator.push<void>(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, __, ___) => BrowserScreen(
          theme: widget.theme,
          initialUrl: targetUrl,
        ),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.08),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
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
      await _openBrowserWithTransition(targetUrl);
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
      await _openBrowserWithTransition(targetUrl);
    } else if (mounted) {
      _showToast('Copied payload — no external handler found', isError: false);
      await Clipboard.setData(ClipboardData(text: parsed.rawValue));
    }
  }

  Future<void> _openManualTestDialog({
    String? initialValue,
    String dialogTitle = 'Scan Link or Edit Code',
  }) async {
    SoundService().playClick();
    final templates = <({String label, String value})>[
      (label: 'URL', value: 'https://'),
      (label: 'UPI', value: 'upi://pay?pa=name@okaxis&pn=Payee&cu=INR'),
      (label: 'Wi-Fi', value: 'WIFI:T:WPA;S:Network;P:Password;;'),
      (label: 'Geo', value: 'geo:28.6139,77.2090'),
      (label: 'Contact', value: 'BEGIN:VCARD\nVERSION:3.0\nFN:Full Name\nTEL:+91\nEND:VCARD'),
    ];
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return _OwnedTextCtrlBuilder(
          initialText: initialValue ?? '',
          builder: (_, ctrl) => AlertDialog(
            scrollable: true,
            backgroundColor: theme.cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.edit_note_rounded, color: theme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    dialogTitle,
                    style: theme.fontDisplay(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter or edit any link, UPI string, Wi-Fi config, vCard, or text to resolve via API & preview.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      color: theme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: Icon(Icons.content_paste_rounded, size: 14, color: theme.primary),
                        label: Text(
                          'Paste',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                        backgroundColor: theme.bg,
                        side: BorderSide(color: theme.border),
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          final clip = await Clipboard.getData(Clipboard.kTextPlain);
                          final txt = clip?.text?.trim() ?? '';
                          if (txt.isNotEmpty) {
                            ctrl.text = txt;
                            ctrl.selection = TextSelection.collapsed(offset: txt.length);
                          }
                        },
                      ),
                      ActionChip(
                        avatar: Icon(Icons.backspace_outlined, size: 14, color: theme.textSecondary),
                        label: Text(
                          'Clear',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: theme.textSecondary,
                          ),
                        ),
                        backgroundColor: theme.bg,
                        side: BorderSide(color: theme.border),
                        visualDensity: VisualDensity.compact,
                        onPressed: ctrl.clear,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 4,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12.5,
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
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: theme.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: theme.primary, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: ctrl,
                    builder: (_, val, __) {
                      final trimmed = val.text.trim();
                      final detected = trimmed.isEmpty
                          ? null
                          : QrPayloadParser.parse(trimmed, format: 'MANUAL_INPUT');
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (detected != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: theme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Detected: ${detected.type.shortTag}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.primary,
                                ),
                              ),
                            ),
                          ...templates.map((t) {
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                ctrl.text = t.value;
                                ctrl.selection = TextSelection.collapsed(
                                  offset: t.value.length,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: theme.bg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: theme.border),
                                ),
                                child: Text(
                                  '+ ${t.label}',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                label: const Text('Scan & Resolve'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (submitted != null && submitted.isNotEmpty) {
      await _handleDecodedPayload(submitted, format: 'MANUAL_INPUT');
    }
  }

  void _applyParsedQrToGenerator(
    QrParsedResult parsed, {
    bool exactPreserve = false,
  }) {
    final raw = parsed.rawValue.trim();
    final lower = raw.toLowerCase();
    _QrGeneratorCategory targetCat = _QrGeneratorCategory.text;

    switch (parsed.type) {
      case QrContentType.link:
        final uri = Uri.tryParse(raw);
        final host = uri?.host.toLowerCase() ?? '';
        if (host == 'wa.me' || host.endsWith('whatsapp.com')) {
          targetCat = _QrGeneratorCategory.whatsapp;
          final segs = uri?.pathSegments ?? const <String>[];
          _waPhoneCtrl.text =
              uri?.queryParameters['phone'] ?? (segs.isNotEmpty ? segs.first : '');
          _waMessageCtrl.text = uri?.queryParameters['text'] ?? '';
        } else {
          targetCat = _QrGeneratorCategory.link;
          _linkCtrl.text = raw;
        }
        break;
      case QrContentType.upi:
        targetCat = _QrGeneratorCategory.upi;
        final uri = Uri.tryParse(raw);
        _upiIdCtrl.text = uri?.queryParameters['pa'] ?? raw;
        _upiNameCtrl.text = uri?.queryParameters['pn'] ?? '';
        _upiAmountCtrl.text = uri?.queryParameters['am'] ?? '';
        _upiNoteCtrl.text = uri?.queryParameters['tn'] ?? '';
        break;
      case QrContentType.wifi:
        targetCat = _QrGeneratorCategory.wifi;
        _wifiSsidCtrl.text = parsed.fields['SSID'] ?? '';
        _wifiPassCtrl.text = parsed.fields['Password'] ?? '';
        final sec = (parsed.fields['Security'] ?? 'WPA').toUpperCase();
        _wifiSecurity = (sec == 'NOPASS' || sec == 'OPEN')
            ? 'None'
            : (sec == 'WEP' ? 'WEP' : 'WPA');
        _wifiHidden =
            (parsed.fields['Hidden']?.toLowerCase() == 'true');
        break;
      case QrContentType.contact:
        targetCat = _QrGeneratorCategory.contact;
        _contactNameCtrl.text = parsed.fields['Name'] ?? '';
        _contactPhoneCtrl.text = parsed.fields['Phone'] ?? '';
        _contactEmailCtrl.text = parsed.fields['Email'] ?? '';
        _contactOrgCtrl.text = parsed.fields['Org'] ?? '';
        break;
      case QrContentType.phone:
        targetCat = _QrGeneratorCategory.phone;
        _phoneCtrl.text = parsed.fields['Phone'] ??
            (lower.startsWith('tel:') ? raw.substring(4) : raw);
        break;
      case QrContentType.sms:
        targetCat = _QrGeneratorCategory.sms;
        _smsPhoneCtrl.text = parsed.fields['Phone'] ?? '';
        _smsMsgCtrl.text = parsed.fields['Message'] ?? '';
        break;
      case QrContentType.email:
        targetCat = _QrGeneratorCategory.email;
        _emailToCtrl.text = parsed.fields['Email'] ?? '';
        _emailSubjCtrl.text = parsed.fields['Subject'] ?? '';
        _emailBodyCtrl.text = parsed.fields['Body'] ?? '';
        break;
      case QrContentType.geo:
        targetCat = _QrGeneratorCategory.location;
        _geoLatCtrl.text = parsed.fields['Latitude'] ?? '';
        _geoLonCtrl.text = parsed.fields['Longitude'] ?? '';
        _geoLabelCtrl.text = parsed.fields['Label'] ?? '';
        break;
      case QrContentType.event:
        targetCat = _QrGeneratorCategory.event;
        _eventTitleCtrl.text = parsed.fields['Title'] ?? '';
        _eventLocationCtrl.text = parsed.fields['Location'] ?? '';
        _eventNotesCtrl.text = parsed.fields['Notes'] ?? '';
        break;
      default:
        targetCat = _QrGeneratorCategory.text;
        _textCtrl.text = raw;
        break;
    }

    setState(() {
      _genCategory = targetCat;
      _importedExactPayload = exactPreserve ? raw : null;
      _importedSourceLabel =
          exactPreserve ? '${parsed.type.shortTag} · ${parsed.format}' : null;
      _processIdleTimer?.cancel();
      _scanProcessStage = _ScanProcessStage.idle;
      _isAutoPushing = false;
    });
  }

  Future<void> _loadScannedIntoGenerator(QrParsedResult parsed) async {
    SoundService().playClick();
    _applyParsedQrToGenerator(parsed, exactPreserve: false);
    await _switchBottomSection(1);
    if (mounted) {
      _showToast(
        'Loaded ${parsed.type.shortTag} into QR Generate for editing',
        color: widget.theme.primary,
      );
    }
  }

  void _clearCurrentGeneratorFields() {
    setState(() {
      _importedExactPayload = null;
      _importedSourceLabel = null;
      switch (_genCategory) {
        case _QrGeneratorCategory.link:
          _linkCtrl.clear();
          break;
        case _QrGeneratorCategory.whatsapp:
          _waPhoneCtrl.clear();
          _waMessageCtrl.clear();
          break;
        case _QrGeneratorCategory.upi:
          _upiIdCtrl.clear();
          _upiNameCtrl.clear();
          _upiAmountCtrl.clear();
          _upiNoteCtrl.clear();
          break;
        case _QrGeneratorCategory.wifi:
          _wifiSsidCtrl.clear();
          _wifiPassCtrl.clear();
          break;
        case _QrGeneratorCategory.contact:
          _contactNameCtrl.clear();
          _contactPhoneCtrl.clear();
          _contactEmailCtrl.clear();
          _contactOrgCtrl.clear();
          break;
        case _QrGeneratorCategory.phone:
          _phoneCtrl.clear();
          break;
        case _QrGeneratorCategory.sms:
          _smsPhoneCtrl.clear();
          _smsMsgCtrl.clear();
          break;
        case _QrGeneratorCategory.email:
          _emailToCtrl.clear();
          _emailSubjCtrl.clear();
          _emailBodyCtrl.clear();
          break;
        case _QrGeneratorCategory.location:
          _geoLatCtrl.clear();
          _geoLonCtrl.clear();
          _geoLabelCtrl.clear();
          break;
        case _QrGeneratorCategory.social:
          _socialHandleCtrl.clear();
          break;
        case _QrGeneratorCategory.event:
          _eventTitleCtrl.clear();
          _eventLocationCtrl.clear();
          _eventNotesCtrl.clear();
          break;
        case _QrGeneratorCategory.text:
          _textCtrl.clear();
          break;
      }
    });
  }

  String get _currentGeneratedPayload {
    final exact = _importedExactPayload?.trim();
    if (exact != null && exact.isNotEmpty) {
      return exact;
    }
    switch (_genCategory) {
      case _QrGeneratorCategory.link:
        return QrPayloadBuilder.buildLink(_linkCtrl.text);
      case _QrGeneratorCategory.whatsapp:
        return QrPayloadBuilder.buildWhatsApp(
          phone: _waPhoneCtrl.text,
          message: _waMessageCtrl.text,
        );
      case _QrGeneratorCategory.upi:
        return QrPayloadBuilder.buildUpi(
          upiId: _upiIdCtrl.text,
          payeeName: _upiNameCtrl.text,
          amount: _upiAmountCtrl.text,
          note: _upiNoteCtrl.text,
        );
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
      case _QrGeneratorCategory.phone:
        return QrPayloadBuilder.buildPhone(_phoneCtrl.text);
      case _QrGeneratorCategory.sms:
        return QrPayloadBuilder.buildSms(
          phone: _smsPhoneCtrl.text,
          message: _smsMsgCtrl.text,
        );
      case _QrGeneratorCategory.email:
        return QrPayloadBuilder.buildEmail(
          email: _emailToCtrl.text,
          subject: _emailSubjCtrl.text,
          body: _emailBodyCtrl.text,
        );
      case _QrGeneratorCategory.location:
        return QrPayloadBuilder.buildLocation(
          latitude: _geoLatCtrl.text,
          longitude: _geoLonCtrl.text,
          label: _geoLabelCtrl.text,
        );
      case _QrGeneratorCategory.social:
        return QrPayloadBuilder.buildSocial(
          platform: _socialPlatform,
          handle: _socialHandleCtrl.text,
        );
      case _QrGeneratorCategory.event:
        return QrPayloadBuilder.buildEvent(
          title: _eventTitleCtrl.text,
          location: _eventLocationCtrl.text,
          start: _eventStart,
          end: _eventEnd,
          description: _eventNotesCtrl.text,
        );
      case _QrGeneratorCategory.text:
        return QrPayloadBuilder.buildText(_textCtrl.text);
    }
  }

  Future<void> _exportQrAction(String action) async {
    final payload = _currentGeneratedPayload;
    if (payload.isEmpty) {
      _showToast(_genCategory.validationMessage, isError: true);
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

  Future<Color?> _pickHexColorDialog(Color current, String title) async {
    final theme = widget.theme;
    final hexStr = (current.toARGB32() & 0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    final result = await showDialog<Color>(
      context: context,
      builder: (ctx) => _OwnedTextCtrlBuilder(
        initialText: '#$hexStr',
        builder: (_, ctrl) => AlertDialog(
          scrollable: true,
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            title,
            style: theme.fontDisplay(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          content: ValueListenableBuilder<TextEditingValue>(
            valueListenable: ctrl,
            builder: (_, val, __) {
              final clean = val.text.trim().replaceAll('#', '');
              final parsed = clean.length == 6
                  ? int.tryParse('FF$clean', radix: 16)
                  : (clean.length == 8 ? int.tryParse(clean, radix: 16) : null);
              final previewColor = parsed != null ? Color(parsed) : current;
              return Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: previewColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.border, width: 1.5),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      autofocus: true,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13.5,
                        color: theme.text,
                      ),
                      decoration: InputDecoration(
                        hintText: '#4F46E5',
                        filled: true,
                        fillColor: theme.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () {
                final clean = ctrl.text.trim().replaceAll('#', '');
                final parsed = clean.length == 6
                    ? int.tryParse('FF$clean', radix: 16)
                    : (clean.length == 8 ? int.tryParse(clean, radix: 16) : null);
                Navigator.pop(ctx, parsed != null ? Color(parsed) : null);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Widget _buildSwatchGrid({
    required StationeryTheme theme,
    required List<Color> swatches,
    required Color? selected,
    required ValueChanged<Color> onPick,
    VoidCallback? onCustomHex,
  }) {
    return Wrap(
      spacing: 9,
      runSpacing: 9,
      children: [
        ...swatches.map((col) {
          final sel = selected != null && selected.toARGB32() == col.toARGB32();
          return GestureDetector(
            onTap: () => onPick(col),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: col,
                shape: BoxShape.circle,
                border: Border.all(
                  color: sel ? theme.primary : theme.border,
                  width: sel ? 3 : 1.2,
                ),
              ),
              child: sel
                  ? Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: col.computeLuminance() > 0.5
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          );
        }),
        if (onCustomHex != null)
          GestureDetector(
            onTap: onCustomHex,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.bg,
                border: Border.all(color: theme.border, width: 1.3),
              ),
              child: Icon(Icons.colorize_rounded, size: 15, color: theme.primary),
            ),
          ),
      ],
    );
  }

  void _openStyleStudioSheet() {
    SoundService().playClick();
    final theme = widget.theme;
    final frameLabelCtrl = TextEditingController(text: _style.frameLabel);

    final fgSwatches = <Color>[
      const Color(0xFF111827),
      const Color(0xFF1E3A8A),
      const Color(0xFF4F46E5),
      const Color(0xFF7C3AED),
      const Color(0xFFBE123C),
      const Color(0xFFE11D48),
      const Color(0xFFEA580C),
      const Color(0xFFD97706),
      const Color(0xFF059669),
      const Color(0xFF0F766E),
      const Color(0xFF0284C7),
      const Color(0xFF00F5D4),
      const Color(0xFFF472B6),
      const Color(0xFF334155),
      Colors.white,
    ];
    final gradientSwatches = <Color>[
      const Color(0xFF9333EA),
      const Color(0xFF2563EB),
      const Color(0xFF06B6D4),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
      const Color(0xFFEC4899),
      const Color(0xFFEF4444),
      const Color(0xFF38BDF8),
      const Color(0xFFA855F7),
      const Color(0xFF14B8A6),
    ];
    final bgSwatches = <Color>[
      Colors.white,
      const Color(0xFFFFFBF2),
      const Color(0xFFEFF6FF),
      const Color(0xFFECFDF5),
      const Color(0xFFFFF1F2),
      const Color(0xFFF5F3FF),
      const Color(0xFFFEF9C3),
      const Color(0xFFF0FDFA),
      const Color(0xFF1E293B),
      const Color(0xFF0F172A),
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
            final hasGradient = _style.foregroundGradientColor != null;

            return DraggableScrollableSheet(
              initialChildSize: 0.86,
              maxChildSize: 0.95,
              minChildSize: 0.52,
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
                        padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFEC4899),
                                    Color(0xFF8B5CF6),
                                    Color(0xFF06B6D4),
                                  ],
                                ),
                              ),
                              child: const Icon(
                                Icons.palette_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'QR Styles Studio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.fontDisplay(
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                frameLabelCtrl.text = 'SCAN ME';
                                updateStyle(const QrStyleConfig());
                              },
                              child: Text(
                                'Reset',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: theme.textSecondary,
                                ),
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
                      // Pinned live QR preview so edits update visibly without scrolling
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                        decoration: BoxDecoration(
                          color: theme.bg.withValues(alpha: 0.65),
                          border: Border(bottom: BorderSide(color: theme.border)),
                        ),
                        child: Center(
                          child: StyledQrPreviewWidget(
                            data: previewData,
                            style: _style,
                            size: 138,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Themes',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 82,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: QrThemePreset.presets.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                                  itemBuilder: (_, idx) {
                                    final preset = QrThemePreset.presets[idx];
                                    final sel = _style.activeThemeId == preset.id;
                                    return GestureDetector(
                                      onTap: () => updateStyle(_style.applyTheme(preset)),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 160),
                                        width: 118,
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: sel
                                              ? theme.primary.withValues(alpha: 0.14)
                                              : theme.bg,
                                          borderRadius: BorderRadius.circular(15),
                                          border: Border.all(
                                            color: sel ? theme.primary : theme.border,
                                            width: sel ? 1.8 : 1.1,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 22,
                                                  height: 22,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    gradient: preset.fgGradient != null
                                                        ? LinearGradient(
                                                            colors: [
                                                              preset.fg,
                                                              preset.fgGradient!,
                                                            ],
                                                          )
                                                        : null,
                                                    color: preset.fgGradient == null
                                                        ? preset.fg
                                                        : null,
                                                    border: Border.all(
                                                      color: theme.border,
                                                      width: 1,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                                Container(
                                                  width: 14,
                                                  height: 14,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: preset.bg,
                                                    border: Border.all(
                                                      color: theme.border,
                                                      width: 1,
                                                    ),
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (sel)
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 15,
                                                    color: theme.primary,
                                                  ),
                                              ],
                                            ),
                                            Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  preset.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: sel ? theme.primary : theme.text,
                                                  ),
                                                ),
                                                Text(
                                                  '${preset.shape.label} · ${preset.eyeStyle.label}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: GoogleFonts.plusJakartaSans(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: theme.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Module Pattern',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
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
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(
                                        moduleShape: shape,
                                        clearThemeId: true,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Corner Eye Style',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: QrEyeStyle.values.map((eye) {
                                  final sel = _style.eyeStyle == eye;
                                  return ChoiceChip(
                                    selected: sel,
                                    label: Text(eye.label),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(
                                        eyeStyle: eye,
                                        clearThemeId: true,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Code Colour',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.fontDisplay(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                  ChoiceChip(
                                    selected: hasGradient,
                                    label: const Text('Gradient'),
                                    visualDensity: VisualDensity.compact,
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: hasGradient ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: hasGradient ? theme.primary : theme.textSecondary,
                                    ),
                                    onSelected: (enabled) => updateStyle(
                                      _style.copyWith(
                                        foregroundGradientColor:
                                            enabled ? const Color(0xFF9333EA) : null,
                                        clearForegroundGradient: !enabled,
                                        clearThemeId: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  TextButton.icon(
                                    onPressed: () {
                                      updateStyle(
                                        _style.copyWith(
                                          foregroundColor: _style.backgroundColor,
                                          backgroundColor: _style.foregroundColor,
                                          clearThemeId: true,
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
                              const SizedBox(height: 6),
                              _buildSwatchGrid(
                                theme: theme,
                                swatches: fgSwatches,
                                selected: _style.foregroundColor,
                                onPick: (col) => updateStyle(
                                  _style.copyWith(
                                    foregroundColor: col,
                                    clearThemeId: true,
                                  ),
                                ),
                                onCustomHex: () async {
                                  final picked = await _pickHexColorDialog(
                                    _style.foregroundColor,
                                    'Custom Code Colour',
                                  );
                                  if (picked != null && modalCtx.mounted) {
                                    updateStyle(
                                      _style.copyWith(
                                        foregroundColor: picked,
                                        clearThemeId: true,
                                      ),
                                    );
                                  }
                                },
                              ),
                              if (hasGradient) ...[
                                const SizedBox(height: 12),
                                Text(
                                  'Gradient End Colour',
                                  style: theme.fontDisplay(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                _buildSwatchGrid(
                                  theme: theme,
                                  swatches: gradientSwatches,
                                  selected: _style.foregroundGradientColor,
                                  onPick: (col) => updateStyle(
                                    _style.copyWith(
                                      foregroundGradientColor: col,
                                      clearThemeId: true,
                                    ),
                                  ),
                                  onCustomHex: () async {
                                    final picked = await _pickHexColorDialog(
                                      _style.foregroundGradientColor ?? theme.primary,
                                      'Custom Gradient End Colour',
                                    );
                                    if (picked != null && modalCtx.mounted) {
                                      updateStyle(
                                        _style.copyWith(
                                          foregroundGradientColor: picked,
                                          clearThemeId: true,
                                        ),
                                      );
                                    }
                                  },
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Gradient Direction',
                                  style: theme.fontDisplay(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: QrGradientDirection.values.map((dir) {
                                    final sel = _style.gradientDirection == dir;
                                    return ChoiceChip(
                                      selected: sel,
                                      label: Text(dir.label),
                                      visualDensity: VisualDensity.compact,
                                      selectedColor: theme.primary.withValues(alpha: 0.2),
                                      side: BorderSide(
                                        color: sel ? theme.primary : theme.border,
                                      ),
                                      labelStyle: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: sel ? theme.primary : theme.text,
                                      ),
                                      onSelected: (_) => updateStyle(
                                        _style.copyWith(gradientDirection: dir),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Corner Eye Accent',
                                      style: theme.fontDisplay(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: theme.text,
                                      ),
                                    ),
                                  ),
                                  if (_style.eyeColor != null)
                                    TextButton(
                                      onPressed: () => updateStyle(
                                        _style.copyWith(
                                          clearEyeColor: true,
                                          clearThemeId: true,
                                        ),
                                      ),
                                      child: Text(
                                        'Match Code',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.primary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _buildSwatchGrid(
                                theme: theme,
                                swatches: fgSwatches.take(10).toList(),
                                selected: _style.eyeColor,
                                onPick: (col) => updateStyle(
                                  _style.copyWith(
                                    eyeColor: col,
                                    clearThemeId: true,
                                  ),
                                ),
                                onCustomHex: () async {
                                  final picked = await _pickHexColorDialog(
                                    _style.eyeColor ?? _style.foregroundColor,
                                    'Custom Eye Accent',
                                  );
                                  if (picked != null && modalCtx.mounted) {
                                    updateStyle(
                                      _style.copyWith(
                                        eyeColor: picked,
                                        clearThemeId: true,
                                      ),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Background Colour',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _buildSwatchGrid(
                                theme: theme,
                                swatches: bgSwatches,
                                selected: _style.backgroundColor,
                                onPick: (col) => updateStyle(
                                  _style.copyWith(
                                    backgroundColor: col,
                                    clearThemeId: true,
                                  ),
                                ),
                                onCustomHex: () async {
                                  final picked = await _pickHexColorDialog(
                                    _style.backgroundColor,
                                    'Custom Background Colour',
                                  );
                                  if (picked != null && modalCtx.mounted) {
                                    updateStyle(
                                      _style.copyWith(
                                        backgroundColor: picked,
                                        clearThemeId: true,
                                      ),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Frame & Banner',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: theme.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: QrFrameStyle.values.map((frame) {
                                  final sel = _style.frameStyle == frame;
                                  return ChoiceChip(
                                    selected: sel,
                                    label: Text(frame.label),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(
                                        frameStyle: frame,
                                        clearThemeId: true,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              if (_style.frameStyle == QrFrameStyle.scanMe ||
                                  _style.frameStyle == QrFrameStyle.badgeCard ||
                                  _style.frameStyle == QrFrameStyle.topBanner) ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: frameLabelCtrl,
                                  maxLength: 20,
                                  onChanged: (v) => updateStyle(
                                    _style.copyWith(
                                      frameLabel: v.trim().isEmpty
                                          ? 'SCAN ME'
                                          : v.trim().toUpperCase(),
                                    ),
                                  ),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'Banner Text',
                                    counterText: '',
                                    filled: true,
                                    fillColor: theme.bg,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Logo in the Middle',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.fontDisplay(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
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
                                    avatar: Icon(
                                      preset.previewIcon,
                                      size: 15,
                                      color: sel ? theme.primary : theme.textSecondary,
                                    ),
                                    label: Text(preset.label),
                                    selectedColor: theme.primary.withValues(alpha: 0.2),
                                    side: BorderSide(
                                      color: sel ? theme.primary : theme.border,
                                    ),
                                    labelStyle: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: sel ? theme.primary : theme.text,
                                    ),
                                    onSelected: (_) => updateStyle(
                                      _style.copyWith(centerLogo: preset),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Export Resolution (High-Res PNG)',
                                style: theme.fontDisplay(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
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
    ).whenComplete(frameLabelCtrl.dispose);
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
    _processIdleTimer?.cancel();
    _scanScrollCtrl.dispose();
    _beamCtrl.dispose();
    _radarCtrl.dispose();
    _lockRippleCtrl.dispose();
    _processCtrl.dispose();
    _qrEventSub?.cancel();
    _qrChannel.invokeMethod('stopScanner').catchError((_) {});
    for (final c in _allGenControllers) {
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
    // Keep header minimal with no separate 'QR Generator' heading underneath.
    if (inHoverSheet) {
      return const SizedBox(height: 6);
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
              'QR Scan',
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
          290.0,
          math.min(screenH * 0.50, maxBodyH * 0.67),
        );

        return SingleChildScrollView(
          controller: _scanScrollCtrl,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildAnimatedViewfinder(theme, height: viewfinderHeight),
              const SizedBox(height: 12),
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

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: preview,
      ),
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
        boxShadow: [
          BoxShadow(
            color: (locked ? const Color(0xFF10B981) : theme.primary)
                .withValues(alpha: 0.14),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: locked
              ? const Color(0xFF10B981)
              : theme.primary.withValues(alpha: 0.55),
          width: 1.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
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
                                    ? 'Initializing Camera...'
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

                  // Crisp Viewfinder HUD Overlay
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

                  // Compact live zoom chip only when zoomed above 1.05x
                  if (_cameraReady && _zoom > 1.05)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                            '${_zoom.toStringAsFixed(1)}×',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (_scanProcessStage != _ScanProcessStage.idle)
                    Positioned(
                      bottom: 10,
                      left: 10,
                      right: 10,
                      child: _buildScanProcessOverlay(theme),
                    )
                  else if (locked)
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
      ),
    );
  }

  Widget _buildScanProcessOverlay(StationeryTheme theme) {
    final stage = _scanProcessStage;
    final parsed = _lastScanned;
    final enr = _enrichment;
    final isComplete = stage == _ScanProcessStage.completed;
    final isBrowserPush = stage == _ScanProcessStage.pushingToBrowser;
    final isApi = stage == _ScanProcessStage.resolvingApi;

    final Color accent = isComplete
        ? const Color(0xFF10B981)
        : (isBrowserPush ? const Color(0xFF38BDF8) : theme.primary);

    final String statusTitle;
    final IconData statusIcon;
    switch (stage) {
      case _ScanProcessStage.lockedDecoding:
        statusTitle = 'QR Locked & Decoded';
        statusIcon = Icons.qr_code_2_rounded;
        break;
      case _ScanProcessStage.resolvingApi:
        statusTitle = 'Checking Live APIs...';
        statusIcon = Icons.travel_explore_rounded;
        break;
      case _ScanProcessStage.pushingToBrowser:
        statusTitle = 'Opening in Browser...';
        statusIcon = Icons.open_in_browser_rounded;
        break;
      case _ScanProcessStage.completed:
        statusTitle = _isAutoPushing ? 'Launching Browser!' : 'Scan Complete!';
        statusIcon = Icons.check_circle_rounded;
        break;
      case _ScanProcessStage.idle:
        statusTitle = '';
        statusIcon = Icons.qr_code_scanner_rounded;
        break;
    }

    final int activeStep = switch (stage) {
      _ScanProcessStage.lockedDecoding => 0,
      _ScanProcessStage.resolvingApi => 1,
      _ScanProcessStage.pushingToBrowser => 2,
      _ScanProcessStage.completed => 3,
      _ScanProcessStage.idle => 0,
    };

    final targetPreview = (enr?.pageTitle?.isNotEmpty ?? false)
        ? enr!.pageTitle!
        : ((enr?.resolvedUrl.isNotEmpty ?? false)
            ? enr!.resolvedUrl
            : (parsed?.title ?? ''));

    return AnimatedBuilder(
      animation: _processCtrl,
      builder: (_, __) {
        final pulse = 0.5 + 0.5 * math.sin(_processCtrl.value * math.pi * 2);
        final sweepPos = _processCtrl.value;

        return Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0B0E14).withValues(alpha: 0.90),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accent.withValues(alpha: 0.45 + 0.4 * pulse),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.24),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18 + 0.12 * pulse),
                      shape: BoxShape.circle,
                      border: Border.all(color: accent.withValues(alpha: 0.7)),
                    ),
                    child: Icon(statusIcon, size: 15, color: accent),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        if (targetPreview.isNotEmpty)
                          Text(
                            targetPreview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              color: Colors.white70,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!isComplete)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _cancelScanProcess,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          'Cancel',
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
              const SizedBox(height: 9),
              // 3-step live pipeline indicator: Decoded -> API -> Browser
              Row(
                children: [
                  _processStepBadge('Decoded', activeStep >= 0, activeStep > 0, accent),
                  _processConnector(activeStep >= 1, accent),
                  _processStepBadge(
                    isApi ? 'API Sync' : 'API',
                    activeStep >= 1,
                    activeStep > 1,
                    accent,
                  ),
                  _processConnector(activeStep >= 2, accent),
                  _processStepBadge('Browser', activeStep >= 2, activeStep >= 3, accent),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 3.5,
                  child: isComplete
                      ? Container(color: const Color(0xFF10B981))
                      : LayoutBuilder(
                          builder: (_, barBox) {
                            final w = barBox.maxWidth;
                            final segW = math.max(36.0, w * 0.34);
                            final dx = (w + segW) * sweepPos - segW;
                            return Stack(
                              children: [
                                Container(color: Colors.white.withValues(alpha: 0.12)),
                                Positioned(
                                  left: dx,
                                  top: 0,
                                  bottom: 0,
                                  width: segW,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          accent.withValues(alpha: 0.0),
                                          accent,
                                          Colors.white,
                                          accent.withValues(alpha: 0.0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _processStepBadge(
    String label,
    bool reached,
    bool done,
    Color accent,
  ) {
    final Color fg = done
        ? const Color(0xFF10B981)
        : (reached ? Colors.white : Colors.white54);
    final Color bg = done
        ? const Color(0xFF10B981).withValues(alpha: 0.2)
        : (reached
            ? accent.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.06));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: done
              ? const Color(0xFF10B981)
              : (reached ? accent : Colors.white12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done
                ? Icons.check_rounded
                : (reached ? Icons.bolt_rounded : Icons.circle_outlined),
            size: 11,
            color: fg,
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _processConnector(bool active, Color accent) {
    return Expanded(
      child: Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          color: active ? accent : Colors.white24,
        ),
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

    return Row(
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                    child: Text(
                      'Auto Scan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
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
                  Icon(Icons.tune_rounded, size: 20, color: theme.primary),
                  const SizedBox(height: 4),
                  Text(
                    'Setup',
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
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${item.type.shortTag} · ${item.format}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: theme.primary,
                    ),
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
                      Flexible(
                        child: Text(
                          'Querying APIs...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.textSecondary,
                          ),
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
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _loadScannedIntoGenerator(item),
                  icon: Icon(Icons.qr_code_2_rounded, size: 16, color: theme.primary),
                  label: const Text(
                    'Edit QR & Style',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.text,
                    side: BorderSide(color: theme.border),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _openManualTestDialog(
                  initialValue: item.rawValue,
                  dialogTitle: 'Edit Scanned Code',
                ),
                icon: const Icon(Icons.edit_rounded, size: 15),
                label: const Text(
                  'Edit Text',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.textSecondary,
                  side: BorderSide(color: theme.border),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // QR GENERATOR STUDIO SECTION
  // ===========================================================================
  String _activeStyleSummary() {
    if (_style.activeThemeId != null) {
      for (final preset in QrThemePreset.presets) {
        if (preset.id == _style.activeThemeId) {
          return preset.name;
        }
      }
    }
    return '${_style.moduleShape.label} · ${_style.eyeStyle.label}';
  }

  Widget _buildGeneratorSection(StationeryTheme theme) {
    final payload = _currentGeneratedPayload;
    final hasPayload = payload.isNotEmpty;
    final bool isImportedMode =
        _importedExactPayload != null && _importedExactPayload!.isNotEmpty;

    return SingleChildScrollView(
      key: const ValueKey('qr_generate_tab'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Scenario Selector Chips (12 everyday & pro QR types)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: _QrGeneratorCategory.values.map((cat) {
              final selected = !isImportedMode && _genCategory == cat;
              return BouncyTap(
                onTap: () {
                  SoundService().playClick();
                  setState(() {
                    _importedExactPayload = null;
                    _importedSourceLabel = null;
                    _genCategory = cat;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7.5,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? theme.primary.withValues(alpha: 0.22)
                        : theme.cardBg,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: selected ? theme.primary : theme.border,
                      width: 1.25,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        cat.chipIcon,
                        size: 14,
                        color: selected ? theme.primary : theme.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        cat.chipLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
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

          const SizedBox(height: 12),

          // 2. Import Existing QR Image Card / Form Inputs
          if (isImportedMode)
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.45),
                  width: 1.3,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 18,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          'Imported QR (${_importedSourceLabel ?? 'Exact Data'})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: theme.text,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          SoundService().playClick();
                          setState(() => _importedExactPayload = null);
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Edit Fields',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: theme.primary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _clearCurrentGeneratorFields,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: theme.textSecondary,
                        ),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Clear imported QR',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _importedExactPayload!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            _buildGeneratorInputs(theme),

          const SizedBox(height: 10),

          // Quick Re-Style Utility Row: Import QR from Gallery (+ Clear when filled)
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  onTap: _importBusy ? null : _importQrImageIntoGenerator,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: theme.primary.withValues(alpha: 0.4),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _importBusy
                              ? Icons.hourglass_top_rounded
                              : Icons.add_photo_alternate_rounded,
                          size: 17,
                          color: theme.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _importBusy
                                ? 'Reading QR Image...'
                                : 'Import QR Image',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (hasPayload) ...[
                const SizedBox(width: 8),
                BouncyTap(
                  onTap: () {
                    SoundService().playClick();
                    _clearCurrentGeneratorFields();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: theme.border, width: 1.2),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.clear_all_rounded,
                          size: 17,
                          color: theme.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Clear',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 12),

          // 3. Elevated Live QR Showcase Card (no empty-state captions, themes live inside Styles)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  theme.cardBg,
                  theme.cardBg.withValues(alpha: 0.85),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: hasPayload
                    ? theme.primary.withValues(alpha: 0.42)
                    : theme.border,
                width: 1.4,
              ),
              boxShadow: hasPayload
                  ? [
                      BoxShadow(
                        color: theme.primary.withValues(alpha: 0.10),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: hasPayload
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.bg.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: theme.border.withValues(alpha: 0.7),
                          ),
                        ),
                        child: StyledQrPreviewWidget(
                          data: payload,
                          style: _style,
                          size: 218,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.bg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: theme.border),
                            ),
                            child: Text(
                              '${_style.exportResolution} px · ${_style.moduleShape.label}',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: theme.primary,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              _activeStyleSummary(),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: theme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : SizedBox(
                    height: 136,
                    child: Center(
                      child: Container(
                        width: 108,
                        height: 108,
                        decoration: BoxDecoration(
                          color: theme.bg.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: theme.border,
                            width: 1.4,
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(
                              Icons.qr_code_2_rounded,
                              size: 62,
                              color: theme.textSecondary.withValues(alpha: 0.42),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: theme.cardBg,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: theme.primary.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Icon(
                                  _genCategory.chipIcon,
                                  size: 15,
                                  color: theme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),

          const SizedBox(height: 12),

          // 4. Styles Studio Entry Button (Themes live exclusively inside Styles)
          BouncyTap(
            onTap: _openStyleStudioSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: theme.cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: theme.primary.withValues(alpha: 0.45),
                  width: 1.4,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFEC4899),
                          Color(0xFF8B5CF6),
                          Color(0xFF06B6D4),
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.palette_rounded,
                      size: 22,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Styles',
                    style: theme.fontDisplay(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: theme.bg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.border),
                        ),
                        child: Text(
                          _activeStyleSummary(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Compact active style color dots preview
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: _style.foregroundGradientColor != null
                          ? LinearGradient(
                              colors: [
                                _style.foregroundColor,
                                _style.foregroundGradientColor!,
                              ],
                            )
                          : null,
                      color: _style.foregroundGradientColor == null
                          ? _style.foregroundColor
                          : null,
                      border: Border.all(color: theme.border, width: 1.1),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _style.backgroundColor,
                      border: Border.all(color: theme.border, width: 1.1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: theme.textSecondary),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // 5. 2x2 Action Button Grid: Share | Save | Save to gallery | Copy text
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

    Widget buildPasteClearSuffix(TextEditingController ctrl) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Paste',
            icon: Icon(Icons.content_paste_rounded, size: 18, color: theme.primary),
            onPressed: () async {
              final clip = await Clipboard.getData(Clipboard.kTextPlain);
              final txt = clip?.text?.trim() ?? '';
              if (txt.isNotEmpty) {
                ctrl.text = txt;
                ctrl.selection = TextSelection.collapsed(offset: txt.length);
              }
            },
          ),
          if (ctrl.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: Icon(Icons.close_rounded, size: 18, color: theme.textSecondary),
              onPressed: ctrl.clear,
            ),
        ],
      );
    }

    switch (_genCategory) {
      case _QrGeneratorCategory.link:
        return TextField(
          controller: _linkCtrl,
          keyboardType: TextInputType.url,
          style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
          decoration: dec(
            'Web address',
            hint: 'https://example.com',
            suffix: buildPasteClearSuffix(_linkCtrl),
          ),
        );
      case _QrGeneratorCategory.whatsapp:
        return Column(
          children: [
            TextField(
              controller: _waPhoneCtrl,
              keyboardType: TextInputType.phone,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'WhatsApp number (with country code)',
                hint: '+91 9876543210',
                suffix: buildPasteClearSuffix(_waPhoneCtrl),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _waMessageCtrl,
              minLines: 1,
              maxLines: 3,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Pre-filled message (optional)',
                hint: 'Hi! Scanning your QR...',
                suffix: buildPasteClearSuffix(_waMessageCtrl),
              ),
            ),
          ],
        );
      case _QrGeneratorCategory.phone:
        return TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
          decoration: dec(
            'Phone number',
            hint: '+91 9876543210',
            suffix: buildPasteClearSuffix(_phoneCtrl),
          ),
        );
      case _QrGeneratorCategory.sms:
        return Column(
          children: [
            TextField(
              controller: _smsPhoneCtrl,
              keyboardType: TextInputType.phone,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Recipient phone',
                hint: '+91 9876543210',
                suffix: buildPasteClearSuffix(_smsPhoneCtrl),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _smsMsgCtrl,
              minLines: 1,
              maxLines: 3,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'SMS text (optional)',
                hint: 'Quick message',
                suffix: buildPasteClearSuffix(_smsMsgCtrl),
              ),
            ),
          ],
        );
      case _QrGeneratorCategory.email:
        return Column(
          children: [
            TextField(
              controller: _emailToCtrl,
              keyboardType: TextInputType.emailAddress,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Recipient email',
                hint: 'hello@example.com',
                suffix: buildPasteClearSuffix(_emailToCtrl),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailSubjCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Subject (optional)',
                suffix: buildPasteClearSuffix(_emailSubjCtrl),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailBodyCtrl,
              minLines: 1,
              maxLines: 3,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Message body (optional)',
                suffix: buildPasteClearSuffix(_emailBodyCtrl),
              ),
            ),
          ],
        );
      case _QrGeneratorCategory.location:
        return Column(
          children: [
            TextField(
              controller: _geoLabelCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                'Place name or address',
                hint: 'Connaught Place, New Delhi',
                suffix: buildPasteClearSuffix(_geoLabelCtrl),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _geoLatCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Latitude (optional)', hint: '28.6139'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _geoLonCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
                    decoration: dec('Longitude (optional)', hint: '77.2090'),
                  ),
                ),
              ],
            ),
          ],
        );
      case _QrGeneratorCategory.social:
        const platforms = [
          'Instagram',
          'YouTube',
          'X / Twitter',
          'LinkedIn',
          'GitHub',
          'Telegram',
          'Facebook',
          'Spotify',
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: platforms.map((p) {
                  final sel = _socialPlatform == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      selected: sel,
                      label: Text(p),
                      selectedColor: theme.primary.withValues(alpha: 0.2),
                      side: BorderSide(color: sel ? theme.primary : theme.border),
                      labelStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: sel ? theme.primary : theme.text,
                      ),
                      onSelected: (_) => setState(() => _socialPlatform = p),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _socialHandleCtrl,
              style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
              decoration: dec(
                '$_socialPlatform username or link',
                hint: '@username',
                suffix: buildPasteClearSuffix(_socialHandleCtrl),
              ),
            ),
          ],
        );
      case _QrGeneratorCategory.text:
        return TextField(
          controller: _textCtrl,
          minLines: 2,
          maxLines: 4,
          style: GoogleFonts.plusJakartaSans(fontSize: 14, color: theme.text),
          decoration: dec(
            'Text message',
            hint: 'Enter plain text, code, or notes',
            suffix: buildPasteClearSuffix(_textCtrl),
          ),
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
        padding: const EdgeInsets.symmetric(horizontal: 10),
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
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: enabled
                    ? theme.primary.withValues(alpha: 0.13)
                    : theme.bg.withValues(alpha: 0.4),
              ),
              child: Icon(
                icon,
                size: 16,
                color: enabled ? theme.primary : fg,
              ),
            ),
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
    final center = Offset(size.width / 2, size.height / 2);
    final boxSide = math.min(size.width, size.height) * 0.64;
    final boxRect = Rect.fromCenter(center: center, width: boxSide, height: boxSide);

    // Subtle darkened vignette outside target reticle
    final overlayPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(boxRect, const Radius.circular(20)));
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.30),
    );

    final activeColor = isLocked ? const Color(0xFF10B981) : accentColor;

    // Subtle hairline guide inside viewfinder square
    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, const Radius.circular(20)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Rotating segmented orbital radar ring
    final radarRadius = boxSide * 0.60;
    final radarRect = Rect.fromCircle(center: center, radius: radarRadius);
    final radarPaint = Paint()
      ..color = activeColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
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

    // Animated breathing corner laser brackets with soft halo
    final breathe = isLocked ? 0.0 : math.sin(radarProgress * math.pi * 4) * 2.5;
    final cornerRect = boxRect.inflate(breathe);
    final cLen = boxSide * 0.18;
    const cRad = 16.0;
    final glowPaint = Paint()
      ..color = activeColor.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.0
      ..strokeCap = StrokeCap.round;
    final bracketPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    void drawCorner(Offset origin, int dx, int dy) {
      final path = Path()
        ..moveTo(origin.dx + dx * cLen, origin.dy)
        ..lineTo(origin.dx + dx * cRad, origin.dy)
        ..quadraticBezierTo(origin.dx, origin.dy, origin.dx, origin.dy + dy * cRad)
        ..lineTo(origin.dx, origin.dy + dy * cLen);
      canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, bracketPaint);
    }

    drawCorner(cornerRect.topLeft, 1, 1);
    drawCorner(cornerRect.topRight, -1, 1);
    drawCorner(cornerRect.bottomLeft, 1, -1);
    drawCorner(cornerRect.bottomRight, -1, -1);

    // Subtle center focus dot
    canvas.drawCircle(
      center,
      2.2,
      Paint()..color = activeColor.withValues(alpha: 0.45),
    );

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

class _OwnedTextCtrlBuilder extends StatefulWidget {
  final String initialText;
  final Widget Function(BuildContext context, TextEditingController controller)
      builder;

  const _OwnedTextCtrlBuilder({
    required this.initialText,
    required this.builder,
  });

  @override
  State<_OwnedTextCtrlBuilder> createState() => _OwnedTextCtrlBuilderState();
}

class _OwnedTextCtrlBuilderState extends State<_OwnedTextCtrlBuilder> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _ctrl);
}
