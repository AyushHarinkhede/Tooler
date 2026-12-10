import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/stationery_theme.dart';

/// ---------------------------------------------------------------------------
/// TOOLER BUILT-IN POINTER & HARDWARE KEYBOARD BACKEND BRIDGE
/// ---------------------------------------------------------------------------
/// - Silently syncs active StationeryTheme palette to Android's native
///   `ToolerMousePointerManager` so any USB/Bluetooth mouse uses Tooler's own
///   UI-themed arrow, hand, block, and type pointers strictly inside Tooler.
/// - Provides unified hardware-keyboard digit, numpad, and navigation helpers
///   for Calculator and numeric utility screens without exposing extra settings UI.
/// ---------------------------------------------------------------------------

class ToolerPointerBridge {
  ToolerPointerBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.tooler.tooler/pointer');

  static int? _lastSyncedHash;
  static StationeryTheme? _lastTheme;

  @visibleForTesting
  static StationeryTheme? get lastSyncedTheme => _lastTheme;

  @visibleForTesting
  static void resetForTest() {
    _lastSyncedHash = null;
    _lastTheme = null;
  }

  /// Resolves custom cursor semantics consistently for any control:
  /// enabled -> hand pointer (`click` / `active`), disabled -> block (`forbidden`).
  static MouseCursor cursorFor({
    required bool enabled,
    MouseCursor active = SystemMouseCursors.click,
  }) {
    return enabled ? active : SystemMouseCursors.forbidden;
  }

  /// Normalizes Flutter `SystemMouseCursors` into Tooler's 4 core cursor families.
  static String normalizePointerCategory(MouseCursor cursor) {
    if (cursor == SystemMouseCursors.click ||
        cursor == SystemMouseCursors.grab ||
        cursor == SystemMouseCursors.grabbing ||
        cursor == SystemMouseCursors.alias ||
        cursor == SystemMouseCursors.copy) {
      return 'hand';
    }
    if (cursor == SystemMouseCursors.forbidden ||
        cursor == SystemMouseCursors.noDrop ||
        cursor == SystemMouseCursors.wait) {
      return 'block';
    }
    if (cursor == SystemMouseCursors.text ||
        cursor == SystemMouseCursors.verticalText ||
        cursor == SystemMouseCursors.cell) {
      return 'type';
    }
    if (cursor == SystemMouseCursors.none) {
      return 'none';
    }
    return 'arrow';
  }

  /// Pushes current UI theme colors to Android native PointerIcon renderer cleanly.
  static Future<void> syncTheme(StationeryTheme theme) async {
    final int hash = Object.hash(
      theme.primary.toARGB32(),
      theme.primaryDark.toARGB32(),
      theme.secondary.toARGB32(),
      theme.cardBg.toARGB32(),
      theme.bg.toARGB32(),
      theme.text.toARGB32(),
      theme.border.toARGB32(),
      theme.mode,
      theme.isDark,
    );
    if (_lastSyncedHash == hash) return;
    _lastSyncedHash = hash;
    _lastTheme = theme;

    try {
      await _channel.invokeMethod<bool>('updateThemePalette', <String, dynamic>{
        'primary': theme.primary.toARGB32(),
        'primaryDark': theme.primaryDark.toARGB32(),
        'secondary': theme.secondary.toARGB32(),
        'lavenderCard': theme.lavenderCard.toARGB32(),
        'cardBg': theme.cardBg.toARGB32(),
        'bg': theme.bg.toARGB32(),
        'text': theme.text.toARGB32(),
        'border': theme.border.toARGB32(),
        'crimson': 0xFFE11D48,
        'themeMode': theme.mode.name,
        'isDark': theme.isDark,
      });
    } on MissingPluginException {
      // Headless / test environment
    } on PlatformException {
      // Safe silent fallback
    }
  }
}

class ToolerKeyboardHelper {
  ToolerKeyboardHelper._();

  static final Map<LogicalKeyboardKey, String> _digitKeyMap = {
    LogicalKeyboardKey.digit0: '0',
    LogicalKeyboardKey.digit1: '1',
    LogicalKeyboardKey.digit2: '2',
    LogicalKeyboardKey.digit3: '3',
    LogicalKeyboardKey.digit4: '4',
    LogicalKeyboardKey.digit5: '5',
    LogicalKeyboardKey.digit6: '6',
    LogicalKeyboardKey.digit7: '7',
    LogicalKeyboardKey.digit8: '8',
    LogicalKeyboardKey.digit9: '9',
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  static final Map<LogicalKeyboardKey, String> _hexKeyMap = {
    LogicalKeyboardKey.keyA: 'A',
    LogicalKeyboardKey.keyB: 'B',
    LogicalKeyboardKey.keyC: 'C',
    LogicalKeyboardKey.keyD: 'D',
    LogicalKeyboardKey.keyE: 'E',
    LogicalKeyboardKey.keyF: 'F',
  };

  static bool isDownOrRepeat(KeyEvent event) =>
      event is KeyDownEvent || event is KeyRepeatEvent;

  static bool hasShortcutModifier() {
    final kb = HardwareKeyboard.instance;
    return kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed;
  }

  /// True only when [context] is on the active route and NO EditableText currently holds focus.
  static bool canInterceptUnfocusedKeys(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final primaryFocus = FocusManager.instance.primaryFocus;
    final focusWidget = primaryFocus?.context?.widget;
    if (focusWidget is EditableText) return false;
    return !hasShortcutModifier();
  }

  static bool isBackspaceOrDelete(KeyEvent event) {
    if (!isDownOrRepeat(event)) return false;
    final k = event.logicalKey;
    return k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete;
  }

  static bool isConfirmKey(KeyEvent event) {
    if (!isDownOrRepeat(event)) return false;
    final k = event.logicalKey;
    return k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
  }

  static String? extractDigit(
    KeyEvent event, {
    bool allowDecimal = true,
    bool allowMinus = false,
    bool allowHex = false,
  }) {
    if (!isDownOrRepeat(event) || hasShortcutModifier()) return null;

    final String? ch = event.character;
    if (ch != null && ch.isNotEmpty) {
      // Respect shifted punctuation so Shift+8 isn't misinterpreted as digit 8.
      if (ch.length == 1) {
        final upper = ch.toUpperCase();
        if (ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) return ch;
        if (allowDecimal && (ch == '.' || ch == ',')) return '.';
        if (allowMinus && ch == '-') return '-';
        if (allowHex &&
            ['A', 'B', 'C', 'D', 'E', 'F'].contains(upper)) {
          return upper;
        }
        // Character was a non-digit symbol (e.g. '*', '(', '%'); reject.
        if (HardwareKeyboard.instance.isShiftPressed) return null;
      }
    }

    final logical = event.logicalKey;
    final digit = _digitKeyMap[logical];
    if (digit != null && !HardwareKeyboard.instance.isShiftPressed) {
      return digit;
    }
    if (allowDecimal &&
        (logical == LogicalKeyboardKey.numpadDecimal ||
            logical == LogicalKeyboardKey.period)) {
      if (!HardwareKeyboard.instance.isShiftPressed ||
          logical == LogicalKeyboardKey.numpadDecimal) {
        return '.';
      }
    }
    if (allowMinus &&
        (logical == LogicalKeyboardKey.numpadSubtract ||
            logical == LogicalKeyboardKey.minus)) {
      if (!HardwareKeyboard.instance.isShiftPressed ||
          logical == LogicalKeyboardKey.numpadSubtract) {
        return '-';
      }
    }
    if (allowHex && _hexKeyMap.containsKey(logical)) {
      return _hexKeyMap[logical];
    }
    return null;
  }

  /// Handles digits, decimal point, minus, and Backspace/Delete directly on an
  /// unfocused numeric [TextEditingController] (used across converter/explorer tools).
  static bool handleNumericControllerKey({
    required BuildContext context,
    required KeyEvent event,
    required TextEditingController controller,
    FocusNode? focusNode,
    bool allowDecimal = true,
    bool allowMinus = false,
    int maxLength = 22,
    VoidCallback? onChanged,
    VoidCallback? onSubmit,
  }) {
    if (!canInterceptUnfocusedKeys(context) || !isDownOrRepeat(event)) {
      return false;
    }

    if (isConfirmKey(event)) {
      if (onSubmit != null) {
        onSubmit();
        return true;
      }
      return false;
    }

    if (isBackspaceOrDelete(event)) {
      final text = controller.text;
      if (text.isEmpty) return true;
      final next = text.substring(0, text.length - 1);
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      onChanged?.call();
      return true;
    }

    final ch = extractDigit(
      event,
      allowDecimal: allowDecimal,
      allowMinus: allowMinus,
    );
    if (ch == null) return false;

    final current = controller.text;
    if (current.length >= maxLength) return true;
    if (ch == '.' && current.contains('.')) return true;
    if (ch == '-') {
      if (current.isEmpty) {
        controller.value = const TextEditingValue(
          text: '-',
          selection: TextSelection.collapsed(offset: 1),
        );
        onChanged?.call();
      }
      return true;
    }

    final String next;
    if (ch == '.' && current.isEmpty) {
      next = '0.';
    } else if (current == '0' && ch != '.') {
      next = ch;
    } else {
      next = '$current$ch';
    }
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    if (focusNode != null && focusNode.canRequestFocus) {
      focusNode.requestFocus();
    }
    onChanged?.call();
    return true;
  }
}
