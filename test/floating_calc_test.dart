import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tooler/screens/calculator_screen.dart';
import 'package:tooler/services/storage_service.dart';
import 'package:tooler/theme/stationery_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final darkTheme = StationeryTheme.custom(
    isDark: true,
    accent: ToolerAccent.rose,
  );

  const pipChannel = MethodChannel('com.tooler.tooler/floating_calc');

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, null);
  });

  testWidgets(
      'PiP floating window button appears next to History only in Basic mode',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculatorScreen(theme: darkTheme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pipBtn = find.byKey(const ValueKey<String>('calc_pip_mode_btn'));
    final historyBtn = find.byIcon(Icons.history_rounded);

    // Visible in Basic mode, positioned directly to the left of History
    expect(pipBtn, findsOneWidget);
    expect(historyBtn, findsOneWidget);
    final pipRect = tester.getRect(pipBtn);
    final historyRect = tester.getRect(historyBtn);
    expect(pipRect.right, lessThanOrEqualTo(historyRect.left + 1.0));
    expect((pipRect.center.dy - historyRect.center.dy).abs(), lessThan(4.0));

    // Hidden in Scientific mode
    await tester.tap(find.text('Sci'));
    await tester.pumpAndSettle();
    expect(pipBtn, findsNothing);
    expect(historyBtn, findsOneWidget);

    // Hidden in Programmer mode
    await tester.tap(find.text('Prog'));
    await tester.pumpAndSettle();
    expect(pipBtn, findsNothing);
    expect(historyBtn, findsOneWidget);

    // Reappears when returning to Basic mode
    await tester.tap(find.text('Basic'));
    await tester.pumpAndSettle();
    expect(pipBtn, findsOneWidget);
  });

  testWidgets(
      'PiP button explains & opens overlay permission when missing, and launches overlay with state & theme when granted',
      (WidgetTester tester) async {
    bool mockCanOverlay = false;
    bool openedSettings = false;
    Map<dynamic, dynamic>? launchArgs;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, (MethodCall call) async {
      switch (call.method) {
        case 'canDrawOverlays':
          return mockCanOverlay;
        case 'openOverlayPermissionSettings':
          openedSettings = true;
          return true;
        case 'startFloatingCalculator':
          launchArgs = call.arguments as Map<dynamic, dynamic>?;
          return true;
        case 'consumePendingState':
          return null;
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculatorScreen(
            theme: darkTheme,
            initialExpression: '25+75',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Permission missing -> shows explanation sheet & Allow button opens settings
    await tester.tap(find.byKey(const ValueKey<String>('calc_pip_mode_btn')));
    await tester.pumpAndSettle();

    final allowBtn = find.byKey(const ValueKey<String>('calc_pip_allow_btn'));
    expect(allowBtn, findsOneWidget);
    expect(find.text('Floating Window'), findsOneWidget);

    await tester.tap(allowBtn);
    await tester.pumpAndSettle();
    expect(openedSettings, isTrue);
    expect(launchArgs, isNull);

    // 2. Permission granted -> launches floating window with active expression & theme
    mockCanOverlay = true;
    await tester.tap(find.byKey(const ValueKey<String>('calc_pip_mode_btn')));
    await tester.pumpAndSettle();

    expect(launchArgs, isNotNull);
    expect(launchArgs!['expression'], equals('25+75'));
    expect(launchArgs!['isDark'], isTrue);
    expect(launchArgs!['primaryColor'], equals(darkTheme.primary.toARGB32()));
    expect(launchArgs!['bgColor'], equals(darkTheme.bg.toARGB32()));
    expect(launchArgs!['moveToBack'], isTrue);
  });

  testWidgets(
      'CalculatorScreen syncs updated calculation back from floating PiP window with valid checksum',
      (WidgetTester tester) async {
    Map<String, dynamic>? pendingState = {
      'expression': '100',
      'lastEquation': '25+75 =',
      'previewResult': '',
      'isShowingAnswer': true,
      'updatedAtMs': 1735170000000,
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, (MethodCall call) async {
      if (call.method == 'consumePendingState') {
        final copy = pendingState;
        pendingState = null;
        return copy;
      }
      return null;
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculatorScreen(theme: darkTheme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('25+75 ='), findsOneWidget);

    final persisted = await StorageService().loadCalculatorState();
    expect(persisted, isNotNull);
    expect(persisted!['expression'], equals('100'));
    expect(persisted['lastEquation'], equals('25+75 ='));
    expect(persisted['calcMode'], equals('basic'));
    expect(persisted['isShowingAnswer'], isTrue);
  });

  testWidgets(
      'PiP button shows 3-step Android Restricted Settings unlock guide when sideloaded overlay access is restricted',
      (WidgetTester tester) async {
    int overlayOpens = 0;
    int appInfoOpens = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pipChannel, (MethodCall call) async {
      switch (call.method) {
        case 'canDrawOverlays':
          return false;
        case 'isRestrictedOverlayLikely':
          return true;
        case 'openOverlayPermissionSettings':
          overlayOpens++;
          return true;
        case 'openAppInfoSettings':
          appInfoOpens++;
          return true;
        case 'consumePendingState':
          return null;
        default:
          return null;
      }
    });

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculatorScreen(theme: darkTheme),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('calc_pip_mode_btn')));
    await tester.pumpAndSettle();

    final step1Btn = find.byKey(const ValueKey<String>('calc_pip_allow_btn'));
    final step2Btn = find.byKey(const ValueKey<String>('calc_pip_app_info_btn'));
    final step3Btn =
        find.byKey(const ValueKey<String>('calc_pip_step3_overlay_btn'));

    expect(step1Btn, findsOneWidget);
    expect(step2Btn, findsOneWidget);
    expect(step3Btn, findsOneWidget);
    expect(find.textContaining('Allow restricted settings'), findsOneWidget);
    expect(find.textContaining('Split Screen'), findsOneWidget);

    await tester.tap(step1Btn);
    await tester.pumpAndSettle();
    expect(overlayOpens, equals(1));

    await tester.tap(step2Btn);
    await tester.pumpAndSettle();
    expect(appInfoOpens, equals(1));

    await tester.tap(step3Btn);
    await tester.pumpAndSettle();
    expect(overlayOpens, equals(2));
  });
}
