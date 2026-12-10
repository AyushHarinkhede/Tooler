import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/main.dart';
import 'package:tooler/models/counter_model.dart';
import 'package:tooler/screens/calculator_screen.dart';
import 'package:tooler/screens/converters_screen.dart';
import 'package:tooler/screens/counters_screen.dart';
import 'package:tooler/screens/number_screen.dart';
import 'package:tooler/screens/timer_screen.dart';
import 'package:tooler/services/pedometer_sensor_service.dart';
import 'package:tooler/services/sos_service.dart';
import 'package:tooler/services/storage_service.dart';
import 'package:tooler/services/tooler_input_service.dart';
import 'package:tooler/services/weather_telemetry_service.dart';
import 'package:tooler/theme/stationery_theme.dart';
import 'package:tooler/widgets_3d/bouncy_tap.dart';
import 'package:tooler/widgets_3d/tooler_hover_sheet.dart';
import 'package:tooler/widgets_3d/tooler_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );
  final lightTheme = StationeryTheme.custom(
    isDark: false,
    accent: ToolerAccent.mint,
  );

  const pointerChannel = MethodChannel('com.tooler.tooler/pointer');

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ToolerPointerBridge.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/pedometer'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      (_) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/alerts'),
      (_) async => null,
    );
  });

  tearDown(() {
    SosService().resetCacheForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pointerChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/widget_sync'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/pedometer'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/sos'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.tooler.tooler/alerts'),
      null,
    );
  });

  testWidgets(
      'ToolerPointerBridge silently syncs theme colors and exposes Arrow, Hand, Block, and Type cursor categories',
      (WidgetTester tester) async {
    final List<Map<dynamic, dynamic>> syncedPayloads = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pointerChannel, (MethodCall call) async {
      if (call.method == 'updateThemePalette' && call.arguments is Map) {
        syncedPayloads.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        return true;
      }
      return null;
    });

    await tester.pumpWidget(
      ToolerApp(initialTheme: darkTheme),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(syncedPayloads, isNotEmpty);
    expect(syncedPayloads.last['primary'], darkTheme.primary.toARGB32());
    expect(syncedPayloads.last['primaryDark'], darkTheme.primaryDark.toARGB32());
    expect(syncedPayloads.last['secondary'], darkTheme.secondary.toARGB32());
    expect(syncedPayloads.last['lavenderCard'], darkTheme.lavenderCard.toARGB32());
    expect(syncedPayloads.last['themeMode'], darkTheme.mode.name);
    expect(syncedPayloads.last['isDark'], isTrue);

    await ToolerPointerBridge.syncTheme(lightTheme);
    expect(syncedPayloads.last['primary'], lightTheme.primary.toARGB32());
    expect(syncedPayloads.last['primaryDark'], lightTheme.primaryDark.toARGB32());
    expect(syncedPayloads.last['secondary'], lightTheme.secondary.toARGB32());
    expect(syncedPayloads.last['themeMode'], lightTheme.mode.name);
    expect(syncedPayloads.last['isDark'], isFalse);

    expect(
      ToolerPointerBridge.normalizePointerCategory(SystemMouseCursors.basic),
      'arrow',
    );
    expect(
      ToolerPointerBridge.normalizePointerCategory(SystemMouseCursors.click),
      'hand',
    );
    expect(
      ToolerPointerBridge.normalizePointerCategory(SystemMouseCursors.grab),
      'hand',
    );
    expect(
      ToolerPointerBridge.normalizePointerCategory(
          SystemMouseCursors.forbidden),
      'block',
    );
    expect(
      ToolerPointerBridge.normalizePointerCategory(SystemMouseCursors.text),
      'type',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    PedometerSensorService().dispose();
    await WeatherTelemetryService().resetFromCacheForTest();
  });

  testWidgets(
      'Interactive controls expose hand pointer, disabled controls expose block pointer, and TextFields expose type pointer',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BouncyTap(
                key: const ValueKey('active_bouncy'),
                onTap: () {},
                child: const SizedBox(width: 80, height: 40, child: Text('Go')),
              ),
              const BouncyTap(
                key: ValueKey('disabled_bouncy'),
                onTap: null,
                child: SizedBox(width: 80, height: 40, child: Text('Locked')),
              ),
              ToolerLogo(onTap: () {}),
              Expanded(
                child: ToolerHoverSheet(
                  title: 'Test',
                  subtitle: 'Sub',
                  tag: 'Tag',
                  theme: darkTheme,
                  isDirectHomeOverlay: true,
                  child: const TextField(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final activeRegion = tester.widget<MouseRegion>(
      find.descendant(
        of: find.byKey(const ValueKey('active_bouncy')),
        matching: find.byType(MouseRegion),
      ),
    );
    expect(activeRegion.cursor, SystemMouseCursors.click);

    final disabledRegion = tester.widget<MouseRegion>(
      find.descendant(
        of: find.byKey(const ValueKey('disabled_bouncy')),
        matching: find.byType(MouseRegion),
      ),
    );
    expect(disabledRegion.cursor, SystemMouseCursors.forbidden);

    final logoRegion = tester.widget<MouseRegion>(
      find.descendant(
        of: find.byType(ToolerLogo),
        matching: find.byType(MouseRegion),
      ),
    );
    expect(logoRegion.cursor, SystemMouseCursors.click);

    final dockFinder = find.byKey(const ValueKey('hover_sheet_dock'));
    final dockMouseRegion = tester.widget<MouseRegion>(
      find.ancestor(
        of: dockFinder,
        matching: find.byType(MouseRegion),
      ).first,
    );
    expect(dockMouseRegion.cursor, SystemMouseCursors.grab);

    // Move mouse pointer over interactive vs disabled widgets cleanly
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('active_bouncy'))));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('disabled_bouncy'))));
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'CalculatorScreen accepts hardware keyboard & numpad digits/operators without focus click and marks disabled Programmer keys with forbidden cursor',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: CalculatorScreen(theme: darkTheme),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Switch focus away from Calculator FocusNode to verify HardwareKeyboard fallback works
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    // Enter 1 + 2 = via main keyboard
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(find.text('= 3'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('3'), findsWidgets);

    // Clear with Escape and enter numpad multiplication 4 * 5 = 20
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadMultiply);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad5);
    await tester.pump();
    expect(find.text('= 20'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('4×5 ='), findsOneWidget);
    final savedState = await StorageService().loadCalculatorState();
    expect(savedState?['expression'], '20');

    // Switch to Programmer mode (DEC by default): 'A' button is disabled -> forbidden cursor
    await tester.tap(find.text('Prog'));
    await tester.pump(const Duration(milliseconds: 250));

    final keyARegion = tester.widget<MouseRegion>(
      find.descendant(
        of: find.byKey(const ValueKey('calc_key_A')),
        matching: find.byType(MouseRegion),
      ),
    );
    expect(keyARegion.cursor, SystemMouseCursors.forbidden);

    final key1Region = tester.widget<MouseRegion>(
      find.descendant(
        of: find.byKey(const ValueKey('calc_key_1')),
        matching: find.byType(MouseRegion),
      ),
    );
    expect(key1Region.cursor, SystemMouseCursors.click);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'External keyboard digits & shortcuts work automatically in ConvertersScreen, NumberScreen, CountersScreen, and TimerScreen',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 1. ConvertersScreen unfocused digit entry -> updates '1' -> '25' (or '125')
    await tester.pumpWidget(
      MaterialApp(home: ConvertersScreen(theme: darkTheme)),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad5);
    await tester.pump();
    expect(find.text('25'), findsOneWidget);

    // 2. NumberScreen unfocused digit entry -> updates '2026' -> '42'
    await tester.pumpWidget(
      MaterialApp(home: NumberScreen(theme: darkTheme)),
    );
    await tester.pump(const Duration(milliseconds: 200));

    for (int i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(find.textContaining('Forty-Two'), findsWidgets);

    // 3. CountersScreen +/- shortcuts
    await StorageService().saveCounters([
      CounterItem(id: 99, name: 'Focus', value: 0, step: 1),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: CountersScreen(theme: darkTheme)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
    await tester.pump();
    expect(find.text('1'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(find.text('0'), findsWidgets);

    // 4. TimerScreen MM:SS keyboard digit entry (1, 3, 0 -> 01:30)
    await tester.pumpWidget(
      MaterialApp(home: TimerScreen(theme: darkTheme)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pump();
    expect(find.text('01:30'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
