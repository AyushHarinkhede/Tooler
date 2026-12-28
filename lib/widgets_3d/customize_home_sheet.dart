import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';
import 'minimal_2d_illustrations.dart';
import 'tooler_clock_widget_preview.dart';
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

/// Configuration for the top Home Screen clock card.
class HomeClockConfig {
  final bool showWeather;
  final bool showSteps;
  final bool showCurrency;
  final String style; // 'digital' or 'analog'
  final String dialMarkers; // 'ticks', 'dots', 'numbers', 'roman'
  final bool showDayWindow;
  final bool showDateWindow;
  final String windowPosition; // '3oclock' or '12_6'
  final bool showDayNightPhase;

  const HomeClockConfig({
    this.showWeather = true,
    this.showSteps = true,
    this.showCurrency = true,
    this.style = 'digital',
    this.dialMarkers = 'ticks',
    this.showDayWindow = false,
    this.showDateWindow = false,
    this.windowPosition = '3oclock',
    this.showDayNightPhase = false,
  });

  factory HomeClockConfig.fromMap(Map<String, dynamic> map) {
    final styleRaw = map['style']?.toString() ?? 'digital';
    final markersRaw = map['dialMarkers']?.toString() ?? 'ticks';
    final winPosRaw = map['windowPosition']?.toString() ?? '3oclock';
    return HomeClockConfig(
      showWeather: map['showWeather'] is bool ? map['showWeather'] as bool : true,
      showSteps: map['showSteps'] is bool ? map['showSteps'] as bool : true,
      showCurrency:
          map['showCurrency'] is bool ? map['showCurrency'] as bool : true,
      style: styleRaw == 'analog' ? 'analog' : 'digital',
      dialMarkers: const {'ticks', 'dots', 'numbers', 'roman'}.contains(markersRaw)
          ? markersRaw
          : 'ticks',
      showDayWindow: map['showDayWindow'] == true,
      showDateWindow: map['showDateWindow'] == true,
      windowPosition: winPosRaw == '12_6' ? '12_6' : '3oclock',
      showDayNightPhase: map['showDayNightPhase'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'showWeather': showWeather,
        'showSteps': showSteps,
        'showCurrency': showCurrency,
        'style': style,
        'dialMarkers': dialMarkers,
        'showDayWindow': showDayWindow,
        'showDateWindow': showDateWindow,
        'windowPosition': windowPosition,
        'showDayNightPhase': showDayNightPhase,
      };

  HomeClockConfig copyWith({
    bool? showWeather,
    bool? showSteps,
    bool? showCurrency,
    String? style,
    String? dialMarkers,
    bool? showDayWindow,
    bool? showDateWindow,
    String? windowPosition,
    bool? showDayNightPhase,
  }) {
    return HomeClockConfig(
      showWeather: showWeather ?? this.showWeather,
      showSteps: showSteps ?? this.showSteps,
      showCurrency: showCurrency ?? this.showCurrency,
      style: style ?? this.style,
      dialMarkers: dialMarkers ?? this.dialMarkers,
      showDayWindow: showDayWindow ?? this.showDayWindow,
      showDateWindow: showDateWindow ?? this.showDateWindow,
      windowPosition: windowPosition ?? this.windowPosition,
      showDayNightPhase: showDayNightPhase ?? this.showDayNightPhase,
    );
  }
}

/// Callback payload whenever the user updates their Home layout.
class HomeLayoutConfig {
  final List<String> order;
  final List<String> hiddenIds;
  final List<String> pinnedIds;
  final List<String> recentIds;
  final HomeClockConfig clockConfig;

  const HomeLayoutConfig({
    required this.order,
    required this.hiddenIds,
    required this.pinnedIds,
    required this.recentIds,
    this.clockConfig = const HomeClockConfig(),
  });
}

/// Slide-up hover sheet for configuring the Home clock card and drag-and-drop
/// reordering, pinning, hiding/showing, and resetting all Home tools.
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
      title: 'Home Layout',
      subtitle: '',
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
  late HomeClockConfig _clockConfig;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    _order = List<String>.from(widget.initialConfig.order);
    _hidden = Set<String>.from(widget.initialConfig.hiddenIds);
    _pinned = List<String>.from(widget.initialConfig.pinnedIds);
    _recent = List<String>.from(widget.initialConfig.recentIds);
    _clockConfig = widget.initialConfig.clockConfig;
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
      clockConfig: _clockConfig,
    );
    await StorageService().saveToolOrder(config.order);
    await StorageService().saveHiddenToolIds(config.hiddenIds);
    await StorageService().savePinnedToolIds(config.pinnedIds);
    await StorageService().saveRecentToolIds(config.recentIds);
    await StorageService().saveHomeClockConfigMap(config.clockConfig.toMap());
    widget.onChanged(config);
  }

  void _updateClockConfig(HomeClockConfig next) {
    SoundService().playClick();
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    setState(() => _clockConfig = next);
    _persistAndNotify();
  }

  void _togglePin(String id) {
    SoundService().playTap();
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    setState(() {
      if (_pinned.contains(id)) {
        _pinned.remove(id);
      } else {
        _pinned.add(id);
        _hidden.remove(id);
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

  void _onReorder(int oldIndex, int newIndex) {
    if (_filter.isNotEmpty) return;
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;
    SoundService().playTap();
    if (SoundService().hapticsEnabled) HapticFeedback.lightImpact();
    setState(() {
      final item = _order.removeAt(oldIndex);
      _order.insert(newIndex, item);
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
      _clockConfig = const HomeClockConfig();
    });
    _persistAndNotify();
  }

  Widget _buildClockEditorCard(StationeryTheme theme) {
    final bool isAnalog = _clockConfig.style == 'analog';
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return Container(
      key: const ValueKey('home_layout_clock_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.access_time_filled_rounded,
                  size: 18, color: theme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Home Clock',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: theme.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Digital vs Analog switch row
          Row(
            children: [
              Expanded(
                child: BouncyTap(
                  key: const ValueKey('home_clock_digital_btn'),
                  onTap: () =>
                      _updateClockConfig(_clockConfig.copyWith(style: 'digital')),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: !isAnalog ? theme.primary : theme.bg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: !isAnalog ? theme.primary : theme.border,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.pin_outlined,
                          size: 16,
                          color: !isAnalog ? onPrimary : theme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Digital',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: !isAnalog ? onPrimary : theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BouncyTap(
                  key: const ValueKey('home_clock_analog_btn'),
                  onTap: () =>
                      _updateClockConfig(_clockConfig.copyWith(style: 'analog')),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isAnalog ? theme.primary : theme.bg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: isAnalog ? theme.primary : theme.border,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.watch_later_outlined,
                          size: 16,
                          color: isAnalog ? onPrimary : theme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Analog',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isAnalog ? onPrimary : theme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isAnalog) ...[
            const SizedBox(height: 12),
            Center(
              child: ToolerClockWidgetPreview(
                clockStyle: 'circular',
                showDate: false,
                showWeather: false,
                showSteps: false,
                dialMarkers: _clockConfig.dialMarkers,
                showDayWindow: _clockConfig.showDayWindow,
                showDateWindow: _clockConfig.showDateWindow,
                windowPosition: _clockConfig.windowPosition,
                showDayNightPhase: _clockConfig.showDayNightPhase,
                cardBg: theme.cardBg,
                bubbleBg: theme.lavenderBubble,
                primary: theme.primary,
                ink: theme.text,
                border: theme.border,
                isDark: theme.isDark,
                dialSize: 132,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('home_clock_analog_panel'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _markerChip(theme, 'Ticks', 'ticks'),
                      const SizedBox(width: 6),
                      _markerChip(theme, 'Dots', 'dots'),
                      const SizedBox(width: 6),
                      _markerChip(theme, '123', 'numbers'),
                      const SizedBox(width: 6),
                      _markerChip(theme, 'I–XII', 'roman'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                  _compactSwitchRow(
                    key: const ValueKey('home_clock_toggle_day_window'),
                    theme: theme,
                    icon: Icons.today_rounded,
                    iconColor: theme.primary,
                    label: 'Day Window',
                    value: _clockConfig.showDayWindow,
                    onChanged: (v) => _updateClockConfig(
                      _clockConfig.copyWith(showDayWindow: v),
                    ),
                  ),
                  Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                  _compactSwitchRow(
                    key: const ValueKey('home_clock_toggle_date_window'),
                    theme: theme,
                    icon: Icons.calendar_today_rounded,
                    iconColor: theme.primary,
                    label: 'Date Window',
                    value: _clockConfig.showDateWindow,
                    onChanged: (v) => _updateClockConfig(
                      _clockConfig.copyWith(showDateWindow: v),
                    ),
                  ),
                  if (_clockConfig.showDayWindow ||
                      _clockConfig.showDateWindow) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _positionChip(
                            theme,
                            "3 o'clock",
                            '3oclock',
                            key: const ValueKey('home_clock_pos_3oclock'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _positionChip(
                            theme,
                            '12 & 6',
                            '12_6',
                            key: const ValueKey('home_clock_pos_12_6'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                  Divider(height: 1, color: theme.border.withValues(alpha: 0.7)),
                  _compactSwitchRow(
                    key: const ValueKey('home_clock_toggle_phase'),
                    theme: theme,
                    icon: Icons.brightness_6_rounded,
                    iconColor: const Color(0xFFF59E0B),
                    label: 'Day / Night Phase',
                    value: _clockConfig.showDayNightPhase,
                    onChanged: (v) => _updateClockConfig(
                      _clockConfig.copyWith(showDayNightPhase: v),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: theme.border.withValues(alpha: 0.75)),
          _compactSwitchRow(
            key: const ValueKey('home_clock_toggle_weather'),
            theme: theme,
            icon: Icons.wb_sunny_rounded,
            iconColor: const Color(0xFFF59E0B),
            label: 'Weather',
            value: _clockConfig.showWeather,
            onChanged: (v) =>
                _updateClockConfig(_clockConfig.copyWith(showWeather: v)),
          ),
          Divider(height: 1, color: theme.border.withValues(alpha: 0.75)),
          _compactSwitchRow(
            key: const ValueKey('home_clock_toggle_steps'),
            theme: theme,
            icon: Icons.directions_walk_rounded,
            iconColor: const Color(0xFF10B981),
            label: 'Step Counter',
            value: _clockConfig.showSteps,
            onChanged: (v) =>
                _updateClockConfig(_clockConfig.copyWith(showSteps: v)),
          ),
          Divider(height: 1, color: theme.border.withValues(alpha: 0.75)),
          _compactSwitchRow(
            key: const ValueKey('home_clock_toggle_currency'),
            theme: theme,
            icon: Icons.currency_exchange_rounded,
            iconColor: theme.primary,
            label: 'Currency Converter',
            value: _clockConfig.showCurrency,
            onChanged: (v) =>
                _updateClockConfig(_clockConfig.copyWith(showCurrency: v)),
          ),
        ],
      ),
    );
  }

  Widget _markerChip(StationeryTheme theme, String label, String value) {
    final selected = _clockConfig.dialMarkers == value;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return Expanded(
      child: BouncyTap(
        key: ValueKey('home_clock_marker_$value'),
        onTap: () =>
            _updateClockConfig(_clockConfig.copyWith(dialMarkers: value)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? theme.primary : theme.cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? theme.primary : theme.border,
              width: 1.1,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: selected ? onPrimary : theme.text,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _positionChip(
    StationeryTheme theme,
    String label,
    String value, {
    Key? key,
  }) {
    final selected = _clockConfig.windowPosition == value;
    final onPrimary = ToolerTokens.onColor(theme.primary);
    return BouncyTap(
      key: key,
      onTap: () =>
          _updateClockConfig(_clockConfig.copyWith(windowPosition: value)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? theme.primary : theme.cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? theme.primary : theme.border,
            width: 1.1,
          ),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? onPrimary : theme.text,
            ),
          ),
        ),
      ),
    );
  }

  Widget _compactSwitchRow({
    required Key key,
    required StationeryTheme theme,
    required IconData icon,
    required Color iconColor,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 15, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: theme.text,
              ),
            ),
          ),
          Switch.adaptive(
            key: key,
            value: value,
            activeTrackColor: theme.primary.withValues(alpha: 0.45),
            activeThumbColor: theme.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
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
      return entry.title.toLowerCase().contains(_filter);
    }).toList();

    return ReorderableListView.builder(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      buildDefaultDragHandles: false,
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, c) {
            final scale = 1.0 + 0.03 * Curves.easeOutCubic.transform(animation.value);
            return Transform.scale(
              scale: scale,
              child: Material(
                color: Colors.transparent,
                elevation: 8,
                shadowColor: theme.primary.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(ToolerTokens.radiusInner),
                child: c,
              ),
            );
          },
          child: child,
        );
      },
      onReorder: _onReorder,
      header: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildClockEditorCard(theme),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tools',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: theme.text,
                    ),
                  ),
                ),
                BouncyTap(
                  key: const ValueKey('customize_home_reset_btn'),
                  onTap: _resetLayout,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 11, vertical: 6),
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
            const SizedBox(height: 8),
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
                        hintText: 'Search tools',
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
      itemCount: visibleIds.length,
      itemBuilder: (context, index) {
        final id = visibleIds[index];
        final entry = byId[id]!;
        final isPinned = _pinned.contains(id);
        final isHidden = _hidden.contains(id);

        return Container(
          key: ValueKey('customize_row_$id'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
              if (_filter.isEmpty)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      key: ValueKey('drag_handle_$id'),
                      size: 20,
                      color: theme.textSecondary.withValues(alpha: 0.75),
                    ),
                  ),
                ),
              Opacity(
                opacity: isHidden ? 0.40 : 1.0,
                child: Minimal2DIcon(
                  type: entry.iconType,
                  size: 32,
                  bubbleColor: theme.lavenderBubble,
                  accentColor: theme.primary,
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Opacity(
                  opacity: isHidden ? 0.50 : 1.0,
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                      decoration:
                          isHidden ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ),
              _MiniIconBtn(
                key: ValueKey('pin_btn_$id'),
                icon: isPinned
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                tooltip: isPinned ? 'Unpin' : 'Pin',
                color: isPinned ? theme.primary : theme.textSecondary,
                bgColor: isPinned
                    ? theme.primary.withValues(alpha: 0.14)
                    : null,
                onTap: () => _togglePin(id),
              ),
              const SizedBox(width: 2),
              _MiniIconBtn(
                key: ValueKey('hide_btn_$id'),
                icon: isHidden
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                tooltip: isHidden ? 'Show' : 'Hide',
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
