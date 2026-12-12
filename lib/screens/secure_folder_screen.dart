import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../models/secure_vault_models.dart';
import '../services/secure_vault_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/secure_vault_art.dart';
import 'secure_folder_viewers.dart';

enum _VaultSortMode { newest, largest, name }

class SecureFolderScreen extends StatefulWidget {
  final StationeryTheme theme;
  final SecureVaultService? service;

  const SecureFolderScreen({
    super.key,
    required this.theme,
    this.service,
  });

  @override
  State<SecureFolderScreen> createState() => _SecureFolderScreenState();
}

class _SecureFolderScreenState extends State<SecureFolderScreen>
    with WidgetsBindingObserver {
  late final SecureVaultService _service;

  VaultStatus _status = const VaultStatus();
  bool _loading = true;
  bool _busyAuth = false;

  // Setup state
  int _setupPinLength = 4;
  bool _setupScramble = true;
  bool _setupScrambleEveryTap = false;
  bool _setupBiometric = true;
  final bool _setupAutoPromptBio = true;
  String _setupPinFirst = '';
  String _setupPinConfirm = '';
  bool _setupConfirmStep = false;
  String? _setupError;

  // Lock gate state
  String _enteredPin = '';
  String? _lockError;
  VaultArtState _artState = VaultArtState.locked;
  late List<int> _keypadDigits;
  bool _autoPromptedBioOnce = false;
  Timer? _lockoutTimer;

  // Unlocked Vault state
  List<VaultItem> _items = const [];
  Map<VaultCategory, int> _counts = const {};
  Map<VaultCategory, int> _bytesByCategory = const {};
  int _totalBytes = 0;

  VaultCategory _activeCategory = VaultCategory.all;
  _VaultSortMode _sortMode = _VaultSortMode.newest;
  bool _starredOnly = false;
  bool _showSearch = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  bool _intruderBannerDismissed = false;

  bool _isMultiSelect = false;
  final Set<String> _selectedIds = {};

  // Import progress state
  bool _isImporting = false;
  VaultImportProgress? _importProgress;

  StreamSubscription<String>? _lockSub;
  StreamSubscription<VaultImportProgress>? _importSub;
  StreamSubscription<AccelerometerEvent>? _shakeSub;
  DateTime _lastShakeTime = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? SecureVaultService();
    _keypadDigits = _service.generateKeypadDigits(scramble: true);
    WidgetsBinding.instance.addObserver(this);
    _service.ensureEventListener();
    _lockSub = _service.onLockedStream.listen((_) {
      if (!mounted) return;
      _handleVaultLockedLocally();
    });
    _importSub = _service.importProgressStream.listen((prog) {
      if (!mounted) return;
      setState(() => _importProgress = prog);
    });
    _service.setScreenOpen(true);
    _initLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lockoutTimer?.cancel();
    _lockSub?.cancel();
    _importSub?.cancel();
    _shakeSub?.cancel();
    _searchCtrl.dispose();
    _service.stopMediaPlayback();
    _service.setScreenOpen(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // Clear local UI state immediately when auto-lock is Immediate
      if (_status.isUnlocked && _status.autoLockSeconds <= 0) {
        // Native engine enforces whether external picker is active;
        // refresh status when resumed so picker flows remain intact.
      }
    } else if (state == AppLifecycleState.resumed) {
      _refreshStatusAfterResume();
    }
  }

  Future<void> _refreshStatusAfterResume() async {
    final st = await _service.getStatus();
    if (!mounted) return;
    if (!st.isUnlocked && _status.isUnlocked) {
      _handleVaultLockedLocally(updatedStatus: st);
    } else {
      setState(() => _status = st);
      if (st.isUnlocked) {
        _syncShakeListener();
        _loadItems();
      }
    }
  }

  Future<void> _initLoad() async {
    final st = await _service.getStatus();
    if (!mounted) return;
    setState(() {
      _status = st;
      _loading = false;
      _setupBiometric = st.biometricEnrolled;
      _keypadDigits = _service.generateKeypadDigits(scramble: st.scrambleEnabled);
      _artState = st.isSetup
          ? (st.isUnlocked ? VaultArtState.unlocked : VaultArtState.locked)
          : VaultArtState.setup;
    });
    _startLockoutTickerIfNeeded();
    if (st.isSetup && st.isUnlocked) {
      _syncShakeListener();
      await _loadItems();
    } else if (st.isSetup &&
        !st.isUnlocked &&
        st.biometricEnabled &&
        st.autoPromptBiometric &&
        st.lockoutRemainingSec <= 0 &&
        !_autoPromptedBioOnce) {
      _autoPromptedBioOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_status.isUnlocked) {
          _triggerBiometricUnlock();
        }
      });
    }
  }

  void _handleVaultLockedLocally({VaultStatus? updatedStatus}) {
    _shakeSub?.cancel();
    _shakeSub = null;
    _service.clearMemoryCaches();
    setState(() {
      _status = updatedStatus ??
          VaultStatus(
            isSetup: _status.isSetup,
            isUnlocked: false,
            pinLength: _status.pinLength,
            scrambleEnabled: _status.scrambleEnabled,
            scrambleEveryTap: _status.scrambleEveryTap,
            biometricEnabled: _status.biometricEnabled,
            autoPromptBiometric: _status.autoPromptBiometric,
            autoLockSeconds: _status.autoLockSeconds,
            windowSecureEnabled: _status.windowSecureEnabled,
            shakeToLockEnabled: _status.shakeToLockEnabled,
            failedAttempts: _status.failedAttempts,
            lockoutRemainingSec: _status.lockoutRemainingSec,
            intruderCount: _status.intruderCount,
            intruderEvents: _status.intruderEvents,
            biometricAvailable: _status.biometricAvailable,
            biometricEnrolled: _status.biometricEnrolled,
            biometricLabel: _status.biometricLabel,
          );
      _items = const [];
      _counts = const {};
      _bytesByCategory = const {};
      _totalBytes = 0;
      _selectedIds.clear();
      _isMultiSelect = false;
      _enteredPin = '';
      _lockError = null;
      _artState = _status.isSetup ? VaultArtState.locked : VaultArtState.setup;
      _keypadDigits =
          _service.generateKeypadDigits(scramble: _status.scrambleEnabled);
    });
  }

  void _syncShakeListener() {
    _shakeSub?.cancel();
    _shakeSub = null;
    if (!_status.isUnlocked || !_status.shakeToLockEnabled) return;
    try {
      _shakeSub = accelerometerEventStream().listen(
        (ev) {
          final mag =
              math.sqrt(ev.x * ev.x + ev.y * ev.y + ev.z * ev.z);
          if (mag > 24.5) {
            final now = DateTime.now();
            if (now.difference(_lastShakeTime).inMilliseconds > 1200) {
              _lastShakeTime = now;
              _lockVaultNow(reason: 'shake_to_lock');
            }
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  void _startLockoutTickerIfNeeded() {
    _lockoutTimer?.cancel();
    if (_status.lockoutRemainingSec <= 0) return;
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_status.lockoutRemainingSec <= 1) {
        t.cancel();
        setState(() {
          _status = VaultStatus(
            isSetup: _status.isSetup,
            isUnlocked: _status.isUnlocked,
            pinLength: _status.pinLength,
            scrambleEnabled: _status.scrambleEnabled,
            scrambleEveryTap: _status.scrambleEveryTap,
            biometricEnabled: _status.biometricEnabled,
            autoPromptBiometric: _status.autoPromptBiometric,
            autoLockSeconds: _status.autoLockSeconds,
            windowSecureEnabled: _status.windowSecureEnabled,
            shakeToLockEnabled: _status.shakeToLockEnabled,
            failedAttempts: _status.failedAttempts,
            lockoutRemainingSec: 0,
            intruderCount: _status.intruderCount,
            intruderEvents: _status.intruderEvents,
            biometricAvailable: _status.biometricAvailable,
            biometricEnrolled: _status.biometricEnrolled,
            biometricLabel: _status.biometricLabel,
          );
          _lockError = null;
        });
      } else {
        setState(() {
          _status = VaultStatus(
            isSetup: _status.isSetup,
            isUnlocked: _status.isUnlocked,
            pinLength: _status.pinLength,
            scrambleEnabled: _status.scrambleEnabled,
            scrambleEveryTap: _status.scrambleEveryTap,
            biometricEnabled: _status.biometricEnabled,
            autoPromptBiometric: _status.autoPromptBiometric,
            autoLockSeconds: _status.autoLockSeconds,
            windowSecureEnabled: _status.windowSecureEnabled,
            shakeToLockEnabled: _status.shakeToLockEnabled,
            failedAttempts: _status.failedAttempts,
            lockoutRemainingSec: _status.lockoutRemainingSec - 1,
            intruderCount: _status.intruderCount,
            intruderEvents: _status.intruderEvents,
            biometricAvailable: _status.biometricAvailable,
            biometricEnrolled: _status.biometricEnrolled,
            biometricLabel: _status.biometricLabel,
          );
        });
      }
    });
  }

  Future<void> _loadItems() async {
    final res = await _service.listItems();
    if (!mounted) return;
    if (res.locked) {
      _handleVaultLockedLocally();
      return;
    }
    if (res.ok) {
      setState(() {
        _items = res.items;
        _counts = res.counts;
        _bytesByCategory = res.bytesByCategory;
        _totalBytes = res.totalBytes;
      });
    }
  }

  // =========================================================================
  // SETUP HANDLERS
  // =========================================================================

  void _onSetupDigitTap(int digit) {
    SoundService().playCalcKey();
    setState(() {
      _setupError = null;
      if (!_setupConfirmStep) {
        if (_setupPinFirst.length < _setupPinLength) {
          _setupPinFirst += digit.toString();
          if (_setupPinFirst.length == _setupPinLength) {
            _setupConfirmStep = true;
          }
        }
      } else {
        if (_setupPinConfirm.length < _setupPinLength) {
          _setupPinConfirm += digit.toString();
          if (_setupPinConfirm.length == _setupPinLength) {
            _finishSetupIfMatch();
          }
        }
      }
    });
  }

  void _onSetupBackspace() {
    SoundService().playCalcKey(isClear: true);
    setState(() {
      _setupError = null;
      if (_setupConfirmStep) {
        if (_setupPinConfirm.isNotEmpty) {
          _setupPinConfirm =
              _setupPinConfirm.substring(0, _setupPinConfirm.length - 1);
        } else {
          _setupConfirmStep = false;
        }
      } else if (_setupPinFirst.isNotEmpty) {
        _setupPinFirst = _setupPinFirst.substring(0, _setupPinFirst.length - 1);
      }
    });
  }

  Future<void> _finishSetupIfMatch() async {
    if (_setupPinFirst != _setupPinConfirm) {
      SoundService().playErrorHaptic();
      setState(() {
        _setupError = 'PINs did not match. Try confirming again.';
        _setupPinConfirm = '';
        _artState = VaultArtState.error;
      });
      Future.delayed(const Duration(milliseconds: 520), () {
        if (mounted) setState(() => _artState = VaultArtState.setup);
      });
      return;
    }

    setState(() => _busyAuth = true);
    final res = await _service.setupVault(
      pin: _setupPinFirst,
      pinLength: _setupPinLength,
      scrambleEnabled: _setupScramble,
      scrambleEveryTap: _setupScrambleEveryTap,
      biometricEnabled: _setupBiometric,
      autoPromptBiometric: _setupAutoPromptBio,
    );
    if (!mounted) return;
    setState(() => _busyAuth = false);

    if (res['ok'] == true && res['status'] is Map) {
      SoundService().playSuccess();
      final newStatus = VaultStatus.fromMap(res['status'] as Map);
      setState(() {
        _status = newStatus;
        _artState = VaultArtState.unlocked;
        _setupPinFirst = '';
        _setupPinConfirm = '';
        _setupConfirmStep = false;
      });
      _syncShakeListener();
      await _loadItems();
    } else {
      SoundService().playErrorHaptic();
      setState(() {
        _setupError = res['error']?.toString() ?? 'Setup failed';
        _setupPinConfirm = '';
      });
    }
  }

  // =========================================================================
  // LOCK GATE HANDLERS (SCRAMBLE PIN + FINGERPRINT)
  // =========================================================================

  void _reshuffleKeypad() {
    SoundService().playTap();
    setState(() {
      _keypadDigits =
          _service.generateKeypadDigits(scramble: _status.scrambleEnabled);
    });
  }

  void _onLockDigitTap(int digit) {
    if (_busyAuth || _status.lockoutRemainingSec > 0) return;
    SoundService().playCalcKey();
    setState(() {
      _lockError = null;
      _artState = VaultArtState.locked;
      if (_enteredPin.length < _status.pinLength) {
        _enteredPin += digit.toString();
      }
      if (_status.scrambleEnabled &&
          _status.scrambleEveryTap &&
          _enteredPin.length < _status.pinLength) {
        _keypadDigits = _service.generateKeypadDigits(scramble: true);
      }
    });

    if (_enteredPin.length >= _status.pinLength) {
      _submitPinUnlock(_enteredPin);
    }
  }

  void _onLockBackspace() {
    if (_busyAuth || _enteredPin.isEmpty) return;
    SoundService().playCalcKey(isClear: true);
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _lockError = null;
    });
  }

  Future<void> _submitPinUnlock(String pin) async {
    setState(() => _busyAuth = true);
    final res = await _service.unlockWithPin(pin);
    if (!mounted) return;

    if (res['ok'] == true && res['status'] is Map) {
      SoundService().playSuccess();
      final updated = VaultStatus.fromMap(res['status'] as Map);
      setState(() {
        _artState = VaultArtState.unlocking;
        _enteredPin = '';
        _lockError = null;
      });
      await Future.delayed(const Duration(milliseconds: 280));
      if (!mounted) return;
      setState(() {
        _busyAuth = false;
        _status = updated;
        _artState = VaultArtState.unlocked;
      });
      _syncShakeListener();
      await _loadItems();
    } else {
      SoundService().playErrorHaptic();
      final rem = (res['lockoutRemainingSec'] as num?)?.toInt() ?? 0;
      final failed = (res['failedAttempts'] as num?)?.toInt() ??
          (_status.failedAttempts + 1);
      setState(() {
        _busyAuth = false;
        _enteredPin = '';
        _artState = VaultArtState.error;
        _lockError = res['error']?.toString() ?? 'Incorrect PIN';
        _keypadDigits =
            _service.generateKeypadDigits(scramble: _status.scrambleEnabled);
        _status = VaultStatus(
          isSetup: _status.isSetup,
          isUnlocked: false,
          pinLength: _status.pinLength,
          scrambleEnabled: _status.scrambleEnabled,
          scrambleEveryTap: _status.scrambleEveryTap,
          biometricEnabled: _status.biometricEnabled,
          autoPromptBiometric: _status.autoPromptBiometric,
          autoLockSeconds: _status.autoLockSeconds,
          windowSecureEnabled: _status.windowSecureEnabled,
          shakeToLockEnabled: _status.shakeToLockEnabled,
          failedAttempts: failed,
          lockoutRemainingSec: rem,
          intruderCount: _status.intruderCount + 1,
          intruderEvents: _status.intruderEvents,
          biometricAvailable: _status.biometricAvailable,
          biometricEnrolled: _status.biometricEnrolled,
          biometricLabel: _status.biometricLabel,
        );
      });
      _startLockoutTickerIfNeeded();
      Future.delayed(const Duration(milliseconds: 520), () {
        if (mounted && !_status.isUnlocked) {
          setState(() => _artState = VaultArtState.locked);
        }
      });
    }
  }

  Future<void> _triggerBiometricUnlock() async {
    if (_busyAuth || !_status.biometricEnabled) return;
    SoundService().playTap();
    setState(() => _busyAuth = true);
    final res = await _service.authenticateBiometric();
    if (!mounted) return;

    if (res['ok'] == true && res['status'] is Map) {
      SoundService().playSuccess();
      final updated = VaultStatus.fromMap(res['status'] as Map);
      setState(() {
        _artState = VaultArtState.unlocking;
        _lockError = null;
        _enteredPin = '';
      });
      await Future.delayed(const Duration(milliseconds: 240));
      if (!mounted) return;
      setState(() {
        _busyAuth = false;
        _status = updated;
        _artState = VaultArtState.unlocked;
      });
      _syncShakeListener();
      await _loadItems();
    } else {
      setState(() {
        _busyAuth = false;
        if (res['cancelled'] != true && res['error'] != null) {
          _lockError = res['error'].toString();
        }
      });
    }
  }

  Future<void> _lockVaultNow({String reason = 'manual'}) async {
    SoundService().playSpecialClick();
    await _service.lockNow(reason: reason);
    if (!mounted) return;
    _handleVaultLockedLocally();
  }

  // =========================================================================
  // VAULT ACTIONS: ADD / IMPORT / NOTE / VIEW / RESTORE / DELETE
  // =========================================================================

  Future<void> _openAddSheet() async {
    SoundService().playClick();
    bool moveOriginal = true;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final theme = widget.theme;
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border.all(color: theme.border),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: theme.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.add_moderator_rounded,
                            color: theme.primary, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Add Files to Secure Folder',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Move (Hide Original) vs Copy toggle
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            moveOriginal
                                ? Icons.visibility_off_rounded
                                : Icons.file_copy_rounded,
                            color: theme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  moveOriginal
                                      ? 'Hide Original (Move to Vault)'
                                      : 'Keep Original (Encrypted Copy)',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: theme.text,
                                  ),
                                ),
                                Text(
                                  moveOriginal
                                      ? 'Removes public copy after AES-256 encryption succeeds'
                                      : 'Leaves original file intact in device storage',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: theme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: moveOriginal,
                            activeTrackColor: theme.primary,
                            onChanged: (v) {
                              SoundService().playTap();
                              setSheetState(() => moveOriginal = v);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 1.05,
                      children: [
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_photos'),
                          theme: theme,
                          category: VaultCategory.photos,
                          title: 'Photos',
                          subtitle: 'Gallery / Img',
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickAndImport('photos', moveOriginal);
                          },
                        ),
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_videos'),
                          theme: theme,
                          category: VaultCategory.videos,
                          title: 'Videos',
                          subtitle: 'Clips / Movies',
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickAndImport('videos', moveOriginal);
                          },
                        ),
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_audio'),
                          theme: theme,
                          category: VaultCategory.audio,
                          title: 'Audio',
                          subtitle: 'Songs / Voice',
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickAndImport('audio', moveOriginal);
                          },
                        ),
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_documents'),
                          theme: theme,
                          category: VaultCategory.documents,
                          title: 'Documents',
                          subtitle: 'PDF / Doc / Zip',
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickAndImport('documents', moveOriginal);
                          },
                        ),
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_installed_apps'),
                          theme: theme,
                          category: VaultCategory.apps,
                          title: 'Apps',
                          subtitle: 'Installed / APK',
                          onTap: () {
                            Navigator.pop(ctx);
                            _openAppsAddChoice(moveOriginal);
                          },
                        ),
                        _AddCategoryTile(
                          key: const ValueKey('sf_add_any_file'),
                          theme: theme,
                          category: VaultCategory.all,
                          title: 'Any File',
                          subtitle: 'Auto-Sort All',
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickAndImport('auto', moveOriginal);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    BouncyTap(
                      key: const ValueKey('sf_add_secret_note'),
                      onTap: () {
                        Navigator.pop(ctx);
                        _openCreateNoteDialog();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: theme.lavenderCard,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.edit_note_rounded,
                                color: theme.primary, size: 20),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Write Encrypted Secret Note',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: theme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openAppsAddChoice(bool moveOriginal) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final theme = widget.theme;
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
          decoration: BoxDecoration(
            color: theme.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        VaultCategory.apps.accentColor(theme).withValues(alpha: 0.16),
                    child: Icon(Icons.apps_rounded,
                        color: VaultCategory.apps.accentColor(theme)),
                  ),
                  title: Text('Vault Installed Device Apps',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800, color: theme.text)),
                  subtitle: Text(
                      'Encrypts APK backup inside Secure Folder + optional home screen hide',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary)),
                  onTap: () => Navigator.pop(ctx, 'installed'),
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: theme.primary.withValues(alpha: 0.16),
                    child: Icon(Icons.android_rounded, color: theme.primary),
                  ),
                  title: Text('Import APK File from Storage',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w800, color: theme.text)),
                  subtitle: Text(
                      'Pick .apk / .xapk installer files from Downloads or folders',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary)),
                  onTap: () => Navigator.pop(ctx, 'apk'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || choice == null) return;
    if (choice == 'installed') {
      final pkgs = await showModalBottomSheet<List<String>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => VaultInstalledAppsPickerSheet(theme: widget.theme),
      );
      if (!mounted || pkgs == null || pkgs.isEmpty) return;
      setState(() {
        _isImporting = true;
        _importProgress = VaultImportProgress(
          current: 0,
          total: pkgs.length,
          name: 'Encrypting APKs...',
          progress: 0.0,
        );
      });
      final res = await _service.importInstalledApps(pkgs);
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _importProgress = null;
      });
      await _loadItems();
      if (!mounted) return;
      final cnt = (res['importedCount'] as num?)?.toInt() ?? 0;
      _showToast('Encrypted $cnt app${cnt == 1 ? '' : 's'} into Secure Folder');
    } else if (choice == 'apk') {
      await _pickAndImport('apps', moveOriginal);
    }
  }

  Future<void> _pickAndImport(String category, bool moveOriginal) async {
    final picked = await _service.pickFiles(category);
    if (!mounted) return;
    if (picked['ok'] != true) {
      if (picked['error'] != null) {
        _showToast(picked['error'].toString());
      }
      return;
    }

    final rawFiles = picked['files'];
    if (rawFiles is! List || rawFiles.isEmpty) return;
    final uris = <String>[];
    for (final f in rawFiles) {
      if (f is Map && f['uri'] != null) {
        uris.add(f['uri'].toString());
      }
    }
    if (uris.isEmpty) return;

    setState(() {
      _isImporting = true;
      _importProgress = VaultImportProgress(
        current: 0,
        total: uris.length,
        name: 'Encrypting...',
        progress: 0.0,
      );
    });

    final res = await _service.importUris(
      uris: uris,
      category: category,
      moveOriginal: moveOriginal,
    );
    if (!mounted) return;
    setState(() {
      _isImporting = false;
      _importProgress = null;
    });

    await _loadItems();
    if (!mounted) return;
    if (res['ok'] == true) {
      SoundService().playSuccess();
      final imp = (res['importedCount'] as num?)?.toInt() ?? 0;
      final del = (res['originalsDeleted'] as num?)?.toInt() ?? 0;
      final msg = moveOriginal && del > 0
          ? 'Encrypted $imp file${imp == 1 ? '' : 's'} & hid $del original${del == 1 ? '' : 's'}'
          : 'Encrypted $imp file${imp == 1 ? '' : 's'} into Secure Folder';
      _showToast(msg);
    } else if (res['error'] != null) {
      _showToast(res['error'].toString());
    }
  }

  Future<void> _openCreateNoteDialog() async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = widget.theme;
        return AlertDialog(
          backgroundColor: theme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(
            'New Encrypted Note',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: theme.text),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: GoogleFonts.plusJakartaSans(color: theme.text),
                  decoration: InputDecoration(
                    labelText: 'Title (e.g. Bank_PINs)',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 6,
                  minLines: 4,
                  style: GoogleFonts.plusJakartaSans(color: theme.text),
                  decoration: InputDecoration(
                    labelText: 'Secret Note Content',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final body = bodyCtrl.text;
                if (body.trim().isEmpty) return;
                final res = await _service.createEncryptedNote(
                  title: titleCtrl.text.trim(),
                  body: body,
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx, res['ok'] == true);
              },
              child: const Text('Encrypt & Save'),
            ),
          ],
        );
      },
    );
    if (created == true && mounted) {
      SoundService().playSuccess();
      await _loadItems();
      _showToast('Encrypted note saved inside Documents');
    }
  }

  Future<void> _openItem(VaultItem item) async {
    SoundService().playClick();
    switch (item.category) {
      case VaultCategory.photos:
        final photos = _items
            .where((e) => e.category == VaultCategory.photos)
            .toList();
        final idx = photos.indexWhere((e) => e.id == item.id).clamp(0, photos.length - 1);
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => VaultPhotoViewerDialog(
              photos: photos,
              initialIndex: idx,
              theme: widget.theme,
              onRestore: (p) => _restoreSingleItem(p),
              onDelete: (p) => _deleteSingleItem(p),
              onToggleStar: (p) => _toggleItemStar(p),
            ),
          ),
        );
        break;
      case VaultCategory.videos:
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => VaultVideoPlayerSheet(
              item: item,
              theme: widget.theme,
            ),
          ),
        );
        break;
      case VaultCategory.audio:
        final audios =
            _items.where((e) => e.category == VaultCategory.audio).toList();
        final idx = audios.indexWhere((e) => e.id == item.id).clamp(0, audios.length - 1);
        await showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => VaultAudioPlayerSheet(
            audioItems: audios,
            initialIndex: idx,
            theme: widget.theme,
          ),
        );
        break;
      case VaultCategory.documents:
      case VaultCategory.all:
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => VaultDocumentViewerSheet(
              item: item,
              theme: widget.theme,
              onRestore: () => _restoreSingleItem(item),
              onDelete: () => _deleteSingleItem(item),
            ),
          ),
        );
        break;
      case VaultCategory.apps:
        await _openAppActionSheet(item);
        break;
    }
  }

  Future<void> _openAppActionSheet(VaultItem item) async {
    final theme = widget.theme;
    final accent = VaultCategory.apps.accentColor(theme);
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
          decoration: BoxDecoration(
            color: theme.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 52,
                        height: 52,
                        child: VaultItemThumbnail(item: item, theme: theme),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.displayName,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                          Text(
                            '${item.packageName.isNotEmpty ? item.packageName : 'APK Package'}'
                            '${item.appVersion.isNotEmpty ? ' • v${item.appVersion}' : ''}'
                            ' • ${item.formattedSize}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.robotoMono(
                              fontSize: 11,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (item.packageName.isNotEmpty && item.isInstalledOnDevice)
                  ListTile(
                    leading: Icon(Icons.launch_rounded, color: accent),
                    title: Text('Open App from Secure Folder',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    onTap: () async {
                      Navigator.pop(ctx);
                      final r =
                          await _service.launchVaultedApp(item.packageName);
                      if (r['ok'] != true && r['error'] != null) {
                        _showToast(r['error'].toString());
                      }
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.install_mobile_rounded,
                      color: Color(0xFF10B981)),
                  title: Text(
                    item.isInstalledOnDevice
                        ? 'Reinstall / Restore APK Backup'
                        : 'Install App from Vault APK',
                    style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700, color: theme.text),
                  ),
                  subtitle: Text(
                    'Decrypts APK cleanly for Android installer',
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5, color: theme.textSecondary),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final r = await _service.installVaultedApk(item.id);
                    if (r['ok'] != true && r['error'] != null) {
                      _showToast(r['error'].toString());
                    }
                  },
                ),
                if (item.packageName.isNotEmpty && item.isInstalledOnDevice)
                  ListTile(
                    leading: const Icon(Icons.visibility_off_rounded,
                        color: Color(0xFFF59E0B)),
                    title: Text('Hide Public Copy (Uninstall from Home)',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text(
                      'Encrypted APK stays safe inside Secure Folder so you can reinstall anytime',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary),
                    ),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _service
                          .promptUninstallPublicApp(item.packageName);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.unarchive_rounded,
                      color: Color(0xFF0EA5E9)),
                  title: Text('Export APK to Downloads',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700, color: theme.text)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _restoreSingleItem(item);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_forever_rounded,
                      color: Color(0xFFF43F5E)),
                  title: Text('Shred from Vault',
                      style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFF43F5E))),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _deleteSingleItem(item);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _toggleItemStar(VaultItem item) async {
    final starred = await _service.toggleStar(item.id);
    if (!mounted || starred == null) return;
    setState(() {
      _items = _items
          .map((e) => e.id == item.id ? e.copyWith(isStarred: starred) : e)
          .toList();
    });
  }

  Future<void> _restoreSingleItem(VaultItem item) async {
    final res = await _service.restoreItems([item.id], removeFromVault: true);
    if (!mounted) return;
    await _loadItems();
    if (res['ok'] == true) {
      SoundService().playSuccess();
      _showToast('Restored "${item.displayName}" to public storage');
    }
  }

  Future<void> _deleteSingleItem(VaultItem item) async {
    final res = await _service.deleteItems([item.id]);
    if (!mounted) return;
    await _loadItems();
    if (res['ok'] == true) {
      SoundService().playClick();
      _showToast('Permanently shredded "${item.displayName}"');
    }
  }

  Future<void> _restoreSelected() async {
    if (_selectedIds.isEmpty) return;
    final ids = _selectedIds.toList();
    final res = await _service.restoreItems(ids, removeFromVault: true);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _isMultiSelect = false;
    });
    await _loadItems();
    if (res['ok'] == true) {
      SoundService().playSuccess();
      _showToast('Restored ${res['restoredCount'] ?? ids.length} item(s)');
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final ids = _selectedIds.toList();
    final res = await _service.deleteItems(ids);
    if (!mounted) return;
    setState(() {
      _selectedIds.clear();
      _isMultiSelect = false;
    });
    await _loadItems();
    if (res['ok'] == true) {
      SoundService().playClick();
      _showToast('Shredded ${res['deletedCount'] ?? ids.length} item(s)');
    }
  }

  Future<void> _showItemOptionsMenu(VaultItem item) async {
    SoundService().playTap();
    final theme = widget.theme;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        decoration: BoxDecoration(
          color: theme.bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: Icon(
                  item.isStarred
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  color: const Color(0xFFFACC15),
                ),
                title: Text(
                    item.isStarred ? 'Remove Star' : 'Star as Favorite',
                    style: GoogleFonts.plusJakartaSans(color: theme.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _toggleItemStar(item);
                },
              ),
              ListTile(
                leading:
                    Icon(Icons.drive_file_rename_outline_rounded, color: theme.primary),
                title: Text('Rename',
                    style: GoogleFonts.plusJakartaSans(color: theme.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _renameItemDialog(item);
                },
              ),
              ListTile(
                leading: Icon(Icons.ios_share_rounded, color: theme.text),
                title: Text('Share Encrypted Copy',
                    style: GoogleFonts.plusJakartaSans(color: theme.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _service.shareItem(item.id);
                },
              ),
              ListTile(
                leading: const Icon(Icons.unarchive_rounded,
                    color: Color(0xFF10B981)),
                title: Text('Unhide / Restore to Device',
                    style: GoogleFonts.plusJakartaSans(color: theme.text)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _restoreSingleItem(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever_rounded,
                    color: Color(0xFFF43F5E)),
                title: Text('Shred Permanently',
                    style: GoogleFonts.plusJakartaSans(
                        color: const Color(0xFFF43F5E))),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _deleteSingleItem(item);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameItemDialog(VaultItem item) async {
    final ctrl = TextEditingController(text: item.displayName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Rename Item',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: widget.theme.text)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: GoogleFonts.plusJakartaSans(color: widget.theme.text),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName != null && newName.isNotEmpty) {
      await _service.renameItem(item.id, newName);
      if (mounted) await _loadItems();
    }
  }

  void _openSettingsSheet() {
    SoundService().playClick();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VaultSettingsSheet(
        theme: widget.theme,
        status: _status,
        onStatusChanged: (st) {
          setState(() {
            _status = st;
            _keypadDigits =
                _service.generateKeypadDigits(scramble: st.scrambleEnabled);
          });
          _syncShakeListener();
        },
        onVaultDestroyed: () {
          _initLoad();
        },
      ),
    );
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.plusJakartaSans(fontSize: 13)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  List<VaultItem> get _visibleItems {
    final list = _items.where((item) {
      if (_activeCategory != VaultCategory.all &&
          item.category != _activeCategory) {
        return false;
      }
      if (_starredOnly && !item.isStarred) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!item.displayName.toLowerCase().contains(q) &&
            !item.extension.toLowerCase().contains(q) &&
            !item.packageName.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    switch (_sortMode) {
      case _VaultSortMode.newest:
        list.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
        break;
      case _VaultSortMode.largest:
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case _VaultSortMode.name:
        list.sort((a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
        break;
    }
    return list;
  }

  // =========================================================================
  // BUILD
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    if (_loading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: theme.primary),
            const SizedBox(height: 12),
            Text(
              'Initializing Hardware Vault...',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (!_status.isSetup) {
      return _buildSetupView(theme);
    }

    if (!_status.isUnlocked) {
      return _buildLockGateView(theme);
    }

    return _buildUnlockedVaultView(theme);
  }

  // =========================================================================
  // VIEW 1: FIRST-TIME VAULT FORGE SETUP
  // =========================================================================
  Widget _buildSetupView(StationeryTheme theme) {
    final currentLen =
        _setupConfirmStep ? _setupPinConfirm.length : _setupPinFirst.length;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        children: [
          SecureVaultCoreArt(
            state: _artState,
            pinProgress: currentLen,
            pinLength: _setupPinLength,
            scrambleActive: _setupScramble,
            biometricReady: _setupBiometric && _status.biometricEnrolled,
            theme: theme,
            size: 148,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: theme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'AES-256-GCM • ANDROID KEYSTORE',
              style: GoogleFonts.robotoMono(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: theme.primary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _setupConfirmStep
                ? 'Confirm Your $_setupPinLength-Digit Vault PIN'
                : 'Create Your Master Vault PIN',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _setupConfirmStep
                ? 'Re-enter your PIN to seal your encrypted vault'
                : 'Locks Photos, Videos, Audio, Documents & Apps safely',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: theme.textSecondary,
            ),
          ),
          const SizedBox(height: 14),

          // PIN Dots
          _buildPinDotsRow(
            theme: theme,
            length: _setupPinLength,
            enteredCount: currentLen,
            isError: _setupError != null,
          ),
          if (_setupError != null) ...[
            const SizedBox(height: 8),
            Text(
              _setupError!,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: const Color(0xFFF43F5E),
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Setup Options Card (before/during PIN entry)
          if (!_setupConfirmStep)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 14),
              decoration:
                  theme.doodleCard(color: theme.cardBg, borderRadius: 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'PIN Length',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: theme.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _MiniSegmentPill(
                        theme: theme,
                        label: '4 Digits',
                        selected: _setupPinLength == 4,
                        onTap: () => setState(() {
                          _setupPinLength = 4;
                          _setupPinFirst = '';
                        }),
                      ),
                      const SizedBox(width: 6),
                      _MiniSegmentPill(
                        theme: theme,
                        label: '6 Digits',
                        selected: _setupPinLength == 6,
                        onTap: () => setState(() {
                          _setupPinLength = 6;
                          _setupPinFirst = '';
                        }),
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  _SetupToggleRow(
                    key: const ValueKey('sf_setup_scramble_toggle'),
                    theme: theme,
                    icon: Icons.shuffle_rounded,
                    title: 'Scramble PIN Keypad',
                    subtitle: 'Numbers shuffle positions every unlock',
                    value: _setupScramble,
                    onChanged: (v) => setState(() => _setupScramble = v),
                  ),
                  if (_setupScramble)
                    _SetupToggleRow(
                      key: const ValueKey('sf_setup_ultra_scramble_toggle'),
                      theme: theme,
                      icon: Icons.cyclone_rounded,
                      title: 'Ultra-Scramble (Every Tap)',
                      subtitle: 'Reshuffle digits after each tap',
                      value: _setupScrambleEveryTap,
                      onChanged: (v) =>
                          setState(() => _setupScrambleEveryTap = v),
                    ),
                  _SetupToggleRow(
                    key: const ValueKey('sf_setup_biometric_toggle'),
                    theme: theme,
                    icon: Icons.fingerprint_rounded,
                    title: '${_status.biometricLabel} Unlock',
                    subtitle: _status.biometricEnrolled
                        ? 'Unlock rapidly with your device fingerprint'
                        : 'No fingerprint enrolled on this device yet',
                    value: _setupBiometric && _status.biometricEnrolled,
                    onChanged: _status.biometricEnrolled
                        ? (v) => setState(() => _setupBiometric = v)
                        : null,
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextButton.icon(
                onPressed: () {
                  SoundService().playClick();
                  setState(() {
                    _setupConfirmStep = false;
                    _setupPinFirst = '';
                    _setupPinConfirm = '';
                    _setupError = null;
                  });
                },
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Start Over'),
              ),
            ),

          // Numeric Setup Keypad
          _buildNumericKeypad(
            theme: theme,
            digits: const [1, 2, 3, 4, 5, 6, 7, 8, 9, 0],
            onDigit: _onSetupDigitTap,
            onBackspace: _onSetupBackspace,
            showBiometric: false,
            showScrambleIcon: false,
            keyPrefix: 'sf_setup_digit_',
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // VIEW 2: ARMORED LOCK GATE (SCRAMBLE PIN + FINGERPRINT)
  // =========================================================================
  Widget _buildLockGateView(StationeryTheme theme) {
    final bool lockedOut = _status.lockoutRemainingSec > 0;

    const digitKeys = [
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (int d = 0; d <= 9; d++)
          SingleActivator(digitKeys[d]): () => _onLockDigitTap(d),
        const SingleActivator(LogicalKeyboardKey.backspace): _onLockBackspace,
      },
      child: Focus(
        autofocus: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            children: [
              // Vault Cryptex Core Art
              SecureVaultCoreArt(
                state: _artState,
                pinProgress: _enteredPin.length,
                pinLength: _status.pinLength,
                scrambleActive: _status.scrambleEnabled,
                biometricReady: _status.biometricEnabled && !lockedOut,
                theme: theme,
                size: 164,
                onTap: _status.biometricEnabled && !lockedOut
                    ? _triggerBiometricUnlock
                    : null,
              ),
              const SizedBox(height: 6),

              // Enhanced Security Badge
              SecurityBadgeWidget(
                isLocked: true,
                biometricEnabled: _status.biometricEnabled,
                scrambleEnabled: _status.scrambleEnabled,
                theme: theme,
              ),
              const SizedBox(height: 12),

              Text(
                lockedOut
                    ? 'Security Cooldown (${_status.lockoutRemainingSec}s)'
                    : 'Enter ${_status.pinLength}-Digit Vault PIN',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: lockedOut ? const Color(0xFFF43F5E) : theme.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                lockedOut
                    ? 'Too many incorrect attempts. Vault keys locked.'
                    : (_status.biometricEnabled
                        ? 'Use scrambled keypad or tap fingerprint sensor'
                        : 'Zero files accessible until decrypted'),
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 14),

              // PIN Dots Indicator
              _buildPinDotsRow(
                theme: theme,
                length: _status.pinLength,
                enteredCount: _enteredPin.length,
                isError: _lockError != null || lockedOut,
              ),

              if (_lockError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _lockError!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFF43F5E),
                  ),
                ),
              ],
              const SizedBox(height: 18),

              // Scramble PIN Keypad + Fingerprint Action
              _buildNumericKeypad(
                theme: theme,
                digits: _keypadDigits,
                onDigit: _onLockDigitTap,
                onBackspace: _onLockBackspace,
                showBiometric: _status.biometricEnabled && !lockedOut,
                onBiometricTap: _triggerBiometricUnlock,
                showScrambleIcon: _status.scrambleEnabled,
                onScrambleTap: _reshuffleKeypad,
                keyPrefix: 'sf_keypad_digit_',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinDotsRow({
    required StationeryTheme theme,
    required int length,
    required int enteredCount,
    required bool isError,
  }) {
    final activeColor = isError ? const Color(0xFFF43F5E) : theme.primary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(length, (i) {
        final filled = i < enteredCount;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 7),
          width: filled ? 18 : 14,
          height: filled ? 18 : 14,
          decoration: BoxDecoration(
            color: filled ? activeColor : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(
              color: filled ? activeColor : theme.border,
              width: 2.0,
            ),
            boxShadow: filled
                ? [
                    BoxShadow(
                      color: activeColor.withValues(alpha: 0.45),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
        );
      }),
    );
  }

  Widget _buildNumericKeypad({
    required StationeryTheme theme,
    required List<int> digits,
    required ValueChanged<int> onDigit,
    required VoidCallback onBackspace,
    required bool showBiometric,
    VoidCallback? onBiometricTap,
    required bool showScrambleIcon,
    VoidCallback? onScrambleTap,
    required String keyPrefix,
  }) {
    // 3x4 keypad grid: rows 0..2 use digits[0..8], bottom row uses [LeftSlot, digits[9], Backspace]
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 310),
      child: Column(
        children: [
          for (int row = 0; row < 3; row++) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (int col = 0; col < 3; col++)
                  _buildDigitKey(
                    theme: theme,
                    digit: digits[row * 3 + col],
                    onTap: () => onDigit(digits[row * 3 + col]),
                    keyPrefix: keyPrefix,
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Bottom-left: Fingerprint OR Reshuffle Scramble button OR Spacer
              if (showBiometric)
                BouncyTap(
                  key: const ValueKey('sf_keypad_biometric'),
                  onTap: onBiometricTap,
                  scaleFraction: 0.90,
                  child: Container(
                    width: 74,
                    height: 60,
                    decoration: BoxDecoration(
                      color: theme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: theme.primary.withValues(alpha: 0.5)),
                    ),
                    child: Icon(
                      Icons.fingerprint_rounded,
                      size: 30,
                      color: theme.primary,
                    ),
                  ),
                )
              else if (showScrambleIcon)
                BouncyTap(
                  onTap: onScrambleTap,
                  scaleFraction: 0.90,
                  child: Container(
                    width: 74,
                    height: 60,
                    decoration: BoxDecoration(
                      color: theme.cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.border),
                    ),
                    child: Icon(
                      Icons.shuffle_rounded,
                      size: 22,
                      color: theme.primary,
                    ),
                  ),
                )
              else
                const SizedBox(width: 74, height: 60),

              // Bottom-center: 10th digit
              _buildDigitKey(
                theme: theme,
                digit: digits[9],
                onTap: () => onDigit(digits[9]),
                keyPrefix: keyPrefix,
              ),

              // Bottom-right: Backspace
              BouncyTap(
                key: const ValueKey('sf_keypad_backspace'),
                onTap: onBackspace,
                scaleFraction: 0.90,
                child: Container(
                  width: 74,
                  height: 60,
                  decoration: BoxDecoration(
                    color: theme.cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.border),
                  ),
                  child: Icon(
                    Icons.backspace_outlined,
                    size: 22,
                    color: theme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDigitKey({
    required StationeryTheme theme,
    required int digit,
    required VoidCallback onTap,
    required String keyPrefix,
  }) {
    return BouncyTap(
      key: ValueKey('$keyPrefix$digit'),
      onTap: onTap,
      scaleFraction: 0.90,
      child: Container(
        width: 74,
        height: 60,
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: theme.border, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: theme.isDark ? 0.25 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: Text(
              '$digit',
              key: ValueKey('digit_label_$digit'),
              style: GoogleFonts.jetBrainsMono(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // VIEW 3: UNLOCKED VAULT (CATEGORY SHOWCASE, FILES, APPS & ART)
  // =========================================================================
  Widget _buildUnlockedVaultView(StationeryTheme theme) {
    final visible = _visibleItems;

    return Stack(
      children: [
        Column(
          children: [
            // Intruder Alert Banner (if there are failed attempts)
            if (_status.intruderCount > 0 && !_intruderBannerDismissed)
              IntruderAlertBanner(
                intruderCount: _status.intruderCount,
                theme: theme,
                onDismiss: () {
                  setState(() => _intruderBannerDismissed = true);
                },
              ),
            // Top Tactical Vault Bar with Enhanced Security Badge
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  SecurityBadgeWidget(
                    isLocked: false,
                    biometricEnabled: _status.biometricEnabled,
                    scrambleEnabled: _status.scrambleEnabled,
                    theme: theme,
                  ),
                  const Spacer(),
                  BouncyTap(
                    key: const ValueKey('sf_lock_now_btn'),
                    onTap: _lockVaultNow,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFF43F5E).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFF43F5E)),
                          const SizedBox(width: 6),
                          Text(
                            'Lock Vault',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFF43F5E),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Header Action Buttons
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  _HeaderIconBtn(
                    icon: _starredOnly
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    active: _starredOnly,
                    activeColor: const Color(0xFFFACC15),
                    theme: theme,
                    onTap: () {
                      SoundService().playTap();
                      setState(() => _starredOnly = !_starredOnly);
                    },
                  ),
                  const SizedBox(width: 6),
                  _HeaderIconBtn(
                    icon: Icons.search_rounded,
                    active: _showSearch,
                    activeColor: theme.primary,
                    theme: theme,
                    onTap: () {
                      SoundService().playTap();
                      setState(() {
                        _showSearch = !_showSearch;
                        if (!_showSearch) {
                          _searchCtrl.clear();
                          _searchQuery = '';
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                  _HeaderIconBtn(
                    key: const ValueKey('sf_settings_btn'),
                    icon: Icons.tune_rounded,
                    active: false,
                    activeColor: theme.primary,
                    theme: theme,
                    onTap: _openSettingsSheet,
                  ),
                ],
              ),
            ),

            // Search Input Bar (collapsible)
            if (_showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5, color: theme.text),
                  decoration: InputDecoration(
                    hintText: 'Search encrypted files, notes, or apps...',
                    hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5, color: theme.textSecondary),
                    prefixIcon:
                        Icon(Icons.search_rounded, color: theme.primary, size: 19),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: Icon(Icons.close_rounded,
                                size: 18, color: theme.textSecondary),
                          )
                        : null,
                    filled: true,
                    fillColor: theme.cardBg,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: theme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: theme.border),
                    ),
                  ),
                ),
              ),

            // Live Import Progress Banner
            if (_isImporting && _importProgress != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.primary.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.enhanced_encryption_rounded,
                            size: 16, color: theme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Encrypting (${_importProgress!.current}/${_importProgress!.total}): ${_importProgress!.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: _importProgress!.progress > 0
                            ? _importProgress!.progress
                            : null,
                        backgroundColor: theme.border,
                        color: theme.primary,
                        minHeight: 5,
                      ),
                    ),
                  ],
                ),
              ),

            // Scrollable Vault Body
            Expanded(
              child: RefreshIndicator(
                color: theme.primary,
                onRefresh: _loadItems,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  children: [
                    // Hero Vault Chamber Art + Storage Breakdown
                    _buildVaultHeroShowcase(theme),
                    const SizedBox(height: 14),

                    // Category Showcase Cards
                    _buildCategoryShowcaseStrip(theme),
                    const SizedBox(height: 12),

                    // Sort + Multi-Select Controls
                    if (_items.isNotEmpty) _buildToolbarRow(theme, visible),

                    // Vault Items Showcase
                    if (visible.isEmpty)
                      _buildEmptyState(theme)
                    else
                      _buildCategoryContent(theme, visible),
                  ],
                ),
              ),
            ),
          ],
        ),

        // Bottom Multi-Select Bar OR + Add to Vault Floating Dock
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: _isMultiSelect
              ? _buildMultiSelectDock(theme)
              : Center(
                  child: BouncyTap(
                    key: const ValueKey('sf_add_to_vault_btn'),
                    onTap: _openAddSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [theme.primary, theme.primaryDark],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: theme.primary.withValues(alpha: 0.36),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add_circle_outline_rounded,
                              color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Add to Vault',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildVaultHeroShowcase(StationeryTheme theme) {
    const categories = [
      VaultCategory.photos,
      VaultCategory.videos,
      VaultCategory.audio,
      VaultCategory.documents,
      VaultCategory.apps,
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.lavenderCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_items.length} Encrypted Item${_items.length == 1 ? '' : 's'}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: theme.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${VaultItem.formatBytes(_totalBytes)} locked in hardware vault',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        _MiniChip(
                          label: _status.scrambleEnabled
                              ? 'Scramble PIN'
                              : 'Standard PIN',
                          color: theme.primary,
                          theme: theme,
                        ),
                        if (_status.biometricEnabled)
                          _MiniChip(
                            label: 'Fingerprint',
                            color: const Color(0xFF10B981),
                            theme: theme,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              VaultChamberBannerArt(theme: theme, totalItems: _items.length),
            ],
          ),
          const SizedBox(height: 12),

          // 5-Category Segmented Storage Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: _totalBytes <= 0
                  ? Container(color: theme.border.withValues(alpha: 0.6))
                  : Row(
                      children: [
                        for (final cat in categories)
                          if ((_bytesByCategory[cat] ?? 0) > 0)
                            Expanded(
                              flex: math.max(
                                  1,
                                  (((_bytesByCategory[cat] ?? 0) * 1000) ~/
                                      _totalBytes)),
                              child: Container(color: cat.accentColor(theme)),
                            ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: categories.map((cat) {
              final cnt = _counts[cat] ?? 0;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: cat.accentColor(theme),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${cat.shortLabel} ($cnt)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryShowcaseStrip(StationeryTheme theme) {
    return SizedBox(
      height: 110,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: VaultCategory.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, idx) {
          final cat = VaultCategory.values[idx];
          final selected = _activeCategory == cat;
          final cnt = _counts[cat] ?? 0;
          final bytes = _bytesByCategory[cat] ?? 0;

          return EnhancedCategoryCard(
            key: ValueKey('sf_cat_${cat.key}'),
            category: cat,
            count: cnt,
            sizeLabel: VaultItem.formatBytes(bytes),
            theme: theme,
            isSelected: selected,
            onTap: () {
              SoundService().playTap();
              setState(() => _activeCategory = cat);
            },
          );
        },
      ),
    );
  }

  Widget _buildToolbarRow(StationeryTheme theme, List<VaultItem> visible) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final mode in _VaultSortMode.values) ...[
                    BouncyTap(
                      onTap: () {
                        SoundService().playTap();
                        setState(() => _sortMode = mode);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _sortMode == mode
                              ? theme.primary.withValues(alpha: 0.16)
                              : theme.cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                _sortMode == mode ? theme.primary : theme.border,
                          ),
                        ),
                        child: Text(
                          mode == _VaultSortMode.newest
                              ? 'Newest'
                              : (mode == _VaultSortMode.largest
                                  ? 'Largest'
                                  : 'Name'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _sortMode == mode
                                ? theme.primary
                                : theme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          if (_isMultiSelect)
            TextButton(
              onPressed: () {
                setState(() {
                  if (_selectedIds.length == visible.length) {
                    _selectedIds.clear();
                  } else {
                    _selectedIds
                      ..clear()
                      ..addAll(visible.map((e) => e.id));
                  }
                });
              },
              child: Text(
                _selectedIds.length == visible.length ? 'None' : 'Select All',
                style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ),
          BouncyTap(
            onTap: () {
              SoundService().playTap();
              setState(() {
                _isMultiSelect = !_isMultiSelect;
                if (!_isMultiSelect) _selectedIds.clear();
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _isMultiSelect
                    ? theme.primary
                    : theme.cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: _isMultiSelect ? theme.primary : theme.border),
              ),
              child: Text(
                _isMultiSelect ? 'Done' : 'Select',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: _isMultiSelect ? Colors.white : theme.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: theme.doodleCard(color: theme.cardBg, borderRadius: 24),
      child: Column(
        children: [
          VaultEmptyStateArt(category: _activeCategory, theme: theme),
          const SizedBox(height: 12),
          Text(
            _searchQuery.isNotEmpty
                ? 'No Matching Encrypted Items'
                : _activeCategory.emptyTitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _searchQuery.isNotEmpty
                ? 'Try a different keyword or clear the search filter.'
                : _activeCategory.emptySubtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: theme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryContent(StationeryTheme theme, List<VaultItem> list) {
    if (_activeCategory == VaultCategory.photos) {
      return _buildPhotosGrid(theme, list);
    }
    if (_activeCategory == VaultCategory.videos) {
      return _buildVideosGrid(theme, list);
    }
    return Column(
      children: list.map((item) => _buildRichItemCard(theme, item)).toList(),
    );
  }

  Widget _buildPhotosGrid(StationeryTheme theme, List<VaultItem> photos) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: photos.length,
      itemBuilder: (context, idx) {
        final item = photos[idx];
        final sel = _selectedIds.contains(item.id);
        return BouncyTap(
          onTap: () {
            if (_isMultiSelect) {
              setState(() {
                if (sel) {
                  _selectedIds.remove(item.id);
                } else {
                  _selectedIds.add(item.id);
                }
              });
            } else {
              _openItem(item);
            }
          },
          onLongPress: () {
            if (!_isMultiSelect) {
              _showItemOptionsMenu(item);
            }
          },
          child: Container(
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: sel ? theme.primary : theme.border,
                width: sel ? 2.2 : 1.0,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  VaultItemThumbnail(item: item, theme: theme),
                  if (item.isStarred)
                    const Positioned(
                      top: 6,
                      left: 6,
                      child: Icon(Icons.star_rounded,
                          size: 16, color: Color(0xFFFACC15)),
                    ),
                  if (_isMultiSelect)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Icon(
                        sel
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: sel ? theme.primary : Colors.white,
                        size: 20,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVideosGrid(StationeryTheme theme, List<VaultItem> videos) {
    final accent = VaultCategory.videos.accentColor(theme);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.92,
      ),
      itemCount: videos.length,
      itemBuilder: (context, idx) {
        final item = videos[idx];
        final sel = _selectedIds.contains(item.id);
        return BouncyTap(
          onTap: () {
            if (_isMultiSelect) {
              setState(() {
                if (sel) {
                  _selectedIds.remove(item.id);
                } else {
                  _selectedIds.add(item.id);
                }
              });
            } else {
              _openItem(item);
            }
          },
          onLongPress: () => _showItemOptionsMenu(item),
          child: Container(
            decoration: BoxDecoration(
              color: theme.cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: sel ? theme.primary : theme.border,
                width: sel ? 2.0 : 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(17)),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        VaultItemThumbnail(item: item, theme: theme),
                        Center(
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded,
                                color: Colors.white, size: 24),
                          ),
                        ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.formattedDuration,
                              style: GoogleFonts.robotoMono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        if (_isMultiSelect)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Icon(
                              sel
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: sel ? theme.primary : Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.formattedSize,
                        style: GoogleFonts.robotoMono(
                          fontSize: 10,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRichItemCard(StationeryTheme theme, VaultItem item) {
    final accent = item.category.accentColor(theme);
    final sel = _selectedIds.contains(item.id);
    final dateStr = DateFormat('dd MMM yy')
        .format(DateTime.fromMillisecondsSinceEpoch(item.createdAtMs));

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: BouncyTap(
        onTap: () {
          if (_isMultiSelect) {
            setState(() {
              if (sel) {
                _selectedIds.remove(item.id);
              } else {
                _selectedIds.add(item.id);
              }
            });
          } else {
            _openItem(item);
          }
        },
        onLongPress: () => _showItemOptionsMenu(item),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: sel ? theme.primary.withValues(alpha: 0.12) : theme.cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: sel ? theme.primary : theme.border,
              width: sel ? 1.6 : 1.1,
            ),
          ),
          child: Row(
            children: [
              // Thumbnail or Custom Category Art Icon
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                clipBehavior: Clip.antiAlias,
                child: item.hasThumbnail
                    ? VaultItemThumbnail(item: item, theme: theme)
                    : Center(
                        child: VaultCategoryArtIcon(
                          category: item.category,
                          theme: theme,
                          size: 32,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: theme.text,
                            ),
                          ),
                        ),
                        if (item.isStarred)
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(Icons.star_rounded,
                                size: 15, color: Color(0xFFFACC15)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.category == VaultCategory.apps
                                ? (item.isInstalledOnDevice
                                    ? 'INSTALLED'
                                    : 'APK VAULT')
                                : item.extension.isNotEmpty
                                    ? item.extension.toUpperCase()
                                    : item.category.shortLabel.toUpperCase(),
                            style: GoogleFonts.robotoMono(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.durationMs > 0
                                ? '${item.formattedDuration} • ${item.formattedSize}'
                                : '${item.formattedSize} • $dateStr',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.robotoMono(
                              fontSize: 10.5,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (item.notePreview.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.notePreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_isMultiSelect)
                Icon(
                  sel
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: sel ? theme.primary : theme.textSecondary,
                )
              else
                IconButton(
                  onPressed: () => _showItemOptionsMenu(item),
                  icon: Icon(Icons.more_vert_rounded,
                      color: theme.textSecondary, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMultiSelectDock(StationeryTheme theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Text(
            '${_selectedIds.length} selected',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const Spacer(),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _selectedIds.isEmpty ? null : _restoreSelected,
            icon: const Icon(Icons.unarchive_rounded, size: 17),
            label: const Text('Restore'),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF43F5E),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
            icon: const Icon(Icons.delete_forever_rounded, size: 17),
            label: const Text('Shred'),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final StationeryTheme theme;

  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.robotoMono(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final String label;
  final Color color;
  final StationeryTheme theme;

  const _MiniChip({
    required this.label,
    required this.color,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _MiniSegmentPill extends StatelessWidget {
  final StationeryTheme theme;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MiniSegmentPill({
    required this.theme,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      onTap: () {
        SoundService().playTap();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? theme.primary : theme.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : theme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _SetupToggleRow extends StatelessWidget {
  final StationeryTheme theme;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SetupToggleRow({
    super.key,
    required this.theme,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 19, color: theme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: theme.text,
                  ),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    color: theme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: theme.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final bool active;
  final Color activeColor;
  final StationeryTheme theme;
  final VoidCallback onTap;

  const _HeaderIconBtn({
    super.key,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: active ? activeColor.withValues(alpha: 0.16) : theme.cardBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active ? activeColor : theme.border,
          ),
        ),
        child: Icon(
          icon,
          size: 18,
          color: active ? activeColor : theme.text,
        ),
      ),
    );
  }
}

class _AddCategoryTile extends StatelessWidget {
  final StationeryTheme theme;
  final VaultCategory category;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AddCategoryTile({
    super.key,
    required this.theme,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = category.accentColor(theme);
    return BouncyTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: theme.cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.border, width: 1.2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            VaultCategoryArtIcon(
              category: category,
              theme: theme,
              size: 36,
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 9.5,
                color: accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
