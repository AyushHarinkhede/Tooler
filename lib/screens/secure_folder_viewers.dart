import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../models/secure_vault_models.dart';
import '../services/secure_vault_service.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import '../widgets_3d/bouncy_tap.dart';
import '../widgets_3d/exif_metadata_sheet.dart';
import '../widgets_3d/secure_vault_art.dart';

class VaultItemThumbnail extends StatefulWidget {
  final VaultItem item;
  final StationeryTheme theme;
  final BoxFit fit;
  final double iconSize;

  const VaultItemThumbnail({
    super.key,
    required this.item,
    required this.theme,
    this.fit = BoxFit.cover,
    this.iconSize = 30,
  });

  @override
  State<VaultItemThumbnail> createState() => _VaultItemThumbnailState();
}

class _VaultItemThumbnailState extends State<VaultItemThumbnail> {
  Uint8List? _bytes;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant VaultItemThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.item.hasThumbnail != widget.item.hasThumbnail) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    if (!widget.item.hasThumbnail) return;
    setState(() => _loading = true);
    final data = await SecureVaultService().getThumbnailBytes(widget.item.id);
    if (!mounted) return;
    setState(() {
      _bytes = data;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null && _bytes!.isNotEmpty) {
      return Image.memory(
        _bytes!,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallbackArt(),
      );
    }
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: widget.item.category.accentColor(widget.theme),
          ),
        ),
      );
    }
    return _fallbackArt();
  }

  Widget _fallbackArt() {
    return Center(
      child: VaultCategoryArtIcon(
        category: widget.item.category,
        theme: widget.theme,
        size: widget.iconSize,
      ),
    );
  }
}

class VaultPhotoViewerDialog extends StatefulWidget {
  final List<VaultItem> photos;
  final int initialIndex;
  final StationeryTheme theme;
  final Future<void> Function(VaultItem item) onRestore;
  final Future<void> Function(VaultItem item) onDelete;
  final Future<void> Function(VaultItem item) onToggleStar;

  const VaultPhotoViewerDialog({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.theme,
    required this.onRestore,
    required this.onDelete,
    required this.onToggleStar,
  });

  @override
  State<VaultPhotoViewerDialog> createState() => _VaultPhotoViewerDialogState();
}

class _VaultPhotoViewerDialogState extends State<VaultPhotoViewerDialog> {
  late final PageController _pageCtrl;
  late int _index;
  final Map<String, Uint8List> _decodedMap = {};
  final Set<String> _loadingIds = {};
  String? _error;
  StreamSubscription<String>? _lockSub;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.photos.length - 1);
    _pageCtrl = PageController(initialPage: _index);
    _lockSub = SecureVaultService().onLockedStream.listen((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
    _loadPhoto(_index);
  }

  @override
  void dispose() {
    _lockSub?.cancel();
    _pageCtrl.dispose();
    _decodedMap.clear();
    super.dispose();
  }

  Future<void> _loadPhoto(int idx) async {
    if (idx < 0 || idx >= widget.photos.length) return;
    final item = widget.photos[idx];
    if (_decodedMap.containsKey(item.id) || _loadingIds.contains(item.id)) return;
    setState(() {
      _loadingIds.add(item.id);
      _error = null;
    });
    final res = await SecureVaultService()
        .getDecryptedBytes(item.id, maxBytes: 42 * 1024 * 1024);
    if (!mounted) return;
    setState(() {
      _loadingIds.remove(item.id);
      if (res['ok'] == true && res['bytes'] is Uint8List) {
        _decodedMap[item.id] = res['bytes'] as Uint8List;
      } else {
        _error = res['error']?.toString() ?? 'Unable to decrypt photo';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.photos[_index];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      SoundService().playClick();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${_index + 1}/${widget.photos.length} • ${item.formattedSize}'
                          '${item.width > 0 ? ' • ${item.width}×${item.height}' : ''}',
                          style: GoogleFonts.robotoMono(
                            fontSize: 11,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () async {
                      SoundService().playClick();
                      await widget.onToggleStar(item);
                      if (mounted) setState(() {});
                    },
                    icon: Icon(
                      item.isStarred
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: item.isStarred ? const Color(0xFFFACC15) : Colors.white70,
                    ),
                  ),
                  IconButton(
                    onPressed: () async {
                      SoundService().playClick();
                      await SecureVaultService().shareItem(item.id);
                    },
                    icon: const Icon(Icons.ios_share_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageCtrl,
                itemCount: widget.photos.length,
                onPageChanged: (i) {
                  setState(() => _index = i);
                  _loadPhoto(i);
                },
                itemBuilder: (context, i) {
                  final p = widget.photos[i];
                  final bytes = _decodedMap[p.id];
                  if (bytes != null) {
                    return InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 5.0,
                      child: Center(
                        child: Image.memory(
                          bytes,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        ),
                      ),
                    );
                  }
                  if (_loadingIds.contains(p.id)) {
                    return const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    );
                  }
                  return Center(
                    child: Text(
                      _error ?? 'Decrypting...',
                      style: GoogleFonts.plusJakartaSans(color: Colors.white70),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _DarkActionChip(
                    icon: Icons.privacy_tip_outlined,
                    label: 'EXIF',
                    color: widget.theme.primary,
                    onTap: () {
                      ExifMetadataSheet.show(
                        context: context,
                        theme: widget.theme,
                        initialBytes: _decodedMap[item.id],
                        initialName: item.displayName,
                      );
                    },
                  ),
                  _DarkActionChip(
                    icon: Icons.unarchive_rounded,
                    label: 'Unhide',
                    color: const Color(0xFF10B981),
                    onTap: () async {
                      final nav = Navigator.of(context);
                      await widget.onRestore(item);
                      if (mounted) nav.pop();
                    },
                  ),
                  _DarkActionChip(
                    icon: Icons.delete_forever_rounded,
                    label: 'Shred',
                    color: const Color(0xFFF43F5E),
                    onTap: () async {
                      final nav = Navigator.of(context);
                      await widget.onDelete(item);
                      if (mounted) nav.pop();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DarkActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _DarkActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      onTap: () {
        SoundService().playClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 7),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VaultVideoPlayerSheet extends StatefulWidget {
  final VaultItem item;
  final StationeryTheme theme;

  const VaultVideoPlayerSheet({
    super.key,
    required this.item,
    required this.theme,
  });

  @override
  State<VaultVideoPlayerSheet> createState() => _VaultVideoPlayerSheetState();
}

class _VaultVideoPlayerSheetState extends State<VaultVideoPlayerSheet> {
  final SecureVaultService _service = SecureVaultService();
  StreamSubscription<VaultMediaState>? _stateSub;
  StreamSubscription<String>? _lockSub;

  int _textureId = -1;
  bool _isPlaying = false;
  int _posMs = 0;
  int _durMs = 0;
  int _videoW = 16;
  int _videoH = 9;
  int _rotation = 0;
  double _speed = 1.0;
  bool _muted = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service.ensureEventListener();
    _lockSub = _service.onLockedStream.listen((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
    _stateSub = _service.mediaStateStream.listen((st) {
      if (!mounted || st.itemId != widget.item.id) return;
      if (st.error != null) {
        setState(() {
          _error = st.error;
          _loading = false;
          _isPlaying = false;
        });
        return;
      }
      setState(() {
        _isPlaying = st.isPlaying;
        _posMs = st.positionMs;
        if (st.durationMs > 0) _durMs = st.durationMs;
        if (st.width > 0 && st.height > 0) {
          _videoW = st.width;
          _videoH = st.height;
        }
        _rotation = st.rotation;
      });
    });
    _startPlayback();
  }

  Future<void> _startPlayback() async {
    final res = await _service.openMediaPlayer(
      itemId: widget.item.id,
      isVideo: true,
    );
    if (!mounted) return;
    if (res['ok'] == true) {
      setState(() {
        _textureId = (res['textureId'] as num?)?.toInt() ?? -1;
        _durMs = (res['durationMs'] as num?)?.toInt() ?? widget.item.durationMs;
        final w = (res['width'] as num?)?.toInt() ?? widget.item.width;
        final h = (res['height'] as num?)?.toInt() ?? widget.item.height;
        if (w > 0 && h > 0) {
          _videoW = w;
          _videoH = h;
        }
        _rotation = (res['rotation'] as num?)?.toInt() ?? widget.item.rotation;
        _isPlaying = true;
        _loading = false;
      });
    } else {
      setState(() {
        _loading = false;
        _error = res['error']?.toString() ?? 'Unable to play video';
      });
    }
  }

  @override
  void dispose() {
    _lockSub?.cancel();
    _stateSub?.cancel();
    _service.stopMediaPlayback();
    super.dispose();
  }

  String _fmt(int ms) {
    final s = (ms ~/ 1000).clamp(0, 999999);
    final m = s ~/ 60;
    final rem = s % 60;
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final bool swapped = _rotation == 90 || _rotation == 270;
    final double ratio = (_videoW > 0 && _videoH > 0)
        ? (swapped ? _videoH / _videoW : _videoW / _videoH)
        : 16 / 9;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      SoundService().playClick();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.arrow_back_ios_new_rounded,
                        color: Colors.white, size: 20),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'AES-256 Zero-Disk Encrypted Stream',
                          style: GoogleFonts.robotoMono(
                            fontSize: 10,
                            color: const Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ),
                  ),
                  BouncyTap(
                    onTap: () async {
                      SoundService().playClick();
                      final speeds = [0.5, 1.0, 1.25, 1.5, 2.0];
                      final next =
                          speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
                      setState(() => _speed = next);
                      await _service.setMediaSpeed(next);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_speed}x',
                        style: GoogleFonts.robotoMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () async {
                      SoundService().playClick();
                      setState(() => _muted = !_muted);
                      await _service.setMediaMuted(_muted);
                    },
                    icon: Icon(
                      _muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : _error != null
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white70),
                            ),
                          )
                        : (_textureId >= 0
                            ? AspectRatio(
                                aspectRatio: ratio.clamp(0.3, 3.0),
                                child: RotatedBox(
                                  quarterTurns: (_rotation ~/ 90) % 4,
                                  child: Texture(textureId: _textureId),
                                ),
                              )
                            : const SizedBox.shrink()),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
              decoration: const BoxDecoration(
                color: Color(0xFF111115),
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        _fmt(_posMs),
                        style: GoogleFonts.robotoMono(
                            fontSize: 11, color: Colors.white70),
                      ),
                      Expanded(
                        child: Slider(
                          value: _durMs > 0
                              ? (_posMs / _durMs).clamp(0.0, 1.0)
                              : 0.0,
                          activeColor: widget.theme.primary,
                          inactiveColor: Colors.white24,
                          onChanged: (v) {
                            if (_durMs <= 0) return;
                            final target = (v * _durMs).round();
                            setState(() => _posMs = target);
                            _service.seekMedia(target);
                          },
                        ),
                      ),
                      Text(
                        _fmt(_durMs),
                        style: GoogleFonts.robotoMono(
                            fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        iconSize: 30,
                        color: Colors.white70,
                        onPressed: () {
                          SoundService().playTap();
                          _service.seekMedia((_posMs - 10000).clamp(0, _durMs));
                        },
                        icon: const Icon(Icons.replay_10_rounded),
                      ),
                      const SizedBox(width: 18),
                      BouncyTap(
                        onTap: () async {
                          SoundService().playClick();
                          final res = await _service.toggleMediaPlayPause();
                          if (res['ok'] == true &&
                              res['isPlaying'] is bool &&
                              mounted) {
                            setState(
                                () => _isPlaying = res['isPlaying'] as bool);
                          }
                        },
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            color: widget.theme.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      IconButton(
                        iconSize: 30,
                        color: Colors.white70,
                        onPressed: () {
                          SoundService().playTap();
                          _service.seekMedia((_posMs + 10000).clamp(0, _durMs));
                        },
                        icon: const Icon(Icons.forward_10_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VaultAudioPlayerSheet extends StatefulWidget {
  final List<VaultItem> audioItems;
  final int initialIndex;
  final StationeryTheme theme;

  const VaultAudioPlayerSheet({
    super.key,
    required this.audioItems,
    required this.initialIndex,
    required this.theme,
  });

  @override
  State<VaultAudioPlayerSheet> createState() => _VaultAudioPlayerSheetState();
}

class _VaultAudioPlayerSheetState extends State<VaultAudioPlayerSheet> {
  final SecureVaultService _service = SecureVaultService();
  StreamSubscription<VaultMediaState>? _stateSub;
  StreamSubscription<String>? _lockSub;
  late int _index;
  bool _isPlaying = false;
  int _posMs = 0;
  int _durMs = 0;
  double _speed = 1.0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.audioItems.length - 1);
    _service.ensureEventListener();
    _lockSub = _service.onLockedStream.listen((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
    _stateSub = _service.mediaStateStream.listen((st) {
      final item = widget.audioItems[_index];
      if (!mounted || st.itemId != item.id) return;
      if (st.error != null) {
        setState(() {
          _error = st.error;
          _loading = false;
          _isPlaying = false;
        });
        return;
      }
      setState(() {
        _isPlaying = st.isPlaying;
        _posMs = st.positionMs;
        if (st.durationMs > 0) _durMs = st.durationMs;
      });
    });
    _playIndex(_index);
  }

  Future<void> _playIndex(int idx) async {
    final item = widget.audioItems[idx];
    setState(() {
      _index = idx;
      _loading = true;
      _error = null;
      _posMs = 0;
      _durMs = item.durationMs;
    });
    final res = await _service.openMediaPlayer(itemId: item.id, isVideo: false);
    if (!mounted) return;
    if (res['ok'] == true) {
      setState(() {
        _durMs = (res['durationMs'] as num?)?.toInt() ?? item.durationMs;
        _isPlaying = true;
        _loading = false;
      });
    } else {
      setState(() {
        _loading = false;
        _error = res['error']?.toString() ?? 'Unable to play encrypted audio';
      });
    }
  }

  @override
  void dispose() {
    _lockSub?.cancel();
    _stateSub?.cancel();
    _service.stopMediaPlayback();
    super.dispose();
  }

  String _fmt(int ms) {
    final s = (ms ~/ 1000).clamp(0, 999999);
    final m = s ~/ 60;
    final rem = s % 60;
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final item = widget.audioItems[_index];
    final accent = VaultCategory.audio.accentColor(theme);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 4.5,
            decoration: BoxDecoration(
              color: theme.border,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 16),
          VaultAudioVinylArt(
            isPlaying: _isPlaying && !_loading,
            theme: theme,
            accent: accent,
          ),
          const SizedBox(height: 14),
          Text(
            item.displayName,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: theme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${item.extension.toUpperCase()} • ${item.formattedSize} • ENCRYPTED STREAM',
            style: GoogleFonts.robotoMono(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: const Color(0xFFF43F5E),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Text(_fmt(_posMs),
                  style: GoogleFonts.robotoMono(
                      fontSize: 11, color: theme.textSecondary)),
              Expanded(
                child: Slider(
                  value:
                      _durMs > 0 ? (_posMs / _durMs).clamp(0.0, 1.0) : 0.0,
                  activeColor: accent,
                  inactiveColor: theme.border,
                  onChanged: (v) {
                    if (_durMs <= 0) return;
                    final target = (v * _durMs).round();
                    setState(() => _posMs = target);
                    _service.seekMedia(target);
                  },
                ),
              ),
              Text(_fmt(_durMs),
                  style: GoogleFonts.robotoMono(
                      fontSize: 11, color: theme.textSecondary)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              BouncyTap(
                onTap: () async {
                  SoundService().playClick();
                  final speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                  final next =
                      speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
                  setState(() => _speed = next);
                  await _service.setMediaSpeed(next);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    '${_speed}x',
                    style: GoogleFonts.robotoMono(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                onPressed: widget.audioItems.length > 1
                    ? () {
                        SoundService().playClick();
                        _playIndex((_index - 1 + widget.audioItems.length) %
                            widget.audioItems.length);
                      }
                    : null,
                icon: Icon(Icons.skip_previous_rounded,
                    size: 28, color: theme.text),
              ),
              const SizedBox(width: 6),
              BouncyTap(
                onTap: () async {
                  SoundService().playClick();
                  final res = await _service.toggleMediaPlayPause();
                  if (res['ok'] == true &&
                      res['isPlaying'] is bool &&
                      mounted) {
                    setState(() => _isPlaying = res['isPlaying'] as bool);
                  }
                },
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: _loading
                      ? const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          ),
                        )
                      : Icon(
                          _isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 32,
                          color: Colors.white,
                        ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: widget.audioItems.length > 1
                    ? () {
                        SoundService().playClick();
                        _playIndex((_index + 1) % widget.audioItems.length);
                      }
                    : null,
                icon: Icon(Icons.skip_next_rounded, size: 28, color: theme.text),
              ),
              const SizedBox(width: 12),
              IconButton(
                onPressed: () {
                  SoundService().playTap();
                  _service.seekMedia((_posMs + 10000).clamp(0, _durMs));
                },
                icon: Icon(Icons.forward_10_rounded,
                    size: 24, color: theme.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class VaultDocumentViewerSheet extends StatefulWidget {
  final VaultItem item;
  final StationeryTheme theme;
  final Future<void> Function() onRestore;
  final Future<void> Function() onDelete;

  const VaultDocumentViewerSheet({
    super.key,
    required this.item,
    required this.theme,
    required this.onRestore,
    required this.onDelete,
  });

  @override
  State<VaultDocumentViewerSheet> createState() =>
      _VaultDocumentViewerSheetState();
}

class _VaultDocumentViewerSheetState extends State<VaultDocumentViewerSheet> {
  bool _loading = true;
  String? _error;

  int _pageIndex = 0;
  int _pageCount = 1;
  Uint8List? _pdfPngBytes;

  String? _textContent;
  double _fontSize = 14.0;
  StreamSubscription<String>? _lockSub;

  @override
  void initState() {
    super.initState();
    _lockSub = SecureVaultService().onLockedStream.listen((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
    _loadDocument();
  }

  @override
  void dispose() {
    _lockSub?.cancel();
    super.dispose();
  }

  Future<void> _loadDocument() async {
    if (widget.item.isPdf) {
      await _loadPdfPage(0);
    } else if (widget.item.isTextLike) {
      final res = await SecureVaultService()
          .getDecryptedBytes(widget.item.id, maxBytes: 4 * 1024 * 1024);
      if (!mounted) return;
      if (res['ok'] == true && res['bytes'] is Uint8List) {
        final raw = res['bytes'] as Uint8List;
        setState(() {
          _textContent = utf8.decode(raw, allowMalformed: true);
          _loading = false;
        });
      } else {
        setState(() {
          _error = res['error']?.toString() ?? 'Unable to decrypt document';
          _loading = false;
        });
      }
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadPdfPage(int page) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await SecureVaultService().renderPdfPage(
      itemId: widget.item.id,
      pageIndex: page,
      widthPx: 1120,
    );
    if (!mounted) return;
    if (res['ok'] == true && res['pngBytes'] is Uint8List) {
      setState(() {
        _pageIndex = (res['pageIndex'] as num?)?.toInt() ?? page;
        _pageCount = (res['pageCount'] as num?)?.toInt() ?? 1;
        _pdfPngBytes = res['pngBytes'] as Uint8List;
        _loading = false;
      });
    } else {
      setState(() {
        _error = res['error']?.toString() ?? 'Unable to render PDF';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final accent = VaultCategory.documents.accentColor(theme);

    return Scaffold(
      backgroundColor: theme.bg,
      appBar: AppBar(
        backgroundColor: theme.cardBg,
        elevation: 0,
        leading: IconButton(
          onPressed: () {
            SoundService().playClick();
            Navigator.pop(context);
          },
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: theme.text, size: 18),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.item.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: theme.text,
              ),
            ),
            Text(
              '${widget.item.extension.toUpperCase()} • ${widget.item.formattedSize} • Encrypted',
              style: GoogleFonts.robotoMono(
                fontSize: 10,
                color: accent,
              ),
            ),
          ],
        ),
        actions: [
          if (_textContent != null)
            IconButton(
              tooltip: 'Copy text',
              onPressed: () {
                SoundService().playSuccess();
                Clipboard.setData(ClipboardData(text: _textContent!));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Text copied to clipboard'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              icon: Icon(Icons.copy_rounded, color: theme.text, size: 20),
            ),
          IconButton(
            tooltip: 'Share',
            onPressed: () {
              SoundService().playClick();
              SecureVaultService().shareItem(widget.item.id);
            },
            icon: Icon(Icons.ios_share_rounded, color: theme.text, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: accent))
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                                color: theme.textSecondary),
                          ),
                        ),
                      )
                    : _buildBody(theme, accent),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: theme.cardBg,
              border: Border(top: BorderSide(color: theme.border)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  if (widget.item.isPdf && _pageCount > 1) ...[
                    IconButton(
                      onPressed: _pageIndex > 0
                          ? () => _loadPdfPage(_pageIndex - 1)
                          : null,
                      icon: Icon(Icons.chevron_left_rounded, color: theme.text),
                    ),
                    Text(
                      '${_pageIndex + 1} / $_pageCount',
                      style: GoogleFonts.robotoMono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.text,
                      ),
                    ),
                    IconButton(
                      onPressed: _pageIndex < _pageCount - 1
                          ? () => _loadPdfPage(_pageIndex + 1)
                          : null,
                      icon: Icon(Icons.chevron_right_rounded, color: theme.text),
                    ),
                    const Spacer(),
                  ] else if (_textContent != null) ...[
                    IconButton(
                      onPressed: () => setState(
                          () => _fontSize = (_fontSize - 1).clamp(11.0, 22.0)),
                      icon: Icon(Icons.text_decrease_rounded,
                          color: theme.text, size: 19),
                    ),
                    IconButton(
                      onPressed: () => setState(
                          () => _fontSize = (_fontSize + 1).clamp(11.0, 22.0)),
                      icon: Icon(Icons.text_increase_rounded,
                          color: theme.text, size: 19),
                    ),
                    const Spacer(),
                  ] else
                    const Spacer(),
                  TextButton.icon(
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      await widget.onRestore();
                      if (mounted) nav.pop();
                    },
                    icon: const Icon(Icons.unarchive_rounded,
                        size: 18, color: Color(0xFF10B981)),
                    label: Text(
                      'Restore',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF10B981),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      await widget.onDelete();
                      if (mounted) nav.pop();
                    },
                    icon: const Icon(Icons.delete_forever_rounded,
                        size: 18, color: Color(0xFFF43F5E)),
                    label: Text(
                      'Shred',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFF43F5E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(StationeryTheme theme, Color accent) {
    if (widget.item.isPdf && _pdfPngBytes != null) {
      return InteractiveViewer(
        minScale: 0.8,
        maxScale: 4.5,
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 14,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_pdfPngBytes!, fit: BoxFit.contain),
            ),
          ),
        ),
      );
    }

    if (_textContent != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: SelectableText(
          _textContent!,
          style: GoogleFonts.jetBrainsMono(
            fontSize: _fontSize,
            height: 1.55,
            color: theme.text,
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: theme.doodleCard(color: theme.cardBg, borderRadius: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              VaultCategoryArtIcon(
                category: VaultCategory.documents,
                theme: theme,
                size: 68,
              ),
              const SizedBox(height: 14),
              Text(
                widget.item.displayName,
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: theme.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Encrypted ${widget.item.extension.toUpperCase()} document (${widget.item.formattedSize}).\nUse Share to preview in an external app or Restore to export safely.',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  color: theme.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  SoundService().playClick();
                  SecureVaultService().shareItem(widget.item.id);
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open / Share Securely'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VaultInstalledAppsPickerSheet extends StatefulWidget {
  final StationeryTheme theme;

  const VaultInstalledAppsPickerSheet({super.key, required this.theme});

  @override
  State<VaultInstalledAppsPickerSheet> createState() =>
      _VaultInstalledAppsPickerSheetState();
}

class _VaultInstalledAppsPickerSheetState
    extends State<VaultInstalledAppsPickerSheet> {
  List<VaultInstalledApp> _apps = const [];
  final Set<String> _selectedPkgs = {};
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  Future<void> _loadApps() async {
    final list = await SecureVaultService().getInstalledApps();
    if (!mounted) return;
    setState(() {
      _apps = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final filtered = _query.isEmpty
        ? _apps
        : _apps
            .where((a) =>
                a.appName.toLowerCase().contains(_query) ||
                a.packageName.toLowerCase().contains(_query))
            .toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: theme.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: theme.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vault Installed Apps',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: theme.text,
                            ),
                          ),
                          Text(
                            'Encrypts APK backup inside Secure Folder',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              color: theme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_selectedPkgs.isNotEmpty)
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          SoundService().playSuccess();
                          Navigator.pop(context, _selectedPkgs.toList());
                        },
                        child: Text('Add (${_selectedPkgs.length})'),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5, color: theme.text),
                  decoration: InputDecoration(
                    hintText: 'Search installed apps...',
                    hintStyle: GoogleFonts.plusJakartaSans(
                        color: theme.textSecondary, fontSize: 13),
                    prefixIcon:
                        Icon(Icons.search_rounded, color: theme.textSecondary),
                    filled: true,
                    fillColor: theme.cardBg,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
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
              const SizedBox(height: 10),
              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(color: theme.primary))
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No installed user apps found',
                              style: GoogleFonts.plusJakartaSans(
                                  color: theme.textSecondary),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, i) {
                              final app = filtered[i];
                              final sel =
                                  _selectedPkgs.contains(app.packageName);
                              return BouncyTap(
                                onTap: () {
                                  SoundService().playTap();
                                  setState(() {
                                    if (sel) {
                                      _selectedPkgs.remove(app.packageName);
                                    } else {
                                      _selectedPkgs.add(app.packageName);
                                    }
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? theme.primary.withValues(alpha: 0.12)
                                        : theme.cardBg,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: sel ? theme.primary : theme.border,
                                      width: sel ? 1.5 : 1.0,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: app.iconBytes != null
                                            ? Image.memory(
                                                Uint8List.fromList(
                                                    app.iconBytes!),
                                                width: 40,
                                                height: 40)
                                            : VaultCategoryArtIcon(
                                                category: VaultCategory.apps,
                                                theme: theme,
                                                size: 40,
                                              ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              app.appName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.plusJakartaSans(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: theme.text,
                                              ),
                                            ),
                                            Text(
                                              'v${app.versionName} • ${VaultItem.formatBytes(app.sizeBytes)}',
                                              style: GoogleFonts.robotoMono(
                                                fontSize: 10.5,
                                                color: theme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        sel
                                            ? Icons.check_circle_rounded
                                            : Icons.radio_button_unchecked_rounded,
                                        color: sel
                                            ? theme.primary
                                            : theme.textSecondary,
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
  }
}

class VaultSettingsSheet extends StatefulWidget {
  final StationeryTheme theme;
  final VaultStatus status;
  final ValueChanged<VaultStatus> onStatusChanged;
  final VoidCallback onVaultDestroyed;

  const VaultSettingsSheet({
    super.key,
    required this.theme,
    required this.status,
    required this.onStatusChanged,
    required this.onVaultDestroyed,
  });

  @override
  State<VaultSettingsSheet> createState() => _VaultSettingsSheetState();
}

class _VaultSettingsSheetState extends State<VaultSettingsSheet> {
  late VaultStatus _st;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _st = widget.status;
  }

  Future<void> _update(Map<String, dynamic> patch) async {
    SoundService().playClick();
    setState(() => _busy = true);
    final res = await SecureVaultService().updateSettings(patch);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['ok'] == true && res['status'] is Map) {
      final updated = VaultStatus.fromMap(res['status'] as Map);
      setState(() => _st = updated);
      widget.onStatusChanged(updated);
    } else if (res['error'] != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['error'].toString())),
      );
    }
  }

  Future<void> _showChangePinDialog() async {
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    int targetLen = _st.pinLength;
    String? err;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          backgroundColor: widget.theme.cardBg,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(
            'Change Vault PIN',
            style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800, color: widget.theme.text),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 4, label: Text('4 Digits')),
                    ButtonSegment(value: 6, label: Text('6 Digits')),
                  ],
                  selected: {targetLen == 6 ? 6 : 4},
                  onSelectionChanged: (s) {
                    setDState(() => targetLen = s.first);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: curCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  style: GoogleFonts.robotoMono(color: widget.theme.text),
                  decoration: InputDecoration(
                    labelText: 'Current PIN',
                    counterText: '',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: targetLen,
                  style: GoogleFonts.robotoMono(color: widget.theme.text),
                  decoration: InputDecoration(
                    labelText: 'New $targetLen-Digit PIN',
                    counterText: '',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: targetLen,
                  style: GoogleFonts.robotoMono(color: widget.theme.text),
                  decoration: InputDecoration(
                    labelText: 'Confirm New PIN',
                    counterText: '',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    err!,
                    style: GoogleFonts.plusJakartaSans(
                        fontSize: 12, color: const Color(0xFFF43F5E)),
                  ),
                ],
              ],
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
              onPressed: () async {
                final cur = curCtrl.text.trim();
                final np = newCtrl.text.trim();
                final cp = confirmCtrl.text.trim();
                if (np.length != targetLen || !RegExp(r'^\d+$').hasMatch(np)) {
                  setDState(
                      () => err = 'Enter an exact $targetLen-digit numeric PIN');
                  return;
                }
                if (np != cp) {
                  setDState(() => err = 'New PIN confirmation does not match');
                  return;
                }
                final messenger = ScaffoldMessenger.of(context);
                final res = await SecureVaultService().changePin(
                  currentPin: cur,
                  newPin: np,
                  newPinLength: targetLen,
                );
                if (!ctx.mounted) return;
                if (res['ok'] == true && res['status'] is Map) {
                  final updated = VaultStatus.fromMap(res['status'] as Map);
                  if (mounted) {
                    setState(() => _st = updated);
                    widget.onStatusChanged(updated);
                  }
                  Navigator.pop(ctx);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Vault PIN updated')),
                  );
                } else {
                  setDState(() => err = res['error']?.toString() ?? 'Failed');
                }
              },
              child: const Text('Save PIN'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDestroyVault() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.theme.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Destroy Secure Folder?',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            color: const Color(0xFFF43F5E),
          ),
        ),
        content: Text(
          'This permanently shreds ALL encrypted photos, videos, audio, documents, and app backups inside your vault and resets the PIN. This cannot be undone.',
          style: GoogleFonts.plusJakartaSans(
              fontSize: 13, color: widget.theme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF43F5E),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Destroy Forever'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await SecureVaultService().destroyVault();
      if (!mounted) return;
      Navigator.pop(context);
      widget.onVaultDestroyed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: theme.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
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
                  Icon(Icons.shield_rounded, color: theme.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Vault Security Settings',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: theme.text,
                      ),
                    ),
                  ),
                  if (_busy)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _SectionCard(
                theme: theme,
                title: 'AUTHENTICATION & SCRAMBLE KEYPAD',
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.pin_rounded, color: theme.primary),
                    title: Text('Change Master PIN',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text('Currently ${_st.pinLength}-digit PBKDF2 PIN',
                        style: GoogleFonts.plusJakartaSans(
                            fontSize: 12, color: theme.textSecondary)),
                    trailing: Icon(Icons.chevron_right_rounded,
                        color: theme.textSecondary),
                    onTap: _showChangePinDialog,
                  ),
                  const Divider(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: theme.primary,
                    value: _st.scrambleEnabled,
                    onChanged: (v) => _update({'scrambleEnabled': v}),
                    title: Text('Scramble PIN Keypad',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text(
                      'Randomizes 0–9 positions on every unlock so nobody can trace finger positions',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary),
                    ),
                  ),
                  if (_st.scrambleEnabled)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: theme.primary,
                      value: _st.scrambleEveryTap,
                      onChanged: (v) => _update({'scrambleEveryTap': v}),
                      title: Text('Ultra-Scramble (Reshuffle Every Tap)',
                          style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700, color: theme.text)),
                      subtitle: Text(
                        'Shuffles keypad digits immediately after every single digit tap',
                        style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5, color: theme.textSecondary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _SectionCard(
                theme: theme,
                title: 'BIOMETRIC HARDWARE',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: theme.primary,
                    value: _st.biometricEnabled,
                    onChanged: _st.biometricEnrolled
                        ? (v) => _update({'biometricEnabled': v})
                        : null,
                    title: Text('${_st.biometricLabel} Unlock',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text(
                      _st.biometricEnrolled
                          ? 'Uses Android Keystore hardware slot + OS BiometricPrompt'
                          : 'Enroll a fingerprint in device Security settings first',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary),
                    ),
                  ),
                  if (_st.biometricEnabled)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: theme.primary,
                      value: _st.autoPromptBiometric,
                      onChanged: (v) => _update({'autoPromptBiometric': v}),
                      title: Text('Auto-Prompt on Open',
                          style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w700, color: theme.text)),
                      subtitle: Text(
                        'Immediately show fingerprint scanner when opening Secure Folder',
                        style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5, color: theme.textSecondary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _SectionCard(
                theme: theme,
                title: 'HARDENING & AUTO-LOCK',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: theme.primary,
                    value: _st.windowSecureEnabled,
                    onChanged: (v) => _update({'windowSecureEnabled': v}),
                    title: Text('Block Screenshots & Recents Preview',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text(
                      'Hardware FLAG_SECURE hides vault screen from captures & task switcher',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: theme.primary,
                    value: _st.shakeToLockEnabled,
                    onChanged: (v) => _update({'shakeToLockEnabled': v}),
                    title: Text('Shake Phone to Instant-Lock',
                        style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700, color: theme.text)),
                    subtitle: Text(
                      'Shaking device while inside vault immediately seals & wipes RAM keys',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5, color: theme.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Auto-Lock When Leaving App',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      (0, 'Immediate'),
                      (30, '30 sec'),
                      (60, '1 min'),
                      (300, '5 min'),
                    ].map((opt) {
                      final active = _st.autoLockSeconds == opt.$1;
                      return ChoiceChip(
                        label: Text(opt.$2),
                        selected: active,
                        selectedColor: theme.primary.withValues(alpha: 0.2),
                        onSelected: (_) => _update({'autoLockSeconds': opt.$1}),
                      );
                    }).toList(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SectionCard(
                theme: theme,
                title: 'INTRUDER ATTEMPT LOG (${_st.intruderEvents.length})',
                children: [
                  if (_st.intruderEvents.isEmpty)
                    Text(
                      'Zero unauthorized unlock attempts recorded.',
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 12, color: theme.textSecondary),
                    )
                  else ...[
                    for (final ev in _st.intruderEvents.reversed.take(8))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                size: 16, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Failed ${ev.method} attempt #${ev.attemptNumber}',
                                style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: theme.text),
                              ),
                            ),
                            Text(
                              DateFormat('dd MMM • hh:mm a').format(
                                DateTime.fromMillisecondsSinceEpoch(
                                    ev.timestampMs),
                              ),
                              style: GoogleFonts.robotoMono(
                                  fontSize: 10.5, color: theme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _update({'clearIntruderLog': true}),
                        child: const Text('Clear Log'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              BouncyTap(
                onTap: _confirmDestroyVault,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF43F5E).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.delete_sweep_rounded,
                          color: Color(0xFFF43F5E), size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Wipe & Destroy Secure Folder',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFF43F5E),
                        ),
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
  }
}

class _SectionCard extends StatelessWidget {
  final StationeryTheme theme;
  final String title;
  final List<Widget> children;

  const _SectionCard({
    required this.theme,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: theme.doodleCard(color: theme.cardBg, borderRadius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.robotoMono(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: theme.primary,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}
