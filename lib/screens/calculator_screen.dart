import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/stationery_theme.dart';
import '../theme/notebook_painter.dart';
import '../models/calc_history_model.dart';
import '../services/sos_service.dart';
import '../services/sound_service.dart';
import '../services/storage_service.dart';
import '../services/floating_calc_service.dart';
import '../services/tooler_input_service.dart';
import '../utils/calculator_math.dart';
import '../widgets_3d/stationery_3d_modal.dart';
import '../widgets_3d/tooler_character.dart';

enum CalcMode { basic, scientific, programmer }
enum ProgBase { hex, dec, oct, bin }
enum ProgWordSize { qword64, dword32, word16, byte8 }

class CalculatorScreen extends StatefulWidget {
  final StationeryTheme theme;
  final String? initialExpression;
  const CalculatorScreen({
    super.key,
    required this.theme,
    this.initialExpression,
  });

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  CalcMode _calcMode = CalcMode.basic;

  // General State
  String _expression = '0';
  String _previewResult = '';
  String _lastEquation = '';
  bool _isShowingAnswer = false;
  List<String> _sessionSteps = [];
  String? _easterEggText;
  bool _isRad = false; // Angle mode: false = DEG, true = RAD
  bool _is2nd = false; // 2nd function toggle for inverse trig / alt powers
  double? _memoryValue;
  List<CalcHistoryItem> _history = [];
  bool _userInteractedBeforeLoad = false;
  String? _cachedCountryCode;

  // Slide-up Answer Animation on '='
  late AnimationController _slideUpController;
  late Animation<double> _slideUpAnimation;
  bool _isSlidingUp = false;
  String _slidingAns = '';
  String? _slideEgg;

  // Programmer State
  ProgBase _progBase = ProgBase.dec;
  ProgWordSize _progWordSize = ProgWordSize.qword64;
  BigInt _progValue = BigInt.zero;

  // Clock Mode on holding 'C' for 2 seconds
  bool _isClockMode = false;
  String _clockHourMin = '';
  String _clockSec = '';
  String _clockAmPm = '';
  String _clockDateDay = '';
  Timer? _clockTimer;

  final ScrollController _displayScrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
    final seeded = widget.initialExpression?.trim();
    final hasSeed = seeded != null && seeded.isNotEmpty;
    if (hasSeed) {
      _userInteractedBeforeLoad = true;
      _expression = seeded;
      _lastEquation = '';
      _isShowingAnswer = false;
      _sessionSteps.clear();
      _calcMode = CalculatorMath.requiresScientificMode(seeded)
          ? CalcMode.scientific
          : CalcMode.basic;
    }
    _loadHistory();
    _loadRegionHint();
    if (!hasSeed) {
      _loadCalculatorState();
    }
    _slideUpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _slideUpAnimation = CurvedAnimation(
      parent: _slideUpController,
      curve: Curves.easeOutCubic,
    );
    _slideUpController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          setState(() {
            _isSlidingUp = false;
            _expression = _slidingAns;
            _isShowingAnswer = true;
            _previewResult = '';
            _easterEggText = _slideEgg;
            _slideUpController.reset();
          });
          _persistCalculatorState();
        }
      }
    });
    _computePreview();
    if (hasSeed) {
      _persistCalculatorState();
      _scrollToEnd();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
    _persistCalculatorState();
    _slideUpController.dispose();
    _clockTimer?.cancel();
    _displayScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _persistCalculatorState();
    } else if (state == AppLifecycleState.resumed) {
      _loadHistory();
      _loadRegionHint();
      _loadCalculatorState(fromResume: true);
    }
  }

  Future<void> _loadRegionHint() async {
    final String? memCode = SosService().cachedSnapshot?.countryCode;
    if (memCode != null && memCode.trim().length == 2) {
      _cachedCountryCode = memCode.trim().toUpperCase();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('sos_cached_snapshot_v1');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final cc = (decoded['countryCode']?.toString() ?? '').trim().toUpperCase();
          if (cc.length == 2) {
            _cachedCountryCode = cc;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _loadHistory() async {
    final list = await StorageService().loadCalcHistory();
    if (mounted) {
      setState(() => _history = list);
    }
  }

  Future<void> _loadCalculatorState({bool fromResume = false}) async {
    final saved = await StorageService().loadCalculatorState();
    if (!mounted) return;
    if (saved != null &&
        (fromResume || !_userInteractedBeforeLoad) &&
        !(fromResume && _isSlidingUp)) {
      final modeName = saved['calcMode'] as String?;
      final restoredMode = CalcMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => CalcMode.basic,
      );
      final baseName = saved['progBase'] as String?;
      final restoredBase = ProgBase.values.firstWhere(
        (b) => b.name == baseName,
        orElse: () => ProgBase.dec,
      );
      final wordName = saved['progWordSize'] as String?;
      final restoredWord = ProgWordSize.values.firstWhere(
        (w) => w.name == wordName,
        orElse: () => ProgWordSize.qword64,
      );
      final progBig =
          BigInt.tryParse(saved['progValue']?.toString() ?? '0') ?? BigInt.zero;
      final memRaw = saved['memoryValue'];
      final double? restoredMem = memRaw is num ? memRaw.toDouble() : null;
      final rawExpr = saved['expression'] as String?;
      final restoredExpr =
          (rawExpr != null && rawExpr.isNotEmpty) ? rawExpr : '0';
      final restoredLastEq = saved['lastEquation'] as String? ?? '';
      final rawSteps = saved['sessionSteps'];
      final restoredSteps = rawSteps is List
          ? rawSteps.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : <String>[];
      final restoredEgg = saved['easterEggText'] as String?;
      final restoredIsRad = saved['isRad'] == true;
      final restoredIs2nd = saved['is2nd'] == true;
      final restoredShowingAns =
          saved['isShowingAnswer'] == true || restoredLastEq.endsWith('=');

      setState(() {
        _calcMode = restoredMode;
        _progBase = restoredBase;
        _progWordSize = restoredWord;
        _progValue = progBig;
        _memoryValue = restoredMem;
        _isRad = restoredIsRad;
        _is2nd = restoredIs2nd;
        _expression = restoredExpr;
        _lastEquation = restoredLastEq;
        _isShowingAnswer = restoredShowingAns && restoredExpr != '0';
        _sessionSteps = restoredSteps;
        _easterEggText = restoredEgg;
        _previewResult = saved['previewResult'] as String? ?? '';
        if (_calcMode != CalcMode.programmer && !_isShowingAnswer) {
          _computePreview();
        }
      });
      _scrollToEnd();
    }
    await _syncPendingPipState(fromResume: fromResume);
  }

  Future<void> _syncPendingPipState({bool fromResume = false}) async {
    final pendingPip = await FloatingCalcService().consumePendingState();
    if (!mounted || pendingPip == null) return;
    if (fromResume && _isSlidingUp) return;

    final rawPipExpr = pendingPip['expression'] as String?;
    final restoredExpr =
        (rawPipExpr != null && rawPipExpr.isNotEmpty) ? rawPipExpr : '0';
    final restoredLastEq = pendingPip['lastEquation'] as String? ?? '';
    final restoredPreview = pendingPip['previewResult'] as String? ?? '';
    final restoredShowingAns =
        pendingPip['isShowingAnswer'] == true && restoredExpr != '0';

    _userInteractedBeforeLoad = true;
    setState(() {
      _calcMode = CalcMode.basic;
      _expression = restoredExpr;
      _lastEquation = restoredLastEq;
      _previewResult = restoredPreview;
      _isShowingAnswer = restoredShowingAns;
      _easterEggText = null;
      if (!_isShowingAnswer) {
        _computePreview();
      }
    });
    await _persistCalculatorState();
    _scrollToEnd();
  }

  Future<void> _persistCalculatorState() async {
    final String exprToSave = _isSlidingUp ? _slidingAns : _expression;
    final String previewToSave = _isSlidingUp ? '' : _previewResult;
    final String? eggToSave = _isSlidingUp ? _slideEgg : _easterEggText;
    final bool showingAnsToSave = _isSlidingUp ? true : _isShowingAnswer;

    await StorageService().saveCalculatorState({
      'calcMode': _calcMode.name,
      'expression': exprToSave,
      'previewResult': previewToSave,
      'lastEquation': _lastEquation,
      'isShowingAnswer': showingAnsToSave,
      'sessionSteps': _sessionSteps,
      'easterEggText': eggToSave,
      'isRad': _isRad,
      'is2nd': _is2nd,
      'memoryValue': _memoryValue,
      'progBase': _progBase.name,
      'progWordSize': _progWordSize.name,
      'progValue': _progValue.toString(),
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_displayScrollController.hasClients) {
        _displayScrollController.animateTo(
          _displayScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // --- Real-Time Clock Mode on Holding 'C' for 2 seconds ---
  void _activateLiveClock() {
    SoundService().playSuccess();
    _clockTimer?.cancel();
    final now = DateTime.now();
    setState(() {
      _isClockMode = true;
      _clockHourMin = DateFormat('hh:mm').format(now);
      _clockSec = DateFormat('ss').format(now);
      _clockAmPm = DateFormat('a').format(now);
      _clockDateDay = DateFormat('EEEE, dd MMMM yyyy').format(now);
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isClockMode) {
        final t = DateTime.now();
        setState(() {
          _clockHourMin = DateFormat('hh:mm').format(t);
          _clockSec = DateFormat('ss').format(t);
          _clockAmPm = DateFormat('a').format(t);
          _clockDateDay = DateFormat('EEEE, dd MMMM yyyy').format(t);
        });
      }
    });
    // Notification toast removed as requested
  }

  void _deactivateLiveClock() {
    if (_isClockMode) {
      _clockTimer?.cancel();
      setState(() {
        _isClockMode = false;
      });
    }
  }

  // Handle all button presses
  void _onKeyPress(String key) {
    _userInteractedBeforeLoad = true;
    _deactivateLiveClock();
    final bool isClearKey = key == 'AC' || key == 'C';
    final bool isEqualsKey = key == '=';
    final bool isOpKey = _isOperator(key) ||
        ['%', '±', '⌫', 'AND', 'OR', 'XOR', 'NOT', 'LSH', 'RSH', 'MOD'].contains(key);
    SoundService().playCalcKey(
      isEquals: isEqualsKey,
      isOperator: isOpKey,
      isClear: isClearKey,
    );

    setState(() {
      if (isClearKey) {
        _expression = '0';
        _previewResult = '';
        _lastEquation = '';
        _sessionSteps.clear();
        _isShowingAnswer = false;
        _easterEggText = null;
        _progValue = BigInt.zero;
      } else if (key == '⌫') {
        _handleBackspace();
      } else if (isEqualsKey) {
        if (_calcMode == CalcMode.programmer) {
          _evaluateFinalProgrammer();
        } else {
          _evaluateFinal();
        }
      } else if (key == '±') {
        _toggleSign();
      } else if (key == '%') {
        _handlePercent();
      } else if (key == 'DEG' || key == 'RAD') {
        _isRad = !_isRad;
        _computePreview();
      } else if (key == '2nd') {
        _is2nd = !_is2nd;
      } else if (key == 'MC') {
        _memoryValue = null;
        _showToast("Memory cleared");
      } else if (key == 'MR') {
        if (_memoryValue != null) {
          final memStr = _formatNumber(_memoryValue!);
          if (_expression == '0' || _isErrorState() || _isShowingAnswer) {
            _expression = memStr;
          } else {
            _expression += memStr;
          }
          _isShowingAnswer = false;
          _computePreview();
        } else {
          _showToast("Memory empty");
        }
      } else if (key == 'M+') {
        _handleMemoryAdd(true);
      } else if (key == 'M-') {
        _handleMemoryAdd(false);
      } else {
        if (_calcMode == CalcMode.programmer) {
          _appendProgKey(key);
        } else {
          _appendKey(key);
        }
      }
    });

    _persistCalculatorState();
    _scrollToEnd();
  }

  // --- Hardware / Physical Keyboard Shortcuts Handler (Digits, Numpad & Operators) ---
  bool _onHardwareKeyEvent(KeyEvent event) {
    if (!mounted || !ToolerKeyboardHelper.canInterceptUnfocusedKeys(context)) {
      return false;
    }
    if (!ToolerKeyboardHelper.isDownOrRepeat(event)) {
      return false;
    }

    final logical = event.logicalKey;
    final String? char = event.character;

    if (logical == LogicalKeyboardKey.enter ||
        logical == LogicalKeyboardKey.numpadEnter ||
        logical == LogicalKeyboardKey.numpadEqual ||
        char == '=') {
      _onKeyPress('=');
      return true;
    }
    if (ToolerKeyboardHelper.isBackspaceOrDelete(event)) {
      _onKeyPress('⌫');
      return true;
    }
    if (logical == LogicalKeyboardKey.escape) {
      _onKeyPress('AC');
      return true;
    }

    // Explicit shifted / symbol operators FIRST so Shift+8 becomes '×' rather than '8'
    if (char != null && char.isNotEmpty) {
      final upper = char.toUpperCase();
      if (_calcMode == CalcMode.programmer &&
          ['A', 'B', 'C', 'D', 'E', 'F'].contains(upper)) {
        if (_isProgKeyAllowed(upper)) {
          _onKeyPress(upper);
          return true;
        }
        return false;
      }
      if (upper == 'C' && char.length == 1) {
        _onKeyPress('C');
        return true;
      }
      if (char == '+' || char == '-' || char == '%' || char == '^') {
        _onKeyPress(char);
        return true;
      }
      if (char == '(' || char == ')') {
        if (_calcMode == CalcMode.programmer && !_isProgKeyAllowed(char)) {
          return false;
        }
        _onKeyPress(char);
        return true;
      }
      if (char == '*' || char == 'x' || char == 'X') {
        _onKeyPress('×');
        return true;
      }
      if (char == '/') {
        _onKeyPress('÷');
        return true;
      }
      if (char == '&') {
        _onKeyPress('AND');
        return true;
      }
      if (char == '|') {
        _onKeyPress('OR');
        return true;
      }
      if (char == '~') {
        _onKeyPress('NOT');
        return true;
      }
    }

    // Logical numpad / hardware fallback when Android omits event.character
    if (logical == LogicalKeyboardKey.numpadAdd ||
        logical == LogicalKeyboardKey.add) {
      _onKeyPress('+');
      return true;
    }
    if (logical == LogicalKeyboardKey.numpadSubtract) {
      _onKeyPress('-');
      return true;
    }
    if (logical == LogicalKeyboardKey.numpadMultiply ||
        logical == LogicalKeyboardKey.asterisk) {
      _onKeyPress('×');
      return true;
    }
    if (logical == LogicalKeyboardKey.numpadDivide ||
        logical == LogicalKeyboardKey.slash) {
      _onKeyPress('÷');
      return true;
    }
    if (logical == LogicalKeyboardKey.equal &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _onKeyPress('=');
      return true;
    }

    final digit = ToolerKeyboardHelper.extractDigit(
      event,
      allowDecimal: _calcMode != CalcMode.programmer,
      allowMinus: true,
      allowHex: _calcMode == CalcMode.programmer,
    );
    if (digit != null) {
      if (_calcMode == CalcMode.programmer && !_isProgKeyAllowed(digit)) {
        return false;
      }
      _onKeyPress(digit);
      return true;
    }
    return false;
  }

  bool _isErrorState() {
    return _expression == 'Error' ||
        _expression.startsWith('Cannot') ||
        _expression.startsWith('Ask your') ||
        _expression.contains('Error');
  }

  void _handleBackspace() {
    if (_isErrorState() || _expression.length <= 1) {
      _expression = '0';
      _previewResult = '';
      _isShowingAnswer = false;
      _easterEggText = null;
      _updateProgValue();
      return;
    }
    _isShowingAnswer = false;

    final multiCharTokens = [
      'sin(', 'cos(', 'tan(', 'asin(', 'acos(', 'atan(',
      'sqrt(', 'ln(', 'log(', '10^', 'e^',
      'AND', 'OR', 'XOR', 'NOT', 'LSH', 'RSH', 'MOD'
    ];

    bool tokenRemoved = false;
    for (final token in multiCharTokens) {
      if (_expression.endsWith(token)) {
        _expression = _expression.substring(0, _expression.length - token.length).trimRight();
        tokenRemoved = true;
        break;
      }
    }

    if (!tokenRemoved) {
      _expression = _expression.substring(0, _expression.length - 1);
    }

    if (_expression.isEmpty) {
      _expression = '0';
    }

    if (_calcMode == CalcMode.programmer) {
      _updateProgValue();
    } else {
      _computePreview();
    }
  }

  void _toggleSign() {
    if (_isErrorState()) return;
    final trimmed = _expression.trim();
    if (trimmed == '0' || trimmed.isEmpty) return;
    _isShowingAnswer = false;

    final int opIdx = trimmed.lastIndexOf(RegExp(r'[+\-×÷^]'));
    if (opIdx <= 0) {
      _expression = trimmed.startsWith('-') ? trimmed.substring(1) : '-$trimmed';
    } else {
      final String ch = trimmed[opIdx];
      if (ch == '-') {
        final String prev = trimmed[opIdx - 1];
        if (prev == '+' || prev == '×' || prev == '÷' || prev == '^' || prev == '(') {
          _expression = trimmed.substring(0, opIdx) + trimmed.substring(opIdx + 1);
        } else {
          _expression = '${trimmed.substring(0, opIdx)}+${trimmed.substring(opIdx + 1)}';
        }
      } else if (ch == '+') {
        _expression = '${trimmed.substring(0, opIdx)}-${trimmed.substring(opIdx + 1)}';
      } else {
        _expression = '${trimmed.substring(0, opIdx + 1)}-${trimmed.substring(opIdx + 1)}';
      }
    }
    _computePreview();
  }

  void _handlePercent() {
    if (_isErrorState()) return;
    if (_expression.endsWith('%') || _isOperator(_expression[_expression.length - 1])) {
      return;
    }
    _isShowingAnswer = false;
    _expression += '%';
    _computePreview();
  }

  void _handleMemoryAdd(bool add) {
    try {
      final current = _evaluateExpression(_expression);
      if (current != null && current != 'Error' && !current.startsWith('Cannot')) {
        final val = double.tryParse(current) ?? 0.0;
        _memoryValue = (_memoryValue ?? 0.0) + (add ? val : -val);
        _showToast(add ? "Added to M: $current" : "Subtracted from M: $current");
      }
    } catch (_) {}
  }

  bool _isOperator(String ch) {
    return ch == '+' || ch == '-' || ch == '×' || ch == '÷' || ch == '^' ||
        ch == '&' || ch == '|';
  }

  void _appendKey(String key) {
    if (_isErrorState()) {
      _expression = '0';
      _isShowingAnswer = false;
      _easterEggText = null;
    }

    if (_isShowingAnswer) {
      _isShowingAnswer = false;
      _easterEggText = null;
      if (!(_isOperator(key) || key == '%')) {
        _expression = key == '.' ? '0.' : key;
        _computePreview();
        return;
      }
    }

    if (_isOperator(key)) {
      if (_expression.isNotEmpty && _isOperator(_expression[_expression.length - 1])) {
        _expression = _expression.substring(0, _expression.length - 1) + key;
        _computePreview();
        return;
      }
    }

    if (key == '.') {
      final segments = _expression.split(RegExp(r'[+\-×÷^()]'));
      final lastSegment = segments.isNotEmpty ? segments.last : '';
      if (lastSegment.contains('.')) {
        return;
      }
      if (_expression == '0' || _isOperator(_expression[_expression.length - 1])) {
        _expression += '0.';
        _computePreview();
        return;
      }
    }

    if (_expression == '0') {
      if (_isOperator(key) || key == '%') {
        _expression = '0$key';
      } else {
        _expression = key;
      }
    } else {
      _expression += key;
    }

    _computePreview();
  }

  // --- PROGRAMMER MODE LOGIC ---
  bool _isProgKeyAllowed(String key) {
    final hexChars = ['A', 'B', 'C', 'D', 'E', 'F'];
    final decDigits = ['8', '9'];
    final octDigits = ['2', '3', '4', '5', '6', '7'];
    final binDigits = ['0', '1'];

    switch (_progBase) {
      case ProgBase.bin:
        return binDigits.contains(key);
      case ProgBase.oct:
        return binDigits.contains(key) || octDigits.contains(key);
      case ProgBase.dec:
        return binDigits.contains(key) || octDigits.contains(key) || decDigits.contains(key);
      case ProgBase.hex:
        return binDigits.contains(key) || octDigits.contains(key) || decDigits.contains(key) || hexChars.contains(key);
    }
  }

  void _appendProgKey(String key) {
    if (_isErrorState()) {
      _expression = '0';
      _isShowingAnswer = false;
    }

    final isProgOp = ['+', '-', '×', '÷', 'AND', 'OR', 'XOR', 'LSH', 'RSH', 'MOD'].contains(key);

    if (_isShowingAnswer && !isProgOp && key != 'NOT') {
      _isShowingAnswer = false;
      _expression = '0';
    } else if (isProgOp) {
      _isShowingAnswer = false;
    }

    if (isProgOp) {
      _expression += ' $key ';
      return;
    }

    if (key == 'NOT') {
      _expression = 'NOT($_expression)';
      _evaluateFinalProgrammer();
      return;
    }

    if (_expression == '0') {
      _expression = key;
    } else {
      _expression += key;
    }

    _updateProgValue();
  }

  int _getWordBits() {
    switch (_progWordSize) {
      case ProgWordSize.qword64:
        return 64;
      case ProgWordSize.dword32:
        return 32;
      case ProgWordSize.word16:
        return 16;
      case ProgWordSize.byte8:
        return 8;
    }
  }

  BigInt _getWordMask() {
    final bits = _getWordBits();
    if (bits == 64) {
      return (BigInt.one << 64) - BigInt.one;
    }
    return (BigInt.one << bits) - BigInt.one;
  }

  void _updateProgValue() {
    try {
      final segments = _expression.split(RegExp(r'\s+'));
      final lastToken = segments.isNotEmpty ? segments.last : '0';
      final radix = _progBase == ProgBase.hex ? 16 : _progBase == ProgBase.oct ? 8 : _progBase == ProgBase.bin ? 2 : 10;
      final parsed = BigInt.tryParse(lastToken, radix: radix);
      if (parsed != null) {
        _progValue = parsed & _getWordMask();
      }
      _easterEggText = null;
    } catch (_) {}
  }

  void _switchProgBase(ProgBase newBase) {
    _userInteractedBeforeLoad = true;
    SoundService().playTap();
    setState(() {
      _progBase = newBase;
      final radix = newBase == ProgBase.hex ? 16 : newBase == ProgBase.oct ? 8 : newBase == ProgBase.bin ? 2 : 10;
      _expression = _progValue.toRadixString(radix).toUpperCase();
      _easterEggText = null;
    });
    _persistCalculatorState();
  }

  void _cycleWordSize() {
    _userInteractedBeforeLoad = true;
    SoundService().playTap();
    setState(() {
      switch (_progWordSize) {
        case ProgWordSize.qword64:
          _progWordSize = ProgWordSize.dword32;
          break;
        case ProgWordSize.dword32:
          _progWordSize = ProgWordSize.word16;
          break;
        case ProgWordSize.word16:
          _progWordSize = ProgWordSize.byte8;
          break;
        case ProgWordSize.byte8:
          _progWordSize = ProgWordSize.qword64;
          break;
      }
      _progValue = _progValue & _getWordMask();
      final radix = _progBase == ProgBase.hex ? 16 : _progBase == ProgBase.oct ? 8 : _progBase == ProgBase.bin ? 2 : 10;
      _expression = _progValue.toRadixString(radix).toUpperCase();
    });
    _persistCalculatorState();
  }

  void _evaluateFinalProgrammer() {
    try {
      final radix = _progBase == ProgBase.hex ? 16 : _progBase == ProgBase.oct ? 8 : _progBase == ProgBase.bin ? 2 : 10;
      final tokens = _expression.trim().split(RegExp(r'\s+'));

      if (tokens.length >= 3 && tokens.length.isOdd) {
        final int bits = _getWordBits();
        final BigInt mask = _getWordMask();
        BigInt acc = BigInt.parse(tokens[0], radix: radix) & mask;

        for (int i = 1; i < tokens.length; i += 2) {
          final String op = tokens[i];
          final BigInt b = BigInt.parse(tokens[i + 1], radix: radix);

          if (op == '+') {
            acc = acc + b;
          } else if (op == '-') {
            acc = acc - b;
          } else if (op == '×') {
            acc = acc * b;
          } else if (op == '÷') {
            if (b == BigInt.zero) throw Exception("Divide by zero");
            acc = acc ~/ b;
          } else if (op == 'AND') {
            acc = acc & b;
          } else if (op == 'OR') {
            acc = acc | b;
          } else if (op == 'XOR') {
            acc = acc ^ b;
          } else if (op == 'LSH') {
            final int shift = b.toInt();
            acc = (b < BigInt.zero || shift >= bits) ? BigInt.zero : (acc << shift);
          } else if (op == 'RSH') {
            final int shift = b.toInt();
            acc = (b < BigInt.zero || shift >= bits) ? BigInt.zero : (acc >> shift);
          } else if (op == 'MOD') {
            if (b == BigInt.zero) throw Exception("Divide by zero");
            acc = acc % b;
          } else {
            throw Exception("Unsupported op: $op");
          }
          acc = acc & mask;
        }

        final resolvedStr = acc.toRadixString(radix).toUpperCase();
        _recordSessionStep(_expression, resolvedStr);
        _lastEquation = '$_expression =';
        _progValue = acc;
        _expression = resolvedStr;
        _isShowingAnswer = true;
        _previewResult = '';
        _easterEggText = null;
      } else if (tokens.length == 1) {
        _progValue = BigInt.parse(tokens[0], radix: radix) & _getWordMask();
        _expression = _progValue.toRadixString(radix).toUpperCase();
        _easterEggText = null;
      }
    } catch (e) {
      _lastEquation = '$_expression =';
      _expression = 'Error';
      _isShowingAnswer = false;
      _easterEggText = null;
      SoundService().playErrorHaptic();
    }
  }

  void _computePreview() {
    _easterEggText = null;
    try {
      final clean = _expression.trim();
      final noSpaces = clean.replaceAll(' ', '');

      // Special cases while typing: don't show preview
      if (noSpaces == '0÷0' || noSpaces == '0/0' || clean == '0' || clean == '1+') {
        _previewResult = '';
        return;
      }

      final res = _evaluateExpression(_expression);
      if (res != null && res != 'Error' && !res.startsWith('Cannot') && res != _expression) {
        _previewResult = '= $res';
      } else {
        _previewResult = '';
      }
    } catch (_) {
      _previewResult = '';
      _easterEggText = null;
    }
  }

  void _recordSessionStep(String rawExpr, String resolvedAns) {
    final step = '${rawExpr.trim()} = $resolvedAns';
    if (_sessionSteps.isEmpty || _sessionSteps.last != step) {
      _sessionSteps.add(step);
      if (_sessionSteps.length > 8) {
        _sessionSteps = _sessionSteps.sublist(_sessionSteps.length - 8);
      }
    }
  }

  void _evaluateFinal() {
    if (_isSlidingUp) return;

    final clean = _expression.trim();
    final noSpaces = clean.replaceAll(' ', '');

    // 0 ÷ 0: shows "Ask your ChatBot" directly in main answer display, no emoji, no bottom chip!
    if (noSpaces == '0÷0' || noSpaces == '0/0') {
      _lastEquation = '0 ÷ 0 =';
      _recordSessionStep('0 ÷ 0', 'Ask your ChatBot');
      _slidingAns = 'Ask your ChatBot';
      _slideEgg = null;
      _isSlidingUp = true;
      _previewResult = '';
      _slideUpController.forward(from: 0.0);
      return;
    }

    // 1+
    if (noSpaces == '1+' || noSpaces == '1+0') {
      _lastEquation = '1+ =';
      _recordSessionStep('1+', '1');
      _slidingAns = '1';
      _slideEgg = "Never Settle";
      _isSlidingUp = true;
      _previewResult = '';
      _slideUpController.forward(from: 0.0);
      return;
    }

    try {
      final res = _evaluateExpression(_expression);
      if (res != null) {
        if (res == 'Error' || res.startsWith('Cannot')) {
          _lastEquation = '$_expression =';
          _expression = res;
          _isShowingAnswer = false;
          _previewResult = '';
          _easterEggText = null;
          SoundService().playErrorHaptic();
          return;
        }

        final item = CalcHistoryItem(
          expression: _expression,
          result: res,
        );

        _lastEquation = '$_expression =';
        _recordSessionStep(_expression, res);
        _history.insert(0, item);
        StorageService().saveCalcHistory(_history);

        // Slide up animation trigger!
        _slidingAns = res;
        _slideEgg = _calcMode == CalcMode.basic ? _detectEasterEgg(_lastEquation, res) : null;
        _isSlidingUp = true;
        _previewResult = '';
        _slideUpController.forward(from: 0.0);
      } else {
        _lastEquation = '$_expression =';
        _expression = 'Error';
        _isShowingAnswer = false;
        _previewResult = '';
        _easterEggText = null;
        SoundService().playErrorHaptic();
      }
    } catch (_) {
      _lastEquation = '$_expression =';
      _expression = 'Error';
      _isShowingAnswer = false;
      _previewResult = '';
      _easterEggText = null;
      SoundService().playErrorHaptic();
    }
  }

  String? _detectEasterEgg(String expr, String result) {
    if (_calcMode != CalcMode.basic) return null;
    final bool isIndia = CalculatorMath.isIndiaRegion(
      countryCode: SosService().cachedSnapshot?.countryCode ?? _cachedCountryCode,
    );
    return CalculatorMath.detectEasterEgg(expr, result, isIndia: isIndia);
  }

  String _formatNumber(double val) => CalculatorMath.formatNumber(val);

  String? _evaluateExpression(String expr) =>
      CalculatorMath.evaluateExpression(expr, isRad: _isRad);

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    SoundService().playTap();
    _showToast("Copied to clipboard: $text");
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: widget.theme.fontDisplay(color: Colors.white, fontSize: 13),
        ),
        backgroundColor: widget.theme.primary,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _launchFloatingWindow() async {
    if (_calcMode != CalcMode.basic) return;
    SoundService().playClick();
    await _persistCalculatorState();
    final canOverlay = await FloatingCalcService().canDrawOverlays();
    if (!mounted) return;

    if (!canOverlay) {
      final isRestrictedLikely =
          await FloatingCalcService().isRestrictedOverlayLikely();
      if (!mounted) return;

      if (isRestrictedLikely) {
        _showRestrictedOverlayGuideModal();
        return;
      }

      Stationery3DModal.show(
        context: context,
        title: "Floating Window",
        subtitle: "Display over other apps",
        theme: widget.theme,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "Allow Display over other apps so the mini calculator can float over other apps.",
              style: widget.theme.fontDisplay(
                fontSize: 13,
                color: widget.theme.textSecondary,
              ).copyWith(height: 1.4),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('calc_pip_unlock_guide_btn'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  _showRestrictedOverlayGuideModal();
                },
                icon: const Icon(
                  Icons.help_outline_rounded,
                  size: 16,
                  color: Color(0xFFF59E0B),
                ),
                label: Text(
                  'Switch greyed out or blocked?',
                  style: widget.theme.fontDisplay(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFF59E0B),
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              "Cancel",
              style: widget.theme.fontDisplay(
                fontWeight: FontWeight.w600,
                color: widget.theme.textSecondary,
              ),
            ),
          ),
          ElevatedButton(
            key: const ValueKey<String>('calc_pip_allow_btn'),
            onPressed: () async {
              Navigator.of(context).pop();
              await FloatingCalcService().openOverlayPermissionSettings();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              "Allow",
              style: widget.theme.fontDisplay(
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ],
      );
      return;
    }

    final started = await FloatingCalcService().startFloatingCalculator(
      theme: widget.theme,
      expression: _isSlidingUp ? _slidingAns : _expression,
      lastEquation: _lastEquation,
      previewResult: _isSlidingUp ? '' : _previewResult,
      isShowingAnswer: _isSlidingUp ? true : _isShowingAnswer,
      hapticsEnabled: SoundService().hapticsEnabled,
    );
    if (!mounted) return;
    if (!started) {
      _showToast("Could not open floating calculator");
    }
  }

  void _showRestrictedOverlayGuideModal() {
    const Color accent = Color(0xFFF59E0B);
    final theme = widget.theme;
    final onPrimary = ToolerTokens.onColor(theme.primary);

    Widget buildStepRow({
      required String number,
      required String title,
      required String note,
      required Key buttonKey,
      required String buttonLabel,
      required Color buttonBg,
      required Color buttonFg,
      required Color stepTint,
      Color? borderColor,
      required VoidCallback onTap,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: theme.bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor ?? theme.border, width: 1.0),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: stepTint.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Text(
                number,
                style: theme.fontMono(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: stepTint,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.fontDisplay(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: theme.text,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    note,
                    style: theme.fontDisplay(
                      fontSize: 11,
                      color: theme.textSecondary,
                    ).copyWith(height: 1.28),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 32,
              child: ElevatedButton(
                key: buttonKey,
                onPressed: onTap,
                style: ElevatedButton.styleFrom(
                  backgroundColor: buttonBg,
                  foregroundColor: buttonFg,
                  elevation: 0,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: borderColor != null && buttonBg == theme.cardBg
                        ? BorderSide(color: theme.border)
                        : BorderSide.none,
                  ),
                ),
                child: Text(
                  buttonLabel,
                  style: theme.fontDisplay(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: buttonFg,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Stationery3DModal.show(
      context: context,
      title: "Floating Window",
      subtitle: "Allow in 3 quick steps",
      theme: theme,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildStepRow(
            number: '1',
            title: 'Open Overlay Settings',
            note: 'If denied or blocked, close and go to Step 2.',
            buttonKey: const ValueKey<String>('calc_pip_allow_btn'),
            buttonLabel: 'Open',
            buttonBg: theme.cardBg,
            buttonFg: theme.text,
            stepTint: theme.textSecondary,
            onTap: () async {
              await FloatingCalcService().openOverlayPermissionSettings();
            },
          ),
          const SizedBox(height: 8),
          buildStepRow(
            number: '2',
            title: 'Unlock Restricted Setting',
            note: 'Tap ⋮ (top-right) → Allow restricted settings.',
            buttonKey: const ValueKey<String>('calc_pip_app_info_btn'),
            buttonLabel: 'App Info',
            buttonBg: accent,
            buttonFg: const Color(0xFF1F1600),
            stepTint: accent,
            borderColor: accent.withValues(alpha: 0.45),
            onTap: () async {
              await FloatingCalcService().openAppInfoSettings();
            },
          ),
          const SizedBox(height: 8),
          buildStepRow(
            number: '3',
            title: 'Turn Switch ON',
            note: 'Enable Display over other apps for Tooler.',
            buttonKey: const ValueKey<String>('calc_pip_step3_overlay_btn'),
            buttonLabel: 'Enable',
            buttonBg: theme.primary,
            buttonFg: onPrimary,
            stepTint: theme.primary,
            borderColor: theme.primary.withValues(alpha: 0.45),
            onTap: () async {
              Navigator.of(context).pop();
              await FloatingCalcService().openOverlayPermissionSettings();
            },
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: theme.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Alternative: Use Split Screen or Pop-up View from Recents.',
                  style: theme.fontDisplay(
                    fontSize: 11,
                    color: theme.textSecondary,
                  ).copyWith(height: 1.3),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Close',
            style: theme.fontDisplay(
              fontWeight: FontWeight.w700,
              color: theme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  void _showHistoryModal() {
    SoundService().playTap();
    Stationery3DModal.show(
      context: context,
      title: "Calculation History",
      subtitle: "${_history.length} recent calculations recorded",
      theme: widget.theme,
      content: _history.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Column(
                  children: [
                    ToolerCharacter.thinking(
                      theme: widget.theme,
                      width: 140,
                      height: 110,
                      animate: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      "No calculations yet\nPerform calculations to see them here",
                      textAlign: TextAlign.center,
                      style: widget.theme.fontDisplay(
                        fontSize: 14,
                        color: widget.theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _history.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = _history[index];
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: widget.theme.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.theme.border,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              _userInteractedBeforeLoad = true;
                              setState(() {
                                _expression = item.expression;
                                _isShowingAnswer = false;
                              });
                              _computePreview();
                              _persistCalculatorState();
                              Navigator.pop(context);
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.expression,
                                  style: widget.theme.fontMono(
                                    fontSize: 13,
                                    color: widget.theme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  "= ${item.result}",
                                  style: widget.theme.fontDisplay(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: widget.theme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          tooltip: "Copy result",
                          color: widget.theme.textSecondary,
                          onPressed: () => _copyToClipboard(item.result),
                        ),
                        IconButton(
                          icon: const Icon(Icons.north_west_rounded, size: 18),
                          tooltip: "Use in calculator",
                          color: widget.theme.primary,
                          onPressed: () {
                            _userInteractedBeforeLoad = true;
                            setState(() {
                              _expression = item.result;
                              _isShowingAnswer = false;
                            });
                            _computePreview();
                            _persistCalculatorState();
                            Navigator.pop(context);
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
      actions: [
        if (_history.isNotEmpty)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Colors.redAccent,
            ),
            icon: const Icon(Icons.delete_sweep_rounded, size: 18),
            label: const Text("Clear History"),
            onPressed: () {
              setState(() => _history.clear());
              StorageService().saveCalcHistory([]);
              Navigator.pop(context);
              _showToast("History cleared");
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      child: Scaffold(
        backgroundColor: widget.theme.bg,
        body: Stack(
          children: [
            // Background Notebook Grid
            CustomPaint(
              size: Size.infinite,
              painter: NotebookBackgroundPainter(
                mode: widget.theme.mode,
                pattern: NotebookPattern.grid,
              ),
            ),
            SafeArea(
              top: false,
              child: Column(
                children: [
                  // Quick Controls Toolbar (Basic / Scientific / Programmer Switch & History)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: widget.theme.border.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildModeTab(
                                "Basic",
                                _calcMode == CalcMode.basic,
                                () => _switchCalcMode(CalcMode.basic),
                              ),
                              _buildModeTab(
                                _calcMode == CalcMode.scientific ? "Scientific" : "Sci",
                                _calcMode == CalcMode.scientific,
                                () => _switchCalcMode(CalcMode.scientific),
                              ),
                              _buildModeTab(
                                _calcMode == CalcMode.programmer ? "Programming" : "Prog",
                                _calcMode == CalcMode.programmer,
                                () => _switchCalcMode(CalcMode.programmer),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_calcMode == CalcMode.basic)
                              IconButton(
                                key: const ValueKey<String>('calc_pip_mode_btn'),
                                icon: Icon(
                                  Icons.picture_in_picture_alt_rounded,
                                  color: widget.theme.text,
                                  size: 21,
                                ),
                                tooltip: "Floating Window",
                                onPressed: _launchFloatingWindow,
                              ),
                            IconButton(
                              icon: Icon(Icons.history_rounded, color: widget.theme.text, size: 22),
                              tooltip: "Tape History",
                              onPressed: _showHistoryModal,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // 1. Interactive Animated Tape Display Card
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    child: _buildDisplayCard(),
                  ),

                  // 2. Mode-Specific Panels
                  if (_calcMode == CalcMode.scientific) _buildScientificPanel(),
                  if (_calcMode == CalcMode.programmer) _buildProgrammerBitwiseBar(),

                  // 3. Ergonomic Keypad Grid
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: _calcMode == CalcMode.programmer
                          ? _buildProgrammerKeypad()
                          : Column(
                              children: [
                                _buildKeyRow(['C', '±', '%', '÷']),
                                _buildKeyRow(['7', '8', '9', '×']),
                                _buildKeyRow(['4', '5', '6', '-']),
                                _buildKeyRow(['1', '2', '3', '+']),
                                _buildKeyRow(['0', '.', '⌫', '=']),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _switchCalcMode(CalcMode nextMode) {
    if (_calcMode == nextMode) return;
    _userInteractedBeforeLoad = true;
    setState(() {
      final prevMode = _calcMode;
      _calcMode = nextMode;
      if (nextMode == CalcMode.programmer) {
        final evaluated = _evaluateExpression(_expression);
        final parsedNum = double.tryParse(evaluated ?? _expression);
        if (parsedNum != null && parsedNum.isFinite) {
          _progValue = BigInt.from(parsedNum.truncate()) & _getWordMask();
          final radix = _progBase == ProgBase.hex
              ? 16
              : _progBase == ProgBase.oct
                  ? 8
                  : _progBase == ProgBase.bin
                      ? 2
                      : 10;
          _expression = _progValue.toRadixString(radix).toUpperCase();
        } else {
          _expression = '0';
          _progValue = BigInt.zero;
        }
        _previewResult = '';
        _lastEquation = '';
        _sessionSteps.clear();
        _isShowingAnswer = false;
        _easterEggText = null;
      } else {
        if (prevMode == CalcMode.programmer) {
          _expression = _progValue.toString();
          _lastEquation = '';
          _sessionSteps.clear();
          _isShowingAnswer = false;
        }
        if (nextMode != CalcMode.basic) {
          _easterEggText = null;
        }
        _computePreview();
      }
    });
    _persistCalculatorState();
    _scrollToEnd();
  }

  Widget _buildModeTab(String label, bool isSelected, VoidCallback onTap) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () {
          SoundService().playTap();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected ? widget.theme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: Text(
              label,
              style: widget.theme.fontDisplay(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : widget.theme.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _getFontSize(String expr) {
    if (expr.length > 14) return 22;
    if (expr.length > 9) return 28;
    return 34;
  }

  Widget _buildSessionEquationTrail() {
    if (_isShowingAnswer || _isSlidingUp) {
      if (_lastEquation.isEmpty && _sessionSteps.isEmpty) {
        return const SizedBox.shrink();
      }
      if (_sessionSteps.length <= 1) {
        return Text(
          _lastEquation,
          textAlign: TextAlign.right,
          style: widget.theme.fontMono(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: widget.theme.textSecondary,
          ),
        );
      }
      final priorSteps =
          _sessionSteps.sublist(0, _sessionSteps.length - 1).join('  ›  ');
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$priorSteps  ›  ',
            style: widget.theme.fontMono(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: widget.theme.textSecondary.withValues(alpha: 0.65),
            ),
          ),
          Text(
            _lastEquation,
            style: widget.theme.fontMono(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: widget.theme.textSecondary,
            ),
          ),
        ],
      );
    }

    if (_sessionSteps.isNotEmpty) {
      return Text(
        _sessionSteps.join('  ›  '),
        textAlign: TextAlign.right,
        style: widget.theme.fontMono(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: widget.theme.textSecondary.withValues(alpha: 0.8),
        ),
      );
    }

    if (_lastEquation.isNotEmpty) {
      return Text(
        _lastEquation,
        textAlign: TextAlign.right,
        style: widget.theme.fontMono(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: widget.theme.textSecondary,
        ),
      );
    }

    return const SizedBox.shrink();
  }

  // --- Display Card with Smooth Animated Sizing, Expression Transitions, Clock Mode & Programmer Multi-Base ---
  Widget _buildDisplayCard() {
    final bool isError = _isErrorState();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      constraints: BoxConstraints(
        minHeight: _isClockMode
            ? 120
            : _calcMode == CalcMode.programmer
                ? 260
                : 144,
        maxHeight: _isClockMode
            ? 140
            : _calcMode == CalcMode.programmer
                ? 320
                : 144,
      ),
      decoration: BoxDecoration(
        color: widget.theme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: widget.theme.border,
          width: 2.0,
        ),
        boxShadow: [
          BoxShadow(
            color: widget.theme.border.withValues(alpha: 0.25),
            offset: const Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // If Live Clock Mode is active (triggered by holding 'C' for at least 3 sec)
          if (_isClockMode) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _deactivateLiveClock,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Time with animated numbers & vertical swipe on seconds
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        // Hours & Minutes with smooth fade transition
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          transitionBuilder: (child, anim) {
                            return FadeTransition(opacity: anim, child: child);
                          },
                          child: Text(
                            "$_clockHourMin:",
                            key: ValueKey<String>(_clockHourMin),
                            style: widget.theme.fontDisplay(
                              fontSize: 38,
                              fontWeight: FontWeight.w900,
                              color: widget.theme.primary,
                            ),
                          ),
                        ),

                        // Seconds with vertical swipe transition
                        ClipRect(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 320),
                            transitionBuilder: (child, anim) {
                              return SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0.0, -0.7),
                                  end: Offset.zero,
                                ).animate(CurvedAnimation(
                                  parent: anim,
                                  curve: Curves.easeOutBack,
                                )),
                                child: FadeTransition(
                                  opacity: anim,
                                  child: child,
                                ),
                              );
                            },
                            child: Text(
                              _clockSec,
                              key: ValueKey<String>(_clockSec),
                              style: widget.theme.fontDisplay(
                                fontSize: 38,
                                fontWeight: FontWeight.w900,
                                color: widget.theme.primary,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(width: 8),

                        // AM/PM Period
                        Text(
                          _clockAmPm,
                          style: widget.theme.fontMono(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: widget.theme.textSecondary,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 6),

                    // Date & Day (e.g. Thursday, 12 November 2026)
                    Text(
                      _clockDateDay,
                      style: widget.theme.fontMono(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: widget.theme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (_calcMode == CalcMode.programmer) ...[
            // PROGRAMMER MULTI-BASE DISPLAY (HEX, DEC, OCT, BIN)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "BASE CONVERSIONS",
                  style: widget.theme.fontMono(fontSize: 10, fontWeight: FontWeight.bold, color: widget.theme.textSecondary),
                ),
                InkWell(
                  onTap: _cycleWordSize,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.theme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: widget.theme.primary.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      "${_getWordBits()}-BIT (${_progWordSize.name.substring(0, 5).toUpperCase()})",
                      style: widget.theme.fontMono(fontSize: 10, fontWeight: FontWeight.bold, color: widget.theme.primary),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _buildBaseRow(ProgBase.hex, "HEX", _progValue.toRadixString(16).toUpperCase()),
            _buildBaseRow(ProgBase.dec, "DEC", _progValue.toRadixString(10)),
            _buildBaseRow(ProgBase.oct, "OCT", _progValue.toRadixString(8)),
            _buildBaseRow(ProgBase.bin, "BIN", _formatBinNibbles(_progValue.toRadixString(2))),

            const Divider(height: 12),

            // Active Programmer Expression
            GestureDetector(
              onLongPress: () => _copyToClipboard(_expression),
              child: SingleChildScrollView(
                controller: _displayScrollController,
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Text(
                  _expression,
                  textAlign: TextAlign.right,
                  style: widget.theme.fontMono(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: isError ? Colors.redAccent : widget.theme.primary,
                  ),
                ),
              ),
            ),
          ] else ...[
            // TOP ROW (Height 22): Memory & RAD/DEG on Left, Previous Equation on Right
            SizedBox(
              height: 22,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      if (_memoryValue != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: widget.theme.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: widget.theme.primary, width: 1),
                          ),
                          child: Text(
                            "M",
                            style: widget.theme.fontMono(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: widget.theme.primary,
                            ),
                          ),
                        ),
                      if (_calcMode == CalcMode.scientific) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            _userInteractedBeforeLoad = true;
                            SoundService().playTap();
                            setState(() => _isRad = !_isRad);
                            _computePreview();
                            _persistCalculatorState();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: widget.theme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: widget.theme.primary.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              _isRad ? "RAD" : "DEG",
                              style: widget.theme.fontMono(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: widget.theme.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  // Previous equations / session calculation trail (stays visible & updates until C is pressed)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: (_lastEquation.isNotEmpty || _sessionSteps.isNotEmpty)
                            ? 1.0
                            : 0.0,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: _buildSessionEquationTrail(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // MIDDLE ROW (Height 52): Animated Numbers Display & Slide-Up Real Answer
            SizedBox(
              height: 52,
              child: Align(
                alignment: Alignment.centerRight,
                child: _isSlidingUp
                    ? AnimatedBuilder(
                        animation: _slideUpAnimation,
                        builder: (context, child) {
                          final progress = _slideUpAnimation.value;
                          return Stack(
                            alignment: Alignment.centerRight,
                            children: [
                              // Old expression sliding up and fading away
                              Opacity(
                                opacity: (1.0 - progress).clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: Offset(0, -26.0 * progress),
                                  child: Text(
                                    _expression,
                                    textAlign: TextAlign.right,
                                    style: widget.theme.fontMono(
                                      fontSize: _getFontSize(_expression),
                                      fontWeight: FontWeight.bold,
                                      color: widget.theme.text.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ),
                              // New answer sliding up from the preview position to the center in UI theme color
                              Transform.translate(
                                offset: Offset(0, 36.0 * (1.0 - progress)),
                                child: Text(
                                  _slidingAns,
                                  textAlign: TextAlign.right,
                                  style: widget.theme.fontMono(
                                    fontSize: 18.0 + (progress * (_getFontSize(_slidingAns) - 18.0)),
                                    fontWeight: FontWeight.bold,
                                    color: widget.theme.primary, // UI THEME COLOR!
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      )
                    : GestureDetector(
                        onLongPress: () => _copyToClipboard(_expression),
                        child: SingleChildScrollView(
                          controller: _displayScrollController,
                          scrollDirection: Axis.horizontal,
                          reverse: true,
                          child: _AnimatedExpressionDisplay(
                            expression: _expression,
                            style: widget.theme.fontMono(
                              fontSize: _getFontSize(_expression),
                              fontWeight: FontWeight.bold,
                              color: isError
                                  ? Colors.redAccent
                                  : ((_isShowingAnswer ||
                                          _expression == 'Ask your ChatBot')
                                      ? widget.theme.primary
                                      : widget.theme.text),
                            ),
                          ),
                        ),
                      ),
              ),
            ),

            // BOTTOM ROW (Height 28): Easter Egg Chip on Left, Live Preview Result on Right
            SizedBox(
              height: 28,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Left: Easter Egg Chip
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, anim) {
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(-0.08, 0.0),
                              end: Offset.zero,
                            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
                            child: child,
                          ),
                        );
                      },
                      child: (_easterEggText != null && _calcMode == CalcMode.basic)
                          ? Container(
                              key: ValueKey<String>(_easterEggText!),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: widget.theme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: widget.theme.primary.withValues(alpha: 0.4),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                _easterEggText!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: widget.theme.fontDisplay(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: widget.theme.primary, // UI THEME COLOR!
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),

                  // Right: Preview Result (Fades out when sliding up on =)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, anim) {
                      return ScaleTransition(
                        scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                        child: FadeTransition(opacity: anim, child: child),
                      );
                    },
                    child: (!_isSlidingUp && _previewResult.isNotEmpty)
                        ? Text(
                            _previewResult,
                            key: ValueKey<String>(_previewResult),
                            style: widget.theme.fontDisplay(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: widget.theme.primary, // UI THEME COLOR!
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Programmer Mode: Base Row (HEX, DEC, OCT, BIN)
  Widget _buildBaseRow(ProgBase base, String label, String val) {
    final isSelected = (_progBase == base);
    return InkWell(
      onTap: () => _switchProgBase(base),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: isSelected ? Border.all(color: widget.theme.primary, width: 1.2) : null,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Text(
                label,
                style: widget.theme.fontMono(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? widget.theme.primary : widget.theme.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                val.isEmpty ? '0' : val,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: widget.theme.fontMono(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? widget.theme.primary : widget.theme.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatBinNibbles(String binStr) {
    if (binStr.isEmpty) return '0000';
    // Pad to multiple of 4
    final remainder = binStr.length % 4;
    final padded = remainder == 0 ? binStr : ('0' * (4 - remainder)) + binStr;
    final parts = <String>[];
    for (int i = 0; i < padded.length; i += 4) {
      parts.add(padded.substring(i, i + 4));
    }
    return parts.join(' ');
  }

  // Programmer Mode: Bitwise Operations Toolbar
  Widget _buildProgrammerBitwiseBar() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: widget.theme.cardBg.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.theme.border, width: 1.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: ['AND', 'OR', 'XOR', 'NOT', 'LSH', 'RSH', 'MOD'].map((op) {
          return InkWell(
            onTap: () => _onKeyPress(op),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                op,
                style: widget.theme.fontMono(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: widget.theme.primary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // Programmer Mode: Keypad Grid (5x5)
  Widget _buildProgrammerKeypad() {
    final rows = [
      ['A', 'B', 'C', 'AC', '⌫'],
      ['D', 'E', 'F', '(', '÷'],
      ['7', '8', '9', ')', '×'],
      ['4', '5', '6', '+', '-'],
      ['0', '1', '2', '3', '='],
    ];

    return Column(
      children: rows.map((r) {
        return Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: r.map((k) {
              final isAllowed = _isProgKeyAllowed(k) ||
                  ['AC', 'C', '⌫', '=', '(', ')', '+', '-', '×', '÷'].contains(k);
              return _buildProgKeyBtn(k, isAllowed);
            }).toList(),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildProgKeyBtn(String key, bool isAllowed) {
    final bool isOp = ['+', '-', '×', '÷'].contains(key);
    final bool isEquals = key == '=';
    final bool isClear = key == 'AC';
    final bool isHexLetter = ['A', 'B', 'C', 'D', 'E', 'F'].contains(key);

    Color btnBg = widget.theme.cardBg;
    Color btnText = widget.theme.text;
    Border border = Border.all(color: widget.theme.border, width: 1.5);

    if (!isAllowed) {
      btnBg = widget.theme.bg.withValues(alpha: 0.3);
      btnText = widget.theme.textSecondary.withValues(alpha: 0.25);
      border = Border.all(color: widget.theme.border.withValues(alpha: 0.2), width: 1.0);
    } else if (isEquals) {
      btnBg = widget.theme.primary;
      btnText = Colors.white;
      border = Border.all(color: widget.theme.primary, width: 2.0);
    } else if (isClear) {
      btnBg = const Color(0xFFEF4444);
      btnText = Colors.white;
      border = Border.all(color: const Color(0xFFDC2626), width: 2.0);
    } else if (isOp) {
      btnBg = widget.theme.primary.withValues(alpha: 0.16);
      btnText = widget.theme.primary;
      border = Border.all(color: widget.theme.primary.withValues(alpha: 0.4), width: 1.5);
    } else if (isHexLetter) {
      btnBg = widget.theme.border.withValues(alpha: 0.35);
      btnText = widget.theme.primary;
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3.5),
        child: _AnimatedCalcButton(
          key: ValueKey<String>('calc_key_$key'),
          label: key,
          bg: btnBg,
          text: btnText,
          border: border,
          isOp: isOp,
          isEquals: isEquals,
          theme: widget.theme,
          isEnabled: isAllowed,
          onTap: isAllowed ? () => _onKeyPress(key) : () {},
          onThreeSecondHold: isClear ? _activateLiveClock : null,
          onLongPress: key == '⌫'
              ? () {
                  _userInteractedBeforeLoad = true;
                  SoundService().playCalcKey(isClear: true);
                  setState(() {
                    _expression = '0';
                    _previewResult = '';
                    _lastEquation = '';
                    _sessionSteps.clear();
                    _isShowingAnswer = false;
                    _progValue = BigInt.zero;
                    _easterEggText = null;
                  });
                  _persistCalculatorState();
                  _showToast("All cleared");
                }
              : null,
        ),
      ),
    );
  }

  Widget _buildScientificPanel() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: widget.theme.cardBg.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: widget.theme.border, width: 1.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _buildSciBtn("MC", isAccent: true),
              _buildSciBtn("MR", isAccent: true),
              _buildSciBtn("M+", isAccent: true),
              _buildSciBtn("M-", isAccent: true),
              _buildSciBtn("2nd", isToggled: _is2nd),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildSciBtn(_is2nd ? "asin(" : "sin("),
              _buildSciBtn(_is2nd ? "acos(" : "cos("),
              _buildSciBtn(_is2nd ? "atan(" : "tan("),
              _buildSciBtn(_is2nd ? "x³" : "x²"),
              _buildSciBtn("^"),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildSciBtn(_is2nd ? "10^" : "sqrt("),
              _buildSciBtn("ln("),
              _buildSciBtn("log("),
              _buildSciBtn("("),
              _buildSciBtn(")"),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildSciBtn("π"),
              _buildSciBtn("e"),
              _buildSciBtn("!"),
              _buildSciBtn("1/x"),
              _buildSciBtn(_isRad ? "DEG" : "RAD", isAccent: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSciBtn(String label, {bool isAccent = false, bool isToggled = false}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5),
        child: InkWell(
          onTap: () {
            if (label == "x²") {
              _onKeyPress("^2");
            } else if (label == "x³") {
              _onKeyPress("^3");
            } else if (label == "1/x") {
              _onKeyPress("1/(");
            } else {
              _onKeyPress(label);
            }
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: isToggled
                  ? widget.theme.primary
                  : isAccent
                      ? widget.theme.primary.withValues(alpha: 0.15)
                      : widget.theme.border.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isToggled
                    ? widget.theme.primary
                    : widget.theme.border.withValues(alpha: 0.8),
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: widget.theme.fontMono(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isToggled
                    ? Colors.white
                    : isAccent
                        ? widget.theme.primary
                        : widget.theme.text,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeyRow(List<String> keys) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: keys.map((key) => _buildKeyBtn(key)).toList(),
      ),
    );
  }

  Widget _buildKeyBtn(String key) {
    final bool isOp = ['+', '-', '×', '÷'].contains(key);
    final bool isEquals = key == '=';
    final bool isClear = key == 'C' || key == 'AC';
    final bool isSpecial = ['±', '%', '⌫'].contains(key);

    Color btnBg = widget.theme.cardBg;
    Color btnText = widget.theme.text;
    Border border = Border.all(color: widget.theme.border, width: 2.0);

    if (isEquals) {
      btnBg = widget.theme.primary;
      btnText = Colors.white;
      border = Border.all(color: widget.theme.primary, width: 2.0);
    } else if (isClear) {
      btnBg = const Color(0xFFEF4444);
      btnText = Colors.white;
      border = Border.all(color: const Color(0xFFDC2626), width: 2.0);
    } else if (isOp) {
      btnBg = widget.theme.primary.withValues(alpha: 0.16);
      btnText = widget.theme.primary;
      border = Border.all(color: widget.theme.primary.withValues(alpha: 0.4), width: 2.0);
    } else if (isSpecial) {
      btnBg = widget.theme.border.withValues(alpha: 0.5);
      btnText = widget.theme.text;
    }

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(5.0),
        child: _AnimatedCalcButton(
          key: ValueKey<String>('calc_key_$key'),
          label: key,
          bg: btnBg,
          text: btnText,
          border: border,
          isOp: isOp,
          isEquals: isEquals,
          theme: widget.theme,
          onTap: () => _onKeyPress(key),
          onThreeSecondHold: isClear ? _activateLiveClock : null,
          onLongPress: key == '⌫'
              ? () {
                  _userInteractedBeforeLoad = true;
                  SoundService().playCalcKey(isClear: true);
                  setState(() {
                    _expression = '0';
                    _previewResult = '';
                    _lastEquation = '';
                    _sessionSteps.clear();
                    _isShowingAnswer = false;
                    _easterEggText = null;
                  });
                  _persistCalculatorState();
                  _showToast("All cleared");
                }
              : null,
        ),
      ),
    );
  }
}

// =========================================================================
// INTERACTIVE ANIMATED BUTTON WIDGET (Spring Scale & Tactile Bounce)
// =========================================================================

class _AnimatedCalcButton extends StatefulWidget {
  final String label;
  final Color bg;
  final Color text;
  final Border border;
  final bool isOp;
  final bool isEquals;
  final StationeryTheme theme;
  final bool isEnabled;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onThreeSecondHold;

  const _AnimatedCalcButton({
    super.key,
    required this.label,
    required this.bg,
    required this.text,
    required this.border,
    required this.isOp,
    required this.isEquals,
    required this.theme,
    this.isEnabled = true,
    required this.onTap,
    this.onLongPress,
    this.onThreeSecondHold,
  });

  @override
  State<_AnimatedCalcButton> createState() => _AnimatedCalcButtonState();
}

class _AnimatedCalcButtonState extends State<_AnimatedCalcButton> with SingleTickerProviderStateMixin {
  bool _isPressed = false;
  Timer? _holdTimer;
  bool _didTriggerHold = false;
  Offset? _pointerDownPos;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointerDownPos = event.position;
    setState(() => _isPressed = true);
    _didTriggerHold = false;
    _cancelHoldTimer();
    if (widget.onThreeSecondHold != null) {
      _pulseController.repeat(reverse: true);
      _holdTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && _isPressed) {
          _didTriggerHold = true;
          _pulseController.stop();
          _pulseController.reset();
          widget.onThreeSecondHold!();
        }
      });
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointerDownPos != null) {
      final distance = (event.position - _pointerDownPos!).distance;
      if (distance > 45) {
        _cancelHoldTimer();
      }
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final bool triggered = _didTriggerHold;
    _cancelHoldTimer();
    setState(() => _isPressed = false);
    _pointerDownPos = null;
    if (!triggered) {
      widget.onTap();
    }
    _didTriggerHold = false;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _cancelHoldTimer();
    setState(() => _isPressed = false);
    _pointerDownPos = null;
    _didTriggerHold = false;
  }

  void _cancelHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
    if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  @override
  void dispose() {
    _cancelHoldTimer();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isEnabled) {
      return MouseRegion(
        cursor: SystemMouseCursors.forbidden,
        child: Container(
          decoration: BoxDecoration(
            color: widget.bg,
            borderRadius: BorderRadius.circular(16),
            border: widget.border,
          ),
          alignment: Alignment.center,
          child: Text(
            widget.label,
            style: widget.theme.fontDisplay(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: widget.text,
            ),
          ),
        ),
      );
    }

    // When 3-second hold is supported (e.g. 'C' or 'AC' button to activate live clock)
    if (widget.onThreeSecondHold != null) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: AnimatedScale(
            scale: _isPressed ? 0.92 : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOutBack,
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final double glow = _isPressed ? _pulseController.value : 0.0;
                return Container(
                  decoration: BoxDecoration(
                    color: Color.lerp(widget.bg, widget.theme.primary, glow * 0.4) ?? widget.bg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Color.lerp(
                        (widget.border as Border?)?.top.color ?? widget.theme.border,
                        widget.theme.primary,
                        glow,
                      ) ?? widget.theme.primary,
                      width: (widget.border as Border?)?.top.width ?? 2.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: widget.theme.primary.withValues(alpha: glow * 0.45),
                        blurRadius: glow * 10,
                        spreadRadius: glow * 1.5,
                      ),
                      BoxShadow(
                        color: widget.theme.border.withValues(alpha: _isPressed ? 0.1 : 0.3),
                        offset: _isPressed ? const Offset(0, 1) : const Offset(0, 3),
                        blurRadius: _isPressed ? 1 : 0,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: child,
                );
              },
              child: Text(
                widget.label,
                style: widget.theme.fontDisplay(
                  fontSize: 22,
                  fontWeight: widget.isEquals || widget.isOp ? FontWeight.w900 : FontWeight.bold,
                  color: widget.text,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Standard button handling
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) {
          setState(() => _isPressed = false);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _isPressed = false),
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _isPressed ? 0.91 : 1.0,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOutBack,
          child: Container(
            decoration: BoxDecoration(
              color: widget.bg,
              borderRadius: BorderRadius.circular(16),
              border: widget.border,
              boxShadow: [
                BoxShadow(
                  color: widget.theme.border.withValues(alpha: _isPressed ? 0.1 : 0.3),
                  offset: _isPressed ? const Offset(0, 1) : const Offset(0, 3),
                  blurRadius: _isPressed ? 1 : 0,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              widget.label,
              style: widget.theme.fontDisplay(
                fontSize: 22,
                fontWeight: widget.isEquals || widget.isOp ? FontWeight.w900 : FontWeight.bold,
                color: widget.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --- Number Appear & Disappear Spring Pop Micro-Animation ---
class _AnimatedExpressionDisplay extends StatelessWidget {
  final String expression;
  final TextStyle style;

  const _AnimatedExpressionDisplay({
    required this.expression,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final chars = expression.split('');
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        for (int i = 0; i < chars.length; i++)
          _AnimatedDigit(
            key: ValueKey('d-$i-${chars[i]}'),
            char: chars[i],
            style: style,
            isLatest: i == chars.length - 1,
          ),
      ],
    );
  }
}

class _AnimatedDigit extends StatefulWidget {
  final String char;
  final TextStyle style;
  final bool isLatest;

  const _AnimatedDigit({
    super.key,
    required this.char,
    required this.style,
    this.isLatest = false,
  });

  @override
  State<_AnimatedDigit> createState() => _AnimatedDigitState();
}

class _AnimatedDigitState extends State<_AnimatedDigit> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
    _scaleAnim = Tween<double>(begin: 0.65, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0.0, 0.25),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    if (widget.isLatest) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: ScaleTransition(
          scale: _scaleAnim,
          child: Text(
            widget.char,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}
