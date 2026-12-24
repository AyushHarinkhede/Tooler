import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'minimal_2d_illustrations.dart';
import 'tooler_hover_sheet.dart';

/// Metadata item describing a Home tool for layout customization.
class HomeToolEntry {
  final String id;
  final String title;
  final String iconType;
  final String category;

  const HomeToolEntry({
    required this.id,
    required this.title,
    required this.iconType,
    required this.category,
  });
}

/// Callback payload whenever the user updates their Home layout.
class HomeLayoutConfig {
  final List<String> order;
  final List<String> hiddenIds;
  final List<String> pinnedIds;
  final List<String> recentIds;

  const HomeLayoutConfig({
    required this.order,
    required this.hiddenIds,
    required this.pinnedIds,
    required this.recentIds,
  });
}

/// Slide-up hover sheet for pinning, hiding/showing, reordering, and resetting Home tools.
class CustomizeHomeSheet extends StatefulWidget {
  final StationeryTheme theme;
  final List<HomeToolEntry> tools;
  final HomeLayoutConfig initialConfig;
  final List<String> defaultOrder;
  final ValueChanged<HomeLayoutConfig> onChanged;

  const CustomizeHomeSheet({
    super.key,
    required this.theme,
    required this.tools,
    required this.initialConfig,
    required this.defaultOrder,
    required this.onChanged,
  });

  static Future<HomeLayoutConfig?> show({
    required BuildContext context,
    required StationeryTheme theme,
    required List<HomeToolEntry> tools,
    required HomeLayoutConfig initialConfig,
    required List<String> defaultOrder,
    required ValueChanged<HomeLayoutConfig> onChanged,
  }) {
    return ToolerHoverSheet.show<HomeLayoutConfig>(
      context: context,
      title: 'Customize Home',
      subtitle: 'Pin, Hide & Reorder Tools',
      tag: 'Layout',
      theme: theme,
      child: CustomizeHomeSheet(
        theme: theme,
        tools: tools,
        initialConfig: initialConfig,
        defaultOrder: defaultOrder,
        onChanged: onChanged,
      ),
    );
  }

  @override
  State<CustomizeHomeSheet> createState() => _CustomizeHomeSheetState();
}

class _CustomizeHomeSheetState extends State<CustomizeHomeSheet> {
  late List<String> _order;
  late Set<String> _hidden;
  late List<String> _pinned;
  late List<String> _recent;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _order = List<String>.from(widget.initialConfig.order);
    _hidden = Set<String>.from(widget.initialConfig.hiddenIds);
    _pinned = List<String>.from(widget.initialConfig.pinnedIds);
    _recent = List<String>.from(widget.initialConfig.recentIds);
  }

  Map<String, HomeToolEntry> get _byId => {
        for (final t in widget.tools) t.id: t,
      };

  Future<void> _persistAndNotify() async {
    final config = HomeLayoutConfig(
      order: List<String>.from(_order),
      hiddenIds: _hidden.toList(),
      pinnedIds: List<String>.from(_pinned),
      recentIds: List<String>.from(_recent),
    );
    await StorageService().saveToolOrder(config.order);
    await StorageService().saveHiddenToolIds(config.hiddenIds);
    await StorageService().savePinnedToolIds(config.pinnedIds);
    await StorageService().saveRecentToolIds(config.recentIds);
    widget.onChanged(config);
  }

  void _togglePin(String id) {
    SoundService().playTap();
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    setState(() {
      if (_pinned.contains(id)) {
        _pinned.remove(id);
      } else {
        _pinned.add(id);
        _hidden.remove(id); // Pinned tools stay visible in Home grid.
      }
    });
    _persistAndNotify();
  }

  void _toggleHidden(String id) {
    SoundService().playTap();
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    setState(() {
      if (_hidden.contains(id)) {
        _hidden.remove(id);
      } else {
        _hidden.add(id);
        _pinned.remove(id);
      }
    });
    _persistAndNotify();
  }

  void _moveItem(String id, int delta) {
    final idx = _order.indexOf(id);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, _order.length - 1);
    if (target == idx) return;
    SoundService().playTap();
    if (SoundService().hapticsEnabled) HapticFeedback.lightImpact();
    setState(() {
      final item = _order.removeAt(idx);
      _order.insert(target, item);
    });
    _persistAndNotify();
  }

  void _clearRecent() {
    SoundService().playClick();
    setState(() {
      _recent.clear();
    });
    _persistAndNotify();
  }

  void _resetLayout() {
    SoundService().playSpecialClick();
    setState(() {
      _order = List<String>.from(widget.defaultOrder);
      _hidden.clear();
      _pinned.clear();
      _recent.clear();
    });
    _persistAndNotify();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isDark = theme.isDark;
    final byId = _byId;
    final visibleIds = _order.where((id) {
      final entry = byId[id];
      if (entry == null) return false;
      if (_filter.isEmpty) return true;
      return entry.title.toLowerCase().contains(_filter) ||
          entry.category.toLowerCase().contains(_filter);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Summary metrics + Reset / Clear Recents
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.lavenderCard,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
                  border: Border.all(
                    color: theme.primary.withValues(alpha: 0.25),
                    width: 1.1,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_pinned.length} pinned • ${_hidden.length} hidden • ${_recent.length} recent',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                    if (_recent.isNotEmpty) ...[
                      BouncyTap(
                        onTap: _clearRecent,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          child: Text(
                            'Clear Recents',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: theme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    BouncyTap(
                      key: const ValueKey('customize_home_reset_btn'),
                      onTap: _resetLayout,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: theme.cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.border, width: 1),
                        ),
                        child: Text(
                          'Reset',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: theme.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Quick filter bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusControl),
                  border: Border.all(color: theme.border, width: 1.1),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded,
                        size: 18, color: theme.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        onChanged: (v) =>
                            setState(() => _filter = v.trim().toLowerCase()),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: theme.text,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 11),
                          hintText: 'Filter tools to pin, hide or reorder',
                          hintStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            color: theme.textSecondary.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            itemCount: visibleIds.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final id = visibleIds[index];
              final entry = byId[id]!;
              final fullIdx = _order.indexOf(id);
              final isPinned = _pinned.contains(id);
              final isHidden = _hidden.contains(id);

              return Container(
                key: ValueKey('customize_row_$id'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: theme.cardBg,
                  borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
                  border: Border.all(
                    color: isPinned
                        ? theme.primary.withValues(alpha: 0.55)
                        : theme.border,
                    width: isPinned ? 1.4 : 1.1,
                  ),
                ),
                child: Row(
                  children: [
                    Opacity(
                      opacity: isHidden ? 0.40 : 1.0,
                      child: Minimal2DIcon(
                        type: entry.iconType,
                        size: 34,
                        bubbleColor: theme.lavenderBubble,
                        accentColor: theme.primary,
                        isDark: isDark,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Opacity(
                        opacity: isHidden ? 0.52 : 1.0,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              entry.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: theme.text,
                                decoration: isHidden
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              isPinned
                                  ? 'Pinned • ${entry.category}'
                                  : (isHidden
                                      ? 'Hidden from Home (searchable)'
                                      : entry.category),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isPinned
                                    ? theme.primary
                                    : theme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Move Up / Down
                    if (_filter.isEmpty) ...[
                      _MiniIconBtn(
                        icon: Icons.keyboard_arrow_up_rounded,
                        tooltip: 'Move up',
                        color: fullIdx > 0
                            ? theme.textSecondary
                            : theme.border,
                        onTap: fullIdx > 0 ? () => _moveItem(id, -1) : null,
                      ),
                      _MiniIconBtn(
                        icon: Icons.keyboard_arrow_down_rounded,
                        tooltip: 'Move down',
                        color: fullIdx < _order.length - 1
                            ? theme.textSecondary
                            : theme.border,
                        onTap: fullIdx < _order.length - 1
                            ? () => _moveItem(id, 1)
                            : null,
                      ),
                    ],
                    // Pin / Unpin
                    _MiniIconBtn(
                      key: ValueKey('pin_btn_$id'),
                      icon: isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      tooltip: isPinned ? 'Unpin tool' : 'Pin tool',
                      color: isPinned ? theme.primary : theme.textSecondary,
                      bgColor: isPinned
                          ? theme.primary.withValues(alpha: 0.14)
                          : null,
                      onTap: () => _togglePin(id),
                    ),
                    const SizedBox(width: 2),
                    // Hide / Show
                    _MiniIconBtn(
                      key: ValueKey('hide_btn_$id'),
                      icon: isHidden
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      tooltip: isHidden ? 'Show on Home' : 'Hide from Home',
                      color: isHidden
                          ? const Color(0xFFE11D48)
                          : theme.textSecondary,
                      bgColor: isHidden
                          ? const Color(0xFFE11D48).withValues(alpha: 0.12)
                          : null,
                      onTap: () => _toggleHidden(id),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final Color? bgColor;
  final VoidCallback? onTap;

  const _MiniIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    this.bgColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: BouncyTap(
        onTap: onTap,
        scaleFraction: 0.86,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: bgColor ?? Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}
